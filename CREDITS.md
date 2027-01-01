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

Track "Vršič Pass" (`data/tracks/vrsic/`) is derived from:

- Road geometry and surfaces, footprints of buildings, car parks, streams, and the numbers and heights on the hairpin signs: © OpenStreetMap contributors, Open Database License (ODbL) 1.0. <https://www.openstreetmap.org/copyright>
- Terrain near the road: Slovenian Environment Agency (ARSO), laser scan of Slovenia 2011-2015, 1 m terrain model. Free to use with credit; no fuller licence text was found. <https://gis.arso.gov.si>
- Mountains further away: Copernicus DEM GLO-30, © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018, provided under COPERNICUS by the European Union and ESA; all rights reserved.
- Trees near the road, and the heights of plants and of most buildings: from the classified points of the same ARSO laser scan.
- Road width and paint, the colour of roofs, the second steel bridge, the maps of forest, dwarf pine, rock and scree (`cover_near.png`, `cover_far.png`), the ground's colour (`tint_near.jpg`, `tint_far.jpg`) and the trees further off (`trees.bin`): worked out from the aerial photo DOF025 of the Surveying and Mapping Authority of the Republic of Slovenia, CC BY 4.0, fetched in December 2026 (the service does not state the year it was taken). The photo itself is not in the game, only these maps made from it.

The road has been smoothed for play and hollows under bridges filled. The buildings stand where the real ones do, with walls, windows and doors made up. The road signs are drawn by `tools/signbuilder/build_signs.py`; their letters are DejaVu Sans Bold (Bitstream Vera and DejaVu licence, free to use), which comes with matplotlib.

Track "Ljubljana" (`data/tracks/ljubljana/`) is derived from:

- Road geometry, streets, paths, car parks, crossings, railways and what the ground is made of: © OpenStreetMap contributors, Open Database License (ODbL) 1.0. <https://www.openstreetmap.org/copyright>
- Terrain near the road, and the heights of bridges: Slovenian Environment Agency (ARSO), laser scan of Slovenia, flown here in March 2015. <https://gis.arso.gov.si>
- Buildings (`city.bin`): outlines, heights, floors, age and use from the building register of the Surveying and Mapping Authority of the Republic of Slovenia, CC BY 4.0; shapes of the roofs from the ARSO laser scan; colours of the roofs from the aerial photo DOF025. Façades, shop names and signs are made up.
- Names on the houses (`signs.png`, `city.bin`): which shop, bar, bank or school is where comes from © OpenStreetMap contributors, Open Database License (ODbL) 1.0, and from Overture Maps places, release of 2026-12-16, © Overture Maps Foundation and its contributors, mostly CDLA-Permissive 2.0, <https://docs.overturemaps.org/attribution/>; some were checked on the businesses' own pages. Every sign is drawn by `tools/trackbuilder/ljubljana/sign_art.py` from plain shapes and the DejaVu fonts (Bitstream Vera and DejaVu licence, free to use); no logo files were used. The names and marks belong to their owners, who have nothing to do with this game.
- Lamps, traffic lights, stops, benches, fences, parking spaces, power lines, the railway's masts (`things.bin`): where they stand from OpenStreetMap, as above; their shapes, the signs and the posters are drawn by `tools/trackbuilder/ljubljana/thing_models.py` and `thing_faces.py`. The letters are DejaVu Sans Bold, as above. Lamps missing on the map were added.
- Hills further away and the mountains on the horizon (`skyline.bin`): Copernicus DEM GLO-30, credited as above.
- The painted lines, the wear of the asphalt, where grass grows (`paint.bin`, `wear.png`, `kinds.png`, `streets.bin`) and the ground's colour (`photo_tint.jpg`): worked out from the aerial photo DOF025 of the Surveying and Mapping Authority of the Republic of Slovenia, CC BY 4.0. The photo itself is not in the game.

The road has been smoothed for play.

Textures in `data/textures/` are from Poly Haven, <https://polyhaven.com>, all CC0 1.0 (public domain):

- `sparse_grass` (Sparse Grass)
- `aerial_grass_rock` (Aerial Grass Rock)
- `rock_face_03` (Rock Face 03)
- `coast_sand_01` (Coast Sand 01)
- `asphalt_02` (Asphalt 02)
- `gravel_floor_02` (Gravel Floor 02)
- `concrete_wall_008` (Concrete Wall 008)
- `pine_bark` (Pine Bark)
- `marble_cliff_05` (Marble Cliff 05)
- `rocks_ground_01` (Rocks Ground 01)
- `broken_wall` (Broken Wall)
- `leafy_grass` (Leafy Grass)
- `forest_leaves_02` (Forest Leaves 02)
- `asphalt_04` (Asphalt 04, by Jenelle van Heerden and Sergej Majboroda)
- `concrete_pavement` (Concrete Pavement, by Charlotte Baglioni)
- in `facade_detail` and `facade_relief`, put together by `tools/trackbuilder/ljubljana/build_facades.py`: `clay_roof_tiles_03` (Clay Roof Tiles 03), `painted_plaster_wall` (Painted Plaster Wall), `red_brick_03` (Red Brick 03)

`alpine_plants`, `alpine_trees` and `noise_mix` in the same folder are not from there: they are made from nothing by the tools in `tools/plantbuilder/`. So is everything in `data/trees/`. `road_relief`, `road_wear`, `facade_grain` and `facade_dirt` are made from nothing by `tools/textures/build_close_look.py`; `stone_heights` is worked out by the same tool from the reliefs of `rock_face_03` and `rocks_ground_01`.

The Slovenian number plates (`data/textures/plates_slo.png`) are drawn by `tools/signbuilder/build_plates.py`, letters included; the numbers on them are made up. The coats of arms of ten municipalities on them are from Wikimedia Commons, <https://commons.wikimedia.org>: Nova Gorica by Isidor Welti, CC0 1.0; Ljubljana, Koper, Domžale, Izola, Jesenice, Kranj, Piran, Tolmin and Kamnik, public domain.

Rock models in `data/props/` are from Poly Haven, <https://polyhaven.com>, CC0 1.0 (public domain):

- `rock_07` (Rock 07)
- `rock_09` (Rock 09)

All other models (cars, plants, rails, houses, bridges, signs, poles, fences), the leaf texture, the sign faces and all shaders are generated in code; the cars by `tools/carbuilder/`. They are made-up cars with made-up names. Road signs are generic shapes, not copies of any agency's artwork. 

The people in the streets (`data/people/`) are made from the Microsoft Rocketbox avatar library, © 2020 Microsoft, MIT license, see `data/people/LICENSE.txt`. <https://github.com/microsoft/Microsoft-Rocketbox> 24 of its adults and 26 of its recorded movements are used, converted by `tools/peoplebuilder/`, which also makes the phones, umbrellas, bikes and the riding. Where they walk comes from the map data of the track.

The giant CAT (`data/cat/cat.bin`) is made from nothing by `tools/catbuilder/`, fur and colours included. No scan, photograph or model of anyone else is in it.

## Sound

Every sound in `data/sounds/` is made from nothing by `tools/soundbuilder/build_sounds.py` (shaped noise, sums of sine waves and simple physical models, with numpy and scipy). No recordings and no third-party audio are used.