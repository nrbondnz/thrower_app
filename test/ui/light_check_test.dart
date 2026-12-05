import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/ui/light_check.dart';
import 'package:thrower_app/vision/light_meter.dart';

const _good = LightReading(measuring: false);
const _dark = LightReading(measuring: false, problem: LightProblem.tooDark);

/// The light check on its own, fed readings by hand; [detecting] records
/// what it told the host.
Future<(ValueNotifier<LightReading>, List<bool>)> pumpCheck(WidgetTester tester, {bool ranked = false}) async {
  final light = ValueNotifier(LightReading.unknown);
  final detecting = <bool>[];
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      backgroundColor: Colors.black,
      body: Center(child: LightCheck(light: light, ranked: ranked, onDetectingChanged: detecting.add)),
    ),
  ));
  await tester.pump();
  return (light, detecting);
}

String markerText(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('lightMarkerText'))).data!;

void main() {
  testWidgets('checks the light first, with scoring held', (tester) async {
    final (_, detecting) = await pumpCheck(tester);
    expect(markerText(tester), 'Checking the light…');
    expect(detecting, [false]);
  });

  testWidgets('good light: Light: Good, and scoring starts', (tester) async {
    final (light, detecting) = await pumpCheck(tester);
    light.value = _good;
    await tester.pump();
    expect(markerText(tester), 'Light: Good');
    expect(detecting.last, isTrue);
    expect(find.byKey(const Key('throwAnyway')), findsNothing);
  });

  testWidgets('poor light before throwing: the reason, what to do, and Throw anyway', (tester) async {
    final (light, detecting) = await pumpCheck(tester);
    light.value = _dark;
    await tester.pump();
    expect(markerText(tester), 'Light: Too dark');
    expect(tester.widget<Text>(find.byKey(const Key('lightNote'))).data, contains('daylight'));
    expect(detecting.last, isFalse);
    await tester.tap(find.byKey(const Key('throwAnyway')));
    await tester.pump();
    expect(detecting.last, isTrue);
    expect(find.byKey(const Key('throwAnyway')), findsNothing);
    expect(markerText(tester), 'Light: Too dark', reason: 'the marker stays red while throwing in poor light');
  });

  testWidgets('ranked, poor light before throwing: no Throw anyway', (tester) async {
    final (light, detecting) = await pumpCheck(tester, ranked: true);
    light.value = _dark;
    await tester.pump();
    expect(find.byKey(const Key('throwAnyway')), findsNothing);
    expect(tester.widget<Text>(find.byKey(const Key('lightNote'))).data, contains('Ranked starts when the light is good'));
    expect(detecting.last, isFalse);
  });

  testWidgets('normal session: the light turning poor keeps scoring, marker red', (tester) async {
    final (light, detecting) = await pumpCheck(tester);
    light.value = _good;
    await tester.pump();
    light.value = _dark;
    await tester.pump();
    expect(markerText(tester), 'Light: Too dark');
    expect(detecting.last, isTrue);
  });

  testWidgets('ranked: the light turning poor pauses scoring until it is good again', (tester) async {
    final (light, detecting) = await pumpCheck(tester, ranked: true);
    light.value = _good;
    await tester.pump();
    light.value = _dark;
    await tester.pump();
    expect(markerText(tester), 'Light: Too dark · paused');
    expect(detecting.last, isFalse);
    light.value = _good;
    await tester.pump();
    expect(markerText(tester), 'Light: Good');
    expect(detecting.last, isTrue);
  });

  testWidgets('the marker fits a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final (light, _) = await pumpCheck(tester, ranked: true);
    light.value = const LightReading(measuring: false, problem: LightProblem.ringsHardToSee);
    await tester.pump();
    light.value = _good;
    await tester.pump();
    light.value = const LightReading(measuring: false, problem: LightProblem.ringsHardToSee);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
