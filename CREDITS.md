# Credits and licenses

## Engine

- Concept Engine 65cffc2 by GravyDigital, a modified version of Godot Engine 4.8 RC 2, MIT license. <https://github.com/GravyDigital/concept-engine>
- Godot Engine, MIT license. <https://godotengine.org/license>
- AMD FidelityFX SDK (FSR 4.1.2), © 2026 Advanced Micro Devices, Inc., MIT license, see `tools/package/AMD_FIDELITYFX_LICENSE.txt`.
- Jolt Physics (bundled with Godot), MIT license.

## Code

- Game code in this repository: GPL-3.0, see `LICENSE`.

## Data and assets

Track "Cormorant Coast" (`data/tracks/cormorant_coast/`) is derived from:

- Road geometry: © OpenStreetMap contributors, Open Database License (ODbL) 1.0. <https://www.openstreetmap.org/copyright>
- Elevation: U.S. Geological Survey, 3D Elevation Program (3DEP), public domain. Data available from the U.S. Geological Survey, <https://www.usgs.gov/3d-elevation-program>

The road has been widened, smoothed and banked for play, and the track name is fictional.

Textures in `data/textures/` are from Poly Haven, <https://polyhaven.com>, all CC0 1.0 (public domain):

- `sparse_grass` (Sparse Grass)
- `aerial_grass_rock` (Aerial Grass Rock)
- `rock_face_03` (Rock Face 03)
- `coast_sand_01` (Coast Sand 01)
- `asphalt_02` (Asphalt 02)
- `gravel_floor_02` (Gravel Floor 02)
- `concrete_wall_008` (Concrete Wall 008)
- `pine_bark` (Pine Bark)

Rock models in `data/props/` are from Poly Haven, <https://polyhaven.com>, CC0 1.0 (public domain):

- `rock_07` (Rock 07)
- `rock_09` (Rock 09)

All other models (car, plants, rails, houses, bridges, signs, poles, fences), the leaf texture, the sign faces and all shaders are generated in code. Road signs are generic shapes, not copies of any agency's artwork. 

## Sound

Every sound in `data/sounds/` is made from nothing by `tools/soundbuilder/build_sounds.py` (shaped noise, sums of sine waves and simple physical models, with numpy and scipy). No recordings and no third-party audio are used.