"""Shared helpers: stitch OSM ways into one ordered centreline and project it to metres."""
import json, math
from pyproj import Transformer


def load_ways(path):
    with open(path, encoding="utf-8") as f:
        els = json.load(f)["elements"]
    return [{"id": e["id"], "tags": e.get("tags", {}), "pts": [(p["lon"], p["lat"]) for p in e["geometry"]]}
            for e in els if e["type"] == "way"]


def stitch(ways):
    """Greedy chain by shared end coordinates. Returns (points lon/lat, list of (start_index, way))."""
    key = lambda p: (round(p[0], 7), round(p[1], 7))
    remaining = list(ways)
    # Start from a way with an end that no other way touches.
    ends = {}
    for w in remaining:
        for p in (w["pts"][0], w["pts"][-1]):
            ends[key(p)] = ends.get(key(p), 0) + 1
    start = next((w for w in remaining if ends[key(w["pts"][0])] == 1 or ends[key(w["pts"][-1])] == 1), remaining[0])
    remaining.remove(start)
    pts = list(start["pts"])
    if ends[key(pts[0])] != 1:
        pts.reverse()
    spans = [(0, start)]
    while remaining:
        tail = key(pts[-1])
        nxt = next((w for w in remaining if key(w["pts"][0]) == tail or key(w["pts"][-1]) == tail), None)
        if nxt is None:
            break
        remaining.remove(nxt)
        seg = nxt["pts"] if key(nxt["pts"][0]) == tail else nxt["pts"][::-1]
        spans.append((len(pts) - 1, nxt))
        pts.extend(seg[1:])
    return pts, spans, remaining


def project(pts, epsg):
    t = Transformer.from_crs(4326, epsg, always_xy=True)
    return [t.transform(lon, lat) for lon, lat in pts]


def cumulative(xy):
    d = [0.0]
    for a, b in zip(xy, xy[1:]):
        d.append(d[-1] + math.hypot(b[0] - a[0], b[1] - a[1]))
    return d
