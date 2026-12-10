import 'dart:convert';
import 'dart:typed_data';

import 'decode_image.dart';
import 'ellipse.dart';
import 'learned_scorer.dart';

/// The Learned scorer check (learned scoring story, Task 1): does the phone
/// give the PC's cut, and how long does it take? Bundled simulated throws
/// (`assets/learned/<model>/check/`, beta flavor) with the cut PyTorch found
/// for each, written by the prototype's `make_app_check.py`.

/// A cut within this many px of the PC's counts as the same.
const learnedCheckTolerancePx = 0.5;

class LearnedCheckThrow {
  const LearnedCheckThrow({
    required this.set,
    required this.file,
    required this.before,
    required this.after,
    required this.expected,
    required this.score,
  });

  final String set;
  final String file;

  /// The board crops' JPEG bytes.
  final Uint8List before;
  final Uint8List after;

  /// The PC's cut (PyTorch).
  final (Point2, Point2) expected;

  /// The throw's true score (the simulator's answer key).
  final int score;
}

class LearnedCheckModel {
  const LearnedCheckModel({required this.info, required this.a, required this.b, required this.throws});

  final LearnedModelInfo info;

  /// The `.tflite` files' bytes.
  final Uint8List a;
  final Uint8List b;
  final List<LearnedCheckThrow> throws;
}

class LearnedCheckThrowResult {
  const LearnedCheckThrowResult({
    required this.set,
    required this.file,
    required this.cut,
    required this.expected,
    required this.differencePx,
    required this.prepareMs,
    required this.totalMs,
  });

  final String set;
  final String file;
  final LearnedCut cut;
  final (Point2, Point2) expected;

  /// The largest difference between the phone's cut ends and the PC's.
  final double differencePx;

  /// Decoding the JPEGs (the camera gives decoded frames: not part of scoring).
  final int prepareMs;

  /// Scoring: building the pictures and running both networks.
  final int totalMs;

  bool get matches => differencePx <= learnedCheckTolerancePx;
}

class LearnedCheckResult {
  const LearnedCheckResult({required this.model, required this.backend, required this.loadMs, required this.throws});

  final String model;
  final String backend;
  final int loadMs;
  final List<LearnedCheckThrowResult> throws;

  bool get allMatch => throws.every((t) => t.matches);
}

/// Scores each check throw with [networks] and compares it with the PC.
Future<LearnedCheckResult> runLearnedCheck(LearnedCheckModel model, CutNetworks networks,
    {required String backend, int loadMs = 0}) async {
  final scorer = LearnedScorer(model.info, networks);
  final results = <LearnedCheckThrowResult>[];
  for (final t in model.throws) {
    final clock = Stopwatch()..start();
    final before = decodeToRgb(t.before);
    final after = decodeToRgb(t.after);
    if (before == null || after == null) throw StateError('could not decode ${t.set}/${t.file}');
    final prepareMs = clock.elapsedMilliseconds;
    clock.reset();
    final cut = await scorer.cut(before, after);
    final totalMs = clock.elapsedMilliseconds;
    results.add(LearnedCheckThrowResult(
      set: t.set,
      file: t.file,
      cut: cut,
      expected: t.expected,
      differencePx: cutDifference(cut.ends, t.expected),
      prepareMs: prepareMs,
      totalMs: totalMs,
    ));
  }
  return LearnedCheckResult(model: model.info.name, backend: backend, loadMs: loadMs, throws: results);
}

/// The largest coordinate difference between two cuts, whichever way round
/// their ends are.
double cutDifference((Point2, Point2) a, (Point2, Point2) b) {
  double d(Point2 p, Point2 q) => [(p.x - q.x).abs(), (p.y - q.y).abs()].reduce((x, y) => x > y ? x : y);
  final straight = [d(a.$1, b.$1), d(a.$2, b.$2)].reduce((x, y) => x > y ? x : y);
  final swapped = [d(a.$1, b.$2), d(a.$2, b.$1)].reduce((x, y) => x > y ? x : y);
  return straight < swapped ? straight : swapped;
}

/// A check set's throws from its `check.json` and its JPEGs ([read] gives
/// a file's bytes by its name in the set's folder).
Future<List<LearnedCheckThrow>> learnedCheckThrows(
    String set, String checkJson, Future<Uint8List> Function(String file) read) async {
  final json = jsonDecode(checkJson) as Map<String, dynamic>;
  final before = await read('before.png'); // lossless: the PC's pixels exactly
  final out = <LearnedCheckThrow>[];
  for (final t in (json['throws'] as List).cast<Map<String, dynamic>>()) {
    final cut = (t['cut'] as List).cast<List>();
    Point2 p(List xy) => Point2((xy[0] as num).toDouble(), (xy[1] as num).toDouble());
    out.add(LearnedCheckThrow(
      set: set,
      file: t['after'] as String,
      before: before,
      after: await read(t['after'] as String),
      expected: (p(cut[0]), p(cut[1])),
      score: (t['score'] as num).toInt(),
    ));
  }
  return out;
}
