# Learned entry finder (PROTOTYPE, reset plan ticket 15, round 10)

A trained alternative to the hand-written entry rules. Python and PyTorch, on the PC only; nothing here is in the app yet.

- `ringmap.py`: perspective-correct rings from the board's outer ellipse, the bull and the camera's focal length. The app's flat mapping (the outer ellipse scaled in 0.2 steps) scores the **true** cut right on only 96.8% of the photo-real throws; this one 100% (99.8% assuming a 70° field of view).
- `learned_entry.py`: two small networks. A finds the entry roughly on the whole board (4x smaller); B marks the cut's two ends in a 96 px window round it. The score is the cut against `ringmap.py`'s rings (higher-ring rule).
- Reads only the scene folders (`before.jpg`, `throws/*.jpg`, `key.json`), never the simulator's code. Batch 2 (`photoreal9_b2`) is the held-out test: never train on it.

## Run

```
pip install --user torch --index-url https://download.pytorch.org/whl/cpu      # laptop (CPU)
pip install --user torch --index-url https://download.pytorch.org/whl/cu128    # desktop (NVIDIA)
python learned_entry.py train --train photoreal9 --out models/r10a              # THREADS=4 caps the CPU
python learned_entry.py eval --model models/r10a --test photoreal9_b2 --csv r10a_b2.csv
```

On the desktop (RTX 4060 Ti, 2026-12-09), with `SIM_OUT` set to its simulator `out` folder:

```
python check_scenes.py photoreal9_b3 ...      # every throw's camera matches its empty-board frame
python learned_entry.py train --train photoreal9 photoreal9_b6 --val photoreal9_b5 --out models/r10c --width 48 --batch 32 --steps-a 6000 --steps-b 6000
python learned_entry.py train --train photoreal9 photoreal9_b6 photoreal9_b7 --val photoreal9_b5 --focus models/r10c --out models/r10c_f --batch 32 --steps-a 3000 --steps-b 3000 --lr 5e-4
python learned_entry.py eval --model models/r10c_f --test photoreal9_b3 --csv r10c_f_b3.csv
python misses.py r10c_f_b3.csv --sheet misses.png    # misses by group, and crops
```

- `train` uses CUDA when there is one (`DEVICE=cpu` forces the CPU). `--val` names whole batches to check against.
- `--focus MODEL`: fine-tune MODEL, drawing the training throws it gets wrong 4x as often (near misses 2x).
- `trainc`: adds C, a line call (does the blade reach the inner side of a ring line?). Tried and parked: off (`lineDelta` 0).
- `eval --model A B`: several models' cuts averaged. `--cut-scale`: lengthen the cut (tried, left at 1.0).

**Batches:** 1 and 6 onward train; 5 validates; **2, 3 and 4 are the tests**, never trained on (3 and 4 have cameras no training batch has). Batches 3 onward: `R9_VARY=1 R9_NIGHT=1`, 14 scenes, 546 throws each. The laptop's batch 3 had two sets with the camera moved against the empty-board frame (black and cord, Mark's board, sun), so batch 3 was re-rendered on the desktop: 546 throws, all clean. The figures below before r10c_f2 use the laptop's batch 3 without those sets (520).

`SIM_OUT` points at the simulator's `out` folder (default: the laptop's worktree).

## Results

- **r10a** (laptop CPU, 2026-12-09): trained on 260 throws of batch 1, 1500 + 1500 steps, about 40 min.
  - Validation (4 batch-1 sets held back): 84.6% exact.
  - **Batch 2 (held out): 78.8% exact** (New rule 69.6%, today's 53.2%); median entry error 3.2 px, 90th 18.8 px.
  - Overcast 86% (New rule 57%), straight 85%, slanted 75%, sun 67%.
  - Batch 2 reuses batch 1's eight cameras, so this flatters it a little; `R9_VARY` batches fix that.
  - Batch 3 (520): 75.8%.
- **r10b** (desktop GPU, width 48, batch 32, 4000 + 4000 steps, batch 1 only): b2 92.0%, b3 89.8%, b4 89.9%. Night with one light 72–79% (no night in batch 1). A focus run on it gained nothing: it got only 9 of its 260 training throws wrong.
- **r10c** (batches 1 and 6, 858 throws, 6000 + 6000): b2 96.8%, b3 94.6%, b4 95.8%; night fixed (94–95%).
- **r10c_f** (r10c focused on its misses, batches 1, 6, 7): **b2 96.2%, b3 95.6%, b4 95.8%** (1320 of 1378); validation 95.4%; median entry error 0.9 px. The best; in `models/r10c_f`.
- **r10d** (batches 1, 6–8, 1950 throws, 8000 + 8000): b2 94.6%, b3 95.2%, b4 95.1%. More data, no gain. Averaging r10d, r10c_f and r10c: 1315 of 1378, no gain.
- **r10d_f** (r10d focused, batches 1, 6–9): 1314 of 1378. **r10e** (width 64, batches 1, 6–9): b2 94.2%, b3 95.2%, b4 95.4% (desktop b3). Wider, no gain.
- `--true-fov` (rings from the camera's own field of view, which phones report, not 70°): +0 to 2 throws.
- **r10c_f2** (r10c_f focused again, batches 1, 6–10, 3042 throws, its 117 misses drawn 4×): **b2 96.5%, b3 95.8%, b4 95.8%** (1347 of 1404, 95.9%); with `--true-fov` 1348 (**96.0%**); validation 95.8%. In `models/r10c_f2`. By light: sun 97.4%, high 97.0%, overcast 96.6%, night 95.5%, low sun 93.6%. More than 1 px from a ring line 98.5% (1301); within 1 px 64% (103).
- **r10f** (batches 1, 6–12, 4134 throws, 8000 + 8000, the GPU to itself): b2 95.8%, b3 95.2%, b4 96.7% (1347); validation 95.2%.
- **r10f_f** (r10f focused, its 183 misses drawn 4×): **b2 96.2%, b3 95.4%, b4 96.5%** (1348 of 1404, **96.0%**); with `--true-fov` 1349 (96.1%); validation **96.0%** (the best). **The final model of round 10; in `models/r10f_f`.** By light: sun 98.7%, high 96.6%, overcast 96.6%, night 95.1%, low sun 94.0%. Knives 95.7–96.4%; straight 96.1%, slanted 95.9%.
- **r11a_f** (round 11, 2026-12-09: r10f_f fine-tuned on batches 1 and 6–16; 13–16 are low sun and night only, `R9_SUNS`): **1352 of 1404 (96.3%)** with `--true-fov` (r10f_f 1349); validation 95.4–95.6%. Low sun still 94%, night-behind 94%. Of its 52 misses, 45 score too low and 7 too high, and 42 have the entry within 3 px: line calls. `--cut-scale` 1.05–1.3 on validation: no gain. Next: batches 17–22 with every throw within about 2 px of a ring line (`R9_NEARLINE=1`; 21 validates and 22 tests the line calls).
- **r11b_f** (session 2: r11a_f fine-tuned on batches 1 and 6–20; 17–22 have every throw within about 2 px of a ring line, `R9_NEARLINE=1`; 21 validates, **22 tests the line calls**): b2–b4 96.8%, b22 87.7% (r11a_f 88.5%). Of b22's 67 misses, **63 too low**: the blade's edge meets a line before the cut's centre line does.
- **Reach** (`eval --reach`, `meta.json` "reach"): a cut within `reach` board radii of a line counts as touching it. Chosen on validation (b5 + b21): 0 → 92.7%, 0.006 → 95.1%, **0.012 → 96.3%**, 0.02 → 95.1%. **r11b_f with reach 0.012: b2–b4 97.2% (1364 of 1404), b22 94.1%**; low sun 97%. Misses left on b2–b4: 40 (29 too high, 11 too low; 1 big). **The best; in `models/r11b_f`, reach in its meta.json.**
- r11c (from scratch, batches 1 and 6–20, 8000 + 10000): 96.4% without reach. r11c_f (focused): validation 96.9% with reach, but b2–b4 96.4%, b22 94.5%, 7 big misses. Averaging r11b_f and r11c_f: validation 96.6%. Not kept (models not committed).
- r11d_f (session 3: r11b_f focused, misses taken with its reach, `train --reach` or the focus model's): validation 96.0% (r11b_f 96.3%). It gets 313 of its 7566 **training** throws wrong (4.1%), about its rate on unseen throws: the rest is the picture, not the training. Not kept.
- **Round 12: 4K** (Nigel, 2026-12-09/10: high-resolution rules for the iPhone and 4K phones; backlog #26). `_4k` batches are the same throws as the 1080p batch at 3840x2160 (`R9_SCALE=2`); A pools 8x, B's window is 192 px; 4K frames are held as JPEG bytes (`LazyFrame`).
  - r12a (r11b_f's weights trained on 4K batches 6, 7, 17, 18): b21_4k 97.3% (reach 0.012).
  - **r12b** (r12a focused, 4K batches 6–9, 13, 14, 17, 18; 3744 throws): validation (b5_4k, b21_4k) 96.9%. **Same held-out throws: b3+b4 97.0% (1080p r11b_f 97.2%); b22 94.9% (94.1%)**. Median entry error 1.2 px at 4K (0.6 px in 1080p terms, against 0.8). In `models/r12b`.
  - **r12c** (r12b focused, all 15 4K training batches 6–20; 7254 throws, about as many as r11b_f's 7566): validation 97.0% (averaged with r12b 97.1%, not worth two models). Reach 0.012 again. **Held out: b3+b4 97.6% (r12b 97.0%, 1080p r11b_f 97.2%); b22 95.6% (94.9%, 94.1%)**. Median entry error 1.1 px at 4K. Flag within ~1 px: b3+b4 6.8% flagged, the rest **99.9%** right (1 wrong of 1018); ~1.5 px: 9.9%, 100%. b22: ~1 px 9.3%, 99.0%; ~1.5 px 15.8%, 99.6%. **The best 4K model; in `models/r12c`.** Before training, r12b got 258 of the 7254 training throws wrong (3.6%): near the picture's limit again.
  - Why so little: in most line-call misses the blade's entry is **hidden** under the knife's own handle or shadow (the camera is off to the side). More pixels can't show it.
- **Flagging line calls** (`flag_lines.py`, backlog #25; eval CSVs now carry `margin`, the cut's distance from its deciding line in board radii, 0.01 about 1 px at 1080p). On b3+b4: flag within ~1 px → 6.1% flagged, the rest **99.1%** right (4K: 7.1%, **99.4%**); ~1.5 px → 10% flagged, 99.5% (99.6%); ~2 px → 13.5%, 99.7% (99.8%); ~4 px → 32%, 99.9% (100%).
- **Where the rest are** (r10c_f, b2–b4): throws whose true cut is more than 1 px from a ring line score **98.0%** (1251 of 1277). The 101 within 1 px score about 68% (crossing by 0–1 px: 53%, a coin). No trend with the board's size in the picture (74–123 px outer radius). The remaining ~26 others are big misses: the guess on the handle's end or the shadow's tip.
