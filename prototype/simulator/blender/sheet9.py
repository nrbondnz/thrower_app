"""PROTOTYPE (round 9): the comparison sheet for Nigel's look check.

  python sheet9.py <out.png> [mark_board.jpg] [live_frame.png]

One row per knife type. First column: real footage at the same scale
(Mark's stencilled board; a real stuck knife from the live-camera clip;
a close-up of Mark's paint and grain). Then, for each light, the board as
the app crops it (480 x 480 of the 1080p frame) and a close-up round the
knife (128 x 128 px of the frame), unmarked, with the true ring underneath.
"""
from __future__ import annotations

import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
SHOTS = f"{os.path.dirname(HERE)}/out/r9/shots"
REPO = os.environ.get("THROWER_REPO", "C:/dev/flutter_projs/thrower_app")
TILE = 400
BOARD_CROP = 480
CLOSE = 128
TEXT_H = 64
LIGHT_NAMES = {"sun": "Sunny-side slant (clear sun)", "high": "High sun", "overcast": "Overcast"}


def font(n):
    try:
        return ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", n)
    except OSError:
        return ImageFont.load_default(n)


def crop_scaled(im, cx, cy, size_src, out=TILE):
    h = size_src / 2
    return im.crop((int(cx - h), int(cy - h), int(cx + h), int(cy + h))).resize((out, out), Image.BICUBIC)


def ring1_px(key):
    cx, cy = key["boardCentrePx"]
    pts = key["ringEdgesPx"][4]
    return float(np.mean([math.hypot(x - cx, y - cy) for x, y in pts]))


def main():
    out = sys.argv[1]
    mark = sys.argv[2] if len(sys.argv) > 2 and sys.argv[2] else f"{REPO}/test/fixtures/marks_boards/frame-1s.jpg"
    live = sys.argv[3] if len(sys.argv) > 3 else None
    lights = list(LIGHT_NAMES)
    kinds = ["steel", "cord", "black"]
    cols = 1 + 2 * len(lights)
    W = cols * (TILE + 8) + 8
    Hh = 70 + len(kinds) * (TILE + TEXT_H + 12) + 60
    sheet = Image.new("RGB", (W, Hh), (24, 24, 26))
    d = ImageDraw.Draw(sheet)
    f_big, f, f_small = font(26), font(19), font(15)
    d.text((10, 8), "Round 9 look check: Blender (Cycles) renders + phone post step, against real footage. "
                    "Could you score each close-up by eye? The true ring is under each.", fill=(235, 235, 235), font=f)
    x = 8 + TILE + 8
    for li in lights:
        d.text((x + 4, 40), LIGHT_NAMES[li], fill=(255, 220, 120), font=f)
        x += 2 * (TILE + 8)

    mk = Image.open(mark).convert("RGB")
    mt = json.load(open(f"{REPO}/test/fixtures/marks_boards/truth.json"))["middle"]
    mcx = mt["centre"][0] + mt["fullFrameOffset"][0]
    mcy = mt["centre"][1] + mt["fullFrameOffset"][1]
    mr1 = mt["edges"]["1.0"]
    lv = Image.open(live).convert("RGB") if live else None

    y = 70
    for kind in kinds:
        keys = {li: json.load(open(f"{SHOTS}/{kind}_{li}.json")) for li in lights}
        # the reference: Mark's board scaled to the sun shot's ring size
        k0 = keys["sun"]
        s = ring1_px(k0) / mr1  # sim px per Mark px
        if kind == "steel":
            ref = crop_scaled(mk, mcx, mcy, BOARD_CROP / s)
            cap = ["REAL: Mark's board (overcast, his phone)", "same scale as the board crops"]
        elif kind == "cord" and lv is not None:
            # live clip: board ~245 px across; ours is 0.6 m
            ppm = ring1_px(k0) / k0["board"]["targetRadiusMetres"]
            sl = (0.6 * ppm) / 245.0
            ref = crop_scaled(lv, 161, 160, BOARD_CROP / sl)
            cap = ["REAL: a stuck knife, live clip (dusk)", "board scaled to the same size"]
        else:
            # close-up of Mark's paint: ring 3/2 edge, right of the bull
            ex = mcx + 0.6 * mr1
            ref = crop_scaled(mk, ex, mcy - 0.1 * mr1, CLOSE / s)
            cap = ["REAL: Mark's board, close-up", "same scale as the close-ups"]
        sheet.paste(ref, (8, y))
        d.text((10, y + TILE + 4), cap[0], fill=(160, 220, 255), font=f_small)
        d.text((10, y + TILE + 24), cap[1], fill=(160, 220, 255), font=f_small)
        x = 8 + TILE + 8
        for li in lights:
            key = keys[li]
            im = Image.open(f"{SHOTS}/{kind}_{li}.jpg").convert("RGB")
            bx, by = key["boardCentrePx"]
            sheet.paste(crop_scaled(im, bx, by, BOARD_CROP), (x, y))
            kn = key["knives"][0]
            ex, ey = kn["entryPx"]
            sheet.paste(crop_scaled(im, ex, ey, CLOSE), (x + TILE + 8, y))
            sp = kn["spec"]
            d.text((x + 4, y + TILE + 4), f"{kind}, {key['board']['style']} board, pitch {sp['pitch']}°",
                   fill=(220, 220, 220), font=f_small)
            d.text((x + 4, y + TILE + 24), f"render {key['timing']['renderSeconds']:.0f} s, "
                   f"sun elev {key['sunElevationDeg']:.0f}°", fill=(150, 150, 150), font=f_small)
            d.text((x + TILE + 12, y + TILE + 4), f"TRUE RING {kn['ringByCut']}", fill=(120, 255, 140), font=f_big)
            d.text((x + TILE + 190, y + TILE + 10),
                   f"(entry in {kn['ringAtEntry']}; higher-ring rule)", fill=(150, 200, 150),
                   font=font(13))
            d.text((x + TILE + 190, y + TILE + 30), f"close-up: {CLOSE} px of the 1080p frame",
                   fill=(150, 150, 150), font=font(13))
            x += 2 * (TILE + 8)
        y += TILE + TEXT_H + 12
    d.text((10, y + 4), "Board crops: 480 x 480 px of the 1920 x 1080 frame (the app's crop), camera 3 m, "
                        "26 mm-equivalent lens, 8-12° off straight. Assets CC0 (Poly Haven, ambientCG).",
           fill=(170, 170, 170), font=f_small)
    sheet.save(out)
    print(out, sheet.size)


if __name__ == "__main__":
    main()
