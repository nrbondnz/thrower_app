import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../game/light_gate.dart';
import '../vision/light_meter.dart';

/// The light check on a watching screen (story-checkpoint-light-check): a
/// large marker, readable from the throwing line, saying whether the light
/// is good enough to score throws; before throwing, what to do about poor
/// light and (in a normal session) Throw anyway.
///
/// It keeps the session's [LightGate] and tells the host whether throw
/// detection should be scoring ([onDetectingChanged]), which the host passes
/// to its watcher's `held`.
class LightCheck extends StatefulWidget {
  const LightCheck({super.key, required this.light, required this.ranked, required this.onDetectingChanged});

  final ValueListenable<LightReading> light;
  final bool ranked;
  final ValueChanged<bool> onDetectingChanged;

  @override
  State<LightCheck> createState() => _LightCheckState();
}

class _LightCheckState extends State<LightCheck> {
  late LightGate _gate;
  bool? _detecting;

  @override
  void initState() {
    super.initState();
    _gate = LightGate(ranked: widget.ranked);
    widget.light.addListener(_onLight);
    // Held until the check passes; after this frame, so the host isn't
    // rebuilt while building.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onLight());
  }

  @override
  void didUpdateWidget(LightCheck old) {
    super.didUpdateWidget(old);
    if (old.light != widget.light || old.ranked != widget.ranked) {
      old.light.removeListener(_onLight);
      // A new watcher or session: check again from the start.
      _gate = LightGate(ranked: widget.ranked);
      _detecting = null;
      widget.light.addListener(_onLight);
      WidgetsBinding.instance.addPostFrameCallback((_) => _onLight());
    }
  }

  @override
  void dispose() {
    widget.light.removeListener(_onLight);
    super.dispose();
  }

  void _onLight() {
    if (!mounted) return;
    final before = _gate.state, problemBefore = _gate.reading.problem;
    _gate.update(widget.light.value);
    _report();
    // Readings come ~15 a second: rebuild only when what's shown changes.
    if (_gate.state != before || _gate.reading.problem != problemBefore) setState(() {});
  }

  void _report() {
    final detecting = _gate.detecting;
    if (detecting == _detecting) return;
    _detecting = detecting;
    widget.onDetectingChanged(detecting);
  }

  void _throwAnyway() {
    setState(_gate.throwAnyway);
    _report();
  }

  @override
  Widget build(BuildContext context) {
    final state = _gate.state;
    final note = lightCheckNote(state, _gate.reading, ranked: widget.ranked);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LightMarker(state: state, reading: _gate.reading),
        if (note != null) ...[
          const SizedBox(height: 8),
          Text(note, key: const Key('lightNote'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
        ],
        if (_gate.canThrowAnyway) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('throwAnyway'),
            onPressed: _throwAnyway,
            child: const Text('Throw anyway'),
          ),
        ],
      ],
    );
  }
}

/// The marker: green for good light, red for poor, grey while checking.
class LightMarker extends StatelessWidget {
  const LightMarker({super.key, required this.state, required this.reading});

  final LightGateState state;
  final LightReading reading;

  @override
  Widget build(BuildContext context) {
    final colour = switch (state) {
      LightGateState.checking => Colors.blueGrey.shade700,
      LightGateState.ready => Colors.green.shade700,
      _ => Colors.red.shade700,
    };
    return Container(
      key: const Key('lightMarker'),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      decoration: BoxDecoration(color: colour, borderRadius: BorderRadius.circular(24)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(state == LightGateState.ready ? Icons.wb_sunny : Icons.wb_twilight, color: Colors.white),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              lightMarkerText(state, reading),
              key: const Key('lightMarkerText'),
              style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

/// The marker's words: short, to read from the throwing line.
String lightMarkerText(LightGateState state, LightReading reading) => switch (state) {
      LightGateState.checking => 'Checking the light…',
      LightGateState.ready => 'Light: Good',
      LightGateState.pausedForLight => 'Light: ${lightProblemName(reading.problem)} · paused',
      _ => 'Light: ${lightProblemName(reading.problem)}',
    };

String lightProblemName(LightProblem? problem) => switch (problem) {
      LightProblem.tooDark || null => 'Too dark',
      LightProblem.glare => 'Glare',
      LightProblem.flicker => 'Flickering',
      LightProblem.ringsHardToSee => 'Rings hard to see',
    };

/// What to do about [problem]. Anything done at the board says only when no
/// one is throwing (Review Agent checklist 7: physical safety).
String lightAdvice(LightProblem? problem) => switch (problem) {
      LightProblem.tooDark || null =>
        'Throw in daylight, or light the board from the front (set lights up only when no one is throwing).',
      LightProblem.glare => 'Shade the board from direct sun or a bright lamp, only when no one is throwing.',
      LightProblem.flicker => 'Some lights flicker on camera: use daylight or another light.',
      LightProblem.ringsHardToSee =>
        'Put more light on the board so the rings stand out (only when no one is throwing).',
    };

/// The line under the marker, or null for none.
String? lightCheckNote(LightGateState state, LightReading reading, {required bool ranked}) => switch (state) {
      LightGateState.checking => null,
      LightGateState.ready => null,
      LightGateState.poorLight => ranked
          ? "Not enough light to score throws well. ${lightAdvice(reading.problem)} Ranked starts when the light is good."
          : "Not enough light to score throws well. ${lightAdvice(reading.problem)} Throwing starts when it's good.",
      LightGateState.poorLightWarning => 'Scores may be wrong in this light. ${lightAdvice(reading.problem)}',
      LightGateState.pausedForLight =>
        "Ranked is paused until the light is good again: throws now aren't scored. ${lightAdvice(reading.problem)}",
    };
