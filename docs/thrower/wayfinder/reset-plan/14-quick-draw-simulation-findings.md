---
title: What do the simulated Quick draw scenes say about the vision gaps?
type: wayfinder:grilling
status: open
assignee:
blocked-by: [03-vision-gap-inventory.md, 05-simulator-fidelity-check.md]
map: map.md
---

# What do the simulated Quick draw scenes say about the vision gaps?

## Question

The simulation-mode story ([[story-checkpoint-simulation-mode]], 2026-12-07) gave the app 12 simulated Quick draw scenes with answer keys. Clear winner, Same frame and Bounce-out each come in 4 suns, on two stencilled boards at 3.5 m, 540×960 at 30 fps. Playing them through the app's own Quick draw pipeline gave these findings. Nigel (2026-12-07): raise them here rather than fix them in that story.

For each finding: which gap in the inventory does it join, or is it a new gap? And where does it come in the vision work's order?

## Findings (2026-12-07)

1. **A wide knife stuck at a slant, missed in overcast light.** In Same frame / overcast, Player 2's 26 mm knife stuck in ring 2 is judged a bounce-out every run. The detector saw nothing new ("new shape 0 px"), so Player 1 wins outright instead of on score. Same with and without the calibration knife.
2. **Quick draw times the knife in flight, not in the board.** `QuickDrawThrow.impact` is the frame with the largest moving shape. That is often 2–4 frames (67–133 ms at 30 fps) before the answer key's first frame with the knife in the board. Winners still came out right because both throwers were early by similar amounts. But a same-frame race can split, and times after go read short.
3. **Scores often a ring out.** Examples: 4 against the key's 3, 5 against 4, 2 against 3, and 3 against 5. The answer key's check (`matchesAnswerKey`) only looks at scores when they break a same-frame tie, so these don't show as ✗. The likely cause is where the blade's entry is found (`GeometricEntryEstimator`). Partly it may be the test's ring boundaries, which were derived from the outer ellipse because board finding was skipped.
4. **The scenes don't test the calibration knife yet.** Slim knives show 60–340 px when seen, well over today's ~39 px floor, so the 40% rule never decides anything. The misses without the calibration knife were frames never seen (0 px), not knives judged too small. To show its value, scenes need slimmer or fainter knives, or flatter light (ticket [[13-calibration-knife]]).
5. **The calibration knife sometimes never finished** in a slowed run. Cause found and fixed on the camera side: the hand's "knife in" started the moment the panel asked, before the watcher kept its empty-board picture. The simulated camera now keeps the empty boards looping for a 1.5 s walk-up before `knife_in` (and before `knife_out`). With every frame seen, clear-winner/midday and same-frame/overcast now finish calibration. Not a detector problem.
6. **Frames skipped in tests.** Fixed: the test plays the scene in the camera's every-frame mode (the scene's own clock, one frame at a time), so all frames are seen and three runs give identical results. Findings 1 to 4 were re-checked this way (2026-12-07) and all still hold: finding 1 (same-frame/overcast, P2's wide knife a bounce-out, with and without the calibration knife), finding 2 (impacts 2 to 4 frames early, and one bounce-out 8 frames late), finding 3 (scores a ring out in several scenes) and finding 4 (knives 74 to 335 px against a floor of 30 to 39 px).
7. **A tiny noise blob is taken for the calibration knife** (new). In same-frame/morning one board sees an 8-9 px blob before the knife is in, three sightings count it as "the knife", and "taken out" then never holds for two sightings in a row because the blob comes and goes. The calibration then never finishes. `ThrowWatcher._lookForKnife` accepts any blob up to the largest size, with no smallest. Fixed 2026-12-07 in the simulation-mode story: `measureCalibrationKnife` now needs a shape of at least 16 px (was 8). same-frame/morning then measures both knives (191 and 323 px) and matches its answer key. Noted on ticket [[13-calibration-knife]].

## Evidence

- Test: `test/game/simulated_quick_draw_test.dart` (each scene and sun, with and without the calibration knife).
- Logs: the scratchpad runs from 2026-12-07 (real time and 0.3× speed).
- Scenes: `assets/simulation/`, made by `prototype/simulator/quickdraw.py` (branch `prototype/simulator`, `546fffe`).
- Caveat: these scenes have no twin yet ([[05-simulator-fidelity-check]]), so they aren't trusted as real footage. The findings show where to look, not how often it happens on real boards.
