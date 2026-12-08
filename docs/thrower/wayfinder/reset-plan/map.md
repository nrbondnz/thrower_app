---
label: wayfinder:map
title: Reset plan — simulate instead of waiting on Mark
status: open
created: 2026-12-06
destination-redrawn: 2026-12-06 (other users and remote competitions brought into scope)
---

# Reset plan — simulate instead of waiting on Mark

## Destination

An approved **reset plan**, decided by **20 December 2026**, in four parts: (a) a triage of every open story (finish, park or drop, and which device checks still matter); (b) a spec for a **simulated footage** system that lets vision work be built and measured on the PC, on Mark's boards and other people's; (c) a spec for **other users and remote competitions**: people competing against each other, including against a user in another place, run by the app, on iPhone and Android; (d) a fresh, ordered story list. The story list reaches the **31 January 2027** goal, a beta that **several users** (not just Mark) can use, with trustworthy knife scoring that passes the simulated scenes and is confirmed on real footage. Remote competitions come after the deadline on the same list, unless a first version fits. Building anything is the work *after* this map.

## Notes

- **Plan, don't do.** Tickets produce decisions; no app code is written on this map.
- **Rule (settled 2026-12-06):** no task waits on Mark. Real footage is a **confirmation** of work built and passing on **simulated footage** ([[Glossary]]).
- **Freeze:** the ~23 open stories get no new work until the triage decides each, except steps already waiting on Nigel (Mac builds, Amplify secrets, App Store Connect).
- **Priority:** trustworthy scoring first; everything else (accounts, competitions, release) builds on it. Store-release work continues only where it waits on Mac or console steps Nigel does anyway.
- **Competing works across iPhone and Android, through AWS Amplify.** Game Center stays as an iPhone extra, not the core.
- **Supported boards:** with other users in scope, "trustworthy scoring" means on a stated set of boards beyond Mark's stencils and the IKTHOF reference; the trust bar names them and the simulator covers them.
- **Mark** is Nigel's brother (same person as "Nigel's brother" in older docs). One batch footage request goes to him, then no more asks; nothing waits on its arrival.
- **Simulator independence (Nigel, 2026-12-06):** the simulator is an independent piece of code that never references the app's code (`lib/`): not its ring finder, scoring, geometry or recording classes. It creates a virtual game with its own answer key, and the app has to marry to it, never the other way round, so an error in the app can't leak into the truth. The only shared thing is the **file format** the app reads (a recording and an answer key), specified on its own. Today's renderer breaks this: `tool/reference_board.dart` measures the board with the app's `buildTargetLocator` and `TargetModel`, `SyntheticScene` lives in `lib/vision/`, and `render_game` uses the app's `FramePack`.
- **Simulator trust:** simulated versions of existing real scenes (dusk Live test, `test/fixtures/marks_boards/`) must match the real recordings' detection results within a tolerance before simulated results count.
- **Calibration knife first (Nigel, 2026-12-06):** an exception to building after this map: once the prototype "Does a calibration knife help tell knife from shadow?" shows it works, the calibration knife goes into the app ahead of the story list, for Mark's testing.
- **Simulator prototype (2026-12-06, built at Nigel's request while he was away):** branch `prototype/simulator` (pushed; worktree `C:\dev\flutter_projs\thrower_app-simulator-prototype`), report published privately at https://claude.ai/artifact/5S1rDnSvG788fu2ZTjn7RW. Findings feed the fidelity check and the simulation spec; it settles nothing on its own.
- **Skills each session:** grilling + domain-modeling for grilling tickets; research for research tickets. Vocabulary: `docs/thrower/Architecture/Glossary.md`. Project protocols: `docs/working-with-nigel.md`, `docs/dont-ask-again.md` (Obsidian: short table cells). These files stay unstaged (docs rule).
- **Tracker (local markdown):** this file is the map; each ticket is a file in this folder with frontmatter `type` (`wayfinder:research|prototype|grilling|task`), `status` (open/closed), `assignee` (the claim; empty = unclaimed) and `blocked-by` (ticket files). The frontier is open, unassigned tickets whose `blocked-by` are all closed. A resolution is written under `## Resolution` in the ticket, then `status: closed`.

## Decisions so far

<!-- one line per closed ticket: [title](file): gist -->

- [Triage the open stories](01-triage-open-stories.md): finish vision built work, light check (simulated levels), accounts, app design, compliance, store hygiene and the seven check-only features; park entry point, Game Center, monthly tables, posting from history, record and share; drop Virtual thrower (folds into the simulator) and Find target timeout; all checks in two batched sessions (Nigel Android, Mark iPhone)
- [What can Amplify give a live match between two phones?](10-remote-match-backend.md): AppSync subscriptions (in the app) or AppSync Events (cheaper, hand-written WebSocket); ~0.1–0.5 s delay; under US$1/month; server-time countdown agrees within tens of ms; Quick draw timed on each phone from its own "go"; friends, a shared match record and the live link still to build
- [Inventory the vision gaps and the scenes each needs](03-vision-gap-inventory.md): six gaps with today's figures and scene variables; replay test rebuilt and 2 of 8 angled knives reproduced (6 start no episode at all; render or detector not yet separable); the old answer key is suspect because it used the app's ring finder
- [Which tool renders the simulated footage?](02-simulator-renderer.md): Blender (Cycles, CPU on this PC; one test frame first) for realistic footage, with a renderer-blind post step for grain, compression and `.tfrm`; the Dart tracer would need a rewrite; the 2-of-8 angled result is the detector (320 px motion threshold), not the render
- [What accuracy counts as trustworthy scoring on 31 January?](04-trustworthy-scoring-bar.md): ≥98% sticks found, ≥95% exact, ≤1 false throw per 100, ≥95% bounce-outs; phone at the throwing line 3–4 m away, boards ≤25° off-straight, 1080p ≥30 fps, Light: Good; contrasting 5-ring boards, solid or stencilled; 500 simulated throws, confirmed on 50 of Mark's; knives only; hand corrections count as misses
- [Would slow-motion frame rates help, and can the app get them?](12-slow-motion-frame-rates.md): no, not now: most Android phones can't stream 120+, it costs 2–3 stops of light and shows mains flicker, and doesn't fix angled misses; helps only one-phone Quick draw ties; make 60 fps reliable and add capture timestamps first
- [How do we prove simulated footage behaves like real footage?](05-simulator-fidelity-check.md): twins of real scenes (Mark's boards photo first, then the dusk Live test, Quick draw later) from hand measurements; working numbers within ±25%, rings within 10%, same outcome on ≥90% of throws; tune the simulator, never the detector; unmatched scene types aren't trusted; an automated twin test on every simulator change
- [Simulation spec: scenes, outputs and what each unblocks](07-simulation-spec.md): a Python `simulator/` that never imports `lib/`, app side in `test/sim/`; numpy renderer first, Blender when a twin demands it; today's Dart renderer retired; `FORMAT.md` v1 the only shared contract; seeded scenes (3–4 m, ≤25°, supported boards, sun/overcast/dusk/night, wide-tilted and slim-straight knives), a quick set and a 500-throw bar set run overnight; tap and true-ring modes; twins; scenes named for each blocked item; a calibration-knife ticket added
- [What goes in the one footage request to Mark?](06-marks-footage-kit.md): one message, [[Footage Request for Mark]]: measurements and photos, dull light at 4 m with slim knives, sun at 3 m, after dark; a knife in each bull at the start of every clip; the phone's camera app at 1080p/30 fps; truth from close-up photos after each round and "bounce" said aloud; a Google Drive folder; consent for the Quick draw clip asked in the same message

## Not yet specified

- **What the 31 January beta needs beyond scoring:** how several users get it (TestFlight and/or Android testers), accounts for each tester, and Mark's consent for his face and voice in the Quick draw clip. The triage has now said which stories ship; what is switched on in the beta (Game Center parts are parked) is still open.
- **Simulated tester:** whether automated runs of the app on recordings (emulator or integration tests) can replace a share of the device checks. Revisit after the triage shows how many checks remain.
- **Fair play in remote competitions:** how a competitor trusts the other phone's score (strict mode, recordings kept as proof, disputes). Sharpens once the remote-match ticket says what a match is.
- **Finding someone to compete with:** friends, invites, open challenges, rankings between players. Ties to accounts stage 3 (friends) in the Accounts Roadmap; sharpens after the remote-match ticket.
- **Order inside the vision work:** the six gaps are now listed (gap inventory); which goes first depends on the trust bar and the fidelity check. The simulated Quick draw scenes add findings (a slanted wide knife missed in overcast light, throws timed in flight, scores a ring out): [What do the simulated Quick draw scenes say about the vision gaps?](14-quick-draw-simulation-findings.md). The simulated Play rounds add more (calibration knife unseen, entries a ring out, collections miscounted): [What do the simulated Play rounds say about the vision gaps?](15-play-simulation-findings.md).

## Out of scope

- **Public store release:** after the beta; not this map's goal.
- **An AI planner** deciding what to work on: ruled out (Q2, 2026-12-06).
- **Building the simulator, competitions or any story:** the work after this map.
