// PROTOTYPE (ticket 15, round 10 diagnosis): Nigel's photo-real throw (steel,
// low light, straight, IKTHOF board, batch 1, #12): the steel is bright in the
// 5, the shadow runs to the 3, and the New rule scored the shadow. A shadow can
// only darken, so any pixel clearly brighter than the empty board is the knife.
// Prints, per throw, the knife-line ends, the brightened pixels and where they
// sit.
//
//   PROTOTYPE=1 BD_SET=photoreal-b1-steel-ikthof-low flutter test test/prototype/bright_diag_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/scoring_check/round7.dart';
import 'package:thrower_app/scoring_check/scoring_check.dart';
import 'package:thrower_app/scoring_check/shadow_rules.dart';
import 'package:thrower_app/vision/ellipse.dart';

void main() {
  if (Platform.environment['PROTOTYPE'] != '1') {
    test('bright diag (set PROTOTYPE=1)', () {}, skip: 'prototype');
    return;
  }
  test('bright pixels on a set', () {
    final id = Platform.environment['BD_SET'] ?? 'photoreal-b1-steel-ikthof-low';
    final index = CheckIndex.fromJson(jsonDecode(File('$scoringCheckRoot/index.json').readAsStringSync()) as Map<String, dynamic>);
    final s = index.sets.firstWhere((s) => s.id == id);
    final st = learnSet(s, File(s.asset(s.beforeFile)).readAsBytesSync(), File(s.asset(s.calibFile)).readAsBytesSync());
    final b = st.before, w = b.rgb.width;
    for (final t in s.throws) {
      final a = decodeFrame(File(s.asset(t.file)).readAsBytesSync());
      estimate2Probe = {};
      estimate2(b, a, st.cal, st.bull, st.learned, order: 'a');
      final p = estimate2Probe!;
      estimate2Probe = null;
      final shape = (p['shape'] as Iterable<int>?)?.toList() ?? const <int>[];
      final e = p['ends'] as Ends?;
      final bright = <int>[];
      for (final i in shape) {
        if (a.luma.pixels[i] - b.luma.pixels[i] >= 25) bright.add(i);
      }
      String pt(Point2? q) => q == null ? '-' : '(${q.x.round()},${q.y.round()})';
      double d(Point2 q, double x, double y) => math.sqrt((q.x - x) * (q.x - x) + (q.y - y) * (q.y - y));
      var bx = 0.0, by = 0.0;
      for (final i in bright) {
        bx += i % w;
        by += i ~/ w;
      }
      final n = bright.length;
      if (n > 0) {
        bx /= n;
        by /= n;
      }
      final r = estimate7(b, a, st.cal, st.bull, st.learned);
      // ignore: avoid_print
      print('#${t.index} truth ${t.truth} pitch ${t.pitchDeg} yaw ${t.yawDeg} entry ${pt(t.entry)} | new ${pt(r.entry)} '
          '${r.step} | shape ${shape.length} ends ${pt(e?.a)} ${pt(e?.b)} len ${e?.length.round()} '
          'straightLen ${(p['straightLen'] as double?)?.round()} | bright $n at (${bx.round()},${by.round()})'
          '${n > 0 && e != null ? ' dA ${d(e.a, bx, by).round()} dB ${d(e.b, bx, by).round()}' : ''}'
          '${n > 0 ? ' dEntry ${d(t.entry, bx, by).round()}' : ''}');
    }
  });
}
