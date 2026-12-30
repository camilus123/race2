"""The tunnels: where each tube runs and what its two mouths look like.

    python -X utf8 tools/trackbuilder/ljubljana/build_tubes.py        (after map_shapes.py)

Writes tubes.json for build_streets.py (metres east and north of the track's origin)."""
from common import *
import json, pickle
import numpy as np
import shapely
from shapely import LineString
from scipy.ndimage import map_coordinates
from map_shapes import WORK, load
from build_streets import Ground

DEEP = 26.0        # metres of hill behind each mouth that build_streets.py makes itself
ASIDE = 7.0        # and to each side of the tube


def strip(line, half):
    p = np.array(line)
    t = np.gradient(p, axis=0)
    t /= np.hypot(*t.T)[:, None]
    n = np.column_stack([t[:, 1], -t[:, 0]])
    return np.vstack([p - n * half, (p + n * half)[::-1]]), t


def mouth(line, z, half, top, wide):
    """A mouth from the points of the tube's middle that go inwards from it."""
    p = np.array(line)
    d = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]
    n = int(np.searchsorted(d, DEEP)) + 1
    cap, t = strip(p[:n], half + wide)
    return dict(cap=cap.tolist(), line=p[:n].tolist(), at=d[:n].tolist(), z=np.asarray(z)[:n].tolist(), half=half, top=top, wide=wide, mouth=p[0].tolist(), way=t[0].tolist())


def main():
    g = Ground(tubes=False)
    R, out = g.R, []
    ways = [w for w in pickle.load(open(os.path.join(WORK, "shapes.pkl"), "rb"))["ways"] if w["tunnel"]]
    for q in g.cfg["tubes"]:
        a, b = q["from"], q["to"]
        axis = q.get("axis", 0.0)
        mid = R.side(axis)
        half = q.get("half")
        h = np.full(R.n, half) if half else R.w / 2 + .9
        top = q["height"] + .9
        ends = [mouth(mid[a:a + 40], (R.z + R.tilt * axis)[a:a + 40], float(h[a:a + 27].max()), top, ASIDE),
                mouth(mid[b:b - 40:-1], (R.z + R.tilt * axis)[b:b - 40:-1], float(h[b - 27:b + 1].max()), top, ASIDE)]
        out.append(dict(name=q["name"], ours=True, shape=q["shape"], height=q["height"], axis=axis, half=half, wall=q.get("wall"), front=q["front"], mouths=ends, floor=strip(mid[a:b + 1], h[a:b + 1].max())[0].tolist(), **{"from": a, "to": b}))
        if not q.get("beside"):
            continue
        near = LineString(R.p[a:b + 1])
        parts = [w for w in ways if w["name"] == q["name"] and w["inside"] < .5 and near.distance(LineString(w["line"])) < 80]
        whole = shapely.line_merge(shapely.union_all([LineString(w["line"]) for w in parts]))
        lanes = parts[0]["lanes"] or 2
        n = int(whole.length)
        whole = shapely.line_interpolate_point(whole, np.arange(-40, n + 41).clip(0, n))
        p = shapely.get_coordinates(whole)
        # Carried on straight past the map's ends, so that the front can stand where the scan shows it.
        k = np.arange(-40, n + 41)
        for m, i, j in ((k < 0, 40, 45), (k > n, n + 40, n + 35)):
            way = (p[i] - p[j]) / np.hypot(*(p[i] - p[j]))
            p[m] = p[i] + way * np.abs(k[m] - k[i])[:, None]
        z = g.scan(p)
        half = lanes * 3.7 / 2 + 2.0
        for pp, zz in ((p, z), (p[::-1], z[::-1])):
            floor = np.median(zz[:20])
            i = int(np.argmax(zz > zz[max(0, 0):20].mean() + 5.0)) - 3
            slope = np.polyfit(np.arange(20), zz[max(i - 24, 0):max(i - 24, 0) + 20], 1)[0]
            zf = zz[i - 4] + slope * (np.arange(60) + 4)
            m = mouth(pp[i:i + 60], zf, half, q["beside"] + .9, ASIDE)
            out.append(dict(name=q["name"], ours=False, shape=q["shape"], height=q["beside"], half=half, front=[q["front"][0]], mouths=[m], floor=strip(pp[i:i + 60], half)[0].tolist(), line=pp[i:i + 60].tolist(), z=zf.tolist()))
            print("  other tube of", q["name"], "at", np.round(pp[i], 1), "slope %.3f" % slope, "floor %.1f" % zf[0], "scan", np.round(zz[i - 3:i + 6], 1))
    json.dump(out, open(os.path.join(OUT, "tubes.json"), "w"))


if __name__ == "__main__":
    main()
