import 'package:flutter/foundation.dart';

import '../vision/knife_calibration.dart';

/// A calibration knife's result, kept for the locked boards it was measured
/// on (story-checkpoint-simulation-mode, Task 1): one calibration covers
/// throwing for up to [KnifeCalibrationKeeper.lastsFor], across sessions,
/// while the boards stay locked.
class KeptKnifeCalibration {
  const KeptKnifeCalibration(this.boards, this.calibrations, this.at, this.lightMean);

  /// The locked boards it was measured on (each board's calibration).
  final List<Object> boards;

  /// Each board's calibration knife, in board order.
  final List<KnifeCalibration> calibrations;

  /// When it was measured.
  final DateTime at;

  /// The light's mean brightness then, or null if it wasn't measured yet.
  final double? lightMean;
}

/// Keeps the last calibration knife (one per app run, in memory).
class KnifeCalibrationKeeper {
  KnifeCalibrationKeeper({DateTime Function()? now, this.lastsFor = const Duration(hours: 1)})
      : now = now ?? DateTime.now;

  final DateTime Function() now;

  /// How long one calibration covers throwing (Nigel, 2026-12-07: the sun
  /// moves in an hour).
  final Duration lastsFor;

  KeptKnifeCalibration? _kept;

  /// Keeps [calibrations], measured just now on [boards].
  void keep(List<Object> boards, List<KnifeCalibration> calibrations, {double? lightMean}) =>
      _kept = KeptKnifeCalibration(List.of(boards), List.of(calibrations), now(), lightMean);

  /// The kept calibration if it was measured on [boards] (the same locked
  /// boards) and hasn't run out; otherwise null.
  KeptKnifeCalibration? keptFor(List<Object> boards) {
    final kept = lastFor(boards);
    return kept != null && timeLeft(kept) > Duration.zero ? kept : null;
  }

  /// The last calibration measured on [boards], however old (a session in
  /// progress goes on with it after the hour), or null.
  KeptKnifeCalibration? lastFor(List<Object> boards) {
    final kept = _kept;
    return kept != null && listEquals(kept.boards, boards) ? kept : null;
  }

  /// How long [kept] still covers throwing (zero or less once run out).
  Duration timeLeft(KeptKnifeCalibration kept) => lastsFor - now().difference(kept.at);

  /// Records the light's brightness for the kept calibration, when it wasn't
  /// measured at the time.
  void noteLight(double mean) {
    final kept = _kept;
    if (kept == null || kept.lightMean != null) return;
    _kept = KeptKnifeCalibration(kept.boards, kept.calibrations, kept.at, mean);
  }
}
