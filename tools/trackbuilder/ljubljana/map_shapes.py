"""What lies on the ground around the drive, as flat shapes in metres from the track's origin (x east, y north).

    python -X utf8 tools/trackbuilder/ljubljana/map_shapes.py        (after road.py)

From OpenStreetMap: carriageways, paths, car parks, lawns, rails, water. Where the map says nothing, the aerial
photo tells green from paved. Writes work files other steps read: photo_ground.npz (colour and green, 1 m) and
shapes.pkl."""
from common import *
import json, pickle
import numpy as np
import cv2
import shapely
from shapely import LineString, MultiPolygon, Point, Polygon, STRtree
from shapely.ops import linemerge
from scipy.ndimage import gaussian_filter, uniform_filter
from PIL import Image
from pyproj import Transformer
from elevation import open_source

Image.MAX_IMAGE_PIXELS = None
WORK = os.environ.get("LJ_WORK", os.path.join(RAW, "work"))
GRID = 0.01


def load():
    cfg = json.load(open(os.path.join(HERE, "draft.json"), encoding="utf-8"))
    info = json.load(open(os.path.join(OUT, "road.json"), encoding="utf-8"))
    c = json.load(open(os.path.join(OUT, "centerline.json")))
    return cfg, info, c


class Ribbon:
    """The driven road exactly as the game builds it, in x east, y north."""

    def __init__(self, c):
        self.x, self.y, self.z = np.array(c["x"]), -np.array(c["z"]), np.array(c["y"])
        self.w, self.tilt = np.array(c["width"]), np.tan(np.radians(np.array(c["bank_deg"])))
        i = np.arange(len(self.x))
        a, b = np.maximum(i - 1, 0), np.minimum(i + 1, len(i) - 1)
        t = np.column_stack([self.x[b] - self.x[a], self.y[b] - self.y[a]])
        t /= np.hypot(*t.T)[:, None]
        self.t, self.right = t, np.column_stack([t[:, 1], -t[:, 0]])
        self.p = np.column_stack([self.x, self.y])
        self.n = len(i)

    def side(self, off):
        """Points beside the middle: off metres to the right."""
        return self.p + self.right * np.asarray(off).reshape(-1, 1)

    def edge(self, right):
        s = 1 if right else -1
        return self.side(s * self.w / 2), self.z + s * self.w / 2 * self.tilt

    def polygon(self, a, b, more=0.0):
        l, r = self.side(-self.w / 2 - more)[a:b + 1], self.side(self.w / 2 + more)[a:b + 1]
        return Polygon(np.vstack([l, r[::-1]]))


def osm(near, reach):
    """Everything on the map within reach of the road: kind, tags, points."""
    from scipy.spatial import cKDTree
    f = os.path.join(WORK, f"osm_{reach}.pkl")
    if os.path.exists(f):
        return pickle.load(open(f, "rb"))
    T = Transformer.from_crs(4326, EPSG, always_xy=True)
    tree, out = cKDTree(near), []

    def conv(g):
        a = np.array([(p["lon"], p["lat"]) for p in g if p])
        return np.column_stack(T.transform(a[:, 0], a[:, 1]))
    for e in json.load(open(os.path.join(RAW, "osm", "area.json"), encoding="utf-8"))["elements"]:
        if "tags" not in e:
            continue
        if e["type"] == "node":
            g = np.column_stack(T.transform([e["lon"]], [e["lat"]]))
            if tree.query(g)[0][0] < reach:
                out.append(("n", e["tags"], g))
        elif e["type"] == "way":
            g = conv(e["geometry"])
            if tree.query(g)[0].min() < reach:
                out.append(("w", e["tags"], g))
        else:
            ms = [(m.get("role"), conv(m["geometry"])) for m in e.get("members", []) if m["type"] == "way" and m.get("geometry")]
            if ms and min(tree.query(g)[0].min() for _, g in ms) < reach:
                out.append(("r", e["tags"], ms))
    os.makedirs(WORK, exist_ok=True)
    pickle.dump(out, open(f, "wb"))
    return out


def polygons(kind, g, o):
    """The area of a closed way or of a relation, or nothing."""
    if kind == "w":
        return [shapely.make_valid(Polygon(g - o))] if len(g) > 3 and np.hypot(*(g[0] - g[-1])) < .05 else []
    outer = linemerge([LineString(q - o) for r, q in g if r != "inner" and len(q) > 1]) if any(r != "inner" for r, _ in g) else None
    if outer is None:
        return []
    rings = list(outer.geoms) if hasattr(outer, "geoms") else [outer]
    a = shapely.union_all([shapely.make_valid(Polygon(r)) for r in rings if r.is_ring])
    inner = linemerge([LineString(q - o) for r, q in g if r == "inner" and len(q) > 1]) if any(r == "inner" for r, _ in g) else None
    if inner is not None:
        rings = list(inner.geoms) if hasattr(inner, "geoms") else [inner]
        a = a.difference(shapely.union_all([shapely.make_valid(Polygon(r)) for r in rings if r.is_ring]))
    return [a] if not a.is_empty else []


def number(s, usual):
    try:
        return float(str(s).replace(",", ".").split()[0])
    except ValueError:
        return usual


def way_width(t):
    """Paved width of a carriageway, and how far its middle lies to the right of the map line."""
    k, lanes = t["highway"], number(t.get("lanes"), 0)
    one = t.get("oneway") in ("yes", "-1", "1")
    if "width" in t and number(t["width"], 0) > 2.2:
        return number(t["width"], 0), 0.0
    if k == "motorway":
        return (lanes or 2) * 3.7 + 4.3, 1.1
    if k in ("motorway_link", "trunk", "trunk_link"):
        return (lanes or 1) * 3.6 + 2.6, .6
    if k in ("primary", "secondary", "primary_link", "secondary_link"):
        return (lanes or (2 if one else 2)) * 3.15 + .7, 0.0
    if k in ("tertiary", "tertiary_link"):
        return (lanes or (1 if one else 2)) * 3.1 + .6, 0.0
    if k in ("residential", "unclassified"):
        return (4.0 if one else 5.8) if not lanes else lanes * 2.9 + .4, 0.0
    if k in ("living_street", "busway"):
        return 4.6, 0.0
    if k == "service":
        return {"parking_aisle": 5.4, "driveway": 3.2, "alley": 3.5}.get(t.get("service"), 4.4), 0.0
    return 3.0, 0.0


CARS = {"motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "residential", "living_street", "service", "busway",
        "motorway_link", "trunk_link", "primary_link", "secondary_link", "tertiary_link"}
WALK = {"footway", "path", "cycleway", "pedestrian", "platform", "steps", "track"}
LAWN = {"grass", "village_green", "flowerbed", "recreation_ground", "cemetery"}
ROUGH = {"meadow", "orchard", "allotments", "greenfield", "plant_nursery", "brownfield", "vineyard"}


def off_ground(t):
    return t.get("bridge") not in (None, "no") or t.get("tunnel") not in (None, "no") or number(t.get("layer"), 0) != 0 or t.get("indoor") == "yes"


def photo_ground(info, terrain):
    """Colour and share of green in every square metre of the near terrain's rectangle, 0 where there is no photo."""
    f = os.path.join(WORK, "photo_ground.npz")
    if os.path.exists(f):
        return np.load(f)
    t = terrain["terrain_near"]
    e0, n1 = t["x"] - 1 + info["origin"]["easting"], info["origin"]["northing"] - t["z"] + 1
    rows, cols = t["rows"] * 2, t["cols"] * 2
    rgb, green = np.zeros((rows, cols, 3), np.uint8), np.zeros((rows, cols), np.uint8)
    for name in os.listdir(os.path.join(RAW, "dof025")):
        if not name.endswith(".png"):
            continue
        e, n = map(int, name[:-4].split("_"))
        a = np.asarray(Image.open(os.path.join(RAW, "dof025", name)).convert("RGB"), np.float32)
        b = a.reshape(500, 4, 500, 4, 3).mean((1, 3))
        s = a.sum(2) + 1
        g = (((2 * a[..., 1] - a[..., 0] - a[..., 2]) / s > .055) & (a[..., 1] > 24)).reshape(500, 4, 500, 4).mean((1, 3))
        c, r = int(e - e0), int(n1 - n - 500)
        rr, cc = slice(max(r, 0), min(r + 500, rows)), slice(max(c, 0), min(c + 500, cols))
        sub = (slice(rr.start - r, rr.stop - r), slice(cc.start - c, cc.stop - c))
        rgb[rr, cc] = np.maximum(b[sub], 1)
        green[rr, cc] = g[sub] * 255
    np.savez(f, rgb=rgb, green=green)
    return np.load(f)


def clean(g):
    g = shapely.make_valid(shapely.set_precision(g, GRID))
    parts = [p for p in shapely.get_parts(g) if p.geom_type in ("Polygon", "MultiPolygon")]
    return shapely.union_all(parts) if parts else Polygon()


def outline(mask, x0, y1, res, smooth):
    """Polygons around the true cells of a mask, corners rounded."""
    big = cv2.resize(gaussian_filter(mask.astype(np.float32), smooth), None, fx=2, fy=2, interpolation=cv2.INTER_LINEAR)
    lines, tree = cv2.findContours((big > .5).astype(np.uint8), cv2.RETR_CCOMP, cv2.CHAIN_APPROX_NONE)
    shells, holes = [], []
    for k, l in enumerate(lines):
        if len(l) < 12:
            continue
        p = np.column_stack([x0 + (l[:, 0, 0] + .5) * res / 2, y1 - (l[:, 0, 1] + .5) * res / 2])
        (shells if tree[0][k][3] < 0 else holes).append(shapely.simplify(shapely.make_valid(Polygon(p)), .35))
    return shapely.union_all(shells).difference(shapely.union_all(holes)) if shells else Polygon()


def main():
    cfg, info, c = load()
    terrain = json.load(open(os.path.join(OUT, "terrain.json")))
    R = Ribbon(c)
    o = np.array([info["origin"]["easting"], info["origin"]["northing"]])
    items = osm(R.p + o, 900)
    print(f"  {len(items)} things on the map within 900 m", flush=True)
    ph = photo_ground(info, terrain)["green"]
    corner = terrain["terrain_near"]["x"] - 1, -terrain["terrain_near"]["z"] + 1

    def grass_on(g):
        """How much of a place is green in the photo."""
        b = np.array(g.bounds)
        xx, yy = np.meshgrid(np.arange(b[0], b[2], 2.0), np.arange(b[1], b[3], 2.0))
        m = shapely.contains_xy(g, xx, yy)
        r, k = np.clip((corner[1] - yy[m]).astype(int), 0, ph.shape[0] - 1), np.clip((xx[m] - corner[0]).astype(int), 0, ph.shape[1] - 1)
        return float((ph[r, k] > 110).mean()) if m.any() else 1.0

    zone = LineString(R.p).buffer(110)
    on_road = [R.polygon(a, min(a + 40, R.n - 1), 1.4) for a in range(0, R.n - 1, 40)]
    on_tree = STRtree(on_road)
    shapely.prepare(zone)
    ways, core, full, fast, bridges, area = [], [], [], [], [], {k: [] for k in ("lawn", "rough", "farm", "forest", "park", "slab", "water", "pave", "gravel", "building", "island", "court", "ballast", "heap")}
    rails, spaces, walls, kerb_low, crossings, cycles = [], [], [], [], [], []
    for kind, t, g in items:
        if kind == "n":
            p = g[0] - o
            if t.get("kerb") in ("flush", "lowered") or t.get("highway") == "crossing":
                kerb_low.append(p)
            continue
        hw = t.get("highway")
        if "building" in t or "building:part" in t:
            if number(t.get("layer"), 0) >= 0:
                area["building"] += polygons(kind, g, o)
            continue
        area_way = t.get("area") == "yes" or t.get("area:highway") is not None
        if kind == "w" and len(g) > 1 and not area_way:
            l = LineString(g - o)
            if t.get("railway") in ("rail", "disused"):
                rails.append((g - o, off_ground(t)))
                if not off_ground(t):
                    area["ballast"].append(l.buffer(1.75, cap_style="flat"))
                continue
            if t.get("barrier") in ("wall", "retaining_wall", "guard_rail", "jersey_barrier", "fence", "hedge") and zone.intersects(l):
                walls.append((t["barrier"], number(t.get("height"), 0), g - o))
            if hw in CARS:
                w, shift = way_width(t)
                if t.get("oneway") == "-1":
                    l = l.reverse()
                q = l.offset_curve(-shift) if shift else l
                if q.is_empty:
                    q = l
                hit = on_tree.query(l)
                inside = shapely.union_all([on_road[k] for k in hit]) if len(hit) else Polygon()
                rec = dict(line=np.array(l.coords), width=w, shift=shift, kind=hw, lanes=number(t.get("lanes"), 0), oneway=t.get("oneway") in ("yes", "-1", "1"),
                           bridge=t.get("bridge") not in (None, "no"), tunnel=t.get("tunnel") not in (None, "no"), layer=number(t.get("layer"), 0), turn=t.get("turn:lanes") or t.get("turn:lanes:forward"), turn_back=t.get("turn:lanes:backward"),
                           name=t.get("name", ""), service=t.get("service", ""), surface=t.get("surface", ""), inside=l.intersection(inside).length / max(l.length, .1))
                ways.append(rec)
                if off_ground(t):
                    if rec["bridge"]:
                        bridges.append(rec)
                    continue
                free = q.difference(inside)
                if free.is_empty or free.length < 1.0:
                    continue
                if t.get("surface") in ("gravel", "fine_gravel", "compacted", "unpaved", "ground", "dirt", "earth"):
                    area["gravel"].append(free.buffer(w / 2, cap_style="flat"))
                    continue
                full.append(free.buffer(w / 2))
                core.append(free.buffer(w * .3))
                if hw in ("motorway", "motorway_link", "trunk", "trunk_link"):
                    fast.append(free.buffer(w / 2 + .3))
                continue
            if hw in WALK and not off_ground(t):
                w = number(t.get("width"), 0)
                if not w or w > 8:
                    w = 3.4 if t.get("segregated") == "yes" else {"footway": 2.2, "path": 2.2, "cycleway": 2.0, "pedestrian": 4.0, "platform": 3.0, "steps": 2.0, "track": 2.8}[hw]
                if t.get("footway") == "crossing" or t.get("path") == "crossing" or t.get("cycleway") == "crossing":
                    crossings.append((np.array(l.coords), t.get("crossing", ""), t.get("crossing:markings", ""), hw, t.get("bicycle", ""), w))
                    continue
                soft = t.get("surface") in ("gravel", "fine_gravel", "compacted", "unpaved", "ground", "dirt", "earth", "grass", "pebblestone")
                stone = t.get("surface") in ("paving_stones", "sett", "concrete:plates", "unhewn_cobblestone")
                if not soft and (t.get("segregated") == "yes" or hw == "cycleway"):
                    cycles.append((np.array(l.coords), w, hw == "cycleway"))
                area["gravel" if soft or (hw in ("track", "path") and t.get("surface") not in ("asphalt", "paved", "concrete")) else "slab" if stone else "pave"].append(l.buffer(w / 2, cap_style="round"))
                continue
        ps = polygons(kind, g, o)
        if not ps or off_ground(t):
            continue
        lu, le, na, am = t.get("landuse"), t.get("leisure"), t.get("natural"), t.get("amenity")
        soft = t.get("surface") in ("gravel", "fine_gravel", "compacted", "unpaved", "ground", "dirt", "earth", "pebblestone")
        green = t.get("surface") in ("grass", "grass_paver")
        if na == "water":
            area["water"] += ps
        elif am == "parking_space":
            spaces += ps
        elif am == "parking" or am == "fuel" or am == "taxi":
            area["lawn" if green else "park"] += ps            # gravel that cars stand on is as grey as asphalt
        elif hw in CARS or (hw and area_way and t.get("area:highway") not in ("traffic_island", "steps")) or hw in WALK:
            stone = t.get("surface") in ("paving_stones", "sett", "concrete:plates")
            (full if hw in CARS else area["gravel" if soft else "slab" if stone or hw == "pedestrian" else "pave"]).extend(ps)
        elif t.get("area:highway") == "traffic_island" or t.get("traffic_calming") == "island":
            area["island"] += ps
        elif t.get("man_made") == "heap":
            area["heap"] += ps
        elif lu == "greenfield" and grass_on(shapely.union_all(ps)) < .3:
            area["park"] += ps                                 # waiting to be built on, until then full of cars
        elif lu in LAWN or le in ("garden",) or na == "grassland" or green:
            area["lawn"] += ps
        elif lu == "forest" or na == "wood":
            area["forest"] += ps
        elif na in ("scrub", "shrubbery", "wetland") or lu in ROUGH:
            area["rough"] += ps
        elif lu == "farmland" or lu == "greenhouse_horticulture":
            area["farm"] += ps
        elif le in ("pitch", "track", "playground"):
            area["lawn" if t.get("surface") in ("grass", "artificial_turf") else "gravel" if soft or t.get("surface") in ("clay", "sand") else "court"] += ps
        elif am in ("bicycle_parking",) or t.get("public_transport") == "platform":
            area["pave"] += ps

    # The river has only a middle line on the map: its water is where the ground is as low as the water.
    source = open_source({"elevation": cfg["elevation"], "epsg": EPSG}, RAW)
    river = []
    for kind, t, g in items:
        if kind == "w" and t.get("waterway") in ("river", "canal"):
            l = LineString(g - o)
            if l.distance(LineString(R.p)) > 700:
                continue
            for k in range(0, int(l.length), 40):
                q = shapely.ops.substring(l, k, min(k + 48, l.length))
                b = np.array(q.buffer(26).bounds)
                e0, n0, e1, n1 = np.floor(b[0] + o[0]), np.floor(b[1] + o[1]), np.ceil(b[2] + o[0]), np.ceil(b[3] + o[1])
                m = source._mosaic(e0, n0, e1, n1, lambda e, n: True)
                xx, yy = np.meshgrid(np.arange(m.shape[1]) + e0 - o[0], np.arange(m.shape[0]) + n0 - o[1])
                close = shapely.contains_xy(q.buffer(3), xx, yy)
                near = shapely.contains_xy(q.buffer(26), xx, yy)
                if not np.isfinite(m[close]).any():
                    continue
                level = np.nanpercentile(m[close], 30)
                wet = near & (m < level + .45)
                river.append(clean(outline(wet[::-1], xx[0, 0] - .5, yy[-1, 0] + .5, 1.0, .8)).intersection(q.buffer(26)))
    # Humps in it are what the scan made of bushes and of light on the water: the map has no islands there.
    river = shapely.union_all([q.buffer(1.0) for q in river]).buffer(4.0).buffer(-5.0)
    for q in shapely.get_parts(river):
        if q.geom_type == "Polygon" and not q.is_empty:
            area["water"].append(clean(Polygon(q.exterior, [h for h in q.interiors if Polygon(h).area > 900])))

    area["gravel"] = [g for g in area["gravel"] if g.area < 30000]        # a whole building site: the photo knows better what grows there
    near = lambda gs: [q for g in gs for q in shapely.get_parts(shapely.set_precision(g, GRID)) if q.geom_type == "Polygon" and zone.intersects(q)]
    # A path shared out between walkers and cyclists: the cyclists have the half beside the carriageway.
    streets = [LineString(w["line"]) for w in ways if w["kind"] not in ("service",) and not w["tunnel"]]
    stree, half, line, shared = STRtree(streets), [], [], []
    for p, w, alone in cycles:
        l = LineString(p)
        if not zone.intersects(l) or l.length < 1:
            continue
        if alone:
            half.append(l.buffer(w / 2, cap_style="flat"))
            shared.append((p, 0.0))
            continue
        m = l.interpolate(.5, normalized=True)
        a, b = (np.array(l.interpolate(f, normalized=True).coords[0]) for f in (.45, .55))
        q = np.array(streets[stree.nearest(m)].interpolate(streets[stree.nearest(m)].project(m)).coords[0]) - np.array(m.coords[0])
        left = (b - a)[0] * q[1] - (b - a)[1] * q[0] > 0
        half.append(l.buffer((1 if left else -1) * w / 2, single_sided=True))
        shared.append((p, (1 if left else -1) * w / 4))
        line.append(l.buffer(.06, cap_style="flat"))
    res = dict(cycle=near(half), cycle_line=near(line), cycles=shared, core=near(core), full=near(full), ways=ways, bridges=bridges, rails=rails, walls=walls, spaces=near(spaces),
               kerb_low=np.array([p for p in kerb_low if zone.intersects(Point(p))]), crossings=[q for q in crossings if zone.intersects(LineString(q[0]))],
               all_area=area, all_full=full, **{k: near(v) for k, v in area.items()})
    pickle.dump(res, open(os.path.join(WORK, "shapes.pkl"), "wb"))
    for k, v in res.items():
        if hasattr(v, "__len__"):
            print(f"   {k:10s} {len(v)}")


def green_near(gr, x0, y1, box, pad=6):
    """Outline of what the photo shows as green inside a box."""
    b = box.bounds
    c, r = max(int(b[0] - x0) - pad, 0), max(int(y1 - b[3]) - pad, 0)
    sub = gr[r:int(y1 - b[1]) + pad, c:int(b[2] - x0) + pad]
    if not sub.size or sub.max() <= .5:
        return Polygon()
    return clean(shapely.intersection(clean(outline(sub, x0 + c, y1 - r, 1.0, 1.0)), box, grid_size=GRID))


if __name__ == "__main__":
    main()
