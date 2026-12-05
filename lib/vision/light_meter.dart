import 'dart:math' as math;

import 'board_shape.dart';
import 'ellipse.dart';
import 'luma_image.dart';

/// Why the light isn't good enough to score throws (light-check story,
/// 2026-12-05). In order of priority: the first that applies is reported.
enum LightProblem {
  /// The board is dim, or much of it is black.
  tooDark,

  /// Much of the board is pure white: sun or a lamp shining on it.
  glare,

  /// The board's brightness swings from frame to frame (some LED and strip
  /// lights), which looks like movement.
  flicker,

  /// The rings hardly stand out from the wood, or the picture is so grainy
  /// they're lost in the grain (dim light with the camera's gain turned up).
  ringsHardToSee,
}

/// The levels [LightMeter] judges against. Brightness is 0–255.
///
/// First values, 2026-12-05, from synthetic boards and what the rest of the
/// pipeline needs (Task 2 of story-checkpoint-light-check sets them from
/// real day and night footage):
/// - [minMean] 50: the contrast-normalising fallback was needed at half the
///   brightness of a normal indoor frame (~120 → 60), and failed below that.
/// - [minContrast] 30: the painted rings against bare wood differ by 60–90
///   levels in good light; ring finding failed at half contrast.
/// - [minSignalToNoise] 8: motion detection treats 6 × the noise as a change,
///   so the rings must stand clear of that.
/// - [maxFlicker] 0.04: the board's mean moving 4% between frames, frame
///   after frame (a knife moves it well under 1%).
class LightLevels {
  const LightLevels({
    this.minMean = 50,
    this.maxDarkShare = 0.25,
    this.darkLevel = 16,
    this.maxBrightShare = 0.10,
    this.brightLevel = 250,
    this.minContrast = 30,
    this.minSignalToNoise = 8,
    this.maxFlicker = 0.04,
  });

  final double minMean;

  /// Most of the board allowed at or below [darkLevel].
  final double maxDarkShare;
  final int darkLevel;

  /// Most of the board allowed at or above [brightLevel].
  final double maxBrightShare;
  final int brightLevel;

  /// The smallest spread of brightness on the board (80th − 20th percentile).
  final double minContrast;

  /// The smallest [LightReading.contrast] ÷ [LightReading.noise].
  final double minSignalToNoise;

  /// The largest typical frame-to-frame change of the board's mean, as a
  /// share of it.
  final double maxFlicker;
}

/// What [LightMeter] makes of the light, with the numbers behind it.
class LightReading {
  const LightReading({
    required this.measuring,
    this.problem,
    this.mean = 0,
    this.darkShare = 0,
    this.brightShare = 0,
    this.contrast = 0,
    this.noise = 0,
    this.flicker = 0,
  });

  static const unknown = LightReading(measuring: true);

  /// Too few frames yet to say.
  final bool measuring;

  /// Null when the light is good (or still [measuring]).
  final LightProblem? problem;

  /// The board's median brightness numbers over the window.
  final double mean;
  final double darkShare;
  final double brightShare;
  final double contrast;

  /// Grain: the frame-to-frame noise (σ, brightness levels).
  final double noise;
  final double flicker;

  bool get good => !measuring && problem == null;

  double get signalToNoise => contrast / math.max(noise, 0.5);

  /// For the debug status.
  String get numbers => 'mean ${mean.round()}, contrast ${contrast.round()}, noise ${noise.toStringAsFixed(1)}, '
      'S/N ${signalToNoise.toStringAsFixed(0)}, dark ${(darkShare * 100).round()}%, '
      'bright ${(brightShare * 100).round()}%, flicker ${(flicker * 100).toStringAsFixed(1)}%';
}

/// Judges whether the light on the board is good enough to score throws,
/// from the brightness frames throw detection already makes
/// (story-checkpoint-light-check).
///
/// Each frame's numbers are measured on the board itself ([target]), then
/// the medians over the last [window] are judged against [levels]; medians,
/// so a thrower walking past or a knife going in doesn't change the verdict.
/// The verdict only changes once the new one has held for [holdBad] (good →
/// bad) or [holdGood] (bad → good), so it doesn't flap at the edge.
class LightMeter {
  LightMeter(
    this.target, {
    this.levels = const LightLevels(),
    this.window = const Duration(seconds: 2),
    this.minSpan = const Duration(milliseconds: 900),
    this.minInterval = const Duration(milliseconds: 60),
    this.holdBad = const Duration(seconds: 1),
    this.holdGood = const Duration(seconds: 2),
  });

  /// The board's edge in fractions of the image's **width** (both axes), as
  /// `WatchRegion.target`: frames of any size can be measured.
  final BoardShape target;
  final LightLevels levels;
  final Duration window;

  /// How much of the window must be filled before a verdict.
  final Duration minSpan;

  /// Frames closer together than this are skipped (Quick draw sends 60 a
  /// second; the light doesn't change that fast).
  final Duration minInterval;
  final Duration holdBad;
  final Duration holdGood;

  final _samples = <_Sample>[];
  _Board? _board;
  List<int>? _previousPixels;
  double? _previousMean;
  Duration? _last;

  LightReading _reading = LightReading.unknown;

  /// The verdict differing from [_reading] since then.
  ({LightProblem? problem, Duration since})? _pending;

  LightReading get reading => _reading;

  /// Starts afresh (the board or camera changed).
  void reset() {
    _samples.clear();
    _board = null;
    _previousPixels = null;
    _previousMean = null;
    _last = null;
    _reading = LightReading.unknown;
    _pending = null;
  }

  /// Measures [image], unless [boardInView] is false: something is moving
  /// in front of the board or standing there (throw detection's motion or
  /// blocked state). People collecting knives in dark clothes read as "too
  /// dark" on the Live test's Target 2 for seconds at a time (Task 2), so
  /// those frames are left out and the verdict holds.
  LightReading add(LumaImage image, Duration time, {bool boardInView = true}) {
    if (!boardInView) {
      // Don't measure grain or flicker across the gap.
      _previousPixels = null;
      _previousMean = null;
      return _reading;
    }
    final last = _last;
    if (last != null && time - last < minInterval && time >= last) return _reading;
    _last = time;

    final board = _boardFor(image);
    if (board.indices.isEmpty) return _reading;
    final pixels = [for (final i in board.indices) image.pixels[i]];
    final sample = _measure(pixels, time);
    _samples.add(sample);
    _samples.removeWhere((s) => time - s.time > window || s.time > time);
    if (_samples.length < 5 || time - _samples.first.time < minSpan) return _reading;

    final current = _summarise();
    final problem = _judge(current);
    final shown = _reading.measuring ? null : _reading.problem;
    if (_reading.measuring || problem == shown) {
      // First verdict, or no change: take it at once.
      _pending = null;
      _reading = _withProblem(current, problem);
      return _reading;
    }
    final pending = _pending;
    if (pending == null || pending.problem != problem) {
      _pending = (problem: problem, since: time);
    } else {
      final hold = problem == null ? holdGood : holdBad;
      if (time - pending.since >= hold) {
        _pending = null;
        _reading = _withProblem(current, problem);
        return _reading;
      }
    }
    // Keep the shown verdict, with the latest numbers.
    _reading = _withProblem(current, shown);
    return _reading;
  }

  _Board _boardFor(LumaImage image) {
    final known = _board;
    if (known != null && known.width == image.width && known.height == image.height) return known;
    _previousPixels = null;
    _previousMean = null;
    // Inside 95% of the edge: a little in from bark, outlines and background.
    final shape = target.rescaled(image.width.toDouble());
    final (:halfWidth, :halfHeight) = shape.halfExtent;
    final c = shape.centre;
    final x0 = math.max(0, (c.x - halfWidth).floor()), x1 = math.min(image.width, (c.x + halfWidth).ceil());
    final y0 = math.max(0, (c.y - halfHeight).floor()), y1 = math.min(image.height, (c.y + halfHeight).ceil());
    // About 4000 pixels at most: plenty for percentiles, cheap at 15 a second.
    final area = math.max(1, (x1 - x0) * (y1 - y0));
    final step = math.max(1, math.sqrt(area / 4000).floor());
    final indices = <int>[];
    for (var y = y0; y < y1; y += step) {
      for (var x = x0; x < x1; x += step) {
        if (shape.reach(Point2(x + 0.5, y + 0.5)) <= 0.95) indices.add(y * image.width + x);
      }
    }
    return _board = _Board(image.width, image.height, indices);
  }

  _Sample _measure(List<int> pixels, Duration time) {
    final histogram = List<int>.filled(256, 0);
    var sum = 0;
    for (final v in pixels) {
      histogram[v]++;
      sum += v;
    }
    final n = pixels.length;
    final mean = sum / n;
    var dark = 0, bright = 0;
    for (var v = 0; v <= levels.darkLevel; v++) {
      dark += histogram[v];
    }
    for (var v = levels.brightLevel; v < 256; v++) {
      bright += histogram[v];
    }
    // The 20th to 80th percentile: paint at one end, wood at the other.
    // Wider (5th to 95th) would count grain as contrast: at σ 12 it added
    // 30 levels to a board's 85.
    final contrast = (_percentile(histogram, n, 0.8) - _percentile(histogram, n, 0.2)).toDouble();

    // Noise from the previous frame: σ ≈ 1.4826 × median |difference| / √2
    // (robust, so a knife or a hand in part of the board doesn't count).
    double? noise;
    final previous = _previousPixels;
    if (previous != null && previous.length == n) {
      final diffs = List<int>.filled(256, 0);
      for (var i = 0; i < n; i++) {
        diffs[(pixels[i] - previous[i]).abs()]++;
      }
      noise = 1.4826 * _percentile(diffs, n, 0.5) / math.sqrt2;
      // A median of 0 (clean or compressed frames) still leaves some grain.
      if (noise == 0) noise = 0.5;
    }
    final previousMean = _previousMean;
    final flicker = previousMean == null ? null : (mean - previousMean).abs() / math.max(mean, 1);
    _previousPixels = pixels;
    _previousMean = mean;
    return _Sample(time, mean, dark / n, bright / n, contrast, noise, flicker);
  }

  LightReading _summarise() {
    double median(Iterable<double?> values) {
      final list = values.whereType<double>().toList()..sort();
      if (list.isEmpty) return 0;
      return list[list.length ~/ 2];
    }

    return LightReading(
      measuring: false,
      mean: median(_samples.map((s) => s.mean)),
      darkShare: median(_samples.map((s) => s.darkShare)),
      brightShare: median(_samples.map((s) => s.brightShare)),
      contrast: median(_samples.map((s) => s.contrast)),
      noise: median(_samples.map((s) => s.noise)),
      flicker: median(_samples.map((s) => s.flicker)),
    );
  }

  LightProblem? _judge(LightReading r) {
    if (r.mean < levels.minMean || r.darkShare > levels.maxDarkShare) return LightProblem.tooDark;
    if (r.brightShare > levels.maxBrightShare) return LightProblem.glare;
    if (r.flicker > levels.maxFlicker) return LightProblem.flicker;
    if (r.contrast < levels.minContrast || r.signalToNoise < levels.minSignalToNoise) {
      return LightProblem.ringsHardToSee;
    }
    return null;
  }

  static LightReading _withProblem(LightReading r, LightProblem? problem) => LightReading(
        measuring: false,
        problem: problem,
        mean: r.mean,
        darkShare: r.darkShare,
        brightShare: r.brightShare,
        contrast: r.contrast,
        noise: r.noise,
        flicker: r.flicker,
      );

  static int _percentile(List<int> histogram, int n, double p) {
    final target = (p * (n - 1)).round();
    var seen = 0;
    for (var v = 0; v < histogram.length; v++) {
      seen += histogram[v];
      if (seen > target) return v;
    }
    return histogram.length - 1;
  }
}

class _Board {
  _Board(this.width, this.height, this.indices);

  final int width;
  final int height;
  final List<int> indices;
}

class _Sample {
  _Sample(this.time, this.mean, this.darkShare, this.brightShare, this.contrast, this.noise, this.flicker);

  final Duration time;
  final double mean;
  final double darkShare;
  final double brightShare;
  final double contrast;
  final double? noise;
  final double? flicker;
}
