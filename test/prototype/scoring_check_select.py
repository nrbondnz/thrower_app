"""PROTOTYPE: picks the Scoring check's throws (reset plan ticket 15) from the
fitted (shadow_entry3) and held-out (shadow_entry4) scenes, and the harness's
own answers for them (for the match test).
  python scoring_check_select.py <out.json>"""
import csv, json, os, random, sys

OUT = "C:/dev/flutter_projs/thrower_app-simulator-prototype/prototype/simulator/out"
HERE = os.path.dirname(os.path.abspath(__file__))
FULL = {"fitted": ["left", "right", "high", "overcast"], "held-out": ["low-left", "mid-right", "steep-left", "dull"]}
SMALL = {"fitted": ["left", "right"], "held-out": ["mid-right", "steep-left"]}
KNIVES = ["steel", "cord", "black"]


def nigel(t, sun):
    s = "left" if "left" in sun else "right" if "right" in sun else None
    a = t["angleDeg"] % 360
    if not s or t["score"] not in (3, 4):
        return None
    if not ((s == "left" and 135 < a < 225) or (s == "right" and (a < 45 or a > 315))):
        return None
    if t["pitchDeg"] == 0 and t["yawDeg"] == 0:
        return "straight"
    if (t["yawDeg"] < 0 and s == "left") or (t["yawDeg"] > 0 and s == "right"):
        return "to the sun"
    return None


# Harness answers: today's rule (A) from rounds 3/4, the new rule (G3 under lean b) from round 5.
ans = {}
for path, which in [("shadow_round3_results_2026-12-08.csv", "fitted"), ("shadow_round4_heldout_2026-12-08.csv", "held-out")]:
    for r in csv.DictReader(open(os.path.join(HERE, path))):
        if r["knife"] == r["calib"]:
            ans.setdefault((which, r["knife"], r["framing"], r["sun"], int(r["index"])), {})["today"] = r["A"]
for path, which in [("shadow_round5_fitted_2026-12-08.csv", "fitted"), ("shadow_round5_heldout_2026-12-08.csv", "held-out")]:
    for r in csv.DictReader(open(os.path.join(HERE, path))):
        ans.setdefault((which, r["knife"], r["framing"], r["sun"], int(r["index"])), {})["new"] = r["G3_boardscale@70"]

rng = random.Random(2026)
sets = []
for framing, table, per in (("full", FULL, 6), ("small", SMALL, 12)):
    for which, suns in table.items():
        root = os.path.join(OUT, "shadow_entry3" if which == "fitted" else "shadow_entry4")
        for knife in KNIVES:
            for sun in suns:
                folder = os.path.join(root, knife, framing, sun)
                key = json.load(open(os.path.join(folder, "key.json")))
                throws = key["throws"]
                cases = [t for t in throws if nigel(t, sun)]
                rng.shuffle(cases)
                pick = cases[: per // 2]
                rest = [t for t in throws if t not in pick]
                rng.shuffle(rest)
                pick += rest[: per - len(pick)]
                pick.sort(key=lambda t: t["index"])
                sets.append({"id": f"{which}-{knife}-{framing}-{sun}", "set": which, "folder": folder,
                             "knife": knife, "sun": sun, "framing": framing,
                             "throws": [{**t, "case": nigel(t, sun),
                                         "harness": ans.get((which, knife, framing, sun, t["index"]), {})} for t in pick]})
json.dump(sets, open(sys.argv[1], "w"), indent=1)
n = sum(len(s["throws"]) for s in sets)
print(len(sets), "sets,", n, "throws,", sum(1 for s in sets for t in s["throws"] if t["case"]), "Nigel cases,",
      sum(1 for s in sets for t in s["throws"] if set(t["harness"]) != {"today", "new"}), "missing harness answers")
