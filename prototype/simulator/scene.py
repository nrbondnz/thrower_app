"""PROTOTYPE simulator: declared scenes and seeded sessions.

Throwaway (branch prototype/simulator). Shares no code with the app: every
number here is declared, never measured by the app.

World: metres; x right, y up, z from the throwing line towards the boards.
The phone stands at the throwing line between the two throwers (Nigel,
2026-12-06), pointing at both boards.
"""
from __future__ import annotations

import math
import random
from dataclasses import dataclass, field, replace

import numpy as np

# Ring outer edges as a share of ring 1's outer edge (IKTHOF layout).
RING_FRACTIONS = [0.2, 0.4, 0.6, 0.8, 1.0]
SCORES = [5, 4, 3, 2, 1]

# Linear-light albedos.
WOOD = (0.42, 0.27, 0.15)
COLOURS = {
    "red": (0.50, 0.035, 0.03),
    "black": (0.025, 0.022, 0.02),
    "wood": WOOD,
}
# Colour of rings 5, 4, 3, 2, 1.
SCHEMES = {
    "red_on_wood": ["red", "wood", "red", "wood", "red"],
    "black_on_wood": ["black", "wood", "black", "wood", "black"],
    # Mark's stencilled boards (gapped-rings story): red 5, wood 4, black 3, wood 2, black 1.
    "marks": ["red", "wood", "black", "wood", "black"],
}


@dataclass
class Board:
    id: str
    player: int
    centre: tuple[float, float, float]
    scheme: str = "red_on_wood"
    style: str = "solid"  # or "stencil": rings painted in arcs with gaps
    shape: str = "round"  # or "square"
    ring1_radius: float = 0.36  # metres, ring 1's outer edge
    wood_radius: float = 0.40  # the log round (or half the square's side)
    lean_back_degrees: float = 4.0  # boards usually lean back a little
    yaw_degrees: float = 0.0  # turned towards the thrower
    wear: float = 0.25  # 0 new paint .. 1 worn through
    scars: int = 260  # old knife cuts on the face
    outer_paint: str | None = None  # colour painted from ring 1 out to the bark (the reference board: red)
    seed: int = 0

    @property
    def ring_radii(self) -> list[float]:
        return [f * self.ring1_radius for f in RING_FRACTIONS]

    def frame(self):
        """Unit vectors: normal (towards the camera side), right, up."""
        lean = math.radians(self.lean_back_degrees)
        yaw = math.radians(self.yaw_degrees)
        # Facing -z, leaning back (top further away), then turned by yaw about y.
        n = np.array([0.0, math.sin(lean), -math.cos(lean)])
        up = np.array([0.0, math.cos(lean), math.sin(lean)])
        rot = np.array([[math.cos(yaw), 0, math.sin(yaw)], [0, 1, 0], [-math.sin(yaw), 0, math.cos(yaw)]])
        n, up = rot @ n, rot @ up
        right = np.cross(up, n) * -1.0  # right-handed so that right ≈ +x when facing -z
        right /= np.linalg.norm(right)
        return n, right, up


@dataclass
class Light:
    condition: str = "day"
    sun_direction: tuple[float, float, float] = (-0.45, 0.75, -0.48)  # towards the sun (behind the line, up, left)
    sun: float = 3.0  # irradiance on a surface facing the sun
    sun_colour: tuple[float, float, float] = (1.0, 0.96, 0.9)
    ambient: float = 0.55
    ambient_colour: tuple[float, float, float] = (0.85, 0.9, 1.0)
    lamp: float = 0.0  # a work light near the line, aimed at the boards
    lamp_position: tuple[float, float, float] = (0.0, 2.4, 0.8)
    lamp_colour: tuple[float, float, float] = (1.0, 0.85, 0.65)
    flicker: float = 0.0  # share of the lamp that pulses (mains seen at 30 fps)
    flicker_hz: float = 10.0  # 100 Hz mains aliased by 30 fps
    exposure_seconds: float = 1 / 250


@dataclass
class Scene:
    name: str
    description: str
    boards: list[Board]
    light: Light = field(default_factory=Light)
    camera_position: tuple[float, float, float] = (0.0, 1.35, 0.0)
    look_at: tuple[float, float, float] | None = None  # default: between the boards
    horizontal_fov: float = 66.0  # a phone's main camera (about 26 mm)
    width: int = 1920
    height: int = 1080
    fps: int = 30
    fence_distance: float = 0.35  # behind the boards
    rounds: int = 2
    knives_per_round: int = 3
    bounce_chance: float = 0.12
    line_touch_chance: float = 0.2
    seed: int = 1
    jpeg_quality: int = 85
    slim_share: float = 0.0  # share of knives that are slim one-piece throwing knives
    straight_share: float = 0.0  # share that go in straight (0-4 degrees from square to the board)
    calibration: bool = False  # a calibration knife placed in each bull at the start, held, then taken out


def two_boards(distance: float, spacing: float = 1.5, height: float = 1.55, **kw) -> list[Board]:
    return [
        Board("left", 1, (-spacing / 2, height, distance), seed=11, **kw),
        Board("right", 2, (spacing / 2, height, distance), seed=23, **kw),
    ]


def presets() -> dict[str, Scene]:
    base = _base_presets()
    # The same scenes (same throws) with a calibration knife step first.
    for name in CALIBRATED:
        base[name + "_calib"] = replace(base[name], name=name + "_calib", calibration=True,
                                        description=base[name].description + " With a calibration knife in each bull first.")
    return base


CALIBRATED = ["overcast_4m_marks_slim", "day_4m_slim_straight", "dusk_3m_black_slim", "overcast_4m_marks",
              "day_4m_reference", "night_lamp_3m_flicker"]


def _base_presets() -> dict[str, Scene]:
    return {
        s.name: s
        for s in [
            Scene(
                "day_3m_red",
                "Sunny day, two red-on-wood log rounds 3 m from the line, phone between the throwers.",
                two_boards(3.0, scheme="red_on_wood"),
                rounds=3,
                seed=1,
            ),
            Scene(
                "day_3m_reference",
                "Sunny day, two boards painted like the app's reference board (red rings, red to the edge), 3 m from the line.",
                two_boards(3.0, scheme="red_on_wood", outer_paint="red"),
                rounds=2,
                seed=5,
            ),
            Scene(
                "day_4m_reference",
                "As day_3m_reference but 4 m from the line (the far end of the supported setup): only the distance changes.",
                two_boards(4.0, scheme="red_on_wood", outer_paint="red"),
                rounds=2,
                seed=5,
            ),
            Scene(
                "day_3m_slim_straight",
                "Sunny day, reference boards 3 m from the line; every knife slim (16 mm, one piece) and in straight, "
                "so from the line it shows little more than its end: the smallest footprint the camera gets.",
                two_boards(3.0, scheme="red_on_wood", outer_paint="red"),
                rounds=3,
                seed=7,
                slim_share=1.0,
                straight_share=1.0,
            ),
            Scene(
                "day_4m_slim_straight",
                "As day_3m_slim_straight but 4 m from the line: slim, straight-in knives at the far end of the supported setup.",
                two_boards(4.0, scheme="red_on_wood", outer_paint="red"),
                rounds=3,
                seed=7,
                slim_share=1.0,
                straight_share=1.0,
            ),
            Scene(
                "overcast_4m_marks",
                "Overcast day, Mark's stencilled red/wood/black rounds 4 m from the line.",
                two_boards(4.0, scheme="marks", style="stencil", wear=0.35),
                Light(condition="overcast", sun=0.6, ambient=1.1, exposure_seconds=1 / 120),
                rounds=2,
                seed=2,
            ),
            Scene(
                "dusk_3m_black",
                "Dusk, low warm sun, two black-on-wood rounds 3.5 m from the line; more grain and blur.",
                two_boards(3.5, scheme="black_on_wood", wear=0.4),
                Light(condition="dusk", sun_direction=(-0.8, 0.18, -0.55), sun=0.45, sun_colour=(1.0, 0.7, 0.45),
                      ambient=0.16, ambient_colour=(0.6, 0.65, 0.9), exposure_seconds=1 / 60),
                rounds=2,
                seed=3,
            ),
            Scene(
                "overcast_4m_marks_slim",
                "As overcast_4m_marks (Mark's stencilled rounds, overcast, 4 m) but every knife slim and in straight.",
                two_boards(4.0, scheme="marks", style="stencil", wear=0.35),
                Light(condition="overcast", sun=0.6, ambient=1.1, exposure_seconds=1 / 120),
                rounds=3,
                seed=2,
                slim_share=1.0,
                straight_share=1.0,
            ),
            Scene(
                "dusk_3m_black_slim",
                "As dusk_3m_black (low warm sun, black-on-wood rounds, 3.5 m) but every knife slim and in straight.",
                two_boards(3.5, scheme="black_on_wood", wear=0.4),
                Light(condition="dusk", sun_direction=(-0.8, 0.18, -0.55), sun=0.45, sun_colour=(1.0, 0.7, 0.45),
                      ambient=0.16, ambient_colour=(0.6, 0.65, 0.9), exposure_seconds=1 / 60),
                rounds=3,
                seed=3,
                slim_share=1.0,
                straight_share=1.0,
            ),
            Scene(
                "night_lamp_3m_flicker",
                "Night, one work light by the line that flickers: the light check should say it isn't good.",
                two_boards(3.0, scheme="red_on_wood"),
                Light(condition="night", sun=0.0, ambient=0.003, lamp=0.1, flicker=0.35, exposure_seconds=1 / 30),
                rounds=1,
                seed=4,
            ),
        ]
    }


# --- A seeded session -------------------------------------------------------


@dataclass
class Knife:
    blade_length: float = 0.13
    blade_width: float = 0.026
    blade_thickness: float = 0.004
    handle_length: float = 0.11
    handle_width: float = 0.024
    handle_thickness: float = 0.016
    handle_colour: tuple[float, float, float] = (0.05, 0.04, 0.035)
    depth: float = 0.025  # how far the blade goes into the wood


@dataclass
class Throw:
    board: int
    round: int
    index: int
    release: float  # seconds
    arrive: float
    kind: str  # "stuck" or "bounceOut"
    s: float = 0.0  # entry on the board face, metres right of centre
    t: float = 0.0  # metres up
    pitch: float = 0.0  # knife tilt from the normal (radians, + handle up)
    yaw: float = 0.0
    knife: Knife = field(default_factory=Knife)
    settled: float = 0.0
    score: int = 0
    ring_radius: float = 0.0
    line_touch: bool = False
    slim: bool = False
    straight: bool = False
    calibration: bool = False  # placed by hand in the bull, not thrown


@dataclass
class Visit:
    board: int
    round: int
    start: float
    arrive: float  # at the board
    leave: float
    end: float  # back at the line
    removals: list[float] = field(default_factory=list)  # one time per knife, in throw order


FLIGHT_SECONDS = 0.38
WOBBLE_SECONDS = 0.3
WALK_SPEED = 1.3  # m/s


def knife_axes(board: Board, pitch: float, yaw: float):
    """A stuck knife's axes in the world: a (out of the board along the blade
    to the handle), b (the blade's width), c (its thickness, roughly
    horizontal: the knife spins in a vertical plane)."""
    n, right, up = board.frame()
    a = n * math.cos(pitch) + up * math.sin(pitch) + right * math.sin(yaw)
    a /= np.linalg.norm(a)
    c = right - np.dot(right, a) * a
    c /= np.linalg.norm(c)
    b = np.cross(c, a)
    return a, b, c


def score_cut(board: Board, s: float, t: float, pitch: float, yaw: float, knife: Knife):
    """Higher-ring rule on the cut: the cut is the blade's width where it
    enters the face; the score is the best ring any part of it touches."""
    _, right, up = board.frame()
    _, b, _ = knife_axes(board, pitch, yaw)
    direction = np.array([np.dot(b, right), np.dot(b, up)])
    direction /= np.linalg.norm(direction)
    half = knife.blade_width / 2
    points = [np.array([s, t]) + direction * k * half for k in np.linspace(-1, 1, 41)]
    radii = [float(np.hypot(*p)) for p in points]
    nearest, farthest = min(radii), max(radii)
    score = 0
    for edge, value in zip(board.ring_radii, SCORES):
        if nearest <= edge:
            score = value
            break
    touches = any(nearest < edge < farthest for edge in board.ring_radii)
    return score, nearest / board.ring1_radius, touches


def session(scene: Scene):
    """Throws and collections for both boards: both throwers throw at once
    (two targets), a knife every ~3 s, then both collect."""
    rng = random.Random(scene.seed)
    throws: list[Throw] = []
    visits: list[Visit] = []
    t = 2.0
    if scene.calibration:
        t = calibration_step(scene, random.Random(scene.seed + 101), throws, visits, t - 0.5)
    ring_weights = [0.18, 0.26, 0.24, 0.18, 0.1, 0.04]  # 5,4,3,2,1, wood outside ring 1
    bounced = False
    for r in range(1, scene.rounds + 1):
        for k in range(1, scene.knives_per_round + 1):
            for b, board in enumerate(scene.boards):
                release = t + (0.0 if b == 0 else rng.uniform(0.7, 1.3))
                arrive = release + FLIGHT_SECONDS
                kind = "bounceOut" if rng.random() < scene.bounce_chance else "stuck"
                if not bounced and r == scene.rounds and k == 2 and b == 1:
                    kind = "bounceOut"  # at least one per scene
                bounced = bounced or kind == "bounceOut"
                knife = Knife(handle_colour=rng.choice([(0.05, 0.04, 0.035), (0.28, 0.13, 0.06), (0.55, 0.56, 0.58)]))
                # Extra draws only when asked, so the older scenes stay as they were.
                slim = scene.slim_share > 0 and rng.random() < scene.slim_share
                if slim:
                    knife = slim_knife(rng)
                # Where it lands: a ring, then a spot inside it.
                ring = rng.choices(range(6), ring_weights)[0]
                rr = [0.0] + board.ring_radii + [board.wood_radius * 0.97]
                lo, hi = rr[ring], rr[ring + 1]
                if rng.random() < scene.line_touch_chance and ring < 5:
                    radius = hi + rng.uniform(-0.006, 0.006)  # on the line
                else:
                    pad = 0.18 * (hi - lo)
                    radius = rng.uniform(lo + pad, hi - pad) if hi - lo > 2 * pad else (lo + hi) / 2
                angle = rng.uniform(0, 2 * math.pi)
                s, tt = radius * math.cos(angle), radius * math.sin(angle)
                pitch = math.radians(rng.uniform(8, 42)) * rng.choice([-1, 1])
                yaw = math.radians(rng.uniform(-12, 12))
                straight = scene.straight_share > 0 and rng.random() < scene.straight_share
                if straight:
                    pitch = math.radians(rng.uniform(0, 4)) * rng.choice([-1, 1])
                    yaw = math.radians(rng.uniform(-3, 3))
                th = Throw(b, r, k, release, arrive, kind, s, tt, pitch, yaw, knife, slim=slim, straight=straight)
                if kind == "stuck":
                    th.settled = arrive + WOBBLE_SECONDS
                    th.score, th.ring_radius, th.line_touch = score_cut(board, s, tt, pitch, yaw, knife)
                else:
                    th.settled = arrive + 0.6  # fallen to the ground
                    th.score = 0
                throws.append(th)
            t += 3.0
        # Collection: each thrower walks to their own board and back.
        t += 0.8
        latest = t
        for b, board in enumerate(scene.boards):
            start = t + rng.uniform(0.0, 0.6)
            walk = math.hypot(board.centre[0] - thrower_x(b), board.centre[2] - 0.45) / WALK_SPEED
            arrive = start + walk
            mine = [th for th in throws if th.board == b and th.round == r and th.kind == "stuck"]
            removals = [arrive + 0.5 + 0.55 * i for i in range(len(mine))]
            leave = arrive + 0.5 + 0.55 * len(mine) + 0.4
            end = leave + walk
            visits.append(Visit(b, r, start, arrive, leave, end, removals))
            latest = max(latest, end)
        t = latest + 1.5
    duration = t + 0.5
    return throws, visits, duration


CALIBRATION_HOLD = 4.0  # seconds still with the knife in, for the app to look at it


def calibration_step(scene: Scene, rng: random.Random, throws: list, visits: list, t: float) -> float:
    """Each thrower walks up, pushes a calibration knife (their usual knife,
    straight in) into the bull, walks back; the boards are left still for
    CALIBRATION_HOLD; then each walks up again and takes it out. Round 0.
    Returns when throwing can start."""
    knives = [slim_knife(rng) if scene.slim_share > 0 else Knife() for _ in scene.boards]
    ends = []
    for b, board in enumerate(scene.boards):
        start = t + rng.uniform(0.0, 0.4)
        walk = math.hypot(board.centre[0] - thrower_x(b), board.centre[2] - 0.45) / WALK_SPEED
        arrive = start + walk
        placed = arrive + 0.6
        th = Throw(b, 0, 0, placed, placed, "stuck", 0.0, 0.0, math.radians(rng.uniform(-2, 2)),
                   math.radians(rng.uniform(-2, 2)), knives[b], settled=placed, slim=scene.slim_share > 0,
                   straight=True, calibration=True)
        th.score, th.ring_radius, th.line_touch = score_cut(board, 0.0, 0.0, th.pitch, th.yaw, th.knife)
        throws.append(th)
        leave = placed + 0.4
        visits.append(Visit(b, 0, start, arrive, leave, leave + walk, []))
        ends.append(leave + walk)
    t = max(ends) + CALIBRATION_HOLD
    ends = []
    for b, board in enumerate(scene.boards):
        start = t + rng.uniform(0.0, 0.4)
        walk = math.hypot(board.centre[0] - thrower_x(b), board.centre[2] - 0.45) / WALK_SPEED
        arrive = start + walk
        leave = arrive + 0.5 + 0.4
        visits.append(Visit(b, 0, start, arrive, leave, leave + walk, [arrive + 0.5]))
        ends.append(leave + walk)
    return max(ends) + 2.0


def slim_knife(rng: random.Random) -> Knife:
    """A slim one-piece throwing knife: 16 mm wide, 3 mm steel, the handle the
    blade's own steel (sometimes cord-wrapped), so there is no wide handle to see."""
    return Knife(blade_width=0.016, blade_thickness=0.003, handle_width=0.016, handle_thickness=0.006,
                 handle_colour=rng.choice([(0.55, 0.56, 0.58), (0.55, 0.56, 0.58), (0.06, 0.06, 0.07)]))


def thrower_x(board: int) -> float:
    """Throwers stand either side of the phone, at the line."""
    return -0.65 if board == 0 else 0.65
