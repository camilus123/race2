"""Builds the whole track Ljubljana from the downloaded data into data/tracks/ljubljana, on the processor only,
about ten minutes (four when the shapes from the map and the photo are there already).

    python -X utf8 tools/trackbuilder/ljubljana/build.py [step ...]

Without names all steps run, in this order. All settings are in draft.json, the paint in paint.txt.
  near_points   the laser scan's points near the drive
  road          the driven line, its widths, heights and bends
  terrain       the ground, 2 m near and 20 m far
  skyline       the mountains on the horizon, 15 to 75 km away
                (measure_median.py, by hand and only when it changes, measures the grass strip in the middle of Zaloska: median.json)
  build_lanes   the lanes that traffic drives in, from lanes_read.json and the map; the ground follows them
  map_shapes    roads, paths, car parks, lawns, rails and water from the map; colours from the photo
  build_paint   the paint and wear of the driven road
  build_tubes   the tunnels
  build_kinds   surfaces and colours of the ground further away
  build_streets the ground beside the drive in triangles, bridges, rails, guard rails
  package       copies it all into the game and writes track.json
  buildings     outlines, heights and kinds of the buildings
  build_city    the buildings as meshes, on the ground that package has put into the game (needs pip install mapbox_earcut)
  scan_cars     finds the cars in yards and car parks on the photo (judge_cars, car_yards; yard_lorries.txt has the lorries, by hand); eight minutes, so only when it is named or has never run
  build_things  what stands in the streets: lamps and their light, traffic lights, signs, fences, parked cars, the railway;
                things.json holds what is set by hand, stops.json the names and lines of the bus stops. thing_rules says where
                benches, bins and bicycles may stand; street_use.json and street_wires.npz hand that and the wires on to the next two
  build_green   trees, hedges, bushes and grass on that ground, clear of the buildings (needs pip install numba);
                green_check.py --wires finds crowns that touch a wire, paint_check.py lines that cross, touch, kink or step
  build_close_things  tables, plants, boards and weeds on the pavements, clear of all that
  build_sounds  where there are churches, railways, woods and house fronts to be heard
The pictures of plaster, brick and tiles come from build_facades.py, which only has to run when they change."""
from common import *
import subprocess

STEPS = ("near_points", "road", "terrain", "skyline", "build_lanes", "map_shapes", "build_paint", "build_tubes", "build_kinds", "build_streets", "package", "buildings", "build_city", "scan_cars", "build_things", "build_green", "build_close_things", "build_sounds")
for step in sys.argv[1:] or STEPS:
    if step not in STEPS:
        raise SystemExit(f"no step {step}; there are {', '.join(STEPS)}")
    if step == "scan_cars" and not sys.argv[1:] and os.path.exists(os.path.join(OUT, "photo_cars.npz")):
        continue
    print(f"[{step}]", flush=True)
    subprocess.check_call([sys.executable, "-X", "utf8", os.path.join(HERE, step + ".py")])
