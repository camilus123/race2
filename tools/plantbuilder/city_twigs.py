"""Draws the twigs of the city's trees: lime, maple, plane, horse chestnut and birch, and those of hedges and lawns.
Called by build_trees.py with --set=city; how a twig is drawn stands in trees_twigs.py."""
import numpy as np

from trees_twigs import Sheet, beech, blade, fern, linear, spray, spruce, unit3


def lobed(s, foot, way, across, l, lobes, rgb, rng):
    """A leaf of several lobes from one point: for each how far it is turned, how long and how wide it is, as shares of l."""
    for turn, long, wide in lobes:
        a = np.radians(turn)
        w = way * np.cos(a) + across * np.sin(a)
        c = across * np.cos(a) - way * np.sin(a)
        s.leaf(foot, w, c, l * long, l * wide, rgb, rng)


MAPLE = [(-98, 0.50, 0.40), (98, 0.50, 0.40), (-48, 0.82, 0.46), (48, 0.82, 0.46), (0, 1.0, 0.50)]
PLANE = [(-88, 0.62, 0.52), (88, 0.62, 0.52), (-42, 0.88, 0.60), (42, 0.88, 0.60), (0, 1.0, 0.62)]
CHESTNUT = [(-104, 0.56, 0.22), (104, 0.56, 0.22), (-68, 0.78, 0.28), (68, 0.78, 0.28), (-34, 0.94, 0.33), (34, 0.94, 0.33), (0, 1.0, 0.36)]


def leafy(seed, size, many, green, bright, wood, lobes=None, broad=0.86, stalk=0.35, spread=1.0, side=7, lift=0.0):
    """A leafy branch: a zigzag shoot with shorter ones to both sides, and on a stalk of its own each leaf, turned to the light.
    `size`: of a leaf, as a share of the picture; `lobes`: its shape, or none for an oval one `broad` times as wide as long."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    def twig(foot, angle, l, leaves, thick):
        pts = [np.array(foot, float)]
        for k in range(leaves):
            a = angle + (0.18 if k % 2 else -0.18) + rng.normal(0, 0.06)
            pts.append(pts[-1] + np.array([np.sin(a), np.cos(a), rng.normal(0, 0.08)]) * l / leaves)
        for k in range(leaves):
            s.rod(pts[k], pts[k + 1], thick * (1 - 0.7 * k / leaves) + 0.0012, thick * (1 - 0.7 * (k + 1) / leaves) + 0.0012, wood, wood)
        for k in range(1, leaves + 1):
            sd = 1 if k % 2 else -1
            a = angle + sd * np.radians(rng.uniform(40, 80)) if k < leaves else angle + rng.normal(0, 0.2)
            z = size * rng.uniform(0.72, 1.12)
            way = unit3(np.array([np.sin(a), np.cos(a), rng.normal(-0.15, 0.22)]))
            across = unit3(np.cross(way, [0, 0, 1.0]))
            tilt = rng.normal(0, 0.32)
            across = across * np.cos(tilt) + np.array([0, 0, 1.0]) * np.sin(tilt)
            c = (green + (bright - green) * rng.uniform(0, 1) ** 1.6) * rng.uniform(0.80, 1.16)
            at = pts[k] + np.array([0, 0, rng.uniform(0.0, 0.05) + lift])
            end = at + way * z * stalk
            s.rod(at, end, 0.0024, 0.0018, (wood + bright) * 0.5, bright)
            if lobes is None:
                s.leaf(end, way, across, z, z * broad * rng.uniform(0.92, 1.06), c, rng)
            else:
                lobed(s, end + way * z * 0.12, way, across, z, lobes, c, rng)
        return pts
    main = twig((0.5, 0.0, 0.0), rng.normal(0, 0.05), 0.80, many, 0.0065)
    for k in range(side):
        i = 1 + int(k * (many - 2) / side)
        sd = 1 if k % 2 else -1
        l = 0.36 * (1 - i / many) ** 0.6 * spread * rng.uniform(0.8, 1.15) + 0.06
        twig(main[i], sd * np.radians(rng.uniform(40, 62)), l, max(2, int(l / size * 2.2)), 0.0036)
    return s.finish()


def birch(seed):
    """Thin shoots side by side as they hang, with small leaves some way apart: one sees through."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    wood, green, bright = linear(92, 66, 52), linear(84, 108, 50), linear(116, 138, 66)
    for q in range(9):
        a = (q - 4) * 0.055 + rng.normal(0, 0.03)
        p = np.array([0.5 + (q - 4) * 0.012, 0.0, rng.uniform(-0.03, 0.03)])
        l = rng.uniform(0.60, 0.97)
        n = int(l * 26)
        for k in range(n):
            a += rng.normal(0, 0.055) - 0.02 * a
            b = p + np.array([np.sin(a), np.cos(a), rng.normal(0, 0.04)]) * l / n
            s.rod(p, b, 0.0030 * (1 - 0.7 * k / n) + 0.0008, 0.0030 * (1 - 0.7 * (k + 1) / n) + 0.0008, wood, wood)
            p = b
            if k < 2:
                continue
            for sd in ((1, -1) if rng.uniform() < 0.45 else (1 if k % 2 else -1,)):
                t = a + sd * np.radians(rng.uniform(30, 85))
                way = unit3(np.array([np.sin(t), np.cos(t), rng.normal(0, 0.3)]))
                across = unit3(np.cross(way, [0, 0, 1.0]))
                tilt = rng.normal(0, 0.5)
                across = across * np.cos(tilt) + np.array([0, 0, 1.0]) * np.sin(tilt)
                z = 0.058 * rng.uniform(0.7, 1.15)
                c = (green + (bright - green) * rng.uniform(0, 1)) * rng.uniform(0.82, 1.16)
                s.leaf(p + way * 0.014, way, across, z, z * 0.80, c, rng)
    return s.finish()


def lawn_flowers(seed):
    """What stands in a lawn that was not mown for a while: daisies, dandelions and clover on short stalks."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    green = linear(86, 118, 52)
    for k in range(34):
        a = rng.normal(0, 0.8)
        blade(s, np.array([0.5 + a * 0.16, 0.0, rng.uniform(-0.05, 0.05)]), [np.sin(a), np.cos(a), 0], [np.cos(a), -np.sin(a), 0], rng.uniform(0.18, 0.42), rng.uniform(0.018, 0.040), green * rng.uniform(0.75, 1.15), rng.normal(0, 0.12))
    for k in range(8):
        a = (k - 3.5) * 0.12 + rng.normal(0, 0.03)
        foot = np.array([0.5 + (k - 3.5) * 0.03, 0, 0.06])
        head = foot + np.array([np.sin(a), np.cos(a), 0]) * rng.uniform(0.42, 0.86)
        s.rod(foot, head, 0.0034, 0.0026, green * 0.8, green)
        kind = [0, 1, 0, 2][k % 4]
        r = [0.036, 0.042, 0.034][kind]
        petals = linear(238, 238, 232) if kind == 0 else linear(240, 200, 30) if kind == 1 else linear(206, 176, 196)
        for j in range(13):
            b = 2 * np.pi * j / 13
            blade(s, head + np.array([0, 0, 0.02]), np.array([np.sin(b), np.cos(b) * 0.75, 0.25]), [np.cos(b), -np.sin(b) * 0.75, 0], r, r * 0.40, petals * rng.uniform(0.88, 1.05), 0, 3.0)
        if kind == 0:
            s.rod(head + np.array([0, 0, 0.04]), head + np.array([0.0005, 0, 0.04]), r * 0.36, r * 0.36, linear(228, 180, 40), linear(228, 180, 40))
    return s.finish()


WOOD = linear(100, 88, 72)
# In the order of LowPlants.Twig, which the low plants of every track are put together by: spruce, broad leaves, and from FERN on what is low.
CELLS = [lambda: spruce(11), lambda: spruce(12, long=True), lambda: spruce(13, young=True), lambda: spruce(14, dead=True),
         lambda: beech(21), lambda: beech(22, 15, 1.1),
         lambda: leafy(61, 0.125, 12, linear(74, 100, 46), linear(108, 132, 62), WOOD), lambda: leafy(62, 0.120, 13, linear(70, 96, 46), linear(104, 126, 60), WOOD, spread=1.1),
         lambda: leafy(63, 0.135, 10, linear(68, 96, 44), linear(106, 130, 58), WOOD, MAPLE, spread=1.1),
         lambda: leafy(64, 0.140, 9, linear(84, 108, 52), linear(118, 138, 70), WOOD, PLANE),
         lambda: leafy(65, 0.180, 6, linear(62, 90, 40), linear(96, 122, 52), WOOD, CHESTNUT, side=5, stalk=0.40, spread=0.80),
         lambda: birch(66), lambda: fern(41), lambda: spray(42, 0.150, 7, linear(74, 100, 46), linear(112, 136, 62), linear(106, 88, 68)),
         lambda: spray(67, 0.105, 9, linear(66, 94, 42), linear(102, 126, 56), linear(98, 84, 62), 0.66), lambda: lawn_flowers(68)]
