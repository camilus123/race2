"""How high plants stand in every half metre, from the laser scan: one small file for each of its square kilometres.

    python -X utf8 tools/trackbuilder/ljubljana/green_scan.py        (needs only the downloaded data)

Kept in green_scan/ of the work folder and not made again; build_green.py reads them. The scan is from March: a
broad-leaved tree is bare in it, so the laser goes through its crown to the ground, and one with needles stops it.
`through` keeps that: how many of the echoes above and below come from the ground."""
from common import *
import json, time
import numpy as np

SIDE = 2000                       # half metres along a tile


def main():
    import laspy
    from multiprocessing import Pool
    os.makedirs(os.path.join(OUT, "green_scan"), exist_ok=True)
    todo = [f for f in sorted(os.listdir(os.path.join(RAW, "gkot"))) if f.endswith(".laz") and not os.path.exists(out_of(f))]
    with Pool(3) as pool:
        for line in pool.imap_unordered(tile, todo):
            print(line, flush=True)


def out_of(f):
    return os.path.join(OUT, "green_scan", f[3:-4] + ".npz")


def tile(f):
    import laspy
    t0 = time.time()
    e, n = (int(v) for v in f[3:-4].split("_"))
    las = laspy.read(os.path.join(RAW, "gkot", f))
    x, y, z, c = np.asarray(las.x) - e * 1000, np.asarray(las.y) - n * 1000, np.asarray(las.z), np.asarray(las.classification)
    ok = (x >= 0) & (x < 1000) & (y >= 0) & (y < 1000) & (c != 7)
    x, y, z, c = x[ok], y[ok], z[ok].astype(np.float32), c[ok]
    # The ground from the scan's own points: the lowest in 2 m, gaps filled from what is round about.
    from scipy.ndimage import distance_transform_edt, gaussian_filter
    g = np.full((500, 500), np.inf, np.float32)
    m = c == 2
    np.minimum.at(g, ((y[m] / 2).astype(int), (x[m] / 2).astype(int)), z[m])
    miss = ~np.isfinite(g)
    near = distance_transform_edt(miss, return_distances=False, return_indices=True)
    g = gaussian_filter(g[near[0], near[1]], .7)
    from scipy.ndimage import map_coordinates
    up = z - map_coordinates(g, [y / 2 - .5, x / 2 - .5], order=1, mode="nearest")
    r, q = (y * 2).astype(int), (x * 2).astype(int)              # row 0 in the south
    def most(m):
        a = np.zeros((SIDE, SIDE), np.float32)
        np.maximum.at(a, (r[m], q[m]), up[m])
        return np.clip(np.round(a * 5), 0, 255).astype(np.uint8)
    def many(m):
        a = np.bincount((r[m] // 4) * (SIDE // 4) + q[m] // 4, minlength=(SIDE // 4) ** 2)
        return np.clip(a, 0, 65535).astype(np.uint16).reshape(SIDE // 4, -1)
    ok = up < 48
    np.savez_compressed(out_of(f), tall=most((c == 5) & ok), low=most(((c == 3) | (c == 4)) & ok), roof=most((c == 6)), plants=many((c == 5) & ok), ground=many((c == 2) | (c == 3)))
    return f"  {f}: {len(x) / 1e6:.1f} M points, {time.time() - t0:.0f} s"


if __name__ == "__main__":
    main()
