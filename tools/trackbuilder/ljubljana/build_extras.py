"""What stands on or over the ground beside the drive: bridges of other roads, the railway's bridges, rails and
sleepers, guard rails. build_streets.py puts them into streets.bin with everything else that is solid."""
from common import *
import json, pickle
import numpy as np
import shapely
import triangle
from shapely import LineString, Point, Polygon
from scipy.spatial import cKDTree
from beds import carries, lanes, ways_of
import bridge_looks
from map_shapes import GRID, WORK, Ribbon


class Solid:
    """Triangles by surface, in x east, y north, z up."""

    def __init__(self, kinds):
        self.K, self.v, self.n, self.k, self.t, self.count = kinds, [], [], [], [], 0

    def face(self, pts, kind, dry=0.0):
        """A flat polygon with its corners counterclockwise as seen from outside."""
        p = np.array(pts, float)
        n = np.cross(p[1] - p[0], p[2] - p[0])
        if len(p) > 3 and np.linalg.norm(n) < 1e-9:
            n = np.cross(p[2] - p[0], p[3] - p[0])
        n /= max(np.linalg.norm(n), 1e-9)
        self.add(p, np.tile(n, (len(p), 1)), [(0, i, i + 1) for i in range(1, len(p) - 1)], kind, dry)

    def add(self, p, n, t, kind, dry=0.0):
        self.v.append(np.asarray(p, float))
        self.n.append(np.asarray(n, float))
        self.k.append(np.tile([self.K[kind] if isinstance(kind, str) else kind, dry], (len(p), 1)))
        self.t.append(np.asarray(t, int) + self.count)
        self.count += len(p)

    def box(self, mid, way, long, wide, z0, z1, kind, bottom=False):
        w = np.array(way) / np.hypot(*way)
        r = np.array([w[1], -w[0]])
        c = [np.array(mid) + w * a * long / 2 + r * b * wide / 2 for a, b in ((-1, -1), (-1, 1), (1, 1), (1, -1))]
        lo, hi = [(*q, z0) for q in c], [(*q, z1) for q in c]
        self.face(hi, kind)
        for i in range(4):
            j = (i + 1) % 4
            self.face([lo[i], lo[j], hi[j], hi[i]], kind)
        if bottom:
            self.face(lo[::-1], kind)

    def sweep(self, line, z, profile, kind, closed=False):
        """A profile [(right, up)] drawn along a line of points with heights."""
        p = np.asarray(line, float)
        t = np.gradient(p, axis=0)
        t /= np.maximum(np.hypot(*t.T), 1e-9)[:, None]
        r = np.column_stack([t[:, 1], -t[:, 0]])
        rows = [np.column_stack([p + r * a, np.asarray(z) + b]) for a, b in profile]
        for k in range(len(rows) - (0 if closed else 1)):
            a, b = rows[k], rows[(k + 1) % len(rows)]
            d = np.array(profile[(k + 1) % len(rows)]) - profile[k]
            o = np.array([-d[1], d[0]]) / max(np.hypot(*d), 1e-9)          # outwards: to the left of the profile's way
            n = np.column_stack([r * o[0], np.full(len(p), o[1])])
            i = np.arange(len(p) - 1)
            m = len(p)
            quads = np.concatenate([np.column_stack([i, i + 1, m + i + 1]), np.column_stack([i, m + i + 1, m + i])])
            v = np.concatenate([a, b])
            q = quads[0]
            if np.dot(np.cross(v[q[1]] - v[q[0]], v[q[2]] - v[q[0]]), n[0]) < 0:
                quads = quads[:, ::-1]
            self.add(v, np.concatenate([n, n]), quads, kind)

    def arrays(self):
        return np.concatenate(self.v), np.concatenate(self.n), np.concatenate(self.k), np.concatenate(self.t)


def fit(p, z):
    """A smooth surface through the scan's points on a deck, without its lamps and wires."""
    mid = p.mean(0)
    def rows(q):
        x, y = ((q - mid) / 20).T
        return np.column_stack([np.ones(len(x)), x, y, x * x, x * y, y * y])
    ok = np.ones(len(p), bool)
    for _ in range(6):
        c = np.linalg.lstsq(rows(p[ok]), z[ok], rcond=None)[0]
        e = z - rows(p) @ c
        ok = np.abs(e - np.median(e[ok])) < max(3 * np.std(e[ok]), .06)
    return (lambda q: rows(np.asarray(q)) @ c), float(np.std(e[ok]))


def stretched(line, by):
    p = np.array(line)
    a, b = p[0] - p[1], p[-1] - p[-2]
    return np.vstack([p[0] + a / np.hypot(*a) * by, p, p[-1] + b / np.hypot(*b) * by])


class Free:
    """Where cars drive: nothing may stand there. Room to each side of a lane's middle: half a car and a bit."""

    def __init__(self, every):
        self.p, self.z = np.concatenate([q["p"] for q in every]), np.concatenate([q["z"] for q in every])
        self.tree = cKDTree(self.p)

    def near(self, p, z, room=1.55):
        d, i = self.tree.query(np.asarray(p, float), k=12)
        return ((d < room) & (np.abs(self.z[i] - np.asarray(z)[..., None]) < 2.0)).any(-1)


def deck(S, poly, lines, top, kind, white, wall, thick, dry=0.0, free=None, steel=0.0, walled=None):
    """A bridge deck: its surface, its underside, walls along its sides, open where a lane goes through them.
    steel: so thick is the slab where girders carry it; its sides are a girder and a riveted railing then.
    walled(point): whether a wall stands there already."""
    cuts = [(k, g) for k, g in (("paint", white), (kind, poly.difference(white))) if not g.is_empty]
    rings = []
    for _, g in cuts:
        for q in shapely.get_parts(g):
            if q.geom_type == "Polygon":
                rings += [q.exterior, *q.interiors]
    net = shapely.union_all([shapely.segmentize(LineString(r.coords), 5.0) for r in rings], grid_size=GRID)
    seg = np.concatenate([np.hstack([np.array(q.coords)[:-1], np.array(q.coords)[1:]]) for q in shapely.get_parts(net) if q.geom_type == "LineString"])
    pts, inv = np.unique(np.round(seg, 2).reshape(-1, 2), axis=0, return_inverse=True)
    out = triangle.triangulate({"vertices": pts, "segments": inv.reshape(-1, 2)}, "pQ")
    P, T = out["vertices"], out["triangles"]
    z = top(P)
    mid = P[T].mean(1)
    for k, g in cuts:
        m = shapely.contains_xy(g, mid[:, 0], mid[:, 1])
        t = T[m]
        a = (P[t[:, 1]] - P[t[:, 0]])
        b = (P[t[:, 2]] - P[t[:, 0]])
        t = np.where((a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0] < 0)[:, None], t[:, ::-1], t)
        up = np.tile([0, 0, 1.0], (len(P), 1))
        S.add(np.column_stack([P, z]), up, t, k, dry)
        S.add(np.column_stack([P, z - (steel or thick)]), -up, t[:, ::-1], "girder" if steel else "concrete", 1.0)
    line = shapely.union_all([LineString(l) for l in lines])
    for ring in (poly.exterior, *poly.interiors):
        r = np.array(shapely.segmentize(shapely.simplify(ring, .02), 2.0 if free else 6.0).coords)
        if not shapely.is_ccw(shapely.LinearRing(r)):
            r = r[::-1]
        zr, stand = top(r), []
        for a, b, za, zb in zip(r[:-1], r[1:], zr[:-1], zr[1:]):
            d = b - a
            if np.hypot(*d) < .02:
                continue
            q = Point((a + b) / 2)
            s = shapely.line_locate_point(LineString(min(lines, key=lambda l: LineString(l).distance(q))), q)
            l = LineString(min(lines, key=lambda l: LineString(l).distance(q)))
            w = np.array(l.interpolate(min(s + 1, l.length)).coords[0]) - np.array(l.interpolate(max(min(s + 1, l.length) - 2, 0)).coords[0])
            along = abs(d @ w) / max(np.hypot(*d) * np.hypot(*w), 1e-9) > .75
            h = wall if along else 0.0
            if h and walled and walled((a + b) / 2):
                h = 0.0
            if h and free and free.near([a, (a + b) / 2, b], [za, za, zb]).any():
                h = 0.0
            if steel:
                bridge_looks.quad(S, [(*a, za - thick), (*b, zb - thick), (*b, zb - .05), (*a, za - .05)], "girder", [-.45, -.45, .45, .45])
                if h:
                    bridge_looks.quad(S, [(*a, za - .05), (*b, zb - .05), (*b, zb + h), (*a, za + h)], "plate", [-.45, -.45, .45, .45])
            else:
                S.face([(*a, za - thick), (*b, zb - thick), (*b, zb + h), (*a, za + h)], "concrete")
            stand.append((a, b, za, zb, h))
            if h:
                n = np.array([-d[1], d[0]]) / np.hypot(*d) * .3        # inwards
                S.face([(*a, za + h), (*b, zb + h), (*(b + n), zb + h), (*(a + n), za + h)], "concrete")
                S.face([(*(b + n), zb - .05), (*(a + n), za - .05), (*(a + n), za + h), (*(b + n), zb + h)], "concrete")
        for k, (a, b, za, zb, h) in enumerate(stand):          # the wall's ends
            if not h:
                continue
            d = b - a
            n = np.array([-d[1], d[0]]) / np.hypot(*d) * .3
            if not stand[k - 1][4]:
                S.face([(*(a + n), za - .3), (*a, za - .3), (*a, za + h), (*(a + n), za + h)], "concrete")
            if not stand[(k + 1) % len(stand)][4]:
                S.face([(*b, zb - .3), (*(b + n), zb - .3), (*(b + n), zb + h), (*b, zb + h)], "concrete")


def abutments(S, G, decks, free):
    """Under a bridge over the drive: a block of concrete on each side, from where nobody could stand upright any
    more to where the bank meets the deck. Gives places for lamps under the deck: east, north, up, way of the road."""
    R, lamps = G.R, []
    G.roof = shapely.union_all([poly for poly, *_ in decks])
    G.behind = []                                            # strips behind the walls where the ground is taken down
    for a, b, what, *_ in G.info["covered"]:
        if what != "under":
            continue
        road = shapely.union_all([R.polygon(k, min(k + 10, b + 8), .0) for k in range(max(a - 8, 0), b + 8, 10)])
        here, look = [], bridge_looks.looks_of(G, a)
        for poly, top, thick in decks:
            if poly.intersection(road).area > 20:
                ms = np.array([m for m in range(a - 25, b + 26) if poly.contains(Point(R.p[m]))])
                if len(ms) > 2:
                    here.append((poly, top, thick, ms))
        for side in (-1, 1):
            at, foot = [], []
            for poly, top, thick, ms in here:
                out = np.arange(R.w[ms[0]] / 2 + .3, 34.0, .25)
                for m in ms:
                    p = R.p[m] + np.outer(out * side, R.right[m])
                    m_in = shapely.contains_xy(poly, p[:, 0], p[:, 1])
                    z, low = G.base(p)[0], top(p) - thick
                    hit = np.flatnonzero(m_in & (z > low - 2.1))
                    if not len(hit):
                        continue
                    i = hit[0]
                    while i > 0 and z[i] - z[i - 1] > .15:            # down to the foot of the steep part
                        i -= 1
                    at.append(m)
                    foot.append(out[i])
            if len(at) < 3:
                continue
            at, foot = np.array(at), np.array(foot)
            line = np.polyfit(at, foot, 1)
            line[1] += np.percentile(foot - np.polyval(line, at), 10) - .3         # the bank stays behind the wall
            for poly, top, thick, ms in here:
                far = np.arange(ms[0] - 30, ms[-1] + 31)
                far = far[(far >= 0) & (far < R.n)]
                w = np.maximum(np.polyval(line, far), R.w[far] / 2 + .6)
                near = R.p[far] + R.right[far] * (w * side)[:, None]
                back = R.p[far] + R.right[far] * ((w + 40.0) * side)[:, None]
                block = shapely.make_valid(Polygon(np.vstack([near, back[::-1]]))).intersection(poly.buffer(-.35, join_style="mitre"))
                for q in shapely.get_parts(block):
                    if q.geom_type != "Polygon" or q.area < 2:
                        continue
                    r = np.array(shapely.segmentize(q.simplify(.03), 6.0).exterior.coords)
                    if not shapely.is_ccw(shapely.LinearRing(r)):
                        r = r[::-1]
                    # Not where cars drive on another road under or beside the bridge.
                    if free.near(r, G.base(r)[0], 1.2).any():
                        print(f"   no wall under the bridge at {a} m, side {side}: a lane is there")
                        continue
                    hi, lo = top(r) - thick + .06, G.base(r)[0] - 1.2
                    lo = np.minimum(lo, hi - .3)
                    for i in range(len(r) - 1):
                        way = r[i + 1] - r[i]                        # a side that looks out from under the deck gets rain, snow and the street's lamps
                        out = (r[i] + r[i + 1]) / 2 + np.array([way[1], -way[0]]) / max(np.hypot(*way), .01) * .7
                        face, dry = [(*r[i], lo[i]), (*r[i + 1], lo[i + 1]), (*r[i + 1], hi[i + 1]), (*r[i], hi[i])], float(G.roof.contains(Point(out)))
                        if look:                                     # courses of stone and soot go by the height above the road
                            foot_ = R.z[G.tree.query(out)[1]]
                            bridge_looks.quad(S, face, look["walls"], [(q_[2] - foot_) / 10 for q_ in face], dry)
                        else:
                            S.face(face, "concrete", dry)
                    if look and "walk_to" in look:                   # there the ground lies level up to the wall and a bit beyond
                        continue
                    # A car that hits the wall must not touch the bank behind it, which would throw it up.
                    strip = shapely.make_valid(Polygon(np.vstack([near, (R.p[far] + R.right[far] * ((w + 2.6) * side)[:, None])[::-1]]))).intersection(q.buffer(-.02))
                    strip = strip.difference(shapely.boundary(q).difference(LineString(near).buffer(.3)).buffer(1.2))
                    G.behind.append((strip, far, side))
                    if look and "wing" in look:
                        G.fronts.setdefault(side, []).extend((float(m), float(np.polyval(line, m))) for m in range(ms[0], ms[-1] + 1))
                        bridge_looks.wings(S, G, line, side, ms[0], ms[-1], lambda v, f=top, t=thick: float(f(np.asarray(v)[None])[0]) - t, look)
                    print(f"   wall under the bridge at {a} m, {'right' if side > 0 else 'left'}, {np.polyval(line, at.mean()):.1f} m from the middle, {hi.mean() - lo.mean() - 1.2:.1f} m high")
        for side in list(G.fronts):
            bridge_looks.guard(G, side, look)
        for poly, top, thick, ms in here:
            n = look["lamps"] if look else max(int(round((ms[-1] - ms[0]) / 13.0)), 1)
            for k in range(n):
                m = int(round(ms[0] + (k + .5) * (ms[-1] - ms[0]) / n))
                for side in (-1, 1):
                    p = R.p[m] + R.right[m] * side * R.w[m] / 4
                    if look and look.get("lamps_on_walls"):
                        p = R.p[m] + R.right[m] * side * look["lamps_on_walls"]
                        lamps.append([*p, float(top(p[None])[0]) - thick - .30, *R.t[m], 1.0])
                        continue
                    lamps.append([*p, float(top(p[None])[0]) - thick - .07, *R.t[m]])
    return lamps


def piers(S, line, width, top, ground, thick, every=34.0):
    l = LineString(line)
    n = int(l.length / every)
    for k in range(1, n + 1):
        p = np.array(l.interpolate(l.length * k / (n + 1)).coords[0])
        q = np.array(l.interpolate(l.length * k / (n + 1) + 1).coords[0])
        z0, z1 = float(ground(p[None])[0]) - 1.5, float(top(p[None])[0]) - thick
        if z1 - z0 > 3:
            S.box(p, q - p, 1.6, width * .55, z0, z1 + .05, "concrete")


def extras(G, K, white, blocks_shape):
    """All of it. Gives solids, each a (places, normals, looks, triangles) of its own."""
    R, S_all = G.R, []
    s = pickle.load(open(os.path.join(WORK, "shapes.pkl"), "rb"))
    o = np.array([G.info["origin"]["easting"], G.info["origin"]["northing"]])
    d = np.load(os.path.join(OUT, "near_points.npz"))
    use = np.isin(d["cls"], (0, 2, 3))
    P, Z = np.column_stack([d["x"][use], d["y"][use]]) - o, d["z"][use].astype(float)
    tree = cKDTree(P)
    zone = LineString(R.p).buffer(75)
    shapely.prepare(zone)

    def top_of(poly, lines):
        b = poly.bounds
        i = tree.query_ball_point([(b[0] + b[2]) / 2, (b[1] + b[3]) / 2], np.hypot(b[2] - b[0], b[3] - b[1]) / 2)
        i = np.array(i, int)
        if not len(i):
            return None
        i = i[shapely.contains_xy(poly.buffer(-.4), P[i, 0], P[i, 1])]
        if len(i) < 30:
            return None
        # Of all that was hit at a place the deck is the upper common height.
        cell = np.unique(np.floor(P[i] / 2).astype(int), axis=0, return_inverse=True)[1].ravel()
        hi = np.array([np.percentile(Z[i[cell == c]], 70) for c in range(cell.max() + 1)])
        at = np.array([P[i[cell == c]].mean(0) for c in range(cell.max() + 1)])
        good = hi > np.median(hi) - 2.5
        f, err = fit(at[good], hi[good])
        return f, err, len(i)

    every = lanes()
    free, ways = Free(every), ways_of(every)
    far = np.load(os.path.join(OUT, "lane_points.npz"))["p"] - (o[0], o[1], 0)

    known = [(np.array(q[:2]) * (1, -1), q[2]) for q in G.cfg["guessed_bridges"]]

    def guess(lines, poly):
        """A deck no scan shows, if draft.json allows it: from the ground at one end to the ground at the other, as steep as the road there."""
        if not any(poly.distance(Point(p)) < 12 for p, _ in known):
            return None
        line = max(lines, key=lambda q: LineString(q).length)
        l = LineString(line)
        a, b = line[0] - line[1], line[-1] - line[-2]
        a, b = a / np.hypot(*a), b / np.hypot(*b)
        at = lambda p: float(np.median(G.scan(np.asarray(p)[None] + np.array([(0, 0), (.7, 0), (-.7, 0), (0, .7), (0, -.7)]))))
        z0, z1 = at(line[0] + a), at(line[-1] + b)
        s0, s1 = (z0 - at(line[0] + a * 21)) / 20, (at(line[-1] + b * 21) - z1) / 20
        s0, s1 = np.clip([s0, s1], -.05, .05)

        def top(q):
            u = np.clip(shapely.line_locate_point(l, shapely.points(np.asarray(q, float))) / l.length, 0, 1)
            return z0 * (2 * u ** 3 - 3 * u ** 2 + 1) + z1 * (3 * u ** 2 - 2 * u ** 3) + l.length * (s0 * (u ** 3 - 2 * u ** 2 + u) + s1 * (u ** 3 - u ** 2))
        print(f"   guessed heights of a bridge: {z0:.1f} to {z1:.1f} m over {l.length:.0f} m")
        return top, 0.0, 0

    # --- bridges of other roads
    count, decks = 0, []
    for w in s["bridges"]:
        l = LineString(w["line"])
        if not carries(w, zone, ways):
            continue
        half = w["width"] / 2 + .5
        line = np.array(l.offset_curve(-w["shift"]).coords) if w["shift"] else np.array(l.coords)
        body = LineString(stretched(line, 1.5))
        ours = shapely.union_all([R.polygon(max(int(m) - 40, 0), min(int(m) + 40, R.n - 1), .75) for m in np.unique(G.tree.query(line)[1])[::20]])
        poly = body.buffer(half, cap_style="flat").simplify(.01)
        inner = LineString(line).buffer(half - 1, cap_style="flat")
        found = top_of(inner, [line]) if zone.intersects(l) else None
        if not found:                                      # further away only the points on the lanes were kept
            m = shapely.contains_xy(inner, far[:, 0], far[:, 1])
            at = np.concatenate([q["p"] for q in every if not q["ours"]])
            on = np.concatenate([q["z"] for q in every if not q["ours"]])[cKDTree(at).query(far[m, :2])[1]]
            m[m] = np.abs(far[m, 2] - on) < 1.0            # not what crosses over it
            if m.sum() > 30:
                found = (*fit(far[m, :2], far[m, 2]), int(m.sum()))
        found = found or guess([line], poly)
        if not found:
            print("   no scan of a bridge", w["name"], np.round(line[0]))
            continue
        # Next to our own bridge it ends at our barrier.
        i = G.tree.query(line)[1]
        beside_ours = any(a - 5 < m < b + 5 for m in i for a, b, *_ in G.info["bridges"])
        if beside_ours:
            poly = max(shapely.get_parts(poly.difference(ours)), key=lambda q: q.area)
        near = [q for q in white if q.intersects(poly)]
        paint = shapely.intersection(shapely.union_all(near), poly.buffer(-.5)) if near else Polygon()
        def barrier(p):                                    # beside our own bridge its barrier is enough: two of them ran into each other
            m = int(G.tree.query(p)[1])
            return any(a <= m <= b for a, b, *_ in G.info["bridges"]) and abs((p - R.p[m]) @ R.right[m]) < R.w[m] / 2 + 1.1
        S = Solid(K)
        deck(S, poly, [np.array(body.coords)], found[0], "road", paint, .9, 1.2, free=free, walled=barrier)
        decks.append((poly, found[0], 1.2))
        if l.length > 45:
            piers(S, body.coords, w["width"], found[0], G.scan, 1.2)
        S_all.append(S.arrays())
        count += 1
        print(f"   bridge {w['name'] or w['kind']} at {np.round(line.mean(0))}: {l.length:.0f} m, scan {found[2]} points, off by {found[1] * 100:.0f} cm")

    # --- the railway's bridges: tracks beside each other lie on one deck
    over = [q for q, up in s["rails"] if up and zone.intersects(LineString(q))]
    tops, joined, G.under, G.guards, G.fronts = [], {}, [], [], {}
    if over:
        beds = shapely.union_all([LineString(stretched(q, 2.0)).buffer(2.9, cap_style="flat") for q in over]).buffer(1.3, join_style="mitre").buffer(-1.3, join_style="mitre")
        for bed in shapely.get_parts(beds):
            lines = [q for q in over if LineString(q).intersects(bed)]
            found = top_of(bed.buffer(-1.0), lines)
            found = found or guess(lines, bed)
            if not found:
                print("   no scan of a railway bridge", bed.centroid)
                continue
            # As long as it takes until the ground beside the cut carries the rails.
            longer = []
            for q in lines:
                q = np.asarray(q, float)
                ends = [0.0, 0.0]
                for e, (p, v) in enumerate(((q[0], q[0] - q[1]), (q[-1], q[-1] - q[-2]))):
                    at = p + np.outer(np.arange(2.0, 13.0), v / np.hypot(*v))
                    ok = np.flatnonzero(G.base(at)[0] > found[0](at) - .5)
                    ends[e] = float(ok[0] + 2.8) if len(ok) else 2.0
                a, b = q[0] - q[1], q[-1] - q[-2]
                longer.append(np.vstack([q[0] + a / np.hypot(*a) * ends[0], q, q[-1] + b / np.hypot(*b) * ends[1]]))
            bed = shapely.union_all([bed] + [LineString(q).buffer(2.9, cap_style="flat") for q in longer]).buffer(1.3, join_style="mitre").buffer(-1.3, join_style="mitre")
            bed = max(shapely.get_parts(bed), key=lambda q: q.area)
            bed = Polygon(bed.exterior).simplify(.05)
            S = Solid(K)
            m = int(G.tree.query(np.array(bed.centroid.coords[0]))[1])
            q = bridge_looks.looks_of(G, m) if bed.intersects(R.polygon(m, min(m + 1, R.n - 1))) else None
            if q and q["looks"] == "legs":                    # all the beds lie on one deck, see below
                deck(S, bed, lines, found[0], "ballast", Polygon(), .12, .6)
                joined.setdefault(q["from"], (q, []))[1].append((bed, found[0], lines))
            elif q:
                deck(S, bed, lines, found[0], "ballast", Polygon(), 1.05, 1.15, steel=.42)
                bridge_looks.girders(S, G, bed, found[0], 1.15, .42, q)
                bridge_looks.boards(S, G, bed, found[0], 1.15, q)
                decks.append((bed, found[0], 1.15))
                G.under.append((bed, found[0], 1.15, "stone"))
            else:
                deck(S, bed, lines, found[0], "ballast", Polygon(), .55, 1.15)
                decks.append((bed, found[0], 1.15))
            S_all.append(S.arrays())
            tops.append((bed, found[0]))
            print(f"   railway bridge at {np.round(np.array(bed.centroid.coords[0]))}: {len(lines)} tracks, {bed.area:.0f} m2, off by {found[1] * 100:.0f} cm")

        for q, beds in joined.values():
            S = Solid(K)
            poly, body, top, thick = bridge_looks.legs_deck(S, [b[0] for b in beds], [b[1] for b in beds], [l for b in beds for l in b[2]], q)
            bridge_looks.legs(S, G, body, top, thick, q)
            S_all.append(S.arrays())
            decks.append((poly, top, thick))
            G.under.append((poly, top, thick, "tiles"))

    S = Solid(K)
    lamps = abutments(S, G, decks, free)
    if S.count:
        S_all.append(S.arrays())
    json.dump([np.round([x, z, -y, u, -v, *wall], 3).tolist() for x, y, z, u, v, *wall in lamps], open(os.path.join(OUT, "bridge_lamps.json"), "w"))

    for way in G.cfg.get("bridge_guards", []):
        bridge_looks.along_road(G, way)
    json.dump([np.round([[x, z, -y] for x, y, z in g], 3).tolist() for g in G.guards], open(os.path.join(OUT, "bridge_guards.json"), "w"))

    # --- rails and sleepers, where the ground is cut finely and on the bridges
    grounds = shapely.union_all([blocks_shape] + [b for b, _ in tops])
    shapely.prepare(grounds)
    S, metres = Solid(K), 0.0
    tubes = shapely.union_all([R.polygon(a, b, 1.0) for a, b in [(q[0], q[1]) for q in G.info["covered"] if q[2] == "under"]])
    for q, up in s["rails"]:
        l = LineString(q)
        for part in shapely.get_parts(l.intersection(grounds)):
            if part.geom_type != "LineString" or part.length < 2:
                continue
            p = shapely.get_coordinates(shapely.line_interpolate_point(part, np.r_[np.arange(0, part.length, 3.0), part.length]))
            z = G.base(p)[0]
            for bed, top in tops:
                m = shapely.contains_xy(bed.buffer(.3), p[:, 0], p[:, 1])
                z[m] = top(p[m])
            z = z + .04
            metres += part.length
            for off in (-.755, .755):
                S.sweep(p, z, [(off - .035, .0), (off - .035, .2), (off + .035, .2), (off + .035, .0)], "steel")
            for a in np.arange(.3, part.length, .65):
                c = np.array(part.interpolate(a).coords[0])
                e = np.array(part.interpolate(min(a + .5, part.length)).coords[0]) - np.array(part.interpolate(max(a - .5, 0)).coords[0])
                zz = np.interp(a, np.r_[np.arange(0, part.length, 3.0), part.length], z)
                S.box(c, e, .26, 2.5, zz - .08, zz + .05, "sleeper")
            if S.count > 9000:
                S_all.append(S.arrays())
                S = Solid(K)
    if S.count:
        S_all.append(S.arrays())
    print(f"   {count} road bridges, {len(tops)} railway bridges, {metres:.0f} m of track")

    # --- guard rails along the motorway
    fast = [w for w in s["ways"] if w["kind"] in ("motorway",) and w["inside"] < .5]
    ftree = shapely.STRtree([LineString(w["line"]) for w in fast])
    paved = [q for q in s["full"]]
    ptree = shapely.STRtree(paved)
    posts = 0.0
    last = G.cfg["guard_rails"]["to_m"]
    closed = np.zeros(R.n, bool)
    for q in G.tunnels:
        if q.get("ours"):
            closed[q["from"] - 1:q["to"] + 2] = True
    for a, b, *_ in G.info["bridges"]:
        closed[a + 2:b - 1] = True                          # the rail reaches a little past the end of the bridge's wall
    for a, b in G.cfg["guard_rails"]["gaps"]:
        closed[a:b] = True
    for right in (False, True):
        sign = 1 if right else -1
        line = R.side(sign * (R.w / 2 + .55))
        shut = closed | free.near(line, R.z + R.tilt * sign * R.w / 2)
        there = np.zeros(R.n, bool)
        for m in range(0, last):
            if shut[m]:
                continue
            q = Point(line[m])
            there[m] = True
            on = any(paved[j].distance(q) < .25 for j in ptree.query(q.buffer(.3)))
            if on:
                there[m] = False
                for j in ftree.query(q.buffer(16)):       # the other carriageway right beside ours: a barrier between them
                    l = LineString(fast[j]["line"])
                    s_ = l.project(q)
                    d_ = np.array(l.interpolate(s_ + 1).coords[0]) - np.array(l.interpolate(max(s_ - 1, 0)).coords[0])
                    if d_ @ R.t[m] < 0:
                        there[m] = True
        # Short pieces and short gaps look torn.
        for want, least in ((False, 8 if right else 120), (True, 20)):
            e = np.flatnonzero(np.diff(np.r_[not want, there[:last] == want, not want].astype(int)))
            run = np.flatnonzero(np.r_[True, there[1:last] != there[:last - 1], True])
            for a, b in zip(run[:-1], run[1:]):
                if there[a] == want and b - a < least and not shut[a:b].any():
                    there[a:b] = not want
        run = np.flatnonzero(np.r_[True, there[1:] != there[:-1], True])
        for a, b in zip(run[:-1], run[1:]):
            if not there[a] or b - a < 8:
                continue
            for k in range(a, b - 1, 120):
                S = Solid(K)
                i = np.arange(k, min(k + 121, b), 1)
                i = np.unique(np.r_[i[::4], i[-1]])
                p = line[i]
                z = G.level(i.astype(float), np.full(len(i), sign * 99.0))
                f = -1 if right else 1                            # the beam's face looks at the road
                S.sweep(p, z, [(f * v, u) for v, u in ((.0, .44), (.07, .50), (.07, .57), (.02, .61), (.07, .65), (.07, .72), (.0, .78), (-.03, .61), (.0, .44))], "steel")
                for m in range(k, min(k + 120, b), 2):
                    S.box(line[m] + R.right[m] * sign * .09, R.t[m], .06, .1, float(G.level(np.array([float(m)]), np.array([sign * 99.0]))[0]) - .7, float(G.level(np.array([float(m)]), np.array([sign * 99.0]))[0]) + .74, "steel")
                S_all.append(S.arrays())
            posts += b - a
    print(f"   {posts:.0f} m of guard rail")
    return S_all
