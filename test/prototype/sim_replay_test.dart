// PROTOTYPE (branch prototype/simulator, 2026-12-06): throwaway.
//
// The app's side of the simulator prototype: the app has to marry to the
// simulator's recordings, never the other way round. For each scene the
// independent simulator rendered (prototype/simulator/out/<scene>/), this
// plays the recording through two-target Play's own path, as a thrower would
// set it up: a tap on each board's bull (`locateTargetAt`), then
// `PlayBoardsWatcher` (a `ThrowWatcher` per board on its crop), each stuck
// knife scored as Play scores it. It measures what the app saw against the
// answer key and the reset plan's scoring bar, and writes app_results.json
// beside the recording. A measurement, not a pass/fail test.
//
//   flutter test test/prototype/sim_replay_test.dart
//   (SIM_SCENE=<name> to run one scene; SIM_RINGS=key to skip the tap and
//   give the watcher the answer key's true rings, which separates a ring-finder
//   error from a detection one; written to app_results_key_rings.json)
import 'dart:convert';
import 'dart:io';
import 'dart:math' show pow, sqrt;

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/camera/frame_pack.dart';
import 'package:thrower_app/camera/recorded_camera.dart';
import 'package:thrower_app/game/play_boards_watcher.dart';
import 'package:thrower_app/scoring/target_model.dart';
import 'package:thrower_app/vision/decode_image.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/light_meter.dart';
import 'package:thrower_app/vision/tapped_target_locator.dart';
import 'package:thrower_app/vision/target_calibration.dart';
import 'package:thrower_app/vision/target_locator.dart';
import 'package:thrower_app/vision/target_mapping.dart';
import 'package:thrower_app/vision/throw_classifier.dart';

const _outDir = 'prototype/simulator/out';
const _slack = 1.0;

/// What the game counts as a throw; the other outcomes (a visit, a fallen
/// knife, a changed scene, an ignored flicker) are not.
const _throwKinds = {'stuck', 'bounceOut'};

typedef Seen = ({String board, String kind, double start, double settled, int? score});

String _light(LightReading r) => r.measuring ? 'checking' : (r.problem?.name ?? 'good');

void main() {
  final only = Platform.environment['SIM_SCENE'];
  final keyRings = Platform.environment['SIM_RINGS'] == 'key';
  final dirs = Directory(_outDir).existsSync()
      ? (Directory(_outDir).listSync().whereType<Directory>().toList()..sort((a, b) => a.path.compareTo(b.path)))
      : <Directory>[];
  for (final dir in dirs) {
    final name = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
    if (only != null && only != name) continue;
    final keyFile = File('${dir.path}/answer_key.json');
    final tfrm = File('${dir.path}/recording.tfrm');
    if (!keyFile.existsSync() || !tfrm.existsSync()) continue;

    test('$name: the app against the simulator\'s answer key', () async {
      final key = jsonDecode(keyFile.readAsStringSync()) as Map<String, dynamic>;
      final boards = (key['boards'] as List).cast<Map<String, dynamic>>();
      final events = (key['events'] as List).cast<Map<String, dynamic>>();
      final pack = FramePack.parse(tfrm.readAsBytesSync());
      var now = Duration.zero;
      final camera = RecordedCamera(pack,
          recording: Recording(name: name, description: '', asset: tfrm.path),
          autoTick: false,
          clock: () => now,
          decoder: decodeFramePureDart);
      final model = TargetModel.katta();
      final radii = [for (final r in model.rings.take(model.rings.length - 1)) r.outerRadius];
      final first = decodeToRgb(pack.jpeg(0))!;

      // Calibration: a tap on each board's bull, as on two-target Play.
      final calibrations = <TargetCalibration>[];
      final watchedIds = <String>[];
      final calibrationReport = <Map<String, dynamic>>[];
      for (final b in boards) {
        final c = (b['image']['centre'] as List).cast<num>();
        final tap = Point2(c[0].toDouble(), c[1].toDouble());
        Ellipse fitKey(String ring) =>
            fitEllipse([for (final p in b['image']['ringEdges'][ring] as List) Point2((p[0] as num).toDouble(), (p[1] as num).toDouble())])!;
        final found = keyRings
            ? TargetFound(
                boundaries: {0.2: fitKey('5'), 0.4: fitKey('4'), 0.6: fitKey('3'), 0.8: fitKey('2')},
                outer: fitKey('1'),
                confidence: 1,
                boundaryPoints: const {},
              )
            : locateTargetAt(first, tap, radii);
        switch (found) {
          case TargetFound(:final boundaries, :final outer):
            calibrations.add(TargetCalibration(imageWidth: first.width, imageHeight: first.height, boundaries: boundaries, outer: outer));
            watchedIds.add(b['id'] as String);
            final ring1 = (b['image']['ringEdges']['1'] as List).map((p) => (p as List).cast<num>()).toList();
            final keyCx = ring1.map((p) => p[0]).reduce((a, b) => a + b) / ring1.length;
            final keyCy = ring1.map((p) => p[1]).reduce((a, b) => a + b) / ring1.length;
            calibrationReport.add({
              'board': b['id'],
              'found': true,
              'outerCentreErrorPx': sqrt(pow(outer.cx - keyCx, 2) + pow(outer.cy - keyCy, 2)),
              'outerWidthPx': 2 * outer.semiMajor,
              'keyWidthPx': b['image']['widthPx'],
            });
          case TargetNotFound(:final reason):
            calibrationReport.add({'board': b['id'], 'found': false, 'reason': reason});
        }
      }

      final seen = <Seen>[];
      final lightLog = <String>[];
      if (calibrations.isNotEmpty) {
        final watcher = PlayBoardsWatcher(camera, calibrations)..start();
        final sub = watcher.events.listen((e) {
          final entry = e.event.entry;
          final kind = e.event.outcome.kind;
          seen.add((
            board: watchedIds[e.board],
            kind: kind.name,
            start: e.event.episode.start.inMilliseconds / 1000,
            settled: e.event.episode.settled.inMilliseconds / 1000,
            score: kind == ThrowOutcomeKind.stuck && entry != null
                ? model.scoreAt(TargetMapping(e.calibration).toTarget(entry.point))
                : null,
          ));
        });
        await pumpEventQueue();
        camera.restart();
        for (var i = 0; i < pack.frameCount + 30; i++) {
          now = Duration(microseconds: i * 1000000 ~/ pack.fps);
          camera.tick();
          await pumpEventQueue();
          if (i % pack.fps == 0) lightLog.add(_light(watcher.light.value));
        }
        await Future<void>.delayed(const Duration(seconds: 2)); // entry searches finish
        await pumpEventQueue();
        await sub.cancel();
        await watcher.dispose();
      }
      await camera.dispose();

      // Match the answer key's throws to what the app saw, one to one, by time.
      bool overlaps(Seen s, Map<String, dynamic> e) =>
          s.start <= (e['settled'] as num) + _slack && s.settled >= (e['time'] as num) - _slack;
      final rows = <Map<String, dynamic>>[];
      final used = <int>{};
      final perBoard = <String, Map<String, num>>{};
      for (final e in events) {
        final board = e['board'] as String;
        final m = perBoard.putIfAbsent(board, () => {'stuck': 0, 'found': 0, 'exact': 0, 'bounces': 0, 'bouncesRight': 0, 'visits': 0, 'visitsSeen': 0, 'throws': 0});
        final kind = e['kind'] as String;
        // PROTOTYPE (ticket 13): the calibration knife step isn't throwing.
        if (kind == 'calibrationKnife' || e['calibration'] == true) continue;
        if (kind == 'visit') {
          m['visits'] = m['visits']! + 1;
          if (seen.any((s) => s.board == board && s.kind == 'boardVisit' && overlaps(s, e))) m['visitsSeen'] = m['visitsSeen']! + 1;
          continue;
        }
        m['throws'] = m['throws']! + 1;
        int? match;
        for (final (i, s) in seen.indexed) {
          if (used.contains(i) || s.board != board || !_throwKinds.contains(s.kind) || !overlaps(s, e)) continue;
          match = i;
          break;
        }
        if (match != null) used.add(match);
        final s = match == null ? null : seen[match];
        if (kind == 'stuck') {
          m['stuck'] = m['stuck']! + 1;
          if (s?.kind == 'stuck') {
            m['found'] = m['found']! + 1;
            if (s!.score == e['score']) m['exact'] = m['exact']! + 1;
          }
        } else {
          m['bounces'] = m['bounces']! + 1;
          if (s?.kind == 'bounceOut') m['bouncesRight'] = m['bouncesRight']! + 1;
        }
        rows.add({
          'board': board, 'round': e['round'], 'throw': e['throw'], 'kind': kind, 'time': e['time'],
          'score': e['score'], 'lineTouch': e['lineTouch'], 'ringRadius': e['entryRingRadius'],
          'seen': s == null ? null : {'kind': s.kind, 'start': s.start, 'settled': s.settled, 'score': s.score},
        });
      }
      final falseThrows = [
        for (final (i, s) in seen.indexed)
          if (!used.contains(i) && _throwKinds.contains(s.kind)) {'board': s.board, 'kind': s.kind, 'start': s.start, 'settled': s.settled, 'score': s.score},
      ];
      num total(String k) => perBoard.values.fold<num>(0, (a, m) => a + m[k]!);
      final summary = {
        'stuck': total('stuck'), 'found': total('found'), 'exact': total('exact'),
        'bounces': total('bounces'), 'bouncesRight': total('bouncesRight'),
        'visits': total('visits'), 'visitsSeen': total('visitsSeen'),
        'throws': total('throws'), 'falseThrows': falseThrows.length,
      };
      final results = {
        'scene': name,
        'calibration': calibrationReport,
        'summary': summary,
        'perBoard': perBoard,
        'throws': rows,
        'falseThrows': falseThrows,
        'light': lightLog,
        'seen': [for (final s in seen) {'board': s.board, 'kind': s.kind, 'start': s.start, 'settled': s.settled, 'score': s.score}],
      };
      File('${dir.path}/${keyRings ? 'app_results_key_rings' : 'app_results'}${Platform.environment['SIM_TAG'] ?? ''}.json').writeAsStringSync(const JsonEncoder.withIndent(' ').convert(results));
      // ignore: avoid_print
      print('[$name] calibration: $calibrationReport\n[$name] $summary\n[$name] light: ${lightLog.toSet()}');
    }, timeout: const Timeout(Duration(minutes: 40)));
  }
}
