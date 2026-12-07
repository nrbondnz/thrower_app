// PROTOTYPE (reset plan ticket 15), round 3: realistic knives.
//   KNIFE=steel CALIB=steel SHADOW3_OUT=<file.csv> flutter test test/prototype/shadow_round3_test.dart
// Reads prototype/simulator's out/shadow_entry3/<type>/..., learns from CALIB's
// calibration knife (default: the same type as the thrown knives) and writes
// one CSV row per throw: A, B, E (round 1) and G (round 2's combined rule).
// METHODS=G scores G only (the mixed sets).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/scoring/target_model.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/target_mapping.dart';

import 'shadow_lib.dart';

final dir3 = Platform.environment['SHADOW3_DIR'] ??
    'C:/dev/flutter_projs/thrower_app-simulator-prototype/prototype/simulator/out/shadow_entry3';

void main() {
  test('round 3', () {
    final knife = Platform.environment['KNIFE'] ?? 'steel';
    final calibType = Platform.environment['CALIB'] ?? knife;
    final framings = (Platform.environment['FRAMINGS'] ?? 'full,small').split(',');
    final gOnly = Platform.environment['METHODS'] == 'G';
    final model = TargetModel.katta();
    final csv = StringBuffer('knife,calib,framing,sun,index,ring,angle,pitch,yaw,worn,truth,A,B,E,G,G2,G3,G4,G5,contact\n');
    for (final framing in framings) {
      for (final sun in (Platform.environment['SUNS'] ?? 'left,right,upper-left,upper-right,high,overcast').split(',')) {
        final folder = '$dir3/$knife/$framing/$sun';
        final key = jsonDecode(File('$folder/key.json').readAsStringSync()) as Map<String, dynamic>;
        final w = key['width'] as int, h = key['height'] as int;
        final cal = calibrationOf(key['board'] as Map<String, dynamic>, w, h);
        final bl = (key['board'] as Map)['bull'] as List;
        final bull = Point2((bl[0] as num).toDouble(), (bl[1] as num).toDouble());
        final appStep = framing == 'full' ? (key['appScale'] as num).toDouble() : 1.0;
        final mapping = TargetMapping(cal);
        final before = load('$folder/before.jpg');
        final calib = load('$dir3/$calibType/$framing/$sun/calib.jpg');
        final l1 = gOnly ? null : learn(before, calib, cal, bull);
        final l2 = learn2(before, calib, cal, bull);
        // ignore: avoid_print
        print('$knife<-$calibType $framing/$sun: lean ${l2.lean == null ? '-' : '(${l2.lean!.x.toStringAsFixed(2)},${l2.lean!.y.toStringAsFixed(2)}) ${l2.leanLength.toStringAsFixed(1)}'}'
            ' ring ${l2.ringPx.toStringAsFixed(1)} smooth ${l2.smoothThr?.toStringAsFixed(1) ?? 'off'} shadow ${l2.shadow.u == null ? '-' : '${l2.shadow.length.toStringAsFixed(0)} px'} ratio ${l2.shadow.shadowRatio?.map((v) => v.toStringAsFixed(2)).join('/')}');
        for (final t in (key['throws'] as List).cast<Map<String, dynamic>>()) {
          final after = load('$folder/${t['file']}');
          int? sc(Point2? p) => p == null ? null : model.scoreAt(mapping.toTarget(p));
          final e1 = gOnly ? const <String, Point2?>{} : estimate(before, after, cal, bull, l1!, appStep);
          final e2 = estimate2(before, after, cal, bull, l2);
          // Round 3 candidates: the contact cue (any knife), then the lean.
          final g2 = estimate2(before, after, cal, bull, l2, order: 'a', straight: 0);
          final g3 = estimate2(before, after, cal, bull, l2, order: 'a');
          final g4 = estimate2(before, after, cal, bull, l2, order: 'ac');
          final g5 = estimate2(before, after, cal, bull, l2, order: 'ad');
          final angle = (((t['angleDeg'] as num).toDouble() % 360) + 360) % 360;
          csv.writeln('$knife,$calibType,$framing,$sun,${t['index']},${t['ring']},${angle.round()},${t['pitchDeg']},${t['yawDeg']},'
              '${t['worn']},${t['score']},${sc(e1['A']) ?? ''},${sc(e1['B']) ?? ''},${sc(e1['E']) ?? ''},${sc(e2['G']) ?? ''},${sc(g2['G']) ?? ''},${sc(g3['G']) ?? ''},${sc(g4['G']) ?? ''},${sc(g5['G']) ?? ''},${t['contact'] ?? ''}');
        }
      }
    }
    File(Platform.environment['SHADOW3_OUT']!).writeAsStringSync(csv.toString());
  }, timeout: const Timeout(Duration(minutes: 90)));
}
