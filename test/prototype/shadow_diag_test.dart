// PROTOTYPE (reset plan ticket 15): look at failing throws.
//   DIAG=full/overcast DIAG_OUT=<scratch> flutter test test/prototype/shadow_diag_test.dart
// Dumps, for up to 12 throws that E scores wrongly: a 4x crop (before | after |
// labels) with the truth's cut (green), A (red), B (yellow), E (cyan), and a
// text line per throw.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:thrower_app/scoring/target_model.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/target_mapping.dart';
import 'package:thrower_app/vision/throw_classifier.dart';

import 'shadow_lib.dart';

void main() {
  // A harness, not a check: runs only when asked (PROTOTYPE=1).
  if (Platform.environment['PROTOTYPE'] != '1') {
    test('shadow-entry harness (set PROTOTYPE=1 to run)', () {}, skip: 'prototype harness');
    return;
  }
  test('diag', () {
    final which = Platform.environment['DIAG'] ?? 'full/overcast';
    final outDir = Platform.environment['DIAG_OUT']!;
    final filter = Platform.environment['DIAG_FILTER'] ?? '';
    final folder = '$dir/$which';
    final key = jsonDecode(File('$folder/key.json').readAsStringSync()) as Map<String, dynamic>;
    final w = key['width'] as int, h = key['height'] as int;
    final cal = calibrationOf(key['board'] as Map<String, dynamic>, w, h);
    final bl = (key['board'] as Map)['bull'] as List;
    final bull = Point2((bl[0] as num).toDouble(), (bl[1] as num).toDouble());
    final before = load('$folder/before.jpg');
    final learned = learn(before, load('$folder/calib.jpg'), cal, bull);
    final l2 = learn2(before, load('$folder/calib.jpg'), cal, bull);
    // ignore: avoid_print
    print('$which learned: u=${learned.u?.x.toStringAsFixed(2)},${learned.u?.y.toStringAsFixed(2)} '
        'len=${learned.length.toStringAsFixed(1)} ratio=${learned.shadowRatio} tol=${learned.tolerance.toStringAsFixed(3)}');
    final mapping = TargetMapping(cal);
    final model = TargetModel.katta();
    final appStep = which.startsWith('full') ? (key['appScale'] as num).toDouble() : 1.0;
    var dumped = 0;
    for (final t in (key['throws'] as List).cast<Map<String, dynamic>>()) {
      if (dumped >= 12) break;
      final pitch = t['pitchDeg'] as int, yaw = t['yawDeg'] as int;
      final tag = 'p$pitch y$yaw ${t['knife']}';
      if (filter.isNotEmpty && !RegExp(filter).hasMatch(tag)) continue;
      final truth = t['score'] as int;
      final after = load('$folder/${t['file']}');
      final e = estimate(before, after, cal, bull, learned, appStep);
      e.addAll(estimate2(before, after, cal, bull, l2));
      int? sc(Point2? p) => p == null ? null : model.scoreAt(mapping.toTarget(p));
      if (sc(e[Platform.environment['DIAG_METHOD'] ?? 'E']) == truth) continue;
      dumped++;
      final entry = t['entry'] as List;
      final te = Point2((entry[0] as num).toDouble(), (entry[1] as num).toDouble());
      final obj = findNewObject(before.luma, after.luma, cal, threshold: threshold)!;
      String p(Point2? q) => q == null ? '-' : '(${q.x.toStringAsFixed(0)},${q.y.toStringAsFixed(0)})';
      // ignore: avoid_print
      print('#${t['index']} ring ${t['ring']} ang ${(t['angleDeg'] as num).round()} $tag truth $truth entry ${p(te)} '
          'shape ${obj.area}px | A ${sc(e['A'])} ${p(e['A'])} B ${sc(e['B'])} ${p(e['B'])} C ${sc(e['C'])} ${p(e['C'])} '
          'D ${sc(e['D'])} ${p(e['D'])} E ${sc(e['E'])} ${p(e['E'])} G ${sc(e['G'])} ${p(e['G'])}');
      // Crop round the shape and the truth.
      var x0 = te.x, x1 = te.x, y0 = te.y, y1 = te.y;
      for (final i in obj.pixels) {
        x0 = math.min(x0, px(i, w));
        x1 = math.max(x1, px(i, w));
        y0 = math.min(y0, py(i, w));
        y1 = math.max(y1, py(i, w));
      }
      final cx0 = math.max(0, x0.floor() - 12), cy0 = math.max(0, y0.floor() - 12);
      final cw = math.min(w - cx0, (x1 - x0).ceil() + 24), ch = math.min(h - cy0, (y1 - y0).ceil() + 24);
      const z = 6;
      final sheet = img.Image(width: cw * z * 3 + 8, height: ch * z);
      final shapeSet = obj.pixels.toSet();
      for (var y = 0; y < ch; y++) {
        for (var x = 0; x < cw; x++) {
          final i = (cy0 + y) * w + cx0 + x;
          for (var panel = 0; panel < 3; panel++) {
            int r, g, b;
            final src = panel == 0 ? before : after;
            r = src.rgb.pixels[i * 3];
            g = src.rgb.pixels[i * 3 + 1];
            b = src.rgb.pixels[i * 3 + 2];
            if (panel == 2 && shapeSet.contains(i)) {
              final shadow = l2.shadow.isShadow(before, after, i);
              r = shadow ? 40 : 255;
              g = shadow ? 40 : 0;
              b = shadow ? 255 : 255;
            }
            for (var dy = 0; dy < z; dy++) {
              for (var dx = 0; dx < z; dx++) {
                sheet.setPixelRgb(panel * (cw * z + 4) + x * z + dx, y * z + dy, r, g, b);
              }
            }
          }
        }
      }
      void mark(Point2? q, int r, int g, int b) {
        if (q == null) return;
        for (var panel = 1; panel < 3; panel++) {
          final sx = panel * (cw * z + 4) + ((q.x - cx0) * z).round(), sy = ((q.y - cy0) * z).round();
          img.drawCircle(sheet, x: sx, y: sy, radius: 5, color: img.ColorRgb8(r, g, b));
          img.drawCircle(sheet, x: sx, y: sy, radius: 4, color: img.ColorRgb8(r, g, b));
        }
      }
      final cut = (t['cut'] as List).cast<List>();
      for (final c in cut) {
        mark(Point2((c[0] as num).toDouble(), (c[1] as num).toDouble()), 0, 255, 0);
      }
      mark(te, 0, 160, 0);
      mark(e['A'], 255, 0, 0);
      mark(e['B'], 255, 255, 0);
      mark(e['E'], 0, 255, 255);
      mark(e['G'], 255, 0, 255);
      // bull direction marker
      final name = '${which.replaceAll('/', '_')}_${t['index']}.png';
      File('$outDir/$name').writeAsBytesSync(img.encodePng(sheet));
    }
  });
}
