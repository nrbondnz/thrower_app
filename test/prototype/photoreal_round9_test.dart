// PROTOTYPE (reset plan ticket 15, round 9): Today's rule and the New rule
// (round 8), unchanged, on the photo-real Blender scenes (photoreal9.py
// assemble). Uses the phone's own path (learnSet, scoreThrow), so the answers
// are the ones the Scoring check screen would show. Held out: report only,
// never tune on it.
//
//   PROTOTYPE=1 R9_DIR=.../prototype/simulator/out/photoreal9 R9_OUT=out.csv \
//     flutter test test/prototype/photoreal_round9_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/scoring_check/scoring_check.dart';

void main() {
  if (Platform.environment['PROTOTYPE'] != '1') {
    test('photo-real harness (set PROTOTYPE=1 to run)', () {}, skip: 'prototype harness');
    return;
  }
  test('round 9: both rules on the photo-real scenes', () {
    final env = Platform.environment;
    final root = env['R9_DIR']!;
    final out = env['R9_OUT'] ?? 'photoreal_round9.csv';
    const cols = [
      'knife', 'board', 'light', 'set', 'index', 'ring', 'pitch', 'yaw', 'slant', 'sunny', 'truth', 'ringAtEntry',
      'lineTouch', 'today', 'new', 'step', 'tx', 'ty', 'todayX', 'todayY', 'newX', 'newY', 'todayErrPx', 'newErrPx',
    ];
    final csv = StringBuffer('${cols.join(',')}\n');
    var n = 0;
    final setDirs = <Directory>[];
    for (final knife in const ['steel', 'cord', 'black']) {
      final d = Directory('$root/$knife/full');
      if (!d.existsSync()) continue;
      setDirs.addAll(d.listSync().whereType<Directory>().toList()..sort((a, b) => a.path.compareTo(b.path)));
    }
    String f(double? v) => v == null ? '' : v.toStringAsFixed(1);
    for (final dir in setDirs) {
      final folder = dir.path;
      final keyFile = File('$folder/key.json');
      if (!keyFile.existsSync()) continue;
      final key = jsonDecode(keyFile.readAsStringSync()) as Map<String, dynamic>;
      final throws = (key['throws'] as List).cast<Map<String, dynamic>>();
      final set = CheckSet.fromJson({
        'id': '${key['knife']}-${key['sun']}', 'set': 'held-out', 'knife': key['knife'], 'sun': key['sun'],
        'framing': key['framing'], 'width': key['width'], 'height': key['height'], 'appScale': key['appScale'],
        'board': key['board'],
        'throws': [
          for (final t in throws)
            {
              'file': t['file'], 'index': t['index'], 'ring': t['ring'], 'angleDeg': t['angleDeg'],
              'pitchDeg': t['pitchDeg'], 'yawDeg': t['yawDeg'], 'truth': t['score'], 'entry': t['entry'],
            },
        ],
      });
      final st = learnSet(set, File('$folder/before.jpg').readAsBytesSync(), File('$folder/calib.jpg').readAsBytesSync());
      // ignore: avoid_print
      print('${set.id}: ${st.summary}');
      for (var i = 0; i < throws.length; i++) {
        final t = throws[i], ct = set.throws[i];
        final r = scoreThrow(st, File('$folder/${ct.file}').readAsBytesSync());
        double? err(dynamic p) => p == null ? null : math.sqrt(math.pow(p.x - ct.entry.x, 2) + math.pow(p.y - ct.entry.y, 2));
        final row = <String, String>{
          'knife': set.knife, 'board': '${key['boardStyle']}', 'light': '${key['light']}', 'set': set.sun,
          'index': '${ct.index}', 'ring': '${ct.ring}', 'pitch': '${ct.pitchDeg}', 'yaw': '${ct.yawDeg}',
          'slant': '${t['slantDeg']}', 'sunny': '${t['sunnySide']}', 'truth': '${ct.truth}',
          'ringAtEntry': '${t['ringAtEntry']}', 'lineTouch': '${t['lineTouch']}',
          'today': '${r.today.score ?? ''}', 'new': '${r.newRule.score ?? ''}', 'step': r.newRule.step ?? '',
          'tx': f(ct.entry.x), 'ty': f(ct.entry.y),
          'todayX': f(r.today.entry?.x), 'todayY': f(r.today.entry?.y),
          'newX': f(r.newRule.entry?.x), 'newY': f(r.newRule.entry?.y),
          'todayErrPx': f(err(r.today.entry)), 'newErrPx': f(err(r.newRule.entry)),
        };
        csv.writeln(cols.map((c) => row[c] ?? '').join(','));
        n++;
      }
    }
    File(out).writeAsStringSync(csv.toString());
    // ignore: avoid_print
    print('scored $n throws -> $out');
    expect(n, greaterThan(0), reason: 'no photo-real sets under $root');
  }, timeout: const Timeout(Duration(minutes: 60)));
}
