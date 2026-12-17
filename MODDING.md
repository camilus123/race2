# Modding

No recompiling is needed. The game reads its data as plain files and checks a `mods` folder first.

## How overrides work

Every data file has a path relative to `data/`, for example `cars/saloon_t4/car.json`.
If a file with the same relative path exists in the `mods` folder, the game loads that one instead.

- Running from the project: `mods/` in the project folder.
- Packaged build: `mods/` next to the game's `.exe`.

Example: to retune the car, copy `data/cars/saloon_t4/car.json` to `mods/cars/saloon_t4/car.json`, edit it and restart the game.

## What you can change today (milestone 1)

| File | Contents |
|---|---|
| `cars/<id>/car.json` | Mass, centre of mass, wheels, suspension, tyre grip and slide behaviour, engine torque curve, gear ratios, shift points, drive split, brakes, steering, aero, default paint |
| `tracks/<id>/` | A whole track package (see `docs/TRACK_PIPELINE.md` for the format and the build tool) |
| `cameras/default.json` | Camera modes: distance, height, stiffness, FOV and FOV kick |
| `input/default_bindings.json` | Key and pad bindings, deadzones, steering curve, rumble strength |

Units are SI: metres, kilograms, newtons, N/m for springs, N·s/m for dampers, rpm, degrees where the name ends in `_deg`. The car's origin is on the ground under its centre, forward is -Z, up is +Y.

## Coming in later milestones

These are planned and will be documented here when they work:

- Car models and textures as glTF (`.glb`) and PNG inside the car's folder.
- Adding new cars and tracks as new folders, picked up automatically.
