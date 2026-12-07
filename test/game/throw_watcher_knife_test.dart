import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/game/throw_watcher.dart';
import 'package:thrower_app/vision/luma_image.dart';
import 'package:thrower_app/vision/throw_classifier.dart';

import '../camera/cropped_camera_test.dart' show PushCamera;
import '../vision/knife_calibration_test.dart' show board, calibration, withKnife;
import 'throw_watcher_pause_test.dart' show frameOf;

/// Calibration-knife story, Task 2: the watcher's calibration step, on a
/// drawn board: empty → a slim knife in the bull → empty again.
void main() {
  final empty = board();
  final knifeIn = withKnife(empty, w: 4, h: 10);

  late PushCamera camera;
  late ThrowWatcher watcher;
  late List<ThrowOutcomeKind> reported;
  var frame = 0;

  setUp(() {
    camera = PushCamera();
    watcher = ThrowWatcher(camera, calibration, interval: Duration.zero)..start();
    reported = [];
    watcher.events.listen((e) => reported.add(e.outcome.kind));
    frame = 0;
  });

  tearDown(() => watcher.dispose());

  /// [count] frames of [image] at 15 a second.
  Future<void> show(LumaImage image, int count) async {
    for (var i = 0; i < count; i++) {
      camera.controller.add(frameOf(image, Duration(microseconds: (frame++ * 1e6 / 15).round())));
      await pumpEventQueue();
    }
  }

  test('empty, knife in, knife out: measured, done, nothing reported', () async {
    await show(empty, 10);
    watcher.startKnifeCalibration();
    expect(watcher.knifeStep.value, KnifeCalibrationStep.placeKnife);
    await show(empty, 15);
    await show(knifeIn, 40);
    expect(watcher.knifeStep.value, KnifeCalibrationStep.removeKnife);
    await show(empty, 40);
    expect(watcher.knifeStep.value, KnifeCalibrationStep.done);
    expect(watcher.knifeCalibration?.knifeArea, inInclusiveRange(36, 44), reason: '${watcher.knifeCalibration}');
    expect(reported, isEmpty);
  });

  test('a slim knife then thrown, under today\'s smallest knife, is a stuck knife', () async {
    await show(empty, 10);
    watcher.startKnifeCalibration();
    await show(empty, 15);
    await show(knifeIn, 40);
    await show(empty, 40);
    // 3 × 8 px in ring 3: ~24 px, under the ~50 px floor.
    await show(withKnife(empty, cx: 100, cy: 60), 40);
    expect(reported, contains(ThrowOutcomeKind.stuck));
  });

  test('without the calibration step, the same slim knife is not a stuck knife', () async {
    await show(empty, 25);
    await show(withKnife(empty, cx: 100, cy: 60), 40);
    expect(reported, isNot(contains(ThrowOutcomeKind.stuck)));
  });

  test('no knife comes: it keeps asking; Skip stops asking with no calibration', () async {
    await show(empty, 10);
    watcher.startKnifeCalibration();
    await show(empty, 40);
    expect(watcher.knifeStep.value, KnifeCalibrationStep.placeKnife);
    watcher.cancelKnifeCalibration();
    expect(watcher.knifeStep.value, KnifeCalibrationStep.off);
    expect(watcher.knifeCalibration, isNull);
  });

  test('a knife elsewhere on the board is not taken for the calibration knife', () async {
    await show(empty, 10);
    watcher.startKnifeCalibration();
    await show(empty, 15);
    await show(withKnife(empty, cx: 150, cy: 100), 40);
    expect(watcher.knifeStep.value, KnifeCalibrationStep.placeKnife);
  });

  test('a kept calibration is used at once: done, and the slim knife is stuck', () async {
    await show(empty, 10);
    watcher.startKnifeCalibration();
    await show(empty, 15);
    await show(knifeIn, 40);
    await show(empty, 40);
    final kept = watcher.knifeCalibrations!;
    watcher.dispose();

    camera = PushCamera();
    watcher = ThrowWatcher(camera, calibration, interval: Duration.zero)..start();
    watcher.events.listen((e) => reported.add(e.outcome.kind));
    watcher.useKnifeCalibrations(kept);
    expect(watcher.knifeStep.value, KnifeCalibrationStep.done);
    await show(empty, 25);
    await show(withKnife(empty, cx: 100, cy: 60), 40);
    expect(reported, contains(ThrowOutcomeKind.stuck));
  });
}
