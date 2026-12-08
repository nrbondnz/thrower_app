"""PROTOTYPE (ticket 15, round 10): a learned entry finder.

Two small networks, trained on the photo-real scenes' answer keys:
  A (coarse): the whole 480 px board crop, downsampled 4x, empty board and
    throw side by side (and their difference) -> a heatmap of the entry.
  B (fine): a 96 px full-resolution window round A's answer -> the two ends of
    the blade's cut at the board's surface.
The score is the cut line against perspective-correct rings (ringmap.py), with
the higher-ring rule.

Reads only the scene folders' files (before.jpg, throws/*.jpg, key.json): no
simulator code. Batch 2 is the held-out test and is never trained on.

  python learned_entry.py train --train photoreal9 --val-sets 4 --out models/r10
  python learned_entry.py eval --model models/r10 --test photoreal9_b2
"""
import argparse
import glob
import json
import math
import os
import random
import time

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F
from PIL import Image

from ringmap import ringmap_for_key

OUT = os.environ.get("SIM_OUT", "C:/dev/flutter_projs/thrower_app-simulator-prototype/prototype/simulator/out")
torch.set_num_threads(int(os.environ.get("THREADS", "4")))
COARSE = 4  # A's downsampling
WIN = 96  # B's window (full resolution)


def load(name):
    """Every throw of a batch folder: (set id, before, after, key, throw)."""
    sets = []
    for kf in sorted(glob.glob(f"{OUT}/{name}/*/full/*/key.json")):
        folder = os.path.dirname(kf)
        key = json.load(open(kf))
        before = np.asarray(Image.open(f"{folder}/before.jpg").convert("RGB"))
        throws = []
        for t in key["throws"]:
            after = np.asarray(Image.open(f"{folder}/{t['file']}").convert("RGB"))
            throws.append((after, t))
        sets.append((f"{name}/{key['knife']}-{key['sun']}", before, key, throws))
    return sets


def inputs(before, after):
    b = before.astype(np.float32) / 255.0
    a = after.astype(np.float32) / 255.0
    return np.concatenate([b, a, a - b], -1).transpose(2, 0, 1)  # 9 x H x W


# --- symmetries: the 8 flips and quarter turns of a square picture, with points.
def sym_img(x, k):
    """x: C x H x W."""
    if k & 4:
        x = x[:, :, ::-1]
    return np.rot90(x, k & 3, axes=(1, 2))


def sym_pt(p, k, size):
    x, y = p
    if k & 4:
        x = size - 1 - x
    for _ in range(k & 3):  # np.rot90 counter-clockwise: (x, y) -> (y, size-1-x)
        x, y = y, size - 1 - x
    return x, y


def unsym_pt(p, k, size):
    x, y = p
    for _ in range(k & 3):
        x, y = size - 1 - y, x
    if k & 4:
        x = size - 1 - x
    return x, y


def jitter(x, rng):
    """Brightness and contrast, the same on both frames (one exposure per set)."""
    g = rng.uniform(0.8, 1.2)
    o = rng.uniform(-0.06, 0.06)
    x = x.copy()
    x[:6] = np.clip(x[:6] * g + o, 0, 1)
    x[6:] = x[3:6] - x[0:3]
    return x


class Net(nn.Module):
    """A small encoder-decoder; out_ch heatmaps at 1/stride of the input."""

    def __init__(self, out_ch, width=32, up_to=1):
        super().__init__()
        w = width

        def block(i, o):
            return nn.Sequential(nn.Conv2d(i, o, 3, padding=1), nn.BatchNorm2d(o), nn.ReLU(inplace=True),
                                 nn.Conv2d(o, o, 3, padding=1), nn.BatchNorm2d(o), nn.ReLU(inplace=True))

        self.e1, self.e2, self.e3, self.e4 = block(9, w), block(w, 2 * w), block(2 * w, 4 * w), block(4 * w, 4 * w)
        self.d3, self.d2, self.d1 = block(8 * w, 2 * w), block(4 * w, w), block(2 * w, w)
        self.head = nn.Conv2d(w, out_ch, 1)
        self.up_to = up_to

    def forward(self, x):
        e1 = self.e1(x)
        e2 = self.e2(F.max_pool2d(e1, 2))
        e3 = self.e3(F.max_pool2d(e2, 2))
        e4 = self.e4(F.max_pool2d(e3, 2))
        d3 = self.d3(torch.cat([F.interpolate(e4, scale_factor=2), e3], 1))
        d2 = self.d2(torch.cat([F.interpolate(d3, scale_factor=2), e2], 1))
        d1 = self.d1(torch.cat([F.interpolate(d2, scale_factor=2), e1], 1))
        return self.head(d1)


def soft_argmax(h):
    """h: N x C x H x W logits -> N x C x 2 (x, y) in pixels of h."""
    n, c, hh, ww = h.shape
    p = F.softmax(h.reshape(n, c, -1), -1).reshape(n, c, hh, ww)
    xs = torch.arange(ww, dtype=h.dtype)
    ys = torch.arange(hh, dtype=h.dtype)
    return torch.stack([(p.sum(2) * xs).sum(-1), (p.sum(3) * ys).sum(-1)], -1)


def pool(x, f):
    c, h, w = x.shape
    return x.reshape(c, h // f, f, w // f, f).mean((2, 4))


# --- training samples
def coarse_sample(before, after, t, rng, train):
    x = inputs(before, after)
    k = rng.randrange(8) if train else 0
    size = x.shape[1]
    x = np.ascontiguousarray(sym_img(x, k))
    if train:
        x = jitter(x, rng)
    ex, ey = sym_pt(t["entry"], k, size)
    return pool(x, COARSE), np.array([ex / COARSE, ey / COARSE], np.float32)


def fine_sample(before, after, t, centre, rng, train):
    """A WIN window round [centre] (A's answer, or the truth jittered)."""
    x = inputs(before, after)
    size = x.shape[1]
    cx, cy = int(round(centre[0])), int(round(centre[1]))
    x0 = min(max(cx - WIN // 2, 0), size - WIN)
    y0 = min(max(cy - WIN // 2, 0), size - WIN)
    w = x[:, y0:y0 + WIN, x0:x0 + WIN]
    (ax, ay), (bx, by) = t["cut"]
    pts = [(ax - x0, ay - y0), (bx - x0, by - y0)]
    k = rng.randrange(8) if train else 0
    w = np.ascontiguousarray(sym_img(w, k))
    if train:
        w = jitter(w, rng)
    pts = [sym_pt(p, k, WIN) for p in pts]
    return w, np.array(pts, np.float32), (x0, y0)


def cut_loss(pred, truth):
    """The cut's two ends are unordered: the better of the two pairings."""
    d1 = (pred - truth).abs().sum((1, 2))
    d2 = (pred - truth.flip(1)).abs().sum((1, 2))
    return torch.minimum(d1, d2).mean()


def train(args):
    rng = random.Random(1)
    torch.manual_seed(1)
    sets = [s for name in args.train for s in load(name)]
    ids = sorted({s[0] for s in sets})
    rng.shuffle(ids)
    val_ids = set(ids[:args.val_sets])
    tr = [(s, a, t) for s in sets if s[0] not in val_ids for a, t in s[3]]
    va = [(s, a, t) for s in sets if s[0] in val_ids for a, t in s[3]]
    print(f"train {len(tr)} throws, validation {len(va)} ({sorted(val_ids)})", flush=True)
    os.makedirs(args.out, exist_ok=True)

    netA = Net(1, width=args.width)
    netB = Net(2, width=args.width)
    for name, net, steps in [("A", netA, args.steps_a), ("B", netB, args.steps_b)]:
        opt = torch.optim.AdamW(net.parameters(), lr=2e-3, weight_decay=1e-4)
        sched = torch.optim.lr_scheduler.OneCycleLR(opt, max_lr=2e-3, total_steps=steps)
        t0 = time.time()
        for step in range(steps):
            net.train()
            batch = [rng.choice(tr) for _ in range(args.batch)]
            xs, ys = [], []
            for s, a, t in batch:
                if name == "A":
                    x, y = coarse_sample(s[1], a, t, rng, True)
                else:
                    c = (t["entry"][0] + rng.gauss(0, 6), t["entry"][1] + rng.gauss(0, 6))
                    x, y, _ = fine_sample(s[1], a, t, c, rng, True)
                xs.append(x)
                ys.append(y)
            x = torch.from_numpy(np.stack(xs))
            y = torch.from_numpy(np.stack(ys))
            p = soft_argmax(net(x))
            loss = (p[:, 0] - y).abs().sum(1).mean() if name == "A" else cut_loss(p, y)
            opt.zero_grad()
            loss.backward()
            opt.step()
            sched.step()
            if step % 100 == 0 or step == steps - 1:
                print(f"{name} step {step} loss {loss.item():.2f} ({time.time() - t0:.0f} s)", flush=True)
        torch.save(net.state_dict(), f"{args.out}/{name}.pt")
    json.dump({"width": args.width, "val": sorted(val_ids)}, open(f"{args.out}/meta.json", "w"))
    if va:
        report(netA, netB, va, "validation")


@torch.no_grad()
def predict(netA, netB, before, after, tta=True):
    """The cut's two ends, in the 480 px crop."""
    netA.eval()
    netB.eval()
    x = inputs(before, after)
    size = x.shape[1]
    ks = range(8) if tta else [0]
    # A, averaged over the symmetries.
    cs = []
    for k in ks:
        xi = pool(np.ascontiguousarray(sym_img(x, k)), COARSE)
        p = soft_argmax(netA(torch.from_numpy(xi[None])))[0, 0].numpy() * COARSE
        cs.append(unsym_pt(p, k, size))
    c = np.mean(cs, 0)
    cx, cy = int(round(c[0])), int(round(c[1]))
    x0 = min(max(cx - WIN // 2, 0), size - WIN)
    y0 = min(max(cy - WIN // 2, 0), size - WIN)
    w = x[:, y0:y0 + WIN, x0:x0 + WIN]
    ends = []
    for k in ks:
        wi = np.ascontiguousarray(sym_img(w, k))
        p = soft_argmax(netB(torch.from_numpy(wi[None])))[0].numpy()
        e = [unsym_pt(q, k, WIN) for q in p]
        ends.append(e)
    # Line the pairs up with the first before averaging (ends are unordered).
    ref = np.array(ends[0])
    al = []
    for e in ends:
        e = np.array(e)
        if np.abs(e - ref).sum() > np.abs(e[::-1] - ref).sum():
            e = e[::-1]
        al.append(e)
    e = np.mean(al, 0) + [x0, y0]
    return e, c


def report(netA, netB, items, label, rows=None):
    maps = {}
    ok = 0
    errs = []
    groups = {}
    for s, a, t in items:
        sid, before, key = s[0], s[1], s[2]
        if sid not in maps:
            maps[sid] = ringmap_for_key(key, 70)
        e, c = predict(netA, netB, before, a)
        score = maps[sid].score_cut(e[0], e[1])
        entry = (e[0] + e[1]) / 2
        err = math.hypot(entry[0] - t["entry"][0], entry[1] - t["entry"][1])
        good = score == t["score"]
        ok += good
        errs.append(err)
        for g in (key["knife"], key["light"], key["boardStyle"], "slanted" if t["pitchDeg"] or t["yawDeg"] else "straight"):
            v = groups.setdefault(g, [0, 0])
            v[0] += 1
            v[1] += good
        if rows is not None:
            rows.append({"set": sid, "index": t["index"], "truth": t["score"], "learned": score, "errPx": round(err, 1),
                         "ex": round(float(entry[0]), 1), "ey": round(float(entry[1]), 1),
                         "tx": t["entry"][0], "ty": t["entry"][1]})
    n = len(items)
    print(f"{label}: {n} throws, exact {100 * ok / n:.1f}%, median entry error {np.median(errs):.1f} px, "
          f"90th {np.percentile(errs, 90):.1f} px", flush=True)
    print("  " + ", ".join(f"{g} {100 * v[1] / v[0]:.0f}%" for g, v in sorted(groups.items())), flush=True)
    return ok / n


def load_model(path):
    meta = json.load(open(f"{path}/meta.json"))
    netA, netB = Net(1, width=meta["width"]), Net(2, width=meta["width"])
    netA.load_state_dict(torch.load(f"{path}/A.pt"))
    netB.load_state_dict(torch.load(f"{path}/B.pt"))
    return netA, netB


def evaluate(args):
    netA, netB = load_model(args.model)
    sets = [s for name in args.test for s in load(name)]
    items = [(s, a, t) for s in sets for a, t in s[3]]
    rows = []
    report(netA, netB, items, f"test {','.join(args.test)}", rows)
    if args.csv:
        import csv
        with open(args.csv, "w", newline="") as f:
            w = csv.DictWriter(f, fieldnames=list(rows[0]))
            w.writeheader()
            w.writerows(rows)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    t = sub.add_parser("train")
    t.add_argument("--train", nargs="+", default=["photoreal9"])
    t.add_argument("--val-sets", type=int, default=4)
    t.add_argument("--out", default="models/r10")
    t.add_argument("--width", type=int, default=24)
    t.add_argument("--batch", type=int, default=16)
    t.add_argument("--steps-a", type=int, default=1500)
    t.add_argument("--steps-b", type=int, default=1500)
    e = sub.add_parser("eval")
    e.add_argument("--model", default="models/r10")
    e.add_argument("--test", nargs="+", default=["photoreal9_b2"])
    e.add_argument("--csv")
    a = ap.parse_args()
    train(a) if a.cmd == "train" else evaluate(a)
