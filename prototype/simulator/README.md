# PROTOTYPE: an independent simulator

> Throwaway prototype, branch `prototype/simulator` (2026-12-06), built while Nigel was away,
> for the reset plan (`docs/thrower/wayfinder/reset-plan/map.md` on `main`). Not for `main`:
> what it teaches goes into the simulation-spec ticket; the code stays here as a primary source.

## The question

Can a simulator that **shares no code with the app** (Nigel's rule: the app marries to the
simulator, never the other way round) render the **supported setup** (phone at the throwing line
between two throwers, both boards in view, 3–4 m, 1080p at 30 fps) with an **exact answer key**,
so that the app can be measured against the scoring bar without waiting for Mark's footage?

The results and findings are in `report.html` (open it in a browser); `FINDINGS.md` is the text.

## How it fits together

1. `scene.py`: declared scenes (boards, light, camera) and a seeded session: two throwers
   throwing at once, a knife every ~3 s each, bounce-outs, knives on ring lines, then both walk up
   and collect. Scores come from the declared ring sizes and the cut's width (higher-ring rule),
   never from the app.
2. `render.py`: a numpy ray caster. Procedural log rounds (end grain, cracks, old cuts, worn
   paint, solid or stencilled rings, bark), a fence and hedge, knives (blade and handle boxes:
   flight with spin, wobble, bounce-outs that fall), throwers walking up, sun / ambient / work lamp,
   shadows of knives and people on the boards. Output is linear light, so Blender can replace it.
3. `post.py`: renderer-blind: auto exposure, grain that grows in the dark, a little noise
   reduction, sRGB, JPEG 4:2:0, and the `.tfrm` packer written from `FORMAT.md`.
4. `simulate.py`: the driver; renders in parallel and writes `out/<scene>/recording.tfrm`,
   `answer_key.json` and preview frames.
5. The app's side: `test/prototype/sim_replay_test.dart` plays each recording through
   two-target Play's own path (a tap on each bull, `PlayBoardsWatcher`, each stuck knife scored
   as Play scores it) and writes what it saw to `out/<scene>/app_results.json`.
6. `report.py`: measures what the app saw against the answer key and the bar; writes `report.html`.

`FORMAT.md` is the only thing the two sides share.

Also: `quickdraw.py` and `quickdraw_report.py`, the Quick draw scenes for the app's Simulation
mode (below).

## Run it

From the worktree root (needs Python 3 with numpy and Pillow; Flutter for the app side):

```
python prototype/simulator/simulate.py day_3m_red          # ~6 min on 6 cores, ~350 MB
SIM_SCENE=day_3m_red flutter test test/prototype/sim_replay_test.dart   # ~10 min
python prototype/simulator/report.py
```

Scenes: `day_3m_red`, `day_3m_reference`, `day_4m_reference`, `overcast_4m_marks`, `dusk_3m_black`,
`night_lamp_3m_flicker`, and slim knives going in straight (the smallest footprint):
`day_3m_slim_straight`, `day_4m_slim_straight`, `overcast_4m_marks_slim`, `dusk_3m_black_slim`
(see `presets()` in `scene.py`). `out/` is gitignored.

`SIM_RINGS=key` gives the app the answer key's true rings instead of a tap on the bull
(`app_results_key_rings.json`), to separate a ring-finder error from a detection one.

## Quick draw scenes for Simulation mode (2026-12-07)

`quickdraw.py` renders the scenes the app bundles for Simulation mode (story
`story-checkpoint-simulation-mode`, Task 3, on `main`): Clear winner, Same frame and Bounce-out,
each at 4 sun positions (morning, midday, afternoon, overcast), on Mark's setup (his stencilled
boards 3.5 m from the line, the phone between the throwers, upright). Each scene and sun is in
parts the app plays on cue: `still`, `knife_in`, `knife_held`, `knife_out`, `throwing` (frame 0
is go), `end`, with a `scene.json` answer key, plus an `index.json`. The contract is `main`'s
`docs/thrower/stories/simulation-mode/Scene Format.md`; `FORMAT.md` → Quick draw scenes restates
it and says what is rendered and why (540 × 960, 30 fps, ~39 MB in all).

From the worktree root, with the main repo next to it (`../thrower_app`):

```
python prototype/simulator/quickdraw.py --out ../thrower_app/assets/simulation        # ~3 min on 6 cores
python prototype/simulator/quickdraw_report.py --assets ../thrower_app/assets/simulation
```

The second checks the answer keys against the frames (each knife reaches its board on the frame
the key says; the winner; the calibration knives; no jump where parts join) and writes
`out/quickdraw/report.html`: an animation of each scene and sun as the app plays it, contact
sheets of every part with the key's board ellipses drawn on, and close-ups of the knives'
arrival. It exits 1 if a check fails. Without `--out` / `--assets` both use
`out/quickdraw/assets`; `--only clear-winner/morning` renders one folder.

## Play round scenes for Simulation mode (2026-12-07)

`play.py` renders the Play scenes (story Task 7): `solo` (one board, one player), `turns` (one
board, two players taking turns: Player 1's three knives, collected, then Player 2's, as the
app's shared-target Play) and `two-boards` (two boards, two players at once), each at the 4 suns.
Parts: `still`, `knife_in`, `knife_held`, `knife_out`, `round_1` .. `round_3` (the round's knives
one at a time, then each thrower steps in, collects and steps out, ending on the empty board),
`end`; the app plays the rounds on the new `play` cue. `scene.json` gains `kind` and `rounds`;
`index.json` gains `kind` per scene. The contract is `main`'s Scene Format.md → Round scenes;
`FORMAT.md` → Play round scenes restates it. 15 fps (Play's watcher looks every 60 ms), one board
320 x 320 from beside the lane, two boards 540 x 540 (Quick draw's camera, the middle band),
JPEG q18: 40.8 MB for the 12 folders.

```
python prototype/simulator/play.py --out ../thrower_app/assets/simulation          # ~2 min on 6 cores
python prototype/simulator/play_report.py --assets ../thrower_app/assets/simulation
```

The report checks every part's size and rate, every seam (including each round to `still` and
`end` back to `still`), the calibration knives, each knife's arrival frame against `atMs` (a
stuck knife's change at its cut lasts; a bounce appears at once), stuck knives still in and
bounced ones gone when the collector steps in, each collection leaving the board empty from
`collectedAtMs`, the turn order, and writes `out/play/report.html`. Both writers keep the other's
entries in `index.json`; `quickdraw_report.py` now checks only `quickDraw` scenes.

## Assumptions (not settled with Nigel)

The fidelity-check questions (twins of real scenes, what to compare, tolerances) were asked but
not answered before this was built. This prototype does **not** check itself against real
footage yet; its scenes are plausible, not proven. Everything else follows the settled decisions:
independence, the supported setup, the scoring bar.
