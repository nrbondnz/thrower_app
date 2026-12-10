import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/learned_scorer_check.dart';

import 'learned_scorer_test.dart' show fixtureInfo, fixtureNetworks, readExpected;

/// Learned scoring story, Task 1: the Learned scorer check (does the phone
/// give the PC's cut?), with the networks faked from the prototype's
/// recorded outputs.
void main() {
  group('cutDifference', () {
    const a = (Point2(10, 20), Point2(30, 40));

    test('is 0 for the same cut, whichever way round', () {
      expect(cutDifference(a, a), 0);
      expect(cutDifference(a, (a.$2, a.$1)), 0);
    });

    test('is the largest coordinate difference', () {
      expect(cutDifference(a, (const Point2(10.2, 19.5), const Point2(30.1, 40.3))), closeTo(0.5, 1e-9));
    });

    test('is the same with either cut\'s ends swapped', () {
      const b = (Point2(29, 41.5), Point2(10.4, 20));
      final d = cutDifference(a, b);
      expect(d, closeTo(1.5, 1e-9));
      expect(cutDifference((a.$2, a.$1), b), d);
      expect(cutDifference(b, a), d);
    });
  });

  group('runLearnedCheck', () {
    final e = readExpected();
    final want = (e['cut'] as List).cast<List>();
    Point2 p(List xy) => Point2((xy[0] as num).toDouble(), (xy[1] as num).toDouble());
    final before = File('test/fixtures/learned/before.jpg').readAsBytesSync();
    final after = File('test/fixtures/learned/after.jpg').readAsBytesSync();

    LearnedCheckModel model((Point2, Point2) expected) => LearnedCheckModel(
          info: fixtureInfo,
          a: Uint8List(0),
          b: Uint8List(0),
          throws: [
            LearnedCheckThrow(set: 's', file: '0.jpg', before: before, after: after, expected: expected, score: 3),
          ],
        );

    test('a throw where the phone gives the PC\'s cut matches', () async {
      final result = await runLearnedCheck(model((p(want[1]), p(want[0]))), fixtureNetworks(e), backend: 'fake', loadMs: 7);
      expect([result.model, result.backend, result.loadMs], ['r11b_f', 'fake', 7]);
      expect(result.throws.single.differencePx, lessThan(1e-3));
      expect(result.allMatch, isTrue);
    });

    test('a throw more than half a px off does not', () async {
      final off = (Point2(p(want[0]).x + 0.6, p(want[0]).y), p(want[1]));
      final result = await runLearnedCheck(model(off), fixtureNetworks(e), backend: 'fake');
      expect(result.throws.single.differencePx, closeTo(0.6, 1e-3));
      expect(result.throws.single.matches, isFalse);
      expect(result.allMatch, isFalse);
    });

    test('a JPEG that will not decode is reported', () async {
      final bad = LearnedCheckModel(info: fixtureInfo, a: Uint8List(0), b: Uint8List(0), throws: [
        LearnedCheckThrow(
            set: 's', file: 'x.jpg', before: Uint8List.fromList([1, 2, 3]), after: after, expected: (p(want[0]), p(want[1])), score: 0),
      ]);
      // Fails rather than scoring a blank board. Not throwsStateError:
      // decodeToRgb (decode_image.dart) says it returns null when it can't
      // decode, but package:image throws a RangeError on these bytes first.
      await expectLater(runLearnedCheck(bad, fixtureNetworks(e), backend: 'fake'), throwsA(anything));
    });
  });

  test('learnedCheckThrows reads check.json and the set\'s images', () async {
    final json = jsonEncode({
      'model': 'r11b_f',
      'set': 'black-ikthof-low',
      'throws': [
        {
          'after': '0.jpg',
          'cut': [
            [158.537, 272.5492],
            [160, 274],
          ],
          'coarse': [157.7, 274.3],
          'score': 2,
        },
        {
          'after': '1.jpg',
          'cut': [
            [1, 2],
            [3, 4.5],
          ],
          'score': 5,
        },
      ],
    });
    final files = {
      'before.png': Uint8List.fromList([9]),
      '0.jpg': Uint8List.fromList([0]),
      '1.jpg': Uint8List.fromList([1]),
    };
    final read = <String>[];
    final throws = await learnedCheckThrows('black-ikthof-low', json, (f) async {
      read.add(f);
      return files[f]!;
    });
    expect(throws.map((t) => t.file), ['0.jpg', '1.jpg']);
    expect(throws.map((t) => t.score), [2, 5]);
    expect(throws.every((t) => t.set == 'black-ikthof-low' && t.before[0] == 9), isTrue);
    expect(throws[1].after, [1]);
    expect([throws[0].expected.$1.x, throws[0].expected.$1.y, throws[0].expected.$2.x], [158.537, 272.5492, 160]);
    expect([throws[1].expected.$2.x, throws[1].expected.$2.y], [3, 4.5]);
    expect(read.where((f) => f == 'before.png').length, 1, reason: 'the before crop is shared, read once');
  });

  test('the bundled check sets parse', () async {
    final sets = Directory('assets/learned').existsSync()
        ? Directory('assets/learned').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('check.json'))
        : <File>[];
    for (final f in sets) {
      final dir = f.parent.path;
      final throws = await learnedCheckThrows('s', f.readAsStringSync(), (n) async => File('$dir/$n').readAsBytesSync());
      expect(throws, isNotEmpty, reason: f.path);
    }
  });
}
