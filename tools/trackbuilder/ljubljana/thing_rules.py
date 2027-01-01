"""Where somebody would put a bench, a bin, a flower box or a bicycle, and where nobody would: for build_things.py and,
through street_use.json, for build_close_things.py.

Nowhere: at garages, halls, workshops, large shops and petrol stations, in car parks, and where things.json says so.
At a wall only what belongs to a shop, a café or a restaurant that the map has there. A bench never on the asphalt of a
yard or at the corner of a crossing."""
import json
import numpy as np
import shapely
from shapely import LineString, Point, STRtree
from looks import classify
from map_shapes import CARS, polygons
import pickle, os
from common import OUT
from thing_places import PATH, SLAB, LAWN, PARK, KERB, YARD, CONCRETE

WORKS = {"garage", "garages", "industrial", "warehouse", "hangar", "manufacture", "service", "carport", "shed", "supermarket", "transformer_tower", "container"}
BIG_SHOPS = {"supermarket", "doityourself", "hardware", "car", "car_repair", "car_parts", "tyres", "wholesale", "trade", "furniture", "bathroom_furnishing", "garden_centre", "electronics", "motorcycle", "mall"}
CAFES = {"cafe", "bar", "pub", "restaurant", "ice_cream", "fast_food", "biergarten"}
SMALL_THINGS = ("bench", "bin", "picnic", "bike", "bike_stand", "planter")


class Rules:
    def __init__(self, P, cfg):
        self.P = P
        bad, self.guests, self.shops = [], [], []
        for b in pickle.load(open(os.path.join(OUT, "city_shapes.pkl"), "rb")):
            if classify(b)[0] in ("hall", "garage", "shed", "tank"):
                bad.append(shapely.affinity.translate(b["poly"], -P.o[0], -P.o[1]).buffer(7))
        for k, t, g in P.items:
            what, shop = t.get("amenity"), t.get("shop")
            shapes = [] if k == "n" else [a for a in polygons(k, g if k == "w" else [(r, q) for r, q in g], np.zeros(2)) if not a.is_empty] if k == "r" or len(g) > 3 else []
            if t.get("building") in WORKS or shop in BIG_SHOPS:
                bad += [a.buffer(7) for a in shapes]
            elif what in ("fuel", "car_wash", "vehicle_inspection"):
                bad += [a.buffer(14) for a in shapes] or [Point(g[0]).buffer(22)]
            elif what == "parking" and t.get("parking") in (None, "surface", "yes"):
                bad += shapes
            elif t.get("landuse") in ("garages", "industrial", "railway", "construction"):
                bad += shapes
            if what in CAFES or shop and shop not in BIG_SHOPS and shop != "vacant" or shop == "bakery":
                at = np.array(shapes[0].centroid.coords[0]) if shapes and shapes[0].area < 400 else g[0] if k == "n" else None
                if at is not None:
                    (self.guests if what in CAFES or shop in ("bakery", "pastry", "coffee") else self.shops).append(at)
        R = P.R
        for a, b, near, far in cfg.get("no_small_things", []):
            side = [np.array([R.p[i] + R.right[i] * off for i in range(int(a), int(b) + 1, 4)]) for off in (near, far)]
            bad.append(shapely.make_valid(shapely.Polygon(np.vstack([side[0], side[1][::-1]]))))
        self.bad = bad
        self.tree = STRtree(bad)
        # Crossings of streets: a corner that three or more arms of streets with cars share.
        arms = {}
        for w in P.shapes["ways"]:
            if w["kind"] in CARS and w["kind"] != "service":
                n = len(w["line"])
                for i, p in enumerate(w["line"]):
                    key = tuple(np.round(p, 1))
                    arms[key] = arms.get(key, 0) + (1 if i in (0, n - 1) else 2)
        self.corners = np.array([k for k, n in arms.items() if n > 2])
        self.corner_tree = STRtree(shapely.points(self.corners))

    def nowhere(self, p):
        return len(self.tree.query(Point(p), predicate="within")) > 0

    def at_corner(self, p, r=26.0):
        return len(self.corner_tree.query(Point(p), predicate="dwithin", distance=r)) > 0

    def allows(self, kind, p):
        """Whether a thing of the map may stand here, or is a mistake of the ground that we have there."""
        if kind not in SMALL_THINGS:
            return True
        if self.nowhere(p):
            return False
        return kind not in ("bench", "picnic") or self.P.ground(p)[1][0] != YARD

    def write(self, path):
        """In the metres of the game's world: x, z (north is -z)."""
        flip = lambda a: np.round(np.column_stack([np.asarray(a)[:, 0], -np.asarray(a)[:, 1]]), 1).tolist()
        near = [b for b in self.bad if self.P.tree.query(np.array(b.representative_point().coords[0]))[0] < 260]
        rings = [flip(q.exterior.coords) for b in near for q in shapely.get_parts(b) if q.geom_type == "Polygon"]
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            json.dump({"about": "Written by build_things.py (thing_rules.py): where no bench, bin, flower box or bicycle may stand (rings), cafés and shops of the map, and crossings; x, z.",
                       "nowhere": rings, "guests": flip(self.guests), "shops": flip(self.shops), "corners": flip(self.corners)}, f, separators=(",", ":"))
        print(f"  street_use.json: {len(rings)} places for no small things, {len(self.guests)} cafés, {len(self.shops)} shops, {len(self.corners)} crossings")
