## What the prototype shows

**The question:** can a simulator that shares no code with the app render the supported setup with an exact answer key, so the app can be measured against the scoring bar without waiting for real footage? **Yes, the pipeline works end to end.** Ten scenes (two boards from the throwing line between the throwers, 3–4 m, 1080p at 30 fps, 144 throws and 48 collections in all) were rendered from declared scenes and played through two-target Play's own path in the app. Every difference from the answer key is listed per throw below.

**But none of the app's results can be trusted as fact yet.** The twins (simulated copies of real footage, compared on the detector's working numbers) aren't built yet, so any finding below could be the simulator's fault rather than the app's. Each one says which way the evidence leans.

## Findings

- **Slim knives that go in straight vanish in flat light.** Nigel asked for this case: from the throwing line a slim knife that goes in square shows little more than its end (95–255 px on screen, against 125–1000 px for the wider, tilted knives). On Mark's stencilled boards at 4 m in overcast light the app found **none of 15**; even given the true rings, **2 of 15**, and **11 were scored as bounce-outs** (0 points, no warning): the app saw the throw, then found nothing new on the board. That's the worst kind of miss for the bar, a wrong score that looks right. The same knives in sun were all found (17 of 17 at 4 m), but in sun each knife throws a long, dark shadow across the board, far easier to see than the knife itself; at dusk, with shadows, 17 of 17 found too. So detection of slim knives may rest on their shadows. Leans real (dull steel on grey-brown paint in flat light), but a twin of real overcast footage is needed: the first thing to ask Mark's footage kit for.
- **Scoring is the gap in good light, and tilt is part of it.** In sun, with the rings found at the right size, wider knives tilted 8–42° scored **6 of 11** exactly at 4 m, mostly **one ring too high** (as were the three real misses on the dusk Live test). Slim knives going in straight scored **14 of 17** at 4 m and **13 of 17** at 3 m (true rings): the slant of a tilted knife pulls the entry estimate towards the bull. Leans real.
- **Long shadows make scoring worse whatever the knife.** At dusk (low sun from the left, black rings) detection was perfect, but only **5 of 9** wider knives and **7 of 17** slim ones scored exactly, the errors going both ways, by up to 2 rings. Gap 3 in the inventory, now repeatable on demand. Leans real.
- **The tap-on-the-bull ring finder sometimes takes the board's bark edge for a ring edge**, so ring 1 comes out about **1.5× too big** and knives score high. It happened at 3 m in sun (on 4 of 6 boards) and on Mark's stencilled boards in overcast light (all 4); never at 4 m in sun, at dusk or at night. Given the true rings instead, the sunny 3 m slim scene went from 9 to 13 of 17 exact. **Leans simulator:** on the real photo of Mark's boards the same finder gets every painted edge within 10% (`test/vision/marks_boards_test.dart`); a twin of that photo settles it.
- **The light check works on its fail side:** at night, under one flickering work light, it said **Flickering**, and detection there collapses (1 of 5 found, 4 false throws, no collections), exactly what the check is for. But it said **Light: Good** in the overcast scene where slim knives vanished, and **Rings hard to see** in bright sun on red-to-the-edge boards while detection was perfect. **Unknown** whether these are simulator contrast or real misjudgements; if real, the light check would need a knife-visibility measure.
- **One thrower walking up was taken for a bounce-out** (day, 3 m, right board), so that collection was missed and a false throw counted. Rare (1 of 48 collections).
- **Today's app asks the camera for 720p** (`ResolutionPreset.high` in `lib/camera/live_camera.dart`); the bar says 1080p. These scenes are 1080p, so they test the bar's setup, not today's build; slim knives at 720p would be smaller still.

## What it costs

- Rendering: about 5–10 minutes per 40–60 s scene on 6 cores of this PC (numpy, CPU), ~250–500 MB per recording (gitignored).
- The app side: 5–10 minutes per scene (the app's pure-Dart JPEG decoder at 1080p).
- The bar's 500 simulated throws ≈ 30 scenes ≈ an overnight run. Faster options for the spec: smaller JPEGs, the decoder off the test's critical path, or replaying only the frames the watcher samples.

## What it doesn't do yet

- No check against real footage (twins not built).
- Simple shapes: knives are boxes, the thrower is three boxes, hard shadows only, steel is a plain highlight. Realistic steel, soft light and close-ups were the renderer research's reasons for Blender; the post step and the answer key don't care which renderer made the frames, so Blender can replace `render.py` alone.
- Two knife designs (wider with a handle; slim one-piece), no axes, no people at the line, no wind or camera shake.
- Not the bar's scale: 144 throws, not 500; one seed per scene.

## How to read a scene two ways

`SIM_RINGS=key` runs the app's side with the answer key's true rings instead of a tap on the bull (written to `app_results_key_rings.json`), which separates a ring-finder error from a detection one. Run on three scenes so far: `overcast_4m_marks_slim` (2 of 15 found, 11 as bounce-outs), `overcast_4m_marks` (5 of 10 found, 4 exact), `day_3m_slim_straight` (17 of 17 found, 13 exact).

## Suggested next steps (for Nigel to decide)

1. Build the first twins, as decided: Mark's boards photo (settles the bark edge), then the dusk Live test; and ask Mark's footage kit for slim knives in overcast light, the case most likely to break the bar.
2. Fold what worked into the simulation spec: the contract in `FORMAT.md`, the declared scene, the renderer-blind post step, the app-side harness with both ring modes, the per-throw report with knife footprints.
3. In the vision work, put first: slim knives in flat light (taken for bounce-outs), then the entry point (tilt and shadows).
