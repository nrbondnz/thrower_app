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

  group('Play rounds against a round scene (Task 7)', () {
    final solo = scene('solo'); // rounds 3 5 2 | 4 0 1 | 4 3 2
    final turns = scene('turns'); // round 1: P1 3 5 2, P2 4 3 1

    test('a round that matches the key, a bounce-out as 0', () {
      final checks = checkRounds(solo, [
        [
          [3, 5, 2],
          [4, 0, 1],
        ],
      ]);
      expect([for (final c in checks) c.matches], [true, true]);
      expect(roundCheckText(checks.first, name), 'Answer key, round 1: 3 · 5 · 2 ✓');
      expect(roundCheckText(checks.last, name), 'Answer key, round 2: 4 · 0 · 1 ✓');
    });

    test('a different score is a cross, with what Play scored', () {
      final check = checkRounds(solo, [
        [
          [3, 4, 2],
        ],
      ]).single;
      expect(check.matches, isFalse);
      expect(roundCheckText(check, name), 'Answer key, round 1: 3 · 5 · 2 ✗ (scored 3 · 4 · 2)');
    });

    test('a round still being thrown is not checked yet', () {
      expect(
          checkRounds(solo, [
            [
              [3, 5, 2],
              [4, 0],
            ],
          ]).length,
          1);
      expect(checkRounds(solo, [[]]), isEmpty);
    });

    test('rounds past the key\'s are not checked', () {
      final four = [
        for (var r = 0; r < 4; r++) [1, 1, 1],
      ];
      expect(checkRounds(solo, [four]).length, 3);
    });

    test('two players: each named, checked once both have thrown', () {
      final p1Only = checkRounds(turns, [
        [
          [3, 5, 2],
        ],
        [],
      ]);
      expect(p1Only, isEmpty, reason: "Player 2's turn is still to come");
      final check = checkRounds(turns, [
        [
          [3, 5, 2],
        ],
        [
          [4, 3, 1],
        ],
      ]).single;
      expect(roundCheckText(check, (p) => ['Ann', 'Bob'][p]), 'Answer key, round 1: Ann 3 · 5 · 2, Bob 4 · 3 · 1 ✓');
    });

    test('a missed knife (Play has fewer knives) is not a match', () {
      final check = RoundCheck(round: 0, expected: const [
        [3, 5, 2],
      ], scored: const [
        [3, 5],
      ]);
      expect(check.matches, isFalse);
    });
  });
}
