---
title: Triage the open stories
type: wayfinder:grilling
status: closed
assignee: Nigel + claude
blocked-by: []
map: map.md
---

# Triage the open stories

## Question

For each of the 23 open stories in `docs/thrower/stories/` and the 5 archived stories with phone checks still pending: **finish** (by 31 January), **park** (keep, not now) or **drop**? For each story kept, which of its device checks still matter, which can be batched into one phone session, and which should become confirmations on simulated footage instead? Also settle the backlog conflicts found in the survey (#6 marked both "not wanted" and "started 2026-10-23"). Output: a one-line verdict per story, the checks still owed, and who makes them (Nigel, Mark, Mac).

## Resolution

Decided with Nigel, 2026-12-06. **Finish** = by 31 January; **park** = kept, no work now; **drop** = no longer a story.

### Vision and scoring
- **Virtual thrower:** drop as a story. Tasks 2–4 (replay test, seeded random games, new layouts) fold into the simulator stories from [Simulation spec](07-simulation-spec.md); Task 1's renderer is the starting point.
- **Light check:** finish, with Task 2 replaced: light levels set from simulated night, glare and flicker scenes, not Mark's night clips. LC0–LC13 go into the batched sessions.
- **Entry point:** park. Reopens as a vision story on the new list, measured on simulated close-up and shadow scenes.
- **Gapped rings, Round or four-cornered boards, Quick draw: draw round the boards, Adjust each board:** finish (built; checks into the batched sessions). Mark's build-9 retry becomes a confirmation.
- **Find target timeout:** drop. Returns as a bug only if a tester reports slow Find target.

### Accounts, leaderboards, competing
- **App user accounts:** finish (several users and competitions need sign-in). Waits on Nigel's six Amplify secrets and the Mac (Apple sign-in).
- **Game Center scores, Monthly tables:** park. Game Center is an iPhone extra; Ranked and leaderboards are redesigned for iPhone and Android in [Spec for other users and remote competitions](11-remote-competition-spec.md), and these return reworked only if it keeps them.
- **Posting from History:** park, same reason (its posted states and Leaderboards tab are tied to Game Center). Code stays.

### Built features needing only phone checks
- **Players and targets, Game history, Score corrections, Named players, More game types, Quick draw match, Live Quick draw:** finish.
- **Two batched check sessions** for every kept story: one **Android session by Nigel** (beta flavor) and one **iPhone session by Mark** on one TestFlight build. Mark's session is a confirmation; nothing waits on it.

### Release and appearance
- **App design:** finish (Task 7: docs, AD0–AD11 into the batched sessions).
- **Compliance:** finish (outside testers need the Privacy Policy and Support pages; TestFlight external testing asks for a privacy policy link). Waits on Nigel approving the website wording.
- **Store release hygiene (backlog #6):** finish. Settles the backlog conflict: #6 is wanted now (beta builds for several users need the flavors and the Mac's Xcode schemes). Backlog priorities line updated.
- **Record and share:** park (not needed for the beta; not started).

### Archived stories with pending checks
- **Instructions and game length, Live test, Quick draw, Setting up the throwing app, Target calibration:** their outstanding checks fold into the two batched sessions, keeping only checks for screens the app still has; the rest are dropped as superseded.

### Left for later tickets
- Writing the two batched check lists (which check IDs, in what order) is work for [The new story list to 31 January](08-new-story-list.md), not a decision here.
- The story files themselves are not edited yet: the verdicts are applied to each story's status when the new story list is approved (the freeze holds until then).
