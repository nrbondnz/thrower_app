// PROTOTYPE (reset plan ticket 15, round 6): the New rule (lib/scoring_check,
// what the phone runs) on whole scene sets, with a diagnosis of each miss:
// where the entry landed against the truth, and what the pixels round the
// true entry were taken for (knife, shadow, the faint rim, or unchanged).
//
//   PROTOTYPE=1 R6_DIR=.../out/shadow_entry4 KNIFE=black FRAMINGS=full SUNS=mid-right \
//     R6_OUT=out.csv [R6_CROPS=dir R6_CROPN=40] flutter test test/prototype/shadow_round6_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:thrower_app/scoring/target_model.dart';
import 'package:thrower_app/scoring_check/scoring_check.dart';
import 'package:thrower_app/scoring_check/shadow_rules.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/target_mapping.dart';

void main() {
  if (Platform.environment['PROTOTYPE'] != '1') {
    test('shadow-entry harness (set PROTOTYPE=1 to run)', () {}, skip: 'prototype harness');
    return;
  }
  test('round 6', () {
    final env = Platform.environment;
    final root = env['R6_DIR']!;
    final knife = env['KNIFE'] ?? 'steel';
    final framings = (env['FRAMINGS'] ?? 'full,small').split(',');
    final suns = env['SUNS']!.split(',');
    // 0: round 5's rule; 1: round 6's (the knife's and shadow's lines meeting).
    final variants = (env['R6_VARIANTS'] ?? '0,1').split(',').map(int.parse).toList();
    final crops = env['R6_CROPS'];
    var cropsLeft = int.parse(env['R6_CROPN'] ?? '40');
    final model = TargetModel.katta();
    final csv = StringBuffer('knife,framing,sun,index,ring,angle,pitch,yaw,truth,'
        '${[for (final v in variants) 'N$v'].join(',')},err,along,perp,cat,shapeGap,nearKnife,nearShadow,nearFaint,nearNone\n');
    for (final framing in framings) {
      for (final sun in suns) {
        final folder = '$root/$knife/$framing/$sun';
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
          int? sc(Point2? p) => p == null ? null : model.scoreAt(mapping.toTarget(p));
          final answers = <Point2?>[];
          for (final v in variants) {
            useLineMeeting = v == 1;
            answers.add(estimate2(before, after, cal, bull, l, order: 'a')['G']);
          }
          useLineMeeting = variants.first == 1;
          final truth = t['score'] as int;
          final te = t['entry'] as List;
          final tp = Point2((te[0] as num).toDouble(), (te[1] as num).toDouble());
          // Diagnosis, on the first variant.
          final p = answers.first;
          final shape = newShapeMerged(before, after, cal, gap: math.max(3, l.ringPx * 0.3), smoothThr: l.smoothThr);
          final shadowSet = <int>{}, knifeSet = <int>{}, faint = <int>{};
          for (final i in shape) {
            if (isFaint(before, after, i)) {
              faint.add(i);
            } else if (l.shadow.isShadow(before, after, i)) {
              shadowSet.add(i);
            } else {
              knifeSet.add(i);
            }
          }
          final kp = cleanKnife(knifeSet, w, math.max(3, l.ringPx * 0.3));
          final e = endsOf(kp, w);
          var shapeGap = 999.0;
          for (final i in shape) {
            shapeGap = math.min(shapeGap, math.sqrt(math.pow(px(i, w) - tp.x, 2) + math.pow(py(i, w) - tp.y, 2)));
          }
          var nk = 0, ns = 0, nf = 0, nn = 0;
          for (var dy = -3; dy <= 3; dy++) {
            for (var dx = -3; dx <= 3; dx++) {
              if (dx * dx + dy * dy > 9) continue;
              final x = tp.x.round() + dx, y = tp.y.round() + dy;
              if (x < 0 || y < 0 || x >= w || y >= h) continue;
              final i = y * w + x;
              if (kp.contains(i)) {
                nk++;
              } else if (shadowSet.contains(i)) {
                ns++;
              } else if (faint.contains(i)) {
                nf++;
              } else {
                nn++;
              }
            }
          }
          var along = 0.0, perp = 0.0, err = 0.0;
          var cat = 'ok';
          if (p != null) {
            final ex = p.x - tp.x, ey = p.y - tp.y;
            err = math.sqrt(ex * ex + ey * ey);
            if (e != null) {
              final ax = e.b.x - e.a.x, ay = e.b.y - e.a.y, n = math.max(1e-9, math.sqrt(ax * ax + ay * ay));
              along = (ex * ax + ey * ay) / n;
              perp = (-ex * ay + ey * ax) / n;
            }
          }
          if (sc(p) != truth) {
            if (p == null || e == null) {
              cat = 'none';
            } else {
              final da = math.sqrt(math.pow(e.a.x - tp.x, 2) + math.pow(e.a.y - tp.y, 2));
              final db = math.sqrt(math.pow(e.b.x - tp.x, 2) + math.pow(e.b.y - tp.y, 2));
              final pickA = (p.x - e.a.x).abs() + (p.y - e.a.y).abs() < (p.x - e.b.x).abs() + (p.y - e.b.y).abs();
              final dPicked = pickA ? da : db, dOther = pickA ? db : da;
              if (dOther < dPicked && dOther < 6) {
                cat = 'wrong-end';
              } else if (shapeGap > 2) {
                cat = 'tip-not-changed'; // the true entry isn't in the changed shape at all
              } else if (nk == 0) {
                cat = 'tip-mislabelled'; // changed, but not taken for knife there
              } else {
                cat = 'other';
              }
            }
          }
          final angle = (((t['angleDeg'] as num).toDouble() % 360) + 360) % 360;
          csv.writeln('$knife,$framing,$sun,${t['index']},${t['ring']},${angle.round()},${t['pitchDeg']},${t['yawDeg']},$truth,'
              '${[for (final a in answers) sc(a) ?? ''].join(',')},${err.toStringAsFixed(1)},${along.toStringAsFixed(1)},'
              '${perp.toStringAsFixed(1)},$cat,${shapeGap.toStringAsFixed(1)},$nk,$ns,$nf,$nn');
          if (crops != null && cat != 'ok' && cropsLeft > 0) {
            cropsLeft--;
            final im = img.Image(width: w, height: h);
            for (var i = 0; i < w * h; i++) {
              final x = i % w, y = i ~/ w;
              if (kp.contains(i)) {
                im.setPixelRgb(x, y, 255, 0, 255);
              } else if (shadowSet.contains(i)) {
                im.setPixelRgb(x, y, 255, 220, 0);
              } else if (faint.contains(i)) {
                im.setPixelRgb(x, y, 140, 140, 140);
              } else if (shape.contains(i)) {
                im.setPixelRgb(x, y, 0, 200, 255);
              } else {
                im.setPixelRgb(x, y, after.rgb.pixels[i * 3], after.rgb.pixels[i * 3 + 1], after.rgb.pixels[i * 3 + 2]);
              }
            }
            final raw = img.Image(width: w, height: h);
            for (var i = 0; i < w * h; i++) {
              raw.setPixelRgb(i % w, i ~/ w, after.rgb.pixels[i * 3], after.rgb.pixels[i * 3 + 1], after.rgb.pixels[i * 3 + 2]);
            }
            for (final m in [im, raw]) {
              img.drawCircle(m, x: tp.x.round(), y: tp.y.round(), radius: 3, color: img.ColorRgb8(0, 255, 0));
              if (p != null) img.drawCircle(m, x: p.x.round(), y: p.y.round(), radius: 2, color: img.ColorRgb8(255, 0, 0));
            }
            final cs = framing == 'full' ? 70 : 40;
            final x0 = math.max(0, tp.x.round() - cs ~/ 2), y0 = math.max(0, tp.y.round() - cs ~/ 2);
            final side = img.Image(width: cs * 2, height: cs);
            img.compositeImage(side, img.copyCrop(raw, x: x0, y: y0, width: cs, height: cs), dstX: 0);
            img.compositeImage(side, img.copyCrop(im, x: x0, y: y0, width: cs, height: cs), dstX: cs);
            File('$crops/${knife}_${framing}_${sun}_${t['index']}_$cat.png')
                .writeAsBytesSync(img.encodePng(img.copyResize(side, width: cs * 2 * 4, interpolation: img.Interpolation.nearest)));
          }
        }
      }
    }
    File(env['R6_OUT']!).writeAsStringSync(csv.toString());
  }, timeout: const Timeout(Duration(minutes: 240)));
}
