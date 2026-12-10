import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'auth/auth_service.dart';
import 'camera/live_camera.dart';
import 'camera/recorded_camera.dart';
import 'camera/simulated_camera.dart';
import 'camera/simulated_scene.dart';
import 'camera/target_camera.dart';
import 'game/knife_calibration_keeper.dart';
import 'game/quick_draw_targets.dart';
import 'game/session_cues.dart';
import 'game/start_signal.dart';
import 'game/throw_watcher.dart';
import 'history/game_history.dart';
import 'history/game_record.dart';
import 'history/test_sessions.dart';
import 'history/synced_game_history.dart';
import 'leaderboard/leaderboard_service.dart';
import 'scoring/game_session.dart';
import 'scoring/game_type.dart';
import 'scoring/match.dart';
import 'scoring/target_model.dart';
import 'settings/appearance_store.dart';
import 'settings/player_names_store.dart';
import 'sound/signal_sounds.dart';
import 'vision/target_calibration.dart';
import 'vision/target_mapping.dart';
import 'vision/throw_classifier.dart';

/// Wiring for the app's layers. Tests override any of these with fakes.

final targetModelProvider = Provider<TargetModel>((ref) => TargetModel.katta());

/// Normalised radii of the ring boundaries inside the target (every ring's
/// outer edge except the outermost), which the ring finder looks for.
final ringBoundaryRadiiProvider = Provider<List<double>>((ref) {
  final rings = ref.watch(targetModelProvider).rings;
  return [for (final r in rings.take(rings.length - 1)) r.outerRadius];
});

/// Which recording the Live test is playing in place of the camera, or null
/// for the phone's own camera.
class RecordingChoiceNotifier extends Notifier<Recording?> {
  @override
  Recording? build() => null;

  void use(Recording? recording) => state = recording;
}

final recordingChoiceProvider = NotifierProvider<RecordingChoiceNotifier, Recording?>(RecordingChoiceNotifier.new);

/// The camera the screens watch the target through: the open back camera, or
/// the chosen Live test recording ([recordingChoiceProvider]). Released as
/// soon as nothing is watching it (e.g. the camera screen closes or the app
/// goes to the background). It reopens at the calibration's zoom, so a
/// target found zoomed in still lines up on the Play screen.
///
/// Never retried automatically: on Android a retry after "Don't allow" would
/// show the permission prompt again. The user retries from the error view.
///
/// In Simulation ([simulationOnProvider]) and with no Live test recording
/// chosen, Play's chosen round scene in its sun ([simulationPlayProvider])
/// instead, following the session's cues ([sessionCuesProvider]), as the
/// live Quick draw's camera does (simulation-mode story, Task 7).
final cameraProvider = FutureProvider.autoDispose<TargetCamera>(
  (ref) async {
    final recording = ref.watch(recordingChoiceProvider);
    final play = recording == null ? ref.watch(simulationPlayProvider) : null;
    if (play != null) {
      final camera = await SimulatedCamera.load(play.info, play.sun,
          read: ref.read(simulationFilesProvider), decoder: ref.read(simulationDecoderProvider));
      ref.onDispose(camera.dispose);
      ref.onDispose(followCues(ref.read(sessionCuesProvider), camera).cancel);
      return camera;
    }
    final TargetCamera camera = recording == null ? await LiveCamera.open() : await RecordedCamera.load(recording);
    ref.onDispose(camera.dispose);
    final zoom = ref.read(calibrationProvider)?.zoom ?? 1;
    if (zoom != 1) await camera.setZoom(zoom);
    return camera;
  },
  retry: (retryCount, error) => null,
);

/// Quick draw's camera: for now the Live test clip of both boards
/// ([quickDrawRecording]), separate from the single-target [cameraProvider].
/// Released when Quick draw closes.
final quickDrawCameraProvider = FutureProvider.autoDispose<RecordedCamera>(
  (ref) async {
    final camera = await RecordedCamera.load(quickDrawRecording);
    ref.onDispose(camera.dispose);
    return camera;
  },
  retry: (retryCount, error) => null,
);

/// Quick draw's boards, tapped in player order, then locked. Kept while
/// Quick draw is open; leaving it starts over.
class QuickDrawTargetsNotifier extends Notifier<QuickDrawTargets> {
  @override
  QuickDrawTargets build() => const QuickDrawTargets();

  /// The next player's board ([area]: drawn round by finger, timed only).
  /// Ignored once both are found.
  void add(TargetCalibration board, {bool area = false}) {
    if (state.complete) return;
    state = QuickDrawTargets(
      boards: [...state.boards, board],
      areas: {...state.areas, if (area) state.boards.length},
    );
  }

  /// "Choose boards again": forget the boards (and the lock).
  void clear() => state = const QuickDrawTargets();

  /// Player [index]'s board, adjusted by hand (backlog #10). Ignored once
  /// locked.
  void replace(int index, TargetCalibration board) {
    if (state.locked || index >= state.boards.length) return;
    state = QuickDrawTargets(boards: [...state.boards]..[index] = board, areas: state.areas);
  }

  /// "Adjust boards": unlock, keeping both boards, so they can be adjusted.
  void unlock() => state = QuickDrawTargets(boards: state.boards, areas: state.areas);

  void lock() {
    if (state.complete) state = QuickDrawTargets(boards: state.boards, locked: true, areas: state.areas);
  }
}

final quickDrawTargetsProvider =
    NotifierProvider.autoDispose<QuickDrawTargetsNotifier, QuickDrawTargets>(QuickDrawTargetsNotifier.new);

/// Two-target Play's boards, tapped Player 1 then Player 2 and locked, as in
/// Quick draw but kept for the session (like [calibrationProvider]), so
/// leaving Play and coming back keeps them. They belong to the camera they
/// were found with, so switching between the live camera and a recording
/// starts over.
class PlayTargetsNotifier extends QuickDrawTargetsNotifier {
  @override
  QuickDrawTargets build() {
    ref.watch(recordingChoiceProvider);
    ref.watch(simulationPlayProvider);
    return const QuickDrawTargets();
  }
}

final playTargetsProvider = NotifierProvider<PlayTargetsNotifier, QuickDrawTargets>(PlayTargetsNotifier.new);

/// How Quick draw's boards are chosen (Mark, 2026-10-21): false, **Tap the
/// boards** (found by their rings, scored); true, **Draw round the boards**
/// (a finger drawn round each, timed only). Kept for the session.
class BoardsDrawnNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void choose(bool drawn) => state = drawn;
}

final boardsDrawnProvider = NotifierProvider<BoardsDrawnNotifier, bool>(BoardsDrawnNotifier.new);

/// Whether Quick draw checks the light before Start (light-check story):
/// always in the app; tests whose recordings have no real board turn it off.
final quickDrawLightCheckProvider = Provider<bool>((ref) => true);

/// The picture size a board drawn round by finger is in; tests replace it.
final pictureSizerProvider = Provider<PictureSizer>((ref) => uprightPictureSize);

/// Finds the board at a tap; tests replace it.
final tapLocatorProvider = Provider<TapLocator>(
  (ref) => (camera, tap) => locateAtTap(camera, tap, ref.read(ringBoundaryRadiiProvider)),
);

/// The live Quick draw's camera: the phone's back camera, its own (not
/// [cameraProvider], which Calibrate and Play share with the Live test's
/// recordings), asking for **60 fps**. Released when Quick draw closes.
/// Never retried automatically (see [cameraProvider]).
///
/// In Simulation ([simulationOnProvider]), the chosen scene
/// ([simulationSceneProvider]) in the next sun position ([sunTurnsProvider])
/// instead, following the session's cues ([sessionCuesProvider]).
final liveQuickDrawCameraProvider = FutureProvider.autoDispose<TargetCamera>(
  (ref) async {
    if (ref.watch(simulationOnProvider)) {
      final index = ref.read(simulationIndexProvider).value!;
      final info = ref.read(simulationSceneProvider) ??
          index.scenes.firstWhere((s) => s.kind == SimulationKind.quickDraw);
      final camera = await SimulatedCamera.load(info, ref.read(sunTurnsProvider).take(info.suns),
          read: ref.read(simulationFilesProvider), decoder: ref.read(simulationDecoderProvider));
      ref.onDispose(camera.dispose);
      ref.onDispose(followCues(ref.read(sessionCuesProvider), camera).cancel);
      return camera;
    }
    final camera = await LiveCamera.open(fps: 60);
    ref.onDispose(camera.dispose);
    return camera;
  },
  retry: (retryCount, error) => null,
);

/// The session's cues (calibration knife in and out, go, next round),
/// published by the screens and panels for whoever follows them
/// (simulation-mode story): today only a [SimulatedCamera], connected by
/// [followCues].
final sessionCuesProvider = Provider<SessionCues>((ref) {
  final cues = SessionCues();
  ref.onDispose(cues.dispose);
  return cues;
});

/// The answer key of the scene the live Quick draw is showing, or null on a
/// real camera (simulation-mode story, Task 5).
final quickDrawAnswerKeyProvider = Provider.autoDispose<SimulatedScene?>((ref) {
  final camera = ref.watch(liveQuickDrawCameraProvider).value;
  return camera is SimulatedCamera ? camera.scene : null;
});

/// The answer key of the round scene Play is showing, or null on a real
/// camera or a recording (simulation-mode story, Task 7).
final playAnswerKeyProvider = Provider.autoDispose<SimulatedScene?>((ref) {
  final camera = ref.watch(cameraProvider).value;
  return camera is SimulatedCamera ? camera.scene : null;
});

/// Plays [camera]'s scene parts on the session's cues, until cancelled.
StreamSubscription<SessionCue> followCues(SessionCues cues, SimulatedCamera camera) => cues.cues.listen((cue) {
      switch (cue) {
        case SessionCue.placeKnife:
          camera.placeKnife();
        case SessionCue.removeKnife:
          camera.removeKnife();
        case SessionCue.go:
          camera.go();
        case SessionCue.reset:
          camera.reset();
        case SessionCue.play:
          camera.play();
      }
    });

/// Setup's **Simulation / Real** (simulation-mode story): where the live
/// Quick draw's pictures come from in a test build.
enum CameraChoice { real, simulation }

/// Kept in memory: a new start of the app is Real again.
class CameraChoiceNotifier extends Notifier<CameraChoice> {
  @override
  CameraChoice build() => CameraChoice.real;

  void choose(CameraChoice choice) => state = choice;
}

final cameraChoiceProvider = NotifierProvider<CameraChoiceNotifier, CameraChoice>(CameraChoiceNotifier.new);

/// Reads the simulated scenes' files ([readSimulationAsset]); tests replace it.
final simulationFilesProvider = Provider<SceneFileReader>((ref) => readSimulationAsset);

/// Decodes the simulated scenes' frames ([decodeFrameNatively]); tests
/// replace it with the pure-Dart decoder.
final simulationDecoderProvider = Provider<FrameDecoder>((ref) => decodeFrameNatively);

/// The simulated scenes in this build (`assets/simulation/index.json`), or
/// null where there are none: the store flavor, or a build made before the
/// scenes were rendered. Simulation is offered only with them.
final simulationIndexProvider = FutureProvider<SimulationIndex?>((ref) async {
  try {
    return SimulationIndex.parse(utf8.decode(await ref.watch(simulationFilesProvider)('index.json')));
  } catch (_) {
    return null;
  }
});

/// Whether the live Quick draw shows a simulated scene: Simulation chosen in
/// Setup, in a test build ([testToolsProvider]) that has the scenes. A store
/// build is always Real.
final simulationOnProvider = Provider<bool>((ref) =>
    ref.watch(testToolsProvider) &&
    ref.watch(simulationIndexProvider).value != null &&
    ref.watch(cameraChoiceProvider) == CameraChoice.simulation);

/// The scene the live Quick draw plays in Simulation, chosen from the list
/// shown before it opens (`openLiveQuickDraw`).
class SimulationSceneNotifier extends Notifier<SimulationSceneInfo?> {
  @override
  SimulationSceneInfo? build() => null;

  void choose(SimulationSceneInfo scene) => state = scene;
}

final simulationSceneProvider =
    NotifierProvider<SimulationSceneNotifier, SimulationSceneInfo?>(SimulationSceneNotifier.new);

/// The round scene Play shows in Simulation, and its sun.
typedef SimulationPlay = ({SimulationSceneInfo info, String sun});

/// The round scene Play plays in Simulation (simulation-mode story, Task 7):
/// chosen from the list shown before Play opens (`openPlay`), each choice in
/// the next sun position ([sunTurnsProvider]). Choosing starts the
/// calibration and the game afresh (they watch this), so the sun stays the
/// same through one calibration. Null when Simulation is off; before a
/// choice (Setup → Calibrate), the first scene for one player.
class SimulationPlayNotifier extends Notifier<SimulationPlay?> {
  SimulationPlay? _chosen;

  @override
  SimulationPlay? build() {
    if (!ref.watch(simulationOnProvider)) return null;
    if (_chosen case final chosen?) return chosen;
    final solo = ref.read(simulationIndexProvider).value?.scenes.where((s) => s.kind == SimulationKind.solo).firstOrNull;
    return solo == null ? null : (info: solo, sun: solo.suns.first);
  }

  void choose(SimulationSceneInfo scene) => state = _chosen = (info: scene, sun: ref.read(sunTurnsProvider).take(scene.suns));
}

final simulationPlayProvider = NotifierProvider<SimulationPlayNotifier, SimulationPlay?>(SimulationPlayNotifier.new);

/// The sun positions, taken in turn: each simulated camera opened gets the
/// next. Quick draw's boards are found and locked afresh each time it opens,
/// so the sun stays the same through one calibration.
class SunTurns {
  var _turn = 0;

  String take(List<String> suns) => suns[_turn++ % suns.length];
}

final sunTurnsProvider = Provider<SunTurns>((ref) => SunTurns());

/// Quick draw's start-signal beeps and result chime; released with Quick draw.
final signalSoundsProvider = Provider.autoDispose<SignalSounds>((ref) {
  final sounds = AssetSignalSounds();
  ref.onDispose(sounds.dispose);
  return sounds;
});

/// A new start signal's timing, with a random pause; tests fix it.
final startScheduleProvider = Provider<StartSchedule Function()>((ref) {
  final random = math.Random();
  return () => StartSchedule.random(random);
});

/// The target calibration for this session: found, adjusted, then locked.
/// Not auto-disposed, so it survives leaving and returning to the screen.
/// It belongs to the camera it was made with, so switching between the live
/// camera and a recording starts over.
class CalibrationState {
  const CalibrationState(this.calibration, {this.locked = false, this.zoom = 1});

  final TargetCalibration calibration;
  final bool locked;

  /// The camera zoom the rings were found at; the camera must be at this
  /// zoom for them to line up ([cameraProvider] restores it).
  final double zoom;
}

class CalibrationNotifier extends Notifier<CalibrationState?> {
  @override
  CalibrationState? build() {
    ref.watch(recordingChoiceProvider);
    ref.watch(simulationPlayProvider);
    return null;
  }

  /// A new (unlocked) calibration, e.g. from "Find target", found with the
  /// camera at [zoom].
  void start(TargetCalibration calibration, {double zoom = 1}) => state = CalibrationState(calibration, zoom: zoom);

  /// A hand adjustment. Ignored once locked.
  void adjust(TargetCalibration calibration) {
    if (state case final s? when !s.locked) state = CalibrationState(calibration, zoom: s.zoom);
  }

  void lock() {
    if (state case final s?) state = CalibrationState(s.calibration, locked: true, zoom: s.zoom);
  }

  /// "Re-calibrate": keep the outline (and zoom) but allow changes again.
  void unlock() {
    if (state case final s?) state = CalibrationState(s.calibration, zoom: s.zoom);
  }
}

final calibrationProvider = NotifierProvider<CalibrationNotifier, CalibrationState?>(CalibrationNotifier.new);

/// How Play is played (the setup screen after Home → Play): one player, two
/// on one target, or two on two targets. Kept for the session, so the setup
/// screen offers the last choice again.
class PlayModeNotifier extends Notifier<PlayMode> {
  @override
  PlayMode build() => PlayMode.solo;

  void choose(PlayMode mode) => state = mode;
}

final playModeProvider = NotifierProvider<PlayModeNotifier, PlayMode>(PlayModeNotifier.new);

/// How many rounds a game of Play has (the setup screen; Nigel, 2026-10-16):
/// one of [choices], 9 unless chosen. Kept for the session, like
/// [playModeProvider].
class GameLengthNotifier extends Notifier<int> {
  /// Scoring's lengths; the other game types have their own
  /// ([GameType.roundChoices]).
  static List<int> get choices => GameType.scoring.roundChoices;

  @override
  int build() => const GameSession().maxRounds;

  void choose(int rounds) => state = rounds;
}

final gameLengthProvider = NotifierProvider<GameLengthNotifier, int>(GameLengthNotifier.new);

/// Which game Play plays (the setup screen; more-game-types story, Nigel
/// 2026-10-20): Scoring unless chosen. Kept for the session, like
/// [playModeProvider].
class GameTypeNotifier extends Notifier<GameType> {
  @override
  GameType build() => GameType.scoring;

  void choose(GameType type) => state = type;
}

final gameTypeProvider = NotifierProvider<GameTypeNotifier, GameType>(GameTypeNotifier.new);

/// Where the player names last used are kept (the app's support folder).
/// Where the Appearance setting is kept (app-design story, 2026-10-23).
final appearanceStoreProvider =
    Provider<AppearanceStore>((ref) => FileAppearanceStore(getApplicationSupportDirectory));

/// Setup → Appearance: Phone (the default), Light or Dark. Starts as Phone,
/// then takes the setting kept on the phone; each change is kept there (a
/// failure to keep it is ignored: it's a convenience).
class AppearanceNotifier extends Notifier<Appearance> {
  var _changed = false;

  @override
  Appearance build() {
    ref.read(appearanceStoreProvider).load().then((kept) {
      if (!_changed && ref.mounted) state = kept;
    });
    return Appearance.phone;
  }

  void choose(Appearance appearance) {
    _changed = true;
    state = appearance;
    ref.read(appearanceStoreProvider).save(appearance).ignore();
  }
}

final appearanceProvider = NotifierProvider<AppearanceNotifier, Appearance>(AppearanceNotifier.new);

final playerNamesStoreProvider =
    Provider<PlayerNamesStore>((ref) => FilePlayerNamesStore(getApplicationSupportDirectory));

/// The players' names, Player 1 first (null for none: "Player N"), for Play
/// and Quick draw (named-players story, Nigel 2026-10-19). Starts blank,
/// then takes the names kept on the phone; each change is kept there. A
/// failure to keep them is ignored: they're a convenience.
class PlayerNamesNotifier extends Notifier<List<String?>> {
  /// At most this many players have names (Play and Quick draw have 2).
  static const seats = 2;

  var _changed = false;

  @override
  List<String?> build() {
    ref.read(playerNamesStoreProvider).load().then((kept) {
      if (!_changed && ref.mounted) state = _fitted(kept);
    });
    return const [null, null];
  }

  /// Names the players [names] (each cleaned: blank is none) and keeps them,
  /// on the phone and, when someone is signed in, in their backup.
  void set(List<String?> names) {
    _changed = true;
    state = _fitted(names);
    ref.read(playerNamesStoreProvider).save(state).ignore();
    ref.read(backupProvider)?.names.save(state).ignore();
  }

  /// Signing in (accounts Task 4): the backup's names fill in a phone with
  /// none (a new phone); otherwise the phone's names are backed up.
  Future<void> syncWith(PlayerNamesStore backup) async {
    final backedUp = _fitted(await backup.load());
    if (state.every((n) => n == null) && backedUp.any((n) => n != null)) {
      _changed = true;
      state = backedUp;
      await ref.read(playerNamesStoreProvider).save(state);
    } else if (state.any((n) => n != null)) {
      await backup.save(state);
    }
  }

  static List<String?> _fitted(List<String?> names) =>
      List.unmodifiable([for (var i = 0; i < seats; i++) cleanName(names.elementAtOrNull(i))]);
}

final playerNamesProvider = NotifierProvider<PlayerNamesNotifier, List<String?>>(PlayerNamesNotifier.new);

/// The time now, for when a game finished; tests fix it.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The last calibration knife, kept for an hour across sessions on the same
/// locked boards (story-checkpoint-simulation-mode).
final knifeCalibrationKeeperProvider =
    Provider<KnifeCalibrationKeeper>((ref) => KnifeCalibrationKeeper(now: ref.watch(clockProvider)));

/// Why the last finished game couldn't be kept in the history, or null.
/// Play shows it; it's cleared by the next save that works.
class HistorySaveErrorNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? message) => state = message;
}

final historySaveErrorProvider = NotifierProvider<HistorySaveErrorNotifier, String?>(HistorySaveErrorNotifier.new);

/// This session's game of Play, for one or two players ([Match]), fed by
/// each board's [ThrowEvent]s. A game is kept in the history
/// ([gameHistoryProvider]) when it finishes: once, under the time it
/// finished, saved again under that time if a knife falling out afterwards
/// changes a score.
class GameNotifier extends Notifier<Match> {
  /// (board, knife id from that board's watcher) → (player, round, throw) it
  /// was recorded as, for knives still in a board.
  final _knives = <(int, int), (int, int, int)>{};

  /// When this game finished (null while it's on).
  DateTime? _finishedAt;

  /// Each knife last kept for this game, so an unchanged game isn't saved
  /// again (e.g. its knives being collected after the end).
  String? _kept;

  /// The score is being posted, or was ([ScorePostNotifier]): knives falling
  /// out no longer change it.
  var _final = false;

  /// Marks this game's score final (posting it), or not (the post failed).
  void markFinal(bool isFinal) => _final = isFinal;

  /// This game's score went on the leaderboard: kept as Posted in the
  /// history (posting-from-history story, 2026-10-23).
  var _posted = false;

  /// Keeps the finished game again, marked posted.
  void keepPosted() {
    _posted = true;
    if (state.isOver) _keep();
  }

  /// A new game whenever the camera (live camera ↔ a recording), the play
  /// mode, the game type or the game length changes (a length the type
  /// doesn't offer is its [GameType.defaultRounds]). Renaming the players renames this game
  /// without restarting it.
  @override
  Match build() {
    ref.watch(recordingChoiceProvider);
    ref.watch(simulationPlayProvider);
    final mode = ref.watch(playModeProvider);
    final type = ref.watch(gameTypeProvider);
    final length = ref.watch(gameLengthProvider);
    final rounds = type.roundChoices.contains(length) ? length : type.defaultRounds;
    ref.listen(playerNamesProvider, (_, names) => state = state.withNames(names));
    _knives.clear();
    _finishedAt = null;
    _kept = null;
    _final = false;
    _posted = false;
    // A ranked game is one player's, whatever mode was last chosen.
    final played = type == GameType.ranked ? PlayMode.solo : mode;
    return Match(played, rules: GameSession(maxRounds: rounds), names: ref.read(playerNamesProvider), type: type);
  }

  /// The same mode, type, length and names, from the start.
  void newGame() {
    _final = false;
    _posted = false;
    _knives.clear();
    _finishedAt = null;
    _kept = null;
    state = Match(state.mode, rules: GameSession(maxRounds: state.maxRounds), names: state.names, type: state.type);
  }

  /// Score corrections (Nigel, 2026-10-17): [player]'s throw [throwIndex]
  /// of round [roundIndex] now scores [score]. A game that's over is kept
  /// again with the new score.
  void setScore(int player, int roundIndex, int throwIndex, int score) =>
      _change(state.setScore(player, roundIndex, throwIndex, score));

  /// A throw the camera didn't see (0: a miss), as the next throw at
  /// [board]; it can end the game as a detected throw would.
  void addThrow(int score, {int board = 0}) {
    if (!state.takesThrowAt(board)) return;
    _change(state.byHand(score, board: board));
  }

  /// Round done ([Match.endRound]): the next round starts without the
  /// camera seeing the knives collected. The knives still on the board are
  /// remembered, so one falling out still scores 0.
  void endRound() => _change(state.endRound());

  /// A throw added to [player]'s earlier round [roundIndex], one collected
  /// early.
  void addToRound(int player, int roundIndex, int score) => _change(state.addToRound(player, roundIndex, score));

  void _change(Match next) {
    if (identical(next, state)) return;
    state = next;
    if (state.isOver) _keep();
  }

  /// Finish game: ends the match now, with the rounds played so far, and
  /// keeps it in the history. Nothing happens to a game that's over or has
  /// no throws.
  void finishGame() {
    if (state.isOver || state.isEmpty) return;
    state = state.finish();
    _keep();
  }

  /// Applies what [board]'s watcher saw (board 0 on one target).
  /// [calibration] maps a stuck knife's entry to the target, scored by
  /// [targetModelProvider].
  void onEvent(ThrowEvent event, TargetCalibration calibration, {int board = 0}) {
    // After the last round, new throws aren't recorded (or remembered as
    // knives, so one falling out can't zero a real throw).
    final kind = event.outcome.kind;
    if (!state.takesThrowAt(board) && (kind == ThrowOutcomeKind.stuck || kind == ThrowOutcomeKind.bounceOut)) return;
    // A posted score is final (Nigel, 2026-10-22): a knife falling out after
    // posting doesn't change the game, so Play matches the leaderboard.
    if (kind == ThrowOutcomeKind.fellOut && _final) return;
    final before = state;
    _apply(kind, event, calibration, board);
    if (state.isOver && !identical(state, before)) _keep();
  }

  void _apply(ThrowOutcomeKind kind, ThrowEvent event, TargetCalibration calibration, int board) {
    switch (kind) {
      case ThrowOutcomeKind.stuck:
        final entry = event.entry;
        final point = entry == null ? null : TargetMapping(calibration).toTarget(entry.point);
        final score = point == null ? 0 : ref.read(targetModelProvider).scoreAt(point);
        state = state.stuck(score, point, board: board);
        if (event.knifeId case final id?) {
          final player = state.playerAt(board);
          final rounds = state.players[player].rounds;
          _knives[(board, id)] = (player, rounds.length - 1, rounds.last.throws.length - 1);
        }
      case ThrowOutcomeKind.bounceOut:
        state = state.bounceOut(board: board);
      case ThrowOutcomeKind.fellOut:
        if (_knives.remove((board, event.knifeId)) case (final player, final round, final index)?) {
          state = state.fellOut(player, round, index);
        }
      case ThrowOutcomeKind.boardVisit:
        _forgetKnives(board);
        state = state.boardVisited(board: board);
      case ThrowOutcomeKind.sceneChanged:
        _forgetKnives(board);
      case ThrowOutcomeKind.nothing:
        break;
    }
  }

  void _forgetKnives(int board) => _knives.removeWhere((key, _) => key.$1 == board);

  /// Keeps the finished game in the history, with the Live test recording's
  /// name if it was played on one. A failure doesn't stop play: Play says
  /// so ([historySaveErrorProvider]).
  void _keep() {
    final at = _finishedAt ??= ref.read(clockProvider)();
    // A game scored by hand wasn't played on a recording, even if one is
    // chosen for Live test.
    final recording = state.type.handScored ? null : ref.read(recordingChoiceProvider)?.name;
    final simulation = state.type.handScored || recording != null ? null : ref.read(simulationPlayProvider);
    final record = GameRecord.fromMatch(state,
        at: at,
        recording: recording,
        simulation: simulation == null ? null : '${simulation.info.name} · ${simulation.sun}',
        posted: _posted);
    // Each knife, not just the round totals: a 0 added to a round collected
    // early changes the knives (and the stats) but no total. Posting
    // changes the record, not the knives; and so does a score set by hand
    // to the value it already had (the record is then changed by hand, so a
    // normal session can't be posted from History either).
    final kept = '${record.knives} ${record.posted} ${record.changedByHand}';
    if (kept == _kept) return;
    _kept = kept;
    final errors = ref.read(historySaveErrorProvider.notifier);
    ref.read(gameHistoryProvider).add(record).then(
          (_) {
            // The game may be gone by then (the app, or a test, closed).
            if (!ref.mounted) return;
            errors.set(null);
            // Home's last session and History's stats.
            ref.invalidate(keptGamesProvider);
          },
          onError: (Object e) {
            if (!ref.mounted) return;
            errors.set(e is GameHistoryException ? e.message : '$e');
          },
        );
  }
}

final gameProvider = NotifierProvider<GameNotifier, Match>(GameNotifier.new);

/// Where scores are posted (Game Center on the iPhone), or null when this
/// build can't post (Android: backlog #21): then Play shows no Post score.
/// `main` overrides it where posting is available.
final leaderboardServiceProvider = Provider<LeaderboardService?>((ref) => null);

/// How posting the current game's score went.
enum ScorePost {
  /// Not posted yet.
  ready,
  posting,
  posted,

  /// The player isn't signed in to Game Center.
  signedOut,

  /// It didn't go (no signal); it can be tried again.
  failed,
}

/// Posting the current game's score: once a game ([Match.postable]), never
/// twice, and never a game played on a Live test recording. Back to
/// [ScorePost.ready] when a new game starts; a post still going when the game
/// changes doesn't touch the new one.
class ScorePostNotifier extends Notifier<ScorePost> {
  @override
  ScorePost build() {
    ref.listen(gameProvider, (_, next) {
      if (next.isEmpty) state = ScorePost.ready;
    });
    return ScorePost.ready;
  }

  /// Whether the current game can be posted here: a [Match.postable] game,
  /// not on a recording or in Simulation, on a phone with a leaderboard.
  bool get canPost =>
      ref.read(leaderboardServiceProvider) != null &&
      ref.read(recordingChoiceProvider) == null &&
      ref.read(simulationPlayProvider) == null &&
      ref.read(gameProvider).postable;

  /// Posts the game's total to [Leaderboard.ranked3m], signing in to Game
  /// Center first if needed.
  Future<void> post() async {
    if (!canPost || state == ScorePost.posting || state == ScorePost.posted) return;
    final service = ref.read(leaderboardServiceProvider)!;
    final match = ref.read(gameProvider);
    // The answer belongs to this game only (New game may be tapped meanwhile).
    void settle(ScorePost result) {
      if (identical(ref.read(gameProvider), match)) state = result;
    }

    state = ScorePost.posting;
    final game = ref.read(gameProvider.notifier)..markFinal(true);
    try {
      if (!await service.signIn()) {
        settle(ScorePost.signedOut);
      } else {
        await service.submit(Leaderboard.ranked3m, match.players.single.total);
        settle(ScorePost.posted);
        if (identical(ref.read(gameProvider), match)) game.keepPosted();
      }
    } catch (_) {
      settle(ScorePost.failed);
    }
    // Not posted after all: the game goes on counting knives falling out.
    if (identical(ref.read(gameProvider), match) && state != ScorePost.posted) game.markFinal(false);
  }
}

final scorePostProvider = NotifierProvider<ScorePostNotifier, ScorePost>(ScorePostNotifier.new);

/// The finished games kept on the phone: a file in the app's own support
/// folder, backed up while someone is signed in ([SyncedGameHistory];
/// accounts Task 4). Tests override it with a temporary folder or a fake.
final gameHistoryProvider = Provider<GameHistory>(
  (ref) => SyncedGameHistory(FileGameHistory(getApplicationSupportDirectory), () => ref.read(backupProvider)?.games),
);

/// Whether Setup shows the test tools ([testToolsEnabled]: debug builds,
/// the beta flavor, and TestFlight builds made with `THROWER_TEST_TOOLS`).
/// Tests override it.
final testToolsProvider = Provider<bool>((ref) => testToolsEnabled);

/// Whether the Live test recordings are in this build: the beta flavor only
/// (`pubspec.yaml`: `assets/live/` for `flavors: [beta]`). Live test shows
/// only then, so a build made without the flavor (an iPhone build before
/// its Xcode schemes exist) can't offer recordings it hasn't got. Tests
/// override it.
final liveRecordingsProvider = FutureProvider<bool>((ref) async {
  try {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    return manifest.listAssets().any((a) => a.startsWith('assets/live/'));
  } catch (_) {
    return false;
  }
});

/// Whether this build has the learned scorer's check throws
/// (`assets/learned/`, the beta flavor; learned scoring story, Task 1).
final learnedCheckProvider = FutureProvider<bool>((ref) async {
  try {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    return manifest.listAssets().any((a) => a.startsWith('assets/learned/'));
  } catch (_) {
    return false;
  }
});

/// The sessions kept on the phone, newest first, for Home's last session
/// and History (app-design story). Read again when a session is kept, and
/// when Home or History is shown ([AppShell]).
final keptGamesProvider = FutureProvider<List<GameRecord>>((ref) => ref.watch(gameHistoryProvider).load());

/// The app's accounts (AWS Amplify, stage 2 of the Accounts Roadmap), or null
/// when this build isn't connected to a backend: the app then runs signed
/// out, as it always has. `main` overrides it once Amplify is configured
/// (`connectAccounts`).
final authServiceProvider = Provider<AuthService?>((ref) => null);

/// Who's signed in (null when no one is, or there are no accounts).
final signedInUserProvider = StreamProvider<AppUser?>((ref) async* {
  final auth = ref.watch(authServiceProvider);
  if (auth == null) {
    yield null;
    return;
  }
  yield auth.currentUser;
  yield* auth.authStateChanges();
});

/// A signed-in user's backup (accounts Task 4): their kept games and player
/// names on the backend.
typedef Backup = ({RemoteGameStore games, PlayerNamesStore names, Future<void> Function() erase});

/// Makes a user's [Backup] from their ID; null when the deployed backend has
/// no data API (or there are no accounts). `main` overrides it.
final backupFactoryProvider = Provider<Backup Function(String userId)?>((ref) => null);

/// The signed-in user's backup, or null when no one is signed in.
final backupProvider = Provider<Backup?>((ref) {
  final user = ref.watch(signedInUserProvider).value;
  final make = ref.watch(backupFactoryProvider);
  return user == null || make == null ? null : make(user.id);
});

/// How backing up went, for the Account screen.
sealed class BackupStatus {
  const BackupStatus();
}

/// Not signed in, or no backup in this build.
class BackupOff extends BackupStatus {
  const BackupOff();
}

class BackupRunning extends BackupStatus {
  const BackupRunning();
}

class BackupDone extends BackupStatus {
  const BackupDone(this.result);
  final SyncResult result;
}

/// It failed (no signal?): the games are safe on the phone; try again later.
class BackupFailed extends BackupStatus {
  const BackupFailed(this.message);
  final String message;
}

/// Backs up when someone signs in: merges the phone's games and names with
/// their backup ([SyncedGameHistory.sync], [PlayerNamesNotifier.syncWith]).
/// [backUpNow] does it again (the Account screen's button).
class BackupNotifier extends Notifier<BackupStatus> {
  @override
  BackupStatus build() {
    final backup = ref.watch(backupProvider);
    if (backup == null) return const BackupOff();
    Future.microtask(backUpNow);
    return const BackupRunning();
  }

  Future<void> backUpNow() async {
    final backup = ref.read(backupProvider);
    final history = ref.read(gameHistoryProvider);
    if (backup == null || history is! SyncedGameHistory) {
      state = const BackupOff();
      return;
    }
    state = const BackupRunning();
    try {
      await ref.read(playerNamesProvider.notifier).syncWith(backup.names);
      final result = await history.sync();
      if (ref.mounted) state = result == null ? const BackupOff() : BackupDone(result);
    } catch (e) {
      if (ref.mounted) state = BackupFailed('$e');
    }
  }
}

final backupStatusProvider = NotifierProvider<BackupNotifier, BackupStatus>(BackupNotifier.new);

/// Delete account (accounts Task 5; Apple 5.1.1(v), Google Play): erases the
/// user's backup (their games and names on the backend), then the account
/// itself, which signs them out. The phone's own History and names stay:
/// they were the user's before any account. Throws if either step fails (no
/// signal): the account is then still there to try again.
Future<void> deleteAccount(Ref ref) async {
  final auth = ref.read(authServiceProvider);
  if (auth == null) return;
  await ref.read(backupProvider)?.erase();
  await auth.deleteUser();
}

/// [deleteAccount], for widgets.
final deleteAccountProvider = Provider<Future<void> Function()>((ref) => () => deleteAccount(ref));
