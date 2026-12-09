# Scoring Tools: How a Throw Gets Its Score

> Nigel, 2026-12-08: "the docs don't show the scoring tools, so a detailed view of TargetModel would be good, so angle etc."

This page follows one throw from a camera frame to a score: every tool, what it measures, when it decides and how the tools combine. It has two parts, kept apart on purpose.

- **[[#Today (the app on main)]]:** what the app does now. Built, tested, in the phone.
- **[[#The prototype toolbag (not in the app)]]:** what the PC prototype (`prototype/scoring-check`) does. **Not in the app, may change**, measured on simulated scenes only.

Names are the code's names. Requirements: [[Scoring Rules]], [[Board Finding]] and [[Calibration Knife]] (what the app should do); decisions: [[Design Decisions]] (Stuck or Bounced Off, Throw Detection on Real Footage); findings: [[15-play-simulation-findings]]; gaps: [[03-vision-gap-inventory]] (Gap 3). Components web pages: `docs/web/flows/scoring-a-throw.html`, `docs/web/components/target-model.html`, `entry-point.html`, `scoring-toolbag.html`.

## Flow: frame to score

```
camera frame (full size)
   |  frameToLuma: brightness only, ~320 px wide, every 60 ms (Quick draw: every frame)
   v
MotionDetector            watching -> motion -> settling -> settled (0.3 s still)
   |  MotionEpisode: before, after, peak shape, peak area, threshold
   v
classifyThrow             stuck | bounceOut | boardVisit | sceneChanged | fellOut | nothing
   |  stuck: a NewObject (the knife's pixels, in the 320 px frame)
   |  size floor: the calibration knife's 40% (KnifeCalibration.minArea)
   v
ThrowWatcher._onEpisode   which entry tool?
   |-- board seen face on (isFaceOn)  --> faceOnEntry          (320 px frame, at once)
   |-- seen from the side             --> GeometricEntryEstimator (full-size before and after
   |                                      pictures, off the UI thread; the next frame)
   v
EntryEstimate.point       image pixels, in the calibration's frame
   |  TargetMapping.toTarget: along the ray from the bull, between the board's own painted edges
   v
TargetPoint               normalised: bull at (0, 0), outer edge of ring 1 at radius 1
   |  TargetModel.scoreAt (LineTouchRule.higher)
   v
score 5 .. 1, or 0 outside
```

A bounce-out never reaches the entry tools: `classifyThrow` says `bounceOut` and the session records 0.

## Tool tree (component to functions)

```
ThrowWatcher                      lib/game/throw_watcher.dart
  _onEpisode                      picks the entry tool (isFaceOn)
  _lookForKnife                   the calibration knife (measureCalibrationKnife)
  findKnifeEntry                  compute() wrapper for GeometricEntryEstimator
ThrowTracker                      lib/game/throw_tracker.dart
  onEpisode                       classifyThrow(knownKnives, knifeMinArea: knife.minArea)
classifyThrow                     lib/vision/throw_classifier.dart
  findNewObject                   changed pixels -> largest connected shape on the board
  appeared                        placed or pulled out?
  _gone                           was a known knife taken?
  minKnifeArea                    the size floor and ceiling
KnifeCalibration                  lib/vision/knife_calibration.dart
  measureCalibrationKnife         the knife's area, contrast and the board's noise
  KnifeCalibration.minShare       0.4
entry_point.dart                  lib/vision/entry_point.dart
  isFaceOn                        short axis >= 0.9 x long axis
  faceOnEntry                     pixels nearest the bull
  GeometricEntryEstimator         steel pixels, axis, end away from outwardDirection
  outwardDirection                bull centre minus outer centre
TargetCalibration                 lib/vision/target_calibration.dart
  boundaries, outer, shape        the locked rings
TargetMapping                     lib/vision/target_mapping.dart
  toTarget                        pixel -> TargetPoint
TargetModel                       lib/scoring/target_model.dart
  scoreAt(point, bladeHalfWidth)  ring score with LineTouchRule
  TargetModel.katta()             the rings
```

---

# Today (the app on main)

## TargetModel: ring scoring (`lib/scoring/target_model.dart`)

**What it measures:** a `TargetPoint` (`x`, `y`, `distanceFromCentre`) against a list of `Ring` (`outerRadius`, `score`).

**The rings (`TargetModel.katta()`):**
- Bull: outer radius 0.2, scores 5.
- Ring 4: radius 0.4.
- Ring 3: radius 0.6.
- Ring 2: radius 0.8.
- Ring 1: radius 1.0.
- Outside radius 1.0: 0.

These are KATTA's sizes (10, 20, 30, 40, 50 cm across); IKTHOF's octagon face has the same sizes and scores.

**`scoreAt(point, {bladeHalfWidth = 0})`:** goes ring by ring from the centre out and returns the first ring the point is in.
- `LineTouchRule.higher` (used today, KATTA and IKTHOF): in the ring when `r - bladeHalfWidth <= outerRadius`. A point exactly on a line scores the higher ring.
- `LineTouchRule.lower` (WATL): in the ring when `r + bladeHalfWidth < outerRadius`.
- `bladeHalfWidth` is how far the blade reaches either side of the point, in normalised units. **The app never passes it**: only the debug target screen does. So in play the blade is a single point, and the line rule bites only on a point that lands exactly on a ring's radius, which the mapping below makes the point on a painted edge.
- IATF's "majority of the blade" rule is not built (backlog #3).

**What teaches it:** nothing. It is fixed by the sport. **Decides:** every score. **Accuracy:** pure arithmetic: the answer key's own point scores 100% (round 1 of [[15-play-simulation-findings]]).

## TargetCalibration and ring boundaries (`lib/vision/target_calibration.dart`)

**What it holds:** the locked board, in the upright camera image.
- `boundaries`: one fitted `Ellipse` per inner ring edge, keyed by normalised radius (0.2, 0.4, 0.6, 0.8).
- `outer`: the outer ellipse, radius 1.
- `outline`: four corners, only for a Quick draw board drawn round a square board.
- `shape`: `EllipseShape(outer)`, or `OutlineShape(outline)`. Throw detection asks the shape (`reach` is 0 at the centre, 1 at the edge).
- `imageWidth` and `imageHeight`: the size of the picture the ellipses were measured in. Everything is `rescaled` to the frame it is used in (the 320 px brightness frame or the full-size picture).

**What teaches it:** the ring finder (`ColourRingLocator`, `TappedTargetLocator`) and the user's drag-to-adjust. Locked once per session; the camera is not supposed to move (a shift of 2 px or more at the 320 px frame is flagged after a popup closes: see Design Decisions, Without jogging the camera).

## TargetMapping: pixels to normalised coordinates (`lib/vision/target_mapping.dart`)

**Why it exists:** hand-painted rings are not at the ideal radii (the reference board's are at 0.219 / 0.395 / 0.620 of the 0.8 edge, not 0.2 / 0.4 / 0.6). One overall stretch would mis-score a knife near a line.

**How `toTarget(pixel)` works:**
1. Take the ray from the bull's centre through the pixel.
2. `_rayToEdge` finds where the ray meets each painted edge's own ellipse (so perspective, with rings not quite concentric, is handled).
3. The pixel's distance is placed between the painted edges either side of it, and given the matching share of the radius between their ideal values.
4. Inside the bull the radius grows in proportion to distance; beyond the outer edge it carries on at the outermost ring's rate.

A point exactly on a painted edge therefore gets exactly that edge's ideal radius, and `TargetModel` scores the board as painted, line rule included.

## The new-shape classifier (`lib/vision/throw_classifier.dart`)

`classifyThrow(episode, calibration, knownKnives:, knifeMinArea:)` decides what a settled `MotionEpisode` was. It returns a `ThrowOutcome` (`kind`, `object`, `knownKnifeIndex`). `ThrowOutcomeKind` has six values: `stuck`, `bounceOut`, `boardVisit`, `sceneChanged`, `fellOut`, `nothing`.

**`NewObject`:** the changed pixels that form one connected shape, as indices into the brightness frame. `area` is the pixel count; `thickness` is the shorter bounding-box side; `centroid` is the mean.

**The order of the decision:**
1. The view was accepted as a new normal: `sceneChanged`.
2. Is it a visit? Someone stood at the board (`wasBlocked`), or the peak change was 10% or more of the region (`visitPeak` 0.10), or one shape of 3% or more of the region moved (`visitArea` 0.03).
3. If there is no before or after picture: a visit is `boardVisit`; otherwise `bounceOut` (when no peak shape was recorded, or it was at least `bounceShape` 0.12), else `nothing`.
4. A visit under 3 s (`minVisit`), where no one stood still and no known knife was taken, is someone passing: `nothing`.
5. `findNewObject` finds the shape: pixels changed by more than a threshold (the episode's `visitThreshold` after a visit, else its `threshold`), 8-connected, within `searchMargin` 1.5 of the board's edge, the largest one touching the board (reach 1.05). It re-aligns a small camera shift first (`bestShift`).
6. The shape is rejected (back to step 3's answer) if it is under 2 px thick, smaller than the floor, or larger than 6% of the board.
7. If it overlaps a known knife by at least 50% (`fellOutOverlap`) of the smaller area, and did not `appear`: `fellOut` (or `boardVisit` in a visit).
8. In a visit, a shape that did not `appear`, or a visit that took a known knife, is `boardVisit`. Otherwise a knife placed by hand stays `stuck`.
9. Otherwise `stuck`.

**`appeared(object, before, after)`:** compares each shape pixel with the unchanged pixels within 3 px, in both pictures. A placed knife stands out in the after picture, a pulled-out one in the before picture. It is how the app tells a knife arriving from a knife leaving, since a difference picture can't.

**Thresholds, and why** (all from [[Design Decisions]]):
- **Floor 0.25% of the board's area** (`minKnifeShare` 0.0025, never under 4 px; `minKnifeArea`): rendered knives show 0.3 to 1.4% of the board and are 4 to 16 px thick; noise never forms a shape that big.
- **Ceiling 6%** (`maxKnifeShare` 0.06): the largest real knife was 1.9%; the whole board re-exposing on the Live test recordings was 15%.
- **2 px thick:** a camera that moved slightly leaves a 1 px sliver along a ring edge.
- **`visitArea` 3%:** people are 4% or more of the region; knives at most 1.1%, but a knife flying close to the camera on the Quick draw clip reached 2.2%, so 3% (it was 2%).
- **`bounceShape` 0.12** (board lengths): every real throw moved a shape of 138 to 852 px on the target at full resolution; people at the picture's edge touched the target by 3 px at most.
- **`minVisit` 3 s:** a body filled the picture for 2.6 s on board 2; the shortest real collection took 3.9 s.
- **Motion thresholds** (`MotionDetector`): a pixel has changed at 6 x the learned noise, at least 12 levels; each frame pair sets its own floor of 5 x noise; the settled before and after comparison uses 3.5 x noise (`settledNoiseFactor`); after a visit 5 x (`visitThreshold`).

## The calibration knife's 40% rule (`lib/vision/knife_calibration.dart`)

**Why:** a slim knife thrown straight, seen from the throwing line in flat light, is smaller than the fixed 0.25% floor and was scored as a bounce-out. Simulator, ticket 13: slim knives on Mark's boards in overcast light, 2 of 15 found at the fixed size, 15 of 15 at 40% of the calibration knife's; no false throws.

**`measureCalibrationKnife(emptyBoard, withKnife, calibration)`:**
1. Re-align a small shift (`bestShift`).
2. Measure the board's noise away from the bull: the median absolute difference on the ring 0.6 to 0.95 of the way out, times 1.4826, at least 1.0.
3. Changed pixels: those over `max(6, 4 x noise)`, within 0.45 of the board's reach.
4. The largest connected shape that reaches the bull's middle (reach 0.12). It must be at least 16 px (`minShapeArea`: an 8 to 9 px noise speck was taken for the knife on a simulated board), with median contrast at least 3 x noise.
5. `minArea = min(floor, max(4, 0.4 x knifeArea))`. `KnifeCalibration.minShare` is 0.4. **Never above the usual floor**, so a big calibration knife (in sun, with its shadow) changes nothing.

**`ThrowWatcher._lookForKnife`:** looks every 400 ms (`knifeCheckInterval`) while the board is still (`WatchState.watching`); the knife must be seen twice running (`knifeSightings`), and not be bigger than 6% of the board (`maxCalibrationKnifeShare`: a person standing still isn't a knife). It is taken out when the shape falls under 30% of what was seen. `ThrowTracker.knife` then passes `knife.minArea` to `classifyThrow` as `knifeMinArea`, for frames of the same width only.

**What it teaches today:** the knife's **size** only. (The prototype wants it to teach the shadow too.) Kept an hour across sessions on the same locked boards (`KnifeCalibrationKeeper`).

## Entry tools: where the blade went in (`lib/vision/entry_point.dart`)

`EntryEstimate` carries `point` (image pixels), `axis` (unit direction, entry to handle) and `knifePixels`.

### `isFaceOn(calibration, ratio: 0.9)`
The outer ring's short axis is at least 0.9 x its long axis. The Live test recordings, filmed from the throwing line, are 0.95 to 0.97; the intended mount, 45 degrees to the side, is about 0.7. **This is the switch** between the two estimators.

### `faceOnEntry(knife, calibration)` (face on)
- **Input:** the classifier's `NewObject`, in the 320 px frame; the output is in the calibration's pixels.
- **How:** the distance of each knife pixel from the bull centre; take the pixels within 1 px of the 2nd percentile distance (ignoring strays); the entry is their centre. `axis` points from the entry to the shape's centroid.
- **Why nearest the bull:** a camera in front of the board sees anything sticking out lean away from the point it looks along, roughly the bull, so the pixels nearest the bull are where it went in. It is also the line rule (a blade on a line scores the higher ring).
- **Accuracy:** on the dusk Live test, boards about 245 px, 16 of 19 knives exactly as Nigel scored them. All three misses score too high (shadow).

### `GeometricEntryEstimator` (side view; `findKnifeEntry` off the UI thread)
- **Input:** the full-size before and after pictures (`uprightFullRgb`, up to 1920 px; the before picture refreshed every second, `beforeRefresh`) and the calibration.
- **How:**
  1. Changed pixels by **colour** (largest channel difference over `threshold` 20, re-aligned, 2 px tolerance), within 1.5 x the outer ring; the largest shape touching the board.
  2. Keep the **steel** pixels: saturation under 0.3 (`steelSaturation`), brightness at least 35. A shadow keeps the board's hue, a knife is grey. If too little is grey (under 25% of the shape, or under 6 px), the whole shape is used.
  3. The steel's principal axis is the knife's line.
  4. Point the axis out of the board with `outwardDirection`, and take the 2nd percentile end along it: the blade's end. The entry is the centre of the pixels within 2 px of that end.
- **Accuracy:** 5 to 9 of 19 on the Live recordings, the worst of the simple choices, because its tilt cue is noise on a face-on board.

### `outwardDirection(calibration)`
A unit vector in the image meaning "out of the board, towards the thrower": from the outer ellipse's centre towards the bull's centre. A tilted circle's centre appears shifted towards the board's far side, and a stick standing out of the board leans that way. If the two centres are almost the same (under 0.5% of the long semi-axis), it falls back to the outer ellipse's short axis.

### How `ThrowWatcher` picks (`_onEpisode`)
1. The outcome is `stuck` and `findEntry` is false (a Quick draw board drawn round by finger): no entry, timed only.
2. `stuck` and `isFaceOn(calibration)`: `faceOnEntry(outcome.object!, calibration)` at once.
3. `stuck` otherwise: the episode waits for the next frame (`_awaitingAfter`); `_finishStuck` converts it to a full-size picture, compares it with the kept before picture and runs `GeometricEntryEstimator` in `compute`.
4. Anything else is reported without an entry.

The point then goes through `TargetMapping.toTarget` and `TargetModel.scoreAt`. A tap on the locked board (Calibrate, Find target) scores the same way.

## Known weaknesses today

### Shadows (Gap 3 in [[03-vision-gap-inventory]])
- `faceOnEntry` takes the pixels nearest the bull, and a shadow is "new" too. `GeometricEntryEstimator` filters by steel, `faceOnEntry` does not. A shadow pointing at the bull pulls the entry inwards by up to its length, so the throw scores too high. Nigel saw it on the Samsung (2026-12-07): sun on the left, a knife in ring 3 or 4 on the left, scored 5 instead of 3.
- Dusk Live test: 16 of 19 exact, all 3 misses too high.
- Simulator (round 1, 4,320 knives, 6 suns): today's rule is **58%** exact on a full-size board and **65%** on a small one; high sun 47%; Nigel's case, a straight knife on the sunny side, **11%**. The rule is also poor on slanted knives (the knife's own body leans over the rings nearer the bull), which is a second problem apart from shadow.

### The 320 px frame
- Motion and the classifier work on a brightness frame about 320 px wide. A board is then only about 56 px across on the simulated scenes (round 1); on the 140 px copy of the Live recordings the rings were only about 8 px apart.
- Round 1: the same `faceOnEntry` rule at full resolution got **68%** against **58%** at 320: the frame alone costs about 10 points.
- A knife's tip and the start of its shadow are a pixel or two wide at 320. Colour and steel tests need the full-size picture, as `GeometricEntryEstimator` already uses.
- `faceOnEntry` is the face-on path, and it stays on the 320 px frame.

### Other limits
- The blade is a point (`bladeHalfWidth` is 0 in play).
- A knife thrown straight at the camera hides its own entry: Nigel's rule is "if it's obscured, it's likely the score you can see".
- The throw scores are checked only on two boards of recordings (the Live test) and on the simulated scenes; nothing on Mark's boards yet.

---

# The prototype toolbag (not in the app)

> **Prototype: not in the app, and may change.** It lives on the branches `prototype/shadow-entry` (the harness, rounds 1 to 5) and `prototype/scoring-check` (the library and the Scoring check screen, rounds 5 to 7; latest commit `1535aba`). Nothing in `lib/` on `main` uses it. Every number is from **simulated scenes** (no real footage yet, no twin: [[05-simulator-fidelity-check]]), so it shows direction, not frequency. The trust bar is 95% of throws scoring exactly. **A diagnosis of high-sun, 30 degree pitch failures is in progress:** the committed code (`1535aba`) accepts a bend of 20 to 160 degrees and still needs the bend near the knife's ends; an uncommitted change in the worktree `C:\dev\flutter_projs\thrower_app-shadow-prototype` accepts up to 168 degrees and takes a clear bend wherever it lies. Results in [[15-play-simulation-findings]]; the figures for the uncommitted change are marked below.

**Where the code is:**
- `lib/scoring_check/round7.dart`: `estimate7`, `fitTwoRays`, `colourChange`, the weights and the bend limit.
- `lib/scoring_check/shadow_rules.dart`: `learn2`, `estimate2`, `newShapeMerged`, `darkeningNear`, `noiseLevel`, `isFaint`, `lineMeeting`, `Learned.isShadow`.
- `lib/scoring_check/board_geom.dart`: the lean from the locked board.
- `lib/scoring_check/scoring_check.dart` and `lib/ui/scoring_check_screen.dart`: Setup, Camera, Simulation, Scoring check (a beta build for Nigel's phone).
- `test/prototype/shadow_lib.dart` and `shadow_round2` to `shadow_round7_test.dart`: the harness (PC), with the results as `.md` and `.csv`.

## Two kinds of tool

- **Deterministic:** decides on its own when its evidence is clear (a gate), and says nothing otherwise.
- **Weighted vote:** gives a signed vote for one end of the knife; the votes are added up with weights fitted by logistic regression on the fitted scene sets (`round7_votes.py`).

Some tools are neither: they prepare the pixels (change threshold, faint pixels, merging, the full-size crop, the shadow's look).

## The summary

- **Noise-based change:** taught by the calibration photos; prepares pixels; no decision.
- **Leave out barely-changed pixels:** taught by nothing (8% band); prepares pixels.
- **Merge nearby parts:** taught by the locked board's ring size; prepares one object.
- **Full-size entry crop:** taught by nothing; the picture the rest runs on.
- **Shadow's look (colour labels):** taught by the calibration knife; labels pixels knife or shadow.
- **Two-line fit:** taught by the shadow's look (to say which line is the knife); finds the bend.
- **Bend angle:** deterministic when clear (20 to 160 degrees committed); also a vote (weight 7.1 raw).
- **Line crossing:** deterministic fallback; also a vote (4.2 raw).
- **Lean from the locked board:** taught by the locked board's shape (and the calibration knife's length); deterministic for a straight knife; a vote (1.5 raw).
- **Contact darkening:** taught by nothing (a margin of 0.015); a vote (80.1 raw, the biggest).
- **Which line is the knife:** a vote (1.2 raw).
- **Flat-light fallback:** deterministic, when the calibration knife cast no shadow.
- **Flat-light contact (round 8):** contact darkening down to a margin of 0.008 for a slanted knife in flat light; deterministic.
- **Width taper (round 8, Nigel's idea):** taught by the calibration knife (which end of its picture is in the board, and whether that end looks narrower or wider); deterministic in flat light when one end is clearly narrower (gate 0.5); not used in sun (a coin toss there).
- **Colour cue:** tried, dropped.
- **Shadow direction from the calibration knife:** tried, dropped (overfits).

## Tool by tool

### Noise-based change threshold (round 3)
- **Measures:** the 3 x 3 mean of the largest channel difference between the empty board and the picture (`smoothDiff`).
- **Taught by:** the calibration photos. `noiseLevel` takes the 99.5th percentile of that difference on the board away from the calibration knife (0.75 to 1.4 outer radii from the bull, leaving out anything that changed by 20 or more), times 1.6 (`smoothFactor`), at least 4. A pixel also counts as changed if it passes this smoothed level, not only the plain colour change of 20.
- **Kind:** prepares pixels; decides nothing.
- **Gate:** used only when a ring is at least 22 px wide in the picture (`smoothMinRing`, and the locked board gives it): on a small board it blurs the shadow's edge.
- **Why:** mirror steel shows the board behind it, so pixel by pixel it hardly changes the picture and came out as a few faint scraps.
- **Caveat:** the factor 1.6 and the 22 px are fitted to the round 3 scenes.

### Leaving out barely-changed pixels (round 3)
- **Measures:** whether a pixel's own colour hardly changed: every channel's after over before ratio within 8% (`faintBand` 0.08, `isFaint`). Such pixels are in the shape only through the smoothed change (a rim).
- **Taught by:** nothing; a fixed band.
- **Kind:** prepares pixels: counted as neither knife nor shadow.
- **Why:** a black knife's faint rim joined the cast shadow, so the knife grew a tail along it and the tail's far end was picked.

### Merging nearby parts (round 2)
- **Measures:** `newShapeMerged`: changed pixels (colour or smoothed) within 1.5 x the board's edge; connected parts of 3 px or more; the largest that touches the board, plus any other part within `gap = max(3, 0.3 x ringPx)` px of what is kept, repeated until nothing more joins.
- **Taught by:** the locked board (its ring width, `ringPx = outer.semiMinor x scale x 0.2`).
- **Kind:** prepares one object (knife and shadow together).
- **Why:** in high sun the grey knife was a separate, fainter patch from its shadow, so the largest shape was the shadow alone.

### The full-size entry crop (round 2)
- **Measures:** nothing: it is the picture the tools run on. Motion is still found on the 320 px frame; only the entry is found on a crop round the shape at the camera's resolution.
- **Taught by:** nothing.
- **Accuracy by stream width** (round 2): today's rule at 320 px, **58%**; the new rule at 640 px **86%** (crop about 13,200 px), at 1080 px **92%** (about 38,500 px), at 1920 px **96%** (whole board). PC time 0.4 to 2.8 ms per throw; a phone is guessed at 3 to 10 times slower. The crops are large in low and high sun because they include the long shadow.
- **Note:** the Scoring check app runs the rule on lossless full-size frames. The real app would need the full-size picture kept for the stuck knife; `GeometricEntryEstimator` already does that for the side view.

### The shadow's look (round 2, on the board face only)
- **Measures:** the median after over before ratio per channel over the calibration knife's shadow pixels (`Learned.shadowRatio`). A pixel is shadow if it is darker with the board's own hue: the brightness factor between 0.55 and 1.6 of the learned ratio, the hue within a tolerance of `max(0.06, 1.5 x the 95th percentile spread)`, the brightest channel under 0.95 of before. Hue is judged only on channels at least 45 bright (`hueFloor`); dark paint's smaller values are noise.
- **Taught by:** the calibration knife (the shape beyond the bull). Learned on the board face only (reach at most 1.0): where a shadow runs onto bark or the fence, a surface facing another way darkens differently.
- **Kind:** labels pixels, which the two-line fit and contact darkening use.
- **Flat light:** if the shadow is under 0.4 of a ring from the bull, or reaches under 0.8 of a ring, there is no shadow to learn (`Learned.u` is null): the **flat-light fallback** below.

### The two-line fit and the line rule (rounds 6 and 7)
Nigel (round 7): "both knife and shadow should always be a line."

**The line rule (round 6, `lineMeeting`):** fit a line to the knife pixels and one to the shadow pixels (`fitLine`, the principal axis, with its extent from the 2nd to the 98th percentile). The entry is where the two lines meet, when all of these hold:
- they cross at 25 degrees or more (15 degrees cost black knives in sun from the upper right);
- the meeting point is at an end of both lines (within the larger of the gap or 25% of the length of the end);
- the knife line is at least 4 px long and the shadow line at least 0.4 of a ring.

**The two-line fit (round 7, `fitTwoRays`):** the changed shape is fitted as two rays from one point (the bend), before any pixel is labelled.
1. For each candidate bend point, take the two strongest directions from it (a 90 bin histogram of directions, smoothed; the second at least 24 degrees from the first).
2. Count the second line only if it holds at least 1.5% of the pixels (`twoRayMinShare`; at 8% most short knives were missed).
3. Score each bend by the mean distance of the pixels to the nearer ray, capped at `max(2, 0.15 x ringPx)` px so reflections and stray blobs don't pull the fit. The bend that leaves the fewest pixels off a line wins. Search: about 80 of the shape's own pixels, then a 1 px grid of plus or minus 4 round the best.
4. Of the two lines, the one with the smaller share of shadow-coloured pixels is the knife.
- **Measures:** the bend point `j`, each line's direction, length and share of shadow colour, and the **bend angle** between them (0 means lying on each other, 180 one straight line).
- **Taught by:** the shadow's look (for which line is the knife only). The geometry itself needs nothing.
- **Kind:** the fit prepares; the bend it finds decides (below).

### The bend angle (round 7, Nigel's idea)
- **Measures:** the angle between the knife line and the shadow line at the bend. The bend is the cut, where blade and shadow start.
- **Taught by:** nothing.
- **Kind: deterministic when clear.** A bend from 20 to 168 degrees (`bendClear`) is clear, and a clear bend is the entry wherever it lies (commit `09b0882`, 2026-12-08). The limit was 160 degrees until the throw 26 diagnosis: in high sun a knife pitched 30° rises almost in line with its straight-down shadow, measuring 158–171°, and 17 such throws were missed; now 1.
- **How it decides:**
  - Straight knife (its picture no longer than 0.8 x the lean's length plus 3 px): a clear bend is the entry; otherwise the knife's end against the lean.
  - Slanted knife: the cues vote for the knife's end (below), and the bend is the entry if it is within 0.8 of a ring of that end (committed code).
- **Also a vote:** weight 7.1 raw (4.1 per standard deviation in the findings), decides 2% of slanted ends, right 99%.
- **How often it decides, and accuracy** (held-out scenes, full size):
  - 32% of throws, **97.5% exact** (round 6 scored 91.6% of those).
  - On a straight knife: 8% of throws, **96.8%** (round 6: 73.2%).
- **Throw 26** (steel, high sun, pitch 30 degrees, the fitted set): in high sun the shadow falls straight down, so a knife pitched up rises from the cut nearly in one line with its shadow. The fit found the bend within 0 to 3 px of the true entry on all of them, but measured 158 to 171 degrees, past the 160 limit, so the votes picked a point up the blade. 17 of the 120 high-sun, pitch 30 throws (steel 10, paracord 6, black 1). With the 168 limit and the bend taken wherever it lies: **17 misses became 1**; held-out full steel 95.7% to 96.8%, cord 92.5% to 92.6%, black 95.0% to 96.0%. Limits of 172 degrees or more broke the 1 point rule. Making the bend also show a colour change between the two lines did not help.

### Round 6's line crossing (the line rule as a tool)
- **Measures:** where the knife's fitted line meets the shadow's fitted line (as described above).
- **Taught by:** the shadow's look (which pixels are shadow).
- **Kind:** deterministic fallback after the vote (if its point is within 0.8 of a ring of the chosen end); also a vote, weight 4.2 raw (2.0 per standard deviation), decides under 1% as a vote.
- **How often it decides:** 4% of throws as the step; **unchanged** by round 7.
- **Round 6 gain:** held-out full steel 92% to 94%, cord 89% to 91%, black 91% to 93%; Nigel's slanted-to-the-sun case steel 88 to 93%, cord 90 to 93%, black 79 to 85%.
- **Why it exists:** the thin blade tip is lost (29% of round 5's misses: it reads as shadow, 12 of the 29 pixels round it) and another 22% sat off along the knife line.

### The lean from the locked board's shape (round 5)
- **Measures:** which way a knife standing straight out of the board leans in the picture, at that knife's own position (not one lean for the whole board). A knife in front of a camera leans away from the point on the board straight in front of the camera, which with a phone 0.5 m to the side is off the board.
- **How:** the locked outer ring and the bull give the board's plane (the plane through the bull's ray on which the outer ring, cast back, is a circle centred on the bull), with a pinhole camera, the principal point at the picture's centre and an assumed 70 degree field of view (`assumedFovDeg`; 60 to 80 changes only the length, by up to 15% at 80). The lean is the image of the board's normal at the knife's position (`BoardGeom.leanAt`).
- **Taught by:** the locked board's shape. The calibration knife sets the lean's **length** if its own lean agrees within 15 degrees (`agreeDeg`), and is a cross-check; otherwise the nominal 0.6 x the outer ring's radius is used (`nominalOut`). The knife disagreed by more than 15 degrees in 7 of 72 normal sets and 6 of 42 tilted sets (mid-right or low sun, or a small board); the board's direction was used then.
- **Accuracy of the direction:** within 2 degrees of the truth for every tilt tried (face on, leaning back 10, 20, 25 degrees, turned). A board turned the other way by 25 degrees (34 degrees from the camera's line of sight, over the trust bar's 25) fails for every lean variant: a viewing-angle limit.
- **Kind:**
  - **Deterministic for a straight knife** with no clear bend: the entry is the knife's end against the lean (`againstLean`). 12% of held-out throws, unchanged by round 7.
  - **A vote** for a slanted knife, weight 1.5 raw (0.8 per standard deviation), decides 4% of slanted ends, right 55%.
- **Gain:** 0 to 2 points overall, up to 18 on the slant toward the sun (fitted set), 0 to 5 held-out.
- **Caveat:** the principal point is assumed at the picture's centre: true of the full frame, not of a digitally zoomed or cropped picture.

### Contact darkening (round 3)
- **Measures:** how much darker the board got (1 minus after over before brightness, averaged) in a small disc round each end of the knife (radius `max(3, 0.18 x ringPx)`), leaving out the knife's and the shadow's own pixels (`darkeningNear`). The board darkens round the cut (the contact shadow, and in sun the start of the cast shadow) while the handle end is in the air.
- **Taught by:** nothing: a margin of 0.015 (`contactMargin`) below which it says nothing.
- **Kind:** **weighted vote**, weight 80.1 raw (2.7 per standard deviation), the biggest. As a slanted knife's first cue, it decides **9%** of slanted ends, right **87%**. Replaced round 2's colour and width cues.
- **Robust to its guess:** the simulator's contact shadow strength is a guess, but 0.5 to 2 times it gave 89 to 92%.
- **Weak spot:** a black knife in some suns darkens the board about as much as its shadow does (ratio about 0.51), so most of it is labelled shadow.

### The colour cue (rounds 1 to 3, dropped)
- **Measures:** the steel end is the blade (grey end against the handle), and later "colour change along the line when there is no clear angle" (`colourChange`, round 7).
- **Why dropped:**
  - Round 3: the cue leaned on the simulator's perfectly grey steel. Realistic mirror steel reflects the sky and the board, so the end that reflected the sky, often the handle, was picked.
  - Round 7: the colour change along the line cost cord knives 1.8 points; the colour labels of black knives and shadows are too alike. Steel and width were wrong more often than right.
- **Status:** dropped for now. It could come back if real footage shows knives that split cleanly by colour.

### Shadow direction from the calibration knife (rounds 1 to 7, dropped, overfits)
- **Measures:** the shadow's direction and length from the calibration knife (Nigel's proposal, 2026-12-07). Method C subtracted the length from the shadow's tip.
- **Results:** round 1 method C **46%** overall; 94% on a straight knife on the sunny side but 3% on a knife slanting to the sun, because a slanted knife's shadow is a different length. Round 2's "end nearer the shadow's start" was fooled when a knife lies over its own shadow. Round 4's G4 and G5 (count the cast shadow when contact can't decide) helped slanted-to-the-sun cases but cost 2 to 4 points overall, or black knives 2.5 to 3.6 in right-hand suns. Round 7's "shadow direction and shadow next to each end" helped the fitted suns but cost held-out (end right 87% to 84%).
- **Lesson:** the shadow's **look** (what teaches the labels) is kept; its **direction** overfits to the scenes it was tuned on.

### The flat-light fallback (round 7)
- **Measures:** whether the calibration knife cast a shadow at all.
- **Rule:** when it did not (`l.shadow.u == null`), round 6's answer stands: the line crossing, else the lean end. Using the bend there cost cord on the small board 2.2 points.
- **Kind:** deterministic. Decides **22%** of held-out throws, unchanged by round 7.
- **Round 8:** for a slanted knife in flat light, two steps now come before round 6's answer (below).

### Flat-light contact and the width taper (round 8)
Nigel, 2026-12-08, on paracord in overcast light, slant 30°: "As there is no shadow, is it possible to see the width change? The narrow end, if there is one, is the tip in the board."
- **Width (`endWidths`):** per 1 px slice across the knife's axis, the outer extent (so a handle's holes and a cord's weave don't thin it), then the median over the slices in each end's 30% of the length.
- **Taught by the calibration knife (`Learned2.taper`):** its width at the board end over its width at the far end. In these scenes the board end looks **wider** (1.14 to 1.27 in flat light), so "the narrow end is the tip" was wrong more often than right (26 to 48%). Signed by the calibration knife, it is right 64 to 78% when one end is clearly narrower. A calibration knife with no clear taper (within 10%, as a spear's) gives no vote.
- **Flat-light contact:** in flat light, weak contact darkening (between 0.008 and round 3's 0.015) still pointed to the right end more often than the lean did. It fixed 6 of the 7 paracord overcast slant-30° misses; the taper on those was weak (under 0.22) and pointed both ways: a cord handle looks as wide as the blade.
- **The order, slanted knife in flat light:**
  1. Contact over 0.015: round 6's answer.
  2. Contact over 0.008: that end ("contact (flat light)").
  3. The calibration-signed taper over 0.5: that end ("width taper (flat light)").
  4. Otherwise round 6's answer.
- **How often (held-out):**
  - flat-light contact decides 277 throws, 69% exact;
  - the taper decides 60, 70% exact;
  - round 6's answer the other 2,485, 82% exact.
- **In sun:** the taper was right 46 to 55% on slanted knives with no clear bend, so it isn't used there.
- **Kind:** deterministic when clear. As a weighted vote it added nothing: logistic weight near 0.4, end right 80.3% to 80.6%.
### The vote order and how ties break (`estimate7`)
The order of `estimate7`, as committed:
1. No knife line found (`ends` is null): round 6's answer, step "round 6 (no knife line)".
2. Flat light: round 6's answer; for a slanted knife, first the flat-light contact (over 0.008), then the width taper (over 0.5), as above.
3. Straight knife (length at most `leanLength x 0.8 + 3`): a clear bend, else the end against the lean.
4. **Slanted:** compute the five cues and add them.
   - `vote = 80.07 x vContact + 1.501 x vLean + 7.139 x vBend + 4.171 x vMeet + 1.18 x vRays`.
   - Each cue is positive for the knife's end `a` (the low end along the axis), `b` the other end.
   - `vContact` is the darkening near `a` minus the darkening near `b`. `vLean` is how far `b` is along the lean minus how far `a` is, over the knife's length. `vBend` and `vMeet` are how much nearer `a` is than `b` to the bend or the line crossing, over the length (the bend counts only if clear). `vRays` is positive when the knife line's far end (its handle end) is nearer `b`, times how different the two lines' shadow shares are. `vLean` is positive when `a` is the end against the lean.
   - **`vote > 0` picks `a`, otherwise `b`.** An exact zero goes to `b`; with continuous cues a tie almost never happens. There is no other tie rule.
5. The answer: the bend if clear and within 0.8 of a ring of the chosen end; else the line crossing if within 0.8 of a ring of the chosen end; else the chosen end itself ("voted end").

The Scoring check draws the knife line (pink) and the shadow line (yellow) and says which step chose the entry.

## Results, round by round

All of it on simulated scenes. "Held-out" scenes are ones the settings were never tried on. Exact means the right ring.

**Today's rule on the same scenes:** held-out full 52% (steel), 56% (cord), 59% (black); small 65, 64, 65%. On the phone: all full 50%, small 53%.

**Held-out, full size, exact:**
- Round 3 (fitted, not held-out): steel 95%, cord 92%, black 93%.
- Round 4 (held-out, round 3's rule unchanged): 91, 88, 91%.
- Round 5 (board lean): 92, 89, 91%.
- Round 6 (line crossing): 94, 91, 93%.
- Round 7 (two lines and votes): 95.7, 92.5, 95.0%.
- Round 7 plus the throw 26 change (`09b0882`): 96.8, 92.6, 96.0%. Phone Scoring check: full 97%, small 86%.
- Round 8 (flat-light contact and width taper): 97.1, 92.7, 96.1%.

**Held-out, small board (about 150 px), exact:** round 6 76, 70, 76%; round 7 82.7, 74.7, 82.5%; with the throw 26 change 83.8, 75.5, 83.1%; round 8 83.8, 76.6, 84.1%. The small board passes nowhere.

**Overcast, slanted (fitted, full), round 7 to round 8:** steel 99.1 to 100%, cord 97.2 to 99.1%, black 98.8 to 99.7%. Small board: 73.4 to 72.8, 81.2 to 80.9, 82.2 to 81.9%.

**Wrong-end misses** (held-out): full board 241 to 132; small board 694 to 525.

**The phone's tallies** (today, round 6, round 7): all throws full 50, 92, 95%; small 53, 77, 84%.

**Round 9, photo-real (Blender) scenes, held-out, both rules unchanged** (624 throws, full framing; [[15-play-simulation-findings]]):
- Today's rule 53.0%; New rule **69.2%** (mostly too low).
- By light (New): high sun 83%, sun 69%, low sun 67%, overcast 57%.
- By step: a clear bend 82%; the voted end **47%** (it often picks the handle's end).
- Misses: 55 the wrong end, 46 the blade's width (the higher-ring rule), 88 smaller.

**Round 10, a learned entry finder (prototype, not a tool in the vote)** ([[15-play-simulation-findings]] → round 10 on the desktop; `tool/learned_entry/` on `prototype/scoring-check`):
- Two small networks trained on photo-real scenes (one finds the entry roughly, one marks the blade's cut), scored against perspective-correct rings.
- Held out, cameras never seen, day and night: **95.4% and 96.5%**; batch 2 96.2% (the New rule 69.6%); 96.0% over all three (`r10f_f`).
- Throws more than 1 px from a ring line: 98–98.5%. A cut crossing a line by under 1 px is a coin flip at this framing.

**Against the trust bar (95% exact):** full-size steel and black pass overall at round 7; cord does not (92.5%); the small board does not. The weak cases are slanted knives toward the sun and black knives in some suns.

## What is not known

- **No real footage.** Everything here is simulated, with steel and paint made to look like Nigel's photos but not checked against real knives.
- **Photo-real scenes cut it to 69%** (round 9). A learned finder reaches 95–96% on the same kind of scenes (round 10), but hasn't seen real footage either. Which end of a real knife reads darker, and how wide its shadow and blade look, decide whether the end vote can be trusted.
- **Fitted to the scenes.** The noise factor (1.6), the rim band (8%), the contact margins (0.015; 0.008 in flat light), the taper gate (0.5), the 22 px smoothing limit and the vote weights were tried on the fitted scene sets; the held-out numbers are the honest ones.
- **Small boards** need more pixels on the board, or a different rule.
- **The full-size picture** would have to be kept and processed on the phone; timing there is a guess.

See also: [[Design Decisions]] (Throw Detection on Real Footage), [[Glossary]] (bend angle, contact darkening, lean, noise-based change, two-line fit, deterministic tool against weighted vote), [[Data Flow]], [[story-checkpoint-calibration-knife]], [[13-calibration-knife]].
