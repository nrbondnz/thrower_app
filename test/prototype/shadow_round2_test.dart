// PROTOTYPE (reset plan ticket 15), round 2: the three gaps.
//   SHADOW_OUT=<scratch> flutter test test/prototype/shadow_round2_test.dart
// Methods (shadow_lib.dart): A (today's, app frame), E (round 1's best),
// E2, F, G, H (round 2) on the full-resolution picture; and G, H with the
// entry found on a crop round the shape, the motion found on the app's
// 320-wide frame, the camera streaming at 1080 or 640 wide.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/scoring/target_model.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/target_calibration.dart';
import 'package:thrower_app/vision/target_mapping.dart';
import 'package:thrower_app/vision/throw_classifier.dart';

import 'shadow_lib.dart';

class T {
  int n = 0, exact = 0, high = 0, low = 0, off = 0;
  void add(int truth, int? got) {
    n++;
    final g = got ?? 0;
    if (g == truth) {
      exact++;
    } else if (g > truth) {
      high++;
    } else {
      low++;
    }
    off += (g - truth).abs();
  }

  String get pct => n == 0 ? '-' : '${(100 * exact / n).toStringAsFixed(0)}%';
}

void main() {
  // A harness, not a check: runs only when asked (PROTOTYPE=1).
  if (Platform.environment['PROTOTYPE'] != '1') {
    test('shadow-entry harness (set PROTOTYPE=1 to run)', () {}, skip: 'prototype harness');
    return;
  }
  test('round 2', () {
    final model = TargetModel.katta();
    final tallies = <String, Map<String, T>>{};
    final methodsSeen = <String>[];
    void count(String g, String m, int truth, int? got) {
      if (!methodsSeen.contains(m)) methodsSeen.add(m);
      ((tallies[g] ??= {})[m] ??= T()).add(truth, got);
    }

    final timing = <String, List<int>>{}, cropPx = <String, List<int>>{};
    final csv = StringBuffer();
    final only = Platform.environment['ONLY']; // e.g. "full/high"
    for (final framing in ['full', 'small']) {
      for (final sun in ['left', 'right', 'upper-left', 'upper-right', 'high', 'overcast']) {
        if (only != null && only != '$framing/$sun') continue;
        final folder = '$dir/$framing/$sun';
        final key = jsonDecode(File('$folder/key.json').readAsStringSync()) as Map<String, dynamic>;
        final w = key['width'] as int, h = key['height'] as int;
        final boardKey = key['board'] as Map<String, dynamic>;
        final cal = calibrationOf(boardKey, w, h);
        final bl = boardKey['bull'] as List;
        final bull = Point2((bl[0] as num).toDouble(), (bl[1] as num).toDouble());
        final appStep = framing == 'full' ? (key['appScale'] as num).toDouble() : 1.0;
        final mapping = TargetMapping(cal);
        final before = load('$folder/before.jpg'), calib = load('$folder/calib.jpg');
        final learned1 = learn(before, calib, cal, bull);
        final learned = learn2(before, calib, cal, bull);
        // Lower stream resolutions (full framing: the crop is 1/4 of a 1920 frame).
        final res = <String, double>{if (framing == 'full') ...{'1080': 1920 / 1080, '640': 1920 / 640}};
        final low = <String, (Frame, TargetCalibration, Point2, Learned2, TargetMapping)>{};
        for (final MapEntry(key: name, value: f) in res.entries) {
          final b2 = shrink(before, f), c2 = shrink(calib, f);
          final s = b2.rgb.width / w;
          final cal2 = calibrationOf(scaledBoard(boardKey, s), b2.rgb.width, b2.rgb.height);
          final bull2 = Point2(bull.x * s, bull.y * s);
          low[name] = (b2, cal2, bull2, learn2(b2, c2, cal2, bull2), TargetMapping(cal2));
        }
        // ignore: avoid_print
        print('$framing/$sun: lean ${learned.lean == null ? '-' : '(${learned.lean!.x.toStringAsFixed(2)},${learned.lean!.y.toStringAsFixed(2)}) ${learned.leanLength.toStringAsFixed(1)} px'}'
            ', shadow ${learned.shadow.u == null ? '-' : '(${learned.shadow.u!.x.toStringAsFixed(2)},${learned.shadow.u!.y.toStringAsFixed(2)}) ${learned.shadow.length.toStringAsFixed(0)} px'}');
        final bA = downsample(before.luma, appStep);
        for (final t in (key['throws'] as List).cast<Map<String, dynamic>>()) {
          final truth = t['score'] as int;
          final after = load('$folder/${t['file']}');
          int? sc(TargetMapping m, Point2? p) => p == null ? null : model.scoreAt(m.toTarget(p));
          final scores = <String, int?>{};
          // A, and the 320 detection that gates everything (as the app).
          final objA = findNewObject(bA, downsample(after.luma, appStep), cal, threshold: threshold);
          final e1 = estimate(before, after, cal, bull, learned1, appStep);
          scores['A'] = sc(mapping, e1['A']);
          scores['E'] = sc(mapping, e1['E']);
          final e2 = estimate2(before, after, cal, bull, learned);
          for (final m in ['E2', 'F', 'G', 'H']) {
            scores[m] = objA == null ? null : sc(mapping, e2[m]);
          }
          // Crops at lower stream resolutions.
          if (objA != null) {
            var x0 = 1 << 30, y0 = 1 << 30, x1 = -1, y1 = -1;
            for (final i in objA.pixels) {
              final x = i % objA.imageWidth, y = i ~/ objA.imageWidth;
              if (x < x0) x0 = x;
              if (x > x1) x1 = x;
              if (y < y0) y0 = y;
              if (y > y1) y1 = y;
            }
            for (final MapEntry(key: name, value: f) in res.entries) {
              final (b2, cal2, bull2, l2, map2) = low[name]!;
              final a2 = shrink(after, f);
              final s = a2.rgb.width / objA.imageWidth; // app px -> this frame's px
              final margin = (l2.ringPx * 1.5 + l2.leanLength + (l2.shadow.u == null ? 0 : l2.shadow.length * 0.5)).round();
              final box = ((x0 * s).floor() - margin, (y0 * s).floor() - margin, ((x1 + 1) * s).ceil() + margin,
                  ((y1 + 1) * s).ceil() + margin);
              final sw = Stopwatch()..start();
              final r = estimate2(b2, a2, cal2, bull2, l2, box: box);
              sw.stop();
              (timing[name] ??= []).add(sw.elapsedMicroseconds);
              (cropPx[name] ??= []).add((box.$3 - box.$1) * (box.$4 - box.$2));
              scores['G@$name'] = sc(map2, r['G']);
              scores['H@$name'] = sc(map2, r['H']);
              scores['E2@$name'] = sc(map2, r['E2']);
            }
            final sw = Stopwatch()..start();
            estimate2(before, after, cal, bull, learned);
            sw.stop();
            (timing['native'] ??= []).add(sw.elapsedMicroseconds);
          }
          final pitch = t['pitchDeg'] as int, yaw = t['yawDeg'] as int;
          final slant = pitch == 0 && yaw == 0 ? 'straight' : (pitch.abs() + yaw.abs() <= 15 ? '15°' : '30°');
          final angle = ((t['angleDeg'] as num).toDouble() % 360 + 360) % 360;
          final sunnySide = (sun.contains('left') && angle > 135 && angle < 225) ||
              (sun.contains('right') && (angle < 45 || angle > 315));
          final towardSun = (yaw < 0 && sun.contains('left')) || (yaw > 0 && sun.contains('right'));
          for (final MapEntry(key: m, value: s) in scores.entries) {
            count('$framing all', m, truth, s);
            count('$framing $sun', m, truth, s);
            count('$framing $slant', m, truth, s);
            count('$framing $sun $slant', m, truth, s);
            if (sunnySide && (truth == 3 || truth == 4)) {
              count('$framing Nigel ${slant == 'straight' ? 'straight' : towardSun ? 'to the sun' : 'other slant'}', m,
                  truth, s);
            }
          }
          if (csv.isEmpty) csv.writeln('framing,sun,index,ring,angle,pitch,yaw,knife,truth,${scores.keys.join(',')}');
          csv.writeln('$framing,$sun,${t['index']},${t['ring']},${angle.round()},$pitch,$yaw,${t['knife']},$truth,'
              '${scores.values.map((v) => v ?? '').join(',')}');
        }
      }
    }
    final out = StringBuffer();
    out.writeln('| group | ${methodsSeen.join(' | ')} |');
    out.writeln('|---|${methodsSeen.map((_) => '---').join('|')}|');
    for (final g in tallies.keys) {
      out.writeln('| $g (${tallies[g]!.values.first.n}) | ${methodsSeen.map((m) => tallies[g]![m]?.pct ?? '-').join(' | ')} |');
    }
    out.writeln();
    for (final g in tallies.keys.where((g) => g.endsWith(' all'))) {
      out.writeln('$g: ${methodsSeen.map((m) => '$m ${tallies[g]![m]?.pct} (${tallies[g]![m]?.high} high, ${tallies[g]![m]?.low} low)').join('; ')}');
    }
    for (final MapEntry(key: k, value: v) in timing.entries) {
      v.sort();
      final c = cropPx[k];
      c?.sort();
      out.writeln('time $k: median ${(v[v.length ~/ 2] / 1000).toStringAsFixed(1)} ms, 95th ${(v[(v.length * 0.95).floor()] / 1000).toStringAsFixed(1)} ms'
          '${c == null ? '' : ', crop median ${c[c.length ~/ 2]} px (95th ${c[(c.length * 0.95).floor()]})'}');
    }
    // ignore: avoid_print
    print(out);
    final scratch = Platform.environment['SHADOW_OUT'];
    if (scratch != null) {
      File('$scratch/round2_results.md').writeAsStringSync(out.toString());
      File('$scratch/round2_results.csv').writeAsStringSync(csv.toString());
    }
  }, timeout: const Timeout(Duration(minutes: 60)));
}
