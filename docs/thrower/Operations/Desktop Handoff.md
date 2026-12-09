# Desktop Handoff: Photo-real Rendering (Round 9)

Written 2026-12-08 on the laptop, for a Claude Code session on Nigel's desktop. Nigel is moving the Blender rendering there because the desktop has more power and possibly an NVIDIA GPU. **Start by reading this page, then [[15-play-simulation-findings]]** (`docs/thrower/wayfinder/reset-plan/15-play-simulation-findings.md`, rounds 1–8 under "Proposal").

## What This Work Is

- **The question:** can the app find where a knife went in without being fooled by its shadow? Today's rule (`faceOnEntry`) takes the shape's pixels nearest the bull, and the shadow counts, so knives score too high (reset plan Gap 3).
- **The prototype:** a "toolbag" entry rule ("New"). It fits the knife and its shadow as two lines, takes a clear bend as the entry, and otherwise lets tools vote: contact darkening, the lean from the locked board's shape, the width taper and others. Detail: [[Scoring Tools]] (`docs/thrower/Architecture/Scoring Tools.md`) and `docs/web/components/scoring-toolbag.html`.
- **Where it stands:** on the simple (numpy) scenes, the New rule scores about 95% exact on held-out throws on a full-size board, against 52–59% for today's rule. But Nigel couldn't tell a 2 from a 3 by eye on those scenes, so they aren't realistic enough to trust. **Round 9 renders photo-real scenes in Blender** and reruns both rules on them, unchanged.
- **Status:** a prototype, not in the app, and nothing on main except docs. The reset plan's freeze still applies.

## Branches and Worktrees

- **`prototype/simulator`** (latest `d2aaa9a`): the Python simulator, which never imports `lib/`. Round 9's Blender code is in `prototype/simulator/blender/`:
  - `scene9.py`, `board_texture.py`, `post9.py`, `photoreal9.py`
  - `fetch_assets.py`
  - `ASSETS.md` (sources and licences, all CC0)
  - `README.md`
- **`prototype/scoring-check`** (latest `25b0ba1`): the Flutter app with the Scoring check screen and the New rule in `lib/`. The harness is in `test/prototype/`; its scripts run only with `PROTOTYPE=1`.
- **`prototype/shadow-entry`**: the harness for rounds 1–5, superseded by `prototype/scoring-check`.
- **On the laptop** these were worktrees beside the main repo (`thrower_app-simulator-prototype`, `thrower_app-shadow-prototype`). On the desktop, make the same with `git worktree add ../thrower_app-simulator-prototype prototype/simulator` (and the same for `prototype/scoring-check`), after `git fetch`.

## Step 1 on the Desktop: Check the Machine

1. **GPU:** run `nvidia-smi`. Note the card, its memory and the driver. No output means no NVIDIA card or driver.
2. **Blender:** Nigel thinks it's installed but may be old. Check `C:\Program Files\Blender Foundation\` and `blender --version`.
   - Whatever is there, **use the same version as the laptop: Blender 5.2.5 LTS, the portable zip**, unzipped to `C:\dev\tools\blender\blender-5.2.5-windows-x64\`.
   - Get it from https://download.blender.org/release/Blender5.2/ and check the sha256 against `blender-5.2.5.sha256`. Don't run an installer and don't need admin.
   - Using the same version keeps renders comparable.
3. **Assets:** `python fetch_assets.py` (in `prototype/simulator/blender`) downloads the CC0 HDRIs and textures to `C:\dev\tools\sim-assets` (or `SIM_ASSETS`). They're not in git.
4. **Test render:** render one shot on CPU and one on GPU, if there is one, and time them.
   - The laptop CPU took 79–110 s for a full 1080p frame and about 14 s for a board-region crop.
   - For GPU, set Cycles to OptiX (RTX cards) or CUDA in `scene9.py` (see the README).
5. **Decide** from the timings. GPU at a few seconds a frame means render full frames, and consider more than 312 throws. CPU only means use the board-region crops as planned (about 2 h on the laptop).
   - Tell Nigel the card, the timings and the choice before the long render.

## Step 2: Resume Round 9

In `prototype/simulator/blender`:

1. `python board_texture.py marks 1 ../out/r9/boards/marks_1`
2. `python board_texture.py ikthof 2 ../out/r9/boards/ikthof_2`
3. `python photoreal9.py render`: 312 throws plus 24 calibration knives. It skips frames already done, so it can be stopped and restarted. **Run it in the background.**
4. `python photoreal9.py assemble`

`photoreal9.py` has only passed a syntax check: expect to fix small things on its first run.

**Done so far in round 9:**
- The look-check sheet was approved by Nigel ("2 hours is not an issue, do that please").
- The post step was tuned against Mark's frames (`test/fixtures/marks_boards/`) and the live clip. Only noise was off, so sensor noise is now 0.45× and colour 0.93×. Each set shares its before frame's exposure.
- Rings are equal 0.2 steps in both board styles, matching the app's ring model.
- ffmpeg isn't installed on the laptop, so JPEG stands in for H.264 compression. If the desktop has ffmpeg, use real H.264.

## Step 3: After the Render

1. **Write the harness for photo-real scenes.** It doesn't exist yet. Run **Today's and the New rule (round 8), unchanged**, at the camera's resolution.
   - Report exact %, too high and too low, by knife type × sun × slant.
   - This is a held-out test on a new renderer. **Don't tune on it this round**; just report, and diagnose the biggest new failures with crops. Tune the simulator, never the detector, to match real footage (ticket 05).
2. **Phone:** add a "Scenes: Simple / Photo-real" filter to the Scoring check.
   - Store the frames losslessly (PNG or `.tfrm`, not JPEG). If they add over ~80 MB, use a representative subset.
   - Keep the phone/harness agreement test passing. Run analyze and the full suite.
3. **Install on Nigel's Samsung** (SM-A065F, package `nz.nrbond.thrower`):
   - Build with `flutter build apk --flavor beta --release`.
   - Install with **`adb install -r build/app/outputs/flutter-apk/app-beta-release.apk`**.
   - **Never `flutter install`: it wipes his History.**
   - It was on wireless debugging on the laptop. If the desktop doesn't see it, `adb mdns services`, then `adb connect <ip:port>`; otherwise ask Nigel to plug in or pair.
   - adb is at `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe` if it isn't on PATH.
4. **Write-up:**
   - "Prototype results, round 9" in ticket 15;
   - [[Scoring Tools]];
   - the web pages: `tool/web_docs/content.py`, then `python tool/web_docs/build.py`.
5. **Commit and push** the prototype branches. Docs are committed and pushed too (settled 2026-12-08, `docs/dont-ask-again.md`).

## Done on the Desktop (2026-12-08)

- **GPU:** NVIDIA GeForce RTX 4060 Ti, 8 GB, driver 621.47.
- **Timings, one full 1080p frame:** OptiX 10 s, CPU 56 s. A board crop: 1.5 s on the GPU.
- **Choice:** the planned board crops, on the GPU (`SIM_DEVICE=OPTIX`). Full frames add nothing the rules see, so a second batch of throws instead (`R9_BATCH=2`). Each batch took about 10 minutes.
- **Installed:** Blender 5.2.5 portable (sha256 checked) in `C:\dev\tools\blender\`; Flutter stable 3.50.2 (Dart 3.14.2) in `C:\dev\tools\flutter` (not on PATH); numpy, Pillow and scipy (`pip --user`); the CC0 assets in `C:\dev\tools\sim-assets`.
- **Worktrees:** `../thrower_app-simulator-prototype` (`prototype/simulator`) and `../thrower_app-scoring-prototype` (`prototype/scoring-check`).
- **Fixed on the first run:** `scene9.py` projected the ring edges with the camera's stale matrix (every edge on y = 540), so `assemble` failed. Only the 8 before frames needed re-rendering.
- **Results:** [[15-play-simulation-findings]] → round 9. Steps 1, 2, 3.1 and 3.4 done; 3.2 (the phone filter) and 3.3 (install) not started.

**Not on this desktop yet:**
- No Android SDK or adb, so no APK build or install from here yet.
- No ffmpeg, so JPEG still stands in for H.264.
- Git identity set for this repo only (Bond in Auckland); GitHub signed in. Both prototype branches pushed.
- Flutter 3.50 is newer than the laptop's: analyze adds 67 "material.dart is deprecated" infos, and `pub get` bumps one test package in `pubspec.lock` (not committed).
- `core.autocrlf=true` here: rebuilding the web pages makes every page look changed (line endings only). Check with `git diff --ignore-cr-at-eol`.

## Back on the Laptop (from 2026-12-08)

1. In the main repo: `git pull`, then `bash tool/pull_all.sh` (the first pull brings the script; after that, the script alone does main and every worktree). Check `prototype/simulator` is at `7f29f83` or later and `prototype/scoring-check` at `598ce56` or later. See [[Common Tasks]] → Pull Everything.
2. Read [[15-play-simulation-findings]] → round 9 for the results.
3. **The rendered scenes aren't in git** (`out/photoreal9`, `out/photoreal9_b2`, 14 MB each). Either re-render on the laptop (CPU, crops: about 2 h a batch; `python photoreal9.py render`, then `R9_BATCH=2`), or copy both folders from the desktop's `C:\dev\projs\thrower_app-simulator-prototype\prototype\simulator\out\`. The results CSVs are in git, so the numbers need neither.
4. **Still to do from Step 3:**
   - 3.2: the "Scenes: Simple / Photo-real" filter on the Scoring check, which needs the scenes on the laptop.
   - 3.3: build and install on the Samsung (adb is on the laptop).
5. **Next for the vision work** (still under the freeze): check which end of a real knife reads darker on Mark's footage and the live clip, and match the simulator to it (ticket 05). Then decide whether the end vote needs the calibration knife to sign the contact cue.

## Next on the Desktop: Send the Scenes to the Laptop (2026-12-08)

The laptop needs the rendered scenes for step 3.2 (the phone's photo-real filter). Nigel wants them passed through **iCloud Drive, in a `thrower-sim` folder**.

1. Pull main first (`bash tool/pull_all.sh`) so you have this page.
2. Zip the two folders, not the rest of `out`:
   ```
   cd C:\dev\projs\thrower_app-simulator-prototype\prototype\simulator\out
   Compress-Archive photoreal9, photoreal9_b2 -DestinationPath photoreal9.zip -Force
   ```
3. Copy `photoreal9.zip` into `%USERPROFILE%\iCloudDrive\thrower-sim\` (make the folder if it isn't there). If iCloud Drive isn't at that path, look for the iCloud Drive folder in Explorer's side panel.
4. Check the zip's size (about 28 MB) and that iCloud shows it uploaded. Tell Nigel it's there.

The laptop then unzips it into its own `prototype\simulator\out\`, stops its CPU re-render, and does steps 3.2 and 3.3.

## Round 10 on the Desktop (from 2026-12-09)

Nigel: "tomorrow I will move to the pc for a larger training set which can get generated faster". The goal: a learned entry finder in the high 90s on held-out photo-real throws. Read [[15-play-simulation-findings]] → round 10 first.

**Where it stands:** a small learned finder trained on the laptop on 260 throws scores 78.8% on the held-out batch 2 (New rule 69.6%). Perspective-correct rings remove a 3.2-point ceiling the app's ring mapping had. Code: `tool/learned_entry/` on `prototype/scoring-check` (README has the commands).

**1. Set up:**
- `bash tool/pull_all.sh` (both prototype worktrees).
- PyTorch for the GPU: `pip install --user torch --index-url https://download.pytorch.org/whl/cu128`; check `torch.cuda.is_available()`.
- `learned_entry.py` runs on the CPU today: add `.to(device)` for the networks and batches (a small change), and a bigger `--width` and `--batch` once on CUDA.
- `SIM_OUT` = the desktop's simulator `out` folder.

**2. Render training data** (in `prototype/simulator/blender`, `SIM_DEVICE=OPTIX`):
- `R9_VARY=1 R9_NIGHT=1 R9_BATCH=<n> python photoreal9.py render`, then `assemble`, for batches 3 to about 30. Each is 14 scenes (4 day lights and 3 night floodlight layouts on 2 boards), 546 throws, its own cameras, sun direction and board textures.
- The laptop rendered batch 3 overnight (3 CPU threads); copy it over if it's useful, or just render it again.
- Keep batches 1 and 2 as they are (2 is the held-out test). Hold back two `R9_VARY` batches as a second test: **cameras the model has never seen**.

**3. Train and loop:**
- Train on batch 1 and the varied batches; validate on one varied batch; test on batch 2 and the held-back varied batches.
- Look at the misses (crops), then render more of what fails (for example: sun, slanted knives, two floodlights, knives near ring lines).
- Report exact % by light, knife, board, straight/slanted and day/night, as in round 9.
- Never train or tune on the test batches.

**4. Then, for Nigel's phone:** export the model (ONNX or TFLite) and run it in the Scoring check as a third rule ("Learned"), next to Today's and New, with the perspective rings. That's an app-side prototype, beta only, and needs the Review Agent (a model file and a native ML runtime in `pubspec.yaml`).

## Round 10 Done on the Desktop (2026-12-09)

- **Installed:** PyTorch 2.11 for CUDA 12.8 (`pip --user`); `torch.cuda.is_available()` is True on the RTX 4060 Ti.
- **Rendered:** batches 3 (again, the laptop's had two bad sets) to 12 (`R9_VARY=1 R9_NIGHT=1`, 20–35 minutes each on the GPU). The render loop was stopped at 14:23 during batch 13.
- **Final model:** `models/r10f_f` on `prototype/scoring-check`: **96.0%** on the test batches (2, 3, 4; 96.1% with the camera's own field of view), cameras it never saw, day and night. Results and commands: `tool/learned_entry/README.md`; write-up in [[15-play-simulation-findings]] → round 10 on the desktop.
- **Expected accuracy:** about 96% exact on simulated throws; 98.5% for a knife clearly in a ring; a hairline line call is a coin flip. On real boards, not known until it's run on real footage.

### Copy to the Laptop

The desktop's `C:\dev\projs\thrower_app-simulator-prototype\prototype\simulator\out\` now holds only finished batches (266 MB). It's zipped, ready to copy: **`C:\dev\projs\thrower_app-simulator-prototype\prototype\simulator\photoreal-b1-b12.zip`** (247 MB, all of `out`).

- This desktop has no iCloud Drive folder: copy the zip by USB stick or another route.
- On the laptop, unzip it into `prototype\simulator\out\`, replacing its `photoreal9_b3`.

- **Needed:** `photoreal9_b2`, `photoreal9_b3` (the desktop's re-render: replace the laptop's), `photoreal9_b4` (the tests) and `photoreal9_b5` (validation). About 100 MB.
- **For training on the laptop** (slow on its CPU): `photoreal9` and `photoreal9_b6` to `photoreal9_b12`.
- **Not needed:** the models are in git (`models/r10f_f`).

### Moved Out of `out` (not deleted)

In `C:\dev\tools\sim-archive\` (12 GB): `r9\` (raw renders, needed only to re-assemble a batch, and the board textures, which are re-made on demand), the old `photoreal9.zip`, and `quarantine\` (the laptop's batch 3, with its two bad sets). To render or re-assemble on the desktop again, move `r9` back into `out`.

### Next

- Export r10f_f (ONNX or TFLite) for the phone's Scoring check as a third rule, "Learned" (the Review Agent first: a model file and a native ML runtime).
- Run it on Mark's frames and the live clip.

## Round 11 on the Desktop (2026-12-09, evening)

- **Best model:** `models/r11b_f` on `prototype/scoring-check`, with **reach** 0.012 in its `meta.json` (a cut within about 1 px of a line touches it). **97.2%** exact on the test batches 2–4; 94.1% on batch 22 (every throw on a ring line).
- **New batches:** 13–16 (low sun and night only, `R9_SUNS`), 17–22 (throws on ring lines, `R9_NEARLINE=1`). Train on 1 and 6–20; validate on 5 and 21; test on 2–4 and 22.
- **`out/r9/`** now holds the board textures and batch 13's raw renders again (moved back from `C:\dev\tools\sim-archive\r9\`); 14 onward's raw renders are in `out/r9/` too.
- **Stopped training at the limit:** see [[15-play-simulation-findings]] → round 11, session 3. Next is Nigel's call: 4K renders, or the phone export and real footage.

## Working With Nigel (the essentials)

- Read `docs/working-with-nigel.md` and `docs/dont-ask-again.md` (auto-loaded by `CLAUDE.md`).
- **Plain words, short answers.** He tests on the phone and judges by eye. He likes tools that decide on their own when the evidence is clear and weighted votes otherwise.
- **Vision findings go to the reset plan**, not into the app. The prototype stays on its branches until the reset plan's story list builds it properly.
- **Simulator independence:** the simulator never references `lib/`. The only shared thing is the file format.
- **Always build with a flavor:** `--flavor beta` for his phone.

## Other Open Work (not this handoff)

- **Simulation mode story, Task 6:**
  - device checks SM0–SM11 and SP0–SP5;
  - the Traceability Agent;
  - Mac build 17 (Simulation reaches the iPhone only once the Mac has the beta scheme).
- **Reset plan tickets 14 and 15:** the Quick draw and Play simulation findings, still open.
