"""Places beside a mountain road: buildings, car parks, streams and numbered hairpins.

    python tools/trackbuilder/build_places.py tools/trackbuilder/tracks/<config>.json [package folder]

Where they are comes from OpenStreetMap, how high walls and roofs reach from the laser scan (the .npz files
of pointcloud.py and the terrain tiles) and the colour of the roofs from the aerial photo. Writes
places.json into the package. The "places" block of the config names what the map does not say.
Needs what build_track.py and build_cover.py need.
"""
import json, os, sys
from io import BytesIO

import numpy as np
import requests
from PIL import Image, ImageDraw
from pyproj import Transformer

import pointcloud

UA = {"User-Agent": "trackbuilder/0.1"}
KINDS = ('"building"', '"waterway"', '"amenity"="parking"', '"hazard"="curve"')


def fetch_map(path, bbox):
    if not os.path.exists(path):
        box = "(%s,%s,%s,%s)" % tuple(bbox)
        q = "[out:json][timeout:170];(" + "".join(f"nwr[{k}]{box};" for k in KINDS) + ");out geom tags;"
        r = requests.post("https://overpass-api.de/api/interpreter", data={"data": q}, headers=UA, timeout=200)
        r.raise_for_status()
        with open(path, "wb") as f:
            f.write(r.content)
    with open(path, encoding="utf-8") as f:
        return json.load(f)["elements"]


class Land:
    """Ground, plants and buildings of the scan at any place, in game coordinates."""

    def __init__(self, cfg, raw, origin):
        self.e0, self.n0 = origin["easting"], origin["northing"]
        self.dmr = os.path.join(raw, cfg["elevation"]["folder"])
        self.pts = os.path.join(raw, cfg["cover"]["points"]["folder"])
        self.tiles = {}

    def _tile(self, e, n):
        if (e, n) not in self.tiles:
            g = os.path.join(self.dmr, f"{e}_{n}.npy")
            c = pointcloud.canopy(self.pts, e, n)
            self.tiles[e, n] = (np.load(g) if os.path.exists(g) else None, c[1] if c else None)
        return self.tiles[e, n]

    def at(self, x, z):
        """(height of the ground, height of a building above it); nan where there is no data."""
        x, z = np.broadcast_arrays(np.asarray(x, float), np.asarray(z, float))
        east, north = self.e0 + x, self.n0 - z
        ground, top = np.full(x.shape, np.nan), np.full(x.shape, np.nan)
        te, tn = (east // 1000).astype(int), (north // 1000).astype(int)
        for e, n in set(zip(te.ravel().tolist(), tn.ravel().tolist())):
            g, b = self._tile(e, n)
            m = (te == e) & (tn == n)
            col = (east[m] - e * 1000).astype(int)
            row = 999 - (north[m] - n * 1000).astype(int)
            if g is not None:
                ground[m] = g[999 - row, col]     # these tiles begin in the south
            if b is not None:
                top[m] = b[row, col]
        return ground, top


def inside(poly, x, z):
    """Which of the points lie inside a polygon."""
    x, z = np.asarray(x), np.asarray(z)
    odd = np.zeros(x.shape, bool)
    for (x0, z0), (x1, z1) in zip(poly, np.roll(poly, -1, axis=0)):
        cut = (z0 > z) != (z1 > z)
        with np.errstate(divide="ignore", invalid="ignore"):
            odd ^= cut & (x < (x1 - x0) * (z - z0) / (z1 - z0) + x0)
    return odd


def blocks(poly):
    """A footprint as one to three rectangles that share its main direction: (angle, [(u, v, long, wide)])."""
    d = np.roll(poly, -1, axis=0) - poly
    k = np.hypot(d[:, 0], d[:, 1]).argmax()
    a = np.arctan2(d[k, 1], d[k, 0])
    turn = np.array([[np.cos(a), np.sin(a)], [-np.sin(a), np.cos(a)]])
    q = poly @ turn.T
    lo = q.min(0)
    cell = 0.5
    n = np.maximum(np.ceil(np.ptp(q, axis=0) / cell).astype(int), 1)
    u, v = np.meshgrid(lo[0] + (np.arange(n[0]) + 0.5) * cell, lo[1] + (np.arange(n[1]) + 0.5) * cell)
    left = inside(q, u, v)
    whole = left.sum()
    out = []
    while left.sum() > max(0.12 * whole, 24) and len(out) < 3:
        best, spot = 0, None
        up = np.zeros(n[0], int)
        for r in range(n[1]):                       # largest rectangle under a histogram, row by row
            up = np.where(left[r], up + 1, 0)
            for c0 in range(n[0]):
                h = up[c0]
                for c1 in range(c0, n[0]):
                    h = min(h, up[c1])
                    if h == 0:
                        break
                    if h * (c1 - c0 + 1) > best:
                        best, spot = h * (c1 - c0 + 1), (c0, c1 + 1, r - h + 1, r + 1)
        if spot is None or best < 24:
            break
        c0, c1, r0, r1 = spot
        left[r0:r1, c0:c1] = False
        if min(c1 - c0, r1 - r0) * cell >= 2.0:
            out.append((lo[0] + (c0 + c1) * cell / 2, lo[1] + (r0 + r1) * cell / 2, (c1 - c0) * cell, (r1 - r0) * cell))
    return a, turn, out


def measure(land, turn, b):
    """Height of ground, eaves and ridge of one rectangle, and whether the ridge runs along its u axis."""
    u, v, lu, lv = b
    gu, gv = np.meshgrid(np.arange(-lu / 2 + 0.5, lu / 2, 0.7), np.arange(-lv / 2 + 0.5, lv / 2, 0.7))
    p = np.stack([gu.ravel() + u, gv.ravel() + v], 1) @ turn
    g, t = land.at(p[:, 0], p[:, 1])
    g, t = g.reshape(gu.shape), t.reshape(gu.shape)
    has = t > 1.5
    if not np.isfinite(g).any():
        return None
    low, high = float(np.nanmin(g)), float(np.nanmax(g))
    if np.nanmean(has) < 0.35:
        return low, high, None, None, None, float(np.nanmean(has))
    roof = np.where(has, g + t, np.nan)
    ridge = float(np.nanpercentile(roof, 96))
    # Along the ridge the roof keeps its height, across it falls to both sides.
    with np.errstate(all="ignore"):
        import warnings
        warnings.simplefilter("ignore")
        across_u, across_v = np.nanmedian(roof, axis=0), np.nanmedian(roof, axis=1)

        def fall(line):
            k = max(len(line) // 5, 1)
            return np.nanmean(line[len(line) // 2 - k // 2: len(line) // 2 + k // 2 + 1]) - 0.5 * (np.nanmean(line[:k]) + np.nanmean(line[-k:]))
        fu, fv = fall(across_u), fall(across_v)
        along_u = bool(fv >= fu)
        line = across_v if along_u else across_u
        k = max(int(round(1.0 / 0.7)), 1)
        eaves = float(np.nanmean([np.nanmean(line[:k]), np.nanmean(line[-k:])]))
    return low, high, eaves, ridge, along_u, float(np.nanmean(has))


def roof_colour(folder, layer, land, poly):
    """The middle colour of the roof in the aerial photo, haze taken off."""
    cx, cz = poly.mean(0)
    e, n = land.e0 + cx, land.n0 - cz
    path = os.path.join(folder, f"roof_{e:.0f}_{n:.0f}.png")
    half = 20.0
    if not os.path.exists(path):
        r = requests.get(layer["wms"], headers=UA, timeout=90, params=dict(
            service="WMS", version="1.3.0", request="GetMap", layers=layer["layer"], styles="", crs="EPSG:3794",
            bbox=f"{e - half},{n - half},{e + half},{n + half}", width=160, height=160, format="image/png"))
        r.raise_for_status()
        with open(path, "wb") as f:
            f.write(r.content)
    im = np.asarray(Image.open(path).convert("RGB"), float)
    v, u = np.mgrid[0:160, 0:160]
    m = inside(poly, cx - half + (u + 0.5) / 4, cz - half + (v + 0.5) / 4)
    c = np.percentile(im[m], 60, axis=0) if m.any() else np.array([90.0, 90, 90])
    return np.clip(c - np.array([14.0, 20, 30]), 8, 255)


def build(cfg, root, package):
    raw = os.path.join(root, cfg["raw_dir"])
    own = cfg["places"]
    with open(os.path.join(package, "track.json"), encoding="utf-8") as f:
        origin = json.load(f)["origin"]
    with open(os.path.join(package, "centerline.json"), encoding="utf-8") as f:
        c = json.load(f)
    X, Z = np.array(c["x"]), np.array(c["z"])
    spacing = c["spacing"]
    land = Land(cfg, raw, origin)
    tr = Transformer.from_crs(4326, cfg["epsg"], always_xy=True)

    def game(points):
        e, n = tr.transform([p["lon"] for p in points], [p["lat"] for p in points])
        return np.stack([np.array(e) - land.e0, land.n0 - np.array(n)], 1)

    def nearest(p):
        d = np.hypot(X - p[0], Z - p[1])
        i = int(d.argmin())
        return i, float(d[i])

    things = fetch_map(os.path.join(raw, "osm", "places.json"), own["bbox"])
    out = {"buildings": [], "car_parks": [], "streams": [], "hairpins": []}
    said = own.get("buildings", {})
    for t in things:
        tags = t.get("tags", {})
        if "building" in tags and "geometry" in t and tags["building"] != "bunker":
            poly = game(t["geometry"])[:-1]
            i, gap = nearest(poly.mean(0))
            if gap > own["reach_m"] or len(poly) < 3 or i >= len(X) - 1 and gap > 90:
                continue
            say = said.get(str(t["id"]), {})
            if say.get("skip"):
                continue
            a, turn, rects = blocks(poly)
            parts = []
            for b in rects:
                m = measure(land, turn, b)
                if m is None or (m[2] is None and not say.get("height")):
                    continue
                low, high, eaves, ridge, along_u, share = m
                if eaves is None:           # newer than the scan
                    eaves, ridge, along_u = high + say["height"][0], high + say["height"][1], b[2] >= b[3]
                ridge = max(ridge, eaves + 0.3)
                eaves = max(eaves, high + 1.9 if share < 1.1 else eaves)
                mid = np.array([b[0], b[1]]) @ turn
                parts.append({"x": round(float(mid[0]), 2), "z": round(float(mid[1]), 2), "along": round(b[2] if along_u else b[3], 1),
                              "across": round(b[3] if along_u else b[2], 1), "turn": round(float(np.degrees(a)) + (0 if along_u else 90), 1),
                              "ground": [round(low, 2), round(high, 2)], "eaves": round(eaves, 2), "ridge": round(max(ridge, eaves + 0.3), 2)})
            if not parts:
                print(f"  left out, no roof in the scan: {t['id']} {tags.get('name', '')} at {i * spacing:.0f} m")
                continue
            entry = {"name": tags.get("name", ""), "at_m": round(i * spacing), "off_m": round(gap), "kind": say.get("kind", tags["building"] if tags["building"] in ("roof", "hut", "garage", "service") else "house"),
                     "roof": "#%02x%02x%02x" % tuple(roof_colour(os.path.join(raw, "photo"), cfg["cover"]["photo"], land, poly).astype(int)), "parts": parts}
            entry.update({k: v for k, v in say.items() if k not in ("height", "kind")})
            out["buildings"].append(entry)
        elif tags.get("amenity") == "parking" and "geometry" in t:
            poly = game(t["geometry"])[:-1]
            i, gap = min((nearest(p) for p in poly), key=lambda q: q[1])
            if gap > 25 or i >= len(X) - 1:
                continue
            out["car_parks"].append({"id": t["id"], "at_m": round(i * spacing), "outline": np.round(poly, 1).ravel().tolist(),
                                     **own.get("car_parks", {}).get(str(t["id"]), {})})
        elif tags.get("waterway") in ("stream", "river") and "geometry" in t and tags.get("tunnel") is None:
            line = game(t["geometry"])
            fine = [line[0]]
            for p in line[1:]:
                k = max(int(np.hypot(*(p - fine[-1])) // 4), 1)
                fine += [fine[-1] + (p - fine[-1]) * (j + 1) / k for j in range(k)]
            fine = np.array(fine)
            near = np.array([nearest(p)[1] for p in fine]) < own["stream_reach_m"]
            j = 0
            while j < len(fine):
                k = j
                while k < len(fine) and near[k]:
                    k += 1
                if k - j > 4:
                    out["streams"].append({"name": tags.get("name", ""), "always": tags.get("intermittent") != "yes", "line": np.round(fine[j:k], 1).ravel().tolist()})
                j = max(k, j + 1)
        elif tags.get("hazard") == "curve" and "ref" in tags:
            p = game([t])[0]
            i, gap = nearest(p)
            if gap < 12:
                out["hairpins"].append([int(tags["ref"]), i * spacing, round(float(tags["ele"]))])
    out["buildings"].sort(key=lambda b: b["at_m"])
    out["car_parks"].sort(key=lambda b: b["at_m"])
    out["hairpins"].sort()
    for key in ("signs", "bridges", "meadows"):
        out[key] = own.get(key, [])
    with open(os.path.join(package, "places.json"), "w", encoding="utf-8") as f:
        f.write("{\n" + ",\n".join(f' "{k}": [\n' + ",\n".join("  " + json.dumps(e, ensure_ascii=False) for e in v) + "\n ]" for k, v in out.items()) + "\n}\n")
    print("places:", ", ".join(f"{len(v)} {k}" for k, v in out.items()))
    return out


def main():
    root = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
    with open(sys.argv[1], encoding="utf-8") as f:
        cfg = json.load(f)
    build(cfg, root, sys.argv[2] if len(sys.argv) > 2 else os.path.join(root, "data", "tracks", cfg["id"]))


if __name__ == "__main__":
    main()
