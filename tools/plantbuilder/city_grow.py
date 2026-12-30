"""Grows the trees of a Central European city: lime, plane, horse chestnut, maple and birch as they stand along streets and in
parks, one that grows as a column, a young one, one with many stems for scrub, and for the woods round the city a tall
broad-leaved tree and two spruces. Called by build_trees.py with --set=city; the parts of a tree are those of trees_grow.py.

Streets keep their trees clear from below: `foot`, where the crown begins, is high enough for that. How wide each tree
in the game is drawn comes from the laser scan, so what counts here is the shape."""
import numpy as np

from trees_grow import UP, beech, spruce, unit


def with_twigs(t, cells, hang=0.0, long=1.0):
    """The same tree with other twigs on it. `hang`: how much they hang straight down."""
    rng = np.random.default_rng(len(t.cards))
    out = []
    for foot, way, side, l, w, cell, tint, bias in t.cards:
        if hang:
            h = hang * rng.uniform(0.6, 1.2)
            way = unit(way * max(1 - h, 0.1) * np.array([1, 0.4, 1]) - UP * h + rng.normal(0, 0.12, 3))
            side = np.cross(way, unit(rng.normal(0, 1, 3)))
            side = unit(side - way * (side @ way))
            if foot[1] - l * long < 0.12 * t.height:
                continue
        out.append((foot, way, side, l * long, w, cells[rng.integers(len(cells))], tint, bias))
    t.cards = out
    ends = np.array([c[0] + c[1] * c[3] for c in t.cards])
    t.wide = max(1.0, float(np.hypot(ends[:, 0], ends[:, 2]).max()) / t.height / 0.243)
    return t


def all_trees():
    return [
        with_twigs(beech("lime", 14.0, 201, spread=4.1, foot=2.7, spray=0.62, attractors=3600, rough=0.30, gaps=-0.62, widest=0.34, low=0.62, straight=0.72, top=0.80), [6, 7]),
        with_twigs(beech("lime_b", 17.0, 202, spread=4.5, foot=3.2, spray=0.72, attractors=3700, rough=0.38, gaps=-0.50, widest=0.40, low=0.50, straight=0.76, top=0.72), [6, 7]),
        with_twigs(beech("plane", 17.0, 203, spread=6.3, foot=3.9, spray=0.86, attractors=4300, rough=0.48, gaps=-0.36, widest=0.45, low=0.55, straight=0.55, top=0.55, forks=[(0.24, 40, 24, 0.80), (0.27, 190, 26, 0.76)]), [9]),
        with_twigs(beech("chestnut", 14.0, 204, spread=4.9, foot=2.8, spray=0.78, attractors=3800, rough=0.26, gaps=-0.70, widest=0.36, low=0.74, straight=0.66, top=0.62), [10]),
        with_twigs(beech("maple", 12.0, 205, spread=3.9, foot=2.4, spray=0.60, attractors=3000, rough=0.36, gaps=-0.50, widest=0.45, low=0.52, straight=0.58, top=0.58, forks=[(0.22, 120, 22, 0.75)]), [8]),
        with_twigs(beech("birch", 15.0, 206, spread=2.9, foot=3.0, spray=0.80, attractors=1500, rough=0.55, gaps=-0.16, widest=0.36, low=0.55, straight=0.90, top=0.95), [11], hang=0.80, long=1.15),
        with_twigs(beech("column", 16.0, 207, spread=1.9, foot=1.9, spray=0.62, attractors=2300, rough=0.22, gaps=-0.75, widest=0.42, low=0.60, straight=0.88, top=0.70), [6, 7]),
        with_twigs(beech("young", 6.0, 208, spread=1.35, foot=1.95, spray=0.42, attractors=430, rough=0.45, gaps=-0.30, widest=0.40, low=0.55, straight=0.80, top=0.75), [6, 7, 8]),
        with_twigs(beech("shrub", 5.0, 209, spread=2.0, foot=0.35, spray=0.46, attractors=900, rough=0.55, gaps=-0.30, widest=0.40, low=0.80, straight=0.60, top=0.60, forks=[(0.03, 20, 26, 0.72), (0.03, 140, 28, 0.66), (0.04, 260, 24, 0.70)]), [13, 14]),
        with_twigs(beech("wood", 24.0, 210, spread=4.9, foot=7.4, spray=0.86, attractors=3300, rough=0.46, gaps=-0.40, widest=0.52, low=0.42, straight=0.80, top=0.60), [4, 5]),
        spruce("spruce_full", 24.0, 3, spread=4.05, foot=1.0, whorl=0.86, per_whorl=6, twig_gap=0.175, twig_long=0.76, hang=0.62, lift_top=42, lift_low=-16, lean=(0.10, 0.06)),
        spruce("spruce_old", 30.0, 5, spread=3.75, foot=10.2, whorl=0.88, per_whorl=5, twig_gap=0.155, twig_long=0.84, hang=1.05, lift_top=34, lift_low=-20, dead_from=4.0,
               old=True, ragged=0.38, lean=(-0.22, 0.12), shape=0.70),
    ]


if __name__ == "__main__":
    for t in all_trees():
        ends = np.array([c[0] + c[1] * c[3] for c in t.cards])
        print(t.name, "cards", len(t.cards), "tubes", len(t.tubes), "wide", round(t.wide, 2), "lowest twig", round(float(ends[:, 1].min()), 2), "crown", round(float(np.hypot(ends[:, 0], ends[:, 2]).max()), 2))
