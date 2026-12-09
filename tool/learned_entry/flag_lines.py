"""PROTOTYPE (ticket 15, round 12; backlog #25): if the app flags line calls for a check, how many
throws does it flag, and how often is it right on the rest?
  python flag_lines.py r12b_b34.csv r12b_b22.csv
Reads eval CSVs with the "margin" column (board radii from the cut's decision to the nearest line)."""
import csv
import sys

for path in sys.argv[1:]:
    rows = list(csv.DictReader(open(path)))
    n = len(rows)
    print(f"{path}: {n} throws, {100 * sum(r['truth'] == r['learned'] for r in rows) / n:.1f}% with no flag")
    for d in (0.005, 0.01, 0.015, 0.02, 0.03, 0.04):
        kept = [r for r in rows if float(r["margin"]) >= d]
        ok = sum(r["truth"] == r["learned"] for r in kept)
        print(f"  flag within {d:.3f} (~{d * 100:.1f} px at 1080p): flagged {100 * (n - len(kept)) / n:4.1f}%, "
              f"the rest {100 * ok / max(len(kept), 1):.1f}% right ({len(kept) - ok} wrong of {len(kept)})")
