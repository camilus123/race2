"""Outlines and heights of the buildings along the driven line.

    python tools/trackbuilder/ljubljana/buildings.py        (after terrain.py)

Outlines from the national building register, plus those only OpenStreetMap knows. Heights from the laser
scan of March 2015; where the scan shows no roof, or the register says the house is newer, from the
register's own heights, then from the number of floors. Every building says which ("from").
Writes buildings.json: outline in game coordinates, ground, eaves and top in metres above the sea."""
from common import *
import collections, json
import numpy as np
import shapely
from pyproj import Transformer
from shapely.geometry import LineString, Polygon, shape
from shapely.strtree import STRtree
from road import config

SCAN_YEAR = 2015
FLOOR = 3.1


def load(folder, name):
    with open(os.path.join(RAW, folder, name), encoding="utf-8") as f:
        return json.load(f)


class Scan:
    """Ground (1 m model) and roofs (highest building point of each square metre), by whole metres."""
    def __init__(self):
        self.held = {}

    def _tile(self, e, n):
        if (e, n) not in self.held:
            g, r = os.path.join(RAW, "dmr1", f"{e}_{n}.npy"), os.path.join(OUT, "roofs", f"{e}_{n}.npz")
            self.held[e, n] = (np.load(g) if os.path.exists(g) else None, np.load(r)["top"] if os.path.exists(r) else None)
        return self.held[e, n]

    def at(self, x, y):
        out = np.full((2, len(x)), np.nan)
        xi, yi = np.floor(x).astype(int), np.floor(y).astype(int)
        for e, n in set(zip((xi // 1000).tolist(), (yi // 1000).tolist())):
            m = (xi // 1000 == e) & (yi // 1000 == n)
            for k, a in enumerate(self._tile(e, n)):
                if a is not None:
                    out[k, m] = a[yi[m] - n * 1000, xi[m] - e * 1000]
        return out


def cells(poly):
    x0, y0, x1, y1 = poly.bounds
    x, y = np.meshgrid(np.arange(np.floor(x0), x1 + 1) + 0.5, np.arange(np.floor(y0), y1 + 1) + 0.5)
    m = shapely.contains_xy(poly, x.ravel(), y.ravel())
    return x.ravel()[m], y.ravel()[m]


def number(v):
    try:
        return float(str(v).split()[0].replace(",", "."))
    except (ValueError, IndexError):
        return None


def main():
    cfg = config()
    info = json.load(open(os.path.join(OUT, "road.json"), encoding="utf-8"))
    d = np.load(os.path.join(OUT, "road.npz"))
    line = LineString(d["line"])
    reach = cfg["buildings"]["reach_m"]
    near = line.buffer(reach)
    ox, oy = info["origin"]["easting"], info["origin"]["northing"]

    said = {f["properties"]["EID_STAVBA"]: f["properties"] for f in load("buildings", "stavbe.json")["features"]}
    found = []
    for f in load("buildings", "stavbe_obris.json")["features"]:
        g = shape(f["geometry"])
        for p in getattr(g, "geoms", [g]):
            if p.geom_type == "Polygon" and p.intersects(near):
                q = said.get(f["properties"]["EID_STAVBA"], {})
                floors = q.get("STEVILO_ETAZ")
                above = floors - (int(q.get("STEVILKA_PRITL_ETAZE") or 1) - 1) if floors else None
                h2, h3 = q.get("VISINA_H2"), q.get("VISINA_H3")
                found.append({"id": f["properties"]["EID_STAVBA"], "poly": p.buffer(0), "floors": above, "year": q.get("LETO_IZGRADNJE"),
                              "register": h2 - h3 if h2 and h3 and 2 < h2 - h3 < 120 else None})
    n_register = len(found)
    tree = STRtree([b["poly"] for b in found])
    to = Transformer.from_crs(4326, EPSG, always_xy=True)
    kinds = collections.Counter()
    for w in load("osm", "area.json")["elements"]:
        t = w.get("tags", {})
        if w["type"] != "way" or "building" not in t or t["building"] == "no" or len(w.get("geometry", [])) < 4 or t.get("location") == "underground":
            continue
        p = Polygon(np.column_stack(to.transform([q["lon"] for q in w["geometry"]], [q["lat"] for q in w["geometry"]]))).buffer(0)
        if p.geom_type != "Polygon" or p.area < 8 or not p.intersects(near):
            continue
        if sum(found[i]["poly"].intersection(p).area for i in tree.query(p)) > 0.3 * p.area:
            continue
        kinds[t["building"]] += 1
        found.append({"id": f"osm{w['id']}", "poly": p, "floors": number(t.get("building:levels")), "year": None, "register": number(t.get("height")),
                      "kind": t["building"], "name": t.get("name")})
    print(f"  {n_register} outlines from the register, {len(found) - n_register} more only in OpenStreetMap: {dict(kinds.most_common(6))}")

    scan = Scan()
    out, source, pairs = [], collections.Counter(), []
    ribbon = []
    kind = np.load(os.path.join(OUT, "kind.npy"))
    for i in range(0, len(d["line"]) - 6, 5):      # the open road as a surface, to find outlines standing in it
        if (kind[i:i + 6] != 2).all():
            ribbon.append(LineString(d["line"][i:i + 6]).buffer(d["width"][i] / 2, cap_style="flat"))
    ribbon = shapely.union_all(ribbon)
    in_road = []
    for b in found:
        p = b["poly"]
        if p.is_empty or p.geom_type != "Polygon" or p.area < 8:
            source["dropped, under 8 m2"] += 1
            continue
        ring = np.array(p.buffer(1.5).exterior.segmentize(2.0).coords)
        ground = scan.at(ring[:, 0], ring[:, 1])[0]
        ground = ground[np.isfinite(ground)]
        if not len(ground):
            source["dropped, no ground"] += 1
            continue
        low, high = np.percentile(ground, 5), np.percentile(ground, 95)
        inner = p.buffer(-0.7)
        x, y = cells(inner if not inner.is_empty and inner.area > 4 else p)
        top = scan.at(x, y)[1] - np.median(ground) if len(x) else np.array([np.nan])
        has = top > 1.8
        share = has.mean()
        newer = (b["year"] or 0) >= SCAN_YEAR
        eaves = ridge = None
        flags = []
        if share > 0.4:
            r = top[has]
            ridge = float(np.percentile(r, 95))
            depth = shapely.distance(p.exterior, shapely.points(x, y))[has]
            edge = r[depth < 2.0]
            eaves = float(np.percentile(edge, 30)) if len(edge) > 4 else float(np.percentile(r, 10))
            eaves = min(max(eaves, 2.0), ridge)
            if np.percentile(r, 85) - np.percentile(r, 15) > 6:
                flags.append("steps")           # a tower on a low part, or two heights under one outline
            if b["register"] and not newer:
                pairs.append((ridge, b["register"]))
        if newer and b["register"] and (ridge is None or abs(ridge - b["register"]) > 2):
            ridge, eaves, src = b["register"], b["register"], "register"
        elif ridge is not None and not newer:
            src = "scan"
        elif b["register"]:
            ridge = eaves = b["register"]
            src = "register"
        elif b["floors"] and b["floors"] > 0:
            ridge = eaves = b["floors"] * FLOOR + 0.6
            src = "floors"
        elif ridge is not None:
            src = "scan"
        else:
            ridge = eaves = 3.0 if p.area < 60 else 4.5
            src = "guess"
        source[src] += 1
        c = p.centroid
        s = line.project(c)
        base = float(np.median(ground))
        simple = p.simplify(0.15)
        e = {"id": b["id"], "at_m": round(s), "off_m": round(line.distance(p), 1), "area": round(p.area), "from": src,
             "ground": [round(float(low), 2), round(float(high), 2)], "eaves": round(base + eaves, 2), "top": round(base + ridge, 2),
             "outline": np.round(np.column_stack([np.array(simple.exterior.coords)[:-1, 0] - ox, oy - np.array(simple.exterior.coords)[:-1, 1]]), 2).ravel().tolist()}
        if len(simple.interiors):
            e["holes"] = [np.round(np.column_stack([np.array(h.coords)[:-1, 0] - ox, oy - np.array(h.coords)[:-1, 1]]), 2).ravel().tolist() for h in simple.interiors]
        for k in ("floors", "year", "kind", "name"):
            if b.get(k):
                e[k] = b[k]
        if flags:
            e["flags"] = flags
        hit = p.intersection(ribbon).area
        if hit > 1.0:
            in_road.append((e["at_m"], round(hit), b["id"], b.get("kind"), b.get("name"), b.get("year"), src))
        out.append(e)
    out.sort(key=lambda e: e["at_m"])
    with open(os.path.join(OUT, "buildings.json"), "w", encoding="utf-8") as f:
        f.write('{"buildings": [\n' + ",\n".join(json.dumps(e, ensure_ascii=False, separators=(",", ":")) for e in out) + "\n]}\n")
    hs = np.array([e["top"] - np.mean(e["ground"]) for e in out])
    print(f"  {len(out)} buildings, height from: {dict(source)}")
    print(f"  heights: median {np.median(hs):.1f} m, 95 % under {np.percentile(hs, 95):.1f}, tallest {hs.max():.0f} m")
    pr = np.array(pairs)
    diff = pr[:, 0] - pr[:, 1]
    print(f"  scan against register where both have one ({len(pr)}): median difference {np.median(diff):+.2f} m, half within {np.percentile(np.abs(diff), 50):.1f} m, 90 % within {np.percentile(np.abs(diff), 90):.1f} m")
    close = [e for e in out if e["off_m"] < 60]
    print(f"  {len(close)} within 60 m of the road, height from {dict(collections.Counter(e['from'] for e in close))}; {sum('flags' in e for e in out)} with two heights under one outline ({sum('flags' in e for e in close)} within 60 m)")
    print(f"  tallest: {[(e['at_m'], round(h), e.get('floors'), e['from'], e.get('name')) for h, e in sorted(zip(hs, out), key=lambda q: -q[0])[:8]]}")
    print(f"  outlines reaching into the road: {len(in_road)}")
    for v in sorted(in_road):
        print("    ", v)


if __name__ == "__main__":
    main()
