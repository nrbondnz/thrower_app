"""PROTOTYPE simulator: build report.html from the rendered scenes and the
app's results (test/prototype/sim_replay_test.dart). Throwaway.

    python prototype/simulator/report.py
"""
from __future__ import annotations

import base64
import html
import io
import json
import os

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out")
BAR = {"found": 0.98, "exact": 0.95, "false_per_100": 1.0, "bounces": 0.95, "visits": 1.0}


def img_tag(path, width=640, crop=None):
    im = Image.open(path)
    if crop:
        im = im.crop(crop)
    im.thumbnail((width, width))
    buf = io.BytesIO()
    im.save(buf, "JPEG", quality=82)
    return f'<img src="data:image/jpeg;base64,{base64.b64encode(buf.getvalue()).decode()}" alt="">'


THROW_KINDS = {"stuck", "bounceOut"}
SLACK = 1.0


def measure(key, seen):
    """What the app saw against the answer key, one to one by time (the same
    rule as the app-side harness, recomputed here as the single source)."""
    def overlaps(s, e):
        return s["start"] <= e["settled"] + SLACK and s["settled"] >= e["time"] - SLACK
    used, rows = set(), []
    m = {k: 0 for k in ("stuck", "found", "exact", "bounces", "bouncesRight", "visits", "visitsSeen", "throws")}
    for e in key["events"]:
        if e["kind"] == "calibrationKnife" or e.get("calibration"):
            continue  # the calibration knife step isn't throwing
        if e["kind"] == "visit":
            m["visits"] += 1
            if any(s["board"] == e["board"] and s["kind"] == "boardVisit" and overlaps(s, e) for s in seen):
                m["visitsSeen"] += 1
            continue
        m["throws"] += 1
        match = next((i for i, s in enumerate(seen) if i not in used and s["board"] == e["board"]
                      and s["kind"] in THROW_KINDS and overlaps(s, e)), None)
        if match is not None:
            used.add(match)
        s = None if match is None else seen[match]
        if e["kind"] == "stuck":
            m["stuck"] += 1
            if s and s["kind"] == "stuck":
                m["found"] += 1
                m["exact"] += s["score"] == e["score"]
        else:
            m["bounces"] += 1
            m["bouncesRight"] += bool(s and s["kind"] == "bounceOut")
        rows.append({**e, "seen": s})
    false = [s for i, s in enumerate(seen) if i not in used and s["kind"] in THROW_KINDS]
    m["falseThrows"] = len(false)
    return m, rows, false


def pct(a, b):
    return None if not b else a / b


LIGHT_WORDS = {"good": "Light: Good", "ringsHardToSee": "Rings hard to see", "flicker": "Flickering",
               "tooDark": "Too dark", "glare": "Glare", "checking": "Checking"}


def cell(value, ok, fmt="{:.0%}", counts=None):
    if value is None:
        return '<td class="na">–</td>'
    extra = f" <small>({counts[0]}/{counts[1]})</small>" if counts else ""
    return f'<td class="{"pass" if ok else "fail"}">{fmt.format(value)}{extra}</td>'


def md(text):
    """Just enough markdown: ## headings, - bullets, **bold**, `code`, paragraphs."""
    out, in_list = [], False
    for line in text.splitlines():
        line = html.escape(line)
        while "**" in line:
            line = line.replace("**", "<strong>", 1).replace("**", "</strong>", 1)
        while "`" in line:
            line = line.replace("`", "<code>", 1).replace("`", "</code>", 1)
        if line.startswith("- "):
            if not in_list:
                out.append("<ul>")
                in_list = True
            out.append(f"<li>{line[2:]}</li>")
            continue
        if in_list:
            out.append("</ul>")
            in_list = False
        if line.startswith("## "):
            out.append(f"<h2>{line[3:]}</h2>")
        elif line.startswith("### "):
            out.append(f"<h3>{line[4:]}</h3>")
        elif line.strip():
            out.append(f"<p>{line}</p>")
    if in_list:
        out.append("</ul>")
    return "\n".join(out)


def main():
    scenes = []
    for name in sorted(os.listdir(OUT)):
        d = os.path.join(OUT, name)
        kf, rf = os.path.join(d, "answer_key.json"), os.path.join(d, "app_results.json")
        if not os.path.exists(kf):
            continue
        key = json.load(open(kf, encoding="utf-8"))
        res = json.load(open(rf, encoding="utf-8")) if os.path.exists(rf) else None
        scenes.append((name, d, key, res))

    rows = []
    for name, d, key, res in scenes:
        if not res:
            rows.append(f"<tr><th>{name}</th><td colspan=7 class=na>not replayed</td></tr>")
            continue
        s, _, _ = measure(key, res["seen"])
        found = pct(s["found"], s["stuck"])
        exact = pct(s["exact"], s["found"])
        false100 = 100 * s["falseThrows"] / max(s["throws"], 1)
        bounces = pct(s["bouncesRight"], s["bounces"])
        visits = pct(s["visitsSeen"], s["visits"])
        right_size = [c["found"] and abs(c["outerWidthPx"] / c["keyWidthPx"] - 1) <= 0.1 for c in res["calibration"]]
        lights = [LIGHT_WORDS.get(x, x) for x in sorted(set(res["light"]) - {"checking"})] or ["Checking"]
        rows.append(
            f"<tr><th>{name}</th>"
            f'<td class="{"pass" if all(right_size) else "fail"}">{sum(right_size)} of {len(right_size)}</td>'
            + cell(found, found is not None and found >= BAR["found"], counts=(s["found"], s["stuck"]))
            + cell(exact, exact is not None and exact >= BAR["exact"], counts=(s["exact"], s["found"]))
            + cell(false100, false100 <= BAR["false_per_100"], "{:.1f}", counts=(s["falseThrows"], s["throws"]))
            + cell(bounces, bounces is not None and bounces >= BAR["bounces"], counts=(s["bouncesRight"], s["bounces"]))
            + cell(visits, visits is not None and visits >= BAR["visits"], counts=(s["visitsSeen"], s["visits"]))
            + f"<td>{html.escape(', '.join(lights))}</td></tr>"
        )

    sections = []
    for name, d, key, res in scenes:
        b0 = key["boards"][0]["image"]
        boards = ", ".join(f'{b["id"]} {b["image"]["widthPx"]:.0f} px across, {b["image"]["offStraightDegrees"]}° off straight'
                           for b in key["boards"])
        prev = os.path.join(d, "preview")
        pics = "".join(f"<figure>{img_tag(os.path.join(prev, p + '.jpg'))}<figcaption>{p}</figcaption></figure>"
                       for p in ("empty", "knives", "collecting") if os.path.exists(os.path.join(prev, p + ".jpg")))
        # A full-resolution close-up of the left board with knives in.
        cx, cy = b0["centre"]
        half = int(b0["widthPx"] * 0.75)
        close = img_tag(os.path.join(prev, "knives.jpg"), 520, (int(cx - half), int(cy - half), int(cx + half), int(cy + half))) \
            if os.path.exists(os.path.join(prev, "knives.jpg")) else ""
        L = key["light"]
        body = [f"<h2 id={name}>{name}</h2><p>{html.escape(key['description'])}</p>",
                f"<p class=meta>{key['recording']['width']}×{key['recording']['height']}, {key['recording']['fps']} fps, "
                f"{key['recording']['frames']} frames ({key['recording']['frames'] / key['recording']['fps']:.0f} s). "
                f"Light: {L['condition']}, exposure gain ×{L['exposureGain']} (1 = bright day). Boards: {boards}.</p>",
                f'<div class=pics>{pics}</div><div class=close><figure>{close}<figcaption>left board, full resolution</figcaption></figure></div>']
        if res:
            _, throw_rows, false_throws = measure(key, res["seen"])
            tr = []
            for r in throw_rows:
                seen = r["seen"]
                truth = f'{r["kind"]} {r["score"]}' + (" (on a line)" if r.get("lineTouch") else "")
                kn = r.get("knife")
                knife = "" if not kn else (("slim, " if kn["slim"] else "") + ("straight in, " if kn["straight"] else
                                           f'{abs(kn["pitchDegrees"]):.0f}° tilt, ') + f'{kn["footprintPx"]} px')
                if seen is None:
                    app, ok = "not seen", False
                else:
                    app = f'{seen["kind"]} {seen["score"] if seen["score"] is not None else ""}'.strip()
                    ok = seen["kind"] == r["kind"] and (r["kind"] != "stuck" or seen["score"] == r["score"])
                tr.append(f'<tr class="{"ok" if ok else "bad"}"><td>{r["board"]}</td><td>{r["round"]}.{r["throw"]}</td>'
                          f'<td>{r["time"]:.1f} s</td><td>{truth}</td><td>{knife}</td><td>{app}</td></tr>')
            body.append("<details><summary>Every throw: the answer key and what the app saw</summary>"
                        "<table class=throws><tr><th>Board</th><th>Throw</th><th>At</th><th>Answer key</th><th>Knife<br><small>footprint</small></th><th>App</th></tr>"
                        + "".join(tr) + "</table></details>")
            sized = [r for r in throw_rows if r["kind"] == "stuck" and r.get("knife")]
            if sized:
                fps_ = sorted(r["knife"]["footprintPx"] for r in sized)
                found_ = sum(1 for r in sized if r["seen"] and r["seen"]["kind"] == "stuck")
                exact_ = sum(1 for r in sized if r["seen"] and r["seen"]["kind"] == "stuck" and r["seen"]["score"] == r["score"])
                body.append(f"<p class=meta>Stuck knives cover {fps_[0]}–{fps_[-1]} px on screen (median {fps_[len(fps_) // 2]}); "
                            f"{found_} of {len(sized)} found, {exact_} scored exactly.</p>")
            if false_throws:
                ft = ", ".join(f'{f["board"]} {f["kind"]} at {f["start"]:.1f} s' for f in false_throws)
                body.append(f"<p class=meta>Throws the app reported that didn't happen: {html.escape(ft)}.</p>")
            cal = "; ".join(
                f'{c["board"]}: found, centre {c["outerCentreErrorPx"]:.1f} px off, {c["outerWidthPx"]:.0f} px wide (key {c["keyWidthPx"]:.0f})'
                if c["found"] else f'{c["board"]}: not found ({html.escape(str(c.get("reason")))})' for c in res["calibration"])
            body.append(f"<p class=meta>Calibration from a tap on each bull: {cal}.</p>")
        sections.append("\n".join(body))

    findings = open(os.path.join(HERE, "FINDINGS.md"), encoding="utf-8").read() if os.path.exists(os.path.join(HERE, "FINDINGS.md")) else ""
    page = f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Simulator prototype</title>
<style>
body {{ font: 16px/1.5 system-ui, -apple-system, Segoe UI, sans-serif; color: #1d232a; max-width: 1060px; margin: 2rem auto; padding: 0 1.2rem; }}
h1 {{ font-size: 1.7rem; margin-bottom: .2rem; }} h2 {{ margin-top: 2.4rem; border-top: 1px solid #e3e6ea; padding-top: 1.2rem; }}
.tag {{ display: inline-block; background: #fff3d6; color: #7a5200; padding: .1rem .5rem; border-radius: 4px; font-size: .85rem; }}
table {{ border-collapse: collapse; margin: 1rem 0; font-size: .92rem; }} th, td {{ padding: .35rem .6rem; border-bottom: 1px solid #e3e6ea; text-align: left; }}
td.pass {{ color: #0b6b2f; font-weight: 600; }} td.fail {{ color: #b3261e; font-weight: 600; }} td.na {{ color: #888; }}
tr.bad td {{ color: #b3261e; }} .meta {{ color: #555; font-size: .92rem; }}
.pics {{ display: flex; gap: .6rem; flex-wrap: wrap; }} figure {{ margin: 0; }} figure img {{ width: 330px; border-radius: 4px; display: block; }}
.close figure img {{ width: 420px; margin-top: .6rem; }} figcaption {{ font-size: .8rem; color: #666; }}
code {{ background: #f2f4f6; padding: 0 .25rem; border-radius: 3px; }} details {{ margin: .6rem 0; }}
</style></head><body>
<h1>Simulator prototype</h1>
<p><span class=tag>PROTOTYPE · throwaway · branch prototype/simulator · 2026-12-06</span></p>
<p>Can an <strong>independent</strong> simulator (Python, sharing no code with the app) render the supported setup, with an exact answer key, so that the app can be measured against the scoring bar without waiting for real footage? Each scene below was rendered from a declared scene, then played through two-target Play's own path in the app (a tap on each bull, a throw watcher per board).</p>
<h2>Against the scoring bar</h2>
<table><tr><th>Scene</th><th>Rings found at the right size<br><small>within 10%</small></th><th>Sticks found<br><small>bar 98%</small></th><th>Scored exactly<br><small>bar 95% of found</small></th><th>False throws per 100<br><small>bar ≤ 1</small></th><th>Bounce-outs right<br><small>bar 95%</small></th><th>Collections seen<br><small>bar all</small></th><th>Light check said</th></tr>
{''.join(rows)}</table>
{md(findings)}
{''.join(sections)}
</body></html>"""
    path = os.path.join(HERE, "report.html")
    with open(path, "w", encoding="utf-8") as f:
        f.write(page)
    print(path)


if __name__ == "__main__":
    main()
