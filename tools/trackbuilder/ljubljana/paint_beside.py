"""White lines on the roads beside the drive, from the map's lanes, crossings and parking spaces."""
from common import *
import numpy as np
import shapely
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


def beside(s, zone):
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
    for w in s["ways"]:
        l = LineString(w["line"])
        begun = len(out)
        if w["inside"] > .8 or not zone.intersects(l) or l.length < 4:
            continue
        n = int(w["lanes"])
        if w["kind"] in FAST:
            each = 3.7 if w["kind"] == "motorway" else 3.6
            n = n or (2 if w["kind"] == "motorway" else 1)
            e = n * each / 2
            out += dashes(l, -e, .2, 1, 0) + dashes(l, e, .2, 1, 0)
            for k in range(1, n):
                out += dashes(l, -e + k * each, .15, 6, 12)
        elif w["kind"] in TOWN:
            n = n or 2
            each = 3.1
            new = []
            for k in range(1, n):
                middle = not w["oneway"] and k * 2 == n
                new += dashes(l, (k - n / 2) * each, .12, 5, 0 if middle and n > 2 else 5)
            tree = shapely.STRtree(town)
            for q in new:
                near = [town[j] for j in tree.query(q)]
                out.append(q.difference(shapely.union_all(near)) if near else q)
        if w["bridge"]:
            high += out[begun:]
            del out[begun:]
    for line, kind, marks, hw, bike, width in s["crossings"]:
        if kind in ("unmarked", "no") or marks == "no" or hw == "cycleway":
            continue
        l = LineString(line)
        for a in np.arange(.25, l.length - .4, 1.0):
            bars.append(shapely.ops.substring(l, a, a + .5).buffer(2.0, cap_style="flat"))
    for q in s["spaces"]:
        bars.append(shapely.boundary(q).buffer(.05, cap_style="flat", join_style="mitre"))
    return [q for q in out + bars if not q.is_empty], [q for q in high if not q.is_empty]
