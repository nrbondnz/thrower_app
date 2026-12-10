# Story Checkpoint: Learned Scoring on the Phone, With Line Calls Flagged

## Story Goal
Score each stuck knife with the learned scorer from the reset plan's ticket 15 ([[15-play-simulation-findings]], round 12), not `faceOnEntry`. Use 4K frames on the iPhone and on other phones that can provide them (backlog #26). When the cut lands within about 1.5 px of a ring line, ask for a check, **On the line: check it**, rather than guess (backlog #25). The flag applies in normal sessions only, not in Quick draw.

- Nigel, 2026-12-10: "add backlog #25 and #26 to the Mac build".
- On simulated held-out throws, the 4K model (`models/r12c`) scores 97.6% right with no flag. With a flag within ~1.5 px, it flags about 1 throw in 10 and scores 100% of the rest right (0 wrong of 984).

## Complexity Score
7 (Large): it crosses camera → vision → scoring → UI (4), adds a native ML runtime (1), touches platform config (1), and has more than 3 acceptance criteria (1). Full Story Agent protocol.

## Status
**IN PROGRESS: Tasks 1 and 3 of 6 built** (Task 1 waiting for LS1; Task 2 waits for the iPhone too, so Task 3, pure Dart, went first). Approved by Nigel 2026-12-10, which lifts the reset plan's freeze ([[map]]) for this story.

## Acceptance Criteria
1. On the phone, the learned scorer gives the same cut as the Python prototype on the same before/after pair (within 0.5 px), in under about 1 s a throw.
2. On an iPhone, and on any phone that can provide them, the scorer sees 4K frames of the board. Other phones use 1080p, and Setup tells the user that without high resolution they risk lower-quality results.
3. The perspective rings and reach (0.012 board radii) score a cut exactly as `ringmap.py` does, using the locked target.
4. In Play, two-target Play and Ranked, a cut within the flag distance of a ring line shows **On the line: check it**. The thrower confirms the score in the score correction popup. Quick draw is never flagged.
5. Simulation mode's Play scenes score at least as well as today, and the flag shows on the near-line throws.
6. Existing detection (stuck, bounce-out, collection) is unchanged, and all tests pass.

---

## Task 1: Run the scorer on the phone (the gate)
- **Status:** BUILT 2026-12-11, waiting for the device check (LS1, Mac build 18).
- **What changed:**
  - On the prototype branch: `export_tflite.py` and `check_tflite.py`. TensorFlow Lite with half-size weights matches PyTorch's cut within 0.007 px (r12c and r11b_f, 60 throws each).
  - `make_app_check.py` writes the app's models and check throws.
  - In the app:
    - `lib/vision/learned_scorer.dart`: `LearnedScorer` and the `CutNetworks` interface; the Python steps in Dart.
    - `lib/vision/tflite_cut_networks.dart`: GPU (Metal or GPU delegate V2), or the CPU with 4 threads.
    - `lib/vision/learned_scorer_check.dart`.
    - `lib/ui/learned_scorer_check_screen.dart`, and the Setup tile `setupLearnedCheck` (test tools and `learnedCheckProvider`).
    - `tflite_flutter` 0.12.1, and `assets/learned/` (beta flavor, ~23 MB).
- **Test Report (2026-12-11):**
  - 36 new tests (`test/vision/learned_scorer_test.dart`, `learned_scorer_check_test.dart`, `test/ui/setup_learned_check_test.dart`): symmetries against numpy's, pooling, channels, Python's rounding, and the fixture's inputs and cut with the recorded network outputs.
  - Full suite: 1395 passed, 22 skipped, 0 failed.
  - Found: the app's JPEG decoder comes out about 0.4 of a level darker than PIL, so the check throws are lossless PNGs.
- **Safety Report (2026-12-11):** OK to commit.
  - No permissions, no network, and nothing leaves the phone. Store builds get no assets and no tile.
  - Flagged for the Mac: `pod install` and Strip Style = Non-Global Symbols.
  - Flagged for Android: R8 on the first release build (not checked: no Android SDK on the PC), and optionally `libOpenCL.so` for the GPU on Android 12 and later.
  - The store builds carry the runtime (+4–8 MB).
  - `package-lock.json` was left out of the commit (an unrelated npm change).
- **Verify:** device check LS1 in [[Mac Handoff]] → Build 18.
- **Setup:** `models/r12c` on the `prototype/scoring-check` branch.
- **Work:**
  - Convert networks A and B to an on-device format. The recommendation is TensorFlow Lite (`tflite_flutter`): one model file for iPhone and Android, with GPU/Core ML delegates.
  - Add `LearnedScorer` in `lib/vision/`, taking crop → cut ends. It does the same pooling, windowing and 8-way symmetry averaging as `predict()`.
  - Add a test-tools screen that scores a few bundled before/after pairs and shows the time and the cut.
  - The native plugin needs the "Be Careful" Review Agent first (app size: about 15 MB of model).
- **Verify:** Nigel runs the test-tools screen on the iPhone. The cuts match the Python numbers and the time is shown.
- **If it's too slow:** drop the symmetry averaging from 8 to 2 (measured on validation first), or run B only at A's answer. **This task decides whether the rest goes ahead as planned.**

## Task 2: 4K frames for the scorer (#26)
- **Work:**
  - Motion detection keeps today's small frames.
  - When a knife settles, take one high-resolution frame of the board for the scorer, from a 4K stream or a still. Which one depends on what the iPhone allows while streaming; check this on the device first.
  - Keep a 4K "before" frame per round.
  - Scale the board crop so the board's outer radius is the training size (195 px at 4K, from the locked target), as the prototype's `FIT_RADIUS` does, and scale the cut back. A phone 2 m away sees the board much larger than training did (camera-angle test).
  - Fall back to 1080p, with the scorer's 1080p model (`models/r11b_f`), on phones that can't do it.
- **Verify:** on the iPhone, a debug line shows "Scoring at 3840 × 2160", and throws are still detected at the same speed.

## Task 3: Perspective rings in Dart
- **Status:** BUILT 2026-12-11, ahead of Task 2 (which needs the iPhone first: 4K while streaming). Device check LS3 ([[Mac Handoff]] → Build 18).
- **What changed:**
  - `lib/vision/perspective_rings.dart`: `PerspectiveRings` (`radius`, `toTarget`, `scoreCut` with reach, `nearestLine` → `NearestLine` with `margin` and `scores`, `ringOutline`), and `PerspectiveRings.fromCalibration` (the locked target's outer ring, the bull ring's centre, the image centre, 70° across the long side).
  - The board's plane in closed form (the cone's eigenvectors), not `ringmap.py`'s Nelder–Mead search: the same normals to 1e-15. See [[Design Decisions]] → Perspective Rings for the Learned Scorer.
  - `lib/ui/play_screen.dart`: test builds draw the perspective rings in magenta over the locked green rings (`PlayOverlayPainter.perspective`).
  - On `prototype/scoring-check`: `make_ringmap_fixture.py` writes `test/fixtures/learned/ringmap_expected.json`.
- **Test Report (2026-12-11):**
  - `test/vision/perspective_rings_test.dart`, 78 tests: 16 photo-real scenes (1080p, 4K, held out, 2 m / 45°, 3.5 m / 45°), 150 cuts. Radii within 1e-6 board radii of `ringmap.py`; `score_cut` (reach 0 and 0.012) and `nearest_line` exact; face-on geometry, reach, outlines, and from a locked target.
  - `test/ui/play_screen_test.dart`: the overlay paints with and without the perspective rings.
  - Full suite: 1475 passed, 22 skipped, 0 failed.
- **Work (as planned):**
  - Port `ringmap.py` (`RingMap`, `score_cut` with reach, `nearest_line`) to `lib/scoring/`.
  - Build it from the locked target: the outer ellipse, the bull, and the camera's field of view.
  - Tests compare against the Python results on fixture keys.
- **Verify:** the tests pass, and a debug overlay draws the perspective rings over the board on the phone.
- **Risk:** in the simulations the rings come from the answer key; on the phone they come from calibration. Calibration error is a new source of misses. Measure it in Simulation mode.

## Task 4: Score with the learned scorer
- **Work:** `ThrowWatcher` scores a stuck knife from the learned cut and the perspective rings in place of `faceOnEntry`. Keep the old path behind a test-tools switch for comparison.
- **Verify:** Simulation mode's Play scenes, with the answer key on screen, score at least as well as today.

## Task 5: Flag line calls (#25)
- **Work:**
  - When the cut's distance from its deciding line is under the flag distance, the score slot shows **On the line: check it**, with the scorer's best guess.
  - Tapping it opens the score correction popup (#14).
  - Applies in Play, two-target Play and Ranked, not in Quick draw.
  - The flag distance is ~1.5 px at 4K, and the same in board radii at 1080p, to be confirmed.
- **Verify:** in Simulation mode, a near-line throw shows the flag, and confirming it records the score.

## Task 6: The low-resolution warning, docs, device checks, Mac build
- **Work:**
  - Setup → Camera shows the warning on phones without 4K.
  - Update the Instructions (the camera position already changed 2026-12-11, after the camera-angle test below).
  - Docs Agent and Traceability Agent; device checks LS0–LSn; Mac build 18.
- **Verify:** Nigel's device checks on the iPhone.

---

## Questions for Nigel

Answered 2026-12-10: the freeze is lifted; Android gets the learned scorer at 1080p with the warning; the flag distance is ~1.5 px. Question 3 (Ranked) is still open, and is needed by Task 5.

1. **Lift the freeze** for this story?
2. **Android:** TensorFlow Lite runs on both platforms. Should Android get the learned scorer at 1080p with the warning, or keep `faceOnEntry` for now?
3. **Ranked:** can a flagged throw be posted once it has been confirmed? Or does Ranked need a second person to confirm it?
4. **The flag distance:** ~1.5 px (about 1 throw in 10 flagged, the rest 100% right on simulated throws) or ~1 px (about 1 in 15, 99.9%)?

## Camera-Angle Test (2026-12-10, before this plan)
- The Instructions say to put the phone about **2 m away and about 45° to the side**. The scorer was trained and tested only from 3–4 m and within 25°, so the recommended setup is outside anything it has seen.
- Within 0–25°, angle makes no difference (r12c: 97.4–97.9% at every angle).
- **Results (2026-12-11, r12c, batch 3's throws at 4K; [[15-play-simulation-findings]]):**
  - 3–4 m, 0–25°: 97.4%.
  - 2 m, 45°: 68.7%; 89.0% with the board scaled to training's size.
  - 3.5 m, 45°: 90.1%.
  - 3.5 m, 35°: 91.2%.
  - The ~1.5 px flag doesn't rescue the wide views (the rest only 93% right).
- **Decision (Nigel, 2026-12-11):** the advice changes to what the scorer is trained on: "always be at the same distance as the thrower, by their side". The Instructions now say beside the thrower, level with the throwing line, 1–1.5 m to the side away from the throwing arm, out of reach of a backswing, never in front of the line (paper target: about 1 m, within ~25°). Round 13's wide-angle training was stopped before its first batch finished. Task 2 still scales the board crop from the locked target's radius, for throwing distances outside 3–4 m.
- Task 1's device check (LS1) is unaffected: it tests whether the networks run on the phone, and the model files can be swapped later.

---

## Plan Changes Log
- **2026-12-10:** plan written.
- **2026-12-10:** approved (Nigel: "yes lift freeze, android 1080p with warning, 1.5 px").
- **2026-12-11:** Task 3 built before Task 2 (Task 2 needs the iPhone first). `PerspectiveRings` lives in `lib/vision/` (it works in pixels; `lib/scoring/` never sees pixels), and finds the plane in closed form.
- **2026-12-11:** camera-angle test done. Task 2 adds scaling the board crop to the training size, from the locked target's radius. Nigel: the phone goes beside the thrower, as trained, so no wide-angle training; the Instructions changed the same day.
