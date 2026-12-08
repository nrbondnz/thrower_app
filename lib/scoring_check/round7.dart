// PROTOTYPE (reset plan ticket 15, round 7): the changed shape as two lines,
// the knife and its shadow, joined at the entry (Nigel: "both knife and
// shadow should always be a line"), and the cues that pick the entry as votes.
// ignore_for_file: type=lint
import 'dart:math' as math;

import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/target_calibration.dart';

import 'shadow_rules.dart';

/// The second line must hold at least this share of the pixels to count.
var twoRayMinShare = 0.015;

int _x(int i, int w) => i % w;
int _y(int i, int w) => i ~/ w;

/// Two rays from a common point [j] (the bend), each a line of changed
/// pixels: the knife and its shadow, in either order.
class TwoRays {
  TwoRays(this.j, this.d1, this.d2, this.len1, this.len2, this.n1, this.n2, this.shadow1, this.shadow2, this.cost,
      this.fit);
  final Point2 j;
  final Point2 d1;
  final Point2? d2; // null: one line only
  final double len1, len2;
  final int n1, n2; // pixels on each ray
  final double shadow1, shadow2; // share of shadow-coloured pixels on each ray
  final double cost; // mean truncated distance to the nearer ray, px
  final double fit; // 1 - cost / truncation: 1 = every pixel on a ray

  /// The angle between the two rays, degrees (0: lying on each other, 180:
  /// one straight line through [j]); null with one ray.
  double? get bendDeg {
    final e = d2;
    if (e == null) return null;
    return math.acos((d1.x * e.x + d1.y * e.y).clamp(-1.0, 1.0)) * 180 / math.pi;
  }

  Point2 end1() => Point2(j.x + d1.x * len1, j.y + d1.y * len1);
  Point2? end2() {
    final e = d2;
    return e == null ? null : Point2(j.x + e.x * len2, j.y + e.y * len2);
  }
}

double _rayDist(double px, double py, Point2 j, Point2 d) {
  final dx = px - j.x, dy = py - j.y;
  final t = dx * d.x + dy * d.y;
  if (t <= 0) return math.sqrt(dx * dx + dy * dy);
  return (dx * d.y - dy * d.x).abs();
}

/// Fit two rays from one point to [pixels]: for each candidate bend, the two
/// strongest directions from it; the bend whose rays leave the fewest pixels
/// off a line wins. Distances are truncated at [trunc], so stray blobs that
/// are not on a line (reflections, holes, odd changes) don't pull the fit.
TwoRays? fitTwoRays(List<int> pixels, int w, double trunc, bool Function(int) isShadow) {
  if (pixels.length < 8) return null;
  final stride = math.max(1, pixels.length ~/ 700);
  final pts = <int>[for (var k = 0; k < pixels.length; k += stride) pixels[k]];
  final xs = [for (final i in pts) _x(i, w).toDouble()], ys = [for (final i in pts) _y(i, w).toDouble()];
  final n = pts.length;
  const bins = 90;

  (Point2, Point2?, double) raysFrom(Point2 j) {
    final hist = List<double>.filled(bins, 0);
    final ang = List<double>.filled(n, 0), dist = List<double>.filled(n, 0);
    for (var k = 0; k < n; k++) {
      final dx = xs[k] - j.x, dy = ys[k] - j.y, d = math.sqrt(dx * dx + dy * dy);
      dist[k] = d;
      if (d < 1.5) continue;
      final a = math.atan2(dy, dx);
      ang[k] = a;
      hist[(((a + math.pi) / (2 * math.pi)) * bins).floor() % bins] += 1;
    }
    final sm = [for (var b = 0; b < bins; b++) hist[(b + bins - 1) % bins] + 2 * hist[b] + hist[(b + 1) % bins]];
    var p1 = 0;
    for (var b = 1; b < bins; b++) {
      if (sm[b] > sm[p1]) p1 = b;
    }
    var p2 = -1;
    for (var b = 0; b < bins; b++) {
      final sep = math.min((b - p1).abs(), bins - (b - p1).abs());
      if (sep < 6) continue; // 24 degrees
      if (p2 < 0 || sm[b] > sm[p2]) p2 = b;
    }
    final total = sm.reduce((a, b) => a + b);
    Point2 refine(int peak) {
      final c = -math.pi + (peak + 0.5) * 2 * math.pi / bins;
      var sx = 0.0, sy = 0.0;
      for (var k = 0; k < n; k++) {
        if (dist[k] < 1.5) continue;
        var da = (ang[k] - c).abs();
        if (da > math.pi) da = 2 * math.pi - da;
        if (da > 20 * math.pi / 180) continue;
        sx += math.cos(ang[k]) * dist[k];
        sy += math.sin(ang[k]) * dist[k];
      }
      final m = math.sqrt(sx * sx + sy * sy);
      return m == 0 ? Point2(math.cos(c), math.sin(c)) : Point2(sx / m, sy / m);
    }

    final d1 = refine(p1);
    final d2 = p2 >= 0 && sm[p2] >= twoRayMinShare * total ? refine(p2) : null;
    var cost = 0.0;
    for (var k = 0; k < n; k++) {
      var d = _rayDist(xs[k], ys[k], j, d1);
      if (d2 != null) d = math.min(d, _rayDist(xs[k], ys[k], j, d2));
      cost += math.min(d, trunc);
    }
    return (d1, d2, cost / n);
  }

  // Coarse: bends at the shape's own pixels; then a 1 px grid round the best.
  final cstride = math.max(1, n ~/ 80);
  var best = Point2(xs[0], ys[0]);
  var bestR = raysFrom(best);
  for (var k = cstride; k < n; k += cstride) {
    final j = Point2(xs[k], ys[k]);
    final r = raysFrom(j);
    if (r.$3 < bestR.$3) {
      best = j;
      bestR = r;
    }
  }
  final c0 = best;
  for (var dy = -4; dy <= 4; dy++) {
    for (var dx = -4; dx <= 4; dx++) {
      final j = Point2(c0.x + dx, c0.y + dy);
      final r = raysFrom(j);
      if (r.$3 < bestR.$3) {
        best = j;
        bestR = r;
      }
    }
  }
  final (d1, d2, cost) = bestR;
  // Pixels, extent and colour of each ray.
  final t1 = <double>[], t2 = <double>[];
  var s1 = 0, s2 = 0;
  for (var k = 0; k < n; k++) {
    final a = _rayDist(xs[k], ys[k], best, d1);
    final b = d2 == null ? double.infinity : _rayDist(xs[k], ys[k], best, d2);
    if (math.min(a, b) > trunc) continue;
    final dx = xs[k] - best.x, dy = ys[k] - best.y;
    if (a <= b) {
      t1.add(dx * d1.x + dy * d1.y);
      if (isShadow(pts[k])) s1++;
    } else {
      t2.add(dx * d2!.x + dy * d2.y);
      if (isShadow(pts[k])) s2++;
    }
  }
  double ext(List<double> t) {
    if (t.isEmpty) return 0;
    t.sort();
    return math.max(0, t[(t.length * 0.97).floor().clamp(0, t.length - 1)]);
  }

  return TwoRays(best, d1, d2, ext(t1), ext(t2), t1.length * stride, t2.length * stride,
      t1.isEmpty ? 0 : s1 / t1.length, t2.isEmpty ? 0 : s2 / t2.length, cost, 1 - cost / trunc);
}

/// Along one straight line of changed pixels: where the colour changes from
/// knife to shadow (Nigel: "colour change can be used as another tool if there
/// is no clear angle change"). Returns the point on the line and how cleanly
/// the two sides split (1: every pixel on its side's colour), or null.
(Point2, double)? colourChange(List<int> pixels, int w, bool Function(int) isShadow) {
  if (pixels.length < 10) return null;
  var mx = 0.0, my = 0.0;
  for (final i in pixels) {
    mx += _x(i, w);
    my += _y(i, w);
  }
  mx /= pixels.length;
  my /= pixels.length;
  var sxx = 0.0, syy = 0.0, sxy = 0.0;
  for (final i in pixels) {
    final dx = _x(i, w) - mx, dy = _y(i, w) - my;
    sxx += dx * dx;
    syy += dy * dy;
    sxy += dx * dy;
  }
  final a = 0.5 * math.atan2(2 * sxy, sxx - syy);
  final v = Point2(math.cos(a), math.sin(a));
  final ts = <(double, bool, double)>[];
  for (final i in pixels) {
    final dx = _x(i, w) - mx, dy = _y(i, w) - my;
    ts.add((dx * v.x + dy * v.y, isShadow(i), -dx * v.y + dy * v.x));
  }
  ts.sort((p, q) => p.$1.compareTo(q.$1));
  final nS = ts.where((t) => t.$2).length, nK = ts.length - nS;
  if (nS < 4 || nK < 4) return null;
  // Split k: [0, k) one colour, [k, n) the other; both orientations.
  var bestK = 0, bestErr = ts.length;
  var sBefore = 0;
  for (var k = 0; k <= ts.length; k++) {
    if (k > 0 && ts[k - 1].$2) sBefore++;
    final kBefore = k - sBefore;
    final e1 = sBefore + (nK - kBefore); // knife then shadow
    final e2 = kBefore + (nS - sBefore); // shadow then knife
    final e = math.min(e1, e2);
    if (e < bestErr) {
      bestErr = e;
      bestK = k;
    }
  }
  final t0 = bestK == 0 ? ts.first.$1 : bestK == ts.length ? ts.last.$1 : (ts[bestK - 1].$1 + ts[bestK].$1) / 2;
  // The line's centre across, near the split.
  var so = 0.0, no = 0;
  for (final t in ts) {
    if ((t.$1 - t0).abs() <= 2) {
      so += t.$3;
      no++;
    }
  }
  final off = no == 0 ? 0.0 : so / no;
  return (Point2(mx + v.x * t0 - v.y * off, my + v.y * t0 + v.x * off), 1 - bestErr / ts.length);
}


/// Round 7's answer: the entry, the step that chose it, and the two fitted
/// lines (knife, shadow) for the Scoring check to draw.
class Round7Answer {
  Round7Answer(this.entry, this.step, [this.knifeLine, this.shadowLine]);
  final Point2? entry;
  final String step;
  final (Point2, Point2)? knifeLine, shadowLine;
}

/// The cue weights, fitted by logistic regression on the fitted scene sets
/// (round7_votes.py): a positive total votes for the knife's end a. Contact
/// darkening and the bend carry most of it.
const round7Weights = (contact: 80.07, lean: 1.501, bend: 7.139, meet: 4.171, rays: 1.18);

/// The bend counts as clear between these angles (degrees). Up to 168: a
/// knife pitched up in high sun stands nearly in line with its shadow falling
/// straight down, a kink of 12 to 20 degrees that still marks the cut (Nigel's
/// throw 26: steel, high sun, pitch 30).
const bendClear = (20.0, 168.0);

/// Round 8, flat light: contact darkening decides a slanted knife's end down
/// to this margin (round 3's 0.015 elsewhere).
const flatContactMargin = 0.008;

/// Round 8: how clearly one end must be narrower (relative width difference)
/// for the width taper to decide.
const taperGate = 0.5;

/// The width-taper vote, positive for end a: the end the calibration knife
/// says is the tip (its board end looked narrower, [calTaper] < 1, or wider,
/// > 1). Zero when the calibration knife showed no clear taper (a spear
/// tapers both ends).
double taperVote(Iterable<int> pix, int w, Ends e, double? calTaper) {
  if (calTaper == null || (calTaper - 1).abs() < 0.1) return 0;
  final (wa, wb) = endWidths(pix, w, e);
  final m = math.max(wa, wb);
  if (m <= 0) return 0;
  final t = (wb - wa) / m; // positive: end a is narrower
  return calTaper > 1 ? -t : t;
}

/// Round 10 (Nigel, on photo-real throw 12: steel, low light, straight): a
/// shadow only darkens, so a pixel clearly brighter than the empty board is
/// the knife. A straight knife shows its steel first, at the cut, and its
/// shadow runs on from there; a leaning knife's shadow starts at the cut and
/// its steel lies out along the knife. So when the brightened pixels are
/// bunched at one end of the shape, that end is the entry.
var useSteelFirst = false; // round 10: off (b2 +0.3, overcast -2.6: fails the 1-point rule)

/// How much brighter than the empty board (0-255 luma) counts as steel.
const steelRise = 25;

/// The brightened pixels must sit within this fraction of the shape's length
/// of one end, and span no more than [steelSpan] of it.
const steelReach = 0.3, steelSpan = 0.45;

/// The share of the shape's far half that must be shadow.
const steelFarShadow = 0.5;

Iterable<int> _shapeOf(Map<String, Object?> probe) => probe['shape'] as Iterable<int>;

/// The end of [e] the steel is bunched at, or null when there's no clear
/// bright steel, or it lies along the shape (a leaning knife).
Point2? steelFirstEnd(Frame before, Frame after, List<int> shape, Set<int> shadow, int w, Ends e, double ringPx) {
  final dx = e.b.x - e.a.x, dy = e.b.y - e.a.y;
  final len2 = dx * dx + dy * dy;
  if (len2 < 1) return null;
  final ts = <double>[];
  for (final i in shape) {
    if (after.luma.pixels[i] - before.luma.pixels[i] < steelRise) continue;
    ts.add((((i % w) - e.a.x) * dx + ((i ~/ w) - e.a.y) * dy) / len2);
  }
  if (ts.length < math.max(12, ringPx * 0.6)) return null;
  ts.sort();
  final lo = ts[(ts.length * 0.1).floor()], hi = ts[(ts.length * 0.9).floor()], mid = ts[ts.length ~/ 2];
  if (hi - lo > steelSpan) return null;
  final atA = mid <= steelReach;
  if (!atA && mid < 1 - steelReach) return null;
  // And the shadow runs on from the steel: most of the shape's far half is shadow.
  var far = 0, farShadow = 0;
  for (final i in shape) {
    final t = (((i % w) - e.a.x) * dx + ((i ~/ w) - e.a.y) * dy) / len2;
    if (atA ? t < 0.5 : t > 0.5) continue;
    far++;
    if (shadow.contains(i)) farShadow++;
  }
  if (far == 0 || farShadow < steelFarShadow * far) return null;
  return atA ? e.a : e.b;
}

double _d(Point2? a, Point2? b) =>
    a == null || b == null ? 999 : math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));

/// Round 7: the shape as two lines, knife and shadow, bent at the entry; the
/// knife's end chosen by weighed votes. In flat light (the calibration knife
/// cast no shadow) round 6's answer stands.
Round7Answer estimate7(Frame before, Frame after, TargetCalibration cal, Point2 bull, Learned2 l) {
  final w = after.rgb.width;
  estimate2Probe = {};
  final r6 = estimate2(before, after, cal, bull, l, order: 'a');
  final probe = estimate2Probe!;
  estimate2Probe = null;
  final e = probe['ends'] as Ends?;
  if (e == null) return Round7Answer(r6['G'], 'round 6 (no knife line)');
  final shadow = probe['shadow'] as Set<int>, knife = probe['knife'] as Set<int>;
  final kp = probe['kp'] as List<int>;
  final lean = probe['lean'] as Point2?;
  final straightLen = probe['straightLen'] as double;
  final pix = [...knife, ...shadow]..sort();
  final tr = fitTwoRays(pix, w, math.max(2.0, l.ringPx * 0.15), shadow.contains);
  (Point2, Point2)? kLine, sLine;
  final bend = tr?.bendDeg;
  final clear = bend != null && bend >= bendClear.$1 && bend <= bendClear.$2;
  if (tr != null && tr.d2 != null) {
    final r1 = (tr.j, tr.end1()), r2 = (tr.j, tr.end2()!);
    final firstIsKnife = tr.shadow1 <= tr.shadow2;
    kLine = firstIsKnife ? r1 : r2;
    sLine = firstIsKnife ? r2 : r1;
  }
  Round7Answer answer(Point2? p, String step) => Round7Answer(p, step, kLine, sLine);
  if (l.shadow.u == null) {
    // Round 8, flat light (no shadow to bend against), a slanted knife only:
    // weak contact darkening still points the right way more often than the
    // lean; failing that, the end the calibration knife's taper says is the
    // tip (Nigel: "is it possible to see the width change?").
    if (e.length <= straightLen) return answer(r6['G'], 'round 6 (flat light)');
    final skip = {...knife, ...shadow};
    final c = darkeningNear(before, after, e.a, skip, l.ringPx) - darkeningNear(before, after, e.b, skip, l.ringPx);
    if (c.abs() > contactMargin) return answer(r6['G'], 'round 6 (flat light)');
    if (c.abs() > flatContactMargin) return answer(c > 0 ? e.a : e.b, 'contact (flat light)');
    final t = taperVote(pix, w, e, l.taper);
    if (t.abs() > taperGate) return answer(t > 0 ? e.a : e.b, 'width taper (flat light)');
    return answer(r6['G'], 'round 6 (flat light)');
  }
  final j = tr?.j;
  // A clear bend is the entry, whichever line the colours call the knife: a
  // black knife can read as shadow and its thin shadow as knife (Nigel's
  // throw 26), so the bend need not be near the knife pixels' ends.
  if (clear) return answer(j, e.length <= straightLen ? 'bend (straight knife)' : 'bend');
  if (e.length <= straightLen) return answer(r6['F'], 'lean end (straight knife)');
  if (useSteelFirst) {
    final s = steelFirstEnd(before, after, [..._shapeOf(probe)], shadow, w, e, l.ringPx);
    if (s != null) return answer(s, 'steel first');
  }
  // Slanted: which end went in? Votes, positive for end a.
  final len = math.max(1.0, e.length);
  double tl(Point2 p) => lean == null ? 0 : p.x * lean.x + p.y * lean.y;
  final skip = {...knife, ...shadow};
  final m = lineMeeting(kp, shadow, w, l.ringPx);
  final vContact = darkeningNear(before, after, e.a, skip, l.ringPx) - darkeningNear(before, after, e.b, skip, l.ringPx);
  final vLean = (tl(e.b) - tl(e.a)) / len;
  final vBend = clear ? (_d(j, e.b) - _d(j, e.a)) / len : 0.0;
  final vMeet = m == null ? 0.0 : (_d(m, e.b) - _d(m, e.a)) / len;
  var vRays = 0.0;
  if (tr != null && tr.d2 != null && clear) {
    final knifeEnd = tr.shadow1 <= tr.shadow2 ? tr.end1() : tr.end2()!;
    vRays = (_d(knifeEnd, e.a) - _d(knifeEnd, e.b)) / len * (tr.shadow1 - tr.shadow2).abs();
  }
  const k = round7Weights;
  final vote = k.contact * vContact + k.lean * vLean + k.bend * vBend + k.meet * vMeet + k.rays * vRays;
  final end = vote > 0 ? e.a : e.b;
  final reach = 0.8 * l.ringPx;
  if (m != null && _d(m, end) <= reach) return answer(m, 'line crossing');
  return answer(end, 'voted end');
}
