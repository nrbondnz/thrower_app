import 'dart:convert';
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
      for (final p in ScenePart.quickDraw) p: FramePack.parse(partPack(greys[p.file] ?? partGreys[p.file]!)),
    };

/// A round scene's rounds (Task 7): each 3 frames, greys well apart from
/// [partGreys].
const roundGreys = [
  [160, 165, 170],
  [195, 200, 205],
];

/// A round scene in memory: [partGreys]' parts but `throwing`, and
/// [roundGreys]' rounds.
SimulatedScene roundScene() => SimulatedScene.parse(jsonEncode({
      'version': 1,
      'id': 'solo',
      'kind': 'solo',
      'sun': 'morning',
      'fps': fixtureFps,
      'width': fixtureWidth,
      'height': fixtureHeight,
      'players': 1,
      'throwsPerRound': 1,
      'boards': [
        {'player': 0, 'centre': [4.0, 3.0], 'outerRadii': [1.5, 1.2], 'angleDeg': 0.0},
      ],
      'calibration': [],
      'rounds': [
        for (final (i, g) in roundGreys.indexed)
          {
            'round': i + 1,
            'part': 'round_${i + 1}',
            'frames': g.length,
            'throws': [
              {'player': 0, 'board': 0, 'atMs': 100, 'stuck': true, 'score': 3 + i},
            ],
          },
      ],
    }));

Map<ScenePart, FramePack> roundSceneParts() => {
      for (final p in ScenePart.roundScene) p: FramePack.parse(partPack(partGreys[p.file]!)),
    };

List<FramePack> roundPacks() => [for (final g in roundGreys) FramePack.parse(partPack(g))];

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

  test('knife in: still loops for the walk-up, then knife_in plays once and knife_held loops', () async {
    await at(100); // still, frame 1
    camera.placeKnife();
    await pumpEventQueue();
    await playTo(1500);
    expect(camera.part.value, ScenePart.still, reason: 'the person is still walking to the board');
    expect(greys().toSet(), {20, 30});
    final mark = delivered.length;
    await playTo(2300);
    expect(greys().skip(mark), [50, 60, 70, 100, 110, 100, 110, 100], reason: 'knife_in starts 1.5 s after the cue');
    expect(camera.part.value, ScenePart.knifeHeld);
  });

  test('knife out: plays knife_out once, then loops still', () async {
    camera.placeKnife();
    await pumpEventQueue();
    await playTo(1900); // knife_in 1500-1700, held from 1800
    camera.removeKnife();
    await pumpEventQueue();
    await playTo(3300);
    expect(camera.part.value, ScenePart.knifeHeld, reason: 'the person is still walking to the knife');
    final mark = delivered.length;
    await playTo(4200);
    expect(greys().skip(mark), [130, 140, 150, 20, 30, 20, 30, 20, 30]);
    expect(camera.part.value, ScenePart.still);
  });

  test('a knife out asked for during knife_in waits for it to finish', () async {
    camera.placeKnife();
    await pumpEventQueue();
    await playTo(1600);
    camera.removeKnife(); // mid knife_in (1500-1700)
    await pumpEventQueue();
    expect(camera.part.value, ScenePart.knifeIn);
    final mark = delivered.length;
    await playTo(3500);
    final seen = greys().skip(mark).toList();
    expect(seen.first, 70, reason: 'knife_in plays to its end');
    expect(seen.contains(100), isTrue, reason: 'knife_held shows while the person walks to the knife');
    expect(seen.skip(seen.length - 3), [130, 140, 150], reason: 'then knife_out, 1.5 s after knife_in ended');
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
    await playTo(1600); // knife_in, frame 1
    camera.go();
    await pumpEventQueue();
    expect(camera.part.value, ScenePart.throwing);
    final mark = delivered.length;
    await playTo(2200);
    expect(greys().skip(mark - 1), [170, 180, 190, 230, 240, 230, 240]);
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
    for (var t = 450; t <= 2500; t += 50) {
      await step(t);
    }
    camera.removeKnife();
    for (var t = 2550; t <= 4500; t += 50) {
      await step(t);
    }
    camera.go();
    for (var t = 4550; t <= 5200; t += 50) {
      await step(t);
    }
    camera.reset();
    await step(5300);
    final stamps = delivered.map((f) => f.timestamp).toList();
    for (var i = 1; i < stamps.length; i++) {
      expect(stamps[i] >= stamps[i - 1], isTrue, reason: 'frame $i at ${stamps[i]} after ${stamps[i - 1]}');
    }
    for (var i = 1; i < clock.length; i++) {
      expect(clock[i] >= clock[i - 1], isTrue);
    }
    expect(greys().toSet(), containsAll([20, 50, 100, 130, 170, 230]), reason: 'every part was seen');
  });

  test('go cancels a knife cue still walking up', () async {
    camera.placeKnife();
    await pumpEventQueue();
    await playTo(700);
    camera.go();
    await pumpEventQueue();
    await playTo(2500);
    expect(greys().contains(50), isFalse, reason: 'knife_in never starts');
    expect(camera.part.value, ScenePart.end);
  });

  test('every-frame mode: no frame skipped, stamped exactly 1 / fps apart, however slow the decoder is', () async {
    final slow = SimulatedCamera(fixtureParts(),
        scene: fixtureScene,
        everyFrame: true,
        framePause: Duration.zero,
        decoder: (jpeg) => Future<DecodedFrame?>.delayed(const Duration(milliseconds: 30), () => decodeFramePureDart(jpeg)));
    addTearDown(slow.dispose);
    final got = <Duration>[];
    slow.frames().listen((f) => got.add(f.timestamp));
    while (slow.now < const Duration(milliseconds: 1000)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(got.take(10).map((d) => d.inMilliseconds), [for (var i = 0; i < 10; i++) i * 100],
        reason: 'every 100 ms, none missing');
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
      expect(asked, hasLength(ScenePart.quickDraw.length + 1));
    });
  });

  group('a round scene (Play, Task 7)', () {
    late SimulatedCamera rounds;
    late List<CameraFrame> got;

    setUp(() async {
      now = Duration.zero;
      rounds = SimulatedCamera(roundSceneParts(),
          rounds: roundPacks(), scene: roundScene(), clock: () => now, autoTick: false, decoder: decodeFramePureDart);
      got = [];
      rounds.frames().listen(got.add);
      await pumpEventQueue();
    });
    tearDown(() => rounds.dispose());

    Future<void> roundAt(int ms) async {
      now = Duration(milliseconds: ms);
      rounds.tick();
      await pumpEventQueue();
      rounds.tick();
      await pumpEventQueue();
    }

    Future<void> roundTo(int toMs) async {
      for (var t = now.inMilliseconds + 100; t <= toMs; t += 100) {
        await roundAt(t);
      }
    }

    /// The delivered greys, each the nearest of the fixture's.
    List<int> roundGreysGot() {
      final all = [...partGreys.values.expand((g) => g), ...roundGreys.expand((g) => g)];
      return [
        for (final f in got)
          all.reduce((a, b) => (greyOf(f) - a).abs() <= (greyOf(f) - b).abs() ? a : b),
      ];
    }

    test('loads with no throwing part', () {
      expect(rounds.part.value, ScenePart.still);
      expect(rounds.scene.rounds, hasLength(2));
    });

    test('play: round 1 at once, the round gap on the empty boards, round 2, then the end loops', () async {
      await roundAt(100);
      got.clear();
      rounds.play();
      await pumpEventQueue();
      await roundTo(400);
      expect(roundGreysGot(), [160, 165, 170, 20], reason: 'round_1 from its first frame, at once, then still');
      expect(rounds.part.value, ScenePart.still, reason: 'the gap after round 1');
      got.clear();
      // Round 1 ended at 400 ms; the gap runs to 3400 ms.
      await roundTo(3300);
      expect(rounds.part.value, ScenePart.still);
      expect(roundGreysGot().toSet(), {20, 30}, reason: 'the empty boards between the rounds');
      got.clear();
      await roundTo(3700);
      expect(roundGreysGot(), [195, 200, 205, 230], reason: 'round_2, after the round gap, then the end');
      await roundTo(3900);
      expect(rounds.part.value, ScenePart.end);
      expect(rounds.round, 2);
    });

    test('a play while the rounds are on, in the gap, or once the end loops is ignored', () async {
      rounds.play();
      await roundAt(100);
      rounds.play(); // during round 1
      await roundTo(1000);
      rounds.play(); // in the gap
      expect(rounds.part.value, ScenePart.still);
      expect(rounds.round, 1);
      await roundTo(3400);
      expect(rounds.part.value, ScenePart.round, reason: 'round 2 on time, not moved by the play in the gap');
      await roundTo(4000);
      expect(rounds.part.value, ScenePart.end);
      rounds.play();
      await roundAt(4100);
      expect(rounds.part.value, ScenePart.end);
    });

    test('reset: the empty boards at once, and the next play starts from round 1', () async {
      rounds.play();
      await roundTo(1000);
      expect(rounds.round, 1);
      rounds.reset();
      expect(rounds.part.value, ScenePart.still);
      expect(rounds.round, 0);
      await roundTo(5000);
      expect(rounds.part.value, ScenePart.still, reason: 'the gap was cancelled');
      got.clear();
      rounds.play();
      await pumpEventQueue();
      await roundTo(5300);
      expect(roundGreysGot(), [160, 165, 170, 20]);
    });

    test('a play during knife_out waits for the knife to be out', () async {
      rounds.placeKnife();
      await roundTo(1800); // walk-up 1500, knife_in 300 ms
      expect(rounds.part.value, ScenePart.knifeHeld);
      rounds.removeKnife();
      await roundTo(3400); // walk-up, then knife_out starts
      expect(rounds.part.value, ScenePart.knifeOut);
      rounds.play();
      await roundTo(3600);
      expect(rounds.part.value, ScenePart.round, reason: 'round 1 straight after knife_out');
    });

    test('a knife asked for in the gap: the rounds wait for the next play, which carries on at round 2', () async {
      rounds.play();
      await roundTo(500);
      rounds.placeKnife();
      await roundTo(5000);
      expect(rounds.part.value, ScenePart.knifeHeld, reason: 'the knife, not round 2');
      rounds.removeKnife();
      await roundTo(7000);
      expect(rounds.part.value, ScenePart.still);
      got.clear();
      rounds.play();
      await pumpEventQueue();
      await roundTo(7300);
      expect(roundGreysGot(), [195, 200, 205, 230], reason: 'round 2, then the end');
    });

    test('go does nothing in a round scene', () async {
      rounds.go();
      await roundAt(100);
      expect(rounds.part.value, ScenePart.still);
    });

    test('every-frame mode plays every frame of each round', () async {
      final every = SimulatedCamera(roundSceneParts(),
          rounds: roundPacks(), scene: roundScene(), everyFrame: true, framePause: Duration.zero, decoder: decodeFramePureDart);
      addTearDown(every.dispose);
      final levels = <int>[];
      every.frames().listen((f) => levels.add(greyOf(f)));
      every.play();
      while (every.part.value != ScenePart.end) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      final roundFrames = [
        for (final l in levels)
          ?roundGreys.expand((g) => g).where((g) => (g - l).abs() < 4).firstOrNull,
      ];
      // Round 1's first frame is the moment of the play (the empty boards,
      // already on show); every frame after it is delivered.
      expect(roundFrames, [165, 170, 195, 200, 205], reason: 'both rounds, none skipped');
    });

    test('a round scene with no rounds is refused', () {
      expect(
          () => SimulatedCamera(roundSceneParts(),
              scene: roundScene(), autoTick: false, decoder: decodeFramePureDart),
          throwsFormatException);
    });
  });
}
