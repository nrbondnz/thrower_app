---
title: What do the simulated Play rounds say about the vision gaps?
type: wayfinder:grilling
status: open
assignee:
blocked-by: [03-vision-gap-inventory.md, 05-simulator-fidelity-check.md]
map: map.md
---

# What do the simulated Play rounds say about the vision gaps?

## Question

The simulation-mode story's Task 7 ([[story-checkpoint-simulation-mode]], 2026-12-07) added 12 simulated Play round scenes with answer keys. There are three kinds, `solo`, `turns` and `two-boards`, each in 4 suns, with 3 rounds of 3 knives at 15 fps. Each board is ~144 px across. Replayed through Play's own detection (`test/game/simulated_play_test.dart`, every frame delivered), **none of the 12 matched its answer key**. Nigel (2026-12-07): vision findings are raised here rather than fixed in that story.

For each finding: which gap in the inventory does it join, or is it a new gap? And where does it come in the vision work's order? Together with [[14-quick-draw-simulation-findings]]. The tools, today's and the prototype's, are described one by one in [[Scoring Tools]].

## Findings (2026-12-07)

1. **The calibration knife isn't seen in 6 of 12.** The affected scenes are solo midday and afternoon, turns afternoon, and two-boards morning, midday and afternoon. The watcher stays at "push a knife in" while the scene shows the knife in the bull, so throwing never starts. The same solo scene in morning light measures it (238 px). Possibly the one-board framing, the sun's shadow, or the 15 fps scenes against the 400 ms check.
2. **Entries a ring out, with every throw seen.** In solo/morning every stuck knife and bounce-out is called correctly, but scores differ: round 1 key 3·5·2 scored 4·5·1; for example the key's ring-3 cut at (129,177) was placed at (152,174). The test's board ellipses score every key cut correctly, so this is `GeometricEntryEstimator`, as in finding 3 of ticket 14.
3. **Stuck knives taken for bounce-outs** in turns/midday (the knife measured only 129 px, contrast 19) and two-boards/overcast.
4. **Collections miscounted.** In turns/morning one collection is reported as two board visits, which passes the turn wrongly. In turns/overcast Player 1's collections aren't seen. In two-boards/overcast board 2's are never reported. So rounds don't complete (1 or 2 of 3).
5. **A bounce-out missed** in turns/overcast, round 2.
6. **A knife's shadow scored instead of the knife** (Nigel, on the Samsung, 2026-12-07). With the sun to the left of the board, a knife's shadow falls to the right. A knife in ring 3 or 4 on the left of the board throws its shadow towards the bull, and the throw scores 5 instead of 3. Cause, from the code: on a face-on board Play scores with `faceOnEntry` (`lib/vision/entry_point.dart`, called from `ThrowWatcher` when `isFaceOn`). It takes the new shape's pixels **nearest the bull** as the entry. The new shape includes the shadow, which is also "new". `GeometricEntryEstimator` keeps only the grey steel pixels to stop exactly this, but `faceOnEntry` doesn't. So any shadow pointing inwards moves the entry inwards, by up to the shadow's length. This probably explains the knives in finding 2 that scored too high (one scored too low, so it isn't the only cause). Finding 2 named `GeometricEntryEstimator`. The face-on path is the one Play uses on these scenes. It is Gap 3 in the inventory, "entry point and shadows" ([[03-vision-gap-inventory]]), where the dusk Live test showed the same thing: all 3 misses scored too high, for the same reason. The simulator now reproduces it, which Gap 3 needed. It needs scenes with the sun on each side of the board, and the knife in each ring on the side facing the sun.

## Proposal: the calibration knife tells us where the shadow falls (Nigel, 2026-12-07)

The calibration knife is known to be in the bull. So whatever new shape it makes beyond the bull is mostly its shadow (face on, the camera looks at about the bull, so the knife itself barely leans). From it the app can learn the **shadow's direction and length** for this board and this light. The sun is far away and the board is flat, so a thrown knife's shadow falls the same way, and is about as long, anywhere on that board. Scoring then knows which end of a thrown knife's shape is shadow and doesn't take it as the entry. Per board, per calibration, so it follows the sun (the hour's expiry and the light-change recalibration already exist).

- **What the calibration knife would measure:** the vector from the bull's centre to the far end of its new shape (or to its centroid), in board pixels. A very short vector means flat light (overcast) and no correction.
- **How a thrown knife would use it:** the entry isn't simply "the leftmost or rightmost point". In the case Nigel saw (knife on the left in ring 3, sun on the left), the handle leans left (away from the bull) and the shadow runs right: the two arms point opposite ways and the entry is between them. So, find the shadow's tip (the shape's furthest point in the shadow direction) and step back by the shadow's length from the calibration. Where the arms don't oppose, the end of the shape furthest *against* the shadow and *towards* the bull is the entry.
- **Limits:** a thrown knife at a slant has a longer or shorter shadow than the straight calibration knife; and a shadow can fall onto the knife's own handle side. Measure how much these matter on the simulated scenes before trusting it.
- **Slant (Nigel, 2026-12-07):** a knife in ring 4 slanting left, with the sun on the left, puts its handle furthest left. Taking "the end against the shadow" then picks the handle and scores too low. So direction alone isn't enough: the app has to tell **knife from shadow**, pixel by pixel, as well as know where the shadow falls. A knife and its shadow always meet where the blade went in, so with both labelled, the entry is where the knife region meets the shadow region, whatever the slant. The calibration knife can teach both: the shadow's direction and length, and how shadow looks against this board in this light (the board's own colour, darker), against how steel looks.
- **Prototype (Nigel, 2026-12-07):** yes, on the PC first, measured on simulated scenes.
- **Measured on:** scenes with the sun on each side of the board and a knife in every ring, the answer key giving the truth. Compared against today's `faceOnEntry` (16 of 19 on the dusk Live test) and the two colour-shadow attempts.
- **Where it goes:** Gap 3 ([[03-vision-gap-inventory]]) and the calibration knife ([[13-calibration-knife]]): the calibration knife does two jobs, the knife's size (built) and the shadow's direction (proposed).

### Prototype results (2026-12-07)

What was measured: 4,320 stuck knives on one face-on stencilled board at 3.5 m. There were 6 suns (left, right, upper-left, upper-right, high, overcast) and 2 framings: **full**, the board ~335 px as in a 1080p frame at the trust bar's distance, and **small**, ~150 px, like today's Simulation scenes. Every knife was in rings 1–5 at 8 positions round the board, with 9 slants (straight, and ±15° or ±30° of pitch or yaw), wide and slim knives alternating. Shadows were cast physically, so a knife and its shadow meet at the entry. Each knife was scored seven ways, as the app scores a point (KATTA rings).

The methods:

- **A:** today's `faceOnEntry`, on the app's 320-wide frame.
- **Af:** the same at full resolution.
- **B:** grey (steel) pixels only, nearest the bull.
- **C:** the calibration knife's shadow vector: the shadow's tip, minus its length.
- **D:** each pixel labelled knife or shadow, from how the calibration knife's shadow darkened the board. The entry is where the knife meets its shadow.
- **E:** D's labels, then the knife's pixels nearest the bull.

The answer key's own point scores 100% in every group, so the rings and scoring are right.

| Group | A | B | C | D | E |
|---|---|---|---|---|---|
| All, full | 58% | 80% | 46% | 78% | 82% |
| All, small | 65% | 73% | 44% | 74% | 76% |
| Overcast, full | 74% | 84% | 80% | 80% | 80% |
| High sun, full | 47% | 69% | 39% | 65% | 70% |
| Sunny side, straight | 11% | 61% | 94% | 72% | 72% |
| Sunny side, to the sun | 50% | 97% | 3% | 20% | 100% |
| Sunny side, other slants | 24% | 56% | 39% | 78% | 70% |

The three "Sunny side" rows are Nigel's case: knives in ring 3 or 4 on the side of the board facing the sun, full framing. The 18 straight knives have the shadow running at the bull. The 30 "to the sun" knives slant towards the sun, handle furthest that way. There are 98 with other slants. Percentages are exact rings; the trust bar is ≥95%.

- **Today's method scores Nigel's case wrongly almost every time:** 2 of 18 straight knives right, the rest a ring or two too high, as he saw on the Samsung.
- **The calibration knife does learn where the shadow falls.** C, which uses only its direction and length, gets the straight case right (17 of 18).
- **Nigel's slant point is right, and decides it.** C gets 1 of 30 slanting to the sun, always too low: a slanted knife's shadow is shorter or longer than the calibration knife's, so stepping back by a fixed length misses. D's junction suffers too (6 of 30). Labelling pixels as knife or shadow, then taking the knife's pixels nearest the bull (E), gets 30 of 30.
- **No single method wins every case:** C is best straight, E slanting to the sun, D on other slants. E is the best all round (82% full), ahead of steel-only B (80%) and today's A (58%).
- **Nothing reaches 95%, even with no shadow.** In overcast the best is 80–84%, and straight knives reach 85–95%. A slanted knife's own body leans over the rings nearer the bull, and "nearest the bull" scores what it covers. That is a second problem, apart from shadow (the entry hidden under a slanted knife). High sun is worst for every method (47–70%). That wasn't looked into here: the short shadow falls down the board, onto the knife's own end.
- **The app's 320-wide frame costs about 10 points on its own.** A on the full framing gets 58%, the same method at full resolution 68%, because the board is only ~56 px across in the app's frame. Labels need colour anyway, so a fix would use the full-resolution picture, as `GeometricEntryEstimator` already does.
- **Caveats:**
  - The simulated steel is perfectly grey, and its glints colourless. Real knives reflect the board and the sky, can be rusty or painted, and their handles vary. B and E rely on telling steel by colour, so they will do worse on real knives; D and C less so.
  - The board's paint and the shadow's darkening are simple.
  - Nothing here has been checked against real footage ([[05-simulator-fidelity-check]]). This shows the direction to take, not real-world accuracy.
- **Verdict:** yes, use the calibration knife to learn the shadow, but as **how shadow looks** on this board in this light (for labelling pixels), not only as a direction and length to subtract. Then combine with the geometry: the entry is where knife meets shadow, checked against the knife's own pixels nearest the bull, and the calibrated direction says which end is which. That is a design for the vision work, not a finished method. It also needs: a way to find the entry under a slanted knife, a look at high sun, real knife colours in the scenes, and the full-resolution picture for face-on scoring.
- **Where it is:**
  - Scenes: branch `prototype/simulator`, commit `cc7f028` (`prototype/simulator/shadow_entry.py`, `SHADOW_FORMAT.md`; about 4 minutes to render).
  - Harness and results: branch `prototype/shadow-entry`, commit `fd0a247` (`test/prototype/shadow_entry_test.dart`, `shadow_results_2026-12-07.md` and `.csv`).
  - Neither is merged.

### Prototype results, round 2: the three gaps (2026-12-07)

Nigel approved chasing the three gaps from round 1. The same 4,320 scenes were used. Nothing was tuned in a way a real calibration knife couldn't supply.

**Gap 1, overcast slants: the knife's own lean, not the shadow.** The face-on rule assumes a knife in the picture leans away from the bull. It actually leans away from the point on the board straight in front of the camera. With the phone 0.5 m left of the board, that point is off the board, so every knife left of the bull leans over it, and "nearest the bull" took the handle. Scoring and rendering were fine: the answer key's own point scores 100%. The fix has three parts:

- **The lean:** the calibration knife, being straight in the bull, also shows the lean. Its own pixels, cleaned of stray labels, gave (0.76, −0.64), ~24 px, the same in every sun.
- **A straight knife:** the entry is the end against the lean.
- **A slanted knife** picks its end by:
  - colour: the steel end is the blade;
  - then width: the thinner end is the blade, seen edge on and further from the camera;
  - then the lean.
- **The shadow cue was dropped.** "The end nearer the shadow's start" was fooled when a knife lies over its own shadow.

**Gap 2, high sun: the knife wasn't in the shape at all.** On an upright board an overhead sun gives the *longest* shadows (~180 px, straight down), and only grazing light. The grey knife was a separate, fainter patch from its shadow, so the largest new shape (what every method used) was the shadow alone. The fix has three parts:

- **One object:** the new shape is found by colour or brightness change, and nearby parts are merged, since knife and shadow are one object.
- **Learn on the board face only:** the shadow's look is learned only where it falls on the board. Where it runs onto the bark or the fence, a surface facing another way darkens differently.
- **Judge hue where it can be measured:** hue is judged only on channels bright enough to measure. On dark paint the values are mostly noise.

**Gap 3, the 320-wide frame: measured.** The motion is still found on the app's 320-wide frame, and only the entry is found on a crop round that shape at the camera's resolution:

| Stream | Exact | Crop (median) | PC time |
|---|---|---|---|
| 1920 wide | 96% | whole board | 2.8 ms |
| 1080 wide | 92% | 38,500 px | 1.0 ms |
| 640 wide | 86% | 13,200 px | 0.4 ms |
| 320 (today) | 58% | – | – |

The crops are large in low and high sun because they include the long shadow (~200 × 200 px at 1080). A phone is perhaps 3–10× slower than this PC, so a few ms per throw, once per throw: affordable.

**The combined rule (G), exact ring.** Full = ~335 px board, small = ~150 px:

| Sun | Full | Small |
|---|---|---|
| Left | 97% | 88% |
| Right | 94% | 88% |
| Upper-left | 96% | 89% |
| Upper-right | 96% | 84% |
| High | 95% | 82% |
| Overcast | 98% | 91% |
| **All** | **96%** | **87%** |

| Slant | Full | Small |
|---|---|---|
| Straight | 100% | 95% |
| 15° | 99% | 91% |
| 30° | 93% | 80% |

| Nigel's case | Today | G |
|---|---|---|
| Straight (18) | 11% | 100% |
| To the sun (30) | 50% | 90% |
| Other slants (98) | 24% | 100% |

The rows are knives in ring 3 or 4 on the side facing the sun, full size.

- **Against the trust bar (≥95%):** the full framing passes overall (96%), and in 5 of 6 suns (right is 94%). Straight and 15° knives pass. 30° knives don't (89–95% by sun). The small framing doesn't pass anywhere: wide knives 94%, but slim 79%, whose ends are too thin to tell apart at ~150 px.
- **Knife types, full framing:** wide 98%, slim 94%.
- **The cue order was compared:** with the shadow cue first, the result is 96% overall but worse in high sun (93%) and on Nigel's "to the sun" case at small size (83%). So it was left out.
- **Caveats still standing:**
  - **Perfectly grey steel:** the simulated steel is perfectly grey, its glints colourless, and the wide knife's handle plain brown. The colour cue (steel end = blade) and the shadow labels both lean on that. Real knives reflect the board and sky, rust, or are painted, and many slim knives are steel end to end.
  - **The width cue:** it relies on the knife spinning in an upright plane, so a pitched knife shows its blade edge on. That holds for spun throws, less for no-spin throws.
  - **No soft contact shadow:** the simulator has no soft overcast contact shadow, which real boards have and which might help.
  - **No real footage yet:** nothing is checked against real footage; there is no twin ([[05-simulator-fidelity-check]]).
- **Verdict:** the calibration knife should teach two things, the knife's lean (camera geometry) and how its shadow looks on this board's face, each learned on the board only. With an entry rule built on the knife's own axis, and the entry found at the camera's resolution (≥1080 wide), simulated face-on scoring reaches the trust bar. The work left is real knife colours and slim knives at small sizes, then real footage.
- **Where it is:**
  - Harness, library and results: branch `prototype/shadow-entry`, commit `40af3a3` (`test/prototype/shadow_round2_test.dart`, `shadow_lib.dart`, `shadow_round2_results_2026-12-07.md` and `.csv`).
  - Failure crops: `shadow_diag*_test.dart`.
  - Scenes: unchanged, `prototype/simulator` at `cc7f028`.

### Prototype results, round 3: realistic knives (2026-12-08)

Nigel asked for knives like the ones in his photos, then a rerun.

**The simulated knives** (`prototype/simulator/knives.py`):
- **Steel:** polished all-steel spear knives with 4–5 holes. They reflect the sky, ground and board, with a sun glint.
- **Cord:** a paracord-wrapped handle with a polished leaf blade.
- **Black:** coated black with holes, a faint satin sheen, a small light logo and a bare steel edge.
- **Worn:** about 20–30% of knives have rust or dull patches.
- **Contact shadow:** every cut has a soft one.

The suns, rings, positions, slants and both board sizes are as before. The calibration knife is the thrown knife's type, except in the mixed table.

**What broke:** round 2's rule fell to 61–65% at full size, with today's rule at 56–59%. Two cues had been leaning on the grey simulated knives:
- **Mirror steel:** it shows the board behind it, so pixel by pixel it hardly changes the picture. The knife came out as a few faint scraps. The colour cue ("the steel end is the blade") then picked the end that happened to reflect the sky, often the handle.
- **Black knives:** their faint rim joined the cast shadow, so the knife grew a tail along it, and the tail's far end was picked.

**What fixed it:** three changes, each using only what the calibration knife or the locked board supplies.
1. **Change measured against the picture's own noise:** a small-area (3×3) difference counts when it is above the noise measured on the calibration pair, away from the knife. This brings back the mirror steel. It is used only when a ring is at least 22 px wide (the locked board gives this), because on a small board it blurs the shadow's edge.
2. **The faint rim left out:** pixels whose own colour hardly changed are counted as neither knife nor shadow.
3. **The contact cue replaces colour and width:** the board darkens round the cut (the contact shadow, and the start of the cast shadow), while the handle end is in the air. The end with more darkening round it, leaving out knife and shadow pixels, is the entry. If neither end stands out, the learned lean decides.

**Overall, full / small:**

| Knife | Today | Round 2 | Round 3 |
|---|---|---|---|
| Steel | 56 / 69% | 73 / 77% | 95 / 81% |
| Cord | 58 / 66% | 63 / 64% | 92 / 80% |
| Black | 59 / 67% | 73 / 75% | 93 / 79% |

**Round 3 by sun, full size:**

| Sun | Steel | Cord | Black |
|---|---|---|---|
| Left | 95% | 91% | 91% |
| Right | 95% | 92% | 94% |
| Upper-left | 92% | 91% | 89% |
| Upper-right | 94% | 89% | 90% |
| High | 92% | 93% | 93% |
| Overcast | 99% | 97% | 99% |

**Round 3 by slant, full / small:**

| Slant | Steel | Cord | Black |
|---|---|---|---|
| Straight | 98 / 84% | 100 / 90% | 97 / 90% |
| 15° | 96 / 84% | 94 / 84% | 94 / 84% |
| 30° | 92 / 78% | 88 / 73% | 90 / 71% |

**Nigel's cases, full size, today → round 3:** knives in 3 or 4 on the sunny side.

| Case | Steel | Cord | Black |
|---|---|---|---|
| Straight | 17 → 89% | 11 → 100% | 17 → 94% |
| Slanting to the sun | 46 → 86% | 39 → 68% | 50 → 82% |
| Other slants | 33 → 91% | 26 → 96% | 29 → 85% |

Each case has 18, 28 and 92 throws per knife type.

**Mixed calibration knife**, full size: the calibration knife is a different type from the thrown one.

| Thrown ← calibration | All | Same type |
|---|---|---|
| Steel ← black | 95% | 95% |
| Steel ← cord | 94% | 95% |
| Cord ← steel | 92% | 92% |
| Cord ← black | 92% | 92% |
| Black ← steel | 92% | 93% |
| Black ← cord | 91% | 93% |

- **Worn knives:** within 2 points of clean ones (full size: steel 93 vs 95%, cord 91 vs 93%, black 94 vs 92%).
- **Against the trust bar (≥95%):**
  - Full size: steel passes overall (95%), cord (92%) and black (93%) don't.
  - Full-size cells (type × sun × slant): 27 of 54 pass. Straight knives and overcast pass almost everywhere. 30° slants pass only in overcast.
  - The small board passes nowhere (71–90%).
- **The hardest case is still Nigel's:** a knife slanting toward the sun, worst on the cord knife (68%). All of its misses score low: the knife and its shadow line up, and the far end gets picked, as Nigel predicted.
- **Caveats:**
  - **No real footage yet:** these are simulated knives, and the contact cue rests on the simulator's soft contact shadow, whose strength is a guess. Real footage has to confirm both ([[05-simulator-fidelity-check]]).
  - **Fitted to these scenes:** the noise factor (1.6), the rim band (8%), the contact margin (0.015) and the 22 px smoothing threshold were tried on the scenes themselves (left, high and overcast at full size, and three suns at small size). They are not tuned per scene or per knife, but they are fitted to these scenes.
  - **Small boards:** they need more pixels on the board, or a different rule.
- **Verdict:** the approach survives realistic knives at full size (92–95%, from 56–59% today), with a calibration knife of any type. It doesn't yet reach the trust bar for slanted knives in sun, nor on small boards. The next step is real footage of Nigel's knives, starting with the black ones and a slant toward the sun.
- **Where it is:**
  - Harness: branch `prototype/shadow-entry`, commit `10612c6` (`shadow_round3_test.dart`, `shadow_lib.dart`, `round3_summary.py`, `shadow_round3_results_2026-12-08.md` and `.csv`, with the exact settings).
  - Scenes: `prototype/simulator` at `5fe06fc` (`knives.py`, `shadow_entry3.py`).

### Prototype results, round 4: held-out check (2026-12-08)

Round 3's four new settings were tried on round 3's own scenes, so this round asks whether the 92–95% holds on scenes they never saw.

**The held-out set:** made fresh, with everything the settings were tried on changed.
- **Suns:** six directions not used before: low-left, mid-right, steep-left, front-right, hazy-left and dull.
- **Knife lengths:** steel 0.26 m, cord 0.22 m, black 0.20 m.
- **Positions:** anywhere in each ring.
- **Slants:** ±10, ±22 and ±35°, and mixed.
- **Contact shadow:** 0.5–2× the round-3 guess, per throw and on the calibration knife.
- **Seeds:** new.

Round 3's rule was run unchanged.

**Fitted vs held-out, full / small:**

| Knife | Today, held-out | Fitted | Held-out |
|---|---|---|---|
| Steel | 52 / 65% | 95 / 81% | 91 / 73% |
| Cord | 56 / 64% | 92 / 80% | 88 / 69% |
| Black | 59 / 65% | 93 / 79% | 91 / 76% |

**Held-out by sun, full size:**

| Sun | Steel | Cord | Black |
|---|---|---|---|
| Dull | 95% | 94% | 98% |
| Hazy-left | 92% | 89% | 95% |
| Low-left | 93% | 89% | 88% |
| Front-right | 91% | 86% | 89% |
| Steep-left | 89% | 87% | 88% |
| Mid-right | 87% | 85% | 87% |

**Held-out by slant, full size:**

| Slant | Steel | Cord | Black |
|---|---|---|---|
| Straight | 93% | 95% | 96% |
| 10° | 95% | 94% | 92% |
| 22° | 90% | 89% | 92% |
| 35° | 88% | 81% | 86% |

- **Contact-shadow strength hardly matters:** 89–92% from 0.5× to 2×. The contact cue isn't resting on the guessed strength.
- **Where the drop comes from:** most of it is in the new sun angles (mid-right and steep-left). There the calibration knife taught a wrong lean, off by up to 45° on the black knife in mid-right sun. In that light the black knife darkens the board about as much as its shadow does (ratio about 0.51), so most of it was labelled shadow. That is the case Nigel predicted for black knives. Taking the lean from only the knife's outer part changed nothing.

**The slant toward the sun:** two candidates, both using only what the calibration knife teaches. In these cases the cut is where the cast shadow starts, while the handle's shadow lands away from the handle end.
- **G4:** when the contact cue can't decide, count the cast shadow too.
- **G5:** the same, but only when the knife lines up with the learned shadow direction.

**Toward the sun, full size, round 3 → G5:**

| Knife | Fitted | Held-out |
|---|---|---|
| Steel | 86 → 93% | 85 → 85% |
| Cord | 68 → 79% | 90 → 92% |
| Black | 82 → 89% | 74 → 83% |

Each case has 28 throws per knife type on the fitted set, and 41–72 on the held-out set.

- **G4:** helps this case more (fitted 89–96%), but costs 2–4 points overall. Not kept.
- **G5:** +1 overall on held-out steel and cord, but black loses 2.5–3.6 points in right-hand suns (front-right held-out, right fitted). That breaks the 1-point rule, so it isn't kept either. The cue is sound, but on black knives the learned shadow can't be trusted, so the line-up test misfires.
- **Small board:** not chased further. Held-out 69–76%, a 3–11 point drop.

**Verdict:**
- **Partly fitted:** at full size about 2–4 points of round 3's 92–95% came from fitting to its scenes. Held-out it is 88–91%, against 52–59% for today's rule. The small board gets more of its number from fitting.
- **The real gap is black knives in some suns:** the colour ratio alone can't tell knife from shadow when the knife is black. The lean should come from geometry instead: where the locked board's ellipse says a straight-out knife points, with the calibration knife only confirming which way. The "toward the sun" fix should come back once the shadow labels hold up on black knives.
- **Caveats:**
  - Everything is still simulated, so real footage of Nigel's black knives is the next proof ([[05-simulator-fidelity-check]]).
  - The held-out set uses the same board and the same camera position as before.
- **Where it is:**
  - Harness: branch `prototype/shadow-entry`, commit `f46e085` (`round4_summary.py`, `shadow_round4_results_2026-12-08.md`, the fitted and held-out CSVs; G4, G5 and LEANFAR in `shadow_lib.dart`).
  - Scenes: `prototype/simulator` at `6726f0a` (`shadow_entry4.py`, and a contact strength on `PlacedKnife`).

### Prototype results, round 5: the lean from the board's shape (2026-12-08)

Nigel asked to take the lean from the locked board's shape instead of from the calibration knife.

**How:**
- **The board's plane:** the locked outer ring and the bull give it. It is the plane through the bull's line of sight on which the outer ring, cast back, is a circle centred on the bull.
- **The camera:** a pinhole, with the focal length from an assumed field of view (70°; the simulated camera is 66°).
- **The lean:** a knife standing straight out of the board leans along the picture of the board's normal at that knife's own position, not one lean for the whole board.

**Variants:**
- **(a) Board only:** a nominal knife length.
- **(b) Board direction:** the calibration knife sets the length, if its own lean agrees within 15°.
- **(c) Round 3's calibration-knife lean.**

**Direction at the bull vs the truth:**
- **Within 2° for every tilt:** face-on (the board leans back 4°), and leaning back or turned 10, 20 and 25°.
- **Field of view:** at 60–80° the direction doesn't change. Only the length changes, by up to 15% at 80°.

**Overall, full / small:**

| Set | Knife | (c) Knife lean | (a) Board | (b) Board + knife length |
|---|---|---|---|---|
| Fitted | Steel | 95 / 81% | 95 / 81% | 95 / 81% |
| Fitted | Cord | 92 / 80% | 93 / 80% | 93 / 81% |
| Fitted | Black | 93 / 79% | 93 / 80% | 93 / 80% |
| Held-out | Steel | 91 / 73% | 92 / 74% | 92 / 74% |
| Held-out | Cord | 88 / 69% | 89 / 68% | 89 / 67% |
| Held-out | Black | 91 / 76% | 91 / 75% | 91 / 76% |

Variant (b) at 60° and 80° is within 1 point of 70° everywhere.

**Round 4's two bad suns, held-out, full size, (c) → (b):**

| Sun | Steel | Cord | Black |
|---|---|---|---|
| Mid-right | 87 → 89% | 85 → 86% | 87 → 88% |
| Steep-left | 89 → 90% | 87 → 88% | 88 → 88% |

The board gets the black knife's lean right where the calibration knife was 48° and 25° off, yet scoring rises only 0–2 points. So the wrong lean was a small part of the drop. Most of it is the knife and shadow labels themselves.

**The calibration knife against the board:** it disagreed by more than 15° in 7 of 72 normal sets and 6 of 42 tilted sets. All were in mid-right or low sun, or on the small board, two of them pointing the opposite way. In those sets the board's direction was used.

**Tilted board, full size:** cord and black, 3 suns, 120 throws per set.

| Tilt | (c) Knife lean | (b) Board |
|---|---|---|
| Leans back 10° | 90% | 90% |
| Leans back 20° | 88% | 89% |
| Leans back 25° | 88% | 88% |
| Turned 10° | 87% | 88% |
| Turned 20° | 91% | 92% |
| Turned 25° | 89% | 91% |
| Turned −25° | 69% | 69% |

- **The board lean holds on tilted boards:** direction within 2°, and the score is equal or up to 2 points better.
- **Turned −25° fails for both:** that board is 34° from the camera's line of sight (over the trust bar's 25°), and every lean variant fails there alike. It is a viewing-angle limit, not a lean one.

**The slant toward the sun:** the board lean on its own helps.

| Knife | Fitted, (c) → (b) | Held-out, (c) → (b) |
|---|---|---|
| Steel | 86 → 96% | 85 → 88% |
| Cord | 68 → 86% | 90 → 90% |
| Black | 82 → 96% | 74 → 79% |

Each case has 28 throws per knife type on the fitted set, and 41–72 on the held-out set.

- **Why it helps:** when the contact cue can't decide, the fallback now uses the right lean at the knife's own position.
- **Round 4's candidate on top of (b):** it adds 0–6 points here, but still costs black 2.5–3.6 points in right-hand suns. Not kept.

**Verdict:**
- **Keep variant (b):** the board's shape for the lean's direction, the calibration knife only for its length and as a cross-check.
  - It is right on tilted boards and insensitive to the assumed field of view.
  - It never costs more than 1 point.
  - It gains 0–2 overall and up to 18 on the slant toward the sun on the fitted set; 0–5 held-out.
- **Not enough on its own:** it doesn't reach the trust bar (held-out full 89–92%). The remaining loss is knife-from-shadow labelling, worst on black knives in some suns.

**Caveats:**
- Everything is still simulated.
- The tilted set has two knife types and three suns.
- The principal point is assumed at the picture's centre; true of the phone's full frame, but not of a digitally zoomed or cropped picture.

**Where it is:**
- Harness: `prototype/shadow-entry` at `2e5a9dd` (`board_geom.dart`, `shadow_round5_test.dart`, `shadow_geom_check_test.dart`, `round5_summary.py`, `shadow_round5_results_2026-12-08.md` and CSVs).
- Scenes: `prototype/simulator` at `2a3fbd5` (`shadow_entry5.py`).

**Scoring check build (2026-12-08):** a beta build so Nigel can judge the accuracy himself on his phone.
- **Where:** Setup → Camera → **Simulation**, then **Scoring check**, just below.
- **What it shows:** 288 simulated throws, one at a time, from the fitted and held-out sets at both board sizes, including his two cases and the black knives in mid-right and steep-left sun.
- **Controls:**
  - Filters for knife, sun and board size.
  - A switch between **Today's rule** and the **New rule**.
  - Next, Previous and Auto play.
  - A running tally for the shown throws, and **Run all**, which shows both rules side by side.
- **Honest:** both rules run on the phone, on lossless frames, and the New rule first learns from that set's calibration knife. A test checks the phone scores all 288 throws exactly as the harness did.
- **What the harness gives on the same throws:**

| Board | Today's exact | New exact |
|---|---|---|
| Full | 50% | 94% |
| Small | 48% | 76% |

The New rule's misses split evenly at full size (3% too high, 3% too low). Today's misses are mostly too high.

- **The build:** branch `prototype/scoring-check` at `579825f`, beta APK 256 MB.

### Prototype results, round 6: the thin tip near the cut (2026-12-08)

Nigel tried the Scoring check: "Looking pretty good… mostly very good." He found the New rule loses where the shadow starts, because the knife and its shadow get thin towards the cut.

**Diagnosis** (the New rule's 1,013 misses on the full board, fitted and held-out):
- **The thin blade tip is lost (29%).** The true entry is always inside the changed shape, so nothing is dropped by the change threshold. But no pixel round it is taken for knife: the thin tip reads as shadow (on average 12 of the 29 pixels round it), and the "barely changed" filter takes only about 1. The knife seems to start further out, so the entry slides out along the line.
- **Off along the knife line (another 22%).** The entry is next to knife pixels but not at the cut.
- **The wrong end (37%).** Round 5's problem, which this round doesn't change.
- Together, about half the misses lie along the knife line, as Nigel saw.

**The fix:** for a slanted knife, fit a line to the knife pixels and one to the shadow pixels. The entry is where they meet, if:
- they cross at 25° or more;
- the point is at an end of both;
- the shadow is at least 0.4 of a ring long.

Otherwise round 5's rule stands. It uses only the shadow colour learned from the calibration knife and the board's lean.

**Tried and dropped:**
- Crossing at 15°: it cost black knives in sun from the upper right.
- Snapping to the nearer knife end, and asking for pixels at the junction: these gained less.
- Checking that the shadow falls the calibration knife's way: no change.
- Checking that the knife stands the board's lean way: it lost most of the gain.

**Held-out (exact score), round 5 → round 6:**

| Knife | Full | Small |
|---|---|---|
| Steel | 92 → 94% | 74 → 76% |
| Cord | 89 → 91% | 67 → 70% |
| Black | 91 → 93% | 76 → 76% |

**Fitted:**

| Knife | Full | Small |
|---|---|---|
| Steel | 95 → 97% | 81 → 82% |
| Cord | 93 → 96% | 81 → 82% |
| Black | 93 → 94% | 80 → 80% |

**Nigel's cases** (ring 3 or 4 on the sunny side, full board):
- **Straight:** unchanged. The fix is for slanted knives only.
- **Toward the sun, held-out:**
  - steel 88 → 93%;
  - cord 90 → 93%;
  - black 79 → 85%.
- **Toward the sun, fitted:**
  - cord 86 → 93%;
  - steel 96%, unchanged;
  - black 96 → 89% (2 of 28 throws).

**The 1-point rule:**
- No scene set (knife × board × sun) is worse by more than 1 point.
- Three thin slices are worse by 1 to 3 throws:
  - black, mid-right sun, slanted 35°: 3 of 91 throws;
  - cord, low-left sun, straight: 1 of 39;
  - black, small board, hazy-left sun, slanted 10°: 1 of 94.

**The phone:** the Scoring check's New rule is now round 6's.
- It still agrees with the harness on all 288 throws.
- Only 3 of its answers change, because the phone's scenes are mostly straight throws. Its tally: full 94%, small 76 → 77%.
- Branch `prototype/scoring-check` at `2746df8`.
- Results: `test/prototype/shadow_round6_fitted_2026-12-08.csv` and `shadow_round6_heldout_2026-12-08.csv`, from `shadow_round6_test.dart`.

### Prototype results, round 7: two lines and votes (2026-12-08)

Nigel: "normally the knife will be at a different angle to the shadow, it's not definitive perhaps on its own but another tool to add to the tool bag. Also, colour change can be used as another tool if there is no clear angle change. Just remember that both knife and shadow should always be a line."

**The two lines:** the changed shape is fitted as two lines from one point, the knife and its shadow, before any pixel is labelled.
- For each candidate bend, the rule takes the two strongest directions from it.
- The bend that leaves the fewest pixels off a line wins.
- Distances are capped, so blobs that aren't on a line (reflections, stray changes) don't pull the fit.
- A second line counts if it holds at least 1.5% of the pixels. At 8%, most short knives were missed.
- The line with less shadow colour is the knife.
- A bend between 20° and 160° is clear.

**The rule:**
1. In flat light (the calibration knife cast no shadow), round 6 stands. Using the bend there cost cord on the small board 2.2 points.
2. **Straight knife:** a clear bend gives the entry; otherwise the knife's end against the lean.
3. **Slanted knife:** the cues vote for the knife's end. The bend is the entry if it's near that end (within 0.8 of a ring); next, round 6's line crossing; otherwise the end itself.

**The votes,** weighted by a fit on the fitted sets only:
- Contact darkening: weight 2.7 per standard deviation. Decides 9% of slanted ends, right 87% of those.
- The bend: 4.1. Decides 2%, right 99%.
- The line crossing: 2.0. Decides under 1%.
- The board's lean: 0.8. Decides 4%, right 55%.
- Which line is the knife: 0.5. Decides under 1%.

**Tried and left out:**
- Shadow direction from the calibration knife, and shadow next to each end: they helped the fitted suns but cost held-out (end right 87% → 84%).
- Colour change along the line when there is no clear angle: cord −1.8 points. The colour labels of black knives and shadows are too alike.
- Steel and width: wrong more often than right.

**Which step decides** (held-out):
- The bend: 32% of throws, 97.5% exact (round 6 got 91.6% of them).
- The bend on a straight knife: 8%, 96.8% (round 6: 73.2%).
- The voted end: 16%, 82.9% (82.0%).
- Line crossing: 4%. Lean end, straight: 12%. Flat light: 22%. No knife line: 6%. All unchanged.

**Held-out (exact score), round 6 → round 7:**

| Knife | Full | Small |
|---|---|---|
| Steel | 94.0 → 95.7% | 75.5 → 82.7% |
| Cord | 91.0 → 92.5% | 69.8 → 74.7% |
| Black | 92.5 → 95.0% | 76.2 → 82.5% |

**Fitted:**

| Knife | Full | Small |
|---|---|---|
| Steel | 96.5 → 98.1% | 81.6 → 86.8% |
| Cord | 95.5 → 97.2% | 81.8 → 90.6% |
| Black | 93.8 → 97.5% | 80.2 → 88.1% |

**Wrong-end misses** (held-out):
- Full board: 241 → 132.
- Small board: 694 → 525.

**Nigel's cases, held-out:**
- **Toward the sun, full board:**
  - black 85 → 91%;
  - cord 93 → 96%;
  - steel 93%, unchanged.
- **Toward the sun, small board:**
  - black 57 → 68%;
  - cord 68 → 74%;
  - steel 56 → 68%.
- **Straight:** unchanged. Most of these are short knives with no clear bend.

**The 1-point rule:** no knife × board × sun set is worse than round 6.

**The phone:** the New rule is round 7's.
- The Scoring check adds a **Straight / Slanted** filter.
- 144 slanted throws are added (15–35°, half toward the sun), 432 in all.
- With the New rule, it draws the knife line (pink) and the shadow line (yellow), and says which step chose the entry.
- The phone and harness agree on all 432 throws.

**The phone's tallies** (Today → round 6 → round 7):

| Throws | Full | Small |
|---|---|---|
| All | 50 → 92 → 95% | 53 → 77 → 84% |
| New slanted batch | 50 → 89 → 94% | 69 → 75 → 90% |

**Files:**
- Code: `lib/scoring_check/round7.dart`.
- Results: `test/prototype/shadow_round7_fitted_2026-12-08.csv` and `shadow_round7_heldout_2026-12-08.csv`, from `shadow_round7_test.dart`.
- Weights: `round7_votes.py` and `round7_eval.py`.

**Follow-up: Nigel's throw 26** (steel, high sun, pitch 30°, full board, fitted set; also paracord in the same sun and slant). Nigel: "test throw 26 has a clear angle, that means it's almost 100% the contact point, so why did it fail?"
- **The cause:** in high sun the shadow falls straight down. A knife pitched up 30° rises from the cut, so the knife and its shadow are nearly one line.
  - The fit found the bend within 0–3 px of the true entry on every one of these throws.
  - But it measured 158–171°, past the 160° limit for a clear bend, so the votes picked a point up the blade instead.
  - It was 17 of the 120 high-sun, pitch-30° throws (steel 10, paracord 6, black 1).
- **A second gate:** a clear bend was only used when it lay near the knife pixels' ends. A black knife reads as shadow and its thin shadow as knife, so the "knife ends" can be on the shadow line (fitted black, high sun, #102).
- **The answer key is right:** the crops show the true entry where the blade meets the board.
- **The fixes:**
  - a clear bend is now the entry wherever it lies;
  - a bend counts as clear up to 168°.
  - Making the bend also show a colour change between the two lines didn't help: steel knives don't split cleanly by colour.
  - Gates of 172° or more broke the 1-point rule.
- **High-sun, pitch-30° misses:** 17 → 1.

**Held-out (exact), round 7 → with the fixes:**

| Knife | Full | Small |
|---|---|---|
| Steel | 95.7 → 96.8% | 82.7 → 83.8% |
| Cord | 92.5 → 92.6% | 74.7 → 75.5% |
| Black | 95.0 → 96.0% | 82.5 → 83.1% |

- No set is worse than round 7 by more than 0.6 points, and none is worse than round 6.
- **The phone:** on a ✗ throw, the picture switches every 1.5 s between **Processed** (lines and dots) and **Camera** (the picture as taken). A tap holds a view and steps through Processed, Camera and **Empty board**. A label says which view is showing.
- **Previous fail / Next fail** (`e0fc30c`): skip arrows with a red ✗ badge that jump to the nearest ✗ throw for the current rule and filter.

### Prototype results, round 8: the width taper in flat light (2026-12-08)

Nigel, on paracord in overcast light, slant 30°: "As there is no shadow, is it possible to see the width change? The narrow end, if there is one, is the tip in the board."

**The width:** per 1 px slice across the knife's axis, the outer extent, so a handle's holes and a cord's weave don't thin it. Then the median over each end's 30% of the length.

**The surprise:** in these scenes the narrow end is usually **not** the tip.
- Taken raw, "narrow end is the tip" was right 26–48% in flat light.
- The calibration knife shows the same thing: its board end looks 14–27% wider.
- So the calibration knife now sets which way the cue reads. Signed that way, it is right 64–78% when one end is clearly narrower.
- A calibration knife with no clear taper (within 10%, as a spear's) gives no vote.

**Nigel's own case** (paracord, overcast, slant 30°, full board): 7 misses out of 160.
- The taper on those was weak (under 0.22) and pointed both ways: a cord handle looks about as wide as the blade.
- On 6 of the 7, contact darkening pointed to the right end but stayed under its 0.015 margin, so the lean decided, and the lean is wrong for a knife pitched down.

**The rule, slanted knife in flat light:**
1. Contact over 0.015: round 6's answer, as before.
2. Contact over 0.008: that end. Decides 277 held-out throws, 69% exact.
3. Calibration-signed taper over 0.5: that end. Decides 60 held-out throws, 70% exact.
4. Otherwise round 6's answer (2,485 throws, 82% exact).

**Tried and left out:**
- The taper as a weighted vote: weight about 0.4, no gain.
- The taper on straight knives: black and cord on the small overcast board lost 1.9–2.2 points.
- The taper in sun with no clear bend: right 46–55%, a coin toss.

**Overcast, slanted (fitted), round 7 → round 8:**

| Knife | Full | Small |
|---|---|---|
| Steel | 99.1 → 100% | 73.4 → 72.8% |
| Cord | 97.2 → 99.1% | 81.2 → 80.9% |
| Black | 98.8 → 99.7% | 82.2 → 81.9% |

**Held-out (exact):**

| Knife | Full | Small |
|---|---|---|
| Steel | 96.8 → 97.1% | 83.8 → 83.8% |
| Cord | 92.6 → 92.7% | 75.5 → 76.6% |
| Black | 96.0 → 96.1% | 83.1 → 84.1% |

- Held-out overall: full 95.1 → 95.3%, small 80.8 → 81.5%.
- Fitted: within ±0.3 points.
- The worst set loses 0.6 points (black small dull, steel small overcast).

**The phone:**
- The New rule is round 8's.
- None of the 432 Scoring check throws changes answer: full 97%, small 86%.
- Phone and harness agree on all 432.
- Code: `taperVote`, `endWidths` and `Learned2.taper` in `lib/scoring_check/`.
- Results: `test/prototype/shadow_round8_fitted_2026-12-08.csv` and `shadow_round8_heldout_2026-12-08.csv`.

### Prototype results, round 9: photo-real scenes (2026-12-08)

Nigel couldn't tell a 2 from a 3 by eye on the simple scenes, so round 9 rendered photo-real ones in Blender ([[Desktop Handoff]]) and ran **both rules unchanged** (round 8's New rule). A held-out test on a new renderer: report only, no tuning.

**The scenes:**
- 2 boards (Mark's stencilled, IKTHOF) × 4 lights (sun, high sun, low sun, overcast) × 3 knives (steel, paracord, black).
- Two batches of 312 throws each, 624 in all, with a calibration knife per set.
- The board is about 100 px across its radius in a 1080p frame (the "full" framing). Real HDRI light, path-traced shadows, true 3D knives; the post step is tuned to Mark's frames.
- Rendered on the desktop's RTX 4060 Ti (OptiX): 10 s for a full frame (CPU 56 s), 1.5 s for a board crop, about 10 minutes a batch.

**Overall (624 throws, exact):**
- Today's rule: **53.0%** (160 too high, 133 too low).
- New rule: **69.2%** (39 too high, 153 too low).
- Batch 1 alone: 52.9% and 68.9%; batch 2 alone: 53.2% and 69.6%. Steady.
- On the simple scenes, the New rule was 95% held-out, so photo-real costs it about 26 points. Today's rule is about where it was (52–59%).

**By light (New rule):** high sun 83%, sun 69%, low sun 67%, overcast **57%** (today's rule 56% in overcast: no gain there).

**By knife (New rule):** black 72%, paracord 69%, steel 66%. Steel in overcast is the worst group: 42% (today's 52%).

**By the New rule's step:**
- A clear bend (knife and shadow): 262 throws, 82% exact; median error 3.6 px.
- A clear bend, straight knife: 79 throws, 82%.
- **Voted end: 193 throws, 47% exact**; median error 17.8 px (a ring is 20 px here).
- Lean end, straight knife: 79 throws, 63%.

**Why the New rule misses (192 throws):**
- **Wrong end of the knife: 55.** In the "voted end" step it puts the entry at the far end of the handle, 50–85 px away. Mostly low sun and overcast, mostly steel and paracord. On these knives the handle reads darker than the blade, so the contact and taper votes may point the wrong way. Not checked yet.
- **Blade width: 46.** It finds the ring at the blade's centre line, but the blade's edge touches the ring above, and the higher-ring rule scores that. Today's rule has no allowance for it either.
- **Smaller misses: 88**, mostly one ring.
- Two straight knives in low sun had both rules follow the long black shadow instead of the stub of the knife.

**What it means:**
- The New rule is still clearly better than today's (+16 points), and its misses are mostly **too low**, where today's are mostly too high.
- The simple scenes overstated it. The bend step holds up on photo-real; the vote between the knife's two ends doesn't.
- Next (not done, the freeze holds): check the real footage for which end looks darker, and match the simulator to it (ticket 05: tune the simulator, never the detector). Then decide whether the vote needs the calibration knife to sign the contact cue, as it does the taper.

**Evidence:**
- Harness: `test/prototype/photoreal_round9_test.dart` (the phone's own `learnSet` and `scoreThrow`); summary `test/prototype/round9_summary.py`; results `photoreal_round9_2026-12-08.csv` and `photoreal_round9_b2_2026-12-08.csv` (branch `prototype/scoring-check`).
- Scenes: `prototype/simulator/blender/photoreal9.py` (`R9_BATCH=2` for the second batch), out of git in `out/photoreal9` and `out/photoreal9_b2`, 14 MB each.

### Prototype results, round 10: steel first, perspective rings and a learned finder (2026-12-09)

**Steel first (Nigel, photo-real throw 12: steel, low light, straight, IKTHOF board):** "I can see the steel clearly in 5"; the shadow ran to the 3 and was scored. A shadow only darkens, so pixels clearly brighter than the empty board are steel; a straight knife shows its steel first, at the cut ("straight on some steel first, left leaning different").
- As a step before the vote: low light 67% → 73%, but overcast 57% → 55%, and batch 2 (never looked at) only +0.3.
- Fails the 1-point rule; **parked, switched off** (`useSteelFirst`, commit `e99df9f`).

**Nigel's question:** "as a human I can see the correct score, you as an intelligent AI can see the correct score but we are chasing maths and angles": should each throw go to an AI? Answered: a cloud AI per throw needs signal, costs per throw, sends pictures off the phone and can answer differently each time (weak for competitions). A **small model trained on simulated throws, on the phone**, learns knife from shadow itself and improves with more and harder scenes. Nigel: "if you have a method to run/fix/run/fix and try to get us into the high 90s… happy to use the tokens".

**Perspective-correct rings (a ceiling found):**
- The app maps a point to a ring through the board's outer ellipse scaled in 0.2 steps. Under perspective the inner rings aren't scaled copies, so even the **true** cut scores right on only **96.8%** of the photo-real throws.
- Recovering the board's plane from its ellipse, the bull and the camera's focal length gives **100%** (99.8% assuming a 70° field of view; 99.4% at 60°). Plain geometry from the locked board; phones report their focal length.
- On the rules' own entries it adds little (+0.3 to +0.7 points): their misses are bigger than the mapping's.
- Code: `tool/learned_entry/ringmap.py` (branch `prototype/scoring-check`).

**A learned entry finder (r10a):**
- Two small networks: A finds the entry roughly on the whole board crop; B marks the two ends of the blade's cut in a 96 px window. The score is the cut against the perspective rings (higher-ring rule), so the blade-width misses are handled by the scoring.
- Trained on the laptop's CPU (about 40 minutes) on only 260 throws of batch 1.
- **Batch 2 (held out): 78.8% exact** (New rule 69.6%, today's 53.2%). Median entry error 3.2 px (a ring is about 20 px).
- Overcast **86%** (New rule 57%); straight 85%, slanted 75%; sun the weakest, 67%.
- Caveat: batch 2 reuses batch 1's eight cameras, which flatters it a little. New batches vary cameras, sun direction and board textures (`R9_VARY=1`).

**Night (Nigel, 2026-12-09):** floodlights, always behind the throwers: one to the left or right, both, or straight behind. With two lights, "the shadows would likely help point an X" at the cut. Added as night scenes (`R9_NIGHT=1`, `scene9.py` "floods"), one test frame checked by eye.

**Next (the desktop, with its GPU):** many varied day and night batches, a bigger model trained on CUDA, then the loop: test, look at the misses, render more of the hard cases, retrain. Target: high 90s on held-out batches with cameras the model has never seen. See [[Desktop Handoff]] → Round 10.

**Evidence:**
- `prototype/scoring-check`: `tool/learned_entry/` (README, `learned_entry.py`, `ringmap.py`, `models/r10a/`, `r10a_b2.csv`); `test/prototype/round10_eval_test.dart`, `round10_steel_first_2026-12-08.txt`.
- `prototype/simulator`: `photoreal9.py` (`R9_VARY`, `R9_NIGHT`), `scene9.py` (floods, `SIM_THREADS`).

### Prototype results, round 10 on the desktop: the learned finder at 96% (2026-12-09)

Nigel: "just keep re-training, focus on failures for 1 run and a full run when needed". Trained on the desktop's GPU (RTX 4060 Ti): a full run takes about 15–30 minutes, a test 20 seconds.

**Batches:**
- Batches 3 onward are varied (`R9_VARY=1 R9_NIGHT=1`): each has 14 scenes (4 day lights and 3 floodlight layouts on 2 boards) and 546 throws, with its own cameras, sun direction and board textures. About 20–30 minutes a batch on the GPU.
- **Tests, never trained on:** batch 2 (batch 1's cameras), and batches 3 and 4 (cameras no training batch has, day and night). Batch 5 is for validation. Batches 1 and 6 onward are for training.
- **Two bad sets in the laptop's batch 3:** in black-marks-sun and cord-marks-sun (from throw 7) the camera had moved against the empty-board frame. The model put every guess on the same spot. Batch 3 was re-rendered on the desktop (546 throws, clean); the figures before r10c_f2 use the laptop's without those sets (520). `check_scenes.py` now checks every throw of every batch.

**Results (exact ring, on the test batches):**
- r10a (the laptop's): b2 78.8%, b3 75.8%.
- r10b (twice as wide, trained longer, batch 1 only): b2 92.0%, b3 89.8%, b4 89.9%. Night with one floodlight 72–79%: batch 1 has no night.
- r10c (batches 1 and 6, 858 throws): b2 96.8%, b3 94.6%, b4 95.8%. Night fixed (94–95%).
- **r10c_f** (r10c fine-tuned on batches 1, 6 and 7, with its misses drawn 4× as often): **b2 96.2%, b3 95.6%, b4 95.8%** (1320 of 1378). Median entry error 0.9 px. The best.
- r10d (batches 1, 6–8, 1950 throws): 94.6%, 95.2%, 95.1%. Averaging three models: 1315 of 1378. Twice as wide (r10e): no better. More data, width and averaging stopped helping.
- **r10c_f2** (r10c_f fine-tuned again on batches 1 and 6–10, 3042 throws): **b2 96.5%, b3 95.8%, b4 95.8%** (1347 of 1404). With rings from the camera's own field of view (phones report it): 1348, 96.0%.
- r10f (all training batches 1, 6–12, 4134 throws): 1347. **r10f_f** (r10f fine-tuned on its misses): **b2 96.2%, b3 95.4%, b4 96.5%** (1348 of 1404, **96.0%**; 96.1% with the camera's own field of view); validation 96.0%, the best. **The final model**, `models/r10f_f`.
- By light (r10f_f): sun 98.7%, high sun 96.6%, overcast 96.6%, night 95.1%, low sun 94.0%. Knives 95.7–96.4%; straight 96.1%, slanted 95.9%.
- Against the New rule on batch 2: 69.6% → 96.2%. Today's rule: 53.2%.

**Where the misses are:**
- Throws whose true cut is more than 1 px from a ring line: **98.0%** (r10c_f; r10c_f2 98.5%).
- Those within 1 px (about 1 in 14): about 64–68%. A cut that crosses the line by 0–1 px: **53%, a coin flip**. That's about 2–3 mm on the board, seen from 3–4 m.
- No trend with the board's size in the picture (outer radius 74–123 px).
- The rest (about 26) are big misses: the guess on the handle's end or the shadow's tip, mostly in low sun and at night.

**Tried and not kept:**
- Focus runs gain little once a model gets few training throws wrong (r10b: 9 of 260; r10c: 58 of 1404, +3 throws on the tests).
- A longer cut (×1.2): +0.9 points on validation, nothing on the tests.
- **C, a line call:** a third network shown the ring line, deciding whether the blade reaches its inner side. Long training memorised its 721 near-line throws; short training: +0.4 on validation, 4 throws worse on the tests. Parked (`trainc`, off).

**Expected accuracy:**
- On simulated throws with cameras it has never seen: **about 96% exact**, day and night (95.8–96.8% by batch). 98.5% for a knife clearly in a ring; the hairline calls on a line are close to a coin flip.
- On real boards: **not known yet**. The scenes are tuned to Mark's frames but not checked against real knives (ticket 05). Expect lower until it's run on real footage.

**Reading:** the learned finder passes the 95% trust bar on throws with cameras it has never seen, day and night, on simulated scenes. The hairline calls on a ring line are the limit at this framing. A competition would need a rule for them (the thrower's call, or a review), whatever finds the cut. The finder hasn't seen real footage: the next proof is Mark's frames and the live clip (ticket 05).

**Next:**
- Phone: export r10f_f (ONNX or TFLite) and run it in the Scoring check as a third rule, "Learned", with the perspective rings. Beta only; needs the Review Agent (a model file and a native ML runtime).
- Real footage: run it on Mark's frames and the live clip, which have no answer key, and judge it by eye.
- For the big misses: more low-sun and night batches, and the focus runs again.

**Evidence:**
- `prototype/scoring-check`: `tool/learned_entry/` (README; `learned_entry.py` with `--focus`, `trainc`, `--val`, `--true-fov`, CUDA; `misses.py`; `check_scenes.py`; `models/r10f_f/`).
- The results log is in the README.

### Prototype results, round 11: training on (2026-12-09)

Nigel: "carry on training, taking stock after each session". On the desktop's GPU; tests are still batches 2, 3 and 4, never trained on.

**Session 1: more low sun and night.**
- Batches 13–16: only low sun and the three night layouts (`R9_SUNS`), 312 throws each, about 9 minutes a batch.
- **r11a_f** (r10f_f fine-tuned on batches 1 and 6–16): **96.3%** (1352 of 1404, +3 on r10f_f). Low sun still 94%.
- Of the 52 misses, 42 have the entry within 3 px and 45 score too low: hairline line calls, not lost knives. Lengthening the cut didn't help.
- Next: batches 17–22 with every throw within about 2 px of a ring line (`R9_NEARLINE=1`), to train the line calls; batch 22 kept back to test them.

**Session 2: line calls.**
- Batches 17–22: every throw within about 2 px of a ring line (`R9_NEARLINE=1`), all lights, 546 throws each. 21 validates; **22 tests the line calls** (never trained on).
- **r11b_f** (r11a_f fine-tuned on batches 1 and 6–20): 96.8% on batches 2–4; the line-call test 87.7%, no better.
- But 63 of its 67 line-call misses scored **too low**. The blade has a width: its edge meets the line before the middle of the cut does. So a cut within a hair of a line now counts as touching it (**reach**, 0.012 of the board's radius, about 1 px, chosen on validation only).
- **r11b_f with reach: 97.2% on batches 2–4** (1364 of 1404), **line calls 94.1%** (from 87.7%). Low sun 94% → 97%. Of the 40 misses left, 35 are within 3 px of the right spot, and only 1 is a big miss.
- A fresh full run and its focus run (r11c, r11c_f) and averaging models came out level within noise, so r11b_f stays.

**Session 3: the limit.**
- A focus run on r11b_f's misses (r11d_f) got 96.0% on validation, against 96.3%.
- It gets 4.1% of its own **training** throws wrong, about the same as unseen ones. More data, longer training, wider networks and averaging have all stopped helping since round 10. What's left is hairline calls the picture can't settle at 1080p, not something training can fix.
- **Where it stands: r11b_f with reach, 97.2% exact on held-out simulated throws** (cameras it never saw, day and night), and 94.1% on throws placed right on ring lines.
- Two ways on, both Nigel's call:
  - **More pixels:** a phone frame in 4K has twice the detail on the board. It needs the renderer, the ring mapping and the networks at twice the size, about 4× the render time, and a check that the phone's camera can send 4K frames to the app for analysis at all.
  - **The phone and real footage** (the handoff's "Next"): export r11b_f for the Scoring check as "Learned", and run it on Mark's frames and the live clip.

### Prototype results, round 12: 4K and flagging line calls (2026-12-10)

Nigel (2026-12-09): no real footage yet, so try 4K; "we can say only iphone can do this", with a warning on lower-resolution phones (backlog #26). He's under "functionally accurate pressure", not time pressure: get as close to 100% as we can.

**4K scenes:** the same throws, cameras and lights as the 1080p batches, rendered at 3840 × 2160 (`R9_SCALE=2`). Sensor noise per pixel doubles and the lens is taken as a little softer, so 4K isn't flattered. About 45 minutes a batch on the GPU.

**4K results (r12b, trained on 8 4K batches from r11b_f's weights):**
- On the same held-out throws: batches 3 and 4 **97.0%** (1080p 97.2%); the line-call batch 22 **94.9%** (94.1%). Level, within noise.
- It places the cut a little more precisely (0.6 px against 0.8, in 1080p pixels), but that hardly changes the scores.
- **Why:** in most line-call misses the point where the blade goes in is **hidden** under the knife's own handle or its shadow. The camera sits off to the side. More pixels can't show what's covered; a second viewpoint or a check can.

**Flagging line calls (backlog #25):** if the app says "On the line: check it" when the cut is within a set distance of a ring line, then on ordinary held-out throws (batches 3 and 4):
- within ~1 px: 6–7% flagged; the rest **99.1%** right at 1080p, **99.4%** at 4K;
- within ~1.5 px: 10% flagged; 99.5% / 99.6%;
- within ~2 px: 13.5% flagged; 99.7% / 99.8%;
- within ~4 px: 32% flagged; 99.9% / 100%.

**Reading:** the way to near 100% is the flag, not resolution. Flagging about 1 throw in 10 leaves the app's own scores 99.5% right. 4K helps a little at a given flag rate. Simulated throws only; real boards unknown.

**More 4K training (r12c, 2026-12-10):** seven more 4K batches (10–12, 15, 16, 19, 20), so the 4K model learns from as many throws as the 1080p one (7254 against 7566). r12b focused on all 15:
- On the same held-out throws: batches 3 and 4 **97.6%** (r12b 97.0%, 1080p 97.2%); the line-call batch 22 **95.6%** (94.9%, 94.1%).
- With the flag within ~1 px: 6.8% flagged, the rest **99.9%** right (1 wrong of 1018; 1080p 99.1%). Within ~1.5 px: 9.9% flagged, **100%** (0 of 984). On batch 22, where every throw is near a line: ~1 px flags 9.3%, the rest 99.0%; ~1.5 px flags 15.8%, 99.6%.
- Validation alone moved little (96.9% → 97.0%), and averaging two 4K models adds nothing (97.1%). Before training, r12b already got only 3.6% of the training throws wrong: 4K is near the picture's limit too.

**Reading:** with enough training 4K is now a little ahead of 1080p (about 0.4 points unflagged, 1.5 on line calls), and **4K plus a ~1–1.5 px flag is the closest to 100%: about 1 throw in 10 flagged, the rest 99.9–100% right.** That supports backlog #26 (4K on the iPhone) together with #25 (the flag). Simulated throws only; real boards unknown.

**Next:** the biggest remaining unknown is real footage (the twin, ticket 05). Further simulated training gives little more.

### Prototype results, the camera-angle test (2026-12-11)

The Instructions put the phone about **2 m away and about 45° to the side**, out of the line of throw. r12c was trained only from 3–4 m within 25°, which puts the phone near the throwing line. Batch 3's throws were rendered at 4K from three fixed cameras (`R9_CAM`), the left and right sides in turn, and scored with r12c.

**Results (exact score, 546 throws each):**
- 3–4 m, 0–25° (batch 3, as trained): **97.4%**
- 2 m, 45°: **68.7%**. The board is 306–371 px in radius at 4K, against training's 153–246 (median 195). Shrinking the picture so the board is 195 px (`FIT_RADIUS=195`) recovers **89.0%**.
- 3.5 m, 45°: **90.1%** (fitted 90.5%). The board is 175–211 px, in training's range.
- 3.5 m, 35°: **91.2%** (fitted 90.1%).
- Within 0–25°, angle made no difference (97.4–97.9% at every angle).

**The flag doesn't rescue it:** at 3.5 m with ~1.5 px flagging, about 12% are flagged and only 93% of the rest are right (100% as trained). The misses are confident and far off (90th percentile 7–11 px against about 3 as trained): the scorer is lost, not unsure.

**Reading:** two separate losses. (1) **Board size:** the scorer isn't scale-invariant; the app can fix this by scaling the crop from the locked target's radius (`FIT_RADIUS` in the prototype, which costs 0.7 points on normal views). (2) **Angle:** from 35° on, even at the trained size, about 7 points are lost. The fix is to train on the safe setup, not to move the phone toward the throwing line.

**Next (round 13, started 2026-12-11 02:35):** six wide 4K training batches, 23–28 (`R9_WIDE=1`: 2–3.5 m, 30–50°, the left and right sides in turn, 720 px crops), then r12c trained on them with the 15 earlier batches. Tested on the three fixed-camera batches and b3+b4.

## Evidence

- Test: `test/game/simulated_play_test.dart` (all cases `skip:` with reasons; commit `bb7f0b8`).
- Log: the scratchpad's `play_replay.txt` (2026-12-07).
- Scenes: `assets/simulation/{solo,turns,two-boards}/`, made by `prototype/simulator/play.py` (branch `prototype/simulator`, `6c77628`).
- Caveat: no twin yet ([[05-simulator-fidelity-check]]), so these show where to look, not how often it happens on real boards. Smaller boards than the trust bar's framing (1080p) may make it look worse than real.
