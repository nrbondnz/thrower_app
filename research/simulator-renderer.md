# Which tool renders the simulated footage?

Research for the wayfinder ticket `docs/thrower/wayfinder/reset-plan/02-simulator-renderer.md` (2026-12-06). Sources are the repo's own code (cited as `path:line`) and the official Blender manual and API pages, version 5.3 (the "latest" manual on 2026-12-06). I also ran two read-only probes on the existing render. Neither was committed (method in [The 2-of-8 data point](#the-2-of-8-data-point-renderer-or-detector)).

## Recommendation

**Use Blender (Cycles, scripted from Python, run headless) for the realism the open problems need. Keep the post-processing (sensor grain, video compression, JPEG packing into `.tfrm`) as a separate, renderer-independent step.** The Dart ray tracer is a fine geometric test bed, but it is a single-bounce tracer with one sun and constant ambient light. Night lighting, lamps, glare, flicker and soft shadows would mean writing a path tracer in Dart, which is a rewrite, not "reasonable work". The new independence rule (below) adds more weight: the Dart renderer would have to be pulled out of `lib/` and lose its app-measured board anyway, whereas Blender starts out independent.

Caveat: this PC (Ryzen 7 4700U, integrated Radeon Vega graphics, 8 cores, 31 GB) can't run Cycles on its GPU. The manual's HIP backend needs "RDNA1 architecture or newer", and the Vega iGPU is older ([GPU Rendering](https://docs.blender.org/manual/en/latest/render/cycles/gpu_rendering.html)). So Cycles renders on the CPU here. No official per-frame timings exist, so a one-hour spike should measure Cycles on this PC before committing to it (see [Render time](#render-time-for-a-30-s-game)).

## What today's renderer is

- **`SyntheticScene`** (`lib/vision/synthetic_scene.dart`, 616 lines) is a pure-Dart ray caster, one primary ray per sub-pixel (`render`, :189–218).
- **Lighting:** one fixed directional sun (`_sun`, :159), Lambert shading plus a constant ambient term (`light = 0.42 + 0.58 * lit`, :256). There is one hard shadow ray towards the sun (`_inShadow`, :296–299) and a fixed specular "shine" on steel (:270–271).
- **What's missing:** no indirect light, no area or point lights, no reflections, no exposure model.
- **Geometry:**
  - The board face is the plane z = 0 at the origin with an irregular bark edge (:242–247, :301–334), on a three-legged stand.
  - Knives and people are boxes (`_boxes`, :167–171). Knives are fixed sizes: 7.5 cm of blade showing, 10 cm handle (:154–158).
  - Only the camera moves (`cameraPosition`, a pinhole, no lens distortion: `project`, :221–226).
- **Board face:**
  - Generated wood with circular painted rings (`_paintAt`, :381–401; paint depends only on radius).
  - Or a photo texture (`PhotoBoardTexture`, `lib/vision/photo_board_texture.dart`). Its knife-removal step refills from "the same ring a little further round, which works because the rings are circular" (:11–13).
- **Time and camera effects** (`tool/throw_scenes.dart`):
  - 15 fps, 640 × 360 (:14–15).
  - Motion blur from 4 instants across a 1/60 s shutter, only when something moves (`blurredFrame`, :241–256).
  - Gaussian noise, σ 2.5 per channel (`withNoise`, :259–268).
- **Game driver** (`tool/render_game.dart`):
  - Renders each settled board state once and reuses it with fresh noise. Moving frames are spread over cores with `Isolate.run`.
  - Encodes JPEG at quality 85 and packs with the app's `FramePack.build` into `game.tfrm`. Writes `truth.json` with each throw's time, `entryNormalised` and score.
  - Measured cost (`docs/thrower/stories/story-checkpoint-virtual-thrower.md`, Task 1 and Notes): about 7 s a frame single-threaded at 640 × 360 with 4 blur samples. The 56.6 s `solo_3_rounds` game (849 frames, 347 distinct renders) took about 12 min on 7 cores. The output is 42 MB.
- **Answer key:** exact by construction for geometry. `RenderedScene.knives` gives each knife's projected entry pixel and score (:207–217). `ringEdges` gives each ring boundary projected as 72 points (:210–216).

## Per-problem verdict

Each problem below gives what the Dart renderer would need, then what Blender offers.

### Night and dim light

- **Dart:** not possible today. The renderer has one sun and constant ambient light (:256), with no point, spot or area lights, no falloff and no exposure. Night means lamps and floodlights with inverse-square falloff and soft shadows, so Dart would need new light types plus many shadow samples per pixel. That is a sizeable extension.
- **Blender:** native. Point, spot, area and sun lights, with colour set by blackbody temperature ([Light Objects](https://docs.blender.org/manual/en/latest/render/lights/light_object.html)).
- **Verdict:** Blender.

### Glare

- **Dart:** partial at best. Blown highlights could be faked by raising light levels and clamping. Specular glare from a lamp on the varnished face or steel needs a glossy BRDF and reflections, which don't exist (the "shine" is a fixed term, :270–271).
- **Blender:** native glossy shading, plus a compositor **Glare** node for bloom, streaks and fog glow ([Glare Node](https://docs.blender.org/manual/en/latest/compositing/types/filter/glare.html)).
- **Verdict:** Blender.

### Sensor grain and video compression

- **Either renderer:** this is post-processing, independent of the renderer. Today's grain is plain Gaussian (`withNoise`), not signal-dependent shot noise. There is no inter-frame codec, only per-frame JPEG (`render_game.dart`, quality 85).
- **Better model:** add brightness-dependent noise in a post step, then encode to H.264 with ffmpeg and unpack to JPEG frames. `tool/pack_recording.dart` already does that last step from any video (`ffmpeg -vf fps=N -q:v Q`, :35–37). Blender can also write H.264/H.265/AV1 itself, with a CRF setting ([Output Properties](https://docs.blender.org/manual/en/latest/render/output/properties/output.html)).
- **Verdict:** tie. Do it in a shared post step.

### Flicker

- **Dart:** possible for whole-frame flicker by scaling the light each frame. Rolling-shutter banding (the real look under mains-powered LEDs) needs per-row time, which doesn't exist.
- **Blender:** a light's strength can be animated. Cycles has **Rolling Shutter** ("from the top of the image to the bottom") as part of motion blur ([Motion Blur](https://docs.blender.org/manual/en/latest/render/cycles/render_settings/motion_blur.html)). **Light Groups** give per-light passes that "can then be combined in compositing … to change the color and intensity of individual lights without having to re-render" ([Passes](https://docs.blender.org/manual/en/latest/render/layers/passes.html)). That makes per-frame flicker cheap: render each light once, then mix per frame.
- **Verdict:** Blender. Light Groups are a strong reason.

### Shadows along a blade

- **Dart:** hard sun shadows already exist (`_inShadow`), so a blade casts a crisp shadow. Soft shadows from area lights or overcast sky, and contact shadows, need multi-sample shadows (not present).
- **Blender:** native soft shadows and indirect light.
- **Verdict:** Dart is OK for a hard sun. Blender for everything else.

### Stencilled rings in arcs with gaps

- **Dart:** reasonable work. `_paintAt` depends only on radius (:381–401). Adding an angular mask (arcs with gaps), uneven radii and black paint is a few dozen lines. Mark's boards have a red bull, then two black rings each in four arcs, at about 0.43 / 0.60 / 0.80 of the outer edge (`docs/thrower/stories/story-checkpoint-gapped-rings.md`:4, :30). The photo-texture route is fragile here, because knife removal assumes circular rings (`photo_board_texture.dart`:11–13).
- **Blender:** a procedural material or a painted texture.
- **Verdict:** either. Dart is cheapest.

### Angled views of stuck knives

- **Dart:** geometry is already right: per-knife pitch and yaw (`StuckKnife`, :24–44), any camera pose, exact projection. What's missing is steel realism (reflections of the sky and surroundings, which strongly change how bright a blade looks from an angle).
- **Blender:** importable or modelled knives with glossy metal.
- **Verdict:** Dart for geometry. Blender for appearance.

### Boards close up

- **Dart:** resolution is just a parameter, but cost scales with pixels. The generated wood has procedural grain (:350–354). A photo texture is limited by the photo's resolution, and close up, box knives and a flat face look synthetic.
- **Blender:** displacement, bump and texture detail. Depth of field is available.
- **Verdict:** Blender for realism. Dart is acceptable for geometry-only tests.

### Summary

The Dart renderer can reasonably add **gapped rings** and **frame-level flicker**, and already handles **angled geometry** and **hard sun shadows**. It can't reasonably reach **night, glare, soft shadows, realistic steel or close-up detail** without becoming a path tracer.

## Render time for a 30 s game

**Dart, measured.** About 7 s a frame at 640 × 360 with 4 blur samples, single-threaded. About 12 min for 56.6 s at 15 fps on 7 cores, because settled frames are reused. Scaling linearly from that game:

- **30 s, 30 fps, 640 × 360:** about 370 renders, about 13 min
- **30 s, 60 fps, 640 × 360:** about 740 renders, about 25 min
- **30 s, 30 fps, 1280 × 720:** about 4 × pixels, about 50 min
- **30 s, 60 fps, 1280 × 720:** about 100 min

These are extrapolations: renders are proportional to moving time × fps, and cost to pixels. They hold only for today's cheap shading. Soft shadows or area lights multiply the rays per pixel. Changing light (flicker, a lamp switched on) also breaks the settled-frame reuse, unless light contributions are rendered separately and mixed.

**Blender.** The official manual gives no per-frame timings. It does document the controls that bound the cost:

- **Time Limit** per frame ("stops rendering if the time exceeds the limit").
- **Adaptive Sampling** with a Noise Threshold.
- **Denoising** ("a less noisy image without requiring more samples").
- All from [Sampling](https://docs.blender.org/manual/en/latest/render/cycles/render_settings/sampling.html).

On this PC Cycles is CPU-only (HIP needs RDNA1+). The cost is unknown until measured, so the first step is a spike: one 720p frame of a board, a knife and a lamp, with the time limit set. The same reuse trick works in Blender: render the settled states once, and with Light Groups re-light per frame in the compositor without re-rendering.

## Scripting scenes with an exact answer key

- **Dart:** done today. Truth comes straight from the scene: `project(_onBoard(u, v))` and `_score` (:207–234), written to `truth.json` by `render_game.dart`.
- **Blender:** scripted with `bpy` and run headless:
  - The command line has `-b` (background), `-P <script>`, `-a` (render frames start to end), `-s`/`-e`, `-o <path>`, `-F JPEG|PNG|…` and `-E <engine>`. Cycles options come after `--`, e.g. `--cycles-device CPU`. `--python-exit-code` makes script errors fail the run ([Command Line Arguments](https://docs.blender.org/manual/en/latest/advanced/command_line/arguments.html)).
  - Entry pixels: `bpy_extras.object_utils.world_to_camera_view(scene, obj, coord)` returns normalised camera coordinates for a 3D point, with (0, 0) at the bottom left ([bpy_extras.object_utils](https://docs.blender.org/api/current/bpy_extras.object_utils.html)). Project each knife's entry point and the ring circles (sampled points) the same way `SyntheticScene` does.
  - Optional pixel-exact masks: **Object Index** and **Cryptomatte** passes (Cryptomatte "works with transparency, as well as motion blur and depth of field"). **Depth** and **Vector** (motion) passes are also available ([Passes](https://docs.blender.org/manual/en/latest/render/layers/passes.html)).
- **Effort:** the scene description (board, rings, knives, pitch and yaw, throw timeline) is the same either way. In Blender the work is the Python that builds it, plus a hand-made or procedural knife and stand. A first scripted scene is likely a few days. That's an estimate, not a source.

## Windows setup

- **Dart:** nothing new. It's already in the repo toolchain.
- **Blender:** download the installer (needs administrator rights) or the zip (no administrator rights; "extract Blender to the desired folder"). It is also on the Microsoft Store. A portable installation keeps it self-contained ([Installing on Windows](https://docs.blender.org/manual/en/latest/getting_started/installing/windows.html)). For a pinned, scriptable tool the zip is the natural choice, with the version recorded in the repo.
- **ffmpeg:** not on this PC's PATH today, but needed for the compression step (`tool/pack_recording.dart` requires it).

## How output reaches `.tfrm`

- **The format:** `.tfrm` is simple and fully specified in `lib/camera/frame_pack.dart`:7–9. The file starts with the four bytes `TFRM`, then u16 version 1, u16 width, u16 height, u16 fps and a u32 frame count. Then come u32 offsets × (count + 1), then the JPEG bytes, all little-endian.
- **How the app reads it:**
  - `RecordedCamera` plays it at `1/fps` per frame (`lib/camera/recorded_camera.dart`:150). It decodes each JPEG to BGRA (:84–113) and declares `minChange => 20` for recordings (:204).
  - Width, height and fps are u16, so 60 fps and 1080p fit.
- **From Blender:** two routes.
  1. Render JPEG frames with `-F JPEG`, then pack with a 30-line stand-alone packer (a Python `struct` script, no app code).
  2. Render or encode to H.264 and run `dart run tool/pack_recording.dart video.mp4 out.tfrm --fps N`. This route also gives the real codec artifacts.

## The 2-of-8 data point: renderer or detector?

**The code points to a detector limitation. The renderer did draw every knife clearly.**

### Probe 1: before/after difference at full resolution

I compared the settled frame before each stuck knife with the settled frame after it, in the existing render (`test/fixtures/virtual_games/solo_3_rounds/game.tfrm` in the main checkout), at 640 × 360.

- **Visible:** all 8 knives show, with peak differences of 94–158 levels against frame noise σ ≈ 3.8.
- **Size:** blobs of 89–235 px at the recordings' threshold of 20, which is 0.47–1.24% of the target's area.
- **Thickness:** 13–40 px.
- **Against the classifier's gates:** every knife passes. Knives are documented as 0.3–1.4% of the target (`lib/vision/throw_classifier.dart`, doc comment). The floor is `minKnifeShare` 0.25% (47.5 px here) and thickness must be ≥ 2.

### Probe 2: the real pipeline

I replayed the render through the app's own path, `RecordedCamera` → `ThrowWatcher`, as in `test/game/live_replay_test.dart`.

- **Episodes:** six of the eight knives (scores 5, 4, 3 in round 1; 4 in round 2; 3, 5 in round 3) **never start a motion episode**.
- **Shape size:** `ThrowWatcher` downsamples each frame to 320 px by *sampling, not averaging* (`frameToLuma`, `lib/vision/luma_image.dart`:29–34). At that size, the largest frame-to-frame changed shape near those six impacts peaks at 0.085–0.119 region sides. The start gate is `startSize` 0.12 (`lib/vision/motion_detector.dart`:178).
- **The two found knives:** 0.247 and 0.324. They are the two high on the board (scores 2 and 1).
- **At 640 px:** the same detector sees 0.26–0.93 for all eight.

### Why the six missed knives vanish

While watching, the detector replaces its reference with the current frame whenever the frame looks still (`_reference = image`, `motion_detector.dart`:293–297). So a knife that doesn't start an episode is absorbed into the "before" picture, and the settled comparison that would find it never runs. The code already flags the thin-knife risk: "Tolerance alone also hides a thin knife (1–2 px wide at 320 px)" (`lib/vision/image_difference.dart`:52–55).

### The camera's resolution doesn't matter

Because the watcher always samples down to 320 px, a real 1080p phone at the same framing would feed the same 320 × 180 image to the gate. So the render's 640 × 360 isn't the cause.

### Remaining renderer caveat

The render's impact model is simple: a 4° wobble decaying in about 0.1 s (`throw_scenes.dart`, `stick`), and a short flight. Real knives may wobble more and so trip the gate more easily. Whether real footage at 45° from 2 m behaves the same is a fidelity question for ticket 05, not evidence against the detector reading above.

## Independence from the app's code (Nigel's constraint, 2026-12-06)

The constraint: the simulator never imports or references `lib/`, and creates its own answer key. The app marries to the simulator, and the only shared thing is a stand-alone spec of the recording and answer-key formats.

### Where today's tools break it

- **The renderer lives in the app:** `SyntheticScene` is in `lib/vision/` and imports `lib/vision/ellipse.dart` (`Point2`), `photo_board_texture.dart` and `rgb_image.dart` (:3–5).
- **`tool/reference_board.dart` measures the board with the app** (`buildTargetLocator(boundaries).locate(photo)`, using `TargetModel.katta()`). That measurement becomes the texture's centre and scale, the `paintedRingRadii` written to `truth.json`, and the scores (`render_game.dart` `scoreOf` uses those radii). A ring-finder bug would therefore move the truth with it.
- **The packer is the app's:** `render_game.dart` imports `package:thrower_app/camera/frame_pack.dart` to write `.tfrm`. `throw_scenes.dart` imports the app's `rgb_image.dart` and `synthetic_scene.dart`.
- **App tests use the renderer:** `test/vision/synthetic_scene_test.dart` imports it. If the renderer moves out, that test's dependency has to be decided too: keep a frozen copy for vision unit tests, or switch it to simulator output files.

### Option 1: make the Dart ray tracer independent

- **Move it out:** move `synthetic_scene.dart`, `photo_board_texture.dart`, `throw_scenes.dart` and `render_game.dart` (about 1,400 lines) into a separate Dart package, e.g. `simulator/` with its own `pubspec.yaml`, depending only on `package:image`.
- **Own basics:** its own `Vec3`, `Point2` and RGB buffer (trivial).
- **Declared board geometry:** replace `reference_board.dart`'s measurement. Board geometry must be *declared*, not measured with app code. Either:
  - (a) generate the board procedurally, so ring radii, arcs and gaps are inputs and exact by construction; or
  - (b) for a photo board, record the ring radii and centre once by hand (annotated points) in a board JSON.
- **Own packer:** write `.tfrm` from the stand-alone format spec (about 40 lines) instead of `FramePack.build`.
- **Effort:** about a day or two of mechanical work.
- **Result:** independence, but still the realism limits above.

### Option 2: Blender

Blender is independent by construction. It is a separate program, scripted in Python, that can't import Dart. Its answer key comes from its own scene (`world_to_camera_view` on declared geometry), and its output reaches the app only as files (JPEG frames → a stand-alone packer, or a video → `pack_recording.dart`). The same rule about board geometry applies to it: a photo texture's rings must be declared by hand or generated, never measured by the app's ring finder.

### Either way

- **Write the shared format spec as its own document:** the `.tfrm` layout (today only in the `frame_pack.dart` doc comment) and the answer-key schema (today the ad hoc fields of `truth.json`). Ticket 07 (simulation spec) is the natural home.
- **App-side conformance:** an app test checks `FramePack.parse` against a spec-written sample. A stand-alone packer test lives with the simulator. Neither imports the other.
- **The 2-of-8 probes above** imported app code (`FramePack`, `MotionDetector`). That's correct for an *app-side* test that marries to simulator output, and is the direction the rule allows.

## Sources

- **Repo:**
  - `lib/vision/synthetic_scene.dart`, `lib/vision/photo_board_texture.dart`
  - `tool/throw_scenes.dart`, `tool/render_game.dart`, `tool/reference_board.dart`, `tool/render_camera_views.dart`, `tool/pack_recording.dart`
  - `lib/camera/frame_pack.dart`, `lib/camera/recorded_camera.dart`
  - `lib/game/throw_watcher.dart`, `lib/vision/motion_detector.dart`, `lib/vision/image_difference.dart`, `lib/vision/luma_image.dart`, `lib/vision/throw_classifier.dart`, `lib/vision/light_meter.dart`
  - `test/game/live_replay_test.dart`
  - `docs/thrower/stories/story-checkpoint-virtual-thrower.md`, `docs/thrower/stories/story-checkpoint-gapped-rings.md`
- **Blender 5.3 manual:**
  - [GPU Rendering](https://docs.blender.org/manual/en/latest/render/cycles/gpu_rendering.html)
  - [Command Line Arguments](https://docs.blender.org/manual/en/latest/advanced/command_line/arguments.html)
  - [Motion Blur](https://docs.blender.org/manual/en/latest/render/cycles/render_settings/motion_blur.html)
  - [Sampling](https://docs.blender.org/manual/en/latest/render/cycles/render_settings/sampling.html)
  - [Passes](https://docs.blender.org/manual/en/latest/render/layers/passes.html)
  - [Output Properties](https://docs.blender.org/manual/en/latest/render/output/properties/output.html)
  - [Light Objects](https://docs.blender.org/manual/en/latest/render/lights/light_object.html)
  - [Glare Node](https://docs.blender.org/manual/en/latest/compositing/types/filter/glare.html)
  - [Installing on Windows](https://docs.blender.org/manual/en/latest/getting_started/installing/windows.html)
- **Blender API:** [bpy_extras.object_utils](https://docs.blender.org/api/current/bpy_extras.object_utils.html)
- **Probes:** two scratch scripts run 2026-12-06 against the main checkout's rendered `solo_3_rounds` (not committed):
  - a before/after luma difference with 8-connected blobs at 640 × 360;
  - a replay through `RecordedCamera` → `ThrowWatcher`, plus `MotionDetector` fed 320 px and 640 px luma.
