/// The simulated scenes bundled with a beta build (`assets/simulation/`),
/// made by the PC simulator: the contract is
/// `docs/thrower/stories/simulation-mode/Scene Format.md`
/// (simulation-mode story). Pure Dart.
library;

import 'dart:convert';

/// `index.json`: the scenes, in the order shown.
class SimulationIndex {
  const SimulationIndex(this.scenes);

  final List<SimulationSceneInfo> scenes;

  static const version = 1;

  static SimulationIndex parse(String json) {
    final map = _object(jsonDecode(json), 'index.json');
    _checkVersion(map, 'index.json');
    final scenes = map['scenes'];
    if (scenes is! List) throw const FormatException('index.json: "scenes" is not a list');
    return SimulationIndex([for (final s in scenes) SimulationSceneInfo.fromJson(_object(s, 'a scene'))]);
  }
}

/// What a scene is for (`index.json` `kind`; Scene Format → Round scenes):
/// the live Quick draw, or one of Play's setups.
enum SimulationKind {
  /// Two boards, one knife each on "go" (the default when `kind` is absent).
  quickDraw,

  /// Play, one player on one board.
  solo,

  /// Play, two players taking turns on one board.
  turns,

  /// Two-target Play, a player at each board, throwing at once.
  twoBoards;

  /// Play's round scenes (rounds played on the `play` cue).
  bool get rounds => this != quickDraw;

  static SimulationKind parse(Object? json) => switch (json) {
        null => quickDraw,
        final String name => values.where((k) => k.name == name).firstOrNull ??
            (throw FormatException('unknown scene kind "$name"')),
        _ => throw const FormatException('"kind" is not text'),
      };
}

/// One scene in the index: shown in the scene list (name, description).
class SimulationSceneInfo {
  const SimulationSceneInfo({
    required this.id,
    required this.name,
    required this.description,
    required this.suns,
    this.kind = SimulationKind.quickDraw,
  });

  /// The folder name, such as `clear-winner`.
  final String id;
  final String name;
  final String description;

  /// The sun positions it was rendered in (folder names, such as `morning`),
  /// taken in turn.
  final List<String> suns;

  final SimulationKind kind;

  factory SimulationSceneInfo.fromJson(Map<String, Object?> json) {
    final suns = json['suns'];
    if (suns is! List || suns.isEmpty) throw FormatException('Scene ${json['id']}: no sun positions');
    return SimulationSceneInfo(
      id: _string(json, 'id'),
      name: _string(json, 'name'),
      description: json['description'] as String? ?? '',
      suns: [for (final s in suns) s as String],
      kind: SimulationKind.parse(json['kind']),
    );
  }
}

/// One scene in one sun position (`scene.json`): its picture and frame rate,
/// and the answer key the app's result is compared with.
class SimulatedScene {
  const SimulatedScene({
    required this.id,
    required this.sun,
    required this.fps,
    required this.width,
    required this.height,
    required this.boards,
    this.throws = const [],
    this.winner,
    this.kind = SimulationKind.quickDraw,
    this.players = 2,
    this.throwsPerRound = 1,
    this.rounds = const [],
  });

  final SimulationKind kind;
  final String id;
  final String sun;
  final int fps;
  final int width;
  final int height;
  final List<SceneBoard> boards;
  final List<SceneThrow> throws;

  /// The player whose knife sticks first; null for a draw (the same frame).
  /// Quick draw only.
  final int? winner;

  /// How many throwers there are (2 for Quick draw).
  final int players;

  /// Each player's knives a round (round scenes).
  final int throwsPerRound;

  /// The answer key of each round, in order (round scenes; empty for Quick
  /// draw, whose key is [throws]).
  final List<SceneRound> rounds;

  static const version = 1;

  static SimulatedScene parse(String json) {
    final map = _object(jsonDecode(json), 'scene.json');
    _checkVersion(map, 'scene.json');
    final kind = SimulationKind.parse(map['kind']);
    final boards = map['boards'];
    if (boards is! List) throw const FormatException('scene.json: "boards" missing');
    if (kind.rounds) {
      final rounds = map['rounds'];
      if (rounds is! List || rounds.isEmpty) throw const FormatException('scene.json: "rounds" missing');
      return SimulatedScene(
        kind: kind,
        id: _string(map, 'id'),
        sun: _string(map, 'sun'),
        fps: _int(map, 'fps'),
        width: _int(map, 'width'),
        height: _int(map, 'height'),
        boards: [for (final b in boards) SceneBoard.fromJson(_object(b, 'a board'))],
        players: _int(map, 'players'),
        throwsPerRound: _int(map, 'throwsPerRound'),
        rounds: [for (final r in rounds) SceneRound.fromJson(_object(r, 'a round'))],
      );
    }
    final throws = map['throws'];
    if (throws is! List) throw const FormatException('scene.json: "throws" missing');
    return SimulatedScene(
      id: _string(map, 'id'),
      sun: _string(map, 'sun'),
      fps: _int(map, 'fps'),
      width: _int(map, 'width'),
      height: _int(map, 'height'),
      boards: [for (final b in boards) SceneBoard.fromJson(_object(b, 'a board'))],
      throws: [for (final t in throws) SceneThrow.fromJson(_object(t, 'a throw'))],
      winner: (map['winner'] as num?)?.toInt(),
    );
  }

  /// Player [player]'s throw, or null if they didn't throw.
  SceneThrow? throwOf(int player) => throws.where((t) => t.player == player).firstOrNull;
}

/// One round of a round scene's answer key (`round_N.tfrm`).
class SceneRound {
  const SceneRound({required this.round, required this.part, required this.frames, required this.throws});

  /// From 1.
  final int round;

  /// Its part's file name without `.tfrm` (`round_1`).
  final String part;
  final int frames;

  /// Every knife thrown in the round, in the order they reach the boards.
  final List<RoundThrow> throws;

  /// [player]'s knives, in order.
  List<RoundThrow> throwsOf(int player) => [for (final t in throws) if (t.player == player) t];

  factory SceneRound.fromJson(Map<String, Object?> json) {
    final throws = json['throws'];
    if (throws is! List) throw const FormatException('a round has no "throws"');
    return SceneRound(
      round: _int(json, 'round'),
      part: _string(json, 'part'),
      frames: _int(json, 'frames'),
      throws: [for (final t in throws) RoundThrow.fromJson(_object(t, 'a throw'))],
    );
  }
}

/// One knife of a round in the answer key.
class RoundThrow {
  const RoundThrow({
    required this.player,
    required this.board,
    required this.at,
    required this.stuck,
    required this.score,
    this.entry,
  });

  final int player;
  final int board;

  /// From the round part's first frame to the knife reaching the board.
  final Duration at;

  /// False for a bounce-out.
  final bool stuck;

  /// 5 to 1 (the higher-ring rule); 0 for a bounce-out.
  final int score;

  /// Where the blade went in, in picture pixels (for a bounce-out, where it
  /// hit). An answer, never given to the app's throw detection.
  final (double, double)? entry;

  factory RoundThrow.fromJson(Map<String, Object?> json) => RoundThrow(
        player: _int(json, 'player'),
        board: (json['board'] as num?)?.toInt() ?? 0,
        at: Duration(milliseconds: _int(json, 'atMs')),
        stuck: json['stuck'] as bool? ?? true,
        score: (json['score'] as num?)?.toInt() ?? 0,
        entry: json['entry'] == null ? null : _pair(json, 'entry'),
      );
}

/// A board's outer ring as an ellipse in picture pixels (an answer, never
/// given to the app's board finding).
class SceneBoard {
  const SceneBoard({required this.player, required this.centre, required this.outerRadii, required this.angleDeg});

  final int player;
  final (double, double) centre;

  /// The outer ring's half-widths (x, y) before turning by [angleDeg].
  final (double, double) outerRadii;
  final double angleDeg;

  factory SceneBoard.fromJson(Map<String, Object?> json) => SceneBoard(
        player: _int(json, 'player'),
        centre: _pair(json, 'centre'),
        outerRadii: _pair(json, 'outerRadii'),
        angleDeg: (json['angleDeg'] as num?)?.toDouble() ?? 0,
      );
}

/// One thrower's knife in the answer key.
class SceneThrow {
  const SceneThrow({required this.player, required this.stuckAt, required this.stuck, required this.score});

  final int player;

  /// From go (the first frame of `throwing.tfrm`) to the first frame the
  /// knife is in the board; for a bounce-out, when it hits.
  final Duration stuckAt;

  /// False for a bounce-out.
  final bool stuck;

  /// The ring it stuck in (0 for a bounce-out).
  final int score;

  factory SceneThrow.fromJson(Map<String, Object?> json) => SceneThrow(
        player: _int(json, 'player'),
        stuckAt: Duration(milliseconds: _int(json, 'stuckAtMs')),
        stuck: json['stuck'] as bool? ?? true,
        score: (json['score'] as num?)?.toInt() ?? 0,
      );
}

Map<String, Object?> _object(Object? json, String what) {
  if (json is! Map<String, Object?>) throw FormatException('$what is not a JSON object');
  return json;
}

void _checkVersion(Map<String, Object?> json, String what) {
  final v = json['version'];
  if (v != SimulationIndex.version) throw FormatException('$what: unsupported version $v');
}

String _string(Map<String, Object?> json, String key) {
  final v = json[key];
  if (v is! String) throw FormatException('"$key" is missing or not text');
  return v;
}

int _int(Map<String, Object?> json, String key) {
  final v = json[key];
  if (v is! num) throw FormatException('"$key" is missing or not a number');
  return v.toInt();
}

(double, double) _pair(Map<String, Object?> json, String key) {
  final v = json[key];
  if (v is! List || v.length != 2 || v[0] is! num || v[1] is! num) throw FormatException('"$key" is not two numbers');
  return ((v[0] as num).toDouble(), (v[1] as num).toDouble());
}
