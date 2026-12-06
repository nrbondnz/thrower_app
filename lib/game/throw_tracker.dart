import 'dart:io';

import 'package:flutter/foundation.dart';

import '../vision/knife_calibration.dart';
import '../vision/motion_detector.dart';
import '../vision/target_calibration.dart';
import '../vision/throw_classifier.dart';

/// Decides what each settled episode was and keeps track of the knives in the
/// board (pure Dart; [ThrowWatcher] feeds it from the camera, tests feed it
/// recorded frames).
///
/// - A stuck knife is remembered with a new id and its shape.
/// - A knife that falls out is recognised by its shape and forgotten.
/// - A board visit (collecting knives) or a changed scene forgets them all.
/// - For [visitCooldown] after a visit, people are still walking back from
///   the board, so anything but a stuck knife is part of the visit.
class ThrowTracker {
  ThrowTracker(this.calibration, {this.visitCooldown = const Duration(seconds: 3), bool? calibrate})
      : _calibrating = calibrate ?? Platform.environment['SIM_CALIB'] == '1';

  // PROTOTYPE (ticket 13): the calibration knife. While [_calibrating], the
  // first two board visits are placing and taking out the knife in the bull;
  // they report nothing, and the knife is measured from them.
  bool _calibrating;
  var _calibrationVisits = 0;
  KnifeCalibration? knife;

  bool _isVisit(MotionEpisode e) =>
      e.wasBlocked || e.peakChange >= 0.10 || (e.peakArea != null && e.peakArea! >= 0.03);

  final TargetCalibration calibration;

  /// After collecting, the thrower walks back to the line: the Live test
  /// recordings show 6+ s from the end of a visit to the next throw, and
  /// false events 0.6–1.6 s after it (people still moving).
  final Duration visitCooldown;
  Duration? _visitEnded;
  final _knives = <(int, NewObject)>[];
  var _nextId = 0;

  /// Ids of the knives currently in the board.
  List<int> get knifeIds => [for (final (id, _) in _knives) id];

  /// The outcome of [episode], and the knife it concerns: a new id for a
  /// stuck knife, or the id of the knife that fell out.
  (ThrowOutcome, int?) onEpisode(MotionEpisode episode) {
    if (_calibrating) {
      if (_isVisit(episode)) {
        _calibrationVisits++;
        final before = episode.before, after = episode.after;
        if (knife == null && before != null && after != null) {
          knife = measureCalibrationKnife(before, after, calibration);
          debugPrint('Calibration knife: $knife');
        }
        if (_calibrationVisits >= 2) _calibrating = false;
      }
      _visitEnded = episode.settled;
      _knives.clear();
      return (const ThrowOutcome(ThrowOutcomeKind.boardVisit), null);
    }
    final k = knife;
    final use = k != null && k.usable && Platform.environment['SIM_CALIB_USE'] != '0';
    var outcome = classifyThrow(episode, calibration,
        knownKnives: [for (final (_, shape) in _knives) shape],
        knifeThreshold: use ? k.threshold : null,
        knifeMinArea: use && episode.after?.width == k.frameWidth ? k.minArea : null);
    final visitEnded = _visitEnded;
    if (visitEnded != null &&
        episode.start - visitEnded < visitCooldown &&
        (outcome.kind == ThrowOutcomeKind.bounceOut || outcome.kind == ThrowOutcomeKind.nothing)) {
      outcome = const ThrowOutcome(ThrowOutcomeKind.boardVisit);
    }
    if (outcome.kind == ThrowOutcomeKind.boardVisit) _visitEnded = episode.settled;
    switch (outcome.kind) {
      case ThrowOutcomeKind.stuck:
        final id = _nextId++;
        _knives.add((id, outcome.object!));
        return (outcome, id);
      case ThrowOutcomeKind.fellOut:
        final (id, _) = _knives.removeAt(outcome.knownKnifeIndex!);
        return (outcome, id);
      case ThrowOutcomeKind.boardVisit:
      case ThrowOutcomeKind.sceneChanged:
        _knives.clear();
        return (outcome, null);
      case ThrowOutcomeKind.bounceOut:
      case ThrowOutcomeKind.nothing:
        return (outcome, null);
    }
  }
}
