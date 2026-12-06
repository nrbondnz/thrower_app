---
title: Inventory the vision gaps and the scenes each needs
type: wayfinder:task
status: closed
assignee: claude (this session)
blocked-by: []
map: map.md
---

# Inventory the vision gaps and the scenes each needs

## Question

AFK. For each unsolved vision problem (stuck knives seen at an angle: 2 of 8 found in the Virtual thrower replay; Find target on stencilled boards; entry-point misses from shadows: 16 of 19 exact; light check's fail side; carry-overs in Known Issues such as side-mounted phones, non-red boards, ring 1's extrapolated outer edge), record: today's measured result and on what footage, the code involved, and the scene variables a simulated scene would need to vary (light, angle, distance, board type, knife type, number of knives). Also recover or rewrite the lost replay test (`test/game/virtual_game_replay_test.dart` is described in the Virtual thrower story but not in the working tree) so the 2-of-8 figure is reproducible. Output: a gap list that the trust bar, Mark's footage kit and the simulation spec all build on.

## Resolution

Done 2026-12-06 (AFK). Figures come from the code, the tests and the story files; the angled-knife figure was re-measured today.

### The lost replay test, rebuilt
- `test/game/virtual_game_replay_test.dart` (new): replays a rendered virtual game through `RecordedCamera` → `ThrowWatcher`, calibrated on frame 0, against the render's `truth.json`. Floors are today's results, so a regression fails and an improvement shows in the printed report; the pass mark comes from [What accuracy counts as trustworthy scoring on 31 January?](04-trustworthy-scoring-bar.md). It skips if the gitignored render is missing.
- **Reproduced:** `solo_3_rounds` (2 m, 45°, 640 × 360, 15 fps): **2 of 8** stuck knives seen, **1 of 8** scored exactly, the bounce-out and all 3 collections seen.

### Gap 1: stuck knives seen at an angle
- **Today:** 2 of 8 seen, 1 exact (simulated only; no real angled footage).
- **Finding:** 6 of the 8 knives start **no episode at all**: the watcher never leaves "watching". The two it saw peaked at a 0.41–0.55% picture change and left a 29–30 px new shape (stuck needs 12). One of those got "entry not found".
- **Can't yet tell** whether the render (640 × 360 at 15 fps, so the knife's flight lasts only a frame or two) or the detector (the motion trigger in `ThrowWatcher` / `throw_classifier.dart`, `GeometricEntryEstimator`) is at fault; [How do we prove simulated footage behaves like real footage?](05-simulator-fidelity-check.md) decides.
- **The answer key itself is suspect:** it was rendered with board measurements taken by the app's own ring finder, which breaks the simulator independence rule (map Notes).
- **Scene variables:** camera angle (0–60°) and side, distance from the board (1–4 m), resolution and frame rate (720p/1080p, 30/60 fps), knife size and colour, light.

### Gap 2: Find target on stencilled boards (Mark's)
- **Today:** Find target on the whole picture fails on Mark's boards; the test only asks that *if* it finds one, it's one of the boards. **Tap the board** works (tests: found on the bull, right size, painted edges within 10% on the middle board) but the right board in shade needs a tap on the bull, and the left board is cut off by the picture edge.
- **Footage:** one frame set from one Mark video (`test/fixtures/marks_boards/`).
- **Code:** `coarse_to_fine_locator.dart`, `tapped_target_locator.dart`.
- **Scene variables:** rings stencilled in arcs with gaps; ring colours (red 5, wood 4, black 3, wood 2, black 1); shade across a board; a board partly out of the picture; several boards in view; fence and background.

### Gap 3: entry point and shadows
- **Today:** 16 of 19 knives scored exactly face on, on the dusk Live test (boards ~245 px, rings ~18 px apart). All 3 misses (b1-t11, b2-t02, b2-t05) score too high: `faceOnEntry` takes the knife pixels nearest the bull, and shadow pixels count. Two colour-shadow fixes reached no better than 16 of 19.
- **Code:** `faceOnEntry` (`lib/vision/entry_point.dart`).
- **Scene variables:** light direction and shadow length, board size in the picture (closeness), knife colour against the board, light strength.

### Gap 4: light check's fail side
- **Today:** every piece of real footage (dusk Live test, Quick draw, Mark's boards) reads Good (`tool/light_report.dart`). Nothing that *should* fail has been measured, so `LightLevels` are set only from the pass side.
- **Code:** `LightMeter`, `LightGate`.
- **Scene variables:** light from daylight down to night; mains flicker from artificial light; a glare spot on the board; sensor grain; video compression; low contrast between rings.

### Gap 5: carry-overs (Known Issues, Design Decisions)
- Side-mounted phones on a real board: untested on real footage.
- A non-red board: untested.
- Ring 1's outer edge is extrapolated, not measured.
- Calibration indoors: washed-out colours.
- Compressed video: whole-picture brightness pulses.
- 60 fps is not guaranteed in dim light.

### Gap 6: other people's boards (new with the redrawn destination)
- Only two board designs have ever been seen: the IKTHOF reference (red rings on wood, the example photo) and Mark's stencils.
- **Scene variables:** ring colours and paint style, board size and shape (round or square), wear and knife scars, wood grain and bark edge.

### What this feeds
- **Trust bar:** each gap needs a pass mark and the scenes it is measured on.
- **Mark's footage kit:** real clips for gaps 1–4 to check the simulator against, not to build from.
- **Fidelity check:** gap 1 is the first test, because render and detector can't be told apart yet.
- **Simulation spec:** the scene variables above are the simulator's controls.
