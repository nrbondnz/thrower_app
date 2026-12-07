"""PROTOTYPE: tables from shadow_round3_test.dart's CSVs.
  python round3_table.py <csv> [<csv> ...] [--methods A,B,E,G]"""
import csv
import sys
from collections import defaultdict

args = [a for a in sys.argv[1:] if not a.startswith("--")]
methods = next((a.split("=")[1].split(",") for a in sys.argv[1:] if a.startswith("--methods=")), ["A", "B", "E", "G"])
rows = [r for p in args for r in csv.DictReader(open(p))]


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


groups = defaultdict(list)
for r in rows:
    kind = r["knife"] if r["knife"] == r["calib"] else f"{r['knife']}<-{r['calib']}"
    f = r["framing"]
    groups[(kind, f, "all")].append(r)
    groups[(kind, f, r["sun"])].append(r)
    groups[(kind, f, slant(r))].append(r)
    groups[(kind, f, f"{r['sun']} {slant(r)}")].append(r)
    groups[(kind, f, "worn" if r["worn"].lower() == "true" else "clean")].append(r)
    n = nigel(r)
    if n:
        groups[(kind, f, f"Nigel {n}")].append(r)


def acc(rs, m):
    vals = [r for r in rs if r.get(m, "") != ""] if m else rs
    if not rs or (m and not any(r.get(m) for r in rs)):
        return "-"
    return f"{100 * sum(1 for r in rs if r.get(m) and int(r[m]) == int(r['truth'])) / len(rs):.0f}%"


print("| knife | size | group | n | " + " | ".join(methods) + " |")
print("|---|---|---|---|" + "|".join("---" for _ in methods) + "|")
for (kind, f, g), rs in sorted(groups.items()):
    print(f"| {kind} | {f} | {g} | {len(rs)} | " + " | ".join(acc(rs, m) for m in methods) + " |")
