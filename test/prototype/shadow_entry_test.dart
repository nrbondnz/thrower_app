// PROTOTYPE (reset plan ticket 15). See shadow_lib.dart for the methods.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/scoring/target_model.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/target_mapping.dart';

import 'shadow_lib.dart';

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
  // A harness, not a check: runs only when asked (PROTOTYPE=1).
  if (Platform.environment['PROTOTYPE'] != '1') {
    test('shadow-entry harness (set PROTOTYPE=1 to run)', () {}, skip: 'prototype harness');
    return;
  }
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
