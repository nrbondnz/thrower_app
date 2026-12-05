# What Can Amplify Give a Live Match Between Two Phones?

Research note, 2026-12-06. Ticket: "What can Amplify give a live match between two phones?". Throwaway branch `research/remote-match-backend`, never merged.

**The question:** a match between two phones in different places (iPhone and Android), on the project's AWS Amplify Gen 2 backend (`amplify/`, Cognito, London `eu-west-2`). How do live updates reach both phones, how long do they take, how can two phones agree on a start time for a countdown, what does it cost for a few hundred matches a month, and what are the limits? Where do the project's accounts stand, and what would a match need from them? How closely could two remote phones share Quick draw's "go"?

Sources are official AWS, Amplify, Android and IETF pages, pub.dev, and this repo. Anything that is my own estimate rather than a published figure is marked **(estimate)**.

---

## Short Answer

- **Two ways to send live updates, both on AppSync and both working on iPhone and Android:**
  - **AppSync GraphQL subscriptions**, through the `amplify_api` package the app already uses. Supported in Flutter today.
  - **AWS AppSync Events**, a plain pub/sub WebSocket API. It costs less and fits a match better, but Amplify has no Flutter client for it, so the app would speak its documented WebSocket protocol itself.
  - **DataStore is not an option.** Its docs are Gen 1 only, and Gen 1 is in maintenance mode.
- **Delay:** AWS publishes no figure for end-to-end delivery time. A message goes phone A → London → phone B, so the mobile networks set the delay: roughly 0.1–0.3 s for two phones in the UK, and a third of a second or more for phones far from London, such as in New Zealand **(estimate)**.
- **A shared start time:** add a tiny `serverTime` query (an AppSync JS resolver returning `util.time.nowEpochMilliSeconds()`). Each phone measures its clock offset against it, NTP-style. The match then announces "start at server time S", a few seconds ahead. Each phone's error is at most half its best round trip, and usually much less: tens of milliseconds over mobile data **(estimate)**. That is plenty for a countdown.
- **Quick draw's "go" can't be shared to frame precision.** The knives land about 33 ms (2 frames at 60 fps) apart, which is about the size of the clock-sync error. The fair design is for **each phone to time its own thrower from its own local "go"** and send only the result. Network timing then doesn't matter. What matters is each phone's own sound and camera latency, which has to be measured per device.
- **Cost at a few hundred matches a month:** well under US$1 a month either way (about $0.50 with GraphQL, about $0.20 with Events), and inside AppSync's 12-month free tier. Cognito is free up to 10,000 monthly active users.
- **What accounts still need:** sign-in works (email and Google checked on a device; Apple waits for the Mac), and the backend has owner-only backup tables. A match also needs:
  - something to find or invite the other player (stage 3, friends, not built);
  - a record both players can read: today every row is owner-only;
  - live-session plumbing (stage 4's `SessionLink`, not built).

---

## 1. How Live Updates Reach Both Phones

### Option A: AppSync GraphQL Subscriptions with `amplify_api`

- **What the app already has.** `pubspec.yaml` lists `amplify_api: ^2.16.0`. `lib/auth/amplify_backup.dart` already sends GraphQL documents with `Amplify.API.query` and `Amplify.API.mutate` against the Gen 2 data API (`amplify/data/resource.ts`, `defaultAuthorizationMode: 'userPool'`).
- **Subscribing from Flutter.** `Amplify.API.subscribe` returns a `Stream<GraphQLResponse<T>>`, built from `ModelSubscriptions.onCreate/onUpdate/onDelete` for a model. The stream "will continue producing events until either the subscription encounters an error or you cancel it" ([Amplify Flutter: Subscribe to real-time events](https://docs.amplify.aws/flutter/build-a-backend/data/subscribe-data/)).
- **Connection state.** It is reported on `Amplify.Hub` (`HubChannel.Api`, `SubscriptionHubEvent`) as `connected`, `connecting`, `pendingDisconnect`, `disconnected` or `failed` (same page).
- **Reconnects.** The plugin tries to keep the WebSocket alive across network changes such as Wi-Fi to cellular. After a drop it retries with exponential backoff: by default 8 attempts over about 50 seconds, which `GraphQLSubscriptionOptions(retryOptions: …)` can change (same page).
- **Missed messages are lost.** "While offline, your application will miss messages and will not automatically catch up when reconnection happens." The page's advice is to re-run a query on a `connecting` → `connected` change (same page). A match therefore needs its **state stored and re-readable**, for example a `Match` row, with the subscription only as a quick nudge.
- **Two ways to use it for a match:**
  - **A stored model**, such as `Match` (players, state, scores) and `MatchEvent` (each throw), with `onCreate`/`onUpdate` subscriptions. Every update is also a DynamoDB write, which gives the catch-up state for free.
  - **A custom pub/sub channel:** an `a.mutation()` with a custom handler, plus an `a.subscription().for(a.ref('publish'))` filtered by an argument such as a match ID (`extensions.setSubscriptionFilter(...)`) ([Amplify: Add custom real-time subscriptions](https://docs.amplify.aws/flutter/build-a-backend/data/custom-subscription/)). Nothing is stored, but the docs show only TypeScript clients. From Flutter it would be a raw GraphQL document through `Amplify.API.subscribe`, the same pattern the app already uses for queries ([Amplify Flutter: custom business logic](https://docs.amplify.aws/flutter/build-a-backend/data/custom-business-logic/) shows a `GraphQLRequest<String>` with a document string).
- **Authorization catch:**
  - The project's models are `allow.owner()`, so only the writer can read a row. A record shared by two players needs `allow.ownersDefinedIn('players')`, which creates a `string[]` field listing the allowed users. The list can be changed later to add a user ([Amplify: Multi-user data access](https://docs.amplify.aws/flutter/build-a-backend/data/customize-authz/multi-user-data-access/)).
  - Custom subscriptions "do not support the `owner` strategy" (custom-subscription page). They would use `allow.authenticated()` plus a check in the handler that the caller is in the match.
  - The authorization overview warns of "some limitations around real-time subscriptions when using dynamic group authorization" ([Amplify: Customize authorization](https://docs.amplify.aws/flutter/build-a-backend/data/customize-authz/)). Check how `ownersDefinedIn` behaves on subscriptions in a spike before relying on it.
- **Connection lifetime.** AppSync keeps the WebSocket and its subscriptions alive "until it shuts down the connection automatically (after 24 hours)". The `connectionTimeoutMs` is 300000 (5 minutes) between keep-alives ([AppSync: real-time WebSocket client](https://docs.aws.amazon.com/appsync/latest/devguide/real-time-websocket-client.html)). A match is far shorter than either.

### Option B: AWS AppSync Events (Pub/Sub WebSockets)

- **What it is.** "Serverless WebSocket APIs that can broadcast real-time event data to millions of subscribers". Publishing works over HTTP or WebSocket; subscribing to **channels** within **namespaces** works over WebSocket. There are `OnPublish`/`OnSubscribe` handlers to transform, filter or reject events, and Cognito user pools are a built-in auth mode. "Sports and score updates" is one of the listed uses ([What is AWS AppSync Events?](https://docs.aws.amazon.com/appsync/latest/eventapi/event-api-welcome.html)).
- **Gen 2 backend.** Amplify documents adding an Event API in `amplify/backend.ts`:
  - with CDK (`CfnApi` with a `USER_POOL` provider using `backend.auth.resources.userPool`, and `CfnChannelNamespace`);
  - with an IAM policy for `appsync:EventConnect/EventSubscribe/EventPublish`;
  - with `backend.addOutput({ custom: { events: … } })` ([Amplify: Connect to AppSync Events](https://docs.amplify.aws/react/build-a-backend/data/connect-event-api/)).
- **No Flutter client.** The client (`events.connect`, `channel.subscribe`, `channel.publish`, `events.post`) is in the JavaScript `aws-amplify/data` library. The page is offered for React, Next.js, Angular, Vue, JavaScript, React Native, Android and Swift, **not Flutter**: the Flutter URL is a 404. `amplify_api` 2.16.0 on pub.dev describes "GraphQL and REST operations" and doesn't mention Events ([pub.dev: amplify_api](https://pub.dev/packages/amplify_api)).
- **Speaking the protocol directly.** It is fully documented ([AppSync Events WebSocket protocol](https://docs.aws.amazon.com/appsync/latest/eventapi/event-api-websocket-protocol.html)):
  1. Connect to `wss://<id>.appsync-realtime-api.<region>.amazonaws.com/event/realtime` with subprotocols `aws-appsync-event-ws` and `header-<base64url JSON>`. For Cognito that JSON is `{"host": …, "Authorization": <JWT ID token>}`.
  2. Optionally send `connection_init` and receive `connection_ack` (`connectionTimeoutMs: 300000`). A `ka` keep-alive arrives every 60 s.
  3. Send `subscribe`, `publish` (up to 5 events per batch) and `unsubscribe` messages with your own IDs.
  4. Connections last up to 24 hours. After a network error the client should "do a jittered exponential backoff".

  In Dart that means a WebSocket client plus the Cognito ID token from Amplify Auth. It is a small, testable edge class behind the roadmap's `SessionLink` interface.
- **Persistence.** The pages read describe delivery to the subscribers connected at the time. They say nothing about storing or replaying events for a phone that reconnects late. As with Option A, keep the match state in a re-readable place: a GraphQL `Match` row, or the host phone re-publishing a snapshot.

### Not an Option: DataStore

- The Amplify DataStore docs say "These docs cover Amplify Gen 1". The page notes that Gen 1 "has entered maintenance mode and will reach end of life on May 1, 2027", and links a guide to "migrate from Amplify DataStore to … the Amplify API category" ([Amplify Flutter: DataStore](https://docs.amplify.aws/flutter/build-a-backend/more-features/datastore/)).
- `amplify_datastore` 2.16.0 is still published, for Android and iOS ([pub.dev: amplify_datastore](https://pub.dev/packages/amplify_datastore)). The project is Gen 2, so don't build on it.

### Which to Choose

- **Easy:** Option A with stored models. There is no new client code, and the subscriptions come with the catch-up state. But every throw is a database write, owner rules have to change to multi-owner, and subscriptions under dynamic owner rules need a spike.
- **Architectural purity:** Option B behind a `SessionLink` interface, with a small GraphQL `Match` record for state and results. It is cheaper per message, made for this job, and its auth sits per namespace. It also leaves room for the roadmap's local-network transport later. But the app owns about a hundred lines of WebSocket protocol, and Amplify's Flutter libraries won't track changes for it.
- Either way, the host phone (or each thrower's phone) stays the referee, and the server only relays. That matches the [Accounts Roadmap](../docs/thrower/stories/accounts/Accounts%20Roadmap.md) stage 4.

---

## 2. Typical Delivery Delay

- **AWS publishes no figure.** The Events docs say "low latency" without a number. AppSync Events' CloudWatch `Latency` metric is the time from AppSync receiving a publish to returning a response, and it does **not** include the network to end devices ([AppSync Events: CloudWatch metrics](https://docs.aws.amazon.com/appsync/latest/eventapi/cw-metrics.html)). No delivery-time metric is documented.
- **What it's made of:** phone A's uplink to London, plus AppSync's processing, plus London's downlink to phone B. Each phone holds a WebSocket that is already open, so no connection setup is added per message.
- **(estimate)** For two phones in the UK on 4G/5G or Wi-Fi: about 100–300 ms end to end, set mostly by the mobile networks.
- **(estimate)** For phones far from London, physics sets the floor. Auckland to London is about 18,000 km, and light in fibre covers about 200 km per millisecond. Each leg is therefore at least about 90 ms one way, and a real route is longer. A phone in New Zealand sending to another phone in New Zealand through London crosses that distance twice: about 0.2 s at the very least, more likely 0.3–0.5 s. Where the backend sits matters for where the players are. The whole backend is in `eu-west-2` today.
- **Measure, don't guess.** The clock-sync pings in §3 report each phone's round trip, so the app can log real figures in a spike.
- For turn-based scores (a throw, then a score shown on the other phone), any of these delays is fine. They only matter for anything timed across the two phones.

---

## 3. Agreeing on a Shared Start Time

**Server time.** AppSync's JS runtime offers `util.time.nowEpochMilliSeconds()`: "the number of milliseconds from the epoch … to now" ([AppSync: util.time](https://docs.aws.amazon.com/appsync/latest/devguide/time-helpers-in-util-time-js.html)). A `serverTime` custom query with a resolver that returns it (no table) costs one query operation per call. Both phones use the same clock, so its absolute accuracy doesn't matter.

**Clock offset, NTP-style.** RFC 5905 §8 gives, from four timestamps (T1 client send, T2 server receive, T3 server send, T4 client receive), the offset θ = ½[(T2 − T1) + (T3 − T4)] and the round-trip delay δ = (T4 − T1) − (T3 − T2) ([RFC 5905](https://www.rfc-editor.org/rfc/rfc5905#section-8)). AppSync gives one server timestamp, so T2 = T3 = S, and:

- offset = S − (T1 + T4) / 2;
- delay = T4 − T1.

The formula is exact when the two legs take equal time. If they don't, the offset is off by half the difference between them, so **the error is at most δ / 2**. In practice:

1. Each phone sends 8–10 `serverTime` queries while the match is being set up, and keeps the sample with the **smallest round trip**. That one has the least room for asymmetry.
2. It reads T1 and T4 from a monotonic clock anchored once to wall time (Dart's `Stopwatch`), so a wall-clock adjustment mid-match can't move the countdown.
3. The host (or a server handler) publishes **"countdown starts at server time S"**, with S at least a few seconds ahead: more than the worst delivery delay in §2, so both phones have it in time.
4. Each phone converts S to its own clock (S − offset) and schedules the countdown locally. It re-syncs between rounds if the match is long.

**(estimate) Precision:** the best of about 10 samples over mobile data usually has a round trip of tens to a couple of hundred milliseconds, so the worst-case error is half that, and the typical error is smaller. The two phones' countdowns should start within a few tens of milliseconds of each other. That is invisible to throwers and fine for a countdown. The spike should log each phone's best δ to confirm.

---

## 4. Quick Draw's "Go" on Two Remote Phones

- **How fine the timing has to be.** The repo's Quick draw judges "the same time" as the same camera frame, about 17 ms at 60 fps. The two knives in the reference duel land about 33 ms (2 frames) apart (`docs/thrower/Architecture/Design Decisions.md`: the Quick draw recording and live camera; `judgeQuickDraw`).
- **A shared "go" can't reach that.** With the clock sync in §3, two phones' "go" moments differ by roughly the sync error: tens of milliseconds, up to half a round trip **(estimate)**. That is the same size as the margin that decides a duel. Judging "who stuck first" by comparing the two phones' stick times on server time would sometimes give the wrong winner.
- **The fair design doesn't need a shared "go":**
  - Each phone plays its **own** "go" and times its thrower from that moment, using the camera frame times it already stamps with a monotonic clock.
  - It sends only the result (reaction time to stick, and the score) to the other phone.
  - Network delay and clock offset then drop out entirely. The "go" moments only need to be close enough to feel like one duel, which §3 gives easily.
- **What's left is each phone's own latency, measured per device:**
  - **Sound output latency** between "play go" and the speaker making it. Android doesn't guarantee it: `android.hardware.audio.low_latency` means "a continuous output latency of 45 ms or less", and "there is currently no API to determine audio latency over any path on an Android device at runtime" ([Android: Audio latency](https://developer.android.com/ndk/guides/audio/audio-latency)). The repo plays the go sound through `audioplayers` (`lib/sound/`), not a low-latency path. An iPhone and an Android phone could differ by more than a frame.
  - **Camera latency:** how old a frame is when it's stamped. This differs by phone model too.
  - **Mitigations to explore:**
    - a visual "go" (the screen) as well as sound;
    - a one-off per-phone calibration, such as the phone filming its own "go" flash or beep;
    - showing results to the frame with a "too close to call" band rather than claiming millisecond wins.
- **Trust.** Each phone reports its own time, so a modified app could lie. That's acceptable between friends. For ranked remote duels, it's a reason to keep them unranked.

---

## 5. Costs at Small Scale

Prices are from [AWS AppSync pricing](https://aws.amazon.com/appsync/pricing/), with no regional differences listed:

- **GraphQL:**
  - queries and mutations: $4.00 per million;
  - real-time updates (outbound messages and WebSocket operations such as connections): $2.00 per million;
  - connection minutes: $0.08 per million.
- **Events:** $1.00 per million operations. That covers inbound publishes, outbound deliveries, handler calls and WebSocket connect, subscribe and ping requests. Connection minutes are $0.08 per million.
- **Message size:** messages are metered in 5 KB steps ("an 8 KB payload is metered as two operations"). Match messages are well under 5 KB.
- **Free tier, 12 months only:**
  - GraphQL: 250,000 operations, 250,000 real-time updates and 600,000 connection minutes a month;
  - Events: 250,000 real-time updates and 600,000 connection minutes.
- **Data transfer:** billed at EC2 rates. For a few small messages it rounds to nothing.
- **Cognito:** 10,000 monthly active users free on the Lite and Essentials tiers, which "does not automatically expire" ([Amazon Cognito pricing](https://aws.amazon.com/cognito/pricing/)).

**Worked example (estimate of usage, AWS prices).** Assumptions: 300 matches a month; 2 phones; 20 minutes connected; 200 published messages per match, each delivered to both phones; 10 clock pings per phone.

**GraphQL (Option A, custom pub/sub, nothing stored):**
- Mutations and queries: 300 × (200 + 20) = 66,000 → $0.26
- Real-time updates: 300 × 400 deliveries + about 1,200 connect and subscribe operations ≈ 121,200 → $0.24
- Connection minutes: 300 × 2 × 20 = 12,000 → under $0.01
- **About $0.50 a month**, and $0 inside the free tier. With stored `Match`/`MatchEvent` models, add DynamoDB writes: a few tens of thousands a month, a few cents at [DynamoDB on-demand prices](https://aws.amazon.com/dynamodb/pricing/).

**Events (Option B), with `serverTime` on the GraphQL API:**
- Events operations: 60,000 publishes + 120,000 deliveries + about 1,200 connect and subscribe operations ≈ 181,200 → $0.18
- `serverTime` queries: 6,000 → $0.02
- Connection minutes: under $0.01
- **About $0.20 a month.**

At ten times the volume (3,000 matches a month), it's about $5 versus about $2. Cost doesn't decide between the options.

---

## 6. Limits That Matter

From [AppSync endpoints and quotas](https://docs.aws.amazon.com/general/latest/gr/appsync.html):

| Limit | Value |
|---|---|
| Subscription payload | 240 KB |
| Subscriptions per connection | 200 |
| GraphQL request tokens, eu-west-2 | 10,000/s |
| GraphQL connections per API | 2,000/s |
| Events publishes per connection | 25/s (fixed) |
| Events batch per publish | 5 events |
| Events publish payload | 1.2 MB |
| Events channel | 5 segments × 50 chars |
| Events inbound per API | 10,000/s |
| WebSocket lifetime | 24 h |
| Keep-alive timeout | 5 min |

None of these comes near a two-phone match. The ones to design around are:

- **No replay** after a drop (§1). Store the state, and re-read it on reconnect.
- **Reconnect gives up** after about 50 s by default in `amplify_api`. Show the players that the connection was lost.
- **One region for everything** (`eu-west-2`). Delay grows for players far from London (§2).

---

## 7. Where Accounts Stand, and What a Match Needs

### Built (Stage 2, [story](../docs/thrower/stories/story-checkpoint-app-user-accounts.md))

- **Backend:** Amplify Gen 2 in `amplify/`, deployed by Amplify Hosting from GitHub (`amplify.yml`), app `d1yhmpx84pdvnh`, London.
- **Sign-in** (`amplify/auth/resource.ts`): email, Google and Sign in with Apple, with Cognito domain `throwerapp`.
  - Email and Google are checked on a device (ACC1, ACC3 ✅, 2026-10-20).
  - Apple is deployed (job 7), and its device check waits for Xcode on the Mac (ACC4).
- **Identity:** the user ID is the Cognito `sub`, never the email (`lib/auth/auth_service.dart`: `AppUser{id, displayName}`, behind the `AuthService` interface).
- **Data** (`amplify/data/resource.ts`): `KeptGame` and `PlayerNameList`, both `allow.owner()`, used by `AmplifyBackup` for backup and restore. The story's header still says Task 3 is "not pushed". Its later "Deployed (2026-10-20)" section supersedes that: the header is stale.
- **Still open in the story:**
  - device checks AC0–AC8;
  - the privacy policy and the store labels;
  - three decisions (deletes with no signal, shared phones, retry on resume).

### Not Built, and Needed by a Remote Match

1. **Finding the other player.** Today there is no public profile and no way to look up another user: `AppUser` has only `id` and `displayName`, and every row is owner-only.
   - A match needs, at minimum, an invite (a link or a code from one phone, accepted on the other) that puts both `sub`s on a match record.
   - That is stage 3 of the [Accounts Roadmap](../docs/thrower/stories/accounts/Accounts%20Roadmap.md) (friends by invite link or QR code, two-way friends lists). It has no story yet.
   - A one-off invite code could come before full friends lists.
2. **A record both players can read.** For example, a `Match` model with `allow.ownersDefinedIn('players')`, or an Events namespace with an `OnSubscribe` check against the match's players. The current owner-only pattern can't express this.
3. **Live-session plumbing.** This is stage 4's `SessionLink` (a server or the local network), with the host phone as referee. The roadmap also notes:
   - remote matches across two venues are a "perhaps" in stage 6;
   - Game Center and Google Play Games "can't link friends across iPhone and Android", so they can't be the friends system. The app's `games_services` leaderboard is iPhone-only.
4. **Signed-in players only.** Named players (stage 1) are labels on one phone, so they can't take part in a remote match. Both throwers need accounts, and the app must still never require sign-in just to score.
5. **Review Agent items.** These are new network flows and data leaving the device (§4, §5 and §8 of its checklist). Physical safety also applies: a remote opponent's phone must never prompt anyone towards a lane.

---

## Open Questions for a Spike

- Measure the real one-way delay and best round trip, UK to UK and NZ to NZ, on the London backend.
- Do `ownersDefinedIn` subscriptions deliver to both owners in Flutter?
- How large is the go-sound latency on the test iPhone and the Samsung A06 through `audioplayers`?
- Should the Event API (or the whole backend) sit nearer the players? Amplify Gen 2 deploys a backend to one region.
