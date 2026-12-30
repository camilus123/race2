"""What there is to hear along the drive: data/tracks/ljubljana/sounds.json, read by scripts/audio/city_sounds.gd.

    python -X utf8 tools/trackbuilder/ljubljana/build_sounds.py        (after package and buildings)

From OpenStreetMap: churches, the railway, woods. From the buildings: how built up a place is, and how far away the
house fronts are on both sides, for their echo. The sounds themselves are made by tools/soundbuilder."""
from common import *
import json
import numpy as np
import shapely
from pyproj import Transformer
from shapely import LineString, Polygon, STRtree
from shapely.ops import linemerge
from map_shapes import Ribbon, osm, polygons

DEST = os.path.abspath(os.path.join(HERE, "..", "..", "..", "data", "tracks", "ljubljana"))
STEP = 25                # metres between samples of what a place is like
FRONT_STEP = 5           # and between samples of the house fronts
FRONT_TO = 32.0          # metres from the middle of the road an echo is worked out for
BELLS_TO = 900.0
RAILS_TO = 700.0
FAST = 80                # km/h: from this speed limit on the road counts as a motorway


def main():
    c = json.load(open(os.path.join(OUT, "centerline.json")))
    info = json.load(open(os.path.join(OUT, "road.json"), encoding="utf-8"))
    o = np.array([info["origin"]["easting"], info["origin"]["northing"]])
    rib = Ribbon(c)
    at = np.arange(0, rib.n, STEP)
    things = osm(rib.p[::20] + o, 900)

    houses, tall = [], []
    for b in json.load(open(os.path.join(OUT, "buildings.json"), encoding="utf-8"))["buildings"]:
        q = np.array(b["outline"]).reshape(-1, 2)
        p = Polygon(q * [1, -1])
        houses.append(p if p.is_valid else p.buffer(0))
        tall.append(b["eaves"] - min(b["ground"]))
    tall = np.array(tall)
    tree = STRtree(houses)

    # How built up: the floor area within 130 m, against what a dense quarter of the city has.
    town = []
    for i in at:
        ring = shapely.Point(rib.p[i]).buffer(130.0)
        k = tree.query(ring, predicate="intersects")
        town.append(float((shapely.area(shapely.intersection(np.array(houses, object)[k], ring)) * np.clip(tall[k] / 3.0, 1.0, 6.0)).sum()))
    town = np.clip(np.array(town) / (np.pi * 130.0 ** 2) / 0.9, 0.0, 1.0) ** 0.6

    wood = [p for kind, tags, g in things if kind != "n" and (tags.get("landuse") == "forest" or tags.get("natural") == "wood") for p in polygons(kind, g, o)]
    wood = shapely.union_all(wood)
    shapely.prepare(wood)
    woods = np.array([shapely.intersection(wood, shapely.Point(rib.p[i]).buffer(90.0)).area / (np.pi * 90.0 ** 2) for i in at])

    limits = json.load(open(os.path.join(DEST, "lanes.json"), encoding="utf-8"))["roads"][0]["limit"]
    fast = np.array([float([v for m, v in limits if m <= i][-1] >= FAST) for i in at])

    def even(x, over=3):
        k = np.hanning(2 * over + 3)[1:-1]
        return np.convolve(np.pad(x, over, "edge"), k / k.sum(), "valid")
    town, woods, fast = even(town), even(woods), even(fast)

    # The wall one would look at from the middle of the road, straight to the side; 0 = none near.
    fronts = {}
    for side, name in ((-1.0, "left"), (1.0, "right")):
        out = []
        for i in range(0, rib.n, FRONT_STEP):
            ray = LineString([rib.p[i], rib.p[i] + rib.right[i] * side * FRONT_TO])
            near = 0.0
            for k in tree.query(ray, predicate="intersects"):
                if tall[k] >= 5.0:
                    d = shapely.distance(shapely.Point(rib.p[i]), shapely.intersection(houses[k], ray))
                    near = d if near == 0.0 else min(near, d)
            out.append(round(float(near), 1))
        fronts[name] = out

    def height(p):
        return float(rib.z[np.hypot(*(rib.p - p).T).argmin()])
    bells = {}
    for kind, tags, g in things:
        if kind == "n" or tags.get("building") not in ("church", "cathedral") or "catholic" not in tags.get("denomination", "") or not tags.get("name"):
            continue
        area = shapely.union_all(polygons(kind, g, o))
        if area.is_empty:
            continue
        p = np.array(area.centroid.coords[0])
        if np.hypot(*(rib.p - p).T).min() < BELLS_TO:
            # A big church has a big bell: 1 for the cathedral, more for higher ones.
            bells[tags["name"]] = [round(p[0], 1), round(height(p) + 25.0, 1), round(-p[1], 1), round(float(np.clip((1500.0 / area.area) ** 0.25, 0.8, 1.5)), 3), tags["name"]]

    lines = [LineString(g - o) for kind, tags, g in things if kind == "w" and tags.get("railway") == "rail" and tags.get("usage") == "main" and "service" not in tags]
    joined = linemerge(shapely.union_all(lines))
    rails = []
    for q in sorted(joined.geoms if hasattr(joined, "geoms") else [joined], key=lambda q: -q.length):
        p = np.array([q.interpolate(s).coords[0] for s in np.arange(0.0, q.length, 50.0)])
        near = np.array([np.hypot(*(rib.p - a).T).min() for a in p]) < RAILS_TO
        p = p[near]
        # Tracks beside each other are one railway here.
        if len(p) < 8 or any(np.hypot(*(np.array([(x, -z) for x, _, z in r]) - p[len(p) // 2]).T).min() < 40.0 for r in rails):
            continue
        rails.append([[round(float(a[0]), 1), round(height(a) + 2.0, 1), round(float(-a[1]), 1)] for a in p])
    r = lambda v: np.round(v, 2).tolist()
    doc = {"_about": "What is heard along the road, made by tools/trackbuilder/ljubljana/build_sounds.py, described in docs/TRACK_PIPELINE.md",
           "step": STEP, "town": r(town), "woods": r(woods), "fast": r(fast), "front_step": FRONT_STEP, **fronts, "bells": sorted(bells.values(), key=lambda b: b[4]), "rails": rails}
    path = os.path.join(DEST, "sounds.json")
    json.dump(doc, open(path, "w", encoding="utf-8"), separators=(",", ":"), ensure_ascii=False)
    print(f"  {len(bells)} churches with bells, {len(rails)} stretches of railway ({sum(len(q) for q in rails) * 50 / 1000:.1f} km), fronts beside {np.mean(np.array(fronts['left']) + np.array(fronts['right']) > 0):.0%} of the road, {os.path.getsize(path) / 1e3:.0f} kB")
    for m in range(0, rib.n, 500):
        k = m // STEP
        print(f"  {m:6d} m  town {town[k]:.2f}  woods {woods[k]:.2f}  fast {fast[k]:.1f}  left {fronts['left'][m // 5]:.0f}  right {fronts['right'][m // 5]:.0f}")


if __name__ == "__main__":
    main()
