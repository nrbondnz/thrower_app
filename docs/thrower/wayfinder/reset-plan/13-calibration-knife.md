---
title: Does a calibration knife help tell knife from shadow?
type: wayfinder:prototype
status: open
assignee: Nigel + claude (this session)
blocked-by: [07-simulation-spec.md]
map: map.md
---

# Does a calibration knife help tell knife from shadow?

## Question

Today the app tells a knife from its shadow by colour alone: it keeps the new pixels that are grey (`GeometricEntryEstimator` in `lib/vision/entry_point.dart`), on the idea that a shadow keeps the board's own colour, just darker. On black rings or dark wood a shadow is grey too, and in flat light a slim knife leaves almost nothing new, so it's taken for a bounce-out (the simulator prototype: none of 15 slim knives found on Mark's boards in overcast light). Shadows change with the time of day and with the sun going in and out.

Nigel's idea (2026-12-06): a **calibration knife** pushed into the bull of each board at setup, so the app sees what steel and its shadow look like in today's light. Refined with Nigel: the thrower removes it before throwing (a knife left in the bull would be hit); the app asks for it again when the light changes a lot, and after one hour at most; Ranked requires it, normal sessions suggest it.

Prototype in the simulator, measured against the scoring bar in sun, overcast and dusk, with wider tilted and slim straight knives:

1. today's grey rule;
2. a brightness comparison (a shadow darkens the board's own colours evenly and keeps its grain; steel replaces them), with no change for the thrower;
3. the calibration knife (steel appearance and shadow direction, length and darkness learnt from it), with and without 2.

Decide: whether the calibration knife earns its extra setup (two knives, about 10 s, and again when the light changes), how the app asks for it again (the light check sees a change; one hour at most), and what the light check says when the calibration knife itself is hard to see.

The simulator stays independent: it only adds the "calibration knife placed, captured, removed" step to its scenes and answer key; the three methods are app-side code.

## Prototype results (2026-12-06)

Prototype on branch `prototype/simulator` (commit `0e9dcd0`, pushed): `lib/vision/knife_calibration.dart` and hooks in `ThrowTracker` / `classifyThrow` (prototype branch only); scenes `<name>_calib` in `prototype/simulator/scene.py` (the same throws, after a calibration knife step: placed in each bull, held 4 s, taken out). Each scene replayed twice with the true rings: the calibration measured but not used, then used.

**Why slim knives vanished:** not the change threshold but the smallest-knife size: 0.25% of the board (about 50 px at the analysis size). A slim knife going in straight is 20–50 px there; in sun its shadow pushes it over. (Lowering the recordings' threshold floor from 20 to the live camera's 12 found 7 of 15, only because more pixels passed.)

**What the calibration knife does:** tells the app how big a knife looks on this board today; the smallest knife becomes 40% of the calibration knife's size, never more than today's floor (so in sun, with the shadow, nothing changes).

Results, without → with the calibration:
- Overcast, Mark's boards, slim straight: found 2 → **15 of 15**; exact 2 → 12; bounce-outs right 2 → 3 of 3.
- Overcast, Mark's boards, wider tilted: found 5 → **10 of 10**; exact 4 → 8.
- Sun, 4 m, slim straight: 17 of 17 found, 14 exact, both.
- Dusk, black rings, slim straight: 17 of 17 found, 10 exact, both.
- Sun, 4 m, reference boards: 11 of 11 found, 5 exact, both.
- False throws: 0 everywhere, with and without.
- Night, flickering lamp: the calibration never finished (walk-ups there don't look like visits to the prototype), so the session reported nothing. The light check said Flickering throughout.

**Not done yet:** methods 2 (brightness comparison) and the shadow part of 3 (scoring: 49 of 70 exact with the calibration; scoring is the remaining gap, not detection). No twin yet: Mark's clips with the calibration step will check it on real footage.

## Second job: where the shadow falls (proposed by Nigel, 2026-12-07)

The calibration knife is in the bull, so the part of its shape beyond the bull is its shadow. Its direction and length would tell scoring which end of a thrown knife is shadow, fixing knives scored too high when their shadow points at the bull (Gap 3). Detail and how to measure it: [[15-play-simulation-findings]] → Proposal.
