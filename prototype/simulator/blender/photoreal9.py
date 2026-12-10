"""PROTOTYPE (round 9, step 2): the photo-real throw set, in the shadow-entry format.

  python photoreal9.py render     (Blender: 8 scenes, one process each; ~2 h)
  python photoreal9.py assemble   (post step and the set folders; reruns are cheap)

Scenes: 2 boards (Mark's stencilled, IKTHOF) x 4 suns (sun: the sunny-side
slants, high, overcast, low). Each scene: one full before frame (shared by
the three knife types), then for each knife type (steel, cord, black) its
calibration knife pushed into the bull and 13 thrown knives, each rendered
only in the 480 x 480 box round the board (the app's crop), with the same
render seed as the before frame. 24 sets, 312 throws.

Out: out/photoreal9/<knife>/full/<board>-<sun>/{before,calib}.jpg, throws/NNN.jpg,
key.json (format shadow-entry-1, SHADOW_FORMAT.md, plus photo-real extras).
The crops are developed by post9.py (exposure and white balance held from the
before frame) and saved as the camera's own JPEG bytes: nothing re-encoded.
The answer key is the geometry's (scene9.py): truth = the higher-ring rule on
the knife's section in the face plane.
"""
from __future__ import annotations

import json
import math
import os
import subprocess
import sys
import time

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SIM = os.path.dirname(HERE)
# R9_BATCH=2,3...: more throws on the same boards, suns and cameras (new positions), in their own folders.
BATCH = int(os.environ.get("R9_BATCH", "1"))
# R9_SCALE=2: 4K frames (3840x2160) of the same throws, cameras and lights as the batch at
# 1080p (Nigel, 2026-12-09: the high-resolution rules for the iPhone and other 4K phones).
SCALE = int(os.environ.get("R9_SCALE", "1"))
W, H = 1920 * SCALE, 1080 * SCALE
# R9_CAM=3.5:45 (round 12, the camera-angle test): every scene's camera at this distance (m) and
# yaw (degrees), to the left and right in turn, outside training's 3-4 m and 25 degrees. The app's
# Instructions say about 2 m and 45 degrees. R9_BOX: the render crop's side at 1080p (default 480;
# the board is about 590 px across from 2 m).
# R9_WIDE=1 (round 13, after the camera-angle test): each batch draws cameras where the app's
# Instructions put the phone, out of the line of throw: 2-3.5 m, 30-50 degrees to the side, left
# and right in turn. r12c (trained on 3-4 m within 25 degrees) fell to ~90% there.
WIDE = os.environ.get("R9_WIDE") == "1"
FIXED_CAM = tuple(float(x) for x in os.environ["R9_CAM"].split(":")) if os.environ.get("R9_CAM") else None
_SUFFIX = ("" if BATCH == 1 else f"_b{BATCH}") + ("" if SCALE == 1 else "_4k") + ("_wide" if WIDE else "") + (f"_cam{FIXED_CAM[0]:g}y{FIXED_CAM[1]:g}" if FIXED_CAM else "")
RAW = f"{SIM}/out/r9/photoreal_raw{_SUFFIX}"
OUTSET = f"{SIM}/out/photoreal9{_SUFFIX}"
BOARDS = f"{SIM}/out/r9/boards"
BLENDER = os.environ.get("BLENDER", "C:/dev/tools/blender/blender-5.2.5-windows-x64/blender.exe")
sys.path.insert(0, HERE)

KNIVES = ["steel", "cord", "black"]
BOARD_DIRS = {"marks": "marks_1", "ikthof": "ikthof_2"}
SUNS = {
    "sun": dict(hdri="qwantani_afternoon", sunAzimuth=38),
    "high": dict(hdri="qwantani_noon", sunAzimuth=25, sunElevation=68),
    "overcast": dict(hdri="kloofendal_overcast", sunAzimuth=30),
    "low": dict(hdri="spruit_sunrise", sunAzimuth=-50),
}
# R9_NIGHT=1: night scenes lit by floodlights behind the throwers (Nigel,
# 2026-12-09), added after the day suns: one behind-left, two (left and right:
# two shadows that cross at the cut), one straight behind. With R9_VARY the
# lights move about.
NIGHT = os.environ.get("R9_NIGHT") == "1"
NIGHTS = {
    "night-left": [(-2.0, -6.0, 4.0)],
    "night-both": [(-2.2, -6.0, 4.0), (2.2, -6.0, 4.0)],
    "night-behind": [(0.0, -6.5, 4.5)],
}
if NIGHT:
    for _n in NIGHTS:
        SUNS[_n] = dict(hdri="kloofendal_overcast", sunAzimuth=0, night=True)


def floods_for(sun, idx):
    out = []
    for k, (x, y, z) in enumerate(NIGHTS[sun]):
        if VARY:
            g = np.random.default_rng(9000 + BATCH * 64 + idx * 4 + k)
            x, y, z = x + g.uniform(-0.8, 0.8), y + g.uniform(-1.0, 1.0), z + g.uniform(-1.0, 1.0)
        out.append({"at": [round(x, 2), round(y, 2), round(z, 2)], "power": 2500.0, "size": 0.2})
    return out


CAMERAS = [(3.0, 10), (3.5, -15), (4.0, 20), (3.0, -8), (3.5, 15), (4.0, -20), (3.0, 5), (3.5, -12)]
# R9_VARY=1 (round 10 training data, from batch 3): each batch draws its own
# cameras (3-4 m, yaw within 25 degrees), turns each sun up to 35 degrees round,
# and uses its own board textures (seed 3-6), so a learner can't memorise a few
# fixed views.
VARY = os.environ.get("R9_VARY") == "1"
VARY_SEED = 3 + BATCH % 4


def board_dir(board):
    return f"{board}_{VARY_SEED}" if VARY else BOARD_DIRS[board]


def sun_az(sun, idx):
    base = SUNS[sun]["sunAzimuth"]
    if not VARY:
        return base
    return round(base + float(np.random.default_rng(7000 + BATCH * 16 + idx).uniform(-35, 35)), 1)


# R9_NEARLINE=1: every throw's position within about 2 px of a ring line (round 11:
# most of round 10's misses are hairline line calls). The answer key still comes
# from the rendered cut, so a throw may land in either ring.
NEARLINE = os.environ.get("R9_NEARLINE") == "1"
PER_SET = 13
BOX = int(os.environ.get("R9_BOX", "480")) * SCALE
EDGES = [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]


# R9_SUNS=low,night-left,...: render only these lights (round 10's hard cases:
# low sun and night). Scene numbers, cameras and seeds stay as in a full batch.
ONLY_SUNS = [x for x in os.environ.get("R9_SUNS", "").split(",") if x]


def scenes():
    out = []
    for bi, board in enumerate(BOARD_DIRS):
        for si, sun in enumerate(SUNS):
            cam = CAMERAS[(bi * len(SUNS) + si) % len(CAMERAS)]
            if VARY:
                g = np.random.default_rng(5000 + BATCH * 16 + bi * len(SUNS) + si)
                cam = (round(float(g.uniform(3.0, 4.0)), 2), round(float(g.uniform(-25, 25)), 1))
                if WIDE:
                    side = 1 if (bi * len(SUNS) + si) % 2 == 0 else -1
                    cam = (round(float(g.uniform(2.0, 3.5)), 2), round(side * float(g.uniform(30, 50)), 1))
            if FIXED_CAM:
                cam = (FIXED_CAM[0], FIXED_CAM[1] * (1 if (bi * len(SUNS) + si) % 2 == 0 else -1))
            if ONLY_SUNS and sun not in ONLY_SUNS:
                continue
            out.append((board, sun, cam, bi * len(SUNS) + si))
    return out


def throws_for(board, sun, knife, idx, rng):
    """13 throws: every ring, random positions, a third straight in, the rest slanted 15-35 degrees;
    in a sun, a share on the sunny side leaning towards the sun."""
    az = sun_az(sun, idx)
    sunny = sun in ("sun", "low", "high")
    sun_side = 0.0 if az >= 0 else 180.0
    out = []
    for k in range(PER_SET):
        ring = 1 + (k + idx) % 5
        lo, hi = EDGES[5 - ring], EDGES[6 - ring]
        frac = float(rng.uniform(max(lo, 0.03), hi))
        if NEARLINE:  # within about 2 px of one of this ring's lines (not the bull's centre)
            edge = hi if lo == 0.0 or rng.random() < 0.5 else lo
            frac = float(np.clip(edge + rng.uniform(-0.02, 0.02), 0.03, 1.0))
        on_sunny = sunny and rng.random() < 0.4
        angle = float(sun_side + rng.uniform(-50, 50)) if on_sunny else float(rng.uniform(0, 360))
        if k % 3 == 0:
            pitch, yaw = 0, 0
        else:
            mag = int(rng.choice([15, 20, 25, 30, 35]))
            mode = rng.integers(0, 3)
            pitch = (mag if rng.random() < 0.5 else -mag) if mode != 1 else 0
            yaw = (mag if rng.random() < 0.5 else -mag) if mode != 0 else 0
            if on_sunny:  # handle towards the sun
                yaw = abs(yaw or mag) * (1 if az >= 0 else -1)
        out.append(dict(index=k, ring=ring, radiusFrac=frac, angleDeg=angle, pitchDeg=pitch, yawDeg=yaw,
                        roll=float(rng.uniform(-25, 25)), depth=float(rng.uniform(0.02, 0.04)), sunnySide=on_sunny))
    return out


def knife_spec(kind, t, target_r):
    r = t["radiusFrac"] * target_r
    p, y = t["pitchDeg"], t["yawDeg"]
    slant = math.hypot(p, y)
    toward = math.degrees(math.atan2(p, y)) if slant else 0.0
    return {"type": kind, "u": r * math.cos(math.radians(t["angleDeg"])), "v": r * math.sin(math.radians(t["angleDeg"])),
            "pitch": slant, "toward": toward, "roll": t["roll"], "depth": t["depth"]}


def box_round(cx, cy):
    x0 = int(round((cx - BOX / 2) / 16)) * 16
    y0 = int(round((cy - BOX / 2) / 16)) * 16
    x0 = min(max(x0, 0), W - BOX)
    y0 = min(max(y0, 0), H - BOX)
    return [x0, y0, x0 + BOX, y0 + BOX]


def board_centre_px(board, sun, cam):
    """Where the board's centre lands, from the camera alone (same maths as Blender's projection)."""
    d, yaw = cam
    yawr = math.radians(yaw)
    c = np.array([d * math.sin(yawr), -d * math.cos(yawr), 1.4])
    t = np.array([0.0, 0.0, 1.5])
    f = (t - c) / np.linalg.norm(t - c)
    r = np.cross(f, [0, 0, 1.0])
    r /= np.linalg.norm(r)
    u = np.cross(r, f)
    v = t - c
    x, y, z = v @ r, v @ u, v @ f
    fpx = (W / 2) / math.tan(math.radians(33))
    return W / 2 + fpx * x / z, H / 2 - fpx * y / z


def render():
    os.makedirs(RAW, exist_ok=True)
    for board in BOARD_DIRS:
        if not os.path.exists(f"{BOARDS}/{board_dir(board)}/board.json"):
            seed = VARY_SEED if VARY else (1 if board == "marks" else 2)
            subprocess.run([sys.executable, f"{HERE}/board_texture.py", board, str(seed), f"{BOARDS}/{board_dir(board)}"],
                           check=True)
    log = open(f"{RAW}/render.log", "a")
    for board, sun, cam, idx in scenes():
        name = f"{board}-{sun}"
        bd = json.load(open(f"{BOARDS}/{board_dir(board)}/board.json"))
        rng = np.random.default_rng(900 + idx + 1000 * (BATCH - 1))
        box = box_round(*board_centre_px(board, sun, cam))
        frames = [{"name": f"{name}__before", "knives": []}]
        for kind in KNIVES:
            frames.append({"name": f"{name}__{kind}__calib", "border": box,
                           "knives": [{"type": kind, "u": 0.0, "v": 0.0, "pitch": 0, "toward": 0, "roll": 0,
                                       "depth": 0.03}]})
            for t in throws_for(board, sun, kind, idx, rng):
                frames.append({"name": f"{name}__{kind}__{t['index']:03d}", "border": box, "throw": t,
                               "knives": [knife_spec(kind, t, bd["targetRadiusMetres"])]})
        todo = [f for f in frames if not os.path.exists(f"{RAW}/{f['name']}.json")]
        if not todo:
            continue
        spec = {"out": RAW, "name": name, "board": f"{BOARDS}/{board_dir(board)}", "hdri": SUNS[sun]["hdri"],
                "sunAzimuth": sun_az(sun, idx), "camera": {"distance": cam[0], "yaw": cam[1], "height": 1.4},
                "resolution": [W, H], "samples": 128, "seed": idx, "frames": todo}
        if "sunElevation" in SUNS[sun]:
            spec["sunElevation"] = SUNS[sun]["sunElevation"]
        if SUNS[sun].get("night"):
            spec["floods"] = floods_for(sun, idx)
            spec["hdriStrength"] = 0.01
        path = f"{RAW}/{name}.spec.json"
        json.dump(spec, open(path, "w"), indent=1)
        t0 = time.time()
        p = subprocess.Popen([BLENDER, "-b", "--factory-startup", "-P", f"{HERE}/scene9.py", "--", path],
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        for line in p.stdout:
            if line.startswith(("RENDERED", "FAILED", "Traceback")) or "Error" in line:
                log.write(line)
                log.flush()
                print(line.rstrip(), flush=True)
        p.wait()
        print(f"SCENE {name} done in {time.time() - t0:.0f} s ({len(todo)} frames)", flush=True)
        log.write(f"SCENE {name} {time.time() - t0:.0f} s {len(todo)} frames\n")


def fit_ellipse(pts):
    """Exact conic through points of a projected circle (as quickdraw.py) -> centre, radii, angle."""
    pts = np.asarray(pts, float)
    x, y = pts[:, 0], pts[:, 1]
    m = np.stack([x * x, x * y, y * y, x, y, np.ones_like(x)], axis=1)
    _, _, vt = np.linalg.svd(m)
    A, B, C, D, E, F = vt[-1]
    den = B * B - 4 * A * C
    cx = (2 * C * D - B * E) / den
    cy = (2 * A * E - B * D) / den
    theta = 0.5 * math.atan2(B, A - C)
    ct, st = math.cos(theta), math.sin(theta)
    f0 = A * cx * cx + B * cx * cy + C * cy * cy + D * cx + E * cy + F
    a1 = A * ct * ct + B * ct * st + C * st * st
    a2 = A * st * st - B * ct * st + C * ct * ct
    r1, r2 = math.sqrt(-f0 / a1), math.sqrt(-f0 / a2)
    angle = math.degrees(theta)
    if r2 > r1:
        r1, r2 = r2, r1
        angle += 90
    angle = (angle + 90) % 180 - 90
    return (cx, cy), (r1, r2), angle


def assemble():
    import post9
    made = 0
    failed = []
    for board, sun, cam, idx in scenes():
        name = f"{board}-{sun}"
        bkey = f"{RAW}/{name}__before.json"
        if not os.path.exists(bkey):
            print("missing before:", name)
            continue
        before_key = json.load(open(bkey))
        before = np.load(f"{RAW}/{name}__before.npy").astype(np.float32)
        _, params = post9.finish(before, np.random.default_rng(idx), encode=False, px=SCALE)
        box = box_round(*board_centre_px(board, sun, cam))
        x0, y0, x1, y1 = box
        M = 24 * SCALE  # margin for the filters

        def develop(lin_box, seed):
            full = before.copy()
            full[y0:y1, x0:x1] = lin_box
            ya, yb, xa, xb = max(0, y0 - M), min(H, y1 + M), max(0, x0 - M), min(W, x1 + M)
            img, _ = post9.finish(full[ya:yb, xa:xb], np.random.default_rng(seed), fixed=params, encode=False, px=SCALE)
            img = img.crop((x0 - xa, y0 - ya, x0 - xa + BOX, y0 - ya + BOX))
            import io
            buf = io.BytesIO()
            img.save(buf, format="JPEG", quality=78, subsampling=2)
            return buf.getvalue()

        before_jpg = develop(before[y0:y1, x0:x1], 10_000 + idx)
        c, radii, ang = fit_ellipse([(x - x0, y - y0) for x, y in before_key["ringEdgesPx"][4]])
        bx, by = before_key["boardCentrePx"]
        sw = before_key["sunWorld"]
        board_key = {"centre": [round(c[0], 2), round(c[1], 2)], "outerRadii": [round(radii[0], 2), round(radii[1], 2)],
                     "angleDeg": round(ang, 3), "bull": [round(bx - x0, 2), round(by - y0, 2)]}
        for kind in KNIVES:
            folder = f"{OUTSET}/{kind}/full/{name}"
            os.makedirs(f"{folder}/throws", exist_ok=True)
            open(f"{folder}/before.jpg", "wb").write(before_jpg)
            ck = f"{RAW}/{name}__{kind}__calib"
            if not os.path.exists(ck + ".npy"):
                failed.append(ck)
                continue
            open(f"{folder}/calib.jpg", "wb").write(develop(np.load(ck + ".npy").astype(np.float32), 20_000 + idx))
            throws = []
            for k in range(PER_SET):
                base = f"{RAW}/{name}__{kind}__{k:03d}"
                if not os.path.exists(base + ".npy"):
                    failed.append(base)
                    continue
                key = json.load(open(base + ".json"))
                t = key["frame"]["throw"]
                kn = key["knives"][0]
                fn = f"throws/{k:03d}.jpg"
                open(f"{folder}/{fn}", "wb").write(develop(np.load(base + ".npy").astype(np.float32),
                                                           30_000 + idx * 100 + k))
                ex, ey = kn["entryPx"]
                ends = kn["cutEndsPx"]
                throws.append({
                    "index": k, "ring": t["ring"], "radiusFrac": t["radiusFrac"], "angleDeg": t["angleDeg"],
                    "pitchDeg": t["pitchDeg"], "yawDeg": t["yawDeg"], "slantDeg": round(math.hypot(t["pitchDeg"], t["yawDeg"]), 1),
                    "sunnySide": t["sunnySide"], "knife": kind, "file": fn,
                    "score": kn["ringByCut"], "ringAtEntry": kn["ringAtEntry"], "lineTouch": kn["lineTouch"],
                    "entry": [round(ex - x0, 2), round(ey - y0, 2)],
                    "cut": [[round(p[0] - x0, 2), round(p[1] - y0, 2)] for p in ends] if ends else None,
                    "footprint": [round(v - o, 1) for v, o in zip(kn["footprintPx"], (x0, y0, x0, y0))] if kn["footprintPx"] else None,
                    "renderSeconds": key["timing"]["renderSeconds"],
                })
                made += 1
            out = {
                "format": "shadow-entry-1", "photoReal": True, "renderer": "blender-cycles", "heldOut": True,
                "framing": "full", "sun": name, "light": sun, "boardStyle": board, "knife": kind,
                "width": BOX, "height": BOX, "appScale": 6.0 * SCALE, "box": box, "frame": [W, H],
                "camera": {"distanceM": cam[0], "yawDeg": cam[1], "hfovDeg": 66.0},
                "sunDirection": None if sun == "overcast" or SUNS[sun].get("night") else [round(sw[0], 4), round(sw[2], 4), round(sw[1], 4)],
                "board": board_key,
                "calibration": {"file": "calib.jpg", "entry": board_key["bull"], "knife": kind},
                "post": params, "throws": throws,
            }
            json.dump(out, open(f"{folder}/key.json", "w"), indent=1)
    print("assembled", made, "throws; missing", len(failed), failed[:5])


if __name__ == "__main__":
    {"render": render, "assemble": assemble}[sys.argv[1]]()
