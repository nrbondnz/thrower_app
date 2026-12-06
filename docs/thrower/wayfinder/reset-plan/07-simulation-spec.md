---
title: Simulation spec: scenes, outputs and what each unblocks
type: wayfinder:grilling
status: closed
assignee: Nigel + claude (this session)
blocked-by: [02-simulator-renderer.md, 03-vision-gap-inventory.md, 04-trustworthy-scoring-bar.md, 05-simulator-fidelity-check.md]
map: map.md
---

# Simulation spec: scenes, outputs and what each unblocks

## Question

Specify the simulated footage system to build first after this map, **independent of the app** (map Notes: it never references `lib/`; the app marries to it): the shared file format it writes (recording and answer key), specified on its own and not borrowed from the app's classes; how today's renderer is untangled from the app (or replaced); the tool (from the renderer research), the scene library (which scenes, which variables, the supported boards from the trust bar, how random games from a seed work, folding in Virtual thrower Tasks 2-4), the outputs (recording, answer key, preview), where renders live (gitignored) and how tests use them, and for each output which blocked item it unblocks (light check Task 2, entry point Task 2, angled sticks, stencilled Find target, board outlines). Sized into stories in the story list ticket.

## Context: the simulator prototype (2026-12-06)

Built while Nigel was away, at his request ("carry on with the prototype of the simulator"): branch `prototype/simulator` (pushed; worktree `C:\dev\flutter_projs\thrower_app-simulator-prototype`), report published privately at https://claude.ai/artifact/5S1rDnSvG788fu2ZTjn7RW. A primary source for this spec, not a decision:

- **Worked:** a Python simulator sharing no code with the app; a declared scene and seeded session; a numpy renderer writing linear light; a renderer-blind post step (exposure, grain, JPEG) and `.tfrm` packer; an answer key from declared geometry (scores by the higher-ring rule on the cut); the contract written down on its own (`prototype/simulator/FORMAT.md`); the app's side as a harness that plays recordings through two-target Play's own path; a per-throw report against the bar.
- **Cost:** ~5–6 min to render a 40–60 s scene on 6 cores; 5–10 min for the app's side (pure-Dart JPEG decode at 1080p); the bar's 500 throws ≈ an overnight run.
- **Limits:** box knives and people, hard shadows, plain steel highlight; not checked against real footage.

## Must cover: slim knives that go in straight (Nigel, 2026-12-06)

Real knives can be quite slim and go straight into the board, so from the camera at the throwing line a stuck knife shows little more than its end: a small footprint. The spec's scenes must include them (slim one-piece knives, in within a few degrees of square, at 3 m and 4 m, in sun, overcast and dusk light), and the answer key must record each knife's on-screen footprint so results can be read by footprint. The prototype's first scenes only had wider knives tilted 8–42°; `day_3m_slim_straight`, `day_4m_slim_straight`, `overcast_4m_marks_slim` and `dusk_3m_black_slim` were added to test this (the last two match the earlier overcast and dusk scenes, only the knives changed).

## Resolution (2026-12-06)

Nigel answered yes to all nine questions (round 1, plus one raised by his question "can it tell the difference between shadow and knife?"). The simulator to build first:

1. **Where it lives:** a top-level `simulator/` folder in this repo, in Python, with its own README and contract; it never imports anything from `lib/`. The app's side (plays recordings through Play's own path) lives in `test/sim/`. The contract is the only thing the two share.
2. **Renderer:** start from the prototype's numpy renderer, behind its renderer-blind output (linear light before exposure, grain and JPEG). Switch to Blender (the renderer research's choice) only when a twin shows something numpy can't match (most likely steel highlights or soft shadows); the switch replaces the renderer alone.
3. **Today's Dart renderer retired:** no new work on `lib/vision/synthetic_scene.dart`, `lib/vision/photo_board_texture.dart` or the render tools (`tool/reference_board.dart`, `render_camera_views.dart`, `render_game.dart`, `render_throw_sequences.dart`, `throw_scenes.dart`); delete them once the new simulator covers their scenes. Committed fixture images and their tests stay. The virtual game's answer key (it used the app's ring finder) is replaced by a new-simulator scene. Virtual thrower Tasks 2–4 fold in here.
4. **Contract:** the prototype's `FORMAT.md` becomes version 1, as `simulator/FORMAT.md`: the `.tfrm` recording (written from its spec, not the app's classes), the answer key (boards, ring edges in the image, events with score, entry, line touch and knife footprint) and previews. A format change bumps the version; the app's side checks it before reading.
5. **Scene library:** seeded scenes built from these variables: distance (3 m, 4 m); each board up to 25° off straight; the supported boards (red on wood, black on wood, Mark's stencilled, round or square); light (sun, overcast, dusk, night with a lamp or flicker); knives (wider and tilted, slim and straight in); bounce-outs, line touches, collections and walk-ups. Two named sets: a **quick set** (about 4 short scenes, for everyday work) and a **bar set** (about 30 scenes, 500+ throws, covering every combination the bar promises).
6. **Renders and runs:** renders in a gitignored `simulator/out/`, one command per set; the app's side skips when renders are missing. The bar set runs overnight on this PC (5–8 hours), not in CI. A faster app-side decode is its own story, only if the wait gets in the way.
7. **Two ring modes and twins:** the app's side measures each scene twice, from a tap on the bull and from the true rings, to separate ring-finder errors from detection ones. The twin comparison (fidelity check) is part of the simulator, starting with Mark's boards photo.
8. **What it unblocks:** light check Task 2 (night levels) by the night, flicker and dusk scenes; entry point Task 2 (closer footage) by tilted and slim knives with shadows; angled sticks (gap 1) by boards up to 25° off straight; Find target on stencilled boards by Mark's boards scenes; board outlines by square boards. Each is measured against its bar on those scenes; real footage confirms.
9. **Calibration knife:** a new ticket, "Does a calibration knife help tell knife from shadow?", prototypes it in the simulator. The scene library includes the new setup (a calibration knife pushed into the bull, captured, then removed, at the start and whenever the light changes).

Must also cover: slim knives that go in straight (section above). Sized into stories in the story list ticket.
