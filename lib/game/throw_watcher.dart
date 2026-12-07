import 'dart:async';

import 'package:flutter/foundation.dart';

import '../camera/camera_frame.dart';
import '../camera/target_camera.dart';
import '../vision/camera_move.dart';
import '../vision/entry_point.dart';
import '../vision/frame_to_rgb.dart';
import '../vision/knife_calibration.dart';
import '../vision/light_meter.dart';
import '../vision/luma_image.dart';
import '../vision/motion_detector.dart';
import '../vision/rgb_image.dart';
import '../vision/target_calibration.dart';
import '../vision/throw_classifier.dart';
import 'throw_tracker.dart';
import 'watch_debug_log.dart';

/// Something the watcher decided about a settled episode.
class ThrowEvent {
  const ThrowEvent(this.outcome, this.episode, {this.entry, this.knifeId});

  final ThrowOutcome outcome;
  final MotionEpisode episode;

  /// For a stuck knife: where the blade went in (null if not found).
  final EntryEstimate? entry;

  /// For a stuck knife: a new id for it. For a knife that fell out: the id it
  /// was given when it stuck.
  final int? knifeId;
}

/// The calibration knife step (story-checkpoint-calibration-knife).
enum KnifeCalibrationStep {
  /// Not asked for (or skipped).
  off,

  /// Waiting for a knife pushed into the bull.
  placeKnife,

  /// The knife was seen; waiting for it to be taken out.
  removeKnife,

  /// Measured: thrown knives down to its smallest size count.
  done,
}

/// Something that can ask for a calibration knife: one board's
/// [ThrowWatcher], or both boards' `PlayBoardsWatcher`.
abstract interface class KnifeCalibrating {
  ValueListenable<KnifeCalibrationStep> get knifeStep;
  void startKnifeCalibration();
  void cancelKnifeCalibration();

  /// Each board's calibration knife, in board order, once every board has
  /// one; otherwise null.
  List<KnifeCalibration>? get knifeCalibrations;

  /// Uses calibrations kept from earlier on the same locked boards
  /// (story-checkpoint-simulation-mode): done at once, with nothing asked.
  void useKnifeCalibrations(List<KnifeCalibration> kept);
}

/// Watches the locked target in the live camera stream and turns what happens
/// into [ThrowEvent]s:
/// - brightness frames (~320 px, at most every [interval]) → [MotionDetector];
/// - each settled episode → [classifyThrow], knowing the knives already in the
///   board (so a knife falling out isn't taken for a new one);
/// - for a stuck knife: a full-resolution after picture against the kept
///   before picture → [GeometricEntryEstimator], off the UI thread; or, on a
///   board seen face on ([isFaceOn]), straight from the knife's shape
///   ([faceOnEntry]).
///
/// Knives are remembered until a board visit (someone collecting them).
/// Without [findEntry] (a Quick draw board drawn round by finger: never
/// scored), a stuck knife is reported at once, with no entry.
class ThrowWatcher implements KnifeCalibrating {
  ThrowWatcher(this.camera, this.calibration, {this.interval = const Duration(milliseconds: 60), this.findEntry = true})
      : _detector = MotionDetector(WatchRegion.fromCalibration(calibration), minThreshold: camera.minChange),
        _tracker = ThrowTracker(calibration),
        _debug = WatchDebugLog(calibration),
        _lightMeter = LightMeter(calibration.shape.rescaled(1 / calibration.imageWidth));

  final TargetCamera camera;
  final TargetCalibration calibration;
  final MotionDetector _detector;
  final ThrowTracker _tracker;
  final WatchDebugLog _debug;

  /// Frames closer together than this are skipped: ~15 a second is enough
  /// to see a throw. Quick draw times throws, so it looks at every frame.
  final Duration interval;

  /// Whether to look for where a stuck knife went in (for its score).
  final bool findEntry;
  static const beforeRefresh = Duration(seconds: 1);

  final LightMeter _lightMeter;

  final _events = StreamController<ThrowEvent>.broadcast();
  final state = ValueNotifier(WatchState.watching);

  /// Whether the light on the board is good enough to score throws
  /// ([LightMeter], story-checkpoint-light-check), from the same frames.
  final light = ValueNotifier(LightReading.unknown);

  /// The calibration knife step ([startKnifeCalibration]).
  @override
  final ValueNotifier<KnifeCalibrationStep> knifeStep = ValueNotifier(KnifeCalibrationStep.off);

  /// What the calibration knife showed, once [knifeStep] is done.
  KnifeCalibration? get knifeCalibration => _tracker.knife;

  LumaImage? _emptyBoard;
  KnifeCalibration? _seenKnife;
  var _sightings = 0;
  Duration? _lastKnifeCheck;

  /// How often a still board is looked at for the calibration knife, and how
  /// many looks in a row settle it (in, then out).
  static const knifeCheckInterval = Duration(milliseconds: 400);
  static const knifeSightings = 2;

  /// Asks for a calibration knife: the next still picture is kept as the
  /// empty board; a knife then seen in the bull ([knifeSightings] looks in a
  /// row) is measured, and once it's gone again the tracker uses it. Nothing
  /// is reported meanwhile. Starting again replaces an earlier calibration
  /// only when the new one is done.
  @override
  void startKnifeCalibration() {
    _emptyBoard = null;
    _seenKnife = null;
    _sightings = 0;
    _lastKnifeCheck = null;
    knifeStep.value = KnifeCalibrationStep.placeKnife;
  }

  @override
  List<KnifeCalibration>? get knifeCalibrations => _tracker.knife == null ? null : [_tracker.knife!];

  @override
  void useKnifeCalibrations(List<KnifeCalibration> kept) {
    assert(kept.length == 1, 'one board, one calibration');
    _tracker.knife = kept.single;
    knifeStep.value = KnifeCalibrationStep.done;
  }

  /// Stops asking: throwing goes on with the last calibration, if any.
  @override
  void cancelKnifeCalibration() {
    if (!_calibratingKnife) return;
    knifeStep.value = _tracker.knife == null ? KnifeCalibrationStep.off : KnifeCalibrationStep.done;
    _detector.restart();
  }

  bool get _calibratingKnife =>
      knifeStep.value == KnifeCalibrationStep.placeKnife || knifeStep.value == KnifeCalibrationStep.removeKnife;

  void _lookForKnife(LumaImage luma, Duration time, WatchState state) {
    // Only a still board in view (not someone walking up or standing there).
    if (state != WatchState.watching) return;
    final last = _lastKnifeCheck;
    if (last != null && time - last < knifeCheckInterval) return;
    _lastKnifeCheck = time;
    final empty = _emptyBoard;
    if (empty == null || empty.width != luma.width || empty.height != luma.height) {
      _emptyBoard = luma;
      return;
    }
    final knife = measureCalibrationKnife(empty, luma, calibration);
    // A person standing still at the board isn't a knife.
    final plausible = knife != null &&
        knife.knifeArea <= minKnifeArea(calibration, luma.width, minKnifeShare: maxCalibrationKnifeShare);
    if (knifeStep.value == KnifeCalibrationStep.placeKnife) {
      _sightings = plausible ? _sightings + 1 : 0;
      if (plausible) _seenKnife = knife;
      if (_sightings >= knifeSightings) {
        _sightings = 0;
        knifeStep.value = KnifeCalibrationStep.removeKnife;
      }
    } else {
      final seen = _seenKnife!;
      final gone = knife == null || knife.knifeArea < 0.3 * seen.knifeArea;
      _sightings = gone ? _sightings + 1 : 0;
      if (_sightings >= knifeSightings) {
        _tracker.knife = seen;
        if (kDebugMode) debugPrint('Watch: calibration knife $seen');
        knifeStep.value = KnifeCalibrationStep.done;
        _detector.restart();
        _awaitingAfter = null;
      }
    }
  }

  /// The largest share of the board a calibration knife may cover (larger is
  /// someone at the board): as for a thrown knife.
  static const maxCalibrationKnifeShare = 0.06;
  StreamSubscription<CameraFrame>? _frames;
  Duration? _lastProcessed;

  RgbImage? _fullBefore;
  Duration? _fullBeforeAt;
  var _capturing = false;
  (MotionEpisode, ThrowOutcome, int)? _awaitingAfter;

  /// The last finished episode (for status text).
  MotionEpisode? lastEpisode;
  ThrowOutcome? lastOutcome;

  Stream<ThrowEvent> get events => _events.stream;

  void start() => _frames ??= camera.frames().listen(_onFrame);

  var _paused = false;

  /// The last picture analysed, and the one from just before a pause, to
  /// check afterwards whether the phone moved.
  LumaImage? _lastLuma;
  LumaImage? _beforePause;

  /// When watching resumed, once a frame has come (for [moveCheckDelay]).
  Duration? _resumedAt;

  /// How long after resuming the phone-moved check waits: a tripod tapped
  /// lightly wobbles for a moment, then settles where it was.
  static const moveCheckDelay = Duration(milliseconds: 500);

  final _moves = StreamController<double>.broadcast();

  /// After a pause, the shift (pixels at ~320 px) if the phone moved
  /// ([phoneMovedShift] or more): the rings may no longer line up.
  Stream<double> get moves => _moves.stream;

  /// Frames are ignored until [resume] (score corrections: while someone is
  /// at the phone). The knives in the board are still remembered.
  void pause() {
    if (_paused) return;
    _paused = true;
    _beforePause = _lastLuma;
  }

  /// Watches again, starting afresh from the next frame (the motion
  /// reference and the full-resolution before picture are taken again);
  /// then, once the board is still, checks the phone didn't move.
  void resume() {
    if (!_paused) return;
    _paused = false;
    _detector.restart();
    _lastProcessed = null;
    _fullBeforeAt = null;
    _resumedAt = null;
    state.value = WatchState.watching;
  }

  /// The phone-moved check, on a still frame [moveCheckDelay] after resuming.
  void _checkMove(LumaImage luma, Duration time, WatchState state) {
    final before = _beforePause;
    if (before == null) return;
    final resumed = _resumedAt ??= time;
    if (time - resumed < moveCheckDelay || state != WatchState.watching) return;
    _beforePause = null;
    if (before.width != luma.width || before.height != luma.height) return;
    final shift = cameraShift(before, luma, _detector.region);
    if (shift >= phoneMovedShift && !_moves.isClosed) _moves.add(shift);
  }

  /// Stops watching. [state] isn't disposed: a widget may still be listening
  /// until its next rebuild, and it holds no resources.
  Future<void> dispose() async {
    await _frames?.cancel();
    _frames = null;
    await _events.close();
    await _moves.close();
  }

  void _onFrame(CameraFrame frame) {
    if (_paused) return;
    final pending = _awaitingAfter;
    if (pending != null && !_capturing) {
      _awaitingAfter = null;
      _finishStuck(frame, pending.$1, pending.$2, pending.$3);
    }
    final last = _lastProcessed;
    if (last != null && frame.timestamp - last < interval) return;
    _lastProcessed = frame.timestamp;
    final rotation = camera.uprightRotation;
    final luma = frameToLuma(frame, rotation: rotation);
    if (luma == null) return;
    final update = _detector.add(luma, frame.timestamp);
    // The light is judged only while the board is in view: not while
    // someone moves in front of it or stands at it.
    light.value = _lightMeter.add(luma, frame.timestamp,
        boardInView: update.state == WatchState.watching || update.state == WatchState.settling);
    _debug.onUpdate(update, _detector.threshold);
    state.value = update.state;
    _lastLuma = luma;
    _checkMove(luma, frame.timestamp, update.state);

    final keptAt = _fullBeforeAt;
    if (update.state == WatchState.watching &&
        !_capturing &&
        (keptAt == null || frame.timestamp - keptAt >= beforeRefresh)) {
      _capturing = true;
      _fullBeforeAt = frame.timestamp;
      compute(uprightFullRgb, (frame, rotation)).then((rgb) {
        _capturing = false;
        if (rgb != null) _fullBefore = rgb;
      });
    }

    if (_calibratingKnife) {
      _lookForKnife(luma, frame.timestamp, update.state);
      return; // Episodes meanwhile are the knife going in and out.
    }
    final episode = update.finished;
    if (episode != null && !_held) _onEpisode(episode);
  }

  var _held = false;

  /// While true, the board is watched and the [light] measured, but nothing
  /// is reported: before the light check passes, and in a ranked session
  /// while the light is poor (`LightGate`). Releasing starts the motion
  /// detection afresh, so something that began while held isn't reported.
  bool get held => _held;

  set held(bool value) {
    if (_held == value) return;
    _held = value;
    if (!value) {
      _detector.restart();
      _awaitingAfter = null;
    }
  }

  void _onEpisode(MotionEpisode episode) {
    final (outcome, knifeId) = _tracker.onEpisode(episode);
    _debug.onEpisode(episode, outcome);
    lastEpisode = episode;
    lastOutcome = outcome;
    if (outcome.kind == ThrowOutcomeKind.stuck && !findEntry) {
      _events.add(ThrowEvent(outcome, episode, knifeId: knifeId));
    } else if (outcome.kind == ThrowOutcomeKind.stuck && isFaceOn(calibration)) {
      final entry = faceOnEntry(outcome.object!, calibration);
      _debug.onEntry(entry);
      _events.add(ThrowEvent(outcome, episode, entry: entry, knifeId: knifeId));
    } else if (outcome.kind == ThrowOutcomeKind.stuck) {
      _awaitingAfter = (episode, outcome, knifeId!); // Entry found from the next frame.
    } else {
      _events.add(ThrowEvent(outcome, episode, knifeId: knifeId));
    }
  }

  Future<void> _finishStuck(CameraFrame frame, MotionEpisode episode, ThrowOutcome outcome, int id) async {
    final before = _fullBefore;
    _capturing = true;
    final after = await compute(uprightFullRgb, (frame, camera.uprightRotation));
    _capturing = false;
    EntryEstimate? entry;
    if (after != null) {
      _fullBefore = after;
      _fullBeforeAt = frame.timestamp;
      if (before != null) entry = await compute(findKnifeEntry, (before, after, calibration));
    }
    _debug.onEntry(entry);
    if (!_events.isClosed) _events.add(ThrowEvent(outcome, episode, entry: entry, knifeId: id));
  }
}

/// For `compute`: a camera frame as an upright, full-resolution RGB image
/// (the same size the calibration was made at).
RgbImage? uprightFullRgb((CameraFrame, int) input) => frameToRgb(input.$1, rotation: input.$2, maxSide: 1920);

/// For `compute`: the new knife's blade entry between two full-resolution
/// pictures.
EntryEstimate? findKnifeEntry((RgbImage, RgbImage, TargetCalibration) input) =>
    GeometricEntryEstimator().estimate(input.$1, input.$2, input.$3);
