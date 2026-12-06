import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/game/throw_watcher.dart';
import 'package:thrower_app/ui/knife_calibration_panel.dart';
import 'package:thrower_app/vision/light_meter.dart';

/// A watcher whose calibration step the test moves on by hand.
class FakeKnifeWatcher implements KnifeCalibrating {
  @override
  final ValueNotifier<KnifeCalibrationStep> knifeStep = ValueNotifier(KnifeCalibrationStep.off);
  var starts = 0, cancels = 0;

  @override
  void startKnifeCalibration() {
    starts++;
    knifeStep.value = KnifeCalibrationStep.placeKnife;
  }

  @override
  void cancelKnifeCalibration() {
    cancels++;
    knifeStep.value = KnifeCalibrationStep.off;
  }
}

LightReading reading(double mean) => LightReading(
      measuring: false,
      problem: null,
      mean: mean,
      darkShare: 0,
      brightShare: 0,
      contrast: 0.3,
      noise: 1,
      flicker: 0,
    );

void main() {
  late FakeKnifeWatcher watcher;
  late ValueNotifier<LightReading> light;
  late List<bool> ready;

  setUp(() {
    watcher = FakeKnifeWatcher();
    light = ValueNotifier(reading(120));
    ready = [];
  });

  Future<void> pump(WidgetTester tester, {bool ranked = false, int boards = 1}) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: KnifeCalibrationPanel(
          watcher: watcher,
          light: light,
          ranked: ranked,
          boards: boards,
          onReadyChanged: ready.add,
          askAgainAfter: const Duration(minutes: 60),
        ),
      ),
    ));
    await tester.pump();
  }

  String text(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('knifeCalibrationText'))).data!;

  testWidgets('asks for a knife in the bull, safely, and throwing waits', (tester) async {
    await pump(tester);
    expect(watcher.starts, 1);
    expect(text(tester), contains('when no one is throwing'));
    expect(text(tester), contains('the bull'));
    expect(ready, [false]);
  });

  testWidgets('two boards: a knife in the bull of each board', (tester) async {
    await pump(tester, boards: 2);
    expect(text(tester), contains('the bull of each board'));
    watcher.knifeStep.value = KnifeCalibrationStep.removeKnife;
    await tester.pump();
    expect(text(tester), contains('take the knives out'));
  });

  testWidgets('seen, then taken out: done, and throwing can start', (tester) async {
    await pump(tester);
    watcher.knifeStep.value = KnifeCalibrationStep.removeKnife;
    await tester.pump();
    expect(text(tester), contains('take the knife out'));
    expect(ready.last, isFalse);
    watcher.knifeStep.value = KnifeCalibrationStep.done;
    await tester.pump();
    expect(text(tester), 'Calibration knife: done');
    expect(ready.last, isTrue);
  });

  testWidgets('normal session: Skip lets throwing start', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('knifeSkip')));
    await tester.pump();
    expect(watcher.cancels, 1);
    expect(ready.last, isTrue);
    expect(text(tester), contains('skipped'));
    expect(find.byKey(const Key('knifeCalibrate')), findsOneWidget);
  });

  testWidgets('Ranked: no Skip; throwing waits for it', (tester) async {
    await pump(tester, ranked: true);
    expect(find.byKey(const Key('knifeSkip')), findsNothing);
    expect(ready, [false]);
  });

  testWidgets('not seen within 45 s: says so, with Try again', (tester) async {
    await pump(tester);
    await tester.pump(const Duration(seconds: 46));
    expect(text(tester), contains("Can't see a knife"));
    await tester.tap(find.byKey(const Key('knifeTryAgain')));
    await tester.pump();
    expect(watcher.starts, 2);
    expect(text(tester), contains('push a knife'));
  });

  group('asks again', () {
    Future<void> calibrate(WidgetTester tester, {bool ranked = false}) async {
      await pump(tester, ranked: ranked);
      watcher.knifeStep.value = KnifeCalibrationStep.done;
      await tester.pump();
    }

    testWidgets('after an hour: a normal session keeps throwing and is offered it', (tester) async {
      await calibrate(tester);
      await tester.pump(const Duration(minutes: 61));
      expect(text(tester), contains('a calibration knife again would help'));
      expect(ready.last, isTrue);
      expect(find.byKey(const Key('knifeCalibrate')), findsOneWidget);
      expect(find.byKey(const Key('knifeSkip')), findsOneWidget);
    });

    testWidgets('when the light changes a lot: Ranked pauses until it is done again', (tester) async {
      await calibrate(tester, ranked: true);
      expect(ready.last, isTrue);
      light.value = reading(60);
      await tester.pump();
      expect(text(tester), contains('before throwing on'));
      expect(ready.last, isFalse);
      await tester.tap(find.byKey(const Key('knifeCalibrate')));
      await tester.pump();
      watcher.knifeStep.value = KnifeCalibrationStep.done;
      await tester.pump();
      expect(ready.last, isTrue);
    });

    testWidgets('a small change in the light does not ask again', (tester) async {
      await calibrate(tester);
      light.value = reading(100);
      await tester.pump();
      expect(text(tester), 'Calibration knife: done');
    });
  });

  test('every wording that sends someone to the board says only when no one is throwing', () {
    final asks = [
      knifeCalibrationText(KnifeCalibrationStep.placeKnife, boards: 1),
      knifeCalibrationText(KnifeCalibrationStep.placeKnife, boards: 2),
      knifeCalibrationText(KnifeCalibrationStep.placeKnife, boards: 2, notSeen: true),
      knifeCalibrationText(KnifeCalibrationStep.removeKnife, boards: 1),
      knifeCalibrationText(KnifeCalibrationStep.removeKnife, boards: 2),
      knifeCalibrationText(KnifeCalibrationStep.done, boards: 2, due: true),
      knifeCalibrationText(KnifeCalibrationStep.done, boards: 2, due: true, ranked: true),
    ];
    for (final t in asks) {
      expect(t.toLowerCase(), contains('when no one is throwing'), reason: t);
    }
  });
}
