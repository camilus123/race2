"""Bridges over the drive that are built after photographs instead of as plain blocks: draft.json, "bridge_looks".

  legs      a thick flat deck of dark concrete on slanted legs that stand on paved banks, a walk behind the legs,
            a thin railing on top
  girders   walls of old stone and brick, steel girders under the tracks, a riveted railing, lamps along the walls

Used by build_streets.py (the ground under them) and build_extras.py (everything else). A bridge that is not
listed stays as it was."""
import numpy as np
import shapely
import triangle
from shapely import LineString, Point, Polygon

GRID = .01


def looks_of(G, a):
    """What is set for the bridge over the drive that begins at this metre, or nothing."""
    for q in G.cfg.get("bridge_looks", []):
        if q["from"] <= a + 3 and a < q["to"]:
            return q
    return None


def terrace(s, G):
    """The scan knows no ground under a deck and runs from bank to bank: there the banks and walks go on between
    what it shows on the two sides of the bridge."""
    R = G.R
    for q in G.cfg.get("bridge_looks", []):
        if "walk_to" not in q:
            continue
        a, b, far = q["from"] - 3, q["to"] + 3, q["walk_to"]
        off = np.arange(4.0, far + 3.01, .5)
        at = lambda p: (np.clip((G.y1 - p[:, 1]), 0, s.shape[0] - 1), np.clip(p[:, 0] - G.x0, 0, s.shape[1] - 1))
        from scipy.ndimage import map_coordinates
        ends = {}
        for side in (-1, 1):
            for e, ms in ((0, np.arange(a - 3, a + 1)), (1, np.arange(b, b + 4))):
                z = np.stack([map_coordinates(s, at(R.p[m] + np.outer(off * side, R.right[m])), order=1) - R.z[m] for m in ms]).mean(0)
                level = np.interp(far - 2.5, off, z)          # behind the walk it stays level up to the wall
                ends[side, e] = np.where(off > far - 2.5, np.minimum(z, level + .3), z)
        mid = R.p[(a + b) // 2]
        r = int((b - a) / 2 + 30)
        r0, c0 = int(G.y1 - mid[1]) - r, int(mid[0] - G.x0) - r
        yy, xx = np.mgrid[r0:r0 + 2 * r, c0:c0 + 2 * r]
        p = np.column_stack([G.x0 + xx.ravel(), G.y1 - yy.ravel()])
        i = G.tree.query(p)[1]
        o = ((p - R.p[i]) * R.right[i]).sum(1)
        t = np.clip((i - a) / (b - a), 0, 1)
        rel = np.where(o < 0, np.interp(-o, off, ends[-1, 0]) * (1 - t) + np.interp(-o, off, ends[-1, 1]) * t, np.interp(o, off, ends[1, 0]) * (1 - t) + np.interp(o, off, ends[1, 1]) * t)
        step = lambda u: np.clip(u, 0, 1) ** 2 * (3 - 2 * np.clip(u, 0, 1))
        w = step((i - a + 2) / 2.0) * step((b + 2 - i) / 2.0) * step((np.abs(o) - 4) / 1.0) * (1 - step((np.abs(o) - far) / 1.2))
        part = s[r0:r0 + 2 * r, c0:c0 + 2 * r]
        s[r0:r0 + 2 * r, c0:c0 + 2 * r] = (part.ravel() * (1 - w) + (rel + R.z[i]) * w).reshape(part.shape)
        print(f"   banks and walks go on under the bridge at {q['from']} m")
    return s


def aprons(G, a, b):
    """The paved bank under a bridge: up to the walk, and what lies behind it."""
    R, q = G.R, looks_of(G, a)
    if not q or "walk_to" not in q:
        return [R.polygon(a, b, 8.0)]
    h = float(R.w[(a + b) // 2]) / 2
    w0, w1 = (v - h for v in q["walk"])
    return [R.polygon(a, b, w0), R.polygon(a, b, q["walk_to"] + 1.5 - h).difference(R.polygon(a - 1, b + 1, w1))]


def ring_of(poly, step):
    r = np.array(shapely.segmentize(poly.exterior, step).coords)
    return r if shapely.is_ccw(shapely.LinearRing(r)) else r[::-1]


def sheet(S, poly, top, kind, down=False, dry=0.0):
    """A level face of any outline."""
    r = ring_of(poly, 4.0)[:-1]
    n = len(r)
    t = triangle.triangulate({"vertices": r, "segments": np.column_stack([np.arange(n), (np.arange(n) + 1) % n])}, "pQ")
    P, T = t["vertices"], t["triangles"]
    a, b = P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]
    T = np.where((a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0] < 0)[:, None], T[:, ::-1], T)
    S.add(np.column_stack([P, top(P)]), np.tile([0, 0, -1.0 if down else 1.0], (len(P), 1)), T[:, ::-1] if down else T, kind, dry)


def quad(S, pts, kind, across, dry=0.0):
    """A face whose corners also say where they lie across it (-0.45 to 0.45), for rivets, courses of stone and soot."""
    S.face(pts, kind, dry)
    S.k[-1] = np.column_stack([S.K[kind] + np.clip(across, -.45, .45), np.full(len(pts), dry)])


def beam(S, a, b, up, wide, high, kind, dry=1.0, foot=.05, flange=0.0):
    """A steel beam between two points (east, north, height of its lower edge): web and lower flange, or a plain bar."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    d = (b - a)[:2] / max(np.hypot(*(b - a)[:2]), 1e-6)
    r = np.array([d[1], -d[0], 0.0])
    U = np.array([0, 0, 1.0])
    web = .03 if flange else wide / 2
    for sgn in (1, -1):
        p, q = (a, b) if sgn > 0 else (b, a)
        o = r * sgn * web
        quad(S, [p + o + U * foot, q + o + U * foot, q + o + U * high, p + o + U * high], kind, [-.45, -.45, .45, .45], dry)
        if flange:
            o2 = r * sgn * flange / 2
            quad(S, [p + o2, q + o2, q + o2 + U * foot, p + o2 + U * foot], kind, [0] * 4, dry)
            quad(S, [p + o2 + U * foot, q + o2 + U * foot, q + o + U * foot, p + o + U * foot], kind, [0] * 4, dry)
    w = r * (flange / 2 if flange else web)
    z = U * (0 if flange else foot)
    quad(S, [a - w + z, b - w + z, b + w + z, a + w + z], kind, [0] * 4, dry)
    if up:
        quad(S, [a + w + U * high, b + w + U * high, b - w + U * high, a - w + U * high], kind, [0] * 4, dry)


def along(p, q, lines):
    """Whether an edge runs along the tracks."""
    m = Point((np.asarray(p) + q) / 2)
    l = min((LineString(v) for v in lines), key=lambda v: v.distance(m))
    s = l.project(m)
    w = np.array(l.interpolate(min(s + 1, l.length)).coords[0]) - np.array(l.interpolate(max(min(s + 1, l.length) - 2, 0)).coords[0])
    d = np.asarray(q) - p
    return abs(d @ w) / max(np.hypot(*d) * np.hypot(*w), 1e-9) > .75


def railing(S, edge, z, lines, kind="girder"):
    """Thin posts, three rails and bars along the edges of a deck that follow the tracks."""
    for p, q, zp, zq in zip(edge[:-1], edge[1:], z[:-1], z[1:]):
        d = np.hypot(*(q - p))
        if d < .3 or not along(p, q, lines):
            continue
        P, Q = np.array([*p, zp]), np.array([*q, zq])
        for h, thick in ((1.05, .05), (.60, .03), (.14, .03)):
            beam(S, P + (0, 0, h), Q + (0, 0, h), True, thick, thick, kind, 0.0, foot=0.0)
        n = max(int(round(d / .25)), 1)
        for k in range(n):
            c = P + (Q - P) * k / n
            t = .06 if k % 8 == 0 else .018
            S.box(c[:2], q - p, t, t, c[2] - .02, c[2] + (1.05 if k % 8 == 0 else 1.06), kind)


def legs_deck(S, beds, tops, lines, q):
    """One deck under all the beds of the tracks. Gives its outline and the height of its top."""
    poly = shapely.union_all(beds).buffer(5.5, join_style="mitre").buffer(-5.5, join_style="mitre").buffer(q.get("lip", 1.0), join_style="mitre")
    poly = Polygon(max(shapely.get_parts(poly), key=lambda v: v.area).exterior).simplify(.05)

    def top(p):
        p = np.asarray(p, float)
        d = np.stack([shapely.distance(b, shapely.points(p)) for b in beds])
        w = 1 / (d + .5) ** 2
        return (np.stack([t(p) for t in tops]) * w).sum(0) / w.sum(0)
    thick, lip = q.get("thick", 1.15), .85
    body = poly.buffer(-lip, join_style="mitre")
    sheet(S, poly, lambda p: top(p) - .5, "oldconcrete")
    sheet(S, body, lambda p: top(p) - thick, "oldconcrete", True, 1.0)
    r = ring_of(poly, 3.0)
    z = top(r)
    for a, b, za, zb in zip(r[:-1], r[1:], z[:-1], z[1:]):
        d = b - a
        if np.hypot(*d) < .02:
            continue
        n = np.array([-d[1], d[0]]) / np.hypot(*d) * .28
        quad(S, [(*a, za - .30), (*b, zb - .30), (*b, zb + .12), (*a, za + .12)], "oldconcrete", [-.3, -.3, .45, .45])
        S.face([(*a, za + .12), (*b, zb + .12), (*(b + n), zb + .12), (*(a + n), za + .12)], "oldconcrete")
        S.face([(*(b + n), zb - .52), (*(a + n), za - .52), (*(a + n), za + .12), (*(b + n), zb + .12)], "oldconcrete")
    ring = shapely.difference(poly, body)
    r1, r0 = ring_of(poly, 1e9), ring_of(body, 1e9)
    if len(r1) == len(r0):                                     # the lip from below, piece by piece between the two outlines
        k = int(np.argmin(np.hypot(*(r0[:-1] - r1[0]).T)))
        r0 = np.vstack([np.roll(r0[:-1], -k, 0), r0[k]])
        for a, b, c, e in zip(r1[:-1], r1[1:], r0[1:], r0[:-1]):
            zz = top(np.array([a, b, c, e])) - .30
            S.face([(*e, zz[3]), (*c, zz[2]), (*b, zz[1]), (*a, zz[0])], "oldconcrete", .6)
    else:
        print("   the lip has no underside:", len(r1), len(r0), ring.area)
    r = ring_of(body, 3.0)
    z = top(r)
    for a, b, za, zb in zip(r[:-1], r[1:], z[:-1], z[1:]):
        if np.hypot(*(b - a)) > .02:
            quad(S, [(*a, za - thick), (*b, zb - thick), (*b, zb - .30), (*a, za - .30)], "oldconcrete", [-.45, -.45, .2, .2], .5)
    edge = ring_of(poly.buffer(-.14, join_style="mitre"), 2.0)
    railing(S, edge, top(edge) + .12, lines)
    return poly, body, top, thick


def legs(S, G, body, top, thick, q):
    """Slanted legs in a row along each side of the road, their feet on the bank, and the beam they carry."""
    R, count = G.R, 0
    for side in (-1, 1):
        where = lambda m, off: R.p[m] + R.right[m] * side * off
        foot, head = R.w[(q["from"] + q["to"]) // 2] / 2 + q.get("foot", 3.1), R.w[(q["from"] + q["to"]) // 2] / 2 + q.get("head", .35)
        safe = body.buffer(-.5)
        ms = [m for m in range(q["from"] - 10, q["to"] + 11) if safe.contains(Point(where(m, foot))) and safe.contains(Point(where(m, head)))]
        a, b = ms[0], ms[-1]
        n = max(int(round((b - a) / q.get("every", 5.4))), 1)
        for k in range(n + 1):
            m = int(round(a + (b - a) * k / n))
            t, r = R.t[m], R.right[m] * side
            z1 = float(top(where(m, head)[None])[0]) - thick + .04
            z0 = float(G.base(where(m, foot)[None])[0][0]) - .7
            c = []
            for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1)):    # along the road, away from it
                f, h = where(m, foot) + t * u * .38 + r * v * .5, where(m, head) + t * u * .38 + r * v * .5
                c.append(((*f, z0), (*h, z1)))
            for i in range(4):
                j = (i + 1) % 4
                p = [c[i][0], c[j][0], c[j][1], c[i][1]]
                if side > 0:
                    p = p[::-1]
                v = [-.4, -.4, .4, .4] if side < 0 else [.4, .4, -.4, -.4]
                quad(S, p, "oldconcrete", v, .75)
            count += 1
        line = np.array([where(m, head) for m in range(a - 1, b + 2)])
        line = line[shapely.contains_xy(body.buffer(-.1), line[:, 0], line[:, 1])]
        S.sweep(line, top(line) - thick, [(-.62, .02), (-.62, -.28), (.62, -.28), (.62, .02)][::-1], "oldconcrete")
        S.k[-1][:, 1] = S.k[-2][:, 1] = S.k[-3][:, 1] = 1.0
        # What a car slides along that comes too far up the bank: nobody sees it. It would wind itself round a leg.
        lean = R.w[(q["from"] + q["to"]) // 2] / 2 + q["guard"]
        way = [(a - k, lean + .013 * k * k) for k in (14, 11, 8, 5, 2)] + [(m, lean) for m in range(a, b + 1, 4)] + [(b + k, lean + .013 * k * k) for k in (2, 5, 8, 11, 14)]
        G.guards.append([[*where(int(m), o), float(R.z[int(m)])] for m, o in way])
    print(f"   {count} slanted legs under the bridge at {q['from']} m")


def girders(S, G, poly, top, thick, slab, q):
    """Steel under the tracks: deep girders across the road and slender ones between them."""
    R, last, count = G.R, None, 0
    inner = poly.buffer(-.25)
    for m in np.arange(q["from"] - 6, q["to"] + 7, q.get("every", 2.4)):
        i = int(m)
        p, r = R.p[i] + R.t[i] * (m - i), R.right[i]
        half = q["wall"] + .35
        c = LineString([p - r * half, p + r * half]).intersection(inner)
        if c.geom_type != "LineString" or c.length < 2 * half - .8:
            last = None
            continue
        a, b = np.array(c.coords[0]), np.array(c.coords[-1])
        z = top(np.array([a, b])) - thick
        n = 4                                              # the deck is a little arched
        pts = [a + (b - a) * k / n for k in range(n + 1)]
        zz = top(np.array(pts)) - thick
        for k in range(n):
            beam(S, (*pts[k], zz[k]), (*pts[k + 1], zz[k + 1]), False, .06, thick - slab + .02, "girder", flange=.32)
        count += 1
        row = [(*(p + r * o), float(top((p + r * o)[None])[0]) - slab - .34) for o in np.arange(-half + 1.1, half - .9, 1.7)]
        if last:
            for u, v in zip(last, row):
                beam(S, u, v, False, .05, .35, "girder", flange=.16)
        last = row
    print(f"   {count} girders under the bridge at {q['from']} m")


def wings(S, G, line, side, a, b, soffit, q):
    """The side walls go on outside a bridge and part from the road: whoever slides along gets in and out without meeting a corner."""
    R = G.R
    for m0, d in ((a, -1), (b, 1)):
        rows = []
        given = q.get("wings_after" if d > 0 else "wings_before")
        if given:                                             # [metre, from the middle] for the right and for the left side
            way = np.array(sorted(given[0 if side > 0 else 1]), float)
            ms = np.unique(np.r_[np.arange(way[0, 0], way[-1, 0]), way[:, 0]])[::d]
            places = [(m, np.interp(m, way[:, 0], way[:, 1])) for m in ms]
        else:
            n = q.get("wing", 8)
            places = [(m0 + d * k, np.polyval(line, m0 + d * k) + 1.6 * (k / n) ** 2) for k in range(n + 1)]
        for m, off in places:
            i = int(np.clip(m, 0, R.n - 2))
            p, r = R.p[i] + (R.p[i + 1] - R.p[i]) * (m - i), R.right[i] * side
            behind = float(G.base(p + np.outer(off + np.arange(1.0, 3.7, .5), r))[0].max())
            z = min(max(behind + .35, float(R.z[i]) + .9), soffit(p + r * off) + .9)
            rows.append((p + r * off, p + r * (off + .5), float(R.z[i]) - 1.0, z))
            G.fronts.setdefault(side, []).append((float(m), float(off)))
        for k in range(1, len(rows)):                         # away from the bridge its top only falls
            rows[k] = (*rows[k][:3], min(rows[k][3], rows[k - 1][3]))
        for (p, pb, l, z), (o, ob, l2, z2) in zip(rows[:-1], rows[1:]):
            way = (d * side) < 0                              # seen from the road, which end lies to the left
            A, B = ((p, l, z), (o, l2, z2)) if way else ((o, l2, z2), (p, l, z))
            road = R.z[m0]
            f = lambda v: (v - road) / 10
            quad(S, [(*A[0], A[1]), (*B[0], B[1]), (*B[0], B[2]), (*A[0], A[2])], "stone", [f(A[1]), f(B[1]), f(B[2]), f(A[2])])
            Ab, Bb = (pb, ob) if way else (ob, pb)
            S.face([(*A[0], A[2]), (*B[0], B[2]), (*Bb, B[2]), (*Ab, A[2])], "oldconcrete")
            S.face([(*Bb, B[1]), (*Ab, A[1]), (*Ab, A[2]), (*Bb, B[2])], "oldconcrete")
        p, pb, l, z = rows[-1]
        c = [(*p, l), (*pb, l), (*pb, z), (*p, z)]
        S.face(c if (d * side) < 0 else c[::-1], "oldconcrete")


def guard(G, side, q):
    """The unseen wall a car slides along, 6 cm before the stones: they have slots between the decks and edges at both ends,
    and a car that touched one stood still at once. guard_after: where it goes on, [metre, from the middle], right and left."""
    R = G.R
    at = {}
    for m, off in G.fronts.pop(side):
        at[m] = min(off, at.get(m, 99.0))
    more = q.get("guard_after", [[], []])[0 if side > 0 else 1]
    if more:
        at = {m: o for m, o in at.items() if m < more[0][0]}
    hull = []                                                 # it never turns towards the road, but where the walls themselves do
    for p in sorted(at.items()):
        while len(hull) > 1 and p[0] <= q["to"] and (hull[-1][1] - hull[-2][1]) * (p[0] - hull[-2][0]) >= (p[1] - hull[-2][1]) * (hull[-1][0] - hull[-2][0]):
            hull.pop()
        hull.append(p)
    along_road(G, [(m, side * (o - .06)) for m, o in hull] + [(m, side * o) for m, o in more])


def along_road(G, way):
    """Notes an unseen wall that runs beside the road: way: [(metre, right of the middle), ...]."""
    R = G.R
    ms = np.unique(np.r_[np.arange(np.ceil(way[0][0]), way[-1][0]), [m for m, _ in way]])
    out = []
    for m, o in zip(ms, np.interp(ms, *np.array(way).T)):
        i = int(m)
        p = R.p[i] + (R.p[i + 1] - R.p[i]) * (m - i) + R.right[i] * o
        out.append((*p, float(R.z[i])))
    line = shapely.simplify(LineString(out), .015)
    G.guards.append([list(p) for p in line.coords])


def boards(S, G, poly, top, thick, q):
    """Two boards with red and white stripes on the first girder, for those who drive too high."""
    R = G.R
    for a, d in ((q["from"], -1), (q["to"], 1)):
        m = next((m for m in (range(a - 8, a + 9) if d < 0 else range(a + 8, a - 9, -1)) if poly.contains(Point(R.p[m]))), None)
        if m is None:
            continue
        m += d
        for o in (-3.3, .5):
            o += .6
            l, r = R.p[m] + R.right[m] * o + R.t[m] * d * .0, R.p[m] + R.right[m] * (o + 2.4)
            z = float(top(R.p[m - d][None])[0]) - thick
            c = [l, r] if d < 0 else [r, l]
            quad(S, [(*c[0], z), (*c[1], z), (*c[1], z + .42), (*c[0], z + .42)], "board", [-.4] * 2 + [.4] * 2)
            S.face([(*c[1], z), (*c[0], z), (*c[0], z + .42), (*c[1], z + .42)], "oldconcrete")
