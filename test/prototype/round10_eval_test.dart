// PROTOTYPE (ticket 15, round 10): the New rule with and without "steel
// first", on every Scoring check set (simple: fitted / held-out, full / small;
// photo-real: batch 1 / 2). Exact % per group and per photo-real light.
//
//   PROTOTYPE=1 flutter test test/prototype/round10_eval_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/scoring_check/round7.dart';
import 'package:thrower_app/scoring_check/scoring_check.dart';

void main() {
  if (Platform.environment['PROTOTYPE'] != '1') {
    test('round 10 eval (set PROTOTYPE=1)', () {}, skip: 'prototype');
    return;
  }
  test('steel first: before and after', () {
    final index = CheckIndex.fromJson(jsonDecode(File('$scoringCheckRoot/index.json').readAsStringSync()) as Map<String, dynamic>);
    final tally = <String, List<int>>{}; // group -> [n, off exact, on exact]
    final changed = StringBuffer();
    for (final s in index.sets) {
      final st = learnSet(s, File(s.asset(s.beforeFile)).readAsBytesSync(), File(s.asset(s.calibFile)).readAsBytesSync());
      final groups = s.photoReal
          ? ['photo-real b${s.json['batch']}', 'photo-real ${s.sun}', 'photo-real ${s.knife}']
          : ['simple ${s.heldOut ? 'held-out' : 'fitted'} ${s.framing}'];
      for (final t in s.throws) {
        final bytes = File(s.asset(t.file)).readAsBytesSync();
        useSteelFirst = false;
        final off = scoreThrow(st, bytes).newRule.score;
        useSteelFirst = true;
        final onR = scoreThrow(st, bytes).newRule;
        final on = onR.score;
        for (final g in groups) {
          final v = tally.putIfAbsent(g, () => [0, 0, 0]);
          v[0]++;
          if (off == t.truth) v[1]++;
          if (on == t.truth) v[2]++;
        }
        if (off != on) changed.writeln('${s.id}/${t.index} truth ${t.truth}: $off -> $on (${onR.step})');
      }
    }
    final keys = tally.keys.toList()..sort();
    final out = StringBuffer();
    for (final k in keys) {
      final v = tally[k]!;
      String p(int x) => (100 * x / v[0]).toStringAsFixed(1);
      out.writeln('$k: ${v[0]} throws, ${p(v[1])}% -> ${p(v[2])}%');
    }
    out.writeln('--- changed');
    out.write(changed);
    File('round10_eval.txt').writeAsStringSync(out.toString());
    // ignore: avoid_print
    print(out);
  }, timeout: const Timeout(Duration(minutes: 60)));
}
