import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/game/light_gate.dart';
import 'package:thrower_app/vision/light_meter.dart';

const _good = LightReading(measuring: false);
const _dark = LightReading(measuring: false, problem: LightProblem.tooDark);

void main() {
  group('before throwing', () {
    test('checking while the light is measured; nothing is scored', () {
      final gate = LightGate(ranked: false);
      expect(gate.update(LightReading.unknown), LightGateState.checking);
      expect(gate.detecting, isFalse);
    });

    test('good light starts throwing', () {
      final gate = LightGate(ranked: false);
      expect(gate.update(_good), LightGateState.ready);
      expect(gate.detecting, isTrue);
    });

    test('poor light waits, with Throw anyway in a normal session', () {
      final gate = LightGate(ranked: false);
      expect(gate.update(_dark), LightGateState.poorLight);
      expect(gate.detecting, isFalse);
      expect(gate.canThrowAnyway, isTrue);
    });

    test('Throw anyway starts a normal session, with the warning showing', () {
      final gate = LightGate(ranked: false)..update(_dark);
      gate.throwAnyway();
      expect(gate.state, LightGateState.poorLightWarning);
      expect(gate.detecting, isTrue);
    });

    test('ranked: no Throw anyway; it waits for good light', () {
      final gate = LightGate(ranked: true)..update(_dark);
      expect(gate.canThrowAnyway, isFalse);
      gate.throwAnyway();
      expect(gate.detecting, isFalse);
      expect(gate.update(_good), LightGateState.ready);
      expect(gate.detecting, isTrue);
    });
  });

  group('during a session', () {
    test('normal: poor light warns and keeps scoring', () {
      final gate = LightGate(ranked: false)..update(_good);
      expect(gate.update(_dark), LightGateState.poorLightWarning);
      expect(gate.detecting, isTrue);
    });

    test('ranked: poor light pauses scoring until the light is good again', () {
      final gate = LightGate(ranked: true)..update(_good);
      expect(gate.update(_dark), LightGateState.pausedForLight);
      expect(gate.detecting, isFalse);
      expect(gate.update(_good), LightGateState.ready);
      expect(gate.detecting, isTrue);
    });

    test('a new measurement mid-session keeps the state shown', () {
      final gate = LightGate(ranked: false)..update(_good);
      expect(gate.update(LightReading.unknown), LightGateState.ready);
      expect(gate.detecting, isTrue);
    });
  });
}
