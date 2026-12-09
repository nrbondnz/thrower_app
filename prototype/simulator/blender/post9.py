"""PROTOTYPE (round 9): the phone camera, after any renderer.

Renderer-blind: takes linear RGB (float, scene-referred: what the lens
gathers) and does what a phone does to it, in order:
  1. lens and demosaic softness (a slight blur),
  2. auto white balance (part grey-world, a little off),
  3. auto exposure (median to mid-grey, protecting highlights),
  4. sensor noise (shot noise plus read noise, worse when gain is high),
  5. light noise reduction on colour,
  6. tone curve (sRGB with a soft shoulder, a mild S-curve),
  7. sharpening (phones over-sharpen: thin halos),
  8. compression (JPEG 4:2:0 standing in for H.264 at phone bitrates; no
     ffmpeg on this PC yet).
"""
from __future__ import annotations

import io

import numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage

F32 = np.float32


def finish(linear, rng, *, quality=78, blur=0.65, wb_error=0.03, sharpen=0.7, target=0.17, noise=0.45, saturation=0.93,
           luma_nr=0.0, fixed=None, encode=True, px=1.0):
    """`px`: pixels per 1080p pixel (2 for 4K, R9_SCALE). The filters widen with it and the
    sensor noise per pixel doubles at 2 (a 1080p pixel averages four 4K ones); the lens is
    taken as a little softer than twice as sharp (blur x1.4, sharpening radius x1.5).
    `fixed`: white balance and exposure from another frame (the set's before frame), so the
    frames of one set are developed alike, as a phone holding its exposure would."""
    x = np.nan_to_num(np.asarray(linear, F32), nan=0, posinf=1e3)
    x = np.clip(x, 0, 1e3)
    # 1. optics
    x = ndimage.gaussian_filter(x, (blur * (1 + 0.4 * (px - 1)), blur * (1 + 0.4 * (px - 1)), 0))
    # 2. white balance: part-way to grey world, plus a small error
    if fixed:
        g = np.array(fixed["wbGains"], F32)
    else:
        mean = x.reshape(-1, 3).mean(axis=0) + 1e-6
        g = (mean.mean() / mean) ** 0.5
        g *= 1 + rng.normal(0, wb_error, 3)
        g = g / g[1]
    x = x * g.astype(F32)
    # 3. exposure
    if fixed:
        scale, gain = fixed["exposureScale"], fixed["gain"]
    else:
        lum = x @ np.array([0.2126, 0.7152, 0.0722], F32)
        scale = target / max(float(np.median(lum)), 1e-6)
        hi = float(np.percentile(lum, 99.7)) * scale
        if hi > 4.0:  # protect highlights a little, as phones do
            scale *= (4.0 / hi) ** 0.35
        gain = max(1.0, scale / 0.9)  # relative sensor gain (ISO)
    x = x * F32(scale)
    # 4. sensor noise in linear space
    sigma = noise * px * np.sqrt(0.00035 * np.clip(x, 0, None) * gain + 0.000003 * gain * gain).astype(F32)
    x = x + rng.standard_normal(x.shape, dtype=F32) * sigma
    # 5. chroma noise reduction (luma kept)
    y = x @ np.array([0.2126, 0.7152, 0.0722], F32)
    c = x - y[..., None]
    c = ndimage.gaussian_filter(c, (1.2 * px, 1.2 * px, 0))
    if luma_nr > 0:  # phones' (and the codec's) luma smoothing, edge-aware: smooth only small differences
        ys = ndimage.gaussian_filter(y, luma_nr)
        d = y - ys
        y = ys + d * np.clip(np.abs(d) / 0.03, 0, 1)
    x = saturation * c + y[..., None]
    # 6. tone: soft shoulder, sRGB, mild S
    x = np.clip(x, 0, None)
    x = np.where(x < 0.8, x, 0.8 + 0.2 * np.tanh((x - 0.8) / 0.2))
    x = np.clip(x, 0, 1)
    s = np.where(x <= 0.0031308, 12.92 * x, 1.055 * np.power(x, 1 / 2.4) - 0.055)
    s = s - 0.07 * np.sin(2 * np.pi * s)  # S-curve: phones add contrast
    img = Image.fromarray((np.clip(s, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB")
    # 7. sharpening
    img = img.filter(ImageFilter.UnsharpMask(radius=1.3 * (1 + 0.5 * (px - 1)), percent=int(sharpen * 100), threshold=2))
    info = {"exposureScale": scale, "gain": gain, "wbGains": [float(v) for v in g]}
    if not encode:
        return img, info
    # 8. compression
    buf = io.BytesIO()
    img.save(buf, format="JPEG", quality=quality, subsampling=2)
    return buf.getvalue(), info


def finish_file(npy, out_jpg, seed=0, **kw):
    lin = np.load(npy).astype(F32)
    data, info = finish(lin, np.random.default_rng(seed), **kw)
    with open(out_jpg, "wb") as f:
        f.write(data)
    return info


if __name__ == "__main__":
    import sys
    print(finish_file(sys.argv[1], sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 0))
