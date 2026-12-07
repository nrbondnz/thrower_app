import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/game/knife_calibration_keeper.dart';
import 'package:thrower_app/game/session_cues.dart';
import 'package:thrower_app/game/throw_watcher.dart';
import 'package:thrower_app/ui/knife_calibration_panel.dart';
import 'package:thrower_app/vision/knife_calibration.dart';
import 'package:thrower_app/vision/light_meter.dart';

/// A watcher whose calibration step the test moves on by hand.
class FakeKnifeWatcher implements KnifeCalibrating {
  @override
  final ValueNotifier<KnifeCalibrationStep> knifeStep = ValueNotifier(KnifeCalibrationStep.off);
  var starts = 0, cancels = 0;
  List<KnifeCalibration>? used;

  @override
  List<KnifeCalibration>? knifeCalibrations;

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

  @override
  void useKnifeCalibrations(List<KnifeCalibration> kept) {
    used = kept;
    knifeCalibrations = kept;
    knifeStep.value = KnifeCalibrationStep.done;
  }

  /// The knife measured and taken out.
  void finish() {
    knifeCalibrations = [measured];
    knifeStep.value = KnifeCalibrationStep.done;
  }
}

const measured = KnifeCalibration(knifeArea: 40, contrast: 30, noise: 2, minArea: 16, frameWidth: 320);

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
  late DateTime now;
  late KnifeCalibrationKeeper keeper;
  final board = Object();

  setUp(() {
    watcher = FakeKnifeWatcher();
    light = ValueNotifier(reading(120));
    ready = [];
    now = DateTime(2026, 12, 7, 10);
    keeper = KnifeCalibrationKeeper(now: () => now);
  });

  late SessionCues cues;
  late List<SessionCue> published;

  setUp(() {
    cues = SessionCues();
    published = [];
    cues.cues.listen(published.add);
  });

  Widget panel({int boards = 1, bool sessionBreak = true, bool roundBreak = true}) => MaterialApp(
        home: Scaffold(
          body: KnifeCalibrationPanel(
            watcher: watcher,
            light: light,
            boards: boards,
            keeper: keeper,
            boardsKey: [board],
            atSessionBreak: sessionBreak,
            atRoundBreak: roundBreak,
            onReadyChanged: ready.add,
            cues: cues,
          ),
        ),
      );

  Future<void> pump(WidgetTester tester, {int boards = 1, bool sessionBreak = true, bool roundBreak = true}) async {
    await tester.pumpWidget(panel(boards: boards, sessionBreak: sessionBreak, roundBreak: roundBreak));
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

  testWidgets('no Skip, in any session', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('knifeSkip')), findsNothing);
    await tester.pump(const Duration(seconds: 46));
    expect(find.byKey(const Key('knifeSkip')), findsNothing);
  });

  testWidgets('two boards: a knife in the bull of each board', (tester) async {
    await pump(tester, boards: 2);
    expect(text(tester), contains('the bull of each board'));
    watcher.knifeStep.value = KnifeCalibrationStep.removeKnife;
    await tester.pump();
    expect(text(tester), contains('take the knives out'));
  });

  testWidgets('seen, then taken out: done, kept, and throwing can start', (tester) async {
    await pump(tester);
    watcher.knifeStep.value = KnifeCalibrationStep.removeKnife;
    await tester.pump();
    expect(text(tester), contains('take the knife out'));
    expect(ready.last, isFalse);
    watcher.finish();
    await tester.pump();
    expect(text(tester), 'Calibration knife: done');
    expect(ready.last, isTrue);
    expect(keeper.keptFor([board])?.calibrations, [measured]);
  });

  testWidgets('not seen within 45 s: says so, and waits, with Try again', (tester) async {
    await pump(tester);
    await tester.pump(const Duration(seconds: 46));
    expect(text(tester), contains("Can't see a knife"));
    expect(ready.last, isFalse);
    await tester.tap(find.byKey(const Key('knifeTryAgain')));
    await tester.pump();
    expect(watcher.starts, 2);
    expect(text(tester), contains('collect any knives'));
  });

  testWidgets('never looks gone after Got it: says so, with Try again (a way out)', (tester) async {
    await pump(tester);
    watcher.knifeStep.value = KnifeCalibrationStep.removeKnife;
    await tester.pump();
    expect(find.byKey(const Key('knifeTryAgain')), findsNothing);
    await tester.pump(const Duration(seconds: 46));
    expect(text(tester), contains('Still seeing something'));
    await tester.tap(find.byKey(const Key('knifeTryAgain')));
    await tester.pump();
    expect(watcher.starts, 2);
    expect(watcher.knifeStep.value, KnifeCalibrationStep.placeKnife);
  });

  testWidgets('publishes the knife steps for a simulated scene to follow', (tester) async {
    await pump(tester);
    watcher.knifeStep.value = KnifeCalibrationStep.removeKnife;
    await tester.pump();
    watcher.finish();
    await tester.pump();
    expect(published, [SessionCue.placeKnife, SessionCue.removeKnife]);
  });

  testWidgets('a kept calibration publishes nothing (no knife to put in)', (tester) async {
    keeper.keep([board], [measured]);
    await pump(tester);
    expect(published, isEmpty);
  });

  group('kept across sessions', () {
    testWidgets('within the hour, on the same boards: used at once, nothing asked', (tester) async {
      keeper.keep([board], [measured], lightMean: 120);
      now = now.add(const Duration(minutes: 20));
      await pump(tester);
      expect(watcher.starts, 0);
      expect(watcher.used, [measured]);
      expect(ready.last, isTrue);
    });

    testWidgets('on other boards (locked again): asks again', (tester) async {
      keeper.keep([Object()], [measured]);
      await pump(tester);
      expect(watcher.starts, 1);
    });

    testWidgets("over an hour old, mid-session (Quick draw's next round): used, and due", (tester) async {
      keeper.keep([board], [measured]);
      now = now.add(const Duration(minutes: 61));
      await pump(tester, sessionBreak: false);
      expect(watcher.starts, 0);
      expect(watcher.used, [measured]);
      expect(ready.last, isTrue);
      expect(text(tester), contains('before the next session'));
    });

    testWidgets('over an hour old: asks again', (tester) async {
      keeper.keep([board], [measured]);
      now = now.add(const Duration(minutes: 61));
      await pump(tester);
      expect(watcher.starts, 1);
      expect(ready.last, isFalse);
    });
  });

  group('when the hour is up', () {
    testWidgets('mid-session: throwing goes on, and the next session waits for it', (tester) async {
      await pump(tester, sessionBreak: false, roundBreak: false);
      watcher.finish();
      await tester.pump();
      expect(ready.last, isTrue);
      await tester.pump(const Duration(minutes: 61));
      expect(ready.last, isTrue);
      expect(text(tester), contains('before the next session'));
      // A round ends: still the same session.
      await tester.pumpWidget(panel(sessionBreak: false, roundBreak: true));
      await tester.pump();
      expect(ready.last, isTrue);
      // The session ends.
      await tester.pumpWidget(panel(sessionBreak: true, roundBreak: true));
      await tester.pump();
      expect(ready.last, isFalse);
      expect(text(tester), contains('throwing waits'));
      await tester.tap(find.byKey(const Key('knifeCalibrate')));
      await tester.pump();
      watcher.finish();
      await tester.pump();
      expect(ready.last, isTrue);
    });
  });

  group('when the light changes a lot', () {
    testWidgets('mid-round: throwing goes on until the end of the round, then waits', (tester) async {
      await pump(tester, sessionBreak: false, roundBreak: false);
      watcher.finish();
      await tester.pump();
      light.value = reading(60);
      await tester.pump();
      expect(ready.last, isTrue);
      expect(text(tester), contains('before the next round'));
      await tester.pumpWidget(panel(sessionBreak: false, roundBreak: true));
      await tester.pump();
      expect(ready.last, isFalse);
    });

    testWidgets('a small change does not ask again', (tester) async {
      await pump(tester);
      watcher.finish();
      await tester.pump();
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
      knifeCalibrationText(KnifeCalibrationStep.removeKnife, boards: 2, notSeen: true),
      for (final due in KnifeDue.values)
        for (final waiting in [false, true])
          knifeCalibrationText(KnifeCalibrationStep.done, boards: 2, due: due, waiting: waiting),
    ];
    for (final t in asks) {
      expect(t.toLowerCase(), contains('when no one is throwing'), reason: t);
    }
  });
}
