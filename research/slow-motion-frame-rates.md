# Would Slow-Motion Frame Rates Help, and Can the App Get Them?

Research for the wayfinder ticket "Would slow-motion frame rates help, and can the app get them?" (2026-12-06). The question: should the camera run at slow-motion rates (120 or 240 fps) instead of 30–60?

**Short answer:** not now.

- **iPhone:** probably yes through the current `camera` plugin, but only at the resolution the preset already picked, and only by sending 4–8 times as many full frames to Dart.
- **Android:** mostly no. The plugin can only get 120/240 on phones that offer it in a normal camera session. The real slow-motion mode (Camera2's constrained high-speed session) doesn't allow CPU-readable frames at all.
- **Dim and indoor light:** high rates cost the most here: 2–3 stops less light, more noise, and mains flicker that auto-exposure can no longer hide.
- **Seeing a knife arrive (the 45° misses):** more fps doesn't help. It is likely to make that problem slightly worse.
- **Where it would help:** only Quick draw's timing resolution. Get a reliable 60 first.

Sources are the plugin source at the exact versions in `pubspec.lock` (read from the local pub cache), Apple's AVFoundation reference, Android's Camera2 and CameraX reference, and this repo. Statements marked **(inference)** are my reasoning from those sources, not something a source says.

---

## 1. Can the App Get a Live 120/240 fps Frame Stream?

### How the app opens the camera today

- `LiveCamera.open({int? fps})` (`lib/camera/live_camera.dart`) builds a `CameraController(back, ResolutionPreset.high, enableAudio: false, fps: rate, imageFormatGroup: bgra8888 on iOS / yuv420 on Android)`. If `initialize()` throws, it opens again with `fps: null`.
- Only the live Quick draw passes a rate: `LiveCamera.open(fps: 60)` (`lib/providers.dart`). Play uses the default rate.
- Frames reach Dart through `controller.startImageStream`. Each one is stamped `timestamp: _clock.elapsed` **when it arrives in Dart**, not when it was captured. The plugin gives no capture time: `CameraImageData` has `format`, `width`, `height`, `planes`, `lensAperture`, `sensorExposureTime` and `sensorSensitivity`, and nothing else (`camera_platform_interface-2.14.0/lib/src/types/camera_image_data.dart`).
- Versions in use: `camera` 0.12.1, `camera_avfoundation` 0.10.3+1, `camera_android_camerax` 0.7.5+1 (CameraX 1.6.2), `camera_platform_interface` 2.14.0.

### The plugin API

- `CameraController(..., int? fps)` → `MediaSettings.fps`, documented as "Rate at which frames should be captured by the camera in frames per second" (`camera_platform_interface-2.14.0/lib/src/types/media_settings.dart`). It's a single number, not a range. There's no API to list the rates or formats a camera supports.

### iPhone (`camera_avfoundation` 0.10.3+1)

What the plugin does with `fps` (`darwin/.../DefaultCamera.swift`, lines ~205–233, and `FormatUtils.swift`):

1. It sets the session preset from the resolution preset. `ResolutionPreset.high` → `.hd1280x720`, `veryHigh` → `.hd1920x1080`.
2. `FormatUtils.findBestFormat` then looks only at device formats with **the same width and height as the preset's active format**. It picks the one whose supported frame-rate range comes closest to the requested rate. It never moves to another resolution to reach the rate.
3. It sets both `activeVideoMinFrameDuration` and `activeVideoMaxFrameDuration` to `1/fps`. That **fixes** the frame rate: auto-exposure can't slow the frames down in dim light.
4. A rate the format can't reach is **clamped to the nearest supported rate, silently**. Since 0.9.17+5 the changelog says "Adds ability to use any supported FPS and fixes crash when using unsupported FPS". So asking for 240 never throws, and the app's "open again at the default rate" fallback never runs for it. The Known Issues already note this for 60.

Apple's reference backs up the frame-duration part. `activeVideoMinFrameDuration` is "the reciprocal of its maximum frame rate", and setting a value "not found in the active format's `videoSupportedFrameRateRanges` array raises an exception". The plugin avoids that exception by clamping first.

At what resolutions:

- Apple's published specs list "Slo‑mo video support for **1080p at 120 fps or 240 fps**" for the iPhone 13 (support.apple.com/en-us/111872) and the iPhone 17 (support.apple.com/en-us/125089). Both list **720p only at 30 fps** for normal recording. So 1920 × 1080 capture formats at 120 and 240 fps exist on these phones.
- **Not confirmed:** whether each iPhone also has a **1280 × 720** format at 120/240, which is what `ResolutionPreset.high` needs. Apple doesn't publish per-format tables. The plugin can't list formats from Dart. The practical check: open with `fps: 240` and read the debug frames/s label (`FrameRateMeter`).
- With `ResolutionPreset.veryHigh` + `fps: 240`, the plugin would find the 1080p 240 fps format (inference from the code above and Apple's specs).

Delivery to Dart (`DefaultCamera.handleSampleBufferStreaming`):

- Every frame is copied out of the pixel buffer (`Data(bytes:count:)`), wrapped in a Pigeon message and posted to the main thread with `DispatchQueue.main.async`.
- At most **4 frames** can wait for Dart (`maxStreamingPendingFramesCount = 4`). Beyond that, frames are dropped. The Dart side acknowledges a frame as soon as it arrives (`avfoundation_camera.dart`: `_hostApi.receivedImageStreamData()` first thing in the listener), so drops happen when the Dart event loop is busy.
- `alwaysDiscardsLateVideoFrames = true`. Apple: frames are discarded if they're "captured while the dispatch queue handling existing frames blocks".

**Verdict, iPhone:** a 120/240 fps stream through the current plugin is **probably possible** at 1080p (`veryHigh`), and **unknown** at 720p (`high`). Each frame is still a full BGRA frame copied over a platform channel (section 3). No native code would be needed to *ask* for it. Native code would be needed to make it affordable (crop, shrink and take luma before Dart) and to get true capture timestamps (`CMSampleBufferGetPresentationTimeStamp`).

### Android (`camera_android_camerax` 0.7.5+1)

What the plugin does with `fps` (`lib/src/android_camera_camerax.dart` lines ~393–475; `android/.../ImageAnalysisProxyApi.java`, `PreviewProxyApi.java`):

- It sets `_targetFpsRange = (fps, fps)` and applies it to `Preview`, `ImageAnalysis` and `VideoCapture` as `CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE` through `Camera2Interop`, in an ordinary (normal) capture session.
- `ResolutionPreset.high` asks for a 1280 × 720 bound (`_getResolutionSelectorFromPreset`).
- `ImageAnalysis` keeps the CameraX default backpressure, `STRATEGY_KEEP_ONLY_LATEST` (ImageAnalysis.Builder reference: "If not set, the backpressure strategy will default to STRATEGY_KEEP_ONLY_LATEST"). Frames that arrive while the analyzer is busy are dropped, silently. The analyzer runs on the main executor (`ContextCompat.getMainExecutor`). Each frame's planes are fetched over Pigeon before `imageProxy.close()`.

What Android allows:

- `CONTROL_AE_TARGET_FPS_RANGE` must come from `CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES`. That list only guarantees a range up to "the maximum output frame rate of the maximum YUV_420_888 output size", plus the rates of the phone's normal camcorder profiles (CameraCharacteristics reference). The reference also says the actual maximum is `min(aeTargetFpsRange.maxFps, 1 / max(individual stream min durations))`. Its example: ask for {60, 60} with a 33 ms stream, and you get 30.
- **120+ fps is the "constrained high-speed" capability** (`REQUEST_AVAILABLE_CAPABILITIES_CONSTRAINED_HIGH_SPEED_VIDEO`: "frame rate >=120fps"). Its rules (CameraMetadata and CameraDevice references):
  - At most 2 output surfaces.
  - They "must be preview surface (either from `SurfaceView` or `SurfaceTexture`) or recording surface (either from `MediaRecorder.getSurface()` or `MediaCodec.createInputSurface()`)". **No `ImageReader`, so no CPU-readable YUV frames: no `ImageAnalysis`.**
  - Sizes only from `getHighSpeedVideoSizes()`; requests only as bursts (`createHighSpeedRequestList`).
  - AE, AWB and AF are forced to auto, so "no manual control of capture and post-processing parameters is possible".
- The one exception: a phone *may* list high-speed ranges among its normal `aeAvailableTargetFpsRanges`, and then "all normal capture request per frame control and synchronization requirements will apply". Only on such phones could the plugin's normal session reach 120 for `ImageAnalysis`. Nothing guarantees it, and it can only be checked per phone.
- CameraX 1.5 added a high-speed API (Android Developers Blog, "High-Speed Capture and Slow-Motion Video with CameraX 1.5", Oct 2025). `HighSpeedVideoSessionConfig` "groups your VideoCapture and Preview use cases", at "120 and 240 fps" (high frame rate) or "120, 240, and 480 fps" (slow motion). Preview "will typically be limited to a standard rate of at least 30 FPS". It's experimental, and only on phones whose `Recorder.getHighSpeedVideoCapabilities()` isn't null. Google names Pixels and a few others. The blog doesn't mention `ImageAnalysis`; the Camera2 rules above rule it out underneath. The plugin bundles CameraX 1.6.2 but doesn't use this API.

Common phones:

- Nigel's Samsung Galaxy A06 (SM-A065F): Samsung NZ lists "FHD (1920 x 1080)@60fps" video and "Slow motion 120fps @HD". The 120 is almost certainly the camera app using the high-speed path, which the plugin can't use (inference from the Camera2 rules). Whether its normal session lists 60, let alone 120, can only be checked on the phone.

**Verdict, Android:** **no** for 120/240 through the plugin on most phones. The request is applied as a target range, and the camera quietly stays at the highest normal rate (30 or 60). A native path would need a constrained high-speed session with a `SurfaceTexture`, reading the frames back on the GPU (OpenGL/Vulkan) to get pixels. That's a lot of native work, it only works on phones with the capability, and exposure is always automatic.

---

## 2. Exposure, Noise and Stability in Dim and Indoor Light

### Exposure is capped by the frame period

A frame can't be exposed for longer than the gap between frames: Android defines `SENSOR_FRAME_DURATION` as "start of frame readout to start of next frame readout". On iPhone the plugin fixes min = max frame duration, so the cap always applies. On Android a `(fps, fps)` range does the same.

| fps | frame | max exposure | light vs 30 fps |
|-----|-------|--------------|-----------------|
| 30 | 33.3 ms | ≤ 33 ms | 1× |
| 60 | 16.7 ms | ≤ 17 ms | ½ (−1 stop) |
| 120 | 8.3 ms | ≤ 8.3 ms | ¼ (−2 stops) |
| 240 | 4.2 ms | ≤ 4.2 ms | ⅛ (−3 stops) |

- Outdoors in daylight this costs nothing: auto-exposure already uses exposures far shorter than 4 ms.
- Indoors and at dusk, auto-exposure makes up for it with gain (ISO) until it reaches the format's `maxISO`. After that the picture just gets darker. Apple: auto-exposure's maximum duration is "tuned for the current configuration, balancing low light image quality with motion preservation" (`activeMaxExposureDuration`).
- **Noise (inference, standard sensor physics):** with ⅛ of the light, shot-noise signal-to-noise falls by √8 ≈ 2.8× at 240 fps (2× at 120) before gain is applied.
- **What that does to this app (inference):** `MotionDetector` learns the noise and only counts a pixel as changed above `noiseFactor` (6) × σ. Higher noise means a higher threshold, so fewer of a knife's pixels pass, so its changed shape is smaller. That pushes knives below `startSize`, the 45° problem below. `LightMeter` (Light check, #24) would also more often read **Too dark** or **Rings hard to see**.
- iPhone formats can be binned (`isVideoBinned`: "greater low light sensitivity at the cost of reduced resolution"). High-rate formats often are. That softens the loss but doesn't cancel it.

### Mains flicker

- Android's `CONTROL_AE_ANTIBANDING_MODE`: lights "flicker at the rate of the power supply frequency (60Hz or 50Hz)". To avoid it, auto-exposure's "antibanding routines … ensure that the chosen exposure value will not cause such banding".
- **(Inference.)** On New Zealand's 50 Hz mains, a flickering light's brightness repeats every 10 ms. Antibanding works by choosing exposures that are whole multiples of that period, so each frame gets the same light. At 120 fps (≤ 8.3 ms) and 240 fps (≤ 4.2 ms), no whole period fits in a frame. Each frame catches a different part of the flicker:
  - frame-to-frame brightness swings, and rolling bands across the picture;
  - `MotionDetector` compares consecutive frames, so it sees changes over the whole board;
  - `LightMeter` would report **Flickering** (`maxFlicker` 0.04: the board's mean changing 4% between frames).
- LED lights on steady (DC) drivers don't flicker; many cheap ones do.

### Frame-rate stability

- The Known Issues already record that 60 isn't guaranteed: iOS clamps, Android "does its best".
- At 120/240 the extra risk is mostly on the app side. iOS drops frames once Dart is 4 behind; Android keeps only the latest. Both drops are silent. The `FrameRateMeter` label is the only way to see what arrives.

---

## 3. Processing, Heat and Battery

### What arrives per frame (ResolutionPreset.high)

- **iPhone, BGRA 1280 × 720:** ≈ 3.7 MB a frame. That's ≈ 221 MB/s at 60, ≈ 442 MB/s at 120 and ≈ 885 MB/s at 240. At 1080p (`veryHigh`) it's ≈ 8.3 MB a frame, ≈ 2 GB/s at 240.
- **Android, YUV420 1280 × 720:** ≈ 1.4–1.8 MB a frame (depending on how the chroma planes are laid out). That's ≈ 330–440 MB/s at 240.
- On iOS each frame is copied at least twice (pixel buffer → `Data` → Pigeon message) and posted to the main thread. On Android each plane is fetched over Pigeon on the main executor.

### What the app does with each frame

- **Play:** `ThrowWatcher` already **skips frames closer than `interval` = 60 ms** ("~15 a second is enough to see a throw"; `lib/game/throw_watcher.dart`). A faster camera changes nothing in Play except the copying cost: the extra frames are thrown away after crossing the channel.
- **Quick draw:** `interval: Duration.zero` (`quick_draw_watcher.dart`) analyses every frame of both boards' crops on the UI thread: `frameToLuma` → `MotionDetector` → `LightMeter`. Design Decisions and the Known Issues already flag heat and "s behind" at **60 fps**. 120 doubles that work, and 240 quadruples it.

### Heat and battery

No primary source gives figures for these phones (an estimate, inference):

- The app's cost grows about in step with the frame rate, since every frame is copied and analysed.
- The sensor, ISP and memory traffic also scale with the rate.
- The 10-minute heat check at 60 fps hasn't been done yet (Device Test Plan / Mac Handoff). Doing it first is the obvious step.

### What would make high rates affordable (inference)

- A native step that crops each board and shrinks it to luma *before* Dart. A 320 px luma crop is ≈ 0.1 MB, against 3.7 MB.
- Running the analysis off the UI thread (the long-lived worker isolate already named in the Known Issues).
- Both are worth doing at 60 fps anyway.

---

## 4. Where It Would Help, and Where It Wouldn't

### Seeing a knife arrive (the 45° misses): no

- **The finding:** on the simulated 45° view, 6 of 8 stuck knives never start a motion episode. Their peak changed shape is 0.085–0.119 against `startSize` 0.12 (`MotionDetector`; the shape is "pixels ÷ the region's side, i.e. the length of a 1 px wide streak in region sides"). The render is 15 fps (`story-checkpoint-virtual-thrower.md`), close to Play's ~16 fps analysis rate.
- **Why more fps doesn't help (inference from `motion_detector.dart`):** the detector measures the largest shape that changed **between consecutive analysed frames**.
  - That shape is limited by how long the knife looks in the picture at ~320 px: a matter of resolution, viewing angle and threshold.
  - At higher rates the knife moves less between frames, and each frame's motion blur is shorter (shorter exposure). So each pair of frames shows a **smaller** change, not a bigger one.
  - Dim-light noise raises the threshold as well (section 2).
- So 120/240 fps would leave the 45° misses as they are, or make them worse. Two side effects:
  - If Quick draw ran at 120/240, its consecutive-frame comparison (tuned on 15–60 fps footage) would need to compare with a frame a fixed *time* back (e.g. ~16–33 ms), not just the previous frame. Otherwise impacts could start later or be missed.
  - Play's 60 ms `interval` already does this kind of subsampling.
- **What does help:** more pixels on the board, and the threshold. Analyse the board's crop at more than 320 px, zoom in, or set `startSize` for the viewing angle.

### Quick draw timing (one phone, two boards): yes, but get a reliable 60 first

- A knife is timed at the first frame that shows its impact, so the reading is up to one frame late. Two knives within one frame are a tie, broken by score (the KATTA rule).
- One frame is 33 ms at 30 fps, 17 ms at 60, 8.3 ms at 120 and 4.2 ms at 240. The recorded duel had its knives **2 frames apart at 60 fps** (Known Issues): a tie at 30, separated at 60.
- Both boards are crops of the **same** frames (`CroppedCamera`), so arrival-time jitter cancels out. Only which frame each impact first appears in matters. Here more fps really does split more ties.
- But today's 60 isn't reliably delivered or kept up with on the slower phone (Known Issues: the Samsung A06 analysed a 60 fps clip at 11–12 fps). 120/240 only helps once the pipeline delivers and analyses every frame.

### Remote Quick draw (each phone times its own thrower): fps is not the limit

- Each phone's frame timing adds up to one frame of error (0 to +T). The difference between two phones can be off by up to ±T: ±33 ms at 30 fps, ±17 ms at 60, ±8 ms at 120.
- Bigger error sources sit on top of that:
  - matching the two phones' clocks, or "go", over the network;
  - when the start beep actually plays on each phone (audio output latency);
  - stamping frames when they **arrive in Dart** rather than when they were captured. The plugin gives no capture time (section 1). Main-thread load adds jitter, which no longer cancels between two phones.
- Fixing those (a shared "go", capture timestamps through a native path) matters more than 120 fps. Once they're fixed, 60 fps gives ±17 ms.

---

## Recommendation

1. **Don't switch to 120/240 fps now.** Android mostly can't do it through the plugin, and on iPhone the copying and analysis cost goes up 2–4×. It also costs the most in exactly the conditions the Light check (#24) is fighting: dim light and flicker.
2. **Keep fixing the 45° misses with resolution and thresholds**, not frame rate.
3. **Make 60 fps real for Quick draw first.** Move analysis off the UI thread (worker isolate). Consider a small native step that crops and shrinks to luma before Dart. Confirm the delivered rate with the frames/s label on both phones, in the dimmest lighting expected.
4. **For remote Quick draw:** solve "go" timing and capture timestamps first. Neither depends on the frame rate.
5. **If ties at 60 fps turn out to matter later:** try an iPhone-only experiment. `LiveCamera.open(fps: 120)` (then 240), first at `ResolutionPreset.high`, then `veryHigh`. Read the frames/s label and `CameraImage.sensorExposureTime` indoors and outdoors. Give the Quick draw detector a time-based comparison gap. Android would need native high-speed code and isn't worth it for this.

---

## Sources

- **Repo:**
  - `lib/camera/live_camera.dart` (`open`, `_toFrame`)
  - `lib/providers.dart` (`open(fps: 60)`)
  - `lib/game/throw_watcher.dart` (`interval`)
  - `lib/game/quick_draw_watcher.dart`
  - `lib/vision/motion_detector.dart` (`startSize`, `noiseFactor`, `MotionUpdate.shape`)
  - `lib/vision/light_meter.dart` (`maxFlicker`)
  - `lib/camera/frame_rate_meter.dart`
  - `docs/thrower/Troubleshooting/Known Issues.md` (Live Quick Draw: 60 fps Is Asked For, Not Guaranteed)
  - `docs/thrower/stories/story-checkpoint-virtual-thrower.md`
  - `test/game/virtual_game_replay_test.dart`
- **Plugin source (pub cache, exact versions from `pubspec.lock`):**
  - `camera-0.12.1/lib/src/camera_controller.dart`
  - `camera_platform_interface-2.14.0/lib/src/types/media_settings.dart` and `camera_image_data.dart`
  - `camera_avfoundation-0.10.3+1/darwin/camera_avfoundation/Sources/camera_avfoundation/DefaultCamera.swift` and `FormatUtils.swift`, `lib/src/avfoundation_camera.dart`, `CHANGELOG.md`
  - `camera_android_camerax-0.7.5+1/lib/src/android_camera_camerax.dart`, `android/src/main/java/io/flutter/plugins/camerax/ImageAnalysisProxyApi.java` and `PreviewProxyApi.java`, `android/build.gradle.kts` (CameraX 1.6.2)
- **Apple:**
  - AVCaptureDevice: `activeVideoMinFrameDuration`, `activeVideoMaxFrameDuration`, `activeMaxExposureDuration`, `exposureDuration`; AVCaptureDevice.Format: `videoSupportedFrameRateRanges`, `isVideoBinned`; AVCaptureVideoDataOutput: `alwaysDiscardsLateVideoFrames` (developer.apple.com/documentation/avfoundation)
  - iPhone 13 tech specs: https://support.apple.com/en-us/111872
  - iPhone 17 tech specs: https://support.apple.com/en-us/125089
- **Android:**
  - CameraDevice, constrained high-speed recording: https://developer.android.com/reference/android/hardware/camera2/CameraDevice
  - CameraMetadata `REQUEST_AVAILABLE_CAPABILITIES_CONSTRAINED_HIGH_SPEED_VIDEO`: https://developer.android.com/reference/android/hardware/camera2/CameraMetadata
  - CameraCharacteristics `CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES`: https://developer.android.com/reference/android/hardware/camera2/CameraCharacteristics
  - CaptureRequest `CONTROL_AE_TARGET_FPS_RANGE`, `CONTROL_AE_ANTIBANDING_MODE`, `SENSOR_FRAME_DURATION`, `SENSOR_EXPOSURE_TIME`: https://developer.android.com/reference/android/hardware/camera2/CaptureRequest
  - CameraX ImageAnalysis.Builder (backpressure default): https://developer.android.com/reference/androidx/camera/core/ImageAnalysis.Builder
  - High-Speed Capture and Slow-Motion Video with CameraX 1.5: https://android-developers.googleblog.com/2025/10/high-speed-capture-and-slow-motion.html
  - Samsung Galaxy A06 (SM-A065F) specs: https://www.samsung.com/nz/smartphones/galaxy-a/galaxy-a06-black-64gb-sm-a065fzkdxnz/
