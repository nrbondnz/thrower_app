"""PROTOTYPE simulator: render a scene to a recording and its answer key.

Throwaway (branch prototype/simulator). Usage, from the repo root:

    python prototype/simulator/simulate.py day_3m_red [--seconds N] [--workers 6]

Writes prototype/simulator/out/<scene>/recording.tfrm, answer_key.json and
preview images. Shares no code with the app (FORMAT.md is the contract).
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

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import post  # noqa: E402
from render import Renderer, compose, copy_layers, knife_boxes, person_boxes  # noqa: E402
from scene import FLIGHT_SECONDS, presets, session, thrower_x, knife_axes  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))


def rotate(v, axis, angle):
    """Rodrigues: v turned about a unit axis."""
    c, s = math.cos(angle), math.sin(angle)
    return v * c + np.cross(axis, v) * s + axis * np.dot(axis, v) * (1 - c)


class Timeline:
    def __init__(self, scene):
        self.scene = scene
        self.throws, self.visits, self.duration = session(scene)
        self.frames_total = int(self.duration * scene.fps)
        rng = np.random.default_rng(scene.seed + 5)
        self.lie_angle = [float(rng.uniform(0, 2 * math.pi)) for _ in self.throws]
        self.shirts = [(0.08, 0.12, 0.25), (0.25, 0.07, 0.06)]
        # When each stuck knife is pulled out, and when a bounced knife is picked up.
        self.removed_at = {}
        for v in self.visits:
            stuck = [i for i, th in enumerate(self.throws) if th.board == v.board and th.round == v.round and th.kind == "stuck"]
            for i, at in zip(stuck, v.removals):
                self.removed_at[i] = at
            for i, th in enumerate(self.throws):
                if th.board == v.board and th.round == v.round and th.kind == "bounceOut":
                    self.removed_at[i] = v.arrive

    def entry(self, th):
        board = self.scene.boards[th.board]
        n, right, up = board.frame()
        return np.array(board.centre) + right * th.s + up * th.t

    def stuck_pose(self, th, wobble=0.0):
        board = self.scene.boards[th.board]
        a, b, c = knife_axes(board, th.pitch, th.yaw)
        if wobble:
            a, b = rotate(a, c, wobble), rotate(b, c, wobble)
        return knife_boxes(self.entry(th), a, b, c, th.knife)

    def bounce_point(self, th, dt):
        board = self.scene.boards[th.board]
        n, _, _ = board.frame()
        p = self.entry(th) + n * 0.8 * dt + np.array([0, -4.9 * dt * dt, 0])
        return p

    def lying_pose(self, i, th):
        dt = th.settled - th.arrive
        p = self.bounce_point(th, dt)
        p[1] = 0.006
        psi = self.lie_angle[i]
        a = np.array([math.cos(psi), 0.0, math.sin(psi)])
        c = np.array([0.0, 1.0, 0.0])
        b = np.cross(c, a)
        return knife_boxes(p, a, b, c, th.knife, extra_depth=th.knife.depth)

    def state(self, t):
        """(static key, static boxes, dynamic boxes) at time t."""
        static_keys, static, dynamic = [], [], []
        for i, th in enumerate(self.throws):
            gone = self.removed_at.get(i, math.inf)
            if t >= gone or t < th.release:
                continue
            board = self.scene.boards[th.board]
            a, b, c = knife_axes(board, th.pitch, th.yaw)
            if t < th.arrive:  # in flight, spinning
                tau = (t - th.release) / FLIGHT_SECONDS
                start = np.array([thrower_x(th.board), 1.75, 0.6])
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
        for v in self.visits:
            if v.start <= t < v.end:
                board = self.scene.boards[v.board]
                x0, z0 = thrower_x(v.board), 0.5
                x1, z1 = board.centre[0], board.centre[2] - 0.45
                if t < v.arrive:
                    f = (t - v.start) / (v.arrive - v.start)
                elif t < v.leave:
                    f = 1.0
                else:
                    f = 1.0 - (t - v.leave) / (v.end - v.leave)
                dynamic += person_boxes(x0 + (x1 - x0) * f, z0 + (z1 - z0) * f, self.shirts[v.board % 2])
        return tuple(static_keys), static, dynamic


def flick(scene, t):
    L = scene.light
    return 1.0 + L.flicker * math.sin(2 * math.pi * L.flicker_hz * t) if L.lamp > 0 else 1.0


def render_linear(renderer, timeline, cache, t):
    scene = timeline.scene
    key, static, _ = timeline.state(t)
    if cache.get("key") != key:
        cache["key"], cache["layers"] = key, renderer.render_static(static)
    base = cache["layers"]
    subs = [t]
    if scene.light.exposure_seconds >= 1 / 100:  # motion blur over the exposure
        e = scene.light.exposure_seconds
        subs = [t - e / 3, t, t + e / 3]
    out = None
    for ts in subs:
        _, _, dynamic = timeline.state(ts)
        if dynamic:
            lay = copy_layers(base)
            renderer.apply_box_shadows(lay, dynamic, base)
            renderer.draw_boxes(lay, dynamic)
            img = compose(lay, flick(scene, ts))
        else:
            img = compose(base, flick(scene, ts))
        out = img if out is None else out + img
    return out / len(subs)


def worker(args):
    name, i0, i1, tmp, scale, gain, seconds = args
    scene = presets()[name]
    if seconds:
        scene.rounds = max(1, scene.rounds)
    renderer = Renderer(scene)
    timeline = Timeline(scene)
    cache = {}
    for i in range(i0, i1):
        t = i / scene.fps
        lin = render_linear(renderer, timeline, cache, t)
        rng = np.random.default_rng(scene.seed * 100003 + i)
        with open(os.path.join(tmp, f"{i:06d}.jpg"), "wb") as f:
            f.write(post.finish(lin, scale, gain, rng, scene.jpeg_quality))
    return i1 - i0


def hull_area(pts):
    """Area of the convex hull of 2D points (monotone chain)."""
    pts = sorted(map(tuple, pts))
    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    lower, upper = [], []
    for p in pts:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    for p in reversed(pts):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    h = lower[:-1] + upper[:-1]
    return 0.5 * abs(sum(h[i][0] * h[i - 1][1] - h[i - 1][0] * h[i][1] for i in range(len(h))))


def footprint_px(cam, boxes):
    """Roughly how many image pixels a stuck knife covers (blade + handle hulls)."""
    return sum(hull_area(cam.project(np.array(bx.corners()))) for bx in boxes)


def answer_key(scene, renderer, timeline, frames, scale, gain):
    cam = renderer.cam
    boards = []
    for board in scene.boards:
        n, right, up = board.frame()
        c = np.array(board.centre)
        edges = {}
        for score, r in zip([5, 4, 3, 2, 1], board.ring_radii):
            pts = [c + right * r * math.cos(a) + up * r * math.sin(a) for a in np.linspace(0, 2 * math.pi, 32, endpoint=False)]
            edges[str(score)] = [[round(float(x), 2), round(float(y), 2)] for x, y in cam.project(pts)]
        ring1 = np.array(edges["1"])
        to_cam = cam.pos - c
        off = math.degrees(math.acos(abs(np.dot(to_cam, n)) / np.linalg.norm(to_cam)))
        boards.append({
            "id": board.id, "player": board.player, "scheme": board.scheme, "style": board.style, "shape": board.shape,
            "ringRadiiMetres": [round(r, 4) for r in board.ring_radii],
            "world": {"centre": list(board.centre), "normal": n.round(5).tolist(), "right": right.round(5).tolist(), "up": up.round(5).tolist()},
            "image": {"centre": [round(float(v), 2) for v in cam.project(c)[0]], "ringEdges": edges,
                      "widthPx": round(float(ring1[:, 0].max() - ring1[:, 0].min()), 1), "offStraightDegrees": round(off, 1)},
        })
    events = []
    for th in timeline.throws:
        board_id = scene.boards[th.board].id
        if th.calibration:
            removed = timeline.removed_at.get(timeline.throws.index(th))
            events.append({"board": board_id, "kind": "calibrationKnife", "round": 0,
                           "time": round(th.arrive, 3), "removed": round(removed, 3) if removed else None,
                           "knife": {"slim": th.slim, "footprintPx": round(footprint_px(cam, timeline.stuck_pose(th)))}})
            continue
        if th.kind == "stuck":
            events.append({"board": board_id, "kind": "stuck", "round": th.round, "throw": th.index,
                           "time": round(th.arrive, 3), "settled": round(th.settled, 3), "score": th.score,
                           "entryImage": [round(float(v), 2) for v in cam.project(timeline.entry(th))[0]],
                           "entryRingRadius": round(th.ring_radius, 4), "lineTouch": th.line_touch,
                           "knife": {"slim": th.slim, "straight": th.straight,
                                     "pitchDegrees": round(math.degrees(th.pitch), 1), "yawDegrees": round(math.degrees(th.yaw), 1),
                                     "footprintPx": round(footprint_px(cam, timeline.stuck_pose(th)))}})
        else:
            events.append({"board": board_id, "kind": "bounceOut", "round": th.round, "throw": th.index,
                           "time": round(th.arrive, 3), "settled": round(th.settled, 3), "score": 0})
    for v in timeline.visits:
        events.append({"board": scene.boards[v.board].id, "kind": "visit", "round": v.round,
                       "time": round(v.start, 3), "settled": round(v.end, 3), "knivesRemoved": len(v.removals),
                       "calibration": v.round == 0})
    events.sort(key=lambda e: e["time"])
    L = scene.light
    return {
        "format": "thrower-sim-answer-key", "version": 0,
        "scene": scene.name, "description": scene.description, "seed": scene.seed,
        "recording": {"file": "recording.tfrm", "width": scene.width, "height": scene.height, "fps": scene.fps, "frames": frames},
        "camera": {"position": list(scene.camera_position), "lookAt": cam.look.tolist(), "horizontalFovDegrees": scene.horizontal_fov},
        "light": {"condition": L.condition, "sun": L.sun, "ambient": L.ambient, "lamp": L.lamp, "flicker": L.flicker,
                  "exposureSeconds": L.exposure_seconds, "exposureGain": round(gain, 2)},
        "boards": boards,
        "events": events,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("scene")
    ap.add_argument("--workers", type=int, default=max(1, (os.cpu_count() or 2) - 2))
    ap.add_argument("--seconds", type=float, default=0, help="render only the first N seconds (a quick look)")
    args = ap.parse_args()
    scene = presets()[args.scene]
    out = os.path.join(HERE, "out", scene.name)
    tmp = os.path.join(out, "frames")
    shutil.rmtree(out, ignore_errors=True)
    os.makedirs(tmp)
    t0 = time.time()
    renderer = Renderer(scene)
    timeline = Timeline(scene)
    frames = timeline.frames_total if not args.seconds else int(args.seconds * scene.fps)
    first = render_linear(renderer, timeline, {}, 0.5)
    scale, gain = post.exposure(first)
    print(f"{scene.name}: {frames} frames ({frames / scene.fps:.1f} s), exposure ×{scale:.2f}, gain {gain:.1f}; "
          f"{len(timeline.throws)} throws, {len(timeline.visits)} visits", flush=True)
    chunks = np.linspace(0, frames, args.workers * 3 + 1).astype(int)
    jobs = [(scene.name, int(a), int(b), tmp, scale, gain, args.seconds) for a, b in zip(chunks[:-1], chunks[1:]) if b > a]
    done = 0
    with mp.Pool(args.workers) as pool:
        for n in pool.imap_unordered(worker, jobs):
            done += n
            print(f"  {done}/{frames} frames, {time.time() - t0:.0f} s", flush=True)
    files = [os.path.join(tmp, f"{i:06d}.jpg") for i in range(frames)]
    post.pack(os.path.join(out, "recording.tfrm"), scene.width, scene.height, scene.fps, files)
    key = answer_key(scene, renderer, timeline, frames, scale, gain)
    with open(os.path.join(out, "answer_key.json"), "w", encoding="utf-8") as f:
        json.dump(key, f, indent=1)
    # Previews: an empty board, round 1's knives in, and a collection.
    r1 = [th for th in timeline.throws if th.round == 1]
    v1 = [v for v in timeline.visits if v.round == 1]
    picks = {"empty": 1.0, "knives": max(th.settled for th in r1) + 0.3, "collecting": min(v.arrive for v in v1) + 0.4}
    os.makedirs(os.path.join(out, "preview"), exist_ok=True)
    for label, t in picks.items():
        i = min(int(t * scene.fps), frames - 1)
        shutil.copy(files[i], os.path.join(out, "preview", f"{label}.jpg"))
    shutil.rmtree(tmp)
    size = os.path.getsize(os.path.join(out, "recording.tfrm")) / 1e6
    print(f"done in {time.time() - t0:.0f} s: {out} ({size:.0f} MB)")


if __name__ == "__main__":
    main()
