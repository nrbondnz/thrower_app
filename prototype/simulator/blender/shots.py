"""PROTOTYPE (round 9): the look-check shots, rendered and finished.

  python shots.py [--only name,...]

Nine frames: each knife type (steel, cord, black) in three lights
(the sunny-side slant in a clear afternoon sun, a high sun, overcast), one
knife a frame. Boards: Mark's stencilled style (sun and overcast) and the
IKTHOF style (high sun). Writes out/r9/shots/<name>.npy/.json/.jpg.
"""
from __future__ import annotations

import json
import math
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
SIM = os.path.dirname(HERE)
OUT = f"{SIM}/out/r9/shots"
BOARDS = f"{SIM}/out/r9/boards"
BLENDER = os.environ.get("BLENDER", "C:/dev/tools/blender/blender-5.2.5-windows-x64/blender.exe")
sys.path.insert(0, HERE)
import post9  # noqa: E402

LIGHTS = {
    # board, hdri, sun azimuth from the board (deg, + = right), new elevation, camera yaw
    "sun": dict(board="marks_1", hdri="qwantani_afternoon", sunAzimuth=38, camera_yaw=10),
    "high": dict(board="ikthof_2", hdri="qwantani_noon", sunAzimuth=25, sunElevation=68, camera_yaw=-8),
    "overcast": dict(board="marks_1", hdri="kloofendal_overcast", sunAzimuth=30, camera_yaw=10),
}
# knife: (fraction of target radius, angle on the face deg (0 = right, 90 = up),
#         pitch, toward, roll, depth)
THROWS = {
    ("steel", "sun"): (0.58, 15, 30, 15, 20, 0.028),
    ("steel", "high"): (0.50, 200, 20, 90, -30, 0.03),
    ("steel", "overcast"): (0.62, -30, 30, 60, 15, 0.028),
    ("cord", "sun"): (0.45, 30, 30, 30, -10, 0.025),
    ("cord", "high"): (0.75, 150, 15, 270, 40, 0.025),
    ("cord", "overcast"): (0.58, -60, 30, 20, 0, 0.025),
    ("black", "sun"): (0.66, 5, 30, 0, 10, 0.032),
    ("black", "high"): (0.30, 120, 25, 45, -20, 0.032),
    ("black", "overcast"): (0.90, 210, 30, 200, 30, 0.032),
}


def spec_for(kind, light, samples=128):
    L = LIGHTS[light]
    board = json.load(open(f"{BOARDS}/{L['board']}/board.json"))
    frac, ang, pitch, toward, roll, depth = THROWS[(kind, light)]
    r = frac * board["targetRadiusMetres"]
    s = {
        "out": OUT, "name": f"{kind}_{light}", "board": f"{BOARDS}/{L['board']}",
        "hdri": L["hdri"], "sunAzimuth": L["sunAzimuth"],
        "camera": {"distance": 3.0, "yaw": L["camera_yaw"], "height": 1.4},
        "resolution": [1920, 1080], "samples": samples, "seed": list(THROWS).index((kind, light)),
        "knives": [{"type": kind, "u": r * math.cos(math.radians(ang)), "v": r * math.sin(math.radians(ang)),
                    "pitch": pitch, "toward": toward, "roll": roll, "depth": depth}],
    }
    if "sunElevation" in L:
        s["sunElevation"] = L["sunElevation"]
    return s


def main():
    os.makedirs(OUT, exist_ok=True)
    only = None
    if "--only" in sys.argv:
        only = set(sys.argv[sys.argv.index("--only") + 1].split(","))
    times = {}
    for kind in ("steel", "cord", "black"):
        for light in LIGHTS:
            name = f"{kind}_{light}"
            if only and name not in only:
                continue
            spec = spec_for(kind, light)
            path = f"{OUT}/{name}.spec.json"
            json.dump(spec, open(path, "w"), indent=1)
            t = time.time()
            r = subprocess.run([BLENDER, "-b", "--factory-startup", "-P", f"{HERE}/scene9.py", "--", path],
                               capture_output=True, text=True)
            if "RENDERED" not in r.stdout:
                print(r.stdout[-3000:], r.stderr[-3000:])
                sys.exit(f"render failed: {name}")
            info = post9.finish_file(f"{OUT}/{name}.npy", f"{OUT}/{name}.jpg", seed=len(times))
            key = json.load(open(f"{OUT}/{name}.json"))
            times[name] = {"wall": round(time.time() - t, 1), **key["timing"]}
            k = key["knives"][0]
            print(name, times[name], "ring entry", k["ringAtEntry"], "cut", k["ringByCut"], info["gain"], flush=True)
    json.dump(times, open(f"{OUT}/timing.json", "w"), indent=1)


if __name__ == "__main__":
    main()
