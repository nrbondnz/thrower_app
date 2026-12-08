// PROTOTYPE (reset plan ticket 15, round 7): for each throw, the two-line fit
// (knife and shadow joined at the entry), the colour change along the line,
// each cue's vote between the knife's two ends, and the score at every
// candidate point, for round7_votes.py to weigh (fitted) and test (held-out).
//
//   PROTOTYPE=1 R7_DIR=.../out/shadow_entry4 KNIFE=black FRAMINGS=full SUNS=mid-right \
//     R7_OUT=out.csv flutter test test/prototype/shadow_round7_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/scoring/target_model.dart';
import 'package:thrower_app/scoring_check/round7.dart';
import 'package:thrower_app/scoring_check/scoring_check.dart';
import 'package:thrower_app/scoring_check/shadow_rules.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/target_mapping.dart';

double dist(Point2? a, Point2? b) => a == null || b == null ? 999 : math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));

void main() {
  if (Platform.environment['PROTOTYPE'] != '1') {
    test('shadow-entry harness (set PROTOTYPE=1 to run)', () {}, skip: 'prototype harness');
    return;
  }
  test('round 7 features', () {
    final env = Platform.environment;
    final root = env['R7_DIR']!;
    final knifeType = env['KNIFE'] ?? 'steel';
    final framings = (env['FRAMINGS'] ?? 'full,small').split(',');
    final suns = env['SUNS']!.split(',');
    final model = TargetModel.katta();
    twoRayMinShare = double.parse(env['R7_SHARE'] ?? '0.015');
    final cols = [
      'knife', 'framing', 'sun', 'index', 'ring', 'angle', 'pitch', 'yaw', 'truth', //
      'r5', 'r6', 'r7', 'step', 'we6', 'we7', 'sA', 'sB', 'sJ', 'sM', 'sC', 'sF',
      'len', 'straight', 'ringPx', 'bend', 'fit', 'clean',
      'dTa', 'dTb', 'dJa', 'dJb', 'dMa', 'dMb', 'dCa', 'dCb', 'dTJ', 'dTM', 'dTC',
      'vLean', 'vContact', 'vContactK', 'vShadowDir', 'vAdjacent', 'vBend', 'vMeet', 'vColour', 'vSteel', 'vWidth', 'vRays', 'raysColour', 'kwA', 'kwB', 'awA', 'awB', 'calTaper',
    ];
    final csv = StringBuffer('${cols.join(',')}\n');
    String f(double v) => v.toStringAsFixed(3);
    for (final framing in framings) {
      for (final sun in suns) {
        final folder = '$root/$knifeType/$framing/$sun';
        final key = jsonDecode(File('$folder/key.json').readAsStringSync()) as Map<String, dynamic>;
        final w = key['width'] as int, h = key['height'] as int;
        final board = key['board'] as Map<String, dynamic>;
        final cal = calibrationOf(board, w, h);
        final bl = board['bull'] as List;
        final bull = Point2((bl[0] as num).toDouble(), (bl[1] as num).toDouble());
        final mapping = TargetMapping(cal);
        final before = decodeFrame(File('$folder/before.jpg').readAsBytesSync());
        final calib = decodeFrame(File('$folder/calib.jpg').readAsBytesSync());
        final (l, _) = learnFrames(board, w, h, (key['appScale'] as num).toDouble(), before, calib);
        for (final t in (key['throws'] as List).cast<Map<String, dynamic>>()) {
          final after = decodeFrame(File('$folder/${t['file']}').readAsBytesSync());
          String sc(Point2? p) => p == null ? '' : '${model.scoreAt(mapping.toTarget(p))}';
          useLineMeeting = false;
          final r5 = estimate2(before, after, cal, bull, l, order: 'a');
          useLineMeeting = true;
          estimate2Probe = {};
          final r6 = estimate2(before, after, cal, bull, l, order: 'a');
          final probe = estimate2Probe!;
          estimate2Probe = null;
          final r7 = estimate7(before, after, cal, bull, l);
          final te = t['entry'] as List;
          final tp = Point2((te[0] as num).toDouble(), (te[1] as num).toDouble());
          final angle = (((t['angleDeg'] as num).toDouble() % 360) + 360) % 360;
          final row = <String, String>{
            'knife': knifeType, 'framing': framing, 'sun': sun, 'index': '${t['index']}', 'ring': '${t['ring']}',
            'angle': '${angle.round()}', 'pitch': '${t['pitchDeg']}', 'yaw': '${t['yawDeg']}', 'truth': '${t['score']}',
            'r5': sc(r5['G']), 'r6': sc(r6['G']), 'r7': sc(r7.entry), 'step': r7.step, 'sF': sc(r6['F']), 'ringPx': f(l.ringPx),
          };
          final e = probe['ends'] as Ends?;
          if (e != null) {
            final shadow = probe['shadow'] as Set<int>, knife = probe['knife'] as Set<int>;
            final kp = probe['kp'] as List<int>;
            final lean = probe['lean'] as Point2?;
            final straightLen = probe['straightLen'] as double;
            final gap = math.max(3.0, l.ringPx * 0.3);
            final pix = [...knife, ...shadow]..sort();
            final trunc = math.max(2.0, l.ringPx * 0.15);
            final tr = fitTwoRays(pix, w, trunc, shadow.contains);
            final bend = tr?.bendDeg;
            final j = tr?.j;
            final cc = colourChange(pix, w, shadow.contains);
            final (kwa, kwb) = endWidths(kp, w, e);
            final (awa, awb) = endWidths(pix, w, e);
            row.addAll({'kwA': f(kwa), 'kwB': f(kwb), 'awA': f(awa), 'awB': f(awb), 'calTaper': l.taper == null ? '' : f(l.taper!)});
            row['raysColour'] = tr == null || tr.d2 == null ? '' : f((tr.shadow1 - tr.shadow2).abs());
            final m = lineMeeting(kp, shadow, w, l.ringPx);
            final len = math.max(1.0, e.length);
            // A miss at the wrong end: the answer nearer the end that isn't the entry.
            final entryEnd = dist(tp, e.a) < dist(tp, e.b) ? e.a : e.b, otherEnd = entryEnd == e.a ? e.b : e.a;
            String wrongEnd(Point2? p, String s) =>
                p != null && s != '${t['score']}' && dist(p, otherEnd) < dist(p, entryEnd) ? '1' : '0';
            row['we6'] = wrongEnd(r6['G'], row['r6']!);
            row['we7'] = wrongEnd(r7.entry, row['r7']!);
            row.addAll({
              'sA': sc(e.a), 'sB': sc(e.b), 'sJ': sc(j), 'sM': sc(m), 'sC': sc(cc?.$1),
              'len': f(e.length), 'straight': e.length <= straightLen ? '1' : '0',
              'bend': bend == null ? '' : f(bend), 'fit': tr == null ? '' : f(tr.fit), 'clean': cc == null ? '' : f(cc.$2),
              'dTa': f(dist(tp, e.a)), 'dTb': f(dist(tp, e.b)), 'dJa': f(dist(j, e.a)), 'dJb': f(dist(j, e.b)),
              'dMa': f(dist(m, e.a)), 'dMb': f(dist(m, e.b)), 'dCa': f(dist(cc?.$1, e.a)), 'dCb': f(dist(cc?.$1, e.b)),
              'dTJ': f(dist(tp, j)), 'dTM': f(dist(tp, m)), 'dTC': f(dist(tp, cc?.$1)),
            });
            // Votes: positive for end a, negative for end b.
            double tl(Point2 p) => lean == null ? 0 : p.x * lean.x + p.y * lean.y;
            row['vLean'] = f((tl(e.b) - tl(e.a)) / len);
            final skip = {...knife, ...shadow};
            row['vContact'] = f(darkeningNear(before, after, e.a, skip, l.ringPx) - darkeningNear(before, after, e.b, skip, l.ringPx));
            row['vContactK'] =
                f(darkeningNear(before, after, e.a, knife, l.ringPx) - darkeningNear(before, after, e.b, knife, l.ringPx));
            final u = l.shadow.u;
            if (u != null) {
              int cone(Point2 p) {
                var c = 0;
                for (final i in shadow) {
                  final dx = px(i, w) - p.x, dy = py(i, w) - p.y, d = math.sqrt(dx * dx + dy * dy);
                  if (d < 1 || d > l.shadow.length * 1.5 + gap) continue;
                  if ((dx * u.x + dy * u.y) / d > math.cos(35 * math.pi / 180)) c++;
                }
                return c;
              }
              final ca = cone(e.a), cb = cone(e.b);
              row['vShadowDir'] = f((ca - cb) / (ca + cb + 1));
            } else {
              row['vShadowDir'] = '0';
            }
            int near(Point2 p) => shadow.where((i) => math.pow(px(i, w) - p.x, 2) + math.pow(py(i, w) - p.y, 2) <= gap * gap * 2.25).length;
            final na = near(e.a), nb = near(e.b);
            row['vAdjacent'] = f((na - nb) / (na + nb + 1));
            final clearBend = bend != null && bend >= 20 && bend <= 160;
            row['vBend'] = clearBend ? f((dist(j, e.b) - dist(j, e.a)) / len) : '0';
            row['vMeet'] = m == null ? '0' : f((dist(m, e.b) - dist(m, e.a)) / len);
            row['vColour'] = cc == null ? '0' : f((dist(cc.$1, e.b) - dist(cc.$1, e.a)) / len * cc.$2);
            final (wa, wb, sa, sb) = endLooks(kp, w, e, after.rgb);
            row['vSteel'] = f(sa - sb);
            row['vWidth'] = f((wb - wa) / math.max(1.0, math.max(wa, wb)));
            // Which ray is the knife (less shadow colour): its far end is the
            // handle, so the end of [e] nearer that far end is not the entry.
            if (tr != null && tr.d2 != null && clearBend) {
              final knifeEnd = tr.shadow1 <= tr.shadow2 ? tr.end1() : tr.end2()!;
              row['vRays'] = f((dist(knifeEnd, e.a) - dist(knifeEnd, e.b)) / len * (tr.shadow1 - tr.shadow2).abs());
            } else {
              row['vRays'] = '0';
            }
          }
          csv.writeln([for (final c in cols) row[c] ?? ''].join(','));
        }
      }
    }
    File(env['R7_OUT']!).writeAsStringSync(csv.toString());
  }, timeout: const Timeout(Duration(minutes: 240)));
}
