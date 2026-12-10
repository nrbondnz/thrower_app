"""Learned scoring story, Task 1: does the TensorFlow Lite export give PyTorch's cut?

  C:/dev/tools/tflite-venv/Scripts/python check_tflite.py models/r12c out/r12c_tflite photoreal9_b3_4k [N]

For N throws of the batch: the cut's two ends from PyTorch (learned_entry.predict) and from the
.tflite files (the same steps, NHWC), and the largest difference in px. Also saves the first throw's
inputs and both answers to <tflite dir>/check.npz, for the app's own test.
"""
import json
import os
import sys

import numpy as np
import torch

import learned_entry as le

try:
    from ai_edge_litert.interpreter import Interpreter
except ImportError:
    from tensorflow.lite.python.interpreter import Interpreter


class Lite:
    def __init__(self, path):
        self.it = Interpreter(model_path=path)
        self.it.allocate_tensors()
        self.inp = self.it.get_input_details()[0]["index"]
        self.out = self.it.get_output_details()[0]["index"]

    def __call__(self, x_nchw):
        self.it.set_tensor(self.inp, np.ascontiguousarray(x_nchw.transpose(0, 2, 3, 1), np.float32))
        self.it.invoke()
        y = self.it.get_tensor(self.out)
        return y.reshape(len(y), -1, 2)


def lite_predict(A, B, before, after):
    """learned_entry.predict, with the .tflite networks (which include the soft-argmax)."""
    size = before[0].shape[0]
    ks = list(range(8))
    x = le.inputs(before[1], after[1])
    xs = np.stack([np.ascontiguousarray(le.sym_img(x, k)) for k in ks])
    ps = A(xs)[:, 0] * le.COARSE
    c = np.mean([le.unsym_pt(p, k, size) for p, k in zip(ps, ks)], 0)
    cx, cy = int(round(c[0])), int(round(c[1]))
    x0 = min(max(cx - le.WIN // 2, 0), size - le.WIN)
    y0 = min(max(cy - le.WIN // 2, 0), size - le.WIN)
    w = le.inputs(before[0][y0:y0 + le.WIN, x0:x0 + le.WIN], after[0][y0:y0 + le.WIN, x0:x0 + le.WIN])
    ws = np.stack([np.ascontiguousarray(le.sym_img(w, k)) for k in ks])
    ps = B(ws)
    ends = [[le.unsym_pt(q, k, le.WIN) for q in p] for p, k in zip(ps, ks)]
    ref = np.array(ends[0])
    al = []
    for e in ends:
        e = np.array(e)
        if np.abs(e - ref).sum() > np.abs(e[::-1] - ref).sum():
            e = e[::-1]
        al.append(e)
    return np.mean(al, 0) + [x0, y0], c, (xs, ws, (x0, y0))


def main(model, lite_dir, batch, n=40):
    le.DEV = torch.device("cpu")
    meta = json.load(open(f"{model}/meta.json"))
    le.set_scale(meta.get("scale", 1))
    netA, netB, _ = le.load_model(model)
    suffix = os.environ.get("LITE_SUFFIX", "")  # "16": the half-size weights
    A, B = Lite(f"{lite_dir}/A{suffix}.tflite"), Lite(f"{lite_dir}/B{suffix}.tflite")
    worst, done, saved = 0.0, 0, False
    with torch.no_grad():
        for sid, before, key, throws in le.load(batch):
            for after, t in throws:
                e_t, _ = le.predict(netA, netB, before, after)
                e_l, c_l, (xs, ws, off) = lite_predict(A, B, before, after)
                e_t, e_l = np.array(e_t), np.array(e_l)
                if np.abs(e_l - e_t).sum() > np.abs(e_l[::-1] - e_t).sum():
                    e_l = e_l[::-1]
                d = float(np.abs(e_l - e_t).max())
                worst = max(worst, d)
                if not saved and not suffix:
                    np.savez_compressed(f"{lite_dir}/check.npz", a_in=xs.transpose(0, 2, 3, 1).astype(np.float32),
                                        b_in=ws.transpose(0, 2, 3, 1).astype(np.float32), a_out=A(xs), b_out=B(ws),
                                        window=np.array(off), cut_torch=e_t, cut_lite=e_l)
                    saved = True
                done += 1
                if done >= n:
                    break
            if done >= n:
                break
    print(f"{done} throws of {batch}: largest difference in the cut's ends {worst:.3f} px")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]) if len(sys.argv) > 4 else 40)
