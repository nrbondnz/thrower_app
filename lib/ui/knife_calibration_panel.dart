import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../game/throw_watcher.dart';
import '../vision/light_meter.dart';

/// The calibration knife on Play (story-checkpoint-calibration-knife): asks
/// for a knife in the bull of each board, then for it to be taken out, and
/// tells the host whether throwing can start ([onReadyChanged]): once it's
/// measured, or skipped (normal sessions only; Ranked requires it).
///
/// Asks again ([askAgainAfter], or the light's brightness moving by
/// [lightChange] from what it was): a normal session keeps throwing and can
/// do it or skip it; Ranked pauses until it's done.
class KnifeCalibrationPanel extends StatefulWidget {
  const KnifeCalibrationPanel({
    super.key,
    required this.watcher,
    required this.light,
    required this.ranked,
    required this.boards,
    required this.onReadyChanged,
    this.notSeenAfter = const Duration(seconds: 45),
    this.askAgainAfter = const Duration(hours: 1),
    this.lightChange = 0.4,
  });

  final KnifeCalibrating watcher;
  final ValueListenable<LightReading> light;
  final bool ranked;

  /// How many boards (for the wording).
  final int boards;
  final ValueChanged<bool> onReadyChanged;
  final Duration notSeenAfter;
  final Duration askAgainAfter;

  /// A change in the light's mean brightness, as a share of what it was at
  /// calibration, that asks again.
  final double lightChange;

  @override
  State<KnifeCalibrationPanel> createState() => _KnifeCalibrationPanelState();
}

class _KnifeCalibrationPanelState extends State<KnifeCalibrationPanel> {
  var _skipped = false;
  var _notSeen = false;

  /// A done calibration that's due again (an hour, or the light changed).
  var _due = false;
  bool? _ready;
  double? _meanAtCalibration;
  Timer? _notSeenTimer;
  Timer? _againTimer;

  KnifeCalibrationStep get _step => widget.watcher.knifeStep.value;

  @override
  void initState() {
    super.initState();
    widget.watcher.knifeStep.addListener(_onStep);
    widget.light.addListener(_onLight);
    _start();
  }

  @override
  void didUpdateWidget(KnifeCalibrationPanel old) {
    super.didUpdateWidget(old);
    if (!identical(old.watcher, widget.watcher)) {
      old.watcher.knifeStep.removeListener(_onStep);
      widget.watcher.knifeStep.addListener(_onStep);
      _skipped = _due = false;
      _ready = null;
      _start();
    }
    if (!identical(old.light, widget.light)) {
      old.light.removeListener(_onLight);
      widget.light.addListener(_onLight);
    }
    if (old.ranked != widget.ranked) _report();
  }

  @override
  void dispose() {
    widget.watcher.knifeStep.removeListener(_onStep);
    widget.light.removeListener(_onLight);
    _notSeenTimer?.cancel();
    _againTimer?.cancel();
    super.dispose();
  }

  void _start() {
    _notSeen = false;
    _skipped = false;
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

  void _onStep() {
    if (!mounted) return;
    if (_step == KnifeCalibrationStep.removeKnife) {
      _notSeenTimer?.cancel();
      _notSeen = false;
    }
    if (_step == KnifeCalibrationStep.done) {
      _notSeenTimer?.cancel();
      _due = false;
      _skipped = false;
      final light = widget.light.value;
      _meanAtCalibration = light.measuring ? null : light.mean;
      _againTimer?.cancel();
      _againTimer = Timer(widget.askAgainAfter, () {
        if (mounted) _askAgain();
      });
    }
    setState(() {});
    _report();
  }

  void _onLight() {
    final at = _meanAtCalibration, reading = widget.light.value;
    if (_step != KnifeCalibrationStep.done || _due || reading.measuring) return;
    if (at == null) {
      _meanAtCalibration = reading.mean;
      return;
    }
    if (at > 0 && (reading.mean - at).abs() / at >= widget.lightChange) _askAgain();
  }

  void _askAgain() {
    setState(() => _due = true);
    _report();
  }

  /// Ready to throw: measured and not due (a normal session also while due),
  /// or skipped (normal only).
  bool get _isReady {
    if (_step == KnifeCalibrationStep.done) return !(_due && widget.ranked);
    return _skipped && !widget.ranked;
  }

  void _report() {
    if (!mounted) return;
    final ready = _isReady;
    if (ready == _ready) return;
    _ready = ready;
    widget.onReadyChanged(ready);
  }

  void _again() {
    setState(() => _due = false);
    _start();
    setState(() {});
  }

  void _skip() {
    widget.watcher.cancelKnifeCalibration();
    _notSeenTimer?.cancel();
    setState(() {
      _skipped = true;
      _notSeen = false;
      _due = false;
    });
    _report();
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
      skipped: _skipped,
      ranked: widget.ranked,
    );
    final canSkip = !widget.ranked && (calibrating || _due);
    final canStart = !calibrating && (_due || _skipped || step == KnifeCalibrationStep.off);
    final big = calibrating || (_due && widget.ranked);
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
          if (canSkip || canStart || (_notSeen && calibrating))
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
                if (canSkip)
                  TextButton(key: const Key('knifeSkip'), onPressed: _skip, child: const Text('Skip')),
              ],
            ),
        ],
      ),
    );
  }
}

/// What the panel says. Walking to the board is only ever "when no one is
/// throwing" (Review Agent checklist 7: physical safety).
String knifeCalibrationText(
  KnifeCalibrationStep step, {
  required int boards,
  bool notSeen = false,
  bool due = false,
  bool skipped = false,
  bool ranked = false,
}) {
  final each = boards > 1 ? 'the bull of each board' : 'the bull';
  switch (step) {
    case KnifeCalibrationStep.placeKnife:
      if (notSeen) {
        return "Can't see a knife in $each. When no one is throwing, check the light and that the knife is "
            'in the bull, then step back.';
      }
      return 'Calibration knife: when no one is throwing, push a knife into $each, then step back.';
    case KnifeCalibrationStep.removeKnife:
      return boards > 1
          ? 'Got them. When no one is throwing, take the knives out, then step back.'
          : 'Got it. When no one is throwing, take the knife out, then step back.';
    case KnifeCalibrationStep.done:
      if (due) {
        return ranked
            ? 'The light has changed (or an hour has passed): when no one is throwing, tap Calibration knife '
                'and do it again before throwing on.'
            : 'The light has changed (or an hour has passed): when no one is throwing, a calibration knife '
                'again would help.';
      }
      return 'Calibration knife: done';
    case KnifeCalibrationStep.off:
      return skipped
          ? 'Calibration knife skipped: slim knives may be missed.'
          : 'Calibration knife: not done';
  }
}
