"""PROTOTYPE (reset plan ticket 15, round 9): summary of photoreal_round9_test.dart CSVs.

  python test/prototype/round9_summary.py a.csv [b.csv ...]

Exact %, too high, too low for Today's and the New rule, by knife, light, board,
slant, sunny side, knife x light, knife x slant, and the New rule's step.
"""
import csv, sys, collections
rows = [r for p in sys.argv[1:] for r in csv.DictReader(open(p))]
def stat(rs, k):
    n = len(rs); ex = hi = lo = none = 0
    for r in rs:
        v = r[k]
        if v == '': none += 1; continue
        d = int(v) - int(r['truth'])
        ex += d == 0; hi += d > 0; lo += d < 0
    return n, ex, hi, lo, none
def line(label, rs):
    n, *_ = stat(rs, 'today')
    out = f"{label:<28} n={n:3d}"
    for k in ('today', 'new'):
        n, ex, hi, lo, no = stat(rs, k)
        out += f" | {k:5s} exact {100*ex/n:5.1f}%  high {hi:3d} low {lo:3d} none {no:2d}"
    print(out)
line('ALL', rows)
for key in ('knife', 'light', 'board'):
    print()
    for v in sorted({r[key] for r in rows}): line(f'{key}={v}', [r for r in rows if r[key] == v])
print()
def sl(r):
    s = float(r['slant']); return 'straight' if s == 0 else ('15-25' if s <= 25 else '30-50')
for v in ('straight', '15-25', '30-50'): line(f'slant={v}', [r for r in rows if sl(r) == v])
print()
for v in ('true', 'false'): line(f'sunnySide={v}', [r for r in rows if r['sunny'] == v])
print()
for kn in ('steel','cord','black'):
    for li in ('sun','high','low','overcast'):
        line(f'{kn} x {li}', [r for r in rows if r['knife']==kn and r['light']==li])
print()
for kn in ('steel','cord','black'):
    for v in ('straight','15-25','30-50'):
        line(f'{kn} x {v}', [r for r in rows if r['knife']==kn and sl(r)==v])
print('\nNew rule by step:')
c = collections.Counter(r['step'] for r in rows)
for s, n in c.most_common():
    rs = [r for r in rows if r['step'] == s]; _, ex, hi, lo, no = stat(rs, 'new')
    print(f"  {s:<20} n={n:3d} exact {100*ex/n:5.1f}% high {hi} low {lo}")
import statistics
for k in ('todayErrPx','newErrPx'):
    v=[float(r[k]) for r in rows if r[k]]; print(k,'median',round(statistics.median(v),1),'p90',round(sorted(v)[int(.9*len(v))],1))
