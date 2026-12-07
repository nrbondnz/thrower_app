"""Round 7: weigh the cues on the fitted set, test on held-out.

python votes.py [--fr=full|small|both]
"""
import csv, glob, sys, collections
import numpy as np

S = __import__('os').environ.get('R7_CSV_DIR', 'C:/Users/nigel/AppData/Local/Temp/claude/s/495375309291/scratchpad/r7/')
CUES = ['vLean', 'vContact', 'vContactK', 'vShadowDir', 'vAdjacent', 'vBend', 'vMeet', 'vColour', 'vSteel', 'vWidth', 'vRays']


def load(nm):
    rows = []
    for p in sorted(glob.glob(S + f'{__import__("os").environ.get("R7PRE","f")}_{nm}_*.csv')):
        rows += list(csv.DictReader(open(p)))
    return rows


fit, held = load('fit'), load('held')
fl = lambda r, k: float(r[k]) if r.get(k, '') not in ('', None) else 0.0
ok = lambda r, s: s != '' and s is not None and int(s) == int(r['truth'])


def X(rows, cues):
    return np.array([[fl(r, c) for c in cues] for r in rows])


def train(rows, cues, l2=1.0):
    """Logistic regression for 'end a is the entry' on slanted knives."""
    rs = [r for r in rows if r['len'] and r['straight'] == '0' and min(fl(r, 'dTa'), fl(r, 'dTb')) < 0.35 * fl(r, 'len') + 3]
    x = X(rs, cues)
    y = np.array([1.0 if fl(r, 'dTa') < fl(r, 'dTb') else 0.0 for r in rs])
    sd = x.std(0) + 1e-9
    xs = x / sd
    wv = np.zeros(len(cues))
    for _ in range(3000):
        z = xs @ wv
        p = 1 / (1 + np.exp(-z))
        g = xs.T @ (p - y) / len(y) + l2 * wv / len(y)
        wv -= 0.5 * g
    return wv / sd


def decide(r, cues, wv, R=None, use_bend=True, use_meet=True, use_colour=False, straight_votes=False, bend_range=(20, 160)):
    """The point round 7 picks, and which step picked it."""
    if not r['len']:
        return r['r6'], 'none'
    straight = r['straight'] == '1'
    if straight and not straight_votes:
        return r['sF'], 'straight'
    s = sum(w * fl(r, c) for c, w in zip(cues, wv))
    end = 'a' if s > 0 else 'b'
    reach = (R or 0.5) * fl(r, 'ringPx')
    bend = fl(r, 'bend') if r['bend'] else None
    clear = bend is not None and bend_range[0] <= bend <= bend_range[1]
    if use_bend and clear and fl(r, 'dJ' + end) <= reach:
        return r['sJ'], 'bend'
    if use_meet and r['sM'] and fl(r, 'dM' + end) <= reach:
        return r['sM'], 'meet'
    if use_colour and not clear and r['sC'] and fl(r, 'dC' + end) <= reach:
        return r['sC'], 'colour'
    return r['s' + end.upper()], 'end'


def acc(rows, f):
    return 100 * sum(ok(r, f(r)) for r in rows) / len(rows)


def table(rows, f, label):
    g = collections.defaultdict(list)
    for r in rows:
        g[(r['framing'], r['knife'])].append(r)
    return label + ' ' + ' '.join(f"{k[0][0]}{k[1][:2]} {acc(v, f):.1f}" for k, v in sorted(g.items()))


if __name__ == '__main__':
    print(table(fit, lambda r: r['r5'], 'fit  r5'))
    print(table(fit, lambda r: r['r6'], 'fit  r6'))
    print(table(held, lambda r: r['r5'], 'held r5'))
    print(table(held, lambda r: r['r6'], 'held r6'))
    # Each cue alone: share of slanted throws it votes on, and how often its end is right.
    rs = [r for r in held + fit if r['len'] and r['straight'] == '0']
    for c in CUES:
        v = [r for r in rs if abs(fl(r, c)) > 1e-6]
        right = sum((fl(r, c) > 0) == (fl(r, 'dTa') < fl(r, 'dTb')) for r in v)
        print(f'  {c:11s} votes {100*len(v)/len(rs):5.1f}%  right {100*right/max(1,len(v)):5.1f}%')
