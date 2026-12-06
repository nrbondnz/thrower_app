---
tags: [requirement, basic-setup]
status: partly-built
---

# Light Check

Part of [[Requirements Index]] → Basic setup. **Status:** 🟡 Partly built (the check is built on Play, two-target Play and the live Quick draw; device checks LC0–LC13 to come, and the levels still need Mark's night footage)

## What's Wanted
- **Poor light spoils throw recognition** (Nigel, 2026-12-05, after talking to Mark, who filmed much of his footage at night). The app should say, all the time the camera is watching, whether the light is good enough to score throws.
- **A large marker**, readable from the throwing line: **Light: Good** (green), or red with the reason: **Too dark**, **Glare**, **Flickering**, **Rings hard to see**.
- **Checked before throwing starts.** After Lock target (or the boards locked, in Quick draw) the marker reads **Checking the light…** until the light is good.
- **Normal sessions:** if the light isn't good, **Throw anyway** is offered; if it turns poor mid-session, throws are still scored and the marker shows red.
- **Ranked: 5 × 3 at 3 m:** no Throw anyway; if the light turns poor mid-session, throw detection pauses until it's good again, so posted scores stay fair ([[Rankings]]).
- **Safe advice:** anything that means going to the board (putting a light up, shading it) says only when no one is throwing.
- Most throwing is in daylight. The in-app Instructions say to throw in daylight or a well-lit place ([[Instructions and Safety]]).

## What Exists Today
- **`LightMeter`** (`lib/vision/light_meter.dart`, pure Dart, 2026-12-05): from the brightness frames throw detection already makes, inside the board's shape, a verdict (`LightReading`, with a `LightProblem` when not good) from the mean brightness, the black and white shares, the ring contrast, the grain and the flicker ([[Design Decisions]] → Light Check).
- **`LightGate`** (`lib/game/light_gate.dart`, 2026-12-06): the policy: checking → ready / poor light; Throw anyway for normal sessions; a warning mid-session for normal ones, a pause for Ranked.
- **`LightCheck` and `LightMarker`** (`lib/ui/light_check.dart`): the marker and the note under it, on **Play** (one board), **two-target Play** and the **live Quick draw** (between rounds only, once the boards are locked; Start waits for the light or Throw anyway).
- **The numbers** on the calibration screen's debug status (`lightStatusText`), for collecting day and night readings.
- **`tool/light_report.dart`:** runs the meter over real footage. On all the footage so far (the Live test's two targets at dusk, the Quick draw clip, Mark's boards in daylight and shade) every source reads Good, and people collecting knives no longer read "too dark" (the meter skips frames while the board is out of view).
- **Instructions:** the in-app Instructions explain the light check (`lib/ui/instructions.dart`).
- **Stories:** [[story-checkpoint-light-check]] (backlog #24), Tasks 1, 3 and 4 built; Task 2 (the levels from real footage) open.
- **Tests:** `test/vision/light_meter_test.dart`, `test/game/light_gate_test.dart`, `test/game/throw_watcher_light_test.dart`, `test/ui/light_check_test.dart`, `test/ui/light_status_text_test.dart`, `test/ui/live_quick_draw_screen_test.dart`.
- **Device checks to come:** [[Device Test Plan]] → Light Check Checks (LC0–LC13).

## Open Questions
- **The levels are first guesses** (2026-12-05). All current footage passes, but nothing fails yet: Mark's night footage is needed to confirm the levels catch poor light (Task 2).
- **Release mid-throw:** a held watcher released partway through a throw can report the rest of it; a release needs the light to turn good within that half second.
- **Quick draw between rounds only:** during a round every frame is looked at, so the light isn't measured then; it shows the last verdict.
- **Other kinds of poor light:** a board half in sun and half in shade, headlights, a torch. Not yet seen in footage.

## Related
- [[Design Decisions]] → Light Check
- [[Glossary]] → LightMeter, LightGate, LightCheck, Light check, Ring contrast, Board in view, Held watcher
- [[Rankings]] (the pause for Ranked), [[Board Finding]] (the same rings the light must show), [[Instructions and Safety]]
