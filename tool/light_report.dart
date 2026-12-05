// Runs the light check (LightMeter) over real footage and prints its numbers,
// to set the levels in LightLevels (story-checkpoint-light-check, Task 2).
//
//   dart run tool/light_report.dart                 (the built-in sources)
//   dart run tool/light_report.dart <file.tfrm> <cx> <cy> <radius> [label]
//
// A .tfrm is a Live test recording (FramePack); cx, cy and radius give the
// board in its pixels. Each recording is read in 10 s stretches, so a change
// of light through it shows.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:thrower_app/camera/frame_pack.dart';
import 'package:thrower_app/vision/board_shape.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/light_meter.dart';
import 'package:thrower_app/vision/luma_image.dart';
import 'package:thrower_app/vision/motion_detector.dart';

class _Source {
  const _Source(this.label, this.path, this.cx, this.cy, this.radius, {this.still = false});

  final String label;
  final String path;
  final double cx, cy, radius;

  /// A single photo: grain and flicker can't be measured.
  final bool still;
}

// Board positions: docs/thrower/reference/live-camera/README.md (crops) and
// test/fixtures/marks_boards/truth.json. Radii a little inside the outer
// ring, so the bark and background stay out.
const _builtIn = [
  _Source('Live test: Target 1 (dusk)', 'assets/live/target1.tfrm', 161, 161, 110),
  _Source('Live test: Target 2 (dusk)', 'assets/live/target2.tfrm', 161, 161, 110),
  _Source('Quick draw: left board (dusk, 60 fps)', 'assets/live/quickdraw.tfrm', 186, 464, 75),
  _Source('Quick draw: right board (dusk, 60 fps)', 'assets/live/quickdraw.tfrm', 589, 473, 75),
  _Source("Mark's boards: middle (daylight)", 'test/fixtures/marks_boards/frame-1s.jpg', 491, 1012, 135, still: true),
  _Source("Mark's boards: right (shade)", 'test/fixtures/marks_boards/frame-1s.jpg', 804, 845, 115, still: true),
];

void main(List<String> args) {
  final sources = args.length >= 4
      ? [
          _Source(args.length > 4 ? args[4] : args[0], args[0], double.parse(args[1]), double.parse(args[2]),
              double.parse(args[3]), still: !args[0].endsWith('.tfrm')),
        ]
      : _builtIn;
  const levels = LightLevels();
  stdout.writeln('Levels: mean ≥ ${levels.minMean}, contrast ≥ ${levels.minContrast}, '
      'S/N ≥ ${levels.minSignalToNoise}, dark ≤ ${(levels.maxDarkShare * 100).round()}%, '
      'bright ≤ ${(levels.maxBrightShare * 100).round()}%, flicker ≤ ${(levels.maxFlicker * 100).round()}%\n');
  for (final s in sources) {
    stdout.writeln(s.label);
    if (s.still) {
      _reportStill(s);
    } else {
      _reportRecording(s);
    }
    stdout.writeln('');
  }
}

LightMeter _meterFor(_Source s, int width) => LightMeter(
      EllipseShape(Ellipse(cx: s.cx / width, cy: s.cy / width, semiMajor: s.radius / width, semiMinor: s.radius / width, angle: 0)),
    );

LumaImage _luma(Uint8List jpeg) {
  final image = img.decodeJpg(jpeg)!;
  final rgb = image.getBytes(order: img.ChannelOrder.rgb);
  final out = Uint8List(image.width * image.height);
  for (var i = 0, j = 0; j < out.length; i += 3, j++) {
    out[j] = (rgb[i] * 77 + rgb[i + 1] * 150 + rgb[i + 2] * 29) >> 8;
  }
  return LumaImage(image.width, image.height, out);
}

void _reportStill(_Source s) {
  final luma = _luma(File(s.path).readAsBytesSync());
  final meter = _meterFor(s, luma.width);
  var reading = LightReading.unknown;
  // The same picture for 1.5 s: enough for a verdict (no grain or flicker).
  for (var i = 0; i < 25; i++) {
    reading = meter.add(luma, Duration(milliseconds: 66 * i));
  }
  stdout.writeln('  photo: ${_verdict(reading)}  ${reading.numbers}  (grain and flicker not measurable)');
}

void _reportRecording(_Source s) {
  final pack = FramePack.parse(File(s.path).readAsBytesSync());
  final meter = _meterFor(s, pack.width);
  // Throw detection alongside, as in the app: the light is judged only
  // while the board is in view. 20: the recordings' minChange.
  final w = pack.width.toDouble(), h = pack.height.toDouble(), margin = s.radius * 1.5;
  final detector = MotionDetector(
    WatchRegion(((s.cx - margin) / w).clamp(0, 1), ((s.cy - margin) / h).clamp(0, 1),
        ((s.cx + margin) / w).clamp(0, 1), ((s.cy + margin) / h).clamp(0, 1),
        target: _meterFor(s, pack.width).target),
    minThreshold: 20,
  );
  // At most 15 frames a second, as throw detection sees them.
  final step = math.max(1, (pack.fps / 15).round());
  const stretch = Duration(seconds: 10);
  var nextReport = stretch;
  final verdicts = <String, int>{};
  LightReading? reading;
  for (var i = 0; i < pack.frameCount; i += step) {
    final time = Duration(microseconds: (i * 1000000 / pack.fps).round());
    final luma = _luma(pack.jpeg(i));
    final state = detector.add(luma, time).state;
    reading = meter.add(luma, time, boardInView: state == WatchState.watching || state == WatchState.settling);
    final v = _verdict(reading);
    verdicts[v] = (verdicts[v] ?? 0) + 1;
    if (time >= nextReport) {
      stdout.writeln('  ${_clock(time)}: $v  ${reading.numbers}');
      nextReport += stretch;
    }
  }
  if (reading != null && pack.duration < stretch) stdout.writeln('  end: ${_verdict(reading)}  ${reading.numbers}');
  final total = verdicts.values.fold(0, (a, b) => a + b);
  stdout.writeln('  share of frames: ${[
    for (final e in verdicts.entries) '${e.key} ${(e.value * 100 / total).round()}%',
  ].join(', ')}');
}

String _verdict(LightReading r) => r.measuring ? 'measuring' : (r.problem?.name ?? 'GOOD');

String _clock(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
