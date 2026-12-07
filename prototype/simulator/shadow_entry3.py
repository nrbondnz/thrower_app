"""PROTOTYPE (reset plan ticket 15, round 3): the shadow entry scenes with
realistic knives (knives.py). Branch prototype/simulator. Never imports lib/.

Same board, suns, framings, positions and slants as shadow_entry.py; per knife
type ("steel", "cord", "black") its own calibration knife (a thrower calibrates
with their own knife) and its own 360 thrown knives per sun. Soft contact
shadows round every cut.

Writes out/shadow_entry3/<type>/<framing>/<sun>/ (as SHADOW_FORMAT.md, plus
`knife` = the type and `worn` per throw).

  python shadow_entry3.py [--type steel] [--framing full] [--sun left] [--quick]
"""
from __future__ import annotations

import argparse
import json
import math
import multiprocessing as mp
import os
import sys
import time

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import post  # noqa: E402
from knives import TYPES, PlacedKnife, draw_knives  # noqa: E402
from render import Renderer, compose, copy_layers  # noqa: E402
from scene import RING_FRACTIONS, SCORES, knife_axes  # noqa: E402
from shadow_entry import FRAMINGS, GAIN, JPEG_QUALITY, SUN_ORDER, board_key, make_scene, throw_list  # noqa: E402

TYPE_ORDER = ["steel", "cord", "black"]
FRAMING_ORDER = list(FRAMINGS)


def place(board, frac, angle_deg, pitch_deg, yaw_deg, kind, worn, seed):
    n, right, up = board.frame()
    a_r = math.radians(angle_deg)
    s, t = frac * board.ring1_radius * math.cos(a_r), frac * board.ring1_radius * math.sin(a_r)
    entry = np.array(board.centre) + s * right + t * up
    a, b, c = knife_axes(board, math.radians(pitch_deg), math.radians(yaw_deg))
    return PlacedKnife(TYPES[kind], entry, a, b, c, worn=worn, seed=seed), s, t


def score_cut(board, kn: PlacedKnife, s, t):
    """Higher-ring rule on the cut (the blade's width where it meets the face)."""
    _, right, up = board.frame()
    d = np.array([np.dot(kn.b, right), np.dot(kn.b, up)])
    d /= np.linalg.norm(d)
    half = kn.cut_half_width()
    radii = [float(np.hypot(*(np.array([s, t]) + d * k * half))) for k in np.linspace(-1, 1, 41)]
    nearest, farthest = min(radii), max(radii)
    edges = [f * board.ring1_radius for f in RING_FRACTIONS]
    score = next((v for e, v in zip(edges, SCORES) if nearest <= e), 0)
    return score, any(nearest < e < farthest for e in edges), d, half


def render(renderer, base, knives, scale, gain, seed):
    lay = copy_layers(base)
    lay.depth = base.depth.copy()
    if knives:
        draw_knives(renderer, lay, knives)
    lin = compose(lay, 1.0)
    return post.finish(lin, scale, gain, np.random.default_rng(seed), JPEG_QUALITY)


def render_set(args):
    kind, framing, sun, out_root, quick = args
    t0 = time.time()
    scene = make_scene(framing, sun)
    renderer = Renderer(scene)
    board = scene.boards[0]
    folder = os.path.join(out_root, kind, framing, sun)
    os.makedirs(os.path.join(folder, "throws"), exist_ok=True)
    seed = 9000 + FRAMING_ORDER.index(framing) * 100 + SUN_ORDER.index(sun) * 10
    base = renderer.render_static([])
    scale, _ = post.exposure(compose(base, 1.0))
    gain = GAIN.get(sun, 1.0)
    with open(os.path.join(folder, "before.jpg"), "wb") as f:
        f.write(render(renderer, base, [], scale, gain, seed))
    calib, _, _ = place(board, 0.0, 0.0, 0.0, 0.0, kind, False, 1)
    with open(os.path.join(folder, "calib.jpg"), "wb") as f:
        f.write(render(renderer, base, [calib], scale, gain, seed + 1))
    rng = np.random.default_rng(TYPE_ORDER.index(kind) * 1000 + 17)
    throws = []
    n_, right, up = board.frame()
    for th in throw_list(quick):
        worn = bool(rng.random() < TYPES[kind].worn_share)
        kn, s, t = place(board, th["radiusFrac"], th["angleDeg"], th["pitchDeg"], th["yawDeg"], kind, worn, 100 + th["index"])
        score, touches, d, half = score_cut(board, kn, s, t)
        px = renderer.cam.project(kn.entry)[0]
        ends = [np.array(board.centre) + (s + k * half * d[0]) * right + (t + k * half * d[1]) * up for k in (-1, 1)]
        ends_px = renderer.cam.project(np.array(ends))
        name = f"{th['index']:03d}.jpg"
        with open(os.path.join(folder, "throws", name), "wb") as f:
            f.write(render(renderer, base, [kn], scale, gain, seed + 2 + th["index"]))
        throws.append({**th, "knife": kind, "worn": worn, "file": f"throws/{name}", "score": score, "lineTouch": touches,
                       "entry": [round(float(px[0]), 2), round(float(px[1]), 2)],
                       "cut": [[round(float(p[0]), 2), round(float(p[1]), 2)] for p in ends_px]})
    key = {
        "format": "shadow-entry-1", "framing": framing, "sun": sun, "knife": kind,
        "width": scene.width, "height": scene.height, "appScale": FRAMINGS[framing][1] / 320,
        "sunDirection": list(scene.light.sun_direction) if scene.light.sun > 0 else None,
        "board": board_key(renderer, board),
        "calibration": {"file": "calib.jpg", "entry": [round(float(v), 2) for v in renderer.cam.project(calib.entry)[0]],
                        "knife": kind},
        "throws": throws,
    }
    with open(os.path.join(folder, "key.json"), "w") as f:
        json.dump(key, f, indent=1)
    return f"{kind}/{framing}/{sun}: {len(throws)} throws in {time.time() - t0:.0f} s"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--quick", action="store_true")
    ap.add_argument("--out", default=os.path.join(HERE, "out", "shadow_entry3"))
    ap.add_argument("--type", choices=TYPE_ORDER)
    ap.add_argument("--framing", choices=FRAMING_ORDER)
    ap.add_argument("--sun", choices=SUN_ORDER)
    args = ap.parse_args()
    jobs = [(k, f, s, args.out, args.quick) for k in TYPE_ORDER for f in FRAMING_ORDER for s in SUN_ORDER
            if args.type in (None, k) and args.framing in (None, f) and args.sun in (None, s)]
    with mp.Pool(min(len(jobs), max(1, (os.cpu_count() or 2) - 1))) as pool:
        for line in pool.imap_unordered(render_set, jobs):
            print(line, flush=True)


if __name__ == "__main__":
    main()
