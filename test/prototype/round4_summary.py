"""PROTOTYPE: round 4 tables: fitted (round-3 scenes) vs held-out (shadow_entry4)
for the round-3 rule (G3) and the candidate fix (G4).
  python round4_summary.py --fit=a.csv,b.csv --held=c.csv,d.csv"""
import csv
import sys

arg = {a.split("=")[0][2:]: a.split("=")[1].split(",") for a in sys.argv[1:] if "=" in a}
fit = [r for p in arg["fit"] for r in csv.DictReader(open(p)) if r["knife"] == r["calib"]]
held = [r for p in arg["held"] for r in csv.DictReader(open(p)) if r["knife"] == r["calib"]]
TYPES = ["steel", "cord", "black"]
C = arg.get("cand", ["G4"])[0]


def slant(r):
    m = max(abs(int(r["pitch"])), abs(int(r["yaw"])))
    return "straight" if m == 0 else f"{m}°"


def side(r):
    return "left" if "left" in r["sun"] else "right" if "right" in r["sun"] else None


def to_sun(r):
    """Nigel's case: in 3 or 4 on the sun's side, yawed toward the sun."""
    s, a = side(r), int(r["angle"])
    if not s or r["truth"] not in ("3", "4"):
        return False
    if not ((s == "left" and 135 < a < 225) or (s == "right" and (a < 45 or a > 315))):
        return False
    y = int(r["yaw"])
    return (y < 0 and s == "left") or (y > 0 and s == "right")


def p(rs, m):
    if not rs:
        return "-"
    return f"{100 * sum(1 for r in rs if r.get(m) and int(r[m]) == int(r['truth'])) / len(rs):.0f}%"


def sel(rows, t, fr, f=lambda r: True):
    return [r for r in rows if r["knife"] == t and r["framing"] == fr and f(r)]


print("### Round-3 rule, fitted vs held-out (full / small)\n")
print("| Knife | Fitted | Held-out |")
print("|---|---|---|")
for t in TYPES:
    print(f"| {t} | {p(sel(fit,t,'full'),'G3')} / {p(sel(fit,t,'small'),'G3')} | "
          f"{p(sel(held,t,'full'),'G3')} / {p(sel(held,t,'small'),'G3')} |")

print("\n### Held-out by sun, full, round-3 rule\n")
suns = sorted({r["sun"] for r in held})
print("| Sun | " + " | ".join(TYPES) + " |")
print("|---|" + "---|" * len(TYPES))
for s in suns:
    print(f"| {s} | " + " | ".join(p(sel(held, t, 'full', lambda r: r['sun'] == s), 'G3') for t in TYPES) + " |")

print("\n### Held-out by slant, full, round-3 rule\n")
sl = sorted({slant(r) for r in held}, key=lambda x: -1 if x == "straight" else int(x[:-1]))
print("| Slant | " + " | ".join(TYPES) + " |")
print("|---|" + "---|" * len(TYPES))
for v in sl:
    print(f"| {v} | " + " | ".join(p(sel(held, t, 'full', lambda r: slant(r) == v), 'G3') for t in TYPES) + " |")

print("\n### Held-out by contact-shadow strength, full, round-3 rule\n")
bands = [("0.5-0.7x", 0.5, 0.7), ("0.7-1.4x", 0.7, 1.4), ("1.4-2x", 1.4, 2.01)]
print("| Contact | " + " | ".join(TYPES) + " |")
print("|---|" + "---|" * len(TYPES))
for name, lo, hi in bands:
    print(f"| {name} | " + " | ".join(p(sel(held, t, 'full', lambda r: r.get('contact') and lo <= float(r['contact']) < hi), 'G3') for t in TYPES) + " |")

print(f"\n### Slanting toward the sun, full: G3 → {C} (n)\n")
print("| Knife | Fitted | Held-out |")
print("|---|---|---|")
for t in TYPES:
    a, b = sel(fit, t, "full", to_sun), sel(held, t, "full", to_sun)
    print(f"| {t} | {p(a,'G3')} → {p(a,C)} ({len(a)}) | {p(b,'G3')} → {p(b,C)} ({len(b)}) |")

print(f"\n### G3 → {C} overall (full / small)\n")
print("| Knife | Fitted | Held-out |")
print("|---|---|---|")
for t in TYPES:
    cells = []
    for rows in (fit, held):
        cells.append(" / ".join(f"{p(sel(rows,t,fr),'G3')} → {p(sel(rows,t,fr),C)}" for fr in ("full", "small")))
    print(f"| {t} | " + " | ".join(cells) + " |")

print(f"\n### Groups where {C} is more than 1 point below G3\n")
worst = []
for name, rows in (("fitted", fit), ("held-out", held)):
    for t in TYPES:
        for fr in ("full", "small"):
            groups = {}
            for r in sel(rows, t, fr):
                for g in (r["sun"], slant(r), f"{r['sun']} {slant(r)}"):
                    groups.setdefault(g, []).append(r)
            for g, rs in groups.items():
                if len(rs) < 20:
                    continue
                d = (sum(1 for r in rs if r[C] and int(r[C]) == int(r["truth"])) -
                     sum(1 for r in rs if r["G3"] and int(r["G3"]) == int(r["truth"]))) * 100 / len(rs)
                if d < -1:
                    worst.append((d, name, t, fr, g, len(rs)))
for d, *rest in sorted(worst)[:20]:
    print(f"- {rest[0]}, {rest[1]}, {rest[2]}, {rest[3]} (n {rest[4]}): {d:+.1f}")
print(f"\n{len(worst)} groups (n ≥ 20) where {C} is more than 1 point below G3.")
