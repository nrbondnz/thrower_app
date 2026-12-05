## What the prototype shows

**The question:** can a simulator that shares no code with the app render the supported setup with an exact answer key, so the app can be measured against the scoring bar without waiting for real footage? **Yes, the pipeline works end to end.** Six scenes (two boards from the throwing line between the throwers, 3–4 m, 1080p at 30 fps, 72 throws and 24 collections in all) were rendered from declared scenes and played through two-target Play's own path in the app. Every difference from the answer key is listed per throw below.

**But none of the app's results can be trusted as fact yet.** The fidelity check (twins of real footage, compared on the detector's working numbers) hasn't been settled or built, so any finding below could be the simulator's fault rather than the app's. Each one says which way the evidence leans.

## Findings

- **Scoring is the gap, not detection.** In good light the app found every stuck knife (11 of 11 at 3 m and at 4 m, in sun) and every bounce-out and collection, with no false throws. But even with the board's rings found at the right size, only **6 of 11** were scored exactly at 4 m, and the misses are mostly **one ring too high**. That's the same direction as the three real misses on the dusk Live test (all too high), and fits how the face-on entry estimate works (the knife pixels nearest the bull win, and shadows and the blade's own slant both pull towards the bull). Leans real.
- **Long shadows make it worse.** At dusk (low sun from the left, black rings) detection was perfect (9 of 9, 3 of 3 bounce-outs, 4 of 4 collections) but only **5 of 9** scored exactly, with two 5s scored as 3s where the shadows ran across the rings. Gap 3 in the inventory, now repeatable on demand. Leans real.
- **The tap-on-the-bull ring finder sometimes takes the board's bark edge for a ring edge in strong sun**, so ring 1 comes out about **1.5× too big** and almost every knife scores high. It happened on 3 of the 4 boards at 3 m in sun (including one painted red to the edge like the reference board), and on Mark's stencilled boards in overcast light; never at 4 m in sun, at dusk or at night. Could be the simulator's bark (a sharp dark band) or the app. **Unknown**: the first thing a twin of real footage should settle.
- **Overcast light on Mark's darker stencilled boards at 4 m loses knives:** only 4 of 10 seen (3 taken for bounce-outs, 3 missed) and neither bounce-out seen. The same distance in sun on the reference board lost none, so it isn't distance alone: low contrast between steel and the darker paint in flat light, with each board shrunk to 320 px for motion detection (the renderer research's finding). Leans real, worth a twin.
- **The light check works on its fail side:** at night, under one flickering work light, it said **Flickering**, and detection there collapses (1 of 5 found, 4 false throws, no collections), exactly what the check is for. But in bright sun on red-to-the-edge boards it said **Rings hard to see** while detection was perfect: possibly a false alarm the bar would make costly (Ranked pauses). **Unknown**.
- **One thrower walking up was taken for a bounce-out** (day, 3 m, right board, round 1), so that collection was missed and a false throw counted. Rare (1 of 22 collections).
- **Today's app asks the camera for 720p** (`ResolutionPreset.high` in `lib/camera/live_camera.dart`); the bar says 1080p. These scenes are 1080p, so they test the bar's setup, not today's build.

## What it costs

- Rendering: about 5–6 minutes per 40–60 s scene on 6 cores of this PC (numpy, CPU), ~250–350 MB per recording (gitignored).
- The app side: 5–10 minutes per scene (the app's pure-Dart JPEG decoder at 1080p).
- The bar's 500 simulated throws ≈ 40 scenes ≈ an overnight run. Faster options for the spec: smaller JPEGs, the decoder off the test's critical path, or replaying only the frames the watcher samples.

## What it doesn't do yet

- No check against real footage (the fidelity questions are still open).
- Simple shapes: knives are boxes, the thrower is three boxes, no soft shadows, steel is a plain highlight. Realistic steel, soft light and close-ups were the renderer research's reasons for Blender; the post step and the answer key don't care which renderer made the frames, so Blender can replace `render.py` alone.
- One knife design per throw (three handle colours), no axes, no people at the line, no wind or camera shake.
- Not the bar's scale: 72 throws, not 500; one seed per scene.

## Suggested next steps (for Nigel to decide)

1. Answer the fidelity-check questions, then build the first twin: the dusk Live test boards, to settle the bark-edge and rings-hard-to-see questions.
2. Fold what worked into the simulation-spec ticket: the contract in `FORMAT.md`, the declared scene, the renderer-blind post step, the app-side harness, the per-throw report.
3. Put scoring (the entry point, shadows) at the top of the vision work: detection is close to the bar in good light, scoring is far from it.
