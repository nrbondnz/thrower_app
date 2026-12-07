# Shadow entry scenes (PROTOTYPE)

Made by `shadow_entry.py` for reset plan ticket 15's "Proposal": does the calibration knife, by showing where the shadow falls, help find where a stuck knife went in? Still pictures only, no motion. The simulator never reads the app's code; the app side (branch `prototype/shadow-entry`, `test/prototype/shadow_entry_test.dart`) reads these files.

## Folders

`out/shadow_entry/<framing>/<sun>/` (not committed; `python shadow_entry.py` makes them in about 4 minutes on 8 cores):

- `before.jpg`: the empty board.
- `calib.jpg`: a wide knife pushed straight into the bull (the calibration knife).
- `throws/NNN.jpg`: the board with one thrown knife stuck in it (the only difference from `before.jpg`).
- `key.json`: the answer key.

Framings:

- `full`: 480 × 480 crop of a 1920-wide frame (66° across), board 3.5 m from the throwing line. Ring 1 is ~300 px across, the log ~335 px. `appScale` 6: six crop px to one px of the app's 320-wide brightness frame.
- `small`: 240 × 240 crop of a 960-wide frame, the board ~150 px (the current Simulation scenes' size).

Suns (direction towards the sun; the phone side is −z):

- `left`, `right`: low, long shadows across the board.
- `upper-left`, `upper-right`: higher, medium shadows.
- `high`: nearly overhead, short shadows down the board.
- `overcast`: no sun, no shadow.

## key.json

- `width`, `height`: px.
- `appScale`: crop px per px of the app's brightness frame in that framing (the app side uses 1 for `small`).
- `sunDirection`: towards the sun (world: x right, y up, z towards the boards), null in overcast.
- `board`: `centre` and `outerRadii` (px) and `angleDeg` of ring 1's ellipse; `bull` (px).
- `calibration`: `file`, `entry` (px: the bull), `knife`.
- `throws`: one per thrown knife:
  - `index`, `file`
  - `ring` the throw was aimed at, `radiusFrac` (of ring 1's radius) and `angleDeg` (0 right of the bull, 90 above) of the entry
  - `pitchDeg` (+ handle up), `yawDeg` (+ handle right): the slant, 0 / ±15 / ±30 one at a time
  - `knife`: `wide` (26 mm blade, brown handle) or `slim` (16 mm, steel handle)
  - `score`: the truth, higher-ring rule on the blade's whole cut; `lineTouch`
  - `entry`: the cut's centre (px); `cut`: its two ends (px)

Per sun: 5 rings × 8 positions × 9 slants = 360 throws.
