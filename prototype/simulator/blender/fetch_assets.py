"""PROTOTYPE (round 9): fetch the CC0 assets the Blender scenes use.

Downloads into C:/dev/tools/sim-assets (outside the repo; override with
SIM_ASSETS). Every asset is CC0: Poly Haven (https://polyhaven.com/license)
and ambientCG (https://docs.ambientcg.com/license/). ASSETS.md lists them.
Run with plain Python: python fetch_assets.py
"""
from __future__ import annotations

import hashlib
import io
import json
import os
import sys
import urllib.request
import zipfile

ROOT = os.environ.get("SIM_ASSETS", "C:/dev/tools/sim-assets")
UA = {"User-Agent": "thrower-sim-prototype"}

# Poly Haven HDRIs (2k .hdr): name -> what it stands for
HDRIS = {
    "qwantani_afternoon": "clear sun, mid elevation (the sunny-side slant)",
    "qwantani_noon": "high sun, clear",
    "kloofendal_overcast": "overcast",
    "spruit_sunrise": "low sun, clear",
}
# Poly Haven textures (2k): name -> use
PH_TEXTURES = {
    "bark_brown_02": "bark round the log's edge",
    "weathered_plank_siding": "the fence behind the boards",
    "wood_chips": "the ground",
    "rust_coarse_01": "rust spots on the steel knife",
}
PH_MAPS = {"Diffuse": "diff", "nor_gl": "nor_gl", "Rough": "rough", "Displacement": "disp"}
# ambientCG materials (2K-JPG zips): id -> use
ACG = {
    "TreeEnd002": "end grain of the log round (colour, roughness, normal)",
    "TreeEnd003": "second end-grain scan (detail variation)",
    "Metal009": "brushed steel (the polished knife's grain)",
    "Metal038": "scratched metal (stonewash pattern)",
    "Rope001": "cord weave (paracord handle normal map)",
    "Paint005": "worn paint micro-cracks (roughness on painted rings)",
}


def get(url) -> bytes:
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=120) as r:
        return r.read()


def save(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)


def main():
    manifest = {}
    for name, use in HDRIS.items():
        info = json.loads(get(f"https://api.polyhaven.com/files/{name}"))["hdri"]["2k"]["hdr"]
        path = f"{ROOT}/hdri/{name}_2k.hdr"
        if not os.path.exists(path):
            data = get(info["url"])
            if hashlib.md5(data).hexdigest() != info["md5"]:
                sys.exit(f"md5 mismatch: {name}")
            save(path, data)
        manifest[name] = {"source": f"https://polyhaven.com/a/{name}", "licence": "CC0", "use": use, "file": path}
    for name, use in PH_TEXTURES.items():
        files = json.loads(get(f"https://api.polyhaven.com/files/{name}"))
        got = {}
        for key, short in PH_MAPS.items():
            if key not in files:
                continue
            info = files[key]["2k"].get("jpg") or files[key]["2k"].get("png")
            ext = info["url"].rsplit(".", 1)[1]
            path = f"{ROOT}/tex/{name}/{name}_{short}_2k.{ext}"
            if not os.path.exists(path):
                save(path, get(info["url"]))
            got[short] = path
        manifest[name] = {"source": f"https://polyhaven.com/a/{name}", "licence": "CC0", "use": use, "files": got}
    for aid, use in ACG.items():
        folder = f"{ROOT}/tex/{aid}"
        if not os.path.isdir(folder):
            z = zipfile.ZipFile(io.BytesIO(get(f"https://ambientcg.com/get?file={aid}_2K-JPG.zip")))
            for m in z.namelist():
                if m.lower().endswith((".jpg", ".png")) and "/" not in m and ".." not in m:
                    save(f"{folder}/{m}", z.read(m))
        manifest[aid] = {"source": f"https://ambientcg.com/view?id={aid}", "licence": "CC0", "use": use,
                         "files": sorted(os.listdir(folder))}
    save(f"{ROOT}/manifest.json", json.dumps(manifest, indent=1).encode())
    print(json.dumps(manifest, indent=1))


if __name__ == "__main__":
    main()
