"""The signs on Ljubljana's houses: which real shop, bar, bank or school hangs its name on which wall.

The names, colours and places come from places.json: data_raw/ljubljana/places/places.json where that is there, else the
copy beside this file, which every build renews. A list of
  {"at", "off": metres along and beside the road, "e", "n": place on the map, "address", "name", "sign": what the sign says,
   "second": a smaller line, "kind", "back", "ink": colours 0..255, "where": front, roof, tower (on a post of its own, hangs on no wall) or none, "floor": ground, upper or whole}
"places" in city.json changes one of them by hand, by its map id, its name, or name@metre where two have the same name: {"skip": true} where the sign is part of
a front made by hand, or other values for any of the above.

assign() is called before the walls are built and finds the wall for each: of the house the place is in, the face that
looks at the road and is near the place's own point. The wall gets its shop windows there. place() hangs the signs once
the walls are known, pack() draws them all into one picture, signs.png in the track's folder."""
from looks import *
import collections, json
import shapely
from shapely.geometry import LineString, Point, Polygon
from shapely.strtree import STRtree
import sign_art

NO_SHOP = {"billboard", "building", "brewery", "bus_station", "car_parts", "car_repair", "car_wash", "embassy", "hostel", "hotel", "guest_house", "petrol", "vehicle_inspection", "driving_school", "parking", "furniture_tower"}
BIG = {"supermarket": 1.15, "diy": 1.6, "electronics": 1.3, "mall": 1.4, "hotel": 1.0, "cinema": 1.0, "drugstore": 1.1, "theatre": 0.9, "sports_centre": 0.9}
QUIET = {"office", "school", "kindergarten", "library", "clinic", "dentist", "museum", "community_centre", "place_of_worship", "stock_exchange", "music_school", "dancing_school", "arts_centre", "townhall", "government", "university", "college", "embassy", "doctors", "hospital", "childcare", "social_centre", "physiotherapist"}
SERIF = {"restaurant", "hotel", "theatre", "casino", "gallery", "museum", "wine", "bakery"}
SLANT = {"bar", "cafe", "nightclub", "ice_cream", "florist"}
REACH = 14.0            # metres a place's point may lie outside its house
ACROSS = 4096           # dots of the picture from side to side


def listed(settings):
    """The places as last found, with what is said by hand."""
    here = os.path.join(HERE, "places.json")
    there = os.path.join(RAW, "places", "places.json")
    path = there if os.path.exists(there) else here
    with open(path, encoding="utf-8") as f:
        text = f.read()
    found = json.loads(text)
    if path == there:
        with open(here, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
    by_hand = settings.get("places", {})
    met = set()
    found = [p for p in found if p["sure"] > 0.5 or p["where"] == "none"]        # better no name than a wrong one
    for p in found:
        if p["sure"] < 0.8:
            p["second"] = None
        for key in (p.get("osm"), "%s@%d" % (p["name"], p["at"]), p["name"]):
            if key in by_hand:
                p.update(by_hand[key])
                met.add(key)
                break
    for key in set(by_hand) - met:
        print(f"  signs: '{key}' in city.json is in no place of the list")
    return found


def faces(b):
    """The outer walls of a house, longest straight pieces: [(start, way, out of it, length)]."""
    out = []
    for q in shapely.get_parts(b["local"].buffer(0.15, join_style="mitre").buffer(-0.15, join_style="mitre")):
        c = np.array(shapely.geometry.polygon.orient(q.simplify(0.25)).exterior.coords)
        for a, d in zip(c[:-1], c[1:]):
            L = float(np.hypot(*(d - a)))
            if L > 1.2:
                t = (d - a) / L
                out.append((a, t, np.array([t[1], -t[0]]), L))
    return out


def assign(made, places, line, origin):
    """Finds the wall for every sign. Adds to each house "fronts_at": [(point on the wall, out of it, half the width of its windows)]."""
    tree = STRtree([b["local"] for b in made])
    petrol = [p for p in places if p["kind"] == "petrol" and not p.get("skip")]
    for b in made:
        if b["look"]["class"] == "canopy" and b["area"] > 45:
            m = b["local"].centroid
            near = [(np.hypot(m.x + origin[0] - p["e"], m.y + origin[1] - p["n"]), p["sign"], p) for p in petrol]
            d, name, p = min(near, key=lambda x: x[0], default=(99, None, None))
            if d < 38:
                b["brand"] = name
                p["roofed"] = p.get("roofed", 0) + 1
    walls = collections.defaultdict(list)
    houses = {b["id"]: b for b in made}
    for p in places:
        p["how"] = "no sign wanted" if p["where"] == "none" else "on a post of its own" if p["where"] == "tower" else "made by hand" if p.get("skip") else None
        if p["how"]:
            continue
        q = Point(p["e"] - origin[0], p["n"] - origin[1])
        near = [(b["local"].distance(q), b) for b in (made[i] for i in tree.query(q.buffer(REACH))) if b["look"]["class"] not in ("canopy", "tank") and b["area"] >= 6]
        if not near:
            p["how"] = "on the canopy" if p.get("roofed") else "no house there"
            continue
        far, b = min(near, key=lambda x: (x[0], -x[1]["area"]))
        if far > REACH:
            p["how"] = "on the canopy" if p.get("roofed") else "no house there"
            continue
        best = None
        for a, t, n, L in faces(b):
            s = float(np.clip((np.array(q.coords[0]) - a) @ t, min(1.5, L / 2), L - min(1.5, L / 2)))
            m = a + t * s
            at = line.project(Point(m))
            blocked = [j for j in tree.query(LineString([m + n * 0.4, m + n * 2.0]), predicate="intersects") if made[j] is not b and made[j]["look"]["class"] != "canopy"]
            if blocked:
                continue
            sees = -1.0
            for ahead in (-70, -40, -15, 0, 15, 40, 70):
                r = np.array(line.interpolate(at + ahead).coords[0])
                v = r - m
                cos = float(v @ n / max(np.hypot(*v), 0.1))
                if cos > 0.12:
                    ray = LineString([m + n * 0.4, r])
                    if not any(made[j] is not b and made[j]["height"] > 4.5 for j in tree.query(ray, predicate="intersects")):
                        cos += 0.6
                sees = max(sees, cos)
            score = float(np.hypot(*(np.array(q.coords[0]) - m))) * 0.8 + 14.0 * (1.6 - sees) + (7.0 if L < 2.6 else 0.0)
            score += 3.0 * max(min(size(p, 99.0)[0], 7.0) * 0.75 - L, 0.0)            # rather a wall with room for it
            if best is None or score < best[0]:
                best = (score, m, n, L, s, sees)
        if best is None:
            p["how"] = "no free wall"
            continue
        _, m, n, L, s, sees = best
        t = np.array([-n[1], n[0]])
        p.update(house=b["id"], out=n, seen=round(sees, 2), wall=(m - t * s, t, L), s=s)
        walls[b["id"], round(float((m - t * s)[0]), 1), round(float((m - t * s)[1]), 1)].append(p)
    # Many places are known by their house number alone and share one point: they are spread along the front, and what has no room is left out.
    for some in walls.values():
        start, t, L = some[0]["wall"]
        rows = collections.defaultdict(list)
        for p in some:
            rows[row_of(p)].append(p)
        for row, those in rows.items():
            for p in those:
                p["wide"] = size(p, L)[0]
            those.sort(key=lambda p: (-p["sure"], p["off"]))
            fits, used = [], 0.0
            for p in those:
                if used + p["wide"] * 0.8 + 0.4 > L and fits:
                    p["how"] = "no room on the wall"
                else:
                    fits.append(p)
                    used += p["wide"] * 0.8 + 0.4
            fits.sort(key=lambda p: (p["s"], p["name"]))
            i = 0
            while i < len(fits):                      # those at one point side by side, a shop front each
                j = i
                while j + 1 < len(fits) and fits[j + 1]["s"] - fits[i]["s"] < 0.5:
                    j += 1
                if j > i:
                    step = min(max(L / (j - i + 1), 0.1), 9.0)
                    mid = float(np.clip(fits[i]["s"], step * (j - i) / 2 + step / 2, max(L - step * (j - i) / 2 - step / 2, 0.1)))
                    for k in range(i, j + 1):
                        fits[k]["s"] = mid + (k - (i + j) / 2) * step
                i = j + 1
            for p in fits:
                p["s"] = float(np.clip(p["s"], min(p["wide"] / 2, L / 2), max(L - p["wide"] / 2, L / 2)))
                p["m"] = start + t * p["s"]
                shop = p["kind"] not in QUIET | NO_SHOP and p.get("floor", "ground") == "ground" and p["where"] == "front"
                houses[p["house"]].setdefault("fronts_at", []).append((p["m"], p["out"], min(p["wide"] / 2 + 0.4, 6.0) if shop else 0.0))


def row_of(p):
    """At which height a sign hangs: under the roof, over the first floor's windows or over the shop."""
    return "top" if p["where"] == "roof" or p["kind"] == "hotel" else "upper" if p.get("floor") == "upper" else "shop"


def size(p, room):
    """Width and height of a sign, and how it is written: lines, letters."""
    name, kind = p["sign"], p["kind"]
    face = "serif" if kind in SERIF else "slant" if kind in SLANT and dice(name, "face").random() < 0.6 else "sans"
    h = BIG.get(kind, 0.66)
    logo = {"HOFER": (2.0, 2.2), "dm": (2.1, 1.7), "LiDL": (2.4, 2.4)}.get(name)
    if logo:
        return (*logo, 1, face)
    most = min(max(room - 0.4, 1.0), 12.0 if h > 1 else 7.0)
    extra = 1.5 if name in ("LEKARNA", "POŠTA", "Mercator", "McDonald's") else 0.75
    w = sign_art.wide(name, face) * h * 0.46 + h * extra
    lines = 1
    if w * 0.8 > most or len(name) > 24 and " " in name:
        lines, h = 2, h * 1.45
        w = max(sign_art.wide(x, face) for x in sign_art.two(name)) * h * 0.29 + h * 0.6
    if p.get("second"):
        h *= 1.2
    return float(np.clip(w, 1.3, most)), h, lines, face


def picture(p, w, h, lines, face):
    """What is drawn for a place."""
    name, second, back, ink = p["sign"], p.get("second"), list(p["back"]), list(p["ink"])
    if name == "HOFER":
        return ["hofer"]
    if name == "dm":
        return ["dm"]
    if name == "LiDL":
        return ["lidl"]
    if name == "Mercator":
        return ["mercator"]
    if name == "McDonald's":
        return ["arches"]
    if p["kind"] == "pharmacy" and lines == 1:
        return ["pharmacy", name, second, back, ink]
    if p["kind"] == "post_office" and lines == 1:
        return ["post", name, second, back, ink]
    return ["label", name, second, back, ink, face, int(dice(name, "way").integers(4)), lines]


def hang(city, o, pic, q, y, u, w, h, deep=0.14, light=1.0, cut=0.0, out=0.0, part=None):
    """Notes a sign: pic: what is drawn; q: its middle on the ground, at the wall; y: height of its middle; u: along the wall."""
    u = np.asarray(u, float)
    n = np.array([u[1], -u[0]])
    m = np.asarray(q, float) + n * (out + deep / 2)
    o.signs.append({"pic": pic, "at": (float(m[0]), float(m[1]), float(y)), "u": (float(u[0]), float(u[1])), "size": (float(w), float(h), float(deep)), "light": float(light), "cut": float(cut), "part": part})


def place(city, made, places, runs):
    """Hangs every sign on its wall. runs: the stretches of wall with signs, as build_city.walls() made them."""
    houses = {b["id"]: b for b in made}
    of = collections.defaultdict(list)
    for r in runs:
        of[r["id"]].append(r)
    walls = collections.defaultdict(list)
    for p in places:
        if p["how"]:
            continue
        best = None
        for k, r in enumerate(of[p["house"]]):
            v = p["m"] - r["start"]
            s, d = float(v @ r["t"]), abs(float(v @ r["n"]))
            if r["n"] @ p["out"] > 0.85 and d < 2.0:
                miss = max(-s, s - r["L"], 0.0) + d + (3.0 if r["L"] < 2.0 else 0.0)
                if best is None or miss < best[0]:
                    best = (miss, k, float(np.clip(s, 0, r["L"])))
        if best is None:
            p["how"] = "its wall stands behind another"
            continue
        walls[p["house"], best[1]].append((best[2], p))
    for (house, k), some in walls.items():
        r, b = of[house][k], houses[house]
        o = city.chunk(*b["local"].centroid.coords[0])
        some.sort(key=lambda x: x[0])
        rows = {}
        for s, p in some:
            rows.setdefault(row_of(p) if r["peak"] > 9 or p["where"] == "roof" else "shop", []).append((s, p))
        for row, those in rows.items():
            room = r["L"] - 0.3
            sizes = [list(size(p, min(room, max(room / len(those) * 1.4, 3.0)))) for _, p in those]
            total = sum(z[0] for z in sizes) + 0.25 * (len(those) - 1)
            k_ = min(1.0, room / total)
            for z in sizes:
                z[0] *= k_
            mid = [float(np.clip(s, z[0] / 2 + 0.15, r["L"] - z[0] / 2 - 0.15)) for (s, _), z in zip(those, sizes)]
            for _ in range(60):                                     # side by side, not on top of each other
                for i in range(len(mid) - 1):
                    lap = (sizes[i][0] + sizes[i + 1][0]) / 2 + 0.2 * k_ - (mid[i + 1] - mid[i])
                    if lap > 0:
                        mid[i] -= lap / 2
                        mid[i + 1] += lap / 2
                mid = [float(np.clip(m, z[0] / 2 + 0.05, r["L"] - z[0] / 2 - 0.05)) for m, z in zip(mid, sizes)]
            for s, z, (_, p) in zip(mid, sizes, those):
                w, h, lines, face = z
                if w < size(p, 99.0)[0] * 0.5 and w < 2.2:             # too narrow to be read
                    p["how"] = "no room on the wall"
                    continue
                step = next((x for x in r["steps"] if x["u0"] - 0.01 <= s <= x["u1"] + 0.01), r["steps"][0])
                street = step["shift"]
                low = step["low"] if step["low"] < 4.4 else 3.9
                if row == "top":
                    y = r["base"] + r["peak"] - h / 2 - 0.35
                    if p["where"] == "roof":
                        y = r["base"] + r["peak"] + h / 2 + 0.25
                elif r["class"] in ("hall", "garage", "shed", "church") or not r["bays"]:
                    y = r["base"] + street + min(max(3.35, 2.75 + h / 2), r["peak"] - street - h / 2 - 0.15)
                else:
                    y = r["base"] + street + low - 0.52
                    if h > 0.7:                                      # a tall sign grows upwards, and less than up to the next windows
                        y += min((h - 0.62) / 2, 0.22 + max(low - 3.2, 0.0))
                    if row == "upper":
                        y += 0.72
                    y = min(y, r["base"] + r["peak"] - h / 2 - 0.1)
                q = r["start"] + r["t"] * s
                quiet = p["kind"] in QUIET
                hang(city, o, picture(p, w, h, lines, face), q, y, r["t"], w, h, 0.20 if quiet else 0.32, 0.35 if quiet else 1.0)
                p["how"] = "hangs"
                p["put"] = (float(q[0]), float(q[1]), float(y), float(r["n"][0]), float(r["n"][1]), float(w))
                if r["class"] in ("hall", "shed", "garage") and p["kind"] not in QUIET | NO_SHOP and p["where"] == "front" and row == "shop" and not p.get("bare") and r["L"] > 3:      # its glazed front
                    from build_city import DARK_GLASS, METAL
                    wide_ = min(max(w * 1.15, 4.0), r["L"] - 0.6)
                    m = np.clip(s, wide_ / 2 + 0.2, r["L"] - wide_ / 2 - 0.2)
                    g = r["start"] + r["t"] * m + r["n"] * 0.05
                    tall = min(y - h / 2 - r["base"] - street - 0.15, 2.7)
                    if tall > 1.7:
                        city.put(o, True, g[0], g[1], r["base"] + street + tall / 2 + 0.05, (wide_, 0.14, tall), r["t"], lin(60, 74, 82), DARK_GLASS, 0.4, 0.8)


def pack(city, folder):
    """Draws every picture once, lays them out in one, and turns the notes into rows for the game: matrix (12), where in
    the picture (x, y, wide, high in shares), then: letters cut out, a number of its own, light at night, 0."""
    need = {}
    for o in city.chunks.values():
        for s in o.signs:
            key = json.dumps([s["pic"], round(s["size"][0] if not s["part"] else s["size"][0] / (s["part"][1] - s["part"][0]), 2), round(s["size"][1], 2)], ensure_ascii=False)
            s["key"] = key
            d = city.line.distance(Point(s["at"][:2]))
            need[key] = max(need.get(key, 0), 88 if d < 45 else 64 if d < 90 else 40)
    drawn = {}
    for key, ppm in need.items():
        pic, w, h = json.loads(key)
        ppm = min(ppm, (ACROSS - 8) / w, 1000 / max(h, 1) if h > 3 else ppm)
        drawn[key] = sign_art.draw(pic, w, h, ppm)
    x = y = tall = 0
    spot = {}
    for key in sorted(drawn, key=lambda k: (-drawn[k].height, k)):
        im = drawn[key]
        if x + im.width + 8 > ACROSS:
            x, y, tall = 0, y + tall, 0
        spot[key] = (x + 4, y + 4)
        x += im.width + 8
        tall = max(tall, im.height + 8)
    high = -(-(y + tall) // 256) * 256 or 256
    sheet = np.zeros((high, ACROSS, 4), np.uint8)
    for key, (x, y) in spot.items():
        a = np.pad(np.asarray(drawn[key]), ((4, 4), (4, 4), (0, 0)), mode="edge")           # its own rim round it, for the smaller copies
        sheet[y - 4:y - 4 + a.shape[0], x - 4:x - 4 + a.shape[1]] = a
    Image = sign_art.Image
    Image.fromarray(sheet, "RGBA").save(os.path.join(folder, "signs.png"), optimize=True)
    rows = 0
    for o in city.chunks.values():
        out = []
        for s in o.signs:
            (px, py), im = spot[s["key"]], drawn[s["key"]]
            u, (w, h, deep), (e, n, up) = np.array(s["u"]), s["size"], s["at"]
            a, b = s["part"] or (0.0, 1.0)
            out.append([u[0] * w, 0, u[1] * deep, e, 0, h, 0, up, -u[1] * w, 0, u[0] * deep, -n,
                        (px + a * im.width) / ACROSS, py / high, (b - a) * im.width / ACROSS, im.height / high, s["cut"], (e * 0.37) % 1.0, s["light"], 0.0])
        o.sign_rows = out
        rows += len(out)
    print(f"  signs: {rows} on the walls, {len(drawn)} pictures in {ACROSS} x {high} dots")


def report(places, origin, folder):
    """What became of every place, for looking them up: signs_put.json in the draft's folder."""
    out = []
    for p in places:
        r = {k: p.get(k) for k in ("at", "off", "address", "name", "sign", "kind", "where", "floor", "how", "house", "seen")}
        if "put" in p:
            r["put"] = [round(v, 2) for v in p["put"]]
        out.append(r)
    with open(os.path.join(folder, "signs_put.json"), "w", encoding="utf-8") as f:
        f.write("[\n" + ",\n".join(json.dumps(r, ensure_ascii=False) for r in out) + "\n]\n")
    print("  places:", dict(collections.Counter(p["how"] for p in places)))
