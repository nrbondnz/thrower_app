# Story Checkpoint: Learned Scoring on the Phone, With Line Calls Flagged

## Story Goal
Score each stuck knife with the learned scorer from the reset plan's ticket 15 ([[15-play-simulation-findings]], round 12), not `faceOnEntry`. Use 4K frames on the iPhone and on other phones that can provide them (backlog #26). When the cut lands within about 1.5 px of a ring line, ask for a check, **On the line: check it**, rather than guess (backlog #25). The flag applies in normal sessions only, not in Quick draw.

- Nigel, 2026-12-10: "add backlog #25 and #26 to the Mac build".
- On simulated held-out throws, the 4K model (`models/r12c`) scores 97.6% right with no flag. With a flag within ~1.5 px, it flags about 1 throw in 10 and scores 100% of the rest right (0 wrong of 984).

## Complexity Score
7 (Large): it crosses camera → vision → scoring → UI (4), adds a native ML runtime (1), touches platform config (1), and has more than 3 acceptance criteria (1). Full Story Agent protocol.

## Status
**PLANNED, waiting for Nigel's approval.** No code yet. Approving it lifts the reset plan's freeze ([[map]]) for this story.

## Acceptance Criteria
1. On the phone, the learned scorer gives the same cut as the Python prototype on the same before/after pair (within 0.5 px), in under about 1 s a throw.
2. On an iPhone, and on any phone that can provide them, the scorer sees 4K frames of the board. Other phones use 1080p, and Setup tells the user that without high resolution they risk lower-quality results.
3. The perspective rings and reach (0.012 board radii) score a cut exactly as `ringmap.py` does, using the locked target.
4. In Play, two-target Play and Ranked, a cut within the flag distance of a ring line shows **On the line: check it**. The thrower confirms the score in the score correction popup. Quick draw is never flagged.
5. Simulation mode's Play scenes score at least as well as today, and the flag shows on the near-line throws.
6. Existing detection (stuck, bounce-out, collection) is unchanged, and all tests pass.

---

## Task 1: Run the scorer on the phone (the gate)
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
  - Fall back to 1080p, with the scorer's 1080p model (`models/r11b_f`), on phones that can't do it.
- **Verify:** on the iPhone, a debug line shows "Scoring at 3840 × 2160", and throws are still detected at the same speed.

## Task 3: Perspective rings in Dart
- **Work:**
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
  - Update the Instructions, including the camera position, depending on the camera-angle test below.
  - Docs Agent and Traceability Agent; device checks LS0–LSn; Mac build 18.
- **Verify:** Nigel's device checks on the iPhone.

---

## Questions for Nigel (before Task 1)
1. **Lift the freeze** for this story?
2. **Android:** TensorFlow Lite runs on both platforms. Should Android get the learned scorer at 1080p with the warning, or keep `faceOnEntry` for now?
3. **Ranked:** can a flagged throw be posted once it has been confirmed? Or does Ranked need a second person to confirm it?
4. **The flag distance:** ~1.5 px (about 1 throw in 10 flagged, the rest 100% right on simulated throws) or ~1 px (about 1 in 15, 99.9%)?

## Camera-Angle Test (2026-12-10, before this plan)
- The Instructions say to put the phone about **2 m away and about 45° to the side**. The scorer was trained and tested only from 3–4 m and within 25°, so the recommended setup is outside anything it has seen.
- Within 0–25°, angle makes no difference (r12c: 97.4–97.9% at every angle).
- Batch 3's throws are being rendered at 2 m/45°, 3.5 m/45° and 3.5 m/35° to measure the effect. Results to follow in [[15-play-simulation-findings]]. They decide whether the advice changes or the scorer trains on wider angles before Task 1.

---

## Plan Changes Log
- **2026-12-10:** plan written.
