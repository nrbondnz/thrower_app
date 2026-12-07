import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/camera/recorded_camera.dart';
import 'package:thrower_app/camera/simulated_camera.dart';
import 'package:thrower_app/camera/simulated_scene.dart';
import 'package:thrower_app/camera/target_camera.dart';
import 'package:thrower_app/game/session_cues.dart';
import 'package:thrower_app/providers.dart';
import 'package:thrower_app/scoring/game_session.dart';
import 'package:thrower_app/scoring/match.dart';
import 'package:thrower_app/scoring/target_model.dart';
import 'package:thrower_app/ui/home_screen.dart';
import 'package:thrower_app/ui/play_screen.dart';
import 'package:thrower_app/ui/play_setup_screen.dart';
import 'package:thrower_app/ui/simulation_scene_picker.dart';
import 'package:thrower_app/ui/two_target_play_screen.dart';

import '../game/start_signal_test.dart' show FakeSignalSounds;
import '../history/memory_game_history.dart';
import '../settings/player_names_test.dart' show MemoryPlayerNamesStore;

/// The real scenes' files, read from disk as the app reads its assets.
Future<Uint8List> readFromDisk(String path) => File('assets/simulation/$path').readAsBytes();

final index = SimulationIndex.parse(File('assets/simulation/index.json').readAsStringSync());

SimulationSceneInfo info(String id) => index.scenes.firstWhere((s) => s.id == id);

/// Simulation-mode story, Task 7: Play and two-target Play in Simulation:
/// the scene list for the setup chosen, Play's camera playing the round
/// scene on the session's cues, and the answer key on Play.
void main() {
  group('Play setup in Simulation', () {
    late ProviderContainer c;

    Future<void> pumpSetup(WidgetTester tester, {CameraChoice choice = CameraChoice.simulation}) async {
      tester.view.physicalSize = const Size(1080, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      c = ProviderContainer(overrides: [
        // Play's camera never starts in a test: what opens is checked here.
        cameraProvider.overrideWith((ref) => Completer<TargetCamera>().future),
        playerNamesStoreProvider.overrideWithValue(MemoryPlayerNamesStore(const [])),
        testToolsProvider.overrideWithValue(true),
        simulationIndexProvider.overrideWith((ref) async => index),
      ]);
      addTearDown(c.dispose);
      await c.read(simulationIndexProvider.future);
      c.read(cameraChoiceProvider.notifier).choose(choice);
      await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: PlaySetupScreen())));
    }

    Future<void> start(WidgetTester tester) async {
      await tester.scrollUntilVisible(find.byKey(const Key('playStart')), 100, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const Key('playStart')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    for (final (players, targets, id, others) in [
      ('1', null, 'solo', ['turns', 'two-boards', 'clear-winner']),
      ('2', '1', 'turns', ['solo', 'two-boards', 'clear-winner']),
      ('2', '2', 'two-boards', ['solo', 'turns', 'clear-winner']),
    ]) {
      testWidgets('$players player(s)${targets == null ? '' : ', $targets target(s)'}: only the $id scene is listed',
          (tester) async {
        await pumpSetup(tester);
        if (players == '2') {
          await tester.tap(find.text('2 players'));
          await tester.pump();
        }
        if (targets == '2') {
          await tester.tap(find.text('2 targets'));
          await tester.pump();
        }
        await start(tester);
        expect(find.byType(SimulationScenePicker), findsOneWidget);
        expect(find.byKey(Key('scene-$id')), findsOneWidget);
        for (final o in others) {
          expect(find.byKey(Key('scene-$o')), findsNothing, reason: '$o is for another setup');
        }
        await tester.tap(find.byKey(Key('scene-$id')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(id == 'two-boards' ? TwoTargetPlayScreen : PlayScreen), findsOneWidget);
        expect(c.read(simulationPlayProvider)?.info.id, id);
      });
    }

    testWidgets('Back from the scenes opens nothing', (tester) async {
      await pumpSetup(tester);
      await start(tester);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(PlayScreen), findsNothing);
      expect(find.byType(PlaySetupScreen), findsOneWidget);
    });

    testWidgets('Ranked is not offered in Simulation', (tester) async {
      await pumpSetup(tester);
      expect(find.byKey(const Key('playGame-ranked')), findsNothing);
      expect(find.byKey(const Key('playGame-scoring')), findsOneWidget);
    });

    testWidgets('Real: straight to Play, no scenes', (tester) async {
      await pumpSetup(tester, choice: CameraChoice.real);
      await start(tester);
      expect(find.byType(SimulationScenePicker), findsNothing);
      expect(find.byType(PlayScreen), findsOneWidget);
      expect(c.read(simulationPlayProvider), isNull);
    });
  });

  testWidgets("Home → Quick draw lists only Quick draw's scenes", (tester) async {
    final c = ProviderContainer(overrides: [
      gameHistoryProvider.overrideWithValue(MemoryGameHistory()),
      playerNamesStoreProvider.overrideWithValue(MemoryPlayerNamesStore(const [])),
      testToolsProvider.overrideWithValue(true),
      simulationIndexProvider.overrideWith((ref) async => index),
      liveQuickDrawCameraProvider.overrideWith((ref) => Completer<TargetCamera>().future),
      signalSoundsProvider.overrideWith((ref) => FakeSignalSounds()),
    ]);
    addTearDown(c.dispose);
    await c.read(simulationIndexProvider.future);
    c.read(cameraChoiceProvider.notifier).choose(CameraChoice.simulation);
    await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: HomeScreen())));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('homeQuickDraw')), 100);
    await tester.tap(find.byKey(const Key('homeQuickDraw')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    for (final id in ['clear-winner', 'same-frame', 'bounce-out']) {
      expect(find.byKey(Key('scene-$id')), findsOneWidget);
    }
    for (final id in ['solo', 'turns', 'two-boards']) {
      expect(find.byKey(Key('scene-$id')), findsNothing);
    }
  });

  group("Play's camera in Simulation", () {
    late ProviderContainer c;

    setUp(() async {
      c = ProviderContainer(overrides: [
        testToolsProvider.overrideWithValue(true),
        simulationFilesProvider.overrideWithValue(readFromDisk),
        simulationDecoderProvider.overrideWithValue(decodeFramePureDart),
      ]);
      await c.read(simulationIndexProvider.future);
      c.read(cameraChoiceProvider.notifier).choose(CameraChoice.simulation);
    });
    tearDown(() => c.dispose());

    Future<TargetCamera> open() {
      c.listen(cameraProvider, (_, _) {});
      return c.read(cameraProvider.future);
    }

    test('is the chosen round scene, each choice in the next sun', () async {
      c.read(simulationPlayProvider.notifier).choose(info('turns'));
      final camera = await open() as SimulatedCamera;
      expect((camera.scene.id, camera.scene.sun), ('turns', 'morning'));
      c.read(simulationPlayProvider.notifier).choose(info('turns'));
      final next = await c.read(cameraProvider.future) as SimulatedCamera;
      expect(next.scene.sun, 'midday');
      expect(c.read(playAnswerKeyProvider)?.id, 'turns');
    });

    test('before a scene is chosen (Setup → Calibrate): the one-player scene', () async {
      final camera = await open() as SimulatedCamera;
      expect(camera.scene.id, 'solo');
    });

    test('plays its rounds on the play cue, and back to the empty board on reset', () async {
      c.read(simulationPlayProvider.notifier).choose(info('solo'));
      final camera = await open() as SimulatedCamera;
      final cues = c.read(sessionCuesProvider);
      cues.publish(SessionCue.play);
      expect(camera.part.value, ScenePart.round);
      cues.publish(SessionCue.reset);
      expect((camera.part.value, camera.round), (ScenePart.still, 0));
    });

    test('a Live test recording is played in its place', () async {
      c.read(simulationPlayProvider.notifier).choose(info('solo'));
      c.read(recordingChoiceProvider.notifier).use(liveTestRecordings.first);
      expect(c.read(simulationPlayProvider), isNotNull);
      c.listen(cameraProvider, (_, _) {});
      // The recording's asset isn't bundled in a test: that it is what's
      // loaded is the point.
      await expectLater(c.read(cameraProvider.future), throwsA(predicate((e) => '$e'.contains('assets/live/'))));
      expect(c.read(playAnswerKeyProvider), isNull);
    });
  });

  group('the answer key on Play', () {
    final solo = SimulatedScene.parse(File('assets/simulation/solo/morning/scene.json').readAsStringSync());

    Future<void> show(WidgetTester tester, Match match, SimulatedScene? key) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [playAnswerKeyProvider.overrideWithValue(key)],
        child: MaterialApp(home: Scaffold(body: AnswerKeyLines(match: match))),
      ));
    }

    Match thrown(List<List<int>> rounds) {
      var m = Match(PlayMode.solo, rules: const GameSession(maxRounds: 9));
      for (final r in rounds) {
        for (final s in r) {
          m = s == 0 ? m.bounceOut() : m.stuck(s, const TargetPoint(0.1, 0));
        }
        m = m.boardVisited();
      }
      return m;
    }

    testWidgets('a line for each round completed, with a tick or a cross', (tester) async {
      await show(
          tester,
          thrown([
            [3, 5, 2],
            [4, 1, 1],
          ]),
          solo);
      expect(find.text('Answer key, round 1: 3 · 5 · 2 ✓'), findsOneWidget);
      expect(find.text('Answer key, round 2: 4 · 0 · 1 ✗ (scored 4 · 1 · 1)'), findsOneWidget);
      expect(find.byKey(const Key('playAnswerKey-2')), findsNothing);
    });

    testWidgets('nothing on a real camera', (tester) async {
      await show(
          tester,
          thrown([
            [3, 5, 2],
          ]),
          null);
      expect(find.textContaining('Answer key'), findsNothing);
    });
  });
}
