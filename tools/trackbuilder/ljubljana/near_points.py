"""Laser points close to the driven route, from the 1 km .laz tiles, into one file that opens in seconds.

    python tools/trackbuilder/ljubljana/near_points.py

Keeps every point within REACH metres of the map line: position, height, class, strength of the echo, and
(for whole tiles) the building points boiled down to a 1 m grid for buildings.py. One tile at a time."""
from common import *
import json, time
import numpy as np

REACH = 32.0


def main():
    import laspy
    from scipy.spatial import cKDTree
    from refine import resample
    os.makedirs(os.path.join(OUT, "roofs"), exist_ok=True)
    line = resample(np.array(json.load(open(os.path.join(RAW, "osm", "route.json")))["en"]), 2.0)
    tree = cKDTree(line)
    parts = []
    files = sorted(f for f in os.listdir(os.path.join(RAW, "gkot")) if f.endswith(".laz"))
    for k, f in enumerate(files):
        t0 = time.time()
        e, n = (int(v) for v in f[3:-4].split("_"))
        las = laspy.read(os.path.join(RAW, "gkot", f))
        x, y, z = np.asarray(las.x), np.asarray(las.y), np.asarray(las.z)
        cls = np.asarray(las.classification).astype(np.uint8)
        # Roofs: the highest building point of every square metre, row 0 in the south.
        m = (cls == 6) & (x >= e * 1000) & (x < e * 1000 + 1000) & (y >= n * 1000) & (y < n * 1000 + 1000)
        top = np.full(1000 * 1000, -np.inf, np.float32)
        np.maximum.at(top, (y[m] - n * 1000).astype(int) * 1000 + (x[m] - e * 1000).astype(int), z[m].astype(np.float32))
        top[~np.isfinite(top)] = np.nan
        np.savez_compressed(os.path.join(OUT, "roofs", f"{e}_{n}.npz"), top=top.reshape(1000, 1000))
        box = line[(line[:, 0] > e * 1000 - 40) & (line[:, 0] < e * 1000 + 1040) & (line[:, 1] > n * 1000 - 40) & (line[:, 1] < n * 1000 + 1040)]
        got = 0
        if len(box):
            i = np.where((x > box[:, 0].min() - REACH) & (x < box[:, 0].max() + REACH) & (y > box[:, 1].min() - REACH) & (y < box[:, 1].max() + REACH))[0]
            i = i[np.isfinite(tree.query(np.column_stack([x[i], y[i]]), distance_upper_bound=REACH)[0])]
            got = len(i)
            parts.append((x[i], y[i], z[i].astype(np.float32), cls[i], np.asarray(las.intensity)[i]))
        print(f"  [{k + 1}/{len(files)}] {f}: {len(x) / 1e6:.1f} M points, {got / 1e6:.2f} M near the road, {time.time() - t0:.0f} s", flush=True)
    a = [np.concatenate(v) for v in zip(*parts)]
    np.savez(os.path.join(OUT, "near_points.npz"), x=a[0], y=a[1], z=a[2], cls=a[3], echo=a[4])
    print(f"{len(a[0]) / 1e6:.1f} M points kept")


if __name__ == "__main__":
    main()
