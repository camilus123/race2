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


## m2 (2026-12-17): real-data track

- Track build tool (	ools/trackbuilder): OpenStreetMap centreline plus USGS 3DEP elevation to a track package, documented in docs/TRACK_PIPELINE.md.
- Track "Cormorant Coast": 20 km point to point from real coastline data, five bridges, widened to 9 m with gentle banking.
- Road mesh with painted lines, shoulders and bridge walls; terrain streamed in 256 m chunks with collision; coarse far terrain; sea; start, finish and checkpoint gates.
- Back-to-road reset, track progress in the HUD, --track and --at options.
- Automatic driver test that runs the full track.


## m2.1 (2026-12-17)

- The game pauses when its window loses focus.
- F12 saves a screenshot to the screenshots folder.


## m2.2 (2026-12-17): track feedback fixes

- Detailed and distant terrain now cross-fade over 120 m instead of switching at a hard line; distant terrain is finer (20 m grid).
- Shadows: larger shadow map, blended cascades, longer range with fade-out, bias tuned to remove stair-step patterns; shadow pass now agrees with the main view about which terrain is visible.
- Road edge rebuilt as a 3 m level shoulder plus a gentle verge ramp into the terrain, so there is no lip to catch the car. Spin rate is capped so knocks cannot turn into tumbles.
- Handbrake brakes much harder while still letting the tail slide.
- Sea level detected correctly from the data, with a smooth coastline and seabed; calmer sea highlights.
- Run timer by distance along the road (the finish counts even if you miss the gate) and a barrier at the end of the road.
- New test: the car is dropped beside the road at 12 places and must drive back on.


## m3 (2026-12-17): time trial

- Time trial: 3-2-1 countdown with the car held, nine split points, finish line, restart and back-to-road.
- HUD: speedometer with rev arc and gear, race clock, split delta against the best run, progress bar, best time.
- Menus for pad and keyboard: main menu, car colour (ten swatches plus custom hue, saturation and brightness), settings, pause, results.
- Local leaderboard: top ten per track and car with name entry, stored as JSON, shown on the main menu and after each run.
- Ghost of the best run, can be switched off in settings.
- Settings saved to disk: player name, fullscreen, v-sync, frame cap, FSR resolution scale, km/h or mph, master volume, stick deadzone, steering sensitivity, rumble strength.
- The drive test now runs a complete time trial and checks timing, splits, scores and the ghost.

## m3.1 (2026-12-17): time trial feedback fixes

- Gamepad A confirms and B goes back in every menu; B also resumes from pause.
- Menus wrap around: up on the first item goes to the last, down on the last goes to the first.
- The mouse pointer is hidden unless the mouse is being used in a menu.
- Removed the physics interpolation warnings from the menu camera.
- The ghost now fades out only when it is right on top of your car, instead of hiding within 7 m.
- "Chase far" is the default camera (set by `default` in `data/cameras/default.json`).
- Bridges have a deck slab and piers.
- Race progress only counts on or near the road and cannot jump ahead. An "OFF COURSE" hint appears, and back-to-road during a race returns you to the last spot you reached.
- New `--ghost-test` checks the ghost after "Try again".

## m4 (2026-12-17): graphics pass and performance

- Terrain and road use real photo textures mapped in world space at two scales with a large-scale tint, so the repeating ground pattern is gone. Rock on steep faces, sand at the waterline, worn asphalt with wheel tracks and gravel shoulders.
- New sky with moving clouds, sun glow, stars and a day and night clock. Start time and how fast time passes are settings (frozen, 10x, 30x, 60x).
- New sea: shallow-water colour and foam at the shore, refraction, whitecaps.
- Bushes, trees, rocks and grass tufts scattered per terrain chunk on worker threads, with distance culling. Guard rails with collision along drops, and simple block houses.
- New car model built in code: an original boxy late-1980s style saloon with glass, bumpers, lamps, spoiler and spoked wheels. Headlights come on at dusk, brake lights work.
- Quality presets (low, medium, high, ultra) covering shadows, anti-aliasing, ambient occlusion, glow and plant density. Speed blur with a toggle.
- Settings screen reorganised into two columns with the new options.
- Fixed single sky-coloured pixels showing through distant steep hillsides.
- Benchmark mode: `--drive-test --bench=60 --quality=2`. Measured on the target PC at 3440x1440 over the first minute of the course: high 225 fps average, 145 fps 1 % low; ultra 173 fps average, 118 fps 1 % low.
- Mods: textures in `mods/textures`, props in `mods/props/<bush|tree|rock|tuft>.glb`, car body in `mods/cars/<id>/body.glb`.

## m4.1 (2026-12-17): dither fix

- Fixed a faint dotted copy of the coarse distant terrain being drawn over the road and hills near the car. It came from a last-minute m4 change to the near and far terrain cross-fade.

## m4.2 (2026-12-17): feedback fixes

- Rock on steep hills no longer smears into streaks near the car (the texture scale changed with distance; it now blends two fixed scales).
- No more bright jagged outline where land or rails are seen against the sea.
- The road verge uses the same grass as the terrain over its outer part, so the terrain no longer shows as brown teeth along its edge.
- Course tracking finds the road again after reversing, turning round or driving back from off road. Rejoining more than 150 m ahead of the furthest point reached still counts as off course.

## m4.3 (2026-12-17): feedback fixes

- The ground is now tucked under the road's shoulders and verges when the track loads, and hillsides are cut back into banks, so the zigzag edge beside the road is gone and rails no longer sink into the ground.
- Guard rails rebuilt as galvanised W-beams on steel posts with spacer blocks and flared ends.
- Asphalt uses two rotated copies of its texture mixed in irregular patches, so cracks no longer repeat down the road.
- Bridges have concrete safety barriers with solid collision, and textured concrete decks and piers.
- Houses have a concrete base, roof with eaves, framed windows, door, chimney, wall and roof colour variety, and sometimes a garage wing.
- Fixed the console error `Cannot call method 'lock' on a null value` when the world was closed while terrain was still loading.

## m4.4 (2026-12-17): vegetation

- Trees and bushes are now built from many small leaf cards with a painted leaf texture, a dark inner mass and real bark on trunks and limbs, instead of smooth blobs.
- Rocks are scanned models (Poly Haven, CC0) that lie along the slope, with a lighter version drawn in the distance.
- High preset benchmark: about 200 fps average, 130 fps 1% low (was 221 / 163 before the new plants).

## m4.5 (2026-12-19): tree fix

- Tree trunks and limbs no longer have a crack where their sections join, and crowns are fuller so the dark inside shows through less.


## m4.6 (2026-12-19): scenery pass

- Shoulder: the gravel beside the lanes is now a narrow ragged strip that blends into the grass (the drivable width is unchanged).
- Ground: green hollows, bare dirt, drifts of orange, yellow and violet wildflowers, and stands of tall grass.
- Trees: six kinds (two cypresses, pine, young pine, coast oak, gum tree) in varied sizes with lighter crowns. Each has a cheaper version for the distance, and so do bushes.
- Coast: bare rock on low coastal slopes, wider beaches, and surf that rolls in lines towards the shore and washes against it, driven by a map of the distance to land.
- Roadside: reflector posts, kilometre boards, bend warning signs, chevrons on sharp bends, speed signs, telephone poles with wires, timber fences, viewpoints with a gravel pull-out, bench and parked cars, and a car outside some houses.
- Haze: far hills fade into the sky.
- High preset benchmark: 192 fps average, 120 fps 1% low. Ultra: 151 / 98.

## m4.7 (2026-12-19): fixes from m4.6 feedback

- Ground borders: the noise behind the ground colours lost precision far from the map origin, so the road verge and the terrain could disagree and leave straight-edged patches. It now uses an exact whole-number hash.
- The terrain stays grassed beside the road and gives way to rock or sand in ragged patches further out, so cut banks no longer meet the verge along a straight line. Dirt patches are smaller and darker.
- Plants in front of the sea were cut off while fading in, because they were drawn see-through and the sea painted over them. They now stay solid and thin out with a dither pattern at the far end of their range.
- The distance version of each tree and bush is now a thinned copy of the close-up one, so the swap between them no longer changes its shape.
- High preset benchmark: 193 fps average, 126 fps 1% low.

## m4.8 (2026-12-19): tree crowns joined to trunks at a distance

- The distance version of each tree left out the limbs between trunk and crowns, so crowns seemed to float. It now keeps them, slightly thicker.

## m4.9 (2026-12-19): second scenery pass and a new car body

- Player car rebuilt: a lofted, rounded shell that narrows at the nose and tail, tinted see-through glass with seats, dashboard and steering wheel inside, slim wide headlamps with amber corners, deep air dam with fog lamps, side skirts, boot spoiler, wide tail lamps and slotted alloys. Still original and badge-free. Each wheel is now one shared mesh.
- Ambient occlusion is stronger and now also darkens direct light a little, on High and Ultra only.
- Cut banks: layered rock with water streaks, outcrops and loose stones within 40 m of the road.
- Distant hills: tree cover painted where the groves really are, greener shaded slopes, drier sunny ones.
- Sea: long swell from two directions, darker and paler patches of open water, tall rocks standing off the shore, sailing and motor boats.
- Life: gulls circling ahead of you, clouds drift faster, and a few oncoming cars in the other lane. They are solid. "Oncoming traffic" in the settings turns them off; they never appear in the automated tests.
- Road surface: repair patches, tar seams, skid marks, manhole covers and edge drains.
- Screenshot helpers: `--parked` holds the car still, `--traffic-near` puts the oncoming cars close, `--no-life` hides birds and boats.
- Frame rate on High at 3440x1440: 176 average, 110 in the worst 1% (the previous build measures 190 and 118 on the same day). Ultra: 134 and 84.

## m4.10 (2026-12-19): textures, crashes that behave, more boats

- Other cars are real bodies now. Parked cars and oncoming traffic are scenery until you come within 16 m, then they become rigid bodies with the car's own mass, so a hit pushes and spins them and takes speed off you instead of acting like a wall. Crashed traffic stays where it ended up until you have driven on; parked cars go back at the start of a run. New automated test: `--crash-test` (parked and oncoming, square on and glancing).
- Car textures, all drawn in code: tyre tread and sidewall, fluted headlamp and gridded tail-lamp lenses, mesh in the air intakes, woven seats, number plates with made-up numbers (white front, yellow rear), and grime and shading baked into the lower edges of the shell and the wheel arches. A soft dark patch sits on the road under every car.
- House textures, also drawn in code: overlapping siding or stucco with relief, shingle roofs, windows with curtains and a blind, panelled doors, sectional garage doors, and walls that darken under the eaves and along the ground.
- Asphalt: cracks and pits take less light, and dirt gathers along the edges.
- Sea: about three times as many boats, bigger and closer in, and container ships further out.
- Frame rate on High at 3440x1440: 179 average, 114 in the worst 1%. Ultra: 135 and 86.

## m4.11 (2026-12-19): drivers that avoid wrecks, gamepad menu fix

- Oncoming drivers look ahead. They go round a crashed car, a knocked parked car or you through whichever of their lane, the other lane or the shoulder is clear, slow down while doing it, queue behind each other, and stop short if the whole road is blocked. Brake lights come on when they slow. Crashed traffic is cleared once you are 130 m away.
- A driven car that is close to you is now carried just above the road instead of sliding on it, which could be mistaken for a crash and leave it stopped.
- Traffic no longer loses track of where you are after a restart.
- Menus: up and down are handled by the game itself, so a gamepad works from the very first press, also when nothing is focused, and one push of the stick moves one item. A with nothing focused picks the first item.
- New automated tests: `--traffic-test --traffic-near` (headless) and `--menu-pad-test` (needs a window).

## m4.12 (2026-12-19): traffic steers instead of sliding

- An oncoming car changing lane now points where it is going, so it turns in nose first, and its sideways movement builds up and dies away gradually and depends on its speed. Before, it was turned the wrong way and looked as if it slid across. The traffic test now also checks that no car moves more than 4 degrees off the way it points.

## m4.13 (2026-12-19): livelier traffic, crash feedback, settings in tabs

- Settings are split into five tabs: Graphics, Display, Game, Audio and Controls. LB and RB, or Page Up and Page Down, change tab; so do left and right on the tab itself.
- Graphics: Low, Medium, High and Ultra are now presets over separate options for shadows, ambient occlusion, anti-aliasing, plant density, glow and bounced light. Changing one option shows the preset as Custom. An existing settings file keeps its preset.
- Traffic comes in four body shapes (saloon, estate, hatchback, van) and twelve colours, listed in `data/traffic/vehicles.json`. Parked cars use them too.
- Slower cars now drive in your own lane to be overtaken. A Traffic amount setting (Light, Normal, Busy) sets how many cars there are in both directions.
- Other cars turn their front wheels, indicate when they change lane, put their hazard lights on after a crash, and oncoming drivers will not pull out into a car coming the other way.
- A crashed car that is still on its wheels and on the road straightens up and drives off after about seven seconds. One that is on its roof or off the road stays until you have left.
- Crashes throw sparks, glass and bits of trim and paint that lie on the road for a while, make a crunch (generated in code), press dents into both cars and crack the glass. Your car is repaired at a restart. Scrapes throw a few sparks.
- Your car leaves tyre marks and smoke when it slides, locks its wheels with the handbrake or spins them.
- Tests: the crash test also checks the effects, the dents and the tyre marks; the traffic test also checks a knocked car driving off and the same-way traffic; the menu test checks the tabs and presets.

## m4.14 (2026-12-19): fixes after m4.13

- The selected drop-down in the settings keeps white text when it is reached with a gamepad or the keyboard (it turned black on a dark background).
- The cracked glass and tyre smoke are drawn once, tiny and under the car, when the game starts, so the first crash no longer makes the game stop for a moment while they are prepared. Pressing a dent is also quicker.
- Tyre marks and smoke now need a real slide (the tyre pointing more than about eight degrees away from where it is going), the handbrake, or clear wheelspin at low speed. Gentle steering leaves nothing; the crash test checks this.
- Back to road (X on the pad, T on the keyboard) also repairs your car.

## m4.15 (2026-12-19): red rear lamps, traffic headlights light the road

- Rear lamps are red. Their lens pattern was being added to the light instead of multiplied with it, which washed them out to pink.
- The headlights of moving traffic now light the road: one wide beam per car that fades out beyond about 300 m. "Traffic headlights light the road" on the Graphics tab turns it off; the Low preset has it off.
## m4.16 (2026-12-19): minimap, ghost gap, faster start

- Minimap in the bottom left that turns with the car: the road ahead and behind, start, checkpoints and finish, other cars (wrecks in red) and the ghost. Above it a warning for the next corner with its direction, how sharp it is (one to three chevrons) and the distance. Can be switched off under Settings, Game.
- The best-time ghost now shows a running gap on the HUD: how far ahead of or behind the best run you are at this point of the road, between the checkpoint splits.
- Start-up is faster, 8.6 s down to 5.6 s to the first picture on the development PC, and a loading screen appears after about 1.3 s instead of a blank window. Textures and the road masks are prepared on other processor cores, the ground with the road cut into it is kept in `user://cache` between starts (rebuilt when the track files change, or with `--no-cache`), and the first terrain is built on four threads.
- `--timing` prints how long each start-up step takes.

## m4.17 (2026-12-19): weather

- Weather under Settings, Game: Clear, Overcast, Rain and Heavy rain. It is fixed for a run and changes in the menu or while driving freely.
- Rain: a closed grey sky with dim, soft light, thicker air, falling streaks that lean back with speed, a darker and shiny road with puddles in the wheel tracks and hollows, rings where drops land, wet verges and hills, spray behind the wheels of every moving car, and lamps on in daytime rain.
- Wet handling: less tyre grip and more of it lost once sliding. From 100 km/h the car stops in 32.5 m dry, 35.1 m in rain and 38.9 m in heavy rain, and corners at 1.14 g, 0.92 g and 0.78 g. Other drivers slow down. Tyres leave little rubber and no smoke on a wet road.
- Wet and dry runs have separate best times and separate ghosts.
- Rain and wet-tyre sound, generated in code.
- Every kind of weather is an entry in `data/weather/weather.json`.
- Tyre smoke moved to GPU particles: the CPU kind could draw a dark patch at each wheel.
- New test `--weather-test`, and `--weather=<0-3>` to force the weather.

## m4.18 (2026-12-19): reflections on wet roads

- Puddles and the soaked road mirror what is above them: cars, their lamps, poles, rails and hills, on top of the sky they already showed. New option under Settings, Graphics: "Reflections on wet roads", on in High and Ultra. It only works, and only costs anything, while the road is wet.
- In heavy rain the whole road carries a film of water, so it is smoother and mirrors more.
- Cost measured in heavy rain on High: 161 fps average with reflections, 174 without (worst 1%: 111 and 122).

## m4.19 (2026-12-19): mirror reflections in puddles

- New option under Settings, Graphics: "Mirror reflections in puddles", on in Ultra. A second camera looks at the world from below the road and its picture is laid into the standing water, so puddles show true mirror images of cars, lamps, poles, signs and rails, also of things the screen reflections cannot see. The wet film around the puddles shows them more faintly, broken up by the grain of the road, and drop rings ripple them.
- The asphalt around a puddle is soaked darker.
- With that option on, the screen reflections run at full size with more steps.
- Only things standing on the road are in the mirror. Hills and plants still reflect through the screen reflections, because the engine cannot cut the mirror view off at the road surface.
- Cost on Ultra in heavy rain: 112 fps average with mirrors, 125 without, 132 with no reflections at all (worst 1%: 77, 86, 92).

## m4.20 (2026-12-19): only puddles are mirrors

- Mirror images now appear only in the standing water. The rest of the wet road is shiny again but no longer smooth enough to reflect everything.

## m4.21 (2026-12-19): performance check, no more hitches when terrain loads

- Fixed short hitches while driving. Every new batch of plants on a new piece of terrain made the game wait for the graphics card to finish the previous frame, because the engine was preparing to smooth the movement of plants that never move. Plants and terrain are now marked as still.
- Plants of a new piece of terrain are added a little each frame, those seen from furthest away first.
- Measured at 3440x1440, 30 seconds of driving, average fps and the worst 1% of frames:
  - High: clear day without traffic 175 / 161 (before: 174 / 114), clear day with busy traffic 168 / 128, clear night with busy traffic 164 / 135, heavy rain by day with busy traffic 151 / 126, heavy rain at night with busy traffic 150 / 128.
  - Ultra: clear day without traffic 134 / 125, clear day with busy traffic 130 / 121, clear night 127 / 117, heavy rain by day 106 / 100, heavy rain at night 106 / 98. Without mirror reflections in puddles heavy rain by day is 119 / 111.
- The benchmark (`--drive-test --bench=<seconds>` in a window) now also prints the graphics card's time per frame, draw calls, triangles and what the slow frames had in common. New flags for it: `--with-traffic`, `--traffic-amount=<0-2>`, `--scale=<0.5-1>`, `--no-mirror`.

## m4.22 (2026-12-20): camera stays above ground, walls dent the car, signs break

- The chase camera no longer goes into the ground. When a slope or a rise comes between it and the car it goes up over it at once and comes back down gently.
- Hitting something solid (a bridge rail, a house, a wall, a pole, a rock face) now dents the car, throws sparks and bits and makes the crash sound, as hitting another car does. A light brush only throws sparks.
- Signs and the marker posts along the road snap off when the car drives into them, fly ahead and stay lying on the ground. They do not slow or damage the car, and they stand again at the start of a run.
- New test: `--knock-test`.

## m4.23 (2026-12-20): knocked signs fly by real physics

- A sign or marker post that is driven into is now a real loose object of a few kilos. The car's bumper strikes it and the physics engine does the rest: it tips, is thrown ahead, tumbles and comes to rest on the ground. Before, its flight was made up and it could pass through the car.
- It is far too light to slow the car, it does not dent it, and traffic does not take it for a crash.
- `--knock-test --shots=<path>` (in a window) saves pictures of a post and a sign being knocked down, seen from the side.

## m4.24 (2026-12-20): big signs bend over instead of flying

- A sign on a steel post no longer flies off. The bumper bends it over at the foot, it goes down in front of the car, the car runs over it, and it is left lying flat a metre or two from where it stood. Light marker posts still snap off and tumble ahead as before.

## m4.25 (2026-12-20): faster puddle mirrors, weather that changes during a run

Puddle mirrors:

- Ultra in heavy rain is about a sixth faster. Measured at 3440x1440 with busy traffic, 30 seconds of driving, average fps and the worst 1% of frames:

  | | before | now |
  |---|---|---|
  | Heavy rain by day, mirror on | 107 / 100 | 126 / 117 |
  | Heavy rain at night, mirror on | 106 / 99 | 122 / 114 |
  | Heavy rain by day, mirror off | 119 / 111 | 126 / 118 |
  | Heavy rain at night, mirror off | 119 / 110 | 123 / 115 |
  | Clear day | 131 / 122 | 131 / 121 |
  | Clear night | | 127 / 118 |
  | Changing weather by day (clear to heavy rain and back) | | 127 / 115 |
  | Changing weather at night | | 123 / 109 |

- Where the time went, and what was done:
  - The mirror option used to switch the screen reflections to full size with more steps. That was nearly all of its cost and could not be seen on a rippled road. They now always run at half size, and with fewer steps while the mirror is on, because the mirror already shows cars and roadside things sharply.
  - The mirror picture itself is cheap (0.14 ms of the graphics card per frame). It is now half the window's size instead of 0.6 and is not smoothed at its edges, and its camera sees 300 m instead of 400 m. It only runs while there is standing water.
  - By day, headlight beams lit the road for nothing: the lamps were on in rain, but their light could not be seen against daylight. Beams now fade in at dusk. Lamps still glow in daytime rain. This alone was worth 3 fps.
  - Under a closed sky the sun gives a sixth of its light and shadows are barely there. In overcast weather that lasts the whole run (Rain, Heavy rain) shadow edges are now smoothed the cheap way. Pictures taken both ways could not be told apart. Worth 3 fps.
- Lamps in puddles are much clearer at night. Mirrored headlights and tail lamps are brightened and drawn out up and down by the ripples, as on a real wet road. Before, they were dimmed twice at their edges and faded with the viewing angle like everything else.
- The benchmark also prints what the mirror costs and lists any frame over 20 ms with the weather at that moment.

Changing weather:

- New choice under Settings, Game, Weather: "Changing". Clouds gather, rain starts, gets heavier, eases and stops, and the road dries afterwards. The four fixed kinds are unchanged.
- Nothing snaps. Sky, light, fog, the number of rain streaks, rain sound, drop rings, road wetness, puddles, spray, the wet-tyre hiss, grip and the pace of other drivers all move gradually. Other drivers switch their lamps on one after another as the rain comes.
- The road gets wet in about 30 to 45 seconds once it rains and takes about five minutes to dry. Puddles fill a little later and last longest: about nine minutes from full. Grip follows how wet the road is, not whether rain is falling, so the road stays slippery after the rain has stopped. Measured from 100 km/h: 32.5 m to stop at the start, 34.1 m half way to wet, 38.9 m at the wettest.
- The sequence is in `data/weather/weather.json`: for each stage the sky it moves to, how long the change takes (20 to 30 s), how long it lasts (30 to 70 s) and which stages can follow, with weights. It is worked out from a seed, so every run on a track meets the same weather at the same time and a restart plays it again. On Cormorant Coast: clear at the start, clouds from 1:05, rain from 1:45, heavy rain from 2:32, easing from 3:30, stopped at 4:11, clear from 5:10, clouds again at 5:58, rain at 6:42, heavy rain at 7:34. Change `seed` for different weather.
- Changing weather has its own best times and its own ghost, apart from dry and wet. The main menu and the results screen now say which board is shown ("Best times · Changing weather"), and the HUD says it next to the best time. Old times and ghosts are untouched.
- A small line under the clock says when the weather turns: "Clouds gathering", "Rain starting", "Rain getting heavier", "Rain easing", "Rain stopping", "Sky clearing".
- Puddle mirrors, screen reflections and spray come and go with the water. Two short hitches when rain began (the first mirror picture, and the shadow change above) were found with the benchmark and removed.
- After rain, wet grass no longer turns pale in the sun.
- New flags: `--weather=4` or `--weather=changing`, `--weather-speed=<x>`, `--weather-at=<seconds>`, `--weather-seed=<n>`, and for pictures `--shot-after=<seconds>`.
- `--weather-test` now also checks that sky, wetness and grip never jump, that the road wets faster than it dries, that a restart plays the same weather, and that the changing board and ghost are separate. `--drive-test` checks the leaderboard of whatever weather it is run in.

## m4.26 (2026-12-20): headlights light the road in daytime rain again

- Headlight beams are back as they were before m4.25: in daytime rain the player's car and the traffic light the road, posts and rails ahead of them, not only at dusk and night.
- This gives back about 3 fps of the m4.25 gain by day. Ultra in heavy rain by day with busy traffic at 3440x1440 is now 123 fps average, 114 for the worst 1% (m4.25: 126 / 117, before that: 107 / 100). At night it is unchanged at 122 / 113. It stays above 120, so nothing else was cut to pay for it.

## m4.27 (2026-12-20): clouds with real depth

- New graphics setting "Clouds": Flat or Volumetric. High and Ultra use Volumetric, Low and Medium keep the flat clouds. `--clouds=<0-1>` forces it from the command line.
- Volumetric clouds are real shapes in a layer 750 to 3400 m up: separate heaps with flat bases in fair weather, lit by the sun on one side and grey underneath, standing behind each other to the horizon. As the sky closes they join into one layer with a hanging, uneven underside, brighter where it is thin, darker and lower in rain. At dusk they take the colour of the low sun; at night they are dark shapes that hide the stars.
- They drift with the wind, and the heaps slowly change shape. In changing weather the cover grows and shrinks smoothly with the sky.
- How it stays cheap: the walk through the cloud layer is not done for every pixel of the screen. It is done into a picture of the whole sky, one of 512 small tiles per frame, and the sky only looks that picture up, shifted by how far the wind and the car have moved since. Three such pictures take turns so that a new one fades in over the old.
- Cost, Ultra at 3440x1440 with busy traffic: heavy rain by day 120 fps average, 112 for the worst 1% (flat clouds: 122 / 113); heavy rain at night 120 / 112; clear day 128 / 118 (was 131 / 121); changing weather at 8x speed 123 / 103, no hitches.
- `--view` takes a fifth number, the pitch of the camera, for pictures of the sky.

## m4.28 (2026-12-20): wind

- Every kind of weather now has wind, set in `data/weather/weather.json`: a light breeze of 3 m/s in clear weather, 7 under an overcast sky, 12 in rain and a gale of 19 m/s in heavy rain, blowing off the sea from the west-south-west. Gusts travel over the land with the wind, 45 % above and below the steady speed. In changing weather the wind rises and falls smoothly with the sky.
- Trees, bushes and grass move: the whole plant leans with each gust as it passes, most at the top and not at all at the foot, and the leaves shake on top of that. A gale bends a 12 m tree almost 2 m at its top. It is done where the plants are drawn, so it costs nothing measurable, and they are still treated as standing still by the physics (the m4.21 fix stays).
- Rain now falls at a slant with the wind and leans further in the gusts (the streaks used to be drawn upright whatever their path). Spray and tyre smoke are carried off downwind, clouds drift with it.
- A wind sound: a low roar with a thinner whistle over it that rises and falls with the gusts, quieter in the lee of a hill.
- Only a gale moves the cars. Below 14 m/s there is no push at all; in heavy rain the gusts shove the car sideways and turn its nose downwind, by up to 1.1 m/s² (the limit in the data is 1.4, about a sixth of the wet grip). Hands off at 100 km/h across the gale the car is 2.3 m off its line after 6 s: you have to hold it, but it never takes the car away. The push is less in the lee of higher ground, strongest on bridges and open headlands, less at low speed and none on a standing car. Heavier cars are pushed less, bigger sides more. The other drivers are blown up to about half a metre about in their lane.
- The gusts start from the same place on every run and travel the same way, so every run on a track meets the same gust at the same spot and time.
- `--weather-test` has 14 new checks: no push in clear, overcast and ordinary rain, a push in the gale that stays under the limit, comes and goes, is the same on every run, and a driven check of how far the car is blown.
- Frame rate, Ultra at 3440x1440 with busy traffic: heavy rain by day 120 fps average, 110 to 111 for the worst 1%; at night 119 / 110; clear day 128 / 117. That is within a frame a second of m4.27.

## m4.29 (2026-12-20): lightning and thunder

- In heavy rain there is now lightning, one strike every 9 to 26 seconds, between 700 m and 9 km away. In rain, overcast and clear weather there is none. In changing weather it comes with the heavy rain and goes when it eases.
- A strike lights the clouds from inside, brightest around the strike, and the land and the horizon haze with them, in a first flash, a dip and a weaker second one, gone in under half a second. It is kept gentle: a pale wash, not a white screen, and at night it is less than half as strong as by day.
- Nearly half of the strikes show a bolt: a thin jagged line down from the cloud base. It is drawn in the sky, so it is only seen over the sea or behind the hills.
- Thunder follows after the time sound takes to arrive (2 to 26 seconds): a sharp crack with echoes when it was within about 2 km, a long rumble when further. The sounds are made in code from noise.
- The storm is drawn from the weather's seed: every run on a track gets the same strikes at the same times.
- Settings, Game: "Lightning flashes (thunder stays)". Switched off, nothing flashes and no bolt is drawn; the thunder is unchanged. `--no-flash` does the same from the command line. `--strike=<seconds>` holds a stroke lit ahead of the camera for pictures.
- Strength and timing are under `lightning` in `data/weather/weather.json`.
- `--weather-test` has 10 new checks for it.
- Cost: none that can be measured. Ultra heavy rain is 119 fps average by day and at night in this run (m4.28: 120 and 119), which is the run-to-run spread.

## m4.30 (2026-12-20): the sea follows the weather

- The sea now takes its waves from the wind: ripples and swell travel the way the wind blows (from the west-south-west, in off the sea) and speed up or slow down with it without a jump.
- Clear weather (wind 3 m/s): calm blue water, small swell, a few whitecaps, the same surf as before.
- As the wind rises the swell gets up to three times as heavy and the small waves more than twice as steep; whitecaps spread over the open water and are drawn out into streaks down the wind; the surf starts twice as far out (190 m instead of 95 m), with broader lines and more white water against the shore and the rocks.
- Under rain and wind the blue goes out of the water: grey-green in the open, murky in the shallows, with half the shine and a much duller glitter. The rain haze that was already there hides the horizon.
- Close by (within 90 m) rain makes the surface restless and dull.
- Everything blends with the weather's own wind and rain, so changing weather moves the sea through all of it smoothly.
- Cost: none that can be measured. Ultra with busy traffic: heavy rain 119 fps by day and at night, clear 128, changing weather 122 (m4.29: 119, 119, 128).
- No new settings or flags. Not good yet: at dusk in heavy rain the low sun still glitters on the water more than it would under such cloud.

## m4.31 (2026-12-20): bugs found while playing

- Knocked marker posts no longer fly. A post is 4 kg and the nose of a 1.3 tonne car could flip it 10 m into the air, where it hung for seconds, or lay it on the roof or the rear window, where it stayed (the dark lump sticking out beside the roof). Now a struck post is kept low and no faster than the car, drags to a stop on the ground, and after a third of a second no longer touches cars, so it cannot rest on one. Measured at 29, 79 and 162 km/h, in still air and in the gale: never higher than 0.65 m (its own middle when standing is 0.55 m), flat on the ground within 0.5 to 1.2 s. The wind was not involved: it only ever pushed cars.
- The bumper camera was inside the car: it sat 2.05 m ahead of the middle of a car whose nose is 2.23 m ahead. It is now 0.22 m in front of the nose (and the look-back one as far behind the tail), and whatever a camera file says, a camera fixed to the car is kept at least 0.2 m clear of nose or tail.
- Far hills in rain no longer glow pale against the dark cloud. The haze that distant land fades into was a quarter lighter than the cloud base in every grey weather; in rain it is now the same murk as the cloud above the horizon, so hills and the sea's horizon fade into it. Under a dry overcast sky it stays a little lighter than the cloud.
- Trees have solid trunks, and so have rocks from about 2 m across: hitting one stops and dents the car with the same sparks and sound as a wall. Bushes, grass and small stones are still driven through. Before, nothing that grows or lies beside the road was solid. The shapes are made as the terrain arrives, without a node for each (about 7,000 on the whole track).
- The exhaust was a pale box hanging below the rear bumper. It is a dark pipe tucked under the bumper now.
- `--knock-test` has 21 new checks: 18 for posts (height, time to the ground, not left on the car), a tree crash, solid trunks present, and no camera inside the car in any view, forward or looking back.
- New for pictures: `--camera=<0-2>` and `--look-back`.

## m4.32 (2026-12-20): wind and lightning you cannot miss

- Wind shows more. Trees lean nearly twice as far in a gale and whip back and forth in the gusts, bushes and grass bend more and a wave of bending runs downwind across them; a light breeze now moves them visibly too.
- Leaves and bits of dry grass blow low across the road from upwind: a few in a breeze, a stream in a gale. In heavy rain a gale also tears thin sheets of spray along the ground.
- The wind is louder: the roar is 6 dB up and the whistle in the gusts 7 dB up.
- The heavy-rain gale is 21 m/s (was 19) and pushes the car a little harder: up to 1.6 m/s2 in a gust (was 1.1). Left alone for 6 seconds the car is blown about 4 m off its line (was 2.3 m). Ordinary rain still hardly pushes (0.14 m/s2 at most). While a gust is pushing, the HUD shows WIND with arrows the way it shoves, and the pad shudders lightly.
- Lightning is brighter: the clouds light up about twice as much, the land and haze more than twice, and at night a third more than before. Still a double flicker gone in under half a second, and the flash switch still takes all of it away.
- Seven strikes in ten show a bolt (was under half), and a bolt now comes down in the half of the sky the driver is looking at instead of anywhere around.
- The first strike comes 4 seconds after the rain turns heavy. Ordinary rain has far-off lightning now and then (beyond 4 km, about 9 in five minutes, thunder 12 seconds or more behind); drizzle and dry weather have none.
- Thunder is 7 to 9 dB louder.
- In Changing weather on Cormorant Coast the sky stays dry for the first 3 minutes 26 seconds of driving. Rain starts then, with far-off lightning soon after; the heavy rain with its gale and close lightning runs from about 4:45 to 5:25, and again at about 12:00. To see them at once, set Weather to Heavy rain.
- New settings under `lightning` in `data/weather/weather.json`: `far_from_rain`, `far_beyond`, `first_after`.
- `--weather-test` checks the far-off lightning in rain, none in drizzle, and the first strike of the storm.
- The dark triangle sticking out at the front left corner of the roof, above the door mirror, on the player's car and every traffic car: one corner of the roof lining inside the cabin had been given the width of the car at the window sills instead of at the roof, so it poked 14 cm out past the roof. It is the roof's width now. (m4.31 blamed a knocked post lying on the car; that was a different, real fault, but not this one.)
- `--knock-test` now also builds all four body shapes, whole and dented, and fails if any glass or cabin part lies outside the cabin or glass lacks its twin on the other side. With the old corner put back it fails; with the fix it passes.
- Cost: none measured. Ultra heavy rain 119 fps by day and at night, clear 128; High 147, 147, 164.

## m4.33 (2026-12-20): the sea that flickered, trees that jumped, posts that threw the car

- The sea seen from the beach flickered: surf and waves were in different places from one frame to the next, with straight seams across the water. The sea is drawn with a few triangles many kilometres wide, and each pixel took its place on the water from their corners; from low down by the shore that was only good to about a metre, and the error changed with every small move of the camera. Each pixel now works its place out from the line of sight and the level of the water. With the car on the beach, the change from one frame to the next in the strip of surf fell from 8 to 12 (average brightness change per pixel, of 255) to under 1, and the seams are gone.
- Trees jumped from pose to pose in a gale. The pace of the leaf shake was tied to the strength of the gust, so each change of gust threw every leaf somewhere else, by up to 45 cm on a tree. The shake now runs at a steady pace and moves a leaf 5 cm at most. Trees also lean less than half as far as in m4.32 and rock slowly (once in about 5 seconds for a tall tree); grass and bushes are as before.
- The gust pattern moved in steps of the physics, 120 a second, while frames fall between those steps. What is drawn is now carried on by the part of a step that has passed.
- Hitting a marker post threw the car about as if it had hit something heavy. Since m4.31 a struck post was held low and slow while still solid to the car, so it pushed back, and the wheels rode up on it as if it were ground. Posts and fallen signs no longer touch the car or its wheels at all: the game sends the post off itself, ahead of the car and to the side it was caught on, tumbling low. The car is left alone.
- `--knock-test` now drives every strike twice, once with the post or sign left out, and compares the car tick by tick for two seconds: speed, sideways speed, up and down speed, turning and where it ends up. 20 new checks (a post and a sign at 79 km/h, posts at 29, 79 and 162 km/h, square on and with either corner, calm and gale). The old code failed 10 of them, with up to 10 m/s sideways and 13.5 m off its line; now the largest differences are 0.09 m/s of speed, 0.02 m/s sideways, 0.04 m/s up or down, 0.009 rad/s of turning and 0.12 m to one side.
- New for pictures: `--burst=<n>` saves n frames one straight after the other, and `--shift=<right>,<back>[,<turn>]` puts the car down off the road (on a beach, say).
- Cost: Ultra heavy rain 118 fps by day and at night (was 119), clear 127 (was 128); High 147 and 163. One frame a second is about the spread between runs.

## m4.34 (2026-12-20): a Wind setting from none to a lot, and cars that stop tumbling

- New setting, Settings > Game > Wind, from 0 % to 300 % (100 % is as before and the default; old settings files get 100 %). It multiplies the wind of whatever weather is on and can be changed in the pause menu while driving. `--wind=<percent>` does the same from the command line.
- At 0 % there is no wind: plants stand still, rain falls straight down, smoke and spray are not carried, no leaves blow, the wind is silent, clouds do not drift and no car is pushed.
- Above 100 % the wind grows half as fast as the setting, so 300 % is twice the wind: a clear day's breeze goes from 3 to 6 m/s and the heavy-rain gale from 21 to 42 m/s. The rain then comes in close to sideways, the sea runs half as high again with more white water, and the wind sound is 5 to 6 dB louder and higher.
- Plants now bend over like a rod and keep their length: they lie down instead of stretching, and the angle has a soft limit of about 75 degrees, so the wildest wind flattens grass and bows trees without folding them. (Before, a tuft of grass 0.75 m tall was pulled more than 2 m sideways in a gale.)
- The sideways push on cars: none at 50 % and below in heavy rain, up to 1.6 m/s2 at 100 % as before, 2.0 at 200 % and capped at 2.4 m/s2 at 300 % (a third of the wet grip). Above 100 % the gusts keep their rhythm and are scaled up, rather than sitting at the limit all the time. Traffic is pushed by the same rule.
- Leaderboards are as they were, one per weather. The Wind setting therefore changes how hard a heavy-rain run is: 0 % takes the crosswind away and 300 % makes it half as strong again.
- A car over on its roof or side slid and tumbled for far too long: bodywork slid on the road with a third of the grip of metal on tarmac and nothing else slowed it. Thrown onto its roof at 151 km/h on a level road it took 13.7 s and 301 m to stop, and at 79 km/h 8.7 s and 97 m. Now bodywork grips the ground nearly three times as well once the car is off its wheels, a crumpling body loses a further 2.5 m/s2, and the turning over is damped and limited to 7 radians a second. The same throws now end after 4.1 to 5.0 s and 92 to 101 m at 151 km/h, and 2.4 to 2.5 s and 27 to 29 m at 79 km/h, usually back on the wheels.
- None of that applies on the wheels: it comes in as the car goes past about 45 degrees of lean with fewer than three wheels on the ground, and goes as it comes back. The output of `--autotest` (acceleration, braking, cornering, jumps) is the same line for line before and after.
- `--crash-test` has four new checks: thrown onto its side and onto its roof at 79 and 151 km/h, time and distance to rest. `--weather-test` has three: no wind and no push at 0 %, wind and push rising with the setting, the cap at 300 %.
- Cost: Ultra heavy rain 121 fps at 100 % wind and 118 at 300 %, clear 127 (m4.33: 118 and 127). The drive test also passes in heavy rain at 300 % wind.

## m4.35 (2026-12-20): splashes from the puddles

- A wheel that runs through standing water now throws it up: a low fan of white spray to both sides with drops flying out of it, on top of the mist that every wet road already raised. It is small and low at town speeds (nothing at all below 7 km/h), and as big as it gets from 108 km/h in a deep puddle. It keeps most of the car's speed, so it stays beside the car and is gone in about half a second, before the chase camera can drive into it.
- Where the water stands is worked out for each wheel with the very sums the road uses to draw its puddles (the wheel tracks and the hollows, filling and drying with the weather), so a splash comes exactly where a puddle is drawn, shrinks as the puddles dry and stops when they are gone. A wheel on wet tarmac beside a puddle throws none.
- Traffic does it too, out to 130 m from the player, with fewer particles the further off.
- The splash takes the day's light and is lit by headlights and lamps at night, and it is carried by the wind (so by the Wind setting too).
- Sound: a rush of water while the wheels are in it, made in code, louder and higher with speed. It is one sound that swells and dies away, not one per puddle, so a long puddle does not rattle.
- The pad shakes lightly (the small motor) while the wheels are in water.
- Water holds the car back, a little: at most 0.5 m/s2 with all four wheels in deep water at 108 km/h or more, less when slower or shallower. With only the wheels of one side in it the car is tugged gently that way. It is the same on every run, nothing on a dry road, and set by `drag` under `splash` in `data/weather/weather.json` (0 turns it off). The automatic driver finishes the track in heavy rain and in changing weather with it on.
- All of it is made when the track loads, so the first puddle of a run costs nothing extra.
- New checks. `--knock-test`: a flooded wheel track is found; a wheel in it throws a splash and one on the wet road beside it none; none at a crawl and more with speed (0.22 of the largest at 29 km/h, 0.93 at 90); driven down it at 90 km/h 1224 particles of water go up in 1.5 s and the water holds the car back by 0.33 m/s2 at most; the same drive on a dry day gives no splash and no pull. `--traffic-test`: passing cars throw up water in heavy rain and none on a dry day.
- For pictures: `--speed=<km/h>` holds the car at a speed along the road and `--ride` makes the `--view` camera travel with it.
- Cost on Ultra in heavy rain with busy traffic, measured the same day: 118 fps (slowest 1 % of frames 108) before, 116 (104) after, with the car in puddles for most of the run. With the splash switched off in the same build it was 121 (110), so away from puddles it costs nothing that can be measured.
- Not done: rings or a wake left on the puddle itself where a wheel went through.


## m5 (2026-12-20): sound and polish

Sound. Everything is made from nothing by `tools/soundbuilder/build_sounds.py` (75 files in `data/sounds/`, no recordings), and was judged by measuring it (spectra, loudness over time, loop seams), not by ear, so it wants listening to.

- Engine: sixteen loops, under load and coasting at eight engine speeds, crossfaded and tuned to the revs, with a stutter at the limiter. Turbo whine that lags the throttle, a sigh of air on lifting off with now and then a crackle from the exhaust, a clunk at each gear change.
- Tyres: rolling, a hiss on a wet road, singing when sliding on dry tarmac (hardly at all on a soaked road, never on grass), a scrub when locked, gravel and grass off the road. Rushing air at speed, a thump on landing.
- Crashes: three crunches picked by how hard the hit is, breaking glass, and a scrape that lasts as long as metal drags.
- Traffic: each of the four nearest cars is heard where it is and changes pitch as it passes. A driver coming the other way sounds the horn if you are in their lane.
- Rain was one dull rumble. It is now single drops in a drizzle, a hiss that grows with the rain, and in heavy rain close drops and drumming, in stereo.
- Thunder was five seconds of filtered noise. It is now worked out from a jagged stroke of lightning: a crack and a boom when close, a roll further off, a long low rumble from far away, three of each, up to twenty seconds long.
- Wind has a body and, in a gale, a howl whose note wanders. Puddles: the rush of water was kept and a slap added as the wheels go in.
- The place: surf when near the sea, gulls and small birds by day in fair weather, crickets on a still dry night.
- Menus tick and click; the countdown beeps; a checkpoint sounds higher when you are ahead of your best and lower when behind; the finish has a tune, a longer one for a record.
- Settings, Audio: a volume for the whole game and one each for engine, effects, weather and surroundings, and menu. A limiter keeps the loudest moments from crackling.
- No music.

Controls.

- Settings, Controls, Buttons and keys: every action can be put on another key and another pad button, stick direction or trigger. Taking one that is in use swaps the two. Back to the defaults undoes it all. The help lines in the game show what is set.
- Gearbox: Automatic or Manual. In manual the car holds its gear, changes with RB / LB or E / Q, refuses a change down that would over-rev the engine, and reverse is one below first at a standstill.
- An on-screen keyboard for typing a name from the pad, next to every name field.

Looks.

- A moon. At night clouds are lit by it instead of being black holes in the stars.
- Fair-weather clouds are lumpier, with frayed edges and shaded sides, instead of smooth white blobs.
- A wet road at night is less black away from the headlamps (the wet tarmac is a little lighter and a rain sky at night gives more light), and spray and splashes behind the car are brighter at night.

Packaged game.

- `python tools/package/package_windows.py` makes `build/race2/` and a zip of it: the program, and beside it the whole `data/` folder as plain files and an empty `mods/`. The packaged game passes the sound test.

Checks and cost.

- New `--sound-test` with 32 checks (sounds, mixer, manual gearbox, changing buttons and keys through the screen itself, the on-screen keyboard). `--knock-test` also checks the slap of water. All ten suites pass.
- Ultra in heavy rain at night with busy traffic: 117 fps, slowest 1 % of frames 104 (m4.35: 116 and 104). Sounds are read at start-up on another processor core, because reading thunder when it first played held a frame up.
- Not done: music, sound for the ghost car, an echo under bridges and along cliffs, rings left on puddles.


## m5.1 (2026-12-24): FSR 4, on a new engine

- The game now runs on Concept Engine, an unofficial build of Godot 4.8 RC 2, because official Godot has no FSR 4. `tools/engine/get_engine.py` fetches the exact build that was tested and refuses any other file.
- Settings, Display, Upscaler: Off, FSR 2.2 or FSR 4, with the resolution it starts from below it and a line that says what really runs. FSR 4 is the default. It also works at 100 %, where it only smooths edges.
- FSR 4 does its own anti-aliasing and cannot be combined with MSAA, so the MSAA choice is greyed out and says "By FSR 4" while it runs. The choice comes back when FSR 4 is switched off.
- On a graphics card that cannot run FSR 4 it cannot be picked, and FSR 2.2 is used below 100 %.
- Measured before the move at 3440x1440, Ultra, in the evening with busy traffic: 127 fps without an upscaler, 119 with FSR 4 at 100 %, 162 with FSR 4 at 67 % and 156 with FSR 2.2 at 67 %. FSR 2.2 without MSAA reaches 179: FSR 4 is here for its looks (steadier power lines and distant detail), not for speed.
- The packaged game is `build/race2-fsr4/` and carries AMD's two FSR files.
- New `--upscaler-test`, `--upscaler=` and `--menu-tab=`.
- Not done: the cause of the graphics driver timeouts seen twice with FSR 2.2 in heavy night rain on Godot 4.7.1.


## m5.2 (2026-12-24): the engine at the top of its revs

- At top speed, from about 240 km/h, the engine no longer sounds like a very short loop. The rev limiter was heard as the volume dropping by 9 dB, evenly, thirteen times a second, for as long as you stayed flat out in fifth. In top gear the engine is now held smoothly at its limit.
- In the lower gears the limiter (manual gearbox) is a sound of its own, with the ignition cutting out at uneven moments and a small bark as it catches, instead of the volume being switched up and down in a steady beat.
- The two engine recordings mixed at any moment started at random points, so they cancelled parts of each other: the same revs could be up to 4 dB louder or quieter and fuller or thinner from one time to the next. They now keep in step.
- Held at high revs the note swelled and sank by about 2.5 dB, the same way every second and a half. The loops from 4500 rpm up are now four seconds long and vary by about 1 dB, faster than can be heard as swelling.
- Sounds that go round and round (engine, tyres, wind, rain and so on) could click where they start over, because the mixer read a little past their end. At high revs that was up to one click every 1.3 seconds, differing from one start of the game to the next. None were found in 27 recordings after the fix.
- Recorded at top speed, the level now moves within about 2 dB instead of 6 to 7. The engine is about 1.5 dB quieter there, and up to 2 dB quieter around 5000 rpm. The game measures the same in Godot 4.7.1 and Concept Engine, before and after.
- New `--sound-record=<folder>`; `--sound-test` has two more checks.
- Not done: judged by measurement only, not by ear. Top speed itself and the car's gearing are unchanged.


## m6 (in progress): a second track, the Vršič pass

Round 1: the road, the ground and the choice of track.

- New track "Vršič Pass": 15 km of the real road from above Kranjska Gora (1,024 m) over the pass (1,613 m) down towards Trenta (821 m), with 44 hairpins. The road is as wide as the real one, 5.0 to 8.4 m and 6.3 m in the middle, with grades up to 18 %.
- It is built from the 1 m laser scan of Slovenia. The map's line was 0.8 m off the road on average and 4.8 m at most, and is moved onto the road that shows in the scan. 22 stretches, 1.2 km in all, are cobbled, as the map has them. Lines along the edges only south of the pass, as far as the aerial photo shows.
- Track in the main menu changes between the tracks without starting the game again, with the pad or the keyboard, and shows the best time and the map credits. The choice is remembered. Tracks in `mods/tracks/` are listed too.
- Dropping down the slope from one leg of a hairpin to the next does not count as progress: it goes on at most 25 m past where the road was left, and the screen says that part of the road was skipped.
- What differs between tracks (sea, traffic, houses, plants, signs, paint, road edges, race rules) is in the track's own `track.json`.
- Far pieces of a fine terrain grid are drawn at half detail.

Checks and cost.

- The automatic driver finishes Vršič in 16:26.8 with no resets and a wheel on the gravel for 0.9 s in all. Cormorant Coast takes 8:44.727 as before, to the thousandth at every split, and the track tool still builds its files byte for byte the same.
- New `--leg-test` and `--track-switch-test`. The crash and rejoin tests also run on Vršič.
- Ultra in heavy rain at night, 3440x1440, with the PC in use: 112 fps on Vršič, still without trees and traffic, and 111 on the coast with busy traffic. To the first picture 7.3 s against 6.0 s.
- Not done: trees, buildings, road signs, traffic and mountain sounds on Vršič, so the traffic and knock tests do not run there yet.

Second round: the ground, the forest and the walls.

- 284,374 trees stand on Vršič: spruce 63 %, larch 23 %, beech 14 %. 171,322 of them are where the laser scan saw them and as tall as they were then; the rest are worked out from the aerial photo. They are drawn to 3.4 km, so the far slopes are closed forest too. Trunks within 60 m of the road stop a car. Dwarf pine, grass, flowers and fallen stones follow the same maps.
- The ground is pale limestone, scree and gravel, meadow and forest floor, where the photo has them, near and far alike. Steep banks are rock instead of stretched grass.
- Stone walls hold the road up where the ground falls away beside it, 7.2 km counting both sides, in place of the dark jagged panels. The insides of the hairpins have boundary stones: a car no longer fits across any of the 44.
- Mountain sides no longer flash open for a moment: the two versions of a piece of ground now change places in the same frame. Near and far ground bend into each other, without the dotted skyline.
- On Vršič the loading screen stays until the mountains are up. They came 1.7 s after it, and the trees out there hung in the sky.
- The road between 2,090 and 2,170 m and on the bridge at 2,468 m is moved by up to 1.1 m onto the road in the photo.
- The corner sign on Vršič warns of the next bend while still in this one, only of bends under 60 m radius, on a dark ground. The round map shows 260 m instead of 420.
- A track whose files are damaged now says so on the screen.

Checks and cost of the second round.

- New `--terrain-test` walks a whole track. On Vršič: 35,100 looks at pieces of ground, never none shown and never both; no gap below the road's edge; the nearest trunk 1 m from the asphalt.
- The automatic driver takes 16:25.3 on Vršič, with no resets. The coast's splits are the same to the thousandth, and its files are untouched.
- Ultra in heavy rain at night, 3440x1440, one after the other with the PC in use: Vršič 128 fps twice (slowest 1 %: 106 and 109), the coast with busy traffic 113 twice (84 and 78). To the first picture 9.5 s against 6.3 to 7.0 s; the longer wait is the forest, the walls and the mountains. The track's files are 28 MB, the new textures 16 MB.
- Not done: buildings, road signs, parked cars, traffic and mountain sounds on Vršič; the second steel bridge beside the road at 2,468 m; running water.

Third round: huts, signs, traffic and mountain sounds.

- 30 buildings along Vršič stand where the map has them, most of them as high as the laser scan saw them (six heights are assumed, the chapel's among them): the Russian chapel, Mihov dom, Koča na Gozdu, Tonkina koča, Erjavčeva koča, Tičarjev dom and others, with stone or white ground floors, dark timber, shutters, and some windows lit at night. They stop a car.
- Car parks on the pass and at the huts, with parked cars, and the second steel bridge at 2,468 m, which the aerial photo shows. Streams run in 16 real stream beds, some of them only when it rains.
- 68 road signs in the Slovenian manner, and marker posts of the European kind. Numbered boards stand at the hairpins, 3 to 48 on this stretch, counted from Kranjska Gora as on the map. Signs and posts give way as on the coast.
- Traffic on Vršič: few cars, slow, each in its half of a road that is 5 m wide in places, braking for the bends. All cars there have white plates with a blue strip. The Traffic setting changes how many there are.
- In place of the sea: wind that grows with height and on open ground, birds in the forest by day and none at night, water near the streams, cowbells at the meadows, and the rumble of cobbles under the tyres.
- Beeches have limbs and gaps instead of a smooth ball, trunks are thinner and darker, grass grows in clumps and is greener, steep banks no longer show streaks, and the shade under the trees is no longer close to black. The sun and the moon take the path they have in Slovenia.
- On steep ground the camera moves closer where a bank would come between it and the car.
- Put back on the road in another place, the car on Vršič had no splashes from puddles any more. Fixed. A piece of ground still being worked out is now waited for before a car is put down on it.

Checks and cost of the third round.

- The knock and traffic tests run on Vršič too. The traffic test looks for cars overlapping each other, walls, rails and trees; the knock test also drives into the twelve steepest banks at 90 km/h. New `--place-record=<folder>` records the sounds of places and measures them.
- The automatic driver takes 16:25.3 on Vršič and 8:44.727 on the coast, as before. All tests pass on both tracks.
- Shade under the trees, by day on a scale of 255: the darkest tenth of the picture at 900 m is at 23 instead of 9, at 2,300 m at 13 instead of 4 (the coast: 28 to 67).
- Ultra, FSR 4, heavy rain at 23:00, busy traffic on both, 3440x1440, one after the other with the PC in use: Vršič 119 to 129 fps, the coast 109 to 114. Graphics card 7.3 to 7.6 ms against 8.4 to 8.5. The slowest 1 % moved about with what else the PC did: 78 to 98 fps against 45 to 85, and in one run on Vršič 26 because of 1.4 seconds of slow frames that did not come back in five more runs; the cause was not found.
- To the first picture 9.3 to 10.6 s against 6.1 to 7.2 s; it was 9.5 s before this round. Trees, car parks and distances to the road are kept in `user://cache` after the first start, which takes about 3 s longer.
- Not done: motorbikes (the game has no parts for them); seven buildings and ruins without a roof in the scan; the Russian chapel and Poštarski dom are there but trees or the slope hide them from the road. Speed limits and warning signs stand where they make sense, not where the real ones are known to be. Sounds were measured, not heard.

Fourth round: the roadside.

- The ground beside the road is worked out every half metre instead of every two. Banks and the foot of walls stood up in rows of teeth, because neighbouring points of the old grid lay at the top and at the foot of a step by turns. What a car touches is made of the same numbers as what is drawn. `ground.bin`, 14 MB, is new in the track's files.
- Steep banks have ledges, hollows and ribs, rock that breaks through the turf, and moss and needles lying on it, in place of flat pale strips.
- Dwarf pine is a low, dark, tangled mat that follows the slope, without the pot-like foot. Larches are light green and airy with drooping boughs. Spruces no longer show a smooth core between their boughs.
- Trees keep clear of the start gate, the barrier at the end, rails, posts, bridges and the space above the road.
- Car parks are level with the road where they join it: no more gravel over a mound at 1,750 m and no ragged edges on the pass. 70 parked cars instead of 47, 34 of them on the pass instead of 18.
- The bridge between 5,814 and 5,900 m has posts at the ends of its walls.
- High walls in the shade are no longer nearly black. New key `bounced_light` in `track.json`; the coast keeps its light.
- Traffic no longer drives into a car that stands in a hairpin. Drivers looked at distances along the road, which say little where two cars stand at an angle; they now look at the ground each car covers on its way past, wait where there is no room, and wait for someone who is already coming round. They only cross over for something that stands still.
- Traffic no longer digs its nose into the road in steep hairpins, which counted as a crash.
- One frame of 21 to 31 ms, always at the same place on Vršič, is gone: the physics engine put all the tree trunks of a piece of ground together again for each single one.
- Hairpins: 46 of them have a numbered board, 3 to 48. The 44 in the first round are the bends tighter than 24 m radius; four with a board (5, 9, 21, 31) are wider than that, and two tight bends have no board.

Checks and cost of the fourth round.

- `--terrain-test` walks both sides of all 15 km for teeth, compares what a car stands on with what is drawn at 38,430 places (0.09 m apart at most), and looks at 48 hairpins. On the state before this round it fails with 948 places where the ground was too low and 405 teeth.
- `--traffic-test` puts the player into 94 places in hairpins, in both lanes: 470 cars came, none touched the player or another car. The code before this round fails it.
- The cowbell check in `--place-record` compares the meadow with and without its cows (6.5 to 6.9 dB apart), so it can fail now.
- All tests pass on both tracks. The automatic driver takes 16:25.358 on Vršič and 8:44.727 on the coast, as before. The coast's pictures differ from before by no more than two runs of the same version differ.
- Ultra, FSR 4, heavy rain at 23:00, busy traffic, 3440x1440, one after the other with the PC in use: Vršič 118 to 122 fps (slowest 1 %: 80 to 93), the coast 112 to 114 (65 to 78). Before this round Vršič had 129 in the same test: the finer ground and the plants cost about 7 %. On the pass, the slowest part, 112 fps.
- To the first picture 7.8 to 8.6 s on Vršič instead of 9.8 to 10.9, and 6.3 to 6.4 s on the coast instead of 7.3 to 7.8. Without the kept files of an earlier start: 9.8 and 7.1 s.
- Not done: one frame of about 65 ms near the start of the coast's benchmark, which was there before this round. High walls in the shade still have a dark strip at the very edge of the picture, moss ends in small jagged steps on some rock faces, and walls look speckled under glancing headlights. Judged from pictures and measurements only.

Found by driving it:

- Bits thrown off in a crash hung in the air when the road went downhill, and sank into the ground uphill. All of them came down to the height of the road under the crash. Each one now looks for the ground on its own way, on both tracks. `--crash-test` checks it on the steepest stretch: before, 44 of 45 bits were off the ground on Vršič, by up to 2.7 m, and 43 of 45 on the coast, by up to 1.2 m; now none.
- Not done: past a rail above a cliff (9430 m), 2 of 45 bits still ended 0.4 m off the ground, about 50 m below the road.
- The chase cameras tilt with the road, on every track. They stayed level before, so on the steepest way down on Vršič (16 %) they looked up at the car by 3 degrees, and on the steepest way up they looked down on it by 15, instead of 6 on the level. Now it is 6 everywhere; `--crash-test` checks it. They follow the wheels and not the body, so braking does not move them, and turn by 6.5 degrees a second at most over both whole tracks. The bumper camera already followed the car.

Fifth round: what the check of the fourth found.

- Dwarf pine is made of bushes with needles, twigs and creeping stems, instead of a flat mat with a torn edge. It costs the graphics card as much as the old mat, 0.79 ms at the pass against 0.77.
- The edge between turf, moss and rock no longer runs in small teeth or breaks off in a straight line. It followed the corners of the ground's grid; it now follows a smooth map of how steep the ground is.
- Trees on steep ground stand in it on their downhill side too. `--terrain-test` checks it: 234 of the trees near the road had their foot in the air, now none of 5,568 has.
- The stream at 2,153 m runs over stones without stripes, the ribbed rock under the bridge there is gone, the car parks on the pass have clean edges, and larches are finer.
- No black strip beside high walls at the edge of the picture. New key `corner_shade` in `track.json`; the coast keeps its shade.
- Vršič starts faster than the coast from the second start on: 5.0 to 5.1 s to the first picture instead of 7.9 to 8.3, the coast 6.3 to 6.6. Walls and what stands around the start are kept in `user://cache` too, about 105 MB for this track.
- "Back to road" could put the player into a passing car on a narrow road and throw both over: in 5 of 60 tries with a car made to pass there. Whatever is in the way is now moved first, on both tracks. `--traffic-test` checks it: 48 times on each track, the car stays upright.
- All tests pass on both tracks, except that the check in `--sound-record` that the engine layers keep in step fails now and then on the coast, before this round too: 0.046 to 0.072 of a cycle apart in 13 recordings, where 0.06 is allowed. Nothing about the engine's sound was changed. The automatic driver takes 8:44.727 on the coast, as before, and 16:25.391 on Vršič instead of 16:25.358: the ground beside the road, which a wheel touches for a second, has changed a little. The coast's pictures from a fixed camera differ from before by no more than two runs of the same version differ.
- Ultra, FSR 4, heavy rain at 23:00, busy traffic, 3440x1440, one after the other with the PC in use: over the pass 105 to 112 fps (slowest 1 %: 68 to 81), before this round 102 to 110 (66 to 72), a stretch of the coast 108 to 110 (79 to 83). In the usual 30 s benchmark Vršič has 120 (88 to 94) and the coast 114 (77 to 82).
- Not done: a first start, with nothing kept, takes about 12 s, half a second longer than before, against 8 s on the coast. The pass still has slower single frames than the coast. Rock is drawn out into streaks on some steep curved faces (8,903 m, 12,000 m), tufts of grass turn black against a low sun, and some larches are still rather bright. Judged from pictures and measurements only.

Wind in the trees:

- Vršič's trees sway in three layers, in the vertex shader (`shaders/tree_sway.gdshaderinc`): the trunk leans and rocks, the boughs bob on it, and the needles tremble on the boughs. Direction and strength are the weather's own. Every tree has its own phase, gusts travel over the land from tree to tree, and the foot stays where it is.
- The shapes that throw the shadows move the same way. Needles stop at 45 to 75 m, boughs at 100 to 145 m, and the lean fades out from 300 to 600 m. Trees beyond 150 m, which are pictures, used to stand still in any wind. A picture bends in the same curve as its model, at the same moment and as far for its kind, so a tree does not shift where one takes over from the other: measured on two trees, the trunks were up to 3 m apart in a storm before that was so, and 0.12 m after.
- A storm leans the trees nearly three times as far as before; calm air still moves them a little.
- Gusts have motion vectors, on both tracks and for every plant. The engine draws a frame's motion by running the shader again with the last frame's TIME, but the wind was a value of the present frame in both, so FSR 4 did not know of the part of the movement that gusts make. `scripts/world/wind_clock.gd` hands over how the wind changes and the moment it belongs to. The coast's plants move as they did.
- Checked by moving a picture along its vectors and comparing it with the next, with the gusts sped up: 3.5 grey levels were left of a change of 10.7, with this frame's wind in both 10.1.
- The graphics card needs about 0.07 ms more a frame on Ultra with FSR 4 at 3440x1440, the mean of four places and three runs: calm 7.69 to 7.76 ms, windy 8.14 to 8.21, storm 8.18 to 8.24. Whole frames on a driven stretch: 7.63 to 7.71, 8.33 to 8.49 and 8.39 to 8.40 ms. Bending the pictures as well costs about 0.08 to 0.16 ms more (mean of two runs each: calm 7.69 to 7.79, windy 8.13 to 8.21, storm 8.19 to 8.35, one of its runs with something else on the card).

No more freezes on the first start of a new version:

- The first race after installing a new version froze for seconds: 9 to 10 s when it began on Vršič and twice 5 to 8 s on the coast, then again several times for up to 2.7 s in the first minute. The graphics card has to compile a small program for each new material, and the driver keeps the results for each copy of the game apart, so a new folder starts from nothing.
- The engine does compile ahead of time, but for the MSAA level in the project settings (4x). FSR 4 switches MSAA off, so nearly all of that was for nothing, and the game stopped to compile again, one after the other, when things were first drawn. The project setting now follows the level in use (`Save.apply_msaa`), and so does the puddle mirror. This holds for every material, also of cars and tracks still to come.
- What the race and the menu start with is drawn once behind the loading screen, which now says "Compiling shaders...". What comes into view later is compiled in the background and shown when it is ready, up to a few tenths of a second late on a first start, instead of stopping the game (`draw_new_surfaces_when_compiled`).
- Measured on a first start with nothing kept by the driver, Ultra, FSR 4, 3440x1440: the longest frame of the first 60 to 80 s of a race 65 ms on Vršič instead of 10.2 s and 65 ms on the coast instead of 8.1 s; in changing weather 86 and 55 ms. That frame is under the countdown and is there on later starts too (44 ms). Without an upscaler, with MSAA 4x in heavy rain: 77 ms.
- A first start also loads faster: about 29 s on Vršič instead of 75, and 24 s on the coast instead of 71. Later starts are as before.
- `--upscaler-test` checks that the two levels agree. The automatic driver takes 8:44.727 and 16:25.391, as before.
- Not done: with FSR off and heavy rain one frame of about 145 ms remains under the countdown, on every start, before this change too. Measured with the engine's editor build, hidden, not with a packaged game.

Puddle reflections that jumped:

- The image of cars, fences and posts in puddles jumped and tilted as the car went along, on both tracks and most of all on the twisting way up Vršič. The mirror took its angle from the nearest point of the road, so it snapped to a new one at every point: every metre on Vršič, by up to 1.7 degrees, and every two metres on the coast, by up to 0.6. It now turns smoothly from one to the next.
- One mirror cannot be right for a whole bending road, so each spot of water now looks up what it would see the way the road lies there. The screen reflections of hills and trees in puddles follow the same angle, also with the mirror option off.
- Worked out for 5 km of both tracks, at 3440x1440 with a step every 5 cm: the image of a rail 8 to 14 m ahead jumped by more than 4 pixels 92 to 97 times in 100 m on Vršič, now 5 to 12 times; on the coast 14 to 15 times, now never. The car's own tail lamps in the water: 71 to 91 times on Vršič, now 10 to 17; on the coast 11 to 16, now never.
- New `--mirror-test` follows the mirror along the whole road. It passes on both tracks.
- It costs nothing that can be measured. Ultra, FSR 4, heavy rain at 23:00, busy traffic, 3440x1440, three hidden runs each with the PC busy with other work: the graphics card needs 8.65 ms a frame before and 8.76 after on the coast, 8.86 and 8.67 on Vršič. The frame rate itself says nothing in such runs.
- Not done: in tight bends on Vršič small jumps are left, worked out at up to 15 pixels for the car's own lamps. The rail numbers are calculated, not measured in pictures; pictures were compared at the first hairpin, at 1.5 and 3.6 km and on the coast.

Modelled cars, first two:

- The Corsaire T4 has a real body instead of a shape made of a few hundred flat pieces: curved panels with gaps between them, glass in rubber frames, lamps with reflectors behind their covers, wheel arches with depth, slotted wheels with brake discs, wipers, mirrors, a boot wing and an interior. It is as long, wide and high as the car it was drawn after to within 2 cm. It drives exactly as before: the automatic driver takes 8:44.727 on the coast.
- A second car, the Halden RS, can be driven with `--car=halden_rs`. There is no choice of car in the menu yet, and its handling and sound are not its own yet.
- Dents fold broad patches of the panels, lamps and trims together, and number plates bend away in one piece with their writing on them. They are worked out beside the game: a knock costs the running frame less than 0.1 ms, and shows about a tenth of a second later.
- The ghost shows the outside of the car only, clearer in the middle and denser at the edges.
- Paint is deeper, under a sharp clear coat, and keeps its colour from every side. The blue strip on the plates on Vršič no longer runs into the letters. Cracks in the glass are drawn finer, with soft edges.
- Lamps have depth: headlights are dark glass with a reflector behind it until they are switched on, tail lamps and indicators show fine prisms with a bowl behind them. The rear plate is lit at night.
- The models are made by a script from formulas, with no downloaded parts: `tools/carbuilder/`, with a guide for adding a car. Two simpler versions of each take over from 16 and from 55 m. 117,000 (Halden) and 124,000 (Corsaire) triangles from close up, 5 MB a car.
- A car body from a mod needs no simpler versions; what there is stays in view at any distance. In traffic it is shown in its middle version. A `look.json` with mistakes in it gives a warning instead of errors.
- `--car-test` checks size, stray points, lamps, plates, wheels in their arches, dents and repairs of every car with a model. `--car-shots` takes pictures of it from around it.
- Speed on Ultra with FSR 4, heavy rain at 23:00, busy traffic, 3440x1440, alternating with the version before, other programs running. First version of the models: 108, 104, 102, 102 fps against 108, 107, 108, 107 in one series, 111, 108, 109 against 110, 109, 110 in a second, and 108.7 against 110.6 on average in an independent check. Now, with about a third fewer triangles: 106, 100, 104, 113, 109 against 108, 104, 107, 109, 111, on average 1.3 % less; a first pair for warming up, 95 against 105, is left out. The graphics card needs 0.07 ms more. Starting takes about 0.1 s longer.
- A full car model from a mod, shown by all the traffic: 126, 126, 127 fps against 128, 127, 127 without it.
- After a second check: the Corsaire's wheels keep their slots from up close to 55 m, and every lamp, fog lamps too, is there from any distance, on both sides. Its door mirrors are smooth, and its front bumper runs level into the wing at the wheel. Headrests are cushions on two posts.
- Silver is a metallic paint: bright towards the light, dark away from it. Headlights that are off no longer burn out white in the midday sun, black trim stays black there, and side windows mirror the clouds without square patches. The sun leaves no glint on the glass.
- The model builder stops if a cut removes nothing or a lamp is lost in one of the simpler versions, and `--car-test` counts the lamps too: on the models before this round it finds seven missing.
- `--car-cost=<seconds>` with `--drive-test` measures what each part of the player's car costs to draw, by switching it off and on every few frames.
- Speed after this round, same test, six alternating pairs: 103, 104, 104, 102, 102, 101 fps against 104, 104, 104, 103, 102, 103 of the version before the models, 0.7 % less on average and never faster. The graphics card needs 0.1 ms more, the processor no more than before. Drawing the whole car costs 0.1 to 0.15 ms of a 10 ms frame; no single part of it costs enough to be told from chance, so nothing was taken out except needless triangles inside. An independent check of the round before had found 3.1 % less; that did not show again.
- Not done: below the door trims, bare paint shows inside if one looks in from close up. Traffic and parked cars look as before. The near Corsaire is a little over the planned 120,000 triangles. From more than 55 m away the outlines are rough if one zooms in. Nothing uses the place of the exhausts yet. Judged from pictures and measurements only.

Modelled cars, three more:

- Three more cars can be driven with `--car=`: the Halden 1600 (`halden_1600`), a plain four-door saloon with 102 hp and rear-wheel drive; the Corsaire 16S (`corsaire_16s`), a five-door with skirts, a vent in the bonnet and a tail spoiler; and the Corsaire Mistral T (`corsaire_mistral`), a small, upright turbo with wide arches and deep bumpers. Both Corsaires drive their front wheels. Each has its own wheels, lamps and interior, and is as long, wide, high and long between the axles as the car it was drawn after to within about 2 cm.
- The automatic driver finishes the coast with each: 9:25.636 in the Halden 1600, 9:08.128 in the 16S, 9:02.051 in the Mistral. The Corsaire T4 still takes 8:44.727, and the files of the two earlier models have not changed.
- 101,000 to 107,000 triangles from close up, 44,000 to 46,000 from 16 m, 10,000 to 12,000 from 55 m, under 5 MB a car.
- `--car-test` measures a number plate that leans with the tail along its own slope, and looks for tail lamps behind the rear axle instead of at a fixed distance, which a short car cannot reach.
- Not done: no choice of car in the menu, and no sounds of their own. The handling is a first version: in `--autotest` none of the three reaches the 200 km/h and the 215 km/h top speed asked of the fast saloon (182, 203 and 203 km/h), and the Halden 1600 takes 9.8 s to 100 km/h where 9 are allowed and hardly slides on the handbrake. The speed of the whole game with these cars is not measured yet. Judged from pictures and measurements only.

Modelled cars, the fast three:

- Three more cars can be driven with `--car=`: the Falkner Turbo (`falkner_turbo`), an early-80s coupe with its engine behind the rear wheels, very broad rear arches and a tray spoiler with a rubber edge; the Vesari Quaranta (`vesari_quaranta`), a low mid-engined car with a full-width rear wing that is one piece with the body, folding headlamps and the engine to be seen under a clear cover; and the Velebit Burja (`velebit_burja`), an electric hypercar with hollow flanks, a big fixed wing, thin lamps and one gear. All three have their own wheels and interior, and are as long, wide, high and long between the axles as the cars they were drawn after to within 2 cm.
- The Vesari's lamps rise when the headlights are switched on, and the beams come from the raised lamps. Off, they lie flush. This holds from any distance, for the ghost and for a dented car. A mod does the same with a node `popup` in its model and a hinge in `look.json` (see `MODDING.md`).
- The automatic driver finishes the coast with each, without a reset: 8:34.623 in the Falkner, 8:20.680 in the Vesari, 8:04.139 in the Velebit. The Corsaire T4 still takes 8:44.727.
- Triangles with wheels, from close up, from 16 m and from 55 m: Falkner 118,000, 49,000 and 14,000, Vesari 113,000, 51,000 and 12,000, Velebit 92,000, 45,000 and 13,000. 4 to 5 MB a car.
- Rear lamps that are off no longer look lit when the sun shines on them: in the Mistral's lamp at 11:00 0.9 % of the picture is nearly burnt out, before 18 %.
- Silver bumpers and lower sides have the colour of the rest of the body instead of looking like a second, darker paint.
- The Corsaire 16S has smoked grey cells for its rear indicators, bright strips in its bumpers and a smoother line over the rear wing, and is as wide as the real car at the front too. The Mistral's rear bumper has a tighter corner and its black strip runs to the arch. The Halden 1600 has a clean crease beside the tail lamp, and the Corsaire T4 no wrinkle in the corner of its front lip.
- A marker post struck at the very edge of a car flew up to 1.6 m high and for up to 1.9 s. Posts now go down lower and settle sooner, and none stays standing on its end: in 216 hits with all eight cars at most 1.1 m and 1.3 s.
- A glancing crash with an oncoming car that was over within one step of the physics had no sparks and left no dents. It has them now.
- Tests: `--ghost-test` works with every car. `--knock-test` strikes posts 8 cm inside the car's own edge instead of at a fixed place (`--corner=<metres>` tries another), and takes another post where the ground alone throws the car about differently from run to run. `--car-test` measures the bumpers too, allows 2 cm in width again and counts folding lamps. `--crash-test` says how many hits were shown. Car, ghost, knock and crash test pass with all eight cars, the knock test on Vršič too.
- Speed on Ultra with FSR 4, heavy rain at 23:00, busy traffic, 3440x1440, in the Corsaire T4, thirteen pairs alternating with the version before the models, another project using the PC throughout: the middle one of the differences is 0.5 % less (average 0.8 %, single pairs from 5.5 % less to 3.3 % more), 102 to 112 fps in both. The graphics card needs 0.05 ms more. With the new cars, three rounds: Falkner 108, 106, 99 fps, Vesari 99, 106, 103, Velebit 104, 102, 101, Corsaire T4 beside them 106, 104, 105, with the same time on the graphics card. The menu is up about 0.4 s later than before the models, two starts each.
- Not done: no choice of car in the menu, and no sounds of their own. The handling is a first version: the Vesari reaches 100 km/h in 3.0 s, more than a second sooner than the real car, and in `--autotest` it and the Velebit are quicker (3.0 and 2.0 s) and faster (313 and 414 km/h) than its fixed limits allow. The Vesari has a dark wall where the rear cabin window should be, and dark metal louvres instead of clear ones. The Falkner's front wheels stand 2.4 cm closer together than the real car's. From more than 55 m away the outlines are rough if one zooms in. Judged from pictures and measurements only.

Modelled cars, how they drive and sound:

- The seven new cars drive like their kind. The Halden 1600 is gentle. The Corsaire 16S and the Mistral run wide on the throttle and tuck in when it shuts. The Halden RS slides on the throttle and can be held there. The Falkner's tail comes round if one lifts in a bend, and a pad catches it. The Vesari is brutally fast once its turbos have spun up. The Velebit, now called Velebit Burja R, pulls at once, on all four wheels, in its only gear.
- Measured on the level, with the real car in brackets, to 100 km/h, top speed and braking from 100 km/h:
  - Halden 1600: 12.6 s (12.7), 183 km/h (191), 40.0 m (43, estimated)
  - Corsaire 16S: 9.0 s (8.5), 205 km/h (212), 38.6 m (42, estimated)
  - Corsaire Mistral T: 8.2 s (8.0), 201 km/h (204), 39.3 m (43, estimated)
  - Halden RS: 6.5 s (6.7), 236 km/h (235), 37.1 m (39.5)
  - Falkner Turbo: 5.4 s (5.4), 260 km/h (260), 38.5 m (41, estimated); to 200 km/h 19.0 s (19.7)
  - Vesari Quaranta: 3.9 s (4.1), 324 km/h (324), 34.8 m (37.3); to 200 km/h 11.1 s (11.0)
  - Velebit Burja R: 1.8 s (1.8), 414 km/h (412), 26.6 m (29.1); to 200 km/h 4.2 s (4.4), to 300 km/h 8.7 s (8.7)
- Turbo lag: at full throttle from the middle of the revs in third gear the Mistral has four fifths of its pull after 0.35 s, the Vesari after 0.62 s, the Falkner after 0.65 s. The cars without a turbo have it after 0.02 s.
- The Halden RS and the Vesari can be held sideways on the throttle for the whole 5 s of the test.
- The handbrake swings every one of the new cars round by 37 to 88 degrees from 72 km/h; the Halden 1600 hardly slid before.
- Each new car has its own engine sound: a plain four, a bright sixteen-valve four, a coarse small turbo, a racing four, an air-cooled flat six with its fan, a V8 with two turbos and the whine of electric motors. Turbo whistle and sigh are heard only where there is a turbo. The electric car has no gear changes and no limiter, and is all but silent at a standstill.
- Pulling hard and at top speed the new cars are within 1.3 dB of the Corsaire T4 in recordings. Loudness at a held top speed varies by 0.4 to 0.7 dB and does not repeat evenly.
- In the electric car the round instrument shows how much of the power is in use, in tenths, and to the left of nought how hard the motors hold the car back. The gear reads D.
- The Corsaire T4 drives as before (the coast in 8:44.727, Vršič in 16:25.391) and its sound files have not changed. In some starts the layers of its engine began up to a third of an engine cycle apart and took seconds to come together. All cars' layers now start together: at worst 0.05 of a cycle in five recordings of the Corsaire T4.
- The automatic driver finishes both tracks in all eight cars without a reset, coast and Vršič: Halden 1600 9:29.613 and 17:27.197, Corsaire 16S 9:10.347 and 16:51.174, Mistral 9:07.070 and 16:38.494, Halden RS 8:52.856 and 16:20.793, Falkner 8:40.952 and 15:50.712, Vesari 8:25.757 and 15:39.540, Velebit 8:05.653 and 15:17.460. The new cars are up to 6 s slower on the coast than in their first version, as they are no longer quicker than the real ones.
- At 412 km/h along the whole of both roads there is always ground under the car and beside it, the camera keeps up, and traffic is put back on the road at least 275 m away. The car stays in one piece and above the ground after hitting a parked and an oncoming car and after leaving the road.
- Tests: `--handling-test` measures all of the above for a car, `--fast-test` is the one at 412 km/h. `--autotest` takes its limits from the real car's figures in `car.json`, within a tenth, where there are any, and brings slow cars to 72 km/h before the handbrake turn. `--sound-test` works with every car. `--sound-record` also records lifting off. New entries of `car.json` are described in `MODDING.md`.
- Not done: no choice of car in the menu. Four of the seven braking distances are estimates, as no measurement of the real cars was found; the Vesari's comes from a weak source and the Velebit's from the standard version of the car. The Falkner and the Velebit cannot be held in a slide on the throttle alone. Hitting something at 412 km/h beside the road can throw the car up to 60 m high. The sounds are judged from measurements, not by ear, and the handling by a scripted driver, not with a pad in hand.

Modelled cars, after the check of the fast three:

- Vesari Quaranta: the opening behind the front wheels has clean edges instead of black saw teeth, the rear edge of the wing is even, and the engine cover is one clear sheet with slots in it, through which the engine shows; before, dark slats stood up on it. A dented grille stays black, where it used to turn white.
- Falkner Turbo: a broken, glinting lump on the front of both door mirrors is gone. No daylight shows between the front wing and the bumper any more. The five petals of the wheels can be told from the hollow behind them, the rear tray is thinner and rounded at its tips, the bumper guards are shorter, and the band between the rear lamps reads red by day. The front wheels stand as far apart as on the real car, 1.432 m instead of 1.408; the wheel openings are 2.2 cm higher for it, and at full lock 9 mm stay free.
- Velebit Burja R: the headlamps sit deep under their cover instead of standing out of it, painted corners curl into the mouth from below, the rear plate can be read beyond 55 m too, and the paint is a paler, greyer green with metal in it. A car's data can now say how much metal is in its own paint (`paint_metal`).
- Corsaire 16S: the front bumper runs into the wing in one clean line over the wheel, where a wavy ridge showed in light from the side.
- A parked car that is hit always shows sparks, dents and noise. Before, it could stay silent, at 59 and at 94 km/h for example. A struck marker post that comes to stand on its end tips over sooner.
- Tests: the crash test brushes past an oncoming car 96 times at 79 to 216 km/h and needs each crash to show; with the traffic cars of before the last fix it fails in seven of the eight cars. The knock test holds one gear and asks more of the ground on Vršič before it blames a post. The rejoin test gives slower cars more time.
- Not done: the tips of the Falkner's tray curl up less than the real one's. The Velebit's side intake has a ragged edge beyond 55 m if one zooms in. Judged from pictures and measurements only.

Other vehicles:

- The traffic, the parked cars and the boats are proper models now. Before, four plain shapes were drawn by code: a saloon, an estate, a hatchback and a van, all on the measurements of the player's car.
- Eight vehicles drive and stand about: a saloon, a hatchback, an estate with a roof rack, a tall little city car with chrome bumpers, a short off-roader, a delivery van, a camper with a high roof and an awning, and a flat-nosed lorry with a canvas cover. The lorry keeps to the wide coast road and never parks. Each has its own colours, two kinds of wheel, seats and dashboard behind the windows and, when it moves, a driver. Seven in ten saloons and six in ten hatchbacks have black bumpers.
- Head, tail, brake and indicator lamps, dents, cracked windows, number plates (Slovenian ones on Vršič) and repairs work as before. A plate stays in one piece when the car is dented, instead of sinking into the bumper.
- A sailing yacht, a motor cruiser, a fishing boat and a container ship are at sea in place of the simple hulls. The colours vary as before.
- From 22 m and from 75 m simpler versions take over. A near one has 24,000 to 41,000 triangles without its wheels, one beyond 75 m 4,700 to 7,600. Drawing takes less work than before all the same, as everything black, grey or inside is one piece and all lamps are another: 1,945 draw calls instead of 2,388 in busy traffic on the coast, and 2,239 instead of 2,673 among some 65 parked cars at the top of Vršič.
- Speed on Ultra with FSR 4, heavy rain at 23:00, busy traffic, 3440x1440, alternating with the version before all the new cars: on the coast 0.9 % more, 0.3 % less and 0.6 % more frames in three pairs, on Vršič 0.8 % more, 0.5 % less and 0.1 % less. The graphics card needs 0.05 to 0.08 ms more. A fourth pair on the coast does not count: the older version stopped with a graphics driver reset in it. The comparison was ended there, so it rests on few pairs.
- The start takes 0.2 s longer than before all the new cars (three pairs: 0.75 and 0.20 s longer, 0.06 s shorter). With the engine's caches emptied, the first dent takes 11 to 13 ms instead of 18 to 32, and the first vehicle of each kind at most 14 ms. In a minute's race from such a start the longest frame was 32 ms on the coast and 36 ms on Vršič, before 51 and 56 ms. The vehicles add 18 MB to the package, all the new cars so far 81 MB.
- A car waiting in a hairpin stands in its own lane. It could stand nearer the middle, and one coming the other way brushed it.
- Tests: `--car-test` checks every one of the vehicles and boats for size, stray points, lamps in all three versions, wheels in their arches, dents and plates. The crash test takes `--other=<name>` for the car that is hit. Traffic, crash and knock tests pass on both roads with the slowest, the first and the fastest of the player's cars.
- Not done: the boats have no lights at night. The faces of the drivers are plain. The simpler versions have slightly uneven window edges if one zooms in on them. The vehicles follow the style of their time, not particular cars, so their measurements and weights are estimates. Judged from pictures only.

Modelled cars, after the check of how they drive:

- Falkner Turbo: whoever lifts in a bend has time to catch it. The tail steps out by 1 to 6 degrees at 60 to 220 km/h, wet or dry, and in fast bends it is back within 4 s by itself; before, it went right round at 97 km/h and faster, also for a driver who answered after 0.3 s. Staying on the road counts for more here than a big swing.
- Halden RS: full throttle from rest in heavy rain with the wheels turned a little spins the wheels and swings the tail by at most 26 degrees in the first five seconds. Before, the car turned right round. The Vesari Quaranta takes 4.1 s to 100 km/h instead of 3.9 (the real car 4.1).
- Corsaire 16S and Mistral: lifting in a fast bend swings the tail by at most 12 degrees instead of 50 to 68. They still tuck in.
- Rain is felt in the brakes of the new cars. From 100 km/h, dry, rain and heavy rain: Halden 1600 40, 44 and 47 m, Corsaire 16S 39, 43 and 46, Mistral 40, 43 and 46, Halden RS 37, 40 and 43, Falkner 39, 43 and 47, Vesari 35, 39 and 41, Velebit 27, 30 and 32. The Corsaire T4 is unchanged at 33, 35 and 39.
- The Falkner's rear tray has clean side edges instead of torn ones. The Velebit's two small lamps on each side are lenses in dark bowls by day, where white balls stood out.
- The automatic driver finishes both tracks in all eight cars without a reset, coast and Vršič: Corsaire T4 8:44.727 and 16:25.391, Halden 1600 9:29.613 and 17:27.197, Corsaire 16S 9:10.356 and 16:51.124, Mistral 9:07.070 and 16:38.480, Halden RS 8:52.936 and 16:24.190, Falkner 8:40.969 and 15:50.923, Vesari 8:26.034 and 15:40.875, Velebit 8:05.653 and 15:17.460.
- Tests: the handling test lifts off in bends of 30 to 300 m, dry and in heavy rain, with drivers who answer late, and pulls away at full throttle on wet roads. The weather test works with every car and always ends; it measures the wind for the Corsaire T4 as before and allows the lighter or higher cars more, as long as a light hand holds them in their lane. The rejoin test gives more throttle uphill, as a driver would, and passes on Vršič too. The crash test brushes past an oncoming car 480 times and also scrapes and knocks a parked one. The knock test stands posts on their foot and on their head and wants them over within a second: the slowest takes 0.75 s, with the posts of before they were made to tip over 3 s and more. The fast test limits how high a car may fly to 90 m, and one it hits to 45 m.
- Not done: a scripted driver who takes bends at nine tenths of the grip and answers every slide late and with all the stick still has to be put back on the coast road 2 to 7 times with the Falkner (2 to 5 in six runs, and 3, 7 and 3 with a somewhat faster driver of that kind; 10 to 12 times before). The nose ducts of the Vesari are still a little frayed from close up. Judged by scripted drivers and from pictures, not with a pad in hand.

Modelled cars and other vehicles, after the second check:

- Backing up in a straight line works in every car. The Falkner, the Corsaire 16S, the Mistral and the Halden RS were thrown round at about 11 km/h, by 31 to 180 degrees, with the wheels straight; it also happened when slowing down out of reverse and after a knock that sent the car backwards. All eight now stay straight to within a tenth of a degree, dry and wet.
- Halden RS and Vesari Quaranta in rain: full throttle from rest with the stick a quarter over no longer swings them round at 60 km/h. The Halden RS swings by 24 degrees if nobody answers and by 17 if someone does after 0.3 or 0.5 s; before, it went right round. The Quaranta swings by 4 degrees instead of 78. In the dry their times to 100 km/h are the same.
- Other vehicles: after a knock in the side no black piece of floor stands out of the sill, on any of the eight. The rear plate keeps its frame and all of its writing after a knock from behind. No daylight shows through the wheels from low down.
- The hatchback's grille has a straight lower edge, the city car's doors are smooth below the windows, and the windows no longer jump between white glare and dark at 75 m. The lorry's canvas has a straight edge, the van and the camper have a clean corner behind the rear wheel, the van's rear doors have a line between them, and the drivers have a neck, a nose and ears.
- Traffic cars do not drive inside each other any more. One that is put back on the road looks for a free place on the coast too, and cars far from the player keep their distance as well; there a faster one used to drive into a slower one and stay in it.
- Parked cars by the houses on the coast and on the car parks of Vršič stand on all four wheels on sloping ground: at most 10 cm off it, before 22.
- A bit of wreck that comes to rest at the very edge of the road lies on it. It could hang in the air beside it, up to 0.4 m high.
- Tests: the handling test backs up and gets knocked backwards in every car, and pulls away for ten seconds instead of five (`--only=back`). The fast test passes with all eight cars on both roads. It holds its aim until the cars meet, because on a banked mountain road it could slip past the other one, and it counts height from the road or the start instead of from the valley floor: at most 25 m after a hit and 60 m off the road, before 45 and 90. The car test looks at sills, plates and wheels after knocks. The crash test drops bits along the road's edges, the traffic test drives 15 km looking for cars in each other, and the knock test looks at the vehicles the game uses instead of four old shapes and at how parked cars stand.
- Not done: small white hinges stand out a little when the back of the van is dented. The lookalikes lean towards the seventies and eighties, none is clearly from the nineties. Judged by scripted drivers and from pictures, not with a pad in hand.

Choosing a car:

- Car in the main menu goes through all eight cars with the gamepad, the keyboard or the mouse. The one under the focus stands behind the menu, on its wheels and still, and beside the list are its class, power, weight, driven wheels, 0-100 km/h, top speed and your best time in it on this track in this weather. A takes it, B leaves the one you had. It is remembered for the next start.
- The figures are what each car does in this game on a flat dry road, not the figures of a real car. The handling test fails if the menu is more than 1 % off.
- Changing takes no loading screen. The first time a car is looked at it is there after at most 0.1 s, later at once, and going through all eight no picture takes longer than 11 ms. The start of the first race after a change takes up to 0.12 s longer, for its sound and its ghost.
- Each car has a colour of its own and is offered ten that suit it. The Corsaire T4 keeps the ten there were, and the colour you had is now its colour. Opening Car colour no longer paints the car in the first colour of the list: it starts at the one the car has.
- Best times and ghosts are kept for each track, car and kind of weather. The ghost has the body of the car it was driven in, and from now on its colour too, lightened. Ghosts saved before stay pale blue. All old times, ghosts and settings belong to the Corsaire T4 and are not changed.
- At night the car is lit from the side while you choose it or its colour; it could hardly be seen otherwise. The camera steps back a metre on the Car screen, so that the longest car fits beside the list.
- Cars in the mods folder are on the list. A broken one is left out, and if the chosen car is gone the game starts with the Corsaire T4 (see MODDING.md).
- `--car` starts with a car without changing the one that is remembered, and `--windowed` keeps the game out of full screen.
- With all caches emptied, as on a first start: the longest picture was 10 ms while going through the cars, and 16 to 26 ms in the 45 s race after it, on Vršič at 3440x1440 on Ultra with FSR 4. The game is loaded as quickly as before (5.2 s; first start 13.5 s, now 13.5 to 13.9 s).
- Tests: `--car-choice-test` chooses with gamepad, keyboard and mouse, sets 48 times on two tracks in one order and looks at them in another, loads a made-up save from before there was a choice, and compares every car changed in the menu with one straight from its file. `--drive-test --through-cars` turns the car into all the others and back first: the Corsaire T4 then still needs 8:44.727 on the coast and 16:25.391 on Vršič.
- Not done: the cars' sounds cannot be heard in the menu. If the version from before this one is started with the same save folder, it forgets the chosen car and the colours of the others. Judged from pictures and scripted gamepads, not by hand.

After the third check:

- A hard knock in the side no longer pushes the inside of a car out through the door. After one of 0.3 to 0.38 m the arm of a traffic car's driver, the camper's bench, or a sill of the player's car stood outside the paint, up to 0.19 square metres of it. Now what lies behind the metal is pressed in with it, in all sixteen cars and other vehicles, from either side and after two knocks on one place.
- Corsaire 16S and Mistral can be steered in reverse with the whole pedal. They went right round from a twentieth of the stick; now they slide by at most 6 degrees up to four tenths of it, dry and wet, and stay straight on a wet road that leans to the side.
- Corsaire 16S and Mistral on a wet road: the throttle no longer takes nearly all the steering from the front wheels. A scripted driver who sees slides late and uses the pedals all or nothing had to be put back 51 and 34 times on Vršič in heavy rain, now 7 and 8 times; with the Corsaire T4 it is 10 times, with the Halden 1600 4. In the dry they still run wide on the throttle as before.
- Halden RS and Vesari Quaranta on a road that is only damp, as changing weather makes it: full throttle from rest with the stick a quarter to a half over swings them by at most 17 and 5 degrees. It was up to 61 and 55. In the dry nothing has changed, and the Halden RS still slides wide there if the stick is held at 45 % (48 degrees, 22 if someone answers).
- Other vehicles after a knock on the nose or the tail: the estate's grille goes in with its frame instead of turning into a black board, the line between the van's rear doors stays in one piece, and no paint hangs out below the bumpers of the camper and the estate. The city car's rear bumper no longer pokes through the corner of the body.
- In the menu the highlight goes along with the mouse, on the list of cars and on that of tracks, so that A or Enter takes what is shown. A mouse that only rests there leaves the gamepad alone.
- A faulty file in the mods folder for one of the game's own cars is passed over and the game's own is used; before, the game started in the faulty one. For every car that is left out a line in the log says which entry is wrong. A weight, a wheel or a gear ratio of 0 or less counts as wrong too.
- On screens of 4:3 and 16:10 the menu's camera stands further off, so that the longest car fits all the way round. Dark colours have a thin edge in the list. Two car descriptions are worded better.
- Tests: the car test knocks both sides of every car and vehicle at three places, once with 0.16, 0.3 and 0.38 m and twice with 0.2, with the driver in; with the old code it fails 36 times. The handling test reverses with steering and on a slope, and pulls away at six grips with up to 45 % of the stick. The car choice test moves the mouse and then uses the pad, counts engines and models in memory, changes away from a dented car, puts faulty files in the mods folder, and measures from the first picture on whether a car stands still: at most 12 mm on the coast and 15 on Vršič.
- Not done: the side window of the van is very slightly paler beyond 75 m. A start does not put back the springs and the engine speed, so two starts can differ by thousandths. Judged by scripted drivers and from pictures, not with a pad in hand.

Modelled cars, after Marko's first drive:

- The first dent on each kind of car no longer waits until the game has worked out what lies inside that car (up to 0.7 s): that is now done in the background once the game has loaded.
- The Wind setting reaches the strongest wind in every weather, under a clear sky too: from 100 % to 300 % it goes from the weather's own wind to 42 m/s, which is what heavy rain had at 300 %. At 100 % and below nothing has changed. What goes with the wind, such as its sound, the clouds and blown smoke, follows; boats roll and lean, gulls are thrown about, telephone wires swing out, bits and sparks of a crash are carried off, and the cows' bells fall silent. The sea stays blue under a blue sky, and its foam lies in patches and soft trails there.
- The extra wind pushes the cars as well, in every weather as hard as in heavy rain. Runs in which the setting makes it felt have best times and ghosts of their own ("strong wind"). Turned up in the middle of a run, the run counts as one of those from then on.
- On Vršič a car that had been hit sank into the road, 20 cm deep, at once and with every kind of car. Now it stands on its wheels (2 cm deep at most, as on the coast, where this did not happen).
- Tests: `--dent-time-test` times the first and the second dent on the player's car and on every kind of vehicle (0.12 s for both on the Corsaire T4; the first took 0.56 s before). The weather test checks the Wind setting in every weather. The traffic test knocks cars askew all along the road and looks whether their wheels stand on it.

Grown trees, a trial on Vršič:

- From 1,250 to 1,750 m on Vršič spruces and beeches are new. A script grows them, with trunk, branches and twigs, and draws every needle and leaf on their twigs. The other trees and the rest of the road are as before, so that both can be compared.
- As a tree gets smaller on the screen, twigs shrink into their branches while the others grow for them. Far trees are pictures of the same trees from 24 directions. A tree looks the same from near to far: from 1.2 to 3.3 times its height away its brightness stays within 10 % on Ultra, 14 % on Medium and 15 % on Low, at noon, with a low sun, against the sun, under clouds and in headlights. In the first version far trees were up to twice as bright, and flat, and on Low one could see through whole pieces of their crowns.
- The picture covers as much as the tree with all its twigs to within 3 % on average for each kind of tree, and 8 % in the worst single view; its brightness is within 10 % on average and 16 % at worst. (The first version of this text said 2 and 10 % for coverage. That was against the last model before the picture; against the full tree it was 5.5 and 13.7 %.)
- Leaves glow against the sun, crowns are darker inside and shade themselves at any distance, and the green differs from tree to tree. Trees near by throw shadows with the gaps of their own crown. In the wind, boughs move in the far pictures too, as far away and about as much as those of the old trees. The road's kept space, the trunks a car hits and the wind are as before, and the automatic driver needs exactly as long on both tracks.
- It costs: at 3440x1440 on Ultra with FSR 4, along these 500 m, 113 frames a second instead of 116 at night in heavy rain (8.5 ms instead of 8.3 on the graphics card), and 127 as before on a clear day. The slowest 1 % of frames went from 102 to 97 and from 112 to 110, and at 200 km/h by day from 98 to 92. No hitches. The very first start of the game takes 0.7 s longer (25.6 s, mean of six).
- Tests: `tools/plantbuilder/build_trees.py` compares every level with the full tree, in a storm too, and follows one tree from near to far on three presets in six kinds of light. Both checks fail if a tree strays too far. `--grown-trees=all` puts the new trees everywhere, `--grown-trees=off` nowhere.
- Not done: larches, dwarf pines and grass are still the old ones. With all spruces and beeches replaced it would be 113 frames a second instead of 119 in heavy rain at night (8.5 ms instead of 8.0, slowest 1 % 95 instead of 105), and 127 instead of 131 on a clear day. There is only one shape of beech, and in the middle distance its crown looks a little soft. A few twigs float beside their branch. Without an upscaler the change to the picture shows as fine dots, at night on beeches in the headlights too. Judged from pictures, not by driving.

New plants on all of Vršič:

- All trees, bushes and grass on Vršič are new, from the valley to the pass and as far as one sees. The trial between 1,250 and 1,750 m is over, and no old tree stands beside a new one. There are three spruces, three beeches and three larches, each with a young one. Larches have thin hanging twigs, a light green and gaps in the crown.
- Dwarf pines have real needles. Under trees grow ferns and bilberries, and where the forest ends bushes and young spruces. Grass is made of single blades in the colour of the ground under it, denser within 9 m of the road, and none grows on rock, walls or asphalt.
- The black tufts of grass in the headlights, such as at 3,950 m on the right and at 10,550 m on the left, are gone. Their blades were lit as if they lay flat on the ground, so a lamp beside the viewer hardly reached them.
- Spruces and larches from 46 to 150 m away are no longer thinner than those further off.
- A tree keeps its brightness as one comes nearer: from 1.2 to 3.3 times its height away it stays within 15 % on Ultra, for a single tree in eight kinds of light, measured as the game shows it.
- No tree appears late: of 253,000 that came up while driving at 200 and 300 km/h, each was ready before it was needed.
- All 283,790 trees and the 17,206 trunks a car can hit are where they were, to the last digit. The automatic driver needs exactly as long on both tracks. The coast looks as before.
- The very first start of the game takes as long as before the new trees (26.3 s, before 26.8), and on Vršič at 1,200 m too (28.4 s, before 29.1).
- It costs, at 3440x1440 on Ultra with FSR 4: in heavy rain at night 107 frames a second instead of 118 (8.9 ms instead of 8.1 on the graphics card), on a dry morning with a low sun 121 instead of 133 (8.1 instead of 7.4), and at 200 km/h by day 119 to 122 instead of 128. The slowest 1 % of frames went from 99 to 87, from 113 to 101, and at 200 km/h from 85 to 77. No new hitches. On Medium it is 125 instead of 139 (7.8 instead of 7.05 ms), on Low 193 instead of 201 (4.8 ms in both).
- Tests: both picture checks of `tools/plantbuilder/build_trees.py` now look at nine trees, and `follow` uses the game's tone curve and a lamp without shadow. Limits are wider where the new trees need it: 15 % for brightness on Ultra (10 before), 17 % for coverage below it (12), and lower ones for the outlines of larches, whose crowns are mostly gaps.
- Not done: the plants cost more than the old ones, see above. In the forest at noon, with the shadows of other trees on them, beeches still darken by up to 24 % from near to far and old spruces by 16 % (35 and 22 before). On Low, trees with the sun ahead or beside get up to 44 % brighter with distance. Slopes with many larches look more open than before. Far beeches look a little darker than near ones. The coast still has the old plants. Judged from pictures and scripted drives, not by driving.

Plants on Vršič, second round:

- Trees on Vršič are about as light at noon as the old ones, each kind within 20 % seen from 1.2, 2.2 and 3.0 times its height, except the tall beech close by (27 % lighter). Beeches are yellow-green again, larches no longer dark near by and pale far off. Leaves that face the sun get all of it, and crowns keep their depth.
- In the headlights trees are no longer lit through at once: 20 to 30 % lighter than the old ones where it was measured, instead of 2.5 times as light.
- The shadow of a tree beside the road shows its boughs instead of a soft blot. The nearest part of the shadow map now ends at 40 m instead of 80 m, with edges blurred less. This goes for cars, poles and the coast too, whose shadows are crisper. Low keeps its two parts as they were.
- Under a closed sky the shadow map is half as wide, which makes heavy rain faster. Near shadows are still finer than with the full one before. The change of weather takes as long as before, and nothing flashes.
- There are three young beeches instead of one, loose, uneven and with leaves from low down. The crowns of grown beeches no longer end in scallops. Boughs of larches curve, their needles stand in tufts, and slopes of larches are about as closed as with the old trees.
- Trees sway as much as the old ones did at the default Wind setting: within 13 % for every kind from a clear sky to heavy rain, except the old larch (up to 20 %, less than 3 cm). At the full Wind setting they still sway at full strength in clear skies.
- No grass or ferns grow on bare rock, such as at 6,800 and 14,900 m on the left. There are three shapes of fern. On Medium crowns have no grey hair around them, and on Low trees near by are no longer lumps one sees through. Without an upscaler the dots of the change to the picture are seen over 9 m instead of 26.
- It costs, at 3440x1440 on Ultra with FSR 4: in heavy rain at night 116 frames a second instead of the 118 with the old plants (8.2 ms instead of 8.1 on the graphics card; it was 107), at noon 120 instead of 131 (8.2 instead of 7.5), at 8:00 119 instead of 132 (8.3 instead of 7.5). The slowest 1 % of frames are at about 92 in the rain instead of 101, at noon 104 instead of 111, at 8:00 101 instead of 114. In heavy rain Medium has 187 instead of 197, Low 213 instead of 217.
- Places of all trees and of the trunks a car can hit are the same to the last digit, and the automatic driver needs exactly as long on both tracks.
- Tests: `compare` and `follow` have their old limits back, and larches have limits of their own for the outline. The new step `before` compares each kind's own colour and its brightness at noon with the old trees'.
- Not done: these checks still find trees outside the limits. From near to far brightness should stay within 10 % on Ultra and does not in 26 of 88 cases, at most 26 % (a young beech against the sun). On the road at noon, with the sun ahead, some near larches and beeches are still 35 to 45 % darker than the old ones, which were evenly bright. Without any light spruces are 56 to 69 % lighter than the old ones and beeches and larches 36 to 51 % bluer, which the light in the crown makes up for. With a low sun behind it a larch at 5,200 m is up to twice as light as the old one. The far pictures still use their relief, as the shade in the crown needs it. The coast still has the old plants. Judged from pictures and scripted drives, not by driving.

Plants on Vršič, third round:

- Spruces are as dark green as the old ones again, larches less blue, and spruces further off have deep shade in their crowns. Beeches seen against the sun no longer glow from afar.
- Beech trunks have streaks, spots and moss, a wider foot and forks low down. Ferns are lower, darker and less yellow.
- Plants go up and down spread over the frames instead of several at once. Driven at 200 and 300 km/h along eight kilometres, none came late.
- In heavy rain at night at 3440x1440 on Ultra with FSR 4 it is 116 frames a second instead of the 118 with the old plants, and the slowest 1 % of frames are at 98 instead of 102 (92 before).
- Places of all 283,790 trees and of the 17,206 trunks a car can hit are the same to the last digit.
- Tests: `before` now also looks in low sun, under clouds and at the darkest tenth of a crown.
- Not done: from near to far 19 values are outside the limits of `follow` and 16 outside those of `compare`. Against the old trees 84 are outside: spruces are up to 38 % darker at noon, close by up to 48 % lighter in low sun, the old spruce close by is 2.6 times as light under clouds, and the darkest parts of most crowns are lighter than they were. Judged from pictures and scripted drives, not by driving.

New plants on Cormorant Coast:

- All trees on the coast are new: cypresses bent by the wind, with flat, layered crowns, old ones, low crooked oaks, pines with open tops and tall gums with pale bark. There are three of each, two of the old cypresses and one young pine. They stand where the old ones stood, as tall and with trunks as thick, and what a car can hit is the same to the last digit.
- The hills are no longer bare. Low scrub grows in patches and hollows, grey-green and green, with lupines between, and mats of ice plant above the cliffs. Dry grass in the colour of the ground moves in the wind, and poppies and lupines flower where the ground is painted with them. None of it stops a car, and none grows on the road, rock or sand. In front of guard rails the grass is short, so that they stay in sight.
- The picture no longer stops for a twentieth of a second five seconds after the start: the far mountains are now ready before it.
- At 3440x1440 on Ultra with FSR 4 it is 117 frames a second instead of 113 in heavy rain at night (8.2 ms instead of 8.5 on the graphics card), and 125 instead of 126 at noon (7.9 instead of 7.8). The slowest 1 % of frames are at 96 instead of 93 and at 110 instead of 103. In heavy rain High has 137 instead of 131, Medium 180 instead of 179 and Low 196 as before.
- The first start of the game takes 0.6 s longer (22.5 s instead of 21.8), later ones as long as before. The coast's trees take 32 MB.
- `mods/props/tree.glb`, `bush.glb` and `tuft.glb` each still take the place of the game's own plants of that sort.
- Tests: `tools/plantbuilder/build_trees.py --set=coast` does all its steps and checks for the coast's trees.
- Not done: crowns are much lighter than the old ones, which were almost black: at noon two to three and a half times as light for cypresses and oaks, eight to twelve times for pines. Three tests compare the trees from near to far and with the old ones, with the limits of Vršič, and find many values outside. The picture that takes over from the last model covers up to 15 % less, and cypresses against the sun get lighter there. Wide crowns look different from close below than from afar, which `follow` counts as well. In a computed wind crowns lean as far as the old ones to within 16 % and move about as much to within 20 %. Judged from pictures and scripted drives, not by driving.

Trees in the puddles:

- Puddles show the trees around the road on both tracks, so a wall, a rail or a lamp behind trees no longer shines in the water as if nothing stood in front of it, such as at 905 m on Vršič. They stand where the trees stand, sway with them and stay still in the water at 60 and at 200 km/h. At 3440x1440 on Ultra this takes 0.07 ms on the graphics card on Vršič and 0.01 ms on the coast, by day and by night.
- What the game keeps from one start to the next in `user://cache` (59 MB for the start on Vršič, 15 MB for the coast's) cannot be left half written any more. A file that is missing, cut short, damaged or from another version is worked out again and written anew, and where none can be written the game starts all the same. In the packaged game a new version no longer takes over what an older one kept.
- The Plants setting can be changed while driving: three times round all levels leaves nothing behind, and each looks as after a fresh start.
- In heavy rain at night with FSR 4, frames a second against those with the old plants: on Vršič Low 218 instead of 222, Medium 186 instead of 200, High 136 instead of 139; on the coast Low 198 instead of 193, Medium 178 as before, High 136 instead of 132. The slowest 1 % of frames on Low: 132 instead of 142 on Vršič, 130 instead of 108 on the coast.
- Everything that grows has at each level what snow will need, see `tools/plantbuilder/README.md`. There is no snow yet.
- The first start of the game takes 2.2 s longer on Vršič than with the old plants (26.6 s instead of 24.4, mean of five), as the graphics driver has more to prepare, and 0.2 s longer on the coast (22.3 instead of 22.1). Later starts take 5.4 s instead of 5.0 on Vršič and 6.5 as before on the coast.
- Not done: the mirror still leaves out the ground, which would hide about an eighth of the wall at 905 m, and bushes and grass. Things far away still come out up to a quarter too tall in the water, because the mirror's picture does not say how far off they are.

Cormorant Coast's plants, second round:

- Gums and pines against the sky no longer look like a ghost of two trees. Two pictures of a tree from neighbouring sides are only shown together for a thirtieth of the way from one to the next instead of a seventh, on Vršič too, where distant trees are a little crisper and nothing jumps at 100 or 200 km/h. Gums stay models up to 5 of their heights away and pines up to 4.6 instead of 3.6.
- The scrub sits on the ground. Bushes are uneven, have twigs down to the soil round about and no black wedge beside them.
- Trunks of gums and old cypresses get thinner on their way up and wider at the foot, and gums have a darker bark with streaks and brown strips that peel off. Where a car meets a trunk it is as thick as before, and what a car can hit is the same to the last digit.
- Grass on a bank that a low sun does not reach no longer glows orange, such as at 15,990 m in the morning.
- The trees sway as far as the old ones did at the default Wind setting, large ones no longer farther than small ones: on average for each kind within 10 % in heavy rain and 15 % under clouds and a clear sky, where cypresses move a millimetre more. Before, large oaks, old cypresses and young pines swung up to a half farther. At the full Wind setting they still move more than the old ones.
- At 3440x1440 on Ultra with FSR 4 this takes about 0.3 ms on the graphics card: 111 frames a second in heavy rain at night, 121 at noon.
- Not done: a single tree can still sway up to a third more or less than the one that stood there, as each has its own moment in the gusts. `follow` finds 510 values outside its limits on the coast instead of 492, `compare` 57 instead of 64. Judged from pictures and scripted drives, not by driving.

Power lines at both ends of the coast:

- The power line beside the road of Cormorant Coast no longer begins at the start gate out of nothing and no longer stops before the finish. It goes on beside the road to its ends and from there across the land for 900 m, over the crest behind the start and down the slope behind the finish, where the ground hides it. 45 poles are new, and a car runs into them as into the others. The 426 there were stand where they stood. Vršič has no power line.
- `scenery.poles_beyond` in a `track.json` sets which way and how far it goes, see `docs/TRACK_PIPELINE.md`.
- Not done: there is no house or mast for the line to end at. From the hill behind the start one would see it stop after 900 m.

Tree shadows seen from afar:

- The road no longer lies in the sun until one is close and then turns dark. Trees whose shadow falls on the road or within 30 m beside it at any hour of the day throw it as far as the sun's shadows reach: 800 m on Ultra, 650 m on High and 400 m on Medium and Low, where the last fifth fades in. On Vršič it was 90 to 140 m, on the coast 120 to 400 m. On Low the sun's shadows ended at 220 m altogether. Near by they are as fine as before.
- A tree is left out of the finer parts of the shadow map where its shadow ends before the ground they are for. Without this a low sun would cost four times as much.
- Under a closed sky, as in rain or snow, the sun throws no shadow one could see, and nothing changes.
- At 3440x1440 on Ultra with FSR 4 it takes this much on the graphics card, mean of three runs: on Vršič 0.05 ms at noon (117 frames a second as before), 0.04 at 8:00 (116 instead of 117), 0.20 at 18:00 (114 instead of 118) and nothing in heavy rain (112); on the coast 0.01 to 0.04 ms at any hour and in rain. Low, Medium and High change by 0.1 ms at most.
- The first start on Vršič takes 0.4 s longer, as the game works out which trees these are (23,788 of 283,790). It keeps that in `user://cache`, and later starts take as long as before.
- Not done: the ground farther from the road than 30 m still gets its tree shadows at 140 m on Vršič. With the sun lower than 4 degrees, trees whose shadow reaches the road only then do so too. Judged from pictures and scripted drives, not by driving.

Snow and new clouds:

- Two new kinds of weather on Vršič, Snowfall and Snowstorm. Flakes hang in the air and the car drives through them. Snow lies on the road, the land, trees, bushes, roofs, rocks, walls and rails; on the road the wheels keep two darker tracks in each lane. In a snowstorm the air is white and loose snow sweeps across the road.
- Tyres keep 62 % of their grip in snowfall and 54 % in a snowstorm, against 74 % in heavy rain. Other drivers go slower and have their lamps on. Snowy runs have their own leaderboard and ghosts. Changing weather has no snow.
- Whether it can snow is set for each track (`snow` in its `track.json`). Cormorant Coast has none: snow is not in its list, and coming from a snowy Vršič the sky there is clear.
- Tyres do not squeal or smoke on snow, the road crunches softly, and birds, crickets and cows are quiet.
- Clouds under a clear sky are separate heaps with flat undersides and bumpy tops, with a few thin streaks of ice cloud high above. The closed skies of rain are as they were.
- After a start far along a track the clouds are no longer drawn out into slanted streaks. The picture of the sky was made for the place the car had been before and stretched to fit; now it is made anew when the camera jumps.
- On snow the headlights are weaker, most of all by day, so that they do not wash out the road, and the speedometer stands on a dark ground.
- At 3440x1440 on Ultra with FSR 4 snow and the new clouds cost nothing that can be measured. Against the version with the longer tree shadows, in heavy rain at night: 115 frames a second on Vršič and was 116, 113 on the coast as before (mean of three runs each); at 18:00 on Vršič 116 and was 117. Snow on Vršič runs at 129.
- Not done: the cars carry no snow. The scripted driver slides off Vršič once in a snowstorm. Judged from pictures and scripted drives, not by driving, and the sounds not at all by ear.

Ljubljana, the road and the ground:

- A third track right across the city, 15.7 km: motorway from the south-east through the Debeli hrib and Golovec tunnels and the Strmec gallery, then Zaloška, Kajuhova, Šmartinska, Masarykova, Tivolska and Celovška.
- The road carries the real one's white lines, arrows, stop lines, crossings and hatched areas, lane for lane, as an aerial photo shows them, and the yellow of bus lanes. Lanes are worn where the wheels run.
- Beside it lie the real surfaces: the other carriageway, side streets with their crossings, pavements behind kerbs 12 cm high, cycle tracks, car parks, lawns, railway tracks, gravel and the Ljubljanica. Guard rails run along the motorway. Three railway bridges and Litijska cesta lead over the road.
- The tunnels are closed tubes with lamps. Inside it is light at night and dim by day, there is no rain, snow, fog or puddle, tyres grip as on a dry road, cars have their lights on, and the camera stays below the ceiling.
- Leaving the road does not pay: progress stops 2.5 m beyond its edge and goes on where the road was left or up to 70 m further on, so a slip over the kerb costs time and not the run. The best straight cut that still counts saves 11 m.
- Trees and bushes near the road change their level of detail leaf by leaf, without a pattern of dots. No grass hangs in the air at the tunnel exits, bushes keep off pavements and out of walls, snow lies on whole boughs, and trees away from the lamps are less dark at night.
- The terrain test no longer counts trees on the hill above a tunnel as trees on the road.
- On every track: a car that falls off the edge of the world is put back on the road by itself. After a new start from far along the road the small map, the corner warning and the gap to the ghost find the car at once; on Ljubljana they stayed lost from beyond about 6 km.
- The automatic driver takes 6:31.4 with the first car, at most 1.3 m from the middle, without a reset.
- At 3440x1440 on Ultra with FSR 4, still without houses and traffic: 160 frames a second in heavy rain at night (slowest hundredth 126), 170 at 11:00 under a clear sky (116). The package is 61 MB.
- `tools/trackbuilder/ljubljana/build.py` builds the whole track with one command.
- Not done: the map's footpaths in the woods are left out more than 60 m from the drive. Judged from pictures and scripted drives, not by driving.

Ljubljana, the buildings:

- The city's 8,838 buildings within reach of the drive stand where they are, each with its measured outline, height and roof. Façades suit the kind of house: family houses, old town houses, blocks of flats, towers, offices and halls, with balconies, chimneys, sills, gutters and shop fronts. The railway station with its clock tower and other well-known ones are built by hand from simple shapes.
- After dark some of the windows and the shops are lit, and wet roads mirror them. Snow lies on roofs and ledges.
- Walls stop the car: thrown at 71 walls at up to 252 km/h it got through none.
- At 3440x1440 on Ultra with FSR 4, in heavy rain at night on the way through the city, the buildings cost 1 to 2 frames a second of 140, measured before the side streets were in. Loading takes 0.1 s longer. `--no-city` leaves them out.
- For tests: `--city-test`, and `--bench-from=<metres>` to measure the frame rate from any point of the drive (`--at` does nothing in the drive test).
- Not done: shop names and façades are made up, and the shopping city BTC has only ordinary halls. The Emonika blocks by the station, a building pit in the aerial photo, stand as finished with guessed heights.

Ljubljana, what stands in the streets:

- 3,200 street lamps stand along the drive and in the side streets, two thirds where the map has them. At night they light the road, the pavements, the fronts of the houses and the cars, white on the motorway and in Masarykova, Trg OF and Tivolska, warm elsewhere. The two darker stretches of the motorway are between its junctions.
- 65 junctions have traffic lights that take turns, with lights for walkers. Along the drive they are green around you, so nobody races or drives through red; the streets that cross have red.
- Green and blue direction boards name the real destinations, on 21 boards. There are speed limits, give way and stop signs, crossings, no entry and street names.
- Fences, walls, noise barriers, shelters, benches, bins, bicycle stands, barriers, flagpoles, advertising columns, parcel lockers, power lines and the railway with its masts, wires, platforms and standing trains.
- 4,317 parked cars, in the painted bays where there are any. Hit, they are pushed away and dented.
- Signs, bins, bollards and benches fall over and stand again at the next start. Lamp posts, shelters, walls and trains stop the car.
- At 3440x1440 on Ultra with FSR 4, in heavy rain at 23:00, with trees and busy traffic: about 130 frames a second at 11,300 m and 140 without these things, 128 at 13,000 m and 140 without. The slowest hundredth is 74 to 81 at 11,300 m (85 to 91 without) and 72 to 76 at 13,000 m (103 without). Loading takes 0.3 s longer. The package grows by 13 MB.
- For tests: `--things-test`, `--things-check` and `--no-things`.
- Not done: parked cars carry no snow, as no car does. 205 lamps, 14 traffic lights and a shelter found no room clear of the lanes. Trains stand still. Judged from pictures and scripted drives, not by driving.

Ljubljana, the ground, second round:

- Streets, car parks, pavements and yards can be told apart. Streets and car parks are dark, pavements pale and fine, yards in between, and a strip of slabs runs round the houses. Cycle tracks are red-brown, with a white line towards the walkers and a bicycle every 85 m.
- Car parks have bays: the 1,371 spaces the map knows, and lines along the aisles where it knows only the car park.
- The other carriageways and side streets have arrows and stop lines before junctions, as the map gives their lanes, and four hatched areas read off the aerial photo.
- Repairs in the asphalt are fewer and fainter, without the dark outline that looked drawn.
- Lawn, rough grass and wood go over into each other softly instead of along hard edges. Steep banks no longer show patches of pavement, and the slopes under the bridges are paved instead of striped with railway gravel.
- The hills have no more holes and spikes 2 to 8 m wide, which came from single wrong points in the laser scan and looked like dark triangles from afar. The ground is unchanged beside every house and along the drive.
- No checkpoint stands in a tunnel or its mouth: the first three are now at 1,480, 3,320 and 4,770 m. Splits are 1.4 to 1.8 km apart. Split times saved before do not match at those three.
- Three bridges that were missing are there: Kajuhova ulica, a motorway ramp at Malence and a railway bridge. The laser scan does not show them, so their heights are guessed from the ground at both ends.
- Snow covers the lines on pavements, and the undersides of bridges are no longer streaked.
- The automatic driver takes 6:31.4 as before.
- At 3440x1440 on Ultra with FSR 4, in heavy rain at night with much traffic, this takes 0.02 to 0.06 ms on the graphics card, mean of two runs each: 154 frames a second from 700 m on and was 156, 164 as before from 11,300 m, 163 and was 164 from 13,000 m.
- Not done: arrows on side streets come from the map, not from the photo, and bays drawn along aisles are a guess. Judged from pictures and scripted drives, not by driving.

Traffic in Ljubljana:

- Cars drive in the real lanes. On the bypass they keep to two or three lanes our way and the other way has a carriageway of its own; in the city there are one to three lanes, and oncoming cars on our side of the road only where the road is shared, as in Šmartinska. Lanes and speed limits come from OpenStreetMap, the lines from the aerial photo.
- Drivers slow down for bends and corners, change lanes with the indicator on, move over before their lane ends, turn off and join at the side roads, let one another go where two lanes cross, queue behind a wreck or the player and drive round where there is room. Lamps are on at night, in rain and in tunnels. They drive through red lights.
- Which lanes a track has is a file of its own (`lanes.json`, see `docs/TRACK_PIPELINE.md`). Cormorant Coast and Vršič have none, and their traffic is the same as before, line for line in a scripted run.
- At 3440x1440 on Ultra with FSR 4 in heavy rain at night, busy traffic takes about 0.1 ms a frame, which is no more than on the coast: 127 frames a second instead of 128 on the bypass, 140 instead of 142 in the station street, 135 instead of 137 in Tivolska; on the coast 112 instead of 114. There are no houses in these figures yet.
- `--traffic-test --track=ljubljana` drives the whole way among busy traffic at 108 and 50 km/h, passes cars at 200 km/h and stands in 20 kinds of place, with two throws of the dice.
- Not done: traffic does not stop for lights, and nobody uses the bus lanes or the lanes for turning. Judged from pictures and scripted drives, not by driving.

Third round on the ground of Ljubljana, for the traffic:

- Guard rails open where a lane leaves or joins, and so does the wall of the Zaloška bridge at its end. Until now they stood across the lanes at 1,430 and 5,775 m and on four of the roads beside the drive.
- The traffic's lanes have ground under them everywhere, within 26 cm of their height. Under bridges the ground was up to 3 m too high, at small bridges it fell up to 6 m into the ditch, and on Zaloška the laser scan had caught a building site. The second ramp bridge at Malence, 148 m long, was missing altogether.
- The solid road, 100 m at a time, and the ground beside it, 64 m at a time, overlap by a few centimetres, so a wheel exactly on a seam always finds ground. The other carriageway's tunnels have a floor all the way through.
- The Ljubljanica lies level. Humps up to 5 m high, made by the scan out of bushes and out of the ground under bridges, are gone, and its water no longer stops at them.
- What the drive left over of the planted island at the corner of Tivolska, at 13,180 m, is carriageway now, and so are such leftovers elsewhere.
- The automatic driver takes 6:31.431 in Ljubljana, 8:44.727 on the coast and 16:25.391 on Vršič, as before.
- Not done: small bridges on the side roads, 5 to 20 m long, are filled in below instead of being built. Judged from pictures and scripted drives, not by driving.

Ljubljana, trees and green:

- 189,328 trees stand where the map and the laser scan have them, with the measured heights and crown widths; those the newer aerial photo shows gone are left out. New kinds are grown for the city: two limes, plane, horse chestnut, maple, birch, a column-shaped tree, young street trees and shrubs. A street has one kind in a row where it does in truth. Woods cover Golovec and the slopes along the motorway.
- 161,019 bushes, ferns and pieces of hedge, mown lawns in town, longer grass on the banks.
- No bough hangs lower than 4.7 m over the driven road, none reaches into houses, railways or other roads, and trunks stop the car.
- At 3440x1440 on Ultra with FSR 4, in heavy rain at night with houses and busy traffic, one run each: 143 frames a second in the station street and 142 in Tivolska, but 113 on the wooded motorway at 700 m, where the slowest hundredth is 67.
- `tools/trackbuilder/ljubljana/build_green.py` plants it all in two minutes; it has to run again when roads, houses or the ground change. `tools/plantbuilder/build_trees.py` grows the trees.
- Not done: which kind a tree is, is known for a few hundred only; the others are chosen by street or shape. In snowfall the bushes turn whiter than the trees. No plants on or under bridges.

Ljubljana, the sounds:

- The town hums all round, louder among tall houses, 6 to 8 dB quieter at night and 5 dB quieter in snow. On the bypass the wash of the motorway takes over, with wind in the trees and woodland birds by day and crickets on dry nights where it runs through woods. In the streets there are sparrows, a pigeon or a crow now and then, and once in a while a horn or a siren streets away. Rain patters on roofs and runs in the downpipes. No sea, gulls or cows.
- 14 real churches near the drive strike the quarters as one comes near between 6:00 and 22:00, and the hour when the clock passes it. Trains are heard on the real railway lines, 230 to 650 m away; those that stand on the tracks stay silent.
- In both tunnels and the Strmec gallery the engine, the tyres, crashes and other cars ring and are about 4 dB louder, rain, wind and thunder stay outside (more than 50 dB down in the middle), and fans hum. It comes and goes with the depth of the tunnel. A bridge overhead throws the car's noise back for a moment, and so do house fronts closer than 32 m, on their own side.
- Measured: standing in the street by day it is about as loud as the idling engine or a little quieter (-41 and -40 dB below full scale), on the coast road the sea is at -36 and a meadow on Vršič at -42. At 50 km/h the car drowns nearly all of it. Nothing clips, and no clicks were found at the tunnel mouths.
- The sounds are 18 new files, 12 MB, from `tools/soundbuilder/build_sounds.py city`. Where things are heard comes from `tools/trackbuilder/ljubljana/build_sounds.py`, the last step of `build.py`. The mixer of Cormorant Coast and Vršič is as it was.
- They take about 0.02 ms a frame, without the mixer's own work, which runs beside the game and was not measured.
- New `--ride-record=<folder>` records any track without a sound card and checks the levels. `--sound-test` has three more checks.
- The automatic driver takes 6:31.431, as before.
- Not done: other roads' cars do not echo when one stands outside a tunnel, and traffic was left out of the recordings. Measured only: nobody has listened to any of it.

Second round on the trees and green of Ljubljana, for speed, snow and lamplight:

- At 3440x1440 on Ultra with FSR 4, in heavy rain at 23:00 with houses, street things and busy traffic, two runs before and two after (three at 13,000 m), as average / slowest hundredth in frames a second. At 700 m 115 and 113 / 78 and 72 before, 123 and 123 / 99 and 100 now. At 2,700 m 122 and 117 / 79 and 72, now 136 and 137 / 106 and 107. At 4,500 m 136 and 127 / 82 and 71, now 147 and 147 / 110 and 106. At 5,600 m 127 and 126 / 75 and 74, now 138 and 137 / 114 and 108. At 11,300 m 133 and 127 / 85 and 76, now 138 and 138 / 100 and 95. At 13,000 m 133, 132 and 136 / 69, 85 and 100, now 138, 133 and 139 / 105, 87 and 110. One more run at 13,000 m, 106 / 50, is left out: the processor was busy with something else.
- The goal of 125 on average is met everywhere measured except between 700 and 1,200 m, where the graphics card needs 7.6 ms for the leaves in view. The slowest hundredth stays above 90 but for one of the runs at 13,000 m.
- The slow frames came from new pieces of terrain and new plants being put into the world all at once, 2.4 and 1.2 to 1.7 ms in one frame. Both are now spread over several frames, on all tracks for the terrain. Traffic (0.4 ms a frame, 0.5 to 0.6 in the slow ones) and street things (0.05 ms) were not the cause.
- Bushes and grass that nobody on the drive ever sees are left out: 34,000 low plants and half of the grass. Grass stands in batches of 16 m, and far bushes have fewer and larger leaves.
- In snowfall bushes and trees now carry about the same share of white.
- Street lamps light crowns, trunks, bushes and grass from below.
- No trunk stands in a parked car, a pylon or a column of `street_places.json`. Of 3,959 lamps, boards and signs one still has a bough in front of it. Hedges that ran along a fence or a wall stand beside it.
- The first start after a change of the data takes 11.4 s, on Vršič 13.1 (three runs each, with what the graphics driver keeps left in place). Later starts take 10 to 12.5 s, on Vršič about 7.3.
- Medium runs at 149 and 150 frames a second at 700 m (slowest hundredth 78 and 84), the lowest quality at 176 (100, one run).
- `--bench` names what the slowest hundredth spent its time on, and `--bench-hide` leaves out parts of the scene.
- Checked: pictures every 6 m at about 216 km/h against the same places at rest, 240 m each from 560, 5,460 and 11,060 m: no plant came late. That run saved pictures as it went, which gave loading more time than a real drive. Pictures of the coast and Vršič by day, at night and with snowfall chosen look as before.
- Judged from pictures and scripted drives, not by driving.

Slovenian number plates:

- On Vršič and in Ljubljana the cars carry plates drawn after photos of real ones: green border, blue band with the stars of the EU and SLO, tall black letters, and the coat of arms of a municipality that belongs to the letters of the area. On the player's car, in traffic and on parked cars.
- Ten municipalities take part; which ones are common is set for each track (`plate_arms` in `track.json`). Mods can use it too, see MODDING.md. The coast keeps its plates.

Ljubljana after the first round of checks:

- The Kamnik Alps, the Karavanke and the hills around Ljubljana stand on the horizon.
- The asphalt is darker, on car parks and in yards too, and its lines are straight and sharp. Bridges over the road have proper walls, and lamps at night. Snow lies smoothly on most steep banks; the steepest, at 3,950 m, still shows dark streaks.
- Tile roofs are as red as in the aerial photo, and broken half roofs are whole again. Ground floors, doors and shop windows follow the slope of the street.
- The railway station has its arches, pilasters, canopy, lettering and clock. New are the bus station with its raised bays and coaches, the Union brewery hall, the silos and the power station's chimneys. Nobody published photos of the new bus station that could be used, so its look is assumed.
- Yards and car parks are as full as on the aerial photo: 12,400 parked cars instead of 4,300, and 550 lorries and trailers. Snow stays on parked cars when one comes close.
- Cars wait until an oncoming car is really past before they go round something, and take turns. They find a way round a player who stands in the lane, and queues no longer grow without end. Traffic turns off before the wall behind the finish, and no car vanishes in view nearer than 670 m.
- Street lamps no longer leave round bright spots on walls, shop signs are complete, lamp posts on Celovška are dark, and the footbridge at Štepanjsko naselje is there.
- Fewer hitches: a parked car that becomes a real one no longer holds up the picture for 8 ms, and the ground ahead is made solid in parts of 0.25 ms on average instead of pieces of 1.8 ms and up to 11. The latter goes for Vršič too.
- It starts in 7 s instead of 9.
- A car thrown into the air can no longer fall into a low house through its roof. The bus station has its name.
- Not done: the coaches do not move, and moving cars carry no snow.

Snow to drive through:

- How hard it snows and how much snow lies are two settings now. The Weather list has Light snowfall, Heavy snowfall and Snowstorm; "Snow on the ground" has None, Thin, Medium and Deep and goes with any weather, a clear sky too. Snow on the ground has its own leaderboards and ghosts for each amount, and so has falling snow on a bare road. Settings from before are carried over; times set in the first version of the snow are no longer shown, as it drove differently.
- Medium snow is 6 cm deep and deep snow 13 cm. It has height: tyres press ruts into it with a small ridge on each side and their tread at the bottom, and so do the other cars. Ruts stay for about 50 m behind the car; further on, and for whoever drove there before, there are ready-made ones.
- Loose snow holds the car back and its ridges tug at the steering; a rut is easier to drive in. After 120 m from standing the car does 110 km/h in thin, 106 in medium and 100 in deep snow. From 60 km/h it rolls down to 45, 43 and 37 in 3 seconds, and to 45 on a bare road.
- Thin snow has no height. Its tyre tracks have sharp, slightly crumbled edges in place of the blurred ones.
- In tight hairpins tracks no longer break into jagged steps. The road was drawn in pieces too coarse for such bends, so that what is painted on it jumped by up to 7 cm across and 42 cm along the road. It is drawn finer there; what the cars drive on is as it was.
- Snow in sunshine no longer glares, falling leaves no longer turn black at night.
- At 3440x1440 on Ultra with FSR 4 Vršič runs at 124 to 125 frames a second with thin, medium and deep snow, by day and in a snowstorm at night. Heavy rain takes the graphics card as long as before (8.2 ms).
- Not done: the cars carry no snow, and ruts are forgotten when one drives far on and comes back.

Deep snow in Ljubljana:

- Deep snow lies in Ljubljana too: ruts from your own wheels and from the traffic, old tracks in every lane of the wide streets, and snow on side streets and pavements that matches the road.
- Tunnels and the four bridges over the road stay dry and free of snow. No rain or flakes fall there, and the tyres grip as on a dry road.
- Street lamps light the snow in their own colour at night.
- Deep snow costs about 0.6 ms of graphics card time in clear weather (145 down to 132 fps at Šmartinska, 3440x1440, Ultra) and hardly any in a snowstorm.
- Not done: real ruts on side streets and on the motorway's opposite carriageway. Ruts look flat right under a street lamp.

Ljubljana, more frames a second:

- Ljubljana runs faster, most of all at night in rain: 114 to 138 frames a second at the four slowest places instead of 98 to 120, with fewer slow frames (3440x1440, Ultra, FSR 4). Far traffic, street furniture, ground and grass take less work to draw and look the same.
- Under a closed sky at night shadows reach 220 m there instead of 800 m (`"night_shadows_to"` in `track.json`; other tracks are as before).
- For tests: `--bench` also counts what is drawn, `--bench-census` says whose pieces they are, and `--bench-plain` measures frame times only.

Ljubljana after the second round of checks:

- Parked cars and lorries stand only where the aerial photo shows them. About 6,500 invented ones are gone, 5,900 cars and 77 lorries, coaches and buses are left, in more colours and a better mix of models.
- Parked lorries, trailers, coaches and buses have proper bodies, windows, lamps, wheels and number plates.
- The station forecourt has paving, planters, young trees, benches, kiosks, bicycle stands, a taxi rank and city buses. Its layout is partly guessed.
- Roofs near the road follow the laser scan more closely: no more spikes, half gables or openings between two roof heights. Tiled roofs have the warm red of the aerial photo instead of pale pink.
- The lettering on the railway station and the bus station is softly lit at night. The tower at 14.6 km is white, and street lamps no longer go through eaves.
- Snow under street lamps looks like night: ruts, headlights and the pools of light can be seen, and yellow stains are gone.
- On clear days the snowy Alps stand out behind the city, with haze in the valley and fewer clouds low over the horizon. On most of Kajuhova houses and trees hide them.
- Road markings are corrected after the aerial photo in about 15 places.
- Snow on steep banks ends in a sharp, natural edge instead of blurry patches. The banks at the railway bridges are clean, and paths and lawns have straight edges.

Trial against flat looks, on one street in Ljubljana (9,950 to 10,500 m) and one stretch of Cormorant Coast (5,950 to 6,600 m):

- On both stretches the road has larger dips and bumps in its relief, patches, cracks and darker wheel tracks. Rain calms the relief, so a wet road does not look like choppy water.
- In the street there are manhole covers, drains and oil stains. Plaster, concrete and lawns have a relief of their own, walls carry dirt and rain streaks, windows sit deeper in their frames, and downpipes run down the fronts. Shop windows have goods, posters and light behind them. 1,141 things stand along the pavements: benches, bins, bicycles, café tables with parasols, plant tubs, boards, weeds.
- On the coast the ground beside the road has real bumps and gullies, bare soil, stones and rock that looks deep from close by, with taller grass, boulders, bushes, a few more trees and a wire fence.
- Everywhere else the tracks are as before. A track asks for it with `close_look` in its `track.json` (see `docs/TRACK_PIPELINE.md`), and `--no-close-look` leaves it out.
- At 3440x1440 on Ultra with FSR 4 and busy traffic, three runs each, frames a second on average before and after. Street in heavy rain at 23:00: 114, 123 and 123 before, 117, 117 and 116 after; at noon 149, 146 and 153 before, 151, 139 and 144 after. Coast in heavy rain at 23:00: 106, 109 and 110 before, 103, 105 and 104 after; at noon 117, 117 and 116 before, 111 three times after.
- The graphics card needs about 0.1 ms more for the street and 0.45 to 0.5 ms more for the coast. Most of that on the coast is the bumpy ground and its plants.
- The slowest hundredth on the coast in rain was 72, 82 and 86 before and 68, 88 and 81 after. In the street in rain it was 61, 66 and 65 before and 58, 63 and 55 after.
- The goal of 120 in heavy rain is not met on the coast, neither before nor after, and only just missed in the street.
- The automatic driver takes 8:44.727 on the coast and 6:31.431 in Ljubljana, as before.
- Not done then: the rest of both tracks (see below), and people on the pavements. The goods behind the shop windows are the same few shapes in every shop. Judged from pictures and scripted drives, not by driving.

The close look on the whole of Cormorant Coast and Ljubljana:

- What the trial showed on one street and one stretch of coast now goes for both tracks from start to finish. Drains, covers and oil begin where the drive enters the town, at 6,070 m; the motorway before it has wear, patches and joints only.
- 12,209 things stand along the streets of Ljubljana instead of 1,141 on one street.
- On the coast there are bumps, gullies, bare soil and stones along the whole road, and 13 km of wire fence in 27 stretches, none behind a guard rail. The ground stays smooth on the beach, round houses and viewpoints and at bridges. Poles and guard rails stand where they stood.
- At night the relief of the road is calmer. In the light of oncoming headlamps a dry road looked like choppy water.
- No dirt gathers any more in the middle of a wide road where one lane runs beside another, and concrete walls and bridges have no oil stains.
- The coast's rough ground is shipped as a file of 24 MB. Working it out at the first start took three minutes. The first start of the coast now takes about 15 s in all.
- Frames a second on average at 3440x1440 on Ultra with FSR 4 and busy traffic, heavy rain at 23:00, two runs each, without and with the close look. Ljubljana at 900 m: 120 and 121, 123 and 122; at 7,300 m: 117 and 118, 118 and 117; at 10,600 m: 118 and 118, 119 and 118; at 12,000 m: 134 and 131, 132 and 133. Coast at 6,000 m: 113 and 112, 107 and 107; at 17,000 m: 114 and 114, 108 and 108.
- Before the last savings the coast was also measured at 1,500 m: 120 and 120, 112 and 114; and at 10,700 m: 116 and 116, 110 and 110. The savings (fewer points in distant ground, stones in smaller groups, no work for cracks that are not shown) took the cost at 17,000 m from 0.65 ms to 0.5 ms.
- The goal of 120 in heavy rain is still missed on the coast, with the close look and without it.
- Not done: people on the pavements. The flat grass between the road and a guard rail above the sea is as before.

Trees, bushes and what stands on the pavements, after the second round of checks:

- Tree trunks no longer jump from light to dark, or change shape, as one drives up to them. On Cormorant Coast and Vršič too, near and distant trunks now match.
- In Ljubljana trees, bushes and hedges keep clear of walls, noise walls, fences, houses and parked vehicles. More than 4,000 were in the way before.
- Snow lies on the city's trees in clumps instead of streaks, and hedges are denser, with proper ends.
- What stands on the pavements keeps out of all traffic lanes and off the edges of walls.
- `build.py` makes the things on the pavements too (`build_close_things`).

Cars in snow, and the camera under bridges:

- Snow on the windscreens of parked cars no longer flickers, and none lies on their seats any more. Parked cars no longer go missing for a moment when snow lies for the first time.
- Cars on the move gather a light coat of snow on roof, bonnet and boot while it snows, and lose it in tunnels. The windows stay clear.
- The far camera no longer jumps up onto the railway when the car is put back on the road under the station bridge in Ljubljana.
- New check `--camera-test`: all cameras under every bridge and in every tunnel.
- `--traffic-test` for Ljubljana ignores `--traffic-near`, which left nobody to come from behind.

Ljubljana after the third round of checks:

- The dark joint in the asphalt runs along the lane lines, not down the middle of a lane, and covers no longer lie under a line.
- 15 poster columns instead of 42, with three sets of posters, never near each other. Bicycles stand further from the kerb.
- What the wind carries looks like leaves, also at night under the lamps, on all tracks. It used to be black rectangles.
- Snow on parked cars has the light of the street lamps, so a car keeps its colour as one comes near. Grass in lit snow is no longer yellow.
- The road in galleries no longer looks like rippled water in the light of a car.
- Cutting a corner over the grass no longer ends the run. Up to 12 m beside the road one has 8 seconds to come back (`race.verge_m` and `race.verge_s` in `track.json`); leaving the course for good still ends it. The other tracks are as before.
- The walls under the bridges are solid from end to end. Touching the edge at 11.5 km at 120 km/h gives less than 1 g instead of 22 g.
- No more lamp posts through the two railway bridges, and the edge line runs on past the motorway exit.
- 453 asphalt blotches in lawns and verges are grass, and a gap between a house and a wall where a car got stuck is fenced off.
- All tracks: changing to overcast or between depths of snow in free driving no longer stops the picture for about 0.08 s; the slowest frame is now about 0.02 s.
- Not done: changing to or from heavy rain or a snowstorm still takes about 0.1 s, and so does the first snow. Scraping the bridge wall at 11.5 km can still jolt the car at one spot.
- Cars whose lane ends get over in time, also from a standstill. None stays stuck in front of the player before the finish.
- If one stops between two lanes, the cars behind find a way round, over the kerb if need be. The longest wait fell from almost ten minutes to about one.
- At the Zaloška and Tivolska junctions cars stop at red and go at green, and no longer cross right in front of the player. The light before the corner into Kajuhova shows green.
- Lorries only pull out round something when there is time to get back before anybody comes.
- Not done: cars still vanish at the ends of side roads 430 to 495 m ahead, a few pass the second light at Tivolska on red, and there is no "wrong way" message.
- About 250 houses along the drive have whole, ordinary gable or hip roofs instead of cut-off gables, loose roof ends and walls sticking out above the roof.


## Ljubljana after the first drive (2026-12-31)

- **Real names on the houses of Ljubljana.** The 24 invented words are gone. 360 shops, bars, banks, chemists, schools and offices along the drive carry their real name, on the side of their house that looks at the road, with their own colours where they are known. The names come from OpenStreetMap and Overture Maps. The signs are sharp from close by, glow at night, get wet and take snow. Shop windows are only where a real shop is.
- **Four places after photographs.** Zaloška 87 is the two-storey vet's house under one long brown roof, with its green sign, railed ramp and barred windows. Hofer and dm have their dark glass fronts, flat dark roofs and signs, INA its blue roof over the pumps. The row of garages at 8.8 km has dark doors, a ribbed metal band and the thin orange line, and next to it stands the pale hall with concrete ribs. At 9.2 km Bauhaus has white walls, red edges, red gables and its letters on the roof; Letališka 1 is grey with a dark end wall, the big tyre board and the car wash below.
- **Landmarks.** The heat store by the power station has its blue bands and orange mark, and IKEA's 48 m tower stands behind the halls at 9.6 km. Petrol stations have roofs in the colours of Petrol, INA and MOL.
- Not done: nobody has seen most of the real signs, so 214 of the colours are guesses and all letters are plain ones. 28 known places have no sign, most because their wall has no room for one more. Where nobody is known behind a shop front there is no name.
- **Ljubljana: trees keep out of the wires.** Where a power line or the railway's wires cross trees, no crown touches a wire any more: 434 trees did, none do now. Most of them were never there: the laser scan had taken the wires themselves for tall trees, such as the row on the right after the crossing at km 9.2. About 430 of them are gone, and a dozen real ones are lower or narrower.
- **Lines on the road no longer run into each other.** At km 9.2 one double line leads past the end of the island instead of two that bend and cross. Eleven more places along the drive where lines crossed, overlapped or stopped beside each other are put right after the aerial photo. In the streets beside the drive, lines crossed at 170 places, mostly where slip roads join the motorway and in car parks with a bend; one is left.
- **Benches, bins, flower boxes and bicycles stand only where somebody would put them.** There are 156 flower boxes instead of 685, 608 benches instead of 711 and about half as many private bicycles. Along house fronts they now need a shop window, a shop or a café beside them, and there are none at garages, halls, petrol stations, large shops and car parks, on bare asphalt or at the corner of a crossing. The bench at the corner at km 9.2 and the flower boxes before the garages and the vet at km 8.7 to 8.9 are gone.
- **The bus shelters are those of the city:** dark, with a thick flat roof that carries the name of the stop and the numbers of its lines, a pillar with the timetable, a line of light with the next buses and a lit poster. 52 stops along the drive have their real names, and lines from the map.
- **Kajuhova ulica at km 8.7 to 9.3 looks more like itself:** the tall sign of Hofer and dm and the petrol station's prices, two pumps under its roof, a deep clipped hedge at the car park, plane trees with pale patchy bark at the bus stop, a wire fence before the row of garages, and at Bauhaus the flat dark roof in the car park, garden huts, ticket posts, yellow posts and the three purple flags of the car wash. The city's share bikes are grey and green now and stand at low grey posts.
- Speed in heavy rain at 23:00 from 9,000 m, Ultra, 3440x1440: 132 frames a second, before 128 (one run each).
- Not done: 47 of the 99 bus shelters have no name; names were only set within 75 m of the drive. Petrol stations other than the one by Hofer have no pumps. One pair of lines still crosses beside the motorway at 4,977 m.
- **The Lidl on Zaloška looks like the real one.** After Marko's picture: a long low hall of light grey bands, a tall dark glass front at the end towards the car park with the round logo, a trolley shelter and the white tent hall. Behind it the pair of chimneys of the power station is white with red tops, rings and blue feet, on a white building with coloured shapes, instead of red and white all the way up.
- **Petrol stations are petrol stations.** Eight stations near the route have a roof on posts, a glass shop behind it and the colours of Petrol, MOL or INA where halls stood before: Zaloška 158 and 157, Kajuhova 32s, Šmartinska 101 and 45, Tivolska 43, Celovška 148 and the shop at Zaloška 60a. At Tivolska the three concrete umbrellas carry the red band. The shapes come from the laser scan and the aerial photo. At night lamps shine under the roofs. You can drive under them; the posts stop the car.
- **Houses beside them.** Šmartinska 68 to 72 stands on wide pillars over a dark ground floor, with white fronts above. Tivolska 48 is a glass block on round columns with steps before it.
- **Fronts for known chains.** Mercator at Celovška 104 and 163a, McDonald's at Celovška 170, Orion, and the ground floor of the Lidl at Masarykova 6 have glass fronts and the edge band of their brand.
- The roof of the petrol station at Šmartinska 101 has its white ridge as a low gable behind the red band instead of a white box that cut through it.
- **Houses after street photos.** 65 buildings from Kajuhova to the end of Celovška got the colours and shapes of open street photos: the red Union brewery with a drawing of old houses and its name twice, Trg OF 13 with bay windows and a glazed ground floor, the brick house with pale lozenges at Miklošičeva, the dark Situla tower, the yellow silos and the grey tanks under a pink roof at Kajuhova, the green glass hall of Ford, the dark brick block at Šmartinska 56 with an arcade two floors high, the olive villa of Kolinska behind turquoise boards, the four orange-red towers of Celovška with pale strips, the long salmon house with round dormers, the round glass stair tower of Celovška 150, and the stone tower of St Jernej with its red turned spire.
- **Colour in the streets.** Houses without a photo no longer come out white or grey most of the time: walls are cream, yellow, ochre, sand, salmon, apricot, pink, now and then olive, sky blue or brick red, by age and kind of house.
- **The factory fence at Šmartinska** is a row of dark boards, posters and turquoise and orange-red panels, and it stops the car.
- Not done: the fronts of Mercator at Celovška 104, McDonald's, Orion and Lidl Masarykova are guesses after the usual building type; only their outlines are real. The word on the tent hall and the posters are guesses too. Media Market audio and Slovenija avto are unchanged. The order of colours in the row of small houses at 9,690 to 10,030 m, the posters on the boards and what hangs between the photographed places of the fence are guesses. The boards at the end of Celovška 150 are plain colours without names. The skin of the Aleja shopping centre is unchanged. Šmartinska 68 to 72 follows Marko's picture (white), not the older street photo (dark). The lamps under the roofs glow but do not light the ground.
- **A raised grass strip parts the two directions of Zaloška** from the end of the motorway to the Kajuhova crossroads: 2,236 m in 9 pieces of grass and 10 refuges, 0.8 to 4.4 m wide (half of it under 1.2 m), measured from the aerial photo and the laser scan. It has concrete kerbs 13 cm high with a dirty gutter and longer, less mown grass, ends before zebra crossings and is open at junctions. Turn lanes eat into it as they do in reality. The double line that lay there is gone.
- **You can drive over it, but it costs something:** the car goes up the kerb with a knock and down on the other side. There is no invisible wall and it does not launch the car. The lamps in it stop or fold as other lamps do.
- The tall lamps with two arms now stand in the strip, and in the middle of Tivolska and Celovška. They light both sides.
- A few lanes on Zaloška moved by up to half a metre to where the photo has them. Traffic crosses the strip only where it is open.
- **Lidl on Zaloška** has its blue price tower, flags, trolleys and parcel box, the wooden pole with its wire, a lawn and clipped trees.
- **The petrol station on Šmartinska, the one on Tivolska and all others along the drive** have pumps, price signs, flags, boards and bins of their own company, with lawns, hedges and white squares at their mouths where the photo has them. Containers are stacked by the railway behind Tivolska.
- **More of what the street photos show:** three yellow direction gantries before big crossings, advertising boards at Kajuhova, a thick yellow bus lane line on Celovška, garden walls and a stone wall, a palisade, a balustrade, steel posts and rows of bollards, flags on lamps. Pavements are pale with a raised stone edge, or a thin white line, instead of red cycle strips.
- At big crossings the arrows, lane lines and lamps fit the strip.
- Checked: strip crossed at 60 and 150 km/h at three places, both ways: the car keeps its speed within 2 km/h at 150, its body rises by 7 to 32 cm and it stays upright. In heavy rain at 23:00 (3440 x 1440) the graphics card needs 0.1 to 0.2 ms more for a picture, about 7.1 instead of 7.0 ms; the picture rate on Zaloška was 111 to 113 instead of 115 to 116 per second, with other work running on the computer.
- **Not done:** no strip on the short bridge at 6,125 to 6,162 m. No keep-right signs in the strip (the photo shows none).
- **Ljubljana: every traffic light works, also right in front of you.** The 237 lights at 81 junctions and crossings run through red, red and amber, green and amber in a cycle of 90 seconds, each junction with its own plan, and no light is held green for you any more. If you keep to about 45 km/h you meet a run of green lights where the distances allow it.
- **Lights for people on foot:** 554 of them stand at the crossings with lights, on both sides, with a red and a green man. The green man blinks for its last four seconds. Worked out over a whole cycle, no two directions that cross ever have green together, nor cars and the people crossing their way.
- **Traffic obeys the lights** on your road, on the other side and where roads cross. Cars brake in time, stand in line with gaps, set off one after another, and stay out of a junction while there is no room behind it. Where there are two lanes or more, one is left free for you to get past. Tested from 5,500 m to the finish in three overlapping stretches: 1,479 times a vehicle passed a light at the highest traffic setting, never on red.
- **More traffic at the highest setting, with city buses.** In Ljubljana 17 vehicles are within 300 m of you on average instead of 10, at most 38 instead of 19. Buses in the city's green and white are new and keep to the city's streets, from about 5,900 m on, and there are more vans and lorries. The two lower settings and the other tracks keep their amounts.
- **Nobody drives over the green strip on Zaloška.** Whatever stands in the way there is passed in the other lane of the same direction, or waited for. If both lanes are shut, whoever has waited may go round over the kerb on the right.
- Standing cars keep pointing along their lane where it leads across the road, instead of turning straight. Buses and lorries no longer drive beside somebody where the lanes are too close together or the corner is too tight for it.
- Speed in heavy rain at 23:00, Ultra, 3440x1440, highest traffic, mean of two runs: from 7,300 m 120 frames a second (before 124.5), from 10,600 m 118.5 (121.5), from 13,300 m 121 (130.5). The slowest hundredth of the frames is slower too, most of all from 13,300 m: 67.5 frames a second instead of 85.5.
- Not done: buses do not stop at bus stops. The green light of the cars does not blink before amber. Nine traffic lights and eight lights for people on foot are left out for want of room. Nobody walks over the crossings.
- **The railway bridge over Kajuhova at 9.0 km looks like the real one.** After street photos: a long flat deck of dark, streaked concrete on two rows of slanted legs, banks paved with slabs up to the legs, the footpath behind them, a thin railing and the railway's wires above, where solid pale walls stood.
- **The underpass at 11.5 km is an old railway underpass and no longer a smooth grey tube.** Its walls are brown stone with brick above, dark steel girders carry the ceiling, small yellowish lamps burn along both walls by day too, and a grey riveted parapet and two red and white height boards hang over the entrance. Stone walls lead in and out on both sides.
- **Scraping along the wall no longer stops the car dead.** Until now a car that slid along the wall at 11.5 km hit an edge at the entrance and stood still at once, at any speed. In a new test that slides it along both sides of both bridges, both ways, at 58, 119 and 180 km/h, it never gets stuck, thrown up or behind a wall in 144 runs. The hardest jolt along the road is 37 g for one 120th of a second, where the walls begin and end; before it was several hundred.
- No streaks of rain hang below the ceiling of the underpass at 11.5 km.
- New check: `--city-test --bridges --track=ljubljana`, or `--bridges=11472` for one bridge.
- Not done: the narrow slits of light in the ceiling at 11.5 km and the graffiti. The number of legs, the lamps' places and the walls' height outside are judged from photos. A car slides along an unseen wall just before the legs at 9.0 km, so it cannot drive between them.
- **The motorway bridge at 4.8 km in Ljubljana no longer stops the car dead.** The end of the wall between the two carriageways stood half a metre in the edge of the road, and a car that slid along the left side hit it. In the test that slides a car along both sides, both ways, at 58, 119 and 180 km/h, 14 of 72 runs went wrong before and none now; over all four bridges 288 runs, none wrong.
- **No more black, flickering walls above low roofs.** Where a lower part of a house meets a higher one with a sloping roof, some walls were built inside out: 1,044 triangles in the whole city, among them the black band under the upper roof of the hall at 7.5 km. Now there are none.
- The black hall at 9.4 km has a glass entrance with the GENERALI sign above it, and its picture boards hang beside the entrance and no longer over it or under other signs.
- The fence at 11.0 to 11.25 km shows six different picture boards and not one again and again: bottles, apples, bread, carrots, a cup and flowers, all drawn by us.
- The tower at 15.75 km stands with its lowest windows above the lawn; the slope no longer cuts through them.
- The black slot between two parts of the house at 14.5 km is closed, and the thin red slivers on the house with the pizzeria at 12.6 km are gone.
- Not done: the plain wall below the tower's windows and the new picture boards are our own guess and not taken from photos.
- The side of the Lidl house at 12.3 km and the hall behind it no longer have windows that run into the asphalt.
- Plates from Nova Gorica and Tolmin say GO again. They said GA, an area that does not exist, because the plates' picture had no O.
- **A raised strip now parts the two directions of Tivolska and Celovška too**, from 12,813 m to the end of the drive, 1,630 m in 15 pieces: grass or concrete with a kerb, as the aerial photo has it, open at junctions and with small islands at crossings. Every lamp between the directions stands in it, none on bare asphalt any more. As on Zaloška you can drive over it.
- Some lanes there moved to where the photo has them, most of them by less than 0.6 m, one of the other direction by up to 1.55 m because half of it ran on the grass.
- **Crossings are painted the way they are in life:** lane lines and arrows end at the stop line, the stop line lies before the zebra, and where two zebras met at an angle there is one. At Litostrojska there are rows of white squares and no zebra. The crossing at Gosposvetska has its red bands for bicycles.
- Yellow dashes and the word BUS at the far stop near the end of Celovška; three blue direction boards over the road behind the finish; three dark conifers beside the railway.
- Eight different advertisements instead of three on the long wall at 9.5 km. Coloured flags at the car dealer. The parcel locker has a back.
- The bank at the raised car park at 6.6 km is even and ends at a concrete wall; before, its jagged edge threw a car up. The bridge at 6.1 km has one barrier in the middle instead of two running into each other.
- Trees keep more than half a metre away from lamps and signals, those at 9,780 m stand on grass, and the plane trees show no bare pale bough any more. Railway masts no longer stand far below their tracks.
- Checked: the strip on Celovška crossed at 60 and 150 km/h at two places each, both ways: the car keeps 147 to 148 of 150 km/h, its body rises by 10 to 28 cm and it stays upright. Nobody gets through 69 walls, none of 102 things behaves wrongly when hit, 288 runs along the walls under the bridges end well, no tree touches a wire. Looked at by day, at night, in rain and in deep snow.
- **Not done:** the bus bays of the other direction at 13,740, 14,150, 14,940 and 15,390 m (the map has no bays there, so their yellow paint is missing too); the graffiti wall at 15,560 m (newer aerial photo shows a hedge and parking places there).
- **The dense traffic costs less, and drives as before.** In Ljubljana at the highest traffic setting each vehicle now takes its turn to think and steer after a number of steps that depends on how far from you it is, and the turns are spread evenly instead of falling together. In between it glides on along its line. Measured alone it takes 0.40 ms a step on average instead of 0.56, and one step in a hundred takes more than 0.79 ms instead of 1.17. The first version, with about half the vehicles near you, took 0.47 and 0.74.
- City buses between 16 and 55 m away have fewer triangles: 21,725 instead of 25,984. Close by and far away they are as before.
- Nobody swings back to its own side in front of somebody who comes the other way, and whoever goes round something now looks far enough ahead for posts and rails before it turns in again.
- Speed in heavy rain at 23:00, Ultra, 3440x1440, highest traffic, mean of two runs each: from 7,300 m 118.5 frames a second (before 118), from 13,300 m 119 (110.5). The slowest hundredth of the frames: 60 frames a second (54.5) and 75.5 (59.5).
- Not done: a car that was wrecked and comes back further on still costs one slow step of about 10 ms while its dents are taken out.
- **City buses get past you at corners without hitting you.** When you stand in a bend, a bus now looks at its whole way past you first, with its nose and tail swinging out, and only goes if that fits. Before, in about half of the starts at the corner into Celovška, one drove into you or into another car.
- A bus that stands beside you at a red light stays where it is and no longer swings back into you.
- In sharp corners both axles of a bus now follow its lane. It no longer jerks sideways and backwards there, and whoever drives behind it or beside it knows where its tail really is.
- **Those who come the other way let a waiting bus through.** If a bus has found no gap for 8 seconds, they stop far enough back for it to get past you and home to its side, if gentle braking is enough for that.
- A bus or lorry whose lane ends right beside you drives on past you and then moves over. Before, it could stand there for good, with everybody behind it.
- Two cars that stand close together behind you no longer wait for each other for ever: on the same side the one in front goes, and if they want past on different sides, one pulls out gently.
- Cars that go round something in a bend wait for a bus that comes the other way, because it needs some of their side too.
- All this costs a little: the dense traffic takes 0.43 ms a step on average instead of 0.41, and one step in a hundred takes more than 0.87 ms instead of 0.82 (mean of two runs each).
- Traffic test: `--seed` also starts the traffic lights at another moment, the light test waits beside each light for a whole round of its colours, and the queues are watched for two whole rounds. Without things along the road (`--no-things`) there are no lights, so the light test is left out there.
- Not done: where nearly every vehicle is a bus, which the game never has, queues behind you still last up to two and a half minutes, as before. About once in six runs of the fast drives somebody still moves over 1.8 to 1.9 seconds ahead of you instead of at least 2, also as before.

The giant CAT:

- A tabby a little bigger than an elephant, 4 m at the shoulder, stands beside each track. It is off to begin with: Settings, Game, "Giant CAT beside the track" brings it in and takes it away, also in the middle of a drive.
- On Cormorant Coast it stands 500 m after the start with the sea behind it, on Vršič in the meadow of a hairpin at 5.5 km, in Ljubljana on the grass at 10.3 km.
- Its coat is a million hairs of their own, with stripes, rings and an M on the forehead. They move in the wind, stick together in the rain, take snow on the head and back, and glow at the edge against a low sun.
- It is alive: it breathes, blinks, flicks its ears and moves its tail. When the car comes within 170 m, its eyes and then its head follow it. Its pupils are slits by day and wide at night, and its eyes shine green in the headlights.
- It is solid: thrown at its legs from all round at 43 and 126 km/h, the car never got through on any track. There is room under its belly, though.
- At 3440x1440 on Ultra it costs 2.8 ms a frame right beside it (118 instead of 177 frames a second), less further off and nothing where it is out of sight. Switched off, nothing of it is loaded or drawn.
- It is made from nothing by `tools/catbuilder/`. New checks: `--cat-test`, `--cat-shots`, `--cat-find`.
- Not done: it stays where it is and makes no sound.

Races against computer drivers:

- Race against others in the main menu: a race over the whole track against one to seven computer drivers, on all three tracks, with traffic, weather and snow as they are set. You start at the back of the grid.
- The others drive cars you can choose too, about as quick on that track as yours, with the same engine, tyres and weight and no help. Easy, normal, hard and very hard set how much of the grip they use. Normal is about as quick as the best times driven so far with the Corsaire T4.
- They follow a racing line, brake in time, overtake where there is room, keep right for oncoming cars, and slow down for rain and snow. If they get stuck they back off and go round, or are put back on the road.
- On screen: your place, the order with the gaps in seconds, and the others on the small map. At the end there is a list of results.
- Keep the field together (on by default): those far ahead of you ease off a little, those far behind try harder.
- The three nearest opponents can be heard. How that sounds has only been measured, not listened to.
- A car that blocks the road for an opponent for good is taken away: after 4 s if you cannot see it, after 12 s if you can.
- What the drivers think and the sums of their tyres, springs and engines are done on other processor cores. The race comes out the same as on one core (compared over 1.5 to 2.5 km).
- New check `--race-test`: a whole race with a computer driver in your car as well. In the last seven races, on all three tracks, with traffic, in heavy rain and in snowfall, nobody had to be put back on the road.
- Frame rate at the start of a race in heavy rain at 23:00 with busy traffic (Ultra, 3440x1440, FSR 4), alone and with five opponents: Cormorant Coast 109 and 99, Ljubljana 120 and 97, Vršič 112 and 98. With seven on Vršič 88.
- Not done: championships and other kinds of races. Races do not count for the best times. In traffic on Vršič the opponents still queue at times: up to 32 s of standing in a race of about 15 minutes. With opponents the frame rate stays below 120 in heavy rain.

## Changes with distance that nobody should see (2026-12-31)

- The coast's ground, plants and trees changed shape and colour a few metres in front of the car. Each now comes from one source at every distance.
- Ground beside the road (`rough_ground.gd`, `terrain.gdshaderinc`): every point sinks little by little into the shape of the next coarser version before that one takes over, and up to 150 m away its colour and light come from the finest points, whichever version is drawn. Rock, earth and grass no longer appear as one gets closer.
- Bushes and grass (`low_plants.gd`, `open_land.gd`): the same twigs and blades from near to far. With distance some shrink away one by one and the others grow for them (`thinning`). Grass reaches 105 m instead of 62. No more dots.
- Trees stay models for 9 to 10 of their heights instead of 5. The pictures further off turn with the viewer by the depth they hold (`deep_turn` in `trees.json`) and no longer jump from one side to the next.
- Ljubljana's street and bank trees stay models for 5 heights instead of 2.3, those of its woods for 3.2 instead of 1.8, and their pictures turn too. Its bushes, hedges, lawns and rough grass (`city_green.gd`) come from one source as on the coast: bushes and hedges reach 420 m, grass 92 m. Vrsic is as it was.
- `build_trees.py --only=values` also works out where the levels of a tree change.
- The coast's bushes are all there up to 220 m (plants setting: ultra), then one in three stands for the others more and more up to 400 m, and the last fade out around 620 m. Before, two in three were gone by 130 m, and slopes stood bare until one was close.

## Ljubljana: hedges without black gaps, bushes that keep their height (2027-01-01)

- Clipped hedges had rows of black gaps from some 40 m on: the twigs left at that distance stood in bunches, and the nearly black inside of the hedge showed between them. They are spread evenly now however few are left, the inside is a shaded green, light and snow no longer lie on it in stripes a metre apart, every other metre is turned round, and hedges over 1.7 m have a model of their own, so that their twigs are not drawn out.
- Hedges and bushes were drawn up to a quarter taller from afar and sank as one came closer, so that what stands behind them seemed to grow. Measured from 12 to 320 m, their height now stays within 3 %. At the end of their range they go twig by twig instead of growing out of the ground.
- The coast and Vršič are drawn as before.

## The CAT walks (2027-01-01)

- The giant CAT strolls about near its place on every track, at a walk of 1 m a second. Its legs have joints now: a paw that carries stays where it is on the ground, the wrist folds and the heel rises as it lifts, the shoulder blades glide, hips and spine swing along.
- Between strolls it stands and looks round, or sits down with its tail along the ground.
- It keeps off the road: on each track it has a map of free ground, clear of roads, streets, trees, fences and steep slopes, and only sets off on a way that stays on it from nose to tail. In 40 minutes of walking on each track it never came nearer than 4.8 m to the edge of the road.
- When a car stands close before it, it stops and looks. It is as solid walking and sitting as it was standing.
- Not done: it does not cross the road or touch cars, and it leaves no tracks in snow.

## Ljubljana's houses no longer look alike (2027-01-01)

- Plaster is no longer the same blotchy pale coat everywhere. Walls are smooth, sprayed, combed or scored into blocks, concrete slabs as cast, washed or ribbed, and the sheet metal of halls is wavy, lying or upright.
- Some houses are freshly done up and clean, others worn or streaked from decades of rain.
- Windows have bands, strips or lines round them in another colour, or cornices on old town houses. Many have wooden shutters or roller blinds, some of them half down. One house can have windows of two widths.
- The foot of the wall is plain, dressed stone or tiles. Town houses may have stone corners and a ledge between the storeys.
- Stairwells show from outside: windows half a storey higher, or a strip of glass blocks.
- Balconies have different railings, and some are glazed in, have a cloth over the railing, an awning or washing. Some shops have awnings.
- No house has nearly the same colour as its neighbour. Houses whose colour was set by hand keep it.
- Frame rate at 3440x1440 (Ultra, FSR 4, busy traffic), before and now, one drive each. Heavy rain at 23:00: 92 and 96 at 7.3 km, 122 and 126 at 12 km, 109 and 109 at 13.3 km, 104 and 103 at 14.4 km. Clear day: 124 and 122 at 13.3 km, 128 and 131 at 14.4 km. Differences this small are within the scatter of such drives.
- Not done: the shapes of the houses, their roofs and the small sheds are as they were. What each house got is drawn by lot from its kind and year, not taken from the real one.

## Other cars stay on the ground, the CAT is on (2027-01-01)

- Other cars that are hit no longer fly off (`knockable_car.gd`). The body of a driven car ends 0.2 m higher, clear of the road. When something hit it, that body reached down again all at once, into the car that had hit it, and the two were flung apart: a plain hit from behind could throw a car 2.5 m into the air. It now comes down little by little.
- A wreck's whirling, turning over and rising are limited, as the player's car has long had it for its spin. How far it is pushed along is as before, and the player's car is untouched.
- New check `--crash-test --hits`: 9 kinds of vehicle struck standing, from behind, head-on, from the side and aslant, at 10 to 55 m/s, over 500 blows. `--crash-test --rampage=200 --with-traffic` drives into the track's own traffic.
- The giant CAT is on by default. Existing players get it once as well; whoever then switches it off keeps it off. Tests run without it unless `--cat` is given.

## Ljubljana: denser traffic, horns, late drivers (2027-01-01)

- The highest traffic setting has 69 other cars around the player instead of 41 (38 on the player's way, 31 on the opposite one).
- Who reaches a light up to 1.6 s after it has turned red, with nobody in the way, drives on all the same. Lorries and buses never do. Nobody else drives through on red.
- Drivers use their horns: a tap for somebody who does not see that it is green, the usual one or a long one for a racer who stands in the way, for a wreck, for somebody who makes them brake hard and for whoever slips through on red. Only near the player, never two at once, each car with its own pitch. New sounds `horn_tap.wav` and `horn_long.wav`, made by `build_sounds.py`.
- `--traffic-test`: late drivers are counted apart from those who drive through on red by mistake (none may), and those behind a standing player have to use the horn now and then, but not all the time. One line at a red light a drive may leave no way past. `--things-test` tries another place when the car passes 0.7 m beside a thing instead of 0.8 m: one fence was missed by just that.
- Where the lanes swing aside together, a driver who wants to move over now judges by where its own lane will be: before, somebody could move into a car that stood there, or pull over right in front of the player.
- From a standstill a car turns out only as steeply as its tail, which swings the other way, has room beside whoever stands there. `--traffic-test --part=tail` checks that at the Zaloška place where two cars ended up in each other.
- Frame rates at 3440x1440 in heavy rain at night, main against this: 106 and 108 fps at 10600 m, 128 and 124 fps at 12000 m, 110 and 106 fps at 900 m, 107 and 107 fps at 13300 m.
## The giant CAT is lighter on the graphics card (2027-01-02)

- It looks the same: pictures before and after, in the same spot and pose, differ about as much as two pictures of the same version, or a little more without it being visible. Compared standing, in the middle of a step and sitting, by day, in heavy rain at night, and in the mirror of the puddles.
- Short and distant hairs are drawn with fewer corners, and there are fewer hairs with distance: at 40 m there were about ten to each dot of the picture. Right up close every hair is still there.
- The coat is sorted into 120 patches, so that the engine leaves out those outside the picture. The mirror of the puddles shows every fourth hair, wider.
- Graphics card time at 3440x1440 (Ultra, Ljubljana), as frames a second without it, with it before, and with it now. Clear day: 160, 110 and 128 beside it, 162, 121 and 149 at 40 m, 137, 127 and 133 at 100 m, 146, 138 and 142 at 200 m. Heavy rain at 23:00: 153, 95 and 116 beside it, 156, 103 and 139 at 40 m, 129, 115 and 124 at 100 m.
- Not gained: with the nose nearly in its fur (9 m from its middle) it is 117 instead of 111, as all hairs are needed there. Leaving out the hairs its own body hides brought almost nothing, because fur peeks past the edge everywhere.

## Traffic and loading on other processor cores (2027-01-02)

- The traffic in Ljubljana thinks on another processor core while the game goes on. What grows along the road, and the ground itself, are made ready on other cores too. The main core only puts them into the world, a little in each frame.
- There are fewer short hitches while driving. Measured at 3440x1440, Ultra, FSR 4, at night in heavy rain with dense traffic, as the frame rate of the slowest 1 % of frames (middle of three rounds, before and after): Cormorant Coast 67 and 80, Ljubljana at 13.3 km 66 and 76, the start of Ljubljana 69 and 71, Vršič 93 and 94. The average stays about the same, because the graphics card sets it: coast 97 and 97, Ljubljana at 13.3 km 106 and 112, start of Ljubljana 111 and 109, Vršič 110 and 111. At the start of Ljubljana the test car did not drive quite the same way before and after, so those numbers say little.
- With half as many cars again in Ljubljana (63 instead of 41, only for the measurement) the slowest 1 % went from about 58 to 69, the average from 99 to 107.
- It helps with fewer cores as well. With the game kept to 8 cores the coast went from 75 to 80 and Ljubljana at 13.3 km from 77 to 85, with 6 cores from 73 to 84 and from 76 to 85. That was the same processor with part of it switched off for the game, not a smaller one.
- After a restart in Ljubljana the road is clear at once.
- New test: `--loading-test` flies along the road and looks whether all plants and ground come and go. `--one-core` keeps the traffic's thinking and the looking for plants on the main core, to compare.

Not done: the traffic on the coast and on Vršič, with its nine cars, still thinks on the main core. In a jam in Ljubljana a car that pulls out at a slant can brush the one beside it by a few centimetres; the test finds one such place, at the Zaloška junction.

## Ljubljana: no grass on the motorway before the exit (2027-01-02)

- A hole in the asphalt at 5.8 km, where nothing was known of the ground, showed as a patch of grass between the lanes. Holes that carriageways close in on all round are now asphalt, unless the aerial photo shows something growing there. The whole drive was searched for more: this was the only one on a roadway.
