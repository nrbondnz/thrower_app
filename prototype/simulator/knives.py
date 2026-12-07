"""PROTOTYPE (reset plan ticket 15, round 3): realistic throwing knives.
Branch prototype/simulator. Never imports the app (lib/).

Three knife types, from Nigel's photos (2026-12-07):

- "steel": all-steel polished spear-point knife, holes through the handle.
  Mirror-ish: it reflects the sky, the ground and the board, with sharp sun
  glints and a ground bevel either side of the ridge (two facets that reflect
  different things). Some knives worn: rust spots and dull patches.
- "cord": a wide polished leaf blade and a paracord-wrapped handle (khaki,
  olive, brown cord wound diagonally).
- "black": the spear shape, black coated (matt to satin, faint highlights),
  holes, a small light logo, and bare steel along the sharpened edges.

A knife is drawn as thin plates (the blade, the handle) whose outline, with
holes, is a 2D shape in the knife's own coordinates: u along the knife from
the tip (metres), v across its width, w through its thickness. Rays are tested
properly against the plate (the outline is sampled along the ray inside the
slab), so the edges and the holes show from any angle, and the holes let sun
through onto the board.
"""
from __future__ import annotations

import math
from dataclasses import dataclass, field

import numpy as np

F32 = np.float32


@dataclass
class KnifeType:
    name: str
    length: float  # tip to butt, metres
    depth: float  # how far the tip goes into the wood
    blade_end: float  # u where the blade ends and the handle starts
    blade_thick: float
    handle_thick: float
    holes: list = field(default_factory=list)  # (u, radius)
    worn_share: float = 0.0

    def half_width(self, u):
        u = np.asarray(u, np.float64)
        if self.name in ("steel", "black"):
            hw = np.where(u < 0.085, 0.013 * np.clip(u / 0.085, 0, 1) ** 0.75,
                          np.where(u < 0.105, 0.013 + (u - 0.085) / 0.02 * (0.009 - 0.013), 0.009 + (u - 0.105) * 0.008))
            r0 = self.length - 0.012
            butt = np.sqrt(np.clip(0.012 ** 2 - (u - r0) ** 2, 0, None)) * (0.0102 / 0.012)
            return np.where(u > r0, butt, hw)
        # cord: leaf blade, then the wrapped handle with a rounded end
        hw = np.where(u < 0.07, 0.020 * np.clip(u / 0.07, 0, 1) ** 0.6,
                      np.where(u < self.blade_end, 0.020 + (u - 0.07) / (self.blade_end - 0.07) * (0.011 - 0.020), 0.012))
        r0 = self.length - 0.010
        butt = np.sqrt(np.clip(0.010 ** 2 - (u - r0) ** 2, 0, None)) * 1.2
        return np.where(u > r0, np.minimum(butt, 0.012), hw)

    def inside(self, u, v):
        ok = (u >= 0) & (u <= self.length) & (np.abs(v) <= self.half_width(u))
        for hu, r in self.holes:
            ok &= (u - hu) ** 2 + v ** 2 > r * r
        return ok


TYPES = {
    "steel": KnifeType("steel", 0.23, 0.020, 0.105, 0.004, 0.004,
                       holes=[(0.118, 0.0045), (0.142, 0.003), (0.162, 0.003), (0.182, 0.003), (0.207, 0.0045)],
                       worn_share=0.3),
    "black": KnifeType("black", 0.225, 0.020, 0.105, 0.004, 0.004,
                       holes=[(0.118, 0.0045), (0.142, 0.003), (0.162, 0.003), (0.182, 0.003), (0.204, 0.0045)],
                       worn_share=0.3),
    "cord": KnifeType("cord", 0.25, 0.022, 0.115, 0.005, 0.014, worn_share=0.2),
}


@dataclass
class PlacedKnife:
    kind: KnifeType
    entry: np.ndarray  # where the blade meets the board face (world)
    a: np.ndarray  # out of the board towards the butt
    b: np.ndarray  # across the width
    c: np.ndarray  # through the thickness
    worn: bool = False
    seed: int = 0
    contact: float = 1.0  # contact-shadow strength, x the round-3 guess (0.45)

    def world(self, u, v, w=0.0):
        return self.entry + np.multiply.outer(u - self.kind.depth, self.a) + np.multiply.outer(v, self.b) + \
            np.multiply.outer(w, self.c)

    def parts(self):
        k = self.kind
        return [("blade", k.depth, k.blade_end, k.blade_thick), ("handle", k.blade_end, k.length, k.handle_thick)]

    def corners(self):
        k = self.kind
        pts = []
        for u in (k.depth, k.length):
            for v in (-0.021, 0.021):
                for w in (-k.handle_thick / 2, k.handle_thick / 2):
                    pts.append(self.world(np.array(u), np.array(v), np.array(w)))
        return np.array(pts)

    def cut_half_width(self):
        return float(self.kind.half_width(self.kind.depth))


def hit_knife(knife: PlacedKnife, origins, dirs, max_samples=48):
    """First hit of each ray on the knife: (t, u, v, part index, on_face, face
    sign). t is inf where missed. origins: (N,3) or (3,), dirs: (N,3)."""
    n = dirs.shape[0]
    o = np.broadcast_to(np.asarray(origins, np.float64), (n, 3)) - knife.entry
    d = dirs.astype(np.float64)
    ou, ov, ow = o @ knife.a + knife.kind.depth, o @ knife.b, o @ knife.c
    du, dv, dw = d @ knife.a, d @ knife.b, d @ knife.c
    best_t = np.full(n, np.inf)
    best_u = np.zeros(n)
    best_v = np.zeros(n)
    best_p = np.zeros(n, int)
    best_face = np.zeros(n, bool)
    best_sign = np.zeros(n)
    for pi, (_, u0, u1, th) in enumerate(knife.parts()):
        lo = np.full(n, 1e-5)
        hi = np.full(n, np.inf)
        face_t = np.full(n, -np.inf)
        for oo, dd, a0, a1, is_w in ((ou, du, u0, u1, False), (ov, dv, -0.022, 0.022, False), (ow, dw, -th / 2, th / 2, True)):
            with np.errstate(divide="ignore", invalid="ignore"):
                inv = 1.0 / np.where(np.abs(dd) < 1e-12, 1e-12, dd)
            t1, t2 = (a0 - oo) * inv, (a1 - oo) * inv
            tn, tf = np.minimum(t1, t2), np.maximum(t1, t2)
            if is_w:
                face_t = tn
            lo = np.maximum(lo, tn)
            hi = np.minimum(hi, tf)
        cand = np.flatnonzero(hi > lo)
        if cand.size == 0:
            continue
        span_uv = np.hypot(du[cand], dv[cand]) * (hi[cand] - lo[cand])
        k = int(min(max_samples, max(2, math.ceil(float(span_uv.max()) / 0.0008) + 1)))
        frac = (np.arange(k) + 0.5) / k
        frac[0] = 0.0
        ts = lo[cand, None] + (hi[cand] - lo[cand])[:, None] * frac[None, :]
        uu = ou[cand, None] + du[cand, None] * ts
        vv = ov[cand, None] + dv[cand, None] * ts
        ins = knife.kind.inside(uu, vv) & (uu >= u0) & (uu <= u1)
        any_in = ins.any(axis=1)
        first = ins.argmax(axis=1)
        sel = cand[any_in]
        f = first[any_in]
        t_hit = ts[any_in, f]
        better = t_hit < best_t[sel]
        s = sel[better]
        best_t[s] = t_hit[better]
        best_u[s] = uu[any_in, f][better]
        best_v[s] = vv[any_in, f][better]
        best_p[s] = pi
        on_face = (f == 0) & np.isclose(lo[sel], face_t[sel])
        best_face[s] = on_face[better]
        best_sign[s] = -np.sign(dw[s])
    return best_t, best_u, best_v, best_p, best_face, best_sign


# ---- materials ----

def _noise(u, v, seed, scale):
    rng = np.random.default_rng(seed)
    out = np.zeros_like(u)
    for _ in range(4):
        kx, ky = rng.normal(0, 1, 2) / scale
        out += np.sin(u * kx * 2 * math.pi + v * ky * 2 * math.pi + rng.uniform(0, 2 * math.pi))
    return out / 4


def env_radiance(R, light, sun_dir, board_normal):
    """What a mirror sees in direction R: sky above, ground below, and the
    board and fence behind the knife (R towards the board)."""
    amb = light.ambient * np.array(light.ambient_colour, F32)
    sunc = light.sun * np.array(light.sun_colour, F32)
    sky = amb[None, :] * (1.0 + 0.6 * (1 - np.clip(R[:, 1], 0, 1)))[:, None]
    ground = np.array([0.14, 0.15, 0.09], F32)[None, :] * (amb + sunc * max(0.0, float(sun_dir[1])))[None, :]
    wood = np.array([0.42, 0.30, 0.20], F32)[None, :] * (amb + sunc * max(0.0, float(np.dot(board_normal, sun_dir))))[None, :]
    up = np.clip(R[:, 1] * 4 + 0.5, 0, 1)[:, None]
    out = sky * up + ground * (1 - up)
    towards_board = np.clip((-(R @ board_normal)) * 2.5 - 0.5, 0, 1)[:, None]
    return out * (1 - towards_board) + wood * towards_board


def shade_knife(knife: PlacedKnife, pts, view, u, v, part, on_face, face_sign, light, sun_dir, board_normal):
    """Radiance at knife hits (N,3), linear."""
    k = knife.kind
    n = pts.shape[0]
    # Normals: faces (with the bevel on the blade), or the outline's edge.
    nf = face_sign[:, None] * knife.c[None, :]
    hw = k.half_width(u)
    dhw = (k.half_width(u + 1e-4) - k.half_width(u - 1e-4)) / 2e-4
    edge_n = (-dhw)[:, None] * knife.a[None, :] + np.sign(v)[:, None] * knife.b[None, :]
    blade = part == 0
    bevel = np.where(blade, math.tan(math.radians(11)), 0.0) * np.sign(v)
    if k.name == "cord":
        # The wrapped handle is round: tilt its faces' normals across the width.
        bevel = np.where(part == 1, np.clip(v / 0.012, -1, 1) * 1.2, bevel)
    face_n = nf + bevel[:, None] * knife.b[None, :]
    nrm = np.where(on_face[:, None], face_n, edge_n)
    nrm /= np.linalg.norm(nrm, axis=1, keepdims=True) + 1e-12
    cosv = np.clip(np.sum(nrm * view, 1), 0, 1)
    R = 2 * cosv[:, None] * nrm - view
    amb = light.ambient * np.array(light.ambient_colour, F32)
    sunc = light.sun * np.array(light.sun_colour, F32)
    ndl = np.clip(nrm @ sun_dir, 0, None)
    diffuse_light = amb[None, :] + sunc[None, :] * ndl[:, None]
    env = env_radiance(R, light, sun_dir, board_normal)
    rs = np.clip(R @ sun_dir, 0, None)

    def steel(f0, rough_exp, glint):
        return f0 * env + 0.05 * diffuse_light + (glint * light.sun * rs ** rough_exp)[:, None] * np.array(light.sun_colour, F32)

    col = steel(0.62, 500, 25.0)
    if k.name == "steel" or k.name == "cord":
        if knife.worn:
            rust = _noise(u, v, knife.seed, 0.012) > 0.45
            dull = _noise(u, v, knife.seed + 1, 0.02) > 0.2
            rust_col = np.array([0.34, 0.17, 0.08], F32)[None, :] * diffuse_light
            col = np.where(dull[:, None], steel(0.35, 120, 4.0), col)
            col = np.where(rust[:, None], rust_col, col)
    if k.name == "black":
        fres = 0.04 + 0.96 * (1 - cosv) ** 5
        black = 0.035 * diffuse_light + fres[:, None] * env + (0.12 * light.sun * rs ** 40)[:, None] * np.array(light.sun_colour, F32)
        edge_steel = blade & (np.abs(v) > hw - 0.0015) & (u < 0.10)
        if knife.worn:
            edge_steel |= blade & (_noise(u, v, knife.seed, 0.008) > 0.65)  # coating worn through
        logo = on_face & (u > 0.055) & (u < 0.08) & (np.abs(v) < 0.0035) & (np.abs(_noise(u, v, 7, 0.002)) > 0.1)
        black = np.where(logo[:, None], 0.6 * diffuse_light, black)
        col = np.where(edge_steel[:, None], col, black)
    if k.name == "cord":
        # Diagonal wraps, ~5 mm a turn, mottled camo colours, dark grooves.
        phase = (u / 0.005 + v / 0.012 * 0.5) % 1.0
        groove = np.clip(np.abs(phase - 0.5) * 2, 0, 1) ** 6
        palette = np.array([[0.45, 0.42, 0.30], [0.30, 0.32, 0.20], [0.33, 0.25, 0.17], [0.58, 0.55, 0.44]], F32)
        pick = ((_noise(u, v, knife.seed + 5, 0.006) + 1) * 2).astype(int).clip(0, 3)
        alb = palette[pick] * (1 - 0.7 * groove)[:, None]
        cord = alb * diffuse_light
        col = np.where((part == 1)[:, None], cord, col)
    return col.astype(F32)


def knife_shadow_mask(knives, pts, sun_dir):
    """Board points (N,3) in a knife's sun shadow."""
    m = np.zeros(pts.shape[0], bool)
    for kn in knives:
        near = np.linalg.norm(pts - kn.entry, axis=1) < 0.9
        if not near.any():
            continue
        dirs = np.broadcast_to(sun_dir, (int(near.sum()), 3))
        t, *_ = hit_knife(kn, pts[near] + sun_dir * 1e-4, dirs)
        m[np.flatnonzero(near)[np.isfinite(t)]] = True
    return m


def draw_knives(renderer, layers, knives):
    """Contact shadows, sun shadows, then the knives, into a Renderer's layers."""
    light = renderer.light
    sun_dir = renderer.sun_dir.astype(np.float64)
    h, w = layers.depth.shape
    board = renderer.scene.boards[0]
    n_board, _, _ = board.frame()
    for (idx, pts) in layers.board_pixels:
        pts = pts.astype(np.float64)
        # Only pixels where the board is what's seen (depth matches).
        dep = layers.depth.reshape(-1)[idx]
        seen = np.abs(np.linalg.norm(pts - renderer.cam.pos, axis=1) - dep) < 1e-3
        for kn in knives:
            # Soft contact shadow round the cut (the slot and the blade's
            # shade, open sky cut off close to the knife).
            r = np.linalg.norm(pts - kn.entry, axis=1)
            ao = 1 - min(0.95, 0.45 * kn.contact) * np.exp(-(r / 0.010) ** 2)
            ao = np.where(seen, ao, 1.0).astype(F32)
            layers.ambient.reshape(-1, 3)[idx] *= ao[:, None]
            layers.sun.reshape(-1, 3)[idx] *= (1 - (1 - ao) * 0.5)[:, None]
        if light.sun > 0:
            m = knife_shadow_mask(knives, pts, sun_dir) & seen
            layers.sun.reshape(-1, 3)[idx[m]] = 0
    for kn in knives:
        pr = renderer.cam.project(kn.corners())
        x0, y0 = np.floor(pr.min(axis=0)).astype(int) - 2
        x1, y1 = np.ceil(pr.max(axis=0)).astype(int) + 3
        x0, y0, x1, y1 = max(x0, 0), max(y0, 0), min(x1, w), min(y1, h)
        if x0 >= x1 or y0 >= y1:
            continue
        d = renderer.dirs[y0:y1, x0:x1].reshape(-1, 3).astype(np.float64)
        t, u, v, part, face, sign = hit_knife(kn, renderer.cam.pos, d)
        sub_depth = layers.depth[y0:y1, x0:x1].reshape(-1)
        hit = t < sub_depth
        if not hit.any():
            continue
        sel = np.flatnonzero(hit)
        pts = renderer.cam.pos[None, :] + d[sel] * t[sel, None]
        col = shade_knife(kn, pts, -d[sel], u[sel], v[sel], part[sel], face[sel], sign[sel], light, sun_dir, n_board)
        for layer, val in ((layers.ambient, col), (layers.sun, 0 * col), (layers.lamp, 0 * col)):
            region = layer[y0:y1, x0:x1].reshape(-1, 3)
            region[sel] = val
            layer[y0:y1, x0:x1] = region.reshape(y1 - y0, x1 - x0, 3)
        sub_depth[sel] = t[sel]
        layers.depth[y0:y1, x0:x1] = sub_depth.reshape(y1 - y0, x1 - x0)
