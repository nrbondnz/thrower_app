# Round 9: photo-real scenes in Blender (prototype)

Throwaway, on `prototype/simulator`. The reset plan's route (tickets 02 and
07): Blender (Cycles, CPU) renders linear light; a separate, renderer-blind
post step does what the phone does. Never imports `lib/`.

## Steps

1. `python fetch_assets.py`: CC0 assets into `C:/dev/tools/sim-assets` (see `ASSETS.md`).
2. `python board_texture.py <ikthof|marks> <seed> <out dir>`: the painted face and `board.json` (outline, scale, ring radii).
3. `blender -b --factory-startup -P scene9.py -- spec.json`: one frame: `<name>.npy` (linear, float16) and `<name>.json` (the answer key).
4. `python post9.py <name>.npy <name>.jpg`: the phone camera.
5. `python shots.py`: the nine look-check shots (steps 3 and 4 for each); `python sheet9.py <png> <mark frame> <live frame>`: the comparison sheet.

Blender: `C:/dev/tools/blender/blender-5.2.5-windows-x64/blender.exe` (portable zip, no installer).

## The answer key (`<name>.json`)

From the scene's geometry, nothing measured from pixels:
- `entryPx`: where the knife's axis meets the face (the plane y = 0), projected into the 1920 x 1080 frame.
- `ringAtEntry`: the ring that point is in, from the painted ring radii (`board.ringEdgesMetres`).
- `ringByCut` and `cutPx`: the knife's section in the face plane (the mesh cut by the plane); the higher-ring rule takes the ring of its point nearest the centre.
- `footprintPx`: the box round the part of the knife outside the wood. `ringEdgesPx`: the painted edges, projected.

## What is modelled

- **Board:** a real end-grain scan (growth rings, pith cracks, bark rim), its outline used for the log's shape; weathering; extra radial checks from the bark; 220-340 knife-hole scars, thickest in the middle; paint soaked unevenly (thin on latewood, worn round the bull, absent down cracks and holes). Styles: IKTHOF solid rings; Mark's stencilled arcs with bridges, sprayed edges, overspray and stray red marks.
- **Knives:** true 3D: spear profile, double bevel to a 0.35 mm edge, point thinned, handle chamfer, through-holes (boolean). Steel: stonewashed (scratched roughness, rust freckles), ground bevels. Paracord: wrapped handle (weave normal map). Black: matte coating, bevels ground to bright steel. The tip is buried along the slant, so the blade at the surface is its wider part.
- **Light:** an HDRI only (the sun is in the HDRI, unclipped); rotated so the sun comes from where the shot wants; shadows, contact shadow and reflections come from the path tracing.
- **Camera:** 1920 x 1080, 66° across (about 26 mm equivalent), 3 m, up to 25° off straight.
- **Post:** blur, auto white balance (slightly off), auto exposure, shot and read noise, chroma noise reduction, soft-shoulder tone curve, sharpening, JPEG 4:2:0 (in place of H.264 until ffmpeg is installed).

## First look check (2026-12-08)

- Sheet: nine shots (3 knives x sunny-side slant, high sun, overcast) next to Mark's board and a live-clip knife at the same scale.
- Render time, 8 CPU threads, 128 samples with denoising: 79-110 s for a full 1920 x 1080 frame (sun shots slowest).
- Only the board (a 480 x 480 box, `"border"` in the spec): 14 s. Before frames are full frames, shared per sun, board and camera.
- Estimate for 300 throw pairs: board boxes 300 x ~15-25 s plus ~12 shared before frames x ~105 s: about 1.5-2.5 h. Every after frame in full: about 8 h (overnight).
- Fixed on the way: material slots must exist before `bm.to_mesh` (otherwise every face falls back to the default white material); the boolean's empty cutter slot is dropped.

## Step 2 (paused 2026-12-08, moving to the desktop)

- **Post step tuned** (`measure_look.py`, against Mark's middle board and three live-clip frames, on the board at ring 1 = 100 px): renders were 3.4x noisier at pixel level; saturation, contrast and sharpness already matched on like boards. Changed: sensor noise x0.45 (now 0.0058 vs real 0.003-0.0058) and colour x0.93 (Mark-style boards 0.21-0.23 vs his 0.227). Exposure and white balance can be held from a set's before frame (`fixed=`).
- **Rings:** both styles now in equal 0.2 steps (IKTHOF/KATTA 10-50 cm, as the app's `TargetModel.katta`); Mark's measured bull 0.19 taken as 0.2. Regenerate the boards first: `python board_texture.py marks 1 ../out/r9/boards/marks_1` and `python board_texture.py ikthof 2 ../out/r9/boards/ikthof_2`.
- **scene9.py** renders several frames per process (`"frames"`), keeps only the box for border renders, and goes on past a failed frame (`FAILED` in the log).
- **photoreal9.py** (written, not yet run): `python photoreal9.py render` (8 scenes, 24 sets, 312 throws plus 24 calibration knives, about 2 h on this PC's CPU; resumes, skipping frames already rendered), then `python photoreal9.py assemble` into `out/photoreal9/<knife>/full/<board>-<sun>/`.
- **GPU:** `SIM_DEVICE=OPTIX` (or `CUDA`, or `"device"` in the spec) renders on an NVIDIA card; CPU is the default.

## Round 9 on the desktop (2026-12-08)

- RTX 4060 Ti, OptiX: a full 1080p frame 10 s (CPU 56 s), a board crop 1.5 s; 312 throws in about 10 minutes.
- `R9_BATCH=2 python photoreal9.py render` (then `assemble`): a second 312 throws on the same boards, suns and cameras, in `out/photoreal9_b2`.
- Fixed: the ring edges and board centre were projected before the view layer updated (stale camera matrix, every edge on y = 540). `scene9.py` now updates first.
- Results: ticket 15, round 9 (today's rule 53%, the New rule 69% on 624 throws).
