# Car builder

Makes the cars' models from nothing but Python: `data/cars/<id>/body.glb` and, beside it, `look.json` (where the lamps, plates, wheels and exhausts are). Needs Blender 5.x, only for its Python, its ray casting and its test pictures; no add-ons, no downloaded models.

```
blender -b --factory-startup --python tools/carbuilder/build.py -- saloon_t4 halden_rs
```

About five minutes a car, most of it for the near model. `--quick` leaves out the shading and the two distance versions (about 90 s), `--out=<folder>` writes there instead of into `data/`.

```
blender -b --factory-startup --python tools/carbuilder/render.py -- <file.glb> <out.png> <view> [options]
```

A picture of a model. Views are named (`front side rear f34 r34 top low`), given as numbers, or taken from a camera solved from a photograph (`@<file.json>:<name>`). `--zebra` puts stripes round the car: where the stripes break or wobble, the surface does. `--level=1` and `--level=2` show the distance versions, `--up` lamps that fold away in their raised position. Faces seen from behind are magenta: in the game they are holes.

## How a body is made

1. **A solid as a formula.** `F(P)` gives, for points `P` (x right, y up, z back, metres, origin on the ground under the middle of the car), about how far each is outside the body; inside it is negative. The formula is put together from smooth curves along the car (`spline`: width, belt line, bonnet and roof heights) and joined with `smax` (both, with a rounding radius) and `smin` (either). The curves decide the car's look; the radii decide how its edges catch the light.
2. **A mesh of it.** `Shell(F, lo, hi, ...)` finds the surface, then splits triangles until they follow it. `shade` also splits them where the shading halfway along an edge would be wrong: reflections show that long before the outline does. `guides` lay edges along creases.
3. **Outlines cut in.** `cut`, `trace`, `strip` and `gap` cut windows, lamps, grilles, trims and shut lines exactly along outlines drawn in a front or side view. `part` takes a labelled region out as a piece of its own, pushed in or out; `rim` closes the step; `raised` does a trim strip in one go; `drop` throws away what is inside another solid.
4. **Bumpers and wings.** Their outlines have tight bends that run across the whole car, which a grid cuts into steps. `smooth_sheet` (bumpers) lays its rows of points along the bends, and `loft` (wings) runs one section along a path. Use these, not `Shell`, for anything long and narrow.
5. **Parts put on.** `parts.py` has tyres, eight kinds of wheel, discs, calipers, wheel wells, lamp bowls, seats, dashboard, steering wheel, wipers, plates, tailpipes, handles, aerial and underside. `coach.py` has the steps every body goes through.
6. **Thinning, shading, writing.** `build.py` takes out points a flat surface can do without, works out how much sky every corner sees and writes it into the vertex colours.

Normals always come from the formula, never from the triangles. That is what keeps highlights smooth across cuts.

## What stops a build

- **A cut that removed nothing.** `cut` raises an error if nothing lies inside the outline, and with `count=n` if it finds more or fewer than `n` separate patches. An outline narrower than `fine` slips between the points: the wheel's slots and small lamps vanished from the simpler versions that way. Give `count` for everything that comes in pairs or rows, and a `fine` of at most the outline's smaller side.
- **A lost lamp.** Every kind of lamp of the near version has to be in the other two as well, on the same side and end of the car, with at least three tenths of its area. `--car-test` checks the finished file the same way.

`turned wrong` in the output counts triangles that face against their own corners. A few dozen under the car do no harm. Hundreds in `cloth` or `paint` mean a shape thinner than two cells of its first grid: make `cell` smaller.

## Adding a car

1. `cars/<id>.py`, beginning from the one most like it. It has `build(d)` for `d` = 0 near, 1 middle, 2 far, and returns the pieces of `body`, `wheel_f`, `wheel_r`, `hub_f`, `hub_r` (wheels at the origin, for the right-hand side; the game mirrors them) and the facts for `look.json`.
2. The near model may have about 120,000 triangles with its wheels. The two first cars use 50,000 to 60,000 for the painted panels, 40,000 for everything black, inside or underneath, and 5,500 for a wheel. Save where nobody looks, not on the panels.
3. Get the proportions right first, with `--quick` and `render.py`, before any cut. A camera solved from a photograph lets you lay the two over each other.
4. Facts: `real` (length, width without mirrors, height, wheelbase of the real car; the test holds the model to within 2 cm of them), `wheels`, `headlights` (x, y, z of the right-hand beam), `plate_front` and `plate_rear` (x, y, z, lean in degrees), `plate_size`, `plate_size_front` (if it is not the same), `exhausts`, `fog_colour`, `nose`, `tail`, `half_width`, `half_width_mirrors`, `height`. Only where they apply: `radius_rear` in `wheels` (rear wheels of another size; `car.json` needs it too), `plain_lamps` (modern lamps without prisms), `dark_roof` (the roof is not painted, so the test takes its height from the dark parts), `popup` (see below).
5. `data/cars/<id>/car.json` holds the driving. Its `wheels` and the model's have to agree.
6. Check: `--car-test` (headless) for every car with a model, then look at it in the game's light with `--car-shots=<folder> --car=<id>` (see `tests/car_shots.gd`; `--brake`, `--blink`, `--dents`).

## The other vehicles

Traffic, parked cars and boats are in `others/`, built the same way: `build.py -- saloon van yacht` writes `data/traffic/<name>/`. They take from half a minute (a boat) to six minutes (the camper).

- `fleet.py` has the steps every road vehicle goes through (`Coach`: body, windows, lamps, bumpers, plates, wheels, inside, driver) and `boats.py` those of a boat (`Boat`: hull, house, poles, rails, sails). A new one is one file in `others/`, beginning from the one most like it, and one line in `data/traffic/vehicles.json`.
- They cost much less than a player's car, because twenty can be in view. All lamps are one material and everything black, grey or inside is another, so a near one is five draw calls and its wheels, a far one is three or four. Limits, which `--car-test` checks: 42,000, 22,000 and 8,000 triangles for the body near, from 22 m and from 75 m, and 9,000 for four wheels. The shadow always comes from the far version, slimmed by 3 cm so that it does not fall on the near one.
- `LEVELS` in a vehicle's file says which versions it has; boats have two.
- What went wrong here: a far version with a coarse grid has a ragged lower edge, so it gets a level dark sill. Slots and grilles that are cut in come out as saw teeth, so the far one has them laid on. Its windows are dark and closed, with no inside. A bumper made of a bent pipe is a `bar` along a path; cut out of a grid it had steps. A bulwark thinner than the grid is torn: give the hull a flat deck and lay a rail on it. A plate and its frame must be plain `box`es of the usual size, for the game finds their corners by that and moves them in one piece when the car is dented.

## Lamps that fold away

They are a node of their own, `popup`, with `popup_1` and `popup_2`. Model them shut and flush with the bonnet, and leave a dark well under them in the body, in all three versions. The fact `popup` is `[hinge_y, hinge_z, degrees]`; positive degrees lift the front edge. The game turns them up while the headlights are on, takes the beams from the raised lamps, and does the same with the ghost and with dents. `headlights` is therefore the place of the raised lamp.

## Materials

The game replaces these by its own, by name: `paint`, `glass`, `lens` (clear covers), `lamp` (headlight bowls), `fog`, `tail` (tail and brake), `reverse`, `amber_l`, `amber_r`, `plate_f`, `plate_r`. Everything else becomes one surface, `parts`: its colours are in the vertices, and how rough and how metallic they are in a tiny texture (`look.py`). A new kind of plastic or cloth is one line in `look.PARTS` and costs no draw call.

The shaders are `shaders/car_*.gdshader`. Two things in them are there for a reason:

- **The sky has no ground.** Below the horizon the sky's reflection goes on in bright haze. A clear coat mirrors nearly everything at a flat angle, so the flank of a red car turned white, wheels looked chalky and gaps lit up. `open_sky()` in `car.gdshaderinc` darkens what is mirrored from below the skyline. Every shiny material of a car needs it.
- **The sun is thousands of times brighter than the sky.** Anything smooth that faces it burns out and glows. Lamp bowls are therefore rougher than real ones, rubber and grained trim have only a quarter of the usual gloss, and the glass takes no glint from the sun at all.
- **The sky's picture is small** (256 pixels a side). A flat, perfectly smooth pane shows its squares, so glass is a little rough. The curved paint does not need that.
- **Silver is another kind of paint.** Greys that are neither nearly black nor nearly white get metal in the colour (`_flakes` in `car_visual.gd`), so they are brighter towards the sky. Only some: with much metal, bumpers and lower sides mirrored the road and looked like another paint. All other colours are solid. A new car needs to do nothing for it.
- **Coloured lenses are neither metallic nor smooth.** When they were, prisms leaning towards the sun shone as if the lamp were on.
- **Lamps have depth without geometry.** Tail lamps and indicators are one flat piece each; the shader draws prisms, a bowl and a bulb behind the lens, which shift as one walks past, and fades the prisms out before they get finer than the picture. Give each chamber of a lamp to `parts.chamber(piece, x, y, half_width, half_height, clear)`; it writes what the shader needs. Headlamps are real bowls (`bowl`, `round_lamp`) behind a `lens`.

## Things that went wrong before

- The first Halden had the right length and height and still looked wrong. What gave it away beside a photograph from the same camera: the roof too domed, window frames twice as thick, the rear side window without its kink, the nose drooping, edges too round. Lay the two over each other from the front and from the rear before any detail.
- A part of the formula without an end goes on for ever: the foot of a mirror ran through the whole cabin as a red bar. Limit every part in all three directions.
- The sides of a gap in paint light up as a bright line on one side, even in dark paint, because its lacquer still shines. `gap` makes them black.
- After cuts, `tidy` takes out the needless points along the outlines. Without it a third of all triangles sit there.
- Bezels and housings must stay inside the opening they stand in, or their corners stick through the paint.
- Headrests made in one piece with the seat came out as lumps, like hooded figures: they are finer than the seat's grid. They are cushions of their own now, on two posts.
- Where an arm grows out of a shell, as in a door mirror, taper its end away inside the shell. An end cut off square shows in the bend as a dent.
- Two ridges that cross, such as a line along the doors and the lip of a wheel opening, make a small dimple. End one of them inside the opening.
- A bumper should be nearly level with the wing where it meets the wheel opening, or its top is a shelf there.
- Not every arch is round. `low_arch` makes the low, flat rear one of the Corsaire.
- What closes the inside below the windscreen (`cowl`) and below the rear window (`shelf`) is easy to forget, and then one sees the inside of the bonnet, or the paint's torn edge under the glass.

- `rim` and `walls` face into the opening. An edge that is folded inwards, like a wheel arch, needs `flip=True`. Look for magenta. (Wheel wells have a face to either side, so there the preview shows magenta although the game does not. The same goes for the lining round the windows.)
- What lies behind an opening must be further in than the opening is deep, or the body shows through it.
- A dent moves only points. A long plain box behind the sheet metal has points at its ends alone, stays straight and comes out through the paint: use `slab()` for it, or let `split()` add points (`Coach.give` says how far apart, `Coach.behind` how far the wheel wells stay back).
- A shell is one half, mirrored. A line cut along its middle breaks up: lay a thin strip there instead.
- An outline closer than about 1 cm to a tight bend tears the surface there. Give the bend a larger radius or move the outline.
- A strip or groove narrower than the triangles tears. `trace` a line along its middle first (`strip` does), then cut. A fine groove in a door is a `strip` with `raised(..., 'paint', -.0025)`, not a step in the formula.
- No panel is quite flat. Give sides and bumpers a slight bow, the same above and below (`(y - y0) ** 2`): stripes then run through without a kink. Where a fold fades out along the car, round it more and more on the way.
- Where the roof part meets the body below the windows, the two run nearly level for a while, and `smin` raises a ripple there. Let the upper one fall away inwards faster below that line, by a rounded bend.
- The slanted edge of a flared arch needs guides about every 8 mm across it, with a fine third value (`.022`), also in the middle version. With only two it looked chewed.
- `smooth_sheet`: name the heights of folds that go round the corners in `keep`, or the highlight along them breaks up at the corner; `fan=True` for tight corners, or the sheet folds over itself inside and leaves small holes along its top. The height at which it starts has to see the bottom edge: a bumper that is drawn in strongly below needs a low one.
- Shut lines end before a lamp, not in it.
- Slots narrower than the simpler versions' triangles come out torn there. Cut them with a `fine` of at most `.02` in the middle version, and lay them on as dark `bar`s in the far one.
- In the far version a lamp needs a dark border inside its outline, or a pale car seems to have none in the sun.
- The lining of the doors has to reach down to the cabin floor, or the paint's inside shows in little triangles under the side window.
- In `car.json`, share the springs out by the weight on each axle. A nose-heavy car on equal springs sinks at the front and creeps when it should stand still.
- A step in the formula (`np.where` between unequal values) makes ragged edges. Use `smooth`.
- A dark line narrower than 1 cm along a body cannot be cut into it cleanly. Lay it on as a thin `bar` or ribbon that follows the surface (the Vesari's black seam).
- Parts thinner than two cells of the grid, such as a wing that is one piece with the body, need a finer grid there: `Shell(dense=[(axis, from, to, cell)])`.
- Two faces in exactly the same place flicker. Keep them 1 mm apart.
- Draw the edge between paint and a dark hollow a few millimetres outside the hollow, on the smooth panel. On the steep wall it comes out ragged. The same goes for the foot of a windscreen: start the seal above the bend into the bonnet.
- Limit a cut by another outline or a formula, not by which way the surface faces: that edge follows the triangles.
- Where the roof part runs down into the body, let it end inside the body before the tail, or it stands out of the wing as a faint wedge beside the lamp.
- `guides` have to reach as far as the crease they follow, or it breaks up where they stop.
- No real names, badges or makers' marks, here or in the models.
