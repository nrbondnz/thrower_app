"""PROTOTYPE (ticket 15, round 10): check rendered batches before training or testing.

  python check_scenes.py photoreal9_b3 photoreal9_b4 ...

Flags a set whose empty-board frame doesn't match its throws (the camera
moved: found in the laptop's batch 3, black-marks-sun, 2026-12-09, which put
every throw's guess on the same spot). Reads only the scene folders.
"""
import glob
import os
import sys

import numpy as np
from PIL import Image

OUT = os.environ.get("SIM_OUT", "C:/dev/flutter_projs/thrower_app-simulator-prototype/prototype/simulator/out")

if __name__ == "__main__":
    for name in sys.argv[1:]:
        bad = 0
        for kf in sorted(glob.glob(f"{OUT}/{name}/*/full/*/key.json")):
            d = os.path.dirname(kf)
            b = np.asarray(Image.open(f"{d}/before.jpg").convert("L")).astype(float)
            moved = []
            for f in sorted(glob.glob(f"{d}/throws/*.jpg")):  # every throw: batch 3 cord-marks-sun moved at 7
                a = np.asarray(Image.open(f).convert("L")).astype(float)
                # On 4x4 block means, so sensor noise averages out (4K night frames: 7 per pixel, 1.75
                # pooled). A matching pair: under 2; batch 3's moved sets: about 19.
                h, w = (a.shape[0] // 4) * 4, (a.shape[1] // 4) * 4
                pa = a[:h, :w].reshape(h // 4, 4, w // 4, 4).mean((1, 3))
                pb = b[:h, :w].reshape(h // 4, 4, w // 4, 4).mean((1, 3))
                if np.median(np.abs(pa - pb)) > 5:
                    moved.append(os.path.basename(f))
            if moved:
                bad += 1
                print(f"  BAD {os.path.relpath(d, OUT)}: camera moved in {len(moved)} throws ({', '.join(moved)})")
        print(f"{name}: {bad} bad sets")
