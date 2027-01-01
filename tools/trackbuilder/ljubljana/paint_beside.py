"""White lines on the roads beside the drive, from the map's lanes, crossings and parking spaces, and from beside.txt."""
from common import *
import numpy as np
import shapely
import shapely.affinity
from scipy.spatial import cKDTree
from shapely import LineString, Point
from map_shapes import GRID

TOWN = {"primary", "secondary", "primary_link", "secondary_link", "tertiary", "tertiary_link"}
FAST = {"motorway", "motorway_link", "trunk", "trunk_link"}


def dashes(l, off, width, on, gap):
    q = l.offset_curve(-off) if abs(off) > .01 else l
    out = []
    for q in shapely.get_parts(q):
        if not gap:
            out.append(q.buffer(width / 2, cap_style="flat"))
            continue
        for a in np.arange(gap / 2, q.length - on, on + gap):
            out.append(shapely.ops.substring(q, a, a + on).buffer(width / 2, cap_style="flat"))
    return out


SMALL = {"service"}


def laid(shapes, at, way):
    """Flat shapes given in metres ahead and to the left, put on the ground at a place, facing a way."""
    way = np.asarray(way, float) / max(np.hypot(*way), 1e-9)
    left = np.array([-way[1], way[0]])
    return [shapely.make_valid(shapely.Polygon(np.asarray(at) + np.outer([v[0] for v in q], way) + np.outer([v[1] for v in q], left))) for q in shapes]


def bicycle():
    """The sign on a cycle track, 1.6 m long as one rides over it."""
    ring = lambda y: Point(0, y).buffer(.27, quad_segs=3).difference(Point(0, y).buffer(.20, quad_segs=3))
    bars = [[(0, -.42), (.42, -.2)], [(.42, -.2), (0, .02)], [(0, .02), (.48, .28)], [(.42, -.2), (.48, .28)], [(0, .42), (.62, .26)], [(.62, .26), (.62, .42)], [(.42, -.2), (.54, -.26)], [(.54, -.38), (.54, -.14)]]
    g = shapely.union_all([ring(-.42), ring(.42)] + [LineString(b).buffer(.03, cap_style="square") for b in bars])
    return shapely.affinity.scale(g, 1.5, .8, origin=(0, 0))


def cycle_signs(s, zone):
    """A bicycle on every cycle track, now and then."""
    sign, out = bicycle(), []
    for p, off in s["cycles"]:
        l = LineString(p)
        for d in np.arange(12.0, l.length - 4, 85.0):
            a, b = (np.array(l.interpolate(v).coords[0]) for v in (d - .5, d + .5))
            way = (b - a) / max(np.hypot(*(b - a)), 1e-6)
            m = (a + b) / 2 + np.array([-way[1], way[0]]) * off
            if zone.contains(Point(m)):
                turned = shapely.affinity.affine_transform(sign, [way[0], -way[1], way[1], way[0], m[0], m[1]])
                out += [g for g in shapely.get_parts(turned) if g.geom_type == "Polygon"]
    return out


def next_way(s):
    out = {}
    for w in s["ways"]:
        for e in (0, -1):
            out.setdefault(tuple(np.round(w["line"][e], 1)), []).append((w, e))
    return out


class Oncoming:
    """The carriageway across the raised strip (median.json): its lane lines and arrows by the lanes that build_lanes.py read
    off the photo, not by the map, which has only their number."""

    def __init__(self, R):
        import json, os
        from scipy.spatial import cKDTree
        f = os.path.join(HERE, "median.json")
        self.band = None
        if not os.path.exists(f):
            return
        q = json.load(open(f, encoding="utf-8"))["pieces"]
        gap = [k for k in range(1, len(q)) if q[k]["at"][0] - q[k - 1]["at"][-1] > 500]
        q = q[:gap[0]] if gap else q                               # Zaloska; in the other streets the map's lanes will do
        a, b = int(q[0]["at"][0]), int(q[-1]["at"][-1])
        L = json.load(open(os.path.join(HERE, "..", "..", "..", "data", "tracks", "ljubljana", "lanes.json"), encoding="utf-8"))
        road = next(v for v in L["roads"] if v["name"] == "opposite")
        self.step, self.lanes, self.parts = L["step"], road["lanes"], L["paint"]["opposite"]
        self.p = np.column_stack([road["x"], -np.array(road["z"])])
        t = np.gradient(self.p, axis=0)
        t /= np.hypot(*t.T)[:, None]
        self.right = np.column_stack([t[:, 1], -t[:, 0]])
        i = cKDTree(self.p).query(R.p[[b, a]])[1] * self.step
        self.a, self.b = float(i[0]), float(i[1])                    # its own metres run against those of the drive
        u = np.arange(self.a, self.b, self.step)
        self.band = shapely.make_valid(shapely.Polygon(np.vstack([self.at(u, np.full(len(u), -5.5)), self.at(u[::-1], np.full(len(u), 6.5))])))
        shapely.prepare(self.band)

    def at(self, u, lat):
        s = np.arange(len(self.p)) * self.step
        P, N = (np.column_stack([np.interp(u, s, v[:, k]) for k in (0, 1)]) for v in (self.p, self.right))
        return P + N * np.asarray(lat, float)[:, None]

    def lines(self):
        out = []
        for q in self.parts:
            if q["to"] < self.a or q["from"] > self.b:
                continue
            ends = not any(0 <= v["from"] - q["to"] < 8 for v in self.parts if v is not q)
            for lat in q["lines"][1:-1]:
                u = np.array(q["at"])
                m = np.unique(np.concatenate([np.arange(u[0], u[-1], 2.0), [u[-1]]]))
                l = LineString(self.at(m, np.interp(m, u, lat)))
                solid = min(28.0, l.length / 2) if ends and len(q["lanes"]) > 2 else 0.0
                out += dashes(shapely.ops.substring(l, 0, l.length - solid), 0, .12, 5, 5)
                if solid:
                    out.append(shapely.ops.substring(l, l.length - solid, l.length).buffer(.06, cap_style="flat"))
        return out

    def fit(self, p):
        """A place for an arrow: the middle of the lane it is nearest to."""
        if self.band is None or not self.band.contains(Point(p)):
            return p
        i = int(np.argmin(np.hypot(*(self.p - p).T)))
        lat = float((p - self.p[i]) @ self.right[i])
        u = i * self.step
        mid = [np.interp(u, l["from"] + np.arange(len(l["lat"])) * self.step, l["lat"]) for l in self.lanes if l["from"] - 9 <= u <= l["to"] + 9]
        near = min(mid, key=lambda v: abs(v - lat), default=lat)
        return p + self.right[i] * (near - lat) if abs(near - lat) < 1.9 else p


STOPS = []                           # from a stop line to behind its crossing: no lane line goes there


def arrows_and_stops(s, zone, across, own=(), gone=(), over=()):
    """Arrows by the map's turn lanes and a stop line where such a street ends at a junction."""
    from build_paint import arrow
    joined, out = next_way(s), []
    # Zebras by hand count like those of the map; where the map's own is not painted, rows of blocks lie as far as 3 m before it.
    cross = [LineString(c[0]) for c in s["crossings"]] + list(own)
    before_it = [6.2 if any(l.distance(q) < 1.5 for q in gone) else 3.4 for l in cross[:len(s["crossings"])]] + [3.4] * len(own)
    painted = shapely.STRtree(list(over))
    tree = shapely.STRtree(cross)
    for w in s["ways"]:
        if w["inside"] > .8 or w["kind"] in SMALL or w["bridge"] and w["kind"] in FAST:
            continue
        for forward, turn in ((True, w.get("turn")), (False, w.get("turn_back"))):
            if not turn:
                continue
            p = w["line"] if forward else w["line"][::-1]
            # The same lanes go on in the next piece of the street: its end is not the junction.
            on = [v for v, e in joined[tuple(np.round(p[-1], 1))] if v is not w and turn in (v.get("turn"), v.get("turn_back"))]
            if on or not zone.intersects(LineString(p)):
                continue
            l = LineString(p)
            before, used = l, [w]
            for _ in range(2):                              # some pieces before it, for the second row of arrows
                prev = [(v, e) for v, e in joined[tuple(np.round(np.array(before.coords)[0], 1))] if not any(v is u for u in used) and turn in (v.get("turn"), v.get("turn_back")) and before.length < 70]
                if len(prev) != 1:
                    break
                used.append(prev[0][0])
                q = prev[0][0]["line"] if prev[0][1] == -1 else prev[0][0]["line"][::-1]
                before = LineString(np.vstack([q[:-1], np.array(before.coords)]))
            l = before
            lanes = turn.split("|")
            n = int(w["lanes"]) or len(lanes)
            each = 3.1
            at = l.length - 9.0
            hits = [l.project(q) - before_it[j] for j in tree.query(l.buffer(1)) for q in [l.intersection(cross[j])] if q.geom_type == "Point" and l.length - l.project(q) < 40]
            stop = min(hits) if hits else at
            if stop < 8:
                continue
            first = -n / 2 * each if w["oneway"] else 0.0 if forward and n == 2 * len(lanes) else n / 2 * each - len(lanes) * each
            place = lambda d, off: (np.array(l.interpolate(d).coords[0]), np.array(l.interpolate(min(d + 1, l.length)).coords[0]) - np.array(l.interpolate(max(d - 1, 0)).coords[0]), off)
            q, way, _ = place(stop, 0)
            # Where the street only goes on with other arrows nobody stops.
            if hits or len(joined[tuple(np.round(p[-1], 1))]) != 2:
                deep = 5.7 if not hits else min(8.5, 2.3 + max(before_it[j] for j in tree.query(l.buffer(1), predicate="intersects")))
                STOPS.extend(laid([[(0, .2 - first), (deep, .2 - first), (deep, -first - len(lanes) * each - .2), (0, -first - len(lanes) * each - .2)]], q, way))
                out += laid([[(0, -first), (.5, -first), (.5, -first - len(lanes) * each), (0, -first - len(lanes) * each)]], q, way)
            for k, lane in enumerate(lanes):
                got = lane.split(";")
                kind = "".join(c for c, names in (("L", ("left", "slight_left", "sharp_left")), ("R", ("right", "slight_right", "sharp_right")), ("S", ("through",))) if any(g in names for g in got))
                if not kind:
                    kind = {"merge_to_left": "ML", "merge_to_right": "MR"}.get(lane, "")
                if not kind:
                    continue
                for d in (stop - 9.0, stop - 36.0):
                    if d > 3:
                        q, way, _ = place(d, 0)
                        left = np.array([-way[1], way[0]]) / np.hypot(*way)
                        made = laid(arrow(kind), across.fit(q - left * (first + (k + .5) * each)), way)
                        if not any(len(painted.query(g, predicate="intersects")) for g in made):      # never on a zebra
                            out += made
    return out


def bus():
    """The word on the road at a bus stop, 4 m long as one drives over it."""
    B = [[(0, .72), (4, .72)], [(0, .72), (0, .36), (.5, .26), (1.5, .26), (2, .4), (2, .72)], [(2, .4), (2.5, .28), (3.5, .28), (4, .38), (4, .72)]]
    U = [[(4, .24), (.6, .24), (0, .1), (0, -.1), (.6, -.24), (4, -.24)]]
    S = [[(.6, -.3 + .02), (0, -.42), (0, -.6), (.6, -.74), (1.5, -.74), (2.5, -.28), (3.4, -.28), (4, -.42), (4, -.6), (3.4, -.74)]]
    g = shapely.union_all([LineString([(x / 4, y) for x, y in l]).buffer(.055, cap_style="square", join_style="mitre", mitre_limit=2) for l in B + U + S])
    return shapely.affinity.scale(g, 4, 1.3, origin=(0, 0))


def along_drive(R):
    """Gives places from metres of the drive and metres to the left of it."""
    at = np.arange(R.n)

    def put(m, off):
        m, off = np.asarray(m, float), np.asarray(off, float)[:, None]
        P = np.column_stack([np.interp(m, at, R.p[:, k]) for k in (0, 1)])
        return P - np.column_stack([np.interp(m, at, R.right[:, k]) for k in (0, 1)]) * off
    return put


def rows(letter):
    """The lines of beside.txt that begin with a letter, as numbers."""
    import os
    return [[float(v) for v in raw.split("#")[0].split()[1:]] for raw in open(os.path.join(HERE, "beside.txt"), encoding="utf-8") if raw.startswith(letter + " ")]


def bent(put, q):
    """A line through metre, left, metre, left ..."""
    return LineString(put(q[0::2], q[1::2]))


def zebra(l, half):
    return [shapely.ops.substring(l, a, a + .5).buffer(half, cap_style="flat") for a in np.arange(.25, l.length - .4, 1.0)]


def by_hand(R):
    """beside.txt: crossings as the photo has them (white), what is yellow at bus stops, and red bands for bicycles."""
    put = along_drive(R)
    white, yellow = [], []
    for q in rows("D"):
        l = bent(put, q)
        white += [shapely.ops.substring(l, a, a + .5).buffer(.25, cap_style="flat") for a in np.arange(.25, l.length - .4, 1.0)]
    for q in rows("Z"):
        white += zebra(bent(put, q[1:]), q[0] / 2)
    for q in rows("J"):
        yellow += dashes(bent(put, q), 0, .22, 1, 1)
    for q in rows("K"):
        yellow.append(bent(put, q).buffer(.13, cap_style="flat"))
    for m, near, far in rows("E"):
        yellow.append(bent(put, [m, near, m, far]).buffer(.25, cap_style="flat"))
    word = bus()
    for m, off in rows("O"):
        a, b = put([m + 2, m + 1], [off, off])                     # read by those who come towards the drive
        way = (b - a) / np.hypot(*(b - a))
        yellow += list(shapely.get_parts(shapely.affinity.affine_transform(word, [way[0], -way[1], way[1], way[0], a[0], a[1]])))
    return white, yellow


def red_bands(R):
    put = along_drive(R)
    return [bent(put, q[1:]).buffer(q[0] / 2, cap_style="flat", join_style="mitre") for q in rows("R")]


def red_on_drive():
    """The same bands on the drive itself, for its shader: metre at the drive's middle, metres further for each to the left, half the width."""
    out = []
    for q in rows("R"):
        at = lambda left: float(np.interp(left, *zip(*sorted(zip(q[2::2], q[1::2])))))
        out.append([round(at(0), 2), round((at(5) - at(-5)) / 10, 4), q[0] / 2])
    return out


def read_off(R):
    """beside.txt: hatched areas and arrows, bent along the drive."""
    import os
    from build_paint import arrow
    at = np.arange(R.n)

    def put(m, off):
        m, off = np.asarray(m, float), np.asarray(off, float)[:, None]
        P = np.column_stack([np.interp(m, at, R.p[:, k]) for k in (0, 1)])
        N = np.column_stack([np.interp(m, at, R.right[:, k]) for k in (0, 1)])
        return P - N * off
    out = []
    for raw in open(os.path.join(HERE, "beside.txt"), encoding="utf-8"):
        w = raw.split("#")[0].split()
        if not w:
            continue
        if w[0] == "H":
            q = np.array(w[1:], float).reshape(-1, 3)
            area = shapely.make_valid(shapely.Polygon(np.vstack([put(np.linspace(q[0, 0], q[-1, 0], 20), np.interp(np.linspace(q[0, 0], q[-1, 0], 20), q[:, 0], q[:, 1])),
                                                                 put(np.linspace(q[0, 0], q[-1, 0], 20), np.interp(np.linspace(q[0, 0], q[-1, 0], 20), q[:, 0], q[:, 2]))[::-1]])))
            sign = 1 if q[-1, 1] > 0 else -1
            for m in np.arange(q[0, 0] - 14, q[-1, 0] + 14, 2.9):
                hi, lo = q[:, 1].max() + 1, q[:, 2].min() - 1
                reach = (hi - lo) * .8 * sign
                bar = shapely.make_valid(shapely.Polygon(put([m, m + .8, m + .8 + reach, m + reach], [hi, hi, lo, lo]))).intersection(area)
                out += [g for g in shapely.get_parts(bar) if g.geom_type == "Polygon" and g.area > .3]
        elif w[0] == "B":                                  # a row of white blocks beside a crossing
            for m in np.arange(float(w[1]), float(w[2]), 1.0):
                out.append(shapely.Polygon(put([m, m + .5, m + .5, m], [float(w[3]) + .25] * 2 + [float(w[3]) - .25] * 2)))
        elif w[0] == "A":
            for v in w[2:]:
                kind, off = v.split("@")
                m, back = float(w[1]), kind[0] == "-"
                p = put([m, m + 1], [float(off)] * 2)
                out += laid(arrow(kind.lstrip("-")), p[0], (p[1] - p[0]) * (-1 if back else 1))
    return out


YELLOW = []                          # what beside() found to be yellow


def bus_lines(R, lines):
    """beside.txt, Y: where the dashes between two lanes of the other direction are a solid yellow line, since one of them is for buses."""
    stretches = [[float(v) for v in raw.split("#")[0].split()[1:]] for raw in open(os.path.join(HERE, "beside.txt"), encoding="utf-8") if raw.startswith("Y ")]
    if not stretches:
        return lines, []
    near = cKDTree(R.p)
    mids = np.array([q.centroid.coords[0] for q in lines]).reshape(-1, 2)
    i = near.query(mids)[1]
    left = -((mids - R.p[i]) * R.right[i]).sum(1)
    gone, yellow = np.zeros(len(lines), bool), []
    for a, b, lo, hi in stretches:
        m = np.flatnonzero((i >= a) & (i <= b) & (left >= lo) & (left <= hi))
        m = m[np.argsort(i[m])]
        gone[m] = True
        for run in np.split(m, np.flatnonzero(np.diff(i[m]) > 13) + 1):
            if len(run) > 1:
                yellow.append(LineString(mids[run]).buffer(.13, cap_style="flat"))
    return [q for q, g in zip(lines, gone) if not g], yellow


def more_bays(s, zone):
    """Bays of car parks for which the map knows the area but not every space."""
    free = shapely.STRtree(s["spaces"])
    solid = shapely.union_all([q for q in s["full"] + s["building"] if zone.intersects(q)])
    aisles = [LineString(w["line"]) for w in s["ways"] if w["kind"] == "service" and w["service"] == "parking_aisle"]
    atree, out = shapely.STRtree(aisles), []
    for park in s["park"]:
        if park.area < 120 or not zone.intersects(park) or sum(s["spaces"][j].intersection(park).area for j in free.query(park)) > park.area * .08:
            continue
        inside = park.difference(solid.intersection(park.envelope.buffer(1))).buffer(-.2)
        rows = []
        for j in atree.query(park):
            for l in shapely.get_parts(aisles[j].intersection(park)):
                if l.geom_type == "LineString" and l.length > 8:
                    rows += [(l, 2.75), (l, -2.75)]
        if not rows:
            r = np.array(park.minimum_rotated_rectangle.exterior.coords)
            e = np.hypot(*(r[1:] - r[:-1]).T)
            k = int(np.argmax(e[:2]))
            for i in ((k, k + 2) if min(e[:2]) > 15 else (k,)):
                rows.append((LineString(r[i:i + 2]), .3 if shapely.is_ccw(shapely.LinearRing(r)) else -.3))
        ticks = []
        for row, (l, off) in enumerate(rows):
            sign = 1 if off > 0 else -1
            for d in np.arange(1.0, l.length - .5, 2.5):
                p = np.array(l.interpolate(d).coords[0])
                w = np.array(l.interpolate(min(d + .5, l.length)).coords[0]) - np.array(l.interpolate(max(d - .5, 0)).coords[0])
                left = np.array([-w[1], w[0]]) / max(np.hypot(*w), 1e-6)
                tick = LineString([p + left * off, p + left * (off + sign * 4.8)])
                # Not across the lines of another row, nor closer to the one before than a car is wide, on the inside of a bend.
                if tick.intersection(inside).length > 4.2 and not any(tick.distance(q) < (1.9 if j == row else .02) and (j == row or abs(left @ v) < .96) for j, q, v in ticks):
                    ticks.append((row, tick, left))
                    out.append(tick.buffer(.06, cap_style="flat"))
    return out


def apart(ways, spots):
    """Takes out what two streets' lines have in each other's way: where the edge of a slip road runs on over the lanes it joins,
    and where the lane lines of two streets cross. ways: the painted ways, spots: [[number of its way, line, motorway], ...]."""
    area = {k: LineString(ways[k]["line"]).buffer(half, cap_style="flat") for k, half in {q[0]: q[3] for q in spots}.items()}
    keys = list(area)
    tree, lines = shapely.STRtree([area[k] for k in keys]), shapely.STRtree([q[1] for q in spots])
    out = []
    for n, (k, q, fast, _) in enumerate(spots):
        level = (ways[k]["bridge"], ways[k]["tunnel"])
        same = lambda j: j != k and (ways[j]["bridge"], ways[j]["tunnel"]) == level
        if fast:                                        # its own edge ends where the other's lanes begin
            over = [area[keys[j]].buffer(-.16) for j in tree.query(q, predicate="intersects") if same(keys[j]) and ways[keys[j]]["kind"] in FAST]
        else:
            over = [q.intersection(spots[j][1]).buffer(3.0) for j in lines.query(q, predicate="intersects") if same(spots[j][0])]
        rest = q.difference(shapely.union_all(over)) if over else q
        # A stub of a line between two others says nothing.
        out += [(k, v) for v in shapely.get_parts(rest) if v.geom_type == "Polygon" and (v.area > .25 or v.area > .6 * q.area)]
    return out


def beside(s, zone, R):
    """All white shapes near the drive, those on the ground and those on bridges; they still have to be cut to the paving."""
    ends = {}
    for w in s["ways"]:
        if w["kind"] in TOWN or w["kind"] in FAST or w["kind"] in ("residential", "unclassified"):
            for p in w["line"][[0, -1]]:
                ends.setdefault(tuple(np.round(p, 1)), []).append((w["kind"], w["name"]))
            for p in w["line"][1:-1]:
                ends.setdefault(tuple(np.round(p, 1)), []).extend([(w["kind"], w["name"])] * 2)
    town = [Point(p).buffer(9) for p, k in ends.items() if len(k) > 2 and any(v[0] in TOWN for v in k) and not any(v[0] in FAST for v in k)]
    bars, out, high = [], [], []
    for number, w in enumerate(s["ways"]):
        l = LineString(w["line"])
        begun, half = len(out), 0.0
        if w["inside"] > .8 or not zone.intersects(l) or l.length < 4:
            continue
        n = int(w["lanes"])
        if w["kind"] in FAST:
            each = 3.7 if w["kind"] == "motorway" else 3.6
            n = n or (2 if w["kind"] == "motorway" else 1)
            e = half = n * each / 2
            out += dashes(l, -e, .2, 1, 0) + dashes(l, e, .2, 1, 0)
            for k in range(1, n):
                out += dashes(l, -e + k * each, .15, 6, 12)
        elif w["kind"] in TOWN:
            n = n or 2
            each = 3.1
            half = n * each / 2
            new = []
            for k in range(1, n):
                middle = not w["oneway"] and k * 2 == n
                new += dashes(l, (k - n / 2) * each, .12, 5, 0 if middle and n > 2 else 5)
            tree = shapely.STRtree(town)
            for q in new:
                near = [town[j] for j in tree.query(q)]
                out.append(q.difference(shapely.union_all(near)) if near else q)
        out[begun:] = [(number, q, w["kind"] in FAST, half) for q in out[begun:]]
    across = Oncoming(R)
    if across.band is not None:
        out = [(k, v, fast, half) for k, q, fast, half in out for v in ([q] if s["ways"][k]["bridge"] or not across.band.intersects(q) else shapely.get_parts(q.difference(across.band))) if not v.is_empty]
    out = apart(s["ways"], out)
    high, out = [q for k, q in out if s["ways"][k]["bridge"]], [q for k, q in out if not s["ways"][k]["bridge"]]
    put = along_drive(R)
    none = [Point(put([q[0]], [q[1]])[0]) for q in rows("N")]
    white, yellow = by_hand(R)
    own = [bent(put, q[1:]) for q in rows("Z")]
    areas = [l.buffer(q[0] / 2, cap_style="flat") for l, q in zip(own, rows("Z"))]
    over = [bent(put, q[1:]).buffer(q[0] / 2 + .4, cap_style="flat") for q in rows("Z")] + [bent(put, q[1:]).buffer(q[0] / 2 + .4, cap_style="flat") for q in rows("R")]
    for line, kind, marks, hw, bike, width in sorted(s["crossings"], key=lambda q: q[1] != "traffic_signals"):
        if kind in ("unmarked", "no") or marks == "no" or hw == "cycleway":
            continue
        l = LineString(line)
        if any(l.distance(q) < 1.5 for q in none):
            continue
        area = l.buffer(2.0, cap_style="flat")
        near = [q for q in areas if q.intersects(area)]          # where two meet at a corner only one is painted
        bars += [q for q in zebra(l, 2.0) if not any(q.intersection(v).area > .02 for v in near)]
        areas.append(area)
        over.append(l.buffer(2.4, cap_style="flat"))
    global YELLOW
    out, YELLOW = bus_lines(R, out)
    YELLOW = YELLOW + yellow
    marks = arrows_and_stops(s, zone, across, own, none, over)
    # Nobody paints a lane line over a crossing, nor on from a stop line to it.
    over += STOPS
    lines = out + (across.lines() if across.band is not None else [])
    tree, cut, n = shapely.STRtree(over), [], 0
    for q in lines:
        near = [over[j] for j in tree.query(q, predicate="intersects")]
        n += len(near) > 0
        cut += [v for v in shapely.get_parts(q.difference(shapely.union_all(near))) if v.geom_type == "Polygon" and v.area > .1] if near else [q]
    out = cut
    print(f"  {n} lane lines cut at {len(STOPS)} stop lines and {len(over) - len(STOPS)} crossings")
    bays = more_bays(s, zone)
    read = read_off(R)
    print(f"  beside the drive: {len(marks)} parts of arrows and stop lines, {len(bays)} lines of bays, {len(read)} parts read off the photo")
    bars += marks + bays + read + white
    for q in s["spaces"]:
        bars.append(shapely.boundary(q).buffer(.05, cap_style="flat", join_style="mitre"))
    return [q for q in out + bars if not q.is_empty], [q for q in high if not q.is_empty]
