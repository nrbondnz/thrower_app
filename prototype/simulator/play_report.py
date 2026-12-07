"""PROTOTYPE simulator: check the Play round scenes and write a page to watch them.

Throwaway (branch prototype/simulator). Reads what play.py wrote (only the files:
index.json, scene.json and the .tfrm parts, as the app would) and checks the answer
keys against the frames themselves:

- every part parses, with the size and frame rate scene.json says;
- the parts join without a jump (each seam no bigger than the grain between two
  frames of a loop): still, knife_in, knife_held, knife_out, still, round_1, still
  (the gap), round_2, still, round_3, end, and end back to still (reset);
- the calibration knives are in the bulls in knife_held and gone after knife_out;
- each knife reaches the board on the frame the key's atMs says (the picture at the
  cut first changes on that frame); a stuck knife is still there when its collector
  steps in, a bounced one is not;
- each collection leaves the board empty: from collectedAtMs to the end of the round
  (or to the next turn's first knife) the picture is the empty board, no one in view;
- turns: Player 1's three knives, collected, then Player 2's; two boards: each
  player's knives on their own board.

Writes prototype/simulator/out/play/report.html. Exits 1 if a check fails.

    python prototype/simulator/play_report.py --assets ../thrower_app/assets/simulation
"""
from __future__ import annotations

import argparse
import html
import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from quickdraw_report import decode, fdiff, label, read_tfrm, threshold, to_image, wdiff  # noqa: E402

CUT = 6  # half size of the square looked at round a thrown knife's cut (pixels)


def cutdiff(a, b, p):
    """How much the picture round a cut changed: the 95th percentile, over a 13 x 13 square,
    of the change summed over R, G and B. Wider than Quick draw's 7 x 7: seen from beside
    the lane a knife's handle lies off its cut, and at midday a slim steel blade on its own
    is a faint change."""
    x, y = int(round(p[0])), int(round(p[1]))
    win = lambda img: img[y - CUT:y + CUT + 1, x - CUT:x + CUT + 1]  # noqa: E731
    return float(np.percentile(np.abs(win(a) - win(b)).sum(axis=-1), 95))


def cut_threshold(quiet):
    """Above this the change at a cut is a knife, not grain."""
    return max(36.0, 1.6 * quiet)

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out", "play")
CALIB = ["still", "knife_in", "knife_held", "knife_out"]
LOOPS = ("still", "knife_held", "end")
ROUND_KINDS = ("solo", "turns", "twoBoards")
GAP_SECONDS = 2.0  # the still gap shown between rounds in the animation (the app's own choice)


class Folder:
    def __init__(self, assets, scene_id, sun):
        self.id, self.sun = scene_id, sun
        self.path = os.path.join(assets, scene_id, sun)
        with open(os.path.join(self.path, "scene.json"), encoding="utf-8") as f:
            self.key = json.load(f)
        self.parts = CALIB + [r["part"] for r in self.key["rounds"]] + ["end"]
        self.packs = {p: read_tfrm(os.path.join(self.path, f"{p}.tfrm")) for p in self.parts}
        self.frames = {p: [decode(j) for j in pk["jpegs"]] for p, pk in self.packs.items()}
        self.checks = []  # (ok, text)
        self.hits = {}  # (round, throw index) -> (hit frame, wanted frame)

    def check(self, ok, text):
        self.checks.append((bool(ok), text))

    def run(self):
        k = self.key
        fps = k["fps"]
        fr = lambda t_ms: round(t_ms * fps / 1000)  # noqa: E731
        self.check(k["id"] == self.id and k["sun"] == self.sun and k["kind"] in ROUND_KINDS,
                   f"scene.json names {k['id']}/{k['sun']}, kind {k['kind']}")
        for p, pk in self.packs.items():
            self.check((pk["w"], pk["h"], pk["fps"]) == (k["width"], k["height"], fps),
                       f"{p}: {pk['w']}x{pk['h']} at {pk['fps']} fps, {len(pk['jpegs'])} frames")
        # Grain: how much two frames of a still loop differ.
        noise = max(fdiff(a, b) for part in LOOPS for a, b in zip(self.frames[part], self.frames[part][1:]))
        self.limit = limit = noise * 1.5 + 0.3
        seams = [("still loops", "still", "still"), ("still -> knife_in", "still", "knife_in"),
                 ("knife_in -> knife_held", "knife_in", "knife_held"), ("knife_held loops", "knife_held", "knife_held"),
                 ("knife_held -> knife_out", "knife_held", "knife_out"), ("knife_out -> still", "knife_out", "still")]
        rounds = k["rounds"]
        for i, r in enumerate(rounds):
            seams.append((f"still -> {r['part']}", "still", r["part"]))
            nxt = "end" if i == len(rounds) - 1 else "still"
            seams.append((f"{r['part']} -> {nxt}", r["part"], nxt))
        seams += [("end loops", "end", "end"), ("end -> still (reset)", "end", "still")]
        for lab, a, b in seams:
            d = fdiff(self.frames[a][-1], self.frames[b][0])
            self.check(d <= limit, f"seam {lab}: {d:.2f} (grain up to {noise:.2f})")
        # Calibration knives: in the bulls while held, gone afterwards.
        still0 = self.frames["still"][0]
        boards = {b["player"]: b for b in k["boards"]}
        for c in k["calibration"]:
            bull = boards[c["board"]]["bull"]
            thr = threshold(max(wdiff(f, still0, bull) for f in self.frames["still"][1:]))
            held = min(wdiff(f, still0, bull) for f in self.frames["knife_held"])
            gone = max(wdiff(f, still0, bull) for f in self.frames["knife_out"][-2:])
            self.check(held > thr and gone < thr,
                       f"board {c['board'] + 1}'s calibration knife ({c['knife']['kind']}): in the bull while held "
                       f"(change {held:.0f}), gone after knife_out ({gone:.0f}); threshold {thr:.0f}")
        # The rounds.
        for r in rounds:
            frames = self.frames[r["part"]]
            n = len(frames)
            first = frames[0]
            tag = f"round {r['round']}"
            self.check(n == r["frames"], f"{tag}: {n} frames (key: {r['frames']})")
            self.check(len(r["throws"]) == k["throwsPerRound"] * k["players"],
                       f"{tag}: {len(r['throws'])} throws ({k['throwsPerRound']} each for {k['players']} player(s))")
            players = [t["player"] for t in r["throws"]]
            if k["kind"] == "turns":
                order = sorted(r["throws"], key=lambda t: t["atMs"])
                p1_out = next(c for c in r["collections"] if c["player"] == 0)["collectedAtMs"]
                self.check([t["player"] for t in order] == [0] * 3 + [1] * 3
                           and max(t["atMs"] for t in order[:3]) < p1_out < min(t["atMs"] for t in order[3:]),
                           f"{tag}: Player 1's three knives, collected at {p1_out} ms, then Player 2's")
            elif k["kind"] == "twoBoards":
                self.check(all(t["board"] == t["player"] for t in r["throws"]), f"{tag}: each player's knives on their own board")
            else:
                self.check(set(players) == {0}, f"{tag}: one player")
            self.check(any(t["knife"]["kind"] == "slim" and t["knife"]["straight"] and t["stuck"] for t in r["throws"]),
                       f"{tag}: a slim knife in straight")
            for i, t in enumerate(r["throws"]):
                who = f"{tag}, player {t['player'] + 1}'s knife at {t['atMs']} ms"
                coll = next(c for c in r["collections"] if c["player"] == t["player"] and c["board"] == t["board"]
                            and c["startedAtMs"] > t["atMs"])
                e = t["entry"]
                series = [cutdiff(f, first, e) for f in frames]
                thr = cut_threshold(max(series[:5]))
                want = fr(t["atMs"])
                # Search from when the knife before it on this board has settled (an earlier knife
                # in flight can cross this cut in the picture) and after any collection before it
                # (an arm crosses the board). A stuck knife's change stays (6 frames at least: a
                # knife flying past the cut, or this one a frame or two out, doesn't); a bounced
                # knife's appears at once (at least twice what it was the frame before).
                earlier = [fr(u["atMs"]) for u in r["throws"] if u["atMs"] < t["atMs"] and u["board"] == t["board"]]
                lo = max(earlier) + round(0.5 * fps) if earlier else 1
                lo = max([lo] + [fr(c["collectedAtMs"]) for c in r["collections"] if c["collectedAtMs"] < t["atMs"]])
                if t["stuck"]:
                    hit = next((j for j in range(lo, n - 6) if all(v > thr for v in series[j:j + 6])), None)
                else:
                    hit = next((j for j in range(lo, n) if series[j] > thr and series[j] > 2 * series[j - 1]), None)
                self.hits[(r["round"], i)] = (hit, want)
                self.check(abs(want * 1000 / fps - t["atMs"]) < 1 and hit == want,
                           f"{who}: at the board on frame {hit} (key: frame {want}; looked from frame {lo}); before it {series[want - 1]:.0f}, "
                           f"on it {series[want]:.0f}, threshold {thr:.0f}")
                before = series[fr(coll["startedAtMs"]) - 1]
                if t["stuck"]:
                    # Still there: above the threshold, or most of the change it made when it settled
                    # (another knife's shadow can fall near it meanwhile).
                    settled = series[hit + 6] if hit is not None and hit + 6 < n else 0
                    self.check(1 <= t["score"] <= 5 and (before > thr or before >= 0.6 * settled),
                               f"{who}: stuck (scores {t['score']}), still in when the collector steps in ({before:.0f})")
                else:
                    self.check(t["score"] == 0 and before < thr,
                               f"{who}: bounced out (0), not in the board when the collector steps in ({before:.0f})")
            # Each collection leaves the board empty.
            for c in r["collections"]:
                start = fr(c["collectedAtMs"])
                later = [t for t in r["throws"] if fr(t["atMs"]) > start]
                stop = min(fr(t["atMs"]) for t in later) - 4 if later else n
                worst = max(fdiff(frames[j], still0) for j in range(start, stop))
                busy = [j for j in range(fr(c["lastKnifeOutAtMs"]), start) if fdiff(frames[j], still0) > limit]
                first_empty = (busy[-1] + 1) if busy else fr(c["lastKnifeOutAtMs"])
                lim = limit
                if k["kind"] == "twoBoards":
                    # The other collector may still be in view: judge this board's own area, against
                    # the grain in that area.
                    worst = max(self.board_diff(frames[j], still0, c["board"]) for j in range(start, stop))
                    lim = 1.5 * max(self.board_diff(a, b, c["board"]) for part in LOOPS
                                    for a, b in zip(self.frames[part], self.frames[part][1:])) + 0.3
                self.check(worst <= lim and fdiff(frames[fr(c["lastKnifeOutAtMs"])], still0) > limit,
                           f"{tag}, player {c['player'] + 1}'s collection: stepped in at {c['startedAtMs']} ms, last knife "
                           f"out at {c['lastKnifeOutAtMs']} ms, board empty and no one in view from {c['collectedAtMs']} ms "
                           f"(frames {start}-{stop - 1}: worst {worst:.2f}, limit {lim:.2f}; picture empty from frame "
                           f"{first_empty})")
            self.check(r["collectedAtMs"] == max(c["collectedAtMs"] for c in r["collections"])
                       and fdiff(frames[-1], still0) <= limit,
                       f"{tag}: ends on the empty board ({fdiff(frames[-1], still0):.2f})")
        return all(ok for ok, _ in self.checks)

    def board_diff(self, a, b, board):
        bd = next(x for x in self.key["boards"] if x["player"] == board)
        (cx, cy), r = bd["centre"], bd["outerRadii"][0] * 1.4
        y0, y1, x0, x1 = int(cy - r), int(cy + r), int(cx - r), int(cx + r)
        return fdiff(a[y0:y1, x0:x1], b[y0:y1, x0:x1])

    @property
    def size(self):
        return sum(pk["bytes"] for pk in self.packs.values()) + os.path.getsize(os.path.join(self.path, "scene.json"))


# --- the page -----------------------------------------------------------------


def overlay(img, key, throws=()):
    d = ImageDraw.Draw(img)
    for b in key["boards"]:
        (cx, cy), (r1, r2), ang = b["centre"], b["outerRadii"], np.radians(b["angleDeg"])
        ts = np.linspace(0, 2 * np.pi, 80)
        xs = cx + r1 * np.cos(ts) * np.cos(ang) - r2 * np.sin(ts) * np.sin(ang)
        ys = cy + r1 * np.cos(ts) * np.sin(ang) + r2 * np.sin(ts) * np.cos(ang)
        d.line(list(zip(xs, ys)), fill=(0, 255, 255), width=1)
        bx, by = b["bull"]
        d.line([(bx - 4, by), (bx + 4, by)], fill=(0, 255, 255))
        d.line([(bx, by - 4), (bx, by + 4)], fill=(0, 255, 255))
    for t in throws:
        x, y = t["entry"]
        d.ellipse([x - 4, y - 4, x + 4, y + 4], outline=(255, 255, 0) if t["stuck"] else (255, 80, 80))
        d.text((x + 5, y - 6), str(t["score"]), fill=(255, 255, 0) if t["stuck"] else (255, 80, 80))
    return img


def images(folder: Folder, dest):
    k = folder.key
    fps = k["fps"]
    scale = 0.5 if k["width"] > 400 else 1.0
    tw, th = int(k["width"] * scale * 0.75), int(k["height"] * scale * 0.75)
    out = {}
    fr = lambda t_ms: round(t_ms * fps / 1000)  # noqa: E731
    for r in k["rounds"]:
        frames = folder.frames[r["part"]]
        picks = sorted({0, *[fr(t["atMs"]) for t in r["throws"]],
                        *[fr(c["startedAtMs"]) + 4 for c in r["collections"]],
                        *[fr(c["lastKnifeOutAtMs"]) for c in r["collections"]],
                        *[fr(c["collectedAtMs"]) for c in r["collections"]], len(frames) - 1})
        cols = 7
        rows = (len(picks) + cols - 1) // cols
        sheet = Image.new("RGB", (tw * cols, th * rows))
        for n, i in enumerate(picks):
            img = to_image(frames[min(i, len(frames) - 1)])
            img = img.resize((tw, th), Image.LANCZOS)
            sheet.paste(label(img, f"{i} ({round(i * 1000 / fps)} ms)"), ((n % cols) * tw, (n // cols) * th))
        name = f"{folder.id}_{folder.sun}_{r['part']}.jpg"
        sheet.save(os.path.join(dest, name), quality=85)
        out[r["part"]] = name
        # Every cut of the round on the frame before the first collector steps in.
        before = fr(min(c["startedAtMs"] for c in r["collections"])) - 1
        if k["kind"] == "turns":
            before = fr(r["collections"][0]["startedAtMs"]) - 1
            shown = [t for t in r["throws"] if t["player"] == 0]
            img1 = overlay(to_image(frames[before]), k, shown)
            before2 = fr(r["collections"][1]["startedAtMs"]) - 1
            img2 = overlay(to_image(frames[before2]), k, [t for t in r["throws"] if t["player"] == 1])
            both = Image.new("RGB", (img1.width * 2, img1.height))
            both.paste(img1, (0, 0))
            both.paste(img2, (img1.width, 0))
            img = both
        else:
            img = overlay(to_image(frames[before]), k, r["throws"])
        name = f"{folder.id}_{folder.sun}_{r['part']}_key.jpg"
        img.save(os.path.join(dest, name), quality=88)
        out[r["part"] + "_key"] = name
    gap = folder.frames["still"] * max(1, round(GAP_SECONDS * fps / len(folder.frames["still"])))
    seq = folder.frames["still"] * 2 + folder.frames["knife_in"] + folder.frames["knife_held"] * 3 \
        + folder.frames["knife_out"] + folder.frames["still"] * 2
    for i, r in enumerate(k["rounds"]):
        seq += folder.frames[r["part"]] + (gap if i < len(k["rounds"]) - 1 else [])
    seq += folder.frames["end"] * 4
    w, h = int(k["width"] * scale), int(k["height"] * scale)
    imgs = [to_image(f).resize((w, h), Image.BILINEAR) if scale != 1 else to_image(f) for f in seq]
    name = f"{folder.id}_{folder.sun}.webp"
    imgs[0].save(os.path.join(dest, name), save_all=True, append_images=imgs[1:], duration=round(1000 / fps),
                 loop=0, quality=60)
    out["anim"] = name
    return out


def describe(key):
    lines = []
    for r in key["rounds"]:
        bits = []
        for t in sorted(r["throws"], key=lambda t: t["atMs"]):
            kn = t["knife"]["kind"] + (" straight" if t["knife"]["straight"] else "")
            what = f"{t['score']}" if t["stuck"] else "bounce-out (0)"
            where = f", board {t['board'] + 1}" if key["kind"] == "twoBoards" else ""
            bits.append(f"P{t['player'] + 1}{where} {what} at {t['atMs'] / 1000:.2f} s ({kn})")
        colls = ", ".join(f"P{c['player'] + 1} steps in {c['startedAtMs'] / 1000:.2f} s, collected {c['collectedAtMs'] / 1000:.2f} s"
                          for c in r["collections"])
        totals = {}
        for t in r["throws"]:
            totals[t["player"]] = totals.get(t["player"], 0) + t["score"]
        tot = ", ".join(f"P{p + 1} {s}" for p, s in sorted(totals.items()))
        lines.append(f"Round {r['round']}: {'; '.join(bits)}. Collections: {colls}. Round totals: {tot}.")
    return lines


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--assets", default=os.path.join(HERE, "out", "play", "assets"))
    ap.add_argument("--only", default=None, help="one folder, e.g. solo/morning")
    args = ap.parse_args()
    assets = os.path.abspath(args.assets)
    os.makedirs(os.path.join(OUT, "img"), exist_ok=True)
    with open(os.path.join(assets, "index.json"), encoding="utf-8") as f:
        index = json.load(f)
    scenes = [s for s in index["scenes"] if s.get("kind", "quickDraw") in ROUND_KINDS
              and (not args.only or args.only.startswith(s["id"] + "/"))]
    body, sizes, all_ok, grand = [], [], True, 0
    for s in scenes:
        rows, size = [], 0
        for sun in s["suns"]:
            if args.only and args.only != f"{s['id']}/{sun}":
                continue
            folder = Folder(assets, s["id"], sun)
            ok = folder.run()
            all_ok &= ok
            size += folder.size
            imgs = images(folder, os.path.join(OUT, "img"))
            fails = [t for good, t in folder.checks if not good]
            checks = "".join(f"<li class={'ok' if good else 'bad'}>{'✔' if good else '✘'} {html.escape(t)}</li>"
                             for good, t in folder.checks)
            frames = {p: len(folder.frames[p]) for p in folder.parts}
            rounds = "".join(
                f"<div class=part><b>{r['part']}</b> ({frames[r['part']]} frames)<br><img src='img/{imgs[r['part']]}'>"
                f"<br><img class=keyimg src='img/{imgs[r['part'] + '_key']}'></div>" for r in folder.key["rounds"])
            rows.append(f"""
<section>
<h3>{html.escape(s['name'])} / {sun} <span class={'ok' if ok else 'bad'}>{'all checks pass' if ok else f'{len(fails)} check(s) failed'}</span></h3>
<div class=row>
 <div><img class=anim src='img/{imgs['anim']}'><br><small>As the app plays it: still, knife_in, knife_held, knife_out,
 still, then on <code>play</code> round_1, a {GAP_SECONDS:.0f} s still gap, round_2, gap, round_3, end. Real time.</small></div>
 <div class=key><b>Answer key</b><ul>{''.join(f'<li>{html.escape(x)}</li>' for x in describe(folder.key))}</ul>
 <p>Parts: {html.escape(', '.join(f'{p} {n}' for p, n in frames.items()))} frames. Folder {folder.size / 1e6:.2f} MB.</p>
 <details><summary>scene.json</summary><pre>{html.escape(json.dumps(folder.key, indent=1))}</pre></details>
 <details {'open' if not ok else ''}><summary>Checks ({len(folder.checks) - len(fails)}/{len(folder.checks)})</summary><ul class=checks>{checks}</ul></details>
 </div>
</div>
<p>Each round: frames at each knife's arrival, the collection, and the end; then the round's cuts from the key
(yellow stuck with the score, red bounce-out) on the frame before the collector steps in (turns: each player's turn).</p>
{rounds}
</section>""")
        sizes.append((s["name"], size))
        grand += size
        body.append(f"<h2>{html.escape(s['name'])}</h2><p>{html.escape(s['description'])}</p>" + "".join(rows))
    total_all = 0
    for dirpath, _, files in os.walk(assets):
        total_all += sum(os.path.getsize(os.path.join(dirpath, f)) for f in files)
    size_list = "".join(f"<li>{html.escape(n)}: {b / 1e6:.1f} MB (4 suns)</li>" for n, b in sizes)
    page = f"""<!DOCTYPE html><html><head><meta charset=utf-8><title>Play round scenes: check</title>
<style>body{{font:14px system-ui,sans-serif;margin:20px;max-width:1500px}} .ok{{color:#167a2c}} .bad{{color:#b00020;font-weight:bold}}
.row{{display:flex;gap:20px;align-items:flex-start}} .anim{{max-width:320px}} .part{{margin:8px 0}} .part img{{max-width:100%}}
.keyimg{{max-width:640px!important}} section{{border-top:1px solid #ccc;margin-top:18px;padding-top:6px}}
pre{{font-size:11px;max-height:300px;overflow:auto;background:#f4f4f4}} .checks li{{list-style:none;font-size:12px}}</style></head><body>
<h1>Play round scenes for Simulation mode</h1>
<p>PROTOTYPE (branch prototype/simulator). Written by <code>play_report.py</code> from <code>{html.escape(assets)}</code>.
{'<b class=ok>Every check passes.</b>' if all_ok else '<b class=bad>Some checks failed (see below).</b>'}</p>
<ul><li>One board: 320 x 320, the phone beside the lane; two boards: 540 x 540, the phone between the throwers. 15 fps, JPEG frames in .tfrm parts.</li>
<li>Round scenes {grand / 1e6:.1f} MB for {len(scenes)} scenes x 4 suns (everything in the folder, Quick draw included: {total_all / 1e6:.1f} MB)</li>{size_list}</ul>
{''.join(body)}
</body></html>"""
    with open(os.path.join(OUT, "report.html"), "w", encoding="utf-8") as f:
        f.write(page)
    print(f"{'all checks pass' if all_ok else 'CHECKS FAILED'}; round scenes {grand / 1e6:.1f} MB "
          f"(folder {total_all / 1e6:.1f} MB); {os.path.join(OUT, 'report.html')}")
    sys.exit(0 if all_ok else 1)


if __name__ == "__main__":
    main()
