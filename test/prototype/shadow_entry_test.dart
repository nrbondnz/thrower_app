// PROTOTYPE (reset plan ticket 15, "Proposal": the calibration knife tells us
// where the shadow falls). Branch prototype/shadow-entry; never merged.
//
// Reads the still scenes made by prototype/simulator's shadow_entry.py (format:
// SHADOW_FORMAT.md there) and compares ways of finding where a stuck knife went
// in on a face-on board, scored as the app scores (TargetMapping + KATTA):
//   O  the answer key's own entry point, scored as a point (the best any
//      point method can do; the key scores the blade's whole cut, higher ring)
//   A  today's faceOnEntry, on the app's 320-wide brightness frame
//   Af faceOnEntry on the full-resolution brightness frame
//   B  steel only (grey pixels), nearest the bull
//   C  calibration shadow vector: the shadow's tip minus its calibrated length
//   D  per-pixel knife/shadow labels learned from the calibration knife; the
//      entry where the knife meets its shadow (else the shadow's start, else
//      the knife's pixels nearest the bull)
//   E  D's labels, the knife's pixels nearest the bull
//
//   SHADOW_DIR=<...>/out/shadow_entry flutter test test/prototype/shadow_entry_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:thrower_app/scoring/target_model.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/entry_point.dart';
import 'package:thrower_app/vision/luma_image.dart';
import 'package:thrower_app/vision/rgb_image.dart';
import 'package:thrower_app/vision/target_calibration.dart';
import 'package:thrower_app/vision/target_mapping.dart';
import 'package:thrower_app/vision/throw_classifier.dart';

const methods = ['O', 'A', 'Af', 'B', 'C', 'D', 'E'];
const threshold = 12; // MotionDetector.minThreshold, the quietest a board gets

final dir = Platform.environment['SHADOW_DIR'] ??
    'C:/dev/flutter_projs/thrower_app-simulator-prototype/prototype/simulator/out/shadow_entry';

class Frame {
  Frame(this.rgb, this.luma);
  final RgbImage rgb;
  final LumaImage luma;
}

Frame load(String path) {
  final im = img.decodeJpg(File(path).readAsBytesSync())!;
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
    var d = 0.0;
    for (var c = 0; c < 3; c++) {
      d += math.pow(q[c] / (k * r[c]) - 1, 2);
    }
    return math.sqrt(d / 3) <= tolerance && q.reduce(math.max) < 0.95;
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

class Tally {
  int n = 0, exact = 0, high = 0, low = 0, missed = 0, ringsOff = 0;
  void add(int truth, int? got) {
    n++;
    if (got == null) {
      missed++;
      ringsOff += truth;
      low++;
      return;
    }
    if (got == truth) {
      exact++;
    } else if (got > truth) {
      high++;
    } else {
      low++;
    }
    ringsOff += (got - truth).abs();
    if (got == 0 && truth > 0) missed++;
  }

  String get pct => n == 0 ? '-' : '${(100 * exact / n).toStringAsFixed(0)}%';
  @override
  String toString() => '$pct exact, $ringsOff off ($high high, $low low)';
}

void main() {
  test('shadow entry prototype', () {
    final model = TargetModel.katta();
    final tallies = <String, Map<String, Tally>>{}; // group -> method -> tally
    final cases = <String>[];
    void count(String group, String m, int truth, int? got) =>
        ((tallies[group] ??= {})[m] ??= Tally()).add(truth, got);
    final csv = StringBuffer('framing,sun,index,ring,angle,pitch,yaw,knife,truth,${methods.join(',')}\n');

    for (final framing in ['full', 'small']) {
      for (final sun in ['left', 'right', 'upper-left', 'upper-right', 'high', 'overcast']) {
        final folder = '$dir/$framing/$sun';
        if (!File('$folder/key.json').existsSync()) continue;
        final key = jsonDecode(File('$folder/key.json').readAsStringSync()) as Map<String, dynamic>;
        final w = key['width'] as int, h = key['height'] as int;
        final cal = calibrationOf(key['board'] as Map<String, dynamic>, w, h);
        final bullL = (key['board'] as Map)['bull'] as List;
        final bull = Point2((bullL[0] as num).toDouble(), (bullL[1] as num).toDouble());
        // full: a crop of a 1920-wide frame (6 crop px per app px);
        // small: the current Simulation scenes' size, where the picture is the app's frame.
        final appStep = framing == 'full' ? (key['appScale'] as num).toDouble() : 1.0;
        final before = load('$folder/before.jpg');
        final learned = learn(before, load('$folder/calib.jpg'), cal, bull);
        final mapping = TargetMapping(cal);
        // ignore: avoid_print
        print('$framing/$sun: shadow ${learned.u == null ? "none (flat light)" : "along (${learned.u!.x.toStringAsFixed(2)}, ${learned.u!.y.toStringAsFixed(2)}), ${learned.length.toStringAsFixed(0)} px"}'
            ', ratio ${learned.shadowRatio?.map((v) => v.toStringAsFixed(2)).join("/")}, tol ${learned.tolerance.toStringAsFixed(2)}');
        for (final t in (key['throws'] as List).cast<Map<String, dynamic>>()) {
          final truth = t['score'] as int;
          final after = load('$folder/${t['file']}');
          final e = estimate(before, after, cal, bull, learned, appStep);
          final entry = t['entry'] as List;
          e['O'] = Point2((entry[0] as num).toDouble(), (entry[1] as num).toDouble());
          final scores = {for (final m in methods) m: e[m] == null ? null : model.scoreAt(mapping.toTarget(e[m]!))};
          final pitch = t['pitchDeg'] as int, yaw = t['yawDeg'] as int;
          final slant = pitch == 0 && yaw == 0 ? 'straight' : (pitch.abs() + yaw.abs() <= 15 ? '15°' : '30°');
          final lit = sun == 'overcast' ? 'overcast' : (sun == 'high' ? 'high sun' : 'low/side sun');
          final angle = ((t['angleDeg'] as num).toDouble() % 360 + 360) % 360;
          // Nigel's case: a knife on the sunny side, its shadow towards the bull.
          final sunnySide = (sun.contains('left') && angle > 135 && angle < 225) ||
              (sun.contains('right') && (angle < 45 || angle > 315));
          for (final m in methods) {
            count('all $framing', m, truth, scores[m]);
            count('$framing $sun', m, truth, scores[m]);
            count('$framing $slant', m, truth, scores[m]);
            count('$framing $lit', m, truth, scores[m]);
            if (sunnySide && (truth == 3 || truth == 4)) {
              count('$framing sunny side ring 3-4 ${yaw < 0 && sun.contains('left') || yaw > 0 && sun.contains('right') ? "slanting to the sun" : (slant == 'straight' ? 'straight' : 'other slant')}', m, truth, scores[m]);
            }
          }
          csv.writeln('$framing,$sun,${t['index']},${t['ring']},${angle.round()},$pitch,$yaw,${t['knife']},$truth,'
              '${methods.map((m) => scores[m] ?? '').join(',')}');
          if (sunnySide && truth >= 3 && truth <= 4 && pitch == 0 && (yaw == 0 || yaw.abs() == 30) && framing == 'full') {
            cases.add('$sun #${t['index']} ring $truth yaw $yaw: ${methods.map((m) => '$m=${scores[m]}').join(' ')}');
          }
        }
      }
    }
    final out = StringBuffer();
    out.writeln('| group | ${methods.join(' | ')} |');
    out.writeln('|---|${methods.map((_) => '---').join('|')}|');
    for (final g in tallies.keys) {
      out.writeln('| $g (${tallies[g]!['O']!.n}) | ${methods.map((m) => tallies[g]![m]!.pct).join(' | ')} |');
    }
    out.writeln();
    for (final g in tallies.keys.where((g) => g.startsWith('all') || g.contains('sunny'))) {
      out.writeln('$g:');
      for (final m in methods) {
        out.writeln('  $m: ${tallies[g]![m]}');
      }
    }
    out.writeln('\nNigel\'s cases (full framing, straight or yaw 30, sunny side, ring 3-4):');
    cases.forEach(out.writeln);
    // ignore: avoid_print
    print(out);
    final scratch = Platform.environment['SHADOW_OUT'];
    if (scratch != null) {
      File('$scratch/shadow_results.md').writeAsStringSync(out.toString());
      File('$scratch/shadow_results.csv').writeAsStringSync(csv.toString());
    }
  }, timeout: const Timeout(Duration(minutes: 30)));
}
