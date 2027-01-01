"""Cuts the laser points beside the track out of the big tiles: one pass over 13 GB, a few minutes.

    python -X utf8 near_points.py

Writes near_points.npz: x, y, z, reflectance (dB) and class of the points within REACH of the map's line.
Class 2 is ground; class 20 is everything else, bridges and trees alike."""
from common import *
import glob
from concurrent.futures import ProcessPoolExecutor
import numpy as np

REACH = 16.0


def one(path):
    import laspy
    from scipy.ndimage import binary_dilation
    from loop import map_loop, round_resample
    e, n = (int(v) * 1000 for v in os.path.basename(path).split("_")[1:3])
    line = round_resample(map_loop()[0], 0.5)
    near = line[(line[:, 0] > e - 30) & (line[:, 0] < e + 1030) & (line[:, 1] > n - 30) & (line[:, 1] < n + 1030)]
    if not len(near):
        return path, None
    mask = np.zeros((1060, 1060), bool)
    mask[(near[:, 1] - n + 30).astype(int), (near[:, 0] - e + 30).astype(int)] = True
    yy, xx = np.ogrid[-17:18, -17:18]
    mask = binary_dilation(mask, xx * xx + yy * yy <= (REACH + 1) ** 2)
    out = []
    with laspy.open(path) as r:
        for p in r.chunk_iterator(4_000_000):
            x, y = np.asarray(p.x), np.asarray(p.y)
            ok = mask[np.clip((y - n + 30).astype(int), 0, 1059), np.clip((x - e + 30).astype(int), 0, 1059)]
            out.append((x[ok], y[ok], np.asarray(p.z)[ok].astype(np.float32), np.asarray(p["Reflectance"])[ok].astype(np.float32),
                        np.asarray(p.classification)[ok].astype(np.uint8)))
    return path, [np.concatenate(v) for v in zip(*out)]


def main():
    files = sorted(glob.glob(os.path.join(RAW, "laser", "*.laz")))
    got = []
    with ProcessPoolExecutor(4) as pool:
        for path, a in pool.map(one, files):
            print(f"  {os.path.basename(path)}: {0 if a is None else len(a[0]):,} points", flush=True)
            if a is not None:
                got.append(a)
    x, y, z, refl, cls = (np.concatenate(v) for v in zip(*got))
    np.savez(os.path.join(OUT, "near_points.npz"), x=x, y=y, z=z, refl=refl, cls=cls)
    print(f"  {len(x):,} points, {np.mean(cls == 2) * 100:.0f} % ground, reflectance {np.percentile(refl, [1, 25, 50, 75, 99])}")


if __name__ == "__main__":
    main()
