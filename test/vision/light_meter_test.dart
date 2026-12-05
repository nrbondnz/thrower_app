import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/vision/board_shape.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/light_meter.dart';
import 'package:thrower_app/vision/luma_image.dart';

const _width = 160, _height = 120;

/// The board: a circle of radius 40 px at (80, 60), in fractions of the width.
final _target = EllipseShape(Ellipse(cx: 80 / _width, cy: 60 / _width, semiMajor: 40 / _width, semiMinor: 40 / _width, angle: 0));

/// A 5-ring board: rings alternate red paint ([paint]) and wood ([wood]),
/// a dark background outside. Every level is multiplied by [gain], then
/// [offset] added (flicker), plus Gaussian grain of σ [noise]; clamped to
/// 0–255.
LumaImage _board(
  math.Random random, {
  double paint = 90,
  double wood = 175,
  double background = 40,
  double gain = 1,
  double offset = 0,
  double noise = 1.5,
}) {
  final pixels = Uint8List(_width * _height);
  for (var y = 0; y < _height; y++) {
    for (var x = 0; x < _width; x++) {
      final r = math.sqrt(math.pow(x + 0.5 - 80, 2) + math.pow(y + 0.5 - 60, 2)) / 40;
      final base = r > 1 ? background : ((r * 5).floor().isEven ? paint : wood);
      final grain = noise * _gaussian(random);
      pixels[y * _width + x] = (base * gain + offset + grain).round().clamp(0, 255);
    }
  }
  return LumaImage(_width, _height, pixels);
}

double _gaussian(math.Random random) {
  final u = 1 - random.nextDouble(), v = random.nextDouble();
  return math.sqrt(-2 * math.log(u)) * math.cos(2 * math.pi * v);
}

/// Feeds [frames] frames 66 ms apart, starting at [from], made by [make]
/// (given the frame number); returns the last reading.
LightReading _feed(LightMeter meter, int frames, LumaImage Function(int i) make, {Duration from = Duration.zero}) {
  var reading = LightReading.unknown;
  for (var i = 0; i < frames; i++) {
    reading = meter.add(make(i), from + Duration(milliseconds: 66 * i));
  }
  return reading;
}

void main() {
  group('verdicts', () {
    test('a well-lit board reads good', () {
      final random = math.Random(1);
      final reading = _feed(LightMeter(_target), 30, (_) => _board(random));
      expect(reading.good, isTrue, reason: 'expected good light, got ${reading.problem}: ${reading.numbers}');
    });

    test('a board at a quarter of the light reads too dark', () {
      final random = math.Random(2);
      final reading = _feed(LightMeter(_target), 30, (_) => _board(random, gain: 0.25));
      expect(reading.problem, LightProblem.tooDark, reason: reading.numbers);
    });

    test('a board with sun on most of it reads glare', () {
      final random = math.Random(3);
      final reading = _feed(LightMeter(_target), 30, (_) => _board(random, gain: 1.6, offset: 60));
      expect(reading.problem, LightProblem.glare, reason: reading.numbers);
    });

    test('a board whose brightness swings frame to frame reads flicker', () {
      final random = math.Random(4);
      final reading = _feed(LightMeter(_target), 30, (i) => _board(random, offset: i.isEven ? 12 : -12));
      expect(reading.problem, LightProblem.flicker, reason: reading.numbers);
    });

    test('a bright but grainy board (night, gain turned up) reads rings hard to see', () {
      final random = math.Random(5);
      final reading = _feed(LightMeter(_target), 30, (_) => _board(random, noise: 14));
      expect(reading.problem, LightProblem.ringsHardToSee, reason: reading.numbers);
    });

    test('a flat board (rings barely differ from the wood) reads rings hard to see', () {
      final random = math.Random(6);
      final reading = _feed(LightMeter(_target), 30, (_) => _board(random, paint: 140, wood: 160));
      expect(reading.problem, LightProblem.ringsHardToSee, reason: reading.numbers);
    });
  });

  group('timing', () {
    test('measuring until about a second of frames has been seen', () {
      final random = math.Random(7);
      final meter = LightMeter(_target);
      expect(_feed(meter, 5, (_) => _board(random)).measuring, isTrue);
      expect(_feed(meter, 15, (_) => _board(random), from: const Duration(milliseconds: 330)).measuring, isFalse);
    });

    test('frames closer than 60 ms are skipped (Quick draw sends every frame)', () {
      final random = math.Random(8);
      final meter = LightMeter(_target);
      for (var i = 0; i < 60; i++) {
        meter.add(_board(random), Duration(microseconds: 16667 * i));
      }
      // ~1 s at 60 fps, but only ~15 frames kept: just enough for a verdict.
      expect(meter.reading.measuring, isFalse);
    });

    test('a person walking past (a few odd frames) does not change a good verdict', () {
      final random = math.Random(9);
      final meter = LightMeter(_target);
      final reading = _feed(meter, 40, (i) => i >= 20 && i < 24 ? _board(random, gain: 0.3) : _board(random));
      expect(reading.good, isTrue, reason: reading.numbers);
    });

    test('the light going down turns the verdict bad, after the hold', () {
      final random = math.Random(10);
      final meter = LightMeter(_target);
      _feed(meter, 30, (_) => _board(random));
      // Dark from 2 s: the window's median turns dark after ~1 s, then the
      // 1 s hold.
      final soon = _feed(meter, 15, (_) => _board(random, gain: 0.2), from: const Duration(milliseconds: 1980));
      expect(soon.good, isTrue, reason: 'should still be held at good: ${soon.numbers}');
      final later = _feed(meter, 30, (_) => _board(random, gain: 0.2), from: const Duration(milliseconds: 2970));
      expect(later.problem, LightProblem.tooDark, reason: later.numbers);
    });

    test('the light coming back turns the verdict good again', () {
      final random = math.Random(11);
      final meter = LightMeter(_target);
      expect(_feed(meter, 30, (_) => _board(random, gain: 0.2)).problem, LightProblem.tooDark);
      final reading = _feed(meter, 60, (_) => _board(random), from: const Duration(milliseconds: 1980));
      expect(reading.good, isTrue, reason: reading.numbers);
    });

    test('frames with the board out of view (someone in front) are left out', () {
      final random = math.Random(14);
      final meter = LightMeter(_target);
      _feed(meter, 30, (_) => _board(random));
      // 3 s of someone in dark clothes at the board: read "too dark" if
      // measured (Live test Target 2, Task 2), but throw detection says blocked.
      LightReading reading = meter.reading;
      for (var i = 0; i < 45; i++) {
        reading = meter.add(_board(random, gain: 0.2), Duration(milliseconds: 1980 + 66 * i), boardInView: false);
      }
      expect(reading.good, isTrue, reason: reading.numbers);
    });

    test('reset starts measuring again', () {
      final random = math.Random(12);
      final meter = LightMeter(_target);
      _feed(meter, 30, (_) => _board(random));
      meter.reset();
      expect(meter.reading.measuring, isTrue);
    });
  });

  test('numbers are measured on the board, not the background', () {
    final random = math.Random(13);
    // A black background must not count as dark: the board itself is lit.
    final reading = _feed(LightMeter(_target), 30, (_) => _board(random, background: 0));
    expect(reading.darkShare, lessThan(0.01), reason: reading.numbers);
    expect(reading.good, isTrue, reason: reading.numbers);
  });
}
