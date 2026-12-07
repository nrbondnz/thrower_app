import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/camera/simulated_scene.dart';
import 'package:thrower_app/game/answer_key.dart';
import 'package:thrower_app/game/quick_draw_judge.dart';
import 'package:thrower_app/scoring/quick_draw_match.dart';
import 'package:thrower_app/ui/live_quick_draw_screen.dart';

/// Simulation-mode story, Task 5: a simulated scene's answer key against
/// Quick draw's verdict, on the real scenes' answer keys.
void main() {
  SimulatedScene scene(String id) =>
      SimulatedScene.parse(File('assets/simulation/$id/morning/scene.json').readAsStringSync());
  String name(int p) => 'Player ${p + 1}';
  const nobody = [
    JudgedThrow(QuickDrawResult.stuck, afterGo: Duration(milliseconds: 900), score: 3),
    JudgedThrow(QuickDrawResult.stuck, afterGo: Duration(milliseconds: 800), score: 4),
  ];

  test('clear winner: Player 2 first; a verdict for Player 2 matches, Player 1 does not', () {
    final s = scene('clear-winner');
    expect(expectedQuickDraw(s), (winner: 1, byScore: false));
    expect(matchesAnswerKey(s, const QuickDrawVerdict(nobody, winner: 1)), isTrue);
    expect(matchesAnswerKey(s, const QuickDrawVerdict(nobody, winner: 0)), isFalse);
    expect(answerKeyText(s, const QuickDrawVerdict(nobody, winner: 1), name),
        'Answer key: Player 2 first (0.90 s v 0.80 s) ✓');
  });

  test('same frame: decided on score, as Quick draw decides it', () {
    final s = scene('same-frame');
    expect(expectedQuickDraw(s), (winner: 0, byScore: true));
    expect(matchesAnswerKey(s, const QuickDrawVerdict(nobody, winner: 0, byScore: true)), isTrue);
    expect(matchesAnswerKey(s, const QuickDrawVerdict(nobody, winner: 0)), isFalse, reason: 'not on time');
    expect(answerKeyText(s, const QuickDrawVerdict(nobody, winner: 1), name), endsWith('✗'));
  });

  test('bounce-out: the knife that sticks wins; the bounce-out is shown as one', () {
    final s = scene('bounce-out');
    expect(expectedQuickDraw(s), (winner: 1, byScore: false));
    expect(answerKeyText(s, const QuickDrawVerdict(nobody, winner: 1), name), contains('bounce-out v 0.90 s'));
  });

  testWidgets('the result panel shows the answer key with a tick, only with a scene', (tester) async {
    Future<void> show(SimulatedScene? key) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: QuickDrawResultPanel(
              verdict: const QuickDrawVerdict(nobody, winner: 1),
              match: const QuickDrawMatch(results: [1]),
              answerKey: key,
            ),
          ),
        ));
    await show(scene('clear-winner'));
    expect(tester.widget<Text>(find.byKey(const Key('quickDrawAnswerKey'))).data, endsWith('✓'));
    await show(null);
    expect(find.byKey(const Key('quickDrawAnswerKey')), findsNothing);
  });
}
