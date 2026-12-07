// ignore_for_file: avoid_print
// PROTOTYPE: the calibration knife's labels.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:thrower_app/vision/ellipse.dart';

import 'shadow_lib.dart';

void main() {
  // A harness, not a check: runs only when asked (PROTOTYPE=1).
  if (Platform.environment['PROTOTYPE'] != '1') {
    test('shadow-entry harness (set PROTOTYPE=1 to run)', () {}, skip: 'prototype harness');
    return;
  }
  test('diag3', () {
    final which = Platform.environment['DIAG'] ?? 'full/left';
    final out = Platform.environment['DIAG_OUT']!;
    final folder = '$dir/$which';
    final key = jsonDecode(File('$folder/key.json').readAsStringSync()) as Map<String, dynamic>;
    final w = key['width'] as int, h = key['height'] as int;
    final cal = calibrationOf(key['board'] as Map<String, dynamic>, w, h);
    final bl = (key['board'] as Map)['bull'] as List;
    final bull = Point2((bl[0] as num).toDouble(), (bl[1] as num).toDouble());
    final before = load('$folder/before.jpg'), calib = load('$folder/calib.jpg');
    final ringPx = cal.outer.semiMinor * 0.2;
    final shape = newShapeMerged(before, calib, cal, gap: math.max(3, ringPx * 0.3));
    final sh = learnFrom(before, calib, shape, bull, ringPx);
    print('ratio ${sh.shadowRatio} tol ${sh.tolerance}');
    final sheet = img.Image(width: w * 2, height: h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * w + x;
        final p = calib.rgb.pixels;
        sheet.setPixelRgb(x, y, p[i * 3], p[i * 3 + 1], p[i * 3 + 2]);
        if (shape.contains(i)) {
          final s = sh.isShadow(before, calib, i);
          sheet.setPixelRgb(w + x, y, s ? 40 : 255, s ? 40 : 0, 255);
        } else {
          sheet.setPixelRgb(w + x, y, p[i * 3] ~/ 2, p[i * 3 + 1] ~/ 2, p[i * 3 + 2] ~/ 2);
        }
      }
    }
    // a few knife-labelled pixels far from the bull
    var k = 0;
    for (final i in shape) {
      final d = math.sqrt(math.pow(px(i, w) - bull.x, 2) + math.pow(py(i, w) - bull.y, 2));
      if (d > 60 && !sh.isShadow(before, calib, i) && k++ < 8) {
        print('knife? (${px(i, w)},${py(i, w)}) before ${[for (var c = 0; c < 3; c++) before.rgb.pixels[i * 3 + c]]} after ${[for (var c = 0; c < 3; c++) calib.rgb.pixels[i * 3 + c]]} q ${ratio(before, calib, i).map((v) => v.toStringAsFixed(2)).toList()}');
      }
    }
    File('$out/calib_${which.replaceAll('/', '_')}.png').writeAsBytesSync(img.encodePng(sheet));
  });
}
