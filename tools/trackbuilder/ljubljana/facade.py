"""What stands out of a wall: balconies, sills, cornices, gutters, doors' roofs, shop signs. Windows, recesses and
loggias are drawn into the wall by the shader (shaders/city.gdshaderinc), from the same bays and storeys as here."""
from looks import *

PAINT, METAL, GLASS, CONCRETE, BARS, SIGN, DARK_GLASS, CLOTH, GREENERY, TILE, LAMP = range(11)
WORDS = 24              # pictures of signs, see build_facades.py
RAIL = 1.0
OUT_BY = 1.2            # metres a balcony stands out


def dress(city, o, b, p, x, k, row, h, g, n, pat, first, ground, steps, base, near, street, r):
    a, t, nrm = x["a"] + x["t"] * x["from"], x["t"], x["n"]
    L = x["to"] - x["from"]
    bits = [(s0 - x["from"], s1 - x["from"], z0, z1) for s0, s1, z0, z1, _ in x["bits"]]
    off = b["off"]

    def top(s):
        for s0, s1, z0, z1 in bits:
            if s <= s1 + 1e-6:
                return z0 + (z1 - z0) * min(max((s - s0) / max(s1 - s0, 1e-6), 0), 1)
        return bits[-1][3]

    def put(large, s, out, y, size, colour, what=PAINT, light=0.0, picture=0.0, lean=None, seed=None):
        q = a + t * s + nrm * out
        city.put(o, large, q[0], q[1], base + y, size, t, colour, what, r.random() if seed is None else seed, light, picture, lean)

    level = max(max(z0, z1) for _, _, z0, z1 in bits) - min(min(z0, z1) for _, _, z0, z1 in bits) < 0.3
    peak = max(max(z0, z1) for _, _, z0, z1 in bits)
    low = b["low"] if x["over"] is None else x["over"]
    m = k["margin"]
    pitch = (L - 2 * m) / n if n else 0
    kind = k["class"]
    if n and off < 460:
        cells = [(pat >> (2 * (i % 8))) & 3 for i in range(n)]
        # The storeys above each stretch's ground floor: more of them where the ground falls away.
        storeys = []
        for w in steps:
            y = w["shift"] + w["low"]
            storeys.append([y + i * h for i in range(40) if y + i * h + 2.2 <= peak and (first < 2 or y + i * h >= g + (first - 1) * h - 0.1)])
        style = k["balcony"]
        rail = {"solid": (PAINT, 0.10, k["second"] if k["bands"] in (1, 2) else k["wall"] * 0.95), "panel": (METAL, 0.05, k["second"]), "bars": (BARS, 0.05, FRAME_DARK), "wood": (BARS, 0.06, FRAME_BROWN),
                "glass": (GLASS, 0.03, lin(150, 170, 172)), "slab": (BARS, 0.05, FRAME_METAL)}[style]
        rh = RAIL
        if pitch > 1.6 and kind not in ("office", "hall", "church", "garage", "shed"):
            i = 0
            while i < n:
                j = i
                here = max(q for q, w in enumerate(steps) if w["i0"] <= i)
                floors, last = storeys[here], steps[here]["i0"] + steps[here]["n"]
                if cells[i] == BALCONY:
                    while j + 1 < last and cells[j + 1] == BALCONY and j + 1 - i < 8:
                        j += 1
                    s0, s1 = m + i * pitch + 0.15, m + (j + 1) * pitch - 0.15
                    out = OUT_BY if kind != "town" else 0.8
                    for y in floors:
                        if y + 2.35 > min(top(s0), top(s1)):
                            continue
                        w, c = s1 - s0, (s0 + s1) / 2
                        put(True, c, out / 2, y - 0.06, (w, out, 0.17), k["wall"] * 0.85, CONCRETE)
                        put(True, c, out - rail[1] / 2 - 0.02, y + 0.06 + rh / 2, (w, rail[1], rh), rail[2], rail[0])
                        for s in (s0 + rail[1] / 2, s1 - rail[1] / 2):
                            put(True, s, out / 2, y + 0.06 + rh / 2, (rail[1], out - 0.06, rh), rail[2], rail[0])
                        if near and rail[0] in (BARS, GLASS):
                            put(False, c, out - 0.05, y + 0.06 + rh + 0.02, (w, 0.07, 0.05), rail[2] * 0.8 if rail[0] == BARS else FRAME_METAL, METAL)
                        for z in range(i + 2, j + 1, 2):       # walls between two flats' balconies
                            put(True, m + z * pitch, out / 2 - 0.05, y + 1.25, (0.09, out - 0.15, 2.4), k["wall"] * 0.95)
                        if near and r.random() < 0.35:
                            put(False, s0 + r.uniform(0.2, 0.8) * w, out + 0.10, y + 0.95, (min(w * 0.4, 1.4), 0.22, 0.30), lin(70, 96, 48) * r.uniform(0.7, 1.4), GREENERY)
                elif cells[i] == LOGGIA:
                    w, c = pitch - 0.30, m + (i + 0.5) * pitch
                    for y in floors:
                        if y + 2.35 > min(top(c - w / 2), top(c + w / 2)):
                            continue
                        put(True, c, 0.0, y + 0.05 + rh / 2, (w - 0.02, max(rail[1], 0.06), rh - 0.02), rail[2], rail[0])
                        if near and r.random() < 0.3:
                            put(False, c + r.uniform(-0.25, 0.25) * w, 0.14, y + 0.95, (min(w * 0.45, 1.5), 0.22, 0.28), lin(70, 96, 48) * r.uniform(0.7, 1.4), GREENERY)
                i = j + 1
        ww, wh, sill = k["win"][0], min(k["win"][1], h - 0.35), 0
        sill = min(k["sill"], h - 0.35 - wh + 0.12)
        if near and ww < pitch and kind in ("house", "town", "early", "block", "modern", "office"):
            for w, fl, y in [(w, 0, w["shift"]) for w in steps if x["over"] is None and ground == AS_ABOVE and first == 0] + [(w, 1, y) for w, floors in zip(steps, storeys) for y in floors]:
                rise = sill + (w["low"] - h) * 0.8 if fl == 0 else sill
                for i in range(w["i0"], w["i0"] + w["n"]):
                    if cells[i] not in (WINDOW,) and fl or (fl == 0 and i == w["i0"] + w["door"]):
                        continue
                    s = m + (i + 0.5) * pitch
                    if y + rise + wh + 0.15 > min(top(s - ww / 2), top(s + ww / 2)):
                        continue
                    if k["sills"]:
                        put(False, s, 0.05, y + rise - 0.03, (ww + 0.18, 0.14, 0.06), GREY if kind != "town" else k["wall"] * 1.05, CONCRETE)
                    if kind == "town":
                        put(False, s, 0.06, y + rise + wh + 0.22, (ww + 0.36, 0.20, 0.10), k["wall"] * 1.08)
                        put(False, s, 0.02, y + rise + wh + 0.09, (ww + 0.26, 0.08, 0.17), k["wall"] * 1.05)
                    elif kind in ("block", "early", "modern") and r.random() < 0.05:
                        put(False, s + ww * 0.3, 0.20, y + rise - 0.42, (0.80, 0.30, 0.56), FRAME_WHITE * 0.9, METAL)       # cooling
    if kind == "town" and level and L > 2.5:
        c = k["cornice"]
        put(off < 260, L / 2, c / 2, peak - 0.16, (L + c * 1.6, c, 0.24), k["wall"] * 1.06, CONCRETE)
        if near:
            put(False, L / 2, c * 0.28, peak - 0.40, (L + c * 0.8, c * 0.56, 0.26), k["wall"] * 1.03)
            if x["over"] is None:
                put(False, L / 2, 0.07, g - 0.22, (L + 0.16, 0.14, 0.20), k["wall"] * 1.05)
    elif k["cornice"] and level and L > 2.5 and off < 260:
        c = k["cornice"]
        put(True, L / 2, c / 2, peak - 0.10, (L + c * 1.8, c, 0.20), k["wall"] * 0.95, CONCRETE)
    if p["kind"] == "pitched" and level and near and L > 2 and kind in ("house", "town", "early", "block", "garage", "shed"):
        reach = {"house": 0.55, "shed": 0.3, "garage": 0.25, "town": 0.45, "early": 0.5, "block": 0.35}[kind]
        mid = a + t * L / 2
        f = min(p["faces"], key=lambda f: ((np.array(f[0].centroid.coords[0]) - mid) ** 2).sum() if len(p["faces"]) < 3 else f[0].distance(point(mid)))
        fall = -(f[1] * nrm[0] + f[2] * nrm[1])
        if fall > 0.05:
            y = peak - fall * reach + 0.02
            put(False, L / 2, reach + 0.05, y, (L + 0.3, 0.13, 0.12), [FRAME_BROWN * 0.8, FRAME_METAL * 0.7, FRAME_DARK][int(b["look"]["seed"] * 2.99)], METAL)
            if x["over"] is None and L > 5:
                put(False, 0.25, 0.06, (peak + low) / 2, (0.09, 0.09, peak - low), FRAME_METAL * 0.7, METAL)
    for w in steps:
        if w["door"] > 62 or not near or not n:
            continue
        s, y = m + (w["i0"] + w["door"] + 0.5) * pitch, w["shift"]
        if kind in ("block", "early", "modern", "office"):
            put(off < 60, s, 0.65, y + 2.72, (min(pitch, 3.0) - 0.1, 1.3, 0.15), k["wall"] * 0.8 if kind != "modern" else FRAME_DARK, CONCRETE)
            put(False, s, 0.6, y + 0.02, (2.0, 1.2, 0.22), GREY * 0.7, CONCRETE)
            put(False, s, 0.5, y + 2.60, (0.30, 0.30, 0.10), lin(255, 226, 180), LAMP, light=1.0)
        else:
            put(False, s, 0.45, y + 2.62, (1.7, 0.9, 0.10), k["roof"] if "roof" in k else GREY, METAL)
            put(False, s, 0.4, y, (1.5, 0.8, 0.25), GREY * 0.7, CONCRETE)
    if ground == SHOP and n and near and b["own"].get("signs", True):
        for w in steps:
            i, end = w["i0"], w["i0"] + w["n"]
            if w["low"] >= 4.4 and end > i:                        # where the street lies lower: no window is two storeys tall
                y0, y1 = w["shift"] + 3.36, w["shift"] + w["low"] + 0.02
                put(True, m + (i + end) / 2 * pitch, 0.03, (y0 + y1) / 2, ((end - i) * pitch - 0.02, 0.10, y1 - y0), k["wall"] * 0.97, seed=0.5)
            while i < end:
                if i == w["i0"] + w["door"]:                       # the roof over the door is there
                    i += 1
                    continue
                j = min(i + (int(r.integers(2, 5)) if pitch < 3.6 else int(r.integers(1, 3))), end)
                if w["door"] < 63 and i < w["i0"] + w["door"] < j:
                    j = w["i0"] + w["door"]
                s0, s1 = m + i * pitch + 0.1, m + j * pitch - 0.1
                colour = [lin(196, 40, 36), lin(30, 78, 140), lin(28, 110, 70), lin(232, 230, 224), lin(60, 60, 62), lin(214, 150, 40), lin(120, 40, 80), lin(40, 120, 130)][int(r.integers(8))]
                lit = 1.0 if r.random() < 0.7 else 0.0
                y = w["shift"] + (w["low"] if w["low"] < 4.4 else 3.9)
                put(True, (s0 + s1) / 2, 0.09, y - 0.52, (min(s1 - s0, 6.0), 0.14, 0.62), colour, SIGN, lit, word(city, b, a + t * (s0 + s1) / 2))
                if r.random() < 0.18:
                    put(False, (s0 + s1) / 2, 0.62, y - 1.05, (s1 - s0 - 0.2, 1.3, 0.05), colour * 0.8, CLOTH, lean=-0.35)
                i = j
    if kind == "hall" and x["over"] is None and L > 9 and near and not b["own"].get("blank"):
        lie = x.get("lie", lambda s: low)
        gates = int(min(L / 14, 4)) if r.random() < 0.6 else 0
        for i in range(gates):
            s = L * (i + 0.5) / gates
            y = lie(s)
            wide, tall = r.uniform(3.2, 4.2), min(4.2, peak - y - 0.6)
            if tall < 2.2:
                continue
            put(True, s, 0.03, y + tall / 2 + 0.05, (wide, 0.10, tall), [FRAME_METAL, FRAME_WHITE * 0.8, k["second"], lin(60, 90, 130)][int(r.integers(4))], METAL, picture=1.0)
        y = lie(L / 2)
        if street and gates == 0 and b["works"] and peak - y > 4:
            wide = min(L * 0.4, 12.0)
            put(True, L / 2, 0.06, y + 1.6, (wide, 0.16, 3.0), lin(60, 74, 82), DARK_GLASS, light=0.8)
            put(True, L / 2, 0.8, y + 3.25, (wide + 0.8, 1.9, 0.22), k["second"], METAL)
            put(True, L / 2, 0.12, y + min(4.1, peak - y - 0.5), (min(wide * 0.7, 6), 0.16, 0.8), k["second"], SIGN, 1.0, word(city, b, a + t * L / 2))


ORDER = dice("words").permutation(WORDS)


def word(city, b, at):
    """Which sign hangs at a place: one after the other along the road, so that none comes back within sight."""
    b["word"] = max(int(city.line.project(point(at)) / 6.0) + (12 if b["id"][-1] in "13579" else 0), b.get("word", -1) + 1)
    return float(ORDER[b["word"] % WORDS])


def point(q):
    from shapely.geometry import Point
    return Point(q)
