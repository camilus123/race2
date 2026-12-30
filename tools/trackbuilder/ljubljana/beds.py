"""The ground under the lanes that the traffic drives in, and the water of the river, for build_streets.py.

The laser scan's ground is wrong in places nobody drove so far: under a bridge it runs from bank to bank, at a small
bridge it falls into the ditch, a building site was open on the day of the flight. The lanes know better, for
build_lanes.py takes only what a road can be. Where both differ the ground is laid to the lane's height."""
from common import *
import json, pickle
import cv2
import numpy as np
import shapely
import shapely.affinity
from scipy.ndimage import gaussian_filter, minimum_filter
from scipy.spatial import cKDTree
from shapely import LineString
from shapely.ops import substring
from map_shapes import WORK

LANES = os.path.join(HERE, "..", "..", "..", "data", "tracks", "ljubljana", "lanes.json")
NEAR_DRIVE = 75.0                        # so far from the drive every bridge is built
LONG = 20.0                              # and further away those longer than this, if lanes run over them


def lanes():
    """Every lane that is driven, a point each metre: name of its road and of itself, places east and north, heights, metres of the road."""
    c = json.load(open(os.path.join(OUT, "centerline.json")))
    out = []
    for i, q in enumerate(json.load(open(LANES, encoding="utf-8"))["roads"]):
        if i:
            p, y, step = np.column_stack([q["x"], -np.array(q["z"])]), np.array(q["y"]), 5.0
        else:
            p, y, step = np.column_stack([c["x"], -np.array(c["z"])]), np.array(c["y"]), 1.0
        s = np.arange(len(p)) * step
        t = np.gradient(p, axis=0)
        t /= np.maximum(np.hypot(*t.T), 1e-9)[:, None]
        right = np.column_stack([t[:, 1], -t[:, 0]])
        for l in q["lanes"]:
            if l["kind"] != "on":
                continue
            u = np.arange(l["from"], min(l["to"], s[-1]) + .1)
            lat = np.interp(u, l["from"] + np.arange(len(l["lat"])) * 5.0, l["lat"])
            at = lambda v: np.interp(u, s, v)
            z = at(y)
            if not i:
                z = z + lat * np.tan(np.radians(at(np.array(c["bank_deg"]))))
            dark = np.zeros(len(u), bool)
            for a, b in q["covered"]:
                dark |= (u > a - 12) & (u < b + 12)
            out.append(dict(road=q["name"], name=l["name"], p=np.column_stack([at(p[:, 0]) + at(right[:, 0]) * lat, at(p[:, 1]) + at(right[:, 1]) * lat]), z=z, u=u, dark=dark, ours=not i))
    return out


def carries(w, zone, ways):
    """Whether build_extras.py builds a deck for this bridge of the map."""
    l = LineString(w["line"])
    if w["inside"] > .8:
        return False
    if zone.intersects(l):
        return not w["shift"] or w["kind"] == "motorway"
    return l.length > LONG and any(l.buffer(w["width"] / 2).intersection(q).length > .8 * l.length for q in ways)


def ways_of(all_lanes):
    return [LineString(q["p"]) for q in all_lanes if not q["ours"]]


def laid(s, x0, y1, drive):
    """The scan on its 1 m grid with the beds of the lanes and level water put in."""
    s = np.array(s, np.float32)
    shapes = pickle.load(open(os.path.join(WORK, "shapes.pkl"), "rb"))
    # The map's water stops at every bridge: it goes on below.
    wet = shapely.union_all([q.buffer(1.0) for q in shapes["water"]]).buffer(-1.0)
    over = shapely.union_all([LineString(w["line"]).buffer(w["width"] / 2 + 12) for w in shapes["ways"] if w["bridge"]])
    wet = shapely.union_all([wet, wet.buffer(17).buffer(-17).intersection(over)]).buffer(.5).buffer(-.5)
    o = json.load(open(os.path.join(OUT, "road.json"), encoding="utf-8"))["origin"]
    houses = [shapely.affinity.translate(q["poly"], -o["easting"], -o["northing"]).buffer(5.0) for q in pickle.load(open(os.path.join(OUT, "city_shapes.pkl"), "rb"))]
    wet = wet.difference(shapely.union_all([q for q in houses if q.intersects(wet)]))
    river(s, x0, y1, [q for q in shapely.get_parts(wet) if q.area > 3000])
    every = lanes()
    c = json.load(open(os.path.join(OUT, "centerline.json")))
    dtree, width, high = cKDTree(drive), np.array(c["width"]), np.array(c["y"])
    zone = LineString(drive).buffer(NEAR_DRIVE)
    ways = ways_of(every)
    decks = []
    for w in shapes["bridges"]:
        if carries(w, zone, ways):
            l = LineString(w["line"])
            if l.length > 7:                              # the ground reaches three metres under each end
                decks.append(substring(l, 3.0, l.length - 3.0).buffer(w["width"] / 2 + .5, cap_style="flat"))
    decks = shapely.union_all(decks)
    shapely.prepare(decks)
    fills, cuts = [], []
    for q in every:
        if q["ours"]:
            continue
        p, z = q["p"], q["z"]
        c, r = p[:, 0] - x0, y1 - p[:, 1]
        have = cv2.remap(s, c[None].astype(np.float32), r[None].astype(np.float32), cv2.INTER_LINEAR)[0]
        off = z - have
        m, i = dtree.query(p)
        q["dark"] |= (m < width[i] / 2 + 1.0) & (np.abs(z - high[i]) < 2)      # on the drive itself, whose ground is right
        over = shapely.contains_xy(decks, p[:, 0], p[:, 1])
        for up, into in ((True, fills), (False, cuts)):
            wrong = (off > .22 if up else off < -.22) & ~q["dark"]
            if up:
                wrong &= ~over
            at = np.flatnonzero(wrong)
            runs = [a for a in np.split(at, np.flatnonzero(np.diff(at) > 20) + 1) if len(a) and np.abs(off[a]).max() > .32]     # less is the road's cross slope
            if not runs:
                continue
            at = np.concatenate(runs)
            far = np.abs(np.arange(len(p))[:, None] - at[None]).min(1)
            m = far < 14
            into.append(np.column_stack([p[m], z[m], 1 - np.clip((far[m] - 4) / 10.0, 0, 1)]))
            for a in runs:
                print(f"   {q['road']} {q['name']} {q['u'][a[0]]:.0f}-{q['u'][a[-1]]:.0f} m: ground {'filled' if up else 'cut'} by up to {np.abs(off[a]).max():.1f} m")
    for group in (fills, cuts):                            # what is cut lies under a bridge, and that comes last
        if not group:
            continue
        g = np.concatenate(group)
        tree = cKDTree(g[:, :2])
        px = np.unique(np.concatenate([np.round(np.column_stack([y1 - g[:, 1] + dr, g[:, 0] - x0 + dc])).astype(int) for dr in range(-8, 9) for dc in range(-8, 9)]), axis=0)
        px = px[(px >= 0).all(1) & (px[:, 0] < s.shape[0]) & (px[:, 1] < s.shape[1])]
        at = np.column_stack([px[:, 1] + x0, y1 - px[:, 0]])
        d, i = tree.query(at, k=6)
        k = 1 / (d + .3) ** 2
        k /= k.sum(1, keepdims=True)
        z, along = (g[i, 2] * k).sum(1), (g[i, 3] * k).sum(1)
        t = np.clip((d[:, 0] - 2.6) / 4.5, 0, 1)
        t = (1 - t * t * (3 - 2 * t)) * along
        r, c = px.T
        s[r, c] = s[r, c] * (1 - t) + z * t
    return s


def river(s, x0, y1, water):
    """Wide water lies level: the scan has only its banks and what it guessed between them."""
    for q in water:
        b = q.bounds
        c0, r0 = max(int(b[0] - x0) - 30, 0), max(int(y1 - b[3]) - 30, 0)
        c1, r1 = min(int(b[2] - x0) + 31, s.shape[1]), min(int(y1 - b[1]) + 31, s.shape[0])
        if c1 - c0 < 5 or r1 - r0 < 5:
            continue
        mask = np.zeros((r1 - r0, c1 - c0), np.uint8)
        for g in shapely.get_parts(q):
            cv2.fillPoly(mask, [np.round(np.column_stack([np.array(k.coords)[:, 0] - x0 - c0, y1 - r0 - np.array(k.coords)[:, 1]])).astype(np.int32) for k in (g.exterior, *g.interiors)], 1)
        part = s[r0:r1, c0:c1]
        low = np.where(mask > 0, gaussian_filter(part, 1.0), 1e4)
        low = minimum_filter(low, 45)
        w = (low < 9e3).astype(np.float32)                 # the level goes on a little beyond the shore
        level = gaussian_filter(np.where(w > 0, low, 0), 14) / np.maximum(gaussian_filter(w, 14), 1e-4)
        inner = np.clip(cv2.GaussianBlur(mask.astype(np.float32), (0, 0), 1.0) * 1.6, 0, 1)
        change = np.where(w > 0, np.minimum(level, part) - part, 0) * inner
        if (mask > 0).any():
            print(f"   water of {q.area:.0f} m2 at {np.round(np.array(q.centroid.coords[0]))}: laid down by {-change[mask > 0].mean():.2f} m on average, {-change.min():.1f} m at most")
        s[r0:r1, c0:c1] = part + change
