"""PROTOTYPE simulator: check the Quick draw scenes and write a page to watch them.

Throwaway (branch prototype/simulator). Reads what quickdraw.py wrote (only the
files: index.json, scene.json and the .tfrm parts, as the app would) and checks
the answer keys against the frames themselves:

- every part parses, with the same size and frame rate as scene.json says;
- each knife reaches its board on the frame scene.json says (the picture at the
  cut first changes on that frame), a stuck knife is still there at the end and a
  bounced one is not; the winner follows from those frames;
- the calibration knives are in the bulls in knife_held and gone after knife_out;
- the parts join without a jump (each seam no bigger than the grain between two
  frames of a loop), so no one is left in view when a loop starts.

Writes prototype/simulator/out/quickdraw/report.html (contact sheets, an animation
of each scene and sun, and the checks). Exits 1 if a check fails.

    python prototype/simulator/quickdraw_report.py --assets ../thrower_app/assets/simulation
"""
from __future__ import annotations

import argparse
import html
import io
import json
import os
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out", "quickdraw")
PARTS = ["still", "knife_in", "knife_held", "knife_out", "throwing", "end"]
WINDOW = 3  # half size of the square looked at round a cut (pixels)


def read_tfrm(path):
    with open(path, "rb") as f:
        b = f.read()
    if b[:4] != b"TFRM":
        raise ValueError(f"{path}: not a frame pack")
    version, w, h, fps, n = struct.unpack("<HHHHI", b[4:16])
    offs = struct.unpack(f"<{n + 1}I", b[16:16 + 4 * (n + 1)])
    data = b[16 + 4 * (n + 1):]
    if version != 1 or offs[-1] != len(data):
        raise ValueError(f"{path}: bad header or truncated")
    return {"w": w, "h": h, "fps": fps, "jpegs": [data[offs[i]:offs[i + 1]] for i in range(n)], "bytes": len(b)}


def decode(jpeg):
    return np.asarray(Image.open(io.BytesIO(jpeg)).convert("RGB"), dtype=np.float32)


def window(img, p):
    x, y = int(round(p[0])), int(round(p[1]))
    return img[y - WINDOW:y + WINDOW + 1, x - WINDOW:x + WINDOW + 1]


def wdiff(a, b, p):
    """How much the picture round p changed: the 90th percentile, over the window's pixels,
    of the change summed over R, G and B (robust to JPEG blocks and grain; a slim knife end-on
    covers only part of the window)."""
    return float(np.percentile(np.abs(window(a, p) - window(b, p)).sum(axis=-1), 90))


def threshold(quiet):
    """Above this a change is a knife, not grain: well clear of the quiet frames' changes."""
    return max(45.0, 1.6 * quiet)


def fdiff(a, b):
    return float(np.abs(a - b).mean())


class Folder:
    def __init__(self, assets, scene_id, sun):
        self.id, self.sun = scene_id, sun
        self.path = os.path.join(assets, scene_id, sun)
        with open(os.path.join(self.path, "scene.json"), encoding="utf-8") as f:
            self.key = json.load(f)
        self.packs = {p: read_tfrm(os.path.join(self.path, f"{p}.tfrm")) for p in PARTS}
        self.frames = {p: [decode(j) for j in pk["jpegs"]] for p, pk in self.packs.items()}
        self.checks = []  # (ok, text)
        self.hits = {}

    def check(self, ok, text):
        self.checks.append((bool(ok), text))

    def run(self):
        k = self.key
        fps = k["fps"]
        self.check(k["id"] == self.id and k["sun"] == self.sun, f"scene.json names {k['id']}/{k['sun']}")
        for p, pk in self.packs.items():
            self.check((pk["w"], pk["h"], pk["fps"]) == (k["width"], k["height"], fps),
                       f"{p}: {pk['w']}x{pk['h']} at {pk['fps']} fps, {len(pk['jpegs'])} frames")
        # Grain: how much two frames of a still loop differ.
        loops = [fdiff(a, b) for part in ("still", "knife_held", "end")
                 for a, b in zip(self.frames[part], self.frames[part][1:])]
        noise = max(loops)
        limit = noise * 1.5 + 0.3
        seams = [
            ("still loops", "still", -1, "still", 0),
            ("still -> knife_in", "still", -1, "knife_in", 0),
            ("knife_in -> knife_held", "knife_in", -1, "knife_held", 0),
            ("knife_held loops", "knife_held", -1, "knife_held", 0),
            ("knife_held -> knife_out", "knife_held", -1, "knife_out", 0),
            ("knife_out -> still", "knife_out", -1, "still", 0),
            ("still -> throwing", "still", -1, "throwing", 0),
            ("throwing -> end", "throwing", -1, "end", 0),
            ("end loops", "end", -1, "end", 0),
        ]
        for label, a, i, b, j in seams:
            d = fdiff(self.frames[a][i], self.frames[b][j])
            self.check(d <= limit, f"seam {label}: {d:.2f} (grain up to {noise:.2f})")
        # Calibration knives: in the bulls while held, gone afterwards.
        still0 = self.frames["still"][0]
        for c, board in zip(k["calibration"], k["boards"]):
            bull = board["bull"]
            thr = threshold(max(wdiff(f, still0, bull) for f in self.frames["still"][1:]))
            held = min(wdiff(f, still0, bull) for f in self.frames["knife_held"])
            gone = max(wdiff(f, still0, bull) for f in self.frames["knife_out"][-3:])
            self.check(held > thr and gone < thr,
                       f"player {c['player']}'s calibration knife ({c['knife']['kind']}): in the bull while held "
                       f"(change {held:.0f}), gone after knife_out ({gone:.0f}); threshold {thr:.0f}")
            self.check(0 < c["placedAtMs"] < 1000 * len(self.frames["knife_in"]) / fps
                       and 0 < c["removedAtMs"] < 1000 * len(self.frames["knife_out"]) / fps,
                       f"player {c['player']}: placed at {c['placedAtMs']} ms, removed at {c['removedAtMs']} ms "
                       f"(the model's times, inside their parts)")
        # Throws: the frame the picture at the cut first changes.
        throwing = self.frames["throwing"]
        first = throwing[0]
        stuck_frames = {}
        for t in k["throws"]:
            e = t["entry"]
            series = [wdiff(f, first, e) for f in throwing]
            quiet = max(series[:6])
            thr = threshold(quiet)
            hit = next((i for i, v in enumerate(series) if v > thr), None)
            want = round(t["stuckAtMs"] * fps / 1000)
            self.hits[t["player"]] = (hit, want, series)
            self.check(abs(want * 1000 / fps - t["stuckAtMs"]) < 1, f"player {t['player']}: {t['stuckAtMs']} ms is a frame time")
            self.check(hit == want, f"player {t['player']}: knife at the board on frame {hit} "
                                    f"(key: {t['stuckAtMs']} ms = frame {want}); before it {series[want - 1]:.0f}, "
                                    f"on it {series[want]:.0f}, threshold {thr:.0f}")
            end_change = series[-1]
            if t["stuck"]:
                self.check(end_change > thr, f"player {t['player']}: still in the board at the end ({end_change:.0f})")
                if hit is not None:
                    stuck_frames[t["player"]] = hit
            else:
                self.check(end_change < thr, f"player {t['player']}: bounced off, not in the board at the end "
                                             f"({end_change:.0f})")
                self.check(t["score"] == 0, f"player {t['player']}: a bounce-out scores 0")
            self.check(0 < t["reactionMs"] < t["stuckAtMs"], f"player {t['player']}: reaction {t['reactionMs']} ms")
        if stuck_frames:
            best = min(stuck_frames.values())
            firsts = [p for p, f in stuck_frames.items() if f == best]
            seen = firsts[0] if len(firsts) == 1 else None
        else:
            seen = None
        self.check(seen == k["winner"], f"winner from the frames: {seen} (key: {k['winner']})")
        return all(ok for ok, _ in self.checks)

    @property
    def size(self):
        return sum(pk["bytes"] for pk in self.packs.values()) + os.path.getsize(os.path.join(self.path, "scene.json"))


# --- the page -----------------------------------------------------------------


def to_image(arr):
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))


def overlay_key(img, key):
    """The answer key drawn on a frame: each board's outer ring, its bull, and each cut."""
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
    for t in key["throws"]:
        x, y = t["entry"]
        d.ellipse([x - 5, y - 5, x + 5, y + 5], outline=(255, 255, 0) if t["stuck"] else (255, 80, 80))
    return img


def label(img, text):
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, 6 * len(text) + 6, 13], fill=(0, 0, 0))
    d.text((3, 1), text, fill=(255, 255, 255))
    return img


def thumbs(folder: Folder, dest):
    """A contact sheet per part, and a close-up strip of the throws."""
    fps = folder.key["fps"]
    tw, th = 180, 320
    out = {}
    for part in PARTS:
        frames = folder.frames[part]
        n = len(frames)
        picks = [0] if part in ("still", "knife_held", "end") else sorted({0, n // 5, 2 * n // 5, 3 * n // 5, 4 * n // 5, n - 1})
        sheet = Image.new("RGB", (tw * len(picks), th))
        for k, i in enumerate(picks):
            img = to_image(frames[i])
            if part == "still":
                img = overlay_key(img, folder.key)
            img = img.resize((tw, th), Image.LANCZOS)
            sheet.paste(label(img, f"{i} ({round(i * 1000 / fps)} ms)"), (k * tw, 0))
        name = f"{folder.id}_{folder.sun}_{part}.jpg"
        sheet.save(os.path.join(dest, name), quality=85)
        out[part] = name
    # Close-ups of both boards round the frames the knives arrive.
    wants = [w for (_, w, _) in folder.hits.values()]
    lo, hi = max(0, min(wants) - 2), min(len(folder.frames["throwing"]) - 1, max(wants) + 2)
    boards = folder.key["boards"]
    pad = 70  # half the crop round each board; shown at 2x
    rows = []
    for i in range(lo, hi + 1):
        img = to_image(folder.frames["throwing"][i])
        row = Image.new("RGB", (4 * pad * len(boards), 4 * pad))
        for k, b in enumerate(boards):
            cx, cy = b["centre"]
            c = img.crop((int(cx - pad), int(cy - pad), int(cx + pad), int(cy + pad)))
            row.paste(c.resize((4 * pad, 4 * pad), Image.NEAREST), (k * 4 * pad, 0))
        marks = [f"P{t['player'] + 1} {'in' if t['stuck'] else 'hits'}" for t in folder.key["throws"]
                 if round(t["stuckAtMs"] * fps / 1000) == i]
        rows.append(label(row, f"frame {i} ({round(i * 1000 / fps)} ms) {' '.join(marks)}"))
    strip = Image.new("RGB", (rows[0].width, sum(r.height for r in rows)))
    for k, r in enumerate(rows):
        strip.paste(r, (0, k * r.height))
    name = f"{folder.id}_{folder.sun}_closeup.jpg"
    strip.save(os.path.join(dest, name), quality=88)
    out["closeup"] = name
    # The whole sequence as the app plays it on cue, at half size, in real time.
    seq = (folder.frames["still"] * 2 + folder.frames["knife_in"] + folder.frames["knife_held"] * 3
           + folder.frames["knife_out"] + folder.frames["still"] * 2 + folder.frames["throwing"]
           + folder.frames["end"] * 4)
    w, h = folder.key["width"] // 2, folder.key["height"] // 2
    imgs = [to_image(f).resize((w, h), Image.BILINEAR) for f in seq]
    name = f"{folder.id}_{folder.sun}.webp"
    imgs[0].save(os.path.join(dest, name), save_all=True, append_images=imgs[1:], duration=round(1000 / fps),
                 loop=0, quality=70)
    out["anim"] = name
    return out


def describe(key, names):
    fps = key["fps"]
    parts = []
    for t in sorted(key["throws"], key=lambda t: t["stuckAtMs"]):
        who = f"Player {t['player'] + 1}"
        what = f"in at {t['stuckAtMs'] / 1000:.3f} s, scores {t['score']}" if t["stuck"] else \
            f"hits at {t['stuckAtMs'] / 1000:.3f} s and bounces out (0)"
        parts.append(f"{who} ({t['knife']['kind']} knife{', straight' if t['knife']['straight'] else ''}): "
                     f"releases at {t['reactionMs'] / 1000:.3f} s, {what} (frame {round(t['stuckAtMs'] * fps / 1000)})")
    win = "a draw on time (the same frame)" if key["winner"] is None else f"Player {key['winner'] + 1}"
    return parts, win


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--assets", default=os.path.join(HERE, "out", "quickdraw", "assets"))
    args = ap.parse_args()
    assets = os.path.abspath(args.assets)
    os.makedirs(os.path.join(OUT, "img"), exist_ok=True)
    with open(os.path.join(assets, "index.json"), encoding="utf-8") as f:
        index = json.load(f)
    total = 0
    for dirpath, _, files in os.walk(assets):
        total += sum(os.path.getsize(os.path.join(dirpath, f)) for f in files)
    body = []
    all_ok = True
    scene_sizes = []
    first_key = None
    # Only the Quick draw scenes (play_report.py checks the round scenes).
    index["scenes"] = [s for s in index["scenes"] if s.get("kind", "quickDraw") == "quickDraw"]
    for s in index["scenes"]:
        rows = []
        size = 0
        for sun in s["suns"]:
            folder = Folder(assets, s["id"], sun)
            ok = folder.run()
            all_ok &= ok
            size += folder.size
            first_key = first_key or folder.key
            imgs = thumbs(folder, os.path.join(OUT, "img"))
            parts, win = describe(folder.key, None)
            frames = {p: len(folder.frames[p]) for p in PARTS}
            fails = [t for good, t in folder.checks if not good]
            checks = "".join(f"<li class={'ok' if good else 'bad'}>{'✔' if good else '✘'} {html.escape(t)}</li>"
                             for good, t in folder.checks)
            strips = "".join(f"<div class=part><b>{p}</b> ({frames[p]} frames{', loops' if p in ('still', 'knife_held', 'end') else ''})"
                             f"<br><img src='img/{imgs[p]}'></div>" for p in PARTS)
            rows.append(f"""
<section>
<h3>{html.escape(s['name'])} / {sun} <span class={'ok' if ok else 'bad'}>{'all checks pass' if ok else f'{len(fails)} check(s) failed'}</span></h3>
<div class=row>
 <div><img class=anim src='img/{imgs['anim']}'><br><small>The parts in order, as the app plays them on cue
 (still, knife_in, knife_held, knife_out, still, throwing at go, end), half size, real time.</small></div>
 <div class=key><b>Answer key</b><ul>{''.join(f'<li>{html.escape(p)}</li>' for p in parts)}</ul>
 <p>Winner: <b>{html.escape(win)}</b>. Folder size {folder.size / 1e6:.2f} MB.</p>
 <details><summary>scene.json</summary><pre>{html.escape(json.dumps(folder.key, indent=1))}</pre></details>
 <details {'open' if not ok else ''}><summary>Checks ({len(folder.checks) - len(fails)}/{len(folder.checks)})</summary><ul class=checks>{checks}</ul></details>
 <p><b>Close-up</b> round the knives' arrival (both boards, 2x):<br><img src='img/{imgs['closeup']}'></p>
 </div>
</div>
<p>Still: the answer key's outer ellipses and bulls in cyan, the cuts in yellow (stuck) or red (bounce-out).</p>
{strips}
</section>""")
        scene_sizes.append((s["name"], size))
        body.append(f"<h2>{html.escape(s['name'])}</h2><p>{html.escape(s['description'])}</p>" + "".join(rows))
    k = first_key
    total = sum(b for _, b in scene_sizes)  # the Quick draw scenes only
    sizes = "".join(f"<li>{html.escape(n)}: {b / 1e6:.1f} MB (4 suns)</li>" for n, b in scene_sizes)
    page = f"""<!DOCTYPE html><html><head><meta charset=utf-8><title>Quick draw scenes: check</title>
<style>body{{font:14px system-ui,sans-serif;margin:20px;max-width:1500px}} .ok{{color:#167a2c}} .bad{{color:#b00020;font-weight:bold}}
.row{{display:flex;gap:20px;align-items:flex-start}} .anim{{width:270px}} .part{{margin:6px 0}} .part img{{max-width:100%}}
section{{border-top:1px solid #ccc;margin-top:18px;padding-top:6px}} pre{{font-size:11px;max-height:300px;overflow:auto;background:#f4f4f4}}
.checks li{{list-style:none;font-size:12px}}</style></head><body>
<h1>Quick draw scenes for Simulation mode</h1>
<p>PROTOTYPE (branch prototype/simulator). Written by <code>quickdraw_report.py</code> from <code>{html.escape(assets)}</code>.
{'<b class=ok>Every check passes.</b>' if all_ok else '<b class=bad>Some checks failed (see below).</b>'}</p>
<ul><li>{k['width']} x {k['height']} portrait, {k['fps']} fps, JPEG frames in .tfrm parts</li>
<li>Total {total / 1e6:.1f} MB for {len(index['scenes'])} scenes x 4 suns</li>{sizes}</ul>
{''.join(body)}
</body></html>"""
    with open(os.path.join(OUT, "report.html"), "w", encoding="utf-8") as f:
        f.write(page)
    print(f"{'all checks pass' if all_ok else 'CHECKS FAILED'}; total {total / 1e6:.1f} MB; {os.path.join(OUT, 'report.html')}")
    sys.exit(0 if all_ok else 1)


if __name__ == "__main__":
    main()
