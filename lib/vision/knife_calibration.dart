import 'dart:math' as math;

import 'board_shape.dart';
import 'ellipse.dart';
import 'image_difference.dart';
import 'luma_image.dart';
import 'target_calibration.dart';
import 'throw_classifier.dart';

/// What a calibration knife in the bull showed: how big a knife looks on this
/// board in today's light (story-checkpoint-calibration-knife).
///
/// Thrown knives are told from noise partly by size: at least 0.25% of the
/// board ([minKnifeArea]). A slim knife that goes in straight, seen from the
/// throwing line in flat light, is smaller than that and was scored as a
/// bounce-out; in sun its shadow makes it big enough. The simulator
/// (reset plan ticket 13): slim knives on Mark's boards in overcast light, 2
/// of 15 found at the fixed size, 15 of 15 at 40% of the calibration knife's;
/// no false throws, and no change in sun or at dusk.
class KnifeCalibration {
  const KnifeCalibration({
    required this.knifeArea,
    required this.contrast,
    required this.noise,
    required this.minArea,
    required this.frameWidth,
  });

  /// The calibration knife's changed shape, in pixels of a frame
  /// [frameWidth] wide.
  final int knifeArea;

  /// The median brightness change over the knife's shape (levels).
  final double contrast;

  /// The spread of the brightness change elsewhere on the board (levels).
  final double noise;

  /// The smallest new shape that counts as a stuck knife (pixels).
  final double minArea;

  /// The width of the frames it was measured in ([minArea] applies only
  /// there).
  final int frameWidth;

  /// The share of the calibration knife's size a thrown knife may be: one
  /// going in at a slant, or partly behind another, shows less of itself.
  static const minShare = 0.4;

  @override
  String toString() => 'KnifeCalibration(knife $knifeArea px, contrast ${contrast.toStringAsFixed(0)}, '
      'noise ${noise.toStringAsFixed(1)}, smallest knife ${minArea.toStringAsFixed(0)} px)';
}

/// Finds a calibration knife in the bull: the largest connected shape of
/// pixels that changed between [emptyBoard] and [withKnife] that reaches the
/// bull's middle. The app knows where the knife is, so it looks far more
/// sensitively than for a thrown knife: just above the board's own noise.
/// Null when there is nothing there, or it doesn't stand out from the noise,
/// or it's smaller than [minShapeArea]: an 8–9 px speck of noise was taken
/// for the knife on a simulated board (reset plan ticket 14, finding 7); a
/// knife pushed into the bull is several times that.
KnifeCalibration? measureCalibrationKnife(
  LumaImage emptyBoard,
  LumaImage withKnife,
  TargetCalibration calibration, {
  double searchReach = 0.45,
  double bullReach = 0.12,
  int minThreshold = 6,
  int minShapeArea = 16,
}) {
  final before = emptyBoard, after = withKnife;
  final w = after.width, h = after.height;
  if (before.width != w || before.height != h) return null;
  final board = calibration.shape.rescaled(w / calibration.imageWidth);
  double reach(int x, int y) => board.reach(Point2(x.toDouble(), y.toDouble()));
  final (:halfWidth, :halfHeight) = switch (board) {
    EllipseShape(:final ellipse) => (halfWidth: ellipse.semiMajor, halfHeight: ellipse.semiMajor),
    _ => board.halfExtent,
  };
  final c = board.centre;
  final x0 = math.max(0, (c.x - halfWidth).floor()), x1 = math.min(w, (c.x + halfWidth).ceil());
  final y0 = math.max(0, (c.y - halfHeight).floor()), y1 = math.min(h, (c.y + halfHeight).ceil());
  if (x1 <= x0 || y1 <= y0) return null;
  final (dx, dy) = bestShift(after, before, PixelRect(x0, y0, x1, y1));
  int diffAt(int x, int y) {
    final sx = (x + dx).clamp(0, w - 1), sy = (y + dy).clamp(0, h - 1);
    return (after.at(x, y) - before.at(sx, sy)).abs();
  }

  // The board's noise, away from the bull: median absolute difference ×
  // 1.4826 ≈ σ.
  final away = <int>[];
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final r = reach(x, y);
      if (r >= 0.6 && r <= 0.95) away.add(diffAt(x, y));
    }
  }
  if (away.isEmpty) return null;
  away.sort();
  final noise = math.max(1.0, 1.4826 * away[away.length ~/ 2]);
  final limit = math.max(minThreshold, (4 * noise).ceil());

  final changed = List<bool>.filled(w * h, false);
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      if (reach(x, y) <= searchReach && lumaChanged(after, before, x, y, limit, dx: dx, dy: dy)) {
        changed[y * w + x] = true;
      }
    }
  }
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
  if (best == null || best.length < minShapeArea) return null;
  final diffs = [for (final i in best) diffAt(i % w, i ~/ w)]..sort();
  final contrast = diffs[diffs.length ~/ 2].toDouble();
  if (contrast < 3 * noise) return null;
  final floor = minKnifeArea(calibration, w);
  return KnifeCalibration(
    knifeArea: best.length,
    contrast: contrast,
    noise: noise,
    minArea: math.min(floor, math.max(4.0, KnifeCalibration.minShare * best.length)),
    frameWidth: w,
  );
}
