"""The long things in the streets, made where they stand: fences, walls, noise barriers, gantries and boards, the wires
over the railway with their masts, power lines, platforms, and the trains."""
from common import *
import zlib
import numpy as np
import thing_stations
import mapbox_earcut
import shapely
from shapely import LineString, Point, Polygon
from shapely.ops import linemerge
from scipy.spatial import cKDTree
from thing_models import *
from thing_places import *
from map_shapes import polygons

ON_ROADS = (ROAD, PAINT, YELLOW, WATER, STEEL, SLEEPER, BALLAST, DRIVEN)
COAT, METAL, STONE = 0, 1, 7        # what a thing is made of: PAINT, STEEL and CONCRETE of thing_models.py, names that the ground has too
SAG = 1.1                          # as in shaders/wires.gdshader


def unit(v):
    v = np.asarray(v, float)
    return v / max(np.hypot(*v), 1e-9)


class Baked:
    def __init__(self):
        self.items = {False: [], True: []}
        self.wires, self.solid = [], []
        self.wire_kind, self.volts = [], 0

    def model(self, m, p, z, f, face=None, stop=True):
        """A model of its own at one place, as if it were drawn there: f is the way it looks."""
        B = np.array([[-f[1], 0, f[0]], [f[0], 0, f[1]], [0, 1, 0]])
        for clear in (False, True):
            for v, n, c, uv, w in m.parts[clear]:
                name = face if face and w[0] in (FACE, LIT_FACE) else None
                self.items[clear].append([v @ B.T + (p[0], p[1], z), n @ B.T, c, uv, w, name])
        if stop:
            from build_things import box_faces
            for b in m.solid:
                self.solid.append(box_faces(b) @ B.T + (p[0], p[1], z))

    def name_faces(self, where):
        for q in self.items[False] + self.items[True]:
            if q[5]:
                x, y, w, h = where[q[5]]
                q[3] = np.asarray(q[3]) * (w, h) + (x, y)

    def split(self, squares, cell):
        for clear, name in ((False, "mesh"), (True, "clear")):
            for q in self.items[clear]:
                m = q[0].mean(0)
                squares.setdefault(cell(m[0], m[1]), {}).setdefault(name, []).append(q[:5])
        for w in self.wires:
            m = w[0].mean(0)
            squares.setdefault(cell(m[0], m[1]), {}).setdefault("wires", []).append(w)
        for f in self.solid:
            m = f.mean(0)
            squares.setdefault(cell(m[0], m[1]), {}).setdefault("solid", []).append(f)

    # ------------------------------------------------------------ boards over and beside the road
    def gantry(self, P, mid, t, r, road, left, right, boards, width):
        m = Model()
        c = (.55, .58, .58)
        for x in (-left, right):
            z = float(P.ground(mid + r * x)[0][0]) - road
            m.box(x - .16, x + .16, z - .4, 7.5, -.16, .16, c, skip="u")
            m.stop(x - .16, x + .16, z - .3, 4.0, -.16, .16)
        for y in (6.35, 7.35):
            m.box(-left, right, y - .09, y + .09, -.09, .09, c)
        n = int((left + right) / 1.4)
        for k in range(n):
            a, b = -left + (left + right) * k / n, -left + (left + right) * (k + 1) / n
            m.tube((a, 6.35 if k % 2 else 7.35, 0), (b, 7.35 if k % 2 else 6.35, 0), .035, .035, c, COAT, 4)
        self.model(m, mid, road, -t)
        room = width / len(boards) - .3
        for k, (name, w, h) in enumerate(boards):
            f = min(1.0, room / w, 3.4 / h)
            x = -width / 2 + (k + .5) * width / len(boards)
            b = Model()
            plate(b, "rect", w * f, h * f, 0, .14)
            self.model(b, mid + r * x, road + max(6.85, 5.35 + h * f / 2), -t, name)

    def board(self, P, mid, legs, t, r, boards, foot):
        z = max(float(v) for v in P.ground(np.array(legs))[0])
        top = foot + sum(h for *_, h in boards) + .06 * (len(boards) - 1)
        m = Model()
        for q in legs:
            x = float((q - mid) @ r)
            g = float(P.ground(q)[0][0]) - z
            m.tube((x, g - .4, 0), (x, top - .1, 0), .06, .06, ZINC, METAL, 8, cap=True)
            m.stop(x - .06, x + .06, g - .3, 3, -.06, .06)
        self.model(m, mid, z, -t)
        y = top
        for name, w, h in boards:
            b = Model()
            plate(b, "rect", w, h, 0, .075)
            self.model(b, mid, z + y - h / 2, -t, name)
            y -= h + .06

    # ------------------------------------------------------------ low things on the ground
    def stripe(self, P, a, b, wide, colour=(.86, .62, .04), up=.02):
        """A painted line from a to b, laid on the ground."""
        a, b = np.asarray(a, float), np.asarray(b, float)
        k = max(int(np.ceil(np.hypot(*(b - a)) / 2.5)), 1)
        t = unit(b - a)
        r = np.array([t[1], -t[0]]) * wide / 2
        p = a + (b - a) * np.linspace(0, 1, k + 1)[:, None]
        zr, zl = P.ground(p + r)[0] + up, P.ground(p - r)[0] + up
        m = Model()
        for i in range(k):
            m.quad((*(p[i] - r), zl[i]), (*(p[i] + r), zr[i]), (*(p[i + 1] + r), zr[i + 1]), (*(p[i + 1] - r), zl[i + 1]), colour, COAT)
        self.add(m)

    def island(self, P, q, up=.13):
        """A raised island with a yellow edge."""
        q = shapely.geometry.polygon.orient(q)
        c = np.array(q.exterior.coords)[:-1]
        inner = q.buffer(-.14, join_style="mitre")
        z = P.ground(c)[0] + up
        m = Model()
        for i in range(len(c)):
            j = (i + 1) % len(c)
            m.quad((*c[i], z[i] - up - .1), (*c[j], z[j] - up - .1), (*c[j], z[j]), (*c[i], z[i]), (.62, .62, .60), STONE)

        def top(poly, colour, what, lift):
            v = np.array(poly.exterior.coords)[:-1]
            h = P.ground(v)[0] + up + lift
            f = mapbox_earcut.triangulate_float64(v, np.array([len(v)], np.uint32)).reshape(-1, 3)
            for t in f:
                a, b, d = v[t]
                t = t if (b[0] - a[0]) * (d[1] - a[1]) - (b[1] - a[1]) * (d[0] - a[0]) > 0 else t[::-1]
                m.tri([(*v[k], h[k]) for k in t], (0, 0, 1), colour, (0, 0), what)
        top(q, (.86, .62, .04), COAT, 0)
        if inner.geom_type == "Polygon" and not inner.is_empty:
            top(inner, (.66, .66, .64), STONE, .008)
        self.add(m)

    def paving(self, P, at, a, b, near, far, up=.045):
        """An open place laid with pale stone in fields, darker bands between them and a kerb round it: from metre a to b along
        the drive, near to far metres beside it. at(s, off) gives a place."""
        S = np.linspace(a, b, max(int(round((b - a) / 6)), 1) + 1)
        O = np.linspace(near, far, max(int(round((far - near) / 5)), 1) + 1)
        band = .32
        fine = lambda q: np.unique(np.round(np.concatenate([np.append(np.linspace(u + band, v, int(np.ceil((v - u - band) / 1.3)) + 1), u) for u, v in zip(q[:-1], q[1:])] + [[q[-1] + band]]), 3))
        ss, oo = fine(S), fine(O)
        dark = lambda x, q: bool(((x >= q - .01) & (x < q + band - .01)).any())
        p = np.array([[at(s, o) for o in oo] for s in ss])
        z = np.max([P.ground(np.array([[at(s + i, o + j) for o in oo] for s in ss]).reshape(-1, 2))[0] for i in (-.4, 0, .4) for j in (-.4, 0, .4)], axis=0).reshape(p.shape[:2]) + up
        m = Model()
        for i in range(len(ss) - 1):
            for j in range(len(oo) - 1):
                c = (.44, .43, .41) if dark(ss[i], S) or dark(oo[j], O) else (.63, .61, .57) if (np.searchsorted(S, ss[i], "right") + np.searchsorted(O, oo[j], "right")) % 2 else (.59, .575, .54)
                m.quad((*p[i, j + 1], z[i, j + 1]), (*p[i + 1, j + 1], z[i + 1, j + 1]), (*p[i + 1, j], z[i + 1, j]), (*p[i, j], z[i, j]), c, STONE)
        edge = [(i, 0) for i in range(len(ss))] + [(len(ss) - 1, j) for j in range(1, len(oo))] + [(i, len(oo) - 1) for i in range(len(ss) - 2, -1, -1)] + [(0, j) for j in range(len(oo) - 2, 0, -1)]
        for u, v in zip(edge, edge[1:] + edge[:1]):
            m.quad((*p[v], z[v] - .3), (*p[u], z[u] - .3), (*p[u], z[u]), (*p[v], z[v]), (.52, .51, .49), STONE)
        self.add(m)

    def footbridges(self, T):
        """Footbridges near the drive that nothing else draws: a beam, its deck and two railings."""
        P, n = T.P, 0
        for k, t, g in P.items:
            if k != "w" or t.get("highway") not in ("footway", "path", "cycleway") or t.get("bridge") in (None, "no") or P.tree.query(g)[0].min() > 160 or P.tree.query(g)[0].min() < 25:
                continue
            l = LineString(g)
            if l.length < 15:
                continue
            a, b = np.array(l.coords[0]), np.array(l.coords[-1])
            if P.nearest_way((a + b) / 2, CARS, 12) is not None:       # the pavement of a road bridge
                continue
            za, zb = P.ground(np.array([a, b]))[0]
            low = P.ground(np.array([l.interpolate(f, True).coords[0] for f in (.3, .5, .7)]))[0].min()
            if min(za, zb) - low < 1.5:
                continue
            t_ = unit(b - a)
            r = np.array([t_[1], -t_[0]]) * 1.35
            many = max(int(l.length / 3), 4)
            f = np.linspace(0, 1, many + 1)
            p = a + (b - a) * f[:, None]
            z = za + (zb - za) * f + .10 + 4 * f * (1 - f) * .35
            for i in range(many):
                m = Model()
                for s in (1, -1):
                    u, v, zu, zv = (p[i] + r * s, p[i + 1] + r * s, z[i], z[i + 1]) if s > 0 else (p[i + 1] + r * s, p[i] + r * s, z[i + 1], z[i])
                    m.quad((*u, zu - .75), (*v, zv - .75), (*v, zv + .04), (*u, zu + .04), (.62, .61, .58), STONE)
                    q = [(*u, zu + .04), (*v, zv + .04), (*v, zv + 1.1), (*u, zu + 1.1)]
                    d = np.hypot(*(v - u))
                    m.quad(*q, (.20, .24, .26), BARS, ((i * d, 0), (i * d + d, 0), (i * d + d, 1.06), (i * d, 1.06)), clear=True)
                    m.tube((*u, zu + 1.1), (*v, zv + 1.1), .03, .03, (.20, .24, .26), COAT, 5)
                    m.tube((*u, zu), (*u, zu + 1.1), .025, .025, (.20, .24, .26), COAT, 5)
                m.quad((*(p[i] - r), z[i]), (*(p[i] + r), z[i]), (*(p[i + 1] + r), z[i + 1]), (*(p[i + 1] - r), z[i + 1]), (.40, .40, .41), STONE)
                m.quad((*(p[i] + r), z[i] - .75), (*(p[i] - r), z[i] - .75), (*(p[i + 1] - r), z[i + 1] - .75), (*(p[i + 1] + r), z[i + 1] - .75), (.45, .45, .43), STONE)
                self.add(m)
            n += 1
            print(f"  footbridge {t.get('name', '')}: {l.length:.0f} m, {min(za, zb) - low:.1f} m above the water")

    # ------------------------------------------------------------ fences and walls
    def barriers(self, T):
        P = T.P
        count = {}
        for k, t, g in P.items:
            b = t.get("barrier")
            if b == "wall" and t.get("material") == "metal":       # the hoarding of a building site: the track shows what was built
                continue
            if k == "r" or b not in ("fence", "wall", "retaining_wall", "city_wall") or P.tree.query(g)[0].min() > 420 or len(g) < 2:
                continue
            if b == "wall" and t.get("material") == "metal":          # the hoarding of a building site: what was built there stands now
                continue
            if t.get("wall") == "noise_barrier":
                b = "noise barrier"
            for m, off in T.cfg.get("walls_reach", []) if b == "retaining_wall" else []:      # a wall that ends short of a bridge's goes on to it
                q = P.R.p[int(m)] + P.R.right[int(m)] * off
                if np.hypot(*(g[0] - q)) < 6:
                    g = np.vstack([q, g])
                elif np.hypot(*(g[-1] - q)) < 6:
                    g = np.vstack([g, q])
            line = LineString(g)
            step = 4.0 if b == "noise barrier" else 2.5
            s_, off_, _ = P.by_drive(np.array([line.interpolate(f, True).coords[0] for f in (.1, .3, .5, .7, .9)]))
            if any(((s_ >= a) & (s_ <= b_) & (off_ >= near) & (off_ <= far)).sum() >= 3 for a, b_, near, far in T.cfg.get("no_walls", [])):
                continue                                           # another one is set there by hand
            pts = [g[0]]
            for p, q in zip(g[:-1], g[1:]):
                n = max(int(round(np.hypot(*(q - p)) / step)), 1)
                pts += [p + (q - p) * i / n for i in range(1, n + 1)]
            pts = np.array(pts)
            mid = (pts[1:] + pts[:-1]) / 2
            z, kind = P.ground(pts)
            zm, km = P.ground(mid)
            beyond = np.minimum(P.by_drive(mid)[2], np.minimum(P.by_drive(pts[:-1])[2], P.by_drive(pts[1:])[2]))
            ok = (beyond > .5) & ~np.isin(km, ON_ROADS) & ~np.isin(kind[:-1], ON_ROADS) & ~np.isin(kind[1:], ON_ROADS)
            ok &= np.array([not P.house_near(m, .05) for m in mid])
            ok &= np.array([P.alone(m, .1) or b != "fence" for m in mid])
            ok &= np.array([not P.in_lane(m, step / 2 + .1, h) for m, h in zip(mid, zm)])
            code = zlib.crc32(np.round(g[0]).tobytes())
            high = number(t.get("height"), 0)
            if b == "fence":
                sort = t.get("fence_type", t.get("material", ""))
                court = t.get("leisure") == "pitch" or t.get("sport")
                style = "wire" if sort in ("chain_link", "wire") or court or code % 100 < 58 else "bars"
                self.fence(pts, z, ok, style, high or (3.2 if court else 1.25 + (code % 5) * .12), code)
            elif b == "noise barrier":
                self.wall(P, pts, z, ok, max(high, 3.0), .09, (.50, .56, .50) if code % 2 else (.62, .60, .55), "panels")
            elif b == "retaining_wall":
                self.retaining(P, pts, z, ok)
            else:
                grey = .55 + (code % 7) * .025
                self.wall(P, pts, z, ok, high or 1.0 + (code % 6) * .18, .14, (grey, grey * .98, grey * .93), "")
            n = int(ok.sum())
            count[b] = count.get(b, 0) + n * step
        for a, b in T.cfg.get("fences", []):                     # by hand: across a gap between house and wall in which a car gets stuck
            a, b = np.array(a, float), np.array(b, float)
            pts = a + (b - a) * np.linspace(0, 1, max(int(round(np.hypot(*(b - a)) / 2.5)), 1) + 1)[:, None]
            self.fence(pts, P.ground(pts)[0], np.ones(len(pts) - 1, bool), "bars", 1.6, 0)
        for style, high, colour, *way in T.cfg.get("walls_by_hand", []):
            line = LineString([P.R.p[int(m)] + P.R.right[int(m)] * off for m, off in way])
            pts = np.array([line.interpolate(d).coords[0] for d in np.linspace(0, line.length, max(int(round(line.length / 2.5)), 1) + 1)])
            mid = (pts[1:] + pts[:-1]) / 2
            z = P.ground(pts)[0]
            ok = np.array([not P.house_near(m, .05) and P.by_drive(m[None])[2][0] > .3 for m in mid]) & ~np.isin(P.ground(mid)[1], ON_ROADS)
            self.own_wall(P, pts, z, ok, style, high, colour)
            count["by hand"] = count.get("by hand", 0) + int(ok.sum()) * 2.5
        for high, *way in T.cfg.get("wire_fences", []):          # by hand as well: wire on thin dark posts
            pts = [P.R.p[int(m)] + P.R.right[int(m)] * off for m, off in way]
            line = LineString(pts)
            pts = np.array([line.interpolate(d).coords[0] for d in np.linspace(0, line.length, max(int(round(line.length / 2.5)), 1) + 1)])
            mid = (pts[1:] + pts[:-1]) / 2
            ok = np.array([not P.house_near(m, .05) and P.alone(m, .1) and not P.in_lane(m, 1.3) for m in mid]) & ~np.isin(P.ground(mid)[1], ON_ROADS)
            self.fence(pts, P.ground(pts)[0], ok, "wire", high, 2)
            count["by hand"] = count.get("by hand", 0) + int(ok.sum()) * 2.5
        print("  metres:", {k: int(v) for k, v in count.items()})

    def add(self, m, clear=False):
        """A shape already made in map metres (z up)."""
        for c in (False, True):
            for v, n, col, uv, w in m.parts[c]:
                self.items[c].append([v, n, col, uv, w, None])

    def fence(self, pts, z, ok, style, high, code):
        green = ((.10, .22, .15), (.30, .32, .32), (.08, .09, .09))[code % 3]
        for i in np.flatnonzero(ok):
            a, b = pts[i], pts[i + 1]
            m = Model()
            d = np.hypot(*(b - a))
            if d < .2:
                continue
            q = [(*a, z[i] + .06), (*b, z[i + 1] + .06), (*b, z[i + 1] + high), (*a, z[i] + high)]
            m.quad(*q, green, WIRE if style == "wire" else BARS, ((i * 2.5, 0), (i * 2.5 + d, 0), (i * 2.5 + d, high), (i * 2.5, high)), clear=True)
            m.tube((*a, z[i] - .2), (*a, z[i] + high + .04), .028, .028, green, COAT, 5)
            for up in ((high,) if style == "wire" else (.14, high - .06)):
                m.tube((*a, z[i] + up), (*b, z[i + 1] + up), .018, .018, green, COAT, 4)
            if i + 1 == len(ok) or not ok[i + 1]:
                m.tube((*b, z[i + 1] - .2), (*b, z[i + 1] + high + .04), .028, .028, green, COAT, 5)
            self.add(m)
            self.stops(a, b, z[i], z[i + 1], high)

    def stops(self, a, b, za, zb, high):
        p, q, r, s = (*a, za - .3), (*b, zb - .3), (*b, zb + high), (*a, za + high)
        self.solid.append(np.array([p, q, r, p, r, s], float))

    def slab(self, a, b, la, lb, ha, hb, thick, colour, what=STONE, ends=(True, True)):
        """A piece of wall from a to b with its foot and its top at both ends."""
        t = unit(b - a)
        r = np.array([t[1], -t[0]]) * thick
        m = Model()
        c = lambda p, s, h: (*(p + r * s), h)
        d = np.hypot(*(b - a))
        for s in (1, -1):
            p, q, pl, ql, ph, qh = (a, b, la, lb, ha, hb) if s > 0 else (b, a, lb, la, hb, ha)
            m.quad(c(p, s, pl), c(q, s, ql), c(q, s, qh), c(p, s, ph), colour, what, ((0, ph - pl), (d, qh - ql), (d, 0), (0, 0)))
        m.quad(c(a, 1, ha), c(b, 1, hb), c(b, -1, hb), c(a, -1, ha), colour, what)
        if ends[0]:
            m.quad(c(a, -1, la), c(a, 1, la), c(a, 1, ha), c(a, -1, ha), colour, what)
        if ends[1]:
            m.quad(c(b, 1, lb), c(b, -1, lb), c(b, -1, hb), c(b, 1, hb), colour, what)
        self.add(m)

    def own_wall(self, P, pts, z, ok, style, high, colour):
        """Walls and fences that things.json sets by hand: "wall", "boards" (upright boards), "palisade" (a low wall with pales on it), "bars" (a low
        wall with iron bars), "balustrade" (slabs of concrete with gaps), "stone" (rough natural stone), "rail" (a guard rail)."""
        low = {"palisade": .55, "bars": .45}.get(style, high)
        if style in ("wall", "boards", "palisade", "bars"):
            self.wall(P, pts, z, ok, low, .10 if style == "boards" else .14, colour, "")
        for i in np.flatnonzero(ok):
            a, b = pts[i], pts[i + 1]
            t, d = unit(b - a), float(np.hypot(*(b - a)))
            at = lambda x: a + t * x
            h = lambda x: z[i] + (z[i + 1] - z[i]) * x / d
            if style == "boards":                                  # joints between the boards, a rail along the top
                for x in np.arange(.0, d - .02, .5):
                    self.slab(at(x), at(x + .03), h(x), h(x + .03), h(x) + high + .02, h(x + .03) + high + .02, .115, np.array(colour) * .55, COAT, (False, False))
            elif style == "palisade":
                for x in np.arange(.06, d - .06, .16):
                    self.slab(at(x), at(x + .09), h(x) + low, h(x) + low, h(x) + high, h(x) + high, .02, (.74, .74, .70), COAT)
                for up in (low + .15, high - .2):
                    self.slab(a, b, z[i] + up, z[i + 1] + up, z[i] + up + .06, z[i + 1] + up + .06, .035, (.70, .70, .66), COAT, (False, False))
                self.stops(a, b, z[i], z[i + 1], high)
            elif style == "bars":
                m, dark = Model(), (.09, .10, .10)
                q = [(*a, z[i] + low), (*b, z[i + 1] + low), (*b, z[i + 1] + high), (*a, z[i] + high)]
                m.quad(*q, dark, BARS, ((i * 2.5, 0), (i * 2.5 + d, 0), (i * 2.5 + d, high - low), (i * 2.5, high - low)), clear=True)
                m.tube((*a, z[i] + high), (*b, z[i + 1] + high), .02, .02, dark, COAT, 4)
                self.add(m)
                self.slab(a, at(.32), z[i] - .3, h(.32) - .3, z[i] + high + .1, h(.32) + high + .1, .17, colour, STONE)
                self.stops(a, b, z[i], z[i + 1], high)
            elif style == "balustrade":
                half = d / 2
                for k in range(2):
                    u, v = at(k * half + .05), at((k + 1) * half - .05)
                    self.slab(u, v, h(k * half) + .42, h((k + 1) * half) + .42, h(k * half) + high, h((k + 1) * half) + high, .13, colour, STONE)
                    self.slab(at(k * half - .08), at(k * half + .08), h(k * half) - .4, h(k * half) - .4, h(k * half) + high - .06, h(k * half) + high - .06, .10, np.array(colour) * .82, STONE)
                self.slab(a, b, z[i] - .4, z[i + 1] - .4, z[i] + .16, z[i + 1] + .16, .16, np.array(colour) * .85, STONE, (False, False))
                self.slab(a, b, z[i] + .26, z[i + 1] + .26, z[i] + .34, z[i + 1] + .34, .06, np.array(colour) * .7, STONE, (False, False))
                self.stops(a, b, z[i], z[i + 1], high)
            elif style == "stone":                                 # stones of all sizes in three rows, none quite like the next
                self.slab(a, b, z[i] - .4, z[i + 1] - .4, z[i] + high - .05, z[i + 1] + high - .05, .19, np.array(colour) * .62, STONE)
                rows = np.array([0, .36, .70, 1.0]) * high
                for r in range(3):
                    x = 0.0
                    k = 0
                    while x < d - .05:
                        f = (zlib.crc32(np.array([i, r, k, int(a[0])], np.int64).tobytes()) % 1000) / 1000
                        e = min(x + .35 + .55 * f, d)
                        if d - e < .25:
                            e = d
                        self.slab(at(x + .02), at(e - .02), h(x) + rows[r] + .02, h(e) + rows[r] + .02, h(x) + rows[r + 1] - .02, h(e) + rows[r + 1] - .02, .21 + .03 * f,
                                  np.array(colour) * (.8 + .4 * ((f * 7) % 1)), STONE)
                        x, k = e, k + 1
                self.stops(a, b, z[i], z[i + 1], high)
            elif style == "rail":
                self.slab(a, b, z[i] + .45, z[i + 1] + .45, z[i] + .75, z[i + 1] + .75, .04, colour, COAT)
                self.slab(a, at(.10), z[i] - .4, z[i] - .4, z[i] + .72, z[i] + .72, .07, np.array(colour) * .85, COAT)
                self.stops(a, b, z[i], z[i + 1], .8)

    def wall(self, P, pts, z, ok, high, thick, colour, style):
        for i in np.flatnonzero(ok):
            a, b = pts[i], pts[i + 1]
            if np.hypot(*(b - a)) < .15:
                continue
            ends = (i == 0 or not ok[i - 1], i + 1 == len(ok) or not ok[i + 1])
            if style == "panels":
                top = max(z[i], z[i + 1]) + high
                self.slab(a, b, z[i] - .4, z[i + 1] - .4, top, top, thick, colour, STONE, (True, True))
                m = Model()
                for q, h in ((a, z[i]),) + (((b, z[i + 1]),) if ends[1] else ()):
                    m.tube((*q, h - .3), (*q, top + .12), .13, .13, (.42, .44, .44), COAT, 6, cap=True)
                self.add(m)
            else:
                self.slab(a, b, z[i] - .4, z[i + 1] - .4, z[i] + high, z[i + 1] + high, thick, colour, STONE, ends)
            self.stops(a, b, z[i], z[i + 1], high)

    def retaining(self, P, pts, z, ok):
        n = np.gradient(pts, axis=0)
        n = np.column_stack([n[:, 1], -n[:, 0]]) / np.maximum(np.hypot(*n.T), 1e-6)[:, None]
        u, v = P.ground(pts + n * 1.3)[0], P.ground(pts - n * 1.3)[0]
        low, top = np.minimum(np.minimum(u, v), z), np.maximum(np.maximum(u, v), z)
        # Its top runs evenly: what lies behind it rises and falls with every point of the scan.
        reach = np.pad(top, 2, mode="edge")
        top = np.max([reach[k:k + len(top)] for k in range(5)], axis=0)
        top = np.convolve(np.pad(top, 3, mode="edge"), np.array([1, 2, 3, 4, 3, 2, 1]) / 16, mode="valid") + .15
        for i in np.flatnonzero(ok):
            if np.hypot(*(pts[i + 1] - pts[i])) < .15 or max(top[i] - low[i], top[i + 1] - low[i + 1]) > 7:
                continue
            ends = (i == 0 or not ok[i - 1], i + 1 == len(ok) or not ok[i + 1])
            self.slab(pts[i], pts[i + 1], low[i] - .4, low[i + 1] - .4, top[i], top[i + 1], .16, (.40, .39, .37), STONE, ends)
            self.solid.append(np.array([(*pts[i], low[i] - .3), (*pts[i + 1], low[i + 1] - .3), (*pts[i + 1], top[i + 1]), (*pts[i], low[i] - .3), (*pts[i + 1], top[i + 1]), (*pts[i], top[i])]))

    # ------------------------------------------------------------ wires
    def wire(self, a, b, sag, thick=.012, swings=True, pieces=8):
        """One wire from a to b (x, y, height): four flat strips would be finer than a dot, two crossed ones do."""
        a, b = np.array(a, float), np.array(b, float)
        t = np.linspace(0, 1, pieces + 1)
        hang = 4 * t * (1 - t)
        p = a + (b - a) * t[:, None]
        p[:, 2] -= hang * sag
        d = unit((b - a)[:2])
        across = np.array([-d[1], d[0], 0])
        v, uv = [], []
        for o in (across * thick, np.array([0, 0, 1.0]) * thick):
            for i in range(pieces):
                v += [p[i] - o, p[i + 1] - o, p[i + 1] + o, p[i] - o, p[i + 1] + o, p[i] + o]
                h = (hang[i], hang[i + 1], hang[i + 1], hang[i], hang[i + 1], hang[i])
                uv += [(q * sag / SAG if swings else 0, 0) for q in h]
        v = np.array(v)
        c = np.tile((d[0] * .5 + .5, -d[1] * .5 + .5, float(zlib.crc32(np.round(a, 1).tobytes()) % 97) / 97, 1), (len(v), 1))
        self.wires.append((v, c, np.array(uv)))
        self.wire_kind.append(self.volts)

    def tell_wires(self, P, path):
        """Every wire as points 1.2 m apart (x, y, height) and what it is, for the trees: 0 over a railway, 1 low voltage, 2 high voltage."""
        out = []
        for (v, *_), what in zip(self.wires, self.wire_kind):
            a, b = v[0::6], v[1::6]
            a, b = a[:len(a) // 2], b[:len(b) // 2]                  # the first of the two crossed strips
            for p, q in zip(a, b):
                n = max(int(np.ceil(np.linalg.norm(q - p) / 1.2)), 1)
                out.append(np.column_stack([p + (q - p) * ((np.arange(n) + .5) / n)[:, None], np.full(n, what)]))
        out = np.concatenate(out)
        towers = [(t, g) for k, t, g in P.items if k == "n" and t.get("power") == "tower"]
        np.savez_compressed(path, wires=out.astype(np.float32), towers=np.array([g[0] for _, g in towers], float).reshape(-1, 2))
        print(f"  street_wires.npz: {len(self.wires)} wires, {len(out)} points, {len(towers)} towers")

    def power(self, T):
        P = T.P
        for t, g, model, tops, sag in [(t, g, *(("pylon", PYLON_WIRES, 5.0) if t["power"] == "line" else ("power_pole", POLE_WIRES, .9))) for k, t, g in P.items if k == "w" and t.get("power") in ("line", "minor_line")]:
            near = P.tree.query(g)[0] < 2600
            if number(t.get("voltage"), 0) > 200000 or near.sum() < 2:
                continue
            i0, i1 = np.flatnonzero(near)[[0, -1]]
            q = g[i0:i1 + 1]
            z = P.ground(q)[0]
            turn = np.gradient(q, axis=0)
            if all(np.hypot(*(b[:2] - a[:2])) < 170 for a, b in zip(q[:-1], q[1:])) and model == "pylon" and len(q) < 3:
                continue                                           # inside a substation
            n = 0
            self.volts = 2 if model == "pylon" else 1
            for i, p in enumerate(q):
                f = unit(turn[i])
                if model == "power_pole" and not P.free(p, .2):
                    s = P.settle(p, .2, 3.0)
                    p = q[i] = p if s is None else s
                if model == "power_pole" and P.in_lane(p, .4, float(z[i])):
                    s = P.settle(p, .2, 8.0)
                    p = q[i] = p if s is None else s
                if P.by_drive(p[None])[2][0] < 1:
                    p = q[i] = p + unit(p - P.R.p[P.tree.query(p)[1]]) * 4
                T.put(model, p, f, high=float(z[i]), keep=2.5 if model == "pylon" else .5)
                n += 1
            for i in range(len(q) - 1):
                f0, f1 = unit(turn[i]), unit(turn[i + 1])
                a0, a1 = np.array([-f0[1], f0[0]]), np.array([-f1[1], f1[0]])
                for x, y in tops:
                    self.wire((*(q[i] + a0 * x), z[i] + y), (*(q[i + 1] + a1 * x), z[i + 1] + y), sag if y < 26 else sag * .7, .022 if model == "pylon" else .012, True, 12)
            print(f"  {model}s: {n}, {t.get('voltage', 'low voltage')}")

        for way in T.cfg.get("one_wire", []):                      # by hand: old wooden posts with a single wire; a height: held by a house there
            self.volts, ends = 1, []
            for m, off, *high in way:
                i = int(m)
                p = P.R.p[i] + P.R.t[i] * (m - i) + P.R.right[i] * off
                z = float(P.ground(p[None])[0][0])
                if not high:
                    T.put("pole_plain", p, P.R.t[i], high=z, keep=.5)
                ends.append((*p, z + (high[0] if high else thing_stations.POLE_TOP)))
            for a, b in zip(ends[:-1], ends[1:]):
                self.wire(a, b, .7, .02, True, 12)

    # ------------------------------------------------------------ the railway
    def railway(self, T):
        P = T.P
        rails = [(t, g) for k, t, g in P.items if k == "w" and t.get("railway") == "rail" and len(g) > 1 and t.get("tunnel") in (None, "no")]
        all_lines = [LineString(g) for _, g in rails]
        tree = shapely.STRtree(all_lines)
        wired = [LineString(g) for t, g in rails if t.get("electrified") == "contact_line" and t.get("service") != "crossover"]
        merged = linemerge(shapely.unary_union(wired)) if wired else None
        merged = [l for l in (merged.geoms if hasattr(merged, "geoms") else [merged]) if l.length > 45]
        masts = np.array([g[0] for k, t, g in P.items if k == "n" and t.get("power") == "catenary_mast"])
        mast_tree = cKDTree(masts)
        stood = {}                                                 # place of a mast that stands -> height
        arms = spans = missing = 0

        def stands(p, f, q):
            """Puts a mast at p for the track at q, and gives its height; not on the slope of a bank far below the track."""
            key = tuple(np.round(p, 1))
            if key in stood:
                return stood[key]
            z, kind = P.ground(p)
            above = P.ground(p, top=True)[0]
            if z[0] < above[0] < z[0] + 1:                          # at the foot of a bridge's end: on it, not inside it
                z = above
            if P.by_drive(p[None])[2][0] < 1.2 or kind[0] in (ROAD, PAINT, WATER, DRIVEN) or P.house_near(p, .3) or P.paved_near(p, .5) or P.in_lane(p, .5, float(z[0])):
                return None
            on = np.array([q + np.array([f[1], -f[0]]) * v for v in (-3, 0, 3)])      # the bridge as drawn has gaps
            if P.ground(on, top=True)[0].max() - float(z[0]) > 1.2:
                return None
            for q in stood:
                if np.hypot(q[0] - p[0], q[1] - p[1]) < 3:
                    return None
            T.put("rail_mast", p, f, high=float(z[0]), keep=.6)
            stood[key] = float(z[0])
            return stood[key]
        for l in sorted(merged, key=lambda l: -l.length):
            at, last = 1.0, None
            while at < l.length:
                found = None
                p = np.array(l.interpolate(at).coords[0])
                t = unit(np.array(l.interpolate(min(at + 1, l.length)).coords[0]) - np.array(l.interpolate(max(at - 1, 0)).coords[0]))
                r = np.array([t[1], -t[0]])
                for i in mast_tree.query_ball_point(p, 24):       # one from the map first
                    s = l.project(Point(masts[i]))
                    d = l.distance(Point(masts[i]))
                    if 1.7 < d < 7.5 and abs(s - at) < 22 and (last is None or s > last[0] + 25):
                        q = np.array(l.interpolate(s).coords[0])
                        if found is None or abs(s - at) < abs(found[0] - at):
                            h = stands(masts[i], unit(q - masts[i]), q)
                            if h is not None:
                                found = (s, q, masts[i], h)
                if found is None:
                    for ds in (0, -6, 6, -12, 12, -18):
                        s = np.clip(at + ds, .5, l.length - .5)
                        if last is not None and s < last[0] + 20:
                            continue
                        q = np.array(l.interpolate(s).coords[0])
                        for out in (3.0, -3.0, 3.6, -3.6, 4.4, -4.4, 5.4, -5.4, 6.5, -6.5):
                            m = q + r * out
                            if min((all_lines[k].distance(Point(m)) for k in tree.query(Point(m).buffer(3))), default=9) < 2.1:
                                continue
                            near = [np.array(k) for k in stood if np.hypot(k[0] - m[0], k[1] - m[1]) < 4]
                            m = near[0] if near else m
                            if 1.8 < np.hypot(*(m - q)) < 8:
                                h = stands(m, unit(q - m), q)
                                if h is not None:
                                    found = (s, q, m, h)
                                    break
                        if found:
                            break
                if found is None:
                    missing += 1
                    at += 12
                    if last is not None and at - last[0] > 85:
                        last = None
                    continue
                s, q, m, h = found
                z = float(P.ground(q, top=True)[0][0])
                if abs(z - h) > 3:
                    z = h
                reach = np.hypot(*(q - m))
                T.put_list.append(("rail_arm", float(m[0]), float(m[1]), z, unit(q - m), (0, 0, 0, 0), (1, 1, float(reach))))
                arms += 1
                if last is not None and s - last[0] < 86:
                    a, b = (*last[1], last[2]), (*q, z)
                    self.wire((a[0], a[1], a[2] + 5.52), (b[0], b[1], b[2] + 5.52), .04, .009, False, 1)
                    self.wire((a[0], a[1], a[2] + 6.9), (b[0], b[1], b[2] + 6.9), .75, .009, False, 8)
                    n = max(int((s - last[0]) // 9), 1)
                    for k in range(1, n):
                        u = k / n
                        w = np.array(a) * (1 - u) + np.array(b) * u
                        low, up = 5.52 - .04 * 4 * u * (1 - u), 6.9 - .75 * 4 * u * (1 - u)
                        self.wire((*(w[:2] - t * .001), w[2] + up), (*(w[:2] + t * .001), w[2] + low), 0, .006, False, 1)
                    spans += 1
                last = (s, q, z)
                at = s + 52
        print(f"  railway: {len(stood)} masts, {arms} arms, {spans} spans of wire, {missing} places without room for a mast")
        for k, t, g in P.items:
            if k == "n" and t.get("railway") in ("buffer_stop", "signal") and P.tree.query(g[0])[0] < 700:
                i = tree.nearest(Point(g[0]))
                l = all_lines[i]
                if l.distance(Point(g[0])) > 4:
                    continue
                s = l.project(Point(g[0]))
                q = np.array(l.interpolate(s).coords[0])
                d = unit(np.array(l.interpolate(min(s + 1, l.length)).coords[0]) - np.array(l.interpolate(max(s - 1, 0)).coords[0]))
                if P.by_drive(q[None])[2][0] < 2:
                    continue
                if t["railway"] == "buffer_stop":
                    T.put("buffer_stop", q, d if s < l.length / 2 else -d, keep=1.2)
                else:
                    p = q + np.array([d[1], -d[0]]) * 2.4
                    if P.free(p, .2):
                        T.put("rail_signal", p, -d, keep=.4)
        self.platforms(T, all_lines, tree)
        self.trains(T, rails, all_lines, tree)

    def platforms(self, T, lines, tree):
        P, n = T.P, 0
        self.plat = []
        for k, t, g in P.items:
            if t.get("railway") != "platform" or k == "n":
                continue
            for a in polygons(k, g, np.zeros(2)) or ([LineString(g).buffer(1.6, cap_style="flat")] if k == "w" else []):
                near = [lines[i] for i in tree.query(a.buffer(3))]
                if near:
                    a = a.difference(shapely.union_all(near).buffer(1.62))
                a = a.difference(P.R.polygon(0, P.R.n - 1, 1.0)) if P.tree.query(np.array(a.exterior.coords) if a.geom_type == "Polygon" else np.zeros((1, 2)))[0].min() < 14 else a
                for q in shapely.get_parts(a):
                    if q.geom_type != "Polygon" or q.area < 12:
                        continue
                    q = shapely.simplify(q, .08)
                    self.plat.append(q)
                    n += 1
                    ring = np.array(shapely.geometry.polygon.orient(q).exterior.coords)
                    z = np.sort(P.ground(ring)[0])
                    top = float(z[len(z) // 2]) + .55
                    m = Model()
                    rings = [np.array(r.coords)[:-1] for r in (q.exterior, *q.interiors)]
                    flat = np.concatenate(rings)
                    for f in mapbox_earcut.triangulate_float64(flat, np.cumsum([len(r) for r in rings]).astype(np.uint32)).reshape(-1, 3):
                        c = flat[f]
                        if (c[1, 0] - c[0, 0]) * (c[2, 1] - c[0, 1]) - (c[2, 0] - c[0, 0]) * (c[1, 1] - c[0, 1]) < 0:
                            c = c[::-1]
                        v = np.column_stack([c, np.full(3, top)])
                        m.tri(v, (0, 0, 1), (.60, .59, .56), c * .5, STONE)
                        self.solid.append(v)
                    for a_, b_ in zip(ring[:-1], ring[1:]):
                        m.quad((*a_, top - 1.3), (*b_, top - 1.3), (*b_, top), (*a_, top), (.52, .51, .49), STONE)
                        self.solid.append(np.array([(*a_, top - 1.3), (*b_, top - 1.3), (*b_, top), (*a_, top - 1.3), (*b_, top), (*a_, top)]))
                    self.add(m)
        print(f"  platforms: {n}")

    def trains(self, T, rails, lines, tree):
        P, cfg, dice = T.P, T.cfg["trains"], T.dice
        middle = P.R.p[cfg["from"]:cfg["to"]]
        reach = cKDTree(middle)
        roads = shapely.union_all([l for w, l in zip(P.ways, P.lines) if P.tree.query(np.array(l.coords[0]))[0] < 900])
        stand, n = [], {}
        sets = [["railcar_end", "railcar_mid", "railcar_end*"], ["railcar_end", "railcar_mid", "railcar_mid", "railcar_end*"], ["engine", "coach", "coach", "coach", "coach"],
                ["engine", "wagon_box", "wagon_box", "wagon_tank", "wagon_flat", "wagon_box"], ["wagon_box", "wagon_box", "wagon_flat"], ["coach", "coach", "coach"], ["wagon_flat", "wagon_tank", "wagon_tank", "wagon_tank"]]
        long = {"railcar_end": 21.0, "railcar_mid": 18.0, "coach": 24.6, "engine": 17.5, "wagon_box": 14.0, "wagon_tank": 14.0, "wagon_flat": 18.0}
        colours = ((.55, .16, .10), (.12, .26, .45), (.16, .34, .22), (.72, .45, .08), (.45, .46, .47))
        order = sorted(range(len(rails)), key=lambda i: reach.query(rails[i][1])[0].min())
        for i in order:
            t, g = rails[i]
            l = lines[i]
            if reach.query(g)[0].min() > cfg["reach"] or l.length < 45 or t.get("service") in ("crossover", "spur") or t.get("bridge") == "yes" or dice.random() > cfg["share"] + .1:
                continue
            beside = any(q.distance(l) < 3 for q in self.plat)
            pick = sets[dice.integers(0, 3)] if beside else sets[dice.integers(0, len(sets))]
            pick = [p for p in pick]
            while pick and sum(long[p.strip("*")] + 1.0 for p in pick) > l.length - 8:
                pick.pop()
            if not pick or pick == ["railcar_end"]:
                continue
            whole = sum(long[p.strip("*")] + 1.0 for p in pick)
            s = 4 + dice.random() * (l.length - 8 - whole)
            cars = []
            for p in pick:
                name = p.strip("*")
                a, b = (np.array(l.interpolate(s + x).coords[0]) for x in (3.2, long[name] - 3.2))
                mid, d = (a + b) / 2, unit(b - a)
                body = LineString([mid - d * long[name] / 2, mid + d * long[name] / 2])
                box = body.buffer(1.5, cap_style="flat")
                near = [q for q in tree.query(body.buffer(2.6)) if q != i and lines[q].distance(body) < 2.6 and not lines[q].touches(l)]
                if (near or any(box.buffer(.4).intersects(o) for o in stand) or any(P.houses[k].intersects(box) for k in P.house_tree.query(box)) or body.distance(roads) < 5
                        or P.by_drive(np.array([mid - d * 9, mid, mid + d * 9]))[2].min() < 6 or any(q.intersects(box) for q in self.plat)
                        or np.ptp(P.ground(np.array([a, mid, b]))[0]) > .5):
                    cars = []
                    if near:
                        break
                    s += long[name] + 1
                    continue
                # the front of a railcar is at its +z end, and the last one looks back
                cars.append((name, mid, d if p.endswith("*") else -d, float(P.ground(np.array([a, b]))[0].mean()), box))
                s += long[name] + 1.0
            for name, mid, d, z, box in cars:
                T.put(name, mid, d, (*colours[dice.integers(len(colours))], 0), high=z, keep=1.6)
                for x in np.arange(-long[name] / 2, long[name] / 2, 3):
                    P.take(mid + d * x, 1.5)
                stand.append(box)
                n[name] = n.get(name, 0) + 1
        print("  standing on the rails:", n)
