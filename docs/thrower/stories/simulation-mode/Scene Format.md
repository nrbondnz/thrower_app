# Simulated Scene Format

The agreement between the PC simulator (`prototype/simulator`), which writes the scenes, and the app (`SimulatedCamera`), which plays them ([[story-checkpoint-simulation-mode]]). The two share no code, only this format.

## Where scenes live

- `assets/simulation/index.json`: the list of scenes, in the order shown.
- `assets/simulation/<scene-id>/<sun>/`: one folder per scene and sun position.
  - Scene ids: `clear-winner`, `same-frame`, `bounce-out` (Quick draw); `solo`, `turns`, `two-boards` (Play rounds, see [Round scenes](#round-scenes-task-7-2026-12-07)).
  - Sun positions: `morning`, `midday`, `afternoon`, `overcast`.

## index.json

```json
{
  "version": 1,
  "scenes": [
    { "id": "clear-winner", "kind": "quickDraw", "name": "Clear winner", "description": "Player 2 is clearly first, by 0.1 s", "suns": ["morning", "midday", "afternoon", "overcast"] },
    { "id": "solo", "kind": "solo", "name": "Play: one player", "description": "One board, one player: 3 rounds of 3 knives, a bounce-out in round 2", "suns": ["morning", "midday", "afternoon", "overcast"] }
  ]
}
```

- `kind` (added 2026-12-07): `quickDraw`, `solo`, `turns` or `twoBoards`. A scene without one is `quickDraw`. Quick draw lists only the `quickDraw` scenes; Play lists the kind that fits its setup (see [Round scenes](#round-scenes-task-7-2026-12-07)).

## Each scene and sun folder

Every part is a FramePack (`.tfrm`, the format the Live test recordings already use, read by `FramePack` in `lib/camera/frame_pack.dart`). Every part has the same size and frame rate, and the camera never moves.

- `still.tfrm`: the empty boards, no one in view. **Loops** until a cue.
- `knife_in.tfrm`: a hand pushes a knife into the bull of each board, then the person steps out of view. Then `knife_held.tfrm`.
- `knife_held.tfrm`: the boards with the calibration knives in, no one in view. **Loops** until a cue.
- `knife_out.tfrm`: a hand takes the knives out, then the person steps out of view. Then `still.tfrm`.
- `throwing.tfrm`: starts at the start signal ("go" is its first frame). Both throwers throw. Then `end.tfrm`.
- `end.tfrm`: the boards after the throws, no one in view. **Loops**.
- `scene.json`: the answer key.

## The cues

- `placeKnife`: from `still`, play `knife_in`, then loop `knife_held`.
- `removeKnife`: from `knife_held`, play `knife_out`, then loop `still`.
- `go`: play `throwing` from its first frame, then loop `end`.
- `reset`: back to looping `still` (Quick draw's next round).

A cue that arrives mid-part waits for the part to finish, except `go` and `reset`, which act at once.

The two knife cues don't start their part at once: `still` (or `knife_held`) keeps looping for a **walk-up delay** first (`SimulatedCamera.knifeWalkUp`, 1.5 s), the person walking to the board. Without it the app, which keeps the next still picture after the panel asks for the knife as the empty board, could keep one with the arm already in it, and never see the knife taken out afterwards (finding 5 of the reset plan's ticket 14). A knife cue that waited for a part to finish gets the delay from the moment that part ended. `go` and `reset` still act at once, and cancel a delayed knife cue.

For tests, `SimulatedCamera(everyFrame: true)` (also `SimulatedCamera.load(everyFrame: true)`) plays on the scene's own clock, one frame at a time, asking for the next frame only after the last was decoded, delivered and given a short real pause for the listeners (`framePause`, 4 ms). No frame is skipped, stamps are exactly the scene's moments, and a run repeats itself. The app never uses it.

## scene.json

The real `clear-winner/morning/scene.json`:

```json
{
  "version": 1,
  "id": "clear-winner",
  "sun": "morning",
  "fps": 30,
  "width": 540,
  "height": 960,
  "boards": [
    { "player": 0, "centre": [121.1, 480.4], "outerRadii": [71.9, 69.9], "angleDeg": -36.42, "bull": [121.2, 479.5] },
    { "player": 1, "centre": [417.9, 480.4], "outerRadii": [71.9, 69.9], "angleDeg": 36.42, "bull": [417.8, 479.5] }
  ],
  "throws": [
    { "player": 0, "reactionMs": 516, "stuckAtMs": 900, "stuck": true, "score": 3, "entry": [89.8, 497.2],
      "knife": { "kind": "wide", "widthMm": 26, "straight": false } },
    { "player": 1, "reactionMs": 416, "stuckAtMs": 800, "stuck": true, "score": 4, "entry": [428.0, 461.2],
      "knife": { "kind": "slim", "widthMm": 16, "straight": true } }
  ],
  "winner": 1,
  "calibration": [
    { "player": 0, "placedAtMs": 767, "removedAtMs": 800, "knife": { "kind": "wide", "widthMm": 26, "straight": true } },
    { "player": 1, "placedAtMs": 833, "removedAtMs": 867, "knife": { "kind": "slim", "widthMm": 16, "straight": true } }
  ]
}
```

- `boards`: each board's outer ring (ring 1's outer edge) as an ellipse in picture pixels (an answer, not given to the app's board finding).
  - `outerRadii`: the semi-axes, the major one first.
  - `angleDeg`: the first axis's direction, measured from the picture's x axis towards its y axis (clockwise on screen), as `Ellipse.angle` measures it. The boards look almost round, so the angle means little.
  - `bull`: the bull's centre, slightly off the ellipse's centre because of perspective.
- `throws`:
  - `reactionMs`: from go to the knife leaving the hand (the throwers' reaction times).
  - `stuckAtMs`: from the first frame of `throwing.tfrm` (go) to the first frame the knife is in the board. For a bounce-out, `stuck` is false, and `stuckAtMs` is the first frame it hits. Always a frame time.
  - `entry`: the cut in picture pixels.
  - `knife`: `kind` (`slim` or `wide`), `widthMm`, and `straight` (within 4° of square to the board).
- `winner`: the player whose knife sticks first; null for a draw (the same frame).
- `calibration`: one entry per board. The knife is that player's own knife in the scene.
  - `placedAtMs`: in `knife_in.tfrm`, the first frame the knife is fully in.
  - `removedAtMs`: in `knife_out.tfrm`, the first frame its tip is out of the wood.

## Size and frame rate (Task 3, 2026-12-07)

- **What the scenes use:** every part is **540 × 960 portrait at 30 fps**, JPEG quality 25. Loops are 8 frames. `knife_in` and `knife_out` are 46 frames (1.5 s) each, `throwing` 42 frames (1.4 s). That's 158 frames per scene and sun, about 3.0–3.4 MB, and **39.1 MB in all** (12 folders, the Quick draw scenes; the round scenes add about 41 MB, see Round scenes).
- **Why not 720 × 1280 at 60 fps** (the real Quick draw clip): each frame would be about twice the bytes and there would be twice the frames, so roughly 150–200 MB.
- **What 30 fps costs:** frames are 33 ms apart. Clear winner's 0.1 s gap is 3 frames.
- **Arrival timing:** each knife reaches the board less than a quarter of a frame before the frame that shows it. So the frame before always shows it well in flight, about 25 cm out.
- **Board size:** ring 1 is ~144 px across. The real clip's boards were ~163 px.

## Round scenes (Task 7, 2026-12-07)

Scenes for Play, in the same parts format. Written by `prototype/simulator/play.py` (branch `prototype/simulator`), checked by `play_report.py`.

### The kinds

- `solo` (scene id `solo`): one board, one player. For Play with 1 player.
- `turns` (scene id `turns`): one board, two players taking turns. For Play with 2 players on 1 target. Each round is Player 1's three knives, collected, then Player 2's three, collected, all in the one round part: the rules of `Match` for `PlayMode.sharedTarget` (Player 1 starts every round; the turn passes when the knives are collected).
- `twoBoards` (scene id `two-boards`): two boards, a player at each (player 0 the left board, player 1 the right), throwing at once. For two-target Play.

### Each scene and sun folder

- `still.tfrm`, `knife_in.tfrm`, `knife_held.tfrm`, `knife_out.tfrm`: as for Quick draw. One board has one calibration knife; two boards have one each.
- `round_1.tfrm` … `round_N.tfrm` (N is the number of entries in `rounds`; 3 now). Each starts on the empty board (the same picture as `still`). The round's knives arrive one at a time, about 1.5 s apart. Then each thrower steps in beside their board from out of view, pulls their knives out one by one, and steps out of view again. The part ends on the empty board, so it joins `still` (or `end`) without a jump. A knife that bounced out falls to the ground, below or out of the picture, and is gone once its collector reaches the board.
- `end.tfrm`: the empty board, no one in view. **Loops**.
- `scene.json`: the answer key.
- There is no `throwing.tfrm` in a round scene.

### The cues

- `placeKnife`, `removeKnife`: as for Quick draw.
- `play` (new): from `still`, play `round_1` at once. When it ends, loop `still` for the **round gap**, then play `round_2`, and so on to the last round, then loop `end`. All of this happens with no further cue.
  - The round gap is the app's choice (`SimulatedCamera.roundGap`; about 3 s, the throwers walking back to the line). The scenes need at least 0.5 s, for the board to settle.
  - A `play` while the rounds are playing, or while `end` loops, is ignored.
- `reset`: back to looping `still` at once (it cancels a round gap), with the round counter back to 1. The next `play` starts again at `round_1`.
- `go` doesn't apply to round scenes.

### scene.json for a round scene

A shortened example, from `solo/morning/scene.json` (round 1 only):

```json
{
  "version": 1,
  "id": "solo",
  "kind": "solo",
  "sun": "morning",
  "fps": 15,
  "width": 320,
  "height": 320,
  "players": 1,
  "throwsPerRound": 3,
  "boards": [
    {"player": 0, "centre": [158.1, 160.4], "outerRadii": [72.0, 70.1], "angleDeg": 57.55, "bull": [159.5, 159.5]}
  ],
  "calibration": [
    {"player": 0, "board": 0, "placedAtMs": 800, "removedAtMs": 800, "knife": {"kind": "wide", "widthMm": 26, "straight": true}}
  ],
  "rounds": [
    {
      "round": 1, "part": "round_1", "frames": 104,
      "throws": [
        {"player": 0, "board": 0, "atMs": 533, "stuck": true, "score": 3, "entry": [128.8, 177.2], "knife": {"kind": "wide", "widthMm": 26, "straight": false}},
        {"player": 0, "board": 0, "atMs": 2133, "stuck": true, "score": 5, "entry": [162.9, 153.4], "knife": {"kind": "slim", "widthMm": 16, "straight": true}},
        {"player": 0, "board": 0, "atMs": 3533, "stuck": true, "score": 2, "entry": [202.3, 184.8], "knife": {"kind": "wide", "widthMm": 26, "straight": false}}
      ],
      "collections": [
        {"player": 0, "board": 0, "startedAtMs": 4333, "lastKnifeOutAtMs": 6000, "collectedAtMs": 6667}
      ],
      "collectedAtMs": 6667
    }
  ]
}
```

- `kind`, `players` (1 or 2) and `throwsPerRound` (3, as `GameSession.throwsPerRound`).
- `boards`: as for Quick draw; `player` is the board's index (0 is the only board, or the left one).
- `calibration`: as for Quick draw, plus `board`. With one board there is one entry, the knife Player 1 places.
- `rounds`: in order. Each round has:
  - `round` (from 1), `part` (the file, without `.tfrm`) and `frames` (its length).
  - `throws`, in the order they arrive:
    - `player`: 0 or 1.
    - `board`: the board it's thrown at.
    - `atMs`: from the round part's first frame to the first frame the knife is in the board. For a bounce-out, `stuck` is false, `score` is 0, and `atMs` is the first frame it hits. Always a frame time.
    - `stuck`, `score` (5 to 1 by the higher-ring rule, 0 for a bounce-out), `entry` and `knife`: as for Quick draw's `throws`.
  - `collections`: one per collector (one per round for `solo`, two for `turns` and `twoBoards`), each with `player`, `board` and these times, all frame times from the round part's first frame:
    - `startedAtMs`: the collector starts stepping in. They are out of view at that moment, and in view a frame or two later.
    - `lastKnifeOutAtMs`: the last of their knives is out of the wood.
    - `collectedAtMs`: from this frame on, the board has none of their knives and the collector is out of view. It's the end of the step out in the model; the picture is usually empty a frame or two before.
  - `collectedAtMs`: the round's last collection.
- A round scene has no top-level `throws` or `winner`.

### What is rendered

- **Frame rate: 15 fps** for every part of a round scene, not 30. Play's `ThrowWatcher` looks at a frame at most every 60 ms (about 15 a second), so 30 fps would give it the same frames (every other one) at twice the bytes. Within a folder every part has the same rate; Quick draw folders are 30 fps and round folders 15, so the app takes the rate from the parts.
- **One board (`solo`, `turns`): 320 × 320.** The phone stands beside the lane, out of the line of throw: at the throwing line, 0.7 m to the left of the board's centre line, framing 1.6 m across at the board. Ring 1 is ~144 px across, as in the Quick draw scenes, and the board looks slightly oval (about 11° off square). Both throwers release from 0.3 m right of the centre line, out of the picture.
- **Two boards (`two-boards`): 540 × 540.** Quick draw's camera (Mark's setup, the phone between the throwers): the middle 540 rows of its 540 × 960 picture, so the boards are the same pixels without the hedge above and the grass below.
- **Boards and suns:** Mark's stencilled boards, 3.5 m from the line, and the four suns, as for Quick draw.
- **Knives:** in each round, at least one slim knife (16 mm) in straight, and a mix of rings. One bounce-out per scene, in round 2. The knives are laid out so that no knife's handle or shadow falls on another knife's cut in any sun (at midday the shadows fall a long way straight down).
- **Rhythm:** a player's knives are about 1.5 s apart (varied by up to 0.13 s), the first 0.5 s into the part. With two boards, Player 2's knives come 0.6 s after Player 1's. A collector starts stepping in 0.8 s after the last knife arrives, takes about 2.3 s (step in, about 0.5 s per knife, step out), and the part ends 0.25 s after. With turns, Player 2's first knife comes 0.9 s after Player 1's collector has gone.
- **Quality:** JPEG quality 18; loops are 6 frames (0.4 s).
- **Size: 40.8 MB for the 12 folders.** Per sun: `solo` about 1.8 MB (about 366 frames), `turns` about 3.4 MB (683 frames), `two-boards` 4.6–5.6 MB (410 frames). With the Quick draw scenes (39.1 MB), `assets/simulation` is about 80 MB.
