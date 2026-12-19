# race2

An original PC arcade time-trial racer on a real-data coastal road. Built with Godot 4.7 (Forward+ renderer, Jolt physics). Windows 11, gamepad first, ultrawide friendly.

Status: **Milestone 4** (graphics pass: textured terrain and road, day and night sky, new sea, plants, guard rails, new car model, quality presets and speed blur, on top of the milestone 3 time trial). See [CHANGELOG.md](CHANGELOG.md).

## Run

1. Download **Godot 4.7.1 stable, Windows 64-bit (standard, not .NET)** from <https://godotengine.org/download/windows/> and unzip it anywhere.
   On the dev machine it lives in `.tools\godot\` (not committed).
2. From the project folder:

```powershell
.\.tools\godot\Godot_v4.7.1-stable_win64.exe --path .
```

To open the project in the editor, add `--editor`. The game opens on the main menu. Add `-- --free` to drive the track without a race, `-- --free --at=13000` to start 13 km along the road, or `-- --track=test` for the flat test plane.

The terrain files are stored with Git LFS, so run `git lfs install` once before cloning.

## Controls

| Action | Gamepad | Keyboard |
|---|---|---|
| Steer | Left stick | A / D or arrows |
| Throttle | RT | W |
| Brake / reverse | LT | S |
| Handbrake | A | Space |
| Look back | B | B |
| Change camera | Y | C |
| Pause | Start | Esc |
| Restart | Back | R |
| Back to road | X | T |
| Toggle fullscreen | | F11 |

Menus work with the stick or D-pad, A to confirm and B to go back, or with the arrow keys, Enter and Esc. F12 saves a screenshot to `screenshots\`.

Settings, best times and ghosts are saved in `%APPDATA%\Godot\app_userdata\Race2` (`settings.json`, `scores.json`, `ghosts\`). Best times are kept as a top ten per track and car.

## Test

A scripted drive checks acceleration, top speed, braking, reverse, cornering, handbrake slides, cameras and bindings:

```powershell
.\.tools\godot\Godot_v4.7.1-stable_win64_console.exe --headless --path . --fixed-fps 120 -- --autotest
```

The automatic driver runs a whole time trial and checks the countdown, clock, splits, leaderboard and ghost (it uses a separate test save folder):

```powershell
.\.tools\godot\Godot_v4.7.1-stable_win64_console.exe --headless --path . --fixed-fps 120 -- --drive-test
```

Crashes into a parked car and an oncoming car are checked for sane results (both cars pushed, speed lost, nothing thrown into the air):

```powershell
.\.tools\godot\Godot_v4.7.1-stable_win64_console.exe --headless --path . --fixed-fps 120 -- --crash-test
.\.tools\godot\Godot_v4.7.1-stable_win64_console.exe --headless --path . --fixed-fps 120 -- --knock-test
```

Traffic is checked for going round a car parked in its lane and for stopping at a fully blocked road, and the menus for working from a gamepad alone (this one opens a window):

```powershell
.\.tools\godot\Godot_v4.7.1-stable_win64_console.exe --headless --path . --fixed-fps 120 -- --traffic-test --traffic-near
```

```powershell
.\.tools\godot\Godot_v4.7.1-stable_win64_console.exe --path . -- --menu-pad-test
# braking and cornering in every kind of weather
.\.tools\godot\Godot_v4.7.1-stable_win64_console.exe --headless --path . --fixed-fps 120 -- --weather-test
# how long each start-up step takes (add --no-cache to rebuild the cached ground)
.\.tools\godot\Godot_v4.7.1-stable_win64_console.exe --path . --quit-after 4 -- --timing
```

## Building tracks

See [docs/TRACK_PIPELINE.md](docs/TRACK_PIPELINE.md).

## Layout

| Path | What |
|---|---|
| `data/cars/<id>/car.json` | One car per folder: every physics number |
| `data/tracks/<id>/` | One track per folder, built by `tools/trackbuilder` |
| `data/cameras/default.json` | Camera modes |
| `data/input/default_bindings.json` | Bindings, deadzones, steering sensitivity |
| `mods/` | Drop-in overrides, see [MODDING.md](MODDING.md) |
| `scripts/` | Game code (GDScript) |
| `tests/` | Automated smoke test |

## License

Code: GPL-3.0 (see [LICENSE](LICENSE)). Data and assets keep their own licenses, listed in [CREDITS.md](CREDITS.md).
