// PROTOTYPE (reset plan ticket 15; branch prototype/scoring-check only):
// Simulation -> Scoring check. Scores the shadow-entry scenes on the phone
// with two rules, so Nigel can judge the accuracy himself:
// - today's: the app's own path, the new-shape classifier ([findNewObject])
//   and [faceOnEntry], on the 320-wide frame the app streams;
// - new: round 5's rule (round 3's contact cue, the lean from the locked
//   board's shape, its length from the calibration knife), on the full
//   resolution picture, taught first by the set's calibration knife.
// Both run here on the frames; nothing is precomputed.
import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:thrower_app/scoring/target_model.dart';
import 'package:thrower_app/vision/ellipse.dart';
import 'package:thrower_app/vision/entry_point.dart';
import 'package:thrower_app/vision/target_calibration.dart';
import 'package:thrower_app/vision/target_mapping.dart';
import 'package:thrower_app/vision/throw_classifier.dart';

import 'board_geom.dart';
import 'round7.dart';
import 'shadow_rules.dart';

/// Where the scenes are (beta flavor only).
const scoringCheckRoot = 'assets/simulation/scoring-check';

enum CheckRule { today, newRule }

/// One throw of a scene set, with its answer key.
class CheckThrow {
  CheckThrow.fromJson(Map<String, dynamic> j)
      : file = j['file'] as String,
        index = j['index'] as int,
        ring = j['ring'] as int,
        angleDeg = (j['angleDeg'] as num).toDouble(),
        pitchDeg = (j['pitchDeg'] as num).toInt(),
        yawDeg = (j['yawDeg'] as num).toInt(),
        truth = j['truth'] as int,
        entry = Point2(((j['entry'] as List)[0] as num).toDouble(), ((j['entry'] as List)[1] as num).toDouble()),
        nigelCase = j['case'] as String?;

  final String file;
  final int index, ring, pitchDeg, yawDeg, truth;
  final double angleDeg;

  /// Where the blade truly went in (picture px).
  final Point2 entry;

  /// 'straight' or 'to the sun' for Nigel's cases (ring 3 or 4 on the sunny side).
  final String? nigelCase;
}

/// One scene set: a knife type in one sun at one board size, its empty board,
/// its calibration knife and some throws.
class CheckSet {
  CheckSet.fromJson(this.json)
      : id = json['id'] as String,
        heldOut = json['set'] == 'held-out',
        photoReal = json['scenes'] == 'photoreal',
        boardStyle = json['boardStyle'] as String?,
        beforeFile = json['before'] as String? ?? 'before.png',
        calibFile = json['calib'] as String? ?? 'calib.png',
        knife = json['knife'] as String,
        sun = json['sun'] as String,
        framing = json['framing'] as String,
        width = json['width'] as int,
        height = json['height'] as int,
        throws = [for (final t in json['throws'] as List) CheckThrow.fromJson(t as Map<String, dynamic>)];

  final Map<String, dynamic> json;
  final String id, knife, sun, framing;
  final bool heldOut;

  /// A photo-real Blender scene (round 9) rather than a simple one.
  final bool photoReal;

  /// The board's style in a photo-real scene: 'marks' or 'ikthof'.
  final String? boardStyle;

  /// The empty board and the calibration knife's frame (PNG, or the photo-real
  /// scenes' JPEGs as rendered).
  final String beforeFile, calibFile;
  final int width, height;
  final List<CheckThrow> throws;

  Map<String, dynamic> get board => json['board'] as Map<String, dynamic>;
  double get appScale => (json['appScale'] as num).toDouble();
  Point2 get bull => Point2(((board['bull'] as List)[0] as num).toDouble(), ((board['bull'] as List)[1] as num).toDouble());

  String asset(String file) => '$scoringCheckRoot/$id/$file';
}

class CheckIndex {
  CheckIndex.fromJson(Map<String, dynamic> j)
      : sets = [for (final s in j['sets'] as List) CheckSet.fromJson(s as Map<String, dynamic>)];
  final List<CheckSet> sets;
}

/// A rule's answer: where it put the entry (picture px) and the score there
/// (null: it found no knife).
class RuleAnswer {
  const RuleAnswer(this.entry, this.score, {this.knifeLine, this.shadowLine, this.step});
  final Point2? entry;
  final int? score;

  /// The New rule's two fitted lines (round 7), from the bend outwards.
  final (Point2, Point2)? knifeLine, shadowLine;

  /// Which step of the New rule chose the entry.
  final String? step;
}

class ThrowResult {
  const ThrowResult(this.today, this.newRule);
  final RuleAnswer today, newRule;
  RuleAnswer of(CheckRule r) => r == CheckRule.today ? today : newRule;
}

/// What a set's calibration knife taught, ready to score its throws.
class SetState {
  SetState._(this.set, this.cal, this.bull, this.before, this.learned, this.summary);

  final CheckSet set;
  final TargetCalibration cal;
  final Point2 bull;
  final Frame before;
  final Learned2 learned;

  /// For the screen: "Calibration knife: learned from …".
  final String summary;
}

/// Round 5's lean settings: the board's shape at an assumed 70 degree field
/// of view; the calibration knife sets the length when it agrees within 15.
const assumedFovDeg = 70.0, agreeDeg = 15.0, nominalOut = 0.6;

String knifeName(String k) => const {'steel': 'Steel', 'cord': 'Paracord', 'black': 'Black'}[k] ?? k;

/// Learns from the set's empty board ([before]) and calibration knife ([calib]) pictures.
SetState learnSet(CheckSet s, Uint8List before, Uint8List calib) {
  final cal = calibrationOf(s.board, s.width, s.height);
  final b = decodeFrame(before);
  final (l, summary) = learnFrames(s.board, s.width, s.height, s.appScale, b, decodeFrame(calib),
      knife: s.knife, sun: s.sun, framing: s.framing);
  return SetState._(s, cal, s.bull, b, l, summary);
}

/// What the calibration knife teaches round 5's rule, from decoded frames.
(Learned2, String) learnFrames(Map<String, dynamic> board, int width, int height, double appScale, Frame b, Frame c,
    {String knife = '', String sun = '', String framing = ''}) {
  final cal = calibrationOf(board, width, height);
  final bl = board['bull'] as List;
  final bull = Point2((bl[0] as num).toDouble(), (bl[1] as num).toDouble());
  final l = learn2(b, c, cal, bull);
  final g = fitBoard(cal, bull, width, height, appScale * 320, assumedFovDeg);
  l.geom = g;
  l.geomOut = nominalOut;
  final (bd, bl1) = g.leanAt(bull, 1);
  final kl = l.lean;
  final diff = kl == null ? 180.0 : math.acos((bd.x * kl.x + bd.y * kl.y).clamp(-1.0, 1.0)) * 180 / math.pi;
  final agree = diff <= agreeDeg;
  if (agree) l.geomOut = l.leanLength / bl1;
  final shadow = l.shadow.u == null ? 'no shadow (flat light)' : 'its shadow ${l.shadow.length.round()} px long';
  final lean = agree
      ? 'lean from the board, length from the knife (${diff.round()}° apart)'
      : 'lean from the board only (the knife read ${diff.round()}° off)';
  final summary = 'Calibration knife: learned from the ${knifeName(knife).toLowerCase()} knife in the bull '
      '($sun, $framing board): $shadow; $lean.';
  return (l, summary);
}

/// Scores one throw's picture with both rules.
ThrowResult scoreThrow(SetState st, Uint8List afterBytes) {
  final after = decodeFrame(afterBytes);
  final model = TargetModel.katta();
  final mapping = TargetMapping(st.cal);
  int? sc(Point2? p) => p == null ? null : model.scoreAt(mapping.toTarget(p));
  // Today's: the app's frame is 320 px across the camera's full frame.
  final step = st.set.framing == 'full' ? st.set.appScale : 1.0;
  final obj = findNewObject(downsample(st.before.luma, step), downsample(after.luma, step), st.cal, threshold: threshold);
  final today = obj == null ? null : faceOnEntry(obj, st.cal).point;
  final fresh = estimate7(st.before, after, st.cal, st.bull, st.learned);
  return ThrowResult(
    RuleAnswer(today, sc(today)),
    RuleAnswer(fresh.entry, sc(fresh.entry), knifeLine: fresh.knifeLine, shadowLine: fresh.shadowLine, step: fresh.step),
  );
}

/// Runs [learnSet] and [scoreThrow] on a background isolate, keeping the last
/// few sets learned.
class ScoringCheckWorker {
  ScoringCheckWorker._(this._isolate, this._send, this._replies);

  final Isolate _isolate;
  final SendPort _send;
  final ReceivePort _replies;
  final _pending = <int, Completer<Object?>>{};
  var _next = 0;

  static Future<ScoringCheckWorker> start() async {
    final replies = ReceivePort();
    final ready = Completer<SendPort>();
    final isolate = await Isolate.spawn(_main, replies.sendPort);
    late final ScoringCheckWorker w;
    replies.listen((m) {
      if (m is SendPort) {
        ready.complete(m);
      } else if (m is List) {
        final c = w._pending.remove(m[0] as int);
        if (m[1] == 'error') {
          c?.completeError(StateError(m[2] as String));
        } else {
          c?.complete(m[2]);
        }
      }
    });
    w = ScoringCheckWorker._(isolate, await ready.future, replies);
    return w;
  }

  Future<Object?> _ask(List<Object?> msg) {
    final id = _next++;
    final c = Completer<Object?>();
    _pending[id] = c;
    _send.send([id, ...msg]);
    return c.future;
  }

  /// Learns [set] from its pictures; returns the summary.
  Future<String> learn(CheckSet set, Uint8List before, Uint8List calib) async =>
      (await _ask(['learn', set.json, before, calib])) as String;

  Future<ThrowResult> score(CheckSet set, Uint8List after) async {
    final r = (await _ask(['score', set.id, after])) as List;
    Point2? p(Object? x, Object? y) => x == null ? null : Point2(x as double, y as double);
    (Point2, Point2)? line(Object? l) {
      if (l == null) return null;
      final v = (l as List).cast<double>();
      return (Point2(v[0], v[1]), Point2(v[2], v[3]));
    }
    return ThrowResult(
      RuleAnswer(p(r[0], r[1]), r[2] as int?),
      RuleAnswer(p(r[3], r[4]), r[5] as int?, knifeLine: line(r[6]), shadowLine: line(r[7]), step: r[8] as String?),
    );
  }

  void dispose() {
    _isolate.kill(priority: Isolate.immediate);
    _replies.close();
  }

  static void _main(SendPort out) {
    final inbox = ReceivePort();
    out.send(inbox.sendPort);
    final cache = <String, SetState>{};
    inbox.listen((m) {
      final msg = m as List;
      final id = msg[0] as int;
      try {
        if (msg[1] == 'learn') {
          final set = CheckSet.fromJson((msg[2] as Map).cast<String, dynamic>());
          final st = learnSet(set, msg[3] as Uint8List, msg[4] as Uint8List);
          cache.remove(set.id);
          cache[set.id] = st;
          while (cache.length > 4) {
            cache.remove(cache.keys.first);
          }
          out.send([id, 'ok', st.summary]);
        } else {
          final st = cache[msg[2] as String];
          if (st == null) throw StateError('set ${msg[2]} not learned');
          final r = scoreThrow(st, msg[3] as Uint8List);
          List<double>? line((Point2, Point2)? l) => l == null ? null : [l.$1.x, l.$1.y, l.$2.x, l.$2.y];
          final n = r.newRule;
          out.send([id, 'ok', [r.today.entry?.x, r.today.entry?.y, r.today.score, n.entry?.x, n.entry?.y, n.score,
            line(n.knifeLine), line(n.shadowLine), n.step]]);
        }
      } catch (e) {
        out.send([id, 'error', '$e']);
      }
    });
  }
}
