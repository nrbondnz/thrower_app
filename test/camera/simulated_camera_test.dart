import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/camera/camera_frame.dart';
import 'package:thrower_app/camera/frame_pack.dart';
import 'package:thrower_app/camera/recorded_camera.dart';
import 'package:thrower_app/camera/simulated_camera.dart';
import 'package:thrower_app/camera/simulated_scene.dart';
import 'package:thrower_app/vision/frame_to_rgb.dart';

import '../fixtures/simulation/make_fixture.dart';

/// Reads the committed simulation fixture from disk
/// (`test/fixtures/simulation/`), as the app reads its assets.
Future<Uint8List> readFixture(String path) => File('test/fixtures/simulation/$path').readAsBytes();

/// The fixture's scene, built in memory, with every part's frames as in
/// [partGreys] unless [greys] says otherwise.
Map<ScenePart, FramePack> fixtureParts({Map<String, List<int>> greys = const {}}) => {
      for (final p in ScenePart.values) p: FramePack.parse(partPack(greys[p.file] ?? partGreys[p.file]!)),
    };

final fixtureScene = SimulatedScene.parse(sceneJson('morning'));

/// Simulation-mode story, Task 4: the pretend camera plays a scene's parts
/// on cue (docs/thrower/stories/simulation-mode/Scene Format.md).
void main() {
  late Duration now;
  late SimulatedCamera camera;
  late List<CameraFrame> delivered;

  setUp(() async {
    now = Duration.zero;
    camera = SimulatedCamera(fixtureParts(),
        scene: fixtureScene, clock: () => now, autoTick: false, decoder: decodeFramePureDart);
    delivered = [];
    camera.frames().listen(delivered.add);
    await pumpEventQueue(); // The first frame is decoded and delivered.
  });
  tearDown(() => camera.dispose());

  int greyOf(CameraFrame f) => frameToRgb(f, rotation: 0)!.red(4, 3);

  /// Moves the clock to [ms], lets the frame for it decode, then ticks again
  /// so it's delivered.
  Future<void> at(int ms) async {
    now = Duration(milliseconds: ms);
    camera.tick();
    await pumpEventQueue();
    camera.tick();
    await pumpEventQueue();
  }

  /// Plays from the clock's time to [toMs], a tick every 100 ms (one frame).
  Future<void> playTo(int toMs) async {
    for (var t = now.inMilliseconds + 100; t <= toMs; t += 100) {
      await at(t);
    }
  }

  /// The grey levels delivered, each rounded to the nearest of the fixture's.
  List<int> greys() {
    final all = partGreys.values.expand((g) => g).toList();
    return [
      for (final f in delivered)
        all.reduce((a, b) => (greyOf(f) - a).abs() <= (greyOf(f) - b).abs() ? a : b),
    ];
  }

  test('opens on the empty boards, and loops them until a cue', () async {
    await playTo(500);
    expect(greys(), [20, 30, 20, 30, 20, 30], reason: 'still.tfrm (20, 30) looping, a frame every 100 ms');
    expect(camera.part.value, ScenePart.still);
  });

  test('knife in: plays knife_in once, then loops knife_held', () async {
    await at(100); // still, frame 1
    camera.placeKnife();
    await pumpEventQueue();
    await playTo(800);
    expect(greys(), [20, 30, 50, 60, 70, 100, 110, 100, 110, 100]);
    expect(camera.part.value, ScenePart.knifeHeld);
  });

  test('knife out: plays knife_out once, then loops still', () async {
    camera.placeKnife();
    await pumpEventQueue();
    await playTo(400); // knife_in done at 300 ms
    camera.removeKnife();
    await pumpEventQueue();
    await playTo(1000);
    expect(greys().skip(1), [50, 60, 70, 100, 110, 130, 140, 150, 20, 30, 20, 30]);
    expect(camera.part.value, ScenePart.still);
  });

  test('a knife out asked for during knife_in waits for it to finish', () async {
    camera.placeKnife();
    await pumpEventQueue();
    await at(100);
    camera.removeKnife(); // mid knife_in
    await pumpEventQueue();
    expect(camera.part.value, ScenePart.knifeIn);
    await playTo(900);
    expect(greys().skip(1), [50, 60, 70, 130, 140, 150, 20, 30, 20, 30],
        reason: 'knife_in to its end, then straight into knife_out (knife_held never shows)');
  });

  test('a cue that doesn\'t fit the part is ignored', () async {
    camera.removeKnife(); // no knife in
    await pumpEventQueue();
    await playTo(300);
    expect(camera.part.value, ScenePart.still);
    expect(greys(), [20, 30, 20, 30]);
  });

  test('go acts at once, even mid-part: throwing from its first frame, then end loops', () async {
    camera.placeKnife();
    await pumpEventQueue();
    await at(100); // knife_in, frame 1
    camera.go();
    await pumpEventQueue();
    expect(camera.part.value, ScenePart.throwing);
    await playTo(700);
    expect(greys().skip(1), [50, 60, 170, 180, 190, 230, 240, 230, 240]);
    expect(camera.part.value, ScenePart.end);
  });

  test('reset acts at once: back to looping still, forgetting a waiting cue', () async {
    camera.go();
    await pumpEventQueue();
    await at(100);
    camera.reset();
    await pumpEventQueue();
    await playTo(500);
    expect(greys().skip(1), [170, 180, 20, 30, 20, 30, 20]);
    expect(camera.part.value, ScenePart.still);
  });

  test('frames are stamped with their moment in the scene: go plus 100 ms a frame', () async {
    now = const Duration(milliseconds: 1234);
    camera.go();
    await pumpEventQueue();
    final first = delivered.length - 1;
    await playTo(1534);
    final stamps = delivered.skip(first).map((f) => f.timestamp.inMilliseconds).toList();
    expect(stamps, [1234, 1334, 1434, 1534]);
  });

  test('the clock and the frame stamps only move forward, across every part', () async {
    final clock = <Duration>[];
    Future<void> step(int ms) async {
      await at(ms);
      clock.add(camera.now);
    }

    for (var t = 0; t <= 400; t += 50) {
      await step(t);
    }
    camera.placeKnife();
    for (var t = 450; t <= 900; t += 50) {
      await step(t);
    }
    camera.removeKnife();
    for (var t = 950; t <= 1500; t += 50) {
      await step(t);
    }
    camera.go();
    for (var t = 1550; t <= 2200; t += 50) {
      await step(t);
    }
    camera.reset();
    await step(2300);
    final stamps = delivered.map((f) => f.timestamp).toList();
    for (var i = 1; i < stamps.length; i++) {
      expect(stamps[i] >= stamps[i - 1], isTrue, reason: 'frame $i at ${stamps[i]} after ${stamps[i - 1]}');
    }
    for (var i = 1; i < clock.length; i++) {
      expect(clock[i] >= clock[i - 1], isTrue);
    }
    expect(greys().toSet(), containsAll([20, 50, 100, 130, 170, 230]), reason: 'every part was seen');
  });

  test('each frame of the scene is delivered once, however often it ticks', () async {
    for (final t in [10, 20, 30, 40]) {
      await at(t); // all frame 0
    }
    expect(delivered, hasLength(1));
  });

  test('is a camera that does not zoom, already upright, with JPEG noise allowed for', () {
    expect(camera.uprightRotation, 0);
    expect(camera.maxZoom, 1);
    expect(camera.minChange, 20);
    expect((camera.width, camera.height, camera.fps), (fixtureWidth, fixtureHeight, fixtureFps));
  });

  test('parts of different sizes or frame rates are refused', () {
    final parts = fixtureParts()..[ScenePart.end] = FramePack.parse(partPack([230], fps: 30));
    expect(() => SimulatedCamera(parts, scene: fixtureScene, autoTick: false, decoder: decodeFramePureDart),
        throwsFormatException);
  });

  test('a missing part is refused', () {
    final parts = fixtureParts()..remove(ScenePart.knifeOut);
    expect(() => SimulatedCamera(parts, scene: fixtureScene, autoTick: false, decoder: decodeFramePureDart),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('knife_out.tfrm'))));
  });

  group('load', () {
    test('reads the scene and every part from <scene>/<sun>/', () async {
      final asked = <String>[];
      final index = SimulationIndex.parse(String.fromCharCodes(await readFixture('index.json')));
      final loaded = await SimulatedCamera.load(index.scenes.single, 'midday', decoder: decodeFramePureDart,
          read: (path) {
        asked.add(path);
        return readFixture(path);
      });
      addTearDown(loaded.dispose);
      expect(loaded.scene.sun, 'midday');
      expect(loaded.name, 'Clear winner');
      expect(loaded.fps, fixtureFps);
      expect(asked, containsAll(['clear-winner/midday/scene.json', 'clear-winner/midday/throwing.tfrm']));
      expect(asked, hasLength(ScenePart.values.length + 1));
    });
  });
}
