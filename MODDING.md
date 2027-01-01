# Modding

No recompiling is needed. The game reads its data as plain files and checks a `mods` folder first.

## How overrides work

Every data file has a path relative to `data/`, for example `cars/saloon_t4/car.json`.
If a file with the same relative path exists in the `mods` folder, the game loads that one instead.

- Running from the project: `mods/` in the project folder.
- Packaged build: `mods/` next to the game's `.exe`. The game's own files lie in `data/` beside it, as plain files to copy from.

Example: to retune the car, copy `data/cars/saloon_t4/car.json` to `mods/cars/saloon_t4/car.json`, edit it and restart the game.

## What you can change today (milestone 1)

| File | Contents |
|---|---|
| `cars/<id>/car.json` | Mass, centre of mass, wheels, suspension, tyre grip and slide behaviour, engine torque curve, gear ratios, shift points, drive split, brakes, steering, aero, default paint. `paint_metal` (0 to 1) says how much metal is in that paint; without it greys are silver and colours have none |
| `tracks/<id>/` | A whole track package (see `docs/TRACK_PIPELINE.md` for the format and the build tool) |
| `cameras/default.json` | Camera modes: distance, height, stiffness, FOV and FOV kick |
| `cat/places.json` | Where the giant CAT stands on each track: `at` metres along the road, `side` metres to the right of its middle (negative: left), `turn` degrees it is turned from the way the road goes. `walk` is the map of where it may go, a letter for each metre, `#` free (`--cat-find=walk` draws it anew); without it the CAT stays where it is. A track that is not in the file has no CAT |
| `input/default_bindings.json` | Key and pad bindings, deadzones, steering curve, rumble strength |

Units are SI: metres, kilograms, newtons, N/m for springs, N·s/m for dampers, rpm, degrees where the name ends in `_deg`. The car's origin is on the ground under its centre, forward is -Z, up is +Y.

## Textures, props and the car body (milestone 4)

These are loaded from plain files when the game starts, so dropping a file in is enough.

| Drop a file here | What it replaces |
|---|---|
| `mods/textures/<name>.png` or `.jpg` | The texture of the same name in `data/textures/` (for example `asphalt_02_diff`, `sparse_grass_nor`). `_diff` is colour, `_nor` is an OpenGL-style normal map, `_rough` is roughness. The plants on Vršič have pictures of their own, see the next line; `alpine_plants` and `alpine_trees` are only used with `--grown-trees=off` |
| `mods/trees/<name>.glb` | One of the trees on Vršič: `spruce_full`, `spruce_old`, `spruce_young`, `beech`, `beech_tall`, `beech_young`, `beech_young_b`, `beech_young_c`, `larch`, `larch_old` or `larch_young`, as it stands near the road. It must be built like the one in `data/trees/`, as the game takes its levels of detail from the order of its triangles (`trees.json`, also replaceable). From 1.8 times its height away (on 1440 lines) its picture in `far.dds` and `far_relief.dds` takes over. `tools/plantbuilder/build_trees.py` makes all of them together, and is the easier way to change a tree. The trees of Cormorant Coast are in `data/trees/coast/`, so theirs go to `mods/trees/coast/`: `cypress`, `cypress_b`, `cypress_c`, `cypress_old`, `cypress_old_b`, `pine`, `pine_b`, `pine_c`, `pine_young`, `oak`, `oak_b`, `oak_c`, `gum`, `gum_b` and `gum_c`. `twigs.dds` and `twigs_relief.dds` are the twigs of all trees and of the low plants: ferns, bushes, bilberries, flowers and dwarf pines |
| `mods/props/rock_07/`, `mods/props/rock_09/` | A folder with `<name>.gltf`, its `.bin` and textures replaces that scanned rock |
| `mods/props/bush.glb`, `tree.glb`, `rock.glb`, `tuft.glb` | The scattered plant or rock. The first mesh in the file is used, origin at ground level, Y up, in metres. On Cormorant Coast each takes the place of the game's own plants of that sort; the others stay |
| `mods/cars/<id>/body.glb` | The car body. Forward is -Z, origin on the ground under the centre. Any material whose name starts with `paint` takes the colour picked in the menu. With a `look.json` beside it, the file is treated like the game's own cars: see below. Without one it is a plain body, and its wheels are generated from `car.json` |

### Cars with models of their own

`data/cars/<id>/` holds `car.json` (how it drives), `body.glb` (how it looks) and `look.json` (where things are on it). `--car=<id>` starts the game with that car once.

The file has the nodes `body`, `wheel_f` and `wheel_r` (the right-hand wheels, middle at the origin; the left ones are mirrored), and if wanted `hub_f` and `hub_r` for what does not turn with the wheel. The same names with `_1` and `_2` at the end are simpler versions for more than 16 m and more than 55 m away. They can be left out: the last version there is stays in view at any distance. Cars in traffic start with `_1` if the file has it. Materials are recognised by name: `paint`, `glass`, `lens`, `lamp`, `fog`, `tail`, `reverse`, `amber_l`, `amber_r`, `plate_f`, `plate_r`; the rest goes into one material `parts`. `look.json` gives, in metres, `wheels`, `headlights` (where the right-hand beam starts), `plate_front` and `plate_rear` (place, and degrees it leans back). `plate_size` and `plate_size_front` (width and height) are for plates that are not 0.52 m wide. Lamps that fold away are a node `popup` (and `popup_1`, `popup_2`), modelled shut, with `popup` in `look.json`: height and z of the hinge, and the degrees they rise. Rear wheels of another size need `radius_rear` in the `wheels` of both `look.json` and `car.json`. `"plain_lamps": true` draws coloured lamps without prisms. An entry that makes no sense is left out with a warning in the log.

Coloured lamps (`tail`, `reverse`, `amber_l`, `amber_r`) get their depth from the file: UV is the distance in metres from the middle of the lamp's chamber, right and up; in the vertex colour, red is shading, green and blue are the chamber's half width and half height (1 = half a metre), and alpha says how coloured the lens is (0 = clear, 1 = the lamp's colour). `lens` gets fine flutes where it has UVs in metres. Normal maps are not used. How the game's cars are made: [tools/carbuilder/README.md](tools/carbuilder/README.md).

### Adding a car

Every folder with a `car.json` in `data/cars/` or `mods/cars/` is on the Car screen of the main menu. To add one, copy `data/cars/halden_1600/` to `mods/cars/<your id>/`, change `name` and the rest, and restart the game. With only a `car.json` in the folder it gets a plain body.

| Entry of `car.json` | What the menu does with it |
|---|---|
| `name`, `description` | Shown as they are |
| `class` | `Everyday`, `Sport`, `Supercar` or `Electric`, in this order on the list. Others come after them. Within a class the list goes by power |
| `measured` | `zero_100` in seconds and `top` in km/h, as the car does them in the game. `--handling-test --car=<id>` prints them, and fails if they are more than 1 % off. Without them the menu says "not measured" |
| `colours` | The paints offered under Car colour, as `"#rrggbb"`, best ten of them. Without it the usual ones |
| `paint` | The paint it comes in. Put it among `colours` too |

Power, weight and driven wheels are worked out from the rest of the file. The name of the folder is what times, ghosts, colour and choice are kept under, so do not change it later. It cannot end in `_wet`, `_snow_thin`, `_snow_medium`, `_snow_deep` or `_changing`, which stand for the weather there. A car whose file is broken is left out, and a line in the log says which entry is wrong; for one of the game's own cars its own file is used then. If the chosen car is gone the game takes the Corsaire T4 until it is back.

### How a car behaves at its limit

These entries of `car.json` can be left out; a car without them drives as every car did before they existed.

| Entry | What it does | Without it |
|---|---|---|
| `tyres.traction` | Share of the grip that can be put down when pulling away | 1 |
| `tyres.traction_wet` | How much further that share falls in the wet, for each part of the grip that the weather takes: with 1.2, heavy rain (26 % less grip) leaves 69 % of it | 0 |
| `tyres.traction_damp` | How much of the grip the weather has to take for a road that is only damp: with 0.16, one with 5 % less grip counts as one with 16 % less where `traction_wet` is concerned | 0 |
| `tyres.combined_slip_front` | How much pulling or braking takes away of the front tyres' sideways grip, 0 to 1. High on a front-wheel-drive car: it runs wide on the throttle | the same as `combined_slip` |
| `tyres.combined_slip_front_wet` | The same on a wet road, where the throttle uses up all the grip there is and a high value leaves no steering | as on a dry one |
| `tyres.overrun_slip` | Share of the rear tyres' sideways grip lost when the throttle is shut in a bend: the car tucks in, or its tail comes round | 0 |
| `tyres.overrun_fade` | How many seconds that loss lasts; it dies away over as long again. Gives time to catch the car | 0: it lasts as long as the throttle is shut |
| `tyres.slide_damping` | Nm for each radian a second: holds back how quickly a slide grows or swings over. Not while the handbrake is pulled | 0 |
| `brakes.wet` | Share of the weather's loss of grip that the brakes feel too, 0 to 1. For a car whose brakes are weaker than its tyres, which would stop as short in rain as in the dry | 0 |
| `engine.inertia` | kg m² of what turns with the engine; it takes much of the pull in low gears | 0 |
| `engine.boost_share`, `boost_lag`, `boost_from_rpm`, `boost_full_rpm` | Turbo lag: the share of the torque that waits for the turbo, how many seconds it takes, and the engine speeds at which there is some boost and all of it. `torque_curve` stays what the engine gives once the turbo has spun up | 0, no lag |
| `engine.electric` | No clutch and no gear changes, and the round instrument shows power in tenths instead of revs, with recovery to the left of nought. Use one gear | false |
| `engine.regen` | Nm the motors hold the car back with when the throttle is shut | 0 |
| `steering.counter_steer` | Extra lock when steering into a slide, as a share of the slide's angle: easier to catch | 0 |
| `figures` | What the real car does: `zero_100`, `zero_180`, `zero_200`, `zero_300` in seconds, `top` in km/h, `stop_100` in metres from 100 km/h. Only the tests read it: `--autotest` and `--handling-test` want the car within a tenth of them | fixed limits |
| `character` | What `--handling-test` looks for: `gentle`, `pulls_wide`, `tucks_in`, `lag`, `power_slide`, `lift_off_tail`, `electric` | nothing is looked for |

## Sounds

Every sound is a WAV file in `data/sounds/` (16-bit, 44.1 kHz; the weather and the surroundings in stereo, the car in mono). Put a file of the same name in `mods/sounds/` to replace one. Sounds that loop (the engine, tyres, rain, wind, sea, crickets, on Vršič `wind_height`, `wind_trees`, `tyre_sett` and the stream, and in Ljubljana `city_hum`, `city_wash`, `rain_roofs` and `tunnel_air`) loop over the whole file, so a replacement must run on without a click from its end to its start. The engine is seventeen loops: `engine_on_<rpm>.wav` under load and `engine_off_<rpm>.wav` coasting, recorded at 900, 1300, 1800, 2500, 3400, 4500, 5800 and 7000 rpm; the game crossfades the two nearest and tunes them to the engine speed. `engine_limiter.wav` is the engine cutting in and out against its rev limiter, at 6600 rpm, heard in every gear but the top one. The game keeps the loops in step with each other, so a set of replacements sounds best if each starts at the same point of the engine cycle and is a whole number of cycles (two turns each) long. `tools/soundbuilder/build_sounds.py` makes them all and is the place to change how they are made.

A car has an engine sound of its own if its `car.json` has a `sound` entry; without one it sounds like the Corsaire T4.

| In `sound` | What it is |
|---|---|
| `voice` | Folder in `data/sounds/engines/` with the same loops as above: `four`, `sixteen`, `small_turbo`, `race_four`, `flat_six`, `flat_v8` or `motors`. A new folder in `mods/sounds/engines/` works too |
| `rpms` | The engine speeds the loops are made at, if not the eight above. `motors` has one, 6000, and is tuned over the whole range |
| `limiter_rpm` | The speed `engine_limiter.wav` is made at |
| `level_db` | Louder or quieter as a whole, to make the cars even |
| `turbo` | Whistle and sigh: `db`, `pitch`, `sigh_db`, `sigh_pitch`. Without it neither is heard |
| `pops` | How often it crackles when the throttle shuts at high revs, 0 to 1 |

An electric car plays no limiter and no gear change.

## Buttons and keys

Players change these in the game (Settings, Controls, Buttons and keys); their choices are kept in `settings.json` under `bindings`. `input/default_bindings.json` holds what Back to the defaults returns to, and a mod can replace it. `gear_up` and `gear_down` are used by the manual gearbox.

## Traffic vehicles

`data/traffic/vehicles.json` lists the other vehicles, moving and parked. Each entry names a model, a folder in `data/traffic` with `body.glb` and `look.json`, from which the game also takes its size and where its wheels are:

- `share`: how often it appears, a whole number; with 0 it only drives where a track asks for it by name (`busiest` in `scenery.traffic`). `mass` in kg.
- `paints`: the colours it comes in, as `rrggbb`. Without it the usual ones are taken.
- `black_bumpers`: how many of them have bumpers in plain black instead of the car's colour, from 0 to 1.
- `wide_only`: `true` keeps it off tracks with a narrow road (those with a `lane_share` in `scenery.traffic`). `parks`: `false` if it never stands at the roadside.
- `length`, `width`, `height`, `front_z`, `rear_z` override what the model says.
- `base`: the car whose springs and tyres it uses, `saloon_t4` if left out. Without a `model`, `style` picks one of the plain shapes the game can draw by itself (`saloon`, `estate`, `hatch` or `van`), on the measurements of `base`.

Such a model has the nodes `body`, `body_1` (from 22 m) and `body_2` (from 75 m, with the wheels on it and dark windows), `wheel_a` and `wheel_b`, two kinds of right-hand wheel with their simpler `_1`, and `driver`, seen only in a moving car. Its materials are `paint`, `bumper`, `glass`, `parts` and `lights`, one for all lamps: what a lamp does is in the last part of its vertex colours (see `tools/carbuilder/fleet.py`). The boats are in the same folder: `yacht`, `cruiser`, `fisher` and `freighter`, each with `body` and `body_1` in `paint` and `parts`. Copy a file or folder to the same place under `mods/` to change it.

On a track with `"plates": "european"` all cars have white plates with a blue strip, and with `"plate_arms": {"ljubljana": 3, "kranj": 1}` Slovenian ones with the arms of where they are from. How many cars there are and how fast they drive on a narrow road is in the track's `scenery.traffic`.

## Tracks

Every folder with a `track.json` in `data/tracks/` or `mods/tracks/` is on the Track screen of the main menu. Best times and ghosts are kept by the folder's name. What the game does with a track is written in its `track.json`, see "How the game treats a track" in `docs/TRACK_PIPELINE.md`. Buildings, car parks, streams and signs are in its `places.json` and `signs.png`: to change one, copy the file to `mods/tracks/<id>/` and edit it there. The streets, road paint and tunnels of Ljubljana are described under "A town: Ljubljana" in the same document; they are made by a tool and are not meant to be edited by hand. What the game works out from these files is kept in `user://cache` and worked out again when a file changes.

## Weather

`data/weather/weather.json` lists the kinds of weather in the order of the Weather setting. Copy the file to `mods/weather/weather.json` to change them or add more.

| Field | Meaning |
| --- | --- |
| `name` | shown in the settings |
| `overcast` | 0 broken cloud to 1 a closed grey sky |
| `rain` | 0 to 1, how hard it falls (streaks, thicker air, sound) |
| `snow` | 0 to 1, how hard it snows (flakes, white air); from about 0.4 on, with a strong `wind`, loose snow sweeps across the road. How much lies is a setting of its own, see `ground`. Kinds with `snow` are only offered on tracks with `snow` in their `track.json` |
| `place` | where the kind stands in the menu, instead of its place in this list. Add new kinds at the end: the player's choice is kept by the place in the list |
| `wetness` | 0 dry, 0.5 damp and shiny, 1 standing water |
| `grip` | multiplies the car's tyre grip |
| `slide_grip` | multiplies the grip kept while sliding |
| `traffic_pace` | multiplies the speed of other drivers |
| `board` | runs are ranked on a separate leaderboard, with its own ghost, for each different name |
| `changing` | true: this kind moves through the stages below during a run instead of using the numbers above |

`ground` is the Snow on the ground setting, offered on tracks with `snow`. In its `kinds`, `lies` (0 to 1) is how white the land, plants, walls and road are, `depth` how many metres of loose snow lie on the road (up to 0.15; with 0 it is a dusting that tyres wipe off), and `grip`, `slide_grip` and `traffic_pace` count instead of the weather's own where they are lower. `board` goes before the weather's. `drive` says how loose snow feels: `drag` is the share of a wheel's load with which 10 cm of untouched snow hold it back at walking pace and `drag_fast` what is added at 100 km/h, `sideways` how many times harder it is to push through it sideways, `wall` the push off the side of a rut, `packed` and `loose` the grip in a rut and on untouched snow, on top of `grip`.

`boards` gives each leaderboard the name the menus show.

`wind` sets the wind. Every kind of weather, and every stage of changing weather, has its own `wind`: the steady speed in metres a second (3 is a light breeze, 12 a strong wind, 19 a gale). In the `wind` block: `from_deg` is the compass bearing it blows from (250 is off the sea), `gust` how far gusts go above and lulls below the steady speed (0.45 = 45 %), `push_from` and `push_full` the wind speeds between which cars begin to feel it and feel all of it, `push` the strength of the sideways force (1 = the full force on a flat plate the size of the car's side), `push_limit` the hardest shove allowed in m/s² and `push_ahead` how far in front of the car's middle it acts (more turns the nose downwind more). Set `push` to 0 for wind that moves only plants, rain and sea.

`lightning`: strikes come only while `rain` is at least `from_rain`, one every `every` [shortest, longest] seconds, between `nearest` and `farthest` metres away (the thunder arrives after distance / 343 seconds), `bolt_share` of them with a visible bolt. `brightness` below 1 dims the flashes.

`road` says how the road answers weather that changes: `wet_by_rain` (how wet steady rain of each strength leaves it), `wet_seconds` and `puddle_seconds` (how long a dry road takes to soak and puddles to fill in heavy rain), `dry_seconds` and `puddle_dry_seconds` (how long a soaked road and full puddles take to dry), and `grip`, `slide_grip` and `traffic_pace` as lists of `[wetness, value]`.

`changing` is the sequence for the changing kind:

| Field | Meaning |
| --- | --- |
| `seed` | the same seed always gives the same weather on a track; change it for another sequence |
| `start` | the stage a run begins in, as `{stage: weight}` |
| `stages` | one entry per stage, see below |

| Stage field | Meaning |
| --- | --- |
| `overcast`, `rain` | the sky this stage moves to |
| `turn` | seconds the change from the stage before takes |
| `seconds` | `[shortest, longest]` time the stage lasts, the turn included |
| `say` | words shown to the driver as the stage begins |
| `next` | the stages that can follow, as `{stage: weight}` |
