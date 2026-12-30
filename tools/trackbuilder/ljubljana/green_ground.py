"""What green_trees.py and green_low.py share: the ground as the game has it, the heights of plants from the scan, and maps
of what no plant may grow into. Points are metres from the track's origin, x east and y north."""
from common import *
import json, struct, zlib
import numpy as np
import cv2
import shapely
from map_shapes import WORK, Ribbon, load

GAME = os.path.join(HERE, "..", "..", "..", "data", "tracks", "ljubljana")
KINDS = dict(road=0, paint=1, path=2, slab=3, gravel=4, lawn=5, rough=6, field=7, ballast=8, water=9, kerb=10, concrete=11, park=12, forest=13, court=14)


class Drawn:
    """The ground's height at points, by the sums of TerrainRaster.height_at() with the fine blocks of streets.bin."""

    def __init__(self, folder=GAME):
        self.info = json.load(open(os.path.join(folder, "track.json"), encoding="utf-8"))
        m = self.m = self.info["terrain_near"]
        self.h = np.fromfile(os.path.join(folder, m["file"]), "<u2").reshape(m["rows"], m["cols"])
        self.x0, self.y1, self.res = m["x"], -m["z"], m["res"]
        b = open(os.path.join(folder, self.info["streets"]["file"]), "rb").read()
        assert b[:4] == b"STRT"
        n, blocks = struct.unpack("<II", b[8:16])
        at, parts = 16, []
        while at < len(b):
            raw, size = struct.unpack("<II", b[at:at + 8])
            parts.append(zlib.decompress(b[at + 8:at + 8 + size]))
            at += 8 + size
        self.head = np.frombuffer(parts[0], "<i4").reshape(n, 4)
        self.v = np.frombuffer(parts[1], "<f4").reshape(-1, 3)
        self.k = np.frombuffer(parts[3], "<f4").reshape(-1, 2)[:, 0]
        self.t = np.frombuffer(parts[4], "<i4").reshape(-1, 3)
        ids = np.frombuffer(parts[5], "<i4").reshape(-1, 2)
        self.fine = np.frombuffer(parts[6], "<f4").reshape(-1, 17, 17)
        self.index = np.full(((m["rows"] - 1) // 8, (m["cols"] - 1) // 8), -1)
        self.index[ids[:, 1], ids[:, 0]] = np.arange(len(ids))

    def height(self, x, y):
        x, y = np.asarray(x, float), np.asarray(y, float)
        fc = np.clip((x - self.x0) / self.res, 0, self.m["cols"] - 1.001)
        fr = np.clip((self.y1 - y) / self.res, 0, self.m["rows"] - 1.001)
        c, r = fc.astype(int), fr.astype(int)
        u, v = fc - c, fr - r
        h = lambda r, c: self.h[r, c] * self.m["height_scale"] + self.m["height_offset"]
        out = (h(r, c) * (1 - u) + h(r, c + 1) * u) * (1 - v) + (h(r + 1, c) * (1 - u) + h(r + 1, c + 1) * u) * v
        b = self.index[r // 8, c // 8]
        m = b >= 0
        if m.any():
            fc, fr = (fc[m] - c[m] // 8 * 8) * self.res, (fr[m] - r[m] // 8 * 8) * self.res
            c, r = np.minimum(fc.astype(int), 15), np.minimum(fr.astype(int), 15)
            u, v, f, b = fc - c, fr - r, self.fine, b[m]
            a, e, s, q = f[b, r, c], f[b, r, c + 1], f[b, r + 1, c], f[b, r + 1, c + 1]
            out[m] = np.where(u + v <= 1, a + (e - a) * u + (s - a) * v, q + (s - q) * (1 - u) + (e - q) * (1 - v))
        return out


PAVED = ("road", "paint", "path", "slab", "kerb", "concrete", "park", "court")


def paved(drawn, grid):
    """The dots of the grid that have one of the PAVED surfaces, as the streets are drawn."""
    d, out = drawn, np.zeros((grid.h, grid.w), np.uint8)
    at_v, at_t = np.concatenate([[0], np.cumsum(d.head[:, 2])]), np.concatenate([[0], np.cumsum(d.head[:, 3])])
    hard = np.zeros(32, bool)
    hard[[KINDS[k] for k in PAVED]] = True
    n = int(64 / grid.res)
    for i, (x, z) in enumerate(d.head[:, :2]):
        v, k, t = d.v[at_v[i]:at_v[i + 1]], np.round(d.k[at_v[i]:at_v[i + 1]]).astype(int), d.t[at_t[i]:at_t[i + 1]]
        up = v[t]
        flat = np.abs(np.cross(up[:, 1] - up[:, 0], up[:, 2] - up[:, 0])[:, 1]) > 1e-5
        a = np.zeros((n, n), np.uint8)
        for q in np.round((up[flat & hard[np.clip(k[t[:, 0]], 0, 31)]][:, :, [0, 2]] / grid.res - .5) * 16).astype(np.int32):
            cv2.fillConvexPoly(a, q, 1, cv2.LINE_8, 4)
        r, c = int(z) * n, int(x) * n
        into = out[max(r, 0):r + n, max(c, 0):c + n]
        into |= a[max(-r, 0):max(-r, 0) + into.shape[0], max(-c, 0):max(-c, 0) + into.shape[1]]
    return out


class Grid:
    """A picture of the near terrain's rectangle, `res` metres a dot, row 0 in the north."""

    def __init__(self, drawn, res):
        self.res, self.x0, self.y1 = res, drawn.x0, drawn.y1
        self.w, self.h = int((drawn.m["cols"] - 1) * drawn.res / res), int((drawn.m["rows"] - 1) * drawn.res / res)

    def cell(self, x, y):
        c, r = ((np.asarray(x) - self.x0) / self.res).astype(int), ((self.y1 - np.asarray(y)) / self.res).astype(int)
        return np.clip(r, 0, self.h - 1), np.clip(c, 0, self.w - 1)

    def place(self, r, c):
        return self.x0 + (np.asarray(c) + .5) * self.res, self.y1 - (np.asarray(r) + .5) * self.res

    def draw(self, shapes, into=None, value=1):
        a = np.zeros((self.h, self.w), np.uint8) if into is None else into
        for g in shapes:
            for q in shapely.get_parts(g):
                if q.geom_type == "Polygon" and not q.is_empty:
                    cv2.fillPoly(a, [np.round((np.array(e.coords)[:, :2] - (self.x0, self.y1)) * (16 / self.res, -16 / self.res) - 8).astype(np.int32) for e in (q.exterior, *q.interiors)], value, shift=4)
        return a


def away(mask, res, most=40.0):
    """Metres to the nearest marked dot, in half decimetres up to `most`."""
    d = cv2.distanceTransform((mask == 0).astype(np.uint8), cv2.DIST_L2, 5) * res
    return np.round(np.minimum(d, most) * 20).astype(np.uint16)


def scan(grid, name):
    """One of the layers of green_scan.py over the whole rectangle at half a metre, fifths of a metre high; and where there is a scan."""
    o = load()[1]["origin"]
    e0, n1 = grid.x0 + o["easting"], grid.y1 + o["northing"]
    out, there = np.zeros((grid.h, grid.w), np.uint8), np.zeros((grid.h, grid.w), bool)
    for f in sorted(os.listdir(os.path.join(OUT, "green_scan"))):
        e, n = (int(v) * 1000 for v in f[:-4].split("_"))
        a = np.load(os.path.join(OUT, "green_scan", f))[name]
        k = 2000 // a.shape[0]
        a = a[::-1]
        if k > 1:
            a = a.repeat(k, 0).repeat(k, 1)
        c0, r0 = int(round((e - e0) * 2)), int(round((n1 - n - 1000) * 2))
        rs, cs = slice(max(r0, 0), min(r0 + 2000, grid.h)), slice(max(c0, 0), min(c0 + 2000, grid.w))
        if rs.stop <= rs.start or cs.stop <= cs.start:
            continue
        part = a[rs.start - r0:rs.stop - r0, cs.start - c0:cs.stop - c0]
        out[rs, cs] = np.minimum(part, 255)
        there[rs, cs] = True
    return out, there
