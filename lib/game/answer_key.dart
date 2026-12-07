import '../camera/simulated_scene.dart';
import 'quick_draw_judge.dart';

/// What a simulated Quick draw scene's answer key says the result should be
/// (story-checkpoint-simulation-mode, Task 5): the first knife to stick
/// wins; knives in on the same frame ([SimulatedScene.winner] null) are
/// decided on score, as Quick draw decides them, or a draw on equal scores.
({int? winner, bool byScore}) expectedQuickDraw(SimulatedScene scene) {
  if (scene.winner != null) return (winner: scene.winner, byScore: false);
  final stuck = [for (final t in scene.throws) if (t.stuck) t]..sort((a, b) => b.score.compareTo(a.score));
  if (stuck.length < 2 || stuck[0].score == stuck[1].score) return (winner: null, byScore: false);
  return (winner: stuck[0].player, byScore: true);
}

/// Whether [verdict] agrees with [scene]'s answer key (the winner, and
/// whether it was on score).
bool matchesAnswerKey(SimulatedScene scene, QuickDrawVerdict verdict) {
  final expected = expectedQuickDraw(scene);
  return verdict.winner == expected.winner && (expected.winner == null || verdict.byScore == expected.byScore);
}

/// "Answer key: Player 2 first (0.80 s v 0.90 s) ✓", for the result panel.
String answerKeyText(SimulatedScene scene, QuickDrawVerdict verdict, String Function(int player) name) {
  final expected = expectedQuickDraw(scene);
  final who = switch (expected) {
    (winner: final w?, byScore: false) => '${name(w)} first',
    (winner: final w?, byScore: true) => 'same frame, ${name(w)} on score',
    _ => 'a draw',
  };
  final times = [
    for (final t in [...scene.throws]..sort((a, b) => a.player.compareTo(b.player)))
      t.stuck ? '${(t.stuckAt.inMilliseconds / 1000).toStringAsFixed(2)} s' : 'bounce-out',
  ].join(' v ');
  return 'Answer key: $who ($times) ${matchesAnswerKey(scene, verdict) ? '✓' : '✗'}';
}

/// One round of Play compared with a round scene's answer key
/// (story-checkpoint-simulation-mode, Task 7): each player's knives in the
/// order thrown, a bounce-out as 0.
class RoundCheck {
  const RoundCheck({required this.round, required this.expected, required this.scored});

  /// From 0.
  final int round;

  /// The answer key's scores, by player.
  final List<List<int>> expected;

  /// Play's scores, by player.
  final List<List<int>> scored;

  bool get matches => _key(expected) == _key(scored);

  static String _key(List<List<int>> byPlayer) => [for (final s in byPlayer) s.join(',')].join('|');
}

/// Each round Play has completed (every player has thrown all the round's
/// knives), compared with [scene]'s answer key, for the rounds the key has.
/// [knives]: Play's scores, by player, then round, then knife (as
/// `GameRecord.knives`). The key's players are matched to Play's by number
/// (a two-board scene's player 0 is the left board, Play's Player 1).
List<RoundCheck> checkRounds(SimulatedScene scene, List<List<List<int>>> knives) {
  final checks = <RoundCheck>[];
  for (final (r, round) in scene.rounds.indexed) {
    final done =
        knives.length == scene.players &&
        knives.every((rounds) => rounds.length > r && rounds[r].length >= scene.throwsPerRound);
    if (!done) break;
    checks.add(
      RoundCheck(
        round: r,
        expected: [
          for (var p = 0; p < scene.players; p++) [for (final t in round.throwsOf(p)) t.stuck ? t.score : 0],
        ],
        scored: [for (final rounds in knives) rounds[r]],
      ),
    );
  }
  return checks;
}

/// "Answer key, round 1: 3 · 5 · 2 ✓"; with two players, each named
/// ("Answer key, round 1: Ann 3 · 5 · 2, Bob 4 · 3 · 1 ✓"); after a ✗, what
/// Play scored ("✗ (scored 3 · 4 · 2)").
String roundCheckText(RoundCheck check, String Function(int player) name) {
  String scores(List<List<int>> byPlayer) => byPlayer.length == 1
      ? byPlayer.single.join(' · ')
      : [for (final (p, s) in byPlayer.indexed) '${name(p)} ${s.join(' · ')}'].join(', ');
  final head = 'Answer key, round ${check.round + 1}: ${scores(check.expected)}';
  return check.matches ? '$head ✓' : '$head ✗ (scored ${scores(check.scored)})';
}
