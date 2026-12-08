"""PROTOTYPE (round 9): the log round's face, painted, as textures.

Plain Python (numpy, scipy, PIL), run before Blender. Starts from a CC0
scan of a real tree end (ambientCG TreeEnd003: end grain, growth rings,
radial cracks, bark rim) and adds what a throwing board has:
  - weathering (Mark's boards are grey-brown),
  - extra radial cracks (checking from the bark inwards),
  - knife-hole scars, thickest round the middle,
  - the painted rings, soaked unevenly into the grain and worn by knives:
      ikthof:  solid rings (5 red bull, 4 wood, 3 black, 2 wood, 1 black),
               hand-painted, to near the edge (the IKTHOF reference);
      marks:   stencilled, sprayed: a red bull, black rings 3 and 1 in arcs
               with gaps (Mark's boards, test/fixtures/marks_boards/).
Writes albedo (linear, 16-bit), roughness, height (16-bit) and board.json
(the outline, the scale and the painted ring radii: the declared geometry
the answer key uses; nothing is measured from the picture).
"""
from __future__ import annotations

import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

ASSETS = os.environ.get("SIM_ASSETS", "C:/dev/tools/sim-assets")
N = 2048
BOARD_DIAMETER = 0.60  # metres, mean across the outline

# painted ring edges as fractions of the target radius (ring 5 inside the first)
# IKTHOF / KATTA: rings 10-50 cm across, equal steps (the app's TargetModel.katta). Mark's boards measure
# the same within a sprayed edge (bull 0.19, test/fixtures/marks_boards/truth.json), taken as 0.2.
EDGES = {"ikthof": [0.2, 0.4, 0.6, 0.8, 1.0], "marks": [0.2, 0.40, 0.60, 0.80, 1.0]}
# target radius as a fraction of the board's mean radius (IKTHOF: 25 cm on a 60 cm log)
TARGET_FRAC = {"ikthof": 0.8333, "marks": 0.69}


def srgb_to_lin(x):
    return np.where(x <= 0.04045, x / 12.92, ((x + 0.055) / 1.055) ** 2.4)


def noise(rng, size, n=N, octaves=4, persistence=0.5):
    """Fractal value noise in [0, 1], `size` the coarsest cell count."""
    out = np.zeros((n, n), np.float32)
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        c = int(size * 2 ** o)
        g = rng.random((c + 3, c + 3)).astype(np.float32)
        z = ndimage.zoom(g, (n + 2 * n / c) / (c + 3), order=3)[: n, : n]
        out += amp * z
        tot += amp
        amp *= persistence
    out /= tot
    lo, hi = np.percentile(out, [1, 99])
    return np.clip((out - lo) / (hi - lo + 1e-6), 0, 1)


def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def outline(mask):
    ys, xs = np.nonzero(mask > 0.5)
    cx, cy = xs.mean(), ys.mean()
    rs = []
    for k in range(360):
        a = math.radians(k)
        r = 0.0
        for rr in np.arange(200, N * 0.7, 1.0):
            x, y = int(cx + rr * math.cos(a)), int(cy + rr * math.sin(a))
            if not (0 <= x < N and 0 <= y < N) or mask[y, x] < 0.5:
                break
            r = rr
        rs.append(r)
    rs = np.array(rs)
    # smooth a little: the bark's jaggies stay in the texture, not the mesh
    rs = ndimage.uniform_filter1d(rs, 5, mode="wrap")
    return cx, cy, rs


def draw_crack(draw_h, draw_d, cx, cy, a0, r0, r1, w0, w1, rng, px_per_m):
    """A radial crack from r0 to r1 (pixels), wandering, width w0 -> w1 px."""
    pts = []
    a = a0
    steps = 60
    for i in range(steps + 1):
        t = i / steps
        r = r0 + (r1 - r0) * t
        a += rng.normal(0, 0.012)
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a), w0 + (w1 - w0) * t))
    for (x0, y0, wa), (x1, y1, wb) in zip(pts, pts[1:]):
        w = max(1, int(round((wa + wb) / 2)))
        draw_h.line([(x0, y0), (x1, y1)], fill=0, width=w)
        draw_d.line([(x0, y0), (x1, y1)], fill=255, width=w + 2)


def make(style: str, seed: int, out: str, weathered: bool | None = None):
    rng = np.random.default_rng(seed)
    if weathered is None:
        weathered = style == "marks"
    src = f"{ASSETS}/tex/TreeEnd003/TreeEnd003_2K-JPG_"
    col = srgb_to_lin(np.asarray(Image.open(src + "Color.jpg").convert("RGB"), np.float32) / 255)
    mask = np.asarray(Image.open(src + "Opacity.jpg").convert("L"), np.float32) / 255
    rough0 = np.asarray(Image.open(src + "Roughness.jpg").convert("L"), np.float32) / 255
    disp0 = np.asarray(Image.open(src + "Displacement.jpg").convert("L"), np.float32) / 255

    cx, cy, rs = outline(mask)
    r_mean = float(rs.mean())
    px_per_m = 2 * r_mean / BOARD_DIAMETER
    # paint centred between the outline's centroid and the pith (seen in the scan)
    pith = (1160.0, 1048.0)
    pcx, pcy = (cx + pith[0]) / 2, (cy + pith[1]) / 2
    yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)
    rr = np.hypot(xx - pcx, yy - pcy)
    ang = np.arctan2(yy - pcy, xx - pcx)

    lum = col.mean(axis=2)
    grain = (lum - ndimage.gaussian_filter(lum, 6)) / (lum.std() + 1e-6)  # fine earlywood/latewood

    # weathering
    if weathered:
        grey = lum[..., None] * np.array([1.0, 0.9, 0.76], np.float32)
        col = 0.5 * col + 0.5 * grey
        dirt = 0.62 + 0.38 * noise(rng, 6)
        streak = ndimage.gaussian_filter(rng.random((N, N)).astype(np.float32), (1, 30))
        streak = (streak - streak.mean()) / (streak.std() + 1e-6)
        col = col * (dirt * (1 + 0.08 * streak))[..., None] * 0.42
    else:
        col = col * (0.85 + 0.15 * noise(rng, 5))[..., None] * 0.9

    height = 0.5 + 0.18 * (disp0 - 0.5)
    hmask = Image.new("L", (N, N), 255)  # 0 where cracked or holed
    dmask = Image.new("L", (N, N), 0)  # dark around them
    dh, dd = ImageDraw.Draw(hmask), ImageDraw.Draw(dmask)

    # extra radial cracks: one or two big checks from the bark, a few small ones
    big = rng.integers(1, 3)
    for _ in range(big):
        a0 = rng.uniform(-math.pi, math.pi)
        k = int(math.degrees(a0)) % 360
        edge = rs[k]
        draw_crack(dh, dd, cx, cy, a0, edge + 5, edge * rng.uniform(0.25, 0.5),
                   rng.uniform(9, 16), 1.5, rng, px_per_m)
    for _ in range(rng.integers(5, 10)):
        a0 = rng.uniform(-math.pi, math.pi)
        edge = rs[int(math.degrees(a0)) % 360]
        draw_crack(dh, dd, cx, cy, a0, edge + 3, edge * rng.uniform(0.75, 0.92),
                   rng.uniform(3, 6), 1, rng, px_per_m)

    # knife-hole scars: slits 12-28 mm long, 0.7-1.6 mm wide, clustered in the middle
    t_px = TARGET_FRAC[style] * r_mean
    n_scar = int(rng.integers(220, 340))
    for _ in range(n_scar):
        r = abs(rng.normal(0, 0.55)) * t_px
        if r > 0.98 * r_mean:
            continue
        a = rng.uniform(-math.pi, math.pi)
        x, y = pcx + r * math.cos(a), pcy + r * math.sin(a)
        L = rng.uniform(0.008, 0.022) * px_per_m
        o = rng.normal(math.pi / 2, 0.6)  # throwers' blades stand mostly upright
        w = max(1, int(round(rng.uniform(0.0004, 0.0011) * px_per_m)))
        dx, dy = 0.5 * L * math.cos(o), 0.5 * L * math.sin(o)
        dh.line([(x - dx, y - dy), (x + dx, y + dy)], fill=0, width=w)
        dd.line([(x - dx * 1.1, y - dy * 1.1), (x + dx * 1.1, y + dy * 1.1)], fill=255, width=w + 3)

    holes = 1 - np.asarray(hmask, np.float32) / 255
    holes = ndimage.gaussian_filter(holes, 0.7)
    dark = ndimage.gaussian_filter(np.asarray(dmask, np.float32) / 255, 2.0)
    scar_density = ndimage.gaussian_filter(dark, 25)

    # paint
    e = np.array(EDGES[style]) * t_px
    paint_a = np.zeros((N, N), np.float32)
    paint_col = np.zeros((N, N, 3), np.float32)
    red = np.array([0.42, 0.018, 0.016], np.float32)
    black = np.array([0.022, 0.021, 0.02], np.float32)
    if style == "ikthof":
        wob = (noise(rng, 24, octaves=3) - 0.5) * 0.006 * px_per_m  # brush wobble, +-3 mm
        rw = rr + wob
        soft = 0.0015 * px_per_m
        bands = [(0, e[0], red), (e[1], e[2], black), (e[3], e[4] + 0.03 * px_per_m, black)]
        for r0, r1, c in bands:
            a = smooth(r0 - soft, r0 + soft, rw) * (1 - smooth(r1 - soft, r1 + soft, rw)) if r0 > 0 \
                else 1 - smooth(r1 - soft, r1 + soft, rw)
            paint_col = paint_col * (1 - a[..., None]) + c * a[..., None]
            paint_a = np.maximum(paint_a, a)
        cover = 0.98
    else:
        rot = rng.uniform(0, math.pi / 2)
        bridge = 0.024 * px_per_m  # stencil bridges ~24 mm wide
        soft = 0.0022 * px_per_m  # sprayed edge
        def arcs(r0, r1, offset):
            a = smooth(r0 - soft, r0 + soft, rr) * (1 - smooth(r1 - soft, r1 + soft, rr))
            rm = (r0 + r1) / 2
            g = np.ones_like(a)
            for k in range(4):
                ga = rot + offset + k * math.pi / 2 + rng.normal(0, 0.05)
                d = np.abs(np.angle(np.exp(1j * (ang - ga)))) * rm  # arc distance, px
                g *= smooth(bridge / 2 - soft, bridge / 2 + soft, d)
            return a * g
        b3 = arcs(e[1], e[2], 0.0)
        b1 = arcs(e[3], e[4], math.pi / 4)
        bull = 1 - smooth(e[0] - 2.2 * soft, e[0] + 2.2 * soft, rr + (noise(rng, 30, octaves=2) - 0.5) * 6)
        # overspray: speckle just outside each edge
        spk = (rng.random((N, N)) < 0.04).astype(np.float32)
        spk = ndimage.gaussian_filter(spk, 0.8) * 3
        near3 = ndimage.gaussian_filter(np.maximum(b3, b1), 6) * (1 - np.maximum(b3, b1))
        near5 = ndimage.gaussian_filter(bull, 7) * (1 - bull)
        for a, c in ((b3, black), (b1, black), (np.clip(spk * near3, 0, 0.8), black), (bull, red),
                     (np.clip(spk * near5, 0, 0.8), red)):
            paint_col = paint_col * (1 - a[..., None]) + c * a[..., None]
            paint_a = np.maximum(paint_a, a)
        # a few stray red marks (Mark's boards have them round ring 4/3)
        for _ in range(rng.integers(2, 5)):
            r = rng.uniform(e[1] * 0.9, e[2] * 1.05)
            a0 = rng.uniform(-math.pi, math.pi)
            mx, my = pcx + r * math.cos(a0), pcy + r * math.sin(a0)
            blot = np.exp(-((xx - mx) ** 2 + (yy - my) ** 2) / (2 * (0.006 * px_per_m) ** 2))
            blot = np.clip(blot * 1.3, 0, 0.85)
            paint_col = paint_col * (1 - blot[..., None]) + red * blot[..., None]
            paint_a = np.maximum(paint_a, blot)
        cover = 0.96

    # soaked unevenly: thin on hard latewood, deep on open earlywood, worn by knives
    absorb = np.clip(0.55 + 0.25 * grain + 0.35 * (noise(rng, 40, octaves=3) - 0.5), 0, 1)
    wear = smooth(0.72, 1.0, noise(rng, 60, octaves=3) * 0.65 + scar_density * 5)
    a = paint_a * cover * (0.86 + 0.14 * absorb) * (1 - 0.45 * wear)
    # the grain shows through the paint: soaked deeper (darker) in open wood
    paint_col = paint_col * np.clip(0.8 + 0.35 * (lum / lum.mean() - 1) + 0.15 * grain, 0.5, 1.4)[..., None]
    a *= (1 - holes)  # no paint seen down a crack or hole
    # paint darkens the wood under it a little even where thin
    under = col * (1 - 0.25 * paint_a[..., None])
    alb = under * (1 - a[..., None]) + paint_col * a[..., None]
    # cracks and holes: dark, fibres torn lighter at their lips
    lip = np.clip(dark - holes, 0, 1)
    alb = alb * (1 - 0.6 * holes[..., None]) * (1 + 0.2 * lip[..., None])
    alb = np.clip(alb, 0, 1)

    height = height - 0.35 * holes - 0.03 * dark + 0.01 * a
    rough = np.clip(0.55 + 0.35 * rough0, 0, 1) * (1 - a) + (0.55 + 0.1 * noise(rng, 50, octaves=2)) * a
    rough = np.clip(rough + 0.15 * holes, 0, 1)

    os.makedirs(out, exist_ok=True)
    save_rgb16(f"{out}/albedo.png", alb)  # PIL can't write 16-bit RGB
    Image.fromarray((np.clip(height, 0, 1) * 65535).astype(np.uint16)).save(f"{out}/height.png")
    Image.fromarray((np.clip(rough, 0, 1) * 255).astype(np.uint8)).save(f"{out}/rough.png")
    board = {
        "style": style, "seed": seed, "weathered": weathered,
        "textureSize": N, "pxPerMetre": px_per_m,
        "outlineCentrePx": [cx, cy], "outlineRadiusPx": rs.round(2).tolist(),
        "paintCentrePx": [pcx, pcy],
        "targetRadiusMetres": t_px / px_per_m,
        "ringEdgesMetres": (e / px_per_m).tolist(),
        "ringEdgesFraction": EDGES[style],
        "note": "ring edges are outer edges of rings 5,4,3,2,1 (metres from the paint centre on the face)",
    }
    with open(f"{out}/board.json", "w") as f:
        json.dump(board, f, indent=1)
    return board


def save_rgb16(path, rgb):
    """16-bit RGB PNG writer (PIL lacks one): numpy + zlib."""
    import struct
    import zlib
    h, w, _ = rgb.shape
    data = (np.clip(rgb, 0, 1) * 65535 + 0.5).astype(">u2")
    raw = b"".join(b"\x00" + data[y].tobytes() for y in range(h))
    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 16, 2, 0, 0, 0)) \
        + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


if __name__ == "__main__":
    style, seed, out = sys.argv[1], int(sys.argv[2]), sys.argv[3]
    b = make(style, seed, out)
    print(json.dumps({k: v for k, v in b.items() if k != "outlineRadiusPx"}, indent=1))
