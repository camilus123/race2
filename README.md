# race2

An original PC arcade time-trial racer on a real-data coastal road. Built with Godot 4.7 (Forward+ renderer, Jolt physics). Windows 11, gamepad first, ultrawide friendly.

Status: **Milestone 2** (a 20 km real-data coastal road, drivable end to end). See [CHANGELOG.md](CHANGELOG.md).

## Run

1. Download **Godot 4.7.1 stable, Windows 64-bit (standard, not .NET)** from <https://godotengine.org/download/windows/> and unzip it anywhere.
   On the dev machine it lives in `.tools\godot\` (not committed).
2. From the project folder:

```powershell
.\.tools\godot\Godot_v4.7.1-stable_win64.exe --path .
```

To open the project in the editor, add `--editor`. The game starts on the track. Add `-- --track=test` for the flat test plane, or `-- --at=13000` to start 13 km along the road.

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

While paused, Q (or X on the pad) quits.

## Test

A scripted drive checks acceleration, top speed, braking, reverse, cornering, handbrake slides, cameras and bindings:

```powershell
.\.tools\godot\Godot_v4.7.1-stable_win64_console.exe --headless --path . --fixed-fps 120 -- --autotest
```

The automatic driver runs the whole track and fails if it leaves the road:

```powershell
.\.tools\godot\Godot_v4.7.1-stable_win64_console.exe --headless --path . --fixed-fps 120 -- --drive-test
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
