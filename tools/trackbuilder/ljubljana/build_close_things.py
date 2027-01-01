"""The small things on the pavements of every street of the drive (the track's "close_look" block):
café tables, chairs and parasols, planters, boards, crates, bins, benches, bikes, bollards, poster columns and weeds.

    python -X utf8 tools/trackbuilder/ljubljana/build_close_things.py [--map folder]     (after build_things, green_trees)

Writes data/tracks/ljubljana/close_edges.png, which says for each metre whether the driven road ends at its left and at its
right edge or goes on as another lane, and close_things.bin, laid out as things.bin, which scripts/track/street_things.gd adds to that.
It reads the finished track only (streets.bin, city.bin, street_places.json, street_use.json, green_trees.npz), so it can run at any time
without changing anything else. What nobody would put somewhere is not put there: see thing_rules.py, which writes street_use.json.
Everything keeps off the cycle paths, the lanes, the crossings and what already stands there."""
import json, os, struct, sys, zlib
import numpy as np
import shapely
from PIL import Image, ImageDraw
import thing_models as M
from thing_models import Model, PAINT, STEEL, RUBBER, FACE, WOOD, CONCRETE, GRIP, DARK, WHITE, ZINC, GREY

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
GAME = os.path.join(ROOT, "data", "tracks", "ljubljana")
DRAFT = os.environ.get("LJ_OUT", os.path.join(ROOT, "data_raw", "ljubljana", "draft"))
S = 8.0                                             # pixels a metre of the map of surfaces
ROAD, PATH, SLAB, LAWN, KERB, RED, YARD, NONE = 0, 2, 3, 5, 10, 16, 19, 255
CHUNK = 88.0
TOWN = (6040, 15740)                                # metres along the drive: before it there are no pavements
NOT_HERE = ((-4686.5, -5674.5, 8.0),                # steps of a house, which the ground does not have
            (-3695.5, -5573.5, 3.0),                # under a house that stands on posts
            (-2556.9, -6579.2, 1.0))                # a step in the ground at the foot of a wall
PART = 500                                          # metres worked on at a time
rnd = np.random.default_rng(1130)


# ---------------------------------------------------------------- shapes
def cafe_table():
    m = Model()
    m.tube((0, .0, 0), (0, .03, 0), .22, .20, DARK, PAINT, 10, cap=True)
    m.tube((0, .03, 0), (0, .71, 0), .025, .025, ZINC, STEEL, 6)
    m.tube((0, .71, 0), (0, .735, 0), .36, .36, WHITE, GRIP, 14, cap=True)
    m.disc((0, .71, 0), (0, -1, 0), .36, DARK, PAINT, 14)
    m.tube((.1, .735, .08), (.1, .80, .08), .035, .035, WHITE, PAINT, 6, cap=True)
    return m


def cafe_chair():
    m = Model()
    for x in (-.19, .19):
        m.tube((x, 0, .19), (x, .45, .17), .012, .012, ZINC, STEEL, 4)
        m.tube((x, 0, -.22), (x, .84, -.20), .012, .012, ZINC, STEEL, 4)
    m.box(-.21, .21, .44, .465, -.20, .20, WHITE, GRIP)
    for y in (.60, .72, .81):
        m.box(-.20, .20, y - .035, y + .035, -.215, -.195, WHITE, GRIP)
    return m


def parasol():
    m = Model()
    m.box(-.28, .28, 0, .07, -.28, .28, (.5, .5, .48), CONCRETE)
    m.tube((0, .07, 0), (0, 2.62, 0), .024, .024, (.70, .62, .50), PAINT, 6)
    n, R = 8, 1.45
    ring = [np.array([R * np.cos(a), 2.14, R * np.sin(a)]) for a in (np.arange(n) + .5) * 2 * np.pi / n]
    top = np.array([0, 2.60, 0])
    for k in range(n):
        a, b = ring[k], ring[(k + 1) % n]
        w = np.cross(b - top, a - top)
        w /= np.linalg.norm(w)
        w *= np.sign(w[1])
        for v, side in (((top, b, a), 1), ((top, a, b), -1)):
            v = np.array(v)
            f = np.cross(v[1] - v[0], v[2] - v[0])
            m.tri(v, w * side, np.array(WHITE) * (1 if side > 0 else .62), 0, GRIP)
            assert f @ (w * side) > 0
        lo = np.array([0, .16, 0])
        out = (a + b) / 2 * (1, 0, 1)
        out /= np.linalg.norm(out)
        q = (b - lo, a - lo, a, b)
        if np.cross(q[1] - q[0], q[2] - q[0]) @ out < 0:
            q = (a - lo, b - lo, b, a)
        m.quad(*q, np.array(WHITE) * .92, GRIP)
        m.quad(q[1], q[0], q[3], q[2], np.array(WHITE) * .6, GRIP)
    return m


def leaves(m, at, size, count, seed, colours, long=.08):
    """A clump of small leaves."""
    r = np.random.default_rng(seed)
    at, size = np.array(at), np.array(size)
    for _ in range(count):
        d = r.normal(size=3)
        d /= np.linalg.norm(d)
        d[1] = abs(d[1]) * .9 - .15
        p = at + d * size * r.uniform(.72, 1.0)
        n = d + r.normal(size=3) * .45
        n /= np.linalg.norm(n)
        a = np.cross(n, r.normal(size=3))
        a /= np.linalg.norm(a)
        b = np.cross(n, a)
        l = long * r.uniform(.7, 1.3)
        c = np.array(colours[r.integers(len(colours))]) * r.uniform(.75, 1.15) * (.62 + .38 * (d[1] + .15))
        v = np.array([p - a * l, p - b * l * .55, p + a * l, p + b * l * .55])
        shade = n * .4 + d
        shade /= np.linalg.norm(shade)
        for i in ((0, 1, 2), (0, 2, 3)):
            q = v[list(i)]
            m.tri(q, shade, c, 0, RUBBER)
            m.tri(q[::-1], shade, c * .8, 0, RUBBER)


GREENS = [(.20, .33, .12), (.26, .40, .15), (.16, .28, .12), (.32, .43, .18)]


def planter():
    m = Model()
    m.box(-.55, .55, 0, .48, -.24, .24, (.62, .61, .58), CONCRETE, skip="ut")
    m.box(-.59, .59, .44, .52, -.28, .28, (.66, .65, .62), CONCRETE)
    m.quad((-.52, .523, .21), (.52, .523, .21), (.52, .523, -.21), (-.52, .523, -.21), (.12, .09, .06), RUBBER)
    for k, x in enumerate((-.34, .02, .36)):
        leaves(m, (x, .62, 0), (.25, .34, .23), 120, k, GREENS)
    return m


def pot():
    m = Model()
    m.tube((0, 0, 0), (0, .42, 0), .17, .24, WHITE, GRIP, 12)
    m.disc((0, .40, 0), (0, 1, 0), .23, (.12, .09, .06), RUBBER, 12)
    m.tube((0, .4, 0), (0, .85, 0), .018, .014, (.30, .22, .14), WOOD, 5)
    leaves(m, (0, .98, 0), (.29, .33, .29), 130, 9, GREENS[:3], .07)
    return m


def a_board():
    m = Model()
    lean = .20
    for s in (1, -1):
        p = [np.array(q, float) * (1, 1, s) for q in ((-.32, .03, lean), (.32, .03, lean), (.32, 1.02, .02), (-.32, 1.02, .02))]
        if s < 0:
            p = [p[1], p[0], p[3], p[2]]
        m.quad(*p, (.16, .11, .08), WOOD)
        m.quad(p[1], p[0], p[3], p[2], (.16, .11, .08), WOOD)
        mid = sum(p) / 4
        n = np.cross(p[1] - p[0], p[2] - p[0])
        n /= np.linalg.norm(n)
        m.quad(*[mid + (q - mid) * (.87, .90, .90) + n * .006 for q in p], WHITE, FACE)
    return m


def crates():
    m = Model()
    r = np.random.default_rng(4)
    for x, y, z, t in ((0, 0, 0, .05), (.02, .27, -.01, -.06), (.62, 0, .03, .12)):
        c = Model()
        for h in (.05, .13, .21):
            c.box(-.27, .27, h - .032, h + .032, .17, .185, (.66, .52, .34), WOOD)
            c.box(-.27, .27, h - .032, h + .032, -.185, -.17, (.66, .52, .34), WOOD)
            c.box(-.28, -.265, h - .032, h + .032, -.185, .185, (.66, .52, .34), WOOD)
            c.box(.265, .28, h - .032, h + .032, -.185, .185, (.66, .52, .34), WOOD)
        c.quad((-.26, .15, .17), (.26, .15, .17), (.26, .15, -.17), (-.26, .15, -.17), (.10, .08, .06), RUBBER)
        what = ((.75, .16, .08), (.85, .50, .10), (.35, .50, .14))[r.integers(3)]
        if y > 0 or x > .5:
            for i in range(5):
                for j in range(3):
                    o = np.array([-.20 + i * .10, .17, -.11 + j * .11]) + r.uniform(-.01, .01, 3)
                    c.tube(o, o + (0, .045, 0), .045, .03, np.array(what) * r.uniform(.8, 1.1), PAINT, 6, cap=True)
        m.add(c, (x, y, z), t)
    return m


def wheelie():
    m = Model()
    m.quad((-.26, .06, .24), (.26, .06, .24), (.29, .98, .33), (-.29, .98, .33), WHITE, GRIP)
    m.quad((.26, .06, -.28), (-.26, .06, -.28), (-.29, .98, -.33), (.29, .98, -.33), WHITE, GRIP)
    m.quad((.26, .06, .24), (.26, .06, -.28), (.29, .98, -.33), (.29, .98, .33), WHITE, GRIP)
    m.quad((-.26, .06, -.28), (-.26, .06, .24), (-.29, .98, .33), (-.29, .98, -.33), WHITE, GRIP)
    m.box(-.31, .31, .98, 1.04, -.37, .37, (.75, .75, .74), GRIP)
    for x in (-.27, .27):
        m.tube((x - .03, .1, -.27), (x + .03, .1, -.27), .10, .10, DARK, RUBBER, 10)
        m.disc((x + np.sign(x) * .03, .1, -.27), (np.sign(x), 0, 0), .10, DARK, RUBBER, 10)
    return m


def weed(seed, wide, high, count):
    """A tuft in a joint of the paving."""
    m = Model()
    r = np.random.default_rng(seed)
    for _ in range(count):
        a = r.uniform(0, 2 * np.pi)
        foot = np.array([np.cos(a), 0, np.sin(a)]) * r.uniform(0, wide * .35)
        out = np.array([np.cos(a), 0, np.sin(a)]) * r.uniform(.25, 1.0) * wide
        tip = foot + out + (0, high * r.uniform(.45, 1.0), 0)
        mid = foot + out * .35 + (0, (tip[1]) * .68, 0)
        side = np.array([-np.sin(a), 0, np.cos(a)]) * r.uniform(.006, .013)
        c = np.array([(.24, .33, .12), (.33, .40, .17), (.42, .42, .22)][r.integers(3)]) * r.uniform(.55, .8)
        n = np.array([np.cos(a) * .4, 1, np.sin(a) * .4])
        n /= np.linalg.norm(n)
        for v in ((foot - side, foot + side, mid + side), (foot - side, mid + side, mid - side), (mid - side, mid + side, tip)):
            v = np.array(v)
            m.tri(v, n, c, 0, RUBBER)
            m.tri(v[::-1], n, c, 0, RUBBER)
    return m


KINDS = {
    "cafe_table": (cafe_table(), "knock", 150), "cafe_chair": (cafe_chair(), "knock", 130), "parasol": (parasol(), "fold", 260), "planter": (planter(), "knock", 170),
    "pot": (pot(), "knock", 130), "a_board": (a_board(), "knock", 160), "crates": (crates(), "knock", 120), "wheelie": (wheelie(), "knock", 170),
    "weed_a": (weed(1, .16, .20, 16), "", 42), "weed_b": (weed(2, .24, .13, 22), "", 42), "weed_c": (weed(3, .12, .36, 14), "", 48)}
OLD = ("bin", "bench", "bike", "bike_stand", "bollard", "column")          # shapes that things.bin has already


# ---------------------------------------------------------------- the ground as the game has it
class Whole:
    """What is read once for all parts."""
    def __init__(self):
        self.track = json.load(open(os.path.join(GAME, "track.json"), encoding="utf-8"))
        cl = json.load(open(os.path.join(GAME, "centerline.json")))
        self.line = np.column_stack([cl["x"], cl["z"]])                        # a point every metre
        self.wide = np.array(cl["width"])
        s = open(os.path.join(GAME, "streets.bin"), "rb").read()
        o, P = 16, []
        for _ in range(5):
            _, n = struct.unpack("<2I", s[o:o + 8])
            P.append(zlib.decompress(s[o + 8:o + 8 + n]))
            o += 8 + n
        self.streets = (np.frombuffer(P[0], "<i4").reshape(-1, 4), np.frombuffer(P[1], "<f4").reshape(-1, 3), np.frombuffer(P[2], "<f4").reshape(-1, 3),
                        np.frombuffer(P[3], "<f4").reshape(-1, 2), np.frombuffer(P[4], "<i4"))
        c = open(os.path.join(GAME, "city.bin"), "rb").read()
        n = struct.unpack("<I", c[8:12])[0]
        h, f, W, shops = json.loads(c[12:12 + n]), 12 + n, [], []
        read = lambda p, k: np.frombuffer(zlib.decompress(c[f + p[0]:f + p[0] + p[1]]), k)
        for ch in h["chunks"]:
            if "solid" in ch:
                W.append(read(ch["solid"], "<f4").reshape(-1, 3, 3) + np.array(ch["at"]))
            if "shell" in ch and ch["road"] < 60:
                v, own = read(ch["shell"]["verts"], "<f4").reshape(-1, 3) + np.array(ch["at"]), read(ch["shell"]["own"], "<f4").reshape(-1, 4)
                q = read(ch["shell"]["index"], "<i4").reshape(-1, 3)
                q = q[(own[q[:, 0], 2] >= 0) & (np.floor(own[q[:, 0], 2] / 16384) % 8 == 1)]     # a wall with shop windows, see city.gdshader
                shops.append(v[q][:, :, [0, 2]])
        self.solid, self.shops = np.concatenate(W), np.concatenate(shops)
        self.columns = []
        self.taken = []
        for k, x, z, _, r in json.load(open(os.path.join(DRAFT, "street_places.json"), encoding="utf-8"))["places"]:
            if k != "lamp head":
                self.taken.append((x, z, 3.6 if k == "shelter" else max(min(r, 2.6), .35)))
        use = json.load(open(os.path.join(DRAFT, "street_use.json"), encoding="utf-8"))
        self.nowhere = shapely.STRtree([shapely.make_valid(shapely.Polygon(r)) for r in use["nowhere"]])
        self.use = {k: shapely.STRtree(shapely.points(np.array(use[k], float).reshape(-1, 2))) for k in ("guests", "shops", "corners")}
        old = open(os.path.join(GAME, "things.bin"), "rb").read()
        self.faces = json.loads(old[12:12 + struct.unpack("<I", old[8:12])[0]])["faces"]      # where the posters lie in things.png
        g = np.load(os.path.join(DRAFT, "green_trees.npz"))
        self.taken += [(x, -y, .45) for x, y in zip(g["x"], g["y"])]
        L = self.lanes = json.load(open(os.path.join(GAME, "lanes.json"), encoding="utf-8"))
        for road in L["roads"]:                                 # the traffic's lanes, also where they cross a yard
            line = np.column_stack([road["x"], road["z"]]).astype(float) if "x" in road else self.line     # the drive itself
            t = np.gradient(line, axis=0)
            t /= np.maximum(np.linalg.norm(t, axis=1), 1e-6)[:, None]
            for lane in road["lanes"]:
                m = np.arange(lane["from"], lane["to"] + .5, 1.0)
                lat = np.interp(m, np.linspace(lane["from"], lane["to"], len(lane["lat"])), lane["lat"])
                k = m / L["step"] if "x" in road else m
                at = lambda v: np.interp(k, np.arange(len(v)), v)
                self.taken += list(zip(at(line[:, 0]) - at(t[:, 1]) * lat, at(line[:, 1]) + at(t[:, 0]) * lat, np.full(len(m), lane["wide"] * .5 + .1)))


class Ground:
    def __init__(self, all, a, b):
        self.all, self.track = all, all.track
        self.core = (a, b)
        self.a, self.b = a - 15, b + 15
        X, Z = all.line.T
        self.road = np.column_stack([X, Z])[self.a:self.b]
        t = np.gradient(self.road, axis=0)
        self.t = t / np.linalg.norm(t, axis=1)[:, None]
        self.right = np.column_stack([-self.t[:, 1], self.t[:, 0]])
        self.lo, self.hi = self.road.min(0) - 60, self.road.max(0) + 60
        self.surfaces()
        self.walls()
        self.taken = []
        t = np.array(all.taken)
        near = (t[:, :2] > self.lo).all(1) & (t[:, :2] < self.hi).all(1)
        # Only what is close to the road counts, and is asked for by squares of 4 m.
        self.squares = {}
        for x, z, r in t[near]:
            self.take(x, z, r)

    def take(self, x, z, r):
        self.squares.setdefault((int(x // 4), int(z // 4)), []).append((x, z, r))

    def by(self, x, z):
        i, j = int(x // 4), int(z // 4)
        for u in range(i - 1, i + 2):
            for v in range(j - 1, j + 2):
                yield from self.squares.get((u, v), ())

    def surfaces(self):
        head, V, N, K, I = self.all.streets
        near = self.track["terrain_near"]
        size = tuple(int(v) for v in (self.hi - self.lo) * S)
        kind, high = Image.new("L", size, NONE), Image.new("F", size, -1)
        dk, dh = ImageDraw.Draw(kind), ImageDraw.Draw(high)
        at = fr = 0
        for c, r, n, t in head:
            o = np.array([near["x"] + c * 64, near["z"] + r * 64])
            if (o + 64 > self.lo).all() and (o < self.hi).all():
                v = V[at:at + n]
                for q in I[fr:fr + t * 3].reshape(-1, 3):
                    if N[at + q[0], 1] < .5:
                        continue
                    p = [tuple((v[j, [0, 2]] + o - self.lo) * S) for j in q]
                    dk.polygon(p, fill=int(K[at + q[0], 0] + .5))
                    dh.polygon(p, fill=float(v[q, 1].mean()))
            at += n
            fr += t * 3
        self.kind, self.high = np.array(kind), np.array(high)

    def walls(self):
        q = self.all.solid
        W = q[(q[:, :, [0, 2]].max(1) > self.lo).all(1) & (q[:, :, [0, 2]].min(1) < self.hi).all(1)]
        s = self.all.shops
        self.shops = s[(s.max(1) > self.lo).all(1) & (s.min(1) < self.hi).all(1)]
        n = np.cross(W[:, 1] - W[:, 0], W[:, 2] - W[:, 0])
        n /= np.linalg.norm(n, axis=1)[:, None] + 1e-9
        W = W[np.abs(n[:, 1]) < .1]
        found = {}
        for q in W:
            p = q[:, [0, 2]]
            _, i, j = max((np.linalg.norm(p[i] - p[j]), i, j) for i, j in ((0, 1), (1, 2), (0, 2)))
            key = tuple(sorted((tuple(np.round(p[i], 1)), tuple(np.round(p[j], 1)))))
            e = found.setdefault(key, [q[:, 1].min(), q[:, 1].max()])
            e[0], e[1] = min(e[0], q[:, 1].min()), max(e[1], q[:, 1].max())
        self.wall = np.array([[*a, *b, *e] for (a, b), e in found.items()])

    def crosses(self, p, q, but=-1):
        """Whether a wall stands between two places."""
        a, b = self.wall[:, :2], self.wall[:, 2:4]
        side = lambda u, v, w: (v[..., 0] - u[..., 0]) * (w[..., 1] - u[..., 1]) - (v[..., 1] - u[..., 1]) * (w[..., 0] - u[..., 0])
        hit = (side(a, b, p) * side(a, b, q) < 0) & (side(p, q, a) * side(p, q, b) < 0)
        if but >= 0:
            hit[but] = False
        return hit.any()

    def is_shop(self, p):
        """Whether the wall at a place has shop windows."""
        if not len(self.shops):
            return False
        a, d = self.shops[:, 0], self.shops[:, 1:] - self.shops[:, :1]
        d = np.where((np.linalg.norm(d[:, :1], axis=2) > np.linalg.norm(d[:, 1:], axis=2))[:, :, None], d[:, :1], d[:, 1:])[:, 0]
        t = np.clip(((p - a) * d).sum(1) / np.maximum((d * d).sum(1), 1e-6), 0, 1)
        return np.linalg.norm(a + d * t[:, None] - p, axis=1).min() < .4

    def look(self, p):
        i = ((np.asarray(p) - self.lo) * S).astype(int)
        if (i < 0).any() or i[0] >= self.kind.shape[1] or i[1] >= self.kind.shape[0]:
            return NONE
        return self.kind[i[1], i[0]]

    def around(self, p, r):
        i = ((np.asarray(p) - self.lo) * S).astype(int)
        k = int(np.ceil(r * S))
        y, x = np.ogrid[-k:k + 1, -k:k + 1]
        part = self.kind[max(i[1] - k, 0):i[1] + k + 1, max(i[0] - k, 0):i[0] + k + 1]
        if part.shape != (2 * k + 1, 2 * k + 1):
            return {NONE}
        return set(part[x * x + y * y <= k * k].tolist())

    def height(self, p):
        i = ((np.asarray(p) - self.lo) * S).astype(int)
        return float(self.high[i[1], i[0]])

    def step(self, p, r=.4):
        """How far the ground goes up or down within so many metres: at the top of a retaining wall, for one."""
        i, k = ((np.asarray(p) - self.lo) * S).astype(int), int(np.ceil(r * S))
        at = np.s_[max(i[1] - k, 0):i[1] + k + 1, max(i[0] - k, 0):i[0] + k + 1]
        part = self.high[at][self.kind[at] != NONE]             # there is none under the houses
        return float(np.ptp(part)) if len(part) else 9.0


class Put:
    def __init__(self):
        self.all = Whole()
        self.G = None
        self.rows = []
        self.n = {}
        self.cafes = 0
        self.refused = 0                                        # where nobody would put it
        self.steep = 0                                          # left out, on the edge of a drop

    def part(self, a, b):
        self.G = Ground(self.all, a, b)
        for r in self.rows:                                     # what the part before has put here
            if r[0][:4] != "weed" and (np.array([r[1], r[3]]) > self.G.lo).all() and (np.array([r[1], r[3]]) < self.G.hi).all():
                self.G.take(r[1], r[3], .8)
        self.houses()
        self.kerbs()

    def near(self, what, p, r):
        return len(self.all.use[what].query(shapely.Point(p), predicate="dwithin", distance=r)) > 0

    def nowhere(self, p):
        return len(self.all.nowhere.query(shapely.Point(p), predicate="within")) > 0

    def free(self, p, r, on=(PATH, SLAB), wall=.0):
        G = self.G
        if not G.around(p, r) <= set(on):
            return False
        for x, z, q in G.by(*p):
            if (x - p[0]) ** 2 + (z - p[1]) ** 2 < (r + q) ** 2:
                return False
        if wall:
            a, d = G.wall[:, :2], G.wall[:, 2:4] - G.wall[:, :2]
            t = np.clip(((p - a) * d).sum(1) / np.maximum((d * d).sum(1), 1e-6), 0, 1)
            if np.linalg.norm(a + d * t[:, None] - p, axis=1).min() < wall:
                return False
        return True

    def put(self, kind, p, f, own=(0, 0, 0, 0), keep=.3, scale=1.0):
        if self.G.step(p) > (.2 if kind[:4] == "weed" else .25) or any((p[0] - x) ** 2 + (p[1] - z) ** 2 < r * r for x, z, r in NOT_HERE):
            self.steep += 1
            return
        self.rows.append((kind, float(p[0]), self.G.height(p), float(p[1]), f, own, scale))
        if keep:
            self.G.take(p[0], p[1], keep)
        self.n[kind] = self.n.get(kind, 0) + 1

    # ------------------------------------------------------------ along the houses
    def fronts(self):
        """The walls that look onto the road, each with the way out."""
        G = self.G
        for k, (x0, z0, x1, z1, lo, hi) in enumerate(G.wall):
            a, b = np.array([x0, z0]), np.array([x1, z1])
            l = np.linalg.norm(b - a)
            if l < 4 or hi - lo < 2.2:
                continue
            mid, d = (a + b) / 2, (b - a) / l
            i = np.linalg.norm(G.road - mid, axis=1).argmin()
            to = G.road[i] - mid
            n = np.array([-d[1], d[0]])
            if n @ to < 0:
                n = -n
            if not G.core[0] <= G.a + i < G.core[1]:
                continue
            if n @ to < .75 * np.linalg.norm(to) or np.linalg.norm(to) > 34 or G.crosses(mid + n * .2, G.road[i], k):
                continue
            h = G.height(mid + n * 1.2)
            if h < 0 or lo > h + .6:                                # a wall above a passage
                continue
            yield a, d, n, l, G.a + i

    def cafe(self, p, d, n, look, many):
        """Tables in a row with chairs, one parasol for each."""
        G = self.G
        wood = [(.55, .16, .12), (.18, .34, .30), (.80, .78, .72), (.20, .22, .26)][look]
        cloth = [(.72, .16, .12), (.90, .86, .74), (.16, .36, .30), (.86, .60, .16)][look]
        sat = 0
        for k in range(many):
            q = p + d * (k * 2.75) + n * 2.1
            if not self.free(q, 1.15, wall=1.5):
                continue
            self.put("cafe_table", q, n, (*wood, 0), .4)
            turn = rnd.uniform(-.4, .4)
            for a in (turn, turn + np.pi, turn + np.pi / 2)[:rnd.integers(2, 4)]:
                w = d * np.cos(a) + n * np.sin(a)
                c = q + w * rnd.uniform(.60, .78)
                f = -w + rnd.normal(size=2) * .15
                self.put("cafe_chair", c, f / np.linalg.norm(f), (*wood, 0), 0)
            G.take(*q, 1.2)
            if k != 1 or rnd.random() < .5:
                self.put("parasol", q + n * .02 - d * .52, n, (*cloth, 0), 0)
            sat += 1
        if sat:
            for e in (-1.75, (many - 1) * 2.75 + 1.75):
                q = p + d * e + n * 2.1
                if self.free(q, .5, wall=.6):
                    self.put("planter", q, d, keep=.6)
        return sat

    def houses(self):
        G = self.G
        posters = [np.array(self.all.faces["poster %d" % k]) for k in range(6)]
        for a, d, n, l, s in sorted(self.fronts(), key=lambda w: w[4]):
            x = rnd.uniform(1.0, 3.0)
            last, had = None, -99.0
            while x < l - 1.0:
                p = a + d * x
                roll = rnd.random()
                shop = G.is_shop(p)
                step = rnd.uniform(3.0, 7.5)
                guests, shops = self.near("guests", p, 26), shop or self.near("shops", p, 16)
                if self.nowhere(p + n * .8) or roll < .80 and not (guests or shops) or roll >= .80 and roll < .92 and not (guests or shops or l > 12):
                    self.refused += 1
                    x += step
                    continue
                if guests and (roll < .12 or x - had > 26) and shop and l - x > 4.6 and last != "cafe" and self.cafe(p, d, n, self.cafes % 4, 3 if l - x > 8.5 else 2):
                    self.cafes += 1
                    last, step, had = "cafe", 10.0, x
                elif roll < .46:
                    for e in (0, 1.35)[:rnd.integers(1, 3)]:
                        q = p + d * e + n * .48
                        if self.free(q, .30):
                            self.put("planter", q, n, keep=.62)
                elif roll < .61:
                    q = p + n * .42
                    if self.free(q, .28):
                        clay = [(.62, .32, .20), (.30, .31, .33), (.72, .70, .66)][rnd.integers(3)]
                        self.put("pot", q, n, (*clay, 0), .35, rnd.uniform(.9, 1.25))
                elif roll < .72 and shop:
                    q = p + n * rnd.uniform(1.5, 2.1)
                    if self.free(q, .45):
                        self.put("a_board", q, d if rnd.random() < .7 else n, tuple(posters[rnd.integers(6)]), .5)
                elif roll < .80 and shop:
                    q = p + n * .36
                    if self.free(q, .28):
                        self.put("crates", q, n, keep=.8)
                elif roll < .92:
                    for e in range(rnd.integers(1, 4)):             # bikes that lean on the wall
                        q = p + d * e * .5 + n * .32
                        if e and rnd.random() < .5 or not self.free(q, .22):
                            continue
                        self.put("bike", q + n * .1 * e, d * rnd.choice((-1, 1)), (*self.paint(), 0), .35)
                else:
                    for e in range(rnd.integers(1, 4)):
                        q = p + d * e * .72 + n * .48
                        if self.free(q, .34):
                            self.put("wheelie", q, n, (*[(.16, .17, .18), (.10, .24, .14), (.62, .52, .10), (.30, .20, .12)][rnd.integers(4)], 0), .3)
                x += step
            for x in np.arange(.2, l - .2, .55):                    # what grows at the foot of the wall
                if rnd.random() < .42:
                    self.weed(a + d * (x + rnd.uniform(-.25, .25)) + n * rnd.uniform(.03, .10), n, (PATH, SLAB, YARD))

    def paint(self):
        return [(.60, .10, .08), (.10, .20, .42), (.08, .09, .10), (.75, .75, .72), (.12, .34, .22), (.70, .45, .10)][rnd.integers(6)]

    def weed(self, p, f, on):
        if self.G.look(p) in on:
            self.put(("weed_a", "weed_b", "weed_c")[rnd.choice(3, p=(.42, .42, .16))], p, f, keep=0, scale=rnd.uniform(.45, 1.1))

    # ------------------------------------------------------------ along the kerb
    def kerbs(self):
        G = self.G
        for side in (-1, 1):
            wait, columns = 0.0, 0
            for i in range(15, len(G.road) - 15):
                c, w, t = G.road[i], G.right[i] * side, G.t[i]
                kerb = None
                for e in np.arange(4.0, 17.0, .12):
                    if G.look(c + w * e) == KERB:
                        kerb = e
                        break
                if kerb is None:
                    continue
                back = kerb
                while G.look(c + w * back) == KERB:
                    back += .06
                if rnd.random() < .55:
                    self.weed(c + w * (back + .05) + t * rnd.uniform(-.5, .5), w, (PATH, SLAB, YARD))
                wait -= 1
                if wait > 0:
                    continue
                p = c + w * (back + .62)
                if self.nowhere(p) or self.nowhere(p + w * 2):
                    self.refused += 1
                    wait = 6
                    continue
                corner, lively = self.near("corners", p, 26), self.near("guests", p, 28) or self.near("shops", p, 24)
                if not self.free(p, .5) or any(1 in G.around(c + w * (kerb - 1.5) + t * u, 1.0) for u in (-3, 0, 3)):
                    continue
                roll = rnd.random()
                wait = rnd.uniform(5, 13)
                q = p + w * .5
                if columns < 1 and i > 200 and all(np.hypot(*(q - v)) > 300 for v in self.all.columns) and self.free(q, .85) and not {1, 20} & G.around(p, 4.5):
                    self.put("column", q, w, tuple(np.array(self.all.faces["posters"]) * (1 / 3, 1, 1 / 3, 1) + (self.all.faces["posters"][2] / 3 * (len(self.all.columns) % 3), 0, 0, 0)), 1.0)    # two of the six posters
                    self.all.columns.append(q)
                    columns += 1
                    continue
                if roll < .24:
                    for u in np.arange(0, 9, 1.5):
                        q = p + t * u - w * .1
                        if self.free(q, .22):
                            self.put("bollard", q, w, keep=.15)
                    wait += 10
                elif roll < .42:
                    self.put("bin", p, w, (.16, .28, .20, 0), .3)
                elif roll < .60:
                    q = p + w * .15
                    # A seat is where one waits or rests: before shops, or with a lawn behind it, and not at the corner of a crossing.
                    if corner or not (lively or LAWN in G.around(q + w * 1.6, .9)):
                        self.refused += 1
                    elif self.free(q + t * .6, .3) and self.free(q - t * .6, .3):
                        self.put("bench", q, w, keep=1.0)
                elif not lively:
                    self.refused += 1
                elif roll < .80:
                    for u in range(rnd.integers(3, 7)):
                        q = p + t * u * .95 + w * .75                      # a bike is 1.8 m long, and people walk behind it
                        if self.free(q, .4) and self.free(q + w * 1.6, .5) and not {1, 20} & G.around(q, 3.0):
                            self.put("bike_stand", q, t, keep=.0)
                            if rnd.random() < .55:
                                self.put("bike", q + t * .16, w * rnd.choice((-1, 1)), (*self.paint(), 0), 0)
                            G.take(*q, .3)
                    wait += 6
                else:
                    q = p + w * .1
                    if self.free(q, 1.3):                                      # not in among the posts of a crossing
                        self.put("planter", q, w, keep=.7)

    # ------------------------------------------------------------ where the road ends
    def edges(self):
        n = len(self.all.line)
        out = np.ones((2, n))
        for a in range(0, n, PART):
            b = min(a + PART, n)
            G = Ground.__new__(Ground)
            G.all, G.track = self.all, self.all.track
            line = self.all.line[max(a - 2, 0):b + 2]
            G.lo, G.hi = line.min(0) - 25, line.max(0) + 25
            G.surfaces()
            t = np.gradient(self.all.line, axis=0)[a:b]
            t /= np.linalg.norm(t, axis=1)[:, None]
            r = np.column_stack([-t[:, 1], t[:, 0]])
            for i in range(a, b):
                for s in (0, 1):
                    at = [G.look(self.all.line[i] + r[i - a] * (s * 2 - 1) * (self.all.wide[i] / 2 + e)) for e in (.25, .5, .75)]
                    out[s, i] = 0 if sum(k in (ROAD, 1, 20, YARD, 12) for k in at) >= 2 else 1
        k = np.ones(7) / 7
        out = np.array([np.convolve(np.pad(o, 3, "edge"), k, "valid") for o in out])
        # Green: how far from the middle two lanes meet, -6 to 6 m, where the asphalt has its joint. Blue: whether they do.
        joint, meets = np.zeros(n), np.zeros(n)
        lanes = next(r for r in self.all.lanes["roads"] if "x" not in r)["lanes"]
        for i in range(n):
            now = sorted((np.interp(i, np.linspace(l["from"], l["to"], len(l["lat"])), l["lat"]), l["wide"] / 2) for l in lanes if l["from"] <= i <= l["to"])
            at = [(a + ra + b - rb) / 2 for (a, ra), (b, rb) in zip(now, now[1:]) if abs(b - rb - a - ra) < .8]
            at = [v for v in at if abs(v) < 5.5]
            if at:
                before = joint[i - 1] if i and meets[i - 1] else 0.0
                joint[i], meets[i] = min(at, key=lambda v: abs(v - before)), 1
        jump = np.r_[True, (np.abs(np.diff(joint)) > .25) | (np.diff(meets) != 0)]
        meets *= np.convolve(np.pad(jump, 2), np.ones(5), "valid") == 0
        rgb = np.stack([np.clip(out * 1.6 - .6, 0, 1), np.tile(joint / 12 + .5, (2, 1)), np.tile(meets, (2, 1))], axis=2)
        print(f"  lanes meet along {meets.mean() * 100:.0f} % of the drive")
        Image.fromarray(np.round(rgb * 255).astype(np.uint8)).save(os.path.join(GAME, "close_edges.png"), optimize=True)
        print(f"  close_edges.png: the road ends at its left edge along {out[0].mean() * 100:.0f} %, at its right along {out[1].mean() * 100:.0f} %")

    # ------------------------------------------------------------ out
    def write(self):
        old = open(os.path.join(GAME, "things.bin"), "rb").read()
        n = struct.unpack("<I", old[8:12])[0]
        have = json.loads(old[12:12 + n])["kinds"]
        blob, at = [], [0]

        def part(a, kind="<f4"):
            raw = np.ascontiguousarray(a, kind).tobytes()
            z = zlib.compress(raw, 9)
            out = [at[0], len(z), len(raw)]
            blob.append(z)
            at[0] += len(z)
            return out

        head = {"kinds": {}, "chunks": []}
        for name, (m, act, see) in KINDS.items():
            v, nn, c, uv, what = m.arrays()
            row, back = np.unique(np.round(np.column_stack([v * 1000, nn * 100, c * 255, uv * 20000, what])).astype(np.int64), axis=0, return_index=True, return_inverse=True)[1:]
            tri = back.ravel().reshape(-1, 3)[:, ::-1]
            head["kinds"][name] = {"act": act, "see": see, "low": np.round(v.min(0), 2).tolist(), "top": np.round(v.max(0), 2).tolist(), "mesh": {
                "verts": part(v[row]), "normals": part(nn[row]), "colours": part(np.column_stack([np.clip(c[row], 0, 1), np.ones(len(row))])), "uv": part(uv[row]),
                "what": part(np.column_stack([what[row], np.zeros(len(row))])), "index": part(tri, "<i4")}}
            print(f"  {name}: {len(tri)} triangles, {self.n.get(name, 0)} placed")
        for name in OLD:
            assert name in have or not self.n.get(name), name
            print(f"  {name}: {self.n.get(name, 0)} placed")
        squares = {}
        for r in self.rows:
            squares.setdefault((int(r[1] // CHUNK), int(r[3] // CHUNK)), []).append(r)
        for key, rows in sorted(squares.items()):
            o = np.array([(key[0] + .5) * CHUNK, np.floor(rows[0][2]), (key[1] + .5) * CHUNK])
            sets, solid, low, top = {}, [], [], []
            for kind, x, y, z, f, own, s in rows:
                B = np.array([[f[1] * s, 0, f[0] * s], [0, s, 0], [-f[0] * s, 0, f[1] * s]])
                p = np.array([x, y, z]) - o
                sets.setdefault(kind, []).append([*B[0], p[0], *B[1], p[1], *B[2], p[2], *own])
                low.append(p - 2)
                top.append(p + (2, 3.6, 2))
                if kind == "column":
                    b = M.column().solid[0]
                    q = np.array([[a, c, d] for a in b[:2] for c in b[2:4] for d in b[4:]])
                    solid.append(q[[0, 1, 3, 0, 3, 2, 4, 6, 7, 4, 7, 5, 0, 4, 5, 0, 5, 1, 2, 3, 7, 2, 7, 6, 1, 5, 7, 1, 7, 3, 0, 2, 6, 0, 6, 4]] @ B.T + p)
            low, top = np.min(low, 0), np.max(top, 0)
            out = {"at": o.tolist(), "road": 0.0, "sets": {k: part(np.array(v)) for k, v in sets.items()}, "box": [*np.round(low, 2).tolist(), *np.round(top - low, 2).tolist()]}
            if solid:
                out["solid"] = part(np.concatenate(solid))
            head["chunks"].append(out)
        text = json.dumps(head, separators=(",", ":")).encode()
        with open(os.path.join(GAME, "close_things.bin"), "wb") as f:
            f.write(b"THNG" + struct.pack("<2I", 1, len(text)) + text + b"".join(blob))
        print(f"  {self.refused} times nothing was put where nobody would")
        print(f"  close_things.bin: {len(self.rows)} things, {(at[0] + len(text)) / 1e3:.0f} kB")

    def picture(self, path):
        G = self.G
        col = np.full((256, 3), 90, np.uint8)
        for k, c in {ROAD: (70, 70, 75), 1: (255,) * 3, 20: (255,) * 3, PATH: (190, 190, 180), SLAB: (220, 210, 170), LAWN: (90, 170, 70), KERB: (240, 240, 0), RED: (190, 80, 70), YARD: (130, 110, 90), NONE: (0, 0, 0)}.items():
            col[k] = c
        im = Image.fromarray(col[G.kind])
        d = ImageDraw.Draw(im)
        at = lambda p: tuple((np.asarray(p) - G.lo) * S)
        for w in G.wall:
            d.line([at(w[:2]), at(w[2:4])], fill=(255, 60, 0), width=2)
        for kind, x, y, z, f, *_ in self.rows:
            p, r = at((x, z)), 2 if kind.startswith("weed") else 5
            d.ellipse((p[0] - r, p[1] - r, p[0] + r, p[1] + r), fill=(0, 200, 0) if r < 3 else (0, 255, 255))
            if r > 2 and kind != "cafe_chair":
                d.text((p[0] + 6, p[1] - 5), kind, fill=(0, 255, 255))
        im.save(path)


if __name__ == "__main__":
    P = Put()
    for a in range(TOWN[0], TOWN[1], PART):
        P.part(a, min(a + PART, TOWN[1]))
        print(f"  {a} m: {len(P.rows)} things so far", flush=True)
        if "--map" in sys.argv:
            P.picture(os.path.join(sys.argv[sys.argv.index("--map") + 1], f"close_{a}.png"))
    P.edges()
    P.write()
