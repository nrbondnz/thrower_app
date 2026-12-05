"""PROTOTYPE simulator: a small numpy ray caster.

Throwaway (branch prototype/simulator). Renders linear-light frames of a
declared scene: the fence and ground, the boards (procedural wood, paint,
wear, scars, bark), stuck and flying knives, and a thrower walking up to
collect. Sun, ambient and a work lamp, with shadows of knives and people on
the boards. Output is linear RGB; grain, exposure and JPEG are the post
step's job (post.py), so another renderer (Blender) can replace this file.

Shares no code with the app.
"""
from __future__ import annotations

import math
from dataclasses import dataclass

import numpy as np
from PIL import Image

from scene import COLOURS, SCHEMES, WOOD, Board, Light, Scene

F32 = np.float32


def normalize(v):
    v = np.asarray(v, dtype=np.float64)
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


# --- camera -----------------------------------------------------------------


class Camera:
    def __init__(self, scene: Scene):
        self.w, self.h = scene.width, scene.height
        self.pos = np.array(scene.camera_position, dtype=np.float64)
        if scene.look_at is None:
            xs = [b.centre[0] for b in scene.boards]
            look = np.array([sum(xs) / len(xs), scene.boards[0].centre[1], scene.boards[0].centre[2]])
        else:
            look = np.array(scene.look_at)
        self.look = look
        self.fwd = normalize(look - self.pos)
        self.right = normalize(np.cross([0.0, 1.0, 0.0], self.fwd))
        self.up = np.cross(self.fwd, self.right)
        self.fov = scene.horizontal_fov
        self.fpx = (self.w / 2) / math.tan(math.radians(scene.horizontal_fov) / 2)
        self.cx, self.cy = self.w / 2, self.h / 2

    def rays(self):
        xs = (np.arange(self.w, dtype=F32) + 0.5 - self.cx)
        ys = (np.arange(self.h, dtype=F32) + 0.5 - self.cy)
        d = (self.fwd.astype(F32) * F32(self.fpx))[None, None, :] \
            + self.right.astype(F32)[None, None, :] * xs[None, :, None] \
            - self.up.astype(F32)[None, None, :] * ys[:, None, None]
        return d / np.linalg.norm(d, axis=-1, keepdims=True)

    def project(self, p):
        p = np.atleast_2d(np.asarray(p, dtype=np.float64)) - self.pos
        x, y, z = p @ self.right, p @ self.up, p @ self.fwd
        return np.stack([self.cx + self.fpx * x / z - 0.5, self.cy - self.fpx * y / z - 0.5], axis=-1)


# --- procedural textures ----------------------------------------------------


def value_noise(shape, cells, rng):
    """Smooth noise in 0..1 by upsampling a random grid."""
    g = rng.random((cells, cells)).astype(F32)
    return np.asarray(Image.fromarray(g, mode="F").resize((shape[1], shape[0]), Image.BICUBIC), dtype=F32)


def fractal(shape, rng, octaves=(4, 9, 23, 61), weights=(0.45, 0.28, 0.17, 0.1)):
    out = np.zeros(shape, F32)
    for c, w in zip(octaves, weights):
        out += w * value_noise(shape, c, rng)
    return out


@dataclass
class BoardTexture:
    albedo: np.ndarray  # N×N×3, linear
    alpha: np.ndarray  # N×N, 1 inside the board
    extent: float  # metres from centre to the texture's edge


def board_texture(board: Board, n_out=600, supersample=3) -> BoardTexture:
    rng = np.random.default_rng(board.seed)
    n = n_out * supersample
    ext = board.wood_radius + 0.035
    lin = np.linspace(-ext, ext, n, dtype=F32)
    u, v = np.meshgrid(lin, -lin)  # v up
    shape = (n, n)
    nz = fractal(shape, rng)
    nz2 = fractal(shape, rng)
    if board.shape == "round":
        # End grain: growth rings round an off-centre pith, and a few cracks.
        pu, pv = rng.uniform(-0.04, 0.04, 2)
        d = np.hypot(u - pu, v - pv) + 0.006 * nz
        grain = 0.5 + 0.5 * np.sin(2 * np.pi * d / rng.uniform(0.005, 0.008))
        lum = 0.78 + 0.1 * grain + 0.22 * (nz2 - 0.5)
        wood = np.array(WOOD, F32)[None, None, :] * lum[..., None]
        ang = np.arctan2(v - pv, u - pu)
        for _ in range(rng.integers(3, 6)):
            a0, length = rng.uniform(-np.pi, np.pi), rng.uniform(0.08, board.wood_radius)
            da = np.angle(np.exp(1j * (ang - a0)))
            crack = (np.abs(da) * d < 0.0015 + 0.001 * nz) & (d < length)
            wood[crack] *= 0.35
        r_outer = np.hypot(u, v)
        inside = r_outer <= board.wood_radius + 0.03
        bark = (r_outer > board.wood_radius) & inside
    else:
        # Planks: grain stripes running up the face.
        stripe = 0.5 + 0.5 * np.sin(2 * np.pi * (u + 0.01 * nz) / 0.004)
        lum = 0.8 + 0.08 * stripe + 0.22 * (nz2 - 0.5)
        wood = np.array(WOOD, F32)[None, None, :] * lum[..., None]
        seams = (np.abs(((u + ext) % 0.14) - 0.07) > 0.0685)
        wood[seams] *= 0.3
        inside = (np.abs(u) <= board.wood_radius) & (np.abs(v) <= board.wood_radius)
        bark = np.zeros(shape, bool)
        r_outer = np.hypot(u, v)

    albedo = wood.copy()
    # Paint: rings from 5 (inner) to 1, hand-painted edges, worn.
    rho = (np.hypot(u, v) + 0.0025 * (nz - 0.5)) / board.ring1_radius
    ang = np.arctan2(v, u)
    colours = SCHEMES[board.scheme]
    edges = [0.0] + [0.2, 0.4, 0.6, 0.8, 1.0]
    wear = np.clip(1.0 - board.wear * 1.8 * fractal(shape, rng, (6, 17, 41, 97)), 0, 1)
    for i, name in enumerate(colours):
        if name == "wood":
            continue
        band = (rho > edges[i]) & (rho <= edges[i + 1])
        if board.style == "stencil" and i > 0:
            # Arcs with gaps where the stencil's bridges were.
            gaps = 5 + i
            mid_r = (edges[i] + edges[i + 1]) / 2 * board.ring1_radius
            gap_angle = 0.018 / mid_r
            phase = (ang + 0.37 * i) % (2 * np.pi / gaps)
            band &= phase > gap_angle
            # A thin unpainted line between stencilled rings.
            band &= (rho - edges[i]) * board.ring1_radius > 0.003
        paint = np.array(COLOURS[name], F32)
        cover = (wear * band)[..., None]
        albedo = albedo * (1 - cover) + (paint * (0.9 + 0.2 * nz2[..., None])) * cover
    if board.outer_paint:
        band = (rho > 1.0) & inside & ~bark
        cover = (wear * band)[..., None]
        paint = np.array(COLOURS[board.outer_paint], F32)
        albedo = albedo * (1 - cover) + (paint * (0.9 + 0.2 * nz2[..., None])) * cover
    # Old knife cuts: short dark slits, mostly upright (each in its own small window).
    step = 2 * ext / (n - 1)
    for _ in range(board.scars):
        cu, cv = rng.uniform(-board.wood_radius, board.wood_radius, 2)
        if board.shape == "round" and math.hypot(cu, cv) > board.wood_radius:
            continue
        a = rng.normal(np.pi / 2, 0.5)
        length = rng.uniform(0.008, 0.026)
        c0 = int((cu + ext) / step)
        r0 = int((ext - cv) / step)
        k = int(length / step) + 3
        rs, cs = slice(max(r0 - k, 0), r0 + k), slice(max(c0 - k, 0), c0 + k)
        du, dv = u[rs, cs] - cu, v[rs, cs] - cv
        along = du * math.cos(a) + dv * math.sin(a)
        across = -du * math.sin(a) + dv * math.cos(a)
        cut = (np.abs(along) < length / 2) & (np.abs(across) < 0.0007)
        albedo[rs, cs][cut] *= 0.25
    if bark.any():
        barkc = np.array([0.11, 0.075, 0.05], F32) * (0.6 + 0.8 * nz[..., None])
        albedo[bark] = barkc[bark]
    alpha = inside.astype(F32)

    def down(x):
        if x.ndim == 2:
            return x.reshape(n_out, supersample, n_out, supersample).mean(axis=(1, 3))
        return x.reshape(n_out, supersample, n_out, supersample, x.shape[2]).mean(axis=(1, 3))

    return BoardTexture(down(albedo).astype(F32), down(alpha).astype(F32), ext)


# --- boxes (knives, people) ---------------------------------------------------


@dataclass
class Box:
    centre: np.ndarray
    axes: np.ndarray  # 3×3, columns are the box's unit axes
    half: np.ndarray  # half sizes along those axes
    albedo: tuple
    shiny: float = 0.0  # steel

    def corners(self):
        out = []
        for sx in (-1, 1):
            for sy in (-1, 1):
                for sz in (-1, 1):
                    out.append(self.centre + self.axes @ (self.half * [sx, sy, sz]))
        return np.array(out)


def ray_box(origin, dirs, box: Box):
    """Distance along each ray to the box (inf if missed) and the face normal."""
    o = (np.asarray(origin, np.float64) - box.centre) @ box.axes
    d = dirs.astype(np.float64) @ box.axes
    with np.errstate(divide="ignore", invalid="ignore"):
        inv = 1.0 / np.where(np.abs(d) < 1e-12, 1e-12, d)
    t1 = (-box.half - o) * inv
    t2 = (box.half - o) * inv
    tn = np.minimum(t1, t2)
    tf = np.maximum(t1, t2)
    tmin = tn.max(axis=-1)
    tmax = tf.min(axis=-1)
    hit = (tmax >= tmin) & (tmax > 1e-6)
    t = np.where(tmin > 1e-6, tmin, tmax)
    t = np.where(hit, t, np.inf)
    axis = tn.argmax(axis=-1)
    sign = -np.sign(np.take_along_axis(d, axis[..., None], -1))[..., 0]
    normal = box.axes.T[axis] * sign[..., None]
    return t, normal


def knife_boxes(entry, a, b, c, knife, extra_depth=0.0):
    """Blade and handle of a knife whose cut is at `entry`, pointing out along a."""
    exposed = knife.blade_length - knife.depth + extra_depth
    axes = np.stack([a, b, c], axis=1)
    blade = Box(entry + a * exposed / 2, axes, np.array([exposed / 2, knife.blade_width / 2, knife.blade_thickness / 2]),
                (0.5, 0.5, 0.52), shiny=1.0)
    handle = Box(entry + a * (exposed + knife.handle_length / 2), axes,
                 np.array([knife.handle_length / 2, knife.handle_width / 2, knife.handle_thickness / 2]),
                 knife.handle_colour, shiny=0.8 if knife.handle_colour[0] > 0.5 else 0.0)
    return [blade, handle]


def person_boxes(x, z, shirt=(0.08, 0.12, 0.25)):
    ax = np.eye(3)
    return [
        Box(np.array([x, 0.43, z]), ax, np.array([0.17, 0.43, 0.12]), (0.05, 0.05, 0.06)),
        Box(np.array([x, 1.18, z]), ax, np.array([0.23, 0.33, 0.14]), shirt),
        Box(np.array([x, 1.64, z]), ax, np.array([0.1, 0.12, 0.11]), (0.45, 0.3, 0.22)),
    ]


# --- the static scene -------------------------------------------------------


@dataclass
class Layers:
    """A rendered state, split by light so dynamic shadows and flicker can be
    applied per frame without re-rendering."""
    ambient: np.ndarray  # H×W×3
    sun: np.ndarray
    lamp: np.ndarray
    depth: np.ndarray  # H×W
    board_pixels: list  # per board: (flat indices, world points)


class Renderer:
    def __init__(self, scene: Scene):
        self.scene = scene
        self.cam = Camera(scene)
        self.dirs = self.cam.rays()  # H×W×3 float32
        self.light = scene.light
        self.sun_dir = normalize(np.array(scene.light.sun_direction))
        self.textures = [board_texture(b) for b in scene.boards]
        self.frames = [b.frame() for b in scene.boards]
        self.fence_z = scene.boards[0].centre[2] + scene.fence_distance
        rng = np.random.default_rng(scene.seed + 99)
        self.bg_noise = fractal((512, 512), rng, (7, 19, 53, 131))

    # surfaces ---------------------------------------------------------------

    def _background(self):
        h, w = self.cam.h, self.cam.w
        d = self.dirs
        o = self.cam.pos
        depth = np.full((h, w), np.inf, F32)
        albedo = np.zeros((h, w, 3), F32)
        normal = np.zeros((h, w, 3), F32)
        with np.errstate(divide="ignore", invalid="ignore"):
            tg = np.where(d[..., 1] < -1e-6, (0.0 - o[1]) / d[..., 1], np.inf)
            tf = np.where(d[..., 2] > 1e-6, (self.fence_z - o[2]) / d[..., 2], np.inf)
        fence = tf < tg
        t = np.where(fence, tf, tg).astype(F32)
        p = o[None, None, :] + d * t[..., None]
        nzs = self.bg_noise
        def sample(a, b, scale):
            i = ((a * scale) % 1.0 * 511).astype(int)
            j = ((b * scale) % 1.0 * 511).astype(int)
            return nzs[j, i]
        # Fence: weathered planks up to 2.2 m, then a hedge.
        px, py = p[..., 0], p[..., 1]
        plank = (np.abs((px % 0.13) - 0.065) > 0.061)
        fn = sample(px * 0.3, py * 0.05, 1.0)
        fence_col = np.stack([0.30 + 0.12 * fn, 0.25 + 0.1 * fn, 0.19 + 0.08 * fn], -1) * np.where(plank, 0.35, 1.0)[..., None]
        hn = sample(px, py, 0.7)
        hedge_col = np.stack([0.04 + 0.05 * hn, 0.09 + 0.1 * hn, 0.03 + 0.03 * hn], -1)
        fence_col = np.where((py > 2.2)[..., None], hedge_col, fence_col)
        gn = sample(px, p[..., 2], 0.8)
        ground_col = np.stack([0.12 + 0.1 * gn, 0.16 + 0.12 * gn, 0.06 + 0.05 * gn], -1)
        albedo[:] = np.where(fence[..., None], fence_col, ground_col)
        normal[:] = np.where(fence[..., None], np.array([0, 0, -1], F32), np.array([0, 1, 0], F32))
        depth[:] = t
        return depth, albedo, normal

    def _boards(self, depth, albedo, normal):
        o = self.cam.pos
        board_pixels = []
        for board, tex, (n, right, up) in zip(self.scene.boards, self.textures, self.frames):
            b = np.array(board.centre)
            denom = self.dirs @ n.astype(F32)
            with np.errstate(divide="ignore", invalid="ignore"):
                t = ((b - o) @ n) / denom
            p = o[None, None, :] + self.dirs * t[..., None]
            q = p - b
            uu, vv = q @ right, q @ up
            nn = tex.albedo.shape[0]
            col = ((uu + tex.extent) / (2 * tex.extent) * nn).astype(int)
            row = ((tex.extent - vv) / (2 * tex.extent) * nn).astype(int)
            valid = (t > 0) & (t < depth) & (col >= 0) & (col < nn) & (row >= 0) & (row < nn)
            colc, rowc = np.clip(col, 0, nn - 1), np.clip(row, 0, nn - 1)
            a = tex.alpha[rowc, colc]
            hit = valid & (a > 0.5)
            depth[hit] = t[hit]
            albedo[hit] = tex.albedo[rowc[hit], colc[hit]]
            normal[hit] = n.astype(F32)
            idx = np.flatnonzero(hit)
            board_pixels.append((idx, p.reshape(-1, 3)[idx].astype(np.float64)))
        return board_pixels

    def board_shadowed(self, board_pixels, boxes, direction=None, point=None):
        """For each board pixel, whether a ray towards the light (the sun's
        direction, or the lamp's point) hits any of the boxes."""
        masks = []
        for idx, pts in board_pixels:
            m = np.zeros(len(idx), bool)
            for box in boxes:
                near = np.linalg.norm(pts - box.centre, axis=1) < 1.2  # cheap reject
                if not near.any():
                    continue
                p = pts[near]
                if point is None:
                    dirs = np.broadcast_to(direction, p.shape)
                    limit = np.inf
                else:
                    dvec = point[None, :] - p
                    limit = np.linalg.norm(dvec, axis=1)
                    dirs = dvec / limit[:, None]
                t, _ = ray_box_many(p, dirs, box)
                m[near] |= t < limit
            masks.append(m)
        return masks

    def shade(self, albedo, normal, points):
        """Ambient, sun and lamp parts for surface points (no shadows)."""
        L = self.light
        amb = albedo * (L.ambient * np.array(L.ambient_colour, F32))
        ndl = np.clip(normal @ self.sun_dir.astype(F32), 0, None)
        sun = albedo * (L.sun * np.array(L.sun_colour, F32)) * ndl[..., None]
        if L.lamp > 0:
            lv = np.array(L.lamp_position, F32) - points
            dist2 = np.sum(lv * lv, axis=-1)
            ndl2 = np.clip(np.sum(normal * lv, axis=-1) / np.sqrt(dist2), 0, None)
            lamp = albedo * (L.lamp * np.array(L.lamp_colour, F32)) * (ndl2 / dist2 * 9.0)[..., None]
        else:
            lamp = np.zeros_like(amb)
        return amb, sun, lamp

    def render_static(self, boxes) -> Layers:
        """The scene with these stationary boxes (stuck knives, knives on the ground)."""
        depth, albedo, normal = self._background()
        board_pixels = self._boards(depth, albedo, normal)
        h, w = depth.shape
        points = (self.cam.pos[None, None, :] + self.dirs * np.where(np.isfinite(depth), depth, 100)[..., None]).astype(F32)
        amb, sun, lamp = self.shade(albedo, normal, points)
        # Boards shade the fence and ground from the sun.
        if self.light.sun > 0:
            flat_pts = points.reshape(-1, 3).astype(np.float64)
            not_board = np.ones(h * w, bool)
            for idx, _ in board_pixels:
                not_board[idx] = False
            sel = np.flatnonzero(not_board)
            shadow = np.zeros(len(sel), bool)
            for board, (n, right, up) in zip(self.scene.boards, self.frames):
                b = np.array(board.centre)
                ps = flat_pts[sel]
                denom = self.sun_dir @ n
                s = ((b - ps) @ n) / denom
                hitp = ps + s[:, None] * self.sun_dir
                q = hitp - b
                uu, vv = q @ right, q @ up
                inside = (np.hypot(uu, vv) <= board.wood_radius + 0.03) if board.shape == "round" else \
                    (np.maximum(np.abs(uu), np.abs(vv)) <= board.wood_radius)
                shadow |= (s > 0) & inside
            sunf = sun.reshape(-1, 3)
            sunf[sel[shadow]] = 0
            sun = sunf.reshape(h, w, 3)
        layers = Layers(amb, sun, lamp, depth, board_pixels)
        # Stationary boxes: their shadows on the boards, then the boxes themselves.
        if boxes:
            self.apply_box_shadows(layers, boxes, layers)
            self.draw_boxes(layers, boxes)
        return layers

    def apply_box_shadows(self, target: Layers, boxes, source: Layers, flick=1.0):
        if self.light.sun > 0:
            for (idx, _), m in zip(source.board_pixels, self.board_shadowed(source.board_pixels, boxes, direction=self.sun_dir)):
                target.sun.reshape(-1, 3)[idx[m]] = 0
        if self.light.lamp > 0:
            lp = np.array(self.light.lamp_position, np.float64)
            for (idx, _), m in zip(source.board_pixels, self.board_shadowed(source.board_pixels, boxes, point=lp)):
                target.lamp.reshape(-1, 3)[idx[m]] = 0

    def draw_boxes(self, layers: Layers, boxes, flick=1.0):
        h, w = layers.depth.shape
        L = self.light
        for box in boxes:
            pr = self.cam.project(box.corners())
            if np.any(~np.isfinite(pr)):
                continue
            x0, y0 = np.floor(pr.min(axis=0)).astype(int) - 1
            x1, y1 = np.ceil(pr.max(axis=0)).astype(int) + 2
            x0, y0, x1, y1 = max(x0, 0), max(y0, 0), min(x1, w), min(y1, h)
            if x0 >= x1 or y0 >= y1:
                continue
            d = self.dirs[y0:y1, x0:x1]
            t, nrm = ray_box(self.cam.pos, d, box)
            sub_depth = layers.depth[y0:y1, x0:x1]
            hit = t < sub_depth
            if not hit.any():
                continue
            pts = (self.cam.pos[None, None, :] + d * np.where(np.isfinite(t), t, 0)[..., None]).astype(F32)
            alb = np.broadcast_to(np.array(box.albedo, F32), pts.shape)
            amb, sun, lamp = self.shade(alb, nrm.astype(F32), pts)
            if box.shiny:
                # A broad specular highlight from the sun and the lamp.
                view = -d
                hv = normalize(self.sun_dir[None, None, :] + view).astype(F32)
                spec = np.clip(np.sum(nrm * hv, -1), 0, None) ** 30 * box.shiny
                sun = sun + (L.sun * 0.8 * spec)[..., None] * np.array(L.sun_colour, F32)
                amb = amb + (L.ambient * 0.25 * box.shiny) * np.array(L.ambient_colour, F32) * 0.3
                if L.lamp > 0:
                    lv = normalize(np.array(L.lamp_position)[None, None, :] - pts).astype(F32)
                    hl = normalize(lv + view).astype(F32)
                    spl = np.clip(np.sum(nrm * hl, -1), 0, None) ** 30 * box.shiny
                    lamp = lamp + (L.lamp * 0.25 * spl)[..., None] * np.array(L.lamp_colour, F32)
            for layer, val in ((layers.ambient, amb), (layers.sun, sun), (layers.lamp, lamp)):
                region = layer[y0:y1, x0:x1]
                region[hit] = val[hit]
            sub_depth[hit] = t[hit]


def ray_box_many(origins, dirs, box: Box):
    """ray_box with one origin per ray."""
    o = (origins - box.centre) @ box.axes
    d = dirs @ box.axes
    with np.errstate(divide="ignore", invalid="ignore"):
        inv = 1.0 / np.where(np.abs(d) < 1e-12, 1e-12, d)
    t1 = (-box.half - o) * inv
    t2 = (box.half - o) * inv
    tmin = np.minimum(t1, t2).max(axis=-1)
    tmax = np.maximum(t1, t2).min(axis=-1)
    hit = (tmax >= tmin) & (tmax > 1e-4)
    t = np.where(tmin > 1e-4, tmin, tmax)
    return np.where(hit, t, np.inf), None


def compose(layers: Layers, flick: float):
    return layers.ambient + layers.sun + layers.lamp * F32(flick)


def copy_layers(layers: Layers) -> Layers:
    return Layers(layers.ambient.copy(), layers.sun.copy(), layers.lamp.copy(), layers.depth.copy(), layers.board_pixels)
