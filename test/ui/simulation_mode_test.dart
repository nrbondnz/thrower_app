import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/camera/recorded_camera.dart';
import 'package:thrower_app/camera/simulated_camera.dart';
import 'package:thrower_app/camera/simulated_scene.dart';
import 'package:thrower_app/camera/target_camera.dart';
import 'package:thrower_app/game/session_cues.dart';
import 'package:thrower_app/providers.dart';
import 'package:thrower_app/ui/camera_view.dart';
import 'package:thrower_app/ui/home_screen.dart';
import 'package:thrower_app/ui/live_quick_draw_screen.dart';
import 'package:thrower_app/ui/setup_screen.dart';
import 'package:thrower_app/ui/simulated_preview.dart';
import 'package:thrower_app/ui/simulation_scene_picker.dart';

import '../camera/simulated_camera_test.dart' show fixtureParts, fixtureScene, readFixture;
import '../fixtures/simulation/make_fixture.dart' show indexJson;
import '../game/start_signal_test.dart' show FakeSignalSounds;
import '../history/memory_game_history.dart';
import '../settings/appearance_test.dart' show MemoryAppearanceStore;
import '../settings/player_names_test.dart' show MemoryPlayerNamesStore;

/// Simulation-mode story, Task 4: Setup → Simulation / Real (test builds
/// with the scenes only), the scene list before the live Quick draw, and
/// its camera playing the chosen scene on the session's cues.
void main() {
  final index = SimulationIndex.parse(indexJson());

  group('Simulation is on', () {
    for (final (tools, scenes, choice, on) in [
      (true, true, CameraChoice.simulation, true),
      (true, true, CameraChoice.real, false),
      (false, true, CameraChoice.simulation, false), // a store build is always Real
      (true, false, CameraChoice.simulation, false), // a build without the scenes
    ]) {
      test('${on ? 'only' : 'not'} with test tools $tools, scenes $scenes, $choice', () async {
        final c = ProviderContainer(overrides: [
          testToolsProvider.overrideWithValue(tools),
          simulationIndexProvider.overrideWith((ref) async => scenes ? index : null),
        ]);
        addTearDown(c.dispose);
        await c.read(simulationIndexProvider.future);
        c.read(cameraChoiceProvider.notifier).choose(choice);
        expect(c.read(simulationOnProvider), on);
      });
    }
  });

  test('the scenes are read from index.json; none when it is missing', () async {
    Future<SimulationIndex?> read(SceneFileReader files) async {
      final c = ProviderContainer(overrides: [simulationFilesProvider.overrideWithValue(files)]);
      addTearDown(c.dispose);
      return c.read(simulationIndexProvider.future);
    }

    expect((await read(readFixture))!.scenes.single.name, 'Clear winner');
    expect(await read((path) async => throw StateError('no asset $path')), isNull);
  });

  group('the live Quick draw camera in Simulation', () {
    late ProviderContainer c;

    setUp(() async {
      c = ProviderContainer(overrides: [
        testToolsProvider.overrideWithValue(true),
        simulationFilesProvider.overrideWithValue(readFixture),
        simulationDecoderProvider.overrideWithValue(decodeFramePureDart),
      ]);
      await c.read(simulationIndexProvider.future);
      c.read(cameraChoiceProvider.notifier).choose(CameraChoice.simulation);
      c.read(simulationSceneProvider.notifier).choose(index.scenes.single);
    });
    tearDown(() => c.dispose());

    Future<TargetCamera> open() {
      c.listen(liveQuickDrawCameraProvider, (_, _) {});
      return c.read(liveQuickDrawCameraProvider.future);
    }

    test('is the chosen scene, played as a camera', () async {
      final camera = await open();
      expect(camera, isA<SimulatedCamera>());
      expect((camera as SimulatedCamera).scene.id, 'clear-winner');
    });

    test('takes the sun positions in turn, each time it opens', () async {
      final suns = <String>[];
      for (var i = 0; i < 3; i++) {
        suns.add(((await open()) as SimulatedCamera).scene.sun);
        c.invalidate(liveQuickDrawCameraProvider);
      }
      expect(suns, ['morning', 'midday', 'morning']);
    });

    test('follows the session\'s cues', () async {
      final camera = (await open()) as SimulatedCamera;
      final cues = c.read(sessionCuesProvider);
      cues.publish(SessionCue.placeKnife);
      expect(camera.part.value, ScenePart.still, reason: 'knife_in only starts after the walk-up');
      cues.publish(SessionCue.go);
      expect(camera.part.value, ScenePart.throwing);
      cues.publish(SessionCue.reset);
      expect(camera.part.value, ScenePart.still);
    });

    test('stops following them once released', () async {
      final camera = (await open()) as SimulatedCamera;
      c.invalidate(liveQuickDrawCameraProvider);
      await open(); // the next camera
      c.read(sessionCuesProvider).publish(SessionCue.go);
      expect(camera.part.value, ScenePart.still);
    });
  });

  testWidgets('the camera view shows a simulated scene, marked as one', (tester) async {
    final camera = SimulatedCamera(fixtureParts(),
        scene: fixtureScene, name: 'Clear winner', autoTick: false, decoder: decodeFramePureDart);
    addTearDown(camera.dispose);
    final provider = FutureProvider.autoDispose<TargetCamera>((ref) async => camera);
    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: CameraView(camera: provider))));
    await tester.pump();
    expect(find.byType(SimulatedPreview), findsOneWidget);
    expect(find.text('Simulation · Clear winner · morning'), findsOneWidget);
  });

  group('Setup → Simulation / Real', () {
    Future<ProviderContainer> pumpSetup(WidgetTester tester, {required bool tools, required bool scenes}) async {
      final c = ProviderContainer(overrides: [
        gameHistoryProvider.overrideWithValue(MemoryGameHistory()),
        appearanceStoreProvider.overrideWithValue(MemoryAppearanceStore()),
        liveRecordingsProvider.overrideWith((ref) async => true),
        testToolsProvider.overrideWithValue(tools),
        simulationIndexProvider.overrideWith((ref) async => scenes ? index : null),
      ]);
      addTearDown(c.dispose);
      // Tall enough for the whole of Setup to be built.
      tester.view
        ..physicalSize = const Size(800, 3000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: SetupScreen())));
      await tester.pumpAndSettle();
      return c;
    }

    testWidgets('in a test build with the scenes: Real at first, and Simulation can be chosen', (tester) async {
      final c = await pumpSetup(tester, tools: true, scenes: true);
      expect(find.byKey(const Key('setupSimulation')), findsOneWidget);
      expect(c.read(cameraChoiceProvider), CameraChoice.real);
      await tester.tap(find.text('Simulation'));
      await tester.pumpAndSettle();
      expect(c.read(cameraChoiceProvider), CameraChoice.simulation);
    });

    testWidgets('hidden in a store build', (tester) async {
      await pumpSetup(tester, tools: false, scenes: true);
      expect(find.byKey(const Key('setupTestTarget')), findsNothing);
      expect(find.byKey(const Key('setupSimulation')), findsNothing);
    });

    testWidgets('hidden in a test build without the scenes', (tester) async {
      await pumpSetup(tester, tools: true, scenes: false);
      expect(find.byKey(const Key('setupTestTarget')), findsOneWidget, reason: 'the tools are built, so Setup is all there');
      expect(find.byKey(const Key('setupSimulation')), findsNothing);
    });
  });

  group('Home → Quick draw', () {
    Future<ProviderContainer> pumpHome(WidgetTester tester, CameraChoice choice) async {
      final c = ProviderContainer(overrides: [
        gameHistoryProvider.overrideWithValue(MemoryGameHistory()),
        playerNamesStoreProvider.overrideWithValue(MemoryPlayerNamesStore(const [])),
        testToolsProvider.overrideWithValue(true),
        simulationIndexProvider.overrideWith((ref) async => index),
        quickDrawLightCheckProvider.overrideWithValue(false),
        // The camera never starts in a test: what opens is checked here.
        liveQuickDrawCameraProvider.overrideWith((ref) => Completer<TargetCamera>().future),
        signalSoundsProvider.overrideWith((ref) => FakeSignalSounds()),
      ]);
      addTearDown(c.dispose);
      await c.read(simulationIndexProvider.future);
      c.read(cameraChoiceProvider.notifier).choose(choice);
      await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: HomeScreen())));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const Key('homeQuickDraw')), 100);
      await tester.tap(find.byKey(const Key('homeQuickDraw')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      return c;
    }

    testWidgets('in Simulation: the scenes first, and the one chosen is played', (tester) async {
      final c = await pumpHome(tester, CameraChoice.simulation);
      expect(find.byType(SimulationScenePicker), findsOneWidget);
      expect(find.text('Clear winner'), findsOneWidget);
      expect(find.text('Player 2 is clearly first'), findsOneWidget);
      await tester.tap(find.text('Clear winner'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LiveQuickDrawScreen), findsOneWidget);
      expect(c.read(simulationSceneProvider)?.id, 'clear-winner');
    });

    testWidgets('in Simulation, Back from the scenes opens nothing', (tester) async {
      await pumpHome(tester, CameraChoice.simulation);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LiveQuickDrawScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('Real: straight to Quick draw, no scenes', (tester) async {
      await pumpHome(tester, CameraChoice.real);
      expect(find.byType(SimulationScenePicker), findsNothing);
      expect(find.byType(LiveQuickDrawScreen), findsOneWidget);
    });
  });
}
