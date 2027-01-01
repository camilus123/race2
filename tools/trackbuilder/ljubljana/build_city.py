"""The buildings of Ljubljana as the game draws them: city.bin.

    python tools/trackbuilder/ljubljana/build_city.py            (after build_draft.py; needs pip install mapbox_earcut)
    options: --shapes (measure the roofs again, ten minutes), --out <folder>

roofs.py measures the parts and roofs, looks.py says what kind of house stands there, landmarks.py builds the ones
people know. This file turns all of it into meshes in the form the game's engine takes them, so that loading is reading.

city.bin, all little endian:
  "CITY", uint32 version, uint32 length of the text that follows, text (JSON), then the packed pieces (zlib), one after another.
  JSON: "looks": [rows, columns of the table, place, length packed, length], "chunks": [...], "size": metres of a chunk's side.
  A piece is named by [place from the start of the packed pieces, length packed, length unpacked].
  Table: a row of 16 texels (TEXELS) of four float32 for every part of a building, see LOOK in shaders/city.gdshaderinc.
  A chunk: "at": middle x, y, z; "box": [x, y, z, sizes]; "road": metres from the driven road;
    "shell": {"verts", "normals", "uv", "uv2", "own", "index"}: walls and roofs. float32 x3, x3, x2, x2, x4, uint32.
       A wall's uv: metres along it and above the building's ground, uv2: height of its top there and its length.
       own: row of the table, pattern of its bays + 65536 for one made by hand + 131072 x which of four bays have windows of the other width, bays + 256 x first floor with windows + 16384 x ground floor + 131072 x bay of the door, slope of the top.
       A roof's uv: metres along and up the slope; own.z = -1 roof, -2 what is below it, -3 solar panel; own.w a number of the face.
    "large", "small": boxes: 20 float32 each, as MultiMesh takes them: 3 x 4 matrix, colour, (what it is, seed, light, picture).
       large ones show from afar (balconies, chimneys), small ones close by (sills, gutters).
    "signs": boxes too, with a picture on the front: matrix, its place in signs.png (x, y, wide, high in shares), (1 letters cut out,
       seed, light at night, 0). See signs.py. "picture" beside "chunks" names the file.
    "solid": triangles (float32 x3) for collision, on chunks the car can reach."""
from common import *
import collections, json, pickle, struct, sys, time, zlib
from multiprocessing import Pool
import mapbox_earcut
import numpy as np
import shapely
from PIL import Image
from pyproj import Transformer
from shapely.geometry import LineString, Point, Polygon, box
from shapely.strtree import STRtree
import roofs
import signs
from looks import *
from roofs import Frame, pieces, ring

PHOTO = 0.46            # share of the light a thing throws back, over what its colour in the photo says
CHUNK = 192.0
TEXELS = 16             # dots of the table for each part of a building, as in shaders/city.gdshader
DEEP = 2.2              # metres a wall goes on below the lowest ground at it
NEAR = 95.0             # small things only on what stands this close to the road
SOLID = 110.0           # and walls that stop the car
SOLID_TO = 8.0          # so high over the ground: a car thrown up by another one gets there, and must not fall into a house
STEPPED = 200.0         # so close to the road doors and shop windows follow the ground along a wall
STEP_UP = 0.5           # metres the ground may fall along a stretch of wall before the next one begins lower
OVERHANG = {"house": 0.55, "shed": 0.3, "garage": 0.25, "town": 0.45, "early": 0.5, "block": 0.35, "church": 0.35, "hall": 0.25}
# What a box is made of, custom.x
PAINT, METAL, GLASS, CONCRETE, BARS, SIGN, DARK_GLASS, CLOTH, GREENERY, TILE, LAMP = range(11)


class Out:
    """What one chunk gathers."""
    def __init__(self):
        self.v, self.n, self.uv, self.uv2, self.own, self.ix = [], [], [], [], [], []
        self.count = 0
        self.large, self.small, self.solid, self.signs = [], [], [], []
        self.road = 1e9

    def add(self, v, n, uv, uv2, own, tris):
        self.v.append(v); self.n.append(n); self.uv.append(uv); self.uv2.append(uv2); self.own.append(own)
        self.ix.append(np.asarray(tris, np.uint32).ravel() + self.count)
        self.count += len(v)


STARTED = time.time()


def lap(what):
    print(f"  {time.time() - STARTED:5.0f} s  {what}", flush=True)


class GameGround:
    """The ground as the game draws it, which is not always the ground of the 1 m model: near the road it is shaped."""
    def __init__(self, folder):
        self.m = json.load(open(os.path.join(folder, "track.json"), encoding="utf-8"))["terrain_near"]
        m = self.m
        self.h = np.fromfile(os.path.join(folder, m["file"]), "<u2").reshape(m["rows"], m["cols"]) * m["height_scale"] + m["height_offset"]

    def at(self, e, n):
        """Heights above the sea at places counted from the track's origin, which is where the game's map begins too."""
        i, j = (-np.asarray(n) - self.m["z"]) / self.m["res"], (np.asarray(e) - self.m["x"]) / self.m["res"]
        i, j = np.clip(i, 0, self.h.shape[0] - 1.001), np.clip(j, 0, self.h.shape[1] - 1.001)
        a, b = i.astype(int), j.astype(int)
        u, v = i - a, j - b
        h = self.h
        return h[a, b] * (1 - u) * (1 - v) + h[a + 1, b] * u * (1 - v) + h[a, b + 1] * (1 - u) * v + h[a + 1, b + 1] * u * v

    def lowest(self, p, ox, oy):
        """Below the walls of p, metres above the sea."""
        q = np.concatenate([np.array(shapely.segmentize(g.exterior, 2.0).coords) for g in pieces(p, 0)])
        i = np.floor((96455.0 - (q[:, 1] + oy) - self.m["z"]) / self.m["res"]).astype(int)
        j = np.floor((q[:, 0] + ox - 466548.0 - self.m["x"]) / self.m["res"]).astype(int)
        ok = (i >= 0) & (j >= 0) & (i < self.h.shape[0] - 1) & (j < self.h.shape[1] - 1)
        i, j = i[ok], j[ok]
        return min((self.h[i + a, j + b].min() for a in (0, 1) for b in (0, 1)), default=1e9) if len(i) else 1e9


def quad(o, corners, normal, uv, uv2, own):
    """corners: bottom left, bottom right, top right, top left as seen from outside, in the game's axes."""
    k = len(corners)
    o.add(np.array(corners, float), np.tile(normal, (k, 1)), np.array(uv, float), np.array(uv2, float), np.tile(own, (k, 1)), [[0, 2, 1], [0, 3, 2]])


def earcut(p):
    rings = [np.array(p.exterior.coords)[:-1]] + [np.array(h.coords)[:-1] for h in p.interiors]
    pts = np.concatenate(rings)
    t = mapbox_earcut.triangulate_float64(pts, np.cumsum([len(r) for r in rings]).astype(np.uint32)).reshape(-1, 3)
    return pts, t


def part_faces(job):
    """The planes of one part in the world's axes: [(polygon, A, B, C)] with z = A e + B n + C above the building's ground."""
    p, frame, wings, origin, reach = job
    fr = Frame(*frame)
    local = Polygon(fr.to(ring(p)), [fr.to(np.array(h.coords)[:-1]) for h in p.interiors]).buffer(0)
    out = []
    wide = local if reach == 0 else local.buffer(reach, join_style="mitre", mitre_limit=2.0)
    for q, grow in ((local, 0.6), (wide, 0.6 + reach)):
        if out and reach == 0:
            out.append(out[0])
            continue
        got = []
        flat = len(wings) == 1 and len(wings[0]["planes"]) == 1
        for f, (a, b, c) in ([(q, wings[0]["planes"][0])] if flat else roofs.faces(q, wings, grow)):
            if f.geom_type != "Polygon":
                f = max(pieces(f, 0), key=lambda g: g.area)
            w = Polygon(fr.back(ring(f)), [fr.back(np.array(h.coords)[:-1]) for h in f.interiors])
            # u = (q - o).U, v = (q - o).V
            A, B = a * fr.u[0] + b * fr.v[0], a * fr.u[1] + b * fr.v[1]
            C = c - A * fr.o[0] - B * fr.o[1]
            got.append((shapely.affinity.translate(w, -origin[0], -origin[1]), A, B, C + A * origin[0] + B * origin[1]))
        out.append(got)
    return out


class City:
    def __init__(self, info):
        self.ox, self.oy = info["origin"]["easting"], info["origin"]["northing"]
        self.chunks = collections.defaultdict(Out)
        self.table = []
        self.boxes = 0
        self.lower = {}

    def lowered(self, row, low):
        """The same line of the table with another height of the ground floor."""
        key = row, round(low, 2)
        if key not in self.lower:
            t = self.table[row].copy()
            t[0, 1] = low
            self.table.append(t)
            self.lower[key] = len(self.table) - 1
        return self.lower[key]

    def chunk(self, e, n):
        return self.chunks[int(np.floor(e / CHUNK)), int(np.floor(-n / CHUNK))]

    def row(self, look, part_top, floors):
        """One line of the table, with the storeys fitted to the height of the part."""
        k = look
        h, g = k["floor"], k["ground"]
        spare = 0.35 if k["class"] not in ("town",) else 0.7
        if k["class"] not in ("hall", "garage", "shed", "church"):
            n = max(round((part_top - spare - g) / h), 0)
            if not n:
                g = float(np.clip(part_top - 0.25, 2.3, g))
            if n:
                h = float(np.clip((part_top - spare - g) / n, h * 0.86, h * 1.22))
        t = np.zeros((TEXELS, 4), np.float32)
        t[0] = h, g, k["win"][0], min(k["win"][1], h - 0.35)
        t[1] = min(k["sill"], h - 0.35 - min(k["win"][1], h - 0.35) + 0.12), k["deep"], k["panes"], k["seed"]
        t[2, :3], t[2, 3] = k["wall"], k["made"]
        t[3, :3], t[3, 3] = k["second"], k["bands"]
        t[4, :3], t[4, 3] = k["frame"], k["blinds"]
        t[5, :3], t[5, 3] = k["roof"], k["roof_cover"]
        t[6] = k["lit"], k["warm"], k["margin"], k["pitch"]
        t[7] = k.get("shop_light", 0.0), k.get("glass", 0.0), k["cornice"], k.get("mirror", 0.0)       # mirror: panes with a coat in the second colour
        white = np.full(3, 0.5)
        t[8] = k.get("coat", 0), k.get("dirt", 0.4), k.get("foot_high", 0.5), k.get("foot", 0)
        t[9, :3], t[9, 3] = k.get("trim", white), k.get("around", 0)
        t[10, :3], t[10, 3] = k.get("foot_wall", np.asarray(k["wall"]) * 0.55), k.get("stairs", 0)
        t[11, :3], t[11, 3] = k.get("shutter", white), k.get("shutters", 0)
        t[12, :2] = k.get("other_wide", 1.0), k.get("other_at", 0)
        self.table.append(t)
        return len(self.table) - 1, h, g

    def put(self, o, large, e, n, y, size, way, colour, what=PAINT, seed=0.0, light=0.0, picture=0.0, lean=None):
        """A box. e, n, y: its middle; size: along `way`, out of the wall, up; way: a direction on the ground."""
        u = np.array([way[0], 0.0, -way[1]])
        w = np.array([way[1], 0.0, way[0]])        # to the right of the way: out of a wall
        up = np.array([0.0, 1.0, 0.0])
        if lean is not None:                         # tilted about its long axis by an angle
            c, s = np.cos(lean), np.sin(lean)
            w, up = w * c + up * s, up * c - w * s
        x = u * size[0]
        z = w * size[1]
        v = up * size[2]
        row = [x[0], v[0], z[0], e, x[1], v[1], z[1], y, x[2], v[2], z[2], -n, *colour[:3], 1.0, what, seed, light, picture]
        (o.large if large else o.small).append(row)
        self.boxes += 1


def turned_pattern(pat, by):
    """The pattern of eight bays as seen from bay `by` on."""
    by = 2 * (by % 8)
    return ((pat >> by) | (pat << (16 - by))) & 0xFFFF


def turned_widths(mask, by):
    """The same for the four bays after which windows of another width come back."""
    by %= 4
    return ((mask >> by) | (mask << (4 - by))) & 15


def windows_on(L, look):
    """Bays on a wall of a length."""
    room = L - 2 * look["margin"]
    if room < look["win"][0] + 0.2:
        return 1 if look["win"][0] + 0.4 < L else 0
    return min(max(int(room / look["pitch"] + 0.35), 1), 255)


class Photo:
    def __init__(self):
        self.held = collections.OrderedDict()

    def at(self, e, n):
        out = np.full((len(e), 3), np.nan)
        ke, kn = (np.floor(e / 500) * 500).astype(int), (np.floor(n / 500) * 500).astype(int)
        for a, b in set(zip(ke.tolist(), kn.tolist())):
            if (a, b) not in self.held:
                f = os.path.join(RAW, "dof025", f"{a}_{b}.png")
                self.held[a, b] = np.asarray(Image.open(f).convert("RGB")) if os.path.exists(f) else None
                while len(self.held) > 12:
                    self.held.popitem(last=False)
            im = self.held[a, b]
            if im is None:
                continue
            m = (ke == a) & (kn == b)
            x, y = np.clip(((e[m] - a) * 4).astype(int), 0, 1999), np.clip(((b + 500 - n[m]) * 4).astype(int), 0, 1999)
            out[m] = im[y, x]
        return out


def overhang(b, p):
    """How far the roof stands out over the walls: a pitched one, or half of one."""
    if p["kind"] == "pitched" or p["kind"] == "lean" and p["wings"][0]["pitch"] > 0.28:
        return min(OVERHANG.get(b["look"]["class"], 0.0), b["own"].get("eaves", 9.0))      # by hand: less where a lamp stands close
    return 0.0


def tame(b, p):
    """Slopes no roof has come from masts, trees and stair heads in the scan: those are flat."""
    steep = max(float(np.hypot(q[0], q[1])) for w in p["wings"] for q in w["planes"])
    kind = b["look"]["class"]
    most = 9.0 if kind == "church" else 0.5 if kind in ("block", "office", "modern", "hall") and p["poly"].area < 90 else 1.3
    flat = b["own"].get("flat")                  # by hand: slopes the scan made of plant and stair heads
    if flat and p["kind"] != "flat" and p["poly"].area < flat["under"]:
        steep, high = 99.0, flat["high"]
    else:
        high = float(np.median([w["ridge"] for w in p["wings"]])) - (0.25 if p["kind"] == "pitched" else 0.4)
    if steep > most:
        p["kind"] = "flat"
        p["wings"] = [{"rect": (-300, -300, 300, 300), "planes": [(0.0, 0.0, max(high, 2.2))], "pitch": 0.0, "hips": 0, "ridge": max(high, 2.2), "along": 0}]
        p["extras"] = []


def roof_colour(photo, poly):
    q = poly.buffer(-1.0)
    if q.is_empty or q.area < 6:
        q = poly
    x0, y0, x1, y1 = q.bounds
    s = max(0.5, np.sqrt(q.area / 400))
    x, y = np.meshgrid(np.arange(x0, x1, s), np.arange(y0, y1, s))
    m = shapely.contains_xy(q, x.ravel(), y.ravel())
    c = photo.at(x.ravel()[m], y.ravel()[m])
    c = c[np.isfinite(c[:, 0])]
    if len(c) < 4:
        return None
    tile = (c[:, 0] > c[:, 2] * 1.25) & (c[:, 0] > c[:, 1] * 1.12)
    if tile.mean() > 0.4:                       # a tile roof: without its windows, its moss and what an outline a metre off takes in
        c = c[tile]
        b = c.sum(1)
        return np.median(c[(b >= np.percentile(b, 30)) & (b <= np.percentile(b, 85))], 0)
    b = c.sum(1)
    c = c[(b >= np.percentile(b, 45)) & (b <= np.percentile(b, 85))]       # neither in the shade nor shining
    return np.median(c, 0)


# From the colour of a sunlit roof on the screen to its share of light, both as logarithms: measured in the game on 24 test
# colours. The strong sun and the film curve wash a red roof out, so it has to be darker and redder than in the photo.
SCREEN = np.array([[-0.939, -1.173, -1.106], [0.988, -0.211, -0.161], [-0.451, 0.634, -0.511], [0.497, 0.482, 1.725]])


def roof_paint(c):
    """The share of light a roof throws back, from its colour in the photo."""
    plain = lin(*c) * PHOTO
    red = np.clip((c[0] / max(c[2], 1.0) - 1.08) / 0.17, 0, 1)
    c = np.clip((np.mean(c) + (np.asarray(c, float) - np.mean(c)) * (1 + 0.3 * red)) * (1 - 0.05 * red), 4, 250)     # the middle colour of a roof is paler than its tiles
    return np.clip(plain * (1 - red) + np.exp(np.r_[1.0, np.log(lin(*c))] @ SCREEN) * red, 0.012, 0.40)


def build(settings, made, info):
    city = City(info)
    ox, oy = city.ox, city.oy
    origin = (ox, oy)
    # The map's tags for a building, streets that shops look at, and what the map has on roofs.
    to = Transformer.from_crs(4326, EPSG, always_xy=True)
    said, streets, solar, osm_shapes = {}, [], [], []
    for w in roofs.load("osm", "area.json")["elements"]:
        t = w.get("tags", {})
        g = w.get("geometry")
        if w["type"] != "way" or not g or len(g) < 2:
            continue
        if t.get("highway") in ("primary", "secondary", "tertiary", "residential", "trunk", "unclassified", "living_street", "pedestrian", "service"):
            c = np.column_stack(to.transform([q["lon"] for q in g], [q["lat"] for q in g])) - origin
            streets.append((LineString(c), t["highway"]))
        elif t.get("generator:source") == "solar" and len(g) > 3:
            solar.append(Polygon(np.column_stack(to.transform([q["lon"] for q in g], [q["lat"] for q in g])) - origin).buffer(0))
        elif "building" in t and len(g) > 3 and ("building:colour" in t or "shop" in t or "name" in t or "roof:material" in t):
            osm_shapes.append((Polygon(np.column_stack(to.transform([q["lon"] for q in g], [q["lat"] for q in g])) - origin).buffer(0), t))
    osm_tree = STRtree([s for s, _ in osm_shapes])
    road = np.load(os.path.join(OUT, "road.npz"))["line"] - origin
    line = LineString(road)

    lap("map read")
    # Planes of every roof, on four processes.
    jobs, parts = [], []
    named = signs.listed(settings)
    ground = GameGround(os.path.join(HERE, "..", "..", "..", "data", "tracks", "ljubljana"))
    for b in made:
        b["local"] = shapely.affinity.translate(shapely.union_all([p["poly"] for p in b["parts"]]), -ox, -oy)
        i = osm_tree.query(b["local"].representative_point(), predicate="within")
        b["said"] = {k: v for j in i for k, v in osm_shapes[j][1].items()}
        b["off"] = line.distance(b["local"])
        b["low"] = min(b["ground"][0], ground.lowest(b["local"], ox, oy)) - b["base"]
    # Along the road first: no house has the colour of the one beside it, unless both are as they really are.
    done = STRtree([b["local"] for b in made])
    for b in sorted(made, key=lambda b: (b["off"] > 120, "wall" not in b["own"].get("look", {}), line.project(b["local"].centroid), b["id"])):
        beside = []
        if b["off"] < 120:
            for j in done.query(b["local"].buffer(28)):
                c = made[j]
                if c is not b and "look" in c and c["off"] < 120 and min(c["local"].area, b["local"].area) > 60:
                    beside.append(c["look"]["wall"])
        b["look"] = look(b, beside)
    for b in made:
        for p in b["parts"]:
            if "fill" in b["own"]:                           # narrow slots in the outline
                p["poly"] = max(pieces(p["poly"].buffer(b["own"]["fill"], join_style="mitre").buffer(-b["own"]["fill"], join_style="mitre").simplify(.05), 0), key=lambda g: g.area)
            if not p["poly"].is_valid:
                p["poly"] = max(pieces(p["poly"].buffer(0), 0), key=lambda g: g.area)
            tame(b, p)
            reach = overhang(b, p)
            jobs.append((p["poly"], b["frame"], p["wings"], origin, reach))
            parts.append((b, p))
    signs.assign(made, named, line, origin)
    lap("signs given to walls")
    # Kept from one run to the next: this takes a minute and only changes with the shapes.
    kept, key = os.path.join(OUT, "city_planes.pkl"), [os.path.getmtime(os.path.join(OUT, "city_shapes.pkl")), [(j[4], [(tuple(w["rect"]), [tuple(q) for q in w["planes"]]) for w in j[2]], round(j[0].area, 2)) for j in jobs]]
    planes = None
    if os.path.exists(kept):
        with open(kept, "rb") as f:
            old, planes = pickle.load(f)
        planes = planes if old == key else None
    if planes is None:
        with Pool(4) as pool:
            planes = pool.map(part_faces, jobs, chunksize=100)
        with open(kept, "wb") as f:
            pickle.dump((key, planes), f)
    for (b, p), (inner, outer) in zip(parts, planes):
        p["faces"], p["outer"] = inner, outer
        p["local"] = shapely.affinity.translate(p["poly"], -ox, -oy)
    # The rest is done on four processes, some squares of the map each.
    squares = collections.defaultdict(list)
    for i, (b, p) in enumerate(parts):
        c = b["local"].centroid
        squares[int(np.floor(c.x / CHUNK)), int(np.floor(-c.y / CHUNK))].append(i)
    order = sorted(squares.values(), key=lambda v: -len(v))
    lap("roofs planned")
    known = pickle.dumps((info, parts, streets, solar, line, ground))
    count, listed, runs = collections.Counter(), [], []
    with Pool(4, prepare, (known,)) as pool:
        for chunks, table, boxes, c, l, w in pool.imap_unordered(some_parts, [order[k::24] for k in range(24)]):
            for o in chunks.values():
                for own in o.own:
                    own[:, 0] += len(city.table)
            city.chunks.update(chunks)
            city.table += table
            city.boxes += boxes
            count += c
            listed += l
            runs += w
    import landmarks
    city.line, city.ground = line, ground
    landmarks.shapes(city, settings.get("shapes", []))
    signs.place(city, made, named, runs)
    signs.report(named, origin, OUT)
    lap("built")
    print("  kinds:", dict(count), "| boxes:", city.boxes)
    return city, listed


HELD = {}


def prepare(known):
    """What every process needs of the whole city."""
    info, parts, streets, solar, line, ground = pickle.loads(known)
    big = [s for s, k in streets if k != "service"]
    shapely.prepare(line)
    HELD.update(info=info, parts=parts, big=big, street_tree=STRtree(big), tree=STRtree([p["local"] for _, p in parts]), polys=[p["local"] for _, p in parts],
                solar=solar, solar_tree=STRtree(solar), line=line, photo=Photo(), ground=ground)


def some_parts(groups):
    import landmarks
    h_ = HELD
    parts, tree, line = h_["parts"], h_["tree"], h_["line"]
    city = City(h_["info"])
    city.line, city.ground = line, h_["ground"]
    count, listed, runs = collections.Counter(), [], []
    first = set()
    for i in (i for g in groups for i in g):
        b, p = parts[i]
        k = b["look"]
        o = city.chunk(*b["local"].centroid.coords[0])
        o.road = min(o.road, b["off"])
        base = b["base"]
        near = b["off"] < NEAR
        if id(b) not in first:
            first.add(id(b))
            count[k["class"]] += 1
            if k["bands"] == 1 and any(q["kind"] == "pitched" for q in b["parts"]):
                k["bands"] = 0                  # bands between the windows end in the middle of a gable
            c = roof_colour(h_["photo"], shapely.affinity.translate(b["local"], city.ox, city.oy))
            b["photo"] = c
            if near:
                listed.append((round(float(line.project(b["local"].centroid))), b["id"], k["class"], None if c is None else [int(v) for v in c]))
            if "extra" in b["own"]:
                getattr(landmarks, b["own"]["extra"])(city, o, b)
            for face in b["own"].get("faces", []):
                landmarks.face(city, o, b, face)
        # The roof: what it is covered with, and its colour.
        r = dice(b["id"], "roof")
        c = b["photo"]
        pitched = p["kind"] == "pitched"
        if len(b["parts"]) > 1 and p["poly"].area > 40:             # each part its own: a tile roof beside a flat one
            own = roof_colour(h_["photo"], p["poly"])
            c = c if own is None else own
        steep = max(w["pitch"] for w in p["wings"])
        if c is None:
            c = np.array([[168, 104, 82], [150, 96, 80], [120, 116, 112]][int(r.choice(3, p=[.5, .3, .2]))]) if pitched else np.array([140, 138, 134])
        red = c[0] / max(c[2], 1)
        if "cover" in k:
            k["roof_cover"] = k["cover"]
        elif pitched:
            k["roof_cover"] = TILES if steep > 0.25 and k["class"] not in ("hall", "office") else SEAMED
        elif p["kind"] == "lean" and steep > 0.09:
            k["roof_cover"] = TILES if red > 1.25 and steep > 0.2 else SEAMED
        elif c[1] > c[0] * 1.06 and c[1] > c[2] * 1.08:
            k["roof_cover"] = PLANTED
        else:
            k["roof_cover"] = FELT if c.mean() < 150 else GRAVEL
        k["roof"] = roof_paint(np.clip(c, 2, 250)) if "roof" not in b["own"].get("look", {}) else lin(*b["own"]["look"]["roof"])
        if k["class"] == "canopy" or "open" in p:
            canopy(city, o, b, p, base)
            continue
        row, h, g = city.row(k, wall_top(p), b["floors"])
        walls(city, o, b, p, i, row, h, g, tree, parts, h_["street_tree"], h_["big"], line, near, r, runs)
        roof_mesh(city, o, b, p, row, tree, h_["polys"], i, h_["solar"], h_["solar_tree"])
        on_roof(city, o, b, p, base, near, r)
    return dict(city.chunks), city.table, city.boxes, count, listed, runs


def wall_top(p):
    """The usual height of a part's walls."""
    z = []
    for f, A, B, C in p["faces"]:
        c = np.array(f.exterior.coords)
        z.append((A * c[:, 0] + B * c[:, 1] + C).min())
    return float(np.median(z))


def walls(city, o, b, p, me, row, h, g, tree, parts, street_tree, big, line, near, r, kept):
    k = b["look"]
    base = b["base"]
    q = shapely.geometry.polygon.orient(p["local"])
    centre = np.array(q.centroid.coords[0])
    rings = [np.array(q.exterior.coords)] + [np.array(x.coords) for x in q.interiors]
    runs = []
    for c in rings:
        for a, d in zip(c[:-1], c[1:]):
            L = float(np.hypot(*(d - a)))
            if L < 0.06:
                continue
            t = (d - a) / L
            nrm = np.array([t[1], -t[0]])
            seg = LineString([a, d])
            # Pieces of the wall under one plane each, and what stands against it from outside.
            marks_at = {0.0, L}
            own = []
            for f, A, B, C in p["faces"]:
                x = seg.intersection(f.buffer(0.03)) if len(p["faces"]) > 1 else seg
                for s in getattr(x, "geoms", [x]):
                    if s.geom_type == "LineString" and s.length > 0.05:
                        s0, s1 = sorted(float((np.array(v) - a) @ t) for v in (s.coords[0], s.coords[-1]))
                        own.append((max(s0, 0), min(s1, L), A, B, C))
                        marks_at |= {max(s0, 0), min(s1, L)}
            off = LineString([a + nrm * 0.3 + t * 0.05, d + nrm * 0.3 - t * 0.05]) if L > 0.3 else LineString([a + nrm * 0.3, d + nrm * 0.3])
            beside = []
            for j in tree.query(off):
                if j == me or parts[j][0]["look"]["class"] == "canopy" or "open" in parts[j][1] or "foot" in parts[j][1]:
                    continue
                for f, A, B, C in parts[j][1]["faces"]:
                    x = off.intersection(f)
                    for s in getattr(x, "geoms", [x]):
                        if s.geom_type == "LineString" and s.length > 0.08:
                            s0, s1 = sorted(float((np.array(v) - a) @ t) for v in (s.coords[0], s.coords[-1]))
                            s0, s1 = (0.0 if s0 < 0.12 else s0), (L if s1 > L - 0.12 else s1)
                            beside.append((s0, s1, A, B, C + parts[j][0]["base"] - base))
                            marks_at |= {s0, s1}
            m = sorted(marks_at)
            m = [m[0]] + [x for x, y in zip(m[1:], m) if x - y > 0.06]
            m[-1] = L
            got = []
            for s0, s1 in zip(m[:-1], m[1:]):
                mid = (s0 + s1) / 2
                e0, e1 = a + t * s0, a + t * s1
                mine = [x for x in own if x[0] - 0.04 <= mid <= x[1] + 0.04]
                if not mine:
                    mine = own[:1] or [(0, L) + p["faces"][0][1:]]
                _, _, A, B, C = max(mine, key=lambda x: x[2] * (e0 + e1)[0] / 2 + x[3] * (e0 + e1)[1] / 2 + x[4])
                z0, z1 = A * e0[0] + B * e0[1] + C, A * e1[0] + B * e1[1] + C
                low0 = low1 = None
                for x in beside:
                    if x[0] - 0.02 <= mid <= x[1] + 0.02:
                        y0, y1 = x[2] * e0[0] + x[3] * e0[1] + x[4], x[2] * e1[0] + x[3] * e1[1] + x[4]
                        if low0 is None or y0 + y1 > low0 + low1:
                            low0, low1 = y0, y1
                if "foot" in p and (low0 is None or min(low0, low1) < p["foot"]):
                    low0 = low1 = p["foot"]
                if low0 is not None and z0 <= low0 + 0.12 and z1 <= low1 + 0.12:
                    continue
                got.append([s0, s1, z0, z1, None if low0 is None else min(low0, low1)])
            # Together where nothing changes.
            joined = []
            for s in got:
                if joined and abs(joined[-1][1] - s[0]) < 0.01 and abs(joined[-1][3] - s[2]) < 0.03:
                    w = joined[-1]
                    same = (w[4] is None) == (s[4] is None) and (s[4] is None or abs(w[4] - s[4]) < 0.3)
                    flat = abs((w[3] - w[2]) / max(w[1] - w[0], 0.01) - (s[3] - s[2]) / max(s[1] - s[0], 0.01)) < 0.02
                    if same and flat:
                        w[1], w[3] = s[1], s[3]
                        continue
                joined.append(s)
            # Runs with one set of bays each: open to the ground, or above something.
            for s in joined:
                bottom = None if s[4] is None or s[4] < 1.2 else s[4]
                if runs and runs[-1]["edge"] is seg and abs(runs[-1]["to"] - s[0]) < 0.02 and (runs[-1]["over"] is None) == (bottom is None) and (bottom is None or abs(bottom - runs[-1]["over"]) < 1.5):
                    runs[-1]["bits"].append(s)
                    runs[-1]["to"] = s[1]
                else:
                    runs.append({"edge": seg, "a": a, "t": t, "n": nrm, "from": s[0], "to": s[1], "over": bottom, "bits": [s]})
    # What each side is: the longest open one away from the street has the balconies, the street side the shops.
    long = max([x["to"] - x["from"] for x in runs if x["over"] is None], default=0)
    r = dice(b["id"], "sides")
    sun = np.array([np.cos(r.uniform(-2.7, -0.6)), np.sin(r.uniform(-2.7, -0.6))])
    shops_left = b["own"].get("shops", 0)              # by hand; else shop windows are only where a real shop is, see signs.py
    door_done = b.setdefault("doors", 0)
    for x in sorted(runs, key=lambda x: x["from"] - x["to"]):
        a, t, nrm = x["a"], x["t"], x["n"]
        L = x["to"] - x["from"]
        start = a + t * x["from"]
        over = x["over"]
        mid = start + t * L / 2
        n = windows_on(L, k)
        ground, door, first = k["ground_kind"], 63, 0
        pat = k["side"]
        if L > 0.55 * long and L > 7:
            pat = k["front"] if nrm @ sun > 0 else k["back"]
        elif L > 0.4 * long and L > 6:
            pat = k["back"]
        blank = False
        street = None
        if over is None and L > 4:
            look_at = LineString([mid + nrm * 1.0, mid + nrm * 24.0])
            hits = street_tree.query(look_at, predicate="intersects")
            street = len(hits) > 0 or line.distance(Point(mid + nrm * 12)) < 12
        if over is None:
            # The neighbour's wall close by hides this one, and has no windows to it.
            against = LineString([mid + nrm * 0.5, mid + nrm * 2.2])
            if any(j != me and parts[j][0] is not b for j in tree.query(against, predicate="intersects")):
                blank = True
        else:
            first = int(np.ceil((over + 0.5 - g) / h)) + 1 if over + 0.5 > 0.5 else 0
            if over + 0.5 < 0.6:
                first = 0
            first = max(first, 1)
            blank = parts_differ(tree, parts, me, b, mid + nrm * 0.5) and k["class"] in ("town", "early", "house") and r.random() < 0.75
        if k["class"] == "hall":
            # Only some walls have windows, high up; doors for lorries are boxes of their own.
            if r.random() < 0.45 and not b["own"].get("windows"):
                blank = True
        if blank or k["class"] == "tank" or b["own"].get("blank"):
            n = 0
        made_by_hand = over is None and any(on_face(f, city, mid, nrm) for f in b["own"].get("faces", []) if "areas" in f)
        here = [] if over is not None or made_by_hand else [((m - start) @ t, half) for m, out, half in b.get("fronts_at", []) if out @ nrm > 0.85 and abs((m - start) @ nrm) < 2.0 and -1.5 < (m - start) @ t < L + 1.5]
        zones = []                                   # bays with a shop in them
        if n and k["class"] not in ("hall", "garage", "shed", "church"):
            pitch = (L - 2 * k["margin"]) / n
            for s, half in here:
                if half:
                    i0, i1 = int(np.floor((s - half - k["margin"]) / pitch + 0.4)), int(np.ceil((s + half - k["margin"]) / pitch - 0.4))
                    i0 = min(max(i0, 0), n - 1)
                    zones.append((i0, min(max(i1, i0 + 1), n)))
        if over is None and not blank and n > 0 and k["class"] not in ("house", "shed", "garage", "hall", "church"):
            if street and shops_left > 0 and L > 5:
                ground = SHOP
                shops_left -= max(1, int(L / 12))
            elif k["class"] == "block" and r.random() < 0.3:
                ground = BLANK
        if over is None and n > 0 and k["class"] not in ("garage", "hall", "church") and (door_done == 0 or (k["class"] in ("block", "early", "modern") and L > 14 and pat != k["front"])):
            every = 6 if k["class"] in ("block", "modern", "early") else 99
            door = min(n // 2, 61) if n <= every else min(every // 2, 61)
            door_done += 1
            b["doors"] = door_done
        peak = max(max(z0, z1) for _, _, z0, z1, _ in x["bits"])
        if "bank" in b["own"]:
            x["bank"] = b["own"]["bank"]
        if over is None and b["off"] < STEPPED:
            steps = stretches(city, HELD["ground"], k, x, row, h, g, n, ground, door, peak, base, zones)
        else:
            steps = [{"u0": 0.0, "u1": L, "i0": 0, "n": n, "shift": 0.0, "low": g, "row": row, "door": door, "off": 0.0, "ground": ground}]
        if here:
            kept.append({"id": b["id"], "class": k["class"], "start": start, "t": t, "n": nrm, "L": L, "bays": n, "base": base, "peak": min(min(z0, z1) for _, _, z0, z1, _ in x["bits"]),
                         "steps": [{q: w[q] for q in ("u0", "u1", "shift", "low")} for w in steps]})
        bottom = min(s[4] for s in x["bits"]) - 0.5 if over is not None else b["low"] - DEEP
        nn = np.array([nrm[0], 0.0, -nrm[1]])
        cut_at = max(w["shift"] + w["low"] for w in steps)          # above it the wall is one again
        stairs = next((w["i0"] + w["door"] for w in steps if w["door"] < 63), 63) if cut_at > g - 0.01 else 63
        for s0, s1, z0, z1, _ in x["bits"]:
            e0, e1 = a + t * s0, a + t * s1
            slope = (z1 - z0) / max(s1 - s0, 0.01)
            u0, u1 = s0 - x["from"], s1 - x["from"]
            if max(z0, z1) <= bottom + 0.01:                 # all of it is behind the neighbour
                continue
            if min(z0, z1) < bottom:                         # only as far as its top is above its foot: beyond, it would be inside out
                c = u0 + (bottom - z0) / slope
                if z0 < bottom:
                    u0, z0 = c, bottom
                else:
                    u1, z1 = c, bottom
                e0, e1 = start + t * u0, start + t * u1

            def piece(v0, v1, y0, whole, w, turn):
                """From v0 to v1 along the wall and from y0 up to `whole` or the roof, with the storeys of stretch w."""
                p0, p1 = start + t * v0, start + t * v1
                r0, r1 = z0 + slope * (v0 - u0), z0 + slope * (v1 - u0)
                y1, y2 = (r0, r1) if whole is None else (whole, whole)
                d, off = w["shift"], w["off"]
                wide = 2 * k["margin"] + w["n"] * (L - 2 * k["margin"]) / n if n else w["u1"] - w["u0"]
                mark = np.array([w["row"], (turned_pattern(pat, w["i0"]) if turn else pat) + 131072 * turned_widths(k.get("other_at", 0), w["i0"] if turn else 0), w["n"] + 256 * min(first, 63) + 16384 * w.get("ground", ground) + 131072 * min(w["door"], 63), slope])
                quad(o, [(p0[0], base + y0, -p0[1]), (p1[0], base + y0, -p1[1]), (p1[0], base + y2, -p1[1]), (p0[0], base + y1, -p0[1])], nn,
                     [(v0 - off, y0 - d), (v1 - off, y0 - d), (v1 - off, y2 - d), (v0 - off, y1 - d)], [(r0 - d, wide), (r1 - d, wide), (r1 - d, wide), (r0 - d, wide)], mark)

            if made_by_hand:
                pass
            elif len(steps) == 1:
                piece(u0, u1, bottom, None, steps[0], True)
            else:
                split = min(z0, z1) > cut_at + 0.3
                for w in steps:
                    v0, v1 = max(u0, w["u0"]), min(u1, w["u1"])
                    if v1 - v0 < 0.001:
                        continue
                    piece(v0, v1, bottom, cut_at if split else None, w, True)
                    if split:
                        piece(v0, v1, cut_at, None, {"u0": 0.0, "u1": L, "i0": 0, "n": n, "shift": 0.0, "row": row, "door": stairs, "off": 0.0}, False)
            if b["off"] < SOLID and bottom < SOLID_TO:
                v = [(e0[0], base + bottom, -e0[1]), (e1[0], base + bottom, -e1[1]), (e1[0], base + z1, -e1[1]), (e0[0], base + z0, -e0[1])]
                o.solid += [v[0], v[2], v[1], v[0], v[3], v[2]]
        import facade
        if not made_by_hand:
            facade.dress(city, o, b, p, x, k, row, h, g, n, pat, first, ground, steps, base, near, street, r)


def on_face(f, city, mid, nrm):
    """Whether a wall is one that city.json makes by hand."""
    here = np.array([city.ox, city.oy])
    a, d = np.array(f["from"], float) - here, np.array(f["to"], float) - here
    t = (d - a) / np.hypot(*(d - a))
    s = (mid - a) @ t
    return nrm @ np.array([t[1], -t[0]]) > 0.95 and abs((mid - a) @ np.array([t[1], -t[0]])) < 1.2 and -0.5 < s < np.hypot(*(d - a)) + 0.5


def stretches(city, ground_of, k, x, row, h, g, n, ground, door, peak, base, zones=()):
    """Cuts a wall that stands on the ground at the edges of its bays, so that each stretch has its floor where the ground
    before it is: [{"u0", "u1", "i0", "n", "shift", "low", "row", "door"}], heights above the building's base. The storeys
    above stay where they are; what is left between them and the ground makes the ground floor higher or lower, and
    where there is room for a whole storey it is one."""
    L = x["to"] - x["from"]
    m = k["margin"] if n else 0.0
    pitch = (L - 2 * m) / n if n else 0
    start = x["a"] + x["t"] * x["from"]
    u = np.linspace(0, L, max(int(L), 1) + 1)
    q = start + u[:, None] * x["t"] + x["n"] * 0.9
    lie = ground_of.at(q[:, 0], q[:, 1]) - base
    for d in range(2, x.get("bank", 0) + 1, 2):              # a bank before the wall hides its foot: the storeys begin at the bank's top
        lie = np.maximum(lie, ground_of.at(q[:, 0] + x["n"][0] * d, q[:, 1] + x["n"][1] * d) - base)
    x["lie"] = lambda s: float(np.interp(s, u, lie))
    edges = [0.0] + [m + i * pitch for i in range(1, n)] + [L] if n else list(np.arange(0, max(L - 1.5, 0.1), 3.0)) + [L]
    cuts = [0]
    span = lambda a, b: lie[(u >= edges[a] - 0.5) & (u <= edges[b] + 0.5)]
    for i in range(1, len(edges) - 1):
        z = span(cuts[-1], i + 1)
        if len(z) and z.max() - z.min() > STEP_UP:
            cuts.append(i)
    cuts.append(len(edges) - 1)
    storeys = k["class"] not in ("hall", "garage", "shed", "church", "tank") and peak > g + 1.5
    least = 2.9 if ground == SHOP else 2.4
    out = []
    for i, j in zip(cuts[:-1], cuts[1:]):
        z = span(i, j)
        shift = float(np.percentile(z, 85)) if len(z) else 0.0
        shift = round(min(shift, peak - 2.3), 1) if peak > 2.3 else 0.0
        if len(cuts) == 2 and abs(shift) < 0.15:
            shift = 0.0
        low = g - shift
        if storeys:
            low -= h * round((low - g) / h)
            while low < least:
                low += h
            if low > peak - shift - 0.4:                 # nothing above it: it ends under the roof
                low = max(peak - shift - 0.4, 2.3)
        else:
            low = max(low, 2.3)
        here = {"u0": edges[i], "u1": edges[j], "i0": i if n else 0, "n": j - i if n else 0, "shift": shift, "low": low, "off": i * pitch if n else edges[i],
                "door": door - i if n and i <= door < j else 63}
        here["ground"] = ground
        out.append(here)
    if zones and ground != SHOP:                  # shop windows only at the bays where the shop is
        shop = [any(a <= i < b for a, b in zones) for i in range(n)]
        cut = []
        for w in out:
            i = w["i0"]
            while i < w["i0"] + w["n"]:
                j = i
                while j + 1 < w["i0"] + w["n"] and shop[j + 1] == shop[i]:
                    j += 1
                q = dict(w, i0=i, n=j + 1 - i, u0=w["u0"] if i == w["i0"] else m + i * pitch, u1=w["u1"] if j + 1 == w["i0"] + w["n"] else m + (j + 1) * pitch, off=i * pitch, door=63)
                if shop[i]:
                    q["ground"] = SHOP
                    while storeys and q["low"] < 2.9 and q["low"] + h < peak - q["shift"]:
                        q["low"] += h
                cut.append(q)
                i = j + 1
        if door < 63:                             # the house's own door: not in the middle of a shop
            free = [i for i in range(n) if not shop[i]] or [door]
            at = min(free, key=lambda i: abs(i - door))
            w = next(w for w in cut if w["i0"] <= at < w["i0"] + w["n"])
            w["door"] = at - w["i0"]
        out = cut
    for w in out:
        w["row"] = city.lowered(row, w["low"]) if abs(w["low"] - g) > 0.01 else row
    return out


def parts_differ(tree, parts, me, b, q):
    return any(parts[j][0] is not b for j in tree.query(Point(q), predicate="within"))


def roof_steps(o, drawn, row, base, lift):
    """Upright faces where two roofs of one part meet at different heights: without them one looks in under the higher one."""
    for i, (f, *a) in enumerate(drawn):
        for g, *b in drawn[:i]:
            if f.distance(g) > 0.02:
                continue
            seam = f.exterior.intersection(g.buffer(0.02))
            for line in shapely.get_parts(shapely.line_merge(seam) if seam.geom_type == "MultiLineString" else seam):
                if line.geom_type != "LineString":
                    continue
                c = np.array(line.simplify(0.01).coords)
                for p, q in zip(c[:-1], c[1:]):
                    L = np.hypot(*(q - p))
                    if L < 0.25:
                        continue
                    z = np.array([[h[0] * e + h[1] * n + h[2] + lift for e, n in (p, q)] for h in (a, b)])
                    d = z[0] - z[1]
                    if np.abs(d).max() < 0.12:
                        continue
                    k = 0 if d[np.abs(d).argmax()] > 0 else 1                 # the higher one
                    top, foot = z[k], np.minimum(z[1 - k] - 0.05, z[k])
                    t = (q - p) / L
                    out = np.array([t[1], -t[0]])
                    if Point((p + q) / 2 + out * 0.06).distance(g if k == 0 else f) > 0.001:       # it looks towards the lower one
                        p, q, t, out, top, foot = q, p, -t, -out, top[::-1], foot[::-1]
                    quad(o, [(p[0], base + foot[0], -p[1]), (q[0], base + foot[1], -q[1]), (q[0], base + top[1], -q[1]), (p[0], base + top[0], -p[1])], np.array([out[0], 0.0, -out[1]]),
                         [(0, 0), (L, 0), (L, 1), (0, 1)], np.zeros((4, 2)), np.array([row, 0, -2.0, 0]))


def roof_mesh(city, o, b, p, row, tree, polys, me, solar, solar_tree):
    base = b["base"]
    pitched = overhang(b, p) > 0
    reach = overhang(b, p)
    others = None
    if reach:
        near = [polys[j] for j in tree.query(p["local"].buffer(reach + 0.1)) if j != me]
        near = [q for q in near if q.distance(p["local"]) < reach + 0.05]
        if near:
            others = shapely.union_all(near)
    whole, drawn = [], []
    for num, (f, A, B, C) in enumerate(p["outer"] if reach else p["faces"]):
        f = shapely.set_precision(f, 0.001)
        if reach and p["kind"] == "lean":        # not on beyond its upper edge, where the other half of the roof meets it
            c = np.array(p["local"].exterior.coords)
            up = np.array(max(p["faces"], key=lambda x: np.hypot(x[1], x[2]))[1:3])
            up /= np.hypot(*up)
            i = np.argmax(c @ up)
            side, m = np.array([up[1], -up[0]]), c[i] + up * 0.01
            f = f.intersection(Polygon([m - side * 400, m + side * 400, m + side * 400 - up * 800, m - side * 400 - up * 800]))
        if others is not None:
            f = f.difference(others)
        for g in pieces(f, 0.05):
            g = shapely.geometry.polygon.orient(g)
            pts, tri = earcut(g)
            z = A * pts[:, 0] + B * pts[:, 1] + C + (0.10 if reach else 0.02)
            nn = np.array([-A, 1.0, B])           # north is -z in the game
            nn /= np.linalg.norm(nn)
            s = np.hypot(A, B)
            up = np.array([A, B]) / s if s > 1e-3 else np.array([0.0, 1.0])
            along = np.array([up[1], -up[0]])
            uv = np.column_stack([pts @ along, pts @ up * np.sqrt(1 + s * s)])
            v = np.column_stack([pts[:, 0], base + z, -pts[:, 1]])
            a, c, d = v[tri[0]]
            if np.cross(c - a, d - a) @ nn > 0:         # the engine's front faces run clockwise
                tri = tri[:, ::-1]
            o.add(v, np.tile(nn, (len(v), 1)), uv, np.zeros((len(v), 2)), np.tile([row, 0, -1.0, num], (len(v), 1)), tri)
            if b["off"] < SOLID and v[:, 1].min() < base + SOLID_TO:
                o.solid += [v[j] for j in np.asarray(tri).ravel()]
            drawn.append((g, A, B, C))
            if reach:
                whole.append((g, A, B, C))
    if len(drawn) > 1 and b["off"] < 200:
        roof_steps(o, drawn, row, base, 0.10 if reach else 0.02)
    if whole:
        # The roof's edge, and its underside where one can look up at it.
        rim = shapely.union_all([g.buffer(0.004) for g, *_ in whole])
        thick = 0.20
        for g, A, B, C in whole:
            c = np.array(g.exterior.coords)
            for a, d in zip(c[:-1], c[1:]):
                L = np.hypot(*(d - a))
                m = (a + d) / 2
                if L < 0.05 or rim.exterior.distance(Point(m)) > 0.02 if rim.geom_type == "Polygon" else L < 0.05:
                    continue
                t = (d - a) / L
                nn = np.array([t[1], 0.0, t[0]])
                z = [base + A * q[0] + B * q[1] + C + 0.10 for q in (a, d)]
                quad(o, [(a[0], z[0] - thick, -a[1]), (d[0], z[1] - thick, -d[1]), (d[0], z[1], -d[1]), (a[0], z[0], -a[1])], nn,
                     [(0, 0), (L, 0), (L, thick), (0, thick)], np.zeros((4, 2)), np.array([row, 0, -2.0, 0]))
            if b["off"] < 160:
                under = g.difference(p["local"])
                for u in pieces(under, 0.03):
                    pts, tri = earcut(u)
                    z = base + A * pts[:, 0] + B * pts[:, 1] + C + 0.10 - thick
                    v = np.column_stack([pts[:, 0], z, -pts[:, 1]])
                    a, c2, d = v[tri[0]]
                    if np.cross(c2 - a, d - a) @ np.array([0, -1.0, 0]) > 0:
                        tri = tri[:, ::-1]
                    o.add(v, np.tile([0.0, -1.0, 0.0], (len(v), 1)), pts, np.zeros((len(v), 2)), np.tile([row, 0, -2.0, 0], (len(v), 1)), tri)
    for j in solar_tree.query(p["local"], predicate="intersects"):
        for f, A, B, C in p["faces"]:
            for g in pieces(solar[j].intersection(f.buffer(-0.3)), 2.0):
                pts, tri = earcut(g)
                z = base + A * pts[:, 0] + B * pts[:, 1] + C + (0.24 if pitched else 0.35)
                nn = np.array([-A, 1.0, B]); nn /= np.linalg.norm(nn)
                s = np.hypot(A, B)
                up = np.array([A, B]) / s if s > 1e-3 else np.array([0.0, 1.0])
                uv = np.column_stack([pts @ np.array([up[1], -up[0]]), pts @ up])
                v = np.column_stack([pts[:, 0], z, -pts[:, 1]])
                a, c, d = v[tri[0]]
                if np.cross(c - a, d - a) @ nn > 0:
                    tri = tri[:, ::-1]
                o.add(v, np.tile(nn, (len(v), 1)), uv, np.zeros((len(v), 2)), np.tile([row, 0, -3.0, 0], (len(v), 1)), tri)


def on_roof(city, o, b, p, base, near, r):
    """Chimneys, dormers and plant rooms: those the scan shows, at their places, and a chimney where a house has none."""
    k = b["look"]
    fr = Frame(*b["frame"])
    way = fr.u
    origin = np.array([city.ox, city.oy])
    pitched = p["kind"] == "pitched"
    chimneys = 0
    for u, v, hu, hv, high, cells, fill in p["extras"]:
        q = np.array([u, v])
        e, n = fr.back(q[None])[0] - origin
        zs = [A * e + B * n + C for f, A, B, C in p["faces"] if f.distance(Point(e, n)) < 0.5]
        if not zs:
            continue
        z = base + max(zs)
        if pitched:
            if cells <= 4:
                s = (0.45 + 0.25 * r.random(), 0.45 + 0.3 * r.random())
                if chimneys < 4:
                    chimneys += 1
                    chimney(city, o, e, n, z, max(high, 0.9), s, way, k, r)
            elif cells < 40 and fill > 0.45:
                sz = (min(2 * hu, 6) * 0.9, min(2 * hv, 6) * 0.9)
                top = min(high, 2.6)
                city.put(o, True, e, n, z + top / 2 - 0.6, (sz[0], sz[1], top + 1.2), way, k["wall"], PAINT, r.random())
                city.put(o, True, e, n, z + top + 0.05, (sz[0] + 0.3, sz[1] + 0.3, 0.12), way, k["roof"], METAL)
        elif cells >= 6 and fill > 0.4 and high > 1.2:
            sz = (max(2 * hu - 0.8, 1.2), max(2 * hv - 0.8, 1.2))
            top = min(high, 6.0)
            city.put(o, True, e, n, z + top / 2, (sz[0], sz[1], top), way, k["wall"] * 0.92, PAINT if top > 2 else METAL, r.random())
            city.put(o, True, e, n, z + top + 0.04, (sz[0] + 0.12, sz[1] + 0.12, 0.10), way, FRAME_METAL * 0.8, METAL)
        elif high > 0.7:
            s = 0.5 + 0.5 * r.random()
            city.put(o, near, e, n, z + min(high, 2.2) / 2, (s, s, min(high, 2.2)), way, [FRAME_METAL, GREY * 0.7, FRAME_WHITE * 0.8][int(r.integers(3))], METAL if r.random() < 0.6 else CONCRETE)
    if pitched and chimneys == 0 and k["class"] in ("house", "town", "early") and p["poly"].area > 45:
        w = max(p["wings"], key=lambda w: (w["rect"][2] - w["rect"][0]) * (w["rect"][3] - w["rect"][1]))
        u0, v0, u1, v1 = w["rect"]
        q = np.array([u0 + (u1 - u0) * r.uniform(0.3, 0.7), (v0 + v1) / 2 + 0.8]) if w["along"] == 0 else np.array([(u0 + u1) / 2 + 0.8, v0 + (v1 - v0) * r.uniform(0.3, 0.7)])
        e, n = fr.back(q[None])[0] - origin
        if p["local"].contains(Point(e, n)):
            z = [A * e + B * n + C for f, A, B, C in p["faces"] if f.distance(Point(e, n)) < 0.3]
            if z:
                chimney(city, o, e, n, base + max(z), 1.2, (0.5, 0.6), way, k, r)
    if not pitched and p["poly"].area > 30:
        # A metal edge round a flat roof.
        if b["off"] < 200:
            c = np.array(shapely.geometry.polygon.orient(p["local"]).exterior.coords)
            for a, d in zip(c[:-1], c[1:]):
                L = np.hypot(*(d - a))
                if L < 1.0:
                    continue
                t = (d - a) / L
                m = (a + d) / 2
                z0, z1 = [min(A * q[0] + B * q[1] + C for f, A, B, C in p["faces"]) for q in (a, d)]
                if abs(z1 - z0) > 0.25:
                    continue
                city.put(o, near, m[0], m[1], base + (z0 + z1) / 2 + 0.02, (L + 0.08, 0.16, 0.22), t, FRAME_METAL * 0.75 if k["class"] not in ("town",) else k["second"], METAL)


def chimney(city, o, e, n, z, high, size, way, k, r):
    c = lin(150, 96, 78) if r.random() < 0.35 else k["wall"] * 0.9
    city.put(o, True, e, n, z + high / 2 - 0.5, (size[0], size[1], high + 1.0), way, c, TILE if c[0] > 2 * c[2] else PAINT, r.random())
    city.put(o, True, e, n, z + high + 0.05, (size[0] + 0.14, size[1] + 0.14, 0.10), way, GREY * 0.7, CONCRETE)


def canopy(city, o, b, p, base):
    """An open roof on posts, as over petrol pumps and car ports."""
    q = shapely.geometry.polygon.orient(p["local"])
    top = float(np.clip(p["wings"][0]["ridge"], 2.4, 6.5)) if "open" not in p else p["wings"][0]["ridge"]
    thick = 0.7 if q.area > 90 else 0.18
    k = b["look"]
    brand = p.get("open", b.get("brand"))
    if brand:                                        # a petrol station: the edge in its colours, with the name on every side
        thick = p.get("thick", 0.95)
        top = max(top, 4.8)
        c = np.array(q.simplify(0.3).exterior.coords)
        for a, d in zip(c[:-1], c[1:]):
            L = float(np.hypot(*(d - a)))
            if L > 1.0:
                signs.hang(city, o, ["fascia", brand], (a + d) / 2, base + top - thick / 2 + 0.02, (d - a) / L, L + 0.10, thick + 0.06, 0.10, 0.9)
    row, *_ = city.row(dict(k, wall=FRAME_WHITE.copy() if q.area > 90 else GREY.copy(), roof_cover=FELT), top, 1)
    pts, tri = earcut(q)
    for z, up in ((base + top, 1.0), (base + top - thick, -1.0)):
        v = np.column_stack([pts[:, 0], np.full(len(pts), z), -pts[:, 1]])
        a, c, d = v[tri[0]]
        t2 = tri[:, ::-1] if (np.cross(c - a, d - a)[1] * up) > 0 else tri
        o.add(v, np.tile([0, up, 0.0], (len(v), 1)), pts, np.zeros((len(v), 2)), np.tile([row, 0, -1.0 if up > 0 else -2.0, 0], (len(v), 1)), t2)
    c = np.array(q.exterior.coords)
    for a, d in zip(c[:-1], c[1:]):
        L = np.hypot(*(d - a))
        if L < 0.05:
            continue
        t = (d - a) / L
        quad(o, [(a[0], base + top - thick, -a[1]), (d[0], base + top - thick, -d[1]), (d[0], base + top, -d[1]), (a[0], base + top, -a[1])], np.array([t[1], 0.0, t[0]]),
             [(0, 0), (L, 0), (L, thick), (0, thick)], np.zeros((4, 2)), np.array([row, 0, -2.0, 0]))
    if brand:                                        # lamps let into its underside, over the lanes at the pumps
        x0, y0, x1, y1 = q.buffer(-1.5).bounds or (0, 0, 0, 0)
        c = np.array(q.minimum_rotated_rectangle.exterior.coords)[:3]
        t = (c[1] - c[0]) / max(np.hypot(*(c[1] - c[0])), 0.1)
        for i in range(int((x1 - x0) // 4.5) + 1):
            for j in range(int((y1 - y0) // 4.5) + 1):
                e = (x0 + (x1 - x0) % 4.5 / 2 + i * 4.5, y0 + (y1 - y0) % 4.5 / 2 + j * 4.5)
                if q.buffer(-1.2).contains(Point(e)):
                    city.put(o, True, e[0], e[1], base + top - thick - 0.02, (0.9, 0.9, 0.06), t, lin(236, 240, 244), LAMP, light=1.0)
    for e in p.get("posts", []):
        e = np.array(e, float) - (city.ox, city.oy)
        city.put(o, True, e[0], e[1], base + (top - thick) / 2 - 0.5, (0.42, 0.42, top - thick + 1.0), (1.0, 0.0), FRAME_METAL, METAL)
        post(o, e, base - 0.5, base + top - thick, 0.42)
    if "posts" in p:
        return
    inner = q.buffer(-0.7)
    if inner.is_empty or inner.geom_type != "Polygon":
        return
    hull = np.array(inner.minimum_rotated_rectangle.exterior.coords)[:4]
    for i in range(4):
        a, d = hull[i], hull[(i + 1) % 4]
        L = np.hypot(*(d - a))
        for s in range(max(int(L / 7), 1)):
            e = a + (d - a) * s / max(int(L / 7), 1)
            if inner.buffer(0.3).contains(Point(e)):
                w = 0.32 if q.area > 90 else 0.12
                city.put(o, True, e[0], e[1], base + (top - thick) / 2 - 0.5, (w, w, top - thick + 1.0), (1.0, 0.0), FRAME_METAL, METAL)
                if b["off"] < SOLID:
                    post(o, e, base - 0.5, base + top - thick, w)


def post(o, e, y0, y1, w):
    x = [(-w / 2, -w / 2), (w / 2, -w / 2), (w / 2, w / 2), (-w / 2, w / 2)]
    for i in range(4):
        a, d = x[i], x[(i + 1) % 4]
        v = [(e[0] + a[0], y0, -e[1] - a[1]), (e[0] + d[0], y0, -e[1] - d[1]), (e[0] + d[0], y1, -e[1] - d[1]), (e[0] + a[0], y1, -e[1] - a[1])]
        o.solid += [v[0], v[2], v[1], v[0], v[3], v[2]]


def write(city, folder):
    blobs, place = [], 0

    def pack(a, kind="<f4"):
        nonlocal place
        raw = np.ascontiguousarray(a, dtype=kind).tobytes()
        z = zlib.compress(raw, 9)
        blobs.append(z)
        place += len(z)
        return [place - len(z), len(z), len(raw)]

    table = np.array(city.table, np.float32)
    across = 128
    rows = -(-len(table) // across)
    full = np.zeros((rows * across, TEXELS, 4), np.float32)
    full[:len(table)] = table
    head = {"size": CHUNK, "looks": [rows, across * TEXELS] + pack(full.reshape(rows, across * TEXELS, 4)), "picture": "signs.png", "chunks": []}
    total = collections.Counter()
    for (cx, cz), o in sorted(city.chunks.items()):
        if not o.count and not o.large and not o.sign_rows:
            continue
        v = np.concatenate(o.v) if o.v else np.zeros((0, 3))
        boxes = np.array(o.large + o.small + o.sign_rows, np.float32).reshape(-1, 20)
        mids = boxes[:, [3, 7, 11]]
        every = np.concatenate([v, mids]) if len(mids) else v
        lo, hi = every.min(0), every.max(0)
        at = np.array([(cx + 0.5) * CHUNK, round(float(np.median(every[:, 1]))), (cz + 0.5) * CHUNK])
        c = {"at": at.tolist(), "road": round(float(o.road), 1), "box": np.round(np.concatenate([lo - at - 1.5, hi - lo + 3.0]), 1).tolist()}
        c["shell"] = {"verts": pack(v - at), "normals": pack(np.concatenate(o.n)), "uv": pack(np.concatenate(o.uv)), "uv2": pack(np.concatenate(o.uv2)), "own": pack(np.concatenate(o.own)), "index": pack(np.concatenate(o.ix), "<i4")}
        total["vertices"] += len(v)
        total["triangles"] += sum(len(i) for i in o.ix) // 3
        for name in ("large", "small", "sign_rows"):
            m = np.array(getattr(o, name, []), np.float32).reshape(-1, 20)
            if len(m):
                m[:, [3, 7, 11]] -= at
                c[name.replace("sign_rows", "signs")] = pack(m)
                total[name] += len(m)
        if o.solid:
            c["solid"] = pack(np.array(o.solid) - at)
            total["solid triangles"] += len(o.solid) // 3
        head["chunks"].append(c)
    text = json.dumps(head, separators=(",", ":")).encode()
    path = os.path.join(folder, "city.bin")
    with open(path, "wb") as f:
        f.write(b"CITY" + struct.pack("<II", 2, len(text)) + text + b"".join(blobs))
    lap("written")
    print(f"  {path}: {os.path.getsize(path) / 1e6:.1f} MB, {len(head['chunks'])} chunks, {len(table)} parts, {dict(total)}")


def made_parts(b):
    """Outline and roof by hand, in place of what roofs.py measured: "parts": [{"outline": [[e, n], ...], "flat": height} or
    {"outline", "ridges": [{"from", "to": [e, n], "high": the ridge over the building's ground, "pitch", "wide": from eave to eave}]}].
    A flat one may be "open": only a roof on posts, with the edge of that petrol brand or "" for none ("thick": how high the edge is, "posts": [[e, n], ...]);
    or have a "foot": it begins at that height over the ground, as upper floors that stand out over a pavement."""
    b["parts"] = []
    first = next((np.array(p["ridges"][0][q], float) for p in b["own"]["parts"] if "ridges" in p for q in ("from",)), None)
    if first is not None:
        r = next(p for p in b["own"]["parts"] if "ridges" in p)["ridges"][0]
        d = np.array(r["to"], float) - first
        b["frame"] = (first, float(np.arctan2(d[1], d[0])))
    fr = Frame(*b["frame"])
    for p in b["own"]["parts"]:
        poly = shapely.geometry.polygon.orient(Polygon(p["outline"]))
        if "flat" in p:
            b["parts"].append({"poly": poly, "kind": "flat", "extras": [], "wings": [{"rect": (-300, -300, 300, 300), "planes": [(0.0, 0.0, p["flat"])], "pitch": 0.0, "hips": 0, "ridge": p["flat"], "along": 0}],
                               **{q: p[q] for q in ("open", "thick", "posts", "foot") if q in p}})
            continue
        wings = []
        for r in p["ridges"]:
            (u0, v0), (u1, v1) = fr.to(np.array([r["from"], r["to"]], float))
            s, w, high = r["pitch"], r["wide"] / 2, r["high"]
            if abs(u1 - u0) > abs(v1 - v0):
                v = (v0 + v1) / 2
                wings.append({"rect": (min(u0, u1), v - w, max(u0, u1), v + w), "planes": [(0.0, -s, high + s * v), (0.0, s, high - s * v)], "pitch": s, "hips": 0, "ridge": high, "along": 0})
            else:
                u = (u0 + u1) / 2
                wings.append({"rect": (u - w, min(v0, v1), u + w, max(v0, v1)), "planes": [(-s, 0.0, high + s * u), (s, 0.0, high - s * u)], "pitch": s, "hips": 0, "ridge": high, "along": 1})
        b["parts"].append({"poly": poly, "kind": "pitched", "extras": [], "wings": wings})


def main():
    out = sys.argv[sys.argv.index("--out") + 1] if "--out" in sys.argv else os.path.join(HERE, "..", "..", "..", "data", "tracks", "ljubljana")
    info = json.load(open(os.path.join(OUT, "road.json"), encoding="utf-8"))
    shapes = os.path.join(OUT, "city_shapes.pkl")
    if "--shapes" in sys.argv or not os.path.exists(shapes):
        roofs.main()
    with open(shapes, "rb") as f:
        made = pickle.load(f)
    settings = json.load(open(os.path.join(HERE, "city.json"), encoding="utf-8"))
    made = [b for b in made if not settings["buildings"].get(b["id"], {}).get("gone")]
    for b in made:
        b["own"] = settings["buildings"].get(b["id"], b["own"])
        if "parts" in b["own"]:
            made_parts(b)
    city, listed = build(settings, made, info)
    signs.pack(city, os.path.abspath(out))
    write(city, os.path.abspath(out))
    with open(os.path.join(OUT, "city_list.json"), "w", encoding="utf-8") as f:
        json.dump(sorted(listed), f)


if __name__ == "__main__":
    main()
