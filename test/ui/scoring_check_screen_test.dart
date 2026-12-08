// PROTOTYPE (reset plan ticket 15, branch prototype/scoring-check): Setup ->
// Camera: Simulation -> Scoring check, and its filters. The scoring itself is
// checked against the harness in test/scoring_check/scoring_check_match_test.dart.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/camera/simulated_scene.dart';
import 'package:thrower_app/providers.dart';
import 'package:thrower_app/scoring_check/scoring_check.dart';
import 'package:thrower_app/ui/scoring_check_screen.dart';
import 'package:thrower_app/ui/setup_screen.dart';

import '../fixtures/simulation/make_fixture.dart' show indexJson;
import '../history/memory_game_history.dart';
import '../settings/appearance_test.dart' show MemoryAppearanceStore;

void main() {
  final file = File('$scoringCheckRoot/index.json');
  final skip = file.existsSync() ? null : 'No Scoring check scenes (beta assets)';
  CheckIndex index() => CheckIndex.fromJson(jsonDecode(file.readAsStringSync()) as Map<String, dynamic>);

  group('Setup → Scoring check', () {
    Future<ProviderContainer> pump(WidgetTester tester, {required bool scenes}) async {
      final c = ProviderContainer(overrides: [
        gameHistoryProvider.overrideWithValue(MemoryGameHistory()),
        appearanceStoreProvider.overrideWithValue(MemoryAppearanceStore()),
        liveRecordingsProvider.overrideWith((ref) async => true),
        testToolsProvider.overrideWithValue(true),
        simulationIndexProvider.overrideWith((ref) async => SimulationIndex.parse(indexJson())),
        scoringCheckIndexProvider.overrideWith((ref) async => scenes ? index() : null),
      ]);
      addTearDown(c.dispose);
      tester.view
        ..physicalSize = const Size(800, 3000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: SetupScreen())));
      await tester.pumpAndSettle();
      return c;
    }

    testWidgets('shown once Simulation is chosen, in a build with the scenes', (tester) async {
      await pump(tester, scenes: true);
      expect(find.byKey(const Key('setupScoringCheck')), findsNothing, reason: 'Real is chosen');
      await tester.tap(find.text('Simulation'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('setupScoringCheck')), findsOneWidget);
    }, skip: skip != null);

    testWidgets('hidden in a build without the scenes', (tester) async {
      await pump(tester, scenes: false);
      await tester.tap(find.text('Simulation'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('setupScoringCheck')), findsNothing);
    }, skip: skip != null);
  });

  testWidgets('the filters choose the throws: all knives at full size, then black only, then small', (tester) async {
    final idx = index();
    int count(bool Function(CheckSet) f) => idx.sets.where(f).fold(0, (n, s) => n + s.throws.length);
    tester.view
      ..physicalSize = const Size(800, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [scoringCheckIndexProvider.overrideWith((ref) async => idx)],
      child: const MaterialApp(home: ScoringCheckScreen()),
    ));
    await tester.pump();
    await tester.pump();
    expect(find.text('Run all ${count((s) => !s.photoReal && s.framing == 'full')}'), findsOneWidget);
    await tester.tap(find.byKey(const Key('scKnife')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Black').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Run all ${count((s) => !s.photoReal && s.framing == 'full' && s.knife == 'black')}'), findsOneWidget);
    await tester.tap(find.text('Small'));
    await tester.pump();
    expect(find.text('Run all ${count((s) => !s.photoReal && s.framing == 'small' && s.knife == 'black')}'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  }, skip: skip != null);

  testWidgets('Photo-real shows only the photo-real scenes, with no board size to choose', (tester) async {
    final idx = index();
    int count(bool Function(CheckSet) f) => idx.sets.where(f).fold(0, (n, s) => n + s.throws.length);
    tester.view
      ..physicalSize = const Size(800, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [scoringCheckIndexProvider.overrideWith((ref) async => idx)],
      child: const MaterialApp(home: ScoringCheckScreen()),
    ));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('scBoard')), findsOneWidget);
    await tester.tap(find.text('Photo-real'));
    await tester.pump();
    expect(count((s) => s.photoReal), greaterThan(0));
    expect(find.text('Run all ${count((s) => s.photoReal)}'), findsOneWidget);
    expect(find.byKey(const Key('scBoard')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  }, skip: skip != null);

  testWidgets('the slant filter shows only the slanted throws (round 7 batch included)', (tester) async {
    final idx = index();
    final slanted = idx.sets
        .where((s) => !s.photoReal && s.framing == 'full')
        .fold(0, (n, s) => n + s.throws.where((t) => t.pitchDeg != 0 || t.yawDeg != 0).length);
    tester.view
      ..physicalSize = const Size(800, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [scoringCheckIndexProvider.overrideWith((ref) async => idx)],
      child: const MaterialApp(home: ScoringCheckScreen()),
    ));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const Key('scSlant')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Slanted').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Run all $slanted'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  }, skip: skip != null);

  group('the picture views (Nigel: "I cannot see the actual knife and shadow")', () {
    test('a failed throw alternates between Processed and Camera', () {
      expect(autoView(ScoringView.processed, failed: true, held: false), ScoringView.camera);
      expect(autoView(ScoringView.camera, failed: true, held: false), ScoringView.processed);
    });

    test('a passing throw stays on Processed', () {
      expect(autoView(ScoringView.processed, failed: false, held: false), ScoringView.processed);
      expect(autoView(ScoringView.camera, failed: false, held: false), ScoringView.processed);
    });

    test('a held view stays put', () {
      expect(autoView(ScoringView.camera, failed: true, held: true), ScoringView.camera);
      expect(autoView(ScoringView.board, failed: false, held: true), ScoringView.board);
    });

    test('a tap goes Processed, Camera, Empty board, then back', () {
      expect([ScoringView.processed.next, ScoringView.camera.next, ScoringView.board.next],
          [ScoringView.camera, ScoringView.board, ScoringView.processed]);
      expect(ScoringView.values.map((v) => v.label), ['Processed', 'Camera', 'Empty board']);
    });
  });

  group('Previous fail / Next fail', () {
    Future<bool> Function(int) failing(Set<int> fails, List<int> asked) => (i) async {
          asked.add(i);
          return fails.contains(i);
        };

    test('Next fail finds the nearest fail ahead, scoring only as far as it', () async {
      final asked = <int>[];
      expect(await findFail(2, 1, 10, failing({5, 8}, asked)), 5);
      expect(asked, [3, 4, 5]);
    });

    test('Previous fail looks back and wraps round the end', () async {
      expect(await findFail(2, -1, 10, failing({8}, [])), 8);
    });

    test('the current throw counts last, so a lone fail is found again', () async {
      expect(await findFail(4, 1, 10, failing({4}, [])), 4);
    });

    test('no fails: null', () async {
      expect(await findFail(0, 1, 6, failing({}, [])), isNull);
    });

    testWidgets('the buttons sit by the arrows, with tooltips and names', (tester) async {
      tester.view
        ..physicalSize = const Size(800, 2400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [scoringCheckIndexProvider.overrideWith((ref) async => index())],
        child: const MaterialApp(home: ScoringCheckScreen()),
      ));
      await tester.pump();
      await tester.pump();
      for (final (key, name) in [('scPrevFail', 'Previous fail'), ('scNextFail', 'Next fail')]) {
        expect(find.byKey(Key(key)), findsOneWidget);
        expect(find.byTooltip(name), findsOneWidget);
        expect(find.bySemanticsLabel(name), findsOneWidget);
      }
      expect(find.byKey(const Key('scNoFails')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, skip: skip != null);
  });
}
