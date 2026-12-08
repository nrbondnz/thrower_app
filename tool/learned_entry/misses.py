"""PROTOTYPE (ticket 15, round 10): look at a learned model's misses.

  python misses.py r10b_b3.csv --sheet misses_b3.png

Reads an eval CSV (learned_entry.py eval --csv), prints the misses by group
(too high / too low, light, knife, board, slant, how far the entry was off)
and draws a contact sheet: each miss cropped round the true entry, with the
true cut (green) and the learned entry (red).
"""
import argparse
import collections
import csv
import json
import os

from PIL import Image, ImageDraw

OUT = os.environ.get("SIM_OUT", "C:/dev/flutter_projs/thrower_app-simulator-prototype/prototype/simulator/out")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("csv")
    ap.add_argument("--sheet")
    ap.add_argument("--max", type=int, default=48)
    a = ap.parse_args()
    rows = list(csv.DictReader(open(a.csv)))
    miss = [r for r in rows if r["truth"] != r["learned"]]
    print(f"{len(miss)} misses of {len(rows)} ({100 * len(miss) / len(rows):.1f}%)")
    high = sum(int(r["learned"]) > int(r["truth"]) for r in miss)
    print(f"  too high {high}, too low {len(miss) - high}")
    far = collections.Counter("<3px" if float(r["errPx"]) < 3 else "3-8px" if float(r["errPx"]) < 8
                              else "8-20px" if float(r["errPx"]) < 20 else ">20px" for r in miss)
    print("  entry error of the misses: " + ", ".join(f"{k} {far[k]}" for k in ["<3px", "3-8px", "8-20px", ">20px"]))
    for col in ["light", "knife", "board", "slant"]:
        n = collections.Counter(r[col] for r in rows)
        m = collections.Counter(r[col] for r in miss)
        print(f"  {col}: " + ", ".join(f"{k} {100 * (1 - m[k] / n[k]):.0f}% ({m[k]})" for k in sorted(n)))
    if not a.sheet:
        return
    miss.sort(key=lambda r: -float(r["errPx"]))
    cells = []
    for r in miss[:a.max]:
        batch, rest = r["set"].split("/", 1)
        knife, sun = rest.split("-", 1)
        folder = f"{OUT}/{batch}/{knife}/full/{sun}"
        key = json.load(open(f"{folder}/key.json"))
        t = key["throws"][int(r["index"])]
        im = Image.open(f"{folder}/{t['file']}").convert("RGB")
        cx, cy = t["entry"]
        box = (int(cx) - 48, int(cy) - 48, int(cx) + 48, int(cy) + 48)
        crop = im.crop(box).resize((192, 192), Image.NEAREST)
        d = ImageDraw.Draw(crop)
        (ax, ay), (bx, by) = t["cut"]
        f = lambda x, y: ((x - box[0]) * 2, (y - box[1]) * 2)
        d.line([f(ax, ay), f(bx, by)], fill=(0, 255, 0), width=2)
        ex, ey = f(float(r["ex"]), float(r["ey"]))
        d.ellipse([ex - 4, ey - 4, ex + 4, ey + 4], outline=(255, 0, 0), width=2)
        d.rectangle([0, 0, 192, 14], fill=(0, 0, 0))
        d.text((2, 1), f"{rest[:18]} #{r['index']} {r['truth']}->{r['learned']} {float(r['errPx']):.0f}px", fill=(255, 255, 255))
        cells.append(crop)
    cols = 8
    sheet = Image.new("RGB", (cols * 194, ((len(cells) + cols - 1) // cols) * 194), (40, 40, 40))
    for i, c in enumerate(cells):
        sheet.paste(c, ((i % cols) * 194, (i // cols) * 194))
    sheet.save(a.sheet)
    print(f"sheet: {a.sheet}")


if __name__ == "__main__":
    main()
