# PROTOTYPE: shadow entry, round 3, realistic knives (2026-12-08)

Reset plan ticket 15. Scenes: `prototype/simulator` at `5fe06fc` (`knives.py`, `shadow_entry3.py`):
steel spear (mirror, holes), paracord handle with leaf blade, black coated (holes, logo);
worn knives (rust, dull) about 20–30%; soft contact shadow round every cut; 6 suns × 2 sizes × 360 throws.
The calibration knife is the thrown knife's type unless the table says "mixed".

Method G3 (the round-3 rule) was run as:

    SKIPSHADOW=1 CONTACT=0.015 FAINT=0.08 SMOOTH=1 SMOOTHMINRING=22 \
      KNIFE=<type> CALIB=<type> SHADOW3_OUT=<csv> flutter test test/prototype/shadow_round3_test.dart

(Full rows came from runs with SMOOTHMINRING unset, which is the same here: the full board's ring is 29.6 px, the small board's 14.8.)
A = today's rule, G = round 2's rule; both columns in the CSV. G2 = the contact cue alone (no lean).

What G3 adds to round 2:
1. **Changed pixels relative to the picture's own noise:** a 3×3 smoothed difference above 1.6 × the 99.5th percentile
   measured on the calibration pair away from the knife; only when a ring is ≥ 22 px wide (the locked board says so).
   Mirror steel reflects the board and is nearly invisible pixel by pixel.
2. **The faint rim left unlabelled:** pixels in the shape whose own colour hardly changed (every channel within 8%) are
   neither knife nor shadow. Otherwise the black knife's rim joined its shadow and the knife grew a tail.
3. **The contact cue replaces colour and width:** the board darkens round the cut (contact shadow, and the start of
   the cast shadow); the handle is in the air. The end with more darkening in a small ring round it (radius
   max(3, 0.18 × ring), knife and shadow pixels left out) is the entry, if the difference is over 0.015;
   otherwise the end against the learned lean. Short shapes still use the lean.

### Same knife type: overall, today's rule → round 3 (full / small)

| Knife | Today (A) | Round 2 (G) | Round 3 |
|---|---|---|---|
| steel | 56% / 69% | 65% / 77% | 95% / 81% |
| cord | 58% / 66% | 61% / 64% | 92% / 80% |
| black | 59% / 67% | 65% / 75% | 93% / 79% |

### Round 3 by sun (full / small)

| Sun | steel | cord | black |
|---|---|---|---|
| left | 95% / 83% | 91% / 80% | 91% / 78% |
| right | 95% / 84% | 92% / 79% | 94% / 78% |
| upper-left | 92% / 81% | 91% / 78% | 89% / 77% |
| upper-right | 94% / 84% | 89% / 77% | 90% / 80% |
| high | 92% / 82% | 93% / 82% | 93% / 78% |
| overcast | 99% / 74% | 97% / 81% | 99% / 82% |

### Round 3 by slant (full / small)

| Slant | steel | cord | black |
|---|---|---|---|
| straight | 98% / 84% | 100% / 90% | 97% / 90% |
| 15° | 96% / 84% | 94% / 84% | 94% / 84% |
| 30° | 92% / 78% | 88% / 73% | 90% / 71% |

### Nigel's cases, full size: today → round 3

| Case | steel | cord | black |
|---|---|---|---|
| straight | 17% → 89% (n 18) | 11% → 100% (n 18) | 17% → 94% (n 18) |
| to the sun | 46% → 86% (n 28) | 39% → 68% (n 28) | 50% → 82% (n 28) |
| other slant | 33% → 91% (n 92) | 26% → 96% (n 92) | 29% → 85% (n 92) |

### Worn vs clean, round 3, full

| Knife | Clean | Worn |
|---|---|---|
| steel | 95% | 93% |
| cord | 93% | 91% |
| black | 92% | 94% |

### Mixed: thrown ← calibration knife, full, round 3

| Thrown ← calib | All | Straight | 30° | Same type |
|---|---|---|---|---|
| black ← cord | 91% | 98% | 88% | 93% |
| black ← steel | 92% | 96% | 90% | 93% |
| cord ← black | 92% | 99% | 88% | 92% |
| cord ← steel | 92% | 99% | 88% | 92% |
| steel ← black | 95% | 98% | 92% | 95% |
| steel ← cord | 94% | 99% | 93% | 95% |

### Cells under 95% (round 3, type × sun × slant × size)

77 of 108 cells under 95%.

- black, small, upper-left, 30°: 65%
- cord, small, upper-left, 30°: 69%
- black, small, left, 30°: 69%
- black, small, right, 30°: 69%
- cord, small, upper-right, 30°: 70%
- black, small, upper-right, 30°: 72%
- steel, small, overcast, 30°: 73%
- black, small, high, 30°: 73%
- cord, small, left, 30°: 74%
- steel, small, overcast, 15°: 75%
- cord, small, right, 30°: 75%
- cord, small, overcast, 30°: 75%
- cord, small, high, 30°: 76%
- black, small, overcast, 30°: 76%
- steel, small, upper-left, straight: 78%
- steel, small, high, 30°: 78%
- steel, small, overcast, straight: 78%
- steel, small, right, 30°: 78%
- steel, small, upper-left, 30°: 79%
- steel, small, upper-right, 30°: 79%
- steel, small, left, 30°: 80%
- cord, small, upper-right, straight: 80%
- black, small, high, 15°: 81%
- cord, small, left, 15°: 81%
- cord, small, right, straight: 82%
