"""What a building looks like: its kind and age, and from them storeys, windows, balconies and colours.

Nothing here is measured but the roof's colour (from the aerial photo) and what the register and the map say. The rest
are rules for how houses of a kind and age look in Ljubljana, with a number of its own for every building, so that
neighbours differ and the same building always looks the same."""
from common import *
import hashlib
import numpy as np

# Kinds of opening in a bay, two bits each, a pattern of eight bays that comes back.
WINDOW, BALCONY, LOGGIA, SMALL = 0, 1, 2, 3
# What the walls are made of.
PLASTER, BRICK, PANELS, SHEET, CURTAIN, WOOD = 0, 1, 2, 3, 4, 5
# The ground floor.
AS_ABOVE, SHOP, BLANK, GARAGES, ARCADE = 0, 1, 2, 3, 4
# Roof covers.
TILES, FELT, SEAMED, GRAVEL, PLANTED = 0, 1, 2, 3, 4


def lin(*c):
    """A colour as it looks on a screen (0 to 1, or 0 to 255) to the share of light it throws back."""
    c = np.array(c, float)
    if c.max() > 1.0:
        c = c / 255.0
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def dice(*what):
    return np.random.default_rng(int.from_bytes(hashlib.sha256("|".join(map(str, what)).encode()).digest()[:8], "little"))


CREAM, YELLOW, OCHRE, WHITE, GREY, PINK, GREEN, BLUE, BROWN, DARK = (lin(*c) for c in (
    (226, 214, 186), (228, 208, 152), (204, 166, 108), (226, 225, 219), (184, 184, 180), (218, 184, 164), (190, 200, 172), (176, 190, 200), (150, 122, 98), (84, 84, 86)))
# Seen on street photos of the drive: old fronts are cream, ochre, orange, pink or olive far more often than white.
SALMON, APRICOT, SAND, OLIVE, SKY, TERRA = (lin(*c) for c in ((222, 160, 132), (226, 174, 116), (206, 188, 152), (154, 158, 100), (152, 188, 208), (172, 98, 70)))
WALLS = {
    "house": [(CREAM, 3), (YELLOW, 3), (SAND, 2), (OCHRE, 1.8), (WHITE, 2.2), (SALMON, 1.2), (PINK, 0.9), (GREEN, 0.9), (GREY, 0.9), (APRICOT, 0.8), (SKY, 0.4), (TERRA, 0.4), (OLIVE, 0.4)],
    "town": [(CREAM, 3), (YELLOW, 2.6), (OCHRE, 2.6), (SAND, 2), (SALMON, 1.5), (PINK, 1.3), (APRICOT, 1.3), (GREEN, 0.9), (GREY, 0.9), (OLIVE, 0.6), (TERRA, 0.6), (SKY, 0.5), (WHITE, 0.4)],
    "early": [(CREAM, 3), (SAND, 2.4), (YELLOW, 2.4), (OCHRE, 1.5), (SALMON, 1.5), (GREY, 1.3), (PINK, 1), (GREEN, 0.9), (APRICOT, 0.8), (WHITE, 0.7), (BROWN, 0.5), (TERRA, 0.3)],
    "block": [(CREAM, 3), (WHITE, 2.2), (SAND, 2), (GREY, 1.7), (YELLOW, 1.5), (SALMON, 0.9), (APRICOT, 0.7), (GREEN, 0.5), (TERRA, 0.4), (BLUE, 0.3)],
    "modern": [(WHITE, 3.5), (GREY, 2), (CREAM, 1.5), (DARK, 1.2), (SAND, 1), (BROWN, 1), (TERRA, 0.6), (OCHRE, 0.4)],
    "office": [(GREY, 3), (WHITE, 1.6), (SAND, 1.2), (DARK, 1.2), (CREAM, 1.1), (BROWN, 1), (TERRA, 0.5)],
    "hall": [(GREY, 3.6), (WHITE, 2.6), (CREAM, 1.5), (SAND, 1.2), (BLUE, 0.8), (DARK, 0.7), (TERRA, 0.5), (GREEN, 0.4)],
    "shed": [(CREAM, 2), (GREY, 2.6), (SAND, 1.4), (WHITE, 1.2), (BROWN, 1.2), (YELLOW, 1)],
}
ACCENT = [lin(196, 106, 60), lin(214, 164, 70), lin(150, 74, 60), lin(120, 140, 116), lin(96, 116, 138), lin(130, 128, 124), lin(168, 150, 122)]
FRAME_WHITE, FRAME_BROWN, FRAME_DARK, FRAME_METAL = lin(222, 222, 218), lin(92, 62, 40), lin(52, 54, 57), lin(140, 143, 146)


BRIGHT = 0.70           # the game's sun is strong: white plaster at its real share of light would be a white patch


def pick(r, choices):
    w = np.array([c[1] for c in choices], float)
    return choices[int(r.choice(len(choices), p=w / w.sum()))][0].copy()


def pattern(*cells):
    cells = (list(cells) * 8)[:8]
    return sum(int(c) << (2 * i) for i, c in enumerate(cells))


def classify(b):
    """house, town, early, block, modern, office, hall, shed, garage, church or canopy, and the year it is taken for."""
    kind, area, floors, year = b["osm"], b["area"], b["floors"], b["year"]
    own = b["own"].get("class")
    top = max((p["wings"][0]["ridge"] for p in b["parts"]), default=b["height"])
    floors = floors or max(1, round(top / 3.1))
    if not year:
        year = 1970
    if own:
        return own, b["own"].get("year", year)
    if kind in ("roof", "carport"):
        return "canopy", year
    if kind in ("church", "chapel"):
        return "church", year
    p = b["poly"]
    if area > 60 and not b["flats"] and len(p.exterior.coords) > 10 and 12.566 * area / p.exterior.length ** 2 > 0.95:
        return "tank", year
    if (kind in (None, "garage", "garages") and area < 50 and top < 4.2) and (area < 13 or area > 32 or dice(b["id"], "garage").random() < 0.5):
        return "shed", year
    if kind in ("garage", "garages", "shed", "hayrack", "service") or (area < 50 and top < 4.2):
        return ("garage" if area < 400 else "hall"), year
    if b["flats"] == 0 and b["works"] == 0 and area < 130 and top < 5.5:
        return "shed", year
    if b["flats"] >= 5 or (b["flats"] >= 1 and floors >= 4):
        if year < 1935:
            return "town", year
        if year < 1964:
            return "early", year
        return ("block" if year < 1992 else "modern"), year
    if b["flats"] >= 1 and area < 500:
        return ("town" if year < 1935 and floors >= 3 else "house"), year
    if top < 9 and floors <= 2 and area > 350 or area > 2500 and floors <= 3:
        return "hall", year
    if floors >= 3 or top > 9:
        return ("town" if year < 1940 else "office"), year
    return ("house" if area < 300 else "hall"), year


def look(b):
    """The table row shared by a building's parts, before the storeys are fitted to each part's height."""
    kind, year = classify(b)
    r = dice(b["id"], "look")
    k = {"class": kind, "year": year, "seed": float(r.random()), "margin": 0.7, "pitch": 3.2, "floor": 2.9, "ground": 3.0, "win": (1.3, 1.4), "sill": 0.92, "deep": 0.16,
         "made": PLASTER, "panes": 2, "wall": pick(r, WALLS.get(kind, WALLS["house"])), "frame": FRAME_WHITE, "second": None, "bands": 0, "lit": 0.42, "warm": 0.85, "blinds": 0.5,
         "front": pattern(WINDOW), "back": pattern(WINDOW), "side": pattern(WINDOW), "balcony": "slab", "ground_kind": AS_ABOVE, "cornice": 0.0, "roof_cover": None, "sills": True}
    tone = r.uniform(0.88, 1.06)
    if kind == "house":
        k.update(pitch=r.uniform(2.9, 3.6), floor=2.75, ground=2.95, win=(r.uniform(1.0, 1.4), r.uniform(1.25, 1.4)), margin=0.9)
        k["frame"] = FRAME_BROWN if r.random() < (0.5 if year < 1990 else 0.2) else FRAME_WHITE
        k["front"] = [pattern(0, 1, 0), pattern(0, 0, 1), pattern(1, 0), pattern(0)][int(r.integers(4))]
        k["balcony"] = "wood" if r.random() < 0.45 else "bars"
        k["blinds"] = 0.6
    elif kind == "town":
        k.update(pitch=r.uniform(2.5, 3.1), floor=3.7, ground=4.2, win=(1.12, 2.0), sill=0.85, deep=0.24, cornice=0.55, margin=0.9, blinds=0.2)
        k["front"] = pattern(0) if r.random() < 0.6 else pattern(0, 0, 0, 1)
        k["balcony"] = "bars"
        k["second"], k["bands"] = k["wall"] * r.uniform(0.6, 0.85), 3
        k["frame"] = FRAME_WHITE if r.random() < 0.75 else FRAME_BROWN
    elif kind == "early":
        k.update(pitch=r.uniform(2.9, 3.4), floor=2.95, ground=3.2, win=(r.uniform(1.3, 1.7), 1.45), deep=0.2, cornice=0.25 if r.random() < 0.6 else 0.0)
        k["front"] = [pattern(0, 1, 0), pattern(0, 1, 1, 0), pattern(2, 0), pattern(0, 0, 1)][int(r.integers(4))]
        k["back"] = pattern(0, 0, 3) if r.random() < 0.7 else pattern(0)
        k["side"] = pattern(3) if r.random() < 0.5 else pattern(0)
        k["balcony"] = "solid" if r.random() < 0.4 else "bars"
        k["second"], k["bands"] = k["wall"] * 0.62, 3
    elif kind == "block":
        k.update(pitch=r.uniform(3.0, 3.6), floor=2.8, ground=3.0, win=(r.uniform(1.5, 2.1), 1.45), deep=0.14, panes=int(r.integers(2, 4)))
        k["front"] = [pattern(2, 2, 0), pattern(2, 0), pattern(1, 1, 0), pattern(2), pattern(1, 0)][int(r.integers(5))]
        k["back"] = [pattern(0), pattern(0, 0, 3), pattern(2, 0, 0), pattern(0, 1)][int(r.integers(4))]
        k["side"] = pattern(3) if r.random() < 0.6 else pattern(0)
        k["balcony"] = ["solid", "solid", "bars", "panel"][int(r.integers(4))]
        k["made"] = PANELS if r.random() < 0.65 else PLASTER
        if r.random() < 0.6:
            k["second"], k["bands"] = ACCENT[int(r.integers(len(ACCENT)))] if r.random() < 0.6 else k["wall"] * 0.6, int(r.choice([1, 1, 2]))
        k["sills"] = False
    elif kind == "modern":
        k.update(pitch=r.uniform(3.2, 4.0), floor=2.95, ground=3.4, win=(r.uniform(1.6, 2.4), r.uniform(1.6, 2.3)), deep=0.18, panes=2, blinds=0.35)
        k["sill"] = max(0.12, 2.42 - k["win"][1])
        k["front"] = [pattern(1, 1, 0), pattern(2, 0), pattern(1, 0), pattern(2, 2, 0)][int(r.integers(4))]
        k["back"] = [pattern(0), pattern(0, 1), pattern(2, 0, 0)][int(r.integers(3))]
        k["balcony"] = ["glass", "glass", "bars", "solid"][int(r.integers(4))]
        k["frame"] = FRAME_DARK if r.random() < 0.6 else FRAME_METAL
        if r.random() < 0.55:
            k["second"], k["bands"] = ACCENT[int(r.integers(len(ACCENT)))] if r.random() < 0.6 else DARK.copy(), int(r.choice([1, 2, 3]))
        k["sills"] = False
    elif kind == "office":
        k.update(floor=3.4, ground=3.9, lit=0.16, warm=0.25, blinds=0.35, sills=False, frame=FRAME_METAL if r.random() < 0.5 else FRAME_DARK)
        if year >= 1990 and r.random() < 0.6:
            k.update(made=CURTAIN, pitch=r.uniform(1.4, 1.9), floor=3.5, deep=0.05, sill=0.95, margin=0.12, panes=1, second=lin(*[(70, 88, 98), (52, 58, 64), (96, 110, 112), (60, 76, 72)][int(r.integers(4))]))
            k["win"] = (k["pitch"] - 0.07, k["floor"] - 1.0)
        elif r.random() < 0.55:
            k.update(pitch=r.uniform(2.4, 3.2), sill=0.95, deep=0.14, made=PANELS if r.random() < 0.5 else PLASTER)
            k["win"] = (k["pitch"] - 0.16, 1.7)            # ribbons of glass
        else:
            k.update(pitch=r.uniform(2.6, 3.3), sill=0.85, win=(r.uniform(1.6, 2.0), 1.85), deep=0.22, made=PLASTER)
        if r.random() < 0.35 and k["made"] != CURTAIN:
            k["second"], k["bands"] = ACCENT[int(r.integers(len(ACCENT)))] if r.random() < 0.4 else k["wall"] * 0.6, 1
    elif kind == "hall":
        old = year < 1945
        k.update(pitch=r.uniform(4.6, 6.2), floor=4.2, ground=5.2, win=(3.4, 1.1), sill=3.2, deep=0.10, lit=0.12, warm=0.15, sills=False, panes=3, blinds=0.0, frame=FRAME_METAL)
        k["made"] = BRICK if old and r.random() < 0.4 else (PLASTER if year < 1975 and r.random() < 0.7 else SHEET)
        k["ground_kind"] = AS_ABOVE
        if k["made"] == SHEET and r.random() < 0.5:
            k["second"], k["bands"] = ACCENT[int(r.integers(len(ACCENT)))], 4
    elif kind == "garage":
        k.update(pitch=2.9, floor=2.8, ground=2.7, ground_kind=GARAGES, lit=0.0, wall=pick(r, WALLS["shed"]), margin=0.25, deep=0.08, second=ACCENT[int(r.integers(len(ACCENT)))] * 0.8)
    elif kind == "shed":
        k.update(pitch=3.8, floor=2.8, ground=2.8, win=(0.9, 0.8), sill=1.3, lit=0.05, wall=pick(r, WALLS["shed"]), made=WOOD if r.random() < 0.25 else PLASTER, frame=FRAME_BROWN)
        if k["made"] == WOOD:
            k["wall"] = lin(112, 84, 60) * r.uniform(0.7, 1.2)
    elif kind == "tank":
        k.update(pitch=3.0, floor=2.4, ground=2.4, made=PANELS, lit=0.0, wall=pick(r, [(GREY, 2), (WHITE, 3)]), sills=False)
    elif kind == "church":
        k.update(pitch=4.2, floor=40.0, ground=40.0, win=(1.3, 4.2), sill=3.2, deep=0.4, lit=0.0, wall=CREAM.copy(), frame=FRAME_DARK, cornice=0.4)
    k["wall"] = np.clip(k["wall"] * tone * r.uniform(0.96, 1.04, 3), 0.02, 0.74) * BRIGHT
    k["wall"] = k["wall"] * 0.90 + k["wall"].mean() * 0.10         # years of sun and dust
    if k["second"] is not None:
        k["second"] = k["second"] * BRIGHT
    if k["made"] == BRICK:
        k["wall"] = lin(152, 92, 70) * r.uniform(0.85, 1.15)
    said = b.get("said", {})
    if said.get("building:colour"):
        c = colour(said["building:colour"])
        if c is not None:
            k["wall"] = c * BRIGHT
    for name, v in b["own"].get("look", {}).items():
        k[name] = lin(*v) * BRIGHT if name in ("wall", "second", "frame") else pattern(*v) if name in ("front", "back", "side") else v
    if "wall" in b["own"].get("look", {}) and "second" not in b["own"]["look"] and k["bands"] in (2, 3):
        k["second"] = k["wall"] * 0.7
    if k["second"] is None:
        k["second"] = k["wall"] * 0.75
    return k


NAMED = {"white": (228, 227, 222), "black": (48, 48, 50), "gray": (150, 150, 148), "grey": (150, 150, 148), "silver": (176, 180, 183), "brown": (120, 84, 60), "red": (150, 62, 48), "yellow": (222, 194, 110),
         "green": (120, 142, 104), "blue": (110, 136, 164), "beige": (216, 200, 168), "orange": (206, 128, 66)}


def colour(text):
    text = text.strip().lower()
    if text in NAMED:
        return lin(*NAMED[text])
    if text.startswith("#") and len(text) == 7:
        return np.clip(lin(*[int(text[i:i + 2], 16) for i in (1, 3, 5)]) if text != "#000000" else lin(12, 12, 12), 0.02, 0.74)
    return None
