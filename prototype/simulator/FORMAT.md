# PROTOTYPE: simulator ↔ app contract (draft v0)

> Throwaway prototype (branch `prototype/simulator`, 2026-12-06). It answers whether an
> **independent** simulator can produce footage of the supported setup that the app can be
> measured against. Nigel's rule: the simulator never references the app's code; the only
> thing the two share is this file format. The real spec is for the reset plan's
> simulation-spec ticket to settle.

The simulator writes two files per scene into `out/<scene>/`:

- `recording.tfrm`: the frames the camera saw.
- `answer_key.json`: what really happened, from the scene's own declared geometry.

## `recording.tfrm`

The app's existing recording layout, restated here so the simulator can write it from this
page alone. All integers little-endian.

1. Bytes 0–3: ASCII `TFRM`.
2. u16 version = 1.
3. u16 width, u16 height (pixels).
4. u16 frames per second.
5. u32 frame count `n`.
6. `n + 1` × u32 offsets into the JPEG data that follows the offset table; offset `i` is where
   frame `i` starts, and the last offset equals the data's total length.
7. The JPEG frames, back to back (baseline JPEG, sRGB, 4:2:0 as phones save them).

Frame `i` is shown at time `i / fps` seconds.

## `answer_key.json` (v0)

Top level:

- `format`: `"thrower-sim-answer-key"`, `version`: 0.
- `scene`, `description`, `seed`.
- `recording`: `file`, `width`, `height`, `fps`, `frames`.
- `camera`: `position` and `lookAt` (metres; x right, y up, z towards the boards), `horizontalFovDegrees`.
- `light`: the declared light (`condition`, sun, ambient, lamp, flicker) and `exposureGain`
  (1 = bright day; higher = darker scene, more grain).
- `boards`: one entry per board, left to right.
- `events`: everything that happened, in time order.

Each board:

- `id` (`"left"`, `"right"`), `player` (1, 2).
- `scheme` (ring colours from 5 inwards to 1), `style` (`"solid"` or `"stencil"`), `shape`
  (`"round"` or `"square"`).
- `ringRadiiMetres`: outer edge of rings 5, 4, 3, 2, 1.
- `world`: `centre`, `normal`, `right`, `up` (metres, unit vectors).
- `image`: what the camera sees, projected by the simulator's own camera model:
  - `centre`: the bull's centre (pixels).
  - `ringEdges`: for each ring, 32 points on its outer edge (pixels).
  - `widthPx`: ring 1's width across in the picture.
  - `offStraightDegrees`: angle between the camera's line to the board and the board's normal.

Each event has `board` and `kind`:

- `stuck`: `round`, `throw`, `time` (knife arrives), `settled` (wobble over), `score`,
  `entryImage` (pixels, middle of the cut), `entryRingRadius` (normalised: 1 = ring 1's outer
  edge, measured at the cut's point nearest the bull), `lineTouch` (true if the cut crosses a
  ring line). The score follows the higher-ring rule (KATTA): the best ring any part of the
  cut touches; 0 if the cut is wholly outside ring 1. `knife` (optional): `slim` (a slim
  one-piece knife), `straight` (in within 4° of square to the board), `pitchDegrees`,
  `yawDegrees` (from square), `footprintPx` (roughly how many image pixels the stuck knife
  covers, before compression): for measuring the app on small footprints.
- `bounceOut`: `round`, `throw`, `time`, `settled`, `score` 0.
- `visit`: `round`, `time` (thrower leaves the line), `settled` (back at the line),
  `knivesRemoved`.

## Quick draw scenes for Simulation mode (2026-12-07)

`quickdraw.py` writes a second kind of output: the pre-rendered Quick draw scenes the app
bundles for Simulation mode (story `story-checkpoint-simulation-mode`, Task 3, on `main`). The
contract is `docs/thrower/stories/simulation-mode/Scene Format.md` on `main`; this is a short
restatement so the simulator can be read on its own.

- `index.json`: `version` 1 and `scenes`: `id`, `name`, `description`, `suns`.
- `<scene-id>/<sun>/`: scene ids `clear-winner`, `same-frame`, `bounce-out`; suns `morning`,
  `midday`, `afternoon`, `overcast`.
- In each folder, six `.tfrm` parts (the layout above), all the same size and frame rate, the
  camera fixed: `still` (loops), `knife_in`, `knife_held` (loops), `knife_out`, `throwing`
  (frame 0 is go), `end` (loops). Each part's last frame joins the next part's first without a
  jump (only grain changes), so the app can switch parts on cue.
- `scene.json` (version 1): `id`, `sun`, `fps`, `width`, `height`;
  - `boards`: `player` (0 left, 1 right), `centre`, `outerRadii` (major first), `angleDeg` (the
    first axis from the picture's x axis towards its y axis, i.e. clockwise on screen): ring 1's
    outer edge as an ellipse in picture pixels; `bull` (the bull's centre, not quite the
    ellipse's centre in perspective).
  - `throws`: `player`, `reactionMs` (go to the knife leaving the hand), `stuckAtMs` (go to the
    first frame the knife is in the board; for a bounce-out, the first frame it hits), `stuck`,
    `score`, `entry` (the cut in picture pixels), `knife`: `kind` (`slim` or `wide`), `widthMm`,
    `straight`.
  - `winner`: the player whose knife sticks first; null for the same frame.
  - `calibration`: per board, `player`, `placedAtMs` (in `knife_in`, the first frame the knife
    is fully in), `removedAtMs` (in `knife_out`, the first frame its tip is out of the wood),
    `knife` (the player's own knife in this scene).

What is rendered:

- **Mark's setup:** his stencilled rounds (`scheme="marks"`, `style="stencil"`, wear 0.35), 3.5 m
  from the line, 1.5 m apart, the phone at the line between the two throwers, upright. Field of
  view 42.6° across (a ~26 mm main camera, 16:9, the short side across). Ring 1 ~144 px across.
- **Suns:** morning (low, from the left, long shadows), midday (high, short shadows), afternoon
  (low, from the right), overcast (no sun, flat light, no shadows). Sensor gain declared per
  sun (1.0, overcast 1.3); exposure fixed per folder from the empty boards.
- **Calibration knife:** each player's own knife. A person stands just outside their board,
  mostly out of the picture: steps in, reaches the bull, pushes the knife in straight, lets go,
  steps out (`knife_in`); the same in reverse for `knife_out`.
- **Throwing:** the throwers stand at the line, out of the picture; the knives fly, stick,
  wobble and bounce as in `simulate.py` (its `Timeline`). Each scene has one slim knife
  (16 mm, in straight) and one wide one (26 mm, at an angle). Each knife arrives late in its
  frame's interval (under a quarter of a frame before it), so the frame before shows it well in
  flight and the frame it is in is clear-cut.
- **Size:** 540 × 960, 30 fps, JPEG quality 25, loops 8 frames: ~3.3 MB per folder, ~39 MB in
  all. The real Quick draw clip's 720 × 1280 at 60 fps would be roughly 4–5 times that (each
  frame ~2× the bytes, twice the frames): ~150–200 MB.

`quickdraw_report.py` reads only these files (as the app would) and checks them: each part's
size and rate against `scene.json`; the picture at each cut first changes on the frame
`stuckAtMs` names (a stuck knife still there at the end, a bounced one gone); the winner from
those frames; the calibration knives in the bulls in `knife_held` and gone after `knife_out`;
and every seam no bigger than the grain between two frames of a loop. It writes
`out/quickdraw/report.html` (contact sheets, an animation per scene and sun, close-ups of the
knives' arrival, the checks).

## Play round scenes for Simulation mode (2026-12-07)

`play.py` writes round scenes into the same folder (contract: `main`'s Scene Format.md → Round
scenes). Restated:

- `index.json` entries gain `kind`: `quickDraw` (missing means this), `solo`, `turns`,
  `twoBoards`. Scene ids `solo`, `turns`, `two-boards`; the same four suns.
- Parts: `still`, `knife_in`, `knife_held`, `knife_out` (one calibration knife per board),
  `round_1.tfrm` .. `round_N.tfrm`, `end` (loops). No `throwing`. Each round starts and ends on
  the empty board. `turns`: Player 1's three knives, collected, then Player 2's, in one part.
- Cue `play`: from `still`, `round_1` at once, then `still` loops for the app's round gap, then
  `round_2`, .. the last, then `end` loops; `reset` goes back to `still` and round 1.
- `scene.json` (version 1): `id`, `kind`, `sun`, `fps`, `width`, `height`, `players`,
  `throwsPerRound`, `boards` (as Quick draw), `calibration` (plus `board`), and `rounds`: `round`,
  `part`, `frames`, `throws` in arrival order (`player`, `board`, `atMs` from the part's first
  frame to the first frame the knife is in, or hits for a bounce-out; `stuck`, `score`, `entry`,
  `knife`), `collections` (`player`, `board`, `startedAtMs`, `lastKnifeOutAtMs`, `collectedAtMs`:
  from then on the board is empty and the collector out of view), and `collectedAtMs` (the last).

What is rendered: 15 fps; one board 320 x 320 (the phone at the line 0.7 m left of the board's
centre line, 1.6 m across at the board, ring 1 ~144 px); two boards 540 x 540 (Quick draw's camera,
its middle band); JPEG q18; loops 6 frames. Knives ~1.5 s apart, a slim one in straight every
round, one bounce-out (round 2), laid out so no handle or shadow falls on another knife's cut in
any sun. Collectors step in beside their board from out of view (not down the lane from the line:
cheaper in frames), pull each knife (~0.5 s each) and step out (~2.3 s in all). 40.8 MB for 12
folders.
