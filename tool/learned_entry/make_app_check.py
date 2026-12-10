"""Learned scoring story, Task 1: the app's check throws and its unit-test fixture.

  C:/dev/tools/tflite-venv/Scripts/python make_app_check.py <app repo>

Writes, for r12c (4K) and r11b_f (1080p):
  <app>/assets/learned/<model>/A.tflite, B.tflite (the half-size weights), meta.json
  <app>/assets/learned/<model>/check/<set>/before.png, <n>.png (lossless) and check.json: the cut PyTorch finds
    for each throw (crop px), for the phone's Learned scorer check screen.
And <app>/test/fixtures/learned/: one 1080p throw, the networks' outputs on it (so the Dart steps
round them can be tested without TensorFlow Lite) and the cut they give.
"""
import json
import os
import shutil
import sys

import numpy as np
import torch
from PIL import Image

import learned_entry as le
from check_tflite import Lite, lite_predict

MODELS = (("r12c", "photoreal9_b3_4k"), ("r11b_f", "photoreal9_b3"))
SETS, THROWS = 2, 2  # two lights, two throws each


def main(app):
    le.DEV = torch.device("cpu")
    for model, batch in MODELS:
        meta = json.load(open(f"models/{model}/meta.json"))
        le.set_scale(meta.get("scale", 1))
        netA, netB, _ = le.load_model(f"models/{model}")
        lite = f"out/{model}_tflite"
        dst = f"{app}/assets/learned/{model}"
        shutil.rmtree(dst, ignore_errors=True)
        os.makedirs(dst)
        shutil.copy(f"{lite}/A16.tflite", f"{dst}/A.tflite")
        shutil.copy(f"{lite}/B16.tflite", f"{dst}/B.tflite")
        shutil.copy(f"{lite}/meta.json", f"{dst}/meta.json")
        folders = sorted({os.path.dirname(k) for k in
                          __import__("glob").glob(f"{le.OUT}/{batch}/*/full/*/key.json")})
        # Two hard lights: low sun on the IKTHOF board, the crossed night shadows on Mark's.
        for folder in [f for f in folders if f.endswith(("ikthof-low", "marks-night-both"))][:SETS]:
            key = json.load(open(f"{folder}/key.json"))
            name = f"{key['knife']}-{key['sun']}"
            out = f"{dst}/check/{name}"
            os.makedirs(out)
            # PNG: the JPEG's pixels exactly as PIL decodes them. The app's JPEG decoder comes out about
            # 0.4 of a level darker (Test Agent, 2026-12-11), so with JPEGs the phone would score
            # slightly different pixels from the PC's. Camera frames aren't JPEG-decoded on the phone.
            Image.open(f"{folder}/before.jpg").convert("RGB").save(f"{out}/before.png")
            before = le.frame(f"{out}/before.png")
            rows = []
            for t in key["throws"][:THROWS]:
                Image.open(f"{folder}/{t['file']}").convert("RGB").save(f"{out}/{t['index']}.png")
                after = le.frame(f"{out}/{t['index']}.png")
                with torch.no_grad():
                    e, c = le.predict(netA, netB, before, after)
                rows.append({"after": f"{t['index']}.png", "cut": np.round(np.array(e), 4).tolist(),
                             "coarse": np.round(np.array(c), 4).tolist(), "score": t["score"]})
            json.dump({"model": model, "set": name, "throws": rows}, open(f"{out}/check.json", "w"), indent=1)
        print("wrote", dst)
        if model == "r11b_f":
            # The unit-test fixture: the first check throw, with the .tflite networks' raw outputs.
            fx = f"{app}/test/fixtures/learned"
            os.makedirs(fx, exist_ok=True)
            folder = folders[0]
            key = json.load(open(f"{folder}/key.json"))
            t = key["throws"][0]
            shutil.copy(f"{folder}/before.jpg", f"{fx}/before.jpg")
            shutil.copy(f"{folder}/{t['file']}", f"{fx}/after.jpg")
            A, B = Lite(f"{lite}/A16.tflite"), Lite(f"{lite}/B16.tflite")
            before, after = le.frame(f"{fx}/before.jpg"), le.frame(f"{fx}/after.jpg")
            e, c, (xs, ws, off) = lite_predict(A, B, before, after)
            json.dump({"aOut": np.round(A(xs).reshape(8, -1), 6).tolist(),
                       "bOut": np.round(B(ws).reshape(8, -1), 6).tolist(),
                       "aInSum": float(xs.sum()), "aIn0": [float(v) for v in xs[0, :, 0, 0]],
                       "aIn5At": [float(v) for v in xs[5, :, 17, 42]],
                       "bInSum": float(ws.sum()), "bIn3At": [float(v) for v in ws[3, :, 50, 20]],
                       "window": [int(v) for v in off], "coarse": np.array(c).tolist(), "cut": np.array(e).tolist()},
                      open(f"{fx}/expected.json", "w"), indent=1)
            print("wrote", fx)


if __name__ == "__main__":
    main(sys.argv[1])
