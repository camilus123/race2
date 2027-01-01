"""Every tree of the city: where the map or the laser scan has it, as tall and as wide as the scan measured it.

    python -X utf8 tools/trackbuilder/ljubljana/green_trees.py [--look]        (after green_scan.py, package and buildings)

Writes data/tracks/ljubljana/green_trees.bin, whose layout stands at write(). Nothing in the game moves or trims these
trees any more: all that a branch must keep clear of is dealt with here, see clear()."""
from green_ground import *
import pickle, sys, time
from scipy.spatial import cKDTree
import numba

T0 = time.time()
SETS = os.path.join(GAME, "..", "..", "trees", "city", "trees.json")
PIECE = 256.0


def say(*a):
    print(f"  {time.time() - T0:4.0f} s ", *a, flush=True)


def rnd(x, y, k):
    """A number from 0 to 1 that a place always gets again."""
    v = np.sin(np.round(np.asarray(x) * 4) * 12.9898 + np.round(np.asarray(y) * 4) * 78.233 + k * 37.719) * 43758.5453
    return v - np.floor(v)


def map_things():
    """From the map: trees, woods, scrub, rails and masts in all of the near terrain."""
    from pyproj import Transformer
    from map_shapes import polygons
    f = os.path.join(OUT, "green_map.pkl")
    if os.path.exists(f):
        known = pickle.load(open(f, "rb"))
        if "fences" in known:
            return known
    o = load()[1]["origin"]
    o = np.array([o["easting"], o["northing"]])
    T = Transformer.from_crs(4326, EPSG, always_xy=True)
    conv = lambda g: np.column_stack(T.transform([p["lon"] for p in g if p], [p["lat"] for p in g if p]))
    out = dict(trees=[], shrubs=[], rows=[], masts=[], woods=[], scrub=[], hedges=[], fences=[], grass=[])
    for e in json.load(open(os.path.join(RAW, "osm", "area.json"), encoding="utf-8"))["elements"]:
        t = e.get("tags", {})
        n = t.get("natural")
        if e["type"] == "node":
            k = {"tree": "trees", "shrub": "shrubs"}.get(n) or ("masts" if t.get("power") == "catenary_mast" or t.get("railway") == "catenary_mast" else None)
            if k:
                out[k].append((conv([e])[0] - o, t))
            continue
        k = "rows" if n == "tree_row" else "scrub" if n == "scrub" else "woods" if n == "wood" or t.get("landuse") == "forest" else "hedges" if t.get("barrier") == "hedge" else "fences" if t.get("barrier") in ("fence", "wall", "retaining_wall", "city_wall") else None
        if k is None:
            continue
        if e["type"] == "way":
            g = conv(e["geometry"])
            if k in ("rows", "hedges", "fences"):
                out[k].append((g - o, t))
                if k == "hedges" and t.get("area") == "yes":
                    out[k][-1] = (g - o, dict(t, area="yes"))
            else:
                out[k] += [(q, t) for q in polygons("w", g, o)]
        elif k in ("scrub", "woods"):
            ms = [(m.get("role"), conv(m["geometry"])) for m in e.get("members", []) if m["type"] == "way" and m.get("geometry")]
            if ms:
                out[k] += [(q, t) for q in polygons("r", ms, o)]
    pickle.dump(out, open(f, "wb"))
    return out


def number(s, usual=None):
    try:
        return float(str(s).replace(",", ".").split()[0])
    except (ValueError, IndexError):
        return usual


def things(D):
    """What stands in the streets (build_things.py): kind, x and y, height of its top above the ground, the room it needs, and the ground's height."""
    f = os.path.join(OUT, "street_places.json")
    a = json.load(open(f, encoding="utf-8"))["places"] if os.path.exists(f) else []
    kind, v = np.array([q[0] for q in a], object), np.array([q[1:] for q in a], float).reshape(-1, 4)
    v[:, 1] *= -1
    return kind, v[:, :2], v[:, 2], v[:, 3], D.height(v[:, 0], v[:, 1])


ON_RAILS = ("railcar_end", "railcar_mid", "coach", "engine", "wagon_box", "wagon_tank", "wagon_flat")       # they keep to the rails, and the plants keep clear of those


NOISE_CLEAR = 1.5             # metres every bough and bush keeps from a noise wall, as far up as the wall goes
NOISE_TREE = 3.5              # and so far off a tree nearer than that is moved, on its own side


def noise_walls(fences):
    """The noise walls of the map as one shape, and how high each may be: thing_lines.py builds them from the same lines."""
    own = [(g, max(number(t.get("height"), 0), 3.0)) for g, t in fences if len(g) > 1 and t.get("wall") == "noise_barrier"]
    return shapely.STRtree([shapely.LineString(g) for g, _ in own]), np.array([h for _, h in own])


def barriers(fences, solid):
    """The walls of the map (or its fences) as one shape, and how high each may be: for what keeps clear of them by its own radius."""
    own = [(g, number(t.get("height"), 0) or (2.0 if solid else 1.8)) for g, t in fences if len(g) > 1 and (t.get("barrier") != "fence") == solid]
    return shapely.STRtree([shapely.LineString(g) for g, _ in own]), np.array([h for _, h in own])


VEHICLES = ("parked car", "lorry_box", "trailer", "semi", "coach", "coach_bus")


def from_noise_wall(walls, x, y, most=16.0):
    """For each place: metres to the nearest of the walls (99: none near), its height, and the nearest place on it."""
    tree, high = walls
    d, h, foot = np.full(len(x), 99.0), np.zeros(len(x)), np.column_stack([x, y]).astype(float)
    if len(high) and len(x):
        p = shapely.points(foot)
        (i, k), far = tree.query_nearest(p, max_distance=most, return_distance=True, all_matches=False)
        l = tree.geometries[k]
        d[i], h[i], foot[i] = far, high[k], shapely.get_coordinates(shapely.line_interpolate_point(l, shapely.line_locate_point(l, p[i])))
    return d, h, foot


class Wires:
    """The wires of the railway and of the power lines as build_things.py hung them: street_wires.npz."""
    ROOM = np.array([1.0, .8, 2.5])                     # metres that every bough keeps from one over the rails, of low and of high voltage

    def __init__(self):
        f = os.path.join(OUT, "street_wires.npz")
        d = np.load(f) if os.path.exists(f) else dict(wires=np.zeros((0, 4)), towers=np.zeros((0, 2)))
        self.p, self.kind, self.towers = d["wires"][:, :3].astype(float), d["wires"][:, 3].astype(int), d["towers"]
        self.tree = cKDTree(self.p[:, :2]) if len(self.p) else None

    def near(self, x, y, reach):
        """Pairs [tree, point of a wire] within so many metres of each other as seen from above."""
        by = self.tree.query_ball_point(np.column_stack([x, y]), reach, workers=4) if self.tree else [[] for _ in x]
        i = np.repeat(np.arange(len(x)), [len(q) for q in by])
        return i, np.concatenate([np.asarray(q, int) for q in by]) if len(i) else np.zeros(0, int)

    def gaps(self, x, y, z, tall, diam, row, profiles):
        """For each tree the least room between its crown and a wire beyond what the wire needs, straight across at the wire's
        height and a little below it (99: no wire near), and the height above its foot under which all of it is clear of every wire over it."""
        gap, top = np.full(len(x), 99.0), np.full(len(x), 99.0)
        i, k = self.near(x, y, diam / 2 + self.ROOM.max())
        if not len(i):
            return gap, top
        room = self.ROOM[self.kind[k]]
        d = np.hypot(x[i] - self.p[k, 0], y[i] - self.p[k, 1])
        h = self.p[k, 2] - z[i]
        peak = profiles.max(1)
        ok = d < diam[i] / 2 + room
        i, room, d, h = i[ok], room[ok], d[ok], h[ok]
        np.minimum.at(top, i, h - room)
        for up in np.linspace(-1, 1, 9):                 # the crown's width within the wire's room, above and below it
            at = (h + up * room) / tall[i] * 50
            m = (at >= 0) & (at < 50)
            wide = profiles[row[i[m]], at[m].astype(int)] / peak[row[i[m]]] * diam[i[m]] / 2
            np.minimum.at(gap, i[m], d[m] - wide - room[m] * np.sqrt(1 - up * up))
        return gap, top

    def erase(self, D, G, H):
        """What the scan took for leaves and is a wire, or a tower: takes it out of a picture of heights (fifths of a metre)."""
        n = 0
        ground = D.height(self.p[:, 0], self.p[:, 1])
        r, c = G.cell(self.p[:, 0], self.p[:, 1])
        up = (self.p[:, 2] - ground) * 5
        for what, reach, under in ((2, 5.0, 4.0), (1, 2.0, 1.0), (0, 2.0, .8)):
            m = self.kind == what
            low = np.full(H.shape, 1e3, np.float32)
            np.minimum.at(low, (r[m], c[m]), up[m] - under * 5)
            low = cv2.erode(low, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * int(reach / G.res) + 1,) * 2))
            hit = H > low                                # nothing grows higher than a wire hangs: what the scan has there is the wire
            n += int(hit.sum())
            H[hit] = 0
        for x, y in self.towers:
            r0, c0 = G.cell(np.array([x]), np.array([y]))
            if 0 < r0[0] < G.h and 0 < c0[0] < G.w:
                H[max(r0[0] - 12, 0):r0[0] + 13, max(c0[0] - 12, 0):c0[0] + 13] = 0
        return n


class Clear:
    """How far it is to what no plant may touch."""

    def __init__(self, D, G):
        cfg, info, c = load()
        self.D, self.G, self.R = D, G, Ribbon(c)
        R = self.R
        under = np.zeros(R.n, bool)
        self.tubes = [q for q in D.info["tunnels"] if q.get("ours")]
        for q in self.tubes:
            under[int(q["from"]):int(q["to"]) + 1] = True
        self.under = under
        s = pickle.load(open(os.path.join(WORK, "shapes.pkl"), "rb"))
        self.shapes = s
        a = np.zeros((G.h, G.w), np.uint8)
        for i in range(0, R.n - 1, 4):
            open_ = [k for k in range(i, min(i + 6, R.n)) if not under[k]]        # right up to a tunnel's mouth
            if len(open_) > 1:
                G.draw([R.polygon(open_[0], open_[-1])], a)
        self.road_mask = a
        self.road = away(a, G.res)
        self.lanes_mask = G.draw([q for q in s["all_full"]])
        self.lanes = away(self.lanes_mask, G.res)
        b = pickle.load(open(os.path.join(OUT, "city_shapes.pkl"), "rb"))
        o = np.array([info["origin"]["easting"], info["origin"]["northing"]])
        polys = [shapely.transform(q["poly"], lambda p: p - o) for q in b] + list(s["all_area"]["building"])
        self.house_mask = G.draw(polys)
        self.house = away(self.house_mask, G.res)
        tall = np.zeros((G.h, G.w), np.uint8)
        for q, p in zip(b, polys):
            G.draw([p], tall, int(np.clip(q["height"] + 2.5, 3, 200)))
        # The height of the nearest house, a few metres round each.
        self.house_tall = cv2.dilate(np.maximum(tall, (self.house_mask > 0) * np.uint8(8)), np.ones((29, 29), np.uint8))
        lines = np.ones((G.h, G.w), np.uint8)
        for q in s["rails"]:
            line = q[0] if isinstance(q, tuple) else q
            cv2.polylines(lines, [np.round((np.asarray(line) - (G.x0, G.y1)) * (16 / G.res, -16 / G.res)).astype(np.int32)], False, 0, 1, cv2.LINE_8, 4)
        self.rail = away(1 - lines, G.res)
        decks = []
        for q in s["bridges"]:
            if len(q["line"]) > 1:
                decks.append(shapely.LineString(q["line"]).buffer(q["width"] / 2 + 1.0, cap_style="flat"))
        for a0, b0, *_ in D.info["bridges"]:
            decks.append(R.polygon(int(a0), int(b0), 1.5))
        self.deck = G.draw(decks)
        self.water = G.draw(s["all_area"]["water"])
        # What no bough may hide: lamps, boards, signs and traffic lights. From which height to which, and how far round it.
        kind, at, top, room, ground = things(D)
        self.things = kind, at, room
        lamp, board = kind == "lamp head", kind == "direction board"
        sign = np.array([str(k).startswith(("sign_", "signal_")) and k != "sign_bars" for k in kind], bool)
        m = lamp | board | sign
        self.shown = at[m], np.where(lamp, top - room, np.where(board, .5, top - 1.2))[m] + ground[m], np.where(lamp, top + room, top + .3)[m] + ground[m], np.where(sign, .6, room)[m]
        m = np.isin(kind, VEHICLES)
        self.parked = at[m], ground[m] - 1, top[m] + ground[m] + .1, np.minimum(room[m], 2.4)
        self.paved = away(paved(D, G), G.res)
        fences = map_things()["fences"]
        self.noise, self.walls, self.fences = noise_walls(fences), barriers(fences, True), barriers(fences, False)
        self.near = cKDTree(R.p[~under])
        self.near_z = R.z[~under]

    def front(self, x, y):
        """Whether a place is on the front of a tunnel or in its opening: there the ground's height drops to the road, and
        what stands on it hangs in the air. Further in, the hill lies high over the tube."""
        x, y = np.asarray(x, float), np.asarray(y, float)
        out = np.zeros(x.shape, bool)
        for t in self.D.info["tunnels"]:
            for m in t["mouths"]:
                at, way = np.array([m["place"][0], -m["place"][2]]), np.array([m["way"][0], -m["way"][1]])
                dx, dy = x - at[0], y - at[1]
                on, off = dx * way[0] + dy * way[1], np.abs(dx * way[1] - dy * way[0])
                near = (np.abs(on) < 12) & (off < m["half"] + m["wide"] + 2)
                if not near.any():
                    continue
                e = 1.0
                h = self.D.height(x[near], y[near])
                drop = np.max([np.abs(self.D.height(x[near] + a, y[near] + b) - h) for a, b in ((e, 0), (-e, 0), (0, e), (0, -e))], 0)
                inside = (on[near] > -3.5) & (off[near] < m["half"] + 1)
                out[near] |= (drop > 1.5) | (inside & (h < m["place"][1] + t["height"] + 2.2))
        return out

    def at(self, what, x, y):
        r, c = self.G.cell(x, y)
        return what[r, c] / 20.0

    def widths(self, x, y, z, tall, diam, row, profiles):
        """What each tree's crown may measure where it stands: for every fiftieth of its height as far as the next thing that is in its way there."""
        out = diam.copy()
        peak = profiles.max(1)
        road, lanes, house, rail = (self.at(w, x, y) for w in (self.road, self.lanes, self.house, self.rail))
        zr = self.near_z[self.near.query(np.column_stack([x, y]), workers=4)[1]]
        r, c = self.G.cell(x, y)
        high = self.house_tall[r, c].astype(float)
        noise, noise_high, _ = from_noise_wall(self.noise, x, y)
        wall, wall_high, _ = from_noise_wall(self.walls, x, y)
        for gap, lo, hi in ((wall - .25, np.full(len(x), -1.0), wall_high + .2), (noise - NOISE_CLEAR, np.full(len(x), -1.0), noise_high + .5), (road - .5, zr - z - 1.0, zr - z + 4.75), (lanes - .1, np.full(len(x), -1.0), np.full(len(x), 4.1)), (house - .45, np.full(len(x), -1.0), high), (rail - 2.7, np.full(len(x), -1.0), np.full(len(x), 8.5))):
            near = np.nonzero(gap < 12)[0]
            for k in range(50):
                at = (k + .5) / 50 * tall[near]
                m = (at > lo[near]) & (at < hi[near])
                i = near[m]
                share = profiles[row[i], k] / peak[row[i]]
                m = share > .14               # the trunk is dealt with elsewhere
                i, share = i[m], share[m]
                out[i] = np.minimum(out[i], 2 * np.maximum(gap[i], 0) / share)
        at, low, high, room = (np.concatenate(q) for q in zip(self.shown, self.parked))
        if len(at) and len(x):
            by = cKDTree(np.column_stack([x, y])).query_ball_point(at, 10 + room, workers=4)
            j = np.repeat(np.arange(len(at)), [len(q) for q in by])
            i = np.concatenate([np.asarray(q, int) for q in by])
            gap = np.hypot(x[i] - at[j, 0], y[i] - at[j, 1]) - room[j]
            for k in range(50):
                h, share = z[i] + (k + .5) / 50 * tall[i], profiles[row[i], k] / peak[row[i]]
                m = (h > low[j]) & (h < high[j]) & (share > .14)
                np.minimum.at(out, i[m], 2 * np.maximum(gap[m], 0) / share[m])
        return out

    def beside(self, x, y, need, most=2.6, posts=0.0):
        """Moves what stands in one of the things out of it; and which could not be moved so far. `need`: metres beyond the thing's own room;
        `posts`: more of it beside lamps, signals and other poles, which a trunk right beside them seems to grow into."""
        kind, at, room = self.things
        m = ~np.isin(kind, ON_RAILS + ("lamp head",))
        at, room = at[m], room[m] + posts * np.array([str(k).startswith(("lamp", "signal", "pole")) for k in kind[m]])
        p0 = np.column_stack([x, y])
        p, left = p0.copy(), np.zeros(len(x), bool)
        for turn in range(5):
            left[:] = False
            for k, near in enumerate(cKDTree(p).query_ball_point(at, room + need.max())):
                for i in near:
                    v = p[i] - at[k]
                    d = np.hypot(*v)
                    if d < room[k] + need[i] - 1e-6:
                        left[i] = True
                        if turn < 4:
                            p[i] = at[k] + (v / d if d > .01 else np.array([1.0, 0])) * (room[k] + need[i])
        left |= np.hypot(*(p - p0).T) > most
        p[left] = p0[left]
        return p[:, 0], p[:, 1], left


def trunk(diam, row, profiles):
    """How thick a tree is at its foot: half of it, with the roots."""
    return np.maximum(.0165 * 1.6 * diam / (2 * profiles.max(1)[row]), .08)


@numba.njit(cache=False)
def falls(x, y, z, tall, start, near, px, py, pz, half0, sun):
    """How far the farthest place on the road is that a tree's shadow falls on at some hour, or 0: the sums of _fall_on_road() in forest.gd."""
    out = np.zeros(len(x))
    for k in range(len(x)):
        for j in range(start[k], start[k + 1]):
            i = near[j]
            dx, dz = x[k] - px[i], -(y[k] - py[i])
            away = np.sqrt(dx * dx + dz * dz)
            if away > 160 or away <= out[k]:
                continue
            half = half0[i] + tall[k] * .2
            if away < half:
                out[k] = max(out[k], half)
                continue
            low, high = (z[k] + tall[k] * .1 - pz[i]) / (away + half), (z[k] + tall[k] - pz[i]) / (away - half)
            if high <= 0:
                continue
            mid, wide = np.degrees(np.arctan2(dz, dx)), np.degrees(np.arcsin(half / away))
            for a in range(int(np.floor(mid - wide)), int(np.ceil(mid + wide)) + 1):
                s = sun[a % 360]
                if s > 0 and s > low and s < high:
                    out[k] = away + half
                    break
    return out


def sun_table(lat):
    import re
    src = open(os.path.join(GAME, "..", "..", "..", "scripts", "world", "sky_env.gd"), encoding="utf-8").read()
    value = lambda n: float(re.search(r"const %s\s*(?::[^=]*)?:?=\s*(-?[\d.]+)" % n, src).group(1))
    moon = np.array([float(v) for v in re.search(r"const MOON := Vector3\(([^)]*)\)", src).group(1).split(",")])
    lat, dec = np.radians(lat), np.radians(value("DECLINATION"))
    h = np.radians((np.arange(1440) / 60 - value("SOLAR_NOON")) * 15)
    up = np.sin(lat) * np.sin(dec) + np.cos(lat) * np.cos(dec) * np.cos(h)
    east, north = -np.cos(dec) * np.sin(h), np.cos(lat) * np.sin(dec) - np.sin(lat) * np.cos(dec) * np.cos(h)
    v = np.vstack([np.column_stack([east, up, -north]), moon])
    v /= np.linalg.norm(v, axis=1)[:, None]
    out = np.zeros(360)
    for q in v:
        if q[1] > np.sin(np.radians(4.0)):
            out[int(np.degrees(np.arctan2(q[2], q[0])) % 360) % 360] = q[1] / np.hypot(q[0], q[2])
    return out


def street_kinds(p, tags, tall, diam, ways, hand, names, metre, off):
    """One kind for each street's row: what somebody chose, what the map names, or one that is as slender as its trees are."""
    segs, who = [], []
    for w in ways:
        if w["name"] and w["kind"] != "motorway":
            for a, b in zip(w["line"][:-1], w["line"][1:]):
                n = max(int(np.hypot(*(b - a)) / 6), 1)
                segs += [a + (b - a) * (k + .5) / n for k in range(n)]
                who += [w["name"]] * n
    d, i = cKDTree(np.array(segs)).query(p, distance_upper_bound=19, workers=4)
    street = np.array([who[k] if k < len(who) else "" for k in i], object)
    out = np.full(len(p), -1)
    usual = ["lime", "maple", "chestnut", "lime_b", "birch", "plane"]
    for s in sorted(set(street) - {""}):
        m = np.nonzero(street == s)[0]
        said = [hand["genus"].get(str(t.get("genus") or t.get("species", "")).split(" ")[0]) for t in (tags[k] for k in m)]
        said = [q for q in said if q]
        slim = np.median(diam[m] / tall[m])
        if s in hand["streets"]:
            k = hand["streets"][s]
        elif len(said) > 2:
            k = max(set(said), key=said.count)
        elif slim < .32:
            k = "column"
        else:
            k = usual[int(rnd(len(s) * 7 + ord(s[0]), sum(map(ord, s)) % 97, 3) * (6 if slim > .5 and np.median(tall[m]) > 10 else 5))]
        out[m] = names.index(k)
    for a, b, near, far, kind in hand.get("stretches", []):    # along a part of the drive only
        m = (metre >= a) & (metre <= b) & (off >= near) & (off <= far)
        out[m] = names.index(kind)
    return out, street


def main():
    D = Drawn()
    G = Grid(D, .5)
    hand = json.load(open(os.path.join(HERE, "green.json"), encoding="utf-8"))
    models = json.load(open(SETS))["trees"]
    names = [t["name"] for t in models]
    profiles = np.array([t["widest"] for t in models])
    M = map_things()
    say("map:", {k: len(v) for k, v in M.items()})
    C = Clear(D, G)
    say("what is in the way")
    T, there = scan(G, "tall")
    L, _ = scan(G, "low")
    W = Wires()
    say(W.erase(D, G, T) / 4, "square metres of wires in what the scan took for leaves")
    P, _ = scan(G, "plants")
    B, _ = scan(G, "ground")
    walls = C.house < 1.3 * 20
    H = np.maximum(T, np.where(L > 10, L, 0))
    H[walls] = 0
    H[cv2.blur((H > 9).astype(np.float32), (7, 7)) < .22] = 0            # wires, lamps, signs
    crown = cv2.morphologyEx(H, cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5)))
    crown[walls] = 0
    S = cv2.GaussianBlur(crown.astype(np.float32) / 5, (0, 0), 1.8)
    del T
    say("crowns")
    # Tops: the highest place within what a crown of that height measures.
    top = np.zeros(S.shape, bool)
    for a, b, r in ((2.6, 7, 3), (7, 14, 4), (14, 21, 6), (21, 60, 7)):
        k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * r + 1, 2 * r + 1))
        top |= (S >= cv2.dilate(S, k) - 1e-6) & (S > a) & (S <= b)
    r, c = np.nonzero(top)
    tx, ty = G.place(r, c)
    th = cv2.dilate(crown, np.ones((5, 5), np.uint8))[r, c] / 5
    say(len(r), "tops in the scan")
    box = lambda p: (p[:, 0] > G.x0 + 2) & (p[:, 0] < G.x0 + G.w * G.res - 2) & (p[:, 1] < G.y1 - 2) & (p[:, 1] > G.y1 - G.h * G.res + 2)
    mapped = [(p, t) for p, t in M["trees"]]
    for line, t in M["rows"]:
        l = shapely.LineString(line)
        mapped += [(np.array(l.interpolate(d).coords[0]), t) for d in np.arange(3, l.length, 8.0)]
    f = os.path.join(OUT, "street_places.json")            # the beds that build_things.py made for young trees
    if os.path.exists(f):
        mapped += [(np.array([x, -z]), {"height": high, "genus": genus, **(dict(zip(("wide", "model"), own)))}) for x, z, high, genus, *own in json.load(open(f, encoding="utf-8")).get("trees", [])]
    mapped += [(C.R.p[m0] + C.R.t[m0] * (m - m0) + C.R.right[m0] * right, {"height": high, "wide": wide, "model": model}) for m, right, high, wide, model in hand.get("own_trees", []) for m0 in [int(m)]]
    p = np.array([q[0] for q in mapped])
    tags = [q[1] for q in mapped]
    ok = box(p)
    p, tags = p[ok], [t for t, k in zip(tags, ok) if k]
    r, c = G.cell(p[:, 0], p[:, 1])
    big = cv2.dilate(crown, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (7, 7)))[r, c] / 5
    known = there[r, c]
    # Tops that are a tree of the map: within its crown.
    d, i = cKDTree(p).query(np.column_stack([tx, ty]), workers=4)
    free = d > np.clip(1.6 + .13 * np.maximum(big[i], th), 2.2, 5.0)
    # Felled since the scan: the newer photo shows paving there.
    ph = np.load(os.path.join(WORK, "photo_ground.npz"))["rgb"]
    f = ph.astype(np.int16)
    grey = (f.sum(2) > 330) & (np.abs(f[..., 0] - f[..., 1]) < 14) & (f[..., 2] - f[..., 1] > -16)
    paved = cv2.blur(grey.astype(np.float32), (5, 5))
    pr, pc = np.clip((D.y1 + 1 - ty).astype(int), 0, paved.shape[0] - 1), np.clip((tx - D.x0 + 1).astype(int), 0, paved.shape[1] - 1)
    gone = paved[pr, pc] > .6
    say("of these", int((~free).sum()), "are on the map too,", int((free & gone).sum()), "gone in the newer photo")
    keep = free & ~gone
    n0 = len(p)
    X, Y = np.concatenate([p[:, 0], tx[keep]]), np.concatenate([p[:, 1], ty[keep]])
    tags += [{}] * int(keep.sum())
    tall = np.concatenate([np.where(big > 2.6, big, 0), th[keep]])
    tall = np.where(tall > 34, 34 + rnd(X, Y, 12) * 2, tall)             # a mast or a wire among the leaves
    # Crowns: every square metre with leaves goes to the tree it is nearest to, measured in crowns.
    small = cv2.resize(crown, (G.w // 2, G.h // 2), interpolation=cv2.INTER_AREA)
    r, c = np.nonzero(small > 10)
    q = np.column_stack([G.x0 + c + .5, G.y1 - r - .5])
    reach = .9 + .13 * np.maximum(tall, 5)
    d, i = cKDTree(np.column_stack([X, Y])).query(q, k=4, distance_upper_bound=9.5, workers=4)
    share = np.where(i < len(X), d / np.append(reach, 1)[i], 1e9)
    b = share.argmin(1)
    i, share, d = i[np.arange(len(q)), b], share.min(1), d[np.arange(len(q)), b]
    ok = (share < 2.6) & (small[r, c] / 5 > .22 * np.append(tall, 0)[i])
    area = np.bincount(i[ok], minlength=len(X)).astype(float)
    diam = 2 * np.sqrt(area / np.pi) * 1.10
    say("crowns shared out")
    # Trees of the map that the scan does not know: planted later, or outside of it.
    r1, r2 = rnd(X, Y, 1), rnd(X, Y, 2)
    lost = tall < 2.6
    said = np.array([number(t.get("height"), 0) or 0 for t in tags])
    since = np.array([number(str(t.get("start_date", ""))[:4], 0) or 0 for t in tags])
    inside = np.concatenate([known, np.ones(len(X) - n0, bool)])
    tall = np.where(lost, np.where(inside, 4.6 + 2.6 * r1, 8 + 7 * r1), tall)
    tall = np.where(lost & (since > 2018), 4.4 + 1.6 * r1, tall)
    tall = np.where(lost & (said > 2), said, tall)
    diam = np.where(lost, tall * (.42 + .16 * r2), diam)
    diam = np.clip(diam, np.maximum(1.4, .22 * tall), np.minimum(1.12 * tall, 17))
    # Woods outside the scan.
    have = np.zeros((G.h // 8, G.w // 8), np.uint8)
    G4 = Grid(D, 4.0)
    woods = G4.draw([g for g, _ in M["woods"]])
    r, c = np.nonzero((woods[:there[::8, ::8].shape[0], :there[::8, ::8].shape[1]] > 0) & ~there[::8, ::8])
    x, y = G4.place(r, c)
    pick = rnd(x, y, 5) < 16 / 33.0            # one on 33 square metres
    x, y = x[pick] + (rnd(x, y, 6)[pick] - .5) * 4, y[pick] + (rnd(x, y, 7)[pick] - .5) * 4
    far = len(X)
    slow = .5 + .5 * np.sin(x / 61 + np.sin(y / 47) * 2) * np.sin(y / 53 + np.sin(x / 71) * 2)
    X, Y = np.concatenate([X, x]), np.concatenate([Y, y])
    tall = np.concatenate([tall, 15 + 8 * slow + 6 * rnd(x, y, 8)])
    diam = np.concatenate([diam, 6.2 + 3 * rnd(x, y, 9)])
    tags += [{}] * len(x)
    say(far, "trees, and", len(x), "in woods outside the scan")
    # Needles stop the laser, in March bare crowns do not.
    a = cv2.blur(np.minimum(B, 60).astype(np.float32), (9, 9))
    b = cv2.blur(np.minimum(P, 250).astype(np.float32), (9, 9))
    r, c = G.cell(X, Y)
    through = a[r, c] / np.maximum(a[r, c] + b[r, c], 1e-3)
    in_wood = G4.draw([g for g, _ in M["woods"]])[np.minimum(r // 8, G4.h - 1), np.minimum(c // 8, G4.w - 1)] > 0
    crowd = cv2.blur((small > 25).astype(np.float32), (61, 61))[np.minimum(r // 2, small.shape[0] - 1), np.minimum(c // 2, small.shape[1] - 1)]
    in_wood |= crowd > .55
    print("   share of the laser through the crown, tenths:", np.histogram(through[:far][tall[:far] > 8], 10, (0, 1))[0], "wood:", np.histogram(through[:far][in_wood[:far]], 10, (0, 1))[0])
    needles = np.where(np.arange(len(X)) < far, (through < .13) & (tall > 5.5), False)
    needles[far:] = rnd(X[far:], Y[far:], 11) < .15 + .5 * (1 - slow)
    r1, r2, r3 = rnd(X, Y, 1), rnd(X, Y, 2), rnd(X, Y, 3)
    ix = names.index
    row = np.full(len(X), ix("wood"))
    # Gardens and parks: neighbours are often of one kind.
    mixed = ["lime", "maple", "chestnut", "birch", "wood", "lime_b", "maple", "wood", "birch", "lime", "column", "plane"]
    patch = rnd(np.floor(X / 34) * 9, np.floor(Y / 34) * 9, 21)
    pick = np.where(r1 < .5, patch, r2)
    row = np.array([ix(k) for k in mixed])[np.minimum((pick * len(mixed)).astype(int), len(mixed) - 1)]
    row = np.where((diam / tall < .30) & (r3 < .6), ix("column"), row)
    row = np.where((diam / tall > .75) & (row == ix("birch")), ix("maple"), row)
    row = np.where(in_wood, np.where(r1 < .74, ix("wood"), np.where(r1 < .84, ix("lime_b"), np.where(r1 < .92, ix("maple"), ix("birch")))), row)
    single = np.array([bool(t) for t in tags]) & ~in_wood
    # A row that only the scan knows is one of the street as well; of what else it saw there most is.
    seen = ~np.array([bool(t) for t in tags]) & ~in_wood & (tall > 6.5) & (r2 < .85)
    single |= seen
    p = np.column_stack([X, Y])
    metre = cKDTree(C.R.p).query(p, workers=4)[1]
    off = ((p - C.R.p[metre]) * C.R.right[metre]).sum(1)
    own, street = street_kinds(p[single], [t for t, k in zip(tags, single) if k], tall[single], diam[single], C.shapes["ways"], hand, names, metre[single], off[single])
    row[single] = np.where(own >= 0, own, row[single])
    evergreen = np.array([t.get("leaf_type") == "needleleaved" or t.get("leaf_cycle") == "evergreen" for t in tags])
    leafy = np.array([t.get("leaf_type") == "broadleaved" for t in tags])
    needles = (needles & ~leafy) | evergreen
    row = np.where(needles, np.where((tall > 21) & (r2 < .55), ix("spruce_old"), ix("spruce_full")), row)
    for k, t in enumerate(tags):
        g = hand["genus"].get(str(t.get("genus") or t.get("species", "")).split(" ")[0]) if t else None
        if g:
            row[k] = ix(g)
    little = (tall < 7.0) & ~needles
    row = np.where(little, np.where(single & ~seen, ix("young"), ix("shrub")), row)
    for k, t in enumerate(tags):                           # set by hand, clipped ones too
        if t.get("model"):
            row[k], tall[k], diam[k], little[k] = ix(t["model"]), t["height"], t["wide"], True
    # A model looks right only about as slender as it was grown: elsewhere a broader or a slimmer one stands in, except in a street's row.
    native = np.array([2 * max(t["widest"]) * t.get("wide", 1.0) for t in models])
    fixed = needles | little
    fixed[np.nonzero(single)[0][own >= 0]] = True
    slim = diam / tall
    for m, others in (((slim > 1.3 * native[row]) & ~fixed, ["lime_b", "lime", "maple", "chestnut", "plane"]), ((slim < .62 * native[row]) & ~fixed, ["wood", "birch", "wood", "lime_b", "column"])):
        i = np.nonzero(m)[0]
        fit = np.abs(np.log(slim[i, None] / native[[ix(k) for k in others]])) + .6 * np.stack([rnd(X[i], Y[i], 60 + k) for k in range(len(others))], 1)
        row[i] = np.array([ix(k) for k in others])[fit.argmin(1)]
    diam = np.clip(diam, .60 * native[row] * tall, 1.36 * native[row] * tall)
    # Out of the way. A tree of the map a little inside a lane is moved out of it, others are not there.
    x, y, stuck = C.beside(X, Y, np.maximum(.1 + .012 * tall, trunk(diam, row, profiles) + .02), posts=.6)
    say(int(((x != X) | (y != Y)).sum()), "moved out of what stands in the streets")
    X, Y = x, y
    # Out of the noise walls, each to its own side.
    d, _, foot = from_noise_wall(C.noise, X, Y)
    m = d < NOISE_TREE
    v = np.column_stack([X, Y])[m] - foot[m]
    v = np.where(d[m, None] > .05, v / np.maximum(d[m, None], .05), (1.0, 0.0))
    X, Y = X.copy(), Y.copy()
    X[m], Y[m] = (foot[m] + v * NOISE_TREE).T
    say(int(m.sum()), "moved away from noise walls")
    # And out of all other walls and fences, by the trunk's own radius and a little more.
    thick = trunk(diam, row, profiles)
    for which, what, more in ((C.walls, "walls", .30), (C.fences, "fences", .15)):
        d, _, foot = from_noise_wall(which, X, Y, 3.0)
        need = thick + more
        m = d < need
        v = np.column_stack([X, Y])[m] - foot[m]
        v = np.where(d[m, None] > .02, v / np.maximum(d[m, None], .02), (1.0, 0.0))
        X[m], Y[m] = (foot[m] + v * need[m, None]).T
        say(int(m.sum()), "moved out of", what)
    p = np.column_stack([X, Y])
    keep = np.ones(len(X), bool)
    def drop(m, why):
        if m.dtype != bool:                                # numbers of trees
            m = np.isin(np.arange(len(keep)), m)
        say(f"{int((m & keep).sum()):7d} {why}")
        keep[m] = False
    for a, b, near, far in hand.get("no_bushes", []):      # mown lawn: only what the map or somebody by hand set there
        drop((metre >= a) & (metre <= b) & (off >= near) & (off <= far) & (row == ix("shrub")), "a bush on a mown lawn")
    road, lane, house, rail = (C.at(w, X, Y) for w in (C.road, C.lanes, C.house, C.rail))
    r, c = G.cell(X, Y)
    drop(stuck, "in what stands in the streets")
    drop(road < .9, "on the driven road")
    drop(lane < .35, "on other roads")
    drop(house < .7, "in houses")
    drop(from_noise_wall(C.noise, X, Y)[0] < NOISE_CLEAR, "at noise walls")
    drop(from_noise_wall(C.walls, X, Y, 3.0)[0] < thick + .1, "still in walls")
    drop(from_noise_wall(C.fences, X, Y, 3.0)[0] < thick + .03, "still in fences")
    x, y, stuck = C.beside(X, Y, thick + .01)
    drop(stuck | (x != X) | (y != Y), "between a wall and what stands in the streets")
    drop(C.house[G.cell(X, Y)] / 20.0 < thick + .3, "too near a house for its trunk")
    drop(rail < 3.0, "on rails")
    drop((C.deck[r, c] > 0), "under or on bridges")
    drop((C.water[r, c] > 0) & (np.arange(len(X)) >= n0), "in water")
    s = np.array([m[0] for m in M["masts"]])
    drop(cKDTree(s).query(p, workers=4)[0] < 1.6, "at masts")
    R = C.R
    tube = cKDTree(R.p[C.under])
    ends = [q["place"][:1] + [-q["place"][2]] for t in D.info["tunnels"] for q in t["mouths"]] + [R.p[int(q[k])] for q in C.tubes for k in ("from", "to")]
    drop(cKDTree(np.array(ends)).query(p)[0] < 11, "at tunnel mouths")
    order = np.argsort(-(tall + 100 * (np.arange(len(X)) < n0)))
    # Not two in one place.
    alive = keep.copy()
    pairs = cKDTree(p[keep]).query_pairs(1.5, output_type="ndarray")
    ids = np.nonzero(keep)[0][pairs]
    worse = np.where((tall + 100 * (np.arange(len(X)) < n0))[ids[:, 0]] < (tall + 100 * (np.arange(len(X)) < n0))[ids[:, 1]], ids[:, 0], ids[:, 1])
    m = np.zeros(len(X), bool)
    m[worse] = True
    drop(m, "two in one place")
    z = np.full(len(X), 0.0)
    z[keep] = D.height(X[keep], Y[keep])
    may = np.where(keep, C.widths(X, Y, z, tall, diam, row, profiles), 0)
    # Clear of the wires: narrower beside one, lower under one, or none.
    i = np.nonzero(keep)[0]
    gap, top = W.gaps(X[i], Y[i], z[i], tall[i], np.minimum(diam[i], may[i]), row[i], profiles)
    m = gap < 0
    i, gap, top = i[m], gap[m], top[m]
    narrow = np.minimum(diam[i], may[i]) + 2 * gap
    side = narrow > .7 * diam[i]
    may[i[side]] = narrow[side]
    j, lower = i[~side], np.minimum(top[~side] - .2, tall[i[~side]])
    short = lower >= np.maximum(4.0, .4 * tall[j])         # less than that is no tree any more: somebody has felled it
    share = lower / tall[j]
    k = j[short]
    tall[k], diam[k], may[k] = lower[short], diam[k] * share[short], np.minimum(may[k], diam[k] * share[short])
    small = k[(tall[k] < 7.0) & ~needles[k]]
    row[small] = ix("young")
    may[k] = np.minimum(may[k], C.widths(X[k], Y[k], z[k], tall[k], diam[k], row[k], profiles))
    say(f"{len(i)} trees at a wire: {int(side.sum())} made narrower, {int(short.sum())} lower")
    drop(j[~short], "under a wire")
    # Too little room: first a tree that keeps its boughs higher up or closer, then none.
    tight = keep & (may < .62 * diam)
    for other, taller in (("lime_b", 1.12), ("plane", 1.18), ("column", 1.0)):
        i = np.nonzero(tight & ~needles)[0]
        t2, d2, k2 = tall[i] * taller, np.minimum(diam[i], .34 * tall[i] if other == "column" else 99), np.full(len(i), ix(other))
        m2 = C.widths(X[i], Y[i], z[i], t2, d2, k2, profiles)
        good = (m2 > .8 * d2) & (tall[i] > (9 if other != "column" else 5))
        g = i[good]
        tall[g], diam[g], row[g], may[g] = t2[good], d2[good], k2[good], m2[good]
        tight[g] = False
    drop(may < np.maximum(.16 * tall, 1.1), "no room for a crown")
    diam = np.minimum(diam, may)
    i = np.nonzero(keep)[0]                                # those that were made taller above may have met one again
    drop(i[W.gaps(X[i], Y[i], z[i], tall[i], diam[i], row[i], profiles)[0] < -.05], "still at a wire")
    # The foot ends in the ground all round, downhill too.
    wide = diam / (2 * profiles.max(1)[row])
    i = np.nonzero(keep)[0]
    low = z[i].copy()
    for a in range(8):
        f = .0165 * wide[i]
        low = np.minimum(low, D.height(X[i] + np.cos(a * np.pi / 4) * f, Y[i] + np.sin(a * np.pi / 4) * f))
    z[i] = np.minimum(z[i] - .004 * tall[i], low + np.maximum(.03 * tall[i] - .15, 0))
    X, Y, z, tall, diam, row = (v[i] for v in (X, Y, z, tall, diam, row))
    say(len(X), "trees:", {names[k]: int(v) for k, v in enumerate(np.bincount(row, minlength=len(names)))})
    # Shadows on the road.
    at = np.arange(0, R.n, 8)
    at = at[~C.under[at]]
    near = cKDTree(R.p[at]).query_ball_point(np.column_stack([X, Y]), 160, workers=4)
    start = np.concatenate([[0], np.cumsum([len(q) for q in near])]).astype(np.int64)
    flat = np.concatenate([np.array(q, np.int64) for q in near])
    dark = falls(X, Y, z, tall, start, flat, R.p[at, 0], R.p[at, 1], R.z[at], R.w[at] / 2 + 34, sun_table(D.info["latitude"]))
    say(int((dark > 0).sum()), "throw their shadow on the road")
    write(os.path.join(GAME, "green_trees.bin"), D, X, Y, z, tall, diam, row, dark)
    np.savez_compressed(os.path.join(OUT, "green_trees.npz"), x=X, y=Y, z=z, tall=tall, diam=diam, row=row, dark=dark)


def write(f, D, x, y, z, tall, diam, row, dark):
    """"GREE", version 1, pieces of 256 m from west to east and from north to south; for each piece the number of its first tree, and one more;
    for each the height its trees count from; then 12 bytes a tree: metres east and south in the piece * 256 and centimetres up, two bytes each,
    height / 0.2 m, width of the crown / 0.1 m, row in the set of trees, a number of its own, and metres / 2 to the farthest place on the road that its shadow falls on; one byte is free."""
    nx, nz = (D.m["cols"] - 1) // 128, (D.m["rows"] - 1) // 128
    e, s = x - D.x0, D.y1 - y
    px, pz = np.clip((e / PIECE).astype(int), 0, nx - 1), np.clip((s / PIECE).astype(int), 0, nz - 1)
    order = np.lexsort((s, e, pz * nx + px))
    e, s, z, tall, diam, row, dark, px, pz = (v[order] for v in (e, s, z, tall, diam, row, dark, px, pz))
    piece = pz * nx + px
    first = np.concatenate([[0], np.cumsum(np.bincount(piece, minlength=nx * nz))]).astype("<u4")
    base = np.array([z[a:b].min() if b > a else 0 for a, b in zip(first[:-1], first[1:])], "<f4")
    rec = np.zeros(len(e), np.dtype([("x", "<u2"), ("z", "<u2"), ("y", "<u2"), ("tall", "u1"), ("wide", "u1"), ("row", "u1"), ("own", "u1"), ("dark", "u1"), ("free", "u1")]))
    rec["x"], rec["z"] = np.clip((e - px * PIECE) * 256, 0, 65535), np.clip((s - pz * PIECE) * 256, 0, 65535)
    rec["y"] = np.round((z - base[piece]) * 100)
    rec["tall"], rec["wide"] = np.clip(np.round(tall / .2), 1, 255), np.clip(np.floor(diam / .1), 1, 255)
    rec["row"], rec["own"] = row, rnd(e, s, 31) * 255
    rec["dark"] = np.clip(np.ceil(dark / 2), 0, 255)
    with open(f, "wb") as o:
        o.write(b"GREE" + struct.pack("<III", 1, nx, nz) + first.tobytes() + base.tobytes() + rec.tobytes())
    say(os.path.basename(f), len(e), f"{os.path.getsize(f) / 1e6:.2f} MB")


if __name__ == "__main__":
    main()
