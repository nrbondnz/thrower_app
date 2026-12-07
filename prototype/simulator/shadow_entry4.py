"""PROTOTYPE (reset plan ticket 15, round 4): a HELD-OUT set for the round-3
rule. Branch prototype/simulator. Never imports lib/.

Everything the round-3 settings were fitted on is changed:
- suns at directions not used before (names keep "left"/"right" for the side);
- knives of other lengths (each set's knife, and its calibration knife, one
  variant: steel 0.26 m, cord 0.22 m, black 0.20 m; holes scaled along);
- positions anywhere in each ring (uniform), at any angle;
- slants of +-10, +-22, +-35 degrees and mixed pitch+yaw;
- contact-shadow strength per throw 0.5-2 x the round-3 guess (log-uniform),
  the calibration knife's drawn the same way;
- new seeds everywhere.

Writes out/shadow_entry4/<type>/<framing>/<sun>/ (as SHADOW_FORMAT.md, plus
`knife`, `worn`, `contact` per throw, and `lengthM`).

  python shadow_entry4.py [--type steel] [--framing full] [--sun low-left] [--quick]
"""
from __future__ import annotations

import argparse
import dataclasses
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
from knives import TYPES, PlacedKnife  # noqa: E402
from render import Renderer, compose  # noqa: E402
from scene import RING_FRACTIONS, Light, knife_axes  # noqa: E402
import shadow_entry as se  # noqa: E402
from shadow_entry import FRAMINGS, JPEG_QUALITY, board_key  # noqa: E402
from shadow_entry3 import TYPE_ORDER, render, score_cut  # noqa: E402

SUNS4 = {
    "low-left": Light(condition="low-left", sun_direction=(-0.93, 0.12, -0.35), sun=2.3, sun_colour=(1.0, 0.82, 0.62),
                      ambient=0.45),
    "mid-right": Light(condition="mid-right", sun_direction=(0.68, 0.45, -0.58), sun=2.8, sun_colour=(1.0, 0.92, 0.80),
                       ambient=0.55),
    "steep-left": Light(condition="steep-left", sun_direction=(-0.30, 0.85, -0.43), sun=3.2, ambient=0.6),
    "front-right": Light(condition="front-right", sun_direction=(0.40, 0.30, -0.87), sun=2.7, ambient=0.5),
    "hazy-left": Light(condition="hazy-left", sun_direction=(-0.70, 0.40, -0.59), sun=1.1, ambient=0.95,
                       ambient_colour=(0.95, 0.96, 1.0)),
    "dull": Light(condition="dull", sun=0.0, ambient=1.05, ambient_colour=(0.95, 0.95, 0.98), exposure_seconds=1 / 100),
}
SUN_ORDER4 = list(SUNS4)
GAIN4 = {"dull": 1.45, "hazy-left": 1.1}
LENGTHS = {"steel": 0.26, "cord": 0.22, "black": 0.20}
SLANTS4 = [(0, 0), (0, 0), (10, 0), (-10, 0), (0, 10), (0, -10), (22, 0), (-22, 0), (0, 22), (0, -22),
           (35, 0), (-35, 0), (0, 35), (0, -35), (10, 22), (-22, 10), (22, -22), (-10, -35)]
EDGES = [0.0] + list(RING_FRACTIONS)  # inner edge of ring 5 = 0, then each ring's outer edge


def variant(kind):
    k = TYPES[kind]
    s = LENGTHS[kind] / k.length
    holes = [(k.blade_end + (u - k.blade_end) * s, r) for u, r in k.holes]
    return dataclasses.replace(k, length=LENGTHS[kind], holes=holes)


def throw_list4(kind, quick):
    rng = np.random.default_rng(4040 + TYPE_ORDER.index(kind))
    out = []
    per_ring = 18 if quick else 72
    for ri, ring in enumerate([5, 4, 3, 2, 1]):
        lo, hi = EDGES[ri], EDGES[ri + 1]
        for _ in range(per_ring):
            frac = float(rng.uniform(lo + 0.01, hi - 0.01))
            pitch, yaw = SLANTS4[int(rng.integers(len(SLANTS4)))]
            out.append({"index": len(out), "ring": ring, "radiusFrac": frac, "angleDeg": float(rng.uniform(0, 360)),
                        "pitchDeg": pitch, "yawDeg": yaw,
                        "contact": float(math.exp(rng.uniform(math.log(0.5), math.log(2.0))))})
    return out


def make_scene4(framing, sun):
    se.SUNS[sun] = SUNS4[sun]  # make_scene looks the light up by name
    return se.make_scene(framing, sun)


def place4(board, kt, frac, angle_deg, pitch_deg, yaw_deg, worn, seed, contact):
    n, right, up = board.frame()
    a_r = math.radians(angle_deg)
    s, t = frac * board.ring1_radius * math.cos(a_r), frac * board.ring1_radius * math.sin(a_r)
    entry = np.array(board.centre) + s * right + t * up
    a, b, c = knife_axes(board, math.radians(pitch_deg), math.radians(yaw_deg))
    return PlacedKnife(kt, entry, a, b, c, worn=worn, seed=seed, contact=contact), s, t


def render_set(args):
    kind, framing, sun, out_root, quick = args
    t0 = time.time()
    scene = make_scene4(framing, sun)
    renderer = Renderer(scene)
    board = scene.boards[0]
    folder = os.path.join(out_root, kind, framing, sun)
    os.makedirs(os.path.join(folder, "throws"), exist_ok=True)
    seed = 77000 + list(FRAMINGS).index(framing) * 100 + SUN_ORDER4.index(sun) * 10
    base = renderer.render_static([])
    scale, _ = post.exposure(compose(base, 1.0))
    gain = GAIN4.get(sun, 1.0)
    kt = variant(kind)
    with open(os.path.join(folder, "before.jpg"), "wb") as f:
        f.write(render(renderer, base, [], scale, gain, seed))
    crng = np.random.default_rng(seed + 5)
    calib_contact = float(math.exp(crng.uniform(math.log(0.5), math.log(2.0))))
    calib, _, _ = place4(board, kt, 0.0, 0.0, 0.0, 0.0, False, 3, calib_contact)
    with open(os.path.join(folder, "calib.jpg"), "wb") as f:
        f.write(render(renderer, base, [calib], scale, gain, seed + 1))
    rng = np.random.default_rng(TYPE_ORDER.index(kind) * 1000 + 99)
    throws = []
    for th in throw_list4(kind, quick):
        worn = bool(rng.random() < kt.worn_share)
        kn, s, t = place4(board, kt, th["radiusFrac"], th["angleDeg"], th["pitchDeg"], th["yawDeg"], worn,
                          500 + th["index"], th["contact"])
        score, touches, d, half = score_cut(board, kn, s, t)
        px = renderer.cam.project(kn.entry)[0]
        name = f"{th['index']:03d}.jpg"
        with open(os.path.join(folder, "throws", name), "wb") as f:
            f.write(render(renderer, base, [kn], scale, gain, seed + 2 + th["index"]))
        throws.append({**th, "knife": kind, "worn": worn, "file": f"throws/{name}", "score": score, "lineTouch": touches,
                       "entry": [round(float(px[0]), 2), round(float(px[1]), 2)]})
    key = {
        "format": "shadow-entry-1", "heldOut": True, "framing": framing, "sun": sun, "knife": kind,
        "lengthM": kt.length, "width": scene.width, "height": scene.height,
        "appScale": FRAMINGS[framing][1] / 320,
        "sunDirection": list(scene.light.sun_direction) if scene.light.sun > 0 else None,
        "board": board_key(renderer, board),
        "calibration": {"file": "calib.jpg", "entry": [round(float(v), 2) for v in renderer.cam.project(calib.entry)[0]],
                        "knife": kind, "contact": calib_contact},
        "throws": throws,
    }
    with open(os.path.join(folder, "key.json"), "w") as f:
        json.dump(key, f, indent=1)
    return f"{kind}/{framing}/{sun}: {len(throws)} throws in {time.time() - t0:.0f} s"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--quick", action="store_true")
    ap.add_argument("--out", default=os.path.join(HERE, "out", "shadow_entry4"))
    ap.add_argument("--type", choices=TYPE_ORDER)
    ap.add_argument("--framing", choices=list(FRAMINGS))
    ap.add_argument("--sun", choices=SUN_ORDER4)
    args = ap.parse_args()
    jobs = [(k, f, s, args.out, args.quick) for k in TYPE_ORDER for f in FRAMINGS for s in SUN_ORDER4
            if args.type in (None, k) and args.framing in (None, f) and args.sun in (None, s)]
    with mp.Pool(min(len(jobs), max(1, (os.cpu_count() or 2) - 1))) as pool:
        for line in pool.imap_unordered(render_set, jobs):
            print(line, flush=True)


if __name__ == "__main__":
    main()
