# PROTOTYPE: shadow entry, round 4: held-out check and the slant toward the sun (2026-12-08)

Reset plan ticket 15. Held-out scenes: `prototype/simulator` at `6726f0a` (`shadow_entry4.py`): six suns never used
before (low-left, mid-right, steep-left, front-right, hazy-left, dull), other knife lengths (steel 0.26, cord 0.22,
black 0.20 m), positions anywhere in each ring, slants ±10/±22/±35° and mixed, contact shadow 0.5–2× per throw
(and on the calibration knife), new seeds. 6 suns × 2 sizes × 360 throws per knife type.

Round 3's rule (G3) unchanged:

    SKIPSHADOW=1 CONTACT=0.015 FAINT=0.08 SMOOTH=1 SMOOTHMINRING=22 flutter test test/prototype/shadow_round3_test.dart
    (held-out: SHADOW3_DIR=.../out/shadow_entry4 SUNS=low-left,mid-right,steep-left,front-right,hazy-left,dull)

Candidates for the slant toward the sun (both NOT kept):
- G4 (order "ac"): when the contact cue (shadow pixels skipped) can't decide, the contact cue counting shadow pixels.
- G5 (order "ad", ALIGN=0.95): the same, only when the knife lines up with the learned shadow direction.
- LEANFAR=0.4 (the lean from the outer part of the calibration knife): no change; dropped.

## G5 (the better candidate)

### Round-3 rule, fitted vs held-out (full / small)

| Knife | Fitted | Held-out |
|---|---|---|
| steel | 95% / 81% | 91% / 73% |
| cord | 92% / 80% | 88% / 69% |
| black | 93% / 79% | 91% / 76% |

### Held-out by sun, full, round-3 rule

| Sun | steel | cord | black |
|---|---|---|---|
| dull | 95% | 94% | 98% |
| front-right | 91% | 86% | 89% |
| hazy-left | 92% | 89% | 95% |
| low-left | 93% | 89% | 88% |
| mid-right | 87% | 85% | 87% |
| steep-left | 89% | 87% | 88% |

### Held-out by slant, full, round-3 rule

| Slant | steel | cord | black |
|---|---|---|---|
| straight | 93% | 95% | 96% |
| 10° | 95% | 94% | 92% |
| 22° | 90% | 89% | 92% |
| 35° | 88% | 81% | 86% |

### Held-out by contact-shadow strength, full, round-3 rule

| Contact | steel | cord | black |
|---|---|---|---|
| 0.5-0.7x | 89% | 89% | 90% |
| 0.7-1.4x | 92% | 89% | 91% |
| 1.4-2x | 91% | 87% | 91% |

### Slanting toward the sun, full: G3 → G5 (n)

| Knife | Fitted | Held-out |
|---|---|---|
| steel | 86% → 93% (28) | 85% → 85% (41) |
| cord | 68% → 79% (28) | 90% → 92% (72) |
| black | 82% → 89% (28) | 74% → 83% (47) |

### G3 → G5 overall (full / small)

| Knife | Fitted | Held-out |
|---|---|---|
| steel | 95% → 95% / 81% → 81% | 91% → 92% / 73% → 73% |
| cord | 92% → 93% / 80% → 80% | 88% → 89% / 69% → 69% |
| black | 93% → 92% / 79% → 79% | 91% → 91% / 76% → 76% |

### Groups where G5 is more than 1 point below G3

- fitted, black, full, right 30° (n 160): -7.5
- held-out, black, full, front-right 22° (n 140): -6.4
- fitted, black, full, right (n 360): -3.6
- held-out, black, full, low-left straight (n 35): -2.9
- fitted, black, full, upper-left straight (n 40): -2.5
- held-out, black, full, front-right (n 360): -2.5
- fitted, black, full, high 15° (n 160): -1.9
- fitted, black, full, upper-right 15° (n 160): -1.9
- fitted, cord, full, high 30° (n 160): -1.9
- fitted, cord, full, right 30° (n 160): -1.9
- held-out, cord, full, steep-left 22° (n 130): -1.5
- held-out, black, small, hazy-left 22° (n 140): -1.4
- fitted, black, full, upper-right (n 360): -1.4
- fitted, black, full, upper-right 30° (n 160): -1.2
- fitted, black, full, 30° (n 960): -1.1
- fitted, black, full, high (n 360): -1.1
- fitted, cord, full, right (n 360): -1.1

17 groups (n ≥ 20) where G5 is more than 1 point below G3.

## G4

### Slanting toward the sun, full: G3 → G4 (n)

| Knife | Fitted | Held-out |
|---|---|---|
| steel | 86% → 96% (28) | 85% → 90% (41) |
| cord | 68% → 89% (28) | 90% → 97% (72) |
| black | 82% → 93% (28) | 74% → 83% (47) |

### G3 → G4 overall (full / small)

| Knife | Fitted | Held-out |
|---|---|---|
| steel | 95% → 93% / 81% → 81% | 91% → 92% / 73% → 74% |
| cord | 92% → 88% / 80% → 78% | 88% → 86% / 69% → 68% |
| black | 93% → 89% / 79% → 78% | 91% → 89% / 76% → 75% |

### Groups where G4 is more than 1 point below G3
