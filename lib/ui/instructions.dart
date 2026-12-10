import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import '../scoring/game_session.dart';
import '../scoring/game_type.dart';
import '../scoring/match.dart';
import '../scoring/target_model.dart';

/// One heading and its points on the Instructions screen.
class InstructionSection {
  const InstructionSection(this.heading, this.points);

  final String heading;
  final List<String> points;
}

/// What the instructions are for: the real thing, or the paper test target
/// (an A4 printout, with pens in Blu Tack standing in for knives).
enum InstructionTarget { realBoard, paper }

/// What players are told about setting up and playing. **Update this when the
/// app's behaviour changes** (see Common Tasks → Update the In-App
/// Instructions). Rule numbers come from [rules] and [target], so they can't
/// drift from the code; button names must match the screens.
///
/// [testTools]: a test build, which has Live test (store-release hygiene,
/// 2026-10-23); its recordings are mentioned only then. [simulation]: a
/// test build with the simulated scenes (Setup → Camera → Simulation).
List<InstructionSection> instructionSections(GameSession rules, TargetModel target,
    {InstructionTarget kind = InstructionTarget.realBoard, bool testTools = false, bool simulation = false}) {
  final paper = kind == InstructionTarget.paper;
  final ringScores = [for (final r in target.rings) '${r.score}'];
  final lineRing = switch (target.lineTouchRule) {
    LineTouchRule.higher => 'higher',
    LineTouchRule.lower => 'lower',
  };
  final n = rules.throwsPerRound;
  // What a throw and a knife are on the paper target.
  final knife = paper ? 'pen' : 'knife';
  final knives = paper ? 'pens' : 'knives';
  return [
    InstructionSection('Setting up', [
      if (paper) ...[
        'Never throw anything at the paper target. A grey or silver pen pushed into Blu Tack stands in for a knife.',
        'Print the A4 target at 100% (actual size). The black bar at the bottom should measure 100 mm.',
        'Tape it flat to a wall or door at about chest height, where no lamp or window shines on it.',
        // Learned scoring story, camera-angle test (Nigel, 2026-12-11): A4 rings are 180 mm across against
        // 500 mm, so about 1 m here is a real board from the throwing line.
        'Put the phone somewhere stable, preferably on a tripod, about 1 m from the paper and a little to one side '
            '(no more than about 25°), at the height of the target. That is how the app sees a real board from the '
            'throwing line.',
      ] else ...[
        'The board should be about 75–85 cm across, with 5 painted rings in two alternating colours.',
        // Learned scoring story, camera-angle test (Nigel, 2026-12-11): the scorer is trained on views
        // from 3-4 m within 25 degrees; at 2 m and 45 degrees it fell from 97% to 69%.
        'Put the phone somewhere stable, preferably on a tripod, beside the thrower: level with or just behind the '
            'throwing line (about the same distance from the board as the thrower), about 1–1.5 m to one side, at '
            'about chest height. '
            'That is the view the app learned to score from.',
        'Put it on the side away from the throwing arm, out of reach of a backswing. If players throw with '
            'different arms, pick the side that is clear for both, or move it only when no one is throwing and '
            'calibrate again. It must be well out of the line of throw: never in front of the throwing line.',
        'For axes, or where lanes are side by side, keep it at least 1.5 m from the thrower and inside your own '
            'lane, never in the next lane, or as your venue says.',
        'Keep the tripod legs clear of where throwers step and follow through.',
      ],
      'The phone must not move during calibration or play: even a small knock shifts the picture and throws off '
          'the scores. If it does move, calibrate again.',
      'Hold it upright (portrait) with the whole target in the picture, as near the middle as you can: '
          'the app zooms in on the target, and can zoom closer when it is centred.',
      'Turn off auto-lock (screen timeout) while playing, so the screen stays on.',
      if (!paper) 'Even light helps. Avoid shadows moving across the board.',
      // Light-check story (Nigel and Mark, 2026-12-05).
      'Throw in daylight or a well-lit place: in poor light (at night, for example) the camera can miss throws '
          'or score them wrongly.',
    ]),
    const InstructionSection('Calibrating the target', [
      'Tap Calibrate target (on Play, or under Setup), then Find target. The camera zooms in on the target and the rings are outlined.',
      'If the outline is a little off, drag inside the rings to move it, or drag a white handle to reshape it. '
          'Only adjust when no one is throwing.',
      'If Find target cannot find the rings (for example, rings painted with gaps in them), or finds the wrong '
          'board, tap Tap the board, then tap the middle of your board in the picture. Only do this when no one '
          'is throwing.',
      'Tap Lock target when the outline matches the rings.',
      'Calibrate again (Re-calibrate) whenever the phone or the target moves.',
      'The light check: once the target is locked, Play shows Checking the light…, then Light: Good (green) '
          'and throwing starts. If it says Light: Too dark (or Glare, Flickering, Rings hard to see) in red, '
          'it says what to do; throwing starts once the light is good, or tap Throw anyway. Set up lights or '
          'shade the board only when no one is throwing.',
      'The light marker stays on screen while you throw. If it turns red, scores may be wrong until the light '
          'is good again.',
      // Calibration-knife story (Nigel, 2026-12-06).
      'The calibration knife: before throwing, Play and Quick draw ask for a knife in the bull of each board. When no one is '
          'throwing, push one of your knives into the bull and step back; when it says Got it, take it out and '
          "step back. The app learns how big a knife looks on your board in today's light, so slim knives that go "
          "in straight are not missed. Throwing starts once it's done; every session needs it.",
      'One calibration knife lasts an hour, across sessions, while the boards stay locked. When the hour is up, '
          'the session you are in finishes, and the next one waits for a new calibration knife. If the light changes '
          'a lot (the sun going in, dusk), throwing waits at the end of the round.',
      "If it can't see the knife, check the light and that the knife is in the bull, then Try again.",
    ]),
    InstructionSection('Playing a game', [
      'Tap Start throwing on Home (or Throw, then Rounds), choose how many players (and, for two, how many targets) and how many rounds '
          '(${GameLengthNotifier.choices.join(', ')}), then Start. '
          'A game is ${rules.maxRounds} rounds of $n throws for each player.',
      if (paper) ...[
        'A "throw" that sticks: press a pen in its Blu Tack onto the paper so it sticks out about 10 cm, then step '
            'out of the picture. The app waits for the target to settle, then shows the score in a yellow circle '
            'where the pen tip meets the paper.',
        'A bounce-out: wave a hand past the target without leaving anything, then step out of the picture.',
      ] else
        'Throw when the screen says Ready. The app waits for the board to settle, then shows the score in a '
            'yellow circle where the blade went in. A bounce-out shows a 0 beside the target.',
      'After $n throws the round is complete. Collect your $knives${paper ? '' : ' only when no one is throwing'}: '
          'the app sees someone at the target and starts the next round.',
      'If there is nothing to collect (three bounce-outs), or the app has not started the next round, tap Round done.',
      'Collecting early ends the round with fewer throws.',
      'After round ${rules.maxRounds} the game is over and shows your final total. Tap New game to play again.',
      'To stop sooner, tap Finish game (it asks first): the game ends with the rounds played so far, '
          'including a round in progress, and is kept in History.',
      // Named-players story (Nigel, 2026-10-19).
      'Before Start you can type each player\'s name (up to $maxNameLength letters); leave it blank for '
          '"Player 1" or "Player 2". The screens and History use the names, and Quick draw uses the same ones.',
      'The last names used are kept on this phone and filled in next time. They are sent nowhere, unless you '
          'sign in (see Your account).',
    ]),
    // Players-and-targets story (Nigel, 2026-10-16).
    InstructionSection('Two players on one target', [
      'Choose 2 players and 1 target. You take turns: Player 1 throws $n, the $knives are collected, then Player 2 '
          'throws $n. Player 1 starts every round.',
      'The screen says whose turn it is in large type. After $n throws it says to collect your $knives'
          '${paper ? '' : ' when no one is throwing'}, and then whose turn is next.',
      'Throw only on your turn, once the other player has collected their $knives and stepped back. '
          'Collecting early ends your turn with fewer throws.',
      'The game ends when both players have played round ${rules.maxRounds}. The higher total wins; '
          'equal totals are a draw.',
      'If you tap Finish game, the winner is decided on the rounds you have both played. '
          'A round only one of you has played is shown, but not counted.',
    ]),
    // Players-and-targets story, Task 3. The safety points are Quick draw's
    // (two people throwing at once; Review Agent §7).
    InstructionSection('Two players on two targets', [
      if (paper)
        'Two targets is for two real boards side by side. It is not played on the paper target.'
      else ...[
        'Choose 2 players and 2 targets: a board each, side by side, both throwing at the same time.',
        'Put the phone on its stand behind the throwers, where it sees both boards: out of both lines of throw, '
            'not between the lanes, and out of reach of a backswing.',
        "Before anyone throws, tap the centre of Player 1's board, then Player 2's, then Lock boards.",
        'If an outline doesn\'t fit its rings, drag it into place (inside to move it, a white handle to turn or '
            'stretch it), or tap Choose boards again.',
        // Adjust boards (backlog #10, 2026-10-19).
        'If a board or the phone is knocked during a game, tap Adjust boards when no one is throwing, drag the '
            'outline back, then Lock boards. Watching stops until you lock again; the scores stay.',
        'Each board scores for its own player. Use separate lanes, each thrower at their own line, '
            "under your venue's rules for throwing side by side.",
        'If you finish your round first, wait: the screen says to wait for the other player. '
            'Collect your knives together, when you have both finished and no one is throwing.',
        'The game ends when both players have played round ${rules.maxRounds}. The higher total wins; '
            'equal totals are a draw.',
      ],
    ]),
    InstructionSection('Scoring', [
      'Rings score ${ringScores.first} for the centre, then ${ringScores.sublist(1, ringScores.length - 1).join(', ')}, '
          'and ${ringScores.last} for the outer ring. Outside the rings scores 0.',
      'A $knife touching the line between two rings scores the $lineRing ring.',
      'A bounce-out or a miss scores 0. A $knife that sticks and then falls out before it is collected scores 0.',
      'If the app saw a $knife stick but not where it went in, the throw shows "?" and scores 0.',
      "This is KATTA scoring (the UK's Knife Axe and Tomahawk Throwing Association), the same as on the European "
          'and IKTHOF competition targets.',
    ]),
    // Score corrections story (Nigel, 2026-10-17). Going to the phone mid-game:
    // Review Agent §7.
    InstructionSection('Changing a score', [
      'Each throw of the round shows as a score under the picture. If a score is wrong, tap it and choose the right '
          'one, 0 to 5. A changed score shows in light blue with ✎, on the picture too.',
      'A $knife that misses the ${paper ? 'paper' : 'board'} altogether is usually not seen. Tap the next empty '
          'slot (–) and choose 0. If a $knife stuck and the app missed it, choose its score instead.',
      'For an earlier round, tap Rounds, then the round.',
      'Go to the phone only when no one is throwing, and tap lightly: a knock moves the picture. '
          'While a score is open nothing is watched, so nothing thrown then is scored.',
      'If the app says the phone may have moved, check the green rings still line up with the board. If not, '
          'calibrate again (on two targets, choose the boards again).',
    ]),
    InstructionSection('Precision and Three targets', [
      'Two more games, chosen under Which game? when you tap Start throwing. For now they are scored by hand: the camera '
          'is not used.',
      'Precision: 7 rounds of 3 knives, each round from its own distance: '
          '${precisionDistances.map((d) => '$d').join(', ')} m. The screen shows the distance for the next knife.',
      'Three targets: three boards side by side. Each round, throw one knife at each target, 1, 2 then 3. '
          'Choose 3, 5 or 7 rounds.',
      'With two players, take turns: Player 1 throws 3 knives and collects them, then Player 2.',
      'After each knife, tap its score on the score pad: 5 to 1, or Miss. Tap a score in a round to change it.',
      'Only go to the phone to score when no one is throwing, or have someone who is not throwing keep score. '
          'Never stand in the lane to use the phone.',
      'The highest total wins. Finish game ends it early, and every game is kept in History.',
    ]),
    // Game Center scores story (Nigel, 2026-10-22): strict mode, full games only.
    const InstructionSection('Ranked games', [
      'Ranked: 5 × 3 at 3 m is a game whose score can go on the leaderboard: 5 rounds of 3 knives from 3 m, '
          'one player, scored by the camera. Choose it under Which game? and confirm you are throwing from 3 m, '
          'measured from the board to the throwing line.',
      'After 3 knives the next round starts by itself; collect your knives before throwing again.',
      'Ranked needs good light: there is no Throw anyway, and if the light turns poor (Light: … · paused), '
          'throws are not scored until it is good again.',
      'Strict mode: a score can only be changed to 0, to mark a bounce-out, or a knife the camera missed added '
          "as 0. No score can be raised by hand, not even a knife the camera saw stick but couldn't place (?): "
          'it scores 0.',
      'Only a full game can be posted: 5 rounds, each with 3 knives. If a round was collected early, add the '
          'missing knives as 0 (tap the round). Finish game ends the game early, and it can no longer be posted.',
      'On an iPhone, a full ranked game ends with Post score and View leaderboard. Posting needs you signed in to '
          'Game Center (in the iPhone\'s Settings). Your total goes on the leaderboard under your Game Center '
          'nickname, for everyone to see; the leaderboard starts again each week. Once posted, the game\'s scores '
          'can no longer be changed. Not on Android yet, and not on a Live test recording.',
      // Posting-from-history story (Nigel, 2026-10-23).
      'A normal Scoring game of 5 rounds of 3, one player, can be posted too, if no score was changed or added '
          'by hand. Post score then asks you to tick that you threw from 3 m.',
      "A game you didn't post at the end can be posted later from History, in the same leaderboard week: open "
          'it and tap Post score. Each game in History says Can be posted, Posted or Cannot be posted (open it '
          'to see why).',
      'Tap Leaderboards at the bottom of the screen to see the 3 m knives · 3 × 5 leaderboard.',
    ]),
    const InstructionSection('Resetting', [
      'Reset game (top right of Play) starts the game over. It asks first, because the scores are lost.',
    ]),
    // Game-history story (Nigel, 2026-10-16).
    const InstructionSection('History', [
      'Each game of Play is kept when it finishes. Tap History at the bottom of the screen to see them, newest '
          'first, with your stats (knives thrown, points per knife, 5s, hit rate, best scores), and tap a game to see every round. Games played on a Live test recording are marked Live test.',
      'A game that is reset or left before it finishes is not kept.',
      'To remove a game, open it and tap the bin. To remove them all, tap Clear history (the bin at the top of History); it asks first.',
      'The history stays on this phone: the app sends it nowhere unless you sign in (see Your account). '
          'Deleting the app deletes the copy on this phone.',
    ]),
    // App user accounts story (2026-10-19): optional; backup; Delete account
    // (Apple 5.1.1(v)).
    const InstructionSection('Your account', [
      'An account is optional: everything works without one. Tap Setup, then Account, to create one '
          '(with your email) or sign in.',
      'While you are signed in, your History and player names are backed up to your account, and come back '
          'when you sign in on another phone. Backing up waits for a signal; your games are always kept on the '
          'phone first.',
      'To delete your account, open it and tap Delete account (it asks first). The account and its backup are '
          'deleted; the games and names on this phone stay.',
    ]),
    // Quick draw (story-checkpoint-quick-draw). The safety points come from the
    // Review Agent's Safety Report on it (§7, two people throwing at once).
    InstructionSection('Quick draw', [
      if (paper)
        'Quick draw is for two real boards and two throwers. It is not played on the paper target.'
      else ...[
        'A duel: two throwers, one board each, side by side, throwing at the same time on "go". '
            'Tap Quick draw on Home.${testTools ? ' (Setup, then Live test, then Quick draw, plays a recording of a '
                'real duel.)' : ''}',
        'Put the phone on its stand behind the throwers, where it sees both boards: out of both lines of throw, '
            'not between the lanes, and out of reach of a backswing (at least 3 m back for axes, or as your venue says).',
        "On the screen, tap the centre (the bull) of Player 1's board, then Player 2's, then Lock boards.",
        'If an outline doesn\'t fit its rings, drag it into place (inside to move it, a white handle to turn or '
            'stretch it), or tap Choose boards again.',
        'Between rounds, Adjust boards unlocks them to fix an outline (only when no one is throwing); the match '
            'carries on.',
        // Drawn boards (story-checkpoint-quick-draw-areas, Mark 2026-10-21).
        "Or tap Draw round the boards first, and draw a finger round the edge of Player 1's board, then Player "
            "2's, on the screen (never at the boards; only when no one is throwing). Any knife that sticks inside "
            'counts, rings or not: only the time decides, so on the same frame the round is drawn. Use it for '
            'boards without rings the app can find. A round board stays round; draw round a square or rectangular '
            'board along its edges and it gets four corners, which you can drag into place.',
        'Choose and lock the boards before anyone throws. Tap Names to change the throwers\' names (the same '
            'names as Play).',
        'Once the boards are locked, the light is checked, then the calibration knife: when no one is throwing, '
            'push a knife into the bull of each board and step back; when it says Got them, take them out and step '
            "back. Start can be tapped once it's done, the light says Light: Good (or after Throw anyway), and "
            'everyone is back behind their lines.',
        'A third person, the starter, standing behind the throwers, taps Start. Throwers do not start their own '
            'duel: be at your line, ready, before Start is tapped.',
        'Five beeps, a light coming on with each, then a pause that changes every time, then the long beep: '
            'that is go. Check the beeps can be heard at the throwing lines.',
        'A match is three rounds. In each round the first knife to stick wins. A bounce-out loses, and so does a '
            'knife before go (a false start). If both stick on the same frame, the higher score wins; the same score '
            'is a drawn round. Times are measured from go to the knife reaching the board.',
        'All three rounds are thrown, even when one thrower has already won two. Whoever wins more rounds wins the '
            'match. If it is level after three, extra rounds are thrown, one at a time, until one is won.',
        'To end a match early, the starter taps Finish match: it ends on the rounds won so far, and level is a draw.',
        "Each round's result shows in large type with a chime, a moment after the throws, with the match so far: "
            'read it from where you stand. No one needs to go to the phone during a round.',
        'Between rounds, collect your knives together; then the starter taps Next round. The boards stay locked.',
        "Quick draw is for experienced throwers only, under your venue's rules for throwing side by side. "
            'Use separate lanes, each thrower at their own line.',
        'Go only means start. It never means the lanes are clear, and neither do the chime and the result: '
            'no one goes forward until both throwers have finished and agree it is clear. Collect your knives together.',
        'Keep the phone out of both lines of throw and not between the lanes. Behind the throwers is fine.',
        'A bounce-out loses, so do not throw harder: speed comes from a clean release.',
        'After a false start, no one throws again until the knives are collected.',
        'Make sure everyone can hear the countdown.',
      ],
    ]),
    InstructionSection('Safety', [
      if (paper)
        'Nothing is ever thrown at the paper target: pens are placed by hand.'
      else ...[
        'Only go near the board, or the phone, when no one is throwing.',
        'The app cannot tell whether the lane is clear. "Someone is at the board" only means it saw movement there; '
            'it never means it is safe to approach.',
        'With two players, "Player 2\'s turn", "Wait for Player 2" and "Collect your knives" only follow the scores. '
            'They never mean the lane is clear: look before you go forward.',
        'Keep the phone and tripod out of the line of throw and out of reach of a backswing: with one board, '
            'beside the thrower and never in front of the throwing line; with two boards, behind the throwers and '
            'never between the lanes.',
        'Changing a score means going to the phone: only when no one is throwing, and with two targets only when '
            'both have finished. Leave the phone where it is; never move it closer to reach it.',
      ],
    ]),
    // Simulation (story-checkpoint-simulation-mode, Task 7): test builds only.
    if (simulation)
      const InstructionSection('Simulation (test builds)', [
        'Setup, then Camera, then Simulation: Quick draw and Play show simulated throwers on a list of scenes '
            'instead of the camera, for trying a session with no board. Nothing is thrown for real.',
        'Find and lock the boards on the screen as usual. The calibration knife and the throws are part of the '
            'scene: no one goes to a board. '
            'After each round of Play, the answer key says what the scene threw, with a tick if the app scored it the '
            'same, or a cross.',
        'Sessions played in Simulation are marked Simulation in History, left out of the stats, and never posted.',
      ]),
    const InstructionSection('Reporting problems', [
      'Take a screenshot, then send it with TestFlight\'s Share Beta Feedback. Say what you expected and what happened.',
    ]),
  ];
}

/// How to set up and play: for a real board (the default), or the paper test
/// target.
class InstructionsScreen extends ConsumerStatefulWidget {
  const InstructionsScreen({super.key});

  @override
  ConsumerState<InstructionsScreen> createState() => _InstructionsScreenState();
}

class _InstructionsScreenState extends ConsumerState<InstructionsScreen> {
  var _kind = InstructionTarget.realBoard;

  @override
  Widget build(BuildContext context) {
    final sections = instructionSections(ref.watch(gameProvider).players.first, ref.watch(targetModelProvider),
        kind: _kind,
        // The Live test recording is mentioned only where it is (the beta flavor).
        testTools: ref.watch(testToolsProvider) && (ref.watch(liveRecordingsProvider).value ?? false),
        simulation: ref.watch(testToolsProvider) && ref.watch(simulationIndexProvider).value != null);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Instructions')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<InstructionTarget>(
              segments: const [
                ButtonSegment(value: InstructionTarget.realBoard, label: Text('Real board')),
                ButtonSegment(value: InstructionTarget.paper, label: Text('Paper target')),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.single),
            ),
            const SizedBox(height: 16),
            for (final section in sections) ...[
              Text(section.heading, style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              for (final point in section.points)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('•  '),
                      Expanded(child: Text(point, style: theme.textTheme.bodyMedium)),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
            ],
          ],
        ),
      ),
    );
  }
}
