import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/perspective_rings.dart';
import 'package:thrower_app/vision/target_calibration.dart';

/// Expected values from the prototype's `ringmap.py` (prototype/scoring-check,
/// tool/learned_entry) on 16 photo-real scenes' answer keys: 1080p and 4K,
/// batch 3 (training's views), batch 21 (held out) and the camera-angle test's
/// 2 m / 45° and 3.5 m / 45° views; 150 cuts, line touches first. Made by
/// make_fixture.py (story-checkpoint-learned-scoring, Task 3).
void main() {
  final fixture = jsonDecode(File('test/fixtures/learned/ringmap_expected.json').readAsStringSync()) as Map;
  final sets = (fixture['sets'] as List).cast<Map<String, dynamic>>();

  Point2 pt(List p) => Point2((p[0] as num).toDouble(), (p[1] as num).toDouble());

  PerspectiveRings ringsFor(Map<String, dynamic> s) {
    final radii = s['radii'] as List;
    final centre = s['centre'] as List;
    return PerspectiveRings(
      outer: Ellipse(
        cx: (centre[0] as num).toDouble(),
        cy: (centre[1] as num).toDouble(),
        semiMajor: (radii[0] as num).toDouble(),
        semiMinor: (radii[1] as num).toDouble(),
        angle: (s['angleDeg'] as num) * math.pi / 180,
      ),
      bull: pt(s['bull'] as List),
      focal: (s['focal'] as num).toDouble(),
      principal: pt(s['principal'] as List),
    );
  }

  test('the fixture covers 1080p, 4K and the wide camera-angle views', () {
    expect(sets.length, 16);
    expect(sets.any((s) => (s['frame'] as List)[0] == 1920), isTrue);
    expect(sets.any((s) => (s['name'] as String).contains('cam2y45')), isTrue);
  });

  test('the focal length for 70° across 1920 px matches ringmap_for_key', () {
    final s = sets.firstWhere((s) => (s['frame'] as List)[0] == 1920);
    expect(PerspectiveRings.focalFromHfov(1920, 70), closeTo((s['focal'] as num).toDouble(), 1e-9));
  });

  group('against ringmap.py', () {
    for (final s in sets) {
      final name = s['name'] as String;
      final throws = (s['throws'] as List).cast<Map<String, dynamic>>();

      test('$name: the board centre projects where ringmap.py\'s does', () {
        final rings = ringsFor(s);
        final c = s['planeCentre'] as List;
        final f = (s['focal'] as num).toDouble();
        final p = pt(s['principal'] as List);
        final expected = Point2(p.x + f * (c[0] as num) / (c[2] as num), p.y + f * (c[1] as num) / (c[2] as num));
        final got = rings.centreInImage;
        expect(math.sqrt(math.pow(got.x - expected.x, 2) + math.pow(got.y - expected.y, 2)), lessThan(0.01),
            reason: 'centre $got, ringmap.py $expected');
      });

      test('$name: each cut end\'s radius is ringmap.py\'s within 1e-6 board radii', () {
        final rings = ringsFor(s);
        for (final t in throws) {
          final cut = t['cut'] as List;
          final want = t['radius'] as List;
          for (var i = 0; i < 2; i++) {
            final got = rings.radius(pt(cut[i] as List));
            expect(got, closeTo((want[i] as num).toDouble(), 1e-6), reason: 'cut $cut end $i');
          }
        }
      });

      test('$name: cuts score as ringmap.py\'s score_cut, with and without reach', () {
        final rings = ringsFor(s);
        for (final t in throws) {
          final cut = t['cut'] as List;
          final a = pt(cut[0] as List), b = pt(cut[1] as List);
          expect(rings.scoreCut(a, b), t['scoreCut'], reason: 'cut $cut, no reach');
          expect(rings.scoreCut(a, b, reach: 0.012), t['scoreCutReach'], reason: 'cut $cut, reach 0.012');
        }
      });

      test('$name: the nearest line is nearest_line\'s', () {
        final rings = ringsFor(s);
        for (final t in throws) {
          final cut = t['cut'] as List;
          final got = rings.nearestLine(pt(cut[0] as List), pt(cut[1] as List));
          expect(got.radius, closeTo((t['nearestRadius'] as num).toDouble(), 1e-6), reason: 'cut $cut');
          expect(got.line, t['nearestLine'], reason: 'cut $cut');
          expect(got.margin, closeTo(((t['nearestRadius'] as num) - (t['nearestLine'] as num)).abs(), 1e-6));
        }
      });
    }
  });

  group('geometry', () {
    // A board seen square on, centred: the rings are circles about the centre.
    final faceOn = PerspectiveRings(
      outer: const Ellipse(cx: 960, cy: 540, semiMajor: 200, semiMinor: 200, angle: 0),
      bull: const Point2(960, 540),
      focal: PerspectiveRings.focalFromHfov(1920, 70),
      principal: const Point2(960, 540),
    );

    test('a board seen square on has one plane, and radius is distance over the outer radius', () {
      expect(faceOn.candidates, 1);
      expect(faceOn.radius(const Point2(1060, 540)), closeTo(0.5, 1e-9));
      expect(faceOn.radius(const Point2(960, 740)), closeTo(1.0, 1e-9));
    });

    test('a point just inside the bull\'s line scores 5, just outside 4', () {
      expect(faceOn.scoreCut(const Point2(999, 540), const Point2(999, 540)), 5);
      expect(faceOn.scoreCut(const Point2(1001, 540), const Point2(1001, 540)), 4);
    });

    test('reach lets a cut stopping just short of a line touch it', () {
      // 0.205 board radii out: 4 with no reach, 5 with reach 0.012.
      const p = Point2(960 + 41, 540);
      expect(faceOn.scoreCut(p, p), 4);
      expect(faceOn.scoreCut(p, p, reach: 0.012), 5);
    });

    test('a cut scores the best ring it crosses', () {
      expect(faceOn.scoreCut(const Point2(960 + 150, 540), const Point2(960 + 30, 540)), 5);
    });

    test('outside the outer ring scores 0', () {
      expect(faceOn.scoreCut(const Point2(960 + 210, 540), const Point2(960 + 220, 540)), 0);
    });

    test('the nearest line and the scores either side of it', () {
      final n = faceOn.nearestLine(const Point2(960 + 82, 540), const Point2(960 + 120, 540));
      expect(n.line, 0.4);
      expect(n.margin, closeTo(0.01, 1e-9));
      expect(n.scores, (4, 3));
    });

    test('reach moves the deciding line inwards', () {
      final n = faceOn.nearestLine(const Point2(960 + 82, 540), const Point2(960 + 82, 540), reach: 0.012);
      expect(n.margin, closeTo(0.002, 1e-9));
    });

    test('the outline of a ring maps back to that ring\'s radius', () {
      final s = sets.firstWhere((s) => (s['name'] as String).contains('cam2y45'));
      final rings = ringsFor(s);
      for (final p in rings.ringOutline(0.6, points: 24)) {
        expect(rings.radius(p), closeTo(0.6, 1e-9));
      }
    });

    test('the outer outline lies on the outer ellipse', () {
      final s = sets.firstWhere((s) => (s['name'] as String).contains('cam2y45'));
      final radii = s['radii'] as List, centre = s['centre'] as List;
      final outer = Ellipse(
        cx: (centre[0] as num).toDouble(),
        cy: (centre[1] as num).toDouble(),
        semiMajor: (radii[0] as num).toDouble(),
        semiMinor: (radii[1] as num).toDouble(),
        angle: (s['angleDeg'] as num) * math.pi / 180,
      );
      for (final p in ringsFor(s).ringOutline(1.0, points: 24)) {
        expect(outer.normalisedRadius(p), closeTo(1, 1e-4));
      }
    });

    test('a target point is the radius from the centre, in the board\'s plane', () {
      final s = sets.firstWhere((s) => (s['name'] as String).contains('cam2y45'));
      final rings = ringsFor(s);
      const p = Point2(500, 500);
      expect(rings.toTarget(p).distanceFromCentre, closeTo(rings.radius(p), 1e-12));
    });
  });

  group('from a locked target', () {
    test('uses the image centre, 70° across the long side, and the bull ring\'s centre', () {
      const outer = Ellipse(cx: 400, cy: 700, semiMajor: 220, semiMinor: 160, angle: 0.3);
      final cal = TargetCalibration(
        imageWidth: 720,
        imageHeight: 1280,
        boundaries: {0.2: outer.scaled(0.2).translated(4, -2), 0.4: outer.scaled(0.4)},
        outer: outer,
      );
      final rings = PerspectiveRings.fromCalibration(cal);
      expect(rings.principal.x, 360);
      expect(rings.principal.y, 640);
      expect(rings.focal, closeTo(PerspectiveRings.focalFromHfov(1280, 70), 1e-9));
      for (final p in rings.ringOutline(1.0, points: 12)) {
        expect(outer.normalisedRadius(p), closeTo(1, 1e-4));
      }
    });

    test('a board with no inner rings uses the outer ring\'s centre', () {
      const outer = Ellipse(cx: 360, cy: 640, semiMajor: 200, semiMinor: 200, angle: 0);
      final rings = PerspectiveRings.fromCalibration(
          const TargetCalibration(imageWidth: 720, imageHeight: 1280, boundaries: {}, outer: outer));
      expect(rings.radius(const Point2(460, 640)), closeTo(0.5, 1e-9));
    });
  });
}
