"""PROTOTYPE simulator: Quick draw scenes for the app's Simulation mode.

Throwaway (branch prototype/simulator). Renders 3 scenes x 4 sun positions on
Mark's setup (his stencilled boards, the phone at the line between the two
throwers, portrait), each in parts the app plays on cue: still, knife_in,
knife_held, knife_out, throwing, end (`.tfrm`), with a `scene.json` answer key
per scene and sun and an `index.json`. The contract is the main repo's
`docs/thrower/stories/simulation-mode/Scene Format.md` (restated in FORMAT.md);
shares no code with the app.

Usage, from the worktree root:

    python prototype/simulator/quickdraw.py --out ../thrower_app/assets/simulation
    python prototype/simulator/quickdraw_report.py --assets ../thrower_app/assets/simulation

Options: --only clear-winner/morning (one folder), --workers N.
"""
from __future__ import annotations

import argparse
import json
import math
import multiprocessing as mp
import os
import re
import shutil
import sys
import time
from dataclasses import dataclass

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import post  # noqa: E402
from render import Box, Renderer  # noqa: E402
from render import knife_boxes, person_boxes  # noqa: E402
from scene import FLIGHT_SECONDS, WOBBLE_SECONDS, Knife, Light, Scene, Throw, knife_axes, score_cut, two_boards  # noqa: E402
from simulate import Timeline, render_linear  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))

# --- what is rendered ---------------------------------------------------------

WIDTH, HEIGHT, FPS = 540, 960, 30  # portrait; see FORMAT.md "Quick draw scenes" for why not 720x1280 at 60
JPEG_QUALITY = 25  # sized for ~40 MB in all; the real Quick draw clip is ffmpeg q:v 20
LOOP_FRAMES = 8  # still, knife_held and end: about a quarter of a second, looped by the app
DISTANCE = 3.5  # metres from the line to the boards
# A phone's main camera (~26 mm) held upright: 16:9 picture, the short side across.
HORIZONTAL_FOV = 2 * math.degrees(math.atan(10.125 / 26))  # 42.6 degrees
THROWING_SECONDS = 1.4  # go to everything settled (a bounced knife on the ground)


def mark_boards():
    """Mark's stencilled rounds (gapped rings: red 5, wood 4, black 3, wood 2, black 1)."""
    return two_boards(DISTANCE, scheme="marks", style="stencil", wear=0.35)


# Sun positions. sun_direction points towards the sun: x right, y up, z towards the boards
# (negative: behind the line, so the sun lights the board faces).
SUNS = {
    "morning": Light(condition="morning", sun_direction=(-0.78, 0.30, -0.55), sun=2.6,
                     sun_colour=(1.0, 0.86, 0.68), ambient=0.5),
    "midday": Light(condition="midday", sun_direction=(-0.10, 0.95, -0.30), sun=3.4, ambient=0.6),
    "afternoon": Light(condition="afternoon", sun_direction=(0.78, 0.30, -0.55), sun=2.6,
                       sun_colour=(1.0, 0.88, 0.72), ambient=0.5),
    "overcast": Light(condition="overcast", sun=0.0, ambient=1.3, ambient_colour=(0.92, 0.94, 1.0),
                      exposure_seconds=1 / 120),
}
SUN_ORDER = ["morning", "midday", "afternoon", "overcast"]
# Sensor gain (1 = bright day). Declared: post.exposure's guess runs high on a portrait
# picture that is half hedge and grass, and would add night-time grain and blur to a sunny day.
GAIN = {"morning": 1.0, "midday": 1.0, "afternoon": 1.0, "overcast": 1.3}


def wide_knife():
    """A two-piece knife: 26 mm blade, brown handle."""
    return Knife(handle_colour=(0.28, 0.13, 0.06))


def slim_knife():
    """A slim one-piece throwing knife: 16 mm, 3 mm steel, bare steel handle."""
    return Knife(blade_width=0.016, blade_thickness=0.003, handle_width=0.016, handle_thickness=0.006,
                 handle_colour=(0.55, 0.56, 0.58))


KNIVES = {"wide": wide_knife, "slim": slim_knife}


@dataclass
class QThrow:
    player: int  # 0 = left board, 1 = right board
    arrive: float  # seconds from go to the knife reaching the board
    kind: str  # "stuck" or "bounceOut"
    radius: float  # where it lands: metres from the bull
    angle_deg: float  # anticlockwise from the bull's right
    knife: str  # "wide" or "slim"
    pitch_deg: float  # handle up (+) or down (-) from square to the board
    yaw_deg: float
    score: int  # what it should score (checked against the geometry)


R1 = 0.36  # ring 1's outer edge (scene.Board default)
MID = {5: 0.1 * R1, 4: 0.3 * R1, 3: 0.5 * R1, 2: 0.7 * R1, 1: 0.9 * R1}  # middle of each ring

SCENES = [
    {
        "id": "clear-winner", "name": "Clear winner",
        "description": "Player 2 is clearly first, by 0.1 s",
        "throws": [
            QThrow(0, 0.896, "stuck", MID[3], 210, "wide", 18, 5, 3),
            QThrow(1, 0.796, "stuck", MID[4], 60, "slim", -2, 1.5, 4),
        ],
    },
    {
        "id": "same-frame", "name": "Same frame",
        "description": "Both knives stick on the same frame",
        "throws": [
            QThrow(0, 0.828, "stuck", MID[5], 140, "slim", 2, -1, 5),
            QThrow(1, 0.831, "stuck", MID[2], 320, "wide", -15, -6, 2),
        ],
    },
    {
        "id": "bounce-out", "name": "Bounce-out",
        "description": "Player 1 is faster but bounces out; Player 2 sticks",
        "throws": [
            QThrow(0, 0.763, "bounceOut", 0.02, 90, "wide", 12, 4, 0),
            QThrow(1, 0.896, "stuck", MID[3], 20, "slim", 1.5, 2, 3),
        ],
    },
]
SCENE_IDS = [s["id"] for s in SCENES]
PARTS = ["still", "knife_in", "knife_held", "knife_out", "throwing", "end"]


def make_scene(sun: str) -> Scene:
    return Scene(f"quickdraw_{sun}", "Quick draw on Mark's boards", mark_boards(), SUNS[sun],
                 horizontal_fov=HORIZONTAL_FOV, width=WIDTH, height=HEIGHT, fps=FPS, seed=1,
                 jpeg_quality=JPEG_QUALITY)


def first_frame(t: float) -> int:
    """The first frame showing time t (frame i is shown at i / FPS)."""
    return int(math.ceil(t * FPS - 1e-9))


def ms(frame: int) -> int:
    return round(frame * 1000 / FPS)


# --- the throwing part --------------------------------------------------------


class ThrowTimeline(Timeline):
    """simulate.Timeline's flight, stick, wobble and bounce, for given throws
    (time 0 = go) and no one walking up."""

    def __init__(self, scene, throws):
        self.scene = scene
        self.throws = throws
        self.visits = []
        self.duration = THROWING_SECONDS
        self.frames_total = int(round(THROWING_SECONDS * scene.fps))
        rng = np.random.default_rng(scene.seed + 5)
        self.lie_angle = [float(rng.uniform(0, 2 * math.pi)) for _ in throws]
        self.shirts = [(0.08, 0.12, 0.25), (0.25, 0.07, 0.06)]
        self.removed_at = {}


def scene_throws(scene: Scene, spec) -> list[Throw]:
    out = []
    for q in spec["throws"]:
        board = scene.boards[q.player]
        a = math.radians(q.angle_deg)
        s, t = q.radius * math.cos(a), q.radius * math.sin(a)
        release = q.arrive - FLIGHT_SECONDS
        th = Throw(q.player, 1, 1, release, q.arrive, q.kind, s, t, math.radians(q.pitch_deg),
                   math.radians(q.yaw_deg), KNIVES[q.knife](), slim=q.knife == "slim",
                   straight=abs(q.pitch_deg) <= 4 and abs(q.yaw_deg) <= 4)
        if q.kind == "stuck":
            th.settled = q.arrive + WOBBLE_SECONDS
            th.score, th.ring_radius, th.line_touch = score_cut(board, s, t, th.pitch, th.yaw, th.knife)
        else:
            th.settled = q.arrive + 0.6
            th.score = 0
        if th.score != q.score:
            raise ValueError(f"{spec['id']}: player {q.player} scores {th.score}, meant {q.score}")
        out.append(th)
    return out


# --- the calibration knife parts ----------------------------------------------

SKIN = (0.45, 0.3, 0.22)
SHIRTS = [(0.08, 0.12, 0.25), (0.25, 0.07, 0.06)]
STAND = 0.68  # the person stands beside their board, this far out from its centre
OUT_OF_VIEW = 1.25  # ... and starts and ends this far out (wholly out of the picture)
PUSH_FROM = 0.10  # the knife's tip this far in front of the bull before the push
START = [0.08, 0.14]  # each person's start, seconds into the part


def smooth(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


def lerp(p, q, f):
    return p + (q - p) * f


def segment(t, start, end):
    return smooth((t - start) / (end - start))


class CalibKnife:
    """One board's calibration knife (the player's own knife, in straight at the bull)."""

    def __init__(self, scene, b, knife: Knife):
        self.board = scene.boards[b]
        self.b = b
        self.out = -1.0 if b == 0 else 1.0  # the person stands outside their board
        self.knife = knife
        self.pitch = math.radians(1.5 if b == 0 else -1.0)
        self.yaw = math.radians(-1.0 if b == 0 else 1.5)
        self.a, self.bb, self.c = knife_axes(self.board, self.pitch, self.yaw)
        self.entry = np.array(self.board.centre, dtype=np.float64)
        self.score, self.ring_radius, _ = score_cut(self.board, 0.0, 0.0, self.pitch, self.yaw, knife)
        bx, _, bz = self.board.centre
        self.z = bz - 0.25

    def x_at(self, f):
        """Person's x: f = 0 out of view, 1 standing beside the board."""
        return self.board.centre[0] + self.out * lerp(OUT_OF_VIEW, STAND, f)

    def shoulder(self, x):
        return np.array([x - self.out * 0.20, 1.42, self.z])

    def ready(self, x):
        return np.array([x - self.out * 0.32, 1.15, self.z - 0.10])

    def grip(self, d):
        """The hand on the handle when the tip is d metres out of the wood (negative: in)."""
        k = self.knife
        return self.entry + self.a * (d + k.blade_length + k.handle_length / 2)

    def knife_at_tip(self, tip):
        return knife_boxes(tip, self.a, self.bb, self.c, self.knife, extra_depth=self.knife.depth)

    def knife_at(self, d):
        if d >= 0:
            return self.knife_at_tip(self.entry + self.a * d)
        return knife_boxes(self.entry, self.a, self.bb, self.c, self.knife, extra_depth=self.knife.depth + d)

    def knife_in_hand(self, hand):
        k = self.knife
        return self.knife_at_tip(hand - self.a * (k.blade_length + k.handle_length / 2))

    def person(self, x, hand):
        boxes = person_boxes(x, self.z, SHIRTS[self.b])
        s = self.shoulder(x)
        v = hand - s
        length = float(np.linalg.norm(v))
        u = v / length
        side = np.cross(u, [0.0, 1.0, 0.0])
        side = side / np.linalg.norm(side) if np.linalg.norm(side) > 1e-6 else np.array([1.0, 0.0, 0.0])
        w = np.cross(side, u)
        axes = np.stack([u, side, w], axis=1)
        boxes.append(Box((s + hand) / 2, axes, np.array([length / 2, 0.045, 0.045]), SHIRTS[self.b]))
        boxes.append(Box(hand, axes, np.array([0.05, 0.045, 0.028]), SKIN))
        return boxes

    # Times within the part, from this person's start.
    STEP, REACH, PUSH, HOLD, BACK = 0.28, 0.28, 0.12, 0.10, 0.20

    def phases(self):
        t0 = START[self.b]
        p = [t0]
        for dur in (self.STEP, self.REACH, self.PUSH, self.HOLD, self.BACK, self.STEP):
            p.append(p[-1] + dur)
        return p  # 7 marks: step in, reach, push/pull, hold, back, step out

    def placing(self, t):
        """knife_in at time t: (knife static?, static boxes, dynamic boxes)."""
        p = self.phases()
        if t < p[0] or t >= p[6]:
            if t >= p[6]:
                return True, self.knife_at(-self.knife.depth), []
            return False, [], []
        if t < p[1]:
            x = self.x_at(segment(t, p[0], p[1]))
            hand = self.ready(x)
            return False, [], self.person(x, hand) + self.knife_in_hand(hand)
        x = self.x_at(1.0)
        if t < p[2]:
            hand = lerp(self.ready(x), self.grip(PUSH_FROM), segment(t, p[1], p[2]))
            return False, [], self.person(x, hand) + self.knife_in_hand(hand)
        if t < p[3]:
            d = lerp(PUSH_FROM, -self.knife.depth, segment(t, p[2], p[3]))
            return False, [], self.person(x, self.grip(d)) + self.knife_at(d)
        placed = self.knife_at(-self.knife.depth)
        if t < p[4]:
            return True, placed, self.person(x, self.grip(-self.knife.depth))
        if t < p[5]:
            hand = lerp(self.grip(-self.knife.depth), self.ready(x), segment(t, p[4], p[5]))
            return True, placed, self.person(x, hand)
        x = self.x_at(1.0 - segment(t, p[5], p[6]))
        return True, placed, self.person(x, self.ready(x))

    def placed_at(self):
        return self.phases()[3]

    def taking(self, t):
        """knife_out at time t: the same moves in reverse order."""
        p = self.phases()
        placed = self.knife_at(-self.knife.depth)
        if t < p[0]:
            return True, placed, []
        if t >= p[6]:
            return False, [], []
        if t < p[1]:
            x = self.x_at(segment(t, p[0], p[1]))
            return True, placed, self.person(x, self.ready(x))
        x = self.x_at(1.0)
        if t < p[2]:
            hand = lerp(self.ready(x), self.grip(-self.knife.depth), segment(t, p[1], p[2]))
            return True, placed, self.person(x, hand)
        if t < p[3]:  # grip (as long as the push takes in knife_in)
            return True, placed, self.person(x, self.grip(-self.knife.depth))
        if t < p[4]:  # pull (as long as the hold takes in knife_in); see removed_at
            d = lerp(-self.knife.depth, PUSH_FROM, segment(t, p[3], p[4]))
            return False, [], self.person(x, self.grip(d)) + self.knife_at(d)
        if t < p[5]:
            hand = lerp(self.grip(PUSH_FROM), self.ready(x), segment(t, p[4], p[5]))
            return False, [], self.person(x, hand) + self.knife_in_hand(hand)
        x = self.x_at(1.0 - segment(t, p[5], p[6]))
        hand = self.ready(x)
        return False, [], self.person(x, hand) + self.knife_in_hand(hand)

    def removed_at(self):
        """When the tip leaves the wood during the pull (d crosses 0)."""
        p = self.phases()
        f = self.knife.depth / (self.knife.depth + PUSH_FROM)
        # Invert smoothstep: find x with smooth(x) = f.
        lo, hi = 0.0, 1.0
        for _ in range(50):
            mid = (lo + hi) / 2
            lo, hi = (mid, hi) if smooth(mid) < f else (lo, mid)
        return p[3] + lo * (p[4] - p[3])

    def end(self):
        return self.phases()[6]


class CalibTimeline:
    """A calibration part as a timeline simulate.render_linear can draw."""

    def __init__(self, scene, knives, mode):
        self.scene = scene
        self.knives = knives
        self.mode = mode  # "in", "held", "out", "still"
        self.duration = max(k.end() for k in knives) + 0.10

    def state(self, t):
        keys, static, dynamic = [], [], []
        for k in self.knives:
            if self.mode == "held":
                fixed, st, dy = True, k.knife_at(-k.knife.depth), []
            elif self.mode == "still":
                fixed, st, dy = False, [], []
            elif self.mode == "in":
                fixed, st, dy = k.placing(t)
            else:
                fixed, st, dy = k.taking(t)
            if fixed:
                keys.append(k.b)
            static += st
            dynamic += dy
        return tuple(keys), static, dynamic


# --- the answer key's board ellipses ------------------------------------------


def fit_ellipse(pts):
    """Exact conic through points of a projected circle -> centre, radii (major first), angle (deg,
    from the picture's x axis towards its y axis, i.e. clockwise on screen)."""
    x, y = pts[:, 0], pts[:, 1]
    m = np.stack([x * x, x * y, y * y, x, y, np.ones_like(x)], axis=1)
    _, _, vt = np.linalg.svd(m)
    A, B, C, D, E, F = vt[-1]
    den = B * B - 4 * A * C
    cx = (2 * C * D - B * E) / den
    cy = (2 * A * E - B * D) / den
    theta = 0.5 * math.atan2(B, A - C)  # axis direction
    ct, st = math.cos(theta), math.sin(theta)
    # Value of the conic at the centre, then each axis' half length.
    f0 = A * cx * cx + B * cx * cy + C * cy * cy + D * cx + E * cy + F
    a1 = A * ct * ct + B * ct * st + C * st * st
    a2 = A * st * st - B * ct * st + C * ct * ct
    r1, r2 = math.sqrt(-f0 / a1), math.sqrt(-f0 / a2)
    angle = math.degrees(theta)
    if r2 > r1:
        r1, r2 = r2, r1
        angle += 90
    angle = (angle + 90) % 180 - 90
    return (cx, cy), (r1, r2), angle


def board_key(renderer, scene, b):
    board = scene.boards[b]
    n, right, up = board.frame()
    c = np.array(board.centre)
    ang = np.linspace(0, 2 * math.pi, 72, endpoint=False)
    ring = c[None, :] + board.ring1_radius * (np.cos(ang)[:, None] * right + np.sin(ang)[:, None] * up)
    pts = renderer.cam.project(ring)
    centre, radii, angle = fit_ellipse(pts)
    bull = renderer.cam.project(c)[0]
    return {"player": b, "centre": [round(centre[0], 1), round(centre[1], 1)],
            "outerRadii": [round(radii[0], 1), round(radii[1], 1)], "angleDeg": round(angle, 2),
            "bull": [round(float(bull[0]), 1), round(float(bull[1]), 1)]}


def knife_key(knife: Knife, straight: bool):
    return {"kind": "slim" if knife.blade_width < 0.02 else "wide", "widthMm": round(knife.blade_width * 1000),
            "straight": straight}


# --- rendering ------------------------------------------------------------------


def render_part(renderer, timeline, frames, scale, gain, seed, t_of=None):
    cache = {}
    out = []
    for i in range(frames):
        t = i / FPS if t_of is None else t_of(i)
        lin = render_linear(renderer, timeline, cache, t)
        rng = np.random.default_rng(seed * 1009 + i)
        out.append(post.finish(lin, scale, gain, rng, JPEG_QUALITY))
    return out


def render_folder(args):
    scene_id, sun, out_root = args
    t_start = time.time()
    spec = next(s for s in SCENES if s["id"] == scene_id)
    scene = make_scene(sun)
    renderer = Renderer(scene)
    throws = scene_throws(scene, spec)
    # Each calibration knife is that player's own knife in this scene.
    knives = [CalibKnife(scene, th.board, th.knife) for th in sorted(throws, key=lambda th: th.board)]
    folder = os.path.join(out_root, scene_id, sun)
    os.makedirs(folder, exist_ok=True)
    seed_base = (SCENE_IDS.index(scene_id) * 10 + SUN_ORDER.index(sun)) * 10

    still_tl = CalibTimeline(scene, knives, "still")
    first = render_linear(renderer, still_tl, {}, 0.0)
    scale, _ = post.exposure(first)
    gain = GAIN[sun]

    in_tl = CalibTimeline(scene, knives, "in")
    out_tl = CalibTimeline(scene, knives, "out")
    held_tl = CalibTimeline(scene, knives, "held")
    throw_tl = ThrowTimeline(scene, throws)
    n_in, n_out = int(math.ceil(in_tl.duration * FPS)), int(math.ceil(out_tl.duration * FPS))
    n_throw = throw_tl.frames_total
    parts = {
        "still": render_part(renderer, still_tl, LOOP_FRAMES, scale, gain, seed_base + 0),
        "knife_in": render_part(renderer, in_tl, n_in, scale, gain, seed_base + 1),
        "knife_held": render_part(renderer, held_tl, LOOP_FRAMES, scale, gain, seed_base + 2),
        "knife_out": render_part(renderer, out_tl, n_out, scale, gain, seed_base + 3),
        "throwing": render_part(renderer, throw_tl, n_throw, scale, gain, seed_base + 4),
        # The settled end, held: the same picture as the last of throwing, new grain each frame.
        "end": render_part(renderer, throw_tl, LOOP_FRAMES, scale, gain, seed_base + 5,
                           t_of=lambda i: THROWING_SECONDS),
    }
    for name, jpegs in parts.items():
        post.pack_jpegs(os.path.join(folder, f"{name}.tfrm"), WIDTH, HEIGHT, FPS, jpegs)

    # The answer key.
    stuck_frames = {th.board: first_frame(th.arrive) for th in throws}
    keyed_throws = []
    for th in throws:
        e = renderer.cam.project(throw_tl.entry(th))[0]
        keyed_throws.append({
            "player": th.board, "reactionMs": round(th.release * 1000), "stuckAtMs": ms(stuck_frames[th.board]),
            "stuck": th.kind == "stuck", "score": th.score,
            "entry": [round(float(e[0]), 1), round(float(e[1]), 1)],
            "knife": knife_key(th.knife, th.straight),
        })
    stuck = [t for t in keyed_throws if t["stuck"]]
    if not stuck:
        winner = None
    else:
        best = min(t["stuckAtMs"] for t in stuck)
        firsts = [t["player"] for t in stuck if t["stuckAtMs"] == best]
        winner = firsts[0] if len(firsts) == 1 else None
    key = {
        "version": 1, "id": scene_id, "sun": sun, "fps": FPS, "width": WIDTH, "height": HEIGHT,
        "boards": [board_key(renderer, scene, b) for b in range(2)],
        "throws": keyed_throws,
        "winner": winner,
        "calibration": [
            {"player": k.b, "placedAtMs": ms(first_frame(k.placed_at())), "removedAtMs": ms(first_frame(k.removed_at())),
             "knife": knife_key(k.knife, True)} for k in knives
        ],
    }
    with open(os.path.join(folder, "scene.json"), "w", encoding="utf-8") as f:
        f.write(dumps(key))
    sizes = {name: os.path.getsize(os.path.join(folder, f"{name}.tfrm")) for name in parts}
    return scene_id, sun, {n: len(j) for n, j in parts.items()}, sizes, scale, gain, time.time() - t_start


def check_design():
    """The scenes' timing claims hold at this frame rate."""
    by = {s["id"]: {q.player: q for q in s["throws"]} for s in SCENES}
    cw = by["clear-winner"]
    gap = ms(first_frame(cw[0].arrive)) - ms(first_frame(cw[1].arrive))
    assert 80 <= gap <= 120, f"clear-winner: {gap} ms apart"
    sf = by["same-frame"]
    assert first_frame(sf[0].arrive) == first_frame(sf[1].arrive), "same-frame: not the same frame"
    bo = by["bounce-out"]
    assert bo[0].kind == "bounceOut" and bo[0].arrive < bo[1].arrive, "bounce-out: the faster one must bounce"
    # Each knife arrives late in its frame's interval, so the frame before shows it well in
    # flight (~25 cm out at ~9 m/s), never a hair from the board: the frame it is in is clear-cut.
    for s in SCENES:
        for q in s["throws"]:
            lead = first_frame(q.arrive) / FPS - q.arrive
            assert lead < 0.25 / FPS, f"{s['id']}: player {q.player} arrives {lead * 1000:.0f} ms before its frame"


def dumps(obj):
    """JSON with short lists (points, radii) kept on one line."""
    text = json.dumps(obj, indent=2)
    short = re.compile(r"\[\s+([-0-9.,\s]+?)\s+\]")
    return short.sub(lambda m: "[" + ", ".join(x.strip() for x in m.group(1).split(",")) + "]", text) + "\n"


def write_index(out_root):
    """index.json: these scenes (kind quickDraw) first, then any other kind already listed
    (play.py's round scenes), kept as they are."""
    path = os.path.join(out_root, "index.json")
    others = []
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            others = [s for s in json.load(f)["scenes"] if s.get("kind", "quickDraw") != "quickDraw"]
    index = {"version": 1, "scenes": [
        {"id": s["id"], "kind": "quickDraw", "name": s["name"], "description": s["description"], "suns": SUN_ORDER}
        for s in SCENES] + others}
    with open(path, "w", encoding="utf-8") as f:
        f.write(dumps(index))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(HERE, "out", "quickdraw", "assets"),
                    help="where the scenes go (the app's assets/simulation)")
    ap.add_argument("--only", default=None, help="one folder, e.g. clear-winner/morning")
    ap.add_argument("--workers", type=int, default=max(1, (os.cpu_count() or 2) - 2))
    args = ap.parse_args()
    check_design()
    out_root = os.path.abspath(args.out)
    jobs = [(s, sun, out_root) for s in SCENE_IDS for sun in SUN_ORDER]
    if args.only:
        jobs = [j for j in jobs if f"{j[0]}/{j[1]}" == args.only]
        if not jobs:
            raise SystemExit(f"no folder {args.only}")
    else:
        for s in SCENE_IDS:
            shutil.rmtree(os.path.join(out_root, s), ignore_errors=True)
    os.makedirs(out_root, exist_ok=True)
    write_index(out_root)
    t0 = time.time()
    with mp.Pool(min(args.workers, len(jobs))) as pool:
        for scene_id, sun, frames, sizes, scale, gain, secs in pool.imap_unordered(render_folder, jobs):
            total = sum(sizes.values()) / 1e6
            print(f"{scene_id}/{sun}: {sum(frames.values())} frames "
                  f"({', '.join(f'{k} {v}' for k, v in frames.items())}), {total:.2f} MB, "
                  f"exposure x{scale:.2f} gain {gain:.1f}, {secs:.0f} s", flush=True)
    total = 0
    for dirpath, _, files in os.walk(out_root):
        total += sum(os.path.getsize(os.path.join(dirpath, f)) for f in files)
    print(f"done in {time.time() - t0:.0f} s: {out_root} ({total / 1e6:.1f} MB, {WIDTH}x{HEIGHT} at {FPS} fps)")


if __name__ == "__main__":
    main()
