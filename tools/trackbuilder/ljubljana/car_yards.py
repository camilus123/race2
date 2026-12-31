"""Where a vehicle may be parked: in the car parks of the map, in the yards of halls, shops and offices, and in a row beside
a street. Never on paths, tracks, pavements, lawns, verges, roofs, or at the edge of a main road."""
from common import *
import numpy as np
import shapely
from shapely import STRtree
from shapely.geometry import LineString
from map_shapes import CARS, number, polygons
from thing_places import BALLAST, COURT, DRIVEN, FIELD, FOREST, LAWN, PATH, ROUGH, SLAB, SLEEPER, STEEL, WATER

NOWHERE, ROW, YARD_, PARK_ = range(4)
WALKED = {"footway", "path", "cycleway", "pedestrian", "steps", "track", "platform", "bridleway"}
LARGE = {"motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link", "secondary", "secondary_link"}
WORKS = {"industrial", "warehouse", "commercial", "retail", "office", "service", "hall", "supermarket", "garages", "manufacture", "container", "public", "hospital", "fire_station", "government"}
TRADES = {"industrial", "commercial", "retail", "garages"}
NOT = (PATH, SLAB, LAWN, ROUGH, FIELD, FOREST, COURT, WATER, STEEL, SLEEPER, BALLAST, DRIVEN)


def car_parks(P):
    """The open car parks and single spaces of the map: [area, tags]."""
    out = []
    for k, t, g in P.items:
        if t.get("amenity") not in ("parking", "parking_space") or k == "n" or t.get("parking") in ("underground", "multi-storey", "rooftop", "garage_boxes", "no", "carports", "sheds") or number(t.get("layer"), 0) != 0:
            continue
        out += [(a, t) for a in polygons(k, g if k == "w" else [(r, q) for r, q in g], np.zeros(2)) if not a.is_empty]
    return out


class Yards:
    def __init__(self, P):
        self.P = P
        self.parks = STRtree([a.buffer(.8) for a, _ in car_parks(P)])
        area = lambda k, g: polygons(k, g if k == "w" else [(r, q) for r, q in g], np.zeros(2))
        yards, halls = [], []
        for k, t, g in P.items:
            if k == "n":
                continue
            if t.get("landuse") in TRADES or t.get("amenity") in ("fuel", "car_wash", "bus_station", "vehicle_inspection", "fire_station"):
                yards += [a for a in area(k, g) if not a.is_empty]
            elif t.get("building") in WORKS or t.get("shop") in ("supermarket", "car_repair", "car", "tyres", "hardware", "doityourself") and "building" in t:
                halls += [a.buffer(32) for a in area(k, g) if a.area > 120]
        self.yards, self.halls = STRtree(yards), STRtree(halls)
        walked = [LineString(g).buffer(1.7) for k, t, g in P.items if k == "w" and t.get("highway") in WALKED and len(g) > 1 and t.get("tunnel") in (None, "no")]
        self.walked = STRtree(walked)
        self.streets = STRtree([l.buffer(w["width"] / 2 + (4.0 if w["kind"] in LARGE else .7), cap_style="flat") for w, l in zip(P.ways, P.lines) if w["kind"] in CARS and w["kind"] != "service"])
        self.beside = STRtree([l.buffer(w["width"] / 2 + 7.5, cap_style="flat") for w, l in zip(P.ways, P.lines) if w["kind"] in CARS and w["kind"] not in LARGE])
        self.middle = STRtree([l.buffer(1.0) for w, l in zip(P.ways, P.lines) if w["kind"] == "service"])

    def where(self, p):
        """PARK_, YARD_, ROW (beside a small street: only when several stand in a row) or NOWHERE for each place."""
        at = shapely.points(p)
        on = lambda tree: np.isin(np.arange(len(p)), tree.query(at, predicate="within")[0])
        out = np.where(on(self.yards) | on(self.halls), YARD_, np.where(on(self.beside), ROW, NOWHERE))
        kind = self.P.ground(p)[1]
        bad = np.isin(kind, NOT) | on(self.walked) | on(self.streets) | on(self.middle) | (self.P.by_drive(p)[2] < 3.0)
        out[bad] = NOWHERE
        out[on(self.parks) & ~np.isin(kind, (WATER, DRIVEN, STEEL, SLEEPER))] = PARK_
        return out


def in_rows(rows, least=3, reach=7.5):
    """rows: x, y, direction. Which of them stand in a row with others: beside or behind each other, the same way round."""
    from scipy.spatial import cKDTree
    out = np.zeros(len(rows), bool)
    if len(rows) < least:
        return out
    near = cKDTree(rows[:, :2]).query_ball_point(rows[:, :2], reach)
    for k, l in enumerate(near):
        c, s = rows[k, 2:4]
        many = 1
        for j in l:
            if j == k or abs(c * rows[j, 2] + s * rows[j, 3]) < .97:
                continue
            u, v = rows[j, :2] - rows[k, :2]
            along, off = abs(u * c + v * s), abs(v * c - u * s)
            many += off < .9 and along > 4 or along < 1.2 and off > 1.9
        out[k] = many >= least
    return out
