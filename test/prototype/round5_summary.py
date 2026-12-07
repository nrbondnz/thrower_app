"""PROTOTYPE: round 5 tables from shadow_round5_test.dart's CSVs.
  python round5_summary.py --fit=a,b,c --held=d,e,f [--tilt=g,h] [--logs=x,y] [--best=boardscale@70]"""
import csv
import sys
from collections import defaultdict

arg = {a.split("=")[0][2:]: a.split("=")[1].split(",") for a in sys.argv[1:] if "=" in a}
load = lambda key: [r for p in arg.get(key, []) for r in csv.DictReader(open(p))]
fit, held, tilt = load("fit"), load("held"), load("tilt")
logs = [r for p in arg.get("logs", []) for r in csv.DictReader(open(p))]
TYPES = ["steel", "cord", "black"]
variants = [c[3:] for c in (held or fit)[0] if c.startswith("G3_")]
best = arg.get("best", ["boardscale@70"])[0]


def slant(r):
    m = max(abs(int(r["pitch"])), abs(int(r["yaw"])))
    return "straight" if m == 0 else f"{m}°"


def to_sun(r):
    sun = r["sun"].split("__")[-1]
    s = "left" if "left" in sun else "right" if "right" in sun else None
    a = int(r["angle"])
    if not s or r["truth"] not in ("3", "4"):
        return False
    if not ((s == "left" and 135 < a < 225) or (s == "right" and (a < 45 or a > 315))):
        return False
    y = int(r["yaw"])
    return (y < 0 and s == "left") or (y > 0 and s == "right")


def ok(r, c):
    return r.get(c) not in (None, "") and int(r[c]) == int(r["truth"])


def p(rs, c):
    return f"{100 * sum(ok(r, c) for r in rs) / len(rs):.0f}%" if rs else "-"


def sel(rows, t=None, fr=None, f=lambda r: True):
    return [r for r in rows if (t is None or r["knife"] == t) and (fr is None or r["framing"] == fr) and f(r)]


print("### Round-3 rule by lean variant, full / small\n")
print("| Set | Knife | " + " | ".join(variants) + " |")
print("|---|---|" + "---|" * len(variants))
for name, rows in (("fitted", fit), ("held-out", held)):
    for t in TYPES:
        print(f"| {name} | {t} | " + " | ".join(f"{p(sel(rows,t,'full'),'G3_'+v)} / {p(sel(rows,t,'small'),'G3_'+v)}" for v in variants) + " |")

for name, rows in (("held-out", held), ("fitted", fit)):
    print(f"\n### {name} by sun, full: knife → {best}\n")
    suns = sorted({r["sun"] for r in rows})
    print("| Sun | " + " | ".join(TYPES) + " |")
    print("|---|" + "---|" * len(TYPES))
    for s in suns:
        print(f"| {s} | " + " | ".join(f"{p(sel(rows,t,'full',lambda r: r['sun']==s),'G3_knife')} → {p(sel(rows,t,'full',lambda r: r['sun']==s),'G3_'+best)}" for t in TYPES) + " |")

print(f"\n### Held-out by slant, full: knife → {best}\n")
print("| Slant | " + " | ".join(TYPES) + " |")
print("|---|" + "---|" * len(TYPES))
for v in sorted({slant(r) for r in held}, key=lambda x: -1 if x == "straight" else int(x[:-1])):
    print(f"| {v} | " + " | ".join(f"{p(sel(held,t,'full',lambda r: slant(r)==v),'G3_knife')} → {p(sel(held,t,'full',lambda r: slant(r)==v),'G3_'+best)}" for t in TYPES) + " |")

if logs:
    print("\n### Calibration knife vs board direction (sets where they disagree > AGREE)\n")
    g = defaultdict(list)
    for r in logs:
        g[r["variant"]].append(r)
    for v, rs in g.items():
        dis = [r for r in rs if r["agree"] == "false"]
        tilts = sorted(float(r["tiltDeg"]) for r in rs)
        print(f"- {v}: {len(dis)} of {len(rs)} sets disagree; fitted tilt {tilts[0]:.1f}–{tilts[-1]:.1f}°; "
              f"disagreeing: {', '.join(sorted({r['knife']+' '+r['framing']+' '+r['sun']+' ('+str(round(float(r['knifeVsBoardDeg'])))+'°)' for r in dis}))}")

print(f"\n### Slanting toward the sun, full: G3 → G5 on {best} (n)\n")
print("| Knife | Fitted | Held-out |")
print("|---|---|---|")
for t in TYPES:
    a, b = sel(fit, t, "full", to_sun), sel(held, t, "full", to_sun)
    print(f"| {t} | {p(a,'G3_'+best)} → {p(a,'G5_'+best)} ({len(a)}) | {p(b,'G3_'+best)} → {p(b,'G5_'+best)} ({len(b)}) |")
worst = []
for name, rows in (("fitted", fit), ("held-out", held)):
    for t in TYPES:
        for fr in ("full", "small"):
            groups = defaultdict(list)
            for r in sel(rows, t, fr):
                groups["all"].append(r)
                for k in (r["sun"], slant(r), f"{r['sun']} {slant(r)}"):
                    groups[k].append(r)
            for k, rs in groups.items():
                if len(rs) < 20:
                    continue
                d = (sum(ok(r, "G5_" + best) for r in rs) - sum(ok(r, "G3_" + best) for r in rs)) * 100 / len(rs)
                if d < -1:
                    worst.append((d, name, t, fr, k, len(rs)))
print(f"\n{len(worst)} groups (n ≥ 20) where G5 is more than 1 point below G3 on {best}:")
for d, *rest in sorted(worst)[:10]:
    print(f"- {rest[0]}, {rest[1]}, {rest[2]}, {rest[3]} (n {rest[4]}): {d:+.1f}")
print("\n### G3 → G5 overall on " + best + " (full / small)\n")
for name, rows in (("fitted", fit), ("held-out", held)):
    print(f"- {name}: " + "; ".join(f"{t} " + " / ".join(f"{p(sel(rows,t,fr),'G3_'+best)} → {p(sel(rows,t,fr),'G5_'+best)}" for fr in ("full", "small")) for t in TYPES))

if tilt:
    print("\n### Tilted board, full (cord + black, 3 suns, 120 throws per set)\n")
    print("| Tilt | " + " | ".join(variants) + " |")
    print("|---|" + "---|" * len(variants))
    tilts = sorted({r["sun"].split("__")[0] for r in tilt})
    for tl in tilts:
        rs = [r for r in tilt if r["sun"].startswith(tl + "__")]
        print(f"| {tl} | " + " | ".join(p(rs, "G3_" + v) for v in variants) + " |")
    print(f"| all | " + " | ".join(p(tilt, "G3_" + v) for v in variants) + " |")
