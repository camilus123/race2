"""Where the heights come from. A track config names its source under "elevation"; without one the
USGS service is used, as it always was.

  usgs   USGS 3DEP through the National Map image service (United States)
  tiles  a national 1 m terrain model published as text tiles of 1 km ("E;N;Z" on every line), with
         Copernicus GLO-30 for everything the tiles do not cover, such as the far side of a border

Every source answers the same two questions: grid() gives a north-up raster of a projected box, and
profile() the heights under the points of the road. Everything downloaded is kept under raw_dir.
"""
import json, math, os, time

import numpy as np
import rasterio
import requests

UA = {"User-Agent": "trackbuilder/0.1"}
DEM_URL = "https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage"
TILE = 2000  # pixels per request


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


def open_source(cfg, raw_dir):
    ec = cfg.get("elevation", {"source": "usgs"})
    if ec["source"] == "usgs":
        return Usgs(raw_dir, cfg["epsg"])
    if ec["source"] == "tiles":
        return Tiles(raw_dir, cfg["epsg"], ec)
    raise SystemExit(f"unknown elevation source '{ec['source']}'")


# ---------------------------------------------------------------- USGS 3DEP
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


class Usgs:
    def __init__(self, raw_dir, epsg):
        self.dem, self.epsg = os.path.join(raw_dir, "dem"), epsg
        os.makedirs(self.dem, exist_ok=True)

    def grid(self, x0, y0, x1, y1, res, name):
        return fetch_dem(os.path.join(self.dem, f"{name}_{res:g}m.npy"), x0, y0, x1, y1, res, self.epsg, f"{name} terrain")

    def profile(self, xy, res):
        """Sample elevation under the centreline from fine tiles fetched only where the road goes."""
        size = 1000.0
        pad = 4 * res
        z = np.zeros(len(xy), np.float32)
        keys = np.floor(xy / size).astype(int)
        for kx, ky in sorted({(int(a), int(b)) for a, b in keys}):
            x0, y0 = kx * size - pad, ky * size - pad
            x1, y1 = (kx + 1) * size + pad, (ky + 1) * size + pad
            ras = fetch_dem(os.path.join(self.dem, f"road_{res:g}m_{kx}_{ky}.npy"), x0, y0, x1, y1, res, self.epsg,
                            f"road tile {kx},{ky}")
            m = (keys[:, 0] == kx) & (keys[:, 1] == ky)
            z[m] = ras.sample(xy[m, 0], xy[m, 1])
        return z


# ---------------------------------------------------------------- 1 km text tiles, with Copernicus behind
class Tiles:
    """`url` holds {block}, {e} and {n}; the first of `blocks` that has the tile is used. A tile holds
    the heights at whole metres, so sample (e, n) sits exactly there. `reach_m` is how far around the
    near terrain tiles are used for the backdrop too, `edge_m` how wide the join to Copernicus is."""

    def __init__(self, raw_dir, epsg, ec):
        self.dir, self.epsg, self.ec = os.path.join(raw_dir, ec["folder"]), epsg, ec
        self.cop_dir = os.path.join(raw_dir, "copernicus")
        self.missing_file = os.path.join(self.dir, "missing.json")
        os.makedirs(self.dir, exist_ok=True)
        os.makedirs(self.cop_dir, exist_ok=True)
        self.missing = set()
        if os.path.exists(self.missing_file):
            with open(self.missing_file, encoding="utf-8") as f:
                self.missing = {tuple(v) for v in json.load(f)}
        self.near_box = None
        self.offset = None
        self.held = {}

    # --- the 1 m tiles
    def tile(self, e, n):
        """1000 x 1000 heights, [north - n][east - e], NaN where there is none; None if no such tile."""
        if (e, n) in self.held:
            return self.held[(e, n)]
        out = None
        npy = os.path.join(self.dir, f"{e}_{n}.npy")
        if os.path.exists(npy):
            out = np.load(npy)
        elif (e, n) not in self.missing:
            text = self._text(e, n)
            if text is None:
                self.missing.add((e, n))
                with open(self.missing_file, "w", encoding="utf-8") as f:
                    json.dump(sorted(self.missing), f)
            else:
                a = np.fromstring(text.replace(";", " "), sep=" ").reshape(-1, 3)
                c, r = np.round(a[:, 0] - e * 1000).astype(int), np.round(a[:, 1] - n * 1000).astype(int)
                ok = (c >= 0) & (c < 1000) & (r >= 0) & (r < 1000)
                out = np.full((1000, 1000), np.nan, np.float32)
                out[r[ok], c[ok]] = a[ok, 2]
                np.save(npy, out)
        if len(self.held) > 60:
            self.held.pop(next(iter(self.held)))
        self.held[(e, n)] = out
        return out

    def _text(self, e, n):
        local = os.path.join(self.dir, self.ec["file"].format(e=e, n=n))
        if os.path.exists(local):
            with open(local, encoding="ascii") as f:
                return f.read()
        for block in self.ec["blocks"]:
            for attempt in range(4):
                try:
                    r = requests.get(self.ec["url"].format(block=block, e=e, n=n), headers=UA, timeout=180)
                except requests.RequestException as ex:
                    print(f"    retry {attempt + 1}: {ex}")
                    time.sleep(3 * (attempt + 1))
                    continue
                if r.status_code == 404:
                    break
                r.raise_for_status()
                if ";" not in r.text[:60]:
                    break       # an error page instead of heights
                print(f"    tile {e}_{n} downloaded")
                return r.text
            else:
                raise SystemExit("elevation download failed")
        return None

    def _mosaic(self, x0, y0, x1, y1, wanted):
        """The 1 m heights at whole metres x0..x1, y0..y1, row 0 at the south edge."""
        out = np.full((int(y1 - y0) + 1, int(x1 - x0) + 1), np.nan, np.float32)
        for n in range(math.floor(y0 / 1000), math.floor(y1 / 1000) + 1):
            for e in range(math.floor(x0 / 1000), math.floor(x1 / 1000) + 1):
                t = self.tile(e, n) if wanted(e, n) else None
                if t is None:
                    continue
                ax, bx = max(x0, e * 1000), min(x1, e * 1000 + 999)
                ay, by = max(y0, n * 1000), min(y1, n * 1000 + 999)
                out[int(ay - y0):int(by - y0) + 1, int(ax - x0):int(bx - x0) + 1] = \
                    t[int(ay - n * 1000):int(by - n * 1000) + 1, int(ax - e * 1000):int(bx - e * 1000) + 1]
        return out

    # --- Copernicus GLO-30
    def _copernicus(self, x0, y0, x1, y1, res):
        from pyproj import Transformer
        from rasterio.warp import Resampling, reproject
        w, h = int(round((x1 - x0) / res)), int(round((y1 - y0) / res))
        t = Transformer.from_crs(self.epsg, 4326, always_xy=True)
        lon, lat = t.transform([x0, x1, x0, x1], [y0, y0, y1, y1])
        out = np.full((h, w), np.nan, np.float32)
        for la in range(math.floor(min(lat)), math.floor(max(lat)) + 1):
            for lo in range(math.floor(min(lon)), math.floor(max(lon)) + 1):
                name = f"Copernicus_DSM_COG_10_N{la:02d}_00_E{lo:03d}_00_DEM"
                path = os.path.join(self.cop_dir, name + ".tif")
                if not os.path.exists(path):
                    print(f"  downloading {name}")
                    r = requests.get(f"https://copernicus-dem-30m.s3.amazonaws.com/{name}/{name}.tif", headers=UA, timeout=300)
                    r.raise_for_status()
                    with open(path, "wb") as f:
                        f.write(r.content)
                part = np.full((h, w), np.nan, np.float32)
                with rasterio.open(path) as ds:
                    reproject(rasterio.band(ds, 1), part, dst_transform=rasterio.transform.from_origin(x0, y1, res, res),
                              dst_crs=f"EPSG:{self.epsg}", dst_nodata=np.nan, resampling=Resampling.cubic)
                out = np.where(np.isnan(out), part, out)
        return out

    # --- the two questions
    def grid(self, x0, y0, x1, y1, res, name):
        if name != "far":
            self.near_box = (x0, y0, x1, y1)
        reach = self.ec["reach_m"]
        bx0, by0, bx1, by1 = self.near_box

        def wanted(e, n):
            return (e * 1000 + 1000 > bx0 - reach and e * 1000 < bx1 + reach
                    and n * 1000 + 1000 > by0 - reach and n * 1000 < by1 + reach)

        w, h = int(round((x1 - x0) / res)), int(round((y1 - y0) / res))
        cache = os.path.join(self.dir, f"grid_{name}_{x0:g}_{y0:g}_{w}x{h}_{res:g}m_{reach:g}.npy")
        if os.path.exists(cache):
            fine = np.load(cache)
        else:
            print(f"  reading 1 m tiles for the {name} terrain: {w} x {h} at {res:g} m")
            # Every grid point is the mean of the 1 m heights within half a cell of it.
            half = int(res // 2)
            fine = np.full((h, w), np.nan, np.float32)
            rows = max(1, int(1000 // res))
            for r0 in range(0, h, rows):
                r1 = min(h, r0 + rows)
                cx = np.round(x0 + (np.arange(w) + 0.5) * res).astype(int)
                cy = np.round(y1 - (np.arange(r0, r1) + 0.5) * res).astype(int)
                m = self._mosaic(cx[0] - half, cy[-1] - half, cx[-1] + half, cy[0] + half, wanted)
                known = ~np.isnan(m)
                total = np.pad(np.cumsum(np.cumsum(np.where(known, m, 0.0).astype(np.float64), 0), 1), ((1, 0), (1, 0)))
                count = np.pad(np.cumsum(np.cumsum(known.astype(np.int64), 0), 1), ((1, 0), (1, 0)))
                a, b = cy - cy[-1], cx - cx[0]
                k = 2 * half + 1
                box = lambda s: s[a + k][:, b + k] - s[a][:, b + k] - s[a + k][:, b] + s[a][:, b]
                n_known = box(count)
                fine[r0:r1] = np.where(n_known * 2 > k * k, box(total) / np.maximum(n_known, 1), np.nan)
            np.save(cache, fine)
        gaps = np.isnan(fine)
        if not gaps.any():
            return Raster(fine, x0, y1, res)
        cop = self._copernicus(x0, y0, x1, y1, res)
        # The two models use different zero levels, and Copernicus shows the tops of forests and
        # rounds off peaks. On open, gentle ground above the trees they should agree, so the
        # difference there is the offset.
        gy, gx = np.gradient(np.where(gaps, 0.0, fine), res)
        level = ~gaps & ~np.isnan(cop) & (fine > self.ec.get("open_above_m", 0.0)) & (np.hypot(gx, gy) < 0.3)
        diff = fine[level] - cop[level]
        self.offset = float(np.median(diff))
        print(f"  Copernicus is raised by {self.offset:.2f} m to meet the tiles (gentle ground above "
              f"{self.ec.get('open_above_m', 0.0):g} m: {level.sum()} points, middle half of the differences "
              f"{np.percentile(diff, 25):.1f} to {np.percentile(diff, 75):.1f} m)")
        cop = cop + self.offset
        from scipy.ndimage import distance_transform_edt
        inside = distance_transform_edt(~gaps) * res      # metres into the area the tiles cover
        t = np.clip(inside / self.ec["edge_m"], 0.0, 1.0)
        t = t * t * (3 - 2 * t)
        return Raster(np.where(gaps, cop, fine * t + cop * (1 - t)).astype(np.float32), x0, y1, res)

    def profile(self, xy, res):
        x0, y0 = math.floor(xy[:, 0].min()) - 3, math.floor(xy[:, 1].min()) - 3
        x1, y1 = math.ceil(xy[:, 0].max()) + 3, math.ceil(xy[:, 1].max()) + 3
        touched = {(int(a // 1000), int(b // 1000)) for a, b in xy}
        m = self._mosaic(x0, y0, x1, y1, lambda e, n: any(abs(e - a) <= 1 and abs(n - b) <= 1 for a, b in touched))
        return Raster(m[::-1], x0 - 0.5, y1 + 0.5, 1.0).sample(xy[:, 0], xy[:, 1])
