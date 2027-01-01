"""The closed map line of the Nordschleife, and sums that run round a loop without a seam."""
from common import *
import json, math
import numpy as np

# The way the lap starts on: the straight at the old start and finish (T13).
FIRST = 41395670


def cumulative(p):
    return np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(p, axis=0).T))])


def round_resample(p, spacing=1.0):
    """A closed line (first point not repeated) at even steps, as near to `spacing` as a whole number of steps gives."""
    q = np.vstack([p, p[:1]])
    d = cumulative(q)
    n = int(round(d[-1] / spacing))
    s = np.arange(n) * d[-1] / n
    return np.column_stack([np.interp(s, d, q[:, k]) for k in (0, 1)])


def grad(v, step=1.0):
    return (np.roll(v, -1, axis=0) - np.roll(v, 1, axis=0)) / (2.0 * step)


def normals(line):
    t = grad(line)
    t /= np.hypot(t[:, 0], t[:, 1])[:, None]
    return np.column_stack([-t[:, 1], t[:, 0]])      # to the left


def curvature(line, step=1.0):
    """Signed, + = left turn."""
    t = grad(line)
    a = np.arctan2(t[:, 1], t[:, 0])
    d = np.roll(a, -1) - np.roll(a, 1)
    return ((d + np.pi) % (2 * np.pi) - np.pi) / (2.0 * step)


def smooth_loop(target, weight, stiff):
    """refine.smooth_path for a closed line: close to `target` where `weight` is high, while the curvature
    changes as gently as it can. The line is laid out three laps long and the middle one kept, so there is no seam."""
    from refine import smooth_path
    n = len(target)
    return smooth_path(np.vstack([target] * 3), np.tile(weight, 3), stiff)[n:2 * n]


def map_loop():
    """[line, parts]: the map's line in driving direction, and [from metre, name, width, bridge] of each map way."""
    from pyproj import Transformer
    tr = Transformer.from_crs(4326, EPSG, always_xy=True)
    with open(os.path.join(RAW, "osm", "roads.json"), encoding="utf-8") as f:
        ways = {e["id"]: e for e in json.load(f)["elements"]}
    key = lambda p: (round(p["lat"], 7), round(p["lon"], 7))
    starts = {}
    for w in ways.values():
        # Pit lanes, the sprint circuit and the links between the two are not part of the lap.
        name = w["tags"].get("name", "")
        if w["tags"].get("oneway") != "yes" or "width" not in w["tags"]:
            continue
        starts.setdefault(key(w["geometry"][0]), []).append(w)
    at, chain = ways[FIRST], []
    while True:
        chain.append(at)
        nexts = starts.get(key(at["geometry"][-1]), [])
        if len(nexts) != 1:
            raise SystemExit(f"the loop is not clear after way {at['id']}: {[w['id'] for w in nexts]}")
        at = nexts[0]
        if at["id"] == FIRST:
            break
    pts, parts, metre = [], [], 0.0
    for w in chain:
        xy = np.array([tr.transform(p["lon"], p["lat"]) for p in w["geometry"]])
        parts.append([metre, w["tags"].get("name", ""), float(w["tags"]["width"]), "bridge" in w["tags"]])
        metre += cumulative(xy)[-1]
        pts.append(xy[:-1])
    return np.vstack(pts), parts, metre


if __name__ == "__main__":
    p, parts, length = map_loop()
    print(f"  {len(parts)} map ways, {len(p)} points, {length:.1f} m round")
    for a in parts:
        print(f"   {a[0]:8.0f}  {a[1]:26s} width {a[2]:g}{'  bridge' if a[3] else ''}")
