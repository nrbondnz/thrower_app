// PROTOTYPE (reset plan ticket 15, Scoring check): the phone's code
// (lib/scoring_check) scores the PNG scenes as the shadow-entry harness scored
// the same throws from the JPEGs (test/prototype/scoring_check_expected.json):
// today's rule (harness method A) and the new rule (round 5's G3 with the
// board's lean, variant b). One throw per set by default; SC_ALL=1 for all.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/scoring_check/scoring_check.dart';

void main() {
  final indexFile = File('$scoringCheckRoot/index.json');
  test('the phone scores the Scoring check scenes as the harness did', () {
    final index = CheckIndex.fromJson(jsonDecode(indexFile.readAsStringSync()) as Map<String, dynamic>);
    final expected = jsonDecode(File('test/prototype/scoring_check_expected.json').readAsStringSync()) as Map<String, dynamic>;
    final all = Platform.environment['SC_ALL'] == '1';
    final mismatches = <String>[];
    var n = 0;
    for (final s in index.sets) {
      final st = learnSet(s, File(s.asset(s.beforeFile)).readAsBytesSync(), File(s.asset(s.calibFile)).readAsBytesSync());
      for (final t in all ? s.throws : s.throws.take(1)) {
        final r = scoreThrow(st, File(s.asset(t.file)).readAsBytesSync());
        final e = expected['${s.id}/${t.index}'] as Map<String, dynamic>;
        int? v(Object? x) => x == null || x == '' ? null : int.parse('$x');
        n++;
        if (r.today.score != v(e['today'])) mismatches.add('${s.id}/${t.index} today ${r.today.score} vs harness ${e['today']}');
        if (r.newRule.score != v(e['new'])) mismatches.add('${s.id}/${t.index} new ${r.newRule.score} vs harness ${e['new']}');
      }
    }
    // ignore: avoid_print
    print('Scoring check match: $n throws, ${mismatches.length} mismatches');
    expect(mismatches, isEmpty, reason: mismatches.join('\n'));
  }, skip: indexFile.existsSync() ? null : 'No Scoring check scenes (beta assets)', timeout: const Timeout(Duration(minutes: 30)));
}
