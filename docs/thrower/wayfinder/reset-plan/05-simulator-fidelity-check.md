---
title: How do we prove simulated footage behaves like real footage?
type: wayfinder:grilling
status: closed
assignee: Nigel + claude (this session)
blocked-by: [02-simulator-renderer.md, 03-vision-gap-inventory.md]
map: map.md
---

# How do we prove simulated footage behaves like real footage?

## Question

Settled: simulated versions of the real scenes we have (dusk Live test recordings in `assets/live/` and `docs/thrower/reference/live-camera/`; `test/fixtures/marks_boards/`) must give the same detection results as the real recordings before simulated results count. Decide: which measures are compared (board found, rings, light numbers, sticks seen, entry points, scores), the tolerance for each, how a mismatch is handled (tune the simulator vs distrust the scene), and when it is rechecked (each time Mark's footage kit arrives). Start with gap 1 from the inventory (angled knives: 6 of 8 start no episode), where render and detector can't yet be told apart, and re-render that scene with an answer key that doesn't use the app's ring finder. Note (renderer research): the 2-of-8 result is already traced to the detector (320 px motion threshold), so the open fidelity question for gap 1 is whether the render's knife motion matches real throws.

## Questions asked (round 1)

All five answered yes by Nigel, 2026-12-06 (after the simulator prototype):

- **Q1 Twins:** simulated copies of (a) the dusk Live test boards with Nigel's throws, (b) Mark's boards for Find target / Tap the board; the Quick draw clip later. Recommended: yes.
- **Q2 Compare working numbers:** motion peak per throw, new-shape px, light readings, ring ellipses; each within ±25% of real, and the same outcome on at least 90% of throws. Recommended: yes.
- **Q3 Mismatch:** always tune the simulator, never the detector; a scene type that can't be matched is marked not trusted, and its bar rests on real footage. Recommended: yes.
- **Q4 Independence:** twin geometry from hand measurements only, never the app's ring finder. Recommended: yes.
- **Q5 Recheck:** the twin comparison is an automated test that runs whenever the simulator changes; new twins come from Mark's footage kit. Recommended: yes.

## Prototype findings to check against real footage (2026-12-06)

The simulator prototype (branch `prototype/simulator` (pushed; worktree `C:\dev\flutter_projs\thrower_app-simulator-prototype`), report published privately at https://claude.ai/artifact/5S1rDnSvG788fu2ZTjn7RW) ran six scenes through the app. These results can't be trusted until this ticket's twins exist; they're the first things a twin should settle:

- **Ring finder size in strong sun:** from a tap on the bull, ring 1 came out ~1.5× too big on 3 of 4 boards at 3 m in sun (the bark edge taken for the 0.8 edge), and on Mark's stencilled boards in overcast light; right at 4 m in sun, at dusk and at night. Simulator bark or app? Leans simulator: on the real photo of Mark's boards (daylight, `test/fixtures/marks_boards/`) the same tap finder gets every painted edge within 10% of the hand-measured one (`test/vision/marks_boards_test.dart`), so a twin of that photo should settle it cheaply.
- **Light check "Rings hard to see" in bright sun** on red-to-the-edge boards while detection was perfect: a false alarm, or the simulator's contrast?
- **Overcast, Mark's boards, 4 m:** 4 of 10 knives seen (the same distance in sun lost none).
- **Leaning real (agree with real footage):** scores mostly one ring high even with the rings right (the real dusk misses are all high); long dusk shadows make it worse; the light check says Flickering at night.

The prototype was built before Q1–Q5 were answered, working to their recommendations; Nigel then accepted all five unchanged.

## Resolution (2026-12-06)

Simulated results count only for scene types whose **twins** match real footage. Nigel answered yes to all five:

1. **Twins, in this order:**
   - the real photo of Mark's boards (a still; tests the tap ring finder and should settle the bark-edge question first);
   - the dusk Live test boards with Nigel's throws (detection and scoring);
   - the Quick draw clip, later.
2. **What's compared:**
   - the detector's working numbers: the motion a throw causes, the stuck knife's size in pixels, the light readings, each within ±25% of the real footage;
   - ring outlines within 10%;
   - the same outcome (stuck, bounce-out, collection) on at least 90% of throws.
3. **A mismatch:** always tune the simulator, never the detector. A scene type that can't be matched is marked not trusted, and its part of the bar rests on real footage.
4. **Independence:** twin geometry comes from hand measurements only, never from the app's ring finder (the prototype's answer key already works this way).
5. **Rechecking:** the twin comparison is an automated test that runs whenever the simulator changes; twin clips stay short (the app takes 5–10 min per scene); new twins come from Mark's footage kit.

Feeds the simulation spec (twins and the comparison test are part of it) and Mark's footage kit (what footage new twins need).
