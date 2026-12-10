"""Learned scoring story, Task 1 (2026-12-10): networks A and B as TensorFlow Lite models for the phone.

  C:/dev/tools/tflite-venv/Scripts/python export_tflite.py models/r12c out/r12c_tflite

Each network is exported with its soft-argmax, so the phone gets points, not heatmaps:
  A: 8 x 120 x 120 x 9 (the board crop pooled COARSE times, in the 8 symmetries) -> 8 x 2 (x, y), in pooled px
  B: 8 x WIN x WIN x 9 (the window round A's answer, in the 8 symmetries) -> 8 x 4 (x1, y1, x2, y2), the cut's ends in window px
Channels: before RGB, after RGB, after - before; values 0-1. NHWC, as TensorFlow Lite takes them.
Also writes meta.json (scale, reach, sizes) and a check pair with the PyTorch answers (check.npz),
for the app's tests and the phone's check screen.
"""
import json
import os
import shutil
import subprocess
import sys

import numpy as np
import torch
import torch.nn as nn

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import learned_entry as le  # noqa: E402

TTA = 8


class WithArgmax(nn.Module):
    def __init__(self, net):
        super().__init__()
        self.net = net

    def forward(self, x):
        # Flat (N x 2C): onnx2tf transposes 3-D outputs as if they were NCW.
        return le.soft_argmax(self.net(x)).flatten(1)


def export(net, shape, onnx_path, out_dir):
    net = WithArgmax(net).eval()
    torch.onnx.export(net, torch.zeros(shape), onnx_path, input_names=["x"], output_names=["pts"],
                      opset_version=17, dynamo=False)
    subprocess.run([os.path.join(os.path.dirname(sys.executable), "onnx2tf"), "-i", onnx_path, "-o", out_dir,
                    "-osd", "-n"], check=True)


def main(model, out):
    os.makedirs(out, exist_ok=True)
    le.DEV = "cpu"
    meta = json.load(open(f"{model}/meta.json"))
    scale = meta.get("scale", 1)
    le.set_scale(scale)
    netA, netB, _ = le.load_model(model)
    crop = 480 * scale
    coarse = crop // le.COARSE
    tmp = os.path.join(out, "tmp")
    for name, net, size in (("A", netA, coarse), ("B", netB, le.WIN)):
        export(net, (TTA, 9, size, size), os.path.join(out, f"{name}.onnx"), os.path.join(tmp, name))
        for kind, suffix in (("_float32.tflite", ""), ("_float16.tflite", "16")):  # 16: half-size weights
            src = [f for f in os.listdir(os.path.join(tmp, name)) if f.endswith(kind)][0]
            shutil.copy(os.path.join(tmp, name, src), os.path.join(out, f"{name}{suffix}.tflite"))
    shutil.rmtree(tmp, ignore_errors=True)
    json.dump({"model": os.path.basename(model.rstrip("/")), "scale": scale, "reach": meta.get("reach", 0.0),
               "crop": crop, "coarse": le.COARSE, "win": le.WIN, "tta": TTA, "layout": "NHWC",
               "channels": "before RGB, after RGB, after - before; 0-1"},
              open(os.path.join(out, "meta.json"), "w"), indent=1)
    print("wrote", out)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
