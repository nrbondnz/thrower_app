---
tags: [requirement, basic-setup]
status: built
---

# Calibration Knife

Part of [[Requirements Index]] → Basic setup. **Status:** ✅ Built (2026-12-06; rules changed 2026-12-07; device checks CK0–CK8 to come)

## What's Wanted
- **Slim knives thrown straight must be scored.** Seen end-on in dull light, they look small and were being taken for bounce-outs. Nigel's idea (2026-12-06): before throwing, a knife is pushed into the bull of each board and taken out, so the app learns how big a knife looks on that board in the light of the moment.
- **Required on every board in use, in every mode** (Nigel, 2026-12-07): Play, two-target Play, Ranked and Quick draw. **No Skip.**
- **Once, not per throw:** one calibration covers throwing for up to **1 hour**, across sessions, while the boards stay locked.
- **When the hour is up,** the session in progress is finished first; the next session waits for a new calibration knife.
- **A big light change** (40% in brightness) asks for a new one at the end of the current round.
- **Not seen** (bad light): throwing waits, with **Try again** and the light advice.
- **Safe wording:** every line that sends someone to the board says "when no one is throwing"; "collect any knives" comes first ([[Instructions and Safety]]).

## What Exists Today
- **`measureCalibrationKnife` / `KnifeCalibration`** (`lib/vision/knife_calibration.dart`): finds the knife in the bull against the empty board; thrown knives down to 40% of its size count as stuck.
- **`KnifeCalibrationPanel`** (`lib/ui/knife_calibration_panel.dart`): on Play, two-target Play and the live Quick draw; asks, shows Got it, asks for it to be taken out, done; a 45 s way out with Try again.
- **`KnifeCalibrationKeeper`** (`lib/game/knife_calibration_keeper.dart`): the hour across sessions on the same locked boards, in memory.
- **`ThrowWatcher.startKnifeCalibration`**, **`useKnifeCalibrations`**; **`QuickDrawWatcher(knives:)`** for Quick draw.
- **Instructions:** `lib/ui/instructions.dart` explain it.
- **Stories:** [[story-checkpoint-calibration-knife]] (the first rules: Skip, asking again while throwing), [[story-checkpoint-simulation-mode]] Tasks 1 and 2 (the rules above).
- **Decisions:** [[Design Decisions]] → Calibration Knife.
- **Tests:** `test/ui/knife_calibration_panel_test.dart`, `test/game/throw_watcher_knife_test.dart`, `test/game/quick_draw_knife_test.dart`, `test/ui/live_quick_draw_screen_test.dart`.
- **Device checks:** CK0–CK8 in [[Device Test Plan]].

## Open Questions
- Whether a kept calibration should survive an app restart (today it doesn't).
- Whether a big light change should wait for the end of the round or of the session (the round was chosen; Nigel to confirm).
- Real footage: Mark's clips (each starts with a knife in each bull: [[Footage Request for Mark]]) are the real-footage check of the 40% rule.
