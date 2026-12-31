"""What stands in the streets: lamps and their light, traffic lights, signs, fences, benches, parked cars, the railway.

    python -X utf8 tools/trackbuilder/ljubljana/build_things.py        (after build_streets.py and build_city.py)

From OpenStreetMap (osm/area.json); things.json holds what is set by hand. Writes into data/tracks/ljubljana:
  things.bin        the shapes and where they stand, in squares of the map; scripts/track/street_things.gd reads it
  things.png        the pictures on signs and posters
  street_light.bin  the light of the lamps on the ground (thing_light.py)
and the block "things" of track.json.

things.bin: "THNG", version, length of the JSON head, the head; then the parts it names, each as [where, packed size,
plain size], zlib. The head: "kinds" (a shape, what a car does to it, how far it is drawn), "chunks" (for each square the
places of every kind as rows of 16 numbers, transform and four of its own; one mesh of everything long, one of what one
sees through, wires, and the triangles that stop a car), "cars", "lamps", "signals"."""
from common import *
import json, time, zlib
import numpy as np
import shapely
from scipy.spatial import cKDTree
from shapely import LineString, Point, Polygon
import thing_faces as faces
import thing_light
import thing_lines
import thing_rules
import thing_shops
import thing_stations
from judge_cars import Photo, judge
from thing_models import *
from thing_places import *

CHUNK = 176.0
# The colours of parked cars, about as common as on Slovenian streets, with those of the moving traffic among them. Which of the
# three lists a car draws from says the photo; its strong colours are taken from there.
WHITES = [("e6e6e2", 6), ("e2dfd2", 2), ("e8e8e5", 3), ("d9d6c8", 1), ("c9ccca", 2), ("b9bab6", 1.5)]
GREYS = [("b9bab6", 3), ("a9adb0", 4), ("8d9194", 3), ("9fb0b8", 1), ("7fa3b8", .6), ("6d7174", 2.5), ("8a7656", .5), ("56728c", 1), ("a8bd9a", .3), ("c7b27a", .4), ("54585b", 1.5)]
DARKS = [("16171a", 6), ("1c1d20", 3), ("33363a", 5), ("2b3a55", 2), ("20345c", 2.5), ("1f3f73", 2), ("5b1a1a", 1), ("6b2230", .7), ("2f4a3a", 1), ("3a4b3a", .6), ("4a4038", .8), ("54585b", 2)]
STRONG = ["8e1210", "b3261c", "7d1614", "b23a1e", "c9a227", "d8b45a", "1f3f73", "2a4f86", "31608f", "2a4a6e", "7fa3b8", "2c5b4a", "2f4a3a", "5a6b3a", "a8bd9a", "c2571a"]
rgb = lambda h: np.array([int(h[k:k + 2], 16) / 255 for k in (0, 2, 4)])


def paint_like(seen, dice):
    """A paint for a car that has this colour on the photo; without one, as common as in the whole country."""
    if seen is None:
        k = dice.choice(4, p=(.27, .32, .32, .09))
    else:
        grey, spread = float(seen.mean()), float(np.ptp(seen))
        if spread > .14 or spread > .075 and seen[0] == seen.max() and seen[1] < seen[2] + .03:
            like = np.clip(grey + (seen - grey) * 2.0, 0, 1)
            return rgb(min(STRONG, key=lambda h: np.square(rgb(h) - like).sum()))
        k = 0 if grey > .67 else 1 if grey > .42 else 2
    if k == 3:
        return rgb(STRONG[dice.integers(len(STRONG))])
    some = (WHITES, GREYS, DARKS)[k]
    w = np.array([q[1] for q in some], float)
    return rgb(some[dice.choice(len(some), p=w / w.sum())][0])


CAR_SQUARE = 96.0
CYCLE = 80.0
MAIN = {"drive", "trunk", "primary", "secondary", "trunk_link", "primary_link", "secondary_link"}
FAST = {"motorway", "motorway_link"}
SMALL = {"tertiary", "tertiary_link", "residential", "unclassified", "living_street"}


def unit(v):
    v = np.asarray(v, float)
    return v / max(np.hypot(*v), 1e-9)


def right_of(t):
    return np.array([t[1], -t[0]])


class Things:
    def __init__(self, P, cfg):
        self.P, self.cfg = P, cfg
        self.dice = np.random.default_rng(cfg["seed"])
        self.kinds = kinds()
        self.kinds.update(thing_shops.kinds())
        self.kinds.update(thing_stations.kinds())
        self.rules = thing_rules.Rules(P, cfg)
        self.refused = {}
        self.stop_names = json.load(open(os.path.join(HERE, "stops.json"), encoding="utf-8"))["stops"]
        self.F = faces.Faces()
        self.put_list = []                  # kind, x, y, height, facing, own numbers or name of a face
        self.lines = thing_lines.Baked()
        self.lamps, self.signals, self.cars = [], [], []
        self.left_out = {}
        self.photo = Photo()
        self.young, self.taxis = [], []
        self.board_legs = []                # x, y, height of the board's top above the ground, half its width

    def missed(self, what):
        self.left_out[what] = self.left_out.get(what, 0) + 1

    def put(self, kind, p, facing, own=(0, 0, 0, 0), high=None, keep=None, scale=(1, 1, 1)):
        z = float(self.P.ground(p)[0][0]) if high is None else high
        self.put_list.append((kind, float(p[0]), float(p[1]), z, unit(facing), own, scale))
        self.P.take(p, .4 if keep is None else keep)

    # ------------------------------------------------------------ lamps
    def lamp(self, p, tags=None, side=None, tied=False):
        P = self.P
        tags = tags or {}
        w = P.nearest_way(p, CARS | {"drive"}, 32)
        path = P.nearest_way(p, WALKING, 7)
        kind = w[0]["kind"] if w else ""
        off_road = not w or w[3] - w[0]["width"] / 2 > 9
        if tags.get("support") in ("wall_mounted", "wall") or "wall" in str(tags.get("lamp_mount", "")):
            h = P.house_tree.nearest(Point(p))
            if P.houses[h].distance(Point(p)) < 3:
                q = np.array(shapely.ops.nearest_points(P.houses[h].boundary, Point(p))[0].coords[0])
                out = unit(np.asarray(p) - q) if not P.houses[h].contains(Point(p)) else unit(q - np.asarray(p))
                if P.by_drive(q[None])[2][0] > 1.8 and not P.house_near(q + out * .8, .3):
                    return self.shine("lamp_wall", q, out, .6)
        strip = self.on_strip(p)
        if strip is None:
            s, off, _ = P.by_drive(np.asarray(p, float)[None])
            if any(a <= s[0] <= b and near <= off[0] <= far for a, b, near, far in self.cfg.get("double_lamps", [])):
                strip = np.asarray(p, float), P.R.right[int(s[0])]
        if strip is not None:                                    # it lights both directions
            return self.shine_two(*strip)
        if off_road:
            name = "lamp_top" if path or not w else "lamp8"
        else:
            name = "lamp12" if kind in FAST else "lamp10" if kind in MAIN else "lamp8"
        high = number(tags.get("height"), 0)
        if high:
            name = "lamp_top" if high < 5.6 else "lamp8" if high < 9 else "lamp10" if high < 11 else "lamp12"
        q = P.settle(p, .16, 5.0 if not tied else 2.0, 1.2)
        if q is not None and P.house_near(q, .75):               # under the edge of a roof: away from the wall, or not at all
            q = P.settle(p, .75, 5.0 if not tied else 2.0, 1.2)
        if q is None:
            return self.missed("lamp")
        if w and not off_road:
            face = w[1] - q
            if np.hypot(*face) < .5:
                face = right_of(w[2])
        elif path:
            face = path[1] - q if np.hypot(*(path[1] - q)) > .3 else path[2]
        else:
            face = (0, -1)
        self.shine(name, q, unit(face), {"lamp12": 1.5, "lamp10": 1.15, "lamp8": .85, "lamp_top": .5}[name])
        return q

    def shine(self, name, q, face, power):
        P = self.P
        s, off, _ = P.by_drive(q[None])
        white = float(abs(off[0]) < 60 and any(a <= s[0] <= b for a, b in self.cfg["white_lamps"]))
        if not white and abs(off[0]) >= 60:                      # whole streets have new lamps, others not
            w = P.nearest_way(q, CARS, 25)
            white = float(w is not None and w[0]["name"] != "" and zlib.crc32(w[0]["name"].encode()) % 100 < 22)
        if name + "k" in self.kinds and abs(off[0]) < 40 and any(a <= s[0] <= b for a, b in self.cfg["dark_lamps"]):
            name += "k"
        self.put(name, q, face, (white, self.dice.random(), 0, 0), keep=.5)
        high, out = self.kinds[name][0].head
        z = self.put_list[-1][3]
        at = q + face * out
        self.lamps.append([at[0], at[1], z + high, face[0], face[1], power, white, high])

    def on_strip(self, p):
        """A place on the raised strip between the two directions of a street: the strip's middle there, and across it."""
        R = self.P.R
        if not hasattr(self, "strips"):
            f = os.path.join(HERE, "median.json")
            self.strips = json.load(open(f, encoding="utf-8"))["pieces"] if os.path.exists(f) else []
        s, off, _ = self.P.by_drive(np.asarray(p, float)[None])
        s, left = float(s[0]), -float(off[0])
        for q in self.strips:
            m = float(np.clip(s, q["at"][0] + .5, q["at"][-1] - .5))
            a, b = np.interp(m, q["at"], q["right"]), np.interp(m, q["at"], q["left"])
            if abs(m - s) < 2.5 and a - .7 < left < b + .7:
                i = min(int(m), R.n - 2)
                right = R.right[i]
                return R.p[i] + (R.p[i + 1] - R.p[i]) * (m - i) - right * (a + b) / 2, right
        return None

    flagged = set()

    def shine_two(self, q, right):
        """A post with a head to either side."""
        P = self.P
        self.shine("lamp12d", q, right, 1.1)
        x, y, z, a, b, power, white, high = self.lamps[-1]
        out = self.kinds["lamp12d"][0].head[1]
        m = float(P.by_drive(np.asarray(q)[None])[0][0])
        for want in self.cfg.get("lamp_flags", []):               # flags on the lamp that stands nearest to a place
            if abs(m - want) < 16 and want not in self.flagged:
                self.flagged.add(want)
                self.F.need("flag narrow", thing_stations.FACES["flag narrow"])
                self.put("lamp_flags", q, P.R.t[int(m)], "flag narrow", keep=.1)
        self.lamps.append([q[0] - right[0] * out, q[1] - right[1] * out, z, -a, -b, power, white, high])
        return q

    def all_lamps(self):
        P = self.P
        for k, t, g in P.items:
            if k == "n" and "street_lamp" in t.get("highway", ""):
                self.lamp(g[0], t)
        mapped = len(self.lamps)
        at = lambda: cKDTree(np.array([l[:2] for l in self.lamps]))
        R, tree, side = P.R, at(), 1
        dark = np.ones(R.n, bool)
        want = np.zeros(R.n, int)                                # 0 no, 1 left, 2 right, 3 in turn
        want[5950:R.n] = 3
        for a, b, how in self.cfg["lit"]:
            want[a:b] = {-1: 1, 1: 2, 0: 3}[how]
        i = 0
        while i < R.n:
            if want[i] and not P.inside[i] and tree.query(R.p[i])[0] > 20.5:
                turn = {1: (-1,), 2: (1,), 3: (side, -side)}[want[i]]
                for s in turn:
                    q = self.lamp(R.p[i] + R.right[i] * s * (R.w[i] / 2 + 1.0), tied=False)
                    if q is not None:
                        tree, side = at(), -side
                        break
                i += 6
            else:
                i += 3
        along = len(self.lamps)
        for w, l in zip(P.ways, P.lines):
            if w["kind"] not in MAIN | SMALL or w["bridge"] or w["inside"] > .3 or l.length < 24:
                continue
            for d in np.arange(12, l.length - 6, 34):
                p = np.array(l.interpolate(d).coords[0])
                if P.tree.query(p)[0] > 330 or tree.query(p)[0] < 36:
                    continue
                t = unit(np.array(l.interpolate(d + 1).coords[0]) - p)
                if self.lamp(p + right_of(t) * (w["width"] / 2 + .8)) is not None:
                    tree = at()
        print(f"  lamps: {mapped} from the map, {along - mapped} added along the drive, {len(self.lamps) - along} in side streets")
        for k in range(len(self.put_list) - 1, -1, -1):          # no post through a bridge; taken out last, so that no other lamp moves
            q = np.array(self.put_list[k][1:3])
            s, off, _ = P.by_drive(q[None])
            if self.put_list[k][0].startswith("lamp") and abs(off[0]) < 15 and any(a <= s[0] <= b for a, b in self.cfg.get("under_bridges", [])):
                self.lamps.pop(min(range(len(self.lamps)), key=lambda i: np.hypot(*(np.array(self.lamps[i][:2]) - q))))
                self.put_list.pop(k)
                self.missed("lamp under a bridge")

    # ------------------------------------------------------------ traffic lights
    def way_at(self, p):
        """The mapped roads through a node: [line, tags, corner number]."""
        if not hasattr(self, "corners"):
            self.corners = {}
            for t, g in self.roads:
                for i, q in enumerate(g):
                    self.corners.setdefault((round(q[0], 1), round(q[1], 1)), []).append((t, g, i))
        return self.corners.get((round(p[0], 1), round(p[1], 1)), [])

    def onward(self, g, i, way):
        """The way a road goes on at its corner i, forwards or backwards."""
        a, b = (max(i - 1, 0), min(i + 1, len(g) - 1))
        t = unit(g[b] - g[a])
        return t * way

    def lanes_with_lights(self):
        """For each light that the traffic of lanes.json meets, whether it waits there while the drive has green. It does
        only where it is about to cross the lanes of the drive, and at the light behind such a place; all others along
        the drive, the opposite way and the roads from them have green together with it."""
        L = json.load(open(os.path.join(GAME, "lanes.json"), encoding="utf-8"))
        R, roads = self.P.R, []
        for k, road in enumerate(L["roads"]):
            line = np.column_stack([road["x"], -np.array(road["z"])]) if k else R.p
            t = np.gradient(line, axis=0)
            roads.append((cKDTree(line), line, t / np.maximum(np.hypot(*t.T), 1e-6)[:, None], L["step"] if k else 1.0, road["lanes"]))
        nexts = lambda road: {lane["next"][0] for lane in road["lanes"] if lane.get("next")}
        ours = {0} | nexts(L["roads"][0]) | {k for k, road in enumerate(L["roads"]) if 0 in nexts(road)}
        waits = {}                                                # road -> where its traffic crosses that of the drive
        for a, _, m, b, _, n, *_ in L["crossings"]:
            if (a in ours) != (b in ours):
                waits.setdefault(b if a in ours else a, []).append(n if a in ours else m)

        def phase(p, t, as_is):
            found = None
            for k, (tree, line, along, step, lanes) in enumerate(roads):
                far, i = tree.query(p)
                if far > 14 or along[i] @ t < .8:
                    continue
                lat = (p - line[i]) @ right_of(along[i])
                m = i * step
                near = [np.interp(m, lane["from"] + np.arange(len(lane["lat"])) * L["step"], lane["lat"]) for lane in lanes if lane["from"] - 15 < m < lane["to"] + 15]
                if not near or lat < min(near) - 4 or lat > max(near) + 4:
                    continue
                before = any(0 < at - m < 40 for at in waits.get(k, []))
                behind = any(0 < m - at < 60 for at in waits.get(k, []))
                found = max(found or 0, int(before and as_is == 1 or behind))
            return as_is if found is None else found
        return phase

    def traffic_lights(self):
        P = self.P
        nodes = [(t, g[0]) for k, t, g in P.items if k == "n" and "traffic_signals" in (t.get("highway", ""), t.get("crossing", "")) and P.tree.query(g[0])[0] < 420]
        spots = np.array([p for _, p in nodes])
        group = np.arange(len(nodes))                             # one junction: whatever is close together
        for a, b in cKDTree(spots).query_pairs(34):
            group[group == group[b]] = group[a]
        count = {"traffic": 0, "walkers": 0}
        with_lanes = self.lanes_with_lights()
        for j in np.unique(group):
            mine = np.flatnonzero(group == j)
            mid = spots[mine].mean(0)
            s, off, _ = P.by_drive(mid[None])
            axis = P.R.t[int(s[0])] if abs(off[0]) < 70 else None
            heads = []
            for n in mine:
                t, p = nodes[n]
                ways = [w for w in self.way_at(p) if w[0]["highway"] in CARS]
                if not ways:
                    continue
                tags, g, i = ways[0]
                one = tags.get("oneway") in ("yes", "1", "-1") or tags["highway"] in FAST
                how = t.get("traffic_signals:direction", t.get("direction", ""))
                sides = {"forward": (1,), "backward": (-1,), "both": (1, -1)}.get(how)
                if sides is None:
                    sides = ((-1,) if tags.get("oneway") == "-1" else (1,)) if one else None
                if sides is None:                                 # towards the middle of the junction
                    to = mid - p
                    f = self.onward(g, i, 1) @ to
                    sides = (1,) if f > 2 else (-1,) if f < -2 else (1, -1)
                crossing = t.get("highway") == "crossing"
                for w in sides:
                    heads.append((p, self.onward(g, i, w), tags, crossing, one))
            if not heads:
                continue
            if axis is None:
                axis = heads[0][1]
            offset = (float(s[0]) / 13.0) % CYCLE if abs(off[0]) < 70 else float(self.dice.random() * CYCLE)
            for p, t, tags, crossing, one in heads:
                phase = with_lanes(p, t, 0 if abs(t @ axis) > .7 else 1)
                own = P.nearest_way(p, None, 9)
                ours = abs(P.by_drive(p[None])[1][0]) < P.R.w[int(P.by_drive(p[None])[0][0])] / 2 + 1 and abs(t @ P.R.t[int(P.by_drive(p[None])[0][0])]) > .8
                width = float(P.R.w[int(P.by_drive(p[None])[0][0])]) if ours else way_width(tags)[0]
                mid_way = P.R.p[int(P.by_drive(p[None])[0][0])] if ours else p
                r = right_of(t)
                half = width / 2
                two = (not one) and not ours
                self.signals.append([p[0], p[1], t[0], t[1], offset, phase])
                q = P.settle(mid_way + r * (half + .75), .2, 2.6, .5)
                if q is not None:
                    big = width > 6.5 and (tags["highway"] in MAIN or ours)
                    self.put("signal_arm" if big else "signal_post", q, -t, (offset / CYCLE, phase, 0, 0), keep=.6)
                    count["traffic"] += 1
                else:
                    self.missed("traffic light")
                if ours and width > 8:                             # and one on the left
                    q = P.settle(mid_way - r * (half + .75), .2, 2.0, .5)
                    if q is not None:
                        self.put("signal_post", q, -t, (offset / CYCLE, phase, 0, 0), keep=.6)
                if crossing:
                    for side in (1, -1):
                        q = P.settle(mid_way + r * side * (half + .7) + t * 2.6, .2, 2.4, .5)
                        if q is not None:
                            self.put("walk_post", q, -r * side, (offset / CYCLE, phase, 0, 0), keep=.6)
                            count["walkers"] += 1
        print(f"  traffic lights: {len(np.unique(group))} junctions and crossings, {count}")

    # ------------------------------------------------------------ signs
    def sign(self, kind, face, draw, p, facing, reach=3.0, two=False):
        self.F.need(face, draw)
        q = self.P.settle(p, .2, reach, .35)
        if q is None:
            self.missed("sign " + kind)
            return None
        self.put(kind, q, facing, face, keep=.35)
        return q

    def beside(self, s, side=1, more=.8):
        R = self.P.R
        s = int(np.clip(s, 0, R.n - 1))
        return R.p[s] + R.right[s] * side * (R.w[s] / 2 + more), R.t[s]

    def small_signs(self):
        P, R = self.P, self.P.R
        for s, v in self.cfg["limits"]:
            for side in ((1, -1) if v > 60 else (1,)):
                for ds in (0, 12, -12, 25, -25, 40):
                    if P.inside[min(max(s + ds, 0), R.n - 1)] or P.bridge[min(s + ds, R.n - 1)]:
                        continue
                    p, t = self.beside(s + ds, side, 1.3 if v > 60 else .8)
                    if self.sign("sign_big" if v > 60 else "sign_round", f"limit {v}", lambda: faces.limit(str(v)), p, -t, 2.0) is not None:
                        break
        for k, t, g in P.items:
            h = t.get("highway")
            if k != "n" or h not in ("give_way", "stop") or P.tree.query(g[0])[0] > 330:
                continue
            ways = [w for w in self.way_at(g[0]) if w[0]["highway"] in CARS]
            if not ways:
                continue
            tags, line, i = ways[0]
            way = {"forward": 1, "backward": -1}.get(t.get("direction"), 1 if i > len(line) / 2 else -1)
            d = self.onward(line, i, way)
            p = g[0] + right_of(d) * (way_width(tags)[0] / 2 + .7)
            if h == "stop":
                self.sign("sign_oct", "stop", faces.stop, p, -d)
            else:
                self.sign("sign_down", "give way", faces.give_way, p, -d)
        lit = np.array([[s[0], s[1]] for s in self.signals])
        lit = cKDTree(lit)
        last = {}
        ends = {}
        for t, g in self.roads:                                    # what comes into the drive from the side
            if t["highway"] not in CARS or off_ground_(t):
                continue
            for i, j in ((0, min(1, len(g) - 1)), (-1, -2 if len(g) > 1 else -1)):
                s, off, beyond = P.by_drive(g[i][None])
                if beyond[0] > 3 or P.inside[int(s[0])]:
                    continue
                d = unit(g[j] - g[i])
                if abs(d @ R.t[int(s[0])]) > .8:
                    continue
                side = 1 if d @ R.right[int(s[0])] > 0 else -1
                ends.setdefault((int(s[0]) // 25, side), (int(s[0]), side, t, d, i == 0))
        named = 0
        for s, side, t, d, first in sorted(ends.values(), key=lambda e: e[0]):
            if t.get("name") and s - last.get((t["name"], side), -999) > 60 and s > 5900:
                last[t["name"], side] = s
                half = way_width(t)[0] / 2
                p = R.p[s] + d * (R.w[s] / 2 + 2.2) - R.t[s] * (half + 2.0)
                name = t["name"]
                named += self.sign("sign_name", "street " + name, lambda: faces.street(name), p, -R.t[s], 3.0) is not None
            if s > 6100 and t["highway"] != "service" and s - last.get("priority", -999) > 260 and lit.query(R.p[s])[0] > 45:
                p, along = self.beside(s - 22)
                if self.sign("sign_diamond", "priority", faces.priority, p, -along) is not None:
                    last["priority"] = s
            if t.get("oneway") in ("yes", "1", "-1") and t["highway"] != "motorway":
                into = first if t["oneway"] == "-1" else not first
                if into:                                           # it comes out here: nobody may go in
                    r = right_of(d)
                    p = R.p[s] + d * (R.w[s] / 2 + 5) + r * (way_width(t)[0] / 2 + .7)
                    self.sign("sign_round", "no entry", faces.no_entry, p, -d, 2.5)
        for line, how, *_ in P.shapes["crossings"]:
            p = line[len(line) // 2] if len(line) > 2 else line.mean(0)
            s, off, _ = P.by_drive(p[None])
            s = int(s[0])
            if how == "traffic_signals" or abs(off[0]) > R.w[s] / 2 + 1 or s < 5900 or P.inside[s]:
                continue
            for side in (1, -1):
                p, along = self.beside(s - 3, side)
                self.sign("sign_square", "crossing", faces.crossing, p, -along, 2.0)
        for s0 in self.cfg["exits"]:
            for n in (3, 2, 1):
                p, t = self.beside(s0 - 100 * n, 1, 1.4)
                self.sign("sign_bars", f"bars {n}", lambda: faces.bars(n), p, -t, 1.5)
        print(f"  signs: {named} street names")

    def boards(self):
        P, R = self.P, self.P.R
        done = 0
        for s0, how, rows in self.cfg["boards"]:
            city = rows[0][1] in ("blue", "town") or s0 > 6100
            made = []
            for r in rows:
                name = "board " + json.dumps(r, ensure_ascii=False)
                w, h = self.F.need(name, lambda: faces.board(r[0], r[1], r[2], r[3], r[4] or "", 120 if city else 88))
                made.append((name, w, h))
            ok = False
            for ds in sorted(range(-120, 121, 4) if how == "gantry" else range(-100, 101, 4), key=abs):
                s = s0 + ds
                if not 3 < s < R.n - 3 or P.inside[s] or P.bridge[s] or P.bridge[max(s - 6, 0)]:
                    continue
                if any(a - 25 < s < b + 5 for a, b, *_ in P.info["covered"]):
                    continue
                t, r = R.t[s], R.right[s]
                road = float(R.z[s])
                if how == "gantry":
                    ends = []
                    for side in (1, -1):
                        for more in np.arange(1.0, 17.1, .5):
                            q = R.p[s] + r * side * (R.w[s] / 2 + more)
                            if P.free(q, .3) and P.alone(q, .6):
                                ends.append((q, side, R.w[s] / 2 + more))
                                break
                    if len(ends) < 2:
                        continue
                    if s0 > 8000:
                        print(f"    gantry of {s0} stands at {s}")
                    self.lines.gantry(P, R.p[s], t, r, road, ends[1][2], ends[0][2], made, R.w[s])
                    for q, *_ in ends:
                        P.take(q, .6)
                        self.board_legs.append((*q, 7.5, .3))
                    self.board_legs.append((*R.p[s], 7.5, R.w[s] / 2))
                    ok = True
                    break
                wide = max(w for _, w, _ in made)
                for more in np.arange(1.0, 5.1, .5):
                    mid = R.p[s] + r * (R.w[s] / 2 + more + wide / 2)
                    legs = [mid - r * wide * .36, mid + r * wide * .36]
                    if np.abs(P.ground(legs)[0] - road).max() > 1.8:      # not up the side of a cutting
                        continue
                    if all(P.free(q, .15) and P.alone(q, .5) for q in legs) and not P.house_near(mid, wide / 2 + .3) and self.sees(s, mid):
                        self.lines.board(P, mid, legs, t, r, made, 2.3 if city else 1.7)
                        for q in legs:
                            P.take(q, .5)
                        self.board_legs.append((*mid, (2.3 if city else 1.7) + sum(h for *_, h in made), wide / 2))
                        ok = True
                        break
                if ok:
                    break
            done += ok
            if not ok:
                self.missed(f"board at {s0}")
        print(f"  direction boards: {done} of {len(self.cfg['boards'])}")

    def sees(self, s, p):
        """No house between the driver, 45 m before, and p."""
        a = LineString([self.P.R.p[max(s - 45, 0)], p])
        return not any(self.P.houses[k].intersects(a) for k in self.P.house_tree.query(a))

    # ------------------------------------------------------------ the small things
    def long_free(self, p, facing, half, deep, road=False):
        a = right_of(facing)
        n = max(int(np.ceil(half / max(deep, .3))), 1)
        return all(self.P.free(p + a * x, deep, road) and self.P.alone(p + a * x, deep) for x in np.linspace(-half + deep * .7, half - deep * .7, 2 * n + 1))

    def place_long(self, p, facing, half, deep, reach=5.0):
        a = right_of(facing)
        for back in np.arange(0, reach + .1, .5):
            for x in (0, 1, -1, 2.5, -2.5, 4.5, -4.5, 7, -7):
                q = p - facing * back + a * x
                if self.long_free(q, facing, half, deep):
                    return q
        return None

    def furniture(self):
        P, dice = self.P, self.dice
        n = {}

        def add(kind, q, facing, own=(1, 1, 1, 0), keep=.5):
            if not self.rules.allows(kind, q):
                self.refused[kind] = self.refused.get(kind, 0) + 1
                return
            self.put(kind, q, facing, own, keep=keep)
            n[kind] = n.get(kind, 0) + 1
        greens = ((.13, .20, .16), (.30, .31, .32), (.10, .12, .13))
        pic = lambda: "poster %d" % dice.integers(6)
        for k in range(6):
            self.F.need(f"poster {k}", lambda: faces.poster(k, 0))
        done = []
        for k, t, g in P.items:                                    # stops first: they need the most room
            if t.get("highway") != "bus_stop" and not (t.get("public_transport") == "platform" and t.get("bus") == "yes") or k == "r":
                continue
            p = g[0] if len(g) == 1 else np.asarray(LineString(g).interpolate(.5, True).coords[0])
            if P.tree.query(p)[0] > 420 or any(np.hypot(*(p - q)) < 22 for q in done):
                continue
            w = P.nearest_way(p, CARS | {"drive"}, 22)
            if w is None or w[3] < .5:
                continue
            done.append(p)
            face = unit(w[1] - p)
            edge = w[1] - face * (w[0]["width"] / 2)
            along = w[2] if w[2] @ right_of(face) < 0 else -w[2]   # the way the buses go here
            q = P.settle(edge - face * .8 + along * 4.0, .2, 2.5, .4)
            if q is not None:
                self.F.need("bus", faces.bus)
                self.put("sign_stop", q, -along, "bus", keep=.4)
            if t.get("shelter") != "no":
                q = self.place_long(edge - face * 2.0, face, 2.35, .85, 3.5)
                if q is not None:
                    k_ = int(pic()[7:])
                    name, lines = self.stop_names.get(t.get("ref"), [t.get("name") or "", []])
                    if P.tree.query(q)[0] > 75:                    # too far away to be read
                        name, lines = "", []
                    face_ = f"stop {name} {'/'.join(lines)} {k_}"
                    self.F.need(face_, lambda: thing_shops.stop_face(name, lines, k_))
                    add("stop_house", q, face, face_, 2.4)
                    n["stops with a name"] = n.get("stops with a name", 0) + (name != "")
                else:
                    self.missed("shelter")
            q = P.settle(edge - face * 1.6 - along * 4.2, .3, 2.0, .3)
            if q is not None:
                add("bin", q, face, (.13, .13, .14, 0))
        for k, t, g in P.items:
            if k == "r":
                continue
            p = g[0] if len(g) == 1 else g[:-1].mean(0) if np.hypot(*(g[0] - g[-1])) < .1 else g.mean(0)
            far = P.tree.query(p)[0]
            if far > 420:
                continue
            a, b = t.get("amenity"), t.get("barrier")
            w = lambda reach=25: P.nearest_way(p, None, reach)
            if a == "bench" and len(g) < 4 or t.get("leisure") == "picnic_table":
                v = w()
                face = unit(v[1] - p) if v is not None and v[3] > .4 else np.array([0, -1.])
                if t.get("direction", "").replace(".", "").isdigit():
                    d = np.radians(float(t["direction"]))
                    face = np.array([np.sin(d), np.cos(d)])
                q = self.place_long(p, face, .95, .3 if a else .7, 2.0)
                if q is not None:
                    add("bench" if a else "picnic", q, face, keep=.9)
            elif a == "waste_basket":
                q = P.settle(p, .25, 2.5, .2)
                if q is not None:
                    add("bin", q, (0, -1), (*greens[dice.integers(3)], 0))
            elif b == "bollard" and k == "n":
                if P.by_drive(p[None])[2][0] > .6 and P.free(p, .06, True) and P.alone(p, .1):
                    add("bollard", p, (0, -1), keep=.1)
            elif b == "lift_gate" and k == "n":
                v = P.nearest_way(p, CARS, 4)
                if v is None:
                    continue
                r = right_of(v[2])
                q = p + r * (v[0]["width"] / 2 + .25)
                tip = q - r * 3.8
                if min(P.by_drive(q[None])[2][0], P.by_drive(tip[None])[2][0]) > 1.0 and P.free(q, .2, True) and P.alone(q, .4):
                    add("lift_gate", q, -v[2])
            elif b == "gate" and t.get("access") in ("private", "no") and k == "n":
                v = w(3)
                if v is None or v[0]["kind"] == "drive" or v[0]["kind"] in MAIN | SMALL:
                    continue
                r, half = right_of(v[2]), 1.9
                if all(P.by_drive((p + r * x)[None])[2][0] > 2 and P.free(p + r * x, .1, True) for x in (-half, 0, half)):
                    add("gate", p, v[2], keep=1.9)
            elif a == "parcel_locker":
                h = P.house_tree.nearest(Point(p))
                near = np.array(shapely.ops.nearest_points(P.houses[h], Point(p))[0].coords[0])
                v = w()
                face = unit(p - near) if .1 < np.hypot(*(p - near)) < 6 else unit(v[1] - p) if v is not None else np.array([0, -1.])
                q = self.place_long(p, face, 1.8, .4, 3.0)
                if q is not None:
                    add("locker", q, face, ((.78, .10, .10), (.93, .72, .08), (.12, .34, .20), (.16, .30, .58))[dice.integers(4)] + (0,), 1.9)
            elif a == "post_box":
                q = P.settle(p, .25, 2.5, .3)
                v = w()
                if q is not None and v is not None:
                    add("post_box", q, unit(v[1] - q))
            elif t.get("man_made") == "flagpole" and any(a <= P.by_drive(np.asarray(p, float)[None])[0][0] <= b and near <= P.by_drive(np.asarray(p, float)[None])[1][0] <= far for a, b, near, far in self.cfg.get("own_flags", [])):
                continue                                           # they are in beside_shops
            elif t.get("man_made") == "flagpole":
                q = P.settle(p, .15, 3.0, .3)
                if q is not None:
                    c = ((.85, .85, .85), (.08, .25, .55), (.75, .10, .10), (.10, .45, .25))[dice.integers(4)]
                    for m in range(3):
                        z = q + np.array([m * 1.8, 0])
                        if P.free(z, .15) and P.alone(z, .3):
                            add("flagpole", z, (0.6, -.8), (*c, 0))
            elif t.get("man_made") == "street_cabinet":
                v = w()
                face = unit(v[1] - p) if v is not None and v[3] > .3 else np.array([0, -1.])
                q = self.place_long(p, face, .62, .25, 2.0)
                if q is not None:
                    add("cabinet", q, face, keep=.7)
            elif a == "recycling" and k == "n":
                v = w()
                face = unit(v[1] - p) if v is not None and v[3] > .3 else np.array([0, -1.])
                q = self.place_long(p, face, 2.1, .6, 3.0)
                if q is not None:
                    for m, c in enumerate(((.10, .22, .55), (.85, .65, .05), (.10, .35, .15))):
                        add("recycling", q + right_of(face) * (m - 1) * 1.4, face, (*c, 0), .7)
            elif t.get("shop") == "kiosk" and k == "n":
                v = P.nearest_way(p, None, 25)
                face = unit(v[1] - p) if v is not None and v[3] > .3 else np.array([0, -1.])
                q = self.place_long(p, face, 1.8, 1.25, 4.0)
                if q is not None:
                    add("kiosk", q, face, pic(), 2.0)
            elif a in ("bicycle_parking", "bicycle_rental"):
                rent = a == "bicycle_rental"
                v = w(30)
                face = unit(v[1] - p) if v is not None and v[3] > .3 else np.array([0, -1.])
                many = int(min(max(number(t.get("capacity"), 10), 4), 24))
                many = many if rent else many // 2
                ours = "BicikeLJ" in t.get("network", "") or "Bicikelj" in t.get("name", "")    # the city's own bikes, grey and green
                gap = .75 if rent else .95
                a_ = right_of(face)
                for m in range(many):
                    q = p + a_ * (m - (many - 1) / 2) * gap
                    if not P.free(q, .3) or not P.alone(q, .3):
                        continue
                    if rent:
                        add("city_dock" if ours else "dock", q, face, keep=.05)
                        if dice.random() < .6 and P.free(q - face * .95, .4):
                            add("city_bike" if ours else "bike", q - face * .95, face, (.10, .42, .22, 0), .3)
                    else:
                        add("bike_stand", q, a_, keep=.05)
                        for side in (-.22, .22):
                            if dice.random() < .38:
                                c = ((.05, .05, .06), (.55, .08, .08), (.10, .20, .45), (.75, .75, .72), (.10, .30, .22))[dice.integers(5)]
                                add("bike", q + a_ * side, face * (1 if dice.random() < .5 else -1), (*c, 0), .1)
        for name, kind in (("columns", "column"), ("city_lights", "city_light")):
            for s, off in self.cfg[name]:
                R, side = P.R, np.sign(off)
                for ds in (0, 6, -6, 12, -12, 20, -20, 30, -30):
                    p = R.p[s + ds] + R.right[s + ds] * off
                    q = P.settle(p, .8, 4.0, .6)
                    if q is not None:
                        add(kind, q, -R.t[s + ds] if kind == "city_light" else (0, 1), pic() if kind == "city_light" else "posters", 1.0)
                        break
                else:
                    self.missed(kind)
        self.F.need("posters", self.column_poster)
        print("  small things:", n, "\n  not put where nobody would:", self.refused)

    # ------------------------------------------------------------ the bus station
    def bus_station(self):
        """The bays of the bus station as the map has them: raised islands with a yellow edge, a blue number at the head of
        each, and coaches in most of the bays. And what things.json adds where city buses wait."""
        P, dice = self.P, self.dice
        paints = [(.60, .07, .07)] * 3 + [(.10, .30, .58)] * 3 + [(.18, .52, .62)] * 2 + [(.12, .42, .22), (.70, .72, .74), (.55, .08, .08)]
        n = {"islands": 0, "bays": 0, "coaches": 0, "bollards": 0}

        def coach(p, along, kind="coach_bus"):
            c = [p + along * a + right_of(along) * b for a in (-6, -3, 0, 3, 6) for b in (-1.27, 1.27)]
            if any(P.in_lane(q, .3) or P.house_near(q, .4) or not P.alone(q, .15) for q in c) or np.ptp(P.ground(np.array(c))[0]) > .6:
                return False
            own = paints[dice.integers(len(paints))] if kind == "coach_bus" else ((.10, .38, .22), (.10, .38, .22), (.84, .85, .83))[dice.integers(3)]
            self.put(kind, p, along, (*own, 0), high=float(P.ground(np.array(c))[0].mean()) + .01, keep=1.2)
            for a in (-4.6, -2.3, 2.3, 4.6):
                P.take(p + along * a, 1.3)
            n["coaches"] += 1
            return True
        for k, t, g in P.items:
            if t.get("amenity") != "bus_station" or k == "n" or P.tree.query(g if k == "w" else g[0][1])[0].min() > 200:
                continue
            for area in polygons(k, g if k == "w" else [(r, q) for r, q in g], np.zeros(2)):
                heads = []
                for k2, t2, g2 in P.items:                       # islands
                    if k2 == "w" and t2.get("highway") == "platform" and len(g2) > 4 and area.contains(Point(g2.mean(0))):
                        q = Polygon(g2)
                        if q.area < 60:
                            self.lines.island(P, q)
                            heads.append(q)
                            n["islands"] += 1
                stops = [(np.asarray(g2[0]), t2.get("local_ref", "")) for k2, t2, g2 in P.items if k2 == "n" and t2.get("highway") == "bus_stop" and area.contains(Point(g2[0]))]
                for q in heads:
                    d = [np.hypot(*(s - np.array(q.centroid.coords[0]))) for s, _ in stops]
                    if not d or min(d) > 9:
                        continue
                    number_ = stops[int(np.argmin(d))][1]
                    c = np.array(q.exterior.coords)
                    axis = np.linalg.svd(c - c.mean(0))[2][0]
                    end = c.mean(0) + axis * ((c - c.mean(0)) @ axis)[np.argmin(P.by_drive(c)[1])]        # the end towards the street
                    at = end + unit(c.mean(0) - end) * .75
                    if number_ and len(number_) < 3:
                        self.F.need("bay " + number_, lambda number_=number_: faces.bay(number_))
                        self.put("sign_bay", at, unit(end - c.mean(0)), "bay " + number_, high=float(P.ground(at)[0][0]) + .12, keep=.3)
                    at = end + unit(c.mean(0) - end) * 1.6
                    self.put("bollard", at, (0, 1), high=float(P.ground(at)[0][0]) + .12, keep=.1)
                    n["bollards"] += 1
                for w, l in zip(P.ways, P.lines):
                    if w["kind"] == "service" and w["oneway"] and 20 < l.length < 32 and area.contains(l.centroid) and min((l.distance(q) for q in heads), default=9) < 3.0:
                        a, b = np.array(l.coords[0]), np.array(l.coords[-1])
                        n["bays"] += 1
                        if dice.random() < self.cfg["coach_share"]:
                            coach(np.array(l.interpolate(.485, True).coords[0]), unit(b - a))
        R = P.R
        for s, off, full in self.cfg["bus_stands"]:                  # where city buses wait: a bay in yellow lines, with a bus or without
            p, t = R.p[s] + R.right[s] * off, R.t[s]
            r = right_of(t)
            for a, b in ((-1, -1), (1, -1), (-1, 1), (1, 1)):
                self.lines.stripe(P, p + r * a * 1.45 + t * b * 7.0, p + r * a * 1.45 + t * b * .15, .12)
            for b in (-1, 1):
                self.lines.stripe(P, p - r * 1.51 + t * b * 7.0, p + r * 1.51 + t * b * 7.0, .12)
            if full:
                coach(p, t, "city_bus")
        for a, b, side, gap, *kind in self.cfg["bollards"]:
            for s in np.arange(a, b, gap):
                i = int(s)
                p = R.p[i] + R.t[i] * (s - i) + R.right[i] * side * (R.w[i] / 2 + .75)
                if P.free(p, .06, False) and P.alone(p, .25):
                    self.put(kind[0] if kind else "bollard", p, (0, 1), keep=.1)
                    n["bollards"] += 1
        print("  bus station:", n)

    def forecourt(self):
        """What things.json sets by hand on open places: paving, things, taxis, and beds for the trees that green_trees.py plants."""
        P, R, cfg = self.P, self.P.R, self.cfg["forecourt"]
        self.young = []
        at = lambda s, off: R.p[int(s)] + R.t[int(s)] * (s % 1) + R.right[int(s)] * off
        for a, b, near, far in cfg["paving"]:
            self.lines.paving(P, at, a, b, near, far)
        n = {}

        def put(kind, s, off, turn=0, own=(1, 1, 1), high=0.0):
            q, t = at(s, off), R.t[int(s)]
            face = t * np.cos(np.radians(turn)) + R.right[int(s)] * np.sin(np.radians(turn))
            keep = {"site_fence": .3, "heap": 1.5, "digger": 1.2, "site_hut": 1.6, "planter": .9, "kiosk": 1.8, "bench": .8, "dock": .1, "bike": .1, "bike_stand": .1, "city_dock": .1, "city_bike": .1, "hut": 1.7, "tower": 1.2, "prices": 1.1, "prices_red": .8, "tower_grey": 1.3, "billboard": 1.9, "tall_box": .7, "container": .1, "fence_board": .3, "wall_poster": .05, "board_post": .5}.get(kind, .4)
            if P.in_lane(q, keep) or not P.alone(q, .05 if kind == "site_fence" else min(keep, .5)):
                return self.missed(kind)
            own = own if isinstance(own, str) else (*own, 0)
            self.put(kind, q, face, own, high=float(P.ground(q)[0][0]) + high, keep=keep)
            n[kind] = n.get(kind, 0) + 1
        for s, off, high, genus in cfg["trees"]:
            put("tree_bed", s, off, high=.04)
            self.young.append([at(s, off), high, genus])
        self.F.need("taxi", faces.taxi)
        bikes = ((.05, .05, .06), (.55, .08, .08), (.10, .20, .45), (.75, .75, .72), (.10, .30, .22))
        for kind, many, s, off, ds, turn, *own in cfg["things"]:
            for k in range(many):
                x = s + ds * k
                if kind == "bikes":                                # stands, with a bicycle leaning on some
                    put("bike_stand", x, off, 0)
                    if self.dice.random() < .7:
                        put("bike", x + .22, off, 90 * (1 if self.dice.random() < .5 else -1), bikes[self.dice.integers(5)])
                elif kind == "lamp":
                    q = at(x, off)
                    self.shine("lamp_top", q, R.right[int(x)], .55)
                elif kind == "rental":
                    put("city_dock", x, off, turn)
                    if self.dice.random() < .6:
                        put("city_bike", x, off + .95 * np.sin(np.radians(turn + 180)), turn, (.10, .42, .22))
                else:
                    put(kind, x, off, turn, own[0] if own and isinstance(own[0], str) else own or (1, 1, 1), .04 if kind != "sign_bay" else 0.0)
        for kind, s, off, turn, *own in self.cfg.get("beside_shops", []):    # signs and what else stands before one shop
            face = own[0] if own else None
            if face:
                draw = {"tower": thing_shops.tower_face, "prices": thing_shops.prices_face, **thing_stations.FACES}.get(face) if isinstance(face, str) else True
                if draw is not True:
                    self.F.need(face, draw or (lambda: thing_shops.banner_face(face, *thing_stations.FLAGS.get(face, ((92, 30, 62), (240, 236, 238))))))
            if kind == "canopy":                               # its posts take their room, not the open floor under it
                q, t = at(s, off), R.t[int(s)]
                f_ = t * np.cos(np.radians(turn)) + R.right[int(s)] * np.sin(np.radians(turn))
                z = P.ground(np.array([q + right_of(f_) * a + f_ * b for a in (-16, -8, 0, 8, 16) for b in (-4, 4)]))[0]
                self.put(kind, q, f_, high=float(np.median(z)), keep=.1)
                for a in np.linspace(-16, 16, 7):
                    for b in (-3.8, 3.8):
                        P.take(q + right_of(f_) * a + f_ * b, .4)
                n[kind] = 1
            elif kind == "container":                          # one on another where there are more colours
                had = n.get(kind, 0)
                for k, colour in enumerate(own):
                    if k == 0:
                        put(kind, s, off, turn, colour)
                        if n.get(kind, 0) == had:
                            break
                    else:
                        self.put(kind, at(s, off), R.t[int(s)] * np.cos(np.radians(turn)) + R.right[int(s)] * np.sin(np.radians(turn)), (*colour, 0), high=float(P.ground(at(s, off))[0][0]) + 2.6 * k, keep=.1)
            else:
                put(kind, s, off, turn, face or (1, 1, 1))
        for kind, a, b, off, step, turn, *face in self.cfg.get("rows", []):       # the same thing again and again along the drive
            for k, s in enumerate(np.arange(a, b + .01, step)):
                x = off[0] + (off[1] - off[0]) * (s - a) / max(b - a, 1) if isinstance(off, list) else off
                own = face[k % len(face)] if face else (1, 1, 1)
                if isinstance(own, str):
                    self.F.need(own, thing_stations.FACES[own])
                put(kind, float(s), x, turn, own)
        for s, off, high, wide, model in self.cfg.get("trees_by_hand", []):
            self.young.append([at(s, off), high, "", wide, model])
        for s, off, many in cfg["taxis"]:
            for k in range(many):                                  # a bay in yellow lines for each
                p, t, r = at(s + k * 5.8, off), R.t[int(s + k * 5.8)], R.right[int(s + k * 5.8)]
                for a, b in ((p - t * 2.9 - r * 1.1, p + t * 2.9 - r * 1.1), (p - t * 2.9 - r * 1.1, p - t * 2.9 + r * 1.1)):
                    self.lines.stripe(P, a, b, .12)
                self.taxis.append((p, t))
        print("  forecourt:", n)

    def column_poster(self):
        """Six posters side by side for the round columns."""
        S = faces.S
        im, d = faces.ground(480, 240, (90, 92, 90))
        for k in range(6):
            q = faces.poster(k, 0).resize((74 * S, (222 if k % 2 else 200) * S))
            im.paste(q, ((k * 80 + 3) * S, (9 if k % 2 else 22) * S))
        return im

    # ------------------------------------------------------------ parked cars
    def parked(self):
        P, dice, cfg = self.P, self.dice, self.cfg["cars"]
        weights = {"saloon": 3, "hatch": 4.4, "estate": 2.6, "city": 3, "offroader": 1.5, "van": 1.5, "camper": .3}
        names = list(weights)
        share = np.array([weights[n] for n in names]) / sum(weights.values())
        length = {"saloon": 4.5, "hatch": 4.0, "estate": 4.6, "city": 3.6, "offroader": 4.2, "van": 4.9, "camper": 5.0}
        boxes = {}
        n = {"spaces": 0, "aisles": 0, "kerbs": 0}

        def car(p, along, what, long=5.2, road=False, chance=1.0, seen=None):
            if dice.random() > chance:
                return
            if seen is None and self.on_photo(p):              # the photo says whether one stands there, and how
                p, along, seen = self.photo_says(np.asarray(p, float), unit(along))
                if p is None:
                    return
            m = names[dice.choice(len(names), p=share)]
            half = length[m] / 2
            if half * 2 > long + .1:
                m, half = "hatch", 2.0
            along = unit(along) * (1 if dice.random() < .5 else -1)
            turn = dice.normal(0, .025)
            along = np.array([along[0] - turn * along[1], along[1] + turn * along[0]])
            side = right_of(along)
            p = np.asarray(p) + along * dice.normal(0, .12) + side * dice.normal(0, .06)
            c = np.array([p + along * a * half + side * b * .9 for a in (-1, 0, 1) for b in (-1, 1)])
            if P.by_drive(c)[2].min() < .45:
                return
            box = Polygon(c[[0, 1, 5, 4]])
            if P.in_lane(p, 1.0) or any(P.in_lane(q, .15) for q in c):
                return
            if any(P.houses[k].intersects(box.buffer(.12)) for k in P.house_tree.query(box.buffer(.12))):
                return
            z, kind = P.ground(c)
            bad = {WATER, STEEL, SLEEPER, BALLAST, DRIVEN, FOREST} | (set() if road else {PAINT})
            if any(int(k) in bad for k in kind) or np.ptp(z) > .7 or abs(float(P.ground(p)[0][0]) - z.mean()) > .15:
                return
            key = (int(p[0] // 6), int(p[1] // 6))
            for a in (-1, 0, 1):
                for b in (-1, 0, 1):
                    if any(box.buffer(.12).intersects(o) for o in boxes.get((key[0] + a, key[1] + b), ())):
                        return
            if not all(P.alone(q, .25) for q in (p, *c)):
                return
            boxes.setdefault(key, []).append(box)
            f, b = z[4:].mean(), z[:2].mean()
            r, l = z[[1, 3, 5]].mean(), z[[0, 2, 4]].mean()
            up = np.array([-(f - b) / (2 * half) * along[0] - (r - l) / 1.8 * side[0], -(f - b) / (2 * half) * along[1] - (r - l) / 1.8 * side[1]])
            if m == "van" and (seen is None or np.ptp(seen) < .15) and dice.random() < .6:
                seen = np.array([.85, .85, .85])               # most of them are white
            colour = paint_like(None if seen is None or seen[0] < 0 else seen, dice)
            self.cars.append([p[0], p[1], z.mean(), along[0], along[1], up[0], up[1], names.index(m), *colour])
            n[what] += 1
            for q in (p, p + along * half * .7, p - along * half * .7):
                P.take(q, .9)
        areas = []
        spaces = []
        for k, t, g in P.items:
            if t.get("amenity") not in ("parking", "parking_space") or k == "n" or t.get("parking") in ("underground", "multi-storey", "rooftop", "garage_boxes", "no", "carports", "sheds") or number(t.get("layer"), 0) != 0:
                continue
            for a in polygons(k, g if k == "w" else [(r, q) for r, q in g], np.zeros(2)):
                if a.is_empty or P.tree.query(np.array(a.centroid.coords[0]))[0] > cfg["reach"] + (100 if t["amenity"] == "parking" else 0):
                    continue
                (spaces if t["amenity"] == "parking_space" else areas).append((a, t))
        for k, (p, along) in enumerate(self.taxis):                # a gap here and there
            if k % 5 != 3:
                car(p, along, "kerbs", 5.0, seen=np.full(3, (.86, .2, .6)[k % 3]))
        self.photo_cars(car, boxes, n)
        for a, t in spaces:
            c = np.array(a.minimum_rotated_rectangle.exterior.coords)
            e = [c[1] - c[0], c[2] - c[1]]
            l = [np.hypot(*q) for q in e]
            i = int(np.argmax(l))
            long, wide = l[i], l[1 - i]
            mid = c[:4].mean(0)
            many = int(round(max(number(t.get("capacity"), 1), 1)))
            chance = cfg["share"] * (.35 if t.get("parking_space") in ("disabled", "charging") else 1)
            if wide > 6.5 or many > 1 and long > 7:                # several in one: side by side across the short side
                if 4.2 < wide < 6.6:
                    for x in (np.arange(max(int(long // 2.5), 1)) + .5) / max(int(long // 2.5), 1) - .5:
                        car(mid + e[i] * x, e[1 - i], "spaces", wide, chance=chance)
                continue
            if long > 3.4 and wide > 1.7:
                car(mid, e[i], "spaces", long, chance=chance)
        tree = shapely.STRtree([a for a, _ in spaces]) if spaces else None
        # Car parks without mapped spaces: into the bays that paint_beside.py draws there, by the same rule.
        S = P.shapes
        free, solid = shapely.STRtree(S["spaces"]), shapely.STRtree(S["full"] + S["building"])
        shut = S["full"] + S["building"]
        aisles = [LineString(w["line"]) for w in S["ways"] if w["kind"] == "service" and w["service"] == "parking_aisle"]
        lines = shapely.STRtree(aisles)
        mapped = shapely.STRtree([a for a, _ in areas])
        service = [l for w, l in zip(P.ways, P.lines) if w["kind"] == "service"]
        others = shapely.STRtree(service)
        drive = LineString(P.R.p)
        for park in S["park"]:
            if park.area < 120 or sum(S["spaces"][j].intersection(park).area for j in free.query(park)) > park.area * .08:
                continue
            if sum(areas[j][0].intersection(park).area for j in mapped.query(park)) < .5 * park.area:
                continue
            if park.distance(drive) > 50:                          # no bays are drawn so far off: along every way through it
                for k in others.query(park):
                    for q in shapely.get_parts(service[k].intersection(park)):
                        if q.geom_type != "LineString" or q.length < 6:
                            continue
                        for x in np.arange(1.6, q.length - 1.4, 2.6):
                            p = np.array(q.interpolate(x).coords[0])
                            d = unit(np.array(q.interpolate(x + .5).coords[0]) - p)
                            for side in (1, -1):
                                z = p + right_of(d) * side * 5.5
                                if park.contains(Point(z)) and min((service[m].distance(Point(z)) for m in others.query(Point(z).buffer(5)) if m != k), default=9) > 4.6:
                                    car(z, right_of(d), "aisles", 5.0, chance=cfg["aisle_share"])
                continue
            here = [shut[j] for j in solid.query(park.buffer(1))]
            inside = (park.difference(shapely.union_all(here)) if here else park).buffer(-.2)
            rows = []
            for j in lines.query(park):
                for l in shapely.get_parts(aisles[j].intersection(park)):
                    if l.geom_type == "LineString" and l.length > 8:
                        rows += [(l, 2.75), (l, -2.75)]
            if not rows:
                r = np.array(park.minimum_rotated_rectangle.exterior.coords)
                e = np.hypot(*(r[1:] - r[:-1]).T)
                k = int(np.argmax(e[:2]))
                for i in ((k, k + 2) if min(e[:2]) > 15 else (k,)):
                    rows.append((LineString(r[i:i + 2]), .3 if shapely.is_ccw(shapely.LinearRing(r)) else -.3))
            for l, off in rows:
                sign = 1 if off > 0 else -1

                def tick(d):
                    p = np.array(l.interpolate(d).coords[0])
                    w = np.array(l.interpolate(min(d + .5, l.length)).coords[0]) - np.array(l.interpolate(max(d - .5, 0)).coords[0])
                    left = np.array([-w[1], w[0]]) / max(np.hypot(*w), 1e-6)
                    a, b = p + left * off, p + left * (off + sign * 4.8)
                    return a, b, LineString([a, b]).intersection(inside).length > 4.2
                ticks = [tick(d) for d in np.arange(1.0, l.length - .5, 2.5)]
                for (a, b, ok), (c, d, too) in zip(ticks, ticks[1:]):
                    if ok and too and np.hypot(*(b - d)) > 2.1:
                        car((a + b + c + d) / 4, (b + d) - (a + c), "aisles", 5.0, chance=cfg["aisle_share"])
        for a, t in areas:                                         # one row along a street, too narrow for painted bays
            c = np.array(a.minimum_rotated_rectangle.exterior.coords)
            e = [c[1] - c[0], c[2] - c[1]]
            l = [np.hypot(*q) for q in e]
            i = int(np.argmax(l))
            flat = l[1 - i] < 3.6
            if l[1 - i] > 7.2 or not flat and a.area >= 120 or sum(S["spaces"][j].intersection(a).area for j in free.query(a)) > .08 * a.area:
                continue
            b = LineString([c[:4].mean(0) - e[i] / 2, c[:4].mean(0) + e[i] / 2])
            step = 5.9 if flat else 2.6
            for x in np.arange(step / 2, l[i] - step / 2 + .1, step):
                p = np.array(b.interpolate(x).coords[0])
                if a.buffer(.6).contains(Point(p)):
                    car(p, e[i] if flat else e[1 - i], "kerbs", step - .4 if flat else 5.2, chance=cfg["share"])
        for t, g in self.roads:                                    # tagged at the kerb
            for side, s in (("left", -1), ("right", 1)):
                how = t.get("parking:" + side, t.get("parking:both"))
                if how not in ("lane", "street_side", "on_kerb", "half_on_kerb") or P.tree.query(g)[0].min() > cfg["reach"]:
                    continue
                l = LineString(g)
                out = way_width(t)[0] / 2 + (-1.05 if how == "lane" else 1.1 if how == "street_side" else .3)
                for x in np.arange(12, l.length - 12, 6.2):
                    p = np.array(l.interpolate(x).coords[0])
                    d = unit(np.array(l.interpolate(x + .5).coords[0]) - p)
                    car(p + right_of(d) * s * out, d, "kerbs", 5.4, True, cfg["share"])
        self.models = names
        print(f"  parked cars: {len(self.cars)}, {n}")

    def photo_old(self, p):
        s, off, _ = self.P.by_drive(p)
        return np.any([(s >= a) & (s <= b) & (off >= c) & (off <= d) for a, b, c, d in self.cfg["photo_old"]], axis=0)

    def on_photo(self, p):
        """Whether the photo is asked there: near the drive, where nothing was built since."""
        return self.P.tree.query(p)[0] < self.cfg["cars"]["photo_reach"] and not self.photo_old(np.asarray(p, float)[None])[0]

    def photo_says(self, p, along):
        """The car on the photo in a bay or at a kerb: its place, direction and colour, or three times nothing. Where a tree hides
        the bay there may be one, as often as elsewhere, in a colour of its own (-1)."""
        side = right_of(along)
        try:
            at = [p + along * a + side * b for a in (-.8, -.4, 0, .4, .8) for b in (-.4, 0, .4)]
            cuts = self.photo.cuts(np.array([[*(q + self.P.o), *along] for q in at]))
        except (OSError, TypeError):
            return p, along, np.full(3, -1.0)
        sure = judge(cuts)
        k = int(np.argmax(sure))
        if sure[k] > .5:
            return at[k], along, np.median(cuts[k][13:19, 16:32].reshape(-1, 3), axis=0)[::-1] / 255
        mid = cuts[7][8:24, 12:36].reshape(-1, 3).astype(int)
        leaves = ((mid[:, 1] > mid[:, 2] + 5) & (mid[:, 1] > mid[:, 0] + 12)).mean()
        return (p, along, np.full(3, -1.0)) if leaves > .55 and self.dice.random() < .6 else (None, None, None)

    def photo_cars(self, car, boxes, n):
        """The cars that scan_cars.py found on the aerial photo, and the lorries and buses of yard_lorries.txt."""
        P, cfg = self.P, self.cfg["cars"]
        n["lorries"], n["on the photo"] = 0, 0
        half_ = {"lorry_box": 3.7, "lorry_cab": 3.7, "lorry_canvas": 3.1, "trailer": 6.3, "semi": 8.05, "semi_cold": 8.05, "coach_bus": 6.0, "city_bus": 6.0}
        for l in open(os.path.join(HERE, "yard_lorries.txt"), encoding="utf-8"):
            if l.startswith("#"):
                continue
            x, y, c, s, kind, *colour = l.split()
            p, along, half = np.array([float(x), float(y)]) - P.o, unit(np.array([float(c), float(s)])), half_[kind]
            for back in (0, -.6, .6, -1.2, 1.2):
                at = p + along * back
                q = np.array([at + along * a * half + right_of(along) * b * 1.25 for a in (-1, -.5, 0, .5, 1) for b in (-1, 1)])
                box = Polygon(q[[0, 1, 9, 8]])
                z, on = P.ground(q)
                why = ("the drive" if P.by_drive(q)[2].min() < 1.0 else "a slope" if np.ptp(z) > .6 else "a lane" if any(P.in_lane(v, .1) for v in q) else "its ground" if any(int(k) in (WATER, STEEL, SLEEPER, BALLAST, DRIVEN) for k in on) else
                       "a house" if any(P.houses[k].intersects(box.buffer(.2)) for k in P.house_tree.query(box.buffer(.2))) else "a thing" if not all(P.alone(v, .1) for v in q) else "another" if any(box.buffer(.08).intersects(o) for b in boxes.values() for o in b) else "")
                if not why:
                    break
            if why:
                print(f"  no room for a {kind} at {P.by_drive(p[None])[0][0]:.0f}, {P.by_drive(p[None])[1][0]:.0f}: {why}")
                continue
            for i in range(-3, 4):                                 # wherever a car may ask for it
                boxes.setdefault((int((at + along * i * half / 3)[0] // 6), int((at + along * i * half / 3)[1] // 6)), []).append(box)
            self.put(kind, at, along, (*(float(v) for v in colour), 0), high=float(z.mean()), keep=1.2)
            for a in np.arange(-half + 1, half, 2.0):
                P.take(at + along * a, 1.3)
            n["lorries"] += 1
        f = os.path.join(OUT, "photo_cars.npz")
        if not os.path.exists(f):
            print("  no photo_cars.npz: run scan_cars.py first for the yards")
            return
        rows = np.load(f)["rows"]
        rows = rows[(P.tree.query(rows[:, :2])[0] < cfg["photo_reach"]) & ~self.photo_old(rows[:, :2])]
        for x, y, c, s, _, _, *colour in rows[np.argsort(-rows[:, 4], kind="stable")]:
            car(np.array([x, y]), np.array([c, s]), "on the photo", 5.2, seen=np.array(colour))

    # ------------------------------------------------------------ out
    def write(self):
        P = self.P
        where = self.F.pack(os.path.join(GAME, "things.png"))
        self.lines.name_faces(where)
        blob, spots = [], [0]

        def part(a, kind=None):
            raw = a if isinstance(a, bytes) else np.ascontiguousarray(a, kind).tobytes()
            z = zlib.compress(raw, 9)
            out = [spots[0], len(z), len(raw)]
            blob.append(z)
            spots[0] += len(z)
            return out

        def mesh(a):
            v, n, c, uv, what = a
            rows, back = np.unique(np.round(np.column_stack([v * 1000, n * 100, c * 255, uv * 20000, what]), 0).astype(np.int64), axis=0, return_index=True, return_inverse=True)[1:]
            back = back.ravel()
            seen = np.full(len(rows), -1)
            order = []
            for i in back:                                          # in the order they are drawn
                if seen[i] < 0:
                    seen[i] = len(order)
                    order.append(i)
            r = rows[order]
            rgba = np.column_stack([np.clip(c[r], 0, 1), np.ones(len(r))])
            tri = seen[back].reshape(-1, 3)[:, ::-1]                # the game wants them clockwise
            return {"verts": part(v[r], "<f4"), "normals": part(n[r], "<f4"), "colours": part(rgba, "<f4"), "uv": part(uv[r], "<f4"), "what": part(np.column_stack([what[r], np.zeros(len(r))]), "<f4"), "index": part(tri, "<i4")}
        head = {"kinds": {}, "chunks": [], "faces": {k: [round(float(v), 7) for v in q] for k, q in where.items() if k.startswith("poster")}}
        used = {p[0] for p in self.put_list}
        for name, (m, act, see) in self.kinds.items():
            if name not in used:
                continue
            v = np.concatenate([m.arrays(c)[0] for c in (False, True) if m.arrays(c) is not None])
            k = {"act": act, "see": see, "low": np.round(v.min(0), 2).tolist(), "top": np.round(v.max(0), 2).tolist(), "mesh": mesh(m.arrays())}
            if m.arrays(True) is not None:
                k["clear"] = mesh(m.arrays(True))
            head["kinds"][name] = k
        squares = {}
        cell = lambda x, y: (int(np.floor(x / CHUNK)), int(np.floor(y / CHUNK)))
        for q in self.put_list:
            squares.setdefault(cell(q[1], q[2]), {}).setdefault("put", []).append(q)
        self.lines.split(squares, cell)
        for key, sq in sorted(squares.items()):
            mid = np.array([(key[0] + .5) * CHUNK, (key[1] + .5) * CHUNK])
            base = float(np.floor(P.ground(mid)[0][0]))
            at = np.array([mid[0], base, -mid[1]])
            out = {"at": at.tolist(), "road": round(float(P.tree.query(mid)[0] - CHUNK * .7), 1), "sets": {}}
            solid, corners = [], []
            rows = {}
            for kind, x, y, z, f, own, scale in sq.get("put", []):
                own = where[own] if isinstance(own, str) else own
                sx, sy, sz = scale
                fx, fz = f[0], -f[1]                                # the model's +z looks this way; its +x is on the right of who faces it
                B = np.array([[fz * sx, 0, fx * sz], [0, sy, 0], [-fx * sx, 0, fz * sz]])
                o = np.array([x, z, -y]) - at
                rows.setdefault(kind, []).append([*B[0], o[0], *B[1], o[1], *B[2], o[2], *own])
                m = self.kinds[kind][0]
                k = head["kinds"][kind]
                c = np.array([[a, b, d] for a in (k["low"][0], k["top"][0]) for b in (k["low"][1], k["top"][1]) for d in (k["low"][2], k["top"][2])]) @ B.T + o
                corners.append(c)
                if self.kinds[kind][1] == "stop":
                    for b in m.solid:
                        solid.append(box_faces(b) @ B.T + o)
            for kind, r in rows.items():
                out["sets"][kind] = part(np.array(r), "<f4")
            for what in ("mesh", "clear"):
                if what in sq:
                    v, n, c, uv, w = [np.concatenate([a[k] for a in sq[what]]) for k in range(5)]
                    v, n = v[:, [0, 2, 1]] * (1, 1, -1) - at, n[:, [0, 2, 1]] * (1, 1, -1)
                    corners.append(v)
                    out[what] = mesh([v, n, c, uv, w])
            if "wires" in sq:
                v = np.concatenate([a[0] for a in sq["wires"]])[:, [0, 2, 1]] * (1, 1, -1) - at
                corners.append(v)
                out["wires"] = {"verts": part(v, "<f4"), "colours": part(np.concatenate([a[1] for a in sq["wires"]]), "<f4"), "uv": part(np.concatenate([a[2] for a in sq["wires"]]), "<f4")}
            for f in sq.get("solid", []):
                solid.append(f[:, [0, 2, 1]] * (1, 1, -1) - at)
            if solid:
                out["solid"] = part(np.concatenate(solid), "<f4")
            c = np.concatenate(corners)
            out["box"] = [*np.round(c.min(0) - .3, 2).tolist(), *np.round(np.ptp(c, axis=0) + .6, 2).tolist()]
            head["chunks"].append(out)
        cars = np.array(self.cars)
        squares = np.column_stack([np.floor(cars[:, 0] / CAR_SQUARE), np.floor(cars[:, 1] / CAR_SQUARE), cars[:, 7]])
        order = np.lexsort(squares.T)
        cars, squares = cars[order], squares[order]
        game = cars.copy()
        game[:, 1], game[:, 2] = cars[:, 2], -cars[:, 1]             # x, height, z
        game[:, 4], game[:, 6] = -cars[:, 4], -cars[:, 6]
        up = np.column_stack([game[:, 5], np.ones(len(game)), game[:, 6]])
        up /= np.linalg.norm(up, axis=1)[:, None]
        along = np.column_stack([game[:, 3], np.zeros(len(game)), game[:, 4]])
        along -= up * (along * up).sum(1)[:, None]
        along /= np.linalg.norm(along, axis=1)[:, None]
        side = np.cross(along, up)
        shown, groups = np.zeros((len(game), 16)), []
        begins = np.flatnonzero(np.r_[True, (np.diff(squares, axis=0) != 0).any(1)])
        for a, b in zip(begins, np.r_[begins[1:], len(game)]):
            p = game[a:b, :3]
            at = np.round(p.mean(0))
            o = p - at
            shown[a:b] = np.column_stack([side[a:b, 0], up[a:b, 0], -along[a:b, 0], o[:, 0], side[a:b, 1], up[a:b, 1], -along[a:b, 1], o[:, 1], side[a:b, 2], up[a:b, 2], -along[a:b, 2], o[:, 2], game[a:b, 8:11], np.zeros(b - a)])
            groups.append({"model": int(squares[a, 2]), "from": int(a), "count": int(b - a), "at": at.tolist(), "box": [*np.round(o.min(0) - 3, 1).tolist(), *np.round(np.ptp(o, axis=0) + 6, 1).tolist()]})
        head["cars"] = {"models": self.models, "rows": part(game, "<f4"), "drawn": part(shown, "<f4"), "squares": groups}
        L = np.array(self.lamps)
        head["lamps"] = part(np.column_stack([L[:, 0], L[:, 2], -L[:, 1], L[:, 3], -L[:, 4], L[:, 5], L[:, 6], L[:, 7]]), "<f4")
        s = np.array(self.signals)
        head["signals"] = {"cycle": CYCLE, "rows": part(np.column_stack([s[:, 0], P.ground(s[:, :2])[0], -s[:, 1], s[:, 2], -s[:, 3], s[:, 4], s[:, 5], np.zeros(len(s))]), "<f4")}
        text = json.dumps(head, separators=(",", ":")).encode()
        with open(os.path.join(GAME, "things.bin"), "wb") as f:
            f.write(b"THNG" + np.array([1, len(text)], "<u4").tobytes() + text + b"".join(blob))
        return len(head["chunks"])


# --- the class above goes on here
def tell_places(self, path):
    """For what is planted afterwards: where things stand and how much room they need, in the metres of the game's world."""
    size = {}
    for kind, (m, *_) in self.kinds.items():
        v = np.concatenate([q[0] for part in m.parts.values() for q in part])
        low = v[v[:, 1] < 2.0]
        size[kind] = (float(v[:, 1].max()), float(np.hypot(low[:, 0], low[:, 2]).max()) if len(low) else .2)
    rows = [[k, x, -y, *size[k]] for k, x, y, *_ in self.put_list if k not in ("rail_arm", "lamp_wall", "tree_bed")]
    rows += [["lamp head", q[0], -q[1], q[7], 1.2] for q in self.lamps]
    rows += [["direction board", x, -y, h, r] for x, y, h, r in self.board_legs]
    rows += [["parked car", q[0], -q[1], 1.5, 2.4] for q in self.cars]
    rows = [[r[0], *(round(float(v), 2) for v in r[1:])] for r in rows]
    about = ("Written by build_things.py. places: kind, x, z (the game's metres; north is -z), height of its top above the ground, radius it needs. "
             "'lamp head' is the lamp itself at the end of its arm: no crown may reach within radius of it at that height.")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        trees = [[round(float(p[0]), 2), round(float(-p[1]), 2), high, *own] for p, high, *own in self.young]
        json.dump({"about": about + " trees: x, z, height and kind of the young trees that stand in the beds built here.", "places": rows, "trees": trees}, f, ensure_ascii=False, separators=(",", ":"))
    print(f"  street_places.json: {len(rows)} places")


Things.tell_places = tell_places

WALKING = {"footway", "path", "cycleway", "pedestrian", "steps", "track", "platform"}


def off_ground_(t):
    return t.get("bridge") not in (None, "no") or t.get("tunnel") not in (None, "no") or t.get("covered") == "yes"


def box_faces(b):
    x0, x1, y0, y1, z0, z1 = b
    p = np.array([[x, y, z] for x in (x0, x1) for y in (y0, y1) for z in (z0, z1)])
    i = [0, 1, 3, 0, 3, 2, 4, 6, 7, 4, 7, 5, 0, 4, 5, 0, 5, 1, 2, 3, 7, 2, 7, 6, 1, 5, 7, 1, 7, 3, 0, 2, 6, 0, 6, 4]
    return p[i]


def main():
    P = Place()
    cfg = json.load(open(os.path.join(HERE, "things.json"), encoding="utf-8"))
    T = Things(P, cfg)
    T.roads = [(t, g) for k, t, g in P.items if k == "w" and t.get("highway") in CARS | WALKING and t.get("area") != "yes"]
    begin = time.time()
    step = lambda s: print(f"{time.time() - begin:4.0f} s  {s}", flush=True)
    step("railway and power lines")
    T.lines.railway(T)
    T.lines.power(T)
    step("traffic lights and signs")
    T.traffic_lights()
    T.boards()
    T.small_signs()
    step("lamps")
    T.all_lamps()
    step("small things")
    T.furniture()
    step("bus station")
    T.bus_station()
    T.forecourt()
    step("fences and walls")
    T.lines.barriers(T)
    T.lines.footbridges(T)
    step("parked cars")
    T.parked()
    n = T.write()
    L = np.array(T.lamps)
    ground = L[:, 7]
    light = thing_light.write(P, np.column_stack([L[:, 0], L[:, 1], ground, L[:, 3], L[:, 4], L[:, 5], L[:, 6]]), os.path.join(GAME, "street_light.bin"))
    f = os.path.join(GAME, "track.json")
    track = json.load(open(f, encoding="utf-8"))
    track["things"] = {"file": "things.bin", "faces": "things.png", "light": light}
    with open(f, "w", encoding="utf-8", newline="\n") as o:
        json.dump(track, o, indent=1, ensure_ascii=False)
    np.savez(os.path.join(OUT, "street_things.npz"), taken=np.array([q for v in P.taken.values() for q in v]), lamps=L, kinds=np.array([q[0] for q in T.put_list]), places=np.array([[q[1], q[2], q[3]] for q in T.put_list]), cars=np.array(T.cars))
    T.rules.write(os.path.join(OUT, "street_use.json"))
    T.lines.tell_wires(P, os.path.join(OUT, "street_wires.npz"))
    T.tell_places(os.path.join(OUT, "street_places.json"))
    print("  left out for want of room:", T.left_out)
    print(f"  {len(T.put_list)} things in {n} squares, things.bin {os.path.getsize(os.path.join(GAME, 'things.bin')) / 1e6:.1f} MB, light {os.path.getsize(os.path.join(GAME, 'street_light.bin')) / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
