"""PROTOTYPE (ticket 15; story-checkpoint-learned-scoring, Task 3): the app's test fixture for
PerspectiveRings (lib/vision/perspective_rings.dart), from ringmap.py on 16 photo-real scenes.
  python make_ringmap_fixture.py <app repo>/test/fixtures/learned/ringmap_expected.json
Scenes from SIM_OUT, as learned_entry.py."""
import sys, glob, json, math
import numpy as np
from ringmap import ringmap_for_key
from learned_entry import nearest_line, OUT
REACH = 0.012
sets = []
picks = [("photoreal9_b3", 4), ("photoreal9_b3_4k", 4), ("photoreal9_b21_4k", 3), ("photoreal9_b3_4k_cam2y45", 3), ("photoreal9_b3_4k_cam3.5y45", 2)]
for batch, nsets in picks:
    files = sorted(glob.glob(f"{OUT}/{batch}/*/full/*/key.json"))
    step = max(1, len(files) // nsets)
    for kf in files[::step][:nsets]:
        key = json.load(open(kf)); b = key["board"]
        rm = ringmap_for_key(key, 70)
        fw, fh = key.get("frame", [1920, 1080])
        throws = []
        # all line-touch throws plus the first few others
        chosen = [t for t in key["throws"] if t.get("lineTouch")][:6] + [t for t in key["throws"] if not t.get("lineTouch")][:6]
        for t in chosen:
            a, e = t["cut"]
            rmin, bnd, pt = nearest_line(rm, a, e)
            throws.append({"cut": t["cut"], "score": t["score"],
                           "radius": [float(v) for v in rm.radius(np.array([a[0], e[0]]), np.array([a[1], e[1]]))],
                           "scoreCut": rm.score_cut(a, e), "scoreCutReach": rm.score_cut(a, e, reach=REACH),
                           "nearestRadius": rmin, "nearestLine": bnd, "nearestPoint": list(pt)})
        sets.append({"name": kf.replace("\\", "/").split("/out/")[1].replace("/key.json", ""),
                     "frame": [fw, fh], "box": key["box"][:2], "hfovDeg": 70,
                     "centre": b["centre"], "radii": b["outerRadii"], "angleDeg": b["angleDeg"], "bull": b["bull"],
                     "focal": rm.f, "principal": list(rm.p), "normal": list(rm.n), "planeCentre": list(rm.c), "R": rm.R,
                     "throws": throws})
json.dump({"source": "ringmap.py (prototype/scoring-check), hfov 70, reach 0.012", "sets": sets},
          open(sys.argv[1], "w"), indent=1)
print(len(sets), sum(len(s["throws"]) for s in sets), sum(t["scoreCutReach"] == t["score"] for s in sets for t in s["throws"]))
