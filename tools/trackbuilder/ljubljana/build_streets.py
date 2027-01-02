"""The ground beside the drive as real surfaces: carriageways, kerbs, pavements, lawns, car parks, tracks, water.

    python -X utf8 tools/trackbuilder/ljubljana/build_streets.py        (after map_shapes.py and build_lanes.py)

Near the driven road the map's shapes are cut into triangles that follow the laser scan, meet the road's edge
exactly and stand a kerb's height above it in town. Writes
  streets.bin         pieces of 64 m with those triangles, and the heights on a 1 m grid
  terrain_near.r16    the 2 m ground around them, meeting them at their outer edge"""
from common import *
import json, pickle, struct, zlib
from multiprocessing import Pool
import numpy as np
import cv2
import shapely
from shapely import LineString, MultiPoint, Polygon
from scipy.ndimage import distance_transform_edt, gaussian_filter, map_coordinates
from scipy.spatial import cKDTree
import triangle
from elevation import open_source
from map_shapes import CARS, GRID, WORK, Ribbon, load, clean

KINDS = ["road", "paint", "path", "slab", "gravel", "lawn", "rough", "field", "ballast", "water", "kerb", "concrete", "park", "forest", "court", "yellow", "red", "steel", "sleeper", "yard", "mark", "old_kerb", "gutter",
         "oldconcrete", "stone", "tiles", "girder", "plate", "board"]        # the bridges after photographs
K = {k: i for i, k in enumerate(KINDS)}
BLOCK, TILE = 16, 64
KERB, KERB_W = 0.12, 0.16
STRIP_UP = 0.13                     # metres that the kerb of the grass strip between two directions stands above the road
TOWN_FROM = 6096                    # metres: the drive leaves the motorway's ramp, kerbs begin
SOFT = 4.5                          # metres beside the road over which the ground goes over to the scan


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


class Ground:
    """Heights of the ground, in metres from the track's origin."""

    def __init__(self, tubes=True, lay=False):
        cfg, self.info, c = load()
        self.cfg = cfg
        self.R = R = Ribbon(c)
        self.terrain = json.load(open(os.path.join(OUT, "terrain.json")))
        self.town = cfg["town"]
        self.tunnels = json.load(open(os.path.join(OUT, "tubes.json"))) if tubes else []
        t = self.terrain["terrain_near"]
        self.x0, self.y1 = t["x"], -t["z"]                 # where sample (0, 0) of the 2 m grid lies
        self.rows, self.cols = t["rows"], t["cols"]
        o = self.info["origin"]
        f = os.path.join(WORK, "scan_smooth.npy")
        if not os.path.exists(f):
            src = open_source({"elevation": cfg["elevation"], "epsg": EPSG}, RAW)
            e0, n1 = self.x0 + o["easting"], self.y1 + o["northing"]
            w, h = (self.cols - 1) * 2 + 1, (self.rows - 1) * 2 + 1
            raw = src.grid(e0 - .5, n1 - h + .5, e0 + w - .5, n1 + .5, 1.0, "scan").data.astype(np.float32)
            g = gaussian_filter(raw, 2.0)
            gy, gx = np.gradient(g)
            steep = smooth(.2, .6, np.hypot(gx, gy))
            np.save(f, (gaussian_filter(raw, 1.3) * (1 - steep) + gaussian_filter(raw, .5) * steep).astype(np.float32))
        even = os.path.join(WORK, "scan_even.npy")
        if not os.path.exists(even):
            np.save(even, self.without_holes(np.load(f), o))
        # With the beds of the traffic's lanes and level water; made anew by every run of layers().
        beds = os.path.join(WORK, "scan_beds.npy")
        if lay or not os.path.exists(beds):
            from beds import laid
            from bridge_looks import terrace
            np.save(beds + ".new.npy", terrace(laid(self.evened(np.load(even)), self.x0, self.y1, R.p), self))
            os.replace(beds + ".new.npy", beds)
        self.s = np.load(beds, mmap_mode="r")
        self.tree = cKDTree(R.p)
        at = np.arange(R.n)
        self.open = np.ones(R.n)
        self.town_at = ((at > self.town[0]) & (at < self.town[1])).astype(float)
        for a, b, *_ in self.info["bridges"]:
            self.open[a + 1:b] = 0
        for q in self.tunnels:
            if q.get("ours"):
                a, b = q["from"], q["to"]
                self.open[a + 1:b] = 0
        self.low = None
        self.flats = [(np.array(m["mouth"]), np.array(m["way"]), m["z"][0], (m["z"][5] - m["z"][0]) / 5, m["half"]) for q in self.tunnels for m in q["mouths"]]
        self.at_mouth = np.zeros(R.n)
        for q in self.cfg["tubes"]:
            for m in (q["from"], q["to"]):
                self.at_mouth = np.maximum(self.at_mouth, 1 - smooth(6, 18, np.abs(at - m)))

    def evened(self, s):
        """Lumps listed in draft.json ("even_out") go: the ground around them runs on through."""
        R, at = self.R, lambda p: ((self.y1 - p[1]), (p[0] - self.x0))
        self.tree = cKDTree(R.p)
        for q in self.cfg.get("even_out", []):
            strip = len(q) == 4
            m = np.arange(q[0], q[1] + 1) if strip else np.array([q[0]])
            i = np.round(m).astype(int)
            off = np.arange(q[2], q[3] + .1, .5) if strip else np.array([q[1]])
            P = R.p[i][:, None] + R.right[i][:, None] * off[None, :, None]
            wide = 6 if strip else int(q[2] * 2 + 6)
            r, c = at(P.reshape(-1, 2).T)
            r0, r1, c0, c1 = int(r.min()) - wide, int(r.max()) + wide, int(c.min()) - wide, int(c.max()) + wide
            part = s[r0:r1, c0:c1].astype(float)
            yy, xx = np.mgrid[r0:r1, c0:c1]
            p = np.column_stack([self.x0 + xx.ravel(), self.y1 - yy.ravel()])
            if strip:
                rel = map_coordinates(s, [r, c], order=1).reshape(len(m), -1) - R.z[i][:, None]
                rel = gaussian_filter(rel, (9.0, .6), mode="nearest")
                k = self.tree.query(p)[1]
                a, b = k - m[0], ((p - R.p[k]) * R.right[k]).sum(1)
                new = map_coordinates(rel, [np.clip(a, 0, len(m) - 1), np.clip((b - off[0]) / .5, 0, len(off) - 1)], order=1) + R.z[k]
                t = np.minimum(smooth(0, 15, np.minimum(a, m[-1] - m[0] - a)), smooth(0, 2.5, np.minimum(b - off[0], off[-1] - b)))
            else:
                d = np.hypot(*(p - P[0, 0]).T)
                ring = (d > q[2]) & (d < q[2] + 2.5)
                u = (p - P[0, 0]) / q[2]
                w = 1 / ((u[:, None, 0] - u[None, ring, 0]) ** 2 + (u[:, None, 1] - u[None, ring, 1]) ** 2 + .02) ** 1.5
                new = (w * part.ravel()[ring]).sum(1) / w.sum(1)
                t = 1 - smooth(q[2] - 2, q[2] + 1, d)
            s[r0:r1, c0:c1] = (part.ravel() * (1 - t) + new * t).reshape(part.shape)
        for a, b, near, far, soft in self.cfg.get("smooth_out", []):      # a jagged bank becomes an even one
            m = np.arange(a, b + 1)
            r, c = at(np.concatenate([R.p[m] + R.right[m] * o for o in (near, far)]).T)
            r0, r1, c0, c1 = (int(v) for v in (r.min() - 9, r.max() + 9, c.min() - 9, c.max() + 9))
            part = s[r0:r1, c0:c1].astype(float)
            yy, xx = np.mgrid[r0:r1, c0:c1]
            p = np.column_stack([self.x0 + xx.ravel(), self.y1 - yy.ravel()])
            k = self.tree.query(p)[1]
            o = ((p - R.p[k]) * R.right[k]).sum(1)
            t = np.minimum(smooth(0, 3, np.minimum(k - a, b - k).astype(float)), smooth(0, 3, np.minimum(o - near, far - o))).reshape(part.shape)
            s[r0:r1, c0:c1] = part * (1 - t) + gaussian_filter(part, soft) * t
        return s

    def without_holes(self, s, o):
        """The scan has single wrong points that make pits and spikes a few metres wide: the ground around them goes on.
        Left alone are ditches and walls (long), the drive and tunnel mouths, and 6 m around every house."""
        import cv2
        keep = np.zeros(s.shape, np.uint8)
        px = lambda q: np.round(np.column_stack([q[:, 0] - self.x0, self.y1 - q[:, 1]])).astype(np.int32)
        cv2.polylines(keep, [px(self.R.p)], False, 1, 31)
        for q in self.tunnels:
            for m in q["mouths"]:
                cv2.circle(keep, tuple(int(v) for v in px(np.array([m["mouth"]]))[0]), 30, 1, -1)
        for b in pickle.load(open(os.path.join(OUT, "city_shapes.pkl"), "rb")):
            for g in shapely.get_parts(b["poly"].buffer(6)):
                cv2.fillPoly(keep, [px(np.array(g.exterior.coords) - (o["easting"], o["northing"]))], 1)
        # Against the middle height of the 14 m around: on an even slope, however steep, that is the ground itself.
        from scipy.ndimage import median_filter
        coarse = median_filter(np.array(s[::2, ::2]), 7)
        around = cv2.warpAffine(coarse, np.float32([[.5, 0, 0], [0, .5, 0]]), (s.shape[1], s.shape[0]), flags=cv2.INTER_LINEAR | cv2.WARP_INVERSE_MAP, borderMode=cv2.BORDER_REPLICATE)
        rest = s - around
        wrong, count = np.zeros(s.shape, np.uint8), []
        for a in (-rest, rest):
            n, at, box, _ = cv2.connectedComponentsWithStats((a > .25).astype(np.uint8))
            small = (box[:, 2] <= 8) & (box[:, 3] <= 8)
            small[0] = False
            high = np.zeros(n, bool)
            high[np.unique(at[a > .5])] = True
            small &= high
            small[np.unique(at[keep > 0])] = False
            wrong |= small[at].astype(np.uint8)
            count.append(int(small.sum()))
        wrong = cv2.dilate(wrong, np.ones((3, 3), np.uint8)) & (1 - keep)
        good = (1 - wrong).astype(np.float32)
        weight = cv2.GaussianBlur(good, (0, 0), 3)
        fill = around + cv2.GaussianBlur(rest * good, (0, 0), 3) / np.maximum(weight, 1e-3) * np.clip(weight * 4, 0, 1)
        t = np.clip(cv2.GaussianBlur(wrong.astype(np.float32), (0, 0), .8) * 1.5, 0, 1) * (1 - keep)
        print(f"  {count[0]} pits and {count[1]} spikes of the scan evened out")
        return (s * (1 - t) + fill * t).astype(np.float32)

    def scan(self, p):
        r, c = self.y1 - p[:, 1], p[:, 0] - self.x0
        return map_coordinates(self.s, [np.clip(r, 0, self.s.shape[0] - 1), np.clip(c, 0, self.s.shape[1] - 1)], order=1).astype(float)

    def on_road(self, p):
        """Metre along the drive, metres to the right of its middle."""
        R = self.R
        i = self.tree.query(p)[1]
        d = p - R.p[i]
        s = np.clip(i + (d * R.t[i]).sum(1), 0, R.n - 1)
        return s, (d * R.right[i]).sum(1), i

    def level(self, s, off, over=0.0):
        """Height of the driven road's surface, carried on level beyond its edge."""
        R, at = self.R, np.arange(self.R.n)
        h = np.interp(s, at, R.w) / 2 + over
        return np.interp(s, at, R.z) + np.clip(off, -h, h) * np.interp(s, at, R.tilt)

    def base(self, p):
        s, off, i = self.on_road(p)
        d = np.hypot(*(p - self.R.p[i]).T)
        beyond = np.maximum(d, np.abs(off)) - np.interp(s, np.arange(self.R.n), self.R.w) / 2
        k = self.at_mouth[i]                                # level ground right up to a tunnel's front wall
        w = (1 - smooth(.6 + 1.0 * k, SOFT + 1.5 * k, beyond)) * np.where(self.open[i] > 0, 1.0, 0.0)
        z = self.scan(p)
        for mouth, way, floor, slope, half in self.flats:       # the scan already climbs the front wall: level ground up to it
            v = p - mouth
            a, b = v @ way, np.abs(v @ np.array([way[1], -way[0]]))
            m = (a > -10) & (a <= .3) & (b < half + 2.5)
            if m.any():
                t = smooth(-10, -6, a[m]) * (1 - smooth(half + .2, half + 2.5, b[m]))
                z[m] = z[m] * (1 - t) + (floor + slope * a[m]) * t
        out = z * (1 - w) + self.level(s, off, .3) * w
        return out, s, off, beyond

    def lift(self, p, s, beyond, edge):
        """How far pavements and lawns stand above the carriageway."""
        i = np.clip(np.round(s).astype(int), 0, self.R.n - 1)
        k = self.town_at[i]
        if self.low is not None:
            k = k * smooth(1.6, 3.6, self.low.query(p)[0])
        return KERB * k * smooth(.5, 5, edge)


def flat_parts(g, kinds=("LineString", "LinearRing")):
    out = []
    for q in shapely.get_parts(g):
        if q.geom_type in kinds:
            out.append(q)
        elif hasattr(q, "geoms"):
            out += flat_parts(q, kinds)
    return out


def areas(g):
    """A shape without the loose lines and points that cutting leaves behind."""
    return shapely.MultiPolygon(flat_parts(g, ("Polygon",)))


G = ZONE = EDGE = LAYERS = CAPS = KINDMAP = None


def setup():
    """What every worker needs."""
    global G, ZONE, EDGE, LAYERS, CAPS, KINDMAP
    KINDMAP = cv2.imread(os.path.join(OUT, "kinds.png"), cv2.IMREAD_UNCHANGED)
    G = Ground()
    d = pickle.load(open(os.path.join(WORK, "layers.pkl"), "rb"))
    ZONE, EDGE, LAYERS, CAPS = d["blocks"], d["edge"], d["layers"], d["caps"]
    G.low = cKDTree(d["low"])


def border_distance(p):
    r, c = G.y1 - p[:, 1], p[:, 0] - G.x0
    return map_coordinates(EDGE, [np.clip(r, 0, EDGE.shape[0] - 1), np.clip(c, 0, EDGE.shape[1] - 1)], order=1)


def cap_height(p, base):
    """The hill over a tunnel's first metres: never lower than its roof."""
    out = base.copy()
    for q in CAPS:
        m = shapely.contains_xy(q["shape"].buffer(.02), p[:, 0], p[:, 1])
        if m.any():
            line = LineString(q["line"])
            at = shapely.line_locate_point(line, shapely.points(p[m]))
            off = shapely.distance(line, shapely.points(p[m]))
            roof = np.interp(at, q["at"], q["z"]) + q["top"]
            t = smooth(q["half"] + .3, q["half"] + 3.5, off)
            natural = G.scan(p[m])
            out[m] = np.maximum(natural, roof * (1 - t) + natural * t)
    return out


def height(label, p):
    """Height of the ground of one kind at points."""
    base, s, off, beyond = G.base(p)
    if label == "ribbon":
        return G.level(s, off)
    if label == "cap":
        return cap_height(p, base)
    if label == "under":
        return np.minimum(G.scan(p), G.level(s, off) - 1.55)
    if label == "water":
        n = np.stack([G.scan(p + d) for d in ((0, 0), (6, 0), (-6, 0), (0, 6), (0, -6), (12, 0), (-12, 0), (0, 12), (0, -12))])
        return n.min(0) - .05
    if label in ("road", "park", "paint", "yellow", "ballast", "gutter"):
        return base
    if label in ("strip", "strip_paved", "strip_kerb"):                    # the raised strip between two directions: on the road, not beside it
        return base + STRIP_UP
    return base + G.lift(p, s, beyond, border_distance(p)) + (.025 if label == "edging" else 0)


def tile(key):
    try:
        return make(key)
    except Exception as ex:
        import traceback
        print(f"  piece {key}: {ex}", traceback.format_exc()[-700:], flush=True)


def make(key):
    tx, ty = key
    x0, y1 = G.x0 + tx * TILE, G.y1 - ty * TILE
    box = shapely.box(x0, y1 - TILE, x0 + TILE, y1)
    own = ZONE[ty * 4:ty * 4 + 4, tx * 4:tx * 4 + 4]
    cells = [shapely.box(x0 + c * BLOCK, y1 - (r + 1) * BLOCK, x0 + (c + 1) * BLOCK, y1 - r * BLOCK) for r in range(4) for c in range(4) if r < own.shape[0] and c < own.shape[1] and own[r, c]]
    if not cells:
        return None
    zone = shapely.union_all(cells)
    left, regions = areas(zone), []
    for label, g in LAYERS[(tx // 4, ty // 4)]:
        g = [q for q in g if q.intersects(box)]
        if not g or left.is_empty:
            continue
        part = areas(shapely.intersection(areas(shapely.union_all([areas(shapely.intersection(q, box, grid_size=GRID)) for q in g], grid_size=GRID)), left, grid_size=GRID))
        if part.is_empty:
            continue
        regions.append((label, part))
        left = areas(shapely.difference(left, part, grid_size=GRID))
    if not left.is_empty:
        s, off, _ = G.on_road(np.array([[x0 + 32, y1 - 32]]))
        regions.append(("yard" if G.town_at[int(s[0])] else "rough", left))
    # Lines: edges of the kinds, a point every 3 m on them (every metre up the paved banks under bridges), and every 2 m where pieces and the grid outside meet.
    lines = []
    for label, g in regions:
        lines += [shapely.segmentize(q, 1.0 if label == "apron" else 3.0) for q in flat_parts(shapely.boundary(g))]
    ring = [np.array(q.coords) for c in cells for q in [c.exterior]]
    rim = []
    for c in flat_parts(shapely.boundary(zone)):
        rim.append(shapely.segmentize(shapely.simplify(c, 0.001), 2.0))
    for c in cells:                                        # the edge of the 64 m piece too, or two pieces would not share points
        rim += [q for q in flat_parts(shapely.intersection(shapely.boundary(c), shapely.boundary(box))) if q.length > 1]
    net = shapely.union_all(lines + [shapely.segmentize(q, 2.0) for q in rim], grid_size=GRID)
    seg = []
    for q in flat_parts(net):
        a = np.round(np.array(q.coords), 2)
        seg.append(np.hstack([a[:-1], a[1:]]))
    seg = np.concatenate(seg)
    pts, inv = np.unique(seg.reshape(-1, 2), axis=0, return_inverse=True)
    seg = np.sort(inv.reshape(-1, 2), axis=1)
    seg = np.unique(seg[seg[:, 0] != seg[:, 1]], axis=0)
    # Points inside, denser where the ground is not even.
    more = []
    for step in (8, 4, 2, 1):
        n = TILE // step
        xx, yy = np.meshgrid(x0 + (np.arange(n) + .5) * step, y1 - (np.arange(n) + .5) * step)
        q = np.column_stack([xx.ravel(), yy.ravel()])
        if step < 8:
            h = step
            mid = G.base(q)[0]
            corners = np.stack([G.base(q + np.array(d) * h)[0] for d in ((-1, -1), (1, -1), (-1, 1), (1, 1))])
            bend = np.abs(mid - corners.mean(0)) + .6 * np.abs(mid - (corners[0] + corners[3]) / 2) + .6 * np.abs(mid - (corners[1] + corners[2]) / 2)
            # Where a bank begins and ends the points lie close: snow and grass go by how steep the triangles are.
            slope = np.hypot(corners[1] - corners[0], corners[2] - corners[0]) / (2 * h)
            bank = (slope > .22)
            q = q[(bend > {4: .05, 2: .10, 1: .22}[step]) | bank & (bend > {4: .0, 2: .045, 1: .04}[step])]
        if len(q):
            q = q[shapely.contains_xy(zone, q[:, 0], q[:, 1])]
        if len(q):
            more.append((step, q))
    fence = shapely.STRtree(flat_parts(net))
    held = [pts]
    kept = cKDTree(pts)
    for step, q in more[::-1]:
        far = fence.query_nearest(shapely.points(q), return_distance=True, all_matches=False)
        ok = np.zeros(len(q), bool)
        ok[far[0][0]] = far[1] > min(step * .3, 1.2)
        q = q[ok]
        if len(q):
            q = q[kept.query(q)[0] > step * .7]
        if len(q):
            held.append(q)
            kept = cKDTree(np.concatenate(held))
    allp = np.concatenate(held)
    out = triangle.triangulate({"vertices": allp, "segments": seg}, "pQ")
    P, T = out["vertices"], out["triangles"]
    mid = P[T].mean(1)
    names = [r[0] for r in regions]
    which = np.full(len(T), -1)
    for k, (label, g) in enumerate(regions):
        shapely.prepare(g)
        m = (which < 0)
        which[m] = np.where(shapely.contains_xy(g, mid[m, 0], mid[m, 1]), k, -1)
    a, b, c = P[T[:, 0]], P[T[:, 1]], P[T[:, 2]]
    area = (b[:, 0] - a[:, 0]) * (c[:, 1] - a[:, 1]) - (b[:, 1] - a[:, 1]) * (c[:, 0] - a[:, 0])
    # Slivers on a border belong to someone too: where one is missing, the kerb's face beside it would be missing.
    for i in np.where((which < 0) & shapely.contains_xy(zone.buffer(.01), mid[:, 0], mid[:, 1]))[0]:
        near = [g.distance(shapely.Point(mid[i])) for _, g in regions]
        which[i] = int(np.argmin(near)) if min(near) < .05 else -1
    ok = which >= 0
    T, which, area = T[ok], which[ok], area[ok]
    T[area < 0] = T[area < 0][:, ::-1]                      # counterclockwise from above
    # Heights of every corner in every kind it touches.
    H = {}
    rim_d = border_distance(P)
    for k in range(len(regions)):
        use = np.unique(T[which == k])
        if not len(use):
            continue
        z = height(names[k], P[use])
        grid_edge = rim_d[use] < .02
        if grid_edge.any() and names[k] not in ("ribbon",):
            z[grid_edge] = outer(P[use][grid_edge])
        full = np.full(len(P), np.nan)
        full[use] = z
        H[k] = full
    verts, normals, looks, tris, count = [], [], [], [], 0
    for k in H:
        if names[k] == "ribbon":
            continue
        t = T[which == k]
        use, ix = np.unique(t, return_inverse=True)
        p = P[use]
        e = .6
        gx = (height(names[k], p + (e, 0)) - height(names[k], p - (e, 0))) / (2 * e)
        gy = (height(names[k], p + (0, e)) - height(names[k], p - (0, e))) / (2 * e)
        if names[k] == "water":
            gx = gy = np.zeros(len(p))
        if names[k] in ("rough", "lawn", "grass", "forest", "field", "sand", "cap"):
            # A steep bank takes the slope of the few metres around: snow and grass go by it, and their edge would
            # follow the steps of the triangles.
            far = np.array([(0, 0)] + [(r * np.cos(v), r * np.sin(v)) for r in (1.5, 3.2) for v in np.arange(8) * np.pi / 4])
            sx = np.mean([height(names[k], p + q + (1, 0)) - height(names[k], p + q - (1, 0)) for q in far], 0) / 2
            sy = np.mean([height(names[k], p + q + (0, 1)) - height(names[k], p + q - (0, 1)) for q in far], 0) / 2
            t = np.clip((np.hypot(sx, sy) - .2) / .2, 0, 1)
            gx, gy = gx + (sx - gx) * t, gy + (sy - gy) * t
        n = np.column_stack([-gx, np.ones(len(p)), gy])
        n /= np.linalg.norm(n, axis=1)[:, None]
        kind = {"cap": "rough", "under": "gravel", "bay": "park", "apron": "concrete", "strip": "lawn", "strip_paved": "concrete", "strip_kerb": "old_kerb", "edging": "kerb"}.get(names[k], names[k])
        verts.append(np.column_stack([p[:, 0] - x0, H[k][use], y1 - p[:, 1]]))
        normals.append(n)
        kinds = np.full(len(p), float(K[kind]))
        if names[k] == "cap":                                # what grows on the hill goes on over the tunnel
            m = KINDMAP[np.clip(((G.y1 + 1 - p[:, 1]) / 2).astype(int), 0, KINDMAP.shape[0] - 1), np.clip(((p[:, 0] - G.x0 + 1) / 2).astype(int), 0, KINDMAP.shape[1] - 1)]
            kinds = np.where(np.isin(m, [K[v] for v in ("road", "concrete", "park", "path", "yard", "gravel", "slab", "court", "water")]), K["rough"], m).astype(float)
        looks.append(np.column_stack([kinds, np.full(len(p), 1.0 if names[k] in ("under", "apron") else 0.0)]))
        tris.append(ix.reshape(-1, 3)[:, ::-1] + count)      # the game's front faces turn the other way
        count += len(p)
    # Upright faces where two kinds stand at different heights.
    e = np.concatenate([T[:, [0, 1]], T[:, [1, 2]], T[:, [2, 0]]])
    w = np.concatenate([which] * 3)
    key_ = np.sort(e, axis=1)
    order = np.lexsort((key_[:, 1], key_[:, 0]))
    e, w, key_ = e[order], w[order], key_[order]
    pair = np.where((key_[:-1] == key_[1:]).all(1) & (w[:-1] != w[1:]))[0]
    for i in pair:
        ka, kb = w[i], w[i + 1]
        if ka not in H or kb not in H:
            continue
        p, q = e[i]                                         # region ka lies to the left of p -> q
        ha, hb = H[ka][[p, q]], H[kb][[p, q]]
        if np.abs(ha - hb).max() < .006:
            continue
        if {"cap", "road"} & {names[ka], names[kb]} and "cap" in (names[ka], names[kb]):
            mid_ = (P[p] + P[q]) / 2
            if any(np.abs((mid_ - np.array(c["mouth"])) @ np.array(c["way"])) < .25 for c in CAPS):
                continue                                    # the tunnel's own front wall stands there
        if ha.mean() < hb.mean():
            p, q, ha, hb = q, p, hb[::-1], ha[::-1]          # now the higher ground lies to the left
        d = P[q] - P[p]
        n = np.array([d[1], 0, d[0]]) / max(np.hypot(*d), 1e-6)     # to the right: x east, z south
        A = np.array([[P[p][0] - x0, ha[0], y1 - P[p][1]], [P[q][0] - x0, ha[1], y1 - P[q][1]], [P[q][0] - x0, hb[1], y1 - P[q][1]], [P[p][0] - x0, hb[0], y1 - P[p][1]]])
        verts.append(A)
        normals.append(np.tile(n, (4, 1)))
        tall = np.abs(ha - hb).max()
        looks.append(np.tile([K["old_kerb"] if "strip_kerb" in (names[ka], names[kb]) else K["kerb"] if tall < .3 else K["concrete"], 0.0], (4, 1)))
        tris.append(np.array([[0, 1, 2], [0, 2, 3]]) + count)
        count += 4
    if not verts:
        return None
    V = np.round(np.concatenate(verts) * 256) / 256
    N = np.round(np.concatenate(normals) * 64) / 64
    # The same heights on a 1 m grid, for whoever asks how high the ground is: the top one of them all.
    fine = {}
    solid = np.concatenate([H[w_][t_][None] for t_, w_ in zip(T, which)]) if len(T) else None
    tri = shapely.STRtree(shapely.polygons(P[T]))
    for r in range(4):
        for c in range(4):
            if not (r < own.shape[0] and c < own.shape[1] and own[r, c]):
                continue
            xx, yy = np.meshgrid(x0 + c * BLOCK + np.arange(17.0), y1 - r * BLOCK - np.arange(17.0))
            q = np.column_stack([xx.ravel(), yy.ravel()])
            z = np.full(len(q), -1e9)
            pi, ti = tri.query(shapely.points(q), predicate="intersects")
            A, B, C = P[T[ti, 0]], P[T[ti, 1]], P[T[ti, 2]]
            den = (B[:, 1] - C[:, 1]) * (A[:, 0] - C[:, 0]) + (C[:, 0] - B[:, 0]) * (A[:, 1] - C[:, 1])
            u = ((B[:, 1] - C[:, 1]) * (q[pi, 0] - C[:, 0]) + (C[:, 0] - B[:, 0]) * (q[pi, 1] - C[:, 1])) / den
            v = ((C[:, 1] - A[:, 1]) * (q[pi, 0] - C[:, 0]) + (A[:, 0] - C[:, 0]) * (q[pi, 1] - C[:, 1])) / den
            np.maximum.at(z, pi, u * solid[ti, 0] + v * solid[ti, 1] + (1 - u - v) * solid[ti, 2])
            bad = z < -1e8
            if bad.any():
                z[bad] = G.base(q[bad])[0]
            fine[(tx * 4 + c, ty * 4 + r)] = z.reshape(17, 17).astype(np.float32)
    return key, V.astype(np.float32), N.astype(np.float32), np.concatenate(looks).astype(np.float32), np.concatenate(tris).astype(np.int32), fine


OUTER = None


def outer(p):
    """The 2 m grid's own height at places on its lines."""
    global OUTER
    if OUTER is None:
        OUTER = np.load(os.path.join(WORK, "ground_2m.npy"), mmap_mode="r")
    r, c = (G.y1 - p[:, 1]) / 2, (p[:, 0] - G.x0) / 2
    return map_coordinates(OUTER, [np.clip(r, 0, OUTER.shape[0] - 1), np.clip(c, 0, OUTER.shape[1] - 1)], order=1).astype(float)


SHAPES = GREEN = STEEP = None
BIG = 256


def setup_layers():
    global G, SHAPES, GREEN, STEEP
    G = Ground()
    SHAPES = pickle.load(open(os.path.join(WORK, "layer_input.pkl"), "rb"))
    SHAPES = {k: (v, shapely.STRtree(v)) for k, v in SHAPES.items()}
    GREEN = np.load(os.path.join(WORK, "green.npy"), mmap_mode="r")
    STEEP = np.load(os.path.join(WORK, "steep.npy"), mmap_mode="r")


def layers_of(key):
    """Sorts the shapes in a square of 256 m into the order in which they cover each other."""
    from map_shapes import green_near
    x0, y1 = G.x0 + key[0] * BIG, G.y1 - key[1] * BIG
    box, wide = shapely.box(x0, y1 - BIG, x0 + BIG, y1), shapely.box(x0 - 9, y1 - BIG - 9, x0 + BIG + 9, y1 + 9)

    def U(k, within=wide):
        v, tree = SHAPES[k]
        i = tree.query(within)
        if not len(i):
            return Polygon()
        return clean(shapely.intersection(shapely.union_all(shapely.set_precision([v[j] for j in i], GRID), grid_size=GRID), within, grid_size=GRID))
    both_of = lambda a, b: areas(shapely.intersection(areas(a), areas(b), grid_size=GRID))
    minus = lambda a, *b: areas(shapely.difference(areas(a), plus(*b), grid_size=GRID))
    plus = lambda *b: areas(shapely.union_all([areas(v) for v in b], grid_size=GRID))
    ribbon, whole, tubes, town = U("ribbon"), U("whole"), U("tubes"), U("town")
    core, full, lawn, island, house, water, rough, pave, park = (U(k) for k in ("core", "full", "lawn", "island", "building", "water", "rough", "pave", "park"))
    cars = plus(core, minus(full, minus(plus(lawn, island), core)))
    # Of an island that the drive cuts through, what is left beside it is carriageway: no green crescent at the wheel.
    cut = [q for q in shapely.get_parts(plus(lawn, island)) if q.area < 250 and q.intersection(whole).area > 2 and q.intersects(town)]
    if cut:
        holes = [Polygon(r) for q in flat_parts(plus(cars, whole), ("Polygon",)) for r in q.interiors]
        cars = plus(cars, *[h for h in holes if h.area < 100 and h.distance(whole) < .1 and any(h.intersection(q).area > .5 for q in cut)])
    both = plus(cars, whole)
    # Kerbs run round corners in a bow; slivers between two carriageways are road.
    bow = minus(clean(both.buffer(3.5).buffer(-3.5)), both, lawn, island, house, water, rough, pave)
    gap = minus(clean(both.buffer(.7).buffer(-.7)), both, house)
    # Out of town what nothing is known of is grass. But a hole that carriageways close in on all round is one of them too,
    # unless the photo shows something growing there. Looked for well beyond the square, so that its neighbour finds the same.
    far = shapely.box(x0 - 45, y1 - BIG - 45, x0 + BIG + 45, y1 + 45)
    F = lambda *k: plus(*[U(v, far) for v in k])
    green_far, soft = green_near(GREEN, G.x0 - 1, G.y1 + 1, far), F("lawn", "island")
    wheels = clean(plus(F("core", "whole"), minus(F("full"), minus(soft, F("core")))).buffer(3.5).buffer(-3.5))
    shut = [Polygon(r) for q in flat_parts(wheels, ("Polygon",)) for r in q.interiors]
    shut = [q for q in shut if q.area < 150 and not q.intersects(F("town")) and both_of(q, green_far).area < q.area * .2]
    shut = minus(shut, soft, F("building", "water", "rough", "pave", "forest", "farm", "ballast", "gravel", "slab", "court", "park", "cycle")) if shut else Polygon()
    cars = minus(plus(cars, bow, gap, shut), whole, tubes)
    cars = minus(clean(plus(cars, whole).buffer(-.15).buffer(.15)), whole, tubes)       # slivers go, but not those that close a gap beside our road
    paved = plus(cars, ribbon)
    kerb = clean(paved.buffer(KERB_W, join_style="mitre", mitre_limit=2).intersection(town))
    kerb = minus(kerb, paved, park, U("gravel"))
    white = both_of(U("white"), plus(cars, park))
    # Lines on ground that stands higher than the carriageway: bays beside it, the line between walkers and cyclists.
    bays, aprons = minus(U("space"), cars, park, whole), minus(U("apron"), cars, whole)
    mark = minus(plus(both_of(U("white"), bays), U("cycle_line")), cars, whole, kerb, park, water, house)
    edging = minus(U("edging"), cars, whole, kerb, park, water, house, mark)
    slabs = clean(shapely.union_all([areas(house)]).buffer(1.5, join_style="mitre", mitre_limit=1.5))
    green = green_near(GREEN, G.x0 - 1, G.y1 + 1, box)
    steep = green_near(STEEP, G.x0, G.y1, wide)
    # What is steep under a bridge over the drive is paved with concrete, also where the map's road or path runs on over it.
    # The strip between the two directions of a street lies over everything, also over the edge of the drive's own ribbon,
    # and on its far side dust and old concrete make a pale band along the kerb.
    strip, strip_top, whole_strip = U("strip"), U("strip_paved"), U("strip_whole")
    order = [("strip", strip), ("strip_paved", strip_top), ("strip_kerb", minus(whole_strip, strip, strip_top)), ("gutter", minus(U("strip_side"), whole_strip, whole)), ("under", U("under")), ("ribbon", ribbon), ("cap", U("cap")), ("apron", minus(both_of(steep, U("roof")), whole)), ("yellow", both_of(U("yellow"), cars)), ("red", both_of(U("red"), cars)), ("paint", white), ("road", cars), ("kerb", kerb), ("mark", mark), ("edging", edging), ("apron", aprons), ("water", water), ("ballast", U("ballast")), ("lawn", island),
             ("lawn", lawn), ("park", park), ("bay", bays), ("path", U("cycle")), ("slab", U("slab")), ("path", pave), ("gravel", U("gravel")), ("court", U("court")), ("yard", house), ("forest", U("forest")), ("rough", rough),
             ("field", U("farm")), ("lawn", both_of(green, town)), ("rough", green), ("slab", both_of(slabs, town))]
    # What nothing is known of is asphalt in town. But no bank is: there grass grows. And a narrow strip of it belongs
    # to what lies beside it, or a dark ragged ribbon would run between a pavement and its lawn.
    known = plus(*[v for k, v in order if k not in ("lawn", "rough", "slab")], lawn, island, rough, U("slab"), slabs)
    grown = green_near(GREEN, G.x0 - 1, G.y1 + 1, wide)
    rest = minus(both_of(town, wide), known, grown)
    bank = both_of(rest, steep)
    rest = minus(rest, bank)
    thin = minus(rest, clean(rest.buffer(-1.75).buffer(1.95).simplify(.06)))
    walks, turf = plus(pave, U("cycle")).buffer(.05), plus(lawn, island, grown, bank).buffer(.05)
    for q in shapely.get_parts(thin):
        if q.area < .05:
            continue
        a, b = (q.boundary.intersection(v).length / q.length for v in (walks, turf))
        if max(a, b) > .25:
            order.append(("lawn" if b > .15 else "path", q))
    order.append(("lawn", bank))
    out = []
    for name, v in order:
        out.append((name, [q for q in shapely.get_parts(both_of(v, box)) if q.area > .002]))
    hits = []
    v, tree = SHAPES["cross"]
    for j in tree.query(box):
        hits.append(shapely.get_coordinates(v[j].intersection(paved.boundary)).reshape(-1, 2))
    return key, out, np.concatenate(hits) if hits else np.zeros((0, 2))


def layers():
    """Everything the pieces are cut from: shapes in their order, and which blocks are built."""
    from paint_beside import beside, cycle_signs
    from bridge_looks import aprons
    g = Ground(lay=True)
    R = g.R
    s = pickle.load(open(os.path.join(WORK, "shapes.pkl"), "rb"))
    at = np.arange(R.n)
    open_ = g.open > 0
    caps = []
    for q in g.tunnels:
        for m in q["mouths"]:
            caps.append(dict(shape=Polygon(m["cap"]), line=m["line"], at=m["at"], z=m["z"], half=m["half"], top=m["top"], mouth=m["mouth"], way=m["way"]))
    # Blocks of 16 m near the open road and near the tunnels' mouths.
    nb, mb = (g.rows - 1) // 8, (g.cols - 1) // 8
    xx, yy = np.meshgrid(g.x0 + (np.arange(mb) + .5) * BLOCK, g.y1 - (np.arange(nb) + .5) * BLOCK)
    q = np.column_stack([xx.ravel(), yy.ravel()])
    use = np.where(open_ | np.isin(at, np.concatenate([np.arange(a, b + 1) for a, b, *_ in g.info["bridges"]])))[0]
    d, i = cKDTree(R.p[use]).query(q)
    town = g.town_at[use[i]] > 0
    blocks = (d < np.where(town, g.cfg["streets"]["reach_town_m"], g.cfg["streets"]["reach_m"]) + R.w[use[i]] / 2).reshape(nb, mb)
    for c in caps:
        b = c["shape"].bounds
        cc = slice(int((b[0] - g.x0) // BLOCK), int((b[2] - g.x0) // BLOCK) + 1)
        rr = slice(int((g.y1 - b[3]) // BLOCK), int((g.y1 - b[1]) // BLOCK) + 1)
        blocks[rr, cc] = True
    # How far a whole metre lies inside the built blocks; their rim counts as 0.
    ok = np.zeros((nb * 16 + 2, mb * 16 + 2), bool)
    ok[1:-1, 1:-1] = np.kron(blocks, np.ones((16, 16), bool))
    inner = ok[1:, 1:] & ok[:-1, 1:] & ok[1:, :-1] & ok[:-1, :-1]
    grid = distance_transform_edt(inner).astype(np.float32)

    runs = lambda m: [(a[0], a[-1]) for a in np.split(np.where(m)[0], np.where(np.diff(np.where(m)[0]) > 1)[0] + 1)] if m.any() else []
    cut = lambda a, b, w=0.0: [R.polygon(k, min(k + 50, b), w) for k in range(a, b, 50)]
    give = {k: s[k] for k in ("core", "full", "lawn", "island", "building", "water", "rough", "pave", "park", "gravel", "slab", "court", "forest", "farm", "ballast", "cycle", "cycle_line")}
    give["ribbon"] = [q for a, b in runs(open_) for q in cut(a, b)]
    give["whole"] = cut(0, R.n - 1)
    from measure_median import shapes as strips
    def left_of(m, off):
        m = np.clip(m, 0, R.n - 1)
        return np.column_stack([np.interp(m, at, R.p[:, k]) - np.interp(m, at, R.right[:, k]) * off for k in (0, 1)])
    parts = strips(left_of)
    give["strip"], give["strip_paved"] = [q[3] for q in parts if q[0] != "paved"], [q[3] for q in parts if q[0] == "paved"]
    give["strip_whole"] = [q[4] for q in parts]
    give["strip_side"] = [q[4].buffer(.4, join_style="mitre", mitre_limit=1.5) for q in parts if q[0] == "grass"]
    if parts:                                               # the scraps of lawn the map and the photo gave for it before
        band = shapely.union_all([q[4].buffer(1.6) for q in parts])
        give["lawn"], give["island"] = ([v for q in give[k] for v in flat_parts(q.difference(band), ("Polygon",)) if v.area > (4 if q.intersects(band) else 0)] for k in ("lawn", "island"))
    for a, b, near, far in json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "green.json"), encoding="utf-8")).get("lawns", []):     # grass by hand
        m = np.linspace(a, b, max(int((b - a) / 4), 1) + 1)
        give["island"].append(Polygon(np.vstack([left_of(m, -near), left_of(m, -far)[::-1]])))
    give["under"] = [q for a, b, *_ in g.info["bridges"] for q in cut(a, b, .6)]
    give["cap"] = [c["shape"] for c in caps]
    give["tubes"] = [shapely.make_valid(Polygon(q["floor"])).buffer(.1) for q in g.tunnels]
    give["town"] = [LineString(R.p[k:min(k + 60, b) + 1]).buffer(110) for a, b in runs(g.town_at > 0) for k in range(a, b, 50)]
    zone = LineString(R.p).buffer(70)
    shapely.prepare(zone)
    give["white"], high = beside(s, zone, R)
    give["space"] = s["spaces"]
    # Walkers and cyclists: on the aerial photo both have the same pale asphalt along the whole drive (red is at most 3 %
    # above grey), and a thin raised edging of stone parts them, no white line.
    give["cycle_line"], give["edging"] = cycle_signs(s, zone), s["cycle_line"]
    import paint_beside
    give["yellow"], give["red"] = paint_beside.YELLOW, paint_beside.red_bands(R)
    # Street photos: from Kajuhova to the railway a thin white line parts them, not a stone.
    for a, b in json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "green.json"), encoding="utf-8")).get("white_line_between", []):
        there = [q for q in give["edging"] if q.distance(LineString(R.p[a:b])) < 14 and a < cKDTree(R.p).query(np.array(q.centroid.coords[0]))[1] < b]
        give["edging"] = [q for q in give["edging"] if not any(q is v for v in there)]
        give["cycle_line"] += there
    # Under a bridge nothing grows: paved slopes.
    give["apron"] = [q for a, b, what, *_ in g.info["covered"] if what == "under" for v in aprons(g, a, b) for q in shapely.get_parts(shapely.make_valid(v)) if q.geom_type == "Polygon"]
    over = [R.polygon(a, b, 14.0) for a, b, what, *_ in g.info["covered"] if what == "under"]
    give["roof"] = [LineString(q["line"]).buffer(q["width"] / 2 + 1.5, cap_style="flat") for q in s["bridges"] if len(q["line"]) > 1]
    give["roof"] = [v for v in give["roof"] if any(v.intersects(o) for o in over)]
    give["cross"] = [LineString(c[0]) for c in s["crossings"]]
    pickle.dump(give, open(os.path.join(WORK, "layer_input.pkl"), "wb"))
    from map_shapes import photo_ground
    from scipy.ndimage import uniform_filter
    np.save(os.path.join(WORK, "green.npy"), uniform_filter((photo_ground(g.info, g.terrain)["green"] > 110).astype(np.float32), 3))
    gy, gx = np.gradient(gaussian_filter(np.asarray(g.s, np.float32), 1.5))
    np.save(os.path.join(WORK, "steep.npy"), uniform_filter((np.hypot(gx, gy) > .36).astype(np.float32), 5))
    keys = sorted({(int(x // 16), int(y // 16)) for y, x in np.argwhere(blocks)})
    print(f"  {blocks.sum()} blocks of 16 m, in {len(keys)} squares", flush=True)
    with Pool(4, setup_layers) as pool:
        got = {}
        for k, v, hits in pool.imap_unordered(layers_of, keys, 1):
            got[k] = v
            if len(hits):
                s.setdefault("hits", []).append(hits)
    from bare_spots import find
    spots, kept = find(got, blocks, g.x0, g.y1, BLOCK, photo_ground(g.info, g.terrain)["rgb"],
                       [R.p[m] + R.right[m] * off for m, off in g.cfg.get("grass_spots", [])])
    for q, kind, _ in spots:
        b = q.bounds
        for kx in range(int((b[0] - g.x0) // (16 * BLOCK)), int((b[2] - g.x0) // (16 * BLOCK)) + 1):
            for ky in range(int((g.y1 - b[3]) // (16 * BLOCK)), int((g.y1 - b[1]) // (16 * BLOCK)) + 1):
                if (kx, ky) in got:
                    got[kx, ky].append((kind, [q]))
    print(f"  {len(spots)} bare spots in the grass made grass; left as they are: " + ", ".join(f"{len(v)} {k}" for k, v in kept.items()), flush=True)
    low = [s["kerb_low"]] if len(s["kerb_low"]) else []
    low += s.get("hits", [])
    from build_paint import read
    for kind, _, p in read():
        if kind in "ZB":
            for m, side in ((p[0], -1), (p[2], 1)):
                i = int(np.clip(m, 0, R.n - 1))
                low.append((R.p[i] + R.right[i] * side * R.w[i] / 2)[None])
        elif kind == "P":                                   # pavement that lies on the ribbon goes on level beside it
            side = -1 if _ == "l" else 1
            for m in range(int(p[0, 0]), int(p[-1, 0]), 1):
                if abs(np.interp(m, p[:, 0], p[:, 1])) < R.w[m] / 2 - .25:
                    low.append((R.p[m] + R.right[m] * side * R.w[m] / 2)[None])
    for a, b, side in g.cfg.get("flush_kerbs", []):          # where the road gets narrower quickly a kerb would stand across a wheel's way
        for m in range(a, b):
            low.append((R.p[m] + R.right[m] * (1 if side == "r" else -1) * R.w[m] / 2)[None])
    low = np.concatenate([v for v in low if len(v)])
    pickle.dump(dict(blocks=blocks, edge=grid, layers=got, caps=caps, low=low, high=high), open(os.path.join(WORK, "layers.pkl"), "wb"))
    # The 2 m grid: the ground as the pieces have it, so that both meet.
    print(f"  {len(low)} lowered kerbs", flush=True)
    h = np.array(g.s[::2, ::2], np.float32)
    near = np.zeros(h.shape, bool)
    for x, y in np.unique(np.round(np.column_stack([(R.x - g.x0) / 2, (g.y1 - R.y) / 2])).astype(int), axis=0):
        near[max(y - 12, 0):y + 13, max(x - 12, 0):x + 13] = True
    r, c = np.where(near)
    h[r, c] = g.base(np.column_stack([g.x0 + c * 2.0, g.y1 - r * 2.0]))[0]
    np.save(os.path.join(WORK, "ground_2m.npy"), h)
    off = -20.0
    scale = max(.005, (float(h.max()) - off) / 65000.0)
    np.clip(np.round((h - off) / scale), 0, 65535).astype("<u2").tofile(os.path.join(OUT, "terrain_near.r16"))
    t = json.load(open(os.path.join(OUT, "terrain.json")))
    t["terrain_near"].update({"height_offset": off, "height_scale": scale})
    json.dump(t, open(os.path.join(OUT, "terrain.json"), "w"), indent=1)


def wall_tops():
    """How high the ground stands behind each tunnel's front wall, for whoever builds the wall."""
    f = os.path.join(OUT, "tubes.json")
    tubes = json.load(open(f))
    for q in tubes:
        for m in q["mouths"]:
            way = np.array(m["way"])
            off = np.arange(-m["half"] - m["wide"], m["half"] + m["wide"] + .01, 1.0)
            p = np.array(m["mouth"]) + np.outer(off, (way[1], -way[0]))
            behind = height("cap", p + way * .15)
            front = np.minimum(G.base(p - way * .3)[0], behind)
            m["wall_top"] = np.column_stack([off, behind, front]).tolist()
    json.dump(tubes, open(f, "w"))


def main():
    only = [int(a.split("=")[1]) for a in sys.argv if a.startswith("--at=")]
    if "--keep" not in sys.argv:
        layers()
    setup()
    wall_tops()
    keys = [(x, y) for y in range((ZONE.shape[0] + 3) // 4) for x in range((ZONE.shape[1] + 3) // 4) if ZONE[y * 4:y * 4 + 4, x * 4:x * 4 + 4].any()]
    if only:
        p = G.R.p[only]
        near = {(int((q[0] - G.x0) // TILE) + dx, int((G.y1 - q[1]) // TILE) + dy) for q in p for dx in (-1, 0, 1) for dy in (-1, 0, 1)}
        keys = [k for k in keys if k in near]
    if len(keys) > 30:
        with Pool(4, setup) as pool:
            made = [m for m in pool.imap_unordered(tile, keys, 4) if m]
    else:
        made = [m for m in map(tile, keys) if m]
    if not only:
        from build_extras import extras
        size = BLOCK
        r, c = np.where(ZONE)
        built = shapely.union_all(shapely.box(G.x0 + c * size, G.y1 - (r + 1) * size, G.x0 + (c + 1) * size, G.y1 - r * size))
        more = {}
        for v, n, k, t in extras(G, K, pickle.load(open(os.path.join(WORK, "layers.pkl"), "rb"))["high"], built):
            # Every triangle goes into the square its middle lies in: the game makes ground solid square by square, and only near the car.
            mid = v[t].mean(1)
            where = np.column_stack([(mid[:, 0] - G.x0) // TILE, (G.y1 - mid[:, 1]) // TILE]).astype(int)
            for kx, ky in np.unique(where, axis=0):
                part = t[(where == (kx, ky)).all(1)]
                own, back = np.unique(part, return_inverse=True)
                x0, y1, a, b = G.x0 + kx * TILE, G.y1 - ky * TILE, v[own], n[own]
                more.setdefault((int(kx), int(ky)), []).append((np.column_stack([a[:, 0] - x0, a[:, 2], y1 - a[:, 1]]), np.column_stack([b[:, 0], b[:, 2], -b[:, 1]]), k[own], back.reshape(-1, 3)[:, ::-1]))
        have = {m[0]: j for j, m in enumerate(made)}
        shapely.prepare(G.roof)
        for strip, _, side in G.behind:
            shapely.prepare(strip)
            for (kx, ky), v, *_ in made:
                x, y = v[:, 0] + G.x0 + kx * TILE, G.y1 - ky * TILE - v[:, 2]
                m = np.flatnonzero(shapely.contains_xy(strip, x, y))
                if len(m):
                    s = G.on_road(np.column_stack([x[m], y[m]]))[0]
                    at = np.clip(s.round().astype(int), 0, G.R.n - 1)
                    v[m, 1] = np.minimum(v[m, 1], G.R.z[at] + side * G.R.tilt[at] * G.R.w[at] / 2 - .1)
        for a, b, near, far in G.cfg.get("wall_foot", []):    # a bank that stands out in front of a wall would throw a car up
            for (kx, ky), v, *_ in made:
                s, off, _ = G.on_road(np.column_stack([v[:, 0] + G.x0 + kx * TILE, G.y1 - ky * TILE - v[:, 2]]))
                at = np.clip(s.round().astype(int), 0, G.R.n - 1)
                m = (s >= a) & (s <= b) & (off >= near) & (off <= far)
                v[m, 1] = np.minimum(v[m, 1], (G.R.z[at] + np.sign(off) * G.R.tilt[at] * G.R.w[at] / 2 + .02)[m])
        for (kx, ky), v, n, look, *_ in made:                 # the paving goes on beyond a bridge's edge, the shelter does not
            m = np.flatnonzero((look[:, 0] == K["concrete"]) & (look[:, 1] > 0))
            if len(m):
                look[m, 1] = shapely.contains_xy(G.roof, v[m, 0] + G.x0 + kx * TILE, G.y1 - ky * TILE - v[m, 2])
            for shape, top, thick, paved in G.under:          # walks that go on below a deck are as dry as the banks, and those have a surface of their own
                x, y = v[:, 0] + G.x0 + kx * TILE, G.y1 - ky * TILE - v[:, 2]
                m = np.flatnonzero(shapely.contains_xy(shape, x, y))
                m = m[v[m, 1] < top(np.column_stack([x[m], y[m]])) - thick] if len(m) else m
                look[m, 1] = 1.0
                m = np.flatnonzero((look[:, 0] == K["concrete"]) & shapely.contains_xy(shape.buffer(4.0), x, y))
                if len(m):                                    # slabs lie in rows along the road, courses of stone go by the height above it
                    s, off, i = G.on_road(np.column_stack([x[m], y[m]]))
                    look[m, 0] = K[paved] + np.clip((np.abs(off) - G.R.w[i] / 2 if paved == "tiles" else v[m, 1] - G.R.z[i]) / 10, -.45, .45)
        for key, parts in more.items():
            m = made[have[key]] if key in have else (key, np.zeros((0, 3)), np.zeros((0, 3)), np.zeros((0, 2)), np.zeros((0, 3), int), {})
            at = np.cumsum([len(m[1])] + [len(p[0]) for p in parts])
            new = (key, np.concatenate([m[1]] + [np.round(p[0] * 256) / 256 for p in parts]), np.concatenate([m[2]] + [p[1] for p in parts]), np.concatenate([m[3]] + [p[2] for p in parts]),
                   np.concatenate([m[4]] + [p[3] + a for p, a in zip(parts, at)]), m[5])
            if key in have:
                made[have[key]] = new
            else:
                made.append(new)
    made.sort(key=lambda m: m[0])
    ids, heights = [], []
    for m in made:
        for (bx, by), z in sorted(m[5].items()):
            ids.append((bx, by))
            heights.append(z)
    head = np.array([(m[0][0], m[0][1], len(m[1]), len(m[4])) for m in made], "<i4")
    body = [head.tobytes(), np.concatenate([m[1] for m in made]).astype("<f4").tobytes(), np.concatenate([m[2] for m in made]).astype("<f4").tobytes(),
            np.concatenate([m[3] for m in made]).astype("<f4").tobytes(), np.concatenate([m[4].ravel() for m in made]).astype("<i4").tobytes(),
            np.array(ids, "<i4").tobytes(), np.stack(heights).astype("<f4").tobytes()]
    with open(os.path.join(OUT, "streets.bin"), "wb") as f:
        f.write(b"STRT" + struct.pack("<II", 1, len(made)) + struct.pack("<I", len(ids)))
        for b in body:
            z = zlib.compress(b, 9)
            f.write(struct.pack("<II", len(b), len(z)) + z)
    v, t = sum(len(m[1]) for m in made), sum(len(m[4]) for m in made)
    print(f"  streets.bin: {len(made)} pieces, {v} corners, {t} triangles, {os.path.getsize(os.path.join(OUT, 'streets.bin')) / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
