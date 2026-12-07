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
