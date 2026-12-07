// PROTOTYPE: why G picks the wrong end on 30° knives.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/scoring/target_model.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/target_mapping.dart';

import 'shadow_lib.dart';

void main() {
  // A harness, not a check: runs only when asked (PROTOTYPE=1).
  if (Platform.environment['PROTOTYPE'] != '1') {
    test('shadow-entry harness (set PROTOTYPE=1 to run)', () {}, skip: 'prototype harness');
    return;
  }
  test('diag2', () {
    final which = Platform.environment['DIAG'] ?? 'full/overcast';
    final folder = '$dir/$which';
    final key = jsonDecode(File('$folder/key.json').readAsStringSync()) as Map<String, dynamic>;
    final w = key['width'] as int, h = key['height'] as int;
    final cal = calibrationOf(key['board'] as Map<String, dynamic>, w, h);
    final bl = (key['board'] as Map)['bull'] as List;
    final bull = Point2((bl[0] as num).toDouble(), (bl[1] as num).toDouble());
    final before = load('$folder/before.jpg');
    final l = learn2(before, load('$folder/calib.jpg'), cal, bull);
    final mapping = TargetMapping(cal);
    final model = TargetModel.katta();
    var n = 0;
    final why = <String, int>{};
    for (final t in (key['throws'] as List).cast<Map<String, dynamic>>()) {
      final pitch = t['pitchDeg'] as int, yaw = t['yawDeg'] as int;
      if (pitch.abs() + yaw.abs() != 30) continue;
      final after = load('$folder/${t['file']}');
      final e = estimate2(before, after, cal, bull, l);
      final truth = t['score'] as int;
      final g = e['G'] == null ? null : model.scoreAt(mapping.toTarget(e['G']!));
      if (g == truth) continue;
      final shape = newShapeMerged(before, after, cal, gap: math.max(3, l.ringPx * 0.3));
      final knife = {for (final i in shape) if (!l.shadow.isShadow(before, after, i)) i};
      final kp = cleanKnife(knife, w, math.max(3, l.ringPx * 0.3));
      final ends = endsOf(kp, w)!;
      final looks = endLooks(kp, w, ends, after.rgb);
      final entry = t['entry'] as List;
      final te = Point2((entry[0] as num).toDouble(), (entry[1] as num).toDouble());
      double d(Point2 p) => math.sqrt(math.pow(p.x - te.x, 2) + math.pow(p.y - te.y, 2));
      final rightEnd = d(ends.a) < d(ends.b) ? 'a' : 'b';
      final pickedEnd = e['G'] == null ? '-' : (d(ends.a) < d(ends.b) == (math.pow(e['G']!.x - ends.a.x, 2) + math.pow(e['G']!.y - ends.a.y, 2) < math.pow(e['G']!.x - ends.b.x, 2) + math.pow(e['G']!.y - ends.b.y, 2)) ? 'right end' : 'wrong end');
      final reason = pickedEnd == 'right end'
          ? 'right end, still wrong ring (dist ${math.min(d(ends.a), d(ends.b)).toStringAsFixed(1)} px)'
          : 'wrong end';
      why[reason.startsWith('right') ? 'right end' : 'wrong end'] = (why[reason.startsWith('right') ? 'right end' : 'wrong end'] ?? 0) + 1;
      if (n++ < 25) {
        // ignore: avoid_print
        print('#${t['index']} r${t['ring']} a${(t['angleDeg'] as num).round()} p$pitch y$yaw ${t['knife']} truth $truth G $g | '
            'len ${ends.length.toStringAsFixed(0)} (straight<=${(l.leanLength * 1.6 + 3).toStringAsFixed(0)}) widths ${looks.$1.toStringAsFixed(1)}/${looks.$2.toStringAsFixed(1)} '
            'steel ${looks.$3.toStringAsFixed(2)}/${looks.$4.toStringAsFixed(2)} entry is end $rightEnd; $reason; knife px ${kp.length}');
      }
    }
    // ignore: avoid_print
    print(why);
  });
}
