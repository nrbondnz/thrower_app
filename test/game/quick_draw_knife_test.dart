import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/game/play_boards_watcher.dart';
import 'package:thrower_app/game/quick_draw_watcher.dart';
import 'package:thrower_app/game/throw_watcher.dart';
import 'package:thrower_app/scoring/target_model.dart';
import 'package:thrower_app/vision/knife_calibration.dart';
import 'package:thrower_app/vision/luma_image.dart';

import '../camera/cropped_camera_test.dart' show PushCamera;
import '../vision/knife_calibration_test.dart' show board, calibration, withKnife;
import 'throw_watcher_pause_test.dart' show frameOf;

/// Simulation-mode story, Task 2: the calibration knife on Quick draw. The
/// held watchers before Start (the light check's) measure it; Quick draw's
/// own watchers then use it, so a slim knife that sticks counts as stuck.
void main() {
  final empty = board();
  final knifeIn = withKnife(empty, w: 4, h: 10);
  // 3 × 8 px in ring 3: ~24 px, under the ~50 px floor.
  final slimThrow = withKnife(empty, cx: 100, cy: 60);

  late PushCamera camera;
  var frame = 0;

  setUp(() {
    camera = PushCamera();
    frame = 0;
  });

  Future<void> show(LumaImage image, int count) async {
    for (var i = 0; i < count; i++) {
      camera.controller.add(frameOf(image, Duration(microseconds: (frame++ * 1e6 / 15).round())));
      await pumpEventQueue();
    }
  }

  /// The calibration knife, as Quick draw's held watchers measure it.
  Future<List<KnifeCalibration>> measure() async {
    final before = PlayBoardsWatcher(camera, [calibration])
      ..start()
      ..held = true;
    await show(empty, 10);
    before.startKnifeCalibration();
    await show(empty, 15);
    await show(knifeIn, 40);
    await show(empty, 40);
    expect(before.knifeStep.value, KnifeCalibrationStep.done);
    final knives = before.knifeCalibrations!;
    await before.dispose();
    return knives;
  }

  Future<QuickDrawThrow?> duel({List<KnifeCalibration>? knives}) async {
    final watcher = QuickDrawWatcher(camera, [calibration], model: TargetModel.katta(), knives: knives)..start();
    await show(empty, 25);
    await show(slimThrow, 40);
    final thrown = watcher.throws.value.single;
    await watcher.dispose();
    return thrown;
  }

  test('with the calibration knife, a slim knife that sticks is stuck', () async {
    final knives = await measure();
    final thrown = await duel(knives: knives);
    expect(thrown?.stuck, isTrue, reason: '$thrown');
  });

  test('without it, the same slim knife is not stuck', () async {
    final thrown = await duel();
    expect(thrown?.stuck ?? false, isFalse, reason: '$thrown');
  });
}
