"""PROTOTYPE (reset plan ticket 15, round 5): held-out scenes with the board
genuinely tilted (the trust bar allows up to 25 degrees off straight), to check
the lean taken from the locked board's shape. Branch prototype/simulator.
Never imports lib/.

As shadow_entry4.py (its suns, knife lengths, slants, contact strengths), with
the board leaning back (pitch) or turned (yaw) by 10, 20 or 25 degrees, and
120 throws per set (every third of round 4's list). Full framing only.

Writes out/shadow_entry5/<type>/full/<tilt>__<sun>/ (as SHADOW_FORMAT.md).

  python shadow_entry5.py [--type cord] [--quick]
"""
from __future__ import annotations

import argparse
import math
import multiprocessing as mp
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import shadow_entry as se  # noqa: E402
import shadow_entry4 as s4  # noqa: E402
from scene import Board, Scene  # noqa: E402

TILTS = {"pitch10": (10, 0), "pitch20": (20, 0), "pitch25": (25, 0),
         "yaw10": (4, 10), "yaw20": (4, 20), "yaw25": (4, 25), "yaw-25": (4, -25)}  # (lean back, yaw)
SUNS5 = ["low-left", "mid-right", "dull"]
TYPES5 = ["cord", "black"]
ORIG_THROWS = s4.throw_list4


def make_tilted(tilt):
    lean_back, yaw = TILTS[tilt]

    def make(framing, sun):
        size, frame_width = se.FRAMINGS[framing]
        f_px = frame_width / 2 / math.tan(math.radians(se.FULL_FRAME_FOV / 2))
        fov = 2 * math.degrees(math.atan(size / 2 / f_px))
        board = Board("one", 1, se.BOARD_CENTRE, scheme="marks", style="stencil", wear=0.35, seed=11,
                      lean_back_degrees=lean_back, yaw_degrees=yaw)
        return Scene(f"tilt_{tilt}_{sun}", "shadow entry tilt", [board], s4.SUNS4[sun], camera_position=se.CAMERA,
                     look_at=se.BOARD_CENTRE, horizontal_fov=fov, width=size, height=size, fps=30, seed=1,
                     jpeg_quality=se.JPEG_QUALITY)
    return make


def job(args):
    kind, tilt, sun, out_root, quick = args
    s4.make_scene4 = make_tilted(tilt)
    s4.throw_list4 = lambda k, q: ORIG_THROWS(k, q)[::3]
    os.makedirs(os.path.join(out_root, kind, "full"), exist_ok=True)
    # render_set writes <out>/<kind>/<framing>/<sun>; give it a per-tilt root and move.
    root = os.path.join(out_root, "_tmp", tilt)
    line = s4.render_set((kind, "full", sun, root, quick))
    src = os.path.join(root, kind, "full", sun)
    dst = os.path.join(out_root, kind, "full", f"{tilt}__{sun}")
    if os.path.exists(dst):
        import shutil
        shutil.rmtree(dst)
    os.replace(src, dst)
    return f"{tilt} {line}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--quick", action="store_true")
    ap.add_argument("--out", default=os.path.join(HERE, "out", "shadow_entry5"))
    ap.add_argument("--type", choices=TYPES5)
    args = ap.parse_args()
    jobs = [(k, t, s, args.out, args.quick) for k in TYPES5 for t in TILTS for s in SUNS5 if args.type in (None, k)]
    with mp.Pool(max(1, (os.cpu_count() or 2) - 1)) as pool:
        for line in pool.imap_unordered(job, jobs):
            print(line, flush=True)


if __name__ == "__main__":
    main()
