# Nordschleife, first draft (1 January 2027)

The lap and the ground around it, made from the data in `data_raw/nordschleife`. The game does not load it yet.

    python -X utf8 tools/trackbuilder/nordschleife/build_draft.py

Processor only, at low priority, about two minutes. Writes to `data_raw/nordschleife/draft` (not in git): `centerline.json` (with `"closed": true`, one lap, the last point a metre before the first) and the two `.r16` files in the game's format, `road.json` (start, checkpoints, the lap's own bridges, names of the sections by metre), `terrain.json`, and three pictures. Settings are in `draft.json`.

The steps: `near_points` cuts the points beside the track out of 13 GB of laser scan; `strips` lays them out along the map's line; `edges` finds the edges of the asphalt by how little light it sends back; `road` makes line, width, height and crossfall; `terrain` the ground; `pictures` what to look at.

## Checked

- 20,776 m round. The race series on the track gives 20,800 m. No seam: height, crossfall and width run on from the last point to the first.
- 334.8 m above the sea at Breidscheid to 627.7 m just after the T13 straight, 293 m apart. The race series gives 320 and 620 m, about 300 m apart.
- Steepest 15.7 % up (before Hohe Acht) and 14.5 % down (Sprunghügel), at single metres. The race series gives 17 % and 11 %. Ours are measured, so they stay.
- Width 6.3 to 12.0 m, middle value 7.6 m. Both edges were seen in the scan on 98 % of the lap. On the aerial photo they fit by eye at the six bends in `photo_check.png`; the rest was not compared with the photo.
- Height from laser points on 99.9 % of the lap. The state's own 1 m model differs from it by -6 to 5 cm (98 % of the places).
- Crossfall -8.7 to 10.4 degrees as a straight slope from edge to edge.
- No ground above the track, no gaps in the ground. 424 of 720 ground pieces lie within 600 m of the track.
- Tightest bends: about 20 m radius (T13 entry, Wehrseifen), 23 m (Sabine-Schmitz-Kurve), 29 m (Adenauer Forst, Karussell), 30 m (Exmühle).

## Known weak spots

- The Karussell and the Mini-Karussell are hollow: the surface leaves a straight slope by up to 0.36 m and 0.21 m. The game draws a road as a straight slope, so it needs a real cross-section there. The true shape is kept in `road.npz` (`cells`, `hollow`).
- The start line stands 100 m into the T13 straight. That is a guess, not read from a source.
- Edges are carried through where a side road, a pit lane or an apron opens (listed by `edges.py`), and where the asphalt is patched at Kallenhard.
- Kerbs, guard rails, fences, trees, buildings, paint and the Grand Prix circuit are not in the draft.
- The road bridges over the lap (at about 4,093 and 19,839 m) are missing. The five bridges the lap itself crosses are known, without their sides.

## A spot for the giant CAT

The lawn inside the Karussell: metre 12,130, 20 m to the left of the middle (`"at": 12130, "side": -20`). It is level (0.1 m over its length), 14 m from the asphalt, and the lap drives round it. Over the bare ground it is in view from 160 m before; trees were not counted. Try it with `--cat-find` once the trees stand. Marko would like her to walk across the road later.

## What in the game assumes a start and an end

Found by reading the code at 8fe97fa; nothing was changed or run. Without changes a closed lap cannot be finished: the finish would lie past the last point of the road.

**Road and places on it**
1. `track_data.gd`: `index_at`, `tangent`, `nearest_index`, `_nearest_stacked`, `distance_between` and the curvature stop at the first and last point. A search from a hint stays stuck at the end instead of going on at metre 0. Nearly everything else asks these, so they come first.
2. `racing_line.gd`, `mirror.gd`, `snow_bed.gd`, `puddles.gd`, `hud.gd`: walk along the points themselves, each with the same stop at both ends.
3. `road_builder.gd`: the mesh runs from the first point to the last, so a metre of road is missing at the seam. `track_world.gd` (`_end_wall`) puts a solid barrier across the last point, and `forest.gd` keeps trees away from it.

**Race**
4. `race_session.gd`: progress only grows from `start_dist` to `finish_dist` and there is one run, no laps. The search for the car's place stops at the ends, and after leaving the track it looks "anywhere behind", which on a loop is everywhere. It needs a distance that goes on counting over the seam, and rules for lap 2 and after.
5. Timing and saved times: start and finish are two gates (`track_world.gd`, `hud.gd`); here they are one line. Times are kept per track and car, so a flying lap needs its own list beside a standing start.
6. Ghost (`ghost_car.gd`): its distance along the road never goes back, so it stands still at the seam, and it ends with its run. For several laps it has to start again at each.
7. Opponents (`opponents.gd`, `race_driver.gd`, `racing_line.gd`): order and gaps compare plain metres, so a car just over the line counts as a lap behind. Their line and braking are planned to an end, the grid only reaches back to metre 6, and after the finish they stop before the end of the road, which here is the racing track.

**Around the track**
8. Traffic (`traffic.gd`, `lane_traffic.gd`): cars come from ahead and leave behind by metre, and both directions are used. A race track is one-way: no traffic, or slower cars on a public day in our direction only. The traffic code is being moved to other processor cores now, so this waits.
9. HUD: the progress bar runs from start to finish, and the small map stops at the ends. A lap counter and last and best lap are missing.
10. Furniture (`road_furniture.gd`): kilometre boards count from the start line to the finish, and pole lines are led away from both ends.
11. Loading: the start is loaded first by distance through the air (`terrain_streamer`, `forest.prime`), so the seam should load like any other place. `close_look.gd` and `snow_bed.gd` use `track.length` as the last metre.
12. Tests: `autotest`, `drive-test`, `race-test`, `crash-test`, `camera-test`, `fast-test` and others drive from `start_dist` to `finish_dist`. Each needs a lap over the seam.

Suggested order: 1 to 3 behind a `closed` switch that leaves the three other tracks as they are, then one timed lap (4 and 5), then ghost and HUD, then opponents and several laps.

## Sources

- Heights, laser scan (flown 20 and 21 March 2025) and aerial photo (2023): LVermGeo Rheinland-Pfalz, dl-de/by-2-0.
- The lap's course and section names: OpenStreetMap contributors, ODbL 1.0.
- Hills further away: Copernicus DEM GLO-30.
- Figures to compare with: <https://www.nuerburgring-langstrecken-serie.de/en/the-nurburgring>.
