import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/providers.dart';
import 'package:thrower_app/ui/setup_screen.dart';

import '../history/memory_game_history.dart';
import '../settings/appearance_test.dart' show MemoryAppearanceStore;

/// Learned scoring story, Task 1: Setup → Learned scorer check, only in a
/// test build that has the learned scorer bundled (the beta flavor).
void main() {
  Future<void> pumpSetup(WidgetTester tester, {required bool tools, required bool learned}) async {
    final c = ProviderContainer(overrides: [
      gameHistoryProvider.overrideWithValue(MemoryGameHistory()),
      appearanceStoreProvider.overrideWithValue(MemoryAppearanceStore()),
      liveRecordingsProvider.overrideWith((ref) async => true),
      simulationIndexProvider.overrideWith((ref) async => null),
      testToolsProvider.overrideWithValue(tools),
      learnedCheckProvider.overrideWith((ref) async => learned),
    ]);
    addTearDown(c.dispose);
    // Tall enough for the whole of Setup to be built.
    tester.view
      ..physicalSize = const Size(800, 3000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: SetupScreen())));
    await tester.pumpAndSettle();
  }

  for (final (tools, learned, shown) in [
    (true, true, true),
    (true, false, false), // a test build without the scorer
    (false, true, false), // a store build
    (false, false, false),
  ]) {
    testWidgets('Learned scorer check ${shown ? 'shown' : 'hidden'} with test tools $tools, scorer bundled $learned',
        (tester) async {
      await pumpSetup(tester, tools: tools, learned: learned);
      expect(find.byKey(const Key('setupLearnedCheck')), shown ? findsOneWidget : findsNothing);
      if (shown) expect(find.text('Learned scorer check'), findsOneWidget);
    });
  }
}
