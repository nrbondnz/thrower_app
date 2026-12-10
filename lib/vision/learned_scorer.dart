import 'dart:typed_data';

import 'ellipse.dart';
import 'rgb_image.dart';

/// The learned scorer: where a stuck knife's blade enters the board, found by
/// two small neural networks trained on simulated throws (reset plan ticket
/// 15, round 12; learned scoring story, Task 1).
///
/// - **A** sees the whole board crop, pooled [LearnedModelInfo.coarse]
///   times, and gives the cut's rough centre.
/// - **B** sees a [LearnedModelInfo.win] px window round that centre at full
///   detail, and gives the cut's two ends: the line where the blade meets
///   the wood.
///
/// Both run on the 8 flips and quarter turns of their picture, and the
/// answers are averaged, as `learned_entry.py`'s `predict()` does. The steps
/// here match the Python ones exactly, so the phone gives the PC's cut. The
/// networks themselves are behind [CutNetworks]: TensorFlow Lite on the
/// phone ([TfliteCutNetworks]), recorded outputs in tests.

/// A model's settings, from its `meta.json` (written by `export_tflite.py`).
class LearnedModelInfo {
  const LearnedModelInfo({
    required this.name,
    required this.scale,
    required this.reach,
    required this.crop,
    required this.coarse,
    required this.win,
    this.tta = 8,
  });

  factory LearnedModelInfo.fromJson(Map<String, dynamic> json) => LearnedModelInfo(
        name: json['model'] as String,
        scale: (json['scale'] as num).toInt(),
        reach: (json['reach'] as num).toDouble(),
        crop: (json['crop'] as num).toInt(),
        coarse: (json['coarse'] as num).toInt(),
        win: (json['win'] as num).toInt(),
        tta: (json['tta'] as num?)?.toInt() ?? 8,
      );

  /// `r12c` (4K) or `r11b_f` (1080p).
  final String name;

  /// 2 for 4K frames, 1 for 1080p.
  final int scale;

  /// A cut within this many board radii of a ring line touches it (the
  /// blade's width; chosen on validation throws).
  final double reach;

  /// The board crop's side in px (960 at 4K, 480 at 1080p).
  final int crop;

  /// How many times A's picture is pooled (8 at 4K, 4 at 1080p).
  final int coarse;

  /// B's window side in px (192 at 4K, 96 at 1080p).
  final int win;

  /// How many symmetries are averaged: the networks' batch size.
  final int tta;

  /// A's picture side in px (120 for both models).
  int get pooled => crop ~/ coarse;
}

/// The two networks, each taking [LearnedModelInfo.tta] pictures (NHWC,
/// 9 channels: before RGB, after RGB, after − before; 0–1).
abstract class CutNetworks {
  /// A: tta × pooled × pooled × 9 → tta × 2 (x, y), in pooled px.
  Future<Float32List> runA(Float32List input);

  /// B: tta × win × win × 9 → tta × 4 (x1, y1, x2, y2), in window px.
  Future<Float32List> runB(Float32List input);
}

/// The scorer's answer, in board-crop px.
class LearnedCut {
  const LearnedCut({required this.ends, required this.coarse, required this.windowX, required this.windowY});

  /// The cut's two ends: where the blade meets the wood.
  final (Point2, Point2) ends;

  /// A's rough centre.
  final Point2 coarse;

  /// B's window's top-left corner.
  final int windowX;
  final int windowY;

  Point2 get centre => Point2((ends.$1.x + ends.$2.x) / 2, (ends.$1.y + ends.$2.y) / 2);
}

class LearnedScorer {
  LearnedScorer(this.info, this.networks);

  final LearnedModelInfo info;
  final CutNetworks networks;

  /// The cut for a stuck knife, from the board crop before the throw and
  /// after it (both [LearnedModelInfo.crop] px square, the same place).
  Future<LearnedCut> cut(RgbImage before, RgbImage after) async {
    final size = info.crop;
    if (before.width != size || before.height != size || after.width != size || after.height != size) {
      throw ArgumentError('the scorer takes $size px square crops; '
          'got ${before.width}×${before.height} and ${after.width}×${after.height}');
    }
    final ks = List<int>.generate(info.tta, (k) => k);

    // A, on the pooled board.
    final p = info.pooled;
    final aIn = symmetries(
        inputs(pooled(before, info.coarse), pooled(after, info.coarse), p, p, 1 / 255), p, ks);
    final aOut = await networks.runA(aIn);
    var cx = 0.0, cy = 0.0;
    for (final k in ks) {
      final q = unsymPoint(aOut[k * 2] * info.coarse, aOut[k * 2 + 1] * info.coarse, k, size);
      cx += q.x;
      cy += q.y;
    }
    final coarse = Point2(cx / ks.length, cy / ks.length);

    // B, on the window round A's answer, at full detail.
    final win = info.win;
    final x0 = (roundHalfEven(coarse.x) - win ~/ 2).clamp(0, size - win);
    final y0 = (roundHalfEven(coarse.y) - win ~/ 2).clamp(0, size - win);
    final bIn = symmetries(
        inputs(_window(before, x0, y0, win), _window(after, x0, y0, win), win, win, 1 / 255), win, ks);
    final bOut = await networks.runB(bIn);

    // The ends come in no particular order: line each pair up with the first.
    List<Point2>? ref;
    var ax = 0.0, ay = 0.0, bx = 0.0, by = 0.0;
    for (final k in ks) {
      var e1 = unsymPoint(bOut[k * 4], bOut[k * 4 + 1], k, win);
      var e2 = unsymPoint(bOut[k * 4 + 2], bOut[k * 4 + 3], k, win);
      ref ??= [e1, e2];
      final straight = _dist(e1, ref[0]) + _dist(e2, ref[1]);
      final swapped = _dist(e2, ref[0]) + _dist(e1, ref[1]);
      if (straight > swapped) (e1, e2) = (e2, e1);
      ax += e1.x;
      ay += e1.y;
      bx += e2.x;
      by += e2.y;
    }
    final n = ks.length;
    return LearnedCut(
      ends: (Point2(ax / n + x0, ay / n + y0), Point2(bx / n + x0, by / n + y0)),
      coarse: coarse,
      windowX: x0,
      windowY: y0,
    );
  }

  static double _dist(Point2 a, Point2 b) => (a.x - b.x).abs() + (a.y - b.y).abs();

  static Float32List _window(RgbImage image, int x0, int y0, int win) {
    final out = Float32List(win * win * 3);
    for (var y = 0; y < win; y++) {
      for (var x = 0; x < win; x++) {
        final from = ((y0 + y) * image.width + x0 + x) * 3;
        final to = (y * win + x) * 3;
        out[to] = image.pixels[from].toDouble();
        out[to + 1] = image.pixels[from + 1].toDouble();
        out[to + 2] = image.pixels[from + 2].toDouble();
      }
    }
    return out;
  }
}

/// The image's mean over [factor] × [factor] blocks, as floats (0–255),
/// row-major RGB (`learned_entry.frame()`'s pooled picture).
Float32List pooled(RgbImage image, int factor) {
  final w = image.width ~/ factor, h = image.height ~/ factor;
  final sums = Float64List(w * h * 3);
  for (var y = 0; y < h * factor; y++) {
    final row = (y ~/ factor) * w;
    for (var x = 0; x < w * factor; x++) {
      final from = (y * image.width + x) * 3;
      final to = (row + x ~/ factor) * 3;
      sums[to] += image.pixels[from];
      sums[to + 1] += image.pixels[from + 1];
      sums[to + 2] += image.pixels[from + 2];
    }
  }
  final out = Float32List(sums.length);
  final area = (factor * factor).toDouble();
  for (var i = 0; i < sums.length; i++) {
    out[i] = sums[i] / area;
  }
  return out;
}

/// The 9-channel picture (HWC): before, after, after − before, each times
/// [unit] (`learned_entry.inputs()`).
Float32List inputs(Float32List before, Float32List after, int width, int height, double unit) {
  final out = Float32List(width * height * 9);
  for (var i = 0; i < width * height; i++) {
    for (var c = 0; c < 3; c++) {
      final b = before[i * 3 + c] * unit, a = after[i * 3 + c] * unit;
      out[i * 9 + c] = b;
      out[i * 9 + 3 + c] = a;
      out[i * 9 + 6 + c] = a - b;
    }
  }
  return out;
}

/// The [size] × [size] HWC [picture] in each symmetry [ks] (k & 4: mirrored
/// left to right; then k & 3 quarter turns, as numpy's `rot90`), one after
/// another: the networks' NHWC batch.
Float32List symmetries(Float32List picture, int size, List<int> ks) {
  const ch = 9;
  final out = Float32List(ks.length * size * size * ch);
  for (var n = 0; n < ks.length; n++) {
    final k = ks[n];
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        final (sx, sy) = _unsymIndex(x, y, k, size);
        final from = (sy * size + sx) * ch;
        final to = ((n * size + y) * size + x) * ch;
        for (var c = 0; c < ch; c++) {
          out[to + c] = picture[from + c];
        }
      }
    }
  }
  return out;
}

(int, int) _unsymIndex(int x, int y, int k, int size) {
  for (var i = 0; i < (k & 3); i++) {
    (x, y) = (size - 1 - y, x);
  }
  if (k & 4 != 0) x = size - 1 - x;
  return (x, y);
}

/// Where a point in symmetry [k] of a [size] px picture is in the picture
/// itself (`learned_entry.unsym_pt()`).
Point2 unsymPoint(double x, double y, int k, int size) {
  for (var i = 0; i < (k & 3); i++) {
    (x, y) = (size - 1 - y, x);
  }
  if (k & 4 != 0) x = size - 1 - x;
  return Point2(x, y);
}

/// Python's `round()`: halves go to the even neighbour.
int roundHalfEven(double v) {
  final f = v.floorToDouble();
  final d = v - f;
  if (d > 0.5) return f.toInt() + 1;
  if (d < 0.5) return f.toInt();
  return f.toInt().isEven ? f.toInt() : f.toInt() + 1;
}
