"""What the tools for the things in the streets know about the city: where the ground is and what it is, where houses,
carriageways and the drive are, and so where something may stand."""
from common import *
import json, pickle, zlib
import numpy as np
import shapely
from shapely import LineString, Point, Polygon, STRtree
from scipy.spatial import cKDTree
from map_shapes import CARS, WORK, Ribbon, number, polygons, way_width

GAME = os.path.abspath(os.path.join(HERE, "..", "..", "..", "data", "tracks", "ljubljana"))
ROAD, PAINT, PATH, SLAB, GRAVEL, LAWN, ROUGH, FIELD, BALLAST, WATER, KERB, CONCRETE, PARK, FOREST, COURT, YELLOW, RED, STEEL, SLEEPER, YARD, MARK = range(21)
DRIVEN = 99                       # on the driven road itself


class Place:
    def __init__(self):
        self.track = json.load(open(os.path.join(GAME, "track.json"), encoding="utf-8"))
        self.info = json.load(open(os.path.join(OUT, "road.json"), encoding="utf-8"))
        self.o = np.array([self.info["origin"]["easting"], self.info["origin"]["northing"]])
        c = json.load(open(os.path.join(GAME, "centerline.json")))
        self.R = Ribbon(c)
        self.tree = cKDTree(self.R.p)
        self.items = pickle.load(open(os.path.join(WORK, "osm_900.pkl"), "rb"))
        for k, i in enumerate(self.items):
            self.items[k] = (i[0], i[1], [(r, g - self.o) for r, g in i[2]] if i[0] == "r" else i[2] - self.o)
        self.shapes = pickle.load(open(os.path.join(WORK, "shapes.pkl"), "rb"))
        self.near = self.raster("terrain_near")
        self.far = self.raster("terrain_far")
        self.read_streets()
        s = pickle.load(open(os.path.join(OUT, "city_shapes.pkl"), "rb"))
        self.houses = [shapely.affinity.translate(p["poly"], -self.o[0], -self.o[1]) for b in s for p in b["parts"]]
        self.houses = [h if h.is_valid else shapely.make_valid(h) for h in self.houses]
        self.house_tree = STRtree(self.houses)
        self.paved = list(self.shapes["full"])
        self.paved_tree = STRtree(self.paved)
        self.ways = [w for w in self.shapes["ways"] if len(w["line"]) > 1 and not w["tunnel"]]
        self.lines = [LineString(w["line"]) for w in self.ways]
        self.line_tree = STRtree(self.lines)
        self.taken = {}
        self.read_lanes()
        at = np.arange(self.R.n)
        self.inside = np.zeros(self.R.n, bool)
        for q in self.track.get("tunnels", []):
            if q["ours"]:
                self.inside[q["from"] - 2:q["to"] + 3] = True
        self.bridge = np.zeros(self.R.n, bool)
        for a, b, *_ in self.info["bridges"]:
            self.bridge[a - 2:b + 3] = True

    def read_lanes(self):
        """Every lane that traffic drives in, as pieces of 5 m with their height: nothing may stand there."""
        self.lanes, self.lane_z = [], []
        f = os.path.join(GAME, "lanes.json")
        if not os.path.exists(f):
            print("  no lanes.json yet: things keep clear of the drive and the mapped streets only")
        else:
            L = json.load(open(f, encoding="utf-8"))
            step = L["step"]
            for k, road in enumerate(L["roads"]):
                line = np.column_stack([road["x"], -np.array(road["z"]), road["y"]]) if k else np.column_stack([self.R.p, self.R.z])
                t = np.gradient(line[:, :2], axis=0)
                t /= np.maximum(np.hypot(*t.T), 1e-6)[:, None]
                each = np.arange(len(line)) * (step if k else 1.0)
                at = lambda m: np.array([np.interp(m, each, line[:, c]) for c in range(3)] + [np.interp(m, each, t[:, c]) for c in range(2)]).T
                for lane in road["lanes"]:
                    m = np.minimum(lane["from"] + np.arange(len(lane["lat"])) * step, lane["to"])
                    q = at(m)
                    p = q[:, :2] + np.column_stack([q[:, 4], -q[:, 3]]) * np.array(lane["lat"])[:, None]
                    for i in range(len(p) - 1):
                        if np.hypot(*(p[i + 1] - p[i])) > .2:
                            self.lanes.append(LineString([p[i], p[i + 1]]).buffer(lane["wide"] / 2, cap_style="flat"))
                            self.lane_z.append((q[i, 2] + q[i + 1, 2]) / 2)
        self.lane_tree = STRtree(self.lanes)

    def in_lane(self, p, r, z=None):
        """Is a circle of r metres in a lane that lies at about its height (not on a bridge over it, or below one)?"""
        q = Point(np.asarray(p, float)[:2])
        near = [k for k in self.lane_tree.query(q.buffer(r + .1)) if self.lanes[k].distance(q) < r]
        if not near:
            return False
        z = float(self.ground(np.asarray(p, float)[None, :2])[0][0]) if z is None else z
        return any(abs(self.lane_z[k] - z) < 3.5 for k in near)

    # --- the ground
    def raster(self, which):
        m = self.track[which]
        h = np.fromfile(os.path.join(GAME, m["file"]), "<u2").reshape(m["rows"], m["cols"])
        return h, m

    def on_raster(self, p, which):
        h, m = which
        x, y = (p[:, 0] - m["x"]) / m["res"], (-p[:, 1] - m["z"]) / m["res"]
        ok = (x >= 0) & (y >= 0) & (x < m["cols"] - 1.001) & (y < m["rows"] - 1.001)
        x, y = np.clip(x, 0, m["cols"] - 1.001), np.clip(y, 0, m["rows"] - 1.001)
        i, j = y.astype(int), x.astype(int)
        f, g = y - i, x - j
        v = lambda a, b: h[i + a, j + b] * m["height_scale"] + m["height_offset"]
        # The squares are split from the north-west to the south-east corner, as the game does it.
        z = np.where(g > f, v(0, 0) + g * (v(0, 1) - v(0, 0)) + f * (v(1, 1) - v(0, 1)), v(0, 0) + f * (v(1, 0) - v(0, 0)) + g * (v(1, 1) - v(1, 0)))
        return z, ok

    def read_streets(self):
        with open(os.path.join(GAME, "streets.bin"), "rb") as f:
            assert f.read(4) == b"STRT"
            _, pieces, _ = np.frombuffer(f.read(12), "<u4")
            parts = []
            for _ in range(5):
                _, size = np.frombuffer(f.read(8), "<u4")
                parts.append(zlib.decompress(f.read(int(size))))
        head = np.frombuffer(parts[0], "<i4").reshape(-1, 4)
        v, n = np.frombuffer(parts[1], "<f4").reshape(-1, 3).astype(float), np.frombuffer(parts[2], "<f4").reshape(-1, 3)
        kind, tri = np.frombuffer(parts[3], "<f4").reshape(-1, 2)[:, 0], np.frombuffer(parts[4], "<i4").reshape(-1, 3)
        m = self.track["terrain_near"]
        self.pieces = {}
        a = b = 0
        for col, row, nv, nt in head:
            t = tri[b:b + nt]
            q = v[a:a + nv] + (m["x"] + col * 64.0, 0, m["z"] + row * 64.0)
            up = n[a:a + nv][t[:, 0], 1] > .3
            t = t[up]
            self.pieces[int(col), int(row)] = (q[t][:, :, [0, 2, 1]] * (1, -1, 1), kind[a:a + nv][t[:, 0]].astype(int))
            a, b = a + nv, b + nt

    def ground(self, p, top=False):
        """Height and surface at places: of what is drawn there. top: of a bridge, if there is one."""
        p = np.atleast_2d(np.asarray(p, float))
        z, ok = self.on_raster(p, self.near)
        if not ok.all():
            z = np.where(ok, z, self.on_raster(p, self.far)[0])
        kind = np.full(len(p), -1)
        m = self.track["terrain_near"]
        cell = np.floor(np.column_stack([p[:, 0] - m["x"], -p[:, 1] - m["z"]]) / 64.0).astype(int)
        for key in np.unique(cell, axis=0):
            made = self.pieces.get((int(key[0]), int(key[1])))
            if made is None:
                continue
            T, K = made
            for i in np.flatnonzero((cell == key).all(1)):
                x, y = p[i]
                c = np.flatnonzero((T[:, :, 0].min(1) <= x + 1e-6) & (T[:, :, 0].max(1) >= x - 1e-6) & (T[:, :, 1].min(1) <= y + 1e-6) & (T[:, :, 1].max(1) >= y - 1e-6))
                best = None
                for k in c:
                    A, B, C = T[k]
                    d = (B[0] - A[0]) * (C[1] - A[1]) - (C[0] - A[0]) * (B[1] - A[1])
                    if abs(d) < 1e-9:
                        continue
                    u = ((x - A[0]) * (C[1] - A[1]) - (C[0] - A[0]) * (y - A[1])) / d
                    w = ((B[0] - A[0]) * (y - A[1]) - (x - A[0]) * (B[1] - A[1])) / d
                    if u < -1e-4 or w < -1e-4 or u + w > 1.0001:
                        continue
                    h = A[2] + u * (B[2] - A[2]) + w * (C[2] - A[2])
                    if best is None or (h > best[0]) == (top or best[0] < z[i] - 1.5):
                        best = (h, K[k])
                if best is not None:
                    z[i], kind[i] = best
        s, off, beyond = self.by_drive(p)
        on = (beyond < 0) & ~self.inside[np.round(s).astype(int)]
        if on.any():
            R = self.R
            zz = np.interp(s[on], np.arange(R.n), R.z) + off[on] * np.interp(s[on], np.arange(R.n), R.tilt)
            z[on] = np.maximum(zz, z[on]) if top else zz
            kind[on] = DRIVEN
        return z, kind

    def by_drive(self, p):
        """Metre along the drive, metres to the right of its middle, metres beyond its edge."""
        R = self.R
        d, i = self.tree.query(p)
        v = p - R.p[i]
        s = np.clip(i + (v * R.t[i]).sum(1), 0, R.n - 1)
        off = (v * R.right[i]).sum(1)
        return s, off, np.maximum(d, np.abs(off)) - R.w[i] / 2

    # --- where something may stand
    def house_near(self, p, r):
        q = Point(p)
        return any(self.houses[k].distance(q) < r for k in self.house_tree.query(q.buffer(r)))

    def free(self, p, r=.3, road=False, houses=True, ground=None):
        """Nothing in the way of something r metres in radius; road: on a carriageway that is not ours."""
        p = np.asarray(p, float)
        s, off, beyond = self.by_drive(p[None])
        if beyond[0] < .35 + r and not self.inside[int(s[0])]:
            return False
        q = Point(p)
        if not road and any(self.paved[k].distance(q) < r + .15 for k in self.paved_tree.query(q.buffer(r + .15))):
            return False
        k = (self.ground(p)[1] if ground is None else ground)[0]
        if k in (WATER, STEEL, SLEEPER, DRIVEN) or not road and k in (ROAD, PAINT, YELLOW, BALLAST):
            return False
        if self.bridge[max(int(s[0]) - 8, 0):int(s[0]) + 9].any() and beyond[0] < 12:      # at the end of a bridge the ground lies in two layers
            q = p + np.array([[0, 0], [.6, 0], [-.6, 0], [0, .6], [0, -.6]])
            if np.ptp(np.r_[self.ground(q)[0], self.ground(q, True)[0]]) > .4:
                return False
        return not self.in_lane(p, r + .25) and not (houses and self.house_near(p, r))

    def settle(self, p, r=.3, reach=4.0, clear=None, road=False, houses=True):
        """The nearest free spot to p, or nothing. clear: metres to keep from other things."""
        p = np.asarray(p, float)
        for far in np.arange(0, reach + .01, .5):
            for a in np.arange(0, 2 * np.pi, .5 / max(far, .5)) if far else (0,):
                q = p + far * np.array([np.cos(a), np.sin(a)])
                if (clear is None or self.alone(q, clear)) and self.free(q, r, road, houses):
                    return q
        return None

    def alone(self, p, r):
        i, j = int(p[0] // 4), int(p[1] // 4)
        n = int(np.ceil((r + 3) / 4))
        return not any(np.hypot(q[0] - p[0], q[1] - p[1]) < r + q[2] for a in range(-n, n + 1) for b in range(-n, n + 1) for q in self.taken.get((i + a, j + b), ()))

    def take(self, p, r):
        self.taken.setdefault((int(p[0] // 4), int(p[1] // 4)), []).append((p[0], p[1], r))

    def nearest_way(self, p, kinds=None, reach=40.0):
        """[way, place on it, the way it goes there, metres to it] of the nearest road, the driven one among them."""
        q = Point(p)
        best = None
        for k in self.line_tree.query(q.buffer(reach)):
            w = self.ways[k]
            if w["inside"] > .6 or kinds and w["kind"] not in kinds:
                continue
            d = self.lines[k].distance(q)
            if best is None or d < best[3]:
                l = self.lines[k]
                s = l.project(q)
                a, b = np.array(l.interpolate(max(s - 1, 0)).coords[0]), np.array(l.interpolate(min(s + 1, l.length)).coords[0])
                best = (w, np.array(l.interpolate(s).coords[0]), (b - a) / max(np.hypot(*(b - a)), 1e-9), d)
        s, off, _ = self.by_drive(np.asarray(p, float)[None])
        i = int(round(s[0]))
        if abs(off[0]) < reach and (best is None or abs(off[0]) < best[3] + 1) and not self.inside[i]:
            best = ({"kind": "drive", "width": float(self.R.w[i]), "name": "", "oneway": True, "bridge": False, "lanes": 2}, self.R.p[i], self.R.t[i], abs(off[0]))
        return best

    def paved_near(self, p, r):
        q = Point(p)
        return any(self.paved[k].distance(q) < r for k in self.paved_tree.query(q.buffer(r)))
