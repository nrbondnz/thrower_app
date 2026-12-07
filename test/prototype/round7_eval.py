from round7_votes import *
import numpy as np
def worst(rows, f, base='r6'):
    """knife/board/sun sets, and Nigel's cases, against round 6."""
    g=collections.defaultdict(list)
    for r in rows: g[(r['knife'],r['framing'],r['sun'])].append(r)
    out=[]
    for k,v in g.items():
        d=(sum(ok(r,f(r)) for r in v)-sum(ok(r,r[base]) for r in v))*100/len(v)
        out.append((round(d,1),k))
    return sorted(out)
def nigel(r):
    s='left' if 'left' in r['sun'] else 'right' if 'right' in r['sun'] else None
    a=int(r['angle'])
    if not s or r['truth'] not in('3','4'): return None
    if not ((s=='left' and 135<a<225) or (s=='right' and (a<45 or a>315))): return None
    if r['pitch']=='0' and r['yaw']=='0': return 'straight'
    y=int(r['yaw']); return 'to-sun' if (y<0 and s=='left') or (y>0 and s=='right') else None
def nigel_table(rows,f,base='r6'):
    g=collections.defaultdict(list)
    for r in rows:
        n=nigel(r)
        if n: g[(r['framing'],r['knife'],n)].append(r)
    return {k:(round(100*sum(ok(r,r[base]) for r in v)/len(v)),round(100*sum(ok(r,f(r)) for r in v)/len(v)),len(v)) for k,v in sorted(g.items())}
def make(cs, wv, lo=20, hi=140, straight_bend=True, reach=0.5, use_meet=True):
    def f(r):
        if not r['len']: return r['r6']
        bend=fl(r,'bend') if r['bend'] else None
        clear=bend is not None and lo<=bend<=hi
        if r['straight']=='1':
            return r['sJ'] if (straight_bend and clear) else r['sF']
        s=sum(w*fl(r,c) for c,w in zip(cs,wv)); end='a' if s>0 else 'b'
        R=reach*fl(r,'ringPx')
        if clear and fl(r,'dJ'+end)<=R: return r['sJ']
        if use_meet and r['sM'] and fl(r,'dM'+end)<=R: return r['sM']
        return r['s'+end.upper()]
    return f
