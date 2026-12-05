import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/game/throw_watcher.dart';
import 'package:thrower_app/vision/throw_classifier.dart';

import '../camera/cropped_camera_test.dart' show PushCamera;
import '../vision/motion_detector_test.dart' show Fixture;
import 'throw_watcher_pause_test.dart' show frameOf;

/// Light-check story, Task 3: a held watcher (before the light check passes,
/// or a ranked session in poor light) measures the light but reports nothing.
void main() {
  final bounce = Fixture('throw-bounce-out');

  /// Plays the bounce-out sequence through a watcher, held over the frames
  /// [heldFrom]–[heldTo] if given; returns what it reported.
  Future<(List<ThrowOutcomeKind>, ThrowWatcher)> play({int? heldFrom, int? heldTo}) async {
    final camera = PushCamera();
    final watcher = ThrowWatcher(camera, bounce.calibration, interval: Duration.zero)..start();
    final kinds = <ThrowOutcomeKind>[];
    final sub = watcher.events.listen((e) => kinds.add(e.outcome.kind));
    for (var i = 0; i < bounce.frames.length; i++) {
      if (i == heldFrom) watcher.held = true;
      if (i == heldTo) watcher.held = false;
      camera.controller.add(frameOf(bounce.frames[i], Duration(microseconds: (i * 1e6 / bounce.fps).round())));
      await pumpEventQueue();
    }
    await sub.cancel();
    await watcher.dispose();
    return (kinds, watcher);
  }

  test('held over the throw, nothing is reported, after release either', () async {
    final (kinds, _) = await play(heldFrom: 0, heldTo: bounce.lastMoving + 2);
    expect(kinds, isEmpty);
  });

  test('held mid-throw (ranked: the light turned poor), that throw is not reported', () async {
    final middle = (bounce.firstMoving + bounce.lastMoving) ~/ 2;
    final (kinds, _) = await play(heldFrom: middle, heldTo: bounce.lastMoving + 2);
    expect(kinds, isEmpty);
  });

  // Not covered: released partway through a throw, the rest of it can be
  // reported (the new reference is a frame with the knife in flight). A
  // release happens when the light turns good, so this needs the light to
  // change in the half second of a throw.

  test('released before the throw, it is reported as usual', () async {
    final (kinds, _) = await play(heldFrom: 0, heldTo: 1);
    expect(kinds, contains(ThrowOutcomeKind.bounceOut));
  });

  test('the light is measured while held', () async {
    final (_, watcher) = await play(heldFrom: 0);
    expect(watcher.light.value.measuring, isFalse,
        reason: 'expected a light verdict after ${bounce.frames.length} frames at ${bounce.fps} fps');
  });
}
