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

## Assumptions (not settled with Nigel)

The fidelity-check questions (twins of real scenes, what to compare, tolerances) were asked but
not answered before this was built. This prototype does **not** check itself against real
footage yet; its scenes are plausible, not proven. Everything else follows the settled decisions:
independence, the supported setup, the scoring bar.
