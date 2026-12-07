// PROTOTYPE (reset plan ticket 15, round 7): the two-line fit and the colour
// change, on drawn shapes. The whole rule is checked against the harness in
// scoring_check_match_test.dart.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/scoring_check/round7.dart';

const w = 160;

/// Pixels of a 3 px wide line from (x0, y0) to (x1, y1).
List<int> line(double x0, double y0, double x1, double y1) {
  final out = <int>{};
  final n = (math.sqrt(math.pow(x1 - x0, 2) + math.pow(y1 - y0, 2)) * 2).ceil();
  for (var k = 0; k <= n; k++) {
    final x = x0 + (x1 - x0) * k / n, y = y0 + (y1 - y0) * k / n;
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        out.add((y.round() + dy) * w + x.round() + dx);
      }
    }
  }
  return out.toList();
}

void main() {
  test('a knife and its shadow at an angle: the bend is where they meet', () {
    final knife = line(60, 60, 100, 60), shadow = line(60, 60, 80, 100);
    final shadowSet = shadow.toSet()..removeAll(knife);
    final r = fitTwoRays([...{...knife, ...shadow}]..sort(), w, 3, shadowSet.contains)!;
    final err = math.sqrt(math.pow(r.j.x - 60, 2) + math.pow(r.j.y - 60, 2));
    expect(err, lessThan(2.5), reason: 'bend at (${r.j.x}, ${r.j.y}), expected (60, 60)');
    expect(r.bendDeg!, closeTo(63.4, 8), reason: 'the lines meet at about 63 degrees');
  });

  test('which line is the knife: the one with less shadow colour', () {
    final knife = line(60, 60, 100, 60), shadow = line(60, 60, 80, 100);
    final shadowSet = shadow.toSet()..removeAll(knife);
    final r = fitTwoRays([...{...knife, ...shadow}]..sort(), w, 3, shadowSet.contains)!;
    final knifeEnd = r.shadow1 <= r.shadow2 ? r.end1() : r.end2()!;
    expect(knifeEnd.x, closeTo(100, 4), reason: "the knife line's far end is the handle at (100, 60)");
  });

  test('stray blobs off the lines do not move the bend', () {
    final knife = line(60, 60, 100, 60), shadow = line(60, 60, 80, 100);
    final blob = [for (var y = 20; y < 26; y++) for (var x = 120; x < 126; x++) y * w + x];
    final shadowSet = shadow.toSet()..removeAll(knife);
    final r = fitTwoRays([...{...knife, ...shadow, ...blob}]..sort(), w, 3, shadowSet.contains)!;
    expect(math.sqrt(math.pow(r.j.x - 60, 2) + math.pow(r.j.y - 60, 2)), lessThan(3));
  });

  test('one straight line has no clear bend', () {
    final r = fitTwoRays(line(30, 80, 130, 80)..sort(), w, 3, (_) => false)!;
    final bend = r.bendDeg;
    expect(bend == null || bend > 160 || bend < 20, isTrue, reason: 'bend $bend');
  });

  test('along a straight line, the colour change is where knife meets shadow', () {
    final knife = line(30, 80, 80, 80), shadow = line(81, 80, 130, 80);
    final s = shadow.toSet()..removeAll(knife);
    final (p, clean) = colourChange([...{...knife, ...shadow}]..sort(), w, s.contains)!;
    expect(p.x, closeTo(80.5, 2));
    expect(clean, greaterThan(0.95));
  });
}
