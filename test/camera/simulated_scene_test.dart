import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thrower_app/camera/simulated_scene.dart';

/// Simulation-mode story, Task 4: `index.json` and `scene.json` as the Scene
/// Format gives them (docs/thrower/stories/simulation-mode/Scene Format.md).
void main() {
  // The Scene Format's own example.
  const example = '''
{
  "version": 1,
  "id": "clear-winner",
  "sun": "morning",
  "fps": 60,
  "width": 720,
  "height": 1280,
  "boards": [
    { "player": 0, "centre": [210.0, 640.0], "outerRadii": [150.0, 120.0], "angleDeg": 0.0 },
    { "player": 1, "centre": [510.0, 640.0], "outerRadii": [150.0, 120.0], "angleDeg": 0.0 }
  ],
  "throws": [
    { "player": 0, "stuckAtMs": 510, "stuck": true, "score": 3 },
    { "player": 1, "stuckAtMs": 420, "stuck": true, "score": 4 }
  ],
  "winner": 1
}''';

  group('scene.json', () {
    test('the picture: scene, sun, frame rate and size', () {
      final s = SimulatedScene.parse(example);
      expect((s.id, s.sun, s.fps, s.width, s.height), ('clear-winner', 'morning', 60, 720, 1280));
    });

    test('each board\'s outer ring', () {
      final b = SimulatedScene.parse(example).boards[1];
      expect((b.player, b.centre, b.outerRadii, b.angleDeg), (1, (510.0, 640.0), (150.0, 120.0), 0.0));
    });

    test('the answer key: each throw from go, and the winner', () {
      final s = SimulatedScene.parse(example);
      expect(s.throwOf(1)!.stuckAt, const Duration(milliseconds: 420));
      expect(s.throwOf(0)!.score, 3);
      expect(s.winner, 1);
    });

    test('a draw has no winner, and a bounce-out is not stuck', () {
      final s = SimulatedScene.parse(example
          .replaceFirst('"winner": 1', '"winner": null')
          .replaceFirst('"stuckAtMs": 420, "stuck": true, "score": 4', '"stuckAtMs": 420, "stuck": false'));
      expect(s.winner, isNull);
      expect((s.throwOf(1)!.stuck, s.throwOf(1)!.score), (false, 0));
    });

    test('a player who didn\'t throw has no throw', () {
      expect(SimulatedScene.parse(example).throwOf(2), isNull);
    });

    test('another version is refused', () {
      expect(() => SimulatedScene.parse(example.replaceFirst('"version": 1', '"version": 2')), throwsFormatException);
    });

    test('a missing field is refused, naming it', () {
      expect(() => SimulatedScene.parse(example.replaceFirst('"fps": 60,', '')),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('fps'))));
    });
  });

  group('index.json', () {
    const index = '''
{
  "version": 1,
  "scenes": [
    { "id": "clear-winner", "name": "Clear winner", "description": "Player 2 is clearly first", "suns": ["morning", "midday", "afternoon", "overcast"] },
    { "id": "same-frame", "name": "Same frame", "description": "Both stick in the same frame", "suns": ["overcast"] }
  ]
}''';

    test('the scenes in the order shown, with their sun positions', () {
      final scenes = SimulationIndex.parse(index).scenes;
      expect(scenes.map((s) => s.name), ['Clear winner', 'Same frame']);
      expect(scenes.first.suns, ['morning', 'midday', 'afternoon', 'overcast']);
      expect(scenes.first.description, 'Player 2 is clearly first');
    });

    test('a scene with no sun positions is refused', () {
      expect(() => SimulationIndex.parse(index.replaceFirst('"suns": ["overcast"]', '"suns": []')),
          throwsFormatException);
    });

    test('not JSON is refused', () {
      expect(() => SimulationIndex.parse('nope'), throwsFormatException);
    });
  });

  group('round scenes (Play, Task 7)', () {
    SimulatedScene real(String id, String sun) =>
        SimulatedScene.parse(File('assets/simulation/$id/$sun/scene.json').readAsStringSync());

    test('index.json says each scene\'s kind; Quick draw when it says none', () {
      final index = SimulationIndex.parse(File('assets/simulation/index.json').readAsStringSync());
      expect({for (final s in index.scenes) s.id: s.kind}, {
        'clear-winner': SimulationKind.quickDraw,
        'same-frame': SimulationKind.quickDraw,
        'bounce-out': SimulationKind.quickDraw,
        'solo': SimulationKind.solo,
        'turns': SimulationKind.turns,
        'two-boards': SimulationKind.twoBoards,
      });
      final noKind = SimulationSceneInfo.fromJson({'id': 'x', 'name': 'X', 'suns': ['morning']});
      expect(noKind.kind, SimulationKind.quickDraw);
    });

    test('an unknown kind is refused', () {
      expect(() => SimulationSceneInfo.fromJson({'id': 'x', 'name': 'X', 'suns': ['morning'], 'kind': 'darts'}),
          throwsFormatException);
    });

    test('solo: one player, 3 knives a round, each round\'s throws in order', () {
      final scene = real('solo', 'morning');
      expect((scene.kind, scene.players, scene.throwsPerRound, scene.boards.length), (SimulationKind.solo, 1, 3, 1));
      expect(scene.rounds.map((r) => r.part), ['round_1', 'round_2', 'round_3']);
      expect([for (final t in scene.rounds.first.throws) t.score], [3, 5, 2]);
      expect(scene.rounds.first.throws.first.at, const Duration(milliseconds: 533));
      final bounce = scene.rounds[1].throws[1];
      expect((bounce.stuck, bounce.score), (false, 0), reason: 'round 2\'s bounce-out');
      expect(scene.throws, isEmpty, reason: 'no Quick draw throws');
      expect(scene.winner, isNull);
    });

    test('turns: each player\'s knives, Player 1 first', () {
      final round = real('turns', 'morning').rounds.first;
      expect([for (final t in round.throwsOf(0)) t.score], [3, 5, 2]);
      expect([for (final t in round.throwsOf(1)) t.score], [4, 3, 1]);
    });

    test('two boards: a board each', () {
      final scene = real('two-boards', 'morning');
      expect(scene.boards.length, 2);
      expect({for (final t in scene.rounds.first.throws) (t.player, t.board)}, {(0, 0), (1, 1)});
    });

    test('a Quick draw scene still reads as before', () {
      final scene = real('clear-winner', 'morning');
      expect((scene.kind, scene.rounds.length, scene.throws.length), (SimulationKind.quickDraw, 0, 2));
    });

    test('a round scene with no rounds is refused', () {
      expect(
          () => SimulatedScene.parse('{"version": 1, "id": "solo", "kind": "solo", "sun": "morning", "fps": 15, '
              '"width": 320, "height": 320, "players": 1, "throwsPerRound": 3, "boards": [], "rounds": []}'),
          throwsFormatException);
    });
  });
}
