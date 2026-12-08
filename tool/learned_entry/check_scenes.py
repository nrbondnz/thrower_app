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
                if np.median(np.abs(a - b)) > 6:  # a matching pair differs only round the knife: about 2
                    moved.append(os.path.basename(f))
            if moved:
                bad += 1
                print(f"  BAD {os.path.relpath(d, OUT)}: camera moved in {len(moved)} throws ({', '.join(moved)})")
        print(f"{name}: {bad} bad sets")
