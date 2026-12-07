"""PROTOTYPE (reset plan ticket 15, "Proposal": the calibration knife tells us
where the shadow falls). Branch prototype/simulator. Never imports the app (lib/).

Still before/after pairs on one face-on stencilled board, to measure how the
app finds where a stuck knife went in when its shadow falls on the board:

- 6 suns: left and right (low, long shadows), upper-left and upper-right,
  high (short shadows), overcast (none).
- Per sun: the empty board (before), a calibration knife pushed straight into
  the bull (after), then thrown knives one at a time in rings 1-5 at 8
  positions round the board, with 9 slants (pitch/yaw 0, +-15, +-30 degrees),
  wide and slim knives alternating.
- Two framings: "full" (~340 px board: 1080p at 3.5 m from the throwing line,
  rendered as a 480 x 480 crop of that frame, so 6 crop px = 1 px of the app's
  320-wide brightness frame), and "small" (~150 px board, the size of the
  current Simulation scenes).

Shadows are physical: the knife's boxes cast sun shadows on the board, so the
knife and its shadow meet where the blade went in.

Writes out/shadow_entry/<framing>/<sun>/: before.jpg, calib.jpg,
throws/NNN.jpg and key.json (format in SHADOW_FORMAT.md).

  python shadow_entry.py            # both framings, all suns
  python shadow_entry.py --quick    # 1 slant, 4 positions (a smoke test)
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
from quickdraw import KNIVES, fit_ellipse  # noqa: E402
from render import Renderer, compose, knife_boxes  # noqa: E402
from scene import Board, Light, Scene, knife_axes, score_cut  # noqa: E402

DISTANCE = 3.5
BOARD_CENTRE = (0.0, 1.55, DISTANCE)
CAMERA = (-0.5, 1.35, 0.0)  # at the throwing line, a little to the thrower's left
FULL_FRAME_FOV = 66.0  # a phone's main camera across 1920 px
JPEG_QUALITY = 90

SUNS = {
    "left": Light(condition="left", sun_direction=(-0.85, 0.25, -0.46), sun=2.6, sun_colour=(1.0, 0.88, 0.72),
                  ambient=0.5),
    "right": Light(condition="right", sun_direction=(0.85, 0.25, -0.46), sun=2.6, sun_colour=(1.0, 0.88, 0.72),
                   ambient=0.5),
    "upper-left": Light(condition="upper-left", sun_direction=(-0.55, 0.65, -0.52), sun=3.0, ambient=0.55),
    "upper-right": Light(condition="upper-right", sun_direction=(0.55, 0.65, -0.52), sun=3.0, ambient=0.55),
    "high": Light(condition="high", sun_direction=(-0.05, 0.95, -0.30), sun=3.4, ambient=0.6),
    "overcast": Light(condition="overcast", sun=0.0, ambient=1.3, ambient_colour=(0.92, 0.94, 1.0),
                      exposure_seconds=1 / 120),
}
SUN_ORDER = list(SUNS)
GAIN = {"overcast": 1.3}

RING_MIDDLES = {5: 0.1, 4: 0.3, 3: 0.5, 2: 0.7, 1: 0.9}  # of ring 1's radius
ANGLES = [0, 45, 90, 135, 180, 225, 270, 315]  # degrees, 0 = right of the bull, 90 = above
SLANTS = [(0, 0), (15, 0), (-15, 0), (0, 15), (0, -15), (30, 0), (-30, 0), (0, 30), (0, -30)]  # (pitch, yaw)

# Framings: crop size in px, and the full frame's width the crop is cut from.
FRAMINGS = {"full": (480, 1920), "small": (240, 960)}


def make_scene(framing: str, sun: str) -> Scene:
    size, frame_width = FRAMINGS[framing]
    # The crop sees the same pixels per degree as the full frame.
    f_px = frame_width / 2 / math.tan(math.radians(FULL_FRAME_FOV / 2))
    fov = 2 * math.degrees(math.atan(size / 2 / f_px))
    board = Board("one", 1, BOARD_CENTRE, scheme="marks", style="stencil", wear=0.35, seed=11)
    return Scene(f"shadow_{framing}_{sun}", "shadow entry prototype", [board], SUNS[sun], camera_position=CAMERA,
                 look_at=BOARD_CENTRE, horizontal_fov=fov, width=size, height=size, fps=30, seed=1,
                 jpeg_quality=JPEG_QUALITY)


def board_key(renderer, board):
    n, right, up = board.frame()
    c = np.array(board.centre)
    ang = np.linspace(0, 2 * math.pi, 72, endpoint=False)
    ring = c[None, :] + board.ring1_radius * (np.cos(ang)[:, None] * right + np.sin(ang)[:, None] * up)
    centre, radii, angle = fit_ellipse(renderer.cam.project(ring))
    bull = renderer.cam.project(c)[0]
    return {"centre": [round(centre[0], 2), round(centre[1], 2)], "outerRadii": [round(radii[0], 2), round(radii[1], 2)],
            "angleDeg": round(angle, 3), "bull": [round(float(bull[0]), 2), round(float(bull[1]), 2)]}


def throw_list(quick: bool):
    out = []
    angles = ANGLES[::2] if quick else ANGLES
    slants = SLANTS[:1] if quick else SLANTS
    rng = np.random.default_rng(7)
    k = 0
    for ring, frac in RING_MIDDLES.items():
        for angle in angles:
            for pitch, yaw in slants:
                # Somewhere in the ring, not always its middle (+- a quarter ring).
                jitter = float(rng.uniform(-0.05, 0.05)) if ring != 5 else float(rng.uniform(-0.04, 0.04))
                a_jit = float(rng.uniform(-8, 8))
                out.append({"index": k, "ring": ring, "radiusFrac": frac + jitter, "angleDeg": angle + a_jit,
                            "pitchDeg": pitch, "yawDeg": yaw, "knife": "wide" if k % 2 == 0 else "slim"})
                k += 1
    return out


def stuck_boxes(board, frac, angle_deg, pitch_deg, yaw_deg, knife):
    n, right, up = board.frame()
    a_r = math.radians(angle_deg)
    s, t = frac * board.ring1_radius * math.cos(a_r), frac * board.ring1_radius * math.sin(a_r)
    entry = np.array(board.centre) + s * right + t * up
    a, b, c = knife_axes(board, math.radians(pitch_deg), math.radians(yaw_deg))
    return entry, s, t, knife_boxes(entry, a, b, c, knife, extra_depth=knife.depth)


def render_jpeg(renderer, boxes, scale, gain, seed):
    lin = compose(renderer.render_static(boxes), 1.0)
    return post.finish(lin, scale, gain, np.random.default_rng(seed), JPEG_QUALITY)


def render_set(args):
    framing, sun, out_root, quick = args
    t0 = time.time()
    scene = make_scene(framing, sun)
    renderer = Renderer(scene)
    board = scene.boards[0]
    folder = os.path.join(out_root, framing, sun)
    os.makedirs(os.path.join(folder, "throws"), exist_ok=True)
    seed = 5000 + FRAMINGS_ORDER.index(framing) * 100 + SUN_ORDER.index(sun) * 10
    empty = compose(renderer.render_static([]), 1.0)
    scale, _ = post.exposure(empty)
    gain = GAIN.get(sun, 1.0)

    with open(os.path.join(folder, "before.jpg"), "wb") as f:
        f.write(render_jpeg(renderer, [], scale, gain, seed))
    calib_knife = KNIVES["wide"]()
    c_entry, _, _, c_boxes = stuck_boxes(board, 0.0, 0.0, 0.0, 0.0, calib_knife)
    with open(os.path.join(folder, "calib.jpg"), "wb") as f:
        f.write(render_jpeg(renderer, c_boxes, scale, gain, seed + 1))

    throws = []
    for th in throw_list(quick):
        knife = KNIVES[th["knife"]]()
        entry, s, t, boxes = stuck_boxes(board, th["radiusFrac"], th["angleDeg"], th["pitchDeg"], th["yawDeg"], knife)
        score, nearest, touches = score_cut(board, s, t, math.radians(th["pitchDeg"]), math.radians(th["yawDeg"]), knife)
        px = renderer.cam.project(entry)[0]
        # The cut's two ends on the face (the blade's width), in image px.
        _, bb, _ = knife_axes(board, math.radians(th["pitchDeg"]), math.radians(th["yawDeg"]))
        n, right, up = board.frame()
        d = np.array([np.dot(bb, right), np.dot(bb, up)])
        d /= np.linalg.norm(d)
        half = knife.blade_width / 2
        ends = [np.array(board.centre) + (s + k * half * d[0]) * right + (t + k * half * d[1]) * up for k in (-1, 1)]
        ends_px = renderer.cam.project(np.array(ends))
        name = f"{th['index']:03d}.jpg"
        with open(os.path.join(folder, "throws", name), "wb") as f:
            f.write(render_jpeg(renderer, boxes, scale, gain, seed + 2 + th["index"]))
        throws.append({**th, "file": f"throws/{name}", "score": score, "lineTouch": touches,
                       "entry": [round(float(px[0]), 2), round(float(px[1]), 2)],
                       "cut": [[round(float(p[0]), 2), round(float(p[1]), 2)] for p in ends_px]})
    key = {
        "format": "shadow-entry-1", "framing": framing, "sun": sun, "width": scene.width, "height": scene.height,
        "appScale": FRAMINGS[framing][1] / 320,  # crop px per px of the app's 320-wide brightness frame
        "sunDirection": list(scene.light.sun_direction) if scene.light.sun > 0 else None,
        "board": board_key(renderer, board),
        "calibration": {"file": "calib.jpg", "entry": [round(float(v), 2) for v in renderer.cam.project(c_entry)[0]],
                        "knife": "wide"},
        "throws": throws,
    }
    with open(os.path.join(folder, "key.json"), "w") as f:
        json.dump(key, f, indent=1)
    return f"{framing}/{sun}: {len(throws)} throws in {time.time() - t0:.0f} s"


FRAMINGS_ORDER = list(FRAMINGS)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--quick", action="store_true")
    ap.add_argument("--out", default=os.path.join(HERE, "out", "shadow_entry"))
    ap.add_argument("--framing", choices=FRAMINGS_ORDER)
    ap.add_argument("--sun", choices=SUN_ORDER)
    args = ap.parse_args()
    jobs = [(f, s, args.out, args.quick) for f in FRAMINGS_ORDER for s in SUN_ORDER
            if (args.framing in (None, f)) and (args.sun in (None, s))]
    with mp.Pool(min(len(jobs), max(1, (os.cpu_count() or 2) - 1))) as pool:
        for line in pool.imap_unordered(render_set, jobs):
            print(line, flush=True)


if __name__ == "__main__":
    main()
