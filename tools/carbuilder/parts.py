"""Parts that cars share: wheels, lamps, seats, dashboard, mirrors, plates, wipers, exhausts, wheel wells.
Right-hand side unless said otherwise; use both() for a pair."""
import numpy as np
from shape import *
from mesh import *


def both(pieces):
    pieces = pieces if isinstance(pieces, list) else [pieces]
    return pieces + [p.mirrored() for p in pieces]


# ---------------------------------------------------------------- wheels
def tyre(R, width, rim_r, d, grooves=3):
    """Tread with grooves, rounded shoulders, a bulging side wall with a rim protector."""
    w = width / 2
    h = R - rim_r
    side = [(rim_r - .004, .80 * w), (rim_r + .006, .905 * w), (rim_r + .18 * h, .97 * w), (rim_r + .46 * h, 1.0 * w), (rim_r + .74 * h, .955 * w),
            (rim_r + .90 * h, .875 * w), (R - .0012, .74 * w)]
    if d == 2:
        side = [side[0], side[3], side[5], side[6]]
    tread = []
    if d == 0:
        for g in np.linspace(-.48, .48, grooves) * w:
            tread += [(R, g - .0055), (R - .007, g), (R, g + .0055)]
    prof = [(r, -x) for r, x in side] + tread + side[::-1]
    return lathe(prof, (48, 28, 16)[d], 'tyre', 32)


def rim_barrel(rim_r, width, face, d, lip='alloy_bright', well='alloy_dark', lip_r=None):
    """The rim's outer lip and the barrel behind the face. face: how far out the edge of the lip lies."""
    r = rim_r
    lip_r = lip_r or r - .012
    n = (48, 28, 16)[d]
    out = [lathe([(r - .002, face - .010), (r + .0045, face - .004), (r + .004, face), (r - .003, face - .001), (lip_r, face - .008), (lip_r - .002, face - .022)], n, lip, 30)]
    if d < 2:
        out.append(lathe([(lip_r - .002, face - .022), (r - .020, face - .05), (r - .022, -width * .5 + .01), (r + .003, -width * .5)], n, well, 30))
        out.append(lathe([(r + .003, -width * .5), (r - .015, -width * .5 + .012), (r - .015, face - .03)][::-1], n, well, 30).flipped())
    return out


def disc(r, x, d, hat=.075):
    """Brake disc: ring, hat, dark backing plate."""
    n = (30, 20, 12)[d]
    p = [lathe([(r, x - .012), (r, x + .010), (hat, x + .010), (hat, x + .032), (.0, x + .032)], n, 'steel', 30)]
    if d < 2:
        p.append(lathe([(r + .012, x - .016), (0., x - .016)], n, 'under', 30))
    return p


def caliper(r, x, at=0):
    """Brake caliper hugging the disc, at an angle (degrees, 0 = to the rear)."""
    P = []
    a = np.radians(np.linspace(-26, 26, 9))
    prof = [(-.030, -.030), (.030, -.030), (.036, -.018), (.036, .014), (.028, .022), (-.028, .022), (-.036, .014), (-.036, -.018)]
    path = np.stack([np.full(9, x), np.sin(a) * (r - .022), np.cos(a) * (r - .022)], 1)
    p = bar([(b, a_ * 1.0) for a_, b in prof], path, 'caliper', up=(1, 0, 0), angle=50)
    return p.turned(rot('x', -at))


def lattice_wheel(R, width, rim_r, face, d, pairs=20):
    """Crossed thin spokes, a stepped lip and a round centre cap."""
    P = [tyre(R, width, rim_r, d)] + rim_barrel(rim_r, width, face, d)
    lr = rim_r - .013
    if d == 2:
        P.append(lathe([(lr, face - .022), (.05, face - .012), (0, face - .008)], 16, 'alloy', 60))
        return P
    P.append(lathe([(lr + .001, face - .018), (lr - .012, face - .0165), (lr - .014, face - .030), (lr + .001, face - .034)], (48, 28)[d], 'alloy', 30))
    n = 4 if d == 0 else 2
    sec = [(-.0042, -.008), (.0042, -.008), (.0040, .001), (0, .0052), (-.0040, .001)] if d == 0 else [(-.0045, -.006), (.0045, -.006), (0, .005)]
    for s in (-1, 1):
        for k in range(pairs):
            a0 = 2 * np.pi * (k + .25 * s) / pairs
            t = np.linspace(0, 1, n)
            r = .044 + (lr - .008 - .044) * t
            # Straight in the plane of the wheel, from the hub to the rim, leaning one way or the other.
            p0 = np.array([np.cos(a0), np.sin(a0)]) * .044
            a1 = a0 + s * np.radians(31)
            p1 = np.array([np.cos(a1), np.sin(a1)]) * (lr - .008)
            q = p0 + (p1 - p0) * t[:, None]
            x = face - .0115 - .013 * (1 - t) ** 2 - .008 * t ** 3 + .0035 * s * 0
            P.append(bar(sec, np.stack([x, q[:, 0], q[:, 1]], 1), 'alloy', up=(1, 0, 0), angle=30, caps=False))
            if d == 0:           # the little bolts of a two-piece wheel, where the spokes meet the rim
                P.append(_stud((face - .0135, *p1 * .985), .0032, .004))
    P.append(lathe([(.058, face - .034), (.056, face - .017), (.050, face - .0125), (.041, face - .0115), (.040, face - .004), (.036, face - .0005), (0, face + .0005)], (28, 18)[d], 'alloy', 28))
    P.append(lathe([(.0315, face + .0004), (.0312, face + .0016), (0, face + .0022)], (28, 16)[d], 'gloss_black', 30))
    return P


def _stud(at, r, h):
    return lathe([(r, 0), (0, h)], 5, 'alloy_bright', 70).moved(at)


def pierced(dome, rings, around, hole, fine, count, mat='alloy', wall='alloy_dark', deep=.032):
    """The face of a wheel with openings. dome(r): how far out it stands at each radius; rings, around: the grid it is
    made on; hole(P): below zero inside the openings, of which there are `count`. With count=None they reach the edge."""
    def F(p):
        r = np.hypot(p[:, 1], p[:, 2])
        f = p[:, 0] - dome(r)
        return f
    # The face as a flat grid in polar form, cut by the openings.
    na, rr = around, np.array(rings)
    a = np.arange(na) * 2 * np.pi / na
    V = np.concatenate([[[float(dome(0)), 0, 0]]] + [np.stack([np.full(na, float(dome(r))), np.cos(a) * r, np.sin(a) * r], 1) for r in rr[1:]])
    T = [[0, 1 + i, 1 + (i + 1) % na] for i in range(na)]
    for k in range(len(rr) - 2):
        b0, b1 = 1 + k * na, 1 + (k + 1) * na
        for i in range(na):
            j = (i + 1) % na
            T += [[b0 + i, b1 + i, b1 + j], [b0 + i, b1 + j, b0 + j]]
    s = Shell.of(F, V, T, 'face')
    s.cut(hole, 'hole', fine=fine, count=count)
    return [s.part('face', mat), s.rim('hole', (-deep, 0, 0), wall)]


def slotted_wheel(R, width, rim_r, face, d, slots=22, bolts=0):
    """A domed face with a ring of slanting slots just inside the rim."""
    P = [tyre(R, width, rim_r, d)] + rim_barrel(rim_r, width, face, d)
    lr = rim_r - .013
    dome = spline([(0, face + .006), (.045, face + .004), (.075, face - .001), (.115, face - .003), (.150, face - .008), (.165, face - .013), (.180, face - .021)])
    if d == 2:
        P.append(lathe([(lr, float(dome(lr))), (.12, face - .004), (0, face + .006)], 16, 'alloy', 60))
        return P

    def slot(p):
        r = np.hypot(p[:, 1], p[:, 2]); g = np.arctan2(p[:, 2], p[:, 1])
        step = 2 * np.pi / slots
        g = g + (r - .145) * 5.0
        u = ((g + step / 2) % step - step / 2) * r
        q = np.maximum(np.stack([np.abs(u) - .0062 + .004, np.abs(r - .147) - .0200 + .004], 1), 0)
        return np.linalg.norm(q, axis=1) - .004
    P += pierced(dome, [.0, .045, .078, .106, .124, .147, .170, lr], (88, 44)[d], slot, .009 if d == 0 else .011, slots)
    P.append(lathe([(lr, face - .034), (.03, face - .034)], 40, 'alloy_dark', 30))
    if d == 0:
        P.append(lathe([(.0585, float(dome(.0585)) + .0002), (.0575, float(dome(.057)) + .0016), (.0555, float(dome(.0555)) + .0002)], 48, 'alloy_dark', 60))
        P.append(lathe([(.0045, 0), (.004, .0016), (0, .0016)], 10, 'gap', 40).moved((float(dome(.036)), .0, .036)))
    return P


def covered_wheel(R, width, rim_r, face, d, count=10):
    """A steel wheel under a plastic cover: a shallow dish with openings along its edge, a wide one and a narrow one by turns."""
    P = [tyre(R, width, rim_r, d)] + rim_barrel(rim_r, width, face, d, 'alloy', 'alloy_dark')
    lr = rim_r - .013
    dome = spline([(0, face - .004), (.03, face - .004), (.060, face - .005), (.085, face - .006), (.12, face - .003), (.150, face - .004), (.168, face - .008), (.180, face - .012)])
    if d == 2:
        P.append(lathe([(.152, face - .004), (0, face - .003)], 16, 'alloy', 60)); P.append(lathe([(lr, float(dome(lr))), (.152, face - .005)], 16, 'alloy_dark', 60))
        return P

    def hole(p):
        r = np.hypot(p[:, 1], p[:, 2]); g = np.arctan2(p[:, 2], p[:, 1]); step = 4 * np.pi / count
        big = (g % step - step / 2) * r; small = ((g + step / 2) % step - step / 2) * r
        f = lambda u, half, low: smax(r - (rim_r - .0185), (low + (rim_r - .0185 - low) * (np.abs(u) / half) ** 2.2 - r) * .75, .006)
        return np.minimum(f(big, .043, .143), f(small, .027, .143))
    P += pierced(dome, [.0, .03, .060, .085, .12, .138, .150, .162, lr], (80, 40)[d], hole, .010 if d == 0 else .014, count, deep=.026)
    P.append(lathe([(lr, face - .034), (.03, face - .034)], 40, 'alloy_dark', 30))
    if d == 0:       # the seam round the middle, and a plain disc where a badge would be
        P.append(lathe([(.0735, float(dome(.0735)) + .0002), (.0720, float(dome(.072)) + .0030), (.0700, float(dome(.070)) + .0036), (.0685, float(dome(.0685)) + .0002)], 48, 'alloy', 40))
        P.append(lathe([(.0765, float(dome(.0765)) + .0004), (.0733, float(dome(.0733)) + .0004)], 48, 'alloy_dark', 60))
    P.append(lathe([(.027, float(dome(.027)) + .0003), (.0265, float(dome(.027)) + .0016), (0, float(dome(0)) + .0020)], (24, 14)[d], 'alloy_dark', 30))
    return P


def notched_wheel(R, width, rim_r, face, d, count=9):
    """A deep-lipped alloy: a flat ring set well back, notches along its edge, an open middle with the bolts showing."""
    P = [tyre(R, width, rim_r, d)] + rim_barrel(rim_r, width, face, d)
    lr, back = rim_r - .016, .034          # how far the ring stands behind the lip
    dome = spline([(0, face - .072), (.030, face - .071), (.048, face - .064), (.064, face - .042), (.078, face - .030), (.100, face - .028), (.130, face - .029), (.155, face - .033), (.176, face - .040)])
    n = (48, 28, 16)[d]
    P.append(lathe([(rim_r - .014, face - .020), (lr, face - .024), (lr - .001, face - back - .008)], n, 'alloy_bright', 30))
    if d == 2:
        P.append(lathe([(lr, face - back - .006), (.10, face - .028), (.06, face - .046), (.045, face - .07)], 16, 'alloy', 60)); P.append(lathe([(.045, face - .068), (0, face - .070)], 10, 'alloy_dark', 60))
        return P

    def hole(p):
        r = np.hypot(p[:, 1], p[:, 2]); g = np.arctan2(p[:, 2], p[:, 1]); step = 2 * np.pi / count
        u = np.abs((g % step - step / 2) * r)
        return smax(r - (lr - .006), smax(u - .029, .114 + 9.0 * u * u - r, .012), .006)
    rings = [.0, .020, .034, .044, .052, .060, .068, .078, .098, .118, .132, .146, .158, lr] if d == 0 else [.0, .030, .048, .062, .078, .105, .122, .145, lr]
    P += pierced(dome, rings, (90, 45)[d], hole, .009 if d == 0 else .013, count, deep=.030)
    P.append(lathe([(lr, face - .078), (.05, face - .078)], n, 'gap', 30))
    P.append(lathe([(.024, float(dome(.024)) + .0006), (0, float(dome(0)) + .0006)], (20, 10)[d], 'gap', 30))
    for a in np.arange(4) * np.pi / 2 + .4:
        P.append(lathe([(.0085, -.004), (.0085, .010), (.006, .013), (0, .013)], (6, 5)[d], 'steel', 40).moved((float(dome(.036)), np.cos(a) * .036, np.sin(a) * .036)))
    return P


def star_wheel(R, width, rim_r, face, d, spokes=5):
    """Broad, flat spokes that narrow a little towards the rim, under a big plain cap; small bolts where they meet the rim."""
    P = [tyre(R, width, rim_r, d)] + rim_barrel(rim_r, width, face, d, 'alloy', 'alloy_dark')
    lr = rim_r - .014
    dome = spline([(0, face - .006), (.050, face - .007), (.075, face - .010), (.105, face - .014), (.130, face - .021), (.152, face - .028)])

    def hole(p):
        r = np.hypot(p[:, 1], p[:, 2]); g = np.arctan2(p[:, 2], p[:, 1]); step = 2 * np.pi / spokes
        t = (g + step / 2) % step - step / 2
        return smax(smax(r - (lr - .009), .080 - r, .010), .037 - .16 * np.maximum(r - .075, 0) - np.abs(np.sin(t)) * r, .008)
    if d == 2:
        P.append(lathe([(lr, face - .040), (0, face - .040)], 16, 'gap', 30))
        for a in np.arange(spokes) * 2 * np.pi / spokes:
            c, q = np.array([np.cos(a), np.sin(a)]), np.array([-np.sin(a), np.cos(a)])
            v = [c * .05 - q * .036, c * .05 + q * .036, c * lr + q * .024, c * lr - q * .024]
            P.append(flat(np.array(v), lambda Q: np.stack([dome(np.hypot(Q[:, 0], Q[:, 1])), Q[:, 0], Q[:, 1]], 1), 'alloy', (1, 0, 0)))
        P.append(lathe([(.080, float(dome(.08))), (0, face - .004)], 12, 'alloy', 60))
        return P
    P += pierced(dome, [.0, .040, .066, .076, .086, .098, .112, .126, .138, lr] if d == 0 else [.0, .05, .076, .090, .108, .126, .140, lr], (90, 45)[d], hole, .008 if d == 0 else .012, spokes, deep=.030)
    P.append(lathe([(lr, face - .066), (.03, face - .066)], 40, 'gap', 30))
    P.append(lathe([(.0700, float(dome(.070)) + .0002), (.0690, float(dome(.069)) + .0055), (.0660, float(dome(.066)) + .0070), (0, float(dome(0)) + .0085)], (44, 24)[d], 'alloy', 40))
    if d == 0:
        P.append(lathe([(.0725, float(dome(.0725)) + .0005), (.0698, float(dome(.0698)) + .0005)], 44, 'gap', 60))
        for a in np.arange(spokes) * 2 * np.pi / spokes:
            for b in (-.075, .075):
                P.append(_stud((float(dome(.142)), np.cos(a + b) * .142, np.sin(a + b) * .142), .0032, .0025))
    return P


def petal_wheel(R, width, rim_r, face, d, inner=.146, back=.050, spokes=5, grey=1.):
    """A forged wheel: a polished, stepped dish, and deep in it a black heart of petals that widen outwards.
    inner: radius of the heart, back: how far it stands behind the edge of the lip, grey: how much lighter than black
    the petals are, to be told from the hollow behind them."""
    P = _petals(R, width, rim_r, face, d, inner, back, spokes)
    for p in P:
        if p.mat in ('gloss_black', 'trim') and grey != 1:
            shaded_by(p, grey)
    return P


def _petals(R, width, rim_r, face, d, inner, back, spokes):
    P = [tyre(R, width, rim_r, d)]
    n = (48, 28, 16)[d]
    r, f = rim_r, face - back
    P.append(lathe([(r - .002, face - .010), (r + .0045, face - .004), (r + .004, face), (r - .003, face - .001), (r - .011, face - .006), (r - .020, face - back * .42), (r - .030, face - back * .52),
                    (inner + .010, f + .004), (inner + .002, f - .002), (inner, f - .010)], n, 'alloy_bright', 24))
    if d < 2:
        P.append(lathe([(r + .003, -width * .5), (r - .015, -width * .5 + .012), (r - .015, face - .03)][::-1], n, 'alloy_dark', 30).flipped())
    P.append(lathe([(inner, f - .052), (0, f - .052)], n, 'gap', 30))
    P.append(lathe([(inner, f - .008), (inner - .001, f - .052)], n, 'gap', 30))
    dome = spline([(0, f + .006), (.034, f + .005), (.050, f - .001), (.080, f - .010), (.115, f - .010), (inner, f - .006)])
    half = lambda q: .0150 + .31 * np.maximum(q - .046, 0)
    if d == 2:
        for a in np.arange(spokes) * 2 * np.pi / spokes:
            c, q = np.array([np.cos(a), np.sin(a)]), np.array([-np.sin(a), np.cos(a)])
            v = [c * .03 - q * .016, c * .03 + q * .016, c * (inner - .004) + q * half(inner), c * (inner - .004) - q * half(inner)]
            P.append(flat(np.array(v), lambda Q: np.stack([dome(np.hypot(Q[:, 0], Q[:, 1])), Q[:, 0], Q[:, 1]], 1), 'gloss_black', (1, 0, 0)))
        P.append(lathe([(.036, f), (0, f + .010)], 10, 'gloss_black', 60))
        return P

    def hole(p):
        q = np.hypot(p[:, 1], p[:, 2]); g = np.arctan2(p[:, 2], p[:, 1]); step = 2 * np.pi / spokes
        t = (g + step / 2) % step - step / 2
        across = smax(half(q) - np.abs(np.sin(t)) * q, .052 - q, .008)
        return smax(q - (inner - .005), across, .010)
    P += pierced(dome, [.0, .020, .034, .044, .054, .066, .080, .096, .112, .128, inner - .006, inner + .004] if d == 0 else [.0, .034, .054, .075, .100, .125, inner + .004], (100, 50)[d], hole, .008 if d == 0 else .012, spokes, 'gloss_black', 'gloss_black', .034)
    # A rib down the middle of every petal, a plain cap, and the five nuts between the petals.
    for a in np.arange(spokes) * 2 * np.pi / spokes:
        c = np.array([0, np.cos(a), np.sin(a)])
        if d == 0:
            q = np.array([.050, .080, .110, inner - .010])
            P.append(bar([(-.0065, -.003), (.0065, -.003), (.0035, .0030), (-.0035, .0030)], c * q[:, None] + np.array([1, 0, 0]) * (dome(q) - .0005)[:, None], 'gloss_black', up=(1, 0, 0), angle=50, caps=False, scale=[.7, 1, 1.3, 1.6]))
        b = a + np.pi / spokes
        P.append(lathe([(.0095, -.020), (.0095, .004), (.007, .007), (0, .007)], (6, 5)[d], 'trim', 40).moved((float(f) - .002, np.cos(b) * .058, np.sin(b) * .058)))
    P.append(lathe([(.033, f + .003), (.0325, f + .013), (.030, f + .0155), (0, f + .017)], (32, 16)[d], 'trim', 40))
    return P


def split_wheel(R, width, rim_r, face, d, inner=.165, back=.045, spokes=5):
    """A three-piece racing wheel: a polished, stepped lip with a ring of bolts, in it a plain star, and one big nut in the middle.
    inner: radius of the star, back: how far it stands behind the edge of the lip."""
    P = [tyre(R, width, rim_r, d)]
    n = (48, 28, 16)[d]
    r, f = rim_r, face - back
    P.append(lathe([(r - .002, face - .010), (r + .0045, face - .004), (r + .004, face), (r - .003, face - .001), (r - .010, face - .006), (r - .014, face - back * .55), (r - .022, face - back * .75),
                    (inner + .004, f + .003), (inner - .003, f - .003), (inner - .004, f - .012)], n, 'alloy_bright', 24))
    if d < 2:
        P.append(lathe([(r + .003, -width * .5), (r - .015, -width * .5 + .012), (r - .015, face - back - .010)][::-1], n, 'alloy_dark', 30).flipped())
    P.append(lathe([(inner - .003, f - .064), (0, f - .064)], n, 'gap', 30))
    P.append(lathe([(inner - .003, f - .008), (inner - .004, f - .064)], n, 'gap', 30))
    dome = spline([(0, f + .010), (.045, f + .010), (.070, f + .006), (.110, f - .001), (inner, f - .006)])
    half = lambda q: .046 - .24 * np.maximum(q - .060, 0)
    if d == 2:
        for a in np.arange(spokes) * 2 * np.pi / spokes:
            c, q = np.array([np.cos(a), np.sin(a)]), np.array([-np.sin(a), np.cos(a)])
            v = [c * .04 - q * .040, c * .04 + q * .040, c * inner + q * .020, c * inner - q * .020]
            P.append(flat(np.array(v), lambda Q: np.stack([dome(np.hypot(Q[:, 0], Q[:, 1])), Q[:, 0], Q[:, 1]], 1), 'alloy', (1, 0, 0)))
        P.append(lathe([(.060, float(dome(.06)) + .001), (0, f + .014)], 10, 'alloy', 60))
        return P

    def hole(p):
        q = np.hypot(p[:, 1], p[:, 2]); g = np.arctan2(p[:, 2], p[:, 1]); step = 2 * np.pi / spokes
        t = (g + step / 2) % step - step / 2
        return smax(smax(q - (inner - .008), half(q) - np.abs(np.sin(t)) * q, .010), .070 - q, .006)
    P += pierced(dome, [.0, .030, .050, .064, .076, .090, .105, .122, .140, inner - .002] if d == 0 else [.0, .050, .070, .090, .115, .140, inner - .002], (100, 50)[d], hole, .008 if d == 0 else .012, spokes, deep=.036)
    P.append(lathe([(.046, f + .010), (.045, f + .016), (.034, f + .017), (.033, f + .030), (.030, f + .032), (.021, f + .032), (.020, f + .012), (0, f + .012)], (30, 16)[d], 'alloy_dark', 35))
    if d == 0:
        for a in (np.arange(20) + .5) * 2 * np.pi / 20:
            P.append(_stud((f + .0045, np.cos(a) * (inner + .012), np.sin(a) * (inner + .012)), .0048, .0045))
    return P


def web_wheel(R, width, rim_r, face, d, spokes=5):
    """A large wheel of thin spokes: each runs out from the middle, forks half way and meets the rim in two places."""
    P = [tyre(R, width, rim_r, d)] + rim_barrel(rim_r, width, face, d, 'wheel_grey', 'gap', rim_r - .010)
    lr = rim_r - .010
    n = (40, 24, 12)[d]
    P.append(lathe([(lr, face - .085), (0, face - .085)], n, 'gap', 30))
    dome = spline([(0, face - .026), (.05, face - .024), (rim_r * .5, face - .020), (lr, face - .008)])
    fork, out = rim_r * .50, 2 * np.pi / spokes * .27
    q = [(-.55, -.022), (-.72, -.004), (-.40, .003), (.40, .003), (.72, -.004), (.55, -.022)] if d < 2 else [(-.6, 0), (.6, 0)]
    def spoke(r, t, w):
        r, t, w = (np.array(v, float) for v in (r, t, w))
        path = np.stack([dome(r) - .001, np.cos(t) * r, np.sin(t) * r], 1)
        return bar([(a * .016, b) for a, b in q], path, 'wheel_grey', up=(1, 0, 0), angle=28, scale=list(w), caps=d < 2)
    for a in np.arange(spokes) * 2 * np.pi / spokes:
        P.append(spoke([.034, fork * .7, fork + .004], [a, a, a], [1.7, 1.25, 1.35]))
        for sg in (-1, 1):
            P.append(spoke([fork - .006, fork + (lr - fork) * .30, lr - .030, lr + .002], [a + sg * .02, a + sg * out * .62, a + sg * out * .98, a + sg * out], [1.0, .85, .85, 1.15]))
            if d == 0:                       # the cross piece that closes the web near the rim
                P.append(spoke([lr - .034, lr + .002], [a + sg * out * .98, a + sg * (out + .20)], [.7, .6]))
    P.append(lathe([(.052, face - .040), (.050, face - .018), (.044, face - .012), (.028, face - .010), (.026, face - .004), (0, face - .003)], (30, 16, 8)[d], 'wheel_grey', 35))
    return P


def well(arch_r, arch_y, z, x_in, F, d, floor=.168, back=.012):
    """The inside of a wheel arch: roof, and the wall towards the engine or boot. F: the car's outside, which the roof stays behind."""
    n = (22, 12, 6)[d]
    a = np.linspace(0, np.pi, n)
    q = np.concatenate([[[arch_r, floor]], np.stack([np.cos(a) * arch_r, arch_y + np.sin(a) * arch_r], 1), [[-arch_r, floor]]])
    xs = np.linspace(x_in, 1.0, 107)
    outside = np.stack([F(np.stack([np.full(len(q), x), np.maximum(q[:, 1], .24), z + q[:, 0]], 1)) < 0 for x in xs])
    x_out = np.array([xs[max(np.where(outside[:, k])[0].max() if outside[:, k].any() else 0, 1)] - back for k in range(len(q))])
    V = np.concatenate([np.stack([x, q[:, 1], z + q[:, 0]], 1) for x in (np.full(len(q), x_in), x_out)])
    m = len(q)
    T = []
    for i in range(m - 1):
        T += [[i, i + 1, m + i + 1], [i, m + i + 1, m + i]]
    roof = shaded(V, np.array(T), 'liner', 50)
    wall = flat(q, lambda Q: np.stack([np.full(len(Q), x_in), Q[:, 1], z + Q[:, 0]], 1), 'liner', (1, 0, 0))
    mid = np.array([x_in, arch_y, z])
    if np.sum(np.einsum('ij,ij->i', roof.N[:, 1:], (mid - roof.V)[:, 1:])) < 0:
        roof = roof.flipped()
    return [roof, wall]


# ---------------------------------------------------------------- lamps
def shaded_by(p, k):
    """The piece lighter or darker than its material, by the factor k."""
    p.C = np.full((len(p.V), 3), float(k))
    return p


def clear_cover(p):
    """A lamp cover without flutes: all of it takes one clear spot of the pattern the game lays over lenses."""
    p.UV = np.tile([.0, .0174], (len(p.V), 1))
    return p


def chamber(p, cx, cy, half_w, half_h, clear=False):
    """Makes a flat piece a coloured lamp's lens: the game draws prisms, bowl and bulb behind it (shaders/car_lamp.gdshader)
    and needs to know where the middle of the chamber is and how big. clear: colourless, though it may shine in colour."""
    x = p.V[:, 0]
    p.UV = np.stack([x - np.where(x < 0, -cx, cx), p.V[:, 1] - cy], 1)
    p.C = np.tile([1., half_w * 2, half_h * 2, 0. if clear else 1.], (len(p.V), 1))
    return p


def round_lamp(c, r, depth, d, mat='lamp', bulge=.010, bezel='trim', stripes=True):
    """A round headlamp: bowl, bulb with its shield, domed glass, rim. Faces forward."""
    n = (32, 18, 10)[d]
    c = np.array(c, float)
    k = np.linspace(1, 0, 6 if d == 0 else 3)
    to = rot('y', 90)           # the axis from x to -z: x forward
    P = []
    if d < 2:
        P.append(lathe([(r * t + 1e-4 * (t == 0), -depth * (1 - t * t)) for t in k], n, mat, 60))
        P.append(lathe([(r * .17, -depth * .92), (r * .17, -depth * .35), (r * .12, -depth * .28), (0, -depth * .27)], 12, 'chrome', 40))
        P.append(lathe([(r * t, bulge * (1 - t * t)) for t in np.linspace(1, 0, 5 if d == 0 else 3)], n, 'lens', 70))
    else:
        P.append(lathe([(r, 0), (0, bulge)], n, mat, 70))
    if d == 0:
        P.append(lathe([(r + .007, -.014), (r + .007, .003), (r + .0045, .0055), (r + .001, .004), (r - .001, -.004)], n, bezel, 35))
        for p in P:
            if p.mat == 'lens':
                p.UV = p.V[:, [2, 1]].copy()
    return [_face_out(p).turned(to).moved(c) for p in P]


def _face_out(p):
    """Bowls are seen from the front: turn anything whose average normal points back."""
    return p if (p.N[:, 0]).mean() >= 0 else p.flipped()


def bowl(cx, cy, rx, ry, z, depth, mat, d, at=None, power=2.6):
    """A squarish reflector bowl facing forward (depth above zero) or back (below zero)."""
    na, nr = ((28, 5), (16, 3), (8, 2))[d]
    a = np.arange(na) * 2 * np.pi / na
    ca, sa = np.cos(a), np.sin(a)
    q = (np.abs(ca) ** power + np.abs(sa) ** power) ** (-1 / power)
    V = [[cx, cy, z + depth]]
    for t in np.linspace(0, 1, nr + 1)[1:]:
        V += [[cx + rx * t * ca[i] * (1 + (q[i] - 1) * t), cy + ry * t * sa[i] * (1 + (q[i] - 1) * t), z + depth * (1 - t * t)] for i in range(na)]
    T = [[0, 1 + i, 1 + (i + 1) % na] for i in range(na)]
    for k in range(nr - 1):
        for i in range(na):
            j = (i + 1) % na; b = 1 + k * na
            T += [[b + i, b + na + i, b + na + j], [b + i, b + na + j, b + j]]
    p = shaded(np.array(V), np.array(T), mat, 70)
    if (p.N[:, 2].mean() > 0) == (depth > 0):
        p = p.flipped()
    p.UV = p.V[:, [0, 1]].copy()
    return p


def ahead(F, x, y, z0, z1):
    """Where the surface F = 0 lies in front of (x, y), looking from z0 towards z1."""
    x, y = np.broadcast_arrays(np.asarray(x, float), np.asarray(y, float))
    at = lambda z: F(np.stack([x.ravel(), y.ravel(), z], 1))
    a, b = np.full(x.size, float(z0)), np.full(x.size, float(z1))
    for z in np.linspace(z0, z1, 41)[1:]:
        k = (at(np.full(x.size, z)) > 0) & (a == a)
        a = np.where(k & (np.abs(z - z0) > np.abs(a - z0)) & (np.abs(a - z) <= abs(z1 - z0) / 40 * 1.01), z, a)
    b = a + (z1 - z0) / 40
    for _ in range(24):
        m = (a + b) / 2; out = at(m) > 0
        a, b = np.where(out, m, a), np.where(out, b, m)
    return a.reshape(x.shape)


# ---------------------------------------------------------------- inside
def seat(x, y, z, d, mat='cloth', lean=22, head=True, wide=.50, high=.60):
    """A front seat. (x, y, z): middle of the cushion's rear edge."""
    tol, lmin, cell = ((.004, .035, .05), (.009, .05, .07), (.02, .1, .12))[d]
    a = np.radians(lean)
    up, back = np.array([0, np.cos(a), np.sin(a)]), np.array([0, -np.sin(a), np.cos(a)])

    def F(P):
        q = P - np.array([x, y, z])
        cush = rbox(q, (0, -.045, -.24), (wide / 2, .075, .27), .05) + .022 * np.exp(-(q[:, 0] / .13) ** 2) * (q[:, 1] > -.05)
        u, b, w = q @ up, q @ back, q[:, 0]
        width = wide / 2 - .045 * smooth(.38, .66, u)
        g = np.stack([np.abs(w) - width + .045, np.abs(u - high / 2) - high / 2 + .045, np.abs(b - .03 - .02 * (np.abs(w) / .2) ** 2 * -1) - .055 + .045], 1)
        bk = np.linalg.norm(np.maximum(g, 0), axis=1) + np.minimum(g.max(1), 0) - .045
        return smin(cush, bk, .03)
    out = [solid(F, (x - .32, y - .18, z - .6), (x + .32, y + .9, z + .55), cell, mat, tol, lmin)]
    if head:
        # A cushion of its own on two posts: smaller than the back, so it needs a finer grid.
        mid = np.array([x, y, z]) + up * (high + .098) + back * .022

        def H(P):
            q = P - mid
            g = np.abs(np.stack([q[:, 0] / .128, q @ up / .080, q @ back / .046], 1))
            return ((g ** 3).sum(1) ** (1 / 3) - 1) * .046
        out.append(solid(H, mid - (.16, .13, .12), mid + (.16, .13, .12), (.03, .04, .06)[d], mat, (.0012, .004, .01)[d], (.014, .03, .06)[d]))
        if d == 0:
            for sx in (-.055, .055):
                foot = np.array([x + sx, y, z]) + back * .022
                out.append(bar([(-.005, -.005), (.005, -.005), (.005, .005), (-.005, .005)], [foot + up * (high - .03), foot + up * (high + .05)], 'chrome', up=(1, 0, 0)))
    return out


def bench(y, z, width, d, mat='cloth', high=.50, lean=24):
    tol, lmin, cell = ((.005, .04, .055), (.009, .06, .07), (.02, .12, .14))[d]
    a = np.radians(lean)
    up, back = np.array([0, np.cos(a), np.sin(a)]), np.array([0, -np.sin(a), np.cos(a)])

    def F(P):
        q = P - np.array([0, y, z])
        dip = .018 * (np.cos(np.clip(np.abs(q[:, 0]) / (width / 2), 0, 1) * 2 * np.pi - np.pi) + 1) * .5
        cush = rbox(q, (0, -.05, -.23), (width / 2, .08, .26), .05) + dip
        g = np.stack([np.abs(q[:, 0]) - width / 2 + .05, np.abs(q @ up - high / 2) - high / 2 + .05, np.abs(q @ back - .04) - .07 + .05], 1)
        return smin(cush, np.linalg.norm(np.maximum(g, 0), axis=1) + np.minimum(g.max(1), 0) - .05 + dip, .03)
    return [solid(F, (-width / 2 - .05, y - .2, z - .55), (width / 2 + .05, y + .65, z + .4), cell, mat, tol, lmin)]


def steering_wheel(c, r, tilt, d, spokes=3):
    """tilt: degrees the wheel leans forward from upright."""
    n, m = ((36, 8), (20, 5), (10, 3))[d]
    a = np.linspace(0, 2 * np.pi, n, endpoint=False)
    b = np.linspace(0, 2 * np.pi, m, endpoint=False)
    V = np.stack([((r + .0135 * np.cos(b)[None]) * np.cos(a)[:, None]), ((r + .0135 * np.cos(b)[None]) * np.sin(a)[:, None]), np.broadcast_to(.0135 * np.sin(b), (n, m))], -1).reshape(-1, 3)
    T = []
    for i in range(n):
        for j in range(m):
            i1, j1 = (i + 1) % n, (j + 1) % m
            T += [[i * m + j, i1 * m + j, i1 * m + j1], [i * m + j, i1 * m + j1, i * m + j1]]
    P = [shaded(V, np.array(T), 'leather', 80)]
    if d < 2:
        for g in ([-90, 0, 180] if spokes == 3 else [-35, -145, 35, 145]):
            u = np.array([np.cos(np.radians(g)), np.sin(np.radians(g)), 0])
            P.append(bar([(-.02, -.005), (.02, -.005), (.02, .005), (-.02, .005)], [u * .03 + (0, 0, -.018), u * (r - .008)], 'leather', up=(0, 0, 1)))
        P.append(box((0, 0, -.014), (.13, .11, .035), 'leather', .012))
        P.append(lathe([(.03, 0), (.03, .22), (0, .22)], 10, 'dash', 30).turned(rot('y', 90)))
    return [p.turned(rot('x', -tilt)).moved(c) for p in P]


def dashboard(y, z, width, drv, d, depth=.36, tall=.26):
    """drv: x of the driver (left-hand drive: below zero)."""
    tol, lmin, cell = ((.003, .03, .06), (.006, .06, .08), (.02, .1, .1))[d]

    def F(P):
        f = rbox(P, (0, y - tall / 2, z), (width / 2, tall / 2, depth / 2), .035)
        f = smax(f, (P[:, 1] - y + .05) * .8 + (P[:, 2] - z) * .55 - .055, .03)
        hood = rbox(P, (drv, y + .012, z + .02), (.19, .055, .13), .03)
        f = smin(f, hood, .03)
        return np.minimum(f, rbox(P, (0, y - tall, z + .16), (.115, .16, .14), .02))
    P = [solid(F, (-width / 2 - .05, y - .5, z - .3), (width / 2 + .05, y + .12, z + .4), cell, 'dash', tol, lmin)]
    if d == 0:
        for k, (dx, r) in enumerate(((-.075, .045), (.075, .045), (0, .022))):
            P.append(lathe([(r, 0), (r - .002, .002), (0, .002)], 20, 'gauge' if k < 3 else 'dash', 30).turned(rot('y', -90)).moved((drv + dx, y + .012, z + .1505)))
        for gx in (-width / 2 + .12, width / 2 - .12, -.06, .06):
            P.append(box((gx, y - .055, z + .135), (.10, .045, .02), 'trim', .004))
    return P


def cowl(ws, y, back, half, d):
    """The shelf between dashboard and windscreen. ws(x, y): where the windscreen stands. Without it one looks past the
    dashboard onto the inside of the bonnet."""
    x = np.linspace(-half, half, 9)
    front = np.stack([x, ws(x, np.full(9, y)) + .012], 1)
    q = np.concatenate([front, [[half, back], [-half, back]]])
    return [flat(q, lambda Q: np.stack([Q[:, 0], np.full(len(Q), y), Q[:, 1]], 1), 'dash', (0, 1, 0))]


def shelf(F, y, front, half, d):
    """The parcel shelf: from the back of the rear seat to just inside the rear window, at the height of its lower edge.
    Hides what lies under that edge, which shows through the glass as torn paint."""
    x = np.linspace(-half, half, (17, 9, 5)[d])
    z0, z1 = np.full(len(x), front), np.full(len(x), front + 1.5)
    for _ in range(22):         # where the body ends at this height
        m = (z0 + z1) / 2
        inside = F(np.stack([x, np.full(len(x), y), m], 1)) < 0
        z0, z1 = np.where(inside, m, z0), np.where(inside, z1, m)
    q = np.concatenate([np.stack([x, z0 - .012], 1), [[half, front], [-half, front]]])
    top = flat(q, lambda Q: np.stack([Q[:, 0], np.full(len(Q), y), Q[:, 1]], 1), 'dash', (0, 1, 0))
    return [top, box((0, y - .031, front + .01), (half * 2, .06, .02), 'dash')]


def cabin(F, floor, z0, z1, belt, half, d):
    """Floor, bulkheads and tunnel: closes the inside so that nothing can be seen through."""
    P = [box((0, floor - .02, (z0 + z1) / 2), (half * 2, .04, z1 - z0), 'carpet')]
    if d < 2:
        P.append(box((0, floor + .06, (z0 + z1) / 2), (.22, .16, z1 - z0 - .1), 'carpet', .05))
    P.append(box((0, (floor + belt) / 2, z0 - .01), (half * 2, belt - floor, .02), 'dash'))
    return P


# ---------------------------------------------------------------- outside
def wiper(a, b, arm_from, lift, d):
    """A blade from a to b on the glass, with its arm. lift: the way off the glass."""
    a, b, c, u = (np.array(v, float) for v in (a, b, arm_from, lift))
    u = u / np.linalg.norm(u)
    m = (a + b) / 2
    sec = [(-.003, -.004), (.003, -.004), (.002, .004), (-.002, .004)]
    P = [bar(sec, [a + u * .006, m + u * .007, b + u * .006], 'rubber', up=u)]
    if d == 0:
        P.append(bar([(-.0055, -.002), (.0055, -.002), (.004, .003), (-.004, .003)], [a * .75 + b * .25 + u * .014, m + u * .019, a * .25 + b * .75 + u * .014], 'trim', up=u))
        P.append(bar([(-.007, -.003), (.007, -.003), (.005, .004), (-.005, .004)], [c + u * .012, c * .7 + m * .3 + u * .022, m + u * .024], 'trim', up=u, scale=[1.2, 1, .7]))
        P.append(box(c + u * .008, (.026, .02, .026), 'trim', .006))
    return P


def plate(c, w, h, mat, back, tilt=0, frame=True, d=0):
    """A number plate facing forward or back. The game writes the number."""
    P = [box((0, 0, 0), (w, h, .004), mat, .0015)]
    if frame and d == 0:
        P.append(box((0, 0, .005), (w + .012, h + .012, .008), 'trim', .002))
    R = rot('x', tilt) if not back else rot('x', -tilt) @ rot('y', 180)
    return [p.turned(R).moved(c) for p in P]


def tailpipe(c, r, length, d, mat='pipe', tilt=3):
    n = (24, 12, 6)[d]
    p = [lathe([(r - .003, -.05), (r - .003, -.002), (r - .0015, 0), (r, -.002), (r, -length)][::-1], n, mat, 40)]
    p.append(lathe([(r - .003, -.05), (0, -.05)], n, 'gap', 30))
    return [q.turned(rot('y', -90)).turned(rot('x', tilt)).moved(c) for q in p]


def handle(c, w, h, out, mat, d, tilt=0):
    """A flap handle in the door's side."""
    return [box(c, (out * 2, h, w), mat, min(.006, out * .8, h * .3), rot('z', tilt), seg=2 if d == 0 else 1)]


def antenna(c, length, lean, d):
    a = np.radians(lean)
    c = np.array(c, float)
    t = c + np.array([0, np.cos(a), np.sin(a)]) * length
    P = [bar(ring(6 if d == 0 else 3, .0016), [c, (c + t) / 2, t], 'trim', up=(1, 0, 0), scale=[1.5, 1, .7])]
    if d == 0:
        P.append(lathe([(.014, 0), (.010, .012), (.004, .03), (0, .03)], 12, 'rubber', 50).turned(rot('z', 90)).moved(c - (0, .004, 0)))
    return P


def underbody(d, z0, z1, y, pipe_x, pipe_to, axles):
    """What hangs under the floor: exhaust with its silencers, axles, sump."""
    if d == 2:
        return []
    P = [bar(ring(8, .024), [(pipe_x * .3, y - .015, z0 + .75), (pipe_x * .4, y - .02, 0), (pipe_x * .5, y - .02, z1 - .75), (pipe_x, y - .0, pipe_to - .55)], 'iron', up=(0, 1, 0)),
         box((pipe_x * .4, y - .012, .15), (.22, .10, .42), 'iron', .03), box((pipe_x * .6, y + .07, pipe_to - .30), (.46, .15, .22), 'iron', .05), box((0, y - .0, z0 + .55), (.34, .10, .50), 'under', .04)]
    for z in axles:
        P.append(bar(ring(8, .028), [(-.62, .29, z), (0, .27, z), (.62, .29, z)], 'under', up=(0, 1, 0)))
    return P
