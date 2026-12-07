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

/// One scene in the index: shown in the scene list (name, description).
class SimulationSceneInfo {
  const SimulationSceneInfo({required this.id, required this.name, required this.description, required this.suns});

  /// The folder name, such as `clear-winner`.
  final String id;
  final String name;
  final String description;

  /// The sun positions it was rendered in (folder names, such as `morning`),
  /// taken in turn.
  final List<String> suns;

  factory SimulationSceneInfo.fromJson(Map<String, Object?> json) {
    final suns = json['suns'];
    if (suns is! List || suns.isEmpty) throw FormatException('Scene ${json['id']}: no sun positions');
    return SimulationSceneInfo(
      id: _string(json, 'id'),
      name: _string(json, 'name'),
      description: json['description'] as String? ?? '',
      suns: [for (final s in suns) s as String],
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
    required this.throws,
    required this.winner,
  });

  final String id;
  final String sun;
  final int fps;
  final int width;
  final int height;
  final List<SceneBoard> boards;
  final List<SceneThrow> throws;

  /// The player whose knife sticks first; null for a draw (the same frame).
  final int? winner;

  static const version = 1;

  static SimulatedScene parse(String json) {
    final map = _object(jsonDecode(json), 'scene.json');
    _checkVersion(map, 'scene.json');
    final boards = map['boards'], throws = map['throws'];
    if (boards is! List || throws is! List) throw const FormatException('scene.json: "boards" or "throws" missing');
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
