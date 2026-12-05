import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/camera/frame_pack.dart';
import 'package:thrower_app/camera/recorded_camera.dart';
import 'package:thrower_app/game/throw_watcher.dart';
import 'package:thrower_app/scoring/target_model.dart';
import 'package:thrower_app/vision/coarse_to_fine_locator.dart';
import 'package:thrower_app/vision/frame_to_rgb.dart';
import 'package:thrower_app/vision/target_calibration.dart';
import 'package:thrower_app/vision/target_locator.dart';
import 'package:thrower_app/vision/target_mapping.dart';
import 'package:thrower_app/vision/throw_classifier.dart';

import 'live_replay_test.dart' show Detected, describe, frameOf;

/// Replays a rendered virtual game (Virtual thrower, Task 1:
/// `tool/render_game.dart`) through the app's own path, `RecordedCamera` →
/// `ThrowWatcher`, calibrated on frame 0, and measures what is found against
/// the render's answer key (`truth.json`).
///
/// This is a **measurement**, not yet a pass mark: the floors below are what
/// the app achieves today, so a regression fails and an improvement shows in
/// the printed report. The pass mark comes from the reset plan's trust bar
/// (`docs/thrower/wayfinder/reset-plan/04-trustworthy-scoring-bar.md`).
///
/// Renders are gitignored (`game.tfrm` ~44 MB). If one is missing, the group
/// is skipped; render it with
/// `dart run tool/render_game.dart test/fixtures/virtual_games/<name>.json`.
const _games = {
  // 2026-10-20 first result, and 2026-12-06 rebuilt: from 2 m at 45°, 2 of 8
  // stuck knives seen.
  'solo_3_rounds': (stuckSeen: 2, exactScores: 1),
};

Future<List<Detected>> _replay(String tfrm) async {
  final pack = FramePack.parse(File(tfrm).readAsBytesSync());
  var now = Duration.zero;
  final camera = RecordedCamera(pack,
      recording: Recording(name: 'virtual', description: '', asset: tfrm),
      autoTick: false,
      clock: () => now,
      decoder: decodeFramePureDart);
  final model = TargetModel.katta();
  final radii = [for (final r in model.rings.take(model.rings.length - 1)) r.outerRadius];
  final found = buildTargetLocator(radii).locate(frameToRgb(frameOf(pack, 0), maxSide: 1920)!);
  expect(found, isA<TargetFound>(), reason: 'the board should be found on frame 0');
  found as TargetFound;
  final calibration =
      TargetCalibration(imageWidth: pack.width, imageHeight: pack.height, boundaries: found.boundaries, outer: found.outer);
  final mapping = TargetMapping(calibration);
  final detected = <Detected>[];
  final watcher = ThrowWatcher(camera, calibration)..start();
  final sub = watcher.events.listen((event) {
    final entry = event.entry;
    detected.add((
      kind: event.outcome.kind,
      start: event.episode.start.inMilliseconds / 1000,
      settled: event.episode.settled.inMilliseconds / 1000,
      score: event.outcome.kind == ThrowOutcomeKind.stuck && entry != null
          ? model.scoreAt(mapping.toTarget(entry.point))
          : null,
    ));
  });
  await pumpEventQueue();
  camera.restart();
  for (var i = 0; i < pack.frameCount + 15; i++) {
    now = Duration(microseconds: i * 1000000 ~/ pack.fps);
    camera.tick();
    await pumpEventQueue();
  }
  await sub.cancel();
  await watcher.dispose();
  await camera.dispose();
  return detected;
}

void main() {
  for (final MapEntry(key: name, value: floor) in _games.entries) {
    final dir = 'test/fixtures/virtual_games/$name';
    final tfrm = '$dir/game.tfrm';
    final rendered = File(tfrm).existsSync();
    group(name, skip: rendered ? false : 'not rendered: dart run tool/render_game.dart $dir.json', () {
      late final List<Detected> detected;
      late final List<Map<String, dynamic>> truth;
      setUpAll(() async {
        final key = jsonDecode(File('$dir/truth.json').readAsStringSync()) as Map<String, dynamic>;
        truth = [for (final e in key['events'] as List) e as Map<String, dynamic>];
        detected = await _replay(tfrm);
        // The report: what the answer key says, and what the app saw.
        // ignore: avoid_print
        print('[$name] detected:\n  ${detected.map(describe).join('\n  ')}');
      });

      const slack = 1.0;
      bool near(Detected d, Map<String, dynamic> e) =>
          d.start <= (e['settled'] as num) + slack && d.settled >= (e['time'] as num) - slack;

      test('stuck knives seen: at least today\'s ${floor.stuckSeen}', () {
        final stuck = truth.where((e) => e['kind'] == 'stuck').toList();
        final seen = stuck.where((e) => detected.any((d) => d.kind == ThrowOutcomeKind.stuck && near(d, e))).length;
        // ignore: avoid_print
        print('[$name] stuck knives seen: $seen of ${stuck.length}');
        expect(seen, greaterThanOrEqualTo(floor.stuckSeen));
      }, timeout: const Timeout(Duration(minutes: 5)));

      test('stuck knives scored exactly: at least today\'s ${floor.exactScores}', () {
        final stuck = truth.where((e) => e['kind'] == 'stuck').toList();
        final exact = stuck
            .where((e) => detected.any((d) => d.kind == ThrowOutcomeKind.stuck && near(d, e) && d.score == e['score']))
            .length;
        // ignore: avoid_print
        print('[$name] scored exactly: $exact of ${stuck.length}');
        expect(exact, greaterThanOrEqualTo(floor.exactScores));
      }, timeout: const Timeout(Duration(minutes: 5)));

      test('every collection of the knives is seen as a board visit', () {
        final visits = truth.where((e) => e['kind'] == 'visit');
        for (final v in visits) {
          expect(detected.any((d) => d.kind == ThrowOutcomeKind.boardVisit && near(d, v)), isTrue,
              reason: 'visit ${v['time']}–${v['settled']} s not seen');
        }
      }, timeout: const Timeout(Duration(minutes: 5)));
    });
  }
}
