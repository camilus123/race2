"""Canopy heights and buildings from a national laser scan published as classified .laz tiles of 1 km.

    python tools/trackbuilder/pointcloud.py tools/trackbuilder/tracks/<config>.json

fetches the tiles the config's "cover" block asks for, one at a time, and boils each down to a small
.npz beside it: height of the plants above the ground and where buildings stand, both on a 1 m grid
with row 0 at the north. build_cover.py reads those. Needs `pip install laspy lazrs`.
"""
import json, os, sys, time

import numpy as np
import requests

UA = {"User-Agent": "trackbuilder/0.1"}


def tiles_near(line_xy, reach):
    out = set()
    for dx in (-reach, 0, reach):
        for dy in (-reach, 0, reach):
            out |= set(zip(((line_xy[:, 0] + dx) // 1000).astype(int).tolist(), ((line_xy[:, 1] + dy) // 1000).astype(int).tolist()))
    return sorted(out)


def fetch(url, path):
    part = path + ".part"
    with requests.get(url, headers=UA, stream=True, timeout=300) as r:
        if r.status_code != 200:
            return False
        with open(part, "wb") as f:
            for block in r.iter_content(1 << 20):
                f.write(block)
        if "content-length" in r.headers and os.path.getsize(part) != int(r.headers["content-length"]):
            raise SystemExit(f"{url}: broken off early")
    os.replace(part, path)
    return True


def reduce_tile(path, e, n):
    """Highest plant and highest building point above the ground in every square metre."""
    import laspy
    from scipy.ndimage import distance_transform_edt
    las = laspy.read(path)
    cls = np.asarray(las.classification)
    x, y, z = np.asarray(las.x) - e * 1000.0, np.asarray(las.y) - n * 1000.0, np.asarray(las.z)
    ok = (x >= 0) & (x < 1000) & (y >= 0) & (y < 1000)
    cell = (999 - y[ok].astype(int)) * 1000 + x[ok].astype(int)
    z, cls = z[ok], cls[ok]
    ground = np.full(1000 * 1000, np.inf)
    m = cls == 2
    np.minimum.at(ground, cell[m], z[m])
    ground = ground.reshape(1000, 1000)
    where = distance_transform_edt(~np.isfinite(ground), return_distances=False, return_indices=True)
    ground = ground[tuple(where)]
    out = []
    for kinds in ((3, 4, 5), (6,)):
        top = np.full(1000 * 1000, -np.inf)
        m = np.isin(cls, kinds)
        np.maximum.at(top, cell[m], z[m])
        out.append(np.clip(np.where(np.isfinite(top.reshape(1000, 1000)), top.reshape(1000, 1000) - ground, 0.0), 0.0, 60.0).astype(np.float32))
    return out


def canopy(folder, e, n):
    """(plant heights, building heights) of a tile, or None where it was not fetched."""
    path = os.path.join(folder, f"{e}_{n}.npz")
    if not os.path.exists(path):
        return None
    d = np.load(path)
    return d["plants"], d["buildings"]


def main():
    root = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
    with open(sys.argv[1], encoding="utf-8") as f:
        cfg = json.load(f)
    pc = cfg["cover"]["points"]
    folder = os.path.join(root, cfg["raw_dir"], pc["folder"])
    os.makedirs(folder, exist_ok=True)
    track = os.path.join(root, "data", "tracks", cfg["id"])
    with open(os.path.join(track, "track.json"), encoding="utf-8") as f:
        origin = json.load(f)["origin"]
    with open(os.path.join(track, "centerline.json"), encoding="utf-8") as f:
        c = json.load(f)
    line = np.column_stack([np.array(c["x"]) + origin["easting"], origin["northing"] - np.array(c["z"])])
    wanted = tiles_near(line, pc["reach_m"])
    for k, (e, n) in enumerate(wanted):
        small = os.path.join(folder, f"{e}_{n}.npz")
        if os.path.exists(small):
            continue
        t0 = time.time()
        laz = os.path.join(folder, pc["file"].format(e=e, n=n))
        if not os.path.exists(laz) and not any(fetch(pc["url"].format(block=b, e=e, n=n), laz) for b in pc["blocks"]):
            print(f"  {e} {n}: not published", flush=True)
            continue
        plants, buildings = reduce_tile(laz, e, n)
        np.savez_compressed(small, plants=plants, buildings=buildings)
        print(f"  [{k + 1}/{len(wanted)}] {e} {n}: {(plants > 2).mean() * 100:.0f} % under trees, tallest {np.percentile(plants, 99.9):.0f} m, "
              f"{time.time() - t0:.0f} s", flush=True)


if __name__ == "__main__":
    main()
