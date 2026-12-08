// PROTOTYPE (ticket 15, round 7): one throw's crop with round 7's two fitted
// lines (knife pink, shadow yellow), the bend (white ring), the chosen entry
// (cyan), the true entry (green ring) and the knife pixels (magenta tint),
// next to the plain after-frame.
//   PROTOTYPE=1 CROP_DIR=<scene folder> CROP_IDX=102 CROP_OUT=x.png flutter test test/prototype/shadow_r7_crop_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:thrower_app/scoring_check/round7.dart';
import 'package:thrower_app/scoring_check/scoring_check.dart';
import 'package:thrower_app/scoring_check/shadow_rules.dart';
import 'package:thrower_app/vision/ellipse.dart';

void main() {
  if (Platform.environment['PROTOTYPE'] != '1') {
    test('shadow-entry harness (set PROTOTYPE=1 to run)', () {}, skip: 'prototype harness');
    return;
  }
  test('crop', () {
    final env = Platform.environment;
    final folder = env['CROP_DIR']!;
    final key = jsonDecode(File('$folder/key.json').readAsStringSync()) as Map<String, dynamic>;
    final w = key['width'] as int, h = key['height'] as int;
    final board = key['board'] as Map<String, dynamic>;
    final cal = calibrationOf(board, w, h);
    final bl = board['bull'] as List;
    final bull = Point2((bl[0] as num).toDouble(), (bl[1] as num).toDouble());
    final before = decodeFrame(File('$folder/before.jpg').readAsBytesSync());
    final (l, _) = learnFrames(board, w, h, (key['appScale'] as num).toDouble(), before,
        decodeFrame(File('$folder/calib.jpg').readAsBytesSync()));
    final t = (key['throws'] as List).cast<Map<String, dynamic>>().firstWhere((t) => '${t['index']}' == env['CROP_IDX']);
    final after = decodeFrame(File('$folder/${t['file']}').readAsBytesSync());
    estimate2Probe = {};
    estimate2(before, after, cal, bull, l, order: 'a');
    final probe = estimate2Probe!;
    estimate2Probe = null;
    final a = estimate7(before, after, cal, bull, l);
    final kp = (probe['kp'] as List<int>).toSet(), shadow = probe['shadow'] as Set<int>;
    final te = t['entry'] as List;
    final tp = Point2((te[0] as num).toDouble(), (te[1] as num).toDouble());
    img.Image frame(bool marks) {
      final im = img.Image(width: w, height: h);
      for (var i = 0; i < w * h; i++) {
        var r = after.rgb.pixels[i * 3], g = after.rgb.pixels[i * 3 + 1], b = after.rgb.pixels[i * 3 + 2];
        if (marks && kp.contains(i)) (r, g, b) = ((r + 255) ~/ 2, g ~/ 2, (b + 255) ~/ 2);
        if (marks && shadow.contains(i)) (r, g, b) = ((r + 255) ~/ 2, (g + 220) ~/ 2, b ~/ 2);
        im.setPixelRgb(i % w, i ~/ w, r, g, b);
      }
      return im;
    }
    final raw = frame(false), marked = frame(true);
    void ln((Point2, Point2)? s, img.Color c) {
      if (s == null) return;
      img.drawLine(marked, x1: s.$1.x.round(), y1: s.$1.y.round(), x2: s.$2.x.round(), y2: s.$2.y.round(), color: c);
    }
    ln(a.shadowLine, img.ColorRgb8(255, 255, 0));
    ln(a.knifeLine, img.ColorRgb8(255, 64, 160));
    for (final m in [raw, marked]) {
      img.drawCircle(m, x: tp.x.round(), y: tp.y.round(), radius: 4, color: img.ColorRgb8(0, 255, 0));
    }
    final j = a.knifeLine?.$1;
    if (j != null) img.drawCircle(marked, x: j.x.round(), y: j.y.round(), radius: 6, color: img.ColorRgb8(255, 255, 255));
    final p = a.entry;
    if (p != null) img.fillCircle(marked, x: p.x.round(), y: p.y.round(), radius: 2, color: img.ColorRgb8(0, 255, 255));
    final cs = int.parse(env['CROP_SIZE'] ?? '110');
    final x0 = (tp.x.round() - cs ~/ 2).clamp(0, w - cs), y0 = (tp.y.round() - cs ~/ 2).clamp(0, h - cs);
    final side = img.Image(width: cs * 2 + 4, height: cs);
    img.compositeImage(side, img.copyCrop(raw, x: x0, y: y0, width: cs, height: cs), dstX: 0);
    img.compositeImage(side, img.copyCrop(marked, x: x0, y: y0, width: cs, height: cs), dstX: cs + 4);
    File(env['CROP_OUT']!).writeAsBytesSync(img.encodePng(img.copyResize(side, width: side.width * 4, interpolation: img.Interpolation.nearest)));
    // ignore: avoid_print
    print('step ${a.step}; entry $p; true $tp; bend $j; error ${p == null ? '-' : math.sqrt(math.pow(p.x - tp.x, 2) + math.pow(p.y - tp.y, 2)).toStringAsFixed(1)} px');
  });
}
