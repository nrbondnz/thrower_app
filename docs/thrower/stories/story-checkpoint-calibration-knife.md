# Story Checkpoint: Calibration Knife

## Story Goal

Before throwing, the thrower pushes a knife into the bull of each board, steps back, then takes it out. The app measures how big a knife looks on that board in today's light, and from then on accepts stuck knives down to 40% of that size, instead of a fixed share of the board. Slim knives that go in straight, in flat light, are then found instead of being scored as bounce-outs.

- **Why:** reset plan ticket [[13-calibration-knife]] (Nigel's idea, 2026-12-06). In the simulator, slim knives on Mark's boards in overcast light went from 2 of 15 found to 15 of 15, and wider knives from 5 to 10 of 10, with no false throws and no change in sun or at dusk (prototype `prototype/simulator`, commit `0e9dcd0`).
- **Priority:** Nigel, 2026-12-06: ahead of the reset plan's story list, for Mark's testing (map note "Calibration knife first").
- **On:** Play (one board) and two-target Play. Not Quick draw (it times throws; it doesn't score knives by size).
- **Not in this story:** the shadow and brightness ideas for scoring (still prototype work in ticket 13).

## Complexity Score

5 (Large): vision, game, UI layers; branches (seen, not seen, skipped, again after an hour or a light change); Ranked vs normal.

> **Rules changed 2026-12-07:** Skip was removed, the knife is required on every board in every mode (Quick draw too), and one calibration lasts an hour across sessions: see [[story-checkpoint-simulation-mode]] Tasks 1 and 2 and [[Design Decisions]] → Calibration Knife. The Skip wording in this file is the original plan.

## Status

IN PROGRESS: Tasks 1–4 complete 2026-12-06 (commits `6e93eb5`, `4d898f0`, `2634d39`); Task 5: docs done, device checks CK0–CK7 and Mark's iPhone build (Mac Handoff → Build 16) to come. Nigel: "write the story plan … lets get it done now" (taken as approval to run it, committing per task).

---

## Task 1: Measure the calibration knife (pure Dart)
- **Status:** COMPLETE (2026-12-06, `6e93eb5`): `test/vision/knife_calibration_test.dart` (10 tests)
- **Work:** `lib/vision/knife_calibration.dart`: `measureCalibrationKnife(emptyBoard, withKnife, calibration)` finds the connected changed shape reaching the bull's middle, at a threshold just above the board's own noise, and gives a `KnifeCalibration` (its size, contrast, noise, and the smallest knife: 40% of its size, never above today's floor). `classifyThrow(knifeMinArea:)`; `ThrowTracker.knife`.
- **Verify:** unit tests on drawn boards (a slim knife in the bull is measured; nothing in the bull gives null; noise alone gives null); a stuck slim knife under today's floor is found with a calibration and not without. Existing replay tests unchanged.

## Task 2: The calibration step in the watchers
- **Status:** COMPLETE (2026-12-06, `4d898f0`): `test/game/throw_watcher_knife_test.dart` (5 tests); also a `KnifeCalibrating` interface for the screens
- **Depends on:** Task 1
- **Work:** `ThrowWatcher.startKnifeCalibration()` keeps the empty board, then, on still frames: the knife seen in the bull (twice in a row) → "take it out"; gone → done, the tracker gets the calibration. Nothing is reported while calibrating. `knifeCalibration` (a `ValueNotifier`: placeKnife, removeKnife, done). `PlayBoardsWatcher` does both boards and combines their steps.
- **Verify:** tests driving the watcher with drawn frames: empty → knife → empty gives done and a calibration; no throw events during it.

## Task 3: Ask for it on Play
- **Status:** COMPLETE (2026-12-06, `2634d39`, with Task 4): `test/ui/knife_calibration_panel_test.dart` (10 tests); Instructions updated (`test/ui/instructions_test.dart`). Review Agent: DO NOT COMMIT until four lines said "when no one is throwing" (not seen, take it out, both asks-again); fixed, then committed
- **Depends on:** Task 2
- **Work:** once the light check lets throwing start, a panel: "Push a knife into the bull of each board, then step back" → "Got it. Take the knife out" → throwing starts. Normal sessions: **Skip**. Ranked: required. Not seen within 45 s: "Can't see the knife in the bull: check the light" with **Try again** (and Skip, normal only). Advice at the board only when no one is throwing (Review Agent checklist 7).
- **Verify:** widget tests for each state; on the phone with a Live test recording (no knife, so it shows "Can't see"; Skip starts throwing).

## Task 4: Ask again after an hour or a light change
- **Status:** COMPLETE (2026-12-06, in `2634d39`: the same panel)
- **Depends on:** Task 3
- **Work:** after 1 hour, or when the light's brightness (`LightReading.mean`) moves far from what it was at calibration, the panel asks again between rounds; Ranked pauses detection until it's done.
- **Verify:** tests with a fake clock and light readings.

## Task 5: Docs, Instructions, device checks
- **Status:** IN PROGRESS: docs done 2026-12-06 (Glossary, Design Decisions → Calibration Knife, Device Test Plan CK0–CK7, Mac Handoff → Build 16); device checks and the Traceability Agent to come; architecture web pages and requirement page not yet updated (drift)
- **Work:** Instructions (`lib/ui/instructions.dart`), Design Decisions, Glossary (Calibration knife: proposed → built), Data Flow, requirement page, architecture web pages; device checks CK0–CKn; Review Agent (physical safety: walking to the board); Mac handoff for Mark's build.

---

## Plan Changes Log

- **2026-12-06:** Tasks 3 and 4 built together (the asking-again lives in the same panel); one commit.

## Notes
- Full suite before the Task 1–2 commits: 1,162 passed; 4 files failed to load mid-run while a file was being edited, and passed on a rerun. Affected tests rerun after every later change.
- The prototype also found that recordings' change floor (20) is stricter than the live camera's (12): replays understate a real phone a little.
