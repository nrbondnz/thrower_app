# Story Checkpoint: Light Check

## Story Goal

Poor light spoils throw detection (Mark's footage filmed at night, 2026-12-05). Make it obvious, all the time the camera watches, whether the light is **good enough** or **not good enough**, and check it before throwing starts.

Decided with Nigel, 2026-12-05:
- A large marker on every watching screen: **Light: Good** (green) or **Light: Too dark** (red, or the other reason), readable from the throwing line, updated live.
- After **Lock target**, a **Checking the light…** step. It passes when the light reads Good.
- **Normal sessions:** if the check fails, **Throw anyway** is offered; if the light turns bad mid-session, keep scoring and show red.
- **Ranked: 5 × 3 at 3 m:** no Throw anyway; if the light turns bad mid-session, throw detection pauses until it's good again (posted scores stay fair).
- Most throwing is done in daylight; Mark is re-filming in good light. His night footage gives the "not good enough" cases.

## Complexity Score

6 (Large): vision → game → UI layers (3), pass / warn / pause branches (1), more than 3 acceptance criteria (1), affects ranked posting rules (1).

## Status

IN PROGRESS: Tasks 1, 3 and 4 complete (on the first levels); Task 2 waiting for Mark's night clips; Task 5: docs done 2026-12-06, device checks LC0–LC13 and the Traceability Agent to come

---

## Task 1: Measure the light (`LightMeter`)
- **Status:** COMPLETE (2026-12-05)
- **What changed:** `LightMeter`, `LightReading`, `LightLevels`, `LightProblem` (`lib/vision/light_meter.dart`); `ThrowWatcher.light` (fed from the same brightness frames, only while the board is in view: watching or settling); `lightStatusText` on the calibration screen's debug status.
- **Found while testing:** the first contrast measure (5th–95th percentile) counted grain as contrast (σ 12 added 30 levels to a board's 85), so a grainy night picture passed; now the 20th–80th percentile.
- **Test Report:** `test/vision/light_meter_test.dart` (14: each verdict, measuring, 60 fps skipping, a person passing, light going down and coming back with the holds, board out of view, reset, background excluded); `test/ui/light_status_text_test.dart` (3). Full suite: 1177 passed; analyze clean.
- **Files changed:** `lib/vision/light_meter.dart`, `lib/game/throw_watcher.dart`, `lib/ui/watch_status.dart`, the two tests.
- **Work:** `lib/vision/light_meter.dart` (pure Dart): from the brightness frames throw detection already makes, inside the board's shape, over the last ~2 s: mean brightness, share of pure black / pure white, ring contrast (spread of brightness on the board), grain (frame-to-frame noise), flicker (swing of the board's mean brightness). A verdict (Good, Too dark, Glare, Rings hard to see, Flickering) with hysteresis, so it doesn't flap. `ThrowWatcher` feeds it and exposes `light`. The numbers on the calibration screen's debug status.
- **Verify:** `flutter test test/vision/light_meter_test.dart`; on the calibration screen, cover the lens partly or dim the room: the light reading changes.

## Task 2: Set the levels from real footage
- **Status:** IN PROGRESS: waiting for Mark's night (and daylight) clips
- **Done so far:** `tool/light_report.dart` (`dart run tool/light_report.dart`, or with a `.tfrm` and the board's centre and radius). On the footage we have, every source reads **Good** (with throw detection alongside, as in the app): the Live test's Target 1 and 2 (outdoors at dusk, 3 min each: mean 102–133, contrast 55–90, S/N 50+), the Quick draw clip's two boards (dusk, 60 fps), Mark's middle board (daylight, contrast 58) and right board (shade, contrast 37, the closest to the line). The app scored 16 of 19 on the dusk footage, so passing it is right.
- **Found:** before throw detection was alongside, Target 2 read "too dark" three times for a few seconds: people collecting knives in front of the board. Fixed: the meter skips frames while the board is out of view.
- **Still needed:** footage that should fail (Mark's night filming) to confirm the levels catch it; then adjust `LightLevels` if needed.
- **Work:** `tool/light_report.dart` runs the meter over the Live test recordings and fixtures and prints the numbers; set the levels so daylight passes and the night footage fails. Needs Mark's daylight and night clips to confirm.
- **Verify:** the report's table; Nigel compares with what he saw.

## Task 3: Light marker, check before starting, Ranked pause: Play
- **Status:** COMPLETE (2026-12-06)
- **What changed:** `LightGate` (`lib/game/light_gate.dart`: checking → ready / poor light; Throw anyway for normal sessions; mid-session poor light warns, or pauses a ranked session); `ThrowWatcher.held` (watches and measures the light, reports nothing; release restarts motion detection); `PlayBoardsWatcher.light` (both boards: good only when both are) and `held`; `LightCheck` / `LightMarker` (`lib/ui/light_check.dart`): the marker (green Light: Good, red Light: Too dark / Glare / Flickering / Rings hard to see, "· paused" for Ranked, grey Checking the light…), the note with what to do, Throw anyway. On one-board and two-board Play, above the status line; the watcher starts held.
- **Safety:** the advice that means going to the board (set up lights, shade it) says only when no one is throwing (Review Agent checklist 7).
- **Known limit:** released partway through a throw, the rest of it can be reported; a release needs the light to turn good within that half second.
- **Test Report:** `test/game/light_gate_test.dart` (8), `test/game/throw_watcher_light_test.dart` (4: held over a throw, held mid-throw, released before, light measured while held), `test/ui/light_check_test.dart` (7, incl. a narrow phone). Play screen tests unchanged (no camera there, so no light check). Full suite: 1196 passed; analyze clean.
- **Files changed:** `lib/game/light_gate.dart`, `lib/game/throw_watcher.dart`, `lib/game/play_boards_watcher.dart`, `lib/ui/light_check.dart`, `lib/ui/play_screen.dart`, `lib/ui/two_target_play_screen.dart`, the three tests.
- **Work:** `LightGate` (pure Dart policy: checking → ready / poor light, ranked or not); the marker on Play (1 and 2 boards); Checking the light… after Lock target, Throw anyway (not Ranked); Ranked pauses detection in poor light (`ThrowWatcher` keeps measuring while held).
- **Verify:** widget tests; on a phone, dim the room mid-session.

## Task 4: Light marker and check: Quick draw (live)
- **Status:** COMPLETE (2026-12-06)
- **What changed:** on the live Quick draw, once the boards are locked, held watchers (`PlayBoardsWatcher`, scoring nothing) measure the light between rounds; the same `LightCheck` marker and note show above the instruction; **Start** waits until the light is good, or Throw anyway. Not measured during a round (Quick draw looks at every frame then; heat): the marker keeps the last verdict, and the next round's check doesn't stop Start once it has passed (poor light later shows red). `quickDrawLightCheckProvider` (on in the app; off in the screen tests whose grey recordings have no board).
- **Test Report:** `live_quick_draw_screen_test.dart`: 'light check: Start waits for it; on a plain grey picture, Throw anyway'. Full suite: 1197 passed; analyze clean.
- **Files changed:** `lib/ui/live_quick_draw_screen.dart`, `lib/providers.dart`, `test/ui/live_quick_draw_screen_test.dart`.

## Task 5: Docs, Instructions, device checks, traceability
- **Status:** IN PROGRESS (docs done 2026-12-06; device checks and the Traceability Agent to come)
- **Work:** in-app Instructions (throw in daylight or a well-lit room), requirement page, Design Decisions, Glossary, web pages, device checks LC0–LC13, Traceability Agent.
- **Device checks:** [[Device Test Plan]] → Light Check Checks (LC0–LC13): daylight Light: Good and throwing starts (LC0); too dark, red with the reason (LC1); Throw anyway (LC2); the light coming back (LC3); mid-session poor light keeps scoring (LC4); Ranked has no Throw anyway and pauses (LC5); people collecting knives don't turn it red (LC6); two-board Play (LC7); Quick draw's Start waits (LC8); the numbers on the calibration screen, to collect day and night readings (LC9); night (LC10); artificial light (LC11); a narrow phone (LC12); the Instructions (LC13). Mac build: any build with the light check; no platform change.

### Doc Update — 2026-12-06

**Files updated**
- `requirements/Requirements Index.md`: Light Check added under Basic setup.
- `requirements/Game Centre/Rankings.md`: the fairness question points to Light Check.
- `Architecture/Design Decisions.md`: new section Light Check (2026-12-05).
- `Architecture/Glossary.md`: components `LightMeter` (`LightReading`, `LightLevels`, `LightProblem`), `LightGate`, `LightCheck` / `LightMarker`, `ThrowWatcher` light members; concepts Light check, Ring contrast, Board in view, Held watcher, Hysteresis, Throw anyway; the Ranked game entry.
- `Architecture/Data Flow.md`: new section The Light Check; `Architecture/System Diagram.md`: a paragraph on the three new parts.
- `Operations/Device Test Plan.md`: Light Check Checks LC0–LC13.
- `tool/web_docs/content.py` and `build.py`, then `python tool/web_docs/build.py`: components `light-meter` and `light-gate` (on the index diagram, in the vision row and game column), flow `light-check`; `docs/web/` regenerated.
- This story: status line, Task 5.
- `CLAUDE.md` and `docs/working-with-nigel.md`: the in-progress lists.

**Files created**
- `requirements/Basic Setup/Light Check.md`.

**Checked, no change needed**
- `lib/ui/instructions.dart` already says: throw in daylight or a well-lit place, what the marker means, Throw anyway, Ranked pausing, set lights up only when no one is throwing.

**Drift items (found, not fixed)**
- Task 2 says "Needs Mark's daylight and night clips" in its Work line while its Done so far says daylight footage reads Good; only the night footage is outstanding.
- Task 3's Test Report says "Play screen tests unchanged (no camera there, so no light check)" while the same task wires the light check into the Play screens; presumably the Play screen tests run without a watcher, so the light check isn't shown. Confirm and reword.
- `LightMeter.add` clears only the previous pixels and mean for a frame with the board out of view, not its samples, so the medians can span the gap. Not wrong (the gap frames aren't added), worth a note if the meter flaps after someone walks away.
- Glossary uses "Game Centre" in one place, "Game Center" elsewhere.

---

## Plan Changes Log

- **2026-12-05:** First plan was a check before starting only; Nigel (after talking to Mark) asked for it to be obvious all the time while watching. The marker became the core; the check before starting stays.

---

## Notes

- Nigel, 2026-12-05: tempted to start the code again from scratch. Keep this story self-contained (a new module, small hooks) so it carries over either way.
