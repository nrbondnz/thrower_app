# Story Checkpoint: Simulation Mode

## Story Goal

A tester with no board and no mount can run the app's whole flow on the phone. Setup → **Simulation** shows simulated footage of Mark's two boards instead of the camera. On Quick draw, the tester picks a scene, taps and locks both boards, and does the calibration knife (a simulated hand puts a knife in each bull and takes it out). Then they press Start, and two simulated throwers throw on the start signal. The result is shown next to the scene's answer key. The calibration knife also becomes required on every board, every session, in every mode.

- **Why:** Nigel, 2026-12-07: "it wants me to have a target or two and a sturdy camera position, I dont have that". Only Mark has boards.
- **Priority:** an exception to the reset plan's freeze, like the calibration knife (Nigel, 2026-12-07, Q12).
- **Grilled:** 2026-12-07, Q1–Q19 (decisions below).

## Decisions (2026-12-07)

- **Simulation / Real:** chosen in Setup, in beta builds only. The store build is always Real. Live test stays as it is, for filmed clips.
- **Pre-rendered scenes:** made by the PC simulator (`prototype/simulator`) and bundled with the beta build. The simulator still shares no code with `lib/`.
- **Quick draw first.** Play and two-target Play come later.
- **Scene names:** Clear winner, Same frame, Bounce-out. No Dusk scene.
- **Parts:** each scene comes in parts: still (loops), knife in, knife out, throwing, still ending.
- **Who starts a part:** an optional `Cued` interface on the pretend camera, wired outside the screens. Screens get no `if (simulation)` checks.
- **Answer key:** shown after the result, with a tick or a cross.
- **History:** sessions marked **Simulation**, left out of stats and Home, never posted.
- **Mark's setup:** the scenes use his boards and camera position. Aim for 60 fps, then report what is reached and the download size.
- **The sun:** 4 positions per scene (morning low left, midday high, afternoon low right, overcast), taken in turn per calibration. It stays fixed within one calibration.

### The calibration knife (changes the real app too)

- **Required:** on every board in use, in every mode, Quick draw included. No Skip, in normal sessions or Ranked.
- **Once, not per throw:** one calibration covers throwing for up to **1 hour**, across sessions, while the boards stay locked.
- **When the hour is up:** the current session (a Play session, or a Quick draw match) is finished first. The next one waits for a new calibration knife.
- **A big light change** (40% in brightness): asks for a new calibration knife at the end of the current round. *My reading of "trigger a recalibration": correct it if you meant the end of the session instead.*
- **Not seen** (bad light): throwing waits, with **Try again** and the light advice.

## Complexity Score

7 (Large): camera, game, UI, history and the PC simulator; bundled assets; branches (kept, expired, light change, not seen); and a change to the real app's rules.

## Status

IN PROGRESS (2026-12-08): Tasks 1, 2, 3, 4, 5 and 7 built and pushed (Task 7: commits `ef3803c`, `bb7f0b8`; its Docs pass 2026-12-08). Earlier: Tasks 1–5 pushed to `main` (commits `cf0d0c0`, `f0f2513`, `9be8f4e` with merge `3b0fd06`, `e56c575`). Task 6 (docs, Review, device checks SM0–SM11, build 17) in progress: docs done, device checks to come, build 17 waiting for the Mac. Two camera changes are to come from another agent (a walk-up delay before the knife goes in; a play-every-frame test mode): not described as built here.

---

## Task 1: The calibration knife's new rules (real app)
- **Status:** COMPLETE (commit `cf0d0c0`, 2026-12-07)
- **Work:**
  - `KnifeCalibrationPanel`: remove Skip.
  - Keep the calibration with the locked boards for up to 1 hour, across sessions (today it lives in each watcher and is lost when the screen closes).
  - Once expired: ask before the next session starts, never during one.
  - Light change: ask at the end of the round.
  - Instructions updated.
- **What changed:**
  - `KnifeCalibrationPanel` has no Skip. It takes a `KnifeCalibrationKeeper` and the locked boards (`boardsKey`), plus `atSessionBreak` and `atRoundBreak`, so it knows when asking is allowed.
  - **`KnifeCalibrationKeeper`** (`lib/game/knife_calibration_keeper.dart`, `knifeCalibrationKeeperProvider`): one kept calibration per app run, in memory. `keptFor(boards)` returns it only for the same locked boards and within `lastsFor` (1 hour); `lastFor(boards)` returns it however old (a session in progress goes on with it); `noteLight` records the light's brightness for the 40% test.
  - `KnifeCalibrating.useKnifeCalibrations` / `knifeCalibrations` on `ThrowWatcher` and `PlayBoardsWatcher`: a kept calibration is adopted at once, with nothing asked.
  - Hour up: the session in progress finishes; the next waits (`atSessionBreak`). Big light change (40% of the mean brightness at calibration): throwing waits at the end of the round (`atRoundBreak`).
  - Play and two-target Play pass the keeper and the break flags; Instructions updated.
- **Files changed:** `lib/game/knife_calibration_keeper.dart` (new), `lib/game/play_boards_watcher.dart`, `lib/game/throw_watcher.dart`, `lib/providers.dart`, `lib/ui/instructions.dart`, `lib/ui/knife_calibration_panel.dart`, `lib/ui/play_screen.dart`, `lib/ui/two_target_play_screen.dart`
- **Tests:** `test/ui/knife_calibration_panel_test.dart` (rewritten: no Skip, kept calibration reused on the same boards, expiry waits for the session's end, a light change waits for the round's end, fake clock and light readings), `test/game/throw_watcher_knife_test.dart` (a kept calibration adopted), `test/ui/instructions_test.dart`.
- **Verify:**
  - Widget and unit tests with a fake clock and light readings.
  - On the phone, with a Live test recording: there is no Skip, and "Can't see" waits (device checks CK3, CK4, CK6, CK7, CK8 in [[Device Test Plan]]).

## Task 2: The calibration knife on the real Quick draw
- **Status:** COMPLETE (commit `f0f2513`, 2026-12-07; Review Agent: OK to commit after fixes)
- **Depends on:** Task 1
- **Work:**
  - `LiveQuickDrawScreen`: after the boards are locked and before Start, the calibration knife panel for both boards. `QuickDrawWatcher` uses the knife's size for "stuck", as `ThrowWatcher` does. The wording is the same, including "when no one is throwing".
  - Review Agent: physical safety.
- **What changed:**
  - Between rounds, before Start, the live Quick draw's held light-check watchers ask for a knife in the bull of each board (`KnifeCalibrationPanel`, `atSessionBreak: match.results.isEmpty || match.isOver`, `atRoundBreak: true`). Start waits for the light **and** the knife (`canStart = !lightCheck || (_lightOk && _knifeReady)`).
  - `QuickDrawWatcher(knives:)`: each board's calibration, in player order, goes to its `ThrowWatcher` (`useKnifeCalibrations`), so a slim knife that sticks counts as stuck and can win.
  - A kept calibration carries a match on past the hour.
  - **Review Agent fixes:** a way out of "take the knife out" (`removeKnife` times out after 45 s, with **Try again**); the first instruction is "collect any knives" (a thrown knife left in the bull would be taken for the calibration knife); the Quick draw Instructions say Start comes once everyone is back behind their lines.
- **Files changed:** `lib/game/knife_calibration_keeper.dart`, `lib/game/quick_draw_watcher.dart`, `lib/ui/instructions.dart`, `lib/ui/knife_calibration_panel.dart`, `lib/ui/live_quick_draw_screen.dart`
- **Tests:** `test/game/quick_draw_knife_test.dart` (new: a slim stuck knife wins with the calibration, not without), `test/ui/knife_calibration_panel_test.dart` (the 45 s way out, "collect any knives"), `test/ui/live_quick_draw_screen_test.dart` (Start waits for the knife), `test/ui/instructions_test.dart`.
- **Verify:**
  - Tests: Start waits for the calibration, and a slim stuck knife wins.
  - Existing Quick draw replays unchanged.

## Task 3: Quick draw scenes in the simulator (PC, `prototype/simulator`)
- **Status:** COMPLETE (rendered 2026-12-07; the clips are bundled by Task 5; Nigel's watch of the parts on the simulator's report page not recorded here)
- **What changed:** 3 scenes × 4 sun positions rendered by `quickdraw.py` in the simulator (its code stays on its branch), each in the six parts of [[Scene Format]] with its `scene.json` answer key. **540 × 960 at 30 fps**, JPEG quality 25, **39.1 MB** in all (12 folders), not 60 fps (see the Plan Changes Log).
- **Work:**
  - Render 3 scenes (Clear winner, Same frame, Bounce-out) × 4 sun positions on Mark's setup.
  - Each scene in parts. The throwing part starts at go, with the two throwers' reaction times in the answer key.
  - Output: the clips and a small JSON answer key per scene, under `assets/simulation/` on main. The simulator code stays on its branch.
  - Measure the frame rate reached and the total size.
- **Verify:** Nigel watches the parts on the PC (the simulator's report page), each with its answer key.

## Task 4: Simulation mode in the app
- **Status:** COMPLETE (commit `9be8f4e`, merged as `3b0fd06`, 2026-12-07)
- **Depends on:** Task 3
- **Work:**
  - Setup → **Simulation / Real** (beta only).
  - `SimulatedCamera`: plays a scene's parts as a camera and implements `Cued`.
  - Wired in `lib/providers.dart`: the knife step starts "knife in" and "knife out", and go starts "throwing".
  - Quick draw → Start in Simulation shows the list of scenes, and the sun position moves on per calibration.
- **What changed:**
  - **`SimulatedCamera`** (`lib/camera/simulated_camera.dart`): a `TargetCamera` that plays a scene's parts. `still`, `knife_held` and `end` loop; `knife_in`, `knife_out` and `throwing` play once, then `knife_held`, `still` and `end` follow. `go` and `reset` act at once; `placeKnife` and `removeKnife` wait for a part played once to finish. Frames are BGRA, upright, stamped with their moment in the scene on one monotonic clock (`now`).
  - **`SimulationIndex` / `SimulationSceneInfo` / `SimulatedScene`** (`lib/camera/simulated_scene.dart`): parse `index.json` and each `scene.json` (the answer key: boards, throws, winner, calibration).
  - **`SessionCues` / `SessionCue`** (`lib/game/session_cues.dart`, `sessionCuesProvider`): a generic channel the screens publish `placeKnife`, `removeKnife`, `go` and `reset` to. `followCues` in `lib/providers.dart` connects it to a `SimulatedCamera`, so neither the screens nor the camera layer know of the other (this replaces the planned `Cued` interface).
  - **Setup → Camera (test build only): Real / Simulation** (`cameraChoiceProvider`, `simulationOnProvider`): offered only in a test build with `assets/simulation/` (`simulationIndexProvider`). The store build is always Real; the choice is kept in memory, so a new start is Real again.
  - **Home → Quick draw** in Simulation shows the scene list first (`openLiveQuickDraw`, `SimulationScenePicker`); the scene chosen (`simulationSceneProvider`) is what `liveQuickDrawCameraProvider` plays, in the next sun position (`sunTurnsProvider`: morning, midday, afternoon, overcast, one per camera opened, so the sun stays the same through one calibration).
  - `CameraView` shows `SimulatedPreview`, marked "Simulation".
- **Files changed:** `lib/camera/simulated_camera.dart`, `lib/camera/simulated_scene.dart`, `lib/game/session_cues.dart`, `lib/providers.dart`, `lib/ui/camera_view.dart`, `lib/ui/home_screen.dart`, `lib/ui/quick_draw_route.dart`, `lib/ui/setup_screen.dart`, `lib/ui/simulated_preview.dart`, `lib/ui/simulation_scene_picker.dart`
- **Tests:** `test/camera/simulated_camera_test.dart` (parts in order on cue, loops, cues mid-part wait, go and reset at once, one clock), `test/camera/simulated_scene_test.dart` (index and answer key parsing), `test/game/session_cues_test.dart`, `test/ui/simulation_mode_test.dart` (Setup choice hidden in store builds, the picker, the real Quick draw screen running on a `SimulatedCamera`). They use a tiny synthetic fixture (`test/fixtures/simulation/`, `make_fixture.dart`), not the real scenes.
- **Verify:**
  - Tests: parts play in order on cue, and real screens run unchanged on `SimulatedCamera`.
  - On the phone: Setup → Simulation, then Quick draw shows Mark's boards.

## Task 5: Quick draw end to end in Simulation
- **Status:** COMPLETE except History (commit `e56c575`, 2026-12-07; Review Agent: OK to commit; History moves to Play later, see the Plan Changes Log)
- **Depends on:** Tasks 2 and 4
- **Work:**
  - The full flow on a scene: lock the boards, the calibration knife, Start, the signal, both throws, the result.
  - Then the answer key ("Expected: Player 2, 0.42 s v 0.51 s"), with a tick or a cross.
  - History marks the session **Simulation** (not in stats or Home, never posted).
- **What changed:**
  - **`assets/simulation/`** (3 scenes × 4 suns, ~38 MB) in `pubspec.yaml` for the **beta** flavor only. Flutter takes no subfolders, so each scene and sun folder is listed under `flavors: [beta]`.
  - `KnifeCalibrationPanel(cues:)` publishes `placeKnife` and `removeKnife` as its steps change (not when a kept calibration is adopted). The live Quick draw publishes `go` (at the start signal's go) and `reset` (Next round, New match, Choose boards again).
  - **Answer key** (`lib/game/answer_key.dart`): `expectedQuickDraw(scene)` (the first knife to stick wins; knives in on the same frame are decided on score; equal scores are a draw), `matchesAnswerKey`, `answerKeyText`. `quickDrawAnswerKeyProvider` gives the scene being played, or null on a real camera. `QuickDrawResultPanel` shows "Answer key: Player 2 first (0.80 s v 0.90 s) ✓" (green) or ✗ (orange) under the result.
  - **Review Agent:** asset size and beta-only inclusion checked; OK to commit.
- **Files changed:** `assets/simulation/**`, `lib/game/answer_key.dart` (new), `lib/providers.dart`, `lib/ui/knife_calibration_panel.dart`, `lib/ui/live_quick_draw_screen.dart`, `pubspec.yaml`
- **Tests:** `test/game/answer_key_test.dart` (new), `test/ui/knife_calibration_panel_test.dart` (the cues published), `test/ui/live_quick_draw_screen_test.dart` (the answer key line, the cues). Uncommitted at the time of writing: `test/game/simulated_quick_draw_test.dart` (plays each scene and compares the result with its answer key).
- **Verify:**
  - A test plays each scene and compares the result with its answer key.
  - On Nigel's phone: all three scenes, at least two sun positions (device checks SM0–SM11).

## Task 6: Docs, Review, device checks, build
- **Status:** IN PROGRESS (2026-12-07): docs done (Doc Update Log below); device checks SM0–SM11 and CK updates written in [[Device Test Plan]]; Review Agent run per task (Tasks 2 and 5); Traceability Agent and the final full suite still to run; build 17 section written in [[Mac Handoff]], waiting for the Mac.
- **Work:**
  - Glossary, Design Decisions, Data Flow, the requirement page, the architecture web pages, and Instructions.
  - Review Agent: asset size, Simulation only in beta, physical safety.
  - Device checks SM0–SMn, the Traceability Agent, and the full suite.
  - Mac Handoff: build 17.

## Task 7: Play rounds in Simulation (1 and 2 players)
- **Status:** BUILT (2026-12-07, commits `ef3803c`, `bb7f0b8`); docs done 2026-12-08; device checks SP0–SP5 to come. The 12 round scenes don't yet match their answer keys: findings for the reset plan ([[15-play-simulation-findings]]), not fixed here (Nigel).
- **What changed:**
  - 12 round scenes (solo, turns, two-boards × 4 suns) under `assets/simulation/`, about 41 MB (beta only); `index.json` has `kind`; `SimulationKind`, `SceneRound`, `RoundThrow` in `lib/camera/simulated_scene.dart`.
  - `SimulatedCamera` plays rounds on the new `play` cue (`SessionCue.play`), loops `still` for `roundGap` (3 s) between rounds, `reset` back to round 1.
  - `simulationPlayProvider`; `cameraProvider` gives a `SimulatedCamera` in Simulation (a Live test recording wins); Play setup lists the scenes for the setup chosen; Play and two-target Play publish `play` and `reset`; Ranked isn't offered.
  - The answer key per round on Play (`checkRounds`, `roundCheckText`, `playAnswerKeyProvider`).
  - `GameRecord.simulation`, `GameRecord.practice`, `NotPostable.simulation`: History marks Simulation, stats and Home leave it out, never posted.
  - Instructions: a test-builds-only Simulation section.
- **Tests:** `test/game/simulated_play_test.dart`: all 12 scenes through Play's pipeline against the key, each skipped for now with its reason.
- **Depends on:** Tasks 4 and 5
- **Work:**
  - **Simulator:** round scenes in the same parts format (still, knife in/held/out, then the rounds, each round's knives arriving one at a time, then someone collecting them). Three kinds:
    - one board, 1 player;
    - one board, 2 players taking turns;
    - two boards, 2 players, one board each (two-target Play).
  - Each kind in the 4 suns. The answer key gives each throw's score (stuck or bounce-out) per round.
  - **App:** Play's camera (`cameraProvider`) and two-target Play's camera give a `SimulatedCamera` in Simulation. A scene list fits the Play setup (1 or 2 players, 1 or 2 targets). The rounds play once throwing is allowed (light check and calibration knife done). Each round's scores are compared with the answer key, shown with a tick or a cross.
  - **History:** these sessions are kept marked **Simulation**, left out of stats and Home, and never posted (Decision; it applies here because Play saves to History).
  - Review Agent (asset size), Docs Agent, device checks.
- **Verify:**
  - A replay test plays each round scene through Play's pipeline against its answer key.
  - On Nigel's phone: Play with 1 player and with 2, and two-target Play, in Simulation.

---

## Plan Changes Log

- **2026-12-07, Task 3:** the camera sits **between the two throwers, not side-on** (as in Mark's setup); the boards are in the scene's left and right thirds.
- **2026-12-07, Task 3:** scenes are **30 fps at 540 × 960, not 60 fps**. 720 × 1280 at 60 fps would be roughly 150–200 MB; this is 39.1 MB. The cost: frames are 33 ms apart, so Clear winner's 0.1 s gap is 3 frames ([[Scene Format]] → Size and frame rate).
- **2026-12-07, Task 4:** **no `Cued` interface** on the camera. `SessionCues` (a generic channel in `lib/game/`, published by the screens and panels) and `followCues` in `lib/providers.dart` do the wiring, so the screens know nothing of Simulation and the camera layer nothing of the screens.
- **2026-12-07, Task 5:** the **live Quick draw doesn't save to History** today, so "History marks the session Simulation" has nothing to mark. It moves to Play and two-target Play in Simulation, a later story. Quick draw shows the answer key only.
- **2026-12-07, Task 2:** Review Agent fixes: `removeKnife` times out after 45 s with **Try again** (a thrown knife left in the bull must not trap Start); "collect any knives" comes first; the Quick draw Instructions say Start comes once everyone is back behind their lines.
- **2026-12-07, Task 5:** Review Agent: asset size (~38 MB, beta only) and that a store build has no Simulation: OK to commit.
- **2026-12-07, to come (another agent, not built when this was written):** a walk-up delay before `knife_in` (`SimulatedCamera.knifeWalkUp`, 1.5 s) and a play-every-frame test mode (`everyFrame`).
- **2026-12-07, Task 7:** round scenes are **15 fps at 320 × 320** (two-boards 540 × 540), not Quick draw's 30 fps at 540 × 960, to keep about 41 MB; a new `play` cue starts them. Vision findings (none of the 12 passes) go to the reset plan ([[15-play-simulation-findings]]), not into this story (Nigel).

## Notes
- The calibration knife story ([[story-checkpoint-calibration-knife]]) built Skip and "ask again" while still throwing. Task 1 here replaces those rules.

---

## Doc Update Log

### Doc Update: 2026-12-07 (Task 6, Docs Agent)

**Files updated**
- `docs/thrower/stories/story-checkpoint-simulation-mode.md`: Status, each task's status, what changed, files and tests (from commits `cf0d0c0`, `f0f2513`, `9be8f4e`/`3b0fd06`, `e56c575`), Plan Changes Log, this log.
- `docs/thrower/stories/story-checkpoint-calibration-knife.md`: a note that its Skip rules are superseded.
- `docs/thrower/Architecture/Glossary.md`: component tree entries for `SimulatedCamera` (with `SimulationIndex`, `SimulatedScene`), `SessionCues`, `KnifeCalibrationKeeper`, `KnifeCalibrationPanel`, `answer_key.dart`; concepts Simulation mode / Real mode (now built), Simulated scene / scene parts, Answer key, Session cue; Calibration knife (built rules).
- `docs/thrower/Architecture/Design Decisions.md`: Calibration Knife (new decision: required everywhere, an hour, breaks; the earlier Skip lines marked replaced); new **Simulation Mode** section (pre-rendered scenes, simulator independence, beta-only assets, cues, the sun, 30 fps and 540 × 960, the answer key); Build Flavors (beta has the scenes; a store archive has no `assets/simulation`; the iPhone needs the beta scheme).
- `docs/thrower/Architecture/Data Flow.md`: a fourth frame source; new sections The Calibration Knife and Simulation Mode: a Scene as a Camera, and the Cues.
- `docs/thrower/Operations/Mac Handoff.md`: header, **Build 17** section (what changed, build steps, What to Test, checks), Build 16's Skip wording, Build 15's "no new assets" and beta/store archive lines.
- `docs/thrower/Operations/Device Test Plan.md`: **SM0–SM11** (new section); CK0 note, CK2, CK3, CK4, CK6, CK7 rewritten for no Skip, **CK8** new; FL0, FL1 and FL2 for `assets/simulation`.
- `docs/thrower/requirements/Requirements Index.md`: Calibration Knife and Simulation Mode lines.
- `tool/web_docs/content.py` and the generated `docs/web/` pages (new components `simulated-camera`, `session-cues`, `knife-calibration`; new flows `calibration-knife`, `simulation-quick-draw`; frame sources, providers and live Quick draw updated).
- `CLAUDE.md` and `docs/working-with-nigel.md`: In progress lines.

**Files created**
- `docs/thrower/requirements/Basic Setup/Calibration Knife.md`, `docs/thrower/requirements/Simulation Mode.md`.

**Notes (drift items)**
- `lib/ui/instructions.dart` has no mention of Simulation (Setup → Camera, the scene list, the answer key) for testers; to add in code.
- `lib/camera/simulated_camera.dart` has uncommitted changes (a walk-up delay `knifeWalkUp`, a play-every-frame mode), and `test/game/simulated_quick_draw_test.dart` is untracked: both documented as "to come"; update the Glossary, SM3 and the Scene Format when they are committed.
- The live Quick draw doesn't save to History, so Task 5's History marking moved to Play in Simulation.
- Whether a kept calibration should survive an app restart, and the round (not session) for a light change, are open for Nigel.
- Several older pages still say Skip: `docs/thrower/stories/story-checkpoint-calibration-knife.md` (marked superseded) and any reset-plan tickets quoting it; not changed.
- Mac Handoff's header line still lists older builds by section number; build 17 is section `000000000000`.

### Doc Update: 2026-12-08 (Task 7, Docs Agent)

**Files updated**
- `docs/thrower/stories/story-checkpoint-simulation-mode.md`: Status, Task 7, Plan Changes Log, this log.
- `docs/thrower/requirements/Simulation Mode.md`: Play, History and Instructions built; scenes 6 × 4 suns, about 77 MB; open questions.
- `docs/thrower/Architecture/Glossary.md`: `SimulatedCamera` (round parts, `play`, `roundGap`, walk-up, every-frame), `SimulationKind` and round scenes, `SessionCues` (`play`), Simulation mode, scenes, answer key, session cue.
- `docs/thrower/Architecture/Design Decisions.md`: Simulation Mode (sizes, `play` cue, Play decision, History, older builds drop `simulation`); beta APK size; the shadow-aware entry-point prototype note (labelled, not app architecture).
- `docs/thrower/Architecture/Data Flow.md`: Play rounds flow.
- `docs/thrower/Operations/Device Test Plan.md`: SP0–SP5; SM0 and FL0 wording.
- `docs/thrower/Troubleshooting/Known Issues.md`: beta APK size and Google Play's limit.
- `docs/thrower/stories/simulation-mode/Scene Format.md`: size note clarified (it already had the round scenes).
- `tool/web_docs/content.py` and the generated `docs/web/` pages.

**Notes (drift items)**
- The Task 6 log's drift items ("Instructions don't mention Simulation", walk-up and every-frame modes "to come") are now resolved.
- The APK size of 200–230 MB is an estimate, not yet measured.
- `CLAUDE.md` and `docs/working-with-nigel.md` still say Task 7 is not built; not touched in this pass.
