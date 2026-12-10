import 'dart:math' as math;

import '../scoring/target_model.dart';
import 'ellipse.dart';
import 'target_calibration.dart';

/// Perspective-correct rings: the board's plane recovered from its outer
/// ellipse and the camera's focal length, so a picture point is scored by its
/// true distance from the board's centre (story-checkpoint-learned-scoring,
/// Task 3; the prototype's `ringmap.py`, round 10).
///
/// Under perspective the inner rings are not scaled copies of the outer
/// ellipse (their centres shift towards the camera), so mapping through the
/// outer ellipse alone puts a cut near a line in the wrong ring. Here the
/// outer ellipse and the camera centre make a cone; the planes that cut that
/// cone in a circle are the board's plane (two do, one each way). The one
/// whose circle's centre lands nearest the bull is kept. A picture point is
/// then put on that plane, and its distance from the circle's centre over the
/// circle's radius is its ring radius (1 at the outer ring's edge).
///
/// `ringmap.py` finds the plane by a numeric search (Nelder–Mead from eight
/// starts); this finds the same two planes in closed form, from the cone's
/// eigenvectors (the same normals to 1e-15 on batch 3's keys, 2026-12-11).
/// The circle's centre and radius are then fitted as the prototype does.
///
/// Works in the pixels of one image ([principal] is that image's centre). The
/// learned scorer was evaluated with a 70° horizontal field of view whatever
/// the camera's ([defaultHfovDeg]), which phones are close to.
class PerspectiveRings {
  PerspectiveRings._(this.focal, this.principal, this._n, this._centre, this._radius, this.candidates);

  /// The rings for an outer ring's ellipse [outer] in an image whose optical
  /// centre is [principal] and focal length [focal] (pixels); [bull] picks
  /// between the two planes that fit.
  factory PerspectiveRings({
    required Ellipse outer,
    required Point2 bull,
    required double focal,
    required Point2 principal,
  }) {
    final normals = _circleNormals(outer, focal, principal);
    final rays = [
      for (var i = 0; i < _outlinePoints; i++) _ray(outer.pointAt(2 * math.pi * i / _outlinePoints), focal, principal),
    ];
    ({_V3 n, _V3 c, double r})? best;
    var bestMiss = double.infinity;
    for (final n in normals) {
      final circle = _fitCircle([for (final ray in rays) _onPlane(ray, n)], n);
      if (circle == null) continue;
      final at = _project(circle.c, focal, principal);
      final miss = math.sqrt(math.pow(at.x - bull.x, 2) + math.pow(at.y - bull.y, 2));
      if (miss < bestMiss) {
        bestMiss = miss;
        best = (n: n, c: circle.c, r: circle.r);
      }
    }
    if (best == null) throw ArgumentError('the outer ring is not an ellipse a camera could see: $outer');
    return PerspectiveRings._(focal, principal, best.n, best.c, best.r, normals.length);
  }

  /// The rings for a locked target: its outer ring, with the bull's ring's
  /// centre as the bull (the outer ring's for a board with no inner rings),
  /// the image's centre as the optical centre, and a horizontal field of view
  /// of [hfovDeg] across the image's longer side.
  factory PerspectiveRings.fromCalibration(TargetCalibration calibration, {double hfovDeg = defaultHfovDeg}) {
    final inner = calibration.boundaries.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final bullRing = inner.isEmpty ? calibration.outer : inner.first.value;
    final longSide = math.max(calibration.imageWidth, calibration.imageHeight);
    return PerspectiveRings(
      outer: calibration.outer,
      bull: Point2(bullRing.cx, bullRing.cy),
      focal: focalFromHfov(longSide, hfovDeg),
      principal: Point2(calibration.imageWidth / 2, calibration.imageHeight / 2),
    );
  }

  /// The field of view the learned scorer was evaluated with
  /// (`ringmap_for_key(key, 70)`), whatever the simulated camera's (55–72°).
  static const defaultHfovDeg = 70.0;

  /// The ring lines, in board radii from the centre (KATTA: 10–50 cm rings).
  static const lines = [0.2, 0.4, 0.6, 0.8, 1.0];

  /// Points round the outer ellipse the circle is fitted to (as `ringmap.py`).
  static const _outlinePoints = 90;

  /// The focal length in pixels for an image [width] pixels across that
  /// spans [hfovDeg] degrees.
  static double focalFromHfov(num width, double hfovDeg) => (width / 2) / math.tan(hfovDeg * math.pi / 360);

  final double focal;
  final Point2 principal;
  final _V3 _n;
  final _V3 _centre;
  final double _radius;

  /// How many planes fitted (2, or 1 for a board seen face on).
  final int candidates;

  /// [p]'s distance from the board's centre, over the outer ring's radius.
  double radius(Point2 p) => _onPlane(_ray(p, focal, principal), _n).minus(_centre).length / _radius;

  /// The target point at [p], for [TargetModel]: on the board's plane, the
  /// right distance from the centre (direction in the plane, not the image).
  TargetPoint toTarget(Point2 p) {
    final d = _onPlane(_ray(p, focal, principal), _n).minus(_centre);
    final (u, v) = _basis(_n);
    return TargetPoint(d.dot(u) / _radius, d.dot(v) / _radius);
  }

  /// The score of a cut from [a] to [b] (image pixels) under the
  /// higher-ring rule: the best ring any of [steps] + 1 points along it is in.
  /// [reach] (board radii; 0.012 for the 4K scorer, meta.json) counts a cut
  /// that stops just short of a line as touching it: the blade has a width
  /// (round 11).
  int scoreCut(Point2 a, Point2 b, {double reach = 0, int steps = 24, TargetModel? model}) {
    final rings = model ?? _katta;
    var best = 0;
    for (var i = 0; i <= steps; i++) {
      final r = radius(_along(a, b, i / steps));
      best = math.max(best, rings.scoreAt(TargetPoint(r, 0), bladeHalfWidth: reach));
    }
    return best;
  }

  /// Where the cut from [a] to [b] comes nearest the centre, and the ring line
  /// nearest that (for flagging a line call, Task 5): sampled at [steps] + 1
  /// points, as `nearest_line` in `learned_entry.py`.
  NearestLine nearestLine(Point2 a, Point2 b, {double reach = 0, int steps = 48}) {
    var bestR = double.infinity;
    var bestP = a;
    for (var i = 0; i <= steps; i++) {
      final p = _along(a, b, i / steps);
      final r = radius(p);
      if (r < bestR) {
        bestR = r;
        bestP = p;
      }
    }
    final decided = bestR - reach;
    final line = lines.reduce((x, y) => (y - decided).abs() < (x - decided).abs() ? y : x);
    return NearestLine(radius: bestR, line: line, point: bestP, margin: (decided - line).abs());
  }

  /// The ring of radius [boardRadius] (1 = the outer ring's edge) as it looks
  /// in the image, [points] points round it (for the debug overlay).
  List<Point2> ringOutline(double boardRadius, {int points = 120}) {
    final (u, v) = _basis(_n);
    return [
      for (var i = 0; i < points; i++)
        _project(
          _centre
              .plus(u.times(_radius * boardRadius * math.cos(2 * math.pi * i / points)))
              .plus(v.times(_radius * boardRadius * math.sin(2 * math.pi * i / points))),
          focal,
          principal,
        ),
    ];
  }

  /// Where the board's centre is in the image.
  Point2 get centreInImage => _project(_centre, focal, principal);

  static final _katta = TargetModel.katta();

  static Point2 _along(Point2 a, Point2 b, double t) => Point2(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);

  static _V3 _ray(Point2 p, double focal, Point2 principal) => _V3(p.x - principal.x, p.y - principal.y, focal);

  /// The ray's point on the plane n·X = −1 (in front of the camera).
  static _V3 _onPlane(_V3 ray, _V3 n) => ray.times(-1 / ray.dot(n));

  static Point2 _project(_V3 x, double focal, Point2 principal) =>
      Point2(principal.x + focal * x.x / x.z, principal.y + focal * x.y / x.z);

  /// Two directions in the plane with normal [n] (as `ringmap.py`'s).
  static (_V3, _V3) _basis(_V3 n) {
    var u = n.cross(const _V3(1, 0, 0));
    if (u.length < 1e-6) u = n.cross(const _V3(0, 1, 0));
    u = u.times(1 / u.length);
    return (u, n.cross(u));
  }

  /// Least-squares circle in the plane through [points] (`ringmap._circle`).
  static ({_V3 c, double r})? _fitCircle(List<_V3> points, _V3 n) {
    var mean = const _V3(0, 0, 0);
    for (final p in points) {
      mean = mean.plus(p);
    }
    mean = mean.times(1 / points.length);
    final (u, v) = _basis(n);
    // Rows (2x, 2y, 1) · (cx, cy, k) = x² + y²; normal equations.
    final ata = List.generate(3, (_) => List.filled(3, 0.0));
    final atb = List.filled(3, 0.0);
    for (final p in points) {
      final d = p.minus(mean);
      final x = d.dot(u), y = d.dot(v);
      final row = [2 * x, 2 * y, 1.0];
      for (var i = 0; i < 3; i++) {
        for (var j = 0; j < 3; j++) {
          ata[i][j] += row[i] * row[j];
        }
        atb[i] += row[i] * (x * x + y * y);
      }
    }
    final s = _solve3(ata, atb);
    if (s == null) return null;
    final r2 = s[2] + s[0] * s[0] + s[1] * s[1];
    if (!(r2 > 0)) return null;
    return (c: mean.plus(u.times(s[0])).plus(v.times(s[1])), r: math.sqrt(r2));
  }

  /// The normals (facing the camera) of the planes that cut the cone through
  /// [outer] in a circle. With the cone's matrix Q's eigenvalues
  /// λ1 ≥ λ2 > 0 > λ3 and eigenvectors e1, e2, e3, they are
  /// ±√((λ1−λ2)/(λ1−λ3)) e1 + √((λ2−λ3)/(λ1−λ3)) e3.
  static List<_V3> _circleNormals(Ellipse outer, double focal, Point2 principal) {
    final c = math.cos(outer.angle), s = math.sin(outer.angle);
    final ia = 1 / (outer.semiMajor * outer.semiMajor), ib = 1 / (outer.semiMinor * outer.semiMinor);
    // The ellipse as xᵀMx − 2xᵀMc + cᵀMc − 1 = 0, about the optical centre.
    final m00 = c * c * ia + s * s * ib, m01 = c * s * (ia - ib), m11 = s * s * ia + c * c * ib;
    final cx = outer.cx - principal.x, cy = outer.cy - principal.y;
    final mc0 = m00 * cx + m01 * cy, mc1 = m01 * cx + m11 * cy;
    final k = cx * mc0 + cy * mc1 - 1;
    // Q = K C K with K = diag(f, f, 1): the cone of rays (x, y, f).
    final q = [
      [m00 * focal * focal, m01 * focal * focal, -mc0 * focal],
      [m01 * focal * focal, m11 * focal * focal, -mc1 * focal],
      [-mc0 * focal, -mc1 * focal, k],
    ];
    var (values, vectors) = _symmetricEigen3(q);
    if (values.where((l) => l > 0).length < 2) values = [for (final l in values) -l];
    final order = [0, 1, 2]..sort((i, j) => values[j].compareTo(values[i]));
    final l1 = values[order[0]], l2 = values[order[1]], l3 = values[order[2]];
    if (!(l2 > 0 && l3 < 0)) throw ArgumentError('the outer ring is not an ellipse a camera could see: $outer');
    _V3 column(int i) => _V3(vectors[0][i], vectors[1][i], vectors[2][i]);
    final e1 = column(order[0]), e3 = column(order[2]);
    final a = math.sqrt(math.max(0, (l1 - l2) / (l1 - l3))), b = math.sqrt(math.max(0, (l2 - l3) / (l1 - l3)));
    final out = <_V3>[];
    for (final sign in [1.0, -1.0]) {
      var n = e1.times(sign * a).plus(e3.times(b));
      n = n.times(1 / n.length);
      if (n.z > 0) n = n.times(-1);
      if (out.every((o) => o.dot(n) < 0.9999)) out.add(n);
    }
    return out;
  }
}

/// Where a cut comes nearest the board's centre ([radius], board radii, at
/// [point]), the ring line nearest that after the blade's reach ([line]), and
/// how far from it ([margin], board radii): a margin under the flag distance
/// is a line call to check (Task 5).
class NearestLine {
  const NearestLine({required this.radius, required this.line, required this.point, required this.margin});

  final double radius;
  final double line;
  final Point2 point;
  final double margin;

  /// The score just inside [line], and just outside it.
  (int inside, int outside) get scores {
    final k = (line / 0.2).round();
    return (6 - k, 5 - k);
  }
}

class _V3 {
  const _V3(this.x, this.y, this.z);

  final double x, y, z;

  _V3 plus(_V3 o) => _V3(x + o.x, y + o.y, z + o.z);
  _V3 minus(_V3 o) => _V3(x - o.x, y - o.y, z - o.z);
  _V3 times(double k) => _V3(x * k, y * k, z * k);
  double dot(_V3 o) => x * o.x + y * o.y + z * o.z;
  _V3 cross(_V3 o) => _V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double get length => math.sqrt(dot(this));
}

/// Solves the 3×3 system [a]x = [b] (Gaussian elimination with pivoting).
List<double>? _solve3(List<List<double>> a, List<double> b) {
  final m = [
    for (var i = 0; i < 3; i++) [...a[i], b[i]],
  ];
  for (var col = 0; col < 3; col++) {
    var pivot = col;
    for (var r = col + 1; r < 3; r++) {
      if (m[r][col].abs() > m[pivot][col].abs()) pivot = r;
    }
    if (m[pivot][col].abs() < 1e-300) return null;
    final t = m[col];
    m[col] = m[pivot];
    m[pivot] = t;
    for (var r = 0; r < 3; r++) {
      if (r == col) continue;
      final f = m[r][col] / m[col][col];
      for (var k = col; k < 4; k++) {
        m[r][k] -= f * m[col][k];
      }
    }
  }
  return [for (var i = 0; i < 3; i++) m[i][3] / m[i][i]];
}

/// Eigenvalues and eigenvectors (columns) of a symmetric 3×3 matrix, by
/// cyclic Jacobi rotations.
(List<double>, List<List<double>>) _symmetricEigen3(List<List<double>> input) {
  final a = [for (final row in input) [...row]];
  final v = [
    [1.0, 0.0, 0.0],
    [0.0, 1.0, 0.0],
    [0.0, 0.0, 1.0],
  ];
  for (var sweep = 0; sweep < 64; sweep++) {
    final off = a[0][1] * a[0][1] + a[0][2] * a[0][2] + a[1][2] * a[1][2];
    final diag = a[0][0] * a[0][0] + a[1][1] * a[1][1] + a[2][2] * a[2][2];
    if (off <= 1e-30 * diag) break;
    for (final (p, q) in const [(0, 1), (0, 2), (1, 2)]) {
      if (a[p][q] == 0) continue;
      final theta = (a[q][q] - a[p][p]) / (2 * a[p][q]);
      final t = (theta >= 0 ? 1 : -1) / (theta.abs() + math.sqrt(theta * theta + 1));
      final c = 1 / math.sqrt(t * t + 1), s = t * c;
      for (var k = 0; k < 3; k++) {
        final akp = a[k][p], akq = a[k][q];
        a[k][p] = c * akp - s * akq;
        a[k][q] = s * akp + c * akq;
      }
      for (var k = 0; k < 3; k++) {
        final apk = a[p][k], aqk = a[q][k];
        a[p][k] = c * apk - s * aqk;
        a[q][k] = s * apk + c * aqk;
      }
      for (var k = 0; k < 3; k++) {
        final vkp = v[k][p], vkq = v[k][q];
        v[k][p] = c * vkp - s * vkq;
        v[k][q] = s * vkp + c * vkq;
      }
    }
  }
  return ([a[0][0], a[1][1], a[2][2]], v);
}
