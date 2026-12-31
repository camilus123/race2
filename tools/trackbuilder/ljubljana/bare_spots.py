"""Small asphalt islands in the grass: ground that no map knows and that is not green in the photo, because a car stood on
it or a tree threw its shadow there. In town such ground becomes asphalt; as an island in a lawn it is grass too."""
import os

import numpy as np
import shapely
from shapely import STRtree

from common import OUT

LARGEST = 350.0         # square metres
GRASS = ("lawn", "rough", "forest")
WHEELS = ("ribbon", "road", "park", "bay", "gravel", "court")


def flat(g):
    return [q for q in shapely.get_parts(shapely.make_valid(g)) if q.geom_type == "Polygon" and q.area > .01]


def find(got, blocks, x0, y1, block, rgb, by_hand=()):
    """got: the shapes of each square of 16 blocks. rgb: the photo, a dot
    a metre from (x0 - 1, y1 + 1) on. Gives [(polygon, kind, share of its rim in grass)] and what stays as it is.
    by_hand: points in spots that become lawn in any case."""
    left, pieces = [], {}
    for (kx, ky), layers in got.items():
        on = [shapely.box(x0 + (kx * 16 + c) * block, y1 - (ky * 16 + r + 1) * block, x0 + (kx * 16 + c + 1) * block, y1 - (ky * 16 + r) * block)
              for r, c in np.argwhere(blocks[ky * 16:ky * 16 + 16, kx * 16:kx * 16 + 16])]
        have = [shapely.make_valid(q) for _, v in layers for q in v]
        left += flat(shapely.difference(shapely.union_all(on), shapely.union_all(have, grid_size=.01), grid_size=.01))
        for name, v in layers:
            pieces.setdefault(name, []).extend(v)
    spots = [q for q in flat(shapely.union_all(left, grid_size=.01)) if 1.0 < q.area < LARGEST]
    near = lambda names: STRtree([q for n in names for q in pieces.get(n, [])])
    grass, lawn, wheels, solid = near(GRASS), near(GRASS[:1]), near(WHEELS), near(("yard", "slab"))
    f = os.path.join(OUT, "photo_cars.npz")
    cars = STRtree(shapely.points(np.load(f)["rows"][:, :2])) if os.path.exists(f) else None

    def share(q, tree):
        rim = q.buffer(.12).difference(q)
        t = [shapely.make_valid(tree.geometries[k]) for k in tree.query(rim)]
        return shapely.intersection(rim, shapely.union_all(t)).area / rim.area if t else 0.0

    def grows(q):
        """Whether the photo has more grass or leaves there than paving."""
        b = q.bounds
        x, y = np.meshgrid(np.arange(b[0] + .25, b[2], .5), np.arange(b[1] + .25, b[3], .5))
        m = shapely.contains_xy(q, x, y)
        if not m.any():
            return False
        c = rgb[(y1 + 1 - y[m]).astype(int), (x[m] - x0 + 1).astype(int)].astype(float)
        green = (c[:, 1] - (c[:, 0] + c[:, 2]) / 2 > 4).mean()
        return green > .55 or (green > .35 and np.median(c.mean(1)) < 105)
    out, kept = [], {}
    named = shapely.points(np.asarray(by_hand, float).reshape(-1, 2))
    for q in spots:
        green, mown = share(q, grass), share(q, lawn)
        round_ = share(q, wheels) < .06 and share(q, solid) < .1
        if any(shapely.contains(q, named)):
            out.append((q, "lawn", green))
            continue
        if cars is not None and len(cars.query(q.buffer(1.5), predicate="intersects")):
            why = "a car on it"
        elif not (green >= .7 and round_ or green >= .3 and grows(q)):
            why = "paved in the photo" if green >= .3 else "little grass round it"
        else:
            out.append((q, "lawn" if mown > green / 2 else "rough", green))
            continue
        kept.setdefault(why, []).append((q, green))
    return out, kept
