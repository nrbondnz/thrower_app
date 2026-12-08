// PROTOTYPE (reset plan ticket 15; branch prototype/scoring-check only): the
// shadow-entry harness's library (test/prototype/shadow_lib.dart on
// prototype/shadow-entry), copied unchanged except that its settings, read
// from the environment there, are fixed here at round 5's values (round 3's
// rule: SKIPSHADOW=1 CONTACT=0.015 FAINT=0.08 SMOOTH=1 SMOOTHMINRING=22, order
// 'a'). The Scoring check (Simulation, test builds) runs it on the phone.
// ignore_for_file: type=lint
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/entry_point.dart';
import 'package:thrower_app/vision/luma_image.dart';
import 'package:thrower_app/vision/rgb_image.dart';
import 'package:thrower_app/vision/target_calibration.dart';
import 'package:thrower_app/vision/throw_classifier.dart';

import 'board_geom.dart';

const methods = ['O', 'A', 'Af', 'B', 'C', 'D', 'E'];
const threshold = 12; // MotionDetector.minThreshold, the quietest a board gets


class Frame {
  Frame(this.rgb, this.luma);
  final RgbImage rgb;
  final LumaImage luma;
}

/// A frame from a decoded picture, with the luma frameToLuma's BGRA path gives.
Frame frameFromImage(img.Image im) {
  final w = im.width, h = im.height;
  final rgb = Uint8List(w * h * 3), luma = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final p = im.getPixel(x, y);
      final i = y * w + x, r = p.r.toInt(), g = p.g.toInt(), b = p.b.toInt();
      rgb[i * 3] = r;
      rgb[i * 3 + 1] = g;
      rgb[i * 3 + 2] = b;
      luma[i] = (r * 77 + g * 150 + b * 29) >> 8; // as frameToLuma's BGRA path
    }
  }
  return Frame(RgbImage(w, h, rgb), LumaImage(w, h, luma));
}

/// A frame from PNG (or JPEG) bytes.
Frame decodeFrame(Uint8List bytes) => frameFromImage(img.decodeImage(bytes)!);

/// As frameToLuma: sampled (not averaged) down by [step].
LumaImage downsample(LumaImage l, double step) {
  if (step <= 1) return l;
  final w = (l.width / step).floor(), h = (l.height / step).floor();
  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      out[y * w + x] = l.pixels[(y * step).floor() * l.width + (x * step).floor()];
    }
  }
  return LumaImage(w, h, out);
}

TargetCalibration calibrationOf(Map<String, dynamic> board, int w, int h) {
  double n(dynamic v) => (v as num).toDouble();
  final c = board['centre'] as List, r = board['outerRadii'] as List, bull = board['bull'] as List;
  final cx = n(c[0]), cy = n(c[1]), bx = n(bull[0]), by = n(bull[1]);
  final angle = n(board['angleDeg']) * math.pi / 180;
  Ellipse at(double k) => Ellipse(
      cx: bx + (cx - bx) * k, cy: by + (cy - by) * k, semiMajor: n(r[0]) * k, semiMinor: n(r[1]) * k, angle: angle);
  return TargetCalibration(
      imageWidth: w, imageHeight: h, boundaries: {for (final k in const [0.2, 0.4, 0.6, 0.8]) k: at(k)}, outer: at(1));
}

// ---- helpers on pixel sets (indices y*w+x in a w-wide frame) ----

double px(int i, int w) => (i % w).toDouble();
double py(int i, int w) => (i ~/ w).toDouble();

/// The centre of the pixels within 1 px of the [pct] percentile of [key].
Point2? endOf(Iterable<int> pixels, int w, double Function(int) key, {double pct = 0.02}) {
  final list = pixels.toList();
  if (list.isEmpty) return null;
  final keys = [for (final i in list) key(i)]..sort();
  final limit = keys[(keys.length * pct).floor()] + 1;
  var sx = 0.0, sy = 0.0, k = 0;
  for (final i in list) {
    if (key(i) <= limit) {
      sx += px(i, w);
      sy += py(i, w);
      k++;
    }
  }
  return Point2(sx / k, sy / k);
}

Set<int> largestComponent(Set<int> pixels, int w) {
  final seen = <int>{};
  var best = <int>{};
  for (final s in pixels) {
    if (seen.contains(s)) continue;
    final comp = <int>{s};
    final queue = [s];
    seen.add(s);
    while (queue.isNotEmpty) {
      final i = queue.removeLast();
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final n = i + dy * w + dx;
          if (pixels.contains(n) && seen.add(n)) {
            comp.add(n);
            queue.add(n);
          }
        }
      }
    }
    if (comp.length > best.length) best = comp;
  }
  return best;
}

bool isSteel(RgbImage im, int i) {
  final r = im.pixels[i * 3], g = im.pixels[i * 3 + 1], b = im.pixels[i * 3 + 2];
  final maxC = math.max(r, math.max(g, b)), minC = math.min(r, math.min(g, b));
  if (maxC < 35) return false;
  return (maxC - minC) / maxC < 0.3; // GeometricEntryEstimator's steelSaturation
}

/// After / before per channel (how much a pixel darkened or brightened).
List<double> ratio(Frame before, Frame after, int i) => [
      for (var c = 0; c < 3; c++) (after.rgb.pixels[i * 3 + c] + 1) / (before.rgb.pixels[i * 3 + c] + 1),
    ];

// ---- what the calibration knife teaches ----

class Learned {
  Learned({required this.u, required this.length, required this.shadowRatio, required this.tolerance});

  /// Unit vector the shadow falls along (image px), null in flat light.
  final Point2? u;

  /// The calibration knife's shadow length (px), from the bull.
  final double length;

  /// Median after/before per channel over the shadow's pixels.
  final List<double>? shadowRatio;

  /// How far (relative) a pixel's ratio may be from [shadowRatio] and still be shadow.
  final double tolerance;

  bool isShadow(Frame before, Frame after, int i) {
    final r = shadowRatio;
    if (r == null) return false;
    final q = ratio(before, after, i);
    // Darker, with the board's own hue kept: q ≈ k·r for one k near 1.
    final k = (q[0] + q[1] + q[2]) / (r[0] + r[1] + r[2]);
    if (k > 1.6 || k < 0.55) return false; // much darker or lighter than the calibration's shadow
    var d = 0.0, n = 0;
    for (var c = 0; c < 3; c++) {
      // Hue is judged only on channels bright enough to measure (dark paint's
      // small values are mostly noise and JPEG colour blur).
      if (hueFloor > 0 && before.rgb.pixels[i * 3 + c] < hueFloor) continue;
      d += math.pow(q[c] / (k * r[c]) - 1, 2);
      n++;
    }
    if (n == 0) return q.reduce(math.max) < 0.85; // dark paint: darker is enough
    return math.sqrt(d / n) <= tolerance && q.reduce(math.max) < 0.95;
  }
}

Learned learn(Frame before, Frame calib, TargetCalibration cal, Point2 bull) {
  final w = calib.rgb.width;
  final shape = findNewObject(before.luma, calib.luma, cal, threshold: threshold);
  if (shape == null) return Learned(u: null, length: 0, shadowRatio: null, tolerance: 0);
  final c = shape.centroid;
  final dx = c.x - bull.x, dy = c.y - bull.y, len = math.sqrt(dx * dx + dy * dy);
  // How far the shape reaches from the bull at all: a straight knife in the
  // bull, seen face on, is a few px; anything beyond is shadow.
  final reach = [for (final i in shape.pixels) math.sqrt(math.pow(px(i, w) - bull.x, 2) + math.pow(py(i, w) - bull.y, 2))]
    ..sort();
  final far = reach[(reach.length * 0.98).floor()];
  final ringPx = cal.outer.semiMinor * 0.2; // one ring's width
  if (len < ringPx * 0.4 || far < ringPx * 0.8) {
    return Learned(u: null, length: 0, shadowRatio: null, tolerance: 0);
  }
  final u = Point2(dx / len, dy / len);
  double along(int i) => (px(i, w) - bull.x) * u.x + (py(i, w) - bull.y) * u.y;
  final alongs = [for (final i in shape.pixels) along(i)]..sort();
  final length = alongs[(alongs.length * 0.98).floor()];
  // Shadow pixels: the far part of the shape, clear of the knife itself.
  final shadow = [for (final i in shape.pixels) if (along(i) > length * 0.35) i];
  final ratios = [for (final i in shadow) ratio(before, calib, i)];
  List<double> median(int ch) => [for (final r in ratios) r[ch]]..sort();
  final r = [for (var ch = 0; ch < 3; ch++) median(ch)[ratios.length ~/ 2]];
  final spread = <double>[];
  for (final q in ratios) {
    final k = (q[0] + q[1] + q[2]) / (r[0] + r[1] + r[2]);
    var d = 0.0;
    for (var ch = 0; ch < 3; ch++) {
      d += math.pow(q[ch] / (k * r[ch]) - 1, 2);
    }
    spread.add(math.sqrt(d / 3));
  }
  spread.sort();
  final tol = math.max(0.06, spread[(spread.length * 0.95).floor()] * 1.5);
  return Learned(u: u, length: length, shadowRatio: r, tolerance: tol);
}

// ---- the methods ----

Point2? nearestBull(Iterable<int> pixels, int w, Point2 bull) =>
    endOf(pixels, w, (i) => math.sqrt(math.pow(px(i, w) - bull.x, 2) + math.pow(py(i, w) - bull.y, 2)));

Map<String, Point2?> estimate(
    Frame before, Frame after, TargetCalibration cal, Point2 bull, Learned learned, double appStep) {
  final w = after.rgb.width;
  final out = <String, Point2?>{};

  // A: the app's own path, on its 320-wide brightness frame.
  final bA = downsample(before.luma, appStep), aA = downsample(after.luma, appStep);
  final objA = findNewObject(bA, aA, cal, threshold: threshold);
  out['A'] = objA == null ? null : faceOnEntry(objA, cal).point;

  final obj = findNewObject(before.luma, after.luma, cal, threshold: threshold);
  if (obj == null) {
    for (final m in ['Af', 'B', 'C', 'D', 'E']) {
      out[m] = null;
    }
    return out;
  }
  out['Af'] = faceOnEntry(obj, cal).point;

  // B: steel only.
  final steel = largestComponent({for (final i in obj.pixels) if (isSteel(after.rgb, i)) i}, w);
  out['B'] = nearestBull(steel.length >= math.max(6, obj.area * 0.05) ? steel : obj.pixels, w, bull);

  final u = learned.u;
  if (u == null) {
    // Flat light: nothing to learn, nearest the bull as today.
    out['C'] = out['D'] = out['E'] = out['Af'];
    return out;
  }
  double along(int i) => px(i, w) * u.x + py(i, w) * u.y;

  // C: the shadow's tip, stepped back by the calibrated length.
  final alongs = [for (final i in obj.pixels) along(i)]..sort();
  final tipT = alongs[(alongs.length * 0.98).floor()];
  final tip = endOf(obj.pixels, w, (i) => tipT - along(i), pct: 0.0)!;
  out['C'] = Point2(tip.x - u.x * learned.length, tip.y - u.y * learned.length);

  // D/E: label each pixel.
  final shadow = <int>{}, knife = <int>{};
  for (final i in obj.pixels) {
    (learned.isShadow(before, after, i) ? shadow : knife).add(i);
  }
  final knifeMain = largestComponent(knife, w);
  out['E'] = knifeMain.length >= 4 ? nearestBull(knifeMain, w, bull) : nearestBull(obj.pixels, w, bull);
  // Knife pixels touching shadow pixels: the junction. The shadow starts at
  // the entry and runs along u, so take the junction's up-sun end.
  bool touchesShadow(int i) {
    for (var dy = -2; dy <= 2; dy++) {
      for (var dx = -2; dx <= 2; dx++) {
        if (shadow.contains(i + dy * w + dx)) return true;
      }
    }
    return false;
  }

  final junction = [for (final i in knife) if (touchesShadow(i)) i];
  if (junction.length >= 2 && shadow.length >= 4) {
    out['D'] = endOf(junction, w, along);
  } else if (shadow.length >= 4) {
    out['D'] = endOf(shadow, w, along);
  } else {
    out['D'] = out['E'];
  }
  return out;
}


// ======== Round 2 (gaps 1-3) ========

/// Downsample an RGB frame by [f] (>= 1), averaging each block, as a camera
/// streaming at a lower resolution would.
Frame shrink(Frame src, double f) {
  if (f <= 1.0001) return src;
  final sw = src.rgb.width, sh = src.rgb.height;
  final w = (sw / f).floor(), h = (sh / f).floor();
  final rgb = Uint8List(w * h * 3), luma = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    final y0 = (y * f).floor(), y1 = math.max(y0 + 1, ((y + 1) * f).floor());
    for (var x = 0; x < w; x++) {
      final x0 = (x * f).floor(), x1 = math.max(x0 + 1, ((x + 1) * f).floor());
      var r = 0, g = 0, b = 0, n = 0;
      for (var yy = y0; yy < y1 && yy < sh; yy++) {
        for (var xx = x0; xx < x1 && xx < sw; xx++) {
          final i = (yy * sw + xx) * 3;
          r += src.rgb.pixels[i];
          g += src.rgb.pixels[i + 1];
          b += src.rgb.pixels[i + 2];
          n++;
        }
      }
      final o = y * w + x;
      rgb[o * 3] = r ~/ n;
      rgb[o * 3 + 1] = g ~/ n;
      rgb[o * 3 + 2] = b ~/ n;
      luma[o] = ((r ~/ n) * 77 + (g ~/ n) * 150 + (b ~/ n) * 29) >> 8;
    }
  }
  return Frame(RgbImage(w, h, rgb), LumaImage(w, h, luma));
}

Map<String, dynamic> scaledBoard(Map<String, dynamic> b, double s) {
  List<double> sc(List l) => [for (final v in l) (v as num).toDouble() * s];
  return {'centre': sc(b['centre'] as List), 'outerRadii': sc(b['outerRadii'] as List), 'angleDeg': b['angleDeg'],
    'bull': sc(b['bull'] as List)};
}

/// Changed by colour (largest channel, as GeometricEntryEstimator) or brightness.
bool rgbChanged(Frame a, Frame b, int i, int thr) {
  var m = 0;
  for (var c = 0; c < 3; c++) {
    m = math.max(m, (a.rgb.pixels[i * 3 + c] - b.rgb.pixels[i * 3 + c]).abs());
  }
  return m > thr;
}

/// The new object, knife and shadow together: changed pixels (colour or
/// brightness) within the board's search area and [box] (if given); the
/// largest shape touching the board, plus any other shape within [gap] px of
/// what is kept (a knife and its shadow are one object, but the knife can hide
/// the start of its shadow, or match the board's brightness).
Set<int> newShapeMerged(Frame before, Frame after, TargetCalibration cal,
    {int thr = 20, required double gap, (int, int, int, int)? box, int minPart = 3, double? smoothThr}) {
  final w = after.rgb.width, h = after.rgb.height;
  final board = cal.shape.rescaled(w / cal.imageWidth);
  final c = board.centre;
  final half = cal.outer.semiMajor * w / cal.imageWidth * 1.5;
  var x0 = math.max(0, (c.x - half).floor()), x1 = math.min(w, (c.x + half).ceil());
  var y0 = math.max(0, (c.y - half).floor()), y1 = math.min(h, (c.y + half).ceil());
  if (box != null) {
    x0 = math.max(x0, box.$1);
    y0 = math.max(y0, box.$2);
    x1 = math.min(x1, box.$3);
    y1 = math.min(y1, box.$4);
  }
  final changed = <int>{};
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final i = y * w + x;
      if (board.reach(Point2(x.toDouble(), y.toDouble())) > 1.5) continue;
      if (rgbChanged(before, after, i, thr) || (smoothThr != null && smoothDiff(before, after, x, y) > smoothThr)) {
        changed.add(i);
      }
    }
  }
  // Components.
  final comps = <Set<int>>[];
  final seen = <int>{};
  for (final s in changed) {
    if (seen.contains(s)) continue;
    final comp = <int>{s};
    final q = [s];
    seen.add(s);
    while (q.isNotEmpty) {
      final i = q.removeLast();
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final n = i + dy * w + dx;
          if (changed.contains(n) && seen.add(n)) {
            comp.add(n);
            q.add(n);
          }
        }
      }
    }
    if (comp.length >= minPart) comps.add(comp);
  }
  if (comps.isEmpty) return {};
  bool touches(Set<int> s) => s.any((i) => board.reach(Point2(px(i, w), py(i, w))) <= 1.05);
  comps.sort((a, b) => b.length.compareTo(a.length));
  final main = comps.firstWhere(touches, orElse: () => <int>{});
  if (main.isEmpty) return {};
  final kept = {...main};
  final rest = [for (final s in comps) if (!identical(s, main)) s];
  var grew = true;
  final g2 = gap * gap;
  while (grew) {
    grew = false;
    for (final s in [...rest]) {
      // Close to anything kept? (bounding-box test first)
      var near = false;
      for (final i in s) {
        final xi = px(i, w), yi = py(i, w);
        for (var dy = -gap.ceil(); dy <= gap.ceil() && !near; dy++) {
          for (var dx = -gap.ceil(); dx <= gap.ceil(); dx++) {
            if (dx * dx + dy * dy > g2) continue;
            final xx = xi + dx, yy = yi + dy;
            if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
            if (kept.contains((yy * w + xx).toInt())) {
              near = true;
              break;
            }
          }
        }
        if (near) break;
      }
      if (near) {
        kept.addAll(s);
        rest.remove(s);
        grew = true;
      }
    }
  }
  return kept;
}

class Learned2 {
  Learned2(this.shadow, this.lean, this.leanLength, this.ringPx, [this.smoothThr]);

  /// The smoothed-difference level above the picture's own noise, measured
  /// on the calibration pair away from the calibration knife (null: off).
  final double? smoothThr;
  final Learned shadow;

  /// Unit vector a straight knife's own picture runs along from where it went
  /// in (perspective: away from the board's point straight in front of the
  /// camera), from the calibration knife's own (not shadow) pixels.
  final Point2? lean;
  final double leanLength;
  final double ringPx;

  /// Round 5: the lean from the locked board's shape (null: the calibration
  /// knife's lean above), for a knife standing [geomOut] x the outer ring's
  /// radius out of the board.
  BoardGeom? geom;
  double geomOut = 0.6;

  /// Round 8: the calibration knife's width at the board end over its width
  /// at the far end (below 1: this knife's tip end looks narrower), null when
  /// it couldn't be measured.
  double? taper;
}

/// The knife's width at each end of [e]: per 1 px slice across the axis, the
/// outer extent (so the handle's holes and the cord's texture don't thin it),
/// then the median over the slices in the end [frac] of its length.
(double, double) endWidths(Iterable<int> pix, int w, Ends e, {double frac = 0.3}) {
  final v = e.axis;
  final n = Point2(-v.y, v.x);
  final ta = e.a.x * v.x + e.a.y * v.y, tb = e.b.x * v.x + e.b.y * v.y;
  final lo = math.min(ta, tb), hi = math.max(ta, tb), len = math.max(1.0, hi - lo);
  final slices = <int, (double, double)>{};
  for (final i in pix) {
    final x = px(i, w), y = py(i, w);
    final t = x * v.x + y * v.y, s = x * n.x + y * n.y;
    final k = t.round();
    final o = slices[k];
    slices[k] = o == null ? (s, s) : (math.min(o.$1, s), math.max(o.$2, s));
  }
  double med(bool Function(double) inEnd) {
    final ws = [for (final en in slices.entries) if (inEnd(en.key.toDouble())) en.value.$2 - en.value.$1 + 1]..sort();
    return ws.isEmpty ? 0 : ws[ws.length ~/ 2];
  }
  final wLo = med((t) => t <= lo + frac * len), wHi = med((t) => t >= hi - frac * len);
  return ta <= tb ? (wLo, wHi) : (wHi, wLo);
}

/// What the calibration knife teaches, from the merged shape: the shadow (as
/// [learn]) and the knife's own lean.
Learned2 learn2(Frame before, Frame calib, TargetCalibration cal, Point2 bull) {
  final w = calib.rgb.width;
  final ringPx = cal.outer.semiMinor * calib.rgb.width / cal.imageWidth * 0.2;
  // Smoothing helps only when a ring is wide in the picture (the board's size
  // is known from locking it); on a small board it blurs the shadow's edge.
  final smoothThr = useSmooth && ringPx >= smoothMinRing ? noiseLevel(before, calib, cal, bull) : null;
  final shape = newShapeMerged(before, calib, cal, gap: math.max(3, ringPx * 0.3), smoothThr: smoothThr);
  // Shadow: the same learning as [learn], on the merged shape.
  final board = cal.shape.rescaled(w / cal.imageWidth);
  final sh = learnFrom(before, calib, shape, bull, ringPx,
      onBoard: boardOnly ? (i) => board.reach(Point2(px(i, w), py(i, w))) <= 1.0 : null);
  final knife = cleanKnife({for (final i in shape) if (!sh.isShadow(before, calib, i) && !(faintBand > 0 && isFaint(before, calib, i))) i},
      w, math.max(3, ringPx * 0.3));
  if (knife.length < 3) return Learned2(sh, null, 0, ringPx, smoothThr);
  // Lean: from the bull to the knife's own pixels' centroid.
  var sx = 0.0, sy = 0.0;
  for (final i in knife) {
    sx += px(i, w);
    sy += py(i, w);
  }
  final dx = sx / knife.length - bull.x, dy = sy / knife.length - bull.y;
  final len = math.sqrt(dx * dx + dy * dy);
  if (len < 0.5) return Learned2(sh, null, 0, ringPx, smoothThr);
  var u = Point2(dx / len, dy / len);
  var along = [for (final i in knife) (px(i, w) - bull.x) * u.x + (py(i, w) - bull.y) * u.y]..sort();
  if (leanFar > 0) {
    // The outer part of the knife (the handle, in the air) is the cleanest:
    // take the lean from the pixels beyond [leanFar] of its reach.
    final reach = along[(along.length * 0.98).floor()];
    var fx = 0.0, fy = 0.0, n = 0;
    for (final i in knife) {
      final ex = px(i, w) - bull.x, ey = py(i, w) - bull.y;
      if (math.sqrt(ex * ex + ey * ey) < reach * leanFar) continue;
      fx += ex;
      fy += ey;
      n++;
    }
    final fl = math.sqrt(fx * fx + fy * fy);
    if (n >= 3 && fl > 0) {
      u = Point2(fx / fl, fy / fl);
      along = [for (final i in knife) (px(i, w) - bull.x) * u.x + (py(i, w) - bull.y) * u.y]..sort();
    }
  }
  final l = Learned2(sh, u, along[(along.length * 0.98).floor()], ringPx, smoothThr);
  final e = endsOf(knife, w);
  if (e != null && e.length >= 4) {
    final (wa, wb) = endWidths(knife, w, e);
    double d(Point2 p) => (p.x - bull.x) * (p.x - bull.x) + (p.y - bull.y) * (p.y - bull.y);
    final aIn = d(e.a) < d(e.b);
    final wIn = aIn ? wa : wb, wOut = aIn ? wb : wa;
    if (wIn > 0 && wOut > 0) l.taper = wIn / wOut;
  }
  return l;
}

/// [learn]'s shadow learning on a given shape (merged, any resolution).
Learned learnFrom(Frame before, Frame calib, Set<int> shape, Point2 bull, double ringPx, {bool Function(int)? onBoard}) {
  final w = calib.rgb.width;
  if (shape.isEmpty) return Learned(u: null, length: 0, shadowRatio: null, tolerance: 0);
  var sx = 0.0, sy = 0.0;
  for (final i in shape) {
    sx += px(i, w);
    sy += py(i, w);
  }
  final dx = sx / shape.length - bull.x, dy = sy / shape.length - bull.y, len = math.sqrt(dx * dx + dy * dy);
  final reach = [for (final i in shape) math.sqrt(math.pow(px(i, w) - bull.x, 2) + math.pow(py(i, w) - bull.y, 2))]
    ..sort();
  final far = reach[(reach.length * 0.98).floor()];
  if (len < ringPx * 0.4 || far < ringPx * 0.8) return Learned(u: null, length: 0, shadowRatio: null, tolerance: 0);
  final u = Point2(dx / len, dy / len);
  double along(int i) => (px(i, w) - bull.x) * u.x + (py(i, w) - bull.y) * u.y;
  final alongs = [for (final i in shape) along(i)]..sort();
  final length = alongs[(alongs.length * 0.98).floor()];
  // The shadow's look is learned on the board's face only: where it runs onto
  // the bark or the fence, a surface facing another way darkens differently.
  final shadow = [for (final i in shape) if (along(i) > length * 0.35 && (onBoard == null || onBoard(i))) i];
  if (shadow.length < 4) return Learned(u: u, length: length, shadowRatio: null, tolerance: 0);
  final ratios = [for (final i in shadow) ratio(before, calib, i)];
  List<double> median(int ch) => [for (final r in ratios) r[ch]]..sort();
  final r = [for (var ch = 0; ch < 3; ch++) median(ch)[ratios.length ~/ 2]];
  final spread = <double>[];
  for (final q in ratios) {
    final k = (q[0] + q[1] + q[2]) / (r[0] + r[1] + r[2]);
    var d = 0.0;
    for (var ch = 0; ch < 3; ch++) {
      d += math.pow(q[ch] / (k * r[ch]) - 1, 2);
    }
    spread.add(math.sqrt(d / 3));
  }
  spread.sort();
  return Learned(u: u, length: length, shadowRatio: r, tolerance: math.max(0.06, spread[(spread.length * 0.95).floor()] * 1.5));
}

/// Round 2 settings (env for the sweep).
const straightFactor = 0.8;
const widthRatio = 0.92;
const cueOrder = 'a'; // round 3's contact cue, then the lean
const hueFloor = 45;
const boardOnly = true;
const contactMargin = 0.015;
const coreNeighbours = 3;
const useSmooth = true;
const faintBand = 0.08;
const smoothMinRing = 22.0;
const alignCos = 0.95;
const leanFar = 0.0;
const contactSkipsShadow = true;
const smoothFactor = 1.6;

/// Round 6: a slanted knife's entry is where its line meets its shadow's line
/// (false: round 5's rule, for the harness to compare against).
var useLineMeeting = true;

/// The harness can look inside [estimate2]: when set, it is filled with the
/// shape, its colour labels, the knife's ends and the lean.
Map<String, dynamic>? estimate2Probe;

class Ends {
  Ends(this.a, this.b, this.length, this.axis);
  final Point2 a, b; // the two ends' centres (a: low end along axis)
  final double length;
  final Point2 axis;
}

/// The principal axis of [pix] and the centres of its two ends.
Ends? endsOf(List<int> pix, int w) {
  if (pix.length < 3) return null;
  var mx = 0.0, my = 0.0;
  for (final i in pix) {
    mx += px(i, w);
    my += py(i, w);
  }
  mx /= pix.length;
  my /= pix.length;
  var sxx = 0.0, syy = 0.0, sxy = 0.0;
  for (final i in pix) {
    final dx = px(i, w) - mx, dy = py(i, w) - my;
    sxx += dx * dx;
    syy += dy * dy;
    sxy += dx * dy;
  }
  final ang = 0.5 * math.atan2(2 * sxy, sxx - syy);
  final v = Point2(math.cos(ang), math.sin(ang));
  double t(int i) => (px(i, w) - mx) * v.x + (py(i, w) - my) * v.y;
  final a = endOf(pix, w, t)!, b = endOf(pix, w, (i) => -t(i))!;
  final ts = [for (final i in pix) t(i)]..sort();
  return Ends(a, b, ts[(ts.length * 0.98).floor()] - ts[(ts.length * 0.02).floor()], v);
}

/// Mean width across the axis over the end quarter at each end, and the share
/// of steel there: (widthA, widthB, steelA, steelB).
(double, double, double, double) endLooks(List<int> pix, int w, Ends e, RgbImage after) {
  final v = e.axis, n = Point2(-v.y, v.x);
  final mx = (e.a.x + e.b.x) / 2, my = (e.a.y + e.b.y) / 2;
  final half = e.length / 2;
  final slicesA = <int, (double, double)>{}, slicesB = <int, (double, double)>{};
  var steelA = 0, steelB = 0, nA = 0, nB = 0;
  for (final i in pix) {
    final dx = px(i, w) - mx, dy = py(i, w) - my;
    final t = dx * v.x + dy * v.y, s = dx * n.x + dy * n.y;
    final ta = (e.a.x - mx) * v.x + (e.a.y - my) * v.y; // sign of a's end
    final fromA = ta < 0 ? t + half : half - t;
    final slice = t.round();
    if (fromA < e.length * 0.3) {
      final o = slicesA[slice] ?? (s, s);
      slicesA[slice] = (math.min(o.$1, s), math.max(o.$2, s));
      nA++;
      if (isSteel(after, i)) steelA++;
    } else if (fromA > e.length * 0.7) {
      final o = slicesB[slice] ?? (s, s);
      slicesB[slice] = (math.min(o.$1, s), math.max(o.$2, s));
      nB++;
      if (isSteel(after, i)) steelB++;
    }
  }
  double mean(Map<int, (double, double)> m) =>
      m.isEmpty ? 0 : m.values.map((p) => p.$2 - p.$1 + 1).reduce((a, b) => a + b) / m.length;
  return (mean(slicesA), mean(slicesB), nA == 0 ? 0 : steelA / nA, nB == 0 ? 0 : steelB / nB);
}

/// Round 2 methods, on one frame pair at one resolution. Points are in that
/// frame's pixels.
///   E2 = E on the merged shape
///   F  = the knife's end against the calibrated lean
///   G  = F, except a long (slanted) knife picks its end by shadow, colour,
///        then width, before falling back to the lean
///   H  = G, and with no knife pixels seen, the shadow's tip minus its length
Map<String, Point2?> estimate2(Frame before, Frame after, TargetCalibration cal, Point2 bull, Learned2 l,
    {(int, int, int, int)? box, String? order, double? straight}) {
  final cues = order ?? cueOrder;
  final w = after.rgb.width;
  final shape = newShapeMerged(before, after, cal, gap: math.max(3, l.ringPx * 0.3), box: box, smoothThr: l.smoothThr);
  final out = <String, Point2?>{};
  if (shape.length < 4) return {'E2': null, 'F': null, 'G': null, 'H': null};
  final sh = l.shadow;
  final shadow = <int>{}, knife = <int>{};
  for (final i in shape) {
    if (faintBand > 0 && isFaint(before, after, i)) continue; // a rim of the smoothed change: neither
    (sh.isShadow(before, after, i) ? shadow : knife).add(i);
  }
  final knifeMain = largestComponent(knife, w);
  out['E2'] = knifeMain.length >= 4 ? nearestBull(knifeMain, w, bull) : nearestBull(shape, w, bull);

  // Knife pixels: every knife-labelled part of reasonable size (the blade and
  // handle can separate when one matches the board).
  final kp = cleanKnife(knife, w, math.max(3, l.ringPx * 0.3));
  var lean0 = l.lean;
  var leanLength = l.leanLength;
  final g = l.geom;
  if (g != null && kp.isNotEmpty) {
    var sx = 0.0, sy = 0.0;
    for (final i in kp) {
      sx += px(i, w);
      sy += py(i, w);
    }
    final (d, len) = g.leanAt(Point2(sx / kp.length, sy / kp.length), l.geomOut);
    lean0 = d;
    leanLength = len;
  }
  final lean = lean0;
  Point2? againstLean(List<int> pix) =>
      lean == null ? nearestBull(pix, w, bull) : endOf(pix, w, (i) => px(i, w) * lean.x + py(i, w) * lean.y);
  if (kp.isEmpty) {
    out['F'] = out['G'] = nearestBull(shape, w, bull);
    final u = sh.u;
    if (u != null && shadow.isNotEmpty) {
      final al = [for (final i in shadow) px(i, w) * u.x + py(i, w) * u.y]..sort();
      final tipT = al[(al.length * 0.98).floor()];
      final tip = endOf(shadow, w, (i) => tipT - (px(i, w) * u.x + py(i, w) * u.y), pct: 0)!;
      out['H'] = Point2(tip.x - u.x * sh.length, tip.y - u.y * sh.length);
    } else {
      out['H'] = out['G'];
    }
    return out;
  }
  out['F'] = againstLean(kp);
  final e = endsOf(kp, w);
  final straightLen = leanLength * (straight ?? straightFactor) + 3;
  estimate2Probe?.addAll({
    'shape': shape, 'shadow': shadow, 'knife': knife, 'kp': kp, 'ends': e, 'lean': lean, 'straightLen': straightLen,
  });
  // Round 6: the knife and its cast shadow are both pictures of lines through
  // the cut, so where the two lines meet is the entry, even when the thin
  // blade tip and the shadow's thin start near the cut are lost (taken for
  // shadow, or too faint to count). Only for a slanted knife: a straight one's
  // short picture gives a poor line.
  if (useLineMeeting && e != null && e.length > straightLen) {
    final meet = lineMeeting(kp, shadow, w, l.ringPx);
    if (meet != null) {
      out['G'] = out['H'] = meet;
      return out;
    }
  }
  if (e == null || e.length <= straightLen) {
    out['G'] = out['H'] = out['F'];
    return out;
  }
  // Slanted: which end went in? Cues in [cueOrder]: s = shadow (the end
  // nearer the shadow's up-sun start), c = colour (the steel end), w = width
  // (the thinner end: the blade seen edge on, further from the camera).
  Point2? pick;
  final u = sh.u;
  final (wa, wb, sa, sb) = endLooks(kp, w, e, after.rgb);
  for (final cue in cues.split('')) {
    if (pick != null) break;
    if (cue == 's' && u != null && shadow.length >= 4) {
      final s0 = endOf(shadow, w, (i) => px(i, w) * u.x + py(i, w) * u.y)!;
      double d(Point2 p) => math.pow(p.x - s0.x, 2) + math.pow(p.y - s0.y, 2).toDouble();
      final da = d(e.a), db = d(e.b);
      if (math.min(da, db) < 0.6 * math.max(da, db)) pick = da < db ? e.a : e.b;
    } else if (cue == 'c' && (sa - sb).abs() > 0.4) {
      pick = sa > sb ? e.a : e.b;
    } else if (cue == 'w' && math.min(wa, wb) < widthRatio * math.max(wa, wb)) {
      pick = wa < wb ? e.a : e.b;
    } else if (cue == 'a') {
      // Contact: the board darkens round the cut (its contact shadow, and in
      // sun where the cast shadow starts); the handle end is in the air.
      final skip = contactSkipsShadow ? {...knife, ...shadow} : knife;
      final da = darkeningNear(before, after, e.a, skip, l.ringPx), db = darkeningNear(before, after, e.b, skip, l.ringPx);
      if ((da - db).abs() > contactMargin) pick = da > db ? e.a : e.b;
    }
    else if (cue == 'd') {
      // As 'c', but only when the knife lines up with the learned shadow
      // direction (Nigel's case: a knife slanting toward the sun).
      final su = l.shadow.u;
      if (su != null) {
        final ax = e.b.x - e.a.x, ay = e.b.y - e.a.y, n = math.sqrt(ax * ax + ay * ay);
        if (n > 0 && ((ax * su.x + ay * su.y) / n).abs() >= alignCos) {
          final da = darkeningNear(before, after, e.a, knife, l.ringPx), db = darkeningNear(before, after, e.b, knife, l.ringPx);
          if ((da - db).abs() > contactMargin) pick = da > db ? e.a : e.b;
        }
      }
    }
    else if (cue == 'c') {
      // Contact counting the cast shadow too: the shadow starts at the cut,
      // while the handle's shadow lands away from the handle end.
      final da = darkeningNear(before, after, e.a, knife, l.ringPx), db = darkeningNear(before, after, e.b, knife, l.ringPx);
      if ((da - db).abs() > contactMargin) pick = da > db ? e.a : e.b;
    }
  }
  if (pick == null && lean != null) {
    double t(Point2 p) => p.x * lean.x + p.y * lean.y;
    pick = t(e.a) < t(e.b) ? e.a : e.b;
  }
  out['G'] = out['H'] = pick ?? out['F'];
  return out;
}


/// Knife-labelled pixels, cleaned: drop stray pixels (fewer than 3 knife
/// neighbours: mislabelled shadow edges), then keep the largest part and any
/// part of a useful size within [gap] of it (blade and handle can separate).
List<int> cleanKnife(Set<int> knife, int w, double gap) {
  final core = <int>{};
  for (final i in knife) {
    var n = 0;
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        if ((dx != 0 || dy != 0) && knife.contains(i + dy * w + dx)) n++;
      }
    }
    if (n >= coreNeighbours) core.add(i);
  }
  final comps = <Set<int>>[];
  final seen = <int>{};
  for (final s in core) {
    if (seen.contains(s)) continue;
    final comp = <int>{s};
    final q = [s];
    seen.add(s);
    while (q.isNotEmpty) {
      final i = q.removeLast();
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final n = i + dy * w + dx;
          if (core.contains(n) && seen.add(n)) {
            comp.add(n);
            q.add(n);
          }
        }
      }
    }
    comps.add(comp);
  }
  if (comps.isEmpty) return [];
  comps.sort((a, b) => b.length.compareTo(a.length));
  final main = comps.first;
  final out = [...main];
  final g = gap.ceil();
  for (final c in comps.skip(1)) {
    if (c.length < math.max(4, main.length * 0.15)) continue;
    final near = c.any((i) {
      for (var dy = -g; dy <= g; dy++) {
        for (var dx = -g; dx <= g; dx++) {
          if (main.contains(i + dy * w + dx)) return true;
        }
      }
      return false;
    });
    if (near) out.addAll(c);
  }
  return out;
}


/// How much darker the board got (1 - after/before brightness, mean) in a
/// small ring round [p], leaving out the knife's own pixels.
double darkeningNear(Frame before, Frame after, Point2 p, Set<int> knife, double ringPx) {
  final w = after.rgb.width, h = after.rgb.height;
  final r = math.max(3.0, ringPx * 0.18);
  var sum = 0.0, n = 0;
  for (var y = (p.y - r).floor(); y <= (p.y + r).ceil(); y++) {
    for (var x = (p.x - r).floor(); x <= (p.x + r).ceil(); x++) {
      if (x < 0 || y < 0 || x >= w || y >= h) continue;
      if ((x - p.x) * (x - p.x) + (y - p.y) * (y - p.y) > r * r) continue;
      final i = y * w + x;
      if (knife.contains(i)) continue;
      final b = before.luma.pixels[i] + 1, a = after.luma.pixels[i] + 1;
      sum += 1 - a / b;
      n++;
    }
  }
  return n == 0 ? 0 : sum / n;
}


/// Largest channel difference of the 3x3 means round (x, y).
double smoothDiff(Frame a, Frame b, int x, int y) {
  final w = a.rgb.width, h = a.rgb.height;
  var best = 0.0;
  for (var c = 0; c < 3; c++) {
    var sa = 0, sb = 0, n = 0;
    for (var dy = -1; dy <= 1; dy++) {
      final yy = y + dy;
      if (yy < 0 || yy >= h) continue;
      for (var dx = -1; dx <= 1; dx++) {
        final xx = x + dx;
        if (xx < 0 || xx >= w) continue;
        final i = (yy * w + xx) * 3 + c;
        sa += a.rgb.pixels[i];
        sb += b.rgb.pixels[i];
        n++;
      }
    }
    best = math.max(best, (sa - sb).abs() / n);
  }
  return best;
}

/// [smoothFactor] x the 99.5th percentile of the smoothed difference between
/// the empty board and the calibration picture, on the board away from the
/// calibration knife and its shadow (0.75-1.4 x the outer ring's radius,
/// leaving out anything that changed a lot): the picture's own noise.
double noiseLevel(Frame before, Frame calib, TargetCalibration cal, Point2 bull) {
  final w = calib.rgb.width, h = calib.rgb.height;
  final r = cal.outer.semiMajor * w / cal.imageWidth;
  final vals = <double>[];
  for (var y = 1; y < h - 1; y += 2) {
    for (var x = 1; x < w - 1; x += 2) {
      final d = math.sqrt(math.pow(x - bull.x, 2) + math.pow(y - bull.y, 2));
      if (d < 0.75 * r || d > 1.4 * r) continue;
      if (rgbChanged(before, calib, y * w + x, 20)) continue;
      vals.add(smoothDiff(before, calib, x, y));
    }
  }
  vals.sort();
  return math.max(4, vals[(vals.length * 0.995).floor()] * smoothFactor);
}


/// Whether a pixel's own colour hardly changed (every channel within
/// [faintBand]): in the shape only through the smoothed change (a rim).
bool isFaint(Frame before, Frame after, int i) {
  final q = ratio(before, after, i);
  return q.every((v) => (v - 1).abs() <= faintBand);
}


/// A line through a pixel set: its centre, unit direction and extent along it
/// (2nd to 98th percentile), or null when too few pixels.
({Point2 c, Point2 d, double t0, double t1})? fitLine(Iterable<int> pixels, int w) {
  final list = pixels.toList();
  if (list.length < 6) return null;
  var sx = 0.0, sy = 0.0;
  for (final i in list) {
    sx += px(i, w);
    sy += py(i, w);
  }
  final cx = sx / list.length, cy = sy / list.length;
  var xx = 0.0, xy = 0.0, yy = 0.0;
  for (final i in list) {
    final dx = px(i, w) - cx, dy = py(i, w) - cy;
    xx += dx * dx;
    xy += dx * dy;
    yy += dy * dy;
  }
  final ang = 0.5 * math.atan2(2 * xy, xx - yy);
  final d = Point2(math.cos(ang), math.sin(ang));
  final ts = [for (final i in list) (px(i, w) - cx) * d.x + (py(i, w) - cy) * d.y]..sort();
  return (c: Point2(cx, cy), d: d, t0: ts[(ts.length * 0.02).floor()], t1: ts[(ts.length * 0.98).floor()]);
}

/// Where the knife's line meets its shadow's line, when that point is at an
/// end of both (the cut is where the knife and its shadow both start), the
/// lines cross at [minAngleDeg] or more (15 cost black knives in low sun), and each is long enough to trust.
Point2? lineMeeting(List<int> knife, Set<int> shadow, int w, double ringPx, {double minAngleDeg = 25}) {
  final gap = math.max(3.0, ringPx * 0.3);
  final sh = cleanKnife(shadow, w, gap);
  final k = fitLine(knife, w), s = fitLine(sh, w);
  if (k == null || s == null) return null;
  if (k.t1 - k.t0 < 4 || s.t1 - s.t0 < ringPx * 0.4) return null;
  final cross = k.d.x * s.d.y - k.d.y * s.d.x;
  if (cross.abs() < math.sin(minAngleDeg * math.pi / 180)) return null;
  // k.c + a k.d = s.c + b s.d
  final dx = s.c.x - k.c.x, dy = s.c.y - k.c.y;
  final a = (dx * s.d.y - dy * s.d.x) / cross, b = (dx * k.d.y - dy * k.d.x) / cross;
  bool atEnd(double t, double t0, double t1) {
    final len = t1 - t0, slack = math.max(gap, len * 0.25);
    return (t >= t0 - gap && t <= t0 + slack) || (t <= t1 + gap && t >= t1 - slack);
  }
  if (!atEnd(a, k.t0, k.t1) || !atEnd(b, s.t0, s.t1)) return null;
  return Point2(k.c.x + a * k.d.x, k.c.y + a * k.d.y);
}
