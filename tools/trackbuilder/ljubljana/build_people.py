"""Where people walk, cycle, wait and sit in the city (the track's "people" block), for scripts/world/people.gd.

    python -X utf8 tools/trackbuilder/ljubljana/build_people.py [--picture file.png]        (after build_things and build_close_things)

Writes data/tracks/ljubljana/walks.json. Every way on foot of the map between FROM and TO becomes a row of places half a metre
apart, and each place says how far to its left and right somebody can walk there: over asphalt and paving only, clear of walls,
posts, benches, parked cars and lanes. What the finished track really has there decides, not the map. A crossing is tied to its
light in things.bin. Cycle paths are rows of the same sort."""
import heapq, json, os, pickle, struct, sys, zlib
import numpy as np
import shapely
from shapely import LineString
from scipy.ndimage import distance_transform_edt
import build_close_things as C
from build_close_things import GAME, DRAFT, S, ROAD, PATH, SLAB, KERB, NONE
FROM, TO, REACH = 11950, 12850, 68.0
STEP = .5
BODY = .30                                          # metres somebody keeps from a wall or a post with their middle
WIDE = 3.2                                          # and no further from the middle of their way
RED = 16
GROUND = (PATH, SLAB, KERB, 1, 12, 20, 21, 22, RED, 4)       # paved: paths, slabs, paint, car parks


def read_things():
    b = open(os.path.join(GAME, "things.bin"), "rb").read()
    n = struct.unpack("<I", b[8:12])[0]
    h, o = json.loads(b[12:12 + n]), 12 + n
    return h, lambda p: np.frombuffer(zlib.decompress(b[o + p[0]:o + p[0] + p[1]], -15 if b[o + p[0]] != 0x78 else 15), "<f4")


unit = lambda v: v / max(float(np.hypot(*v)), 1e-9)


class Heights:
    """The very ground of the game at any place."""
    def __init__(self, all, lo, hi):
        head, V, N, K, I = all.streets
        near, T, at, fr = all.track["terrain_near"], [], 0, 0
        for c, r, n, t in head:
            o = np.array([near["x"] + c * 64, near["z"] + r * 64])
            if (o + 64 > lo).all() and (o < hi).all():
                q = I[fr:fr + t * 3].reshape(-1, 3)
                q = q[N[at + q[:, 0], 1] > .5]
                T.append(V[at:at + n][q] + (o[0], 0, o[1]))
            at += n
            fr += t * 3
        cl = json.load(open(os.path.join(GAME, "centerline.json")))
        a, b = FROM - 90, TO + 90
        p = np.c_[cl["x"], cl["y"], cl["z"]][a:b]
        t = np.gradient(p[:, [0, 2]], axis=0)
        t /= np.linalg.norm(t, axis=1)[:, None]
        half, bank = np.array(cl["width"])[a:b] / 2, np.tan(np.radians(np.array(cl["bank_deg"])[a:b]))
        side = np.c_[-t[:, 1], t[:, 0]]
        edge = [np.c_[p[:, 0] + side[:, 0] * half * s, p[:, 1] - bank * half * s, p[:, 2] + side[:, 1] * half * s] for s in (-1, 1)]
        L, R = edge
        T += [np.stack([L[:-1], R[:-1], R[1:]], 1), np.stack([L[:-1], R[1:], L[1:]], 1)]
        self.road = len(T[-1]) * 2
        self.T = np.concatenate(T)
        self.tree = shapely.STRtree(shapely.polygons(self.T[:, :, [0, 2]]))

    def at(self, P, want):
        """want: about how high it should be, where there are bridges."""
        P = np.asarray(P, float)
        i, k = self.tree.query(shapely.buffer(shapely.points(P), .02), predicate="intersects")
        out = np.full(len(P), np.nan)
        a, b, c = self.T[k, 0], self.T[k, 1], self.T[k, 2]
        p = P[i]
        d = (b[:, 0] - a[:, 0]) * (c[:, 2] - a[:, 2]) - (c[:, 0] - a[:, 0]) * (b[:, 2] - a[:, 2])
        ok = np.abs(d) > 1e-9
        d = np.where(ok, d, 1)
        u = ((p[:, 0] - a[:, 0]) * (c[:, 2] - a[:, 2]) - (c[:, 0] - a[:, 0]) * (p[:, 1] - a[:, 2])) / d
        v = ((b[:, 0] - a[:, 0]) * (p[:, 1] - a[:, 2]) - (p[:, 0] - a[:, 0]) * (b[:, 2] - a[:, 2])) / d
        y = a[:, 1] + u * (b[:, 1] - a[:, 1]) + v * (c[:, 1] - a[:, 1])
        for q in np.nonzero(ok)[0]:
            w = want[i[q]] if want is not None else 0
            if np.isnan(out[i[q]]) or abs(y[q] - w) < abs(out[i[q]] - w) or want is None and y[q] > out[i[q]]:
                out[i[q]] = y[q]
        return out


def main():
    all = C.Whole()
    G = C.Ground(all, FROM, TO)
    H = Heights(all, G.lo, G.hi)
    things, part = read_things()
    O = np.array([all.track["origin"]["easting"], all.track["origin"]["northing"]])
    zone = LineString(all.line[FROM:TO]).buffer(REACH)
    flip = lambda p: np.asarray(p, float) * (1, -1)
    items = pickle.load(open(os.path.join(DRAFT, "..", "work", "osm_900.pkl"), "rb"))
    shapes = pickle.load(open(os.path.join(DRAFT, "..", "work", "shapes.pkl"), "rb"))

    # What is in the way: everything that stands there, but not the lanes, which are only forbidden off the crossings.
    size = G.kind.shape
    solid, lanes = np.zeros(size, bool), np.zeros(size, bool)
    n_lanes = sum(len(np.arange(l["from"], l["to"] + .5, 1.0)) for r in all.lanes["roads"] for l in r["lanes"])
    yy, xx = np.ogrid[:size[0], :size[1]]
    def disc(where, x, z, r):
        a, b = (x - G.lo[0]) * S, (z - G.lo[1]) * S
        i0, i1, j0, j1 = (max(int(v), 0) for v in (b - r * S, b + r * S + 2, a - r * S, a + r * S + 2))
        where[i0:i1, j0:j1] |= (yy[i0:i1] - b) ** 2 + (xx[:, j0:j1] - a) ** 2 <= (r * S) ** 2
    t = np.array(all.taken)
    is_lane = np.arange(len(t)) >= len(t) - n_lanes
    near = (t[:, :2] > G.lo - 4).all(1) & (t[:, :2] < G.hi + 4).all(1)
    for (x, z, r), lane in zip(t[near], is_lane[near]):
        disc(lanes if lane else solid, x, z, r if lane else min(r, 2.2) * .9)
    from PIL import Image, ImageDraw
    w = Image.new("1", size[::-1])
    d = ImageDraw.Draw(w)
    for a0, a1, b0, b1, *_ in G.wall:
        d.line([((a0 - G.lo[0]) * S, (a1 - G.lo[1]) * S), ((b0 - G.lo[0]) * S, (b1 - G.lo[1]) * S)], fill=1)
    solid |= np.array(w)
    # seats, from where things.bin has them
    seats, houses = [], []
    for f in ("things.bin", "close_things.bin"):
        b = open(os.path.join(GAME, f), "rb").read()
        n = struct.unpack("<I", b[8:12])[0]
        h, o = json.loads(b[12:12 + n]), 12 + n
        for c in h["chunks"]:
            for kind in ("bench", "stop_house", "cafe_table", "cafe_chair", "planter", "pot", "a_board", "crates", "wheelie"):
                if kind in c.get("sets", {}):
                    p = c["sets"][kind]
                    m = np.frombuffer(zlib.decompress(b[o + p[0]:o + p[0] + p[1]], -15 if b[o + p[0]] != 0x78 else 15), "<f4").reshape(-1, 16)
                    for q in m:
                        at = np.array([q[3] + c["at"][0], q[7] + c["at"][1], q[11] + c["at"][2]])
                        if not zone.contains(shapely.Point(at[0], -at[2]) if False else shapely.Point(at[0], at[2])):
                            continue
                        x, z = np.array([q[0], q[8]]), np.array([q[2], q[10]])
                        if kind == "bench":
                            seats += [[*(at + (x[0] * s - z[0] * .02, 0, x[1] * s - z[1] * .02)), np.arctan2(z[0], z[1]), 0] for s in (-.5, .5)]
                        elif kind == "stop_house":
                            houses.append([at, x / np.linalg.norm(x), z / np.linalg.norm(z)])
                            long = np.linalg.norm(x)
                            seats += [[*(at + (x[0] * s - z[0] * .47, 0, x[1] * s - z[1] * .47)), np.arctan2(z[0], z[1]), 1] for s in (-1.0, -.25, .5)]
                        elif f == "close_things.bin":
                            disc(solid, at[0], at[2], .45)
    # a shelter's own ground is not in the way of those who wait in it; walkers keep to its front
    kind = G.kind
    driven = np.zeros(size, bool)
    w = Image.new("1", size[::-1]); d = ImageDraw.Draw(w)
    d.line([tuple(q) for q in (G.road - G.lo) * S], fill=1, width=int(np.median(all.wide[FROM:TO]) * S))
    driven = np.array(w)
    paved = np.isin(kind, GROUND)
    street = paved | (kind == ROAD) | driven
    blocked = solid | ~paved | lanes | driven
    open_ = distance_transform_edt(~blocked) / S > BODY
    cross_ = distance_transform_edt(~(solid | ~street)) / S > BODY
    cyc_block = solid | ~paved | driven
    open_bike = distance_transform_edt(~cyc_block) / S > .25
    pix = lambda p: tuple(np.clip(((np.asarray(p)[..., k] - G.lo[k]) * S).astype(int), 0, size[1 - k] - 1) for k in (1, 0))

    # the ways of the map
    ways, cycles = [], []
    for k, t, g in items:
        hw = t.get("highway")
        if k != "w" or hw not in ("footway", "path", "pedestrian", "cycleway") or t.get("area") == "yes" or t.get("tunnel") not in (None, "no") or t.get("layer", "0") != "0" or len(g) < 2:
            continue
        p = flip(g - O)
        if not LineString(p).intersects(zone):
            continue
        cross = "crossing" in (t.get("footway"), t.get("path"), t.get("cycleway"))
        if hw == "cycleway" and t.get("foot") not in ("yes", "designated") and not t.get("segregated"):
            continue
        ways.append((p, cross, t.get("crossing")))
    half = [(flip(p), -lat) for p, lat in shapes["cycles"]]        # the side turns over with z
    signals = part(things["signals"]["walks"]).reshape(-1, 8)

    nodes, xy = {}, []
    def node(p):
        k = (round(p[0], 1), round(p[1], 1))
        if k not in nodes:
            nodes[k] = len(xy)
            xy.append(p)
        return nodes[k]
    degree, lines = {}, []
    for p, cross, how in ways:
        ks = [node(q) for q in p]
        for a in ks: degree[a] = degree.get(a, 0) + 1
        for a in ks[1:-1]: degree[a] += 1
        lines.append((ks, cross, how))
    halves = shapely.STRtree([LineString(p) for p, lat in half])
    rows, lost, steep = [], 0.0, 0.0
    for (ks, cross, how) in lines:
        cut = [0] + [i for i in range(1, len(ks) - 1) if degree[ks[i]] > 2] + [len(ks) - 1]
        for a, b in zip(cut, cut[1:]):
            p = np.array([xy[k] for k in ks[a:b + 1]])
            l = LineString(p)
            if l.length < .3:
                rows.append(None) if False else None
            n = max(int(round(l.length / STEP)), 1)
            q = np.array([l.interpolate(v, True).coords[0] for v in np.arange(n + 1) / n])
            t = np.gradient(q, axis=0); t /= np.maximum(np.linalg.norm(t, axis=1), 1e-6)[:, None]
            side = np.c_[-t[:, 1], t[:, 0]]                       # to the right of the way from a to b
            lat = np.arange(-WIDE, WIDE + .01, .125)
            P = q[:, None] + side[:, None] * lat[None, :, None]
            free = (cross_ if cross else open_)[pix(P)]
            if cross:
                free &= np.abs(lat) < 1.3
            # the cyclists' half of a shared path is theirs
            for j in halves.query(l.buffer(.3)):
                hp, hl = half[j]
                hl_line = LineString(hp)
                if hl_line.intersection(l.buffer(.3)).length < min(l.length, 2) * .6:
                    continue
                m = l.interpolate(.5, True)
                u = hl_line.project(m)
                hd = np.array(hl_line.interpolate(u + .2).coords[0]) - np.array(hl_line.interpolate(max(u - .2, 0)).coords[0])
                same = np.sign(hd @ t[len(t) // 2])
                if hl != 0 and not cross:
                    free &= (lat * same * np.sign(hl) < -.15)[None]
            # the strip that leads on best from place to place
            cost, back, runs = [], [], []
            for i in range(n + 1):
                e = np.diff(np.r_[0, free[i].astype(int), 0])
                r = [(lat[s], lat[f - 1]) for s, f in zip(np.nonzero(e == 1)[0], np.nonzero(e == -1)[0])]
                runs.append(r)
            keep = [i for i in range(n + 1) if runs[i]]
            if len(keep) < .5 * (n + 1):
                lost += l.length
                continue
            for c, i in enumerate(keep):
                own = [max(a0, -b0, 0) * .6 + 1.2 * max(.5 - (b0 - a0), 0) for a0, b0 in runs[i]]
                if c == 0:
                    cost.append(own); back.append([0] * len(own)); continue
                prev, cc, bb = runs[keep[c - 1]], [], []
                for (a0, b0), o in zip(runs[i], own):
                    v = [cost[-1][j] + 6 * max(a0 - b1, a1 - b0, 0) for j, (a1, b1) in enumerate(prev)]
                    bb.append(int(np.argmin(v))); cc.append(min(v) + o)
                cost.append(cc); back.append(bb)
            j, pick = int(np.argmin(cost[-1])), {}
            for c in range(len(keep) - 1, -1, -1):
                pick[keep[c]] = runs[keep[c]][j]
                j = back[c][j]
            ks_ = sorted(pick)
            lo, hi = (np.interp(np.arange(n + 1), ks_, [pick[i][v] for i in ks_]) for v in (0, 1))
            gap = max([0] + [v - u - 1 for u, v in zip(ks_, ks_[1:])] + [ks_[0], n - ks_[-1]])
            jump = max([0] + [max(lo[i + 1] - hi[i], lo[i] - hi[i + 1]) for i in range(n)])
            if gap * STEP > 3.0 or jump > .6:
                lost += l.length
                continue
            # down a bank or a flight of steps nobody walks here
            y = H.at(q + side * ((lo + hi) / 2)[:, None], None)
            if n > 4 and np.nanmax(np.r_[0, np.abs(y[4:] - y[:-4])]) > .9:
                steep += l.length
                continue
            # it widens and narrows little by little, or they would be drawn sideways
            far = np.abs(np.arange(n + 1)[:, None] - np.arange(n + 1)) * .15
            slo, shi = (lo[None] - far).max(1), (hi[None] + far).min(1)
            tight = shi - slo < .1
            lo, hi = np.where(tight, lo, slo), np.where(tight, hi, shi)
            light = -1
            if cross:
                mid = np.array(l.interpolate(.5, True).coords[0])
                v = np.hypot(signals[:, 0] - mid[0], signals[:, 2] - mid[1])
                light = int(np.argmin(v)) if v.min() < 6 else -1
            rows.append(dict(a=ks[a], b=ks[b], q=q, side=side, lo=lo, hi=hi, cross=cross, light=light, kind=0))
    # the parts that hang together; small ones apart from all others are left out
    lead = {}
    def root(k):
        while lead.setdefault(k, k) != k: k = lead[k]
        return k
    for r in rows: lead[root(r["a"])] = root(r["b"])
    part_of = {}
    for r in rows: part_of[root(r["a"])] = part_of.get(root(r["a"]), 0) + len(r["q"]) * STEP
    print("parts", sorted((round(v) for v in part_of.values()), reverse=True)[:12], "lost %.0f m, too steep %.0f m" % (lost, steep))
    rows = [r for r in rows if part_of[root(r["a"])] > 150]
    # cycle paths, and the gaps between their ends, mostly at crossings, where they go on
    bikes = []
    for p, off in half:
        for g in shapely.get_parts(LineString(p).intersection(zone)):
            if g.length < 8:
                continue
            n = int(g.length / STEP)
            q = np.array([g.interpolate(v, True).coords[0] for v in np.arange(n + 1) / n])
            t = np.gradient(q, axis=0); t /= np.linalg.norm(t, axis=1)[:, None]
            bikes.append(q + np.c_[-t[:, 1], t[:, 0]] * off)
    ends = [(q[0], unit(q[0] - q[3])) for q in bikes] + [(q[-1], unit(q[-1] - q[-4])) for q in bikes]      # place, the way out of it
    hub, hubs = [-1] * len(ends), 0
    for i, (p, _) in enumerate(ends):
        for j in range(i):
            if hub[i] < 0 and np.hypot(*(p - ends[j][0])) < .8:
                hub[i] = hub[j]
        if hub[i] < 0:
            hub[i], hubs = 1000000 + hubs, hubs + 1
    def bike(q, a, b, light=None):
        t = np.gradient(q, axis=0); t /= np.maximum(np.linalg.norm(t, axis=1), 1e-6)[:, None]
        rows.append(dict(a=a, b=b, q=q, side=np.c_[-t[:, 1], t[:, 0]], lo=np.full(len(q), -.15), hi=np.full(len(q), .15), cross=light is not None, light=-1 if light is None else light, kind=1))
    for k, q in enumerate(bikes):
        bike(q, hub[k], hub[k + len(bikes)])
    linked = 0
    for i in range(len(ends)):
        for j in range(i):
            (p, u), (o, v) = ends[i], ends[j]
            d = o - p
            l = np.hypot(*d)
            if hub[i] == hub[j] or not .8 <= l < 34 or i % len(bikes) == j % len(bikes):
                continue
            d /= l
            if l > 3 and (u @ d < .75 or v @ -d < .75) or l <= 3 and u @ -v < .3:
                continue
            n = max(int(l / STEP), 2)
            w = np.arange(n + 1)[:, None] / n
            bend = l * .33
            q = (1 - w) ** 3 * p + 3 * (1 - w) ** 2 * w * (p + u * bend) + 3 * (1 - w) * w ** 2 * (o + v * bend) + w ** 3 * o
            at = pix(q)
            if solid[at].any():
                continue
            road = (driven | (kind == ROAD))[at].mean() > .3
            light = None
            if road:
                r = np.hypot(signals[:, 0] - q[n // 2, 0], signals[:, 2] - q[n // 2, 1])
                along = np.abs((signals[:, [3, 5] if False else [3, 4]] @ d))
                near_ = np.where(along > .6, r, 99)
                light = int(near_.argmin()) if near_.min() < 9 else -1
            bike(q, hub[i], hub[j], light)
            linked += 1
    print("cycle paths", len(bikes), "links", linked)
    out, used = [], {}
    def number(k): return used.setdefault(k, len(used)) if k >= 0 else -1
    want = None
    for r in rows:
        ys = [H.at(r["q"] + r["side"] * v[:, None], None) for v in (r["lo"], r["hi"])]
        for k, y in enumerate(ys):
            bad = np.isnan(y)
            if bad.any() and not bad.all():
                y[bad] = np.interp(np.nonzero(bad)[0], np.nonzero(~bad)[0], y[~bad])
        if np.isnan(ys[0]).any() or np.isnan(ys[1]).any():
            continue
        e = dict(a=number(r["a"]), b=number(r["b"]), x=np.round(r["q"][:, 0], 2).tolist(), z=np.round(r["q"][:, 1], 2).tolist(), yl=np.round(ys[0], 2).tolist(), yr=np.round(ys[1], 2).tolist(),
                 lo=np.round(r["lo"], 2).tolist(), hi=np.round(r["hi"], 2).tolist())
        if r["cross"]: e["cross"] = r["light"]
        if r["kind"]: e["bike"] = True
        out.append(e)
    for s in seats:
        g = H.at([[s[0], s[2]]], [s[1]])[0]
        s[1] = g if not np.isnan(g) else s[1]
    stops = []
    for at, x, z in houses:
        for s in (-2.9, -1.6, -.2, 1.2, 2.9, 3.7):
            for f in (.35, 1.05) if abs(s) > 2.4 else (.25, .9):
                p = at[[0, 2]] + x * s + z * f
                i = pix(p)
                if paved[i] and not lanes[i] and not driven[i] and distance_transform_edt(~solid[i[0] - 8:i[0] + 9, i[1] - 8:i[1] + 9])[8, 8] / S > .22:
                    stops.append([*p, np.arctan2(z[0], z[1])])
    y = H.at([s[:2] for s in stops], None)
    stops = [[round(float(s[0]), 2), round(float(v), 2), round(float(s[1]), 2), round(float(s[2]), 2)] for s, v in zip(stops, y) if not np.isnan(v)]
    doc = dict(about="Made by tools/trackbuilder/ljubljana/build_people.py; do not edit by hand. ways: places half a metre apart; lo, hi: metres to the right at which one can walk, yl, yr: the ground there; cross: its light in things.bin or -1. seats: place, facing, 1 in a shelter. stops: where people wait for a bus.",
               step=STEP, ways=out, seats=[[round(float(v), 2) for v in s[:4]] + [s[4]] for s in seats], stops=stops)
    json.dump(doc, open(os.path.join(GAME, "walks.json"), "w"), separators=(",", ":"))
    m = lambda f: sum(len(r["x"]) for r in out if f(r)) * STEP
    print("%d ways on foot, %.0f m, %d crossings, %d with lights; cycle paths %.0f m; %d seats, %d places at stops; %.0f kB" % (sum("bike" not in r for r in out), m(lambda r: "bike" not in r), sum("cross" in r and "bike" not in r for r in out),
          sum(r.get("cross", -1) >= 0 and "bike" not in r for r in out), m(lambda r: "bike" in r), len(seats), len(stops), os.path.getsize(os.path.join(GAME, "walks.json")) / 1e3))
    if "--picture" in sys.argv:
        pic = np.zeros((*size, 3), np.uint8)
        pic[:] = (40, 40, 45)
        pic[kind == ROAD] = (90, 90, 95); pic[driven] = (110, 110, 120); pic[paved] = (170, 170, 165); pic[kind == 5] = (70, 120, 60); pic[lanes & paved] = (150, 130, 170); pic[solid] = (20, 20, 20)
        im = Image.fromarray(pic); d = ImageDraw.Draw(im)
        for r in out:
            q = (np.c_[r["x"], r["z"]] - G.lo) * S
            t = np.gradient(q, axis=0); t /= np.maximum(np.linalg.norm(t, axis=1), 1e-6)[:, None]
            sd = np.c_[-t[:, 1], t[:, 0]] * S
            c = (60, 120, 255) if "bike" in r else (255, 60, 60) if r.get("cross", -2) >= 0 else (255, 170, 0) if "cross" in r else (0, 220, 120)
            for v in ("lo", "hi"): d.line([tuple(e) for e in q + sd * np.array(r[v])[:, None]], fill=c, width=2)
        for s in seats: d.ellipse([(s[0] - G.lo[0]) * S - 3, (s[2] - G.lo[1]) * S - 3, (s[0] - G.lo[0]) * S + 3, (s[2] - G.lo[1]) * S + 3], fill=(255, 0, 255))
        for s in stops: d.ellipse([(s[0] - G.lo[0]) * S - 3, (s[2] - G.lo[1]) * S - 3, (s[0] - G.lo[0]) * S + 3, (s[2] - G.lo[1]) * S + 3], fill=(0, 255, 255))
        im.save(sys.argv[sys.argv.index("--picture") + 1])


if __name__ == "__main__":
    main()
