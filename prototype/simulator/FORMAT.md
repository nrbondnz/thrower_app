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
