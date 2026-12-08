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

`SIM_OUT` points at the simulator's `out` folder (default: the laptop's worktree).

## Results

- **r10a** (laptop CPU, 2026-12-09): trained on 260 throws of batch 1, 1500 + 1500 steps, about 40 min.
  - Validation (4 batch-1 sets held back): 84.6% exact.
  - **Batch 2 (held out): 78.8% exact** (New rule 69.6%, today's 53.2%); median entry error 3.2 px, 90th 18.8 px.
  - Overcast 86% (New rule 57%), straight 85%, slanted 75%, sun 67%.
  - Batch 2 reuses batch 1's eight cameras, so this flatters it a little; `R9_VARY` batches fix that.
