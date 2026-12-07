// PROTOTYPE (round 5): the board-shape lean at the bull vs the truth, by
// assumed field of view. Prints one line per set.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/vision/ellipse.dart';

import 'board_geom.dart';
import 'shadow_lib.dart';

void main() {
  // A harness, not a check: runs only when asked (PROTOTYPE=1).
  if (Platform.environment['PROTOTYPE'] != '1') {
    test('shadow-entry harness (set PROTOTYPE=1 to run)', () {}, skip: 'prototype harness');
    return;
  }
  test('geom check', () {
    final sets = Platform.environment['GEOM_SETS']!.split(',');
    final truth = {
      for (final l in File(Platform.environment['GEOM_TRUTH']!).readAsLinesSync())
        l.split(' ')[0]: (double.parse(l.split(' ')[1]), double.parse(l.split(' ')[2]), double.parse(l.split(' ')[3]))
    };
    for (final s in sets) {
      final name = s.split('=')[0], folder = s.split('=')[1];
      final key = jsonDecode(File('$folder/key.json').readAsStringSync()) as Map<String, dynamic>;
      final w = key['width'] as int, h = key['height'] as int;
      final cal = calibrationOf(key['board'] as Map<String, dynamic>, w, h);
      final bl = (key['board'] as Map)['bull'] as List;
      final bull = Point2((bl[0] as num).toDouble(), (bl[1] as num).toDouble());
      final (tx, ty, tl) = truth[name]!;
      final cells = <String>[];
      for (final fov in const [60.0, 66.0, 70.0, 80.0]) {
        final g = fitBoard(cal, bull, w, h, (key['appScale'] as num).toDouble() * 320, fov);
        final (d, l) = g.leanAt(bull, 0.2 / 0.36);
        final err = math.acos((d.x * tx + d.y * ty).clamp(-1.0, 1.0)) * 180 / math.pi;
        cells.add('fov ${fov.round()}: err ${err.toStringAsFixed(1)}° len ${l.toStringAsFixed(1)}/${tl.toStringAsFixed(1)} tilt ${g.tiltDeg.toStringAsFixed(1)}');
      }
      // ignore: avoid_print
      print('$name | ${cells.join(' | ')}');
    }
  });
}
