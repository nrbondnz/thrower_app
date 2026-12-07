"""PROTOTYPE simulator: Play round scenes for the app's Simulation mode.

Throwaway (branch prototype/simulator). Renders three kinds of Play scene x 4 sun
positions (simulation-mode story, Task 7, on main):

- `solo`: one board, one player (Play, one target);
- `turns`: one board, two players taking turns (Play, two players sharing a target:
  each round is Player 1's three knives, collected, then Player 2's, collected, as
  lib/scoring/match.dart's PlayMode.sharedTarget plays it);
- `two-boards`: two boards, two players throwing at once (two-target Play).

Each scene and sun is in parts the app plays on cue: still, knife_in, knife_held,
knife_out (the calibration knife, as for Quick draw), round_1 .. round_3 (each:
the round's knives arriving one at a time, then the thrower(s) stepping in,
collecting them and stepping out, ending on the empty board), end; with a
`scene.json` answer key (its `rounds`), and entries in `index.json` (`kind`). The
contract is the main repo's `docs/thrower/stories/simulation-mode/Scene Format.md`
(Round scenes); shares no code with the app.

Usage, from the worktree root:

    python prototype/simulator/play.py --out ../thrower_app/assets/simulation
    python prototype/simulator/play_report.py --assets ../thrower_app/assets/simulation

Options: --only solo/morning (one folder), --workers N.
"""
from __future__ import annotations

import argparse
import json
import math
import multiprocessing as mp
import os
import shutil
import sys
import time
from dataclasses import dataclass

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import post  # noqa: E402
import quickdraw as qd  # noqa: E402
from render import Renderer, knife_boxes  # noqa: E402
from scene import FLIGHT_SECONDS, WOBBLE_SECONDS, Board, Scene, Throw, knife_axes, score_cut, thrower_x  # noqa: E402
from simulate import Timeline, render_linear, rotate  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))

# --- what is rendered ---------------------------------------------------------

# 15 fps: Play's ThrowWatcher looks at a frame at most every 60 ms (~15 a second), so a
# 30 fps scene would give it the same frames (every other one) at twice the bytes.
FPS = 15
JPEG_QUALITY = 18  # sized with the rest for ~40 MB of round scenes
LOOP_FRAMES = 6  # still, knife_held and end: 0.4 s, looped by the app
# One board, as a Play camera sees it: the phone beside the lane (out of the line of
# throw), 0.7 m to the left of the board's centre line at the throwing line, framing the
# board with 1.6 m across it. Square, 320 px: ring 1 is ~144 px across, as in Quick draw.
ONE_SIZE = (320, 320)
ONE_CAMERA = (-0.7, 1.35, 0.0)
ONE_ACROSS = 1.6
ONE_BOARD = (0.0, 1.55, qd.DISTANCE)
ONE_THROWER_X = 0.3  # both throwers release from here (right of the lane's centre)
# Two boards: Quick draw's camera (Mark's setup, the phone between the throwers), the
# middle 540 x 540 of its 540 x 960 picture: the same lens and the same board pixels,
# without the hedge above and the grass below.
TWO_SIZE = (540, 540)

LEAD = 0.5  # the round's first knife reaches the board this long after the part starts
GAP = 1.5  # between one player's knives
OFFSET = 0.6  # two boards: player 2's knives this long after player 1's
AFTER = 0.8  # from the last knife reaching the board to the collector starting to step in
HANDOVER = 0.9  # turns: from player 1's collector out of view to player 2's first knife
TAIL = 0.25  # the empty board after the last collector, before the part ends
COLLECT_STAGGER = 0.15
# A little variety in the throwing rhythm: added to knife k's time in round n (seconds).
JITTER = [0.0, 0.13, -0.1, 0.07, -0.05]


def jitter(round_no, k):
    return JITTER[(round_no + 2 * k) % len(JITTER)] if k else 0.0  # two boards: player 2's collector starts this much later
ROUNDS = 3
THROWS_PER_ROUND = 3  # GameSession.throwsPerRound
SUN_ORDER = qd.SUN_ORDER
MID = qd.MID


@dataclass
class RThrow:
    kind: str  # "stuck" or "bounceOut"
    radius: float  # metres from the bull
    angle_deg: float  # anticlockwise from the bull's right
    knife: str  # "wide" or "slim"
    pitch_deg: float  # handle up (+) or down (-) from square to the board
    yaw_deg: float
    score: int  # what it should score (checked against the geometry)


def S(radius, angle, knife, pitch, yaw, score):
    return RThrow("stuck", radius, angle, knife, pitch, yaw, score)


def B(radius, angle, knife, pitch, yaw):
    return RThrow("bounceOut", radius, angle, knife, pitch, yaw, 0)


# Each round: per player, three throws in order. A slim knife in straight (within 4 degrees)
# in every round; one bounce-out per scene (round 2); a mix of rings.
SCENES = [
    {
        "id": "solo", "kind": "solo", "players": 1, "boards": 1,
        "name": "Play: one player",
        "description": "One board, one player: 3 rounds of 3 knives, a bounce-out in round 2",
        "calibration": ["wide"],
        "rounds": [
            [[S(MID[3], 210, "wide", 16, 5, 3), S(MID[5], 60, "slim", 2, -1, 5), S(MID[2], 330, "wide", -12, 6, 2)]],
            [[S(MID[4], 120, "slim", 1.5, 2, 4), B(0.05, 280, "wide", 12, 4), S(MID[1], 20, "wide", 10, -7, 1)]],
            [[S(MID[4], 300, "wide", -8, 4, 4), S(MID[3], 150, "slim", -2, 1, 3), S(MID[2], 40, "wide", 6, -3, 2)]],
        ],
    },
    {
        "id": "turns", "kind": "turns", "players": 2, "boards": 1,
        "name": "Play: two players, one target",
        "description": "One board, two players taking turns: 3 rounds, each Player 1's 3 knives then "
                       "Player 2's, collected after each turn; a bounce-out in round 2",
        "calibration": ["wide"],
        "rounds": [
            [[S(MID[3], 200, "wide", 14, 4, 3), S(MID[5], 70, "slim", 2, -1, 5), S(MID[2], 320, "wide", -10, 6, 2)],
             [S(MID[4], 30, "slim", 1, 2, 4), S(MID[3], 140, "wide", 12, -5, 3), S(MID[1], 270, "slim", 9, 6, 1)]],
            [[S(MID[4], 160, "slim", -1.5, 1, 4), S(MID[2], 40, "wide", 15, 3, 2), S(MID[3], 280, "wide", -6, -6, 3)],
             [B(0.13, 110, "wide", 12, 4), S(MID[5], 220, "slim", 2, 2, 5), S(MID[2], 350, "wide", 8, -4, 2)]],
            [[S(MID[3], 60, "wide", 10, 5, 3), S(MID[4], 250, "slim", 1, -2, 4), S(MID[1], 150, "wide", -12, 6, 1)],
             [S(MID[4], 330, "slim", 2, 1, 4), S(MID[5], 180, "wide", 7, 3, 5), S(MID[3], 90, "slim", -1, -2, 3)]],
        ],
    },
    {
        "id": "two-boards", "kind": "twoBoards", "players": 2, "boards": 2,
        "name": "Play: two players, two targets",
        "description": "Two boards, a player at each, throwing at once: 3 rounds of 3 knives each, "
                       "a bounce-out in round 2",
        "calibration": ["wide", "slim"],
        "rounds": [
            [[S(MID[4], 200, "wide", 14, 4, 4), S(MID[3], 60, "slim", 2, -1, 3), S(MID[2], 320, "wide", -10, 6, 2)],
             [S(MID[5], 30, "slim", 1, 2, 5), S(MID[3], 140, "wide", 12, -5, 3), S(MID[2], 330, "slim", 1.5, -1, 2)]],
            [[S(MID[5], 160, "slim", -1.5, 1, 5), B(0.12, 30, "wide", 12, 4), S(MID[1], 280, "wide", -6, -6, 1)],
             [S(MID[4], 100, "wide", 10, 4, 4), S(MID[3], 220, "slim", 2, 2, 3), S(MID[4], 350, "slim", -2, 1, 4)]],
            [[S(MID[3], 60, "wide", 10, 5, 3), S(MID[4], 250, "slim", 1, -2, 4), S(MID[2], 200, "wide", -12, 6, 2)],
             [S(MID[2], 330, "wide", 8, -4, 2), S(MID[5], 180, "wide", 7, 3, 5), S(MID[3], 90, "slim", -1, -2, 3)]],
        ],
    },
]
SCENE_IDS = [s["id"] for s in SCENES]


def make_scene(spec, sun: str) -> Scene:
    if spec["boards"] == 2:
        w, h = TWO_SIZE
        return Scene(f"play_{spec['id']}_{sun}", spec["name"], qd.mark_boards(), qd.SUNS[sun],
                     horizontal_fov=qd.HORIZONTAL_FOV, width=w, height=h, fps=FPS, seed=1,
                     jpeg_quality=JPEG_QUALITY)
    w, h = ONE_SIZE
    board = Board("one", 1, ONE_BOARD, scheme="marks", style="stencil", wear=0.35, seed=11)
    fov = 2 * math.degrees(math.atan(ONE_ACROSS / 2 / math.dist(ONE_CAMERA, ONE_BOARD)))
    return Scene(f"play_{spec['id']}_{sun}", spec["name"], [board], qd.SUNS[sun], camera_position=ONE_CAMERA,
                 look_at=ONE_BOARD, horizontal_fov=fov, width=w, height=h, fps=FPS, seed=1,
                 jpeg_quality=JPEG_QUALITY)


def first_frame(t: float) -> int:
    """The first frame showing time t (frame i is shown at i / FPS)."""
    return int(math.ceil(t * FPS - 1e-9))


def ms(frame: int) -> int:
    return round(frame * 1000 / FPS)


def late_in_frame(t: float) -> float:
    """t moved to just before the next frame time: the knife arrives late in its frame's
    interval, so the frame before shows it well in flight and the frame it is in is clear-cut."""
    return first_frame(t) / FPS - 0.006


# --- collecting -----------------------------------------------------------------

STAND = 0.62  # the collector stands beside the board, this far out from its centre
STEP, REACH, PULL, BACK = 0.30, 0.28, 0.22, 0.20


class Collector(qd.CalibKnife):
    """A thrower collecting their knives: steps in beside the board, pulls each stuck knife
    (the pulled ones held in the hand), steps out of view. Picks up nothing else: a
    bounced knife on the ground goes when they reach the board."""

    def __init__(self, scene, b, player, side, start, knives, bounced):
        self.board = scene.boards[b]
        self.b = player  # the shirt
        self.out = side  # -1: stands left of the board, 1: right
        bx, _, bz = self.board.centre
        self.z = bz - 0.25
        self.t0 = start
        self.bounced = bounced  # throw indices, removed once at the board
        self.knives = []  # (throw index, Throw, a, b, c, entry)
        for i, th, entry in knives:
            a, bb, c = knife_axes(self.board, th.pitch, th.yaw)
            self.knives.append((i, th, a, bb, c, np.asarray(entry, dtype=np.float64)))
        # Nearest the collector first.
        self.knives.sort(key=lambda k: -side * k[5][0])

    def x_at(self, f):
        return self.board.centre[0] + self.out * qd.lerp(qd.OUT_OF_VIEW, STAND, f)

    @staticmethod
    def grip(k, d):
        _, th, a, _, _, entry = k
        return entry + a * (d + th.knife.blade_length + th.knife.handle_length / 2)

    @staticmethod
    def knife_at(k, d):
        _, th, a, bb, c, entry = k
        if d >= 0:
            return knife_boxes(entry + a * d, a, bb, c, th.knife, extra_depth=th.knife.depth)
        return knife_boxes(entry, a, bb, c, th.knife, extra_depth=th.knife.depth + d)

    @staticmethod
    def held(k, hand):
        """A pulled knife held by its handle at `hand`."""
        _, th, a, bb, c, _ = k
        tip = hand - a * (th.knife.blade_length + th.knife.handle_length / 2)
        return knife_boxes(tip, a, bb, c, th.knife, extra_depth=th.knife.depth)

    def marks(self):
        """Times: stepped in, then per knife (reach done, pull done), back, out."""
        t = self.t0 + STEP
        at_board = t
        pulls = []
        for _ in self.knives:
            pulls.append((t + REACH, t + REACH + PULL))
            t += REACH + PULL
        return at_board, pulls, t + BACK, t + BACK + STEP

    def pull_start(self, k_index):
        return self.marks()[1][k_index][0]

    def removed_at(self, k_index):
        """When knife k's tip leaves the wood (d crosses 0 in its pull)."""
        _, th, *_ = self.knives[k_index]
        r0, r1 = self.marks()[1][k_index]
        f = th.knife.depth / (th.knife.depth + qd.PUSH_FROM)
        lo, hi = 0.0, 1.0
        for _ in range(50):
            mid = (lo + hi) / 2
            lo, hi = (mid, hi) if qd.smooth(mid) < f else (lo, mid)
        return r0 + lo * (r1 - r0)

    def end(self):
        return self.marks()[3]

    def state(self, t):
        """(throw indices this collector has taken, dynamic boxes) at time t."""
        at_board, pulls, back, out = self.marks()
        taken = set()
        if t >= at_board:
            taken.update(self.bounced)
        if t < self.t0 or t >= out:
            if t >= out:
                taken.update(k[0] for k in self.knives)
            return taken, []
        if t < at_board:
            x = self.x_at(qd.segment(t, self.t0, at_board))
            return taken, self.person(x, self.ready(x))
        x = self.x_at(1.0)
        hand = self.ready(x)
        boxes = []
        holding = []
        prev = self.ready(x)
        for n, (k, (r0, r1)) in enumerate(zip(self.knives, pulls)):
            start = r0 - REACH
            if t < start:
                break
            if t < r0:  # reaching for it
                hand = qd.lerp(prev, self.grip(k, -k[1].knife.depth), qd.segment(t, start, r0))
                break
            taken.add(k[0])
            if t < r1:  # pulling it out
                d = qd.lerp(-k[1].knife.depth, qd.PUSH_FROM, qd.segment(t, r0, r1))
                hand = self.grip(k, d)
                boxes += self.knife_at(k, d)
                break
            prev = self.grip(k, qd.PUSH_FROM)
            hand = prev
            holding.append(k)
        else:
            if t < back:
                hand = qd.lerp(prev, self.ready(x), qd.segment(t, back - BACK, back))
            else:
                x = self.x_at(1.0 - qd.segment(t, back, out))
                hand = self.ready(x)
        for k in holding:
            boxes += self.held(k, hand)
        return taken, self.person(x, hand) + boxes


# --- a round --------------------------------------------------------------------


class RoundTimeline(Timeline):
    """simulate.Timeline's flight, stick, wobble and bounce for one round's throws (time 0 =
    the round part's first frame), with the collectors taking the knives."""

    def __init__(self, scene, throws, throw_from, collectors, duration):
        self.scene = scene
        self.throws = throws
        self.throw_from = throw_from  # per throw: where it leaves the hand (x)
        self.visits = []
        self.collectors = collectors
        self.duration = duration
        self.frames_total = int(math.ceil(duration * FPS))
        rng = np.random.default_rng(scene.seed + 5)
        self.lie_angle = [float(rng.uniform(0, 2 * math.pi)) for _ in throws]
        self.shirts = qd.SHIRTS
        self.removed_at = {}

    def state(self, t):
        static_keys, static, dynamic = [], [], []
        taken = set()
        for c in self.collectors:
            got, boxes = c.state(t)
            taken |= got
            dynamic += boxes
        for i, th in enumerate(self.throws):
            if i in taken or t < th.release:
                continue
            board = self.scene.boards[th.board]
            a, b, c = knife_axes(board, th.pitch, th.yaw)
            if t < th.arrive:  # in flight, spinning
                tau = (t - th.release) / FLIGHT_SECONDS
                start = np.array([self.throw_from[i], 1.75, 0.6])
                e = self.entry(th)
                p = start + (e - start) * tau + np.array([0, 0.25 * math.sin(math.pi * tau), 0])
                phi = -2 * math.pi * 1.25 * (1 - tau)
                dynamic += knife_boxes(p, rotate(a, c, phi), rotate(b, c, phi), c, th.knife, extra_depth=th.knife.depth)
            elif th.kind == "stuck":
                if t < th.settled:
                    dt = t - th.arrive
                    dynamic += self.stuck_pose(th, 0.1 * math.exp(-dt / 0.08) * math.sin(2 * math.pi * 13 * dt))
                else:
                    static_keys.append(i)
                    static += self.stuck_pose(th)
            else:  # bounced: back off the face, falling and tumbling, then on the ground
                dt = t - th.arrive
                if t < th.settled:
                    p = self.bounce_point(th, dt)
                    if p[1] > 0.03:
                        phi = 6.0 * dt
                        dynamic += knife_boxes(p, rotate(a, c, phi), rotate(b, c, phi), c, th.knife, extra_depth=th.knife.depth)
                        continue
                static_keys.append(i)
                static += self.lying_pose(i, th)
        return tuple(static_keys), static, dynamic


def make_throw(scene, board_index, round_no, index, arrive, r: RThrow, label):
    board = scene.boards[board_index]
    a = math.radians(r.angle_deg)
    s, t = r.radius * math.cos(a), r.radius * math.sin(a)
    th = Throw(board_index, round_no, index, arrive - FLIGHT_SECONDS, arrive, r.kind, s, t, math.radians(r.pitch_deg),
               math.radians(r.yaw_deg), qd.KNIVES[r.knife](), slim=r.knife == "slim",
               straight=abs(r.pitch_deg) <= 4 and abs(r.yaw_deg) <= 4)
    if r.kind == "stuck":
        th.settled = arrive + WOBBLE_SECONDS
        th.score, th.ring_radius, th.line_touch = score_cut(board, s, t, th.pitch, th.yaw, th.knife)
    else:
        th.settled = arrive + 0.6
        th.score = 0
    if th.score != r.score:
        raise ValueError(f"{label}: scores {th.score}, meant {r.score}")
    return th


def build_round(scene, spec, round_no):
    """One round's throws, who threw each, the collectors and the part's length."""
    plan = spec["rounds"][round_no - 1]
    throws, players, throw_from, collectors = [], [], [], []
    tl = RoundTimeline(scene, [], [], [], 0)  # for entry()

    def add(player, board_index, arrive, r, k):
        th = make_throw(scene, board_index, round_no, len(throws), late_in_frame(arrive), r,
                        f"{spec['id']} round {round_no} player {player + 1} knife {k + 1}")
        throws.append(th)
        players.append(player)
        throw_from.append(ONE_THROWER_X if spec["boards"] == 1 else thrower_x(board_index))
        return th

    def collector(player, board_index, side, start, idx):
        stuck = [(i, throws[i], tl.entry(throws[i])) for i in idx if throws[i].kind == "stuck"]
        bounced = [i for i in idx if throws[i].kind != "stuck"]
        return Collector(scene, board_index, player, side, start, stuck, bounced)

    if spec["kind"] == "twoBoards":
        idx = {0: [], 1: []}
        for p in (0, 1):
            for k, r in enumerate(plan[p]):
                add(p, p, LEAD + p * OFFSET + k * GAP + jitter(round_no + p, k), r, k)
                idx[p].append(len(throws) - 1)
        start = max(th.arrive for th in throws) + AFTER
        for p in (0, 1):
            collectors.append(collector(p, p, -1 if p == 0 else 1, start + p * COLLECT_STAGGER, idx[p]))
    else:
        t = LEAD
        for p, turn in enumerate(plan):
            idx = []
            for k, r in enumerate(turn):
                add(p, 0, t + k * GAP + jitter(round_no + p, k), r, k)
                idx.append(len(throws) - 1)
            start = throws[-1].arrive + AFTER
            c = collector(p, 0, 1, start, idx)
            collectors.append(c)
            t = c.end() + HANDOVER
    duration = max(c.end() for c in collectors) + TAIL
    return RoundTimeline(scene, throws, throw_from, collectors, duration), players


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
    scene = make_scene(spec, sun)
    renderer = Renderer(scene)
    knives = [qd.CalibKnife(scene, b, qd.KNIVES[kind]()) for b, kind in enumerate(spec["calibration"])]
    rounds = [build_round(scene, spec, n) for n in range(1, ROUNDS + 1)]
    folder = os.path.join(out_root, scene_id, sun)
    os.makedirs(folder, exist_ok=True)
    seed_base = 1000 + (SCENE_IDS.index(scene_id) * 10 + SUN_ORDER.index(sun)) * 20

    still_tl = qd.CalibTimeline(scene, knives, "still")
    first = render_linear(renderer, still_tl, {}, 0.0)
    scale, _ = post.exposure(first)
    gain = qd.GAIN[sun]

    in_tl = qd.CalibTimeline(scene, knives, "in")
    out_tl = qd.CalibTimeline(scene, knives, "out")
    held_tl = qd.CalibTimeline(scene, knives, "held")
    n_in, n_out = int(math.ceil(in_tl.duration * FPS)), int(math.ceil(out_tl.duration * FPS))
    parts = {
        "still": render_part(renderer, still_tl, LOOP_FRAMES, scale, gain, seed_base + 0),
        "knife_in": render_part(renderer, in_tl, n_in, scale, gain, seed_base + 1),
        "knife_held": render_part(renderer, held_tl, LOOP_FRAMES, scale, gain, seed_base + 2),
        "knife_out": render_part(renderer, out_tl, n_out, scale, gain, seed_base + 3),
    }
    for n, (tl, _) in enumerate(rounds, start=1):
        parts[f"round_{n}"] = render_part(renderer, tl, tl.frames_total, scale, gain, seed_base + 3 + n)
    parts["end"] = render_part(renderer, still_tl, LOOP_FRAMES, scale, gain, seed_base + 9)
    w, h = scene.width, scene.height
    for name, jpegs in parts.items():
        post.pack_jpegs(os.path.join(folder, f"{name}.tfrm"), w, h, FPS, jpegs)

    # The answer key.
    keyed_rounds = []
    for n, (tl, players) in enumerate(rounds, start=1):
        throws = []
        for th, p in zip(tl.throws, players):
            e = renderer.cam.project(tl.entry(th))[0]
            throws.append({
                "player": p, "board": th.board, "atMs": ms(first_frame(th.arrive)), "stuck": th.kind == "stuck",
                "score": th.score, "entry": [round(float(e[0]), 1), round(float(e[1]), 1)],
                "knife": qd.knife_key(th.knife, th.straight),
            })
        throws.sort(key=lambda t: (t["atMs"], t["board"]))  # in the order they arrive
        collections = []
        for c in tl.collectors:
            collections.append({
                "player": c.b, "board": scene.boards.index(c.board),
                "startedAtMs": ms(first_frame(c.t0)),
                "lastKnifeOutAtMs": ms(first_frame(max(c.removed_at(k) for k in range(len(c.knives))))),
                "collectedAtMs": ms(first_frame(c.end())),
            })
        keyed_rounds.append({
            "round": n, "part": f"round_{n}", "frames": tl.frames_total, "throws": throws,
            "collections": collections, "collectedAtMs": max(c["collectedAtMs"] for c in collections),
        })
    key = {
        "version": 1, "id": scene_id, "kind": spec["kind"], "sun": sun, "fps": FPS, "width": w, "height": h,
        "players": spec["players"], "throwsPerRound": THROWS_PER_ROUND,
        "boards": [qd.board_key(renderer, scene, b) for b in range(len(scene.boards))],
        "calibration": [
            {"player": k.b, "board": k.b, "placedAtMs": ms(first_frame(k.placed_at())),
             "removedAtMs": ms(first_frame(k.removed_at())), "knife": qd.knife_key(k.knife, True)} for k in knives
        ],
        "rounds": keyed_rounds,
    }
    with open(os.path.join(folder, "scene.json"), "w", encoding="utf-8") as f:
        f.write(qd.dumps(key))
    sizes = {name: os.path.getsize(os.path.join(folder, f"{name}.tfrm")) for name in parts}
    return scene_id, sun, {n: len(j) for n, j in parts.items()}, sizes, scale, gain, time.time() - t_start


def check_design():
    """Each round has a slim knife in straight; the scene a bounce-out; arrivals late in
    their frames; a player's knives far enough apart for the watcher to settle between."""
    for s in SCENES:
        bounces = 0
        for n, plan in enumerate(s["rounds"], start=1):
            assert len(plan) == (1 if s["kind"] == "solo" else 2), f"{s['id']} round {n}: players"
            flat = [r for turn in plan for r in turn]
            assert all(len(turn) == THROWS_PER_ROUND for turn in plan), f"{s['id']} round {n}: 3 throws each"
            assert any(r.knife == "slim" and abs(r.pitch_deg) <= 4 and abs(r.yaw_deg) <= 4 and r.kind == "stuck"
                       for r in flat), f"{s['id']} round {n}: no slim knife in straight"
            bounces += sum(r.kind == "bounceOut" for r in flat)
        assert bounces >= 1, f"{s['id']}: no bounce-out"
    # The watcher settles 0.3 s after a knife's wobble (0.3 s) or a bounced knife's fall (0.6 s).
    assert GAP >= 0.3 + 0.3 + 0.6 and AFTER + STEP >= 0.6 + 0.3 - 1e-9


def write_index(out_root):
    """index.json: the Quick draw scenes kept as they are (kind quickDraw), then these."""
    path = os.path.join(out_root, "index.json")
    scenes = []
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            scenes = [s for s in json.load(f)["scenes"] if s.get("kind", "quickDraw") == "quickDraw"]
    for s in scenes:
        s.setdefault("kind", "quickDraw")
    scenes += [{"id": s["id"], "kind": s["kind"], "name": s["name"], "description": s["description"],
                "suns": SUN_ORDER} for s in SCENES]
    with open(path, "w", encoding="utf-8") as f:
        f.write(qd.dumps({"version": 1, "scenes": scenes}))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(HERE, "out", "play", "assets"),
                    help="where the scenes go (the app's assets/simulation)")
    ap.add_argument("--only", default=None, help="one folder, e.g. solo/morning")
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
    for s in SCENE_IDS:
        for dirpath, _, files in os.walk(os.path.join(out_root, s)):
            total += sum(os.path.getsize(os.path.join(dirpath, f)) for f in files)
    print(f"done in {time.time() - t0:.0f} s: {out_root} (round scenes {total / 1e6:.1f} MB at {FPS} fps)")


if __name__ == "__main__":
    main()
