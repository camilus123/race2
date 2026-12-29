"""The twigs of Cormorant Coast's trees and scrub, drawn as those in trees_twigs.py are. Called by build_trees.py."""
import numpy as np

from trees_twigs import Sheet, blade, linear, spray, unit3

COLUMNS = 4


def at_part(pts, t):
    n = len(pts) - 1
    i = min(int(t * n), n - 1)
    return pts[i] + (pts[i + 1] - pts[i]) * (t * n - i), unit3(pts[i + 1] - pts[i])


def line(rng, foot, way, l, bend, n=8, stray=0.03):
    pts, w = [np.array(foot, float)], unit3(np.array(way, float))
    for k in range(n):
        w = unit3(w + np.array(bend) / n + rng.normal(0, stray, 3))
        pts.append(pts[-1] + w * l / n)
    return np.array(pts)


def cypress(seed, many=13, full=1.0):
    """Foliage of a Monterey cypress: cords of tiny scales, that fork again and again into a dense plume."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    wood = linear(112, 84, 60)
    old, fresh = linear(54, 74, 40), linear(104, 126, 62)
    def cord(pts, thick, deep):
        l = np.linalg.norm(np.diff(pts, axis=0), axis=1).sum()
        n = max(4, int(l / 0.0085))
        own = rng.uniform(0.80, 1.18)
        for k in range(n):                      # scales, each a little lighter at its tip
            p, d = at_part(pts, (k + 0.2) / n)
            c = (old + (fresh - old) * np.clip((k / n - 0.35) * 1.3, 0, 1) * (0.4 + 0.6 * deep)) * own * rng.uniform(0.84, 1.16)
            side = unit3(np.cross(d, [0, 0, 1.0]))
            for q in (-1, 1):
                s.rod(p + side * q * thick * 0.35, p + d * 0.0125 + side * q * thick * 1.25, thick * 0.75, thick * 0.42, c * 0.86, c * 1.10)
    def shoot(foot, a, z, l, depth):
        pts = line(rng, foot, (np.sin(a), np.cos(a), z), l, (0, 0.30, 0), stray=0.045)
        if depth < 2:
            for a0, b0, k in zip(pts[:-1], pts[1:], range(len(pts))):
                s.rod(a0, b0, 0.0060 * (1 - 0.09 * k) / (1 + depth), 0.0054 * (1 - 0.09 * k) / (1 + depth), wood * 0.9, wood)
        cord(pts if depth else pts[4:], 0.0052 if depth < 2 else 0.0046, depth / 3)
        if depth >= 3 or l < 0.05:
            return
        n = many if depth == 0 else max(3, int(l * (26 if depth == 1 else 30) * full))
        for k in range(n):
            t = 0.10 + 0.86 * (k + rng.uniform(0.1, 0.9)) / n
            p, d = at_part(pts, t)
            sd = 1 if k % 2 else -1
            b = np.arctan2(d[0], d[1]) + sd * np.radians(rng.uniform(26, 52))
            shoot(p, b, rng.uniform(-0.45, 0.45), l * rng.uniform(0.38, 0.62) * (1.08 - 0.62 * t) * (1.0 if depth else 0.95), depth + 1)
    shoot((0.5, 0.0, 0.0), rng.normal(0, 0.05), 0, 0.88, 0)
    return s.finish()


def pine(seed, long=0.150, shoots=5, young=False):
    """Shoots of a Monterey pine: long thin needles in threes, in tufts at the ends, bare wood behind them."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    wood = linear(116, 92, 72)
    old, fresh = linear(56, 82, 42), linear(100, 130, 58)
    ends = [(0.0, 0.84)] + [((1 if k % 2 else -1) * rng.uniform(0.30, 0.75), rng.uniform(0.46, 0.70)) for k in range(shoots - 1)]
    main = None
    for j, (a, l) in enumerate(ends):
        foot = (0.5, 0, 0) if main is None else at_part(main, 0.12 + 0.45 * j / shoots)[0]
        pts = line(rng, foot, (np.sin(a), np.cos(a), rng.uniform(-0.2, 0.2)), l * (1.0 if main is None else 0.72), (-np.sin(a) * 0.5, 0.35, 0))
        main = pts if main is None else main
        for a0, b0, k in zip(pts[:-1], pts[1:], range(8)):
            s.rod(a0, b0, 0.0070 - 0.0005 * k, 0.0065 - 0.0005 * k, wood * 0.9, wood)
        n = int(l * (230 if young else 190))
        for k in range(n):
            t = (0.20 if young else 0.36) + (0.80 if young else 0.64) * ((k + rng.uniform()) / n) ** 0.8
            p, d = at_part(pts, min(t, 0.999))
            side = unit3(np.cross(d, [0, 0, 1.0]))
            up = np.cross(side, d)
            roll = rng.uniform(0, 2 * np.pi)
            way = unit3(d * rng.uniform(0.8, 2.0) + side * np.cos(roll) + up * np.sin(roll) * 0.8)
            c = (old + (fresh - old) * np.clip((t - 0.5) * 2, 0, 1) * rng.uniform(0.2, 1.0)) * rng.uniform(0.78, 1.2)
            for q in (-1, 0, 1):
                w = unit3(way + side * 0.07 * q)
                mid = p + w * long * 0.55 * rng.uniform(0.85, 1.1)
                tip = mid + unit3(w - np.array([0, 0.16, 0])) * long * 0.45
                s.rod(p, mid, 0.0024, 0.0022, c * 0.86, c)
                s.rod(mid, tip, 0.0022, 0.0010, c, c * 1.12)
    return s.finish()


def dead(seed):
    """A twig without leaves, with grey lichen on it."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    wood = linear(128, 118, 104)
    def shoot(foot, a, l, thick, depth):
        pts = line(rng, foot, (np.sin(a), np.cos(a), rng.uniform(-0.2, 0.2)), l, (0, 0.1, 0), stray=0.08)
        for a0, b0, k in zip(pts[:-1], pts[1:], range(8)):
            s.rod(a0, b0, thick * (1 - 0.1 * k), thick * (0.9 - 0.1 * k), wood * 0.85, wood * rng.uniform(0.9, 1.1))
        if depth < 3:
            for k in range(6 - depth):
                p, d = at_part(pts, 0.15 + 0.8 * (k + rng.uniform()) / (6 - depth))
                shoot(p, np.arctan2(d[0], d[1]) + (1 if k % 2 else -1) * np.radians(rng.uniform(30, 65)), l * rng.uniform(0.3, 0.55), thick * 0.6, depth + 1)
    shoot((0.5, 0, 0), 0.0, 0.85, 0.0060, 0)
    return s.finish()


def gum(seed, leaves=30):
    """A twig of a blue gum as it hangs: long narrow leaves that all point the way it does."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    wood = linear(150, 112, 88)
    green, pale = linear(82, 106, 74), linear(124, 144, 98)
    twigs = [line(rng, (0.5, 0, 0), (rng.normal(0, 0.1), 1, 0), 0.72, (rng.normal(0, 0.3), 0, 0))]
    for k in range(4):
        p, d = at_part(twigs[0], 0.12 + 0.17 * k)
        a = (1 if k % 2 else -1) * rng.uniform(0.45, 0.80)
        twigs.append(line(rng, p, (np.sin(a), np.cos(a), rng.uniform(-0.2, 0.2)), 0.42 * (1 - 0.13 * k), (-np.sin(a) * 0.7, 0.4, 0)))
    for j, pts in enumerate(twigs):
        for a0, b0, k in zip(pts[:-1], pts[1:], range(8)):
            s.rod(a0, b0, 0.0045 - 0.0004 * k, 0.0041 - 0.0004 * k, wood, wood)
        n = leaves if j == 0 else leaves // 2
        for k in range(n):
            p, d = at_part(pts, 0.10 + 0.90 * (k + rng.uniform(0.2, 0.8)) / n)
            a = np.arctan2(d[0], d[1]) + (1 if k % 2 else -1) * abs(rng.normal(0.42, 0.26))
            l = rng.uniform(0.17, 0.27)
            turn = rng.uniform(-1.0, 1.0)
            way = np.array([np.sin(a), np.cos(a), rng.uniform(-0.2, 0.2)])
            across = np.array([np.cos(a) * np.cos(turn), -np.sin(a) * np.cos(turn), np.sin(turn)])
            c = (green + (pale - green) * rng.uniform(0, 1) ** 1.4) * rng.uniform(0.82, 1.14)
            blade(s, p + np.array([0, 0, rng.uniform(0, 0.06)]), way, across, l, l * rng.uniform(0.13, 0.18), c, rng.uniform(-0.16, 0.16), 1.8)
    return s.finish()


def sage(seed):
    """A stem of coastal sagebrush: grey green threads in bunches."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    wood, green, pale = linear(130, 116, 96), linear(108, 122, 92), linear(156, 166, 130)
    stems = [line(rng, (0.5, 0, 0), (0, 1, 0), 0.92, (rng.normal(0, 0.2), 0, 0))]
    for k in range(15):
        p, d = at_part(stems[0], 0.03 + 0.05 * k)
        a = (1 if k % 2 else -1) * rng.uniform(0.35, 1.05)
        stems.append(line(rng, p, (np.sin(a), np.cos(a), rng.uniform(-0.25, 0.25)), 0.68 * (1 - 0.045 * k), (-np.sin(a) * 0.6, 0.4, 0)))
    for pts in stems:
        l = np.linalg.norm(np.diff(pts, axis=0), axis=1).sum()
        for a0, b0 in zip(pts[:-1], pts[1:]):
            s.rod(a0, b0, 0.0034, 0.0030, wood * 0.9, wood)
        for k in range(int(l * 300)):
            p, d = at_part(pts, rng.uniform(0.10, 1.0))
            w = unit3(d * rng.uniform(0.6, 1.8) + rng.normal(0, 0.75, 3))
            c = (green + (pale - green) * rng.uniform(0, 1)) * rng.uniform(0.85, 1.15)
            s.rod(p, p + w * rng.uniform(0.040, 0.075), 0.0036, 0.0020, c * 0.88, c)
    return s.finish()


def lupine(seed):
    """Bush lupine: leaves like small hands, and upright spikes of violet flowers."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    green, pale = linear(96, 120, 78), linear(136, 156, 108)
    for k in range(34):
        a = rng.normal(0, 0.55)
        l = rng.uniform(0.22, 0.70)
        foot = np.array([0.5 + a * 0.05, 0, rng.uniform(-0.05, 0.05)])
        head = foot + np.array([np.sin(a), np.cos(a), 0]) * l
        s.rod(foot, head, 0.0030, 0.0020, green * 0.7, green * 0.8)
        c = (green + (pale - green) * rng.uniform(0, 1)) * rng.uniform(0.82, 1.12)
        for j in range(8):
            b = 2 * np.pi * j / 8 + rng.normal(0, 0.1)
            r = rng.uniform(0.050, 0.072)
            blade(s, head, [np.sin(b), np.cos(b) * 0.8, 0.25], [np.cos(b), -np.sin(b) * 0.8, 0.0], r, r * 0.30, c * rng.uniform(0.9, 1.1), 0, 2.6)
    for k in range(5):
        a = (k - 2) * 0.19 + rng.normal(0, 0.04)
        way = np.array([np.sin(a), np.cos(a), 0])
        foot, l = np.array([0.5 + (k - 2) * 0.03, 0.10, 0.08]), rng.uniform(0.66, 0.84)
        s.rod(foot, foot + way * l, 0.0040, 0.0024, green * 0.8, green)
        for j in range(74):
            t = 0.56 + 0.44 * j / 74
            b = rng.uniform(-1, 1)
            c = (linear(98, 78, 168) + (linear(168, 146, 214) - linear(98, 78, 168)) * rng.uniform(0, 1)) * rng.uniform(0.85, 1.15)
            p = foot + way * l * t + np.array([way[1], -way[0], 0]) * b * 0.026 * (1.35 - t) * 1.6 + np.array([0, 0, 0.03 * (1 - b * b)])
            s.rod(p, p + np.array([b * 0.010, 0.012, 0]), 0.0085 * (1.4 - 0.7 * t), 0.0060 * (1.4 - 0.7 * t), c * 0.85, c)
    return s.finish()


def flowers(seed):
    """California poppies with a few white and yellow ones, on thin stalks over feathery leaves."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    green = linear(118, 136, 88)
    for k in range(60):
        a = rng.normal(0, 0.6)
        blade(s, np.array([0.5 + a * 0.14, 0.0, rng.uniform(-0.05, 0.05)]), [np.sin(a), np.cos(a), 0], [np.cos(a), -np.sin(a), 0], rng.uniform(0.18, 0.44), rng.uniform(0.010, 0.018), green * rng.uniform(0.75, 1.15), rng.normal(0, 0.15))
    for k in range(9):
        a = (k - 4) * 0.095 + rng.normal(0, 0.03)
        foot = np.array([0.5 + (k - 4) * 0.018, 0, 0.06])
        head = foot + np.array([np.sin(a), np.cos(a), 0]) * rng.uniform(0.48, 0.90)
        s.rod(foot, head, 0.0030, 0.0022, green * 0.8, green)
        colour = [linear(240, 132, 24), linear(244, 150, 30), linear(240, 226, 170)][k % 3]
        for j in range(4):
            b = np.pi / 2 * j + rng.normal(0.4, 0.1)
            blade(s, head, [np.sin(b), abs(np.cos(b)) * 0.55 + 0.35, 0.3], [np.cos(b), -np.sin(b) * 0.4, 0], 0.062, 0.062, colour * rng.uniform(0.85, 1.06), 0, 5.0)
    return s.finish()


def buckwheat(seed):
    """Dry stalks with flat rust brown heads, as they stand on the slopes from summer on."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    stalk, rust = linear(142, 116, 84), linear(118, 78, 54)
    for k in range(16):
        a = rng.normal(0, 0.34)
        foot = np.array([0.5 + a * 0.08, 0, rng.uniform(-0.05, 0.05)])
        fork = foot + np.array([np.sin(a), np.cos(a), 0]) * rng.uniform(0.40, 0.66)
        s.rod(foot, fork, 0.0032, 0.0024, stalk * 0.8, stalk)
        for j in range(3):
            b = a + (j - 1) * 0.42 + rng.normal(0, 0.1)
            head = fork + np.array([np.sin(b), np.cos(b), 0]) * rng.uniform(0.10, 0.22)
            s.rod(fork, head, 0.0022, 0.0018, stalk, stalk)
            for q in range(16):
                p = head + np.array([rng.normal(0, 0.020), rng.normal(0, 0.008), rng.normal(0, 0.02)])
                s.rod(p, p + np.array([0.002, 0.003, 0]), 0.0070, 0.0060, rust * rng.uniform(0.75, 1.25), rust * rng.uniform(0.9, 1.3))
    for k in range(40):
        a = rng.normal(0, 0.8)
        blade(s, np.array([0.5 + a * 0.10, 0, 0]), [np.sin(a), np.cos(a), 0], [np.cos(a), -np.sin(a), 0], rng.uniform(0.10, 0.22), 0.020, linear(120, 116, 80) * rng.uniform(0.8, 1.15), 0, 2)
    return s.finish()


def ice_plant(seed):
    """Fat leaves like fingers that stand up from a mat, some gone red, and a few pink flowers."""
    rng = np.random.default_rng(seed)
    s = Sheet()
    green, red = linear(108, 130, 66), linear(152, 84, 58)
    for k in range(150):
        a = rng.normal(0, 0.50)
        foot = np.array([rng.uniform(0.10, 0.90), rng.uniform(0.0, 0.42), rng.uniform(-0.05, 0.05)])
        c = (green if rng.uniform() < 0.82 else red) * rng.uniform(0.75, 1.2)
        way = unit3(np.array([np.sin(a), np.cos(a), 0.3]))
        s.rod(foot, foot + way * rng.uniform(0.13, 0.22), 0.0150, 0.0080, c * 0.72, c * 1.10)
    for k in range(3):
        head = np.array([rng.uniform(0.25, 0.75), rng.uniform(0.45, 0.62), 0.12])
        for j in range(16):
            b = 2 * np.pi * j / 16
            blade(s, head, [np.sin(b), np.cos(b) * 0.6, 0.2], [np.cos(b), -np.sin(b) * 0.6, 0], 0.062, 0.014, linear(206, 92, 158) * rng.uniform(0.85, 1.1), 0, 4)
        s.rod(head + np.array([0, 0, 0.03]), head + np.array([0.001, 0, 0.03]), 0.014, 0.014, linear(226, 200, 96), linear(226, 200, 96))
    return s.finish()


# The order is CoastTwig in scripts/track/open_land.gd. The fourth is the bare one: trees_mesh.py counts on that.
CELLS = [lambda: cypress(61), lambda: cypress(62, 15, 1.1), lambda: ice_plant(63), lambda: dead(64),
         lambda: pine(65), lambda: pine(66, 0.165, 4), lambda: pine(67, 0.125, 6, True), lambda: buckwheat(68),
         lambda: spray(69, 0.088, 11, linear(52, 68, 36), linear(92, 104, 54), linear(92, 82, 72), 0.62), lambda: spray(70, 0.080, 12, linear(48, 64, 34), linear(86, 100, 52), linear(92, 82, 72), 0.66),
         lambda: gum(71), lambda: gum(72, 24),
         lambda: spray(73, 0.046, 24, linear(72, 92, 46), linear(116, 132, 66), linear(110, 92, 70), 0.60), lambda: sage(74), lambda: lupine(75), lambda: flowers(76)]
