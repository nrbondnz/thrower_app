---
tags: [requirement, across-the-app, testing]
status: partly-built
---

# Simulation Mode

Part of [[Requirements Index]] → Across the App. **Status:** 🟡 Partly built (Quick draw and Play built 2026-12-07; device checks SM0–SM11 and SP0–SP5 to come)

## What's Wanted
- **A tester with no board and no mount can run the app's whole flow** (Nigel, 2026-12-07: "it wants me to have a target or two and a sturdy camera position, I dont have that"). Only Mark has boards.
- **Setup → Camera: Real / Simulation, in test builds only.** The store build is always Real; Live test stays as it is, for filmed clips.
- **Quick draw first:** pick a scene (Clear winner, Same frame, Bounce-out), tap and lock both boards, do the calibration knife (a simulated hand puts a knife into each bull and takes it out), press Start; two simulated throwers throw on the start signal. The result is shown next to the scene's **answer key**, with a tick or a cross.
- **The sun:** four positions (morning, midday, afternoon, overcast), taken in turn each time Quick draw is opened; fixed within one calibration.
- **Play too (Task 7):** Play with 1 player, 2 players on one target (turns) and two targets runs on round scenes: the knives arrive and are collected, and each completed round is shown against the scene's answer key ("Answer key, round 1: 3 · 5 · 2 ✓"). Ranked isn't offered in Simulation.
- **History:** sessions played in Simulation are marked **Simulation: <scene> · <sun>**, left out of stats and Home, and never posted.
- **Honest about what it proves:** the scenes test the flow and the camera pipeline on rendered footage; they are trusted for scoring only once a twin matches real footage (reset plan).

## What Exists Today
- **`SimulatedCamera`** (`lib/camera/simulated_camera.dart`), **`SimulatedScene`** / **`SimulationIndex`** (`lib/camera/simulated_scene.dart`): the scene's parts as a camera, and its answer key.
- **`SessionCues`** (`lib/game/session_cues.dart`) and `followCues` (`lib/providers.dart`): the screens publish, the pretend camera follows.
- **Setup → Camera**, **`SimulationScenePicker`**, **`openLiveQuickDraw`**, **`SimulatedPreview`**; `cameraChoiceProvider`, `simulationOnProvider`, `simulationIndexProvider`, `sunTurnsProvider`.
- **`lib/game/answer_key.dart`**: the Quick draw key on `QuickDrawResultPanel`, and `checkRounds` / `roundCheckText` for Play's rounds; `playAnswerKeyProvider`.
- **Play:** `simulationPlayProvider` (the round scene and its sun, chosen before Play opens), `cameraProvider` giving a `SimulatedCamera` in Simulation (a Live test recording still wins); Play and two-target Play publish the `play` and `reset` cues.
- **History:** `GameRecord.simulation`, `GameRecord.practice`, `NotPostable.simulation`.
- **Instructions:** a test-builds-only "Simulation (test builds)" section (`lib/ui/instructions.dart`).
- **Scenes:** `assets/simulation/` (6 scenes × 4 suns: 3 Quick draw at 540 × 960, 30 fps, 39.1 MB; 3 round scenes, about 41 MB; about 77 MB in all), beta flavor only; format [[Scene Format]]; rendered by the PC simulator (`prototype/simulator`, no shared code).
- **Stories:** [[story-checkpoint-simulation-mode]] Tasks 1–5 and 7 built, Task 6 (docs, device checks) in progress.
- **Decisions:** [[Design Decisions]] → Simulation Mode.
- **Tests:** `test/camera/simulated_camera_test.dart`, `test/camera/simulated_scene_test.dart`, `test/game/session_cues_test.dart`, `test/game/answer_key_test.dart`, `test/ui/simulation_mode_test.dart` (a synthetic fixture), and `test/game/simulated_quick_draw_test.dart` (each scene against its answer key), and `test/game/simulated_play_test.dart` (all 12 round scenes through Play's pipeline against the key; each skipped for now, with its reason: they are findings, see [[15-play-simulation-findings]]).
- **Device checks:** SM0–SM11 in [[Device Test Plan]].

## Open Questions
- **History:** the live Quick draw saves nothing to History; only Play sessions are marked.
- **App size:** the beta APK is about 200–230 MB with the scenes ([[Known Issues]]).
- **Round scenes today:** none of the 12 passes Play's pipeline against the key yet (knife not seen in 6, entries a ring out, missed board visits); a finding, not a fix ([[15-play-simulation-findings]]).
- **Built:** a walk-up delay before the knife goes in; a play-every-frame test mode.
- **iPhone:** Simulation reaches the iPhone only once the Mac has the beta scheme ([[Mac Handoff]]).
- **Frame rate:** 30 fps, not the 60 of the real Quick draw clip, for a 39 MB download; whether that is enough for the Quick draw's frame-timed results is what the answer-key ticks will show.
