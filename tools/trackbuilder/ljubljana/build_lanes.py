"""The lanes of the drive and of the opposite carriageway, for the traffic and for the lane paint: lanes.json.

    python -X utf8 tools/trackbuilder/ljubljana/build_lanes.py [--check <folder>]      (after build_draft.py)

What is painted was read off the aerial photo by eye and stands in lanes_read.json. This puts every line onto
the paint, joins the lanes across the junctions, finds the way of the opposite carriageway and of the roads that
leave and join on the map, takes their height from the laser points and their speed limits from the map.
--check writes pictures of the photo, straightened along each road, with the lanes drawn on it.
The file is described in docs/TRACK_PIPELINE.md. Processor only, about three minutes the first time."""
from common import *
import heapq, json, sys
import numpy as np
from scipy.ndimage import gaussian_filter1d, median_filter
from scipy.spatial import cKDTree
from refine import normals, resample, smooth_path
from road import carry

STEP = 5                                 # metres between two samples of a lane
PACKAGE = os.path.join(HERE, "..", "..", "..", "data", "tracks", "ljubljana")
ROADS = ("motorway", "trunk", "primary", "secondary", "tertiary", "motorway_link", "trunk_link", "primary_link", "secondary_link", "tertiary_link")
# Roads that leave the drive or join it, so that not everybody goes our way. Each: the road and lanes it belongs to, the
# metre, how far it is followed, and how far right of the map's line its lane lies, where that is the middle of the street.
# "through": places it leads through before it follows the map, as metre and metres right of the road it leaves; its lanes
# end there, and so do those in "ends", whose cars move over before. "small": it goes on along streets the drive's map leaves out.
SIDE = [
    {"name": "A2 to Koper", "of": "ours", "lanes": ["A", "B"], "at": 790, "leaves": True, "length": 900},
    {"name": "A1 from Koper", "of": "ours", "lanes": ["D", "E"], "at": 1415, "leaves": False, "length": 900},
    {"name": "A1 on to the north", "of": "ours", "lanes": ["D", "E"], "at": 5790, "leaves": True, "length": 900},
    {"name": "Zaloška to the centre", "of": "ours", "lanes": ["H"], "at": 8694, "leaves": True, "length": 700},
    {"name": "Kajuhova to the north", "of": "ours", "lanes": ["J"], "at": 10055, "leaves": True, "length": 700, "aside": 1.7},
    {"name": "Tivolska to the south", "of": "ours", "lanes": ["Q"], "at": 13163, "leaves": True, "length": 700, "aside": -1.6},
    {"name": "A1 from the north", "of": "opposite", "lanes": ["Q", "R"], "at": 10188, "leaves": False, "length": 900},
    {"name": "A1 to Koper", "of": "opposite", "lanes": ["S"], "at": 14550, "leaves": True, "length": 900, "aside": 1.9},
    {"name": "Celovška to the centre", "of": "opposite", "lanes": ["Y"], "at": 2743, "leaves": True, "length": 700, "aside": 1.6},
    {"name": "Zaloška to the east", "of": "opposite", "lanes": ["U"], "at": 9775, "leaves": True, "length": 700, "aside": 1.7},
    # Behind the finish a wall closes the road: everybody turns off to the right before it.
    {"name": "Rakuševa ulica", "of": "ours", "lanes": ["T"], "at": 15640, "leaves": True, "length": 700, "through": [[15690, 3.0], [15740, 3.3], [15785, 3.4], [15794, 2.7], [15801, 4.4], [15808, 9.8]], "ends": ["D"], "small": True},
]


class Line:
    """A road's line at every metre."""
    def __init__(self, xy):
        self.xy = xy
        self.n = normals(xy)             # to the left
        self.tree = cKDTree(xy)

    def __len__(self):
        return len(self.xy)

    def at(self, u, lat):
        """Map place `lat` metres right of the line."""
        u = np.asarray(u, float)
        s = np.arange(len(self.xy))
        p = np.column_stack([np.interp(u, s, self.xy[:, k]) for k in (0, 1)])
        n = np.column_stack([np.interp(u, s, self.n[:, k]) for k in (0, 1)])
        return p - n / np.hypot(*n.T)[:, None] * np.asarray(lat)[:, None]

    def put(self, xy):
        """The other way round: metre along and metres right."""
        i = self.tree.query(xy)[1]
        i = np.clip(i, 1, len(self.xy) - 2)
        t = np.column_stack([self.n[i, 1], -self.n[i, 0]])
        off = xy - self.xy[i]
        return i + (off * t).sum(1), -(off * self.n[i]).sum(1)


class Photo:
    def __init__(self):
        from PIL import Image
        self.image, self.tiles = Image, {}

    def tile(self, e, n):
        if (e, n) not in self.tiles:
            p = os.path.join(RAW, "dof025", f"{e}_{n}.png")
            self.tiles[e, n] = np.asarray(self.image.open(p).convert("RGB")) if os.path.exists(p) else None
            if len(self.tiles) > 12:
                self.tiles.pop(next(iter(self.tiles)))
        return self.tiles[e, n]

    def sample(self, x, y):
        out = np.zeros(x.shape + (3,), np.float32)
        te, tn = (np.floor(x / 500) * 500).astype(int), (np.floor(y / 500) * 500).astype(int)
        for e, n in sorted(set(zip(te.ravel().tolist(), tn.ravel().tolist()))):
            a = self.tile(e, n)
            if a is None:
                continue
            m = (te == e) & (tn == n)
            c, r = (x[m] - e) * 4 - 0.5, (n + 500 - y[m]) * 4 - 0.5
            c0, r0 = np.clip(np.floor(c).astype(int), 0, a.shape[1] - 2), np.clip(np.floor(r).astype(int), 0, a.shape[0] - 2)
            fc, fr = np.clip(c - c0, 0, 1)[:, None], np.clip(r - r0, 0, 1)[:, None]
            out[m] = a[r0, c0] * (1 - fc) * (1 - fr) + a[r0, c0 + 1] * fc * (1 - fr) + a[r0 + 1, c0] * (1 - fc) * fr + a[r0 + 1, c0 + 1] * fc * fr
        return out

    def strip(self, line, a, b, q, reach):
        """The photo straightened along a line: q pixels a metre, `reach` metres to each side, left at the top."""
        u, o = np.arange(a, b, 1 / q), np.arange(-reach, reach, 1 / q)
        p = line.at(np.repeat(u[None], len(o), 0).ravel(), np.repeat(o[:, None], len(u), 1).ravel())
        return self.sample(p[:, 0], p[:, 1]).reshape(len(o), len(u), 3)


class Map:
    """The road map as a net."""
    def __init__(self, file="roads.json", kinds=ROADS):
        from pyproj import Transformer
        tr = Transformer.from_crs(4326, EPSG, always_xy=True)
        self.ways, self.place, self.go, self.back = {}, {}, {}, {}
        for w in json.load(open(os.path.join(RAW, "osm", file), encoding="utf-8"))["elements"]:
            t = w.get("tags", {})
            if w["type"] != "way" or t.get("highway") not in kinds:
                continue
            self.ways[w["id"]] = t
            x, y = tr.transform([q["lon"] for q in w["geometry"]], [q["lat"] for q in w["geometry"]])
            nodes = w.get("nodes") or [(q["lat"], q["lon"]) for q in w["geometry"]]
            for k, *p in zip(nodes, x, y):
                self.place[k] = np.array(p)
            one = t.get("oneway") in ("yes", "1") or t["highway"].startswith("motorway") or t.get("junction") == "roundabout"
            for a, b in zip(nodes, nodes[1:]):
                self.link(a, b, w["id"])
                if not one:
                    self.link(b, a, w["id"])
        self.ids = list(self.go)
        self.tree = cKDTree([self.place[k] for k in self.ids])

    def link(self, a, b, w):
        self.go.setdefault(a, []).append((b, w))
        self.go.setdefault(b, [])
        self.back.setdefault(b, []).append((a, w))
        self.back.setdefault(a, [])

    def heading(self, a, b):
        v = self.place[b] - self.place[a]
        return v / max(np.hypot(*v), 1e-9)

    def start(self, p, way, net, near=45.0, but=()):
        """The node next to a place whose road goes that way on, and is none of the ways `but`."""
        best = None
        for i in self.tree.query_ball_point(p, near):
            a = self.ids[i]
            for b, w in net[a]:
                if w in but:
                    continue
                v = self.heading(a, b)
                off = self.place[a] - p
                if v @ way > 0.85:
                    side = abs(off[0] * way[1] - off[1] * way[0])
                    cost = side + 0.3 * abs(off @ way)
                    if best is None or cost < best[0]:
                        best = (cost, a, b)
        return best

    def straight(self, p, way, metres, net, but):
        """From a place on, always the straightest way that is not one of `but`."""
        _, a, b = self.start(p, way, net, but=but)
        path, far, seen = [a, b], np.hypot(*(self.place[b] - self.place[a])), {a, b}
        ways = [next(w for q, w in net[a] if q == b)]
        while far < metres:
            v = self.heading(path[-2], path[-1])
            nxt = [(self.heading(path[-1], c) @ v, c, w) for c, w in net[path[-1]] if c not in seen and w not in but]
            if not nxt or max(nxt)[0] < 0.5:
                break
            _, c, w = max(nxt)
            far += np.hypot(*(self.place[c] - self.place[path[-1]]))
            path.append(c), seen.add(c), ways.append(w)
        return path, ways

    def across(self, line):
        """From the end of our line back to its start on the other side of the road."""
        t = np.gradient(line.xy, axis=0)
        t /= np.hypot(*t.T)[:, None]
        a, b = self.start(line.xy[-2], -t[-2], self.go)[1], self.start(line.xy[3], -t[3], self.go)[2]
        cost, frm, todo = {a: 0.0}, {}, [(0.0, a)]
        while todo:
            c, k = heapq.heappop(todo)
            if k == b:
                break
            if c > cost[k]:
                continue
            for q, w in self.go[k]:
                away = line.tree.query((self.place[k] + self.place[q]) / 2)[0]
                d = c + np.hypot(*(self.place[q] - self.place[k])) * (1 + min(away, 300) / 60)
                if d < cost.get(q, 1e18):
                    cost[q], frm[q] = d, (k, w)
                    heapq.heappush(todo, (d, q))
        path, ways = [b], []
        while path[-1] != a:
            k, w = frm[path[-1]]
            path.append(k), ways.append(w)
        return path[::-1], ways[::-1]

    def tagged(self, path, ways):
        """Metre and tags for every piece of a path."""
        xy = np.array([self.place[k] for k in path])
        s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(xy, axis=0).T))])
        return xy, [[s[i], s[i + 1], self.ways[w]] for i, w in enumerate(ways)]


def limits(pieces):
    """[metre, km/h] wherever the limit changes. A piece without one keeps the last."""
    out, now = [], None
    for a, b, t in pieces:
        v = t.get("maxspeed")
        v = int(v) if v and v.isdigit() else (80 if t["highway"] == "motorway_link" else 50) if now is None else now
        if v != now:
            out.append([int(round(a)), v])
            now = v
    return out


def snapped(photo, line, a, b, rows, dark):
    """The read lines every STEP metres, moved onto the paint; and how much of them was seen."""
    rows = np.array(rows, float)
    u = np.unique(np.concatenate([np.arange(a, b, STEP), [b]])).astype(float)
    lines = np.column_stack([np.interp(u, rows[:, 0], rows[:, k]) for k in range(1, rows.shape[1])])
    if dark(0.5 * (a + b)) or b - a < 15:
        return u, lines, 0.0
    m = np.arange(a, b + 0.5, 0.5)
    want = np.column_stack([np.interp(m, u, lines[:, k]) for k in range(lines.shape[1])])
    o = np.arange(-2.2, 2.21, 0.1)
    seen = 0.0
    for k in range(lines.shape[1]):
        lat = want[:, k][:, None] + o[None]
        p = line.at(np.repeat(m[:, None], len(o), 1).ravel(), lat.ravel())
        g = photo.sample(p[:, 0], p[:, 1]).mean(1).reshape(len(m), len(o))
        g = g - np.median(g, axis=1, keepdims=True)
        g = np.clip(gaussian_filter1d(g, 1.0, axis=1) - gaussian_filter1d(g, 6.0, axis=1), -10, 25)
        g = gaussian_filter1d(g, 16.0, axis=0, mode="nearest")              # over about 16 m along
        mid = np.abs(o) < 0.65
        gm, om = g[:, mid] - 2.0 * (o[mid] / 0.65) ** 2, o[mid]
        best = gm.argmax(1)
        shift, sure = om[best], np.clip((gm.max(1) - 2.5) / 6.0, 0, 1)
        weight = gaussian_filter1d(sure, 20.0, mode="nearest")
        move = gaussian_filter1d(shift * sure, 20.0, mode="nearest") / np.maximum(weight, 0.15)
        lines[:, k] += np.interp(u, m, move)
        seen += sure.mean() / lines.shape[1]
    # No two lines may have been drawn to the same paint.
    for k in range(1, lines.shape[1]):
        least = np.minimum(1.0, np.interp(u, rows[:, 0], rows[:, k + 1] - rows[:, k]))
        lines[:, k] = np.maximum(lines[:, k], lines[:, k - 1] + least)
    return u, lines, seen


def strip_kerbs(line, ours):
    """The kerbs of the raised strip between the two directions (median.json, from measure_median.py) as one of the two
    carriageways sees them: for every piece the metres along `line` and how far right of it the kerb stands."""
    f, out = os.path.join(HERE, "median.json"), []
    if os.path.exists(f):
        d = json.load(open(f, encoding="utf-8"))
        for q in d["pieces"]:
            left = np.array(q["right"]) - d["kerb_m"] if line is ours else np.array(q["left"]) + d["kerb_m"]
            u, lat = line.put(ours.at(q["at"], -left))
            k = np.argsort(u)
            out.append((u[k], lat[k] + .05))
    return out


def beside_strip(parts, kerbs):
    """Lanes keep off that strip: the line nearest to it moves to its kerb, and a turning lane begins or ends only where
    there is room for a car."""
    out = []
    for a, b, names, u, lines, toward, own in parts:
        read, lines = lines, lines.copy()
        for ku, kl in kerbs:
            m = (u > ku[0] - 3) & (u < ku[-1] + 3)
            if m.any() and not toward:
                lines[m, 0] = np.maximum(lines[m, 0], np.interp(u, ku, kl)[m])
                if not names[0].startswith("l"):
                    lines[m, 1] = np.maximum(lines[m, 1], lines[m, 0] + 2.5)
        cut = [(a, b, names, slice(None), 0)]
        slim = (lines[:, 1] - lines[:, 0] < 2.2) & (lines[:, 0] > read[:, 0] + .1)
        if names[0].startswith("l") and slim.any() and not slim.all():
            k = np.flatnonzero(~slim)
            first, last = k[0], k[-1]
            cut = [(u[first], u[last], names, slice(first, last + 1), 0)]
            if first:
                cut.insert(0, (a, u[first], names[1:], slice(0, first + 1), 1))
            if last < len(u) - 1:
                cut.append((u[last], b, names[1:], slice(last, None), 1))
            print(f"  turning lane {names[0]} at {a:.0f}-{b:.0f} only from {u[first]:.0f} to {u[last]:.0f}, beside the strip")
        for a_, b_, n, k, skip in cut:
            now = lines[k, skip:]
            out.append([a_, b_, n, u[k], now, toward, own if toward else now])
    return out


def lanes_of(parts):
    """Lanes that go on under the same name in the next part, across the junction between them.
    parts: [from, to, names, metres, lines] in the direction of travel. Gives {name, from, to, u, lat, wide}."""
    out, open_ = [], {}
    for a, b, names, u, lines in parts:
        now = {}
        for k, name in enumerate(names):
            lane = open_.get(name)
            if lane is None:
                lane = {"name": name, "u": [], "lat": [], "wide": []}
                out.append(lane)
            lane["u"] += list(u)
            lane["lat"] += list((lines[:, k] + lines[:, k + 1]) / 2)
            lane["wide"] += list(lines[:, k + 1] - lines[:, k])
            now[name] = lane
        open_ = now
    for lane in out:
        u, i = np.unique(np.array(lane["u"]), return_index=True)
        lane["u"], lane["lat"], lane["wide"] = u, np.array(lane["lat"])[i], np.array(lane["wide"])[i]
    return out


def every_step(lane, a=None, b=None):
    """The middle of a lane at every STEP metres, without corners where the photo's lines have one."""
    a, b = int(np.ceil(lane["u"][0])) if a is None else a, int(np.floor(lane["u"][-1])) if b is None else b
    m = np.arange(a, b + 1)
    lat = gaussian_filter1d(np.interp(m, lane["u"], lane["lat"]), 7.0, mode="nearest")
    n = max(int(np.ceil((b - a) / STEP)), 1)
    return a, b, np.interp(a + np.arange(n + 1) * STEP, m, lat), float(np.median(lane["wide"]))


KINDS = {"l": "left", "r": "right", "b": "bus"}


def height(lines, tubes, ours, zo, bank, width):
    """The height of every line from the laser points of the ground class on it, as for the drive itself (road.py)."""
    keep = os.path.join(OUT, "lane_points.npz")
    all_xy = np.concatenate([l.xy for l in lines])
    key = np.array([len(all_xy), round(float(all_xy.sum()), 1)])
    if not os.path.exists(keep) or not np.allclose(np.load(keep)["key"], key):
        import laspy
        tree, got = cKDTree(all_xy), []
        for f in sorted(os.listdir(os.path.join(RAW, "gkot"))):
            if not f.endswith(".laz"):
                continue
            e, n = (int(v) * 1000 for v in f[3:-4].split("_"))
            if not ((all_xy[:, 0] > e - 5) & (all_xy[:, 0] < e + 1005) & (all_xy[:, 1] > n - 5) & (all_xy[:, 1] < n + 1005)).any():
                continue
            las = laspy.read(os.path.join(RAW, "gkot", f))
            m = np.asarray(las.classification) == 2
            p = np.column_stack([np.asarray(las.x)[m], np.asarray(las.y)[m], np.asarray(las.z)[m]])
            p = p[tree.query(p[:, :2], distance_upper_bound=3.0, workers=2)[0] < 3.0]
            got.append(p)
            print(f"  {f}: {len(p)} points on the other roads", flush=True)
        np.savez(keep, p=np.concatenate(got), key=key)
    p = np.load(keep)["p"]
    tree = cKDTree(p[:, :2])
    from elevation import open_source
    cfg = json.load(open(os.path.join(HERE, "draft.json"), encoding="utf-8"))
    ground = open_source({"elevation": cfg["elevation"], "epsg": EPSG}, RAW)
    out = []
    for l, tube in zip(lines, tubes):
        z = np.full(len(l), np.nan)
        for i, near in enumerate(tree.query_ball_point(l.xy, 3.0)):
            if len(near) > 12:
                z[i] = np.median(p[near, 2])
        # On our own road: its surface, also under what lies over it.
        u, lat = ours.put(l.xy)
        i = np.clip(np.round(u).astype(int), 0, len(ours) - 1)
        near = np.hypot(*(ours.xy[i] - l.xy).T)
        on = near < width[i] / 2 + 0.5
        if l is not lines[0]:                          # a side road only where it parts from it; further on it may lie over or under
            u = np.arange(len(l))
            on &= np.minimum(u, len(l) - 1 - u) < 95
        z[on] = (zo[i] + lat * np.tan(bank[i]))[on]
        for a, b in tube:                             # there the points lie on the hill above
            z[max(int(a) - 8, 0):int(b) + 9] = np.nan
        # What lies over the road was measured in its place: a step no road climbs.
        known = np.isfinite(z)
        s = np.arange(len(z))
        full = np.interp(s, s[known], z[known])
        flat = median_filter(full, 201, mode="nearest")
        for _ in range(12):                          # a smooth road that heeds the points near it and not the others
            w = known / (1 + ((full - flat) / 0.6) ** 2) ** 2 + 1e-9
            flat = gaussian_filter1d(full * w, 25.0, mode="nearest") / gaussian_filter1d(w, 25.0, mode="nearest")
        known &= (np.abs(full - flat) < 1.0) | on
        for k in np.flatnonzero(~known):             # a little more on each side of it
            known[max(k - 4, 0):k + 5] &= on[max(k - 4, 0):k + 5]
        z = np.interp(s, s[known], z[known])
        known[[0, -1]] = True
        pad = 40                                       # carry() looks 25 m back and on
        z = np.concatenate([np.full(pad, z[0]), z, np.full(pad, z[-1])])
        known = np.concatenate([np.ones(pad, bool), known, np.ones(pad, bool)])
        z = carry(z, known)[pad:-pad]
        out.append(gaussian_filter1d(z, 6.0, mode="nearest"))
        g = np.gradient(out[-1])
        print(f"  {len(l)} m, laser on {known[pad:-pad].mean() * 100:.0f} %, {out[-1].min():.1f} to {out[-1].max():.1f} m, steepest {np.abs(g).max() * 100:.1f} % at {np.abs(g).argmax()}")
    return out


def main():
    road = np.load(os.path.join(OUT, "road.npz"))
    info = json.load(open(os.path.join(OUT, "road.json"), encoding="utf-8"))
    read = json.load(open(os.path.join(HERE, "lanes_read.json"), encoding="utf-8"))
    ox, oy = info["origin"]["easting"], info["origin"]["northing"]
    ours, at = Line(road["line"]), road["at"]
    photo, net = Photo(), Map()

    # The opposite way. It was read along the map's line rounded over 5 m; the game gets a smoother one.
    path, ways = net.across(ours)
    r = json.load(open(os.path.join(RAW, "osm", "route.json")))
    taken = {"ours": set(r["ways"]), "opposite": set(ways)}
    raw, pieces = net.tagged(path, ways)
    s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(raw, axis=0).T))])
    m = np.arange(0, s[-1])
    xy = np.column_stack([gaussian_filter1d(np.interp(m, s, raw[:, k]), 5, mode="nearest") for k in (0, 1)])
    seen_on = Line(xy)

    covered = info["covered"]
    dark = lambda d: any(a - 5 < d < b + 5 for a, b, *_ in covered)
    metre = lambda line, at: float(line.put(np.column_stack([np.interp([at], s, raw[:, k]) for k in (0, 1)]))[0][0])
    raw_dark = [[a, b] for a, b, t in pieces if t.get("tunnel") == "yes"]
    dark_o = [[metre(seen_on, a), metre(seen_on, b)] for a, b in raw_dark]
    parts, score = {"ours": [], "opposite": []}, []
    for a, b, names, rows in read["ours"]:
        left, _, right = names.partition("|") if "|" in names else ("", "", names)
        left, right = left.split(), right.split()
        u, lines, q = snapped(photo, ours, a, b, rows, dark)
        score.append(q)
        parts["ours"].append([a, b, right, u, lines[:, len(left):], left, lines])
        if left:
            # The same lines as those who come see them: their left is our right.
            w = [seen_on.put(ours.at(u, lines[:, k])) for k in range(len(left), -1, -1)]
            uo = np.mean([q[0] for q in w], axis=0)
            order = np.argsort(uo)
            parts["opposite"].append([uo.min(), uo.max(), left[::-1], uo[order], np.column_stack([q[1] for q in w])[order], [], None])
    for a, b, names, rows in read["opposite"]:
        u, lines, q = snapped(photo, seen_on, a, b, rows, lambda d: any(i - 5 < d < j + 5 for i, j in dark_o))
        score.append(q)
        parts["opposite"].append([a, b, names.split(), u, lines, [], lines])
    parts["opposite"].sort(key=lambda p: p[0])
    print(f"  paint seen under {np.mean(score) * 100:.0f} % of the read lines")

    # The smoother line of the opposite way, through the middle of what goes on there.
    soft = Line(resample(smooth_path(xy, np.full(len(xy), 0.004), 1000.0), 1.0))
    dark_o = [[metre(soft, a), metre(soft, b)] for a, b in raw_dark]
    pieces = [[metre(soft, a), metre(soft, b), t] for a, b, t in pieces]
    moved = []
    for p in parts["opposite"]:
        w = [soft.put(seen_on.at(p[3], p[4][:, k])) for k in range(p[4].shape[1])]
        u = np.maximum.accumulate(np.mean([q[0] for q in w], axis=0) + np.arange(len(p[3])) * 1e-6)
        moved.append([u[0], u[-1], p[2], u, np.column_stack([q[1] for q in w]), [], p[6]])
    kerbs = {"ours": strip_kerbs(ours, ours), "opposite": strip_kerbs(soft, ours)}
    parts["opposite"], parts["ours"] = beside_strip(moved, kerbs["opposite"]), beside_strip(parts["ours"], kerbs["ours"])

    roads = [{"name": "ours", "line": ours, "lanes": lanes_of([p[:5] for p in parts["ours"]])},
             {"name": "opposite", "line": soft, "lanes": lanes_of([p[:5] for p in parts["opposite"]])}]
    d_of = lambda v: float(np.abs(at - v).argmin())
    # Speed limits along ours from the map's route.
    en = np.array(r["en"])
    s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(en, axis=0).T))])
    roads[0]["limit"] = limits([[d_of(s[i]), d_of(s[i + 1]), net.ways[w]] for i, w in enumerate(r["ways"])])
    roads[1]["limit"] = limits(pieces)
    roads[0]["covered"] = [[a, b] for a, b, *_ in covered]
    roads[1]["covered"] = dark_o

    # The roads that leave and join. Each begins (or ends) with a piece of the lanes it belongs to.
    for side in SIDE:
        home = next(q for q in roads if q["name"] == side["of"])
        lanes = [next(l for l in home["lanes"] if l["name"] == n and l["u"][0] - 40 <= side["at"] <= l["u"][-1] + 40) for n in side["lanes"]]
        at_ = min(l["u"][-1] for l in lanes) if side["leaves"] else max(l["u"][0] for l in lanes)
        if "through" in side:
            at_ = side["at"]
            for l in home["lanes"]:
                if any(l is q for q in lanes) or l["name"] in side["ends"] and l["u"][0] < at_ < l["u"][-1]:
                    l["to"] = at_
        side["at"] = int(at_) if side["leaves"] else int(np.ceil(at_))
        sign = 1 if side["leaves"] else -1
        u = side["at"] - sign * np.arange(80, -1, -1.0) if side["leaves"] else side["at"] + np.arange(80, -1, -1.0)
        mid = np.mean([np.interp(u, l["u"], l["lat"]) for l in lanes], axis=0)
        # Lanes that begin or end right there are carried on straight.
        head = home["line"].at(np.clip(u, 0, len(home["line"]) - 1), mid)
        way = head[-1] - head[-12]
        way /= np.hypot(*way)
        if "through" in side:
            head = np.vstack([head, home["line"].at(*np.array(side["through"]).T)])
        web = Map("area.json", ROADS + ("unclassified",)) if side.get("small") else net
        path, ways = web.straight(head[-1] + way * (0 if "through" in side else 15), way, side["length"], web.go if side["leaves"] else web.back, taken[side["of"]])
        far, pieces = web.tagged(path, ways)
        ahead = (far - head[-1]) @ way
        keep = np.arange(len(far)) >= np.argmax(ahead > (12 if "through" in side else 25))
        line = resample(np.concatenate([head, far[keep]]), 1.0)
        fixed = np.where(np.arange(len(line)) < 75, 1.0, 0.004)
        line = smooth_path(line, fixed, 1000.0)
        lim = [int(v) for v in [pieces[len(pieces) // 2][2].get("maxspeed", "")] if v.isdigit()] or [60]
        if not side["leaves"]:
            line = line[::-1].copy()
        l = Line(resample(line, 1.0))
        spread = [(k - (len(lanes) - 1) / 2) * (3.7 if lim[0] > 60 else 3.3) for k in range(len(lanes))]
        join = 80 if side["leaves"] else len(l) - 81            # where it parts from the lanes it shares
        q = {"name": side["name"], "line": l, "limit": [[0, lim[0]]], "covered": [], "lanes": []}
        for k, lane in enumerate(lanes):
            q["lanes"].append({"name": lane["name"], "u": np.array([0.0, 80, 160, len(l) - 1]), "lat": spread[k] + side.get("aside", 0.0) * np.array([0, 0, 1, 1.0]), "wide": np.full(4, 3.5)})
            if side["leaves"]:
                lane["next"] = [side["name"], lane["name"], join]
            else:
                q["lanes"][-1]["next"] = [side["of"], lane["name"], side["at"]]
                q["lanes"][-1]["to"] = join
        if side["leaves"]:
            for lane in q["lanes"]:
                lane["from"] = join
        # In a tunnel or under a bridge there is nothing to be seen of the light, so their own lamps are on.
        q["covered"] = [[int(a), int(b)] for a, b, t in pieces if t.get("tunnel") == "yes"]
        roads.append(q)

    zs = height([q["line"] for q in roads[1:]], [q["covered"] for q in roads[1:]], ours, road["z"], np.radians(road["bank"]), road["width"])
    doc = {"_about": "Lanes and other roads, made by tools/trackbuilder/ljubljana/build_lanes.py, described in docs/TRACK_PIPELINE.md", "step": STEP, "roads": [], "paint": {}}
    names = [q["name"] for q in roads]
    for i, q in enumerate(roads):
        e = {"name": q["name"], "limit": q["limit"], "covered": joined(q["covered"])}
        if i:
            l = q["line"]
            n = int((len(l) - 1) // STEP)
            k = np.arange(n + 1) * STEP
            e["x"], e["z"] = np.round(l.xy[k, 0] - ox, 2).tolist(), np.round(oy - l.xy[k, 1], 2).tolist()
            e["y"] = np.round(zs[i - 1][k], 2).tolist()
        e["lanes"] = []
        top = (len(q["line"]) - 1) // STEP * STEP
        for lane in q["lanes"]:
            a, b, lat, wide = every_step(lane, lane.get("from"), min(lane.get("to", int(lane["u"][-1])), top))
            if b - a < 12:
                continue
            for ku, kl in kerbs.get(q["name"], []):          # no car's side over the kerb of the strip
                m = a + np.arange(len(lat)) * STEP
                on = (m > ku[0] - 3) & (m < ku[-1] + 3)
                lat[on] = np.maximum(lat[on], np.interp(m[on], ku, kl) + wide / 2)
            f = {"name": lane["name"], "kind": KINDS.get(lane["name"][0], "on"), "from": a, "to": b, "wide": round(wide, 1), "lat": np.round(lat, 2).tolist()}
            if "next" in lane:
                f["next"] = [names.index(lane["next"][0]), lane["next"][1], int(lane["next"][2])]
            e["lanes"].append(f)
        doc["roads"].append(e)
    doc["crossings"] = crossings(roads, zs, road, doc)
    # Where the player's metre lies along the opposite way.
    u, _ = soft.put(ours.xy[::50])
    u = np.minimum.accumulate(u)
    doc["beside"] = {"every": 50, "opposite": np.round(u).astype(int).tolist()}
    # Where a raised strip parts the two directions: from and to in metres of the drive, the gaps are open. And its edges,
    # kerb included, in metres left of the drive's middle, every so many metres.
    f = os.path.join(HERE, "median.json")
    if os.path.exists(f):
        d = json.load(open(f, encoding="utf-8"))
        doc["strip"] = [[round(q["at"][0] - d["kerb_m"]), round(q["at"][-1] + d["kerb_m"])] for q in d["pieces"]]
        doc["strip_edges"] = []
        for q, (a, b) in zip(d["pieces"], doc["strip"]):
            m = np.append(np.arange(a, b, STEP), b)
            doc["strip_edges"].append({"at": m.tolist(), "right": np.round(np.interp(m, q["at"], q["right"]) - d["kerb_m"], 2).tolist(), "left": np.round(np.interp(m, q["at"], q["left"]) + d["kerb_m"], 2).tolist()})
    # The lines themselves, for the paint. Ours: with those of the lanes that come towards us, where they share the road.
    for name in ("ours", "opposite"):
        out = []
        for p in parts[name]:
            if p[6] is None:
                continue
            u, lines = p[3], p[6] if name == "ours" else p[4]
            out.append({"from": round(float(p[0]), 1), "to": round(float(p[1]), 1), "toward": p[5], "lanes": p[2],
                        "at": np.round(u, 1).tolist(), "lines": np.round(lines.T, 2).tolist()})
        doc["paint"][name] = out
    with open(os.path.join(PACKAGE, "lanes.json"), "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))
    print("  lanes.json: %.0f kB" % (os.path.getsize(os.path.join(PACKAGE, "lanes.json")) / 1000))
    for q in doc["roads"]:
        print("  %-24s %s" % (q["name"], " ".join(f"{l['name']}:{l['from']}-{l['to']}" for l in q["lanes"] if l["kind"] == "on")))
    if "--check" in sys.argv:
        check(sys.argv[sys.argv.index("--check") + 1], photo, roads, doc, parts)


def joined(spans):
    out = []
    for a, b in sorted([int(round(a)), int(round(b))] for a, b in spans):
        if out and a <= out[-1][1] + 5:
            out[-1][1] = max(b, out[-1][1])
        else:
            out.append([a, b])
    return out


def crossings(roads, zs, road, doc):
    """Where the lanes of two roads cross on the same level, or come too close,
    then with the length of that: [road, lane, metre, road, lane, metre]."""
    ways = []
    for i, e in enumerate(doc["roads"]):
        z = road["z"] if i == 0 else zs[i - 1]
        for l in e["lanes"]:
            if l["kind"] == "on":
                u = np.minimum(l["from"] + np.arange(len(l["lat"])) * STEP, len(roads[i]["line"]) - 1)
                ways.append((i, l["name"], u, roads[i]["line"].at(u, np.array(l["lat"])), z[np.minimum(u, len(z) - 1).astype(int)]))
    out = []
    for n, (i, a, ua, pa, za) in enumerate(ways):
        for j, b, ub, pb, zb in ways[n + 1:]:
            if i == j:
                continue
            had = len(out)
            da, db = np.diff(pa, axis=0), np.diff(pb, axis=0)
            for k in range(len(da)):
                near = np.flatnonzero(np.abs(pb[:-1] - pa[k]).max(axis=1) < 12)
                w = pb[near] - pa[k]
                det = da[k, 0] * db[near, 1] - da[k, 1] * db[near, 0]
                det = np.where(np.abs(det) < 1e-9, np.nan, det)
                s = (w[:, 0] * db[near, 1] - w[:, 1] * db[near, 0]) / det
                t = (w[:, 0] * da[k, 1] - w[:, 1] * da[k, 0]) / det
                for m in np.flatnonzero((s >= 0) & (s < 1) & (t >= 0) & (t < 1)):
                    q = near[m]
                    steep = abs(det[m]) / np.hypot(*da[k]) / np.hypot(*db[q])
                    if abs(za[k] - zb[q]) < 3 and steep > 0.2:       # not where one goes on as the other
                        out.append([i, a, int(ua[k] + s[m] * STEP), j, b, int(ub[q] + t[m] * STEP)])
                        print("  crossing", out[-1])
            # Where one of them parts and they are for a moment too close for two cars side by side.
            if len(out) == had and min(i, j) < 2 <= max(i, j) and a != b:
                apart = np.hypot(*(pa[:, None] - pb[None]).transpose(2, 0, 1)) + 99 * (np.abs(za[:, None] - zb[None]) > 3)
                q = apart.argmin(axis=1)
                near = np.flatnonzero(apart.min(axis=1) < 2.75)
                if len(near) and apart.min() > 0.6:
                    k, q = near[0], q[near[0]]
                    out.append([i, a, int(ua[k]), j, b, int(ub[q]), int(ua[near[-1]] - ua[k])])
                    print("  close", out[-1], "%.1f m" % apart[k, q])
    return out


def check(folder, photo, roads, doc, parts):
    from PIL import Image, ImageDraw
    Q, R, H = 6, 250, 15
    os.makedirs(folder, exist_ok=True)
    for q, e in zip(roads, doc["roads"]):
        rows, k = [], 0
        for a in range(0, len(q["line"]) - 1, R):
            im = Image.fromarray(np.clip(photo.strip(q["line"], a, a + R, Q, H) * 1.15, 0, 255).astype(np.uint8))
            d = ImageDraw.Draw(im)
            for p in parts.get(q["name"], []):
                lines = p[6] if q["name"] == "ours" else p[4]
                for j in range(lines.shape[1]):
                    pts = [((u - a) * Q, (v + H) * Q) for u, v in zip(p[3], lines[:, j])]
                    d.line(pts, fill=(255, 0, 255))
            for lane in e["lanes"]:
                pts = [((lane["from"] + i * STEP - a) * Q, (v + H) * Q) for i, v in enumerate(lane["lat"])]
                d.line(pts, fill={"on": (0, 255, 0), "bus": (255, 200, 0)}.get(lane["kind"], (0, 200, 255)), width=1)
                for x, y in pts[2::8]:
                    d.text((x, y - 5), lane["name"], fill=(255, 255, 0))
            for s in range(a, a + R, 50):
                d.text(((s - a) * Q + 2, 0), str(s), fill=(255, 255, 0))
            rows += [np.asarray(im), np.zeros((3, R * Q, 3), np.uint8)]
            if len(rows) == 14 or a + R >= len(q["line"]) - 1:
                Image.fromarray(np.vstack(rows)).save(os.path.join(folder, f"{q['name'].replace(' ', '_')}_{k:02d}.png"))
                rows, k = [], k + 1


if __name__ == "__main__":
    main()
