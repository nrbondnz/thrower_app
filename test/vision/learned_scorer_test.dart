import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/vision/decode_image.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/learned_scorer.dart';
import 'package:thrower_app/vision/rgb_image.dart';

/// Learned scoring story, Task 1: the pure-Dart steps round the two
/// networks match `learned_entry.py` (the Python prototype), so the phone
/// gives the PC's cut. The networks are faked with outputs recorded by the
/// prototype (`test/fixtures/learned/expected.json`).

/// Networks that answer with fixed outputs and keep what they were given.
class FakeCutNetworks implements CutNetworks {
  FakeCutNetworks(this.aOut, this.bOut);

  final Float32List aOut;
  final Float32List bOut;
  Float32List? aIn;
  Float32List? bIn;

  @override
  Future<Float32List> runA(Float32List input) async {
    aIn = input;
    return aOut;
  }

  @override
  Future<Float32List> runB(Float32List input) async {
    bIn = input;
    return bOut;
  }
}

/// `learned_entry.sym_pt()`: where a point of the picture lands in
/// symmetry [k] (mirror left-right if k & 4, then k & 3 of numpy's rot90).
(double, double) symPt(double x, double y, int k, int size) {
  if (k & 4 != 0) x = size - 1 - x;
  for (var i = 0; i < (k & 3); i++) {
    (x, y) = (y, size - 1 - x);
  }
  return (x, y);
}

const fixtureInfo = LearnedModelInfo(name: 'r11b_f', scale: 1, reach: 0.012, crop: 480, coarse: 4, win: 96);

Map<String, dynamic> readExpected() =>
    jsonDecode(File('test/fixtures/learned/expected.json').readAsStringSync()) as Map<String, dynamic>;

RgbImage readCrop(String name) => decodeToRgb(File('test/fixtures/learned/$name').readAsBytesSync())!;

Float32List flat(List rows) =>
    Float32List.fromList([for (final r in rows) for (final v in (r as List)) (v as num).toDouble()]);

FakeCutNetworks fixtureNetworks(Map<String, dynamic> e) =>
    FakeCutNetworks(flat(e['aOut'] as List), flat(e['bOut'] as List));

double sum(Float32List v) {
  var s = 0.0;
  for (final x in v) {
    s += x;
  }
  return s;
}

List<double> at(Float32List batch, int size, int n, int y, int x) {
  final i = ((n * size + y) * size + x) * 9;
  return [for (var c = 0; c < 9; c++) batch[i + c]];
}

/// The picture pixel that symmetry [k] puts at ([x], [y]).
(int, int) unsymIndex(int x, int y, int k, int size) {
  for (var py = 0; py < size; py++) {
    for (var px = 0; px < size; px++) {
      final (sx, sy) = symPt(px.toDouble(), py.toDouble(), k, size);
      if (sx == x && sy == y) return (px, py);
    }
  }
  throw StateError('no pixel lands at ($x, $y)');
}

/// Sum of all channels over a square (the whole image by default).
int pixelSum(RgbImage image, {int x0 = 0, int y0 = 0, int? side}) {
  final w = side ?? image.width, h = side ?? image.height;
  var s = 0;
  for (var y = y0; y < y0 + h; y++) {
    for (var x = x0; x < x0 + w; x++) {
      s += image.red(x, y) + image.green(x, y) + image.blue(x, y);
    }
  }
  return s;
}

/// The 9 channels for the [block] × [block] mean at ([x0], [y0]), worked out
/// by hand.
List<double> expectedChannels(RgbImage after, RgbImage before, int x0, int y0, int block) {
  double mean(RgbImage im, int c) {
    var s = 0;
    for (var y = y0; y < y0 + block; y++) {
      for (var x = x0; x < x0 + block; x++) {
        s += [im.red, im.green, im.blue][c](x, y);
      }
    }
    return s / (block * block) / 255;
  }

  final b = [for (var c = 0; c < 3; c++) mean(before, c)];
  final a = [for (var c = 0; c < 3; c++) mean(after, c)];
  return [...b, ...a, for (var c = 0; c < 3; c++) a[c] - b[c]];
}

void main() {
  group('symmetries', () {
    test('unsymPoint undoes sym_pt for all 8 symmetries', () {
      const size = 10;
      for (var k = 0; k < 8; k++) {
        for (final (x, y) in [(0.0, 0.0), (2.0, 7.0), (9.0, 3.5), (4.25, 0.75)]) {
          final (sx, sy) = symPt(x, y, k, size);
          final back = unsymPoint(sx, sy, k, size);
          expect(back.x, closeTo(x, 1e-9), reason: 'k=$k, ($x, $y) → ($sx, $sy) → (${back.x}, ${back.y})');
          expect(back.y, closeTo(y, 1e-9), reason: 'k=$k, ($x, $y) → ($sx, $sy) → (${back.x}, ${back.y})');
        }
      }
    });

    test('a marked pixel lands where sym_pt says, in each of the 8 pictures', () {
      const size = 5, mx = 1, my = 3;
      final picture = Float32List(size * size * 9);
      for (var c = 0; c < 9; c++) {
        picture[(my * size + mx) * 9 + c] = c + 1.0;
      }
      final ks = List<int>.generate(8, (k) => k);
      final batch = symmetries(picture, size, ks);
      expect(batch.length, 8 * size * size * 9);
      for (final k in ks) {
        final (sx, sy) = symPt(mx.toDouble(), my.toDouble(), k, size);
        for (var y = 0; y < size; y++) {
          for (var x = 0; x < size; x++) {
            final marked = x == sx.toInt() && y == sy.toInt();
            expect(at(batch, size, k, y, x), marked ? [for (var c = 0; c < 9; c++) c + 1.0] : List.filled(9, 0.0),
                reason: 'k=$k at ($x, $y): the mark should be at ($sx, $sy)');
          }
        }
      }
    });

    test('symmetry 0 is the picture itself', () {
      const size = 3;
      final picture = Float32List.fromList(List.generate(size * size * 9, (i) => i.toDouble()));
      expect(symmetries(picture, size, const [0]), picture);
    });
  });

  group('pooled and inputs', () {
    test('pooled() takes each block\'s mean, per channel', () {
      // 4 × 2 image, pooled by 2 → 2 × 1.
      final image = RgbImage(4, 2, Uint8List.fromList([
        // row 0
        0, 10, 100, 2, 10, 100, 4, 20, 0, 8, 20, 0,
        // row 1
        2, 10, 100, 4, 30, 100, 12, 20, 0, 16, 20, 4,
      ]));
      expect(pooled(image, 2), Float32List.fromList([2, 15, 100, 10, 20, 1]));
    });

    test('pooled() drops a part block at the right and bottom edges', () {
      final image = RgbImage(3, 3, Uint8List.fromList(List.generate(27, (i) => i)));
      final p = pooled(image, 2);
      expect(p.length, 3);
      // Pixels (0,0), (1,0), (0,1), (1,1): red at 0, 3, 9, 12.
      expect(p[0], closeTo(6, 1e-6));
    });

    test('inputs(): before, after, after − before, scaled', () {
      final before = Float32List.fromList([10, 20, 30, 0, 0, 0]);
      final after = Float32List.fromList([40, 20, 0, 255, 255, 255]);
      final out = inputs(before, after, 2, 1, 1 / 255);
      expect(out.length, 18);
      const u = 1 / 255;
      final want = [
        10 * u, 20 * u, 30 * u, 40 * u, 20 * u, 0, 30 * u, 0, -30 * u, //
        0, 0, 0, 1, 1, 1, 1, 1, 1,
      ];
      for (var i = 0; i < 18; i++) {
        expect(out[i], closeTo(want[i], 1e-6), reason: 'channel ${i % 9} of pixel ${i ~/ 9}');
      }
    });
  });

  test('roundHalfEven matches Python round()', () {
    for (final (v, want) in [(2.5, 2), (3.5, 4), (-0.5, 0), (-1.5, -2), (1.2, 1), (1.7, 2), (0.0, 0), (-1.2, -1)]) {
      expect(roundHalfEven(v), want, reason: 'round($v)');
    }
  });

  test('LearnedModelInfo.fromJson reads meta.json, tta 8 by default', () {
    final info = LearnedModelInfo.fromJson(
        {'model': 'r11b_f', 'scale': 1, 'reach': 0.012, 'crop': 480, 'coarse': 4, 'win': 96});
    expect([info.name, info.scale, info.reach, info.crop, info.coarse, info.win, info.tta, info.pooled],
        ['r11b_f', 1, 0.012, 480, 4, 96, 8, 120]);
  });

  test('the bundled meta.json files parse', () {
    for (final dir in Directory('assets/learned').listSync().whereType<Directory>()) {
      final meta = File('${dir.path}/meta.json');
      if (!meta.existsSync()) continue;
      final info = LearnedModelInfo.fromJson(jsonDecode(meta.readAsStringSync()) as Map<String, dynamic>);
      expect(info.crop % info.coarse, 0, reason: '${dir.path}: the crop pools evenly');
      expect(info.win, lessThan(info.crop), reason: dir.path);
    }
  });

  group('the prototype\'s throw (r11b_f fixture)', () {
    late Map<String, dynamic> e;
    late FakeCutNetworks networks;
    late LearnedCut cut;
    late RgbImage before, after;

    setUpAll(() async {
      e = readExpected();
      networks = fixtureNetworks(e);
      before = readCrop('before.jpg');
      after = readCrop('after.jpg');
      cut = await LearnedScorer(fixtureInfo, networks).cut(before, after);
    });

    // package:image decodes these JPEGs about 0.4 of a level darker than
    // PIL on average (after.jpg: 62,382,137 v 62,674,882 summed, 0.47%), so
    // Python's sums are checked loosely, and the steps exactly from the
    // pixels as Dart decoded them.
    test('A\'s input: the sum is Python\'s, JPEG decoding aside', () {
      final aIn = networks.aIn!;
      expect(aIn.length, 8 * 120 * 120 * 9);
      final want = (e['aInSum'] as num).toDouble();
      expect(sum(aIn), closeTo(want, want * 0.01), reason: 'sum of A\'s batch');
    });

    test('A\'s input: the sum is exactly the steps\' on Dart\'s pixels', () {
      // before + after + (after − before) = 2 × after, pooled 4 × 4 (÷ 16),
      // over 8 symmetries: sum(after) / 255.
      expect(sum(networks.aIn!), closeTo(pixelSum(after) / 255, 0.5));
    });

    test('A\'s input: single values are Python\'s, within a few levels', () {
      final in0 = at(networks.aIn!, 120, 0, 0, 0), in5 = at(networks.aIn!, 120, 5, 17, 42);
      for (var c = 0; c < 9; c++) {
        expect(in0[c], closeTo((e['aIn0'][c] as num).toDouble(), 0.02), reason: 'A batch 0 (0, 0) channel $c');
        expect(in5[c], closeTo((e['aIn5At'][c] as num).toDouble(), 0.02), reason: 'A batch 5 (42, 17) channel $c');
      }
    });

    test('A\'s input: batch 5 (42, 17) is the pooled block sym_pt sends there', () {
      final (px, py) = unsymIndex(42, 17, 5, 120);
      final want = expectedChannels(after, before, px * 4, py * 4, 4);
      final got = at(networks.aIn!, 120, 5, 17, 42);
      for (var c = 0; c < 9; c++) {
        expect(got[c], closeTo(want[c], 1e-5), reason: 'channel $c, from pooled ($px, $py)');
      }
    });

    test('B\'s input: the sum is Python\'s, JPEG decoding aside', () {
      final bIn = networks.bIn!;
      expect(bIn.length, 8 * 96 * 96 * 9);
      final want = (e['bInSum'] as num).toDouble();
      expect(sum(bIn), closeTo(want, want * 0.01), reason: 'sum of B\'s batch');
    });

    test('B\'s input: the sum is exactly the steps\' on Dart\'s pixels', () {
      // 2 × after over the window, 8 symmetries.
      expect(sum(networks.bIn!), closeTo(16 * pixelSum(after, x0: 222, y0: 192, side: 96) / 255, 0.5));
    });

    test('B\'s input: batch 3 (20, 50) is Python\'s, and the window pixel sym_pt sends there', () {
      final got = at(networks.bIn!, 96, 3, 50, 20);
      final (px, py) = unsymIndex(20, 50, 3, 96);
      final want = expectedChannels(after, before, 222 + px, 192 + py, 1);
      for (var c = 0; c < 9; c++) {
        expect(got[c], closeTo((e['bIn3At'][c] as num).toDouble(), 0.02), reason: 'Python, channel $c');
        expect(got[c], closeTo(want[c], 1e-5), reason: 'Dart pixels, channel $c, from window ($px, $py)');
      }
    });

    test('the coarse centre and B\'s window are Python\'s', () {
      expect(cut.coarse.x, closeTo((e['coarse'][0] as num).toDouble(), 1e-3));
      expect(cut.coarse.y, closeTo((e['coarse'][1] as num).toDouble(), 1e-3));
      expect([cut.windowX, cut.windowY], [e['window'][0], e['window'][1]]);
    });

    test('the cut\'s ends are Python\'s', () {
      final want = (e['cut'] as List).cast<List>();
      final ends = [cut.ends.$1, cut.ends.$2];
      for (var i = 0; i < 2; i++) {
        expect(ends[i].x, closeTo((want[i][0] as num).toDouble(), 1e-3), reason: 'end $i x');
        expect(ends[i].y, closeTo((want[i][1] as num).toDouble(), 1e-3), reason: 'end $i y');
      }
      expect(cut.centre.x, closeTo((ends[0].x + ends[1].x) / 2, 1e-9));
    });
  });

  test('the window stays inside the crop when A points at its edge', () async {
    const info = LearnedModelInfo(name: 't', scale: 1, reach: 0.01, crop: 16, coarse: 4, win: 8, tta: 1);
    final networks = FakeCutNetworks(Float32List.fromList([0, 3.9]), Float32List.fromList([1, 2, 3, 4]));
    final cut = await LearnedScorer(info, networks).cut(RgbImage.blank(16, 16), RgbImage.blank(16, 16));
    expect([cut.windowX, cut.windowY], [0, 8]);
    expect([cut.ends.$1.x, cut.ends.$1.y, cut.ends.$2.x, cut.ends.$2.y], [1, 10, 3, 12]);
  });

  test('B\'s ends are lined up before averaging, whichever way round they come', () async {
    const info = LearnedModelInfo(name: 't', scale: 1, reach: 0.01, crop: 16, coarse: 4, win: 8, tta: 2);
    // Both symmetries 0 (identity) and 1 (one quarter turn) see the same
    // cut, but symmetry 1 gives its ends the other way round.
    final (p1x, p1y) = symPt(1, 2, 1, 8);
    final (p2x, p2y) = symPt(5, 6, 1, 8);
    final networks = FakeCutNetworks(
        Float32List.fromList([2, 2, 2, 2]), // A: the window lands somewhere inside; only B matters here
        Float32List.fromList([1, 2, 5, 6, p2x, p2y, p1x, p1y]));
    final cut = await LearnedScorer(info, networks).cut(RgbImage.blank(16, 16), RgbImage.blank(16, 16));
    final x0 = cut.windowX.toDouble(), y0 = cut.windowY.toDouble();
    expect(cut.ends.$1.x, closeTo(1 + x0, 1e-6));
    expect(cut.ends.$1.y, closeTo(2 + y0, 1e-6));
    expect(cut.ends.$2.x, closeTo(5 + x0, 1e-6));
    expect(cut.ends.$2.y, closeTo(6 + y0, 1e-6));
  });

  group('wrong crop sizes are refused', () {
    final networks = FakeCutNetworks(Float32List(16), Float32List(32));
    final scorer = LearnedScorer(fixtureInfo, networks);
    for (final (bw, bh, aw, ah) in [(240, 240, 480, 480), (480, 480, 480, 479), (480, 240, 480, 480)]) {
      test('before $bw×$bh, after $aw×$ah', () async {
        await expectLater(scorer.cut(RgbImage.blank(bw, bh), RgbImage.blank(aw, ah)), throwsArgumentError);
        expect(networks.aIn, isNull, reason: 'the networks are not run');
      });
    }
  });

  test('LearnedCut.centre is the midpoint of the ends', () {
    expect(const LearnedCut(ends: (Point2(0, 0), Point2(2, 4)), coarse: Point2(1, 1), windowX: 0, windowY: 0).centre.y,
        2);
  });
}
