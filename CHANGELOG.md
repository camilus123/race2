# Changelog

## m1 (2026-12-17): car on a test plane

- Godot 4.7.1 project, Forward+ renderer, Jolt physics at 120 Hz with physics interpolation.
- Data-driven car (`data/cars/saloon_t4/car.json`): four raycast wheels with springs and dampers, grip-limited tyres that slide, engine torque curve, 5-speed automatic with reverse, four-wheel drive split, brakes with bias, handbrake, drag and downforce.
- Gamepad and keyboard input built from a JSON bindings file, with stick deadzone, steering curve and keyboard steering smoothing. Rumble on tyre slip and landings.
- Three cameras (chase close, chase far, bumper) with speed-sensitive FOV and lag, plus look back.
- Test plane with ramps, bumps, a banked slab, loose cones and a wall. Golden-hour sun and sky.
- Debug HUD (speed, gear, rpm, camera, fps), pause, restart.
- Mod override folder and headless automated smoke test.
- Placeholder box car model. The real model comes with the graphics milestone.

## m1.1 (2026-12-17): feedback tune

- Easier handling: more rear grip than front, stronger yaw stability, gentler slide grip loss, slower and less sharp steering, softer mid-range torque, even front/rear drive split.
- Much stronger rumble using both motors for slides and landings.

