# Track pipeline: real data to playable track

One command turns a config file into a track package the game can load:

```powershell
python tools\trackbuilder\build_track.py tools\trackbuilder\tracks\big_sur.json
```

Requirements: Python 3.11+ and `pip install requests pyproj shapely rasterio numpy scipy`. The Vršič pass is built the same way from `tools\trackbuilder\tracks\vrsic.json`. `--out <folder>` writes the package somewhere else, to compare it with the one in use.

Downloads are cached in the config's `raw_dir` (under `data_raw/`, not committed), so re-running after a config change takes seconds. Delete a cached file to fetch it again.

## What it does

1. **Road geometry.** Downloads the road's ways from OpenStreetMap through the Overpass API (`fetch_osm.py`), stitches them into one line, cuts the section starting at `start`, rounds the corners (Chaikin subdivision plus a small smoothing) and resamples to one point every `road.spacing` metres.
2. **Elevation.** Downloads USGS 3DEP elevation from the National Map image service at three levels: fine tiles only under the road (`road.profile_res_m`), a near grid around the road (`terrain.near_res_m` within `near_margin_m`) and a coarse far grid for the backdrop.
3. **Road profile.** Samples the height under each centreline point, spans tagged bridges in a straight line, fills dips narrower than `road.dip_fill_m` (culverts, untagged bridges, places where the map line drifts off the road bench) and smooths the result. Banking comes from curvature.
4. **Terrain fit.** Cuts and fills the near terrain so it meets the road edge and blends back to the real terrain over `road.blend_m`. Water is detected as anything below `sea.water_below_m` (survey tiles flatten the ocean at slightly different heights), the sea plane is drawn at `sea.level_m`, and the seabed slopes smoothly away from a softened coastline.
5. **Package.** Writes `data/tracks/<id>/`.

## Package format

| File | Contents |
|---|---|
| `track.json` | Name, length, road width, start and finish distances, checkpoints, bridges, map origin, terrain grid descriptions, attribution |
| `centerline.json` | `x`, `y`, `z`, `bank_deg` arrays, one entry every `spacing` metres. Game coordinates: X east, Y up, Z south, origin at the start line |
| `terrain_near.r16` | Near height grid, 16-bit little endian, row 0 at the north edge. Height = value × `height_scale` + `height_offset`. Size is a whole number of chunks plus one sample |
| `terrain_far.r16` | Coarse backdrop grid, same encoding |

The game builds the road mesh, its collision, the terrain chunks and the far backdrop from these files when the track loads, so a package can be edited or replaced without touching the game.

## Making a new track

1. Copy `tools/trackbuilder/tracks/big_sur.json` and change:
   - `id`, `name`, `raw_dir`
   - `epsg`: the UTM zone of the area (for example 32610 for central California, 32631 for Catalonia)
   - `osm.bbox` (south, west, north, east) and `osm.ref_regex` (the road's `ref` tag)
   - `start` (latitude, longitude near the road), `length_m`, and `"direction": "reverse"` to drive the other way
2. Run the build. Check the printed summary: maximum grade should be believable (under about 15 %), and the bridge count should match the map.
3. Run the automatic driver to prove it is drivable end to end:

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --drive-test --track=<id>
```

### Other elevation sources

The config's `elevation` block names the source (`elevation.py`). Without it the heights come from the USGS service.

`"source": "tiles"` reads 1 km text tiles with one `E;N;Z` line per metre, as the Slovenian Environment Agency publishes its laser scan:

| Key | Meaning |
|---|---|
| `folder`, `file`, `url`, `blocks` | Where the tiles are kept under `raw_dir`, their name (`{e}`, `{n}` in km), and where missing ones are fetched, trying each block |
| `reach_m`, `edge_m` | How far around the near terrain the tiles are used, and over how many metres they fade into Copernicus GLO-30, which covers the rest |
| `open_above_m` | The two models have different zero levels. The difference is measured on gentle ground above this height, where there is no forest |

### Narrow mountain roads

Rounding corners would cut a hairpin, so with `road.refine` the line is laid on the road that shows in the 1 m terrain instead (`refine.py`), one point per metre. `rebuilt` lists `[latitude, longitude, radius]` of places where the road was moved after the scan and the map is to be believed. Then also:

- `road.width_m`: the width at every point is measured from the terrain, less `edges`, between `least` and `most` (`most_in_hairpins` in hairpins). Crossfall is measured too.
- `road.gap_fill_m` in place of `dip_fill_m`: spans gaps up to this long under bridges and culverts, with the road's grade taken off first, so real grades stay.
- `road.surface_tags`: map surfaces to mark in the package, such as `sett` for cobbles.
- `osm.only`: tags the ways must have (`"!yes"`: must not be yes). `"sea": null`: no sea.
- `road.refine.through`: `[latitude, longitude, width]` of places read off an aerial photo, for the few stretches where the terrain misled it; the line is pulled sideways to pass through them.
- `centerline.json` gets `width`, `room_left` and `room_right`: how far the ground on each side belongs to that point and not to another leg. Nothing built along the road reaches further.

### What grows and lies on the ground

A config with a `cover` block gets its ground from a laser scan's points and an aerial photo, as the last step of the build (`pointcloud.py`, `build_cover.py`; also `pip install laspy lazrs scikit-learn`):

1. `pointcloud.py` fetches the classified point tiles near the road one at a time and keeps the plants' heights per metre. Tiles already in `raw_dir` are not fetched again.
2. `build_cover.py` learns from the scanned land what trees and scrub look like in the photo, and carries that over to the land the scan does not cover. It allows for the shade of the mountains.

| Key | Meaning |
|---|---|
| `points` | `folder`, `file`, `url`, `blocks` as above, and `reach_m` from the road |
| `photo` | `wms` address and `layer` |
| `near_res_m`, `tint_near_m`, `tint_far_m` | Metres a pixel of the maps |

It adds to the package:

| File | Contents |
|---|---|
| `cover_near.png`, `cover_far.png` | Red: share of the ground under trees, green: under scrub such as dwarf pine, blue: bare stone, alpha: how much of the stone is loose. What is left is meadow |
| `tint_near.jpg`, `tint_far.jpg` | The ground's colour against the usual one, 128 = as usual |
| `trees.bin` | Every tree: `TREE`, version 1, pieces across and down (uint32 each); one uint32 for each piece of near terrain saying where its trees start, and one for the end; then 6 bytes a tree: uint16 east and south within the piece (65536 = its width), uint8 height in fifths of a metre, uint8 kind (low 3 bits, see `cover.trees.kinds` in `track.json`) and a number of its own |

A track with these maps is drawn with `shaders/alpine.gdshaderinc` and `scripts/track/forest.gd` in place of the coast's ground and plants. The pictures on the plants come from `python tools\plantbuilder\build_plants.py`, and the pictures of whole trees for the distance from `tools\plantbuilder\bake_trees.gd` (run it after a change to `scripts/track/plant_models.gd`).

### How the game treats a track

Everything in the config's `game` block is copied into `track.json`. All of it is optional; what is left out is as on the coast.

| Key | Meaning |
|---|---|
| `description`, `loading_text` | Shown on the Track screen and while loading |
| `stacked` | Legs of the road lie above each other: places are found by height too, and the ground goes with the leg it is beside |
| `edges` | `shoulder`, `verge`, `skirt` widths and their drops, in metres |
| `fit` | How the ground is kept below the road: `clearance`, and beyond the edge `rise` and `curve` over `reach` metres |
| `pier_from_m` | Shorter bridges have no piers |
| `race` | `rejoin_ahead_m` how far past the furthest point reached progress may go on, `off_course_m` and `off_course_height_m` how far from the road it stops |
| `paint` | `centre` line, and `edges` lines: true, false or a list of `[from, to]` in metres |
| `ground_level` | Metres above the sea the clouds are measured from |
| `corners` | Which bends the sign above the map warns of: `up_to_radius_m`, `sharp_radius_m`, `hairpin_radius_m`, `within_m`; and `map_reach_m`, how far the round map shows |
| `places` | `[what, from, to]` in metres: spots worth building at. Nothing reads it yet |
| `scenery` | `walls`: stone walls where the ground falls away beside the road. `hairpin_stones`: boundary stones round the inside of hairpins. `sea`, `traffic`, `houses`, `rails`: true or false. `plants`: which of bush, tree, rock, tuft, kept `road_clear_m` from the road. `furniture`: which of posts, km_boards, bend_signs, speed_signs, poles, fences, viewpoints, house_cars |

## Licences

- OpenStreetMap data is © OpenStreetMap contributors under the ODbL 1.0. Keep the credit in `CREDITS.md` and in the package's `attribution` list.
- Copernicus GLO-30 and the Slovenian data must be credited, see `CREDITS.md`.
- USGS 3DEP data is in the public domain. Crediting the U.S. Geological Survey is requested.
