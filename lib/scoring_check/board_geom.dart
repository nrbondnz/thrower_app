// PROTOTYPE (reset plan ticket 15, round 5; copied from test/prototype/board_geom.dart): the knife's lean from the locked
// board's shape alone. Throwaway; branch prototype/shadow-entry.
//
// The locked board gives the outer ring's ellipse and the bull. With a pinhole
// camera (principal point at the picture's centre, focal length from an
// assumed field of view across the camera's full frame), a plane through the
// bull's ray is the board's plane when the outer ring's points, cast back onto
// it, lie on a circle round the bull. That fixes the board's normal (and the
// usual two-fold ambiguity, since the bull must be the circle's centre). A
// knife standing straight out of the board at any point then leans, in the
// picture, along the image of the normal there.
import 'dart:math' as math;

import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/target_calibration.dart';

class BoardGeom {
  BoardGeom(this.f, this.cx, this.cy, this.n, this.c, this.rho, this.residual);

  final double f, cx, cy;

  /// Unit normal (towards the camera), camera coordinates (x right, y down, z ahead).
  final List<double> n;

  /// The bull, at depth 1 on its ray.
  final List<double> c;

  /// The outer ring's radius at that scale.
  final double rho;

  /// How far from a circle the cast-back ring is (std / mean of its radius).
  final double residual;

  List<double> ray(Point2 p) => [(p.x - cx) / f, (p.y - cy) / f, 1];

  Point2 project(List<double> x) => Point2(cx + f * x[0] / x[2], cy + f * x[1] / x[2]);

  /// The board's tilt from facing the camera's view axis, degrees.
  double get tiltDeg => math.acos(n[2].abs()) * 180 / math.pi;

  /// The lean at picture point [p] of a knife standing straight out of the
  /// board [out] x the outer ring's radius: unit direction and length (px).
  (Point2, double) leanAt(Point2 p, double out) {
    final r = ray(p);
    final t = _dot(n, c) / _dot(n, r);
    final q = project([r[0] * t + n[0] * out * rho, r[1] * t + n[1] * out * rho, r[2] * t + n[2] * out * rho]);
    final dx = q.x - p.x, dy = q.y - p.y, l = math.sqrt(dx * dx + dy * dy);
    return (Point2(dx / l, dy / l), l);
  }
}

double _dot(List<double> a, List<double> b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];

/// Fits the board's plane to the locked outer ellipse and bull, for a camera
/// whose full frame is [frameWidth] px wide (in this picture's pixels) with a
/// horizontal field of view of [fovDeg]. The picture is centred on the frame.
BoardGeom fitBoard(TargetCalibration cal, Point2 bull, int w, int h, double frameWidth, double fovDeg) {
  final f = frameWidth / 2 / math.tan(fovDeg * math.pi / 360);
  final cx = w / 2, cy = h / 2;
  final scale = w / cal.imageWidth;
  final Ellipse o = cal.outer;
  final rays = <List<double>>[];
  for (var k = 0; k < 48; k++) {
    final p = o.pointAt(2 * math.pi * k / 48);
    rays.add([(p.x * scale - cx) / f, (p.y * scale - cy) / f, 1]);
  }
  final c = [(bull.x - cx) / f, (bull.y - cy) / f, 1.0];
  (double, double) score(double a, double b) {
    final n = [a, b, -1.0];
    final nc = _dot(n, c);
    var s = 0.0, s2 = 0.0;
    for (final r in rays) {
      final t = nc / _dot(n, r);
      final dx = r[0] * t - c[0], dy = r[1] * t - c[1], dz = r[2] * t - c[2];
      final d = math.sqrt(dx * dx + dy * dy + dz * dz);
      s += d;
      s2 += d * d;
    }
    final m = s / rays.length;
    return (math.sqrt(math.max(0, s2 / rays.length - m * m)) / m, m);
  }

  var best = (0.0, 0.0), bestS = double.infinity;
  for (var step in const [0.02, 0.002, 0.0002]) {
    final (a0, b0) = best;
    final span = step == 0.02 ? 1.5 : step * 25;
    for (var a = a0 - span; a <= a0 + span; a += step) {
      for (var b = b0 - span; b <= b0 + span; b += step) {
        final (s, _) = score(a, b);
        if (s < bestS) {
          bestS = s;
          best = (a, b);
        }
      }
    }
  }
  final (a, b) = best;
  final (res, rho) = score(a, b);
  final l = math.sqrt(a * a + b * b + 1);
  var n = [a / l, b / l, -1 / l];
  if (_dot(n, c) > 0) n = [-n[0], -n[1], -n[2]]; // towards the camera
  return BoardGeom(f, cx, cy, n, c, rho, res);
}
