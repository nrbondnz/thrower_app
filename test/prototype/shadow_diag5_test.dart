// PROTOTYPE: the contact rule's internals for chosen throws (IDX=73,74,...).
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
  test('diag5', () {
    final which = Platform.environment['DIAG'] ?? 'full/overcast';
    final idx = (Platform.environment['IDX'] ?? '73').split(',').map(int.parse).toSet();
    final out = Platform.environment['DIAG_OUT'];
    final folder = '$dir/$which';
    final key = jsonDecode(File('$folder/key.json').readAsStringSync()) as Map<String, dynamic>;
    final w = key['width'] as int, h = key['height'] as int;
    final cal = calibrationOf(key['board'] as Map<String, dynamic>, w, h);
    final bl = (key['board'] as Map)['bull'] as List;
    final bull = Point2((bl[0] as num).toDouble(), (bl[1] as num).toDouble());
    final before = load('$folder/before.jpg');
    final l = learn2(before, load('$folder/calib.jpg'), cal, bull);
    for (final t in (key['throws'] as List).cast<Map<String, dynamic>>()) {
      if (!idx.contains(t['index'])) continue;
      final after = load('$folder/${t['file']}');
      final shape = newShapeMerged(before, after, cal, gap: math.max(3, l.ringPx * 0.3), smoothThr: l.smoothThr);
      final knife = {for (final i in shape) if (!l.shadow.isShadow(before, after, i) && !(faintBand > 0 && isFaint(before, after, i))) i};
      final kp = cleanKnife(knife, w, math.max(3, l.ringPx * 0.3));
      final e = endsOf(kp, w);
      final entry = t['entry'] as List;
      String p(Point2? q) => q == null ? '-' : '(${q.x.toStringAsFixed(0)},${q.y.toStringAsFixed(0)})';
      final shadowSet = {for (final i in shape) if (l.shadow.isShadow(before, after, i) && !(faintBand > 0 && isFaint(before, after, i))) i};
      final skip = {...knife, ...shadowSet};
      final da = e == null ? 0 : darkeningNear(before, after, e.a, skip, l.ringPx);
      final db = e == null ? 0 : darkeningNear(before, after, e.b, skip, l.ringPx);
      // ignore: avoid_print
      print('#${t['index']} truth ${p(Point2((entry[0] as num).toDouble(), (entry[1] as num).toDouble()))} shape ${shape.length} knife ${knife.length} kept ${kp.length} '
          'ends ${p(e?.a)} ${p(e?.b)} len ${e?.length.toStringAsFixed(0)} straight<=${(l.leanLength * straightFactor + 3).toStringAsFixed(0)} '
          'dark a ${da.toStringAsFixed(3)} b ${db.toStringAsFixed(3)} | est G ${p(estimate2(before, after, cal, bull, l, order: 'a')['G'])} F ${p(estimate2(before, after, cal, bull, l, order: 'a')['F'])}');
      if (out != null) {
        final im = img.Image(width: w, height: h);
        for (var i = 0; i < w * h; i++) {
          final r = after.rgb.pixels[i * 3], g = after.rgb.pixels[i * 3 + 1], b = after.rgb.pixels[i * 3 + 2];
          final x = i % w, y = i ~/ w;
          if (kp.contains(i)) {
            im.setPixelRgb(x, y, 255, 0, 255);
          } else if (shape.contains(i)) {
            im.setPixelRgb(x, y, 0, 200, 255);
          } else {
            im.setPixelRgb(x, y, r, g, b);
          }
        }
        final ex = (entry[0] as num).round(), ey = (entry[1] as num).round();
        final crop = img.copyCrop(im, x: math.max(0, ex - 40), y: math.max(0, ey - 50), width: 80, height: 80);
        File('$out/d5_${t['index']}.png').writeAsBytesSync(img.encodePng(img.copyResize(crop, width: 320, interpolation: img.Interpolation.nearest)));
      }
    }
  });
}
