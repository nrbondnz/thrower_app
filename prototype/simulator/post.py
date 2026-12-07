"""PROTOTYPE simulator: the post step and the packer.

Throwaway (branch prototype/simulator). Renderer-blind: takes linear RGB
frames from any renderer and does what a phone camera does to them:
exposure, sensor grain (worse in the dark), a little noise reduction, sRGB,
and JPEG (4:2:0, as phones save frames). Then packs the frames into the
`.tfrm` layout written out in FORMAT.md (not the app's code).
"""
from __future__ import annotations

import io
import os
import struct

import numpy as np
from PIL import Image, ImageFilter

F32 = np.float32
DAY_SCALE = 0.26  # the exposure a bright day needs; gain is relative to it
MAX_SCALE = 6.0  # a phone can't brighten the dark without limit


def exposure(linear) -> tuple[float, float]:
    """Auto exposure: scale so the median brightness lands mid-grey; and the
    sensor gain that implies (1 = bright day)."""
    lum = linear[..., 0] * 0.2126 + linear[..., 1] * 0.7152 + linear[..., 2] * 0.0722
    med = float(np.median(lum))
    scale = min(0.18 / max(med, 1e-6), MAX_SCALE)
    return scale, max(1.0, scale / DAY_SCALE)


def finish(linear, scale, gain, rng, quality=85) -> bytes:
    x = linear * F32(scale)
    sigma = np.sqrt(0.00025 * np.clip(x, 0, None) * gain + 0.000004 * gain * gain).astype(F32)
    x = x + rng.standard_normal(x.shape, dtype=F32) * sigma
    x = np.clip(x, 0, 1)
    srgb = np.where(x <= 0.0031308, 12.92 * x, 1.055 * np.power(x, 1 / 2.4) - 0.055)
    img = Image.fromarray((srgb * 255 + 0.5).astype(np.uint8), "RGB")
    if gain > 3:
        img = img.filter(ImageFilter.GaussianBlur(radius=min(1.2, 0.25 * gain ** 0.5)))
    buf = io.BytesIO()
    img.save(buf, format="JPEG", quality=quality, subsampling=2)
    return buf.getvalue()


def pack(path, width, height, fps, jpeg_files):
    """Writes a `.tfrm` from JPEG files on disk (in frame order)."""
    jpegs = []
    for f in jpeg_files:
        with open(f, "rb") as inp:
            jpegs.append(inp.read())
    pack_jpegs(path, width, height, fps, jpegs)


def pack_jpegs(path, width, height, fps, jpegs):
    """Writes a `.tfrm` from JPEG bytes (in frame order)."""
    offsets = [0]
    for j in jpegs:
        offsets.append(offsets[-1] + len(j))
    with open(path, "wb") as out:
        out.write(b"TFRM")
        out.write(struct.pack("<HHHHI", 1, width, height, fps, len(jpegs)))
        out.write(struct.pack(f"<{len(offsets)}I", *offsets))
        for j in jpegs:
            out.write(j)
