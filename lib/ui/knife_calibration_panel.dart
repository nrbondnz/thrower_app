import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../game/knife_calibration_keeper.dart';
import '../game/session_cues.dart';
import '../game/throw_watcher.dart';
import '../vision/light_meter.dart';

/// The calibration knife (story-checkpoint-calibration-knife; rules from
/// story-checkpoint-simulation-mode, 2026-12-07): asks for a knife in the bull
/// of each board, then for it to be taken out, and tells the host whether
/// throwing can start ([onReadyChanged]). Required in every session: no Skip.
///
/// One calibration covers throwing for an hour across sessions, while the
/// boards stay locked ([keeper], [boardsKey]). When the hour is up, the
/// session in progress finishes and the next waits for a new one
/// ([atSessionBreak]); when the light's brightness moves by [lightChange],
/// throwing waits at the end of the round ([atRoundBreak]).
class KnifeCalibrationPanel extends StatefulWidget {
  const KnifeCalibrationPanel({
    super.key,
    required this.watcher,
    required this.light,
    required this.boards,
    required this.keeper,
    required this.boardsKey,
    required this.atSessionBreak,
    required this.atRoundBreak,
    required this.onReadyChanged,
    this.cues,
    this.notSeenAfter = const Duration(seconds: 45),
    this.lightChange = 0.4,
  });

  /// Where the knife's steps are published (a simulated scene follows them),
  /// or null.
  final SessionCues? cues;

  final KnifeCalibrating watcher;
  final ValueListenable<LightReading> light;

  /// How many boards (for the wording).
  final int boards;

  /// Where a calibration is kept between sessions.
  final KnifeCalibrationKeeper keeper;

  /// The locked boards (each board's calibration): a kept calibration is
  /// used only on the same ones.
  final List<Object> boardsKey;

  /// No session in progress: none started yet, or the last one is over.
  final bool atSessionBreak;

  /// No round in progress (or no session).
  final bool atRoundBreak;
  final ValueChanged<bool> onReadyChanged;
  final Duration notSeenAfter;

  /// A change in the light's mean brightness, as a share of what it was at
  /// calibration, that asks again.
  final double lightChange;

  @override
  State<KnifeCalibrationPanel> createState() => _KnifeCalibrationPanelState();
}

class _KnifeCalibrationPanelState extends State<KnifeCalibrationPanel> {
  var _notSeen = false;

  /// Why a done calibration is due again, or null.
  KnifeDue? _due;
  bool? _ready;
  double? _meanAtCalibration;

  /// While true, a done step comes from a kept calibration (not to be kept
  /// again as new).
  var _adopting = false;
  Timer? _notSeenTimer;
  Timer? _hourTimer;

  KnifeCalibrationStep get _step => widget.watcher.knifeStep.value;

  @override
  void initState() {
    super.initState();
    widget.watcher.knifeStep.addListener(_onStep);
    widget.light.addListener(_onLight);
    _begin();
  }

  @override
  void didUpdateWidget(KnifeCalibrationPanel old) {
    super.didUpdateWidget(old);
    if (!identical(old.light, widget.light)) {
      old.light.removeListener(_onLight);
      widget.light.addListener(_onLight);
    }
    if (!identical(old.watcher, widget.watcher)) {
      old.watcher.knifeStep.removeListener(_onStep);
      widget.watcher.knifeStep.addListener(_onStep);
      _due = null;
      _ready = null;
      _begin();
      return;
    }
    if (old.atSessionBreak != widget.atSessionBreak || old.atRoundBreak != widget.atRoundBreak) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _report());
    }
  }

  @override
  void dispose() {
    widget.watcher.knifeStep.removeListener(_onStep);
    widget.light.removeListener(_onLight);
    _notSeenTimer?.cancel();
    _hourTimer?.cancel();
    super.dispose();
  }

  /// Uses a kept calibration for these boards if there is one (after the
  /// hour, only while a session is in progress: it finishes with it, and the
  /// panel says one is due), otherwise asks for the knife.
  void _begin() {
    final kept = widget.keeper.lastFor(widget.boardsKey);
    final left = kept == null ? Duration.zero : widget.keeper.timeLeft(kept);
    if (kept != null && kept.calibrations.length == widget.boards && (left > Duration.zero || !widget.atSessionBreak)) {
      _meanAtCalibration = kept.lightMean;
      if (left > Duration.zero) {
        _armHour(left);
      } else {
        _due = KnifeDue.hour;
      }
      _adopting = true;
      widget.watcher.useKnifeCalibrations(kept.calibrations);
      _adopting = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _report());
    } else {
      _start();
    }
  }

  void _start() {
    _notSeen = false;
    widget.watcher.startKnifeCalibration();
    _armNotSeen();
    WidgetsBinding.instance.addPostFrameCallback((_) => _report());
  }

  void _armNotSeen() {
    _notSeenTimer?.cancel();
    _notSeenTimer = Timer(widget.notSeenAfter, () {
      if (mounted && _step == KnifeCalibrationStep.placeKnife) setState(() => _notSeen = true);
    });
  }

  void _armHour(Duration left) {
    _hourTimer?.cancel();
    _hourTimer = Timer(left.isNegative ? Duration.zero : left, () {
      if (mounted) _askAgain(KnifeDue.hour);
    });
  }

  void _onStep() {
    if (!mounted) return;
    if (!_adopting) {
      switch (_step) {
        case KnifeCalibrationStep.placeKnife:
          widget.cues?.publish(SessionCue.placeKnife);
        case KnifeCalibrationStep.removeKnife:
          widget.cues?.publish(SessionCue.removeKnife);
        case KnifeCalibrationStep.off || KnifeCalibrationStep.done:
          break;
      }
    }
    if (_step == KnifeCalibrationStep.removeKnife) {
      // A way out if it never looks gone (Review Agent, 2026-12-07): e.g. a
      // thrown knife was still in the bull when the empty board was taken.
      _notSeen = false;
      _notSeenTimer?.cancel();
      _notSeenTimer = Timer(widget.notSeenAfter, () {
        if (mounted && _step == KnifeCalibrationStep.removeKnife) setState(() => _notSeen = true);
      });
    }
    if (_step == KnifeCalibrationStep.done && !_adopting) {
      _notSeenTimer?.cancel();
      _due = null;
      final light = widget.light.value;
      _meanAtCalibration = light.measuring ? null : light.mean;
      final measured = widget.watcher.knifeCalibrations;
      if (measured != null) widget.keeper.keep(widget.boardsKey, measured, lightMean: _meanAtCalibration);
      _armHour(widget.keeper.lastsFor);
    }
    setState(() {});
    _report();
  }

  void _onLight() {
    final at = _meanAtCalibration, reading = widget.light.value;
    if (_step != KnifeCalibrationStep.done || _due == KnifeDue.light || reading.measuring) return;
    if (at == null) {
      _meanAtCalibration = reading.mean;
      widget.keeper.noteLight(reading.mean);
      return;
    }
    if (at > 0 && (reading.mean - at).abs() / at >= widget.lightChange) _askAgain(KnifeDue.light);
  }

  void _askAgain(KnifeDue why) {
    // The light outranks the hour: it waits for the end of the round.
    if (_due == KnifeDue.light) return;
    setState(() => _due = why);
    _report();
  }

  /// Throwing waits for a new calibration knife now: due, and at the break
  /// it waits for (the end of the session for the hour, of the round for the
  /// light).
  bool get _waiting => switch (_due) {
        KnifeDue.hour => widget.atSessionBreak,
        KnifeDue.light => widget.atRoundBreak,
        null => false,
      };

  bool get _isReady => _step == KnifeCalibrationStep.done && !_waiting;

  void _report() {
    if (!mounted) return;
    final ready = _isReady;
    if (ready == _ready) return;
    _ready = ready;
    widget.onReadyChanged(ready);
    setState(() {});
  }

  void _again() {
    _start();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final step = _step;
    final calibrating = step == KnifeCalibrationStep.placeKnife || step == KnifeCalibrationStep.removeKnife;
    final text = knifeCalibrationText(
      step,
      boards: widget.boards,
      notSeen: _notSeen,
      due: _due,
      waiting: _waiting,
    );
    final canStart = !calibrating && (_due != null || step == KnifeCalibrationStep.off);
    final big = calibrating || _waiting;
    return Container(
      key: const Key('knifeCalibration'),
      width: double.infinity,
      padding: EdgeInsets.all(big ? 12 : 6),
      decoration: BoxDecoration(
        color: big ? Colors.indigo.shade700 : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            text,
            key: const Key('knifeCalibrationText'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: big ? 20 : 14,
              fontWeight: big ? FontWeight.w700 : FontWeight.normal,
            ),
          ),
          if (canStart || (_notSeen && calibrating))
            Wrap(
              spacing: 12,
              alignment: WrapAlignment.center,
              children: [
                if (_notSeen && calibrating)
                  TextButton(key: const Key('knifeTryAgain'), onPressed: _again, child: const Text('Try again')),
                if (canStart)
                  TextButton(
                    key: const Key('knifeCalibrate'),
                    onPressed: _again,
                    child: const Text('Calibration knife'),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Why a calibration knife is due again.
enum KnifeDue {
  /// The hour is up: before the next session.
  hour,

  /// The light changed a lot: before the next round.
  light,
}

/// What the panel says. Walking to the board is only ever "when no one is
/// throwing" (Review Agent checklist 7: physical safety).
String knifeCalibrationText(
  KnifeCalibrationStep step, {
  required int boards,
  bool notSeen = false,
  KnifeDue? due,
  bool waiting = false,
}) {
  final each = boards > 1 ? 'the bull of each board' : 'the bull';
  switch (step) {
    case KnifeCalibrationStep.placeKnife:
      if (notSeen) {
        return "Can't see a knife in $each. When no one is throwing, check the light and that the knife is "
            'in the bull, then step back.';
      }
      return 'Calibration knife: when no one is throwing, collect any knives, push one into $each, then step back.';
    case KnifeCalibrationStep.removeKnife:
      if (notSeen) {
        return 'Still seeing something in $each. When no one is throwing, check it is empty, then Try again.';
      }
      return boards > 1
          ? 'Got them. When no one is throwing, take the knives out, then step back.'
          : 'Got it. When no one is throwing, take the knife out, then step back.';
    case KnifeCalibrationStep.done:
      final why = due == KnifeDue.light ? 'The light has changed' : 'An hour has passed';
      final before = due == KnifeDue.light ? 'the next round' : 'the next session';
      if (due == null) return 'Calibration knife: done';
      return waiting
          ? '$why: throwing waits for a new calibration knife. When no one is throwing, tap Calibration knife.'
          : '$why: a new calibration knife before $before. When no one is throwing, tap Calibration knife.';
    case KnifeCalibrationStep.off:
      return 'Calibration knife: not done';
  }
}
