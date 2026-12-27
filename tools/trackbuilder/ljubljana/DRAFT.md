# Ljubljana, first draft (27 December 2026)

Road, ground and building outlines only, made from the data in `data_raw/ljubljana`. The game does not load it yet.

    python -X utf8 tools/trackbuilder/ljubljana/build_draft.py

Processor only, two threads at low priority, about five minutes. Writes to `data_raw/ljubljana/draft` (not in git): `centerline.json` and the two `.r16` files in the game's format, `road.json` (start, finish, bridges, tunnels, underpasses, street names by metre), `terrain.json`, `buildings.json`, and three pictures. Settings and the road edges read off the photo are in `draft.json`.

## Checked

- 15.96 km along the drawn route, 278 to 337 m above the sea, steepest 4.5 %. Width 7.2 to 21.0 m.
- The ribbon's middle is within 0.28 m of the middle of the paved road on 95 % of the drive. It leaves it on purpose where junction corners are rounded, up to 7.8 m at Tivolska to Celovška.
- Heights come from laser points on the road for 92 % of it. The rest is under a roof or a bridge, where height and slope are carried through from both ends: inside the tunnels the height is an estimate.
- Tightest bends: 13 m radius (Tivolska to Celovška), 17 m (Zaloška to Kajuhova; Šmartinska at the turn to the railway), 18 m (Kajuhova to Šmartinska), 21 m (Šmartinska to Masarykova), 24 m (exit to Zaloška).
- The near ground has no gaps. It rises above the road only at five single metres, all at tunnel mouths.
- 8,887 buildings within 450 m, 942 of them within 60 m. Height from the scan for 7,967, the register for 552, the number of floors for 148, a guess for 220. Where scan and register both have a height (6,620) half agree within 0.4 m and 90 % within 1.5 m.

## Known weak spots

- The road by the station (12.55 to 12.8 km) is the same on the map, the photo and in the scan of 2015: there the westbound road swings north in front of the station. An earlier version of these notes called the map newer than the other two, which was wrong. The right-turn lane before Dunajska (12.70 to 12.77 km) is left out of the width. The Emonika buildings going up beside it have guessed heights.
- The corner Tivolska to Celovška runs over a small traffic island.
- 227 outlines cover two heights, such as a tower on a low part (flag `steps`): they need splitting, 45 of them within 60 m of the road. Some large outlines are underground garages and overlap the houses above.
- Building heights from `register`, `floors` and `guess` have not been checked one by one. Of the four sources only the scan was compared with another.
- On divided roads only our own carriageway is in the draft. The other one, side streets, pavements, kerbs, lane paint, trees, rails and signs are not.

## Shared code the full build will need changed (nothing changed yet)

1. Tunnels: an opening in the ground at both ends, a tube with lights, no rain, sun or sky light inside, and a camera that stays inside. The holes `ground_blocks.gd` already cuts for the fine ground may serve for the mouths.
2. Things above the road: the Litijska bridge and three railway bridges, as solid scenery with a ceiling.
3. Near ground only where needed: 394 of 1,224 chunks lie near the road, the file holds all (40 MB).
4. Buildings from outlines, thousands of them: `places.gd` makes up to three boxes a house, for a few dozen.
5. City roads: kerbs and pavements in place of shoulder and verge, lane paint by lane count, and a width that changes from 7 to 21 m.
6. Traffic that knows one-way stretches (0 to about 8.9 km and parts after) and drives the other carriageway too.
