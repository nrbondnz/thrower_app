import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../camera/recorded_camera.dart';
import '../camera/target_camera.dart';
import '../game/play_boards_watcher.dart';
import '../game/quick_draw_targets.dart';
import '../game/session_cues.dart';
import '../game/throw_watcher.dart';
import '../providers.dart';
import '../scoring/game_type.dart';
import '../scoring/match.dart';
import '../vision/ellipse.dart';
import '../vision/motion_detector.dart';
import '../vision/target_calibration.dart';
import '../vision/throw_classifier.dart';
import 'camera_view.dart';
import 'knife_calibration_panel.dart';
import 'light_check.dart';
import 'play_screen.dart';
import 'quick_draw_boards.dart';
import 'round_marks.dart';
import 'score_corrections.dart';
import 'theme/app_theme.dart';

/// Play for two players on two targets, throwing at the same time (Home →
/// Play → 2 players, 2 targets; players-and-targets story, Task 3).
///
/// 1. Tap the centre of Player 1's board, then Player 2's, then **Lock
///    boards** (as in Quick draw; [BoardChoosing]). The camera is at 1×, so
///    both boards are in the picture.
/// 2. Each board is watched on its own crop ([PlayBoardsWatcher]) and scores
///    for its own player only ([Match], [PlayMode.twoTargets]); its marks
///    show on it.
/// 3. The panel says when to collect: "Wait for Player 2" until both rounds
///    are complete, then "Collect your knives / Together, when no one is
///    throwing."; at the end, who won ([PlayersPanel]).
///
/// The boards are kept for the session ([playTargetsProvider]).
class TwoTargetPlayScreen extends ConsumerStatefulWidget {
  const TwoTargetPlayScreen({super.key});

  @override
  ConsumerState<TwoTargetPlayScreen> createState() => _TwoTargetPlayScreenState();
}

class _TwoTargetPlayScreenState extends ConsumerState<TwoTargetPlayScreen> with BoardChoosing implements CorrectionHost {
  PlayBoardsWatcher? _watcher;
  StreamSubscription<BoardThrowEvent>? _events;
  StreamSubscription<int>? _moves;
  TargetCamera? _camera;
  QuickDrawTargets? _watched;

  /// The camera last set to 1× (once per camera).
  TargetCamera? _unzoomed;

  /// Each board's marks for the round in progress, in player order.
  final _marks = [RoundMarks(), RoundMarks()];
  String? _message;

  // Throwing starts once the light is good (or Throw anyway) and the
  // calibration knife is done: story-checkpoint-calibration-knife.
  var _lightLetsDetect = false;
  var _knifeReady = false;

  /// The watcher is held (no throws counted yet).
  var _held = true;
  void _updateHeld() {
    final watcher = _watcher;
    if (watcher == null) return;
    final held = !(_lightLetsDetect && _knifeReady);
    final released = _held && !held;
    watcher.held = _held = held;
    // Throwing may start: a simulated scene's throwers start their rounds
    // (simulation-mode story, Task 7).
    if (released) ref.read(sessionCuesProvider).publish(SessionCue.play);
  }

  /// A new session: back to empty boards, and if throwing is allowed, it
  /// starts again (a simulated scene from its first round).
  void _cueNewSession() {
    final cues = ref.read(sessionCuesProvider)..publish(SessionCue.reset);
    if (_watcher != null && !_held) cues.publish(SessionCue.play);
  }

  @override
  void addBoard(TargetCalibration board) => ref.read(playTargetsProvider.notifier).add(board);

  void _ensureWatcher(TargetCamera camera, QuickDrawTargets targets) {
    if (identical(camera, _camera) && identical(targets, _watched)) return;
    _stopWatcher();
    _camera = camera;
    _watched = targets;
    // Held until the light check passes (LightCheck releases it).
    _lightLetsDetect = _knifeReady = false;
    _held = true;
    _watcher = PlayBoardsWatcher(camera, targets.boards)
      ..start()
      ..held = true;
    _events = _watcher!.events.listen(_onEvent);
    _moves = _watcher!.moves.listen(
      (board) => setState(() => _message = boardMovedMessage(ref.read(gameProvider).nameOf(board))),
    );
    // A Live test recording waits on its first frame until play starts.
    if (camera is RecordedCamera) WidgetsBinding.instance.addPostFrameCallback((_) => camera.restart());
  }

  void _stopWatcher() {
    _events?.cancel();
    _moves?.cancel();
    _moves = null;
    _watcher?.dispose();
    _events = null;
    _watcher = null;
    _watched = null;
  }

  void _onEvent(BoardThrowEvent e) {
    final board = e.board, event = e.event;
    final before = ref.read(gameProvider);
    final newRound = before.nextThrowStartsRound(board: board);
    ref.read(gameProvider.notifier).onEvent(event, e.calibration, board: board);
    final match = ref.read(gameProvider);
    setState(() {
      _marks[board].apply(event, slot: identical(match, before) ? null : match.lastThrowAt(board), newRound: newRound);
      if (event.outcome.kind != ThrowOutcomeKind.nothing) {
        _message = boardMessage(ref.read(gameProvider).nameOf(board), event);
      }
    });
  }

  void _newGame() {
    ref.read(gameProvider.notifier).newGame();
    _cueNewSession();
    setState(() {
      for (final m in _marks) {
        m.clear();
      }
      _message = null;
    });
  }

  @override
  void pauseWatching() => _watcher?.pause();

  @override
  void resumeWatching() => _watcher?.resume();

  @override
  void addedByHand(int board, ThrowSlot slot, {required bool newRound}) =>
      setState(() => _marks[board].addByHand(slot, newRound: newRound));

  /// Live test: play the recording again from the start, with a new game.
  void _replay(RecordedCamera camera) {
    _newGame();
    camera.restart();
  }

  /// Adjust boards (backlog #10): stop watching and unlock, keeping both
  /// boards to drag into place; the game's scores stay. Locking again starts
  /// watching afresh, as after choosing the boards.
  void _adjustBoards() {
    _stopWatcher();
    setState(() {
      for (final m in _marks) {
        m.clear();
      }
    });
    ref.read(playTargetsProvider.notifier).unlock();
  }

  /// Choose boards again: stop watching and forget the boards (the game's
  /// scores stay).
  void _chooseAgain() {
    _stopWatcher();
    setState(() {
      for (final m in _marks) {
        m.clear();
      }
    });
    ref.read(playTargetsProvider.notifier).clear();
    if (_camera case final RecordedCamera camera) camera.rewind();
  }

  Future<void> _finishGame() async {
    if (await confirmFinishGame(context) && mounted) ref.read(gameProvider.notifier).finishGame();
  }

  /// Mid-game, a stray tap shouldn't wipe the scores: ask first.
  Future<void> _confirmReset() async {
    // Dark like the screen: this State's context is above its CameraTheme.
    final reset = await showDialog<bool>(
      context: context,
      builder: (context) => CameraTheme(
        child: AlertDialog(
          title: const Text('Reset this game?'),
          content: const Text('Scores will be lost.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Reset')),
          ],
        ),
      ),
    );
    if (reset == true && mounted) _newGame();
  }

  @override
  void dispose() {
    _stopWatcher();
    if (_camera case final RecordedCamera camera) camera.rewind();
    super.dispose();
  }

  // Always dark, whatever Setup → Appearance says (app-design story).
  @override
  Widget build(BuildContext context) => CameraTheme(child: _screen(context));

  Widget _screen(BuildContext context) {
    final targets = ref.watch(playTargetsProvider);
    final match = ref.watch(gameProvider);
    ref.listen(historySaveErrorProvider, (_, message) {
      if (message != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(key: Key('historySaveFailed'), content: Text("Couldn't save this game to History.")),
        );
      }
    });
    final camera = ref.watch(cameraProvider).value;
    // Both boards need the whole picture: a zoom kept from calibrating one
    // target would cut them off.
    if (camera != null && !identical(camera, _unzoomed)) {
      _unzoomed = camera;
      if (camera.zoom != 1) camera.setZoom(1);
    }
    if (!targets.locked) {
      _stopWatcher();
    } else if (camera != null) {
      _ensureWatcher(camera, targets);
    }
    final watcher = _watcher;
    final buttonStyle = OutlinedButton.styleFrom(foregroundColor: Colors.white);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Play'),
        actions: [
          if (!match.isOver)
            TextButton(
              key: const Key('finishGame'),
              onPressed: match.isEmpty ? null : _finishGame,
              child: const Text('Finish game'),
            ),
          TextButton(onPressed: match.isEmpty ? null : _confirmReset, child: const Text('Reset game')),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: CameraView(
                overlayBuilder: (context, camera) => Stack(
                  fit: StackFit.expand,
                  children: [
                    BoardsOverlay(
                      targets: targets,
                      onTap: targets.complete || searching ? null : (tap) => findBoardAt(camera, tap),
                      onAdjust: targets.complete && !targets.locked ? ref.read(playTargetsProvider.notifier).replace : null,
                    ),
                    if (watcher != null)
                      CustomPaint(
                        size: Size.infinite,
                        painter: BoardMarksPainter(
                          targets.boards,
                          _marks,
                          match: match,
                          offsets: [for (final c in watcher.crops) Point2(c.x.toDouble(), c.y.toDouble())],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Container(
              color: Colors.black,
              width: double.infinity,
              // At most 65% of the screen: the scores scroll past that, the
              // buttons stay in sight, and the camera keeps its room on a small
              // phone (traceability, 2026-10-23).
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.65),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      child: Column(
                children: [
                  if (!targets.locked) ...[
                    quickDrawLine(choosingInstruction(targets, locked: '')),
                    const SizedBox(height: 12),
                  ] else ...[
                    if (watcher != null) ...[
                      LightCheck(
                        light: watcher.light,
                        ranked: match.type == GameType.ranked,
                        onDetectingChanged: (detecting) {
                          _lightLetsDetect = detecting;
                          _updateHeld();
                        },
                      ),
                      const SizedBox(height: 8),
                      KnifeCalibrationPanel(
                        watcher: watcher,
                        light: watcher.light,
                        boards: targets.boards.length,
                        keeper: ref.read(knifeCalibrationKeeperProvider),
                        cues: ref.read(sessionCuesProvider),
                        boardsKey: watcher.boards,
                        atSessionBreak: match.isEmpty || match.isOver,
                        atRoundBreak: match.isEmpty || match.isOver || [for (var b = 0; b < targets.boards.length; b++) match.nextThrowStartsRound(board: b)].every((s) => s),
                        onReadyChanged: (ready) {
                          _knifeReady = ready;
                          _updateHeld();
                        },
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (watcher != null)
                      ListenableBuilder(
                        listenable: Listenable.merge(watcher.states),
                        builder: (context, _) => Text(
                          boardsStateText([for (final s in watcher.states) s.value], [
                            for (var p = 0; p < match.players.length; p++) match.nameOf(p),
                          ]),
                          key: const Key('boardsState'),
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ),
                    const SizedBox(height: 8),
                    PlayersPanel(match: match, message: _message),
                    const SizedBox(height: 8),
                    for (var p = 0; p < match.players.length; p++)
                      ScoreCorrections(host: this, player: p, board: p, label: rowLabel(match, p)),
                    AnswerKeyLines(match: match),
                  ],
                ],
                      ),
                    ),
                  ),
                  // The buttons, always in sight.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                  if (targets.locked) const RoundDoneButton(),
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      if (camera is RecordedCamera && targets.locked)
                        ValueListenableBuilder(
                          valueListenable: camera.playing,
                          builder: (context, playing, _) => OutlinedButton(
                            key: const Key('replayRecording'),
                            style: buttonStyle,
                            onPressed: () => _replay(camera),
                            child: Text(playing ? 'Restart the recording' : 'Recording finished: play again'),
                          ),
                        ),
                      if (targets.locked)
                        OutlinedButton(
                          key: const Key('playAdjustBoards'),
                          style: buttonStyle,
                          onPressed: _adjustBoards,
                          child: const Text('Adjust boards'),
                        ),
                      if (targets.boards.isNotEmpty)
                        OutlinedButton(
                          key: const Key('playChooseBoardsAgain'),
                          style: buttonStyle,
                          onPressed: _chooseAgain,
                          child: const Text('Choose boards again'),
                        ),
                      if (targets.complete && !targets.locked)
                        FilledButton(
                          key: const Key('playLockBoards'),
                          onPressed: ref.read(playTargetsProvider.notifier).lock,
                          child: const Text('Lock boards'),
                        ),
                      if (match.isOver) FilledButton(onPressed: _newGame, child: const Text('New game')),
                    ],
                  ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What Play says about a board's [event]: [eventMessage] with its [player]
/// (`Match.nameOf`), e.g. "Mark: Bounced off: 0."; null clears the last
/// message.
String? boardMessage(String player, ThrowEvent event) {
  if (event.outcome.kind == ThrowOutcomeKind.sceneChanged) {
    return 'The view changed (lights? camera moved?). Choose the boards again if the rings no longer line up.';
  }
  final message = eventMessage(event);
  return message == null ? null : '$player: $message';
}

/// What two-target Play says when the phone moved while someone was
/// changing a score: [player]'s board's picture shifted.
String boardMovedMessage(String player) =>
    "The phone may have moved ($player's board). If the rings no longer line up, "
    'choose the boards again when no one is throwing.';

/// Each board's watch state, short, by its player's [names]: "Mark: ready ·
/// Player 2: throw seen".
String boardsStateText(List<WatchState> states, List<String> names) => [
      for (final (i, s) in states.indexed)
        '${names[i]}: ${switch (s) {
          WatchState.watching => 'ready',
          WatchState.motion || WatchState.settling => 'throw seen',
          WatchState.blocked => 'someone at the board',
        }}',
    ].join(' · ');

/// Each board's round marks ([paintRoundMarks]) over the picture: the
/// knives' entry points are in each board's crop, so [offsets] (the crops'
/// top-left corners) place them in the picture.
class BoardMarksPainter extends CustomPainter {
  BoardMarksPainter(this.boards, this.marks, {required this.match, required this.offsets});

  final List<TargetCalibration> boards;
  final List<RoundMarks> marks;
  final Match match;
  final List<Point2> offsets;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < boards.length && i < marks.length && i < offsets.length; i++) {
      paintRoundMarks(canvas, marks[i], boards[i], match: match, scale: size.width / boards[i].imageWidth, offset: offsets[i]);
    }
  }

  @override
  bool shouldRepaint(BoardMarksPainter old) => true;
}
