---
title: Would slow-motion frame rates help, and can the app get them?
type: wayfinder:research
status: closed
assignee: claude (research subagent)
blocked-by: []
map: map.md
---

# Would slow-motion frame rates help, and can the app get them?

## Question

Nigel wondered (2026-12-06) whether the camera should run at slow-motion rates (120 or 240 fps) instead of 30–60. Find out: can the app get a **live frame stream** (not a saved video) at 120/240 fps through the Flutter `camera` plugin, or a native path, on recent iPhones and common Android phones, and at what resolution? What happens to exposure, noise and frame-rate stability in dim and indoor light? What's the processing, heat and battery cost for the app's per-frame pipeline (`ThrowWatcher`, which shrinks frames to 320 px)? Where would it help: seeing the knife arrive (the gap-1 finding: missed knives start no episode), Quick draw timing (33 ms per frame at 30 fps), remote Quick draw (timed on each phone)? Primary sources: the plugin's docs and source, Apple AVFoundation and Android Camera2/CameraX docs, the repo.

## Resolution

Researched 2026-12-06 (subagent, primary sources). Full note: `research/slow-motion-frame-rates.md` on the throwaway branch `research/slow-motion-frame-rates` (pushed, never merged).

**Answer: no, not now.** The bar stays at 30 fps.

- **iPhone: probably yes at 1080p.** The `camera` plugin picks among formats at the preset's resolution, sets the frame rate, and silently clamps one it can't reach. Apple lists 1080p slow motion at 120/240 (iPhone 13, 17), so `ResolutionPreset.veryHigh` + `fps: 240` should work. Unconfirmed at 720p (`high`, which the app uses today).
- **Android: no on most phones.** The plugin only sets a target range in a normal session (30–60 on most phones). True 120+ needs Camera2's constrained high-speed session, which gives no CPU-readable frames: native GPU readback, only on some phones (mainly Pixels).
- **Dim light:** exposure can't exceed the frame time: 120 fps is 2 stops less light than 30, 240 is 3 stops; signal-to-noise falls ~2.8× at 240, raising the motion detector's noise floor. Under 8.3 ms per frame the camera can't hide 50 Hz mains flicker, so the light check would show Flickering.
- **Cost:** iPhone frames ~3.7 MB each (~885 MB/s at 240) copied over a platform channel to the main thread; Quick draw analyses every frame on the UI thread (2× work at 120, 4× at 240). Play gains nothing (it already samples one frame per 60 ms).
- **Angled misses (gap 1): no, likely worse.** Consecutive frames each show a smaller change, and noise raises the bar. It's resolution and threshold.
- **Quick draw on one phone: yes**, more ties split. **Remote Quick draw: fps isn't the limit**: matching "go" across phones, beep latency, and frames timed on arrival in Dart (no capture timestamps from the plugin) are bigger errors.
- **Recommendation:** fix the angled misses with more pixels and per-angle thresholds; make 60 fps reliable first (analysis off the UI thread, optionally a native crop-to-luma step); solve "go" timing and capture timestamps before a remote Quick draw; maybe later an iPhone-only test at 120.
