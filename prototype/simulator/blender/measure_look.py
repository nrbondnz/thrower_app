"""PROTOTYPE (round 9): measures how footage looks, real or rendered.

  python measure_look.py            (prints a table: real frames, then renders)

On the board (inside ring 1), each picture scaled so ring 1 is 100 px:
  saturation  mean HSV saturation
  contrast    standard deviation of luma (0-1)
  sharpness   share of luma variation in fine detail: std(L - blur2(L)) / std(L)
  noise       robust noise estimate at the picture's own scale: 1.4826 x
              median |L - median3x3(L)| over the flattest half of the board
Used to bring the post step (post9.py) towards the real footage; the
detector is never tuned from these numbers (ticket 05's rule).
"""
from __future__ import annotations

import glob
import json
import math
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.environ.get("THROWER_REPO", "C:/dev/flutter_projs/thrower_app")


def stats(rgb, cx, cy, r1):
    rgb = np.asarray(rgb, np.float32) / 255
    h, w, _ = rgb.shape
    yy, xx = np.mgrid[0:h, 0:w]
    mask = (xx - cx) ** 2 + (yy - cy) ** 2 <= (0.95 * r1) ** 2
    L = rgb @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    # noise at native scale
    resid = np.abs(L - ndimage.median_filter(L, 3))
    local = ndimage.uniform_filter(np.abs(L - ndimage.uniform_filter(L, 7)), 7)
    flat = mask & (local <= np.median(local[mask]))
    noise = 1.4826 * float(np.median(resid[flat]))
    # the rest at ring 1 = 100 px
    s = 100.0 / r1
    im = Image.fromarray((rgb * 255).astype(np.uint8)).resize((max(1, int(w * s)), max(1, int(h * s))), Image.LANCZOS)
    rgb2 = np.asarray(im, np.float32) / 255
    h2, w2, _ = rgb2.shape
    yy, xx = np.mgrid[0:h2, 0:w2]
    m2 = (xx - cx * s) ** 2 + (yy - cy * s) ** 2 <= 95 ** 2
    L2 = rgb2 @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    mx, mn = rgb2.max(axis=2), rgb2.min(axis=2)
    sat = np.where(mx > 1e-3, (mx - mn) / np.maximum(mx, 1e-3), 0)
    fine = L2 - ndimage.gaussian_filter(L2, 2.0)
    return {"saturation": float(sat[m2].mean()), "contrast": float(L2[m2].std()),
            "sharpness": float(fine[m2].std() / max(L2[m2].std(), 1e-6)), "noise": noise,
            "mean": float(L2[m2].mean())}


def real_frames(live_frames=()):
    out = []
    t = json.load(open(f"{REPO}/test/fixtures/marks_boards/truth.json"))
    mid = t["middle"]
    out.append(("real: Mark middle", Image.open(f"{REPO}/test/fixtures/marks_boards/middle.jpg").convert("RGB"),
                mid["centre"][0], mid["centre"][1], mid["edges"]["1.0"]))
    rt = t["right"]
    out.append(("real: Mark right (shade)", Image.open(f"{REPO}/test/fixtures/marks_boards/right.jpg").convert("RGB"),
                rt["centre"][0], rt["centre"][1], rt["outerRadius"]))
    for p in live_frames:
        out.append((f"real: live {os.path.basename(p)}", Image.open(p).convert("RGB"), 161, 160, 103))
    return out


def rendered(folder):
    out = []
    for j in sorted(glob.glob(f"{folder}/*.json")):
        if j.endswith(".spec.json") or j.endswith("timing.json"):
            continue
        k = json.load(open(j))
        jpg = j[:-5] + ".jpg"
        if not os.path.exists(jpg):
            continue
        cx, cy = k["boardCentrePx"]
        pts = k["ringEdgesPx"][4]
        r1 = float(np.mean([math.hypot(x - cx, y - cy) for x, y in pts]))
        out.append((f"sim: {os.path.basename(jpg)}", Image.open(jpg).convert("RGB"), cx, cy, r1))
    return out


def table(items):
    rows = []
    for name, im, cx, cy, r1 in items:
        s = stats(im, cx, cy, r1)
        rows.append((name, s))
        print(f"{name:34s} sat {s['saturation']:.3f}  contrast {s['contrast']:.3f}  sharp {s['sharpness']:.3f}  "
              f"noise {s['noise']:.4f}  mean {s['mean']:.3f}")
    return rows


if __name__ == "__main__":
    lives = sys.argv[2:] if len(sys.argv) > 2 else []
    folder = sys.argv[1] if len(sys.argv) > 1 else f"{os.path.dirname(HERE)}/out/r9/shots"
    real = table(real_frames(lives))
    print("--")
    sim = table(rendered(folder))
    for key in ("saturation", "contrast", "sharpness", "noise"):
        r = np.mean([s[key] for n, s in real if "shade" not in n])
        m = np.mean([s[key] for n, s in sim]) if sim else float("nan")
        print(f"mean {key:10s} real {r:.4f}  sim {m:.4f}  ratio {m / r:.2f}")
