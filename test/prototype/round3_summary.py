"""PROTOTYPE: the round-3 headline tables (method G3, the round-3 rule) from
shadow_round3_test.dart's CSVs, as compact markdown.
  python round3_summary.py <csv> [<csv> ...]"""
import csv
import sys
from collections import defaultdict

sys.path.insert(0, __import__("os").path.dirname(__file__))
rows = [r for p in sys.argv[1:] for r in csv.DictReader(open(p))]


def slant(r):
    s = abs(int(r["pitch"])) + abs(int(r["yaw"]))
    return "straight" if s == 0 else f"{s}°"


def nigel(r):
    a = int(r["angle"])
    sunny = ("left" in r["sun"] and 135 < a < 225) or ("right" in r["sun"] and (a < 45 or a > 315))
    if not sunny or r["truth"] not in ("3", "4"):
        return None
    if slant(r) == "straight":
        return "straight"
    toward = (int(r["yaw"]) < 0 and "left" in r["sun"]) or (int(r["yaw"]) > 0 and "right" in r["sun"])
    return "to the sun" if toward else "other slant"


def pct(rs, m):
    if not rs:
        return "-"
    return f"{100 * sum(1 for r in rs if r.get(m) and int(r[m]) == int(r['truth'])) / len(rs):.0f}%"


same = [r for r in rows if r["knife"] == r["calib"]]
mixed = [r for r in rows if r["knife"] != r["calib"]]
types = ["steel", "cord", "black"]
suns = ["left", "right", "upper-left", "upper-right", "high", "overcast"]
slants = ["straight", "15°", "30°"]

print("### Same knife type: overall, today's rule → round 3 (full / small)\n")
print("| Knife | Today (A) | Round 2 (G) | Round 3 |")
print("|---|---|---|---|")
for t in types:
    f = [r for r in same if r["knife"] == t and r["framing"] == "full"]
    s = [r for r in same if r["knife"] == t and r["framing"] == "small"]
    print(f"| {t} | {pct(f,'A')} / {pct(s,'A')} | {pct(f,'G')} / {pct(s,'G')} | {pct(f,'G3')} / {pct(s,'G3')} |")

for title, key, vals in [("sun", "sun", suns), ("slant", None, slants)]:
    print(f"\n### Round 3 by {title} (full / small)\n")
    print(f"| {title.capitalize()} | " + " | ".join(types) + " |")
    print("|---|" + "---|" * len(types))
    for v in vals:
        cells = []
        for t in types:
            sel = lambda fr: [r for r in same if r["knife"] == t and r["framing"] == fr and ((r[key] == v) if key else slant(r) == v)]
            cells.append(f"{pct(sel('full'),'G3')} / {pct(sel('small'),'G3')}")
        print(f"| {v} | " + " | ".join(cells) + " |")

print("\n### Nigel's cases, full size: today → round 3\n")
print("| Case | " + " | ".join(types) + " |")
print("|---|" + "---|" * len(types))
for c in ["straight", "to the sun", "other slant"]:
    cells = []
    for t in types:
        rs = [r for r in same if r["knife"] == t and r["framing"] == "full" and nigel(r) == c]
        cells.append(f"{pct(rs,'A')} → {pct(rs,'G3')} (n {len(rs)})")
    print(f"| {c} | " + " | ".join(cells) + " |")

print("\n### Worn vs clean, round 3, full\n")
print("| Knife | Clean | Worn |")
print("|---|---|---|")
for t in types:
    f = [r for r in same if r["knife"] == t and r["framing"] == "full"]
    print(f"| {t} | {pct([r for r in f if r['worn'].lower() != 'true'],'G3')} | {pct([r for r in f if r['worn'].lower() == 'true'],'G3')} |")

if mixed:
    print("\n### Mixed: thrown ← calibration knife, full, round 3\n")
    print("| Thrown ← calib | All | Straight | 30° | Same type |")
    print("|---|---|---|---|---|")
    groups = defaultdict(list)
    for r in mixed:
        groups[(r["knife"], r["calib"])].append(r)
    for (k, c), rs in sorted(groups.items()):
        ref = [r for r in same if r["knife"] == k and r["framing"] == "full"]
        print(f"| {k} ← {c} | {pct(rs,'G3')} | {pct([r for r in rs if slant(r)=='straight'],'G3')} | {pct([r for r in rs if slant(r)=='30°'],'G3')} | {pct(ref,'G3')} |")

# Cells under 95%
print("\n### Cells under 95% (round 3, type × sun × slant × size)\n")
low = []
for t in types:
    for fr in ["full", "small"]:
        for su in suns:
            for sl in slants:
                rs = [r for r in same if r["knife"] == t and r["framing"] == fr and r["sun"] == su and slant(r) == sl]
                if rs:
                    v = 100 * sum(1 for r in rs if r.get("G3") and int(r["G3"]) == int(r["truth"])) / len(rs)
                    if v < 95:
                        low.append((t, fr, su, sl, v))
total = len(types) * 2 * len(suns) * len(slants)
print(f"{len(low)} of {total} cells under 95%.\n")
for t, fr, su, sl, v in sorted(low, key=lambda x: x[4])[:25]:
    print(f"- {t}, {fr}, {su}, {sl}: {v:.0f}%")
