# race2

An original PC arcade time-trial racer on a real-data coastal road. Built with Concept Engine, an unofficial build of Godot 4.8 RC 2 with AMD FSR 4 (Forward+ renderer, Vulkan, Jolt physics). Windows 11, gamepad first, ultrawide friendly.

Status: **Milestone 5** (sound and polish: engine, turbo, tyres, crashes, traffic, rain, wind, thunder, sea and birds, menu and race sounds; buttons and keys that can be changed in the game; a manual gearbox; an on-screen keyboard for the pad; a moon; a packaged Windows build; on top of the milestone 4 graphics and weather). See [CHANGELOG.md](CHANGELOG.md).

## Run

1. Get the engine: `python tools\engine\get_engine.py`. It downloads [Concept Engine](https://github.com/GravyDigital/concept-engine) `65cffc2` (the exact build this game was tested with), checks both files against the SHA-256 sums written in the script and unpacks them into `.tools\concept-engine\` (not committed). It is one developer's unofficial build of Godot, not an official release.
2. From the project folder:

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.exe --path .
```

To open the project in the editor, add `--editor`. The game opens on the main menu. Add `-- --free` to drive the track without a race, `-- --free --at=13000` to start 13 km along the road, or `-- --track=test` for the flat test plane.

There are two tracks: Cormorant Coast, 20 km of wide coast road, and Vršič Pass, 15 km of narrow mountain road over the pass in Slovenia, with 46 numbered hairpins, some of them cobbled. Track in the main menu changes between them and shows where each one's map comes from; the choice is remembered. `-- --track=vrsic` or `-- --track=cormorant_coast` picks one for that start only.

There are eight cars, from a gentle family saloon to an electric car of over 2000 horsepower. Car in the main menu goes through them: the one under the focus stands behind the menu, with its class, power, weight, driven wheels, 0-100 km/h, top speed and your best time in it on the track and weather that are set. A chooses it, B leaves everything as it was. The figures are those of the car in this game, measured on a flat dry road, not a real car's. The choice is remembered, and so is a colour for each car, picked under Car colour. Best times and ghosts are kept apart for each track, car and kind of weather. The names and the cars are made up.

Race against others in the main menu starts a race over the whole track against one to seven computer drivers. They sit in the same cars that you can choose, picked so that they are about as quick on that track as yours, with the same engine, tyres and weight: how good they are (easy, normal, hard, very hard) only sets how much of the grip they dare to use. You start at the back of the grid. The list at the top left shows the order and the gaps in seconds, the small map where the others are. Traffic, weather and snow are as in the settings. With Keep the field together those far ahead of you ease off a little and those far behind try harder. Races do not count for the best times.

On Vršič legs of the road lie above each other, and dropping down the slope to a leg further on does not count: the clock runs on, but progress starts again only where you left the road, or at most 25 m further. Go back, or press X or T.

The terrain, texture and sound files are stored with Git LFS, so run `git lfs install` once before cloning.

## Controls

| Action | Gamepad | Keyboard |
|---|---|---|
| Steer | Left stick | A / D or arrows |
| Throttle | RT | W |
| Brake / reverse | LT | S |
| Handbrake | A | Space |
| Gear up / down (manual gearbox) | RB / LB | E / Q |
| Look back | B | B |
| Change camera | Y | C |
| Pause | Start | Esc |
| Restart | Back | R |
| Back to road | X | T |
| Toggle fullscreen | | F11 |

Every one of these can be put on another button or key under Settings, Controls, Buttons and keys. Press the button or key you want; if something else had it, the two swap. The gearbox is automatic unless Settings, Controls, Gearbox is set to Manual: then the car holds its gear until you change, refuses a change down that would over-rev the engine, and reverse is one below first at a standstill.

Menus work with the stick or D-pad, A to confirm and B to go back, or with the arrow keys, Enter and Esc. F12 saves a screenshot to `screenshots\`.

A name can be typed from the pad: the Keyboard button next to a name field opens an on-screen keyboard (A types, X deletes, Y is a space, Start is Done).

Sound has a volume for the whole game and one each for the engine, effects (tyres, crashes, traffic, splashes), weather and surroundings, and the menu and race sounds, under Settings, Audio. There is no music.

Settings, Game, "Giant CAT beside the track" puts a tabby a little bigger than an elephant beside each track: 500 m after the start on Cormorant Coast, in the meadow of a hairpin at 5.5 km on Vršič, on the grass at 10.3 km in Ljubljana. It strolls about there, stops to look round or sits down for a while, and keeps off the road. It is off to begin with, and while it is off nothing of it is loaded or drawn.

Settings, best times and ghosts are saved in `%APPDATA%\Godot\app_userdata\Race2` (`settings.json`, `scores.json`, `ghosts\`). Best times are kept as a top ten per track and car, with separate boards and ghosts for a dry road, a wet road, falling snow on a bare road, each amount of snow on the ground and changing weather, and for each of these another for runs in which the Wind setting pushes the car harder than the weather itself does.

## Upscaling

Settings, Display, Upscaler picks FSR 4, FSR 2.2 or none, and Resolution scale the resolution it starts from. The line below them says what really runs.

- **FSR 4** needs a graphics card and driver that AMD's library supports, Vulkan, and AMD's two files next to the engine or the game (`amd_fidelityfx_loader_vk.dll` and `amd_fidelityfx_upscaler_vk.dll`). It also runs at 100 %, where it only smooths edges. It replaces MSAA, so the MSAA choice (Settings, Graphics) is greyed out while it runs.
- Where FSR 4 cannot run it cannot be picked, and FSR 2.2 is used below 100 %.
- **FSR 2.2** works on any card and together with MSAA. At 100 % it does nothing.

The project also still runs in official Godot 4.7.1, without FSR 4.

## Packaged game

```powershell
python tools\package\package_windows.py
```

makes `build\race2-fsr4\` (and `build\race2-fsr4-windows.zip`): `race2.exe` and `race2.pck` with the program, and next to them the whole `data\` folder as plain files (json, heightmaps, textures, sounds) and an empty `mods\`. It uses the release template from `get_engine.py` and puts AMD's two FSR files next to `race2.exe`. The first start of a new build takes about 40 to 45 seconds, most of it with nothing new on the screen, while the graphics driver prepares the shaders; later ones take about 5.

## Test

A scripted drive checks acceleration, top speed, braking, reverse, cornering, handbrake slides, cameras and bindings:

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --autotest
```

Every car is measured against the real one it was drawn after (acceleration, top speed and braking within a tenth) and for how it behaves at its limit: running wide on the throttle, tucking in or swinging its tail when the throttle shuts, being caught with a pad, turbo lag, a slide held on the throttle. It also lifts off in tight and fast bends, dry and in heavy rain, with a driver who does nothing or answers 0.17, 0.3 or 0.5 s late with all the stick, pulls away at full throttle with the wheels turned a little, and backs up in a straight line (`--only=lift`, `--only=away` or `--only=back` for one of the three, `--try=overrun_slip:0.4,slide_damping:4000` for other values):

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --handling-test --car=falkner_turbo
```

At 412 km/h the ground, the camera and collisions have to keep up. This leads a car along the whole road at that speed, in real time (three minutes), and then lets it hit a parked and an oncoming car and leave the road on both sides (`--only=hits` leaves out the drive along the road):

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --max-fps 120 -- --fast-test --car=velebit_burja
```

The automatic driver runs a whole time trial and checks the countdown, clock, splits, leaderboard and ghost (it uses a separate test save folder):

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --drive-test
```

Sound, the manual gearbox, changing buttons and keys and the on-screen keyboard: every sound file is there and loops if it should, the engine layers keep one loudness across the revs, the turbo spins up and lets go once on lifting off, tyres sing on a dry road and hardly on a soaked one, rain and wind sounds grow with the weather, thunder is a crack close by and a rumble far off, the volume settings each move their own part, and so on:

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --sound-test
```

Every test that needs a road takes `--track=vrsic` too. Two more tests: places on stacked hairpins are told from the legs above and below, and going down the slope between two legs is not progress; and the track is changed in the menu with a gamepad and changed back, twice:

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --leg-test --track=vrsic
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --track-switch-test
```

The mirror in the puddles is followed along the whole road at walking pace: it must turn and move evenly, or what is mirrored jumps about, and lie as the road does:

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --mirror-test --track=vrsic
```

This one walks the whole of either track: every piece of ground shows one of its two meshes, never none; no tree stands on the road; and on Vršič the ground beside the road is where it is seen, no point of it stands up like a tooth on either side of the 15 km, every tree near the road stands in the ground on its downhill side too, the ground or a wall meets the road's edge everywhere and no car fits across the inside of a hairpin:

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --terrain-test --track=vrsic
```

On Ljubljana two more look after what stands in the streets: `--things-test` drives the car into one of every kind, `--things-check` looks whether everything near the road stands on the ground, off the road and outside the houses. `--no-things` leaves it all out.

All of these run with `--track=ljubljana` too. `--street-shots=<list.json>` takes many pictures along a road from one start, see `tests/street_shots.gd`.

The upscaler setting, what takes FSR 4's place where it cannot run, and MSAA being off exactly while FSR 4 runs. Without a window FSR 4 cannot start, so leave out `--headless` to check FSR 4 itself, or put `--offscreen` in its place to do that without a visible window:

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --upscaler-test
```

No test can say whether a sound is pleasant. That is for ears. To listen to the engine outside the game, or to measure it, this records first gear against the rev limiter, top speed and a run up through the gears to WAV files, in real time, with no window and nothing from the speakers. It also checks that the engine layers keep in step:

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --display-driver headless --audio-driver WASAPI --path . --max-fps 120 -- --sound-record=C:/temp/engine
```

The sounds of a track that asks for its own (`sounds` in its `track.json`) are recorded the same way, to one WAV file for each place: the forest by day and night, a stream, a meadow with cows, the pass by day, at night and in a storm, and the tyres on cobbles and on asphalt. It checks that they differ as they should, such as the night being quieter and the storm louder:

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --display-driver headless --audio-driver WASAPI --path . --max-fps 120 -- --track=vrsic --place-record=C:/temp/vrsic
```

`--ride-record` works on every track and without a sound card: the mixer runs in step with the frames of a (black) film. It records the place by day, at night, in rain and snow, the car in the street and, where there are any, each tunnel with the car and with the rain, a church bell and a train, and checks their loudness against each other:

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --offscreen --audio-driver Dummy --write-movie C:/temp/black.avi --fixed-fps 60 --path . -- --track=ljubljana --ride-record=C:/temp/ljubljana
```

The cars' models are checked for their size against the real thing, stray points, lamps and plates in their places, wheels free in their arches, dents that go in and come out again, and nothing from inside coming through the metal after knocks in either side (`--of=saloon,city` looks at some of them only):

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --car-test
```

Crashes into a parked car and an oncoming car are checked for sane results (both cars pushed, speed lost, nothing thrown into the air), and the bits thrown off on the steepest stretch must come to lie on the ground, as must those dropped along the edges of the road; the chase camera must see the car from the same angle up and down hill as on the level:

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --crash-test
# each kind of traffic car struck from all sides at four speeds: none may be thrown into the air (8 minutes); --tell lists every blow
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --crash-test --hits
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --knock-test
```

Run the crash, knock and traffic tests on both tracks, with and without `--track=vrsic`: some faults show on only one of them. Traffic cars that end up inside each other were found only on the coast, bits of wreck hanging in the air only on Vršič.

With `--track=ljubljana` the traffic test is a different one (`tests/lane_traffic_test.gd`): the whole drive among busy traffic, passes at 200 km/h, the player and wrecks standing in every kind of place, how long queues get and whether cars vanish in view. It is long; `--part=long,fast,stand,wreck,queue,ends,merge,lights` and `--place=3-6` run parts of it side by side. `--part=lights` checks the traffic lights: no two greens against each other over the whole cycle, every light of the drive in all its colours near the player, nobody through on red, nobody standing in a junction, a way past the lines for the player, at each traffic setting (`--setting=2 --from=8000 --to=11000`: only that much). `--seed=7` throws the dice differently, `--part=ground` looks whether the ground is where the lanes are and whether anything stands in them. `--part=sides` lists what stands close beside the lanes, `--part=cost` times a step of the traffic (`--tell`: by its parts), `--part=count` tells how many of which kind are within 300 m. In the benchmark `--bench-who` times every node, to find who takes time that no label covers.

On Vršič the knock test picks posts, signs and a house that a car can get at, and drives into the steepest banks too. It checks that every parked car has its wheels on the ground. It also checks the puddle splashes, on both tracks: a wheel in standing water throws a splash, a wheel on the wet road beside it does not, nothing does on a dry day, and the pull of the water on the car is zero when dry and never more than the `drag` set under `splash` in `data/weather/weather.json` (where the splash's size, reach and loudness are set too).

Traffic is checked for keeping apart from walls, rails, trees and, on a narrow road, from cars it meets, for going round a car parked in its lane, for stopping at a fully blocked road and for throwing up water from puddles in heavy rain but not on a dry day, and on a track with hairpins for never touching a player who stands in one, at some ninety places in both lanes (`--hairpin=5176,1301` looks at places of your choice only and says what every car does), for making room when "back to road" puts the player where another car is, and the menus for working from a gamepad alone (this one opens a window):

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --traffic-test --traffic-near
```

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --path . -- --menu-pad-test
# braking and cornering in every kind of weather; wind: no push in a breeze, a limited one in a gale, the same gusts every run; lightning: near and far in heavy rain, only far off in ordinary rain, the same storm every run, thunder late by the distance, flashes can be switched off; changing weather: no jumps in grip, same weather on a restart, its own leaderboard and ghost; snow: falling alone it wets the road; lying, longer stops than in heavy rain, a leaderboard for each amount, all gone afterwards
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --weather-test
# snow on the road: ruts only where wheels went, still there on coming back, new snow at a new start; deep snow holds the car back, its own ruts less; the sides of a rut lead the wheel; nothing of it without snow
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --snow-test --track=vrsic
# the giant CAT: the switch brings it in and takes it away, its paws are on the ground, a car thrown at it from all round does not get through, also when it sits; and 40 minutes of walking: on free ground, off the road, no paw slips
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 -- --cat-test --track=vrsic
# how long each start-up step takes (add --no-cache to work out again what is kept in user://cache: the ground, road distances and what stands around the start, and on Vršič trees and walls)
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --path . --quit-after 4 -- --timing
```

A race against computer drivers, with one of them in your car too: whether all get to the finish, stay on the road, get stuck or have to be put back (`--rivals=`, `--rival-skill=<0-3>`, `--race-to=<metres>`, `--with-traffic`, `--tell` for every jam and knock):

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 120 --quit-after 250000 -- --race-test --track=vrsic
```

The choice of car: with gamepad, keyboard and mouse, colours, times and ghosts on both tracks in every order, a save from before there was a choice, and cars from the mods folder, good and broken. Drawn (`--path . --` without `--headless --fixed-fps 60`) it also prints how long each change takes and checks that every view of the world smooths its edges alike; `--only-pick` stops after that. `--drive-test --through-cars` turns the car into all the others and back before it drives.

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --headless --path . --fixed-fps 60 -- --car-choice-test
```

Weather from the command line (after `--`): `--weather=<0-7>` picks clear, overcast, rain, heavy rain, changing, light snowfall, snowstorm or heavy snowfall (the ids from `data/weather/weather.json` work too, as in `--weather=changing`). `--snow=<0-3>` picks how much snow lies on the ground, none, thin, medium or deep, on a track that has snow. `--wind=<percent>` sets the Wind setting for that start (0 = no wind at all, 100 = as the weather has it, 300 = the strongest there is, in any weather, a clear sky included; the setting is under Settings, Game). For changing weather, `--weather-speed=<x>` runs its clock x times as fast, `--weather-at=<seconds>` holds it at that moment of its sequence and `--weather-seed=<n>` gives a different sequence. `--no-flash` switches the lightning flashes off (thunder stays), `--strike=<seconds>` holds a stroke of lightning lit ahead of the camera for pictures.

Frame-rate benchmark, in a window: the automatic driver runs for the given number of seconds and the average, the worst 1 % of frames, the graphics card's time per frame, the cost of the puddle mirror and any hitches are printed.

```powershell
.\.tools\concept-engine\editor\godot.windows.editor.x86_64.console.exe --path . -- --drive-test --bench=30 --quality=3 --weather=3 --time=23 --with-traffic --traffic-amount=2
```

It also says what the slowest hundredth of the frames spent their time on. `--bench-hide=<class or name>,...` leaves out parts of the scene, such as `City` or `StreetThings`, to see what they cost; `--bench-from=<metres>` starts there.

`--quality=<0-3>` forces a preset (3 is Ultra), `--time=<hours>` the time of day, `--no-mirror` and `--no-reflect` switch the puddle mirror and the wet-road reflections off, `--upscaler=<off|fsr2|fsr4>` picks the upscaler, `--clouds=<0-1>` picks flat or volumetric clouds, `--scale=<0.5-1>` sets the render scale.

`--car=<id>` starts with that car from `data/cars/` or `mods/cars/`, without changing which one is remembered. `--windowed` keeps the game out of full screen for that start, so that pictures get the size given with `--resolution`. `--car-shots=<folder>` takes pictures of the car from around it and quits; `--shots=` says from where (see `tests/car_shots.gd`), `--brake`, `--blink` and `--dents` show it that way.

Pictures: `--screenshot=<png>` saves a frame after 3 s and quits; `--shot-after=<seconds>` waits longer, `--parked` keeps the car standing, `--camera=<0-2>` takes it through the chase close, chase far or bumper camera and `--look-back` looks behind, `--view=<right>,<up>,<back>,<yaw>[,<pitch>]` places the camera (pitch in degrees, positive looks up). `--burst=<n>` saves n frames one straight after the other as `<name>_0.png` and so on, to see how things move from frame to frame, and `--shift=<right>,<back>[,<turn degrees>]` (with `--at`) puts the car down off the road, on the ground there. `--speed=<km/h>` holds the car at that speed along the road for the picture, and `--ride` makes the camera of `--view` travel with the car. When the picture is taken a line starting `SPLASH` says how deep the wheels are in standing water (0 to 1) and how many particles of water have been thrown up so far.

## Building tracks

See [docs/TRACK_PIPELINE.md](docs/TRACK_PIPELINE.md).

## Layout

| Path | What |
|---|---|
| `data/cars/<id>/` | One car per folder: `car.json` has every physics number, `body.glb` and `look.json` are its model |
| `data/tracks/<id>/` | One track per folder, built by `tools/trackbuilder` |
| `data/cameras/default.json` | Camera modes |
| `data/input/default_bindings.json` | Bindings, deadzones, steering sensitivity |
| `data/sounds/` | Every sound, as 16-bit WAV, made by `tools/soundbuilder/build_sounds.py`; `engines/` has the other cars' engines |
| `mods/` | Drop-in overrides, see [MODDING.md](MODDING.md) |
| `scripts/` | Game code (GDScript) |
| `tests/` | Automated tests |
| `tools/soundbuilder/` | Makes the sounds (Python with numpy and scipy): `python tools/soundbuilder/build_sounds.py [car engines rain wind thunder splash place mountain city ui]` |
| `tools/carbuilder/` | Makes the cars' models (Python in Blender), see its [README](tools/carbuilder/README.md) |
| `tools/signbuilder/` | Draws a track's road signs: `python tools/signbuilder/build_signs.py data/tracks/<id>` |
| `tools/catbuilder/` | Makes the giant CAT (Python with numpy, scipy and numba): `python tools/catbuilder/build.py` writes `data/cat/cat.bin`, `python tools/catbuilder/preview.py <folder> [ref face side close]` draws it without the game |
| `tools/package/` | Makes the packaged Windows game |

## License

Code: GPL-3.0 (see [LICENSE](LICENSE)). Data and assets keep their own licenses, listed in [CREDITS.md](CREDITS.md).
