---
title: What can Amplify give a live match between two phones?
type: wayfinder:research
status: closed
assignee: claude (research subagent)
blocked-by: []
map: map.md
---

# What can Amplify give a live match between two phones?

## Question

For a match between two phones in different places, iPhone and Android, on the project's AWS Amplify Gen 2 backend (`amplify/`, Cognito, London `eu-west-2`): how real-time updates reach both phones (AppSync GraphQL subscriptions, Amplify's Flutter API and DataStore support, Amplify Events / WebSockets), typical delivery delay, how two phones can agree on a shared start time (server time, clock offset), costs at small scale, and limits. Also: where the project's accounts work stands (`docs/thrower/stories/story-checkpoint-app-user-accounts.md`, `docs/thrower/stories/accounts/Accounts Roadmap.md`) and what of it a match needs (signed-in players, friends). Primary sources: official AWS Amplify and AppSync docs, the repo.

## Resolution

Researched 2026-12-06 (subagent, primary sources). Full note: `research/remote-match-backend.md` on the throwaway branch `research/remote-match-backend` (pushed, never merged).

- **Live updates, iPhone and Android:** AppSync GraphQL subscriptions through `amplify_api` (already in the app; `Amplify.API.subscribe`; reconnects 8 times over ~50 s, but messages sent while a phone is offline are lost, so the match state must be stored where both phones can re-read it). Or **AppSync Events** (plain pub/sub WebSocket, cheaper, better fit) with no Amplify Flutter client: the app would speak its documented WebSocket protocol with the Cognito token. **DataStore is out** (Gen 1 only, maintenance mode, ends 1 May 2027).
- **Delay:** no AWS figure. Every message goes phone → London → phone: estimate 0.1–0.3 s in the UK, 0.3–0.5 s for two phones in New Zealand.
- **Cost:** ~US$0.50/month (GraphQL) or ~$0.20 (Events) at 300 matches a month; inside AppSync's 12-month free tier; Cognito free to 10,000 monthly users. Limits nowhere near a two-phone match.
- **Shared start time:** a `serverTime` query; each phone pings ~10 times, keeps the fastest round trip and computes its clock offset the NTP way (RFC 5905, error ≤ half the round trip). The match announces "countdown starts at server time S", a few seconds ahead: the countdowns agree within a few tens of milliseconds.
- **Quick draw remotely:** two phones can't share "go" to frame precision (the error is about the 33 ms that decides a duel). Fair design: each phone times its own thrower from its own local "go" and sends only the result, so network delay drops out. What remains is each phone's sound and camera delay, to be measured per device (Android guarantees ≤45 ms sound output only on low-latency devices; the app's `audioplayers` is not a low-latency path).
- **Accounts gap:** sign-in works (email and Google checked on a device; Apple waits for the Mac); backup rows readable only by their writer. Missing for a match: finding or inviting the other player (stage 3, friends, no story yet), a match record both players can read, and the live-session link (stage 4). Both throwers must be signed in: named players can't play remotely. Drift: the accounts story's status header still says Task 3 isn't pushed; a later section records it deployed 2026-10-20.
