# PROTOTYPE: shadow entry, round 5: the lean from the locked board's shape (2026-12-08)

Reset plan ticket 15. `board_geom.dart` fits the board's plane from the locked outer ellipse and the bull:
a plane through the bull's ray where the outer ring, cast back, is a circle round the bull (pinhole camera,
principal point at the picture's centre, focal length from an assumed horizontal FOV across the full frame).
A knife straight out of the board then leans along the image of the normal at its own position.

Variants (`shadow_round5_test.dart`, VARIANTS): knife (round 3), board@FOV (a: board only, knife out 0.6 x the
outer ring's radius), boardscale@FOV (b: board direction; the calibration knife sets the length when its lean
agrees within 15°). G3 = round 3's rule under that lean; G5 = round 4's slant-toward-the-sun candidate (ALIGN 0.95).
Settings: SKIPSHADOW=1 CONTACT=0.015 FAINT=0.08 SMOOTH=1 SMOOTHMINRING=22.

Tilted set: `prototype/simulator` `shadow_entry5.py`: cord and black, suns low-left, mid-right, dull, board leaning
back 10/20/25° or turned 10/20/25/-25°, 120 throws per set, full size.

## Direction at the bull vs the truth (cord, dull), by assumed FOV (true 66°)

- face | fov 60: err 1.9° len 17.5/16.7 tilt 11.5 | fov 66: err 1.9° len 16.7/16.7 tilt 10.9 | fov 70: err 1.9° len 16.1/16.7 tilt 10.4 | fov 80: err 1.9° len 14.3/16.7 tilt 9.2
- pitch10 | fov 60: err 0.0° len 24.3/23.6 tilt 16.1 | fov 66: err 0.0° len 23.6/23.6 tilt 15.5 | fov 70: err 0.0° len 23.1/23.6 tilt 15.1 | fov 80: err 0.0° len 21.3/23.6 tilt 13.7
- pitch20 | fov 60: err 0.0° len 37.0/36.6 tilt 25.0 | fov 66: err 0.0° len 36.6/36.6 tilt 24.6 | fov 70: err 0.0° len 36.2/36.6 tilt 24.2 | fov 80: err 0.0° len 34.9/36.6 tilt 23.1
- pitch25 | fov 60: err 0.7° len 43.3/43.0 tilt 29.6 | fov 66: err 0.7° len 43.0/43.0 tilt 29.3 | fov 70: err 0.7° len 42.7/43.0 tilt 29.0 | fov 80: err 0.7° len 41.7/43.0 tilt 28.0
- yaw10 | fov 60: err 1.3° len 12.4/11.5 tilt 8.1 | fov 66: err 1.3° len 11.5/11.5 tilt 7.5 | fov 70: err 1.3° len 11.0/11.5 tilt 7.1 | fov 80: err 1.3° len 9.5/11.5 tilt 6.1
- yaw20 | fov 60: err 1.0° len 22.0/21.2 tilt 14.4 | fov 66: err 1.0° len 21.2/21.2 tilt 13.9 | fov 70: err 1.0° len 20.6/21.2 tilt 13.4 | fov 80: err 1.0° len 18.8/21.2 tilt 12.1
- yaw25 | fov 60: err 0.0° len 28.4/27.8 tilt 18.8 | fov 66: err 0.0° len 27.8/27.8 tilt 18.3 | fov 70: err 0.0° len 27.3/27.8 tilt 17.9 | fov 80: err 0.0° len 25.6/27.8 tilt 16.6
- yaw-25 | fov 60: err 0.0° len 49.0/48.8 tilt 34.2 | fov 66: err 0.0° len 48.8/48.8 tilt 33.9 | fov 70: err 0.0° len 48.6/48.8 tilt 33.7 | fov 80: err 0.0° len 47.8/48.8 tilt 32.8

### Round-3 rule by lean variant, full / small

| Set | Knife | knife | board@70 | boardscale@70 | boardscale@60 | boardscale@80 |
|---|---|---|---|---|---|---|
| fitted | steel | 95% / 81% | 95% / 81% | 95% / 81% | 95% / 81% | 95% / 81% |
| fitted | cord | 92% / 80% | 93% / 80% | 93% / 81% | 93% / 81% | 93% / 81% |
| fitted | black | 93% / 79% | 93% / 80% | 93% / 80% | 93% / 80% | 93% / 80% |
| held-out | steel | 91% / 73% | 92% / 74% | 92% / 74% | 92% / 73% | 92% / 74% |
| held-out | cord | 88% / 69% | 89% / 68% | 89% / 67% | 89% / 68% | 89% / 67% |
| held-out | black | 91% / 76% | 91% / 75% | 91% / 76% | 91% / 76% | 91% / 76% |

### held-out by sun, full: knife → boardscale@70

| Sun | steel | cord | black |
|---|---|---|---|
| dull | 95% → 95% | 94% → 94% | 98% → 97% |
| front-right | 91% → 91% | 86% → 87% | 89% → 89% |
| hazy-left | 92% → 92% | 89% → 89% | 95% → 94% |
| low-left | 93% → 94% | 89% → 90% | 88% → 88% |
| mid-right | 87% → 89% | 85% → 86% | 87% → 88% |
| steep-left | 89% → 90% | 87% → 88% | 88% → 88% |

### fitted by sun, full: knife → boardscale@70

| Sun | steel | cord | black |
|---|---|---|---|
| high | 92% → 92% | 93% → 93% | 93% → 94% |
| left | 95% → 96% | 91% → 92% | 91% → 92% |
| overcast | 99% → 99% | 97% → 98% | 99% → 99% |
| right | 95% → 95% | 92% → 92% | 94% → 94% |
| upper-left | 92% → 93% | 91% → 93% | 89% → 91% |
| upper-right | 94% → 95% | 89% → 91% | 90% → 91% |

### Held-out by slant, full: knife → boardscale@70

| Slant | steel | cord | black |
|---|---|---|---|
| straight | 93% → 93% | 95% → 96% | 96% → 96% |
| 10° | 95% → 95% | 94% → 95% | 92% → 92% |
| 22° | 90% → 92% | 89% → 89% | 92% → 91% |
| 35° | 88% → 88% | 81% → 82% | 86% → 86% |

### Calibration knife vs board direction (sets where they disagree > AGREE)

- board@70: 13 of 114 sets disagree; fitted tilt 7.1–33.7°; disagreeing: black full mid-right (48°), black full steep-left (25°), black full yaw-25__mid-right/ (58°), black full yaw10__mid-right/ (38°), black small front-right (167°), cord full left (17°), cord full pitch25__mid-right/ (26°), cord full upper-left (16°), cord full yaw-25__mid-right/ (62°), cord full yaw10__low-left/ (34°), cord full yaw10__mid-right/ (27°), cord small front-right (166°), steel small hazy-left (15°)
- boardscale@70: 13 of 114 sets disagree; fitted tilt 7.1–33.7°; disagreeing: black full mid-right (48°), black full steep-left (25°), black full yaw-25__mid-right/ (58°), black full yaw10__mid-right/ (38°), black small front-right (167°), cord full left (17°), cord full pitch25__mid-right/ (26°), cord full upper-left (16°), cord full yaw-25__mid-right/ (62°), cord full yaw10__low-left/ (34°), cord full yaw10__mid-right/ (27°), cord small front-right (166°), steel small hazy-left (15°)
- boardscale@60: 12 of 114 sets disagree; fitted tilt 8.1–34.2°; disagreeing: black full mid-right (48°), black full steep-left (25°), black full yaw-25__mid-right/ (58°), black full yaw10__mid-right/ (38°), black small front-right (167°), cord full left (17°), cord full pitch25__mid-right/ (26°), cord full upper-left (16°), cord full yaw-25__mid-right/ (62°), cord full yaw10__low-left/ (34°), cord full yaw10__mid-right/ (27°), cord small front-right (166°)
- boardscale@80: 13 of 114 sets disagree; fitted tilt 6.1–32.8°; disagreeing: black full mid-right (48°), black full steep-left (26°), black full yaw-25__mid-right/ (58°), black full yaw10__mid-right/ (38°), black small front-right (167°), cord full left (17°), cord full pitch25__mid-right/ (26°), cord full upper-left (16°), cord full yaw-25__mid-right/ (62°), cord full yaw10__low-left/ (34°), cord full yaw10__mid-right/ (27°), cord small front-right (166°), steel small hazy-left (15°)

### Slanting toward the sun, full: G3 → G5 on boardscale@70 (n)

| Knife | Fitted | Held-out |
|---|---|---|
| steel | 96% → 100% (28) | 88% → 88% (41) |
| cord | 86% → 89% (28) | 90% → 92% (72) |
| black | 96% → 93% (28) | 79% → 85% (47) |

24 groups (n ≥ 20) where G5 is more than 1 point below G3 on boardscale@70:
- fitted, black, full, right 30° (n 160): -7.5
- held-out, black, full, front-right 22° (n 140): -6.4
- fitted, black, full, right (n 360): -3.6
- held-out, black, full, low-left straight (n 35): -2.9
- held-out, cord, full, steep-left 35° (n 108): -2.8
- fitted, cord, full, upper-left 15° (n 160): -2.5
- held-out, black, full, front-right (n 360): -2.5
- fitted, black, full, high 15° (n 160): -1.9
- fitted, black, full, upper-right 15° (n 160): -1.9
- fitted, cord, full, high 30° (n 160): -1.9

### G3 → G5 overall on boardscale@70 (full / small)

- fitted: steel 95% → 96% / 81% → 81%; cord 93% → 93% / 81% → 81%; black 93% → 92% / 80% → 80%
- held-out: steel 92% → 93% / 74% → 74%; cord 89% → 89% / 67% → 67%; black 91% → 90% / 76% → 75%

### Tilted board, full (cord + black, 3 suns, 120 throws per set)

| Tilt | knife | board@70 | boardscale@70 | boardscale@60 | boardscale@80 |
|---|---|---|---|---|---|
| pitch10 | 90% | 89% | 90% | 90% | 90% |
| pitch20 | 88% | 88% | 89% | 89% | 90% |
| pitch25 | 88% | 88% | 88% | 88% | 88% |
| yaw-25 | 69% | 70% | 69% | 69% | 69% |
| yaw10 | 87% | 88% | 88% | 88% | 88% |
| yaw20 | 91% | 92% | 92% | 92% | 92% |
| yaw25 | 89% | 91% | 91% | 90% | 91% |
| all | 86% | 86% | 87% | 87% | 87% |
