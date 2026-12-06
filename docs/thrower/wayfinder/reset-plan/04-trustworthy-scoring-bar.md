---
title: What accuracy counts as trustworthy scoring on 31 January?
type: wayfinder:grilling
status: closed
assignee: Nigel + claude (this session)
blocked-by: [03-vision-gap-inventory.md]
map: map.md
---

# What accuracy counts as trustworthy scoring on 31 January?

## Question

Name the pass mark the beta must meet: e.g. share of stuck knives detected, share scored exactly, bounce-outs not counted as sticks, false throws per session, Find target success, light check agreeing with people, on which scenes (distances, angles, light) and which **supported boards** (Mark's stencils, the IKTHOF reference, and the other people's boards the beta must handle: colours, sizes, wear) and with what share measured on simulated footage vs confirmed on Mark's real footage. This is the acceptance bar the new story list is ordered against.

## Resolution

Decided with Nigel, 2026-12-06. The bar the 31 January beta must meet:

### Pass marks
- **Sticks found:** at least 98% of stuck knives seen as stuck.
- **Scored exactly:** at least 95% of the knives found; a knife touching a line counts as the higher ring (KATTA).
- **False throws:** at most 1 in 100 throws reports a throw that didn't happen (people walking past included).
- **Bounce-outs:** at least 95% score 0, never counted as stuck.
- **Board visits:** every collection of the knives seen, so rounds stay in step.
- Lowered only if the story list shows they can't be reached by 31 January.

### Supported setup
- **Phone at the throwing line, about chest height, pointing at the board(s):** between the two throwers with both boards in the picture, or beside a single thrower. Each board seen up to about **25° off-straight**. (Not 45° to the side: Nigel, the phone stands between the throwers. The simulator's 45° scene becomes a stress test, not a promise.)
- **3 to 4 m from the boards, filmed at 1080p and at least 30 fps**, so each board is about 290–380 px across. The app asks for 1080p on these screens and warns "move closer" if a locked board is under about 280 px.
- **Only while the light check says Light: Good.**
- **Safety advice:** at or behind the throwing line, never in front of it, and touch the phone only when no one is throwing.
- Outside the supported setup the app may warn rather than promise.

### Supported boards
- 5-ring boards with clearly contrasting alternating rings, painted solid or stencilled in arcs with gaps, round or square.
- The simulator covers at least three colour schemes (red on wood, black on wood, Mark's red/wood/black), plus wear and knife scars. Other boards get no promise.

### Simulated vs real
- Measured on simulated scenes covering every supported setup and board: at least **500 throws** across random games.
- Confirmed on Mark's real footage: at least **50 throws**. A real result below the bar sends the work back for investigation, starting with simulator fidelity; it blocks no other story.

### Also
- **Knives only** for 31 January (axes wait, backlog #7).
- **A score corrected by hand counts as a miss** against the bar. Ranked keeps strict mode (only a 0 by hand).
- **Frame rate:** 30 fps is the bar. Slow motion (120/240 fps) is an open question, not assumed: [Would slow-motion frame rates help, and can the app get them?](12-slow-motion-frame-rates.md).
