// PROTOTYPE (branch prototype/simulator, reset plan ticket 13, 2026-12-06):
// a calibration knife pushed into the bull at setup tells the app what a
// knife looks like on this board in today's light. Throwaway: what it
// teaches goes into the real build.
import 'dart:math' as math;

import 'board_shape.dart';
import 'ellipse.dart';
import 'image_difference.dart';
import 'luma_image.dart';
import 'target_calibration.dart';
import 'throw_classifier.dart';

/// What the calibration knife showed.
class KnifeCalibration {
  const KnifeCalibration({
    required this.knifeArea,
    required this.contrast,
    required this.noise,
    required this.threshold,
    required this.minArea,
    required this.frameWidth,
  });

  /// The calibration knife's changed shape (pixels at the analysis size).
  final int knifeArea;

  /// Median brightness change over the knife's shape (levels).
  final double contrast;

  /// Robust spread of the brightness change elsewhere on the board (levels).
  final double noise;

  /// The changed-pixel threshold that still shows a knife like it.
  final int threshold;

  /// The smallest new shape that counts as a knife (pixels).
  final double minArea;
  final int frameWidth;

  /// Whether the knife stood out from the noise well enough to use.
  bool get usable => contrast >= 3 * noise && knifeArea >= 8;

  @override
  String toString() => 'KnifeCalibration(area $knifeArea px, contrast ${contrast.toStringAsFixed(1)}, '
      'noise ${noise.toStringAsFixed(1)}, threshold $threshold, minArea ${minArea.toStringAsFixed(0)}, usable $usable)';
}

/// Finds the calibration knife in the bull: the connected shape of changed
/// pixels (at a threshold just above the board's noise) that reaches the
/// bull's middle. The app knows where it is, so it can look far more
/// sensitively than for a thrown knife. [before] and [after] can be either
/// way round (placing it or taking it out).
KnifeCalibration? measureCalibrationKnife(
  LumaImage before,
  LumaImage after,
  TargetCalibration calibration, {
  double searchReach = 0.45,
  double bullReach = 0.12,
  int floor = 6,
}) {
  final w = after.width, h = after.height;
  final board = calibration.shape.rescaled(w / calibration.imageWidth);
  double reach(int x, int y) => board.reach(Point2(x.toDouble(), y.toDouble()));
  final (:halfWidth, :halfHeight) = switch (board) {
    EllipseShape(:final ellipse) => (halfWidth: ellipse.semiMajor, halfHeight: ellipse.semiMajor),
    _ => board.halfExtent,
  };
  final c = board.centre;
  final x0 = math.max(0, (c.x - halfWidth).floor()), x1 = math.min(w, (c.x + halfWidth).ceil());
  final y0 = math.max(0, (c.y - halfHeight).floor()), y1 = math.min(h, (c.y + halfHeight).ceil());
  final (dx, dy) = bestShift(after, before, PixelRect(x0, y0, x1, y1));

  // Noise: the change on the board away from the bull (median absolute
  // difference × 1.4826 ≈ σ).
  final away = <int>[];
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final r = reach(x, y);
      if (r < 0.6 || r > 0.95) continue;
      final sx = x + dx, sy = y + dy;
      if (sx < 0 || sy < 0 || sx >= w || sy >= h) continue;
      away.add((after.at(x, y) - before.at(sx, sy)).abs());
    }
  }
  if (away.isEmpty) return null;
  away.sort();
  final noise = math.max(1.0, 1.4826 * away[away.length ~/ 2]);
  final limit = math.max(floor, (4 * noise).ceil());

  final changed = List<bool>.filled(w * h, false);
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      if (reach(x, y) <= searchReach && lumaChanged(after, before, x, y, limit, dx: dx, dy: dy)) {
        changed[y * w + x] = true;
      }
    }
  }
  // The largest shape that reaches the bull's middle.
  List<int>? best;
  final seen = List<bool>.filled(w * h, false);
  for (var start = 0; start < changed.length; start++) {
    if (!changed[start] || seen[start]) continue;
    final shape = <int>[start];
    seen[start] = true;
    var inBull = false;
    for (var k = 0; k < shape.length; k++) {
      final i = shape[k], x = i % w, y = i ~/ w;
      if (!inBull && reach(x, y) <= bullReach) inBull = true;
      for (var ny = y - 1; ny <= y + 1; ny++) {
        for (var nx = x - 1; nx <= x + 1; nx++) {
          if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
          final n = ny * w + nx;
          if (changed[n] && !seen[n]) {
            seen[n] = true;
            shape.add(n);
          }
        }
      }
    }
    if (inBull && (best == null || shape.length > best.length)) best = shape;
  }
  if (best == null) return null;
  final diffs = [
    for (final i in best) (after.pixels[i] - before.at((i % w + dx).clamp(0, w - 1), (i ~/ w + dy).clamp(0, h - 1))).abs(),
  ]..sort();
  final contrast = diffs[diffs.length ~/ 2].toDouble();
  // Half the knife's typical change finds most of a knife like it; never
  // below the noise limit.
  final threshold = math.max(limit, (contrast / 2).round());
  final minArea = math.min(minKnifeArea(calibration, w), math.max(4.0, 0.4 * best.length));
  return KnifeCalibration(
    knifeArea: best.length,
    contrast: contrast,
    noise: noise,
    threshold: threshold,
    minArea: minArea,
    frameWidth: w,
  );
}
