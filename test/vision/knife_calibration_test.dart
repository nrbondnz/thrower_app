import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/game/throw_tracker.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/knife_calibration.dart';
import 'package:thrower_app/vision/luma_image.dart';
import 'package:thrower_app/vision/motion_detector.dart';
import 'package:thrower_app/vision/target_calibration.dart';
import 'package:thrower_app/vision/throw_classifier.dart';

// A drawn 200 × 200 board: wood grain (seeded noise) in an 80 px ring 1.
// Its area is ~20,100 px, so today's smallest knife (0.25%) is ~50 px.
const size = 200;
const outer = Ellipse(cx: 100, cy: 100, semiMajor: 80, semiMinor: 80, angle: 0);
final calibration = TargetCalibration(
  imageWidth: size,
  imageHeight: size,
  boundaries: {
    for (final f in [0.2, 0.4, 0.6, 0.8])
      f: Ellipse(cx: 100, cy: 100, semiMajor: 80 * f, semiMinor: 80 * f, angle: 0),
  },
  outer: outer,
);

LumaImage board({int seed = 1, double grain = 4}) {
  final rnd = math.Random(seed);
  final px = Uint8List(size * size);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      // Grain that varies across the board, plus a little sensor noise.
      final wood = 110 + 20 * math.sin(x / 7) * math.cos(y / 11);
      px[y * size + x] = (wood + (rnd.nextDouble() - 0.5) * 2 * grain).round().clamp(0, 255);
    }
  }
  return LumaImage(size, size, px);
}

/// [image] with a knife's end drawn as a [w] × [h] block at ([cx], [cy]),
/// [change] levels brighter (steel).
LumaImage withKnife(LumaImage image, {double cx = 100, double cy = 100, int w = 3, int h = 8, int change = 60}) {
  final px = Uint8List.fromList(image.pixels);
  for (var y = (cy - h / 2).round(); y < (cy + h / 2).round(); y++) {
    for (var x = (cx - w / 2).round(); x < (cx + w / 2).round(); x++) {
      px[y * size + x] = (px[y * size + x] + change).clamp(0, 255);
    }
  }
  return LumaImage(size, size, px);
}

MotionEpisode thrown(LumaImage before, LumaImage after) => MotionEpisode(
      startFrame: 0,
      settledFrame: 10,
      start: Duration.zero,
      settled: const Duration(seconds: 1),
      peakChange: 0.01,
      changeFromBefore: 0.001,
      peakShape: 0.02,
      before: before,
      after: after,
      threshold: 20,
    );

void main() {
  final empty = board();

  group('measureCalibrationKnife', () {
    test('a slim knife in the bull is measured, and the smallest knife is 40% of it', () {
      final k = measureCalibrationKnife(empty, withKnife(empty, w: 4, h: 10), calibration);
      expect(k, isNotNull);
      expect(k!.knifeArea, inInclusiveRange(36, 44), reason: '$k');
      expect(k.minArea, closeTo(0.4 * k.knifeArea, 0.01));
      expect(k.frameWidth, size);
    });

    test('a speck of noise in the bull (3 × 3 px) is not a knife: null', () {
      expect(measureCalibrationKnife(board(), withKnife(board(), w: 3, h: 3), calibration), isNull);
    });

    test('nothing in the bull: null', () {
      expect(measureCalibrationKnife(empty, board(seed: 2), calibration), isNull);
    });

    test('a knife away from the bull is not the calibration knife: null', () {
      expect(measureCalibrationKnife(empty, withKnife(empty, cx: 150, cy: 100), calibration), isNull);
    });

    test('a knife that barely stands out from heavy noise: null (the app says it cannot see it)', () {
      final noisy = board(grain: 25);
      expect(measureCalibrationKnife(noisy, withKnife(board(seed: 3, grain: 25), change: 12), calibration), isNull);
    });

    test('a big knife (with its shadow, in sun) never raises the smallest knife above today\'s', () {
      final k = measureCalibrationKnife(empty, withKnife(empty, w: 14, h: 30), calibration)!;
      expect(k.minArea, closeTo(minKnifeArea(calibration, size), 0.01), reason: '$k');
    });

    test('frames of different sizes: null', () {
      expect(measureCalibrationKnife(empty, LumaImage(100, 100, Uint8List(100 * 100)), calibration), isNull);
    });
  });

  group('a slim knife smaller than today\'s smallest knife', () {
    // 3 × 8 = 24 px in ring 3, under the ~50 px floor.
    final after = withKnife(empty, cx: 100, cy: 60);

    test('without a calibration it is not taken for a stuck knife (the bug)', () {
      expect(classifyThrow(thrown(empty, after), calibration).kind, isNot(ThrowOutcomeKind.stuck));
    });

    test('with the calibration knife\'s smallest size it is a stuck knife', () {
      final k = measureCalibrationKnife(empty, withKnife(empty, w: 4, h: 10), calibration)!;
      final outcome = classifyThrow(thrown(empty, after), calibration, knifeMinArea: k.minArea);
      expect(outcome.kind, ThrowOutcomeKind.stuck, reason: '$outcome; $k');
    });

    test('ThrowTracker uses its calibration knife', () {
      final tracker = ThrowTracker(calibration)
        ..knife = measureCalibrationKnife(empty, withKnife(empty, w: 4, h: 10), calibration);
      final (outcome, id) = tracker.onEpisode(thrown(empty, after));
      expect(outcome.kind, ThrowOutcomeKind.stuck);
      expect(id, 0);
    });

    test('ThrowTracker ignores a calibration measured at another frame size', () {
      final tracker = ThrowTracker(calibration)
        ..knife = const KnifeCalibration(knifeArea: 40, contrast: 60, noise: 3, minArea: 16, frameWidth: 320);
      expect(tracker.onEpisode(thrown(empty, after)).$1.kind, isNot(ThrowOutcomeKind.stuck));
    });
  });
}
