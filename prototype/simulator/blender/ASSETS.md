# Round 9 assets: sources and licences

All CC0 (public domain): no attribution needed, free to use and change.
Poly Haven licence: https://polyhaven.com/license. ambientCG licence:
https://docs.ambientcg.com/license/. None is in git: `fetch_assets.py`
downloads them to `C:/dev/tools/sim-assets` (or `SIM_ASSETS`), with a
`manifest.json` that repeats this list. The marketing image Nigel sent as a
visual reference is **not** used or stored anywhere.

## Tool

- **Blender 5.2.5 LTS**, Windows x64 portable zip, from https://download.blender.org/release/Blender5.2/ (sha256 checked against `blender-5.2.5.sha256`). Unzipped to `C:/dev/tools/blender/blender-5.2.5-windows-x64/`. GPL; renders it makes belong to us.

## HDRIs (Poly Haven, 2k .hdr)

- `qwantani_afternoon`: clear sun, 41° up. The sunny-side slant. https://polyhaven.com/a/qwantani_afternoon
- `qwantani_noon`: clear sun, 50° up (tilted to 68° for "high sun"). https://polyhaven.com/a/qwantani_noon
- `kloofendal_overcast`: overcast. https://polyhaven.com/a/kloofendal_overcast
- `spruit_sunrise`: low sun, 8° up (fetched; not in the first sheet). https://polyhaven.com/a/spruit_sunrise

## Textures

- `TreeEnd003` (ambientCG): end grain scan with growth rings, pith cracks and bark rim; the board's face, outline and normal map. https://ambientcg.com/view?id=TreeEnd003
- `TreeEnd002` (ambientCG): second end-grain scan (fetched for variety). https://ambientcg.com/view?id=TreeEnd002
- `bark_brown_02` (Poly Haven): bark round the log's side. https://polyhaven.com/a/bark_brown_02
- `weathered_plank_siding` (Poly Haven): the fence behind the board. https://polyhaven.com/a/weathered_plank_siding
- `wood_chips` (Poly Haven): the ground. https://polyhaven.com/a/wood_chips
- `Metal038` (ambientCG): scratched metal, the stonewash roughness and normal. https://ambientcg.com/view?id=Metal038
- `Metal009` (ambientCG): brushed steel (fetched for a polished variant). https://ambientcg.com/view?id=Metal009
- `rust_coarse_01` (Poly Haven): rust freckles on the steel knife. https://polyhaven.com/a/rust_coarse_01
- `Rope001` (ambientCG): cord weave for the paracord wrap. https://ambientcg.com/view?id=Rope001
- `Paint005` (ambientCG): worn paint (fetched; the paint itself is generated). https://ambientcg.com/view?id=Paint005

## Made here (not downloaded)

- The paint (both styles), weathering, extra radial cracks and knife-hole scars: `board_texture.py`, seeded.
- The knives: true 3D meshes built in `scene9.py` (spear profile, double bevel, through-holes by boolean, paracord wrap).
