"""The traffic lights of the city and when each shows what, for build_things.py: from the map's lights, stop lines and
crossings, and from the lanes that traffic drives in (lanes.json).

All junctions share one cycle. In a junction every approach and every crossing for people on foot gets one stretch of
green; two of them whose ways meet never have it together. Along the drive the greens follow each other as fast as the
traffic drives, so that whoever sets off with one light finds the next ones green.

Run by itself it works the plan out and lists the junctions along the drive:  python -X utf8 signals.py"""
from common import *
import json
import numpy as np
import shapely
from scipy.spatial import cKDTree
from shapely import LineString, Point, STRtree
from thing_places import CARS, GAME, Place, way_width

CYCLE = 90.0
AMBER = 3.0                       # as in street_things.gd and things.gdshader
WAVE = 12.5                       # m/s at which the greens run along the drive
WALK = 1.3                        # m/s of those on foot
NEAR = 34.0                       # metres between lights of one junction
WEIGHT = {"motorway_link": 3, "trunk": 3, "trunk_link": 2.5, "primary": 3, "primary_link": 2.5, "secondary": 2.4, "secondary_link": 2, "tertiary": 1.5, "tertiary_link": 1.4}


def unit(v):
    v = np.asarray(v, float)
    return v / max(np.hypot(*v), 1e-9)


class Light:
    """One approach: cars that stop at p and go on along t."""
    def __init__(self, p, t, tags, one, crossing):
        self.p, self.t, self.tags, self.one, self.crossing = np.asarray(p, float), unit(t), tags, one, crossing
        self.lanes = []            # [road, lane, metre]: the lanes of the traffic that stop here
        self.start = self.green = 0.0
        self.weight = WEIGHT.get(tags["highway"], 1.0) * max(way_width(tags)[0] / 7.0, .7)
        self.main = False          # on the drive


class Walk:
    """One crossing: from a to b on foot."""
    def __init__(self, a, b):
        self.a, self.b = np.asarray(a, float), np.asarray(b, float)
        self.line = LineString([self.a, self.b])
        self.start = self.green = 0.0


class Lanes:
    """Every lane that traffic uses, as a line on the map that runs on into the lane it goes on as."""
    def __init__(self, P):
        L = json.load(open(os.path.join(GAME, "lanes.json"), encoding="utf-8"))
        self.step, self.roads = L["step"], L["roads"]
        self.lines = []
        for k, road in enumerate(self.roads):
            line = np.column_stack([road["x"], -np.array(road["z"]), road["y"]]) if k else np.column_stack([P.R.p, P.R.z])
            t = np.gradient(line[:, :2], axis=0)
            self.lines.append((line, t / np.maximum(np.hypot(*t.T), 1e-6)[:, None], np.arange(len(line)) * (self.step if k else 1.0)))
        self.ways = {}
        for k, road in enumerate(self.roads):
            for i, lane in enumerate(road["lanes"]):
                if lane["kind"] == "on":
                    self.ways[k, i] = self.way(k, i)

    def way(self, k, i, on=True):
        """[metres, places, heights], a metre apart, 90 m into the next lane too."""
        lane = self.roads[k]["lanes"][i]
        line, t, each = self.lines[k]
        m = np.arange(lane["from"], lane["to"] + .5, 1.0)
        at = lambda c, w: np.interp(m, each, w[:, c])
        d = np.column_stack([at(0, t), at(1, t)])
        lat = np.interp(m, lane["from"] + np.arange(len(lane["lat"])) * self.step, lane["lat"])
        p = np.column_stack([at(0, line), at(1, line)]) + np.column_stack([d[:, 1], -d[:, 0]]) * lat[:, None]
        z = at(2, line)
        if on and lane.get("next"):
            q, name, u = lane["next"]
            for j, other in enumerate(self.roads[q]["lanes"]):
                if other["name"] == name and other["from"] - 1 <= u <= other["to"]:
                    mm, pp, zz = self.way(q, j, False)
                    a = int(np.searchsorted(mm, u))
                    n = min(len(mm) - a, 90)
                    return np.r_[m, m[-1] + 1 + np.arange(n)], np.vstack([p, pp[a:a + n]]), np.r_[z, zz[a:a + n]]
        return m, p, z


class Plan:
    def __init__(self, P, roads, way_at, onward, dice):
        """roads: [tags, line] of every mapped street and path; way_at, onward: see build_things."""
        self.P, self.L = P, Lanes(P)
        self.roads = [(t, g) for t, g in roads if t["highway"] in CARS and t.get("tunnel") in (None, "no")]
        self.lines = [LineString(g) for _, g in self.roads]
        self.road_tree = STRtree(self.lines)
        self.lights = self.find_lights(way_at, onward)
        self.walks = self.find_walks(roads)
        self.stop_lines()
        self.junctions = self.group()
        for n, (mine, legs) in enumerate(self.junctions):
            self.junction(n, mine, legs, dice)
        self.boxes()

    # ------------------------------------------------------------ what there is
    def find_lights(self, way_at, onward):
        P, out = self.P, []
        nodes = [(t, g[0]) for k, t, g in P.items if k == "n" and t.get("barrier") != "kerb" and "traffic_signals" in (t.get("highway", ""), t.get("crossing", ""))]
        nodes = [q for q in nodes if P.tree.query(q[1])[0] < 420 or self.lane_near(q[1])]
        spots = np.array([p for _, p in nodes])
        near = cKDTree(spots)
        for t, p in nodes:
            ways = [w for w in way_at(p) if w[0]["highway"] in CARS]
            if not ways:
                continue
            tags, g, i = ways[0]
            one = tags.get("oneway") in ("yes", "1", "-1") or tags["highway"] in ("motorway", "motorway_link")
            crossing = t.get("highway") == "crossing"
            # A crossing behind a light of the same street is seen to by that.
            how = t.get("traffic_signals:direction", t.get("direction", ""))
            sides = {"forward": (1,), "backward": (-1,), "both": (1, -1)}.get(how)
            if sides is None:
                sides = ((-1,) if tags.get("oneway") == "-1" else (1,)) if one else None
            if sides is None:                                     # towards the middle of the junction
                to = spots[near.query_ball_point(p, NEAR)].mean(0) - p
                f = onward(g, i, 1) @ to
                sides = (1,) if f > 2 else (-1,) if f < -2 else (1, -1)
            for w in sides:
                out.append(Light(p, onward(g, i, w), tags, one, crossing))
        # The light of a crossing close behind or before another one that faces the same way is the same light.
        # And the crossing on the far side of a junction has no light for the cars that come out of it: theirs was before it.
        keep = []
        for l in sorted(out, key=lambda l: l.crossing):
            same = [(l.p - o.p) @ o.t for o in keep if o.t @ l.t > .8 and abs((l.p - o.p) @ [o.t[1], -o.t[0]]) < (3 if not l.crossing else 7)]
            if any(-14 < q < (67 if l.crossing else 26) for q in same):
                continue
            keep.append(l)
        return keep

    def lane_near(self, p):
        if not hasattr(self, "every"):
            self.every = cKDTree(np.vstack([w[1][::4] for w in self.L.ways.values()]))
        return self.every.query(p)[0] < 16

    def find_walks(self, roads):
        """Each crossing on foot from kerb to kerb: the map has a light on each kerb, or says so at the crossing itself."""
        P = self.P
        lit = [g[0] for k, t, g in P.items if k == "n" and t.get("barrier") == "kerb" and t.get("highway") == "traffic_signals"]
        kerbs = [g[0] for k, t, g in P.items if k == "n" and (t.get("barrier") == "kerb" or t.get("kerb") in ("flush", "lowered")) and t.get("highway") != "crossing"]
        said = [g[0] for k, t, g in P.items if k == "n" and t.get("highway") == "crossing" and t.get("crossing") in ("traffic_signals", "pedestrian_signals")]
        lit_tree, kerb_tree, said_tree = cKDTree(np.array(lit)), cKDTree(np.array(kerbs)), cKDTree(np.array(said))
        cars = cKDTree(np.array([l.p for l in self.lights]))
        paths = [LineString(g) for t, g in roads if "crossing" in (t.get("footway"), t.get("path"), t.get("cycleway")) and t.get("foot") != "no" and len(g) > 1]
        whole = shapely.line_merge(shapely.union_all(paths))
        out = []
        for line in whole.geoms if whole.geom_type == "MultiLineString" else [whole]:
            if line.length < 2 or cars.query(np.array(line.interpolate(.5, True).coords[0]))[0] > 60:
                continue
            c = np.array(line.coords)
            at = lambda tree, pts: sorted({round(line.project(Point(pts[i])), 1) for i in {j for q in c for j in tree.query_ball_point(q, 30)} if line.distance(Point(pts[i])) < .4})
            lights, edges, words = at(lit_tree, lit), at(kerb_tree, kerbs), at(said_tree, said)
            over = []
            for k in self.road_tree.query(line):
                x = self.lines[k].intersection(line)
                for q in getattr(x, "geoms", [x]) if not x.is_empty else ():
                    if q.geom_type == "Point":
                        over.append((line.project(q), way_width(self.roads[k][0])[0] / 2))
            done = set()
            for d, half in sorted(over):
                a = max([s for s in lights if s <= d + .2], default=None)
                b = min([s for s in lights if s >= d - .2], default=None)
                if a is not None and b is not None and 2.5 < b - a < 34:
                    pass
                elif (a is not None and d - a < half + 5) or (b is not None and b - d < half + 5) or any(abs(s - d) < 4 for s in words):
                    a = a if a is not None and d - a < half + 5 else max([s for s in edges if d - half - 3 < s < d - 1.5], default=max(d - half - .3, 0))
                    b = b if b is not None and b - d < half + 5 else min([s for s in edges if d + 1.5 < s < d + half + 3], default=min(d + half + .3, line.length))
                else:
                    continue
                if (a, b) in done or b - a < 2.5:
                    continue
                done.add((a, b))
                out.append(Walk(line.interpolate(a).coords[0], line.interpolate(b).coords[0]))
        # Where the map has the crossing as a point only: straight over the street.
        for q in said:
            w = [k for k in self.road_tree.query(Point(q).buffer(1)) if self.lines[k].distance(Point(q)) < .5]
            if w and not any(o.line.distance(Point(q)) < 5 for o in out):
                l, half = self.lines[w[0]], way_width(self.roads[w[0]][0])[0] / 2 + .3
                s = l.project(Point(q))
                t = unit(np.array(l.interpolate(min(s + 1, l.length)).coords[0]) - np.array(l.interpolate(max(s - 1, 0)).coords[0]))
                n = np.array([t[1], -t[0]]) * half
                out.append(Walk(q - n, q + n))
        # A cycle crossing beside one on foot needs no heads of its own.
        keep = []
        for w in sorted(out, key=lambda w: -w.line.length):
            if not any(min(max(np.hypot(*(w.a - o.a)), np.hypot(*(w.b - o.b))), max(np.hypot(*(w.a - o.b)), np.hypot(*(w.b - o.a)))) < 6 for o in keep):
                keep.append(w)
        return keep

    def stop_lines(self):
        """For every light the lanes that stop at it, and at which metre: where the line is painted, if that is known."""
        P = self.P
        painted = []
        for row in open(os.path.join(HERE, "paint.txt"), encoding="utf-8"):
            q = row.split()
            if len(q) == 5 and q[0] == "S":
                painted.append([float(v) for v in q[1:]])
        for (k, i), (m, p, z) in self.L.ways.items():
            tree, own = cKDTree(p), int((m <= self.L.roads[k]["lanes"][i]["to"]).sum())
            t = np.gradient(p, axis=0)
            t /= np.maximum(np.hypot(*t.T), 1e-6)[:, None]
            met = []
            for l in self.lights:
                far, n = tree.query(l.p)
                aside = abs((l.p - p[n]) @ [t[n, 1], -t[n, 0]])
                room = way_width(l.tags)[0] / 2 + 1.0
                if far > 14 or t[n] @ l.t < .8 or aside > max(room, 4.5) or not 3 < n < own + 9 or abs(float(P.ground(l.p)[0][0]) - z[n]) > 3.5:
                    continue
                met.append((n, aside, l))
            met.sort(key=lambda q: q[1])
            taken = []
            for n, aside, l in met:                               # of several beside each other the one of its own street
                if any(abs(n - o) < 14 for o in taken):
                    continue
                taken.append(n)
                q = p[n - 1:n + 2]
                s, off, _ = P.by_drive(q[1:2])
                u = float(n)
                for a, x, b, y in painted:                        # the paint file has left as +
                    if min(x, y) - 1.5 < -off[0] < max(x, y) + 1.5:
                        line = a + (b - a) * np.clip((-off[0] - x) / (y - x if y != x else 1), 0, 1)
                        along = float(P.R.t[int(s[0])] @ t[n])
                        if abs(line - s[0]) < 13 and abs(along) > .8:
                            u = n + (line - s[0]) * np.sign(along)
                for w in self.walks:                              # and in any case before the crossing
                    x = LineString(p[max(n - 8, 0):n + 14]).intersection(w.line)
                    if not x.is_empty:
                        u = min(u, max(n - 8, 0) + LineString(p[max(n - 8, 0):n + 14]).project(x) - 2.6)
                l.lanes.append([k, i, float(m[0] + min(u, own - 1.8))])
                l.main |= k == 0

    def group(self):
        spots = np.array([l.p for l in self.lights])
        g = np.arange(len(spots))
        for a, b in sorted(cKDTree(spots).query_pairs(NEAR)):
            g[g == g[b]] = g[a]
        # Whoever drives over the same crossing, or across each other's way, belongs together too.
        ways = [self.paths(l, 60 if l.lanes else 45) for l in self.lights]
        for a in range(len(spots)):
            for b in range(a):
                if g[a] != g[b] and np.hypot(*(spots[a] - spots[b])) < 110 and abs(self.lights[a].t @ self.lights[b].t) < .75 and self.lights[a].lanes and self.lights[b].lanes:
                    if any(p.intersects(q) for p in ways[a] for q in ways[b]):
                        g[g == g[b]] = g[a]
        for w in self.walks:
            mine = [n for n in range(len(spots)) if any(p.intersects(w.line) for p in ways[n])]
            for n in mine[1:]:
                g[g == g[n]] = g[mine[0]]
        out = {}
        for l, n in zip(self.lights, g):
            out.setdefault(int(n), ([], []))[0].append(l)
        for w in self.walks:
            d = np.hypot(*(spots - np.array(w.line.interpolate(.5, True).coords[0])).T)
            out[int(g[int(d.argmin())])][1].append(w)
        return list(out.values())

    # ------------------------------------------------------------ who meets whom
    def paths(self, l, far=75):
        """Where cars go from a light: along the lanes of the traffic, or straight on where no traffic drives."""
        if l.lanes:
            out = []
            for k, i, u in l.lanes:
                m, p, _ = self.L.ways[k, i]
                n = int(round(u - m[0]))
                out.append(LineString(p[max(n, 0):max(n, 0) + far]))
            return out
        return [LineString([l.p, l.p + l.t * 45])]

    def meet(self, a, b):
        if a.t @ b.t > .85 and np.hypot(*(a.p - b.p)) < 14:       # beside each other in one street
            return False
        if abs(a.t @ b.t) < .75:
            return True
        return bool(a.lanes and b.lanes) and any(p.intersects(q) for p in self.paths(a) for q in self.paths(b))

    def crosses(self, l, w):
        return any(p.intersects(w.line) for p in self.paths(l))

    # ------------------------------------------------------------ who goes when
    def junction(self, n, lights, walks, dice):
        for q in lights + walks:
            q.junction = n
        order = sorted(lights, key=lambda l: (-l.main, -bool(l.lanes), -l.weight))
        stages = []
        for l in order:
            for s in stages:
                if not any(self.meet(l, o) for o in s):
                    s.append(l)
                    break
            else:
                stages.append([l])
        need = [8.0 if s else 0.0 for s in stages]
        weigh = [max(l.weight * (2.0 if l.main else 1.0) for l in s) for s in stages]
        goes = {}
        alone = []
        for w in walks:
            may = [k for k, s in enumerate(stages) if not any(self.crosses(l, w) for l in s)]
            if may:
                k = max(may, key=lambda k: weigh[k])
                goes.setdefault(k, []).append(w)
            else:
                alone.append(w)
        if alone or len(stages) == 1:                             # everybody else has red while they cross
            goes[len(stages)] = alone
            stages.append([])
            need.append(8.0)
            weigh.append(.4)
        pause = [AMBER + float(np.clip(max([self.reach(l, lights, walks) for l in s], default=0) / 11.0 - .8, 1.5, 4.5)) if s else 2.0 for s in stages]
        for k, legs in goes.items():
            for w in legs:
                need[k] = max(need[k], 7.5 + w.line.length / WALK - (pause[k] if stages[k] else 1.0))
        spare = CYCLE - sum(pause) - sum(need)
        if spare < 0:
            print("  a junction too full for the cycle:", np.round(lights[0].p), [len(s) for s in stages], np.round(need), np.round(pause))
            need = [q * (CYCLE - sum(pause)) / sum(need) for q in need]
            spare = 0
        green = [a + spare * b / sum(weigh) for a, b in zip(need, weigh)]
        first = min((u for l in lights for k, _, u in l.lanes if k == 0), default=None)
        begins = first / WAVE if first is not None else dice.random() * CYCLE
        for k, s in enumerate(stages):
            for l in s:
                l.start, l.green = begins % CYCLE, green[k]
            for w in goes.get(k, []):
                last = green[k] + (pause[k] if s else 1.0) - w.line.length / WALK       # by then the last must have set out
                w.start, w.green = (begins + .6) % CYCLE, min(last, green[k]) - .6
            begins += green[k] + pause[k]
        self.stages = getattr(self, "stages", {})
        self.stages[n] = (stages, goes, green, pause)

    def reach(self, l, lights, walks):
        """Metres from the stop line to the last place where somebody else's way is met."""
        far = 0.0
        others = [p for o in lights if self.meet(l, o) for p in self.paths(o, 60)] + [w.line for w in walks if self.crosses(l, w)]
        for p in self.paths(l):
            for o in others:
                x = p.intersection(o)
                for q in getattr(x, "geoms", [x]) if not x.is_empty else ():
                    far = max(far, p.project(q.centroid))
        return min(far, 60.0)

    # ------------------------------------------------------------ where nobody may come to a stand
    def boxes(self):
        """For each lane the stretches that have to stay free: junctions, crossings, railway tracks."""
        P = self.P
        rails = [LineString(q[0]) for q in P.shapes["rails"] if not q[1] and len(q[0]) > 1]
        rail_tree = STRtree(rails)
        zebras = [LineString(q[0]) for q in P.shapes["crossings"] if len(q[0]) > 1]
        zebra_tree = STRtree(zebras)
        self.clear = []
        for (k, i), (m, p, z) in self.L.ways.items():
            own = self.L.roads[k]["lanes"][i]["to"]
            free = []
            for l in self.lights:
                for kk, ii, u in l.lanes:
                    if (kk, ii) != (k, i):
                        continue
                    n = int(round(u - m[0]))
                    way = LineString(p[n:n + 75])
                    end = 4.0
                    lights, walks = self.junctions[l.junction]
                    for o in [q for a in lights if a is not l and self.meet(l, a) for q in self.paths(a, 60)] + [w.line for w in walks]:
                        x = way.intersection(o)
                        if not x.is_empty:
                            end = max(end, max(way.project(Point(q)) for q in shapely.get_coordinates(x)) + 3.0)
                    for r in self.road_tree.query(way):            # the surface of the streets that cross
                        x = way.intersection(self.lines[r])
                        if x.is_empty or self.roads[r][0].get("bridge") not in (None, "no"):
                            continue
                        for q in shapely.get_coordinates(x):
                            s, r_s = way.project(Point(q)), self.lines[r].project(Point(q))
                            a, b = np.array(way.interpolate(max(s - 1, 0)).coords[0]), np.array(way.interpolate(s + 1).coords[0])
                            c, d = np.array(self.lines[r].interpolate(max(r_s - 1, 0)).coords[0]), np.array(self.lines[r].interpolate(r_s + 1).coords[0])
                            if s < 60 and abs(unit(b - a) @ unit(d - c)) < .6 and self.roads[r][0]["highway"] != "service":
                                end = max(end, s + way_width(self.roads[r][0])[0] / 2 + 1)
                    free.append([u + 1.0, u + min(end, 74.0)])
            whole = LineString(p)
            for tree, lines, half in ((rail_tree, rails, 3.6), (zebra_tree, zebras, 3.0)):
                for r in tree.query(whole):
                    x = whole.intersection(lines[r])
                    for q in shapely.get_coordinates(x) if not x.is_empty else ():
                        s = whole.project(Point(q))
                        if abs(float(P.ground(q)[0][0]) - z[min(int(s), len(z) - 1)]) < 2.5:
                            free.append([m[0] + s - half, m[0] + s + half])
            out = []
            for a, b in sorted(free):
                if a > own:
                    continue
                if out and a < out[-1][1] + 6.5:
                    out[-1][1] = max(out[-1][1], b)
                else:
                    out.append([a, b])
            # A crossing at the stop line or shortly before it: they stop before that. A second light further on
            # within the same junction: whoever has come that far may wait there, and room is left for one behind it.
            for l in self.lights:
                for stop in l.lanes:
                    if stop[0] != k or stop[1] != i:
                        continue
                    for n, (a, b) in enumerate(out):
                        if stop[2] - 8 < a < stop[2] + .6 or b - a < 8 and 0 <= stop[2] - b < 14.5:      # no room for a bus in between
                            stop[2] = max(a - .8, m[0] + 1)
                        elif a < stop[2] < b:
                            out[n:n + 1] = [[a, max(stop[2] - 14, a + 6)], [stop[2] + 1, b]]
                            break
            self.clear += [[k, i, round(a, 1), round(b, 1)] for a, b in out]

    # ------------------------------------------------------------ the answer
    def conflicts(self):
        """[light, light] and [walk, light] that must never have green together."""
        cars, feet = [], []
        for lights, walks in self.junctions:
            for x, a in enumerate(lights):
                cars += [[self.lights.index(a), self.lights.index(b)] for b in lights[x + 1:] if self.meet(a, b)]
            feet += [[self.walks.index(w), self.lights.index(l)] for w in walks for l in lights if self.crosses(l, w)]
        return cars, feet

    def tell(self):
        def when(q):
            return f"{q.start:4.0f}+{q.green:<4.0f}"
        for n, (lights, walks) in sorted(enumerate(self.junctions), key=lambda q: min([u for l in q[1][0] for k, _, u in l.lanes if k == 0], default=0)):
            at = [u for l in lights for k, _, u in l.lanes if k == 0]
            if not at:
                continue
            stages, goes, green, pause = self.stages[n]
            print(f"  {min(at):6.0f} m: " + ", ".join(f"{g:.0f} s (then {p:.1f}) {len(s)} lights {len(goes.get(k, []))} walks" for k, (s, g, p) in enumerate(zip(stages, green, pause))))
            for l in lights:
                if l.lanes:
                    print("          ", when(l), "crossing" if l.crossing else "", l.tags["highway"], " ".join(f"{self.L.roads[k]['name']} {self.L.roads[k]['lanes'][i]['name']} {u:.0f}" for k, i, u in l.lanes))


def alone():
    P = Place()
    roads = [(t, g) for k, t, g in P.items if k == "w" and "highway" in t and t.get("area") != "yes"]
    corners = {}
    for t, g in roads:
        for i, q in enumerate(g):
            corners.setdefault((round(q[0], 1), round(q[1], 1)), []).append((t, g, i))
    plan = Plan(P, roads, lambda p: corners.get((round(p[0], 1), round(p[1], 1)), []), lambda g, i, way: unit(g[min(i + 1, len(g) - 1)] - g[max(i - 1, 0)]) * way, np.random.default_rng(7))
    plan.tell()
    print(len(plan.lights), "lights,", len(plan.walks), "crossings,", len(plan.junctions), "junctions,", len(plan.clear), "stretches to keep free")
    return plan


if __name__ == "__main__":
    alone()
