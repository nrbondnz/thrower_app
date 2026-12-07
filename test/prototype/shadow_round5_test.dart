// PROTOTYPE (reset plan ticket 15, round 5): the lean from the locked board's
// shape. Throwaway; branch prototype/shadow-entry.
//
// For every throw, round 3's rule (order 'a') and the slant-toward-the-sun
// candidate (order 'ad', ALIGN) under each lean variant in VARIANTS:
//   knife            the calibration knife's lean (round 3)
//   board@FOV        (a) the board's shape only, nominal length NOMOUT
//   boardscale@FOV   (b) the board's direction; the calibration knife sets the
//                    length when its own lean agrees within AGREE degrees
// Columns G3_<variant> and G5_<variant>. Set the round-3 settings in the
// environment (SKIPSHADOW=1 CONTACT=0.015 FAINT=0.08 SMOOTH=1 SMOOTHMINRING=22).
//
//   KNIFE=cord SHADOW3_DIR=... SUNS=... VARIANTS=knife,board@70,boardscale@70 \
//     SHADOW5_OUT=out.csv SHADOW5_LOG=sets.csv flutter test test/prototype/shadow_round5_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/scoring/target_model.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/target_mapping.dart';

import 'board_geom.dart';
import 'shadow_lib.dart';

final dir5 = Platform.environment['SHADOW3_DIR'] ??
    'C:/dev/flutter_projs/thrower_app-simulator-prototype/prototype/simulator/out/shadow_entry3';

void main() {
  // A harness, not a check: runs only when asked (PROTOTYPE=1).
  if (Platform.environment['PROTOTYPE'] != '1') {
    test('shadow-entry harness (set PROTOTYPE=1 to run)', () {}, skip: 'prototype harness');
    return;
  }
  test('round 5', () {
    final knife = Platform.environment['KNIFE'] ?? 'steel';
    final framings = (Platform.environment['FRAMINGS'] ?? 'full,small').split(',');
    final suns = (Platform.environment['SUNS'] ?? 'left,right,upper-left,upper-right,high,overcast').split(',');
    final variants = (Platform.environment['VARIANTS'] ?? 'knife,board@70,boardscale@70').split(',');
    final agreeDeg = double.parse(Platform.environment['AGREE'] ?? '15');
    final nominal = double.parse(Platform.environment['NOMOUT'] ?? '0.6');
    final model = TargetModel.katta();
    final cols = [for (final v in variants) ...['G3_$v', 'G5_$v']];
    final csv = StringBuffer('knife,framing,sun,index,ring,angle,pitch,yaw,worn,contact,truth,${cols.join(',')}\n');
    final log = StringBuffer('knife,framing,sun,variant,tiltDeg,residual,knifeVsBoardDeg,agree,out\n');
    for (final framing in framings) {
      for (final sun in suns) {
        final folder = '$dir5/$knife/$framing/$sun';
        final key = jsonDecode(File('$folder/key.json').readAsStringSync()) as Map<String, dynamic>;
        final w = key['width'] as int, h = key['height'] as int;
        final cal = calibrationOf(key['board'] as Map<String, dynamic>, w, h);
        final bl = (key['board'] as Map)['bull'] as List;
        final bull = Point2((bl[0] as num).toDouble(), (bl[1] as num).toDouble());
        final mapping = TargetMapping(cal);
        final before = load('$folder/before.jpg');
        final calib = load('$folder/calib.jpg');
        final ls = <Learned2>[];
        for (final v in variants) {
          final l = learn2(before, calib, cal, bull);
          if (v != 'knife') {
            final mode = v.split('@')[0], fov = double.parse(v.split('@')[1]);
            final g = fitBoard(cal, bull, w, h, (key['appScale'] as num).toDouble() * 320, fov);
            l.geom = g;
            l.geomOut = nominal;
            final (bd, bl1) = g.leanAt(bull, 1);
            final kl = l.lean;
            final diff = kl == null ? 180.0 : math.acos((bd.x * kl.x + bd.y * kl.y).clamp(-1.0, 1.0)) * 180 / math.pi;
            final agree = diff <= agreeDeg;
            if (mode == 'boardscale' && agree) l.geomOut = l.leanLength / bl1;
            log.writeln('$knife,$framing,$sun,$v,${g.tiltDeg.toStringAsFixed(2)},${g.residual.toStringAsFixed(5)},'
                '${diff.toStringAsFixed(1)},$agree,${l.geomOut.toStringAsFixed(3)}');
          }
          ls.add(l);
        }
        for (final t in (key['throws'] as List).cast<Map<String, dynamic>>()) {
          final after = load('$folder/${t['file']}');
          int? sc(Point2? p) => p == null ? null : model.scoreAt(mapping.toTarget(p));
          final cells = <String>[];
          for (final l in ls) {
            cells.add('${sc(estimate2(before, after, cal, bull, l, order: 'a')['G']) ?? ''}');
            cells.add('${sc(estimate2(before, after, cal, bull, l, order: 'ad')['G']) ?? ''}');
          }
          final angle = (((t['angleDeg'] as num).toDouble() % 360) + 360) % 360;
          csv.writeln('$knife,$framing,$sun,${t['index']},${t['ring']},${angle.round()},${t['pitchDeg']},${t['yawDeg']},'
              '${t['worn']},${t['contact'] ?? ''},${t['score']},${cells.join(',')}');
        }
      }
    }
    File(Platform.environment['SHADOW5_OUT']!).writeAsStringSync(csv.toString());
    final lp = Platform.environment['SHADOW5_LOG'];
    if (lp != null) File(lp).writeAsStringSync(log.toString());
  }, timeout: const Timeout(Duration(minutes: 240)));
}
