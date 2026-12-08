# PROTOTYPE (reset plan ticket 15, round 9): put the photo-real Blender scenes
# (photoreal9.py assemble: out/photoreal9 and out/photoreal9_b2) into the
# Scoring check's assets, beside the simple scenes.
#
#   python test/prototype/photoreal_assets.py <simulator out dir>
#
# The frames are copied byte for byte (the JPEGs the round 9 harness scored, so
# nothing is lost or re-compressed). Each set becomes
# assets/simulation/scoring-check/photoreal-b<batch>-<knife>-<board>-<light>/,
# its sets are added to index.json ("scenes": "photoreal"; earlier photo-real
# sets are replaced), the expected scores come from the round 9 CSVs
# (test/prototype/scoring_check_expected.json), and the pubspec asset lines are
# printed.
import csv
import json
import os
import shutil
import sys

ROOT = "assets/simulation/scoring-check"
EXPECTED = "test/prototype/scoring_check_expected.json"
BATCHES = {1: ("photoreal9", "test/prototype/photoreal_round9_2026-12-08.csv"),
           2: ("photoreal9_b2", "test/prototype/photoreal_round9_b2_2026-12-08.csv")}


def main(out_dir):
    index = json.load(open(f"{ROOT}/index.json"))
    expected = json.load(open(EXPECTED))
    for s in [s for s in index["sets"] if s.get("scenes") == "photoreal"]:
        shutil.rmtree(f"{ROOT}/{s['id']}", ignore_errors=True)
    index["sets"] = [s for s in index["sets"] if s.get("scenes") != "photoreal"]
    expected = {k: v for k, v in expected.items() if not k.startswith("photoreal-")}
    ids = []
    for batch, (folder, csv_path) in BATCHES.items():
        rows = {(r["knife"], r["set"], int(r["index"])): r for r in csv.DictReader(open(csv_path))}
        for knife in ("steel", "cord", "black"):
            base = f"{out_dir}/{folder}/{knife}/full"
            for name in sorted(os.listdir(base)):
                src = f"{base}/{name}"
                key = json.load(open(f"{src}/key.json"))
                sid = f"photoreal-b{batch}-{knife}-{key['boardStyle']}-{key['light']}"
                dst = f"{ROOT}/{sid}"
                os.makedirs(dst, exist_ok=True)
                shutil.copyfile(f"{src}/before.jpg", f"{dst}/before.jpg")
                shutil.copyfile(f"{src}/calib.jpg", f"{dst}/calib.jpg")
                throws = []
                for t in key["throws"]:
                    file = f"t{t['index']:03d}.jpg"
                    shutil.copyfile(f"{src}/{t['file']}", f"{dst}/{file}")
                    throws.append({"file": file, "index": t["index"], "ring": t["ring"], "angleDeg": t["angleDeg"],
                                   "pitchDeg": t["pitchDeg"], "yawDeg": t["yawDeg"], "truth": t["score"],
                                   "entry": t["entry"], "case": None})
                    r = rows[(knife, key["sun"], t["index"])]
                    expected[f"{sid}/{t['index']}"] = {"today": r["today"], "new": r["new"]}
                index["sets"].append({
                    "id": sid, "set": "held-out", "scenes": "photoreal", "knife": knife, "sun": key["light"],
                    "boardStyle": key["boardStyle"], "batch": batch, "framing": key["framing"],
                    "width": key["width"], "height": key["height"], "appScale": key["appScale"],
                    "board": key["board"], "before": "before.jpg", "calib": "calib.jpg", "throws": throws})
                ids.append(sid)
    json.dump(index, open(f"{ROOT}/index.json", "w"), indent=1)
    json.dump(expected, open(EXPECTED, "w"), indent=1)
    print(f"{len(ids)} photo-real sets")
    for sid in ids:
        print(f"    - path: {ROOT}/{sid}/\n      flavors:\n        - beta")


if __name__ == "__main__":
    main(sys.argv[1])
