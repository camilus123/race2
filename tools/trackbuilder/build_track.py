"""Build a playable track package from real-world data.

    python tools/trackbuilder/build_track.py tools/trackbuilder/tracks/<config>.json

Stages (downloads are cached under the config's raw_dir, so re-runs are fast):
  1. OpenStreetMap centreline (Overpass API)       -> stitched, cut, rounded, resampled
  2. USGS 3DEP elevation (National Map ImageServer) -> road profile, near terrain, far terrain
  3. Terrain is cut/filled to meet the road; bridges span their gaps
  4. Package written to data/tracks/<id>/           -> track.json, centerline.json, *.r16

See docs/TRACK_PIPELINE.md.
"""
import json, math, os, subprocess, sys, time

import numpy as np
import rasterio
import requests

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from osm_road import cumulative, load_ways, project, stitch

UA = {"User-Agent": "trackbuilder/0.1"}
DEM_URL = "https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage"
TILE = 2000  # pixels per request


# ---------------------------------------------------------------- elevation
class Raster:
    """North-up grid. Row 0 is the north edge; values sit at pixel centres."""

    def __init__(self, data, x0, y1, res):
        self.data, self.x0, self.y1, self.res = data, x0, y1, res

    def sample(self, x, y):
        d = self.data
        c = (np.asarray(x) - self.x0) / self.res - 0.5
        r = (self.y1 - np.asarray(y)) / self.res - 0.5
        c = np.clip(c, 0, d.shape[1] - 1.001)
        r = np.clip(r, 0, d.shape[0] - 1.001)
        c0, r0 = np.floor(c).astype(int), np.floor(r).astype(int)
        fc, fr = c - c0, r - r0
        return (d[r0, c0] * (1 - fc) * (1 - fr) + d[r0, c0 + 1] * fc * (1 - fr)
                + d[r0 + 1, c0] * (1 - fc) * fr + d[r0 + 1, c0 + 1] * fc * fr)


def fetch_tile(bbox, w, h, epsg):
    params = {"bbox": ",".join(str(v) for v in bbox), "bboxSR": epsg, "imageSR": epsg, "size": f"{w},{h}",
              "format": "tiff", "pixelType": "F32", "noData": -9999,
              "interpolation": "RSP_BilinearInterpolation", "f": "image"}
    for attempt in range(5):
        try:
            r = requests.get(DEM_URL, params=params, headers=UA, timeout=240)
            r.raise_for_status()
            with rasterio.MemoryFile(r.content) as mf, mf.open() as ds:
                a = ds.read(1).astype(np.float32)
            if a.shape != (h, w):
                raise RuntimeError(f"unexpected tile shape {a.shape}")
            return a
        except Exception as ex:
            print(f"    retry {attempt + 1}: {ex}")
            time.sleep(3 * (attempt + 1))
    raise SystemExit("elevation download failed")


def fetch_dem(cache, x0, y0, x1, y1, res, epsg, label):
    """Download (or load cached) elevation for a projected bbox aligned to res."""
    w, h = int(round((x1 - x0) / res)), int(round((y1 - y0) / res))
    if os.path.exists(cache):
        data = np.load(cache)
        if data.shape == (h, w):
            return Raster(data, x0, y1, res)
    print(f"  downloading {label}: {w} x {h} px at {res} m")
    data = np.empty((h, w), np.float32)
    for ty in range(0, h, TILE):
        for tx in range(0, w, TILE):
            tw, th = min(TILE, w - tx), min(TILE, h - ty)
            bx0, by1 = x0 + tx * res, y1 - ty * res
            data[ty:ty + th, tx:tx + tw] = fetch_tile((bx0, by1 - th * res, bx0 + tw * res, by1), tw, th, epsg)
            print(f"    tile {tx // TILE},{ty // TILE} done")
    data[data < -1000] = 0.0
    np.save(cache, data)
    return Raster(data, x0, y1, res)


def road_profile(raw_dir, xy, res, epsg):
    """Sample elevation under the centreline from fine tiles fetched only where the road goes."""
    size = 1000.0
    pad = 4 * res
    z = np.zeros(len(xy), np.float32)
    keys = np.floor(xy / size).astype(int)
    for kx, ky in sorted({(int(a), int(b)) for a, b in keys}):
        x0, y0 = kx * size - pad, ky * size - pad
        x1, y1 = (kx + 1) * size + pad, (ky + 1) * size + pad
        ras = fetch_dem(os.path.join(raw_dir, "dem", f"road_{res:g}m_{kx}_{ky}.npy"), x0, y0, x1, y1, res, epsg,
                        f"road tile {kx},{ky}")
        m = (keys[:, 0] == kx) & (keys[:, 1] == ky)
        z[m] = ras.sample(xy[m, 0], xy[m, 1])
    return z


# ---------------------------------------------------------------- centreline
def chaikin(p, rounds=3):
    for _ in range(rounds):
        q = 0.75 * p[:-1] + 0.25 * p[1:]
        r = 0.25 * p[:-1] + 0.75 * p[1:]
        mid = np.empty((2 * len(q), 2))
        mid[0::2], mid[1::2] = q, r
        p = np.vstack([p[:1], mid, p[-1:]])
    return p


def resample(p, spacing):
    d = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(p, axis=0).T))])
    s = np.arange(0.0, d[-1], spacing)
    return np.column_stack([np.interp(s, d, p[:, 0]), np.interp(s, d, p[:, 1])])


def gauss_smooth(v, sigma_samples):
    if sigma_samples <= 0.3:
        return v
    n = int(math.ceil(sigma_samples * 3))
    k = np.exp(-0.5 * (np.arange(-n, n + 1) / sigma_samples) ** 2)
    k /= k.sum()
    padded = np.concatenate([np.full(n, v[0]), v, np.full(n, v[-1])])
    return np.convolve(padded, k, mode="valid")


def nearest_index(p, pt):
    return int(np.argmin((p[:, 0] - pt[0]) ** 2 + (p[:, 1] - pt[1]) ** 2))


# ---------------------------------------------------------------- main
def main():
    cfg_path = sys.argv[1]
    with open(cfg_path, encoding="utf-8") as f:
        cfg = json.load(f)
    root = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
    raw = os.path.join(root, cfg["raw_dir"])
    os.makedirs(os.path.join(raw, "osm"), exist_ok=True)
    os.makedirs(os.path.join(raw, "dem"), exist_ok=True)
    out_dir = os.path.join(root, "data", "tracks", cfg["id"])
    os.makedirs(out_dir, exist_ok=True)
    epsg, rc, tc = cfg["epsg"], cfg["road"], cfg["terrain"]
    spacing = rc["spacing"]

    # 1. Road geometry.
    print("[1/4] road geometry")
    osm_file = os.path.join(raw, "osm", "road.json")
    if not os.path.exists(osm_file):
        b = cfg["osm"]["bbox"]
        subprocess.check_call([sys.executable, os.path.join(os.path.dirname(__file__), "fetch_osm.py"), osm_file,
                               *map(str, b), cfg["osm"]["ref_regex"]])
    ways = load_ways(osm_file)
    lonlat, spans, rest = stitch(ways)
    if rest:
        print(f"  note: {len(rest)} ways were not connected to the main chain and are ignored")
    full = np.array(project(lonlat, epsg))
    full_d = np.array(cumulative([tuple(p) for p in full]))
    start_xy = project([(cfg["start"][1], cfg["start"][0])], epsg)[0]
    i0 = nearest_index(full, start_xy)
    if "direction" in cfg and cfg["direction"] == "reverse":
        full, i0 = full[::-1], len(full) - 1 - i0
        full_d = full_d[-1] - full_d[::-1]
    want0 = full_d[i0] - rc.get("extra", 0) - cfg["lead_in_m"] - 60
    want1 = full_d[i0] + cfg["length_m"] + cfg["run_out_m"] + 60
    m = (full_d >= want0) & (full_d <= want1)
    line = resample(chaikin(full[m]), spacing)
    sig = rc["path_smooth_m"] / spacing
    line = np.column_stack([gauss_smooth(line[:, 0], sig), gauss_smooth(line[:, 1], sig)])
    line = resample(line, spacing)
    s_idx = nearest_index(line, start_xy)
    first = max(0, s_idx - int(cfg["lead_in_m"] / spacing))
    last = min(len(line), s_idx + int((cfg["length_m"] + cfg["run_out_m"]) / spacing) + 1)
    line = line[first:last]
    start_dist = (s_idx - first) * spacing
    finish_dist = start_dist + cfg["length_m"]
    n = len(line)
    dist = np.arange(n) * spacing
    print(f"  {n} points, {dist[-1] / 1000:.2f} km including lead-in and run-out")

    bridges = []
    for idx, w in spans:
        if "bridge" in w["tags"]:
            a = nearest_index(line, full[idx] if "direction" not in cfg else full[len(full) - 1 - idx])
            pts = np.array(project(w["pts"], epsg))
            a, b = sorted((nearest_index(line, pts[0]), nearest_index(line, pts[-1])))
            if b - a >= 2:
                bridges.append([a, b, w["tags"].get("name", "")])
    print(f"  {len(bridges)} bridges")

    # 2. Elevation.
    print("[2/4] elevation")
    z = road_profile(raw, line, rc["profile_res_m"], epsg).astype(np.float64)
    pad = int(rc.get("bridge_pad_m", 30.0) / spacing)
    for a, b, _name in bridges:   # decks span straight between the abutments
        a2, b2 = max(0, a - pad), min(n - 1, b + pad)
        z[a2:b2 + 1] = np.linspace(z[a2], z[b2], b2 - a2 + 1)
    # Fill short dips (culverts, untagged bridges, centreline drifting off a cliff bench):
    # a running maximum followed by a running minimum removes any dip narrower than the window.
    win = int(rc.get("dip_fill_m", 60.0) / spacing) | 1
    half = win // 2
    padded = np.concatenate([np.full(half, z[0]), z, np.full(half, z[-1])])
    z_max = np.lib.stride_tricks.sliding_window_view(padded, win).max(axis=1)
    padded = np.concatenate([np.full(half, z_max[0]), z_max, np.full(half, z_max[-1])])
    z = np.lib.stride_tricks.sliding_window_view(padded, win).min(axis=1)
    z = gauss_smooth(z, rc["elevation_smooth_m"] / spacing)

    heading = np.unwrap(np.arctan2(np.gradient(line[:, 1]), np.gradient(line[:, 0])))
    curvature = gauss_smooth(np.gradient(heading) / spacing, 10.0 / spacing)   # + = left turn
    bank = np.clip(curvature * rc["bank_gain"], -rc["max_bank_deg"], rc["max_bank_deg"])

    cells = tc["chunk_cells"]
    res = tc["near_res_m"]
    block = cells * res
    mg = tc["near_margin_m"]
    nx0 = math.floor((line[:, 0].min() - mg) / block) * block
    ny0 = math.floor((line[:, 1].min() - mg) / block) * block
    nx1 = math.ceil((line[:, 0].max() + mg) / block) * block + res
    ny1 = math.ceil((line[:, 1].max() + mg) / block) * block + res
    near = fetch_dem(os.path.join(raw, "dem", f"near_{res:g}m.npy"), nx0, ny0, nx1, ny1, res, epsg, "near terrain")
    fres, fm = tc["far_res_m"], tc["far_margin_m"]
    fx0, fy0 = math.floor((nx0 - fm) / fres) * fres, math.floor((ny0 - fm) / fres) * fres
    fx1, fy1 = math.ceil((nx1 + fm) / fres) * fres, math.ceil((ny1 + fm) / fres) * fres
    far = fetch_dem(os.path.join(raw, "dem", f"far_{fres:g}m.npy"), fx0, fy0, fx1, fy1, fres, epsg, "far terrain")

    # 3. Fit the terrain to the road.
    print("[3/4] fitting terrain to the road")
    h = near.data.copy()
    rows, cols = h.shape
    best_d = np.full(h.shape, 1e9, np.float32)
    best_z = np.zeros(h.shape, np.float32)
    reach = rc["width"] * 0.5 + rc["shoulder_m"] + rc["blend_m"]
    k = int(math.ceil(reach / res)) + 1
    on_bridge = np.zeros(n, bool)
    for a, b, _name in bridges:
        on_bridge[a:b + 1] = True
    for i in range(n):
        if on_bridge[i]:
            continue
        c = int((line[i, 0] - nx0) / res)
        r = int((ny1 - line[i, 1]) / res)
        r0, r1, c0, c1 = max(0, r - k), min(rows, r + k + 1), max(0, c - k), min(cols, c + k + 1)
        if r0 >= r1 or c0 >= c1:
            continue
        cx = nx0 + (np.arange(c0, c1) + 0.5) * res
        cy = ny1 - (np.arange(r0, r1) + 0.5) * res
        d = np.hypot(cx[None, :] - line[i, 0], cy[:, None] - line[i, 1]).astype(np.float32)
        sub_d = best_d[r0:r1, c0:c1]
        closer = d < sub_d
        sub_d[closer] = d[closer]
        best_z[r0:r1, c0:c1][closer] = z[i]
    flat = rc["width"] * 0.5 + rc["shoulder_m"]
    t = np.clip((best_d - flat) / rc["blend_m"], 0.0, 1.0)
    t = t * t * (3 - 2 * t)
    touched = best_d < 1e8
    h[touched] = ((best_z - rc.get("terrain_drop_m", 0.6)) * (1 - t) + h * t)[touched]
    # Sea: push anything at or below the waterline well under the sea plane.
    # Water surfaces in the source data sit at slightly different levels per survey, so anything
    # below water_below counts as sea and the sea plane is drawn at sea_level.
    sea_level = cfg.get("sea", {}).get("level_m", 0.9)
    water_below = cfg.get("sea", {}).get("water_below_m", 1.3)

    def soften_coast(raw, out, radius_m, cell, keep=None):
        """Replace the stair-stepped waterline with a smooth seabed that slopes away from the shore."""
        land = (raw >= water_below).astype(np.float32)
        k = max(1, int(radius_m / cell))
        for _ in range(3):   # three box blurs approximate a Gaussian
            c = np.cumsum(np.pad(land, ((0, 0), (k + 1, k)), mode="edge"), axis=1)
            land = (c[:, 2 * k + 1:] - c[:, :-(2 * k + 1)]) / (2 * k + 1)
            c = np.cumsum(np.pad(land, ((k + 1, k), (0, 0)), mode="edge"), axis=0)
            land = (c[2 * k + 1:, :] - c[:-(2 * k + 1), :]) / (2 * k + 1)
        shore = np.clip(land * 2.0, 0.0, 1.0)          # 1 at the waterline and inland, 0 far out
        seabed = sea_level + 0.3 - 9.0 * (1.0 - shore) ** 1.5
        water = raw < water_below
        if keep is not None:
            water &= ~keep
        out[water] = seabed[water]
        return out

    h = soften_coast(near.data, h, 28.0, res, touched)
    fh = soften_coast(far.data, far.data.copy(), 60.0, fres)

    # 4. Write the package.
    print("[4/4] writing package")
    ox, oy = float(round(line[int(start_dist / spacing), 0])), float(round(line[int(start_dist / spacing), 1]))

    def write_r16(name, arr):
        off = -20.0
        scale = max(0.02, (float(arr.max()) - off) / 65000.0)
        q = np.clip(np.round((arr - off) / scale), 0, 65535).astype("<u2")
        q.tofile(os.path.join(out_dir, name))
        return {"file": name, "rows": int(arr.shape[0]), "cols": int(arr.shape[1]),
                "height_offset": off, "height_scale": scale}

    near_meta = write_r16("terrain_near.r16", h)
    near_meta.update({"res": res, "x": nx0 + res * 0.5 - ox, "z": -(ny1 - res * 0.5 - oy), "chunk_cells": cells})
    far_meta = write_r16("terrain_far.r16", fh)
    far_meta.update({"res": fres, "x": fx0 + fres * 0.5 - ox, "z": -(fy1 - fres * 0.5 - oy)})

    centre = {
        "spacing": spacing,
        "x": [round(float(v - ox), 2) for v in line[:, 0]],
        "y": [round(float(v), 2) for v in z],
        "z": [round(float(-(v - oy)), 2) for v in line[:, 1]],
        "bank_deg": [round(float(v), 2) for v in bank],
    }
    with open(os.path.join(out_dir, "centerline.json"), "w", encoding="utf-8") as f:
        json.dump(centre, f, separators=(",", ":"))

    every = cfg["checkpoint_every_m"]
    track = {
        "id": cfg["id"], "name": cfg["name"],
        "length_m": cfg["length_m"], "road_width": rc["width"],
        "start_dist": start_dist, "finish_dist": finish_dist,
        "checkpoints": [start_dist + d for d in range(every, int(cfg["length_m"]), every)],
        "bridges": [[a * spacing, b * spacing, name] for a, b, name in bridges],
        "sea_level": sea_level,
        "origin": {"epsg": epsg, "easting": ox, "northing": oy},
        "centerline": "centerline.json",
        "terrain_near": near_meta, "terrain_far": far_meta,
        "attribution": cfg["attribution"],
    }
    with open(os.path.join(out_dir, "track.json"), "w", encoding="utf-8") as f:
        json.dump(track, f, indent=2)
    grade = np.abs(np.gradient(z) / spacing) * 100
    print(f"  road height {z.min():.0f} to {z.max():.0f} m, max grade {grade.max():.1f} %, "
          f"tightest radius {1 / np.abs(curvature).max():.0f} m")
    print(f"  near terrain {h.shape[1]} x {h.shape[0]} at {res} m, far {fh.shape[1]} x {fh.shape[0]} at {fres} m")
    print("done:", out_dir)


if __name__ == "__main__":
    main()
