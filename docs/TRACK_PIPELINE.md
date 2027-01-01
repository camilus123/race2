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

A track with these maps is drawn with `shaders/alpine.gdshaderinc` and `scripts/track/forest.gd` in place of the coast's ground and plants. With `"grown": true` in `cover.trees` its trees and plants are those of `python tools\plantbuilder\build_trees.py` (see the README there). Without it they are the older ones, with pictures from `build_plants.py` and `bake_trees.gd` in the same folder.

### The ground beside the road

A bank or a wall's foot is steeper than a grid of 2 m can show: its points lie at the top and at the foot by turns, which looks like teeth. A config with a `ground` block gets the ground near the road worked out every half metre as well, by `build_ground.py`. `build_track.py` runs it as part of the build; after a change to that block only, or to a car park, run it by itself:

```powershell
python tools\trackbuilder\build_ground.py tools\trackbuilder\tracks\vrsic.json
```

| Key | Meaning |
|---|---|
| `reach_m`, `steep_reach_m` | How far from the road the fine ground goes, and how far where it is steep |
| `clearance` | Metres the ground is kept below the road and its shoulders |
| `rise`, `curve` | How steeply it may rise beyond them, and how much more so with every metre |
| `rise_varies` | Share by which `rise` changes along the road, so that cuttings are not all alike |
| `relief` | Metres of ledges, hollows and ribs put into steep ground |

It writes `ground.bin`: `GRND`, then version (1), number of blocks, cells along a block's side (32) and metres between points (0.5), then three parts, each with its length and packed with deflate: each block's row and column (uint16), its heights (float32), and four bytes a point for its looks. The points of `terrain_near.r16` that lie in a block are written anew from it, so both agree. The game draws the blocks from a height texture and makes solid ground of the same numbers (`scripts/track/ground_blocks.gd`).

Steep steps are rounded a little where the relief would leave a single point standing out by more than about 0.2 m, which shows as a white spike.

It also writes `lean.bin` (`ground.lean` in `track.json`): how steep the ground is, smoothed, one byte every 2 m, packed with deflate. The shader decides from it where turf ends and rock begins. Taken from the triangles themselves, that edge would run along them in a zigzag. Around the foot of every tree in `trees.bin` it is lowered, so that a trunk stands in a pocket of soil and not in bare rock; that is why this step runs after `build_cover.py`.

### Buildings, car parks, streams and signs

```powershell
python tools\trackbuilder\build_places.py tools\trackbuilder\tracks\vrsic.json
python tools\signbuilder\build_signs.py data\tracks\vrsic
```

`build_track.py` runs both as its last steps. After a change to the `places` block only, run them by themselves, in this order. The second also needs `pip install pillow matplotlib`. The first takes footprints, car parks, streams and numbered hairpins from OpenStreetMap, the height of walls and roofs from the laser scan and the colour of roofs from the aerial photo, and writes `places.json`. The second draws one picture, `signs.png`, with every sign face the track uses, and notes in `places.json` where each lies in it. The game reads them with `scripts/track/places.gd` and `scripts/track/road_signs.gd`.

A building whose roof is not in the scan (built since, or a ruin) is left out unless the config gives its `height`. The config's `places` block:

| Key | Meaning |
|---|---|
| `bbox`, `reach_m`, `stream_reach_m` | Where to ask the map, and how far from the road buildings and streams are kept |
| `buildings` | By OpenStreetMap number: `kind` (`house`, `lodge`, `hut`, `shed`, `chapel`, `roof`), `ground_floor` and `upper_floor` (`white`, `stone`), `sign` (its name over the door), `height` `[eaves, ridge]` in metres above the ground where the scan has none |
| `car_parks` | By number: `surface` (`asphalt`, otherwise gravel), `cars` how many are parked, `lengthwise`, `rows`: in rows over the whole of it instead of along its edge |
| `bridges` | Bridges beside the road: `kind`, `from`, `to`, `width`, and `level_at_m`, the metres of the road whose height they share |
| `meadows` | `[metres along the road, x, z]` of meadows, where cowbells are heard |
| `signs` | `[face, metres along the road, text, arrow]` |

### A town: Ljubljana

`python -X utf8 tools/trackbuilder/ljubljana/build.py` builds the whole track from the downloaded data in `data_raw/ljubljana` into `data/tracks/ljubljana`, `track.json` included, in about ten minutes and without the graphics card. With names of steps it runs only those, see the head of the file. It needs the pip wheel `triangle` besides what the other tools use. Settings are in `draft.json`; the painted lines, arrows and crossings of the driven road are written down in `paint.txt`, read off the aerial photo, and moved onto the photo's paint by `build_paint.py`.

On the roads beside it, lane lines, arrows and stop lines follow the map's lanes, and bays its parking spaces or, where it has none, the aisles of the car park. What the map does not know, such as hatched areas, is written down in `beside.txt` in metres of the drive. The head of that file lists what it can hold, also zebras and rows of blocks where the photo differs from the map, the yellow paint of bus stops and red bands for bicycles; those cross the drive as well, by `streets.red_rows` in `track.json` (`[metre at the drive's middle, metres further for each metre to the left, half the width]`, two at most; without it there are none). Lane lines end at stop lines and crossings. In `draft.json`, `game.checkpoints` is a number of even steps or a list of metres; `package.py` refuses one within 60 m of a tunnel. `guessed_bridges` names the bridges the laser scan does not show, whose heights are guessed from the ground at both ends. The scan's single wrong points are evened out away from houses, the drive and tunnel mouths, and kept in `work/scan_even.npy`; delete that file after a change to it.

| File | What is in it |
|---|---|
| `streets.bin` | The ground beside the drive (36 to 45 m on both sides) cut into its surfaces, with kerbs, retaining walls, bridges of other roads, the railway's bridges and tracks, and guard rails, in pieces of 64 m. After `STRT` and three numbers (version, pieces, blocks) come seven packed lists, each with its plain and packed size before it: pieces (column, row, corners, triangles), places, normals, looks (surface and shelter from rain), corners of the triangles, blocks of 16 m, and their heights every metre |
| `city.bin` | The houses: walls, roofs and the boxes on them (balconies, awnings, sills), and a table with the looks of each part of a house, 16 places of four numbers each: colours, windows, plaster, dirt, frames round the windows, foot of the wall, shutters, stairs. Written by `build_city.py`. What a house looks like comes from its kind and year (`looks.py`), with dice of its own, so it stays the same from build to build, and a house is never given nearly the colour of its neighbours. `look` in `city.json` sets single things by hand, with the names used in `looks.py` (`coat`, `dirt`, `around`, `trim`, `foot`, `shutters`, `stairs`, `rail` and so on) |
| `paint.bin` | How far each place on the road is from the edge of white and of yellow paint, 10 cm apart along and 5 cm across, and for further away how much of it is painted |
| `wear.png` | For each metre of road and 25 cm of its width: wheel tracks, how light the asphalt is, shelter from rain and snow |
| `kinds.png` | The surface of every 2 m of the ground further away, numbered as `KINDS` in `build_streets.py` |
| `grown.png` | What grows, softly, for every 4 m: red how much rough grass, green how much wood, the rest is lawn |
| `photo_tint.jpg` | How the photo's light and colour differ from what is usual for that surface, 128 = not at all. The photo itself is not shipped |
| `signs.png` | The signs on the houses, all in one picture, drawn by `signs.py` and `sign_art.py` while `build_city.py` runs. The names come from `data_raw/ljubljana/places/places.json`, or its copy beside the tools; those with `sure` of 0.5 or less are left out. `places` in `city.json` changes or skips single ones, `buildings` there holds fronts made by hand (`faces`, `parts`, see `landmarks.py`). `signs_put.json` in the draft folder says for each place where its sign hangs, or why it has none |
| `things.bin`, `things.png` | What stands in the streets: the shapes, where each stands, in squares of the map, walls and fences, wires, parked cars, lamps and traffic lights, and the pictures on signs and posters. Written by `build_things.py`, which says how the file is laid out; `things.json` holds what is set by hand: direction boards, speed limits, where the lamps are white, how many parking spaces are taken, where lamp posts are dark, where buses and bollards stand. Cars in yards and car parks within 140 m of the drive stand where `scan_cars.py` found them on the aerial photo |
| `street_light.bin` | The light of all street lamps on the ground, seen from above, 2 m to a dot: warm lamps in the first channel, white ones in the second (BC5, packed). Houses throw shadows in it. Any shader that includes `shaders/street_light.gdshaderinc` can be lit by it |

#### What grows in the town

`build_green.py` writes three files and the block `green` in `track.json`: `set` (the folder in `data/trees/`), `trees`, `low` and `grass`. A track without the block is as it was. The layout of each file stands at the function that writes it.

- `green_scan.py` boils each square kilometre of the laser scan down to how high plants stand in every half metre.
- `green_trees.py` takes every tree of the map and every further top the scan shows, measures height and crown there, and drops what the newer photo shows as paved. Trees the map has and the scan has not are drawn as planted since. The kind comes from the map where it says one (a few hundred), else one for each street (`green.json` names some), else by how slender the tree is; needles from how much of the laser reached the ground, for the scan was flown in March. Then it keeps every bough clear of the driven road (4.75 m up), other roads, houses and wires, by the outline of the very model, and sets every foot into the ground.
- `green_seen.py` works out what nobody on the drive ever sees, from the ground, the houses, and how many metres of leaves lie in between, for the bumper's camera and one higher than the farthest behind the car. Bushes and grass there are left out.
- `green_low.py` does hedges, bushes and a map of what grows on every quarter of a metre near the road, with the ground's colour worked out by the sums of `surface()` in `street.gdshaderinc`: whoever changes one has to change the other.
- `green_check.py` measures in the finished file that nothing is in the way, and that no bough hides a lamp, a board or a sign of `street_places.json` (written by `build_things.py`).

The game moves none of these plants: after a change to roads, houses, terrain or what stands in the streets `build_green.py` has to run again.

### How the game treats a track

Everything in the config's `game` block is copied into `track.json`. All of it is optional; what is left out is as on the coast.

| Key | Meaning |
|---|---|
| `description`, `loading_text` | Shown on the Track screen and while loading |
| `stacked` | Legs of the road lie above each other: places are found by height too, and the ground goes with the leg it is beside |
| `edges` | `shoulder`, `verge`, `skirt` widths and their drops, in metres |
| `fit` | How the ground is kept below the road: `clearance`, and beyond the edge `rise` and `curve` over `reach` metres |
| `bridge_posts` | Posts at the open ends of bridge walls |
| `snow` | true: the three kinds of snowfall and the Snow on the ground setting can be chosen here. Left out, they are not in the menu, and a player who comes from a track with snow drives under a clear sky |
| `pier_from_m` | Shorter bridges have no piers |
| `race` | `rejoin_ahead_m` how far past the furthest point reached progress may go on, `off_course_m` and `off_course_height_m` how far from the road it stops |
| `race.verge_m`, `race.verge_s` | Beside the road, up to so many metres beyond its edge, progress goes on for so many seconds before it stops, so that a corner cut over the grass does not cost the run. Left out: no such time |
| `race.off_course_beyond_edge_m` | In place of `off_course_m` where the road's width changes a lot: progress stops this far beyond its edge |
| `streets` | The files of a town's ground, see "A town" above. With them the road has no painted lines of its own making and no verge |
| `things` | The files of what stands in a town's streets, see "A town" above. Vehicles can ask `StreetThings.signal_ahead(place, way, within)` what the next traffic light shows |
| `covered` | [[from, to, ...], ...] in metres: bridges over our road. No rain or snow falls there, and no snow lies, as in `tunnels`. They must be the same stretches as those sheltered in `wear.png` |
| `bridge_lamps` | Pairs of lamps under those bridges: `[x, y, z, way of the road x, z]`, lit with the street lamps. A sixth number 1 makes them yellowish lamps on the walls that burn by day too |
| `bridge_guards` | Lines of `[x, y, z]`: unseen walls 3 m high that a car slides along where a bridge stands on legs. Written, like the lamps, by `build_extras.py`; which bridge gets legs or girders stands in `bridge_looks` in Ljubljana's `draft.json` More lines, as `[metre, metres right of the middle]`, stand under `bridge_guards` in `draft.json`. |
| `tunnels` | Closed tubes. For our own road `from`, `to` in metres, `height`, `shape` (`arch`, or `box` with a `wall` between two carriageways); for the other carriageway's a `line`, and a `floor` of points where it goes on unseen between its two ends, solid only. `mouths` and `front` (`collar`, `beams`, plain) say how they open. Inside there is no rain, snow, fog or puddle, the lamps burn and cars have their lights on. `Tunnels.depth_at(place)` tells how deep inside a place is, from 0 to 1 |
| `paint` | `centre` line, and `edges` lines: true, false or a list of `[from, to]` in metres |
| `ground_level` | Metres above the sea the clouds are measured from |
| `corners` | Which bends the sign above the map warns of: `up_to_radius_m`, `sharp_radius_m`, `hairpin_radius_m`, `within_m`; and `map_reach_m`, how far the round map shows |
| `places` | The file with buildings, car parks, streams and signs, see above |
| `plates` | `european`: white number plates with a blue strip |
| `plate_arms` | With it the plates are Slovenian ones, with the area and the arms of where the car is from: how often each of the names in `SHIELDS` in `car_visual.gd` comes, such as `{"ljubljana": 3, "kranj": 1}` |
| `sounds` | `low_m`, `high_m`: mountain sounds in place of the sea and the coast's birds; the wind grows between these heights. Or `file`: the sounds of a town, see "What is heard in a town" below. Tracks with `tunnels` or known house fronts also get echoes (`scripts/audio/echoes.gd`); the bridges in `covered` marked `under` throw the car's noise back |
| `latitude` | Degrees north, for the sun's and the moon's path |
| `shade_light` | 0 to 1: how much of the light in the shade is an even light of its own. 0 or left out: all of it comes from the sky |
| `bounced_light` | Strength of the bounced light in the Graphics settings, 1 when left out. It also darkens what lies in the shade, most of all high walls beside the road and at the edges of the picture; less keeps those light |
| `night_shadows_to` | How many metres away the moon still throws shadows under a closed sky (above Low; without it as far as by day). For a town, where the lamps outshine it: it saves most of the work for shadows |
| `corner_shade` | Strength of the soft shade in corners and under things (Ambient occlusion in the Graphics settings), 1 when left out. At full strength a high wall close beside the car goes black at the edge of the picture |
| `scenery` | `walls`: stone walls where the ground falls away beside the road. `hairpin_stones`: boundary stones round the inside of hairpins. `sea`, `houses`, `rails`: true or false. `traffic`: true, false or how it drives, see below. `plants`: which of bush, tree, rock, tuft, kept `road_clear_m` from the road. `furniture`: which of posts, km_boards, bend_signs, speed_signs, poles, fences, viewpoints, house_cars (the coast's), marker_posts and signs (European posts, and the signs of the `places` file) |

`scenery.poles_beyond`: the telephone line that `poles` puts up beside the road goes on across the land behind the start and behind the finish. `start_deg` and `finish_deg`: how far it turns to the right there, seen away from the road, so that it runs clear of trees and out of sight behind the ground. `metres`: how far it goes (900, farther than a pole is drawn). It ends sooner at the sea or at the edge of the near terrain.

`scenery.open_land`, for a coast with few trees (Cormorant Coast has it):

| Key | Meaning |
|---|---|
| `trees` | The set of trees and scrub in `data/trees/` to draw, `"coast"`. The trees stand where they would without this block and are as hard to hit; scrub and dry grass come on top and are only to look at |
| `lean_deg` | Which way the wind has bent the trees, in degrees round the compass of the map |

`close_look` (beside `scenery`, not in it) draws the road and what stands beside it with all its wear: relief, patches, cracks, oil, covers and drains on the road, dirt, drainpipes and shop displays on houses, rough ground beside the road. It costs about what the CHANGELOG says for each track, so a track has to ask for it. `--no-close-look` leaves it out.

- `from`, `to`: metres along the road, for one stretch only. Without them it is the whole track.
- `town_from`: from this metre on the road has manhole covers, drains and oil as in a town. Without it there are none.
- `waves`: how strong the slow dips and bumps in the road's relief are, 2.4 unless given.
- `edges`: a picture with one column for each metre and two rows, left and right: white where the road ends there, black where it goes on as another lane, so that no dirt gathers in the middle of a wide road.
- `rough_ground`: a file that gives the ground up to 42 m from the road bumps, gullies and small slips, one point every half metre. The game writes it itself, in about three minutes: `--headless -- --drive-test --track=<id> --bake-rough`. Do that again whenever the terrain, the road or the houses of the track change. If the file is missing, the ground is worked out at every start.
- `stones_every_m`, `trees_every_m`: groups of stones and single trees behind the verge, this far apart on average on each side.
- `wire_fences`: posts with four wires, as `[from, to, side]`, side -1 for left and 1 for right.
- `things`: a second file like the one of `things`, for what stands on the pavements. On Ljubljana `tools/trackbuilder/ljubljana/build_close_things.py` makes it.

`people` (beside `scenery`, not in it) puts people on the pavements (`scripts/world/people.gd`). A track without it has none. `--no-people` leaves them out.

- `file`: the ways they use. For Ljubljana `tools/trackbuilder/ljubljana/build_people.py` makes it from the map, the laser heights, the houses and the things on the pavement: ways on foot and on cycle paths as a point every half metre with how far to the left and right one can walk there, crossings with the traffic light they belong to, seats, and places to wait at stops.
- `walking`, `riding`, `sitting`, `waiting`, `talking`: how many of each there are on those ways.

Run `--people-test=120` after a change to the file, the pavements or the traffic lights. The people themselves are in `data/people/`, made by `tools/peoplebuilder/`.

`scenery.traffic` for a narrow road:

| Key | Meaning |
|---|---|
| `amounts` | `[oncoming, same way]` cars for each of the three Traffic settings |
| `lane_share` | How far from the middle a car keeps, as a share of the road's width |
| `body_room` | The width a car needs, for passing |
| `oncoming_speed`, `same_way_speed` | `[slowest, fastest]` in metres a second |
| `bend_grip` | Sideways acceleration taken in bends, in m/s²; they brake for them in time |

### Traffic that drives in lanes

`scenery.traffic` with a `lanes` file (`"traffic": {"lanes": "lanes.json", "amounts": [[5, 4], [8, 7], [23, 18]], "busiest": [["hatch", 6], ["citybus", 3]], "within": {"citybus": [5920, 16500]}, "bend_grip": 2.6}`) gives the track lane by lane traffic instead of one lane each way (`scripts/world/lane_traffic.gd`). `amounts` are cars [the other way, our way] for light, normal and busy, within 950 m ahead of the player and 400 m behind; `busiest` (optional) which vehicles of `data/traffic/vehicles.json` the highest setting adds to those of the one before, in what proportion; `within` (optional) which of them keep to a part of the drive, from metre to metre, such as city buses to the city's streets; `bend_grip` the sideways pull in m/s2 drivers accept in bends. A track without `lanes` keeps the traffic it had. For Ljubljana the file is made by `tools/trackbuilder/ljubljana/build_lanes.py` from OpenStreetMap, the laser heights and `lanes_read.json`, the lane lines as read off the aerial photo.

`lanes.json`, all in metres of the game's world:

- `step`: how far apart the samples are.
- `roads`: the first is the drive itself (its line is the centreline), the second the opposite way, then the roads that leave and join. Each is described in the direction it is driven in and has `name`, `limit` ([[from metre, km/h], ...]), `covered` (stretches where lamps are on, [[from, to], ...]), except the first `x`, `y`, `z` every `step` metres (the surface, taken as level from side to side), and `lanes`.
- a lane: `name` (letters, unique at any one place), `kind` (`on` goes on, `left` and `right` are pockets for turning, `bus`; traffic only uses `on`), `from`, `to`, `wide`, `lat`: metres right of the road's line at `from` and every `step` after it. `next`: [road number, lane name, metre] where it goes on as a lane of another road; a lane without it ends, and whoever drives there moves over in time.
- `crossings`: [road, lane, metre, road, lane, metre] where only one of the two may go at a time; a seventh number says for how many metres they are too close to each other. Traffic lights are not in this file but in the head of `things.bin`, see below; `build_things.py` works them out from the lanes, so it has to run again when lanes or crossings change.
- `strip`: [from, to] in metres of the drive, once for each piece of a raised strip between the two directions. Nobody drives over it to get round something; the gaps between the pieces are open. Without it only the paint on the road says where they may.
- `beside`: the metre of the opposite way beside every `every` metres of the drive.
- `strip`: `[[from, to], ...]`, metres of the drive between which a raised strip (kerb and grass, 13 cm high) parts the two directions; the gaps between them are open: junctions and crossings. No lane, way round or overtaking may cross it there; computer drivers should take it as a wall to plan by, though a car survives going over it. Missing: no strip.
- `strip_edges`: the same pieces in the same order as `{at, right, left}`: at each metre `at` of the drive the strip's two kerbs, in metres LEFT of the drive's middle (so its right edge lies at -`right` in the measure of `lat`). The room between the drive's right edge and `right` is what a car on the drive has. For Ljubljana both come from `tools/trackbuilder/ljubljana/median.json`, which `measure_median.py` measures on the aerial photo; `build_streets.py` lays the strip from the same file, over the edge of the drive's own surface, and `build_things.py` stands the lamps in it.
- `paint`: the lane lines themselves, for the road's surface. For `ours` and `opposite` a list of stretches, junctions left out: `from`, `to`, `toward` (names of oncoming lanes on the same surface, left of ours), `lanes` (names from left to right), `at` (metres) and `lines`: for each line from left to right, the edges included, its metres right of the road's line at each of `at`. n lanes have n + 1 lines; the number of lanes at a metre is the length of `lanes` there.

### Traffic lights

`tools/trackbuilder/ljubljana/signals.py` plans them from the map's signals, the stop lines and the lanes; run by itself it prints every junction with its green times and any two that contradict each other. All follow one cycle (90 s). `signals` in the head of `things.bin`:

- `rows` and `walks`: eight numbers for each light and each crossing on foot: place (x, y, z), direction (x, z), the second of the cycle its green begins, how many seconds that lasts, its junction. Cars get 1.5 s of red and amber before green and 3 s of amber after it; the last 4 s of the green for those on foot blink. The drive's greens follow each other at 12.5 m/s.
- `stops`: [road, number of the lane in `lanes.json`, metre, light]: where the traffic stops. `clear`: [road, lane, from, to]: junctions, crossings and tracks, which nobody enters without room behind them.
- `conflicts` and `walk_conflicts`: pairs of lights, and of a crossing and a light, whose ways meet. `--traffic-test --part=lights` checks that they never have green together.

### What is heard in a town

`"sounds": {"file": "sounds.json"}` gives a track the hum of a town, the wash of its motorway, birds, rain on roofs, bells, trains and echoes in place of the sea and the coast's birds (`scripts/audio/city_sounds.gd`). For Ljubljana `tools/trackbuilder/ljubljana/build_sounds.py` makes the file, from OpenStreetMap and the buildings. All of it may be left out:

- `step`, and for every `step` metres of the road `town` (how built up, 0 to 1), `woods` (how much wood within 90 m) and `fast` (1 on a motorway).
- `front_step`, and for every so many metres `left` and `right`: how far the nearest house front is from the middle of the road, 0 for none within 32 m.
- `bells`: `[x, y, z, pitch, name]` of churches. One that comes within 750 m between 6:00 and 22:00 strikes the quarters, and the nearest strikes the hour when the clock passes it.
- `rails`: lines of `[x, y, z]`, one point every 50 m. Trains are heard on them 230 to 650 m from the car.

## Licences

- OpenStreetMap data is © OpenStreetMap contributors under the ODbL 1.0. Keep the credit in `CREDITS.md` and in the package's `attribution` list.
- Copernicus GLO-30 and the Slovenian data must be credited, see `CREDITS.md`.
- USGS 3DEP data is in the public domain. Crediting the U.S. Geological Survey is requested.
