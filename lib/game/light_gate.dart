import '../vision/light_meter.dart';

/// Where a session stands with the light (story-checkpoint-light-check).
enum LightGateState {
  /// Before throwing: still measuring the light.
  checking,

  /// The light is good; throws are scored.
  ready,

  /// Before throwing: the light isn't good enough. A normal session can
  /// start anyway ([LightGate.throwAnyway]); a ranked one waits.
  poorLight,

  /// During a normal session: the light has turned poor. Throws are still
  /// scored; the marker shows red.
  poorLightWarning,

  /// During a ranked session: the light has turned poor. Throw detection is
  /// paused until it's good again, so posted scores stay fair.
  pausedForLight,
}

/// The light-check rules for a session, decided with Nigel 2026-12-05:
/// throwing starts once the light reads good (or, in a normal session, when
/// the thrower chooses Throw anyway); later, poor light only warns in a
/// normal session, but pauses detection in a ranked one.
class LightGate {
  LightGate({required this.ranked});

  final bool ranked;
  var _started = false;
  var _state = LightGateState.checking;
  LightReading _reading = LightReading.unknown;

  LightGateState get state => _state;
  LightReading get reading => _reading;

  /// Whether throwing has started (the check passed, or Throw anyway).
  bool get started => _started;

  /// Whether throw detection should be scoring now.
  bool get detecting => _started && _state != LightGateState.pausedForLight;

  /// Whether Throw anyway can be offered now.
  bool get canThrowAnyway => !ranked && _state == LightGateState.poorLight;

  /// Takes a new reading; returns the new state.
  LightGateState update(LightReading reading) {
    _reading = reading;
    if (reading.measuring) {
      // A new measurement (e.g. after Adjust boards): keep what was shown.
      if (!_started) _state = LightGateState.checking;
      return _state;
    }
    if (reading.good) {
      _started = true;
      _state = LightGateState.ready;
    } else if (!_started) {
      _state = LightGateState.poorLight;
    } else {
      _state = ranked ? LightGateState.pausedForLight : LightGateState.poorLightWarning;
    }
    return _state;
  }

  /// A normal session starts despite poor light. Ignored for ranked.
  void throwAnyway() {
    if (!canThrowAnyway) return;
    _started = true;
    _state = LightGateState.poorLightWarning;
  }
}
