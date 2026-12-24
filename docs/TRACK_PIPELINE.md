# Track pipeline: real data to playable track

One command turns a config file into a track package the game can load:

```powershell
python tools\trackbuilder\build_track.py tools\trackbuilder\tracks\big_sur.json
```

Requirements: Python 3.11+ and `pip install requests pyproj shapely rasterio numpy`.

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

`build_track.py` reads elevation through one function, `fetch_tile`, which asks the USGS service for a GeoTIFF of a projected bounding box. For a road outside the United States, point `DEM_URL` at another ArcGIS image service, or replace `fetch_tile` with a reader for local GeoTIFFs (for example Copernicus GLO-30 or a national LiDAR model). Everything after that step is the same.

## Licences

- OpenStreetMap data is © OpenStreetMap contributors under the ODbL 1.0. Keep the credit in `CREDITS.md` and in the package's `attribution` list.
- USGS 3DEP data is in the public domain. Crediting the U.S. Geological Survey is requested.
