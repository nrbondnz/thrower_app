---
title: Which tool renders the simulated footage?
type: wayfinder:research
status: closed
assignee: claude (research subagent)
blocked-by: []
map: map.md
---

# Which tool renders the simulated footage?

## Question

Today's renderer is a plain-Dart ray tracer (`SyntheticScene`, `tool/throw_scenes.dart`, `tool/render_game.dart`). Can it, with reasonable work, produce footage realistic enough for the open vision problems: night and dim light, glare, sensor grain and video compression, flicker, shadows along a blade, stencilled rings with gaps, angled views of stuck knives, boards close up? Or is a proper 3D tool (e.g. Blender with Cycles, scripted from Python, run on Nigel's Windows PC) needed? Compare: realism for each problem, render time for a ~30 s game at 30-60 fps, effort to script scenes with an answer key, Windows setup, and how output reaches the existing `.tfrm` recording format. Primary sources only (tool docs, the repo's code).

## Resolution

Researched 2026-12-06 (subagent, primary sources and measurements on the existing render). Full note: `research/simulator-renderer.md` on the throwaway branch `research/simulator-renderer` (pushed, never merged).

- **Recommendation:** render realistic footage with **Blender** (Cycles, scripted from Python, run headless). Add grain, H.264 compression and `.tfrm` packing in a separate step that doesn't care which renderer made the frames. Making the Dart ray tracer good enough would mean rewriting it as a path tracer. Blender is also independent of the app's code by construction (the independence rule).
- **Catch:** this PC's integrated Vega GPU can't run Cycles (its AMD backend needs RDNA1 or newer), so Blender renders on the CPU. No official timings exist: a one-hour test frame should come first. ffmpeg isn't on the PATH yet.
- **Per problem (Dart vs Blender):** night and dim light, glare, soft shadows and close-ups need Blender; flicker is far better in Blender (rolling shutter, per-light passes); grain and compression are a post step either way; gapped stencils are a few dozen lines in either; angled-knife geometry is already exact in Dart, but realistic steel needs Blender.
- **Render time (Dart, measured):** ~12 min for the 56.6 s game at 15 fps on 7 cores; extrapolated ~13 min for 30 s at 30 fps, ~25 min at 60 fps, ~4× that at 720p, with today's cheap shading.
- **Into `.tfrm`:** header plus JPEG frames; a small stand-alone packer, or video through `pack_recording.dart`. Blender gives an exact answer key (entry pixels from `world_to_camera_view`; pixel masks from Object Index or Cryptomatte passes).
- **Independence:** today's tools break it in three places (`SyntheticScene` in `lib/vision/`; `tool/reference_board.dart` measuring with the app's ring finder and `TargetModel`; `render_game` writing with the app's `FramePack`). Making the Dart renderer independent: its own package, declared (not measured) board geometry, its own packer, about a day or two. The declared-geometry rule applies to a photo board in Blender too. The `.tfrm` layout and the answer-key format need their own spec (simulation spec ticket).
- **Gap 1 finding: 2 of 8 is the detector, not the renderer.** At full resolution all 8 knives show clearly and pass the classifier's size checks. `ThrowWatcher` shrinks each frame to 320 px by sampling; there the six missed knives peak at 0.085–0.119 against the 0.12 threshold that starts an episode (at 640 px all eight clear it). A knife that starts no episode is silently absorbed into the "before" picture. A real phone at that framing would also be shrunk to 320 px. Still open: whether the render's simple knife wobble matches real throws.
