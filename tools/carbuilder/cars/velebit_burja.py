"""Velebit Burja: a very low electric car with the cabin far forward, hollow dark flanks, a big fixed wing and a tall diffuser."""
import numpy as np
from shape import *
from mesh import *
from parts import *
from coach import *

NAME = 'velebit_burja'
WB = 1.3725
TYRE, TYRE_R = .350, .364

# ---------------------------------------------------------------- lines of the body, front to back
wide = spline([(-2.45, .80), (-2.2, .868), (-1.913, .925), (-1.65, .965), (-1.37, .985), (-1.05, .974), (-.7, .955), (-.3, .944), (.2, .950), (.6, .970), (1.0, .988), (1.37, .993), (1.65, .984), (1.85, .957), (2.0, .915), (2.25, .82)])
centre = spline([(-2.47, .385), (-2.40, .440), (-2.30, .490), (-2.15, .540), (-1.95, .590), (-1.7, .640), (-1.4, .700), (-1.1, .765), (-.95, .795), (-.5, .82), (.5, .85), (1.5, .848), (2.05, .846)])
crest = spline([(-2.45, .400), (-2.30, .470), (-2.1, .548), (-1.9, .640), (-1.737, .722), (-1.55, .788), (-1.35, .822), (-1.15, .822), (-.95, .795), (-.8, .770), (-.3, .780), (.1, .802), (.4, .842), (.7, .888), (1.0, .915), (1.4, .932), (1.75, .930), (1.95, .915), (2.2, .89)])
roof = spline([(-.45, 1.055), (-.30, 1.112), (-.07, 1.174), (.1, 1.197), (.3, 1.206), (.55, 1.201), (.9, 1.174), (1.2, 1.123), (1.5, 1.048), (1.75, .968), (1.95, .890), (2.1, .82)])
taper = spline([(-1.0, 0), (-.3, 0), (.2, 0), (.5, .010), (.86, .036), (1.2, .092), (1.6, .175), (2.0, .26)])
_back = spline([(.10, 2.062), (.20, 2.127), (.35, 2.207), (.48, 2.234), (.62, 2.216), (.72, 2.150), (.76, 2.105), (.80, 2.055), (.86, 2.022), (.93, 1.995)])
_rf, _rr = low_arch(.374, .718, .350, -WB + .012, square=2.12), low_arch(.378, .743, .364, WB, square=2.1)
_side = lambda q, r: seen(rounded(q, r), SIDE)
# The hollow in the flank, the blade in front of it, and the strip that leads from it to the rear wheel.
HOLLOW = rounded([(.648, .580), (.548, .574), (.418, .642), (.270, .681), (.095, .702), (-.090, .697), (-.40, .660), (-.72, .636), (-.945, .618), (-.945, .268), (-.55, .283), (-.10, .308), (.144, .340), (.40, .410), (.650, .484)], [.006, .03, .2, .3, .3, .3, 1, 1, .01, .01, 1, .4, .3, .3, .006])
BLADE = rounded([(-.752, .634), (-.712, .527), (-.590, .382), (-.583, .287), (-.955, .270), (-.880, .40), (-.896, .548), (-.970, .616)], [.01, .04, .05, .01, .01, .06, .06, .01])
_hollow = seen(HOLLOW, SIDE)
_blade = seen(BLADE, SIDE)


def side_w(z, y):
    u, v = smax(y - .60, 0 * y, .10), np.maximum(.50 - y, 0)
    return wide(z) - .16 * u - .42 * v * v


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    w = side_w(z, y)
    m = smooth(.30, .74, x)
    top = centre(z) * (1 - m) + crest(z) * m - .9 * np.maximum(x - .80, 0) ** 2
    top = top - .022 * np.exp(-((x - .50) / .10) ** 2) * smooth(-2.2, -1.9, z) * smooth(-.9, -1.3, z)
    r = .16 + .06 * smooth(.2, .9, z)
    f = smax((x - w) * .97, (y - top) * .93, r)
    nose = -2.427 + .38 * x ** 2 + .28 * x ** 6 + .06 * np.maximum(.36 - y, 0)
    f = smax(f, (nose - z) * .93, .05)
    f = smax(f, (z - _back(y) + .25 * x ** 2) * .95, .022)
    low = .110 + .060 * smooth(1.55, 1.80, z) + .02 * smooth(-1.9, -2.3, z)
    f = smax(f, low - y, .03)
    # what is taken out of the flank
    d = _hollow(P)
    deep = .085 - .020 * smooth(-.3, .55, z) - .050 * np.exp(-((y - .50) / .14) ** 2) * smooth(-.75, -.2, z)
    f = smax(f, -smax(d, (w - deep) - x, .02), .014)
    return f


def blade(P):
    """The upright blade behind the front wheel: as far out as the body, with air going in behind it."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    w = side_w(z, y) - .004
    return smax(smax(_blade(P), x - w, .010), w - .075 - .10 * smooth(-.75, -.95, z) - x, .008)


def house(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    w = .770 - .62 * (y - .76) - .35 * np.maximum(y - .92, 0) ** 2 - taper(z)
    f = smax((x - w) * .86, (y - roof(z) + .10 * x * x) * .93, .13)
    ws = -1.030 + (y - .761) * 2.12 + .36 * x * x
    f = smax(f, (ws - z) * .43, .04)
    return smax(smax(f, z - 2.02, .02), .60 - y, .02)


def arch(P):
    return np.where(P[:, 2] < 0, _rf(P), _rr(P))


# ---------------------------------------------------------------- outlines
DLO = [rounded([(-.690, .762), (-.46, .888), (-.30, .980), (-.07, 1.060), (.20, 1.086), (.45, 1.083), (.62, 1.066), (.78, 1.035), (.865, .994), (.840, .955), (.65, .915), (.35, .852), (.10, .812), (-.30, .778)], [.008, .6, .4, .4, .5, .5, .4, .15, .012, .03, .5, .6, .6, .8])]
GLASS = [rounded([(-.600, .782), (-.42, .884), (-.27, .966), (-.06, 1.040), (.20, 1.065), (.425, 1.063), (.405, .980), (.340, .874), (.10, .834), (-.30, .800)], [.008, .5, .4, .4, .5, .02, .3, .02, .6, .8])]
WS = rounded([(-.715, .803), (0, .832), (.715, .803), (.560, 1.070), (.42, 1.092), (0, 1.106), (-.42, 1.092), (-.560, 1.070)], [.02, 6, .02, .05, 1, 5, 1, .05])
ROOF = [(.560, -.42), (.535, -.20), (.515, .10), (.50, .50), (.475, .90), (.445, 1.20), (.425, 1.60), (.405, 1.90), (.385, 2.06)]
ROOF = np.array(ROOF + [(-a, b) for a, b in ROOF[::-1]])
REAR = rounded([(.375, .72), (.365, 1.20), (.345, 1.60), (.310, 1.84), (0, 1.86), (-.310, 1.84), (-.345, 1.60), (-.365, 1.20), (-.375, .72), (0, .68)], [.05, 3, 2, .06, 5, .06, 2, 3, .05, 4])
BONNET = [(.735, -.86), (.62, -1.00), (.545, -1.40), (.480, -1.68), (.350, -1.885), (.20, -1.945)]
BONNET = rounded(BONNET + [(-a, b) for a, b in BONNET[::-1]] + [(-.70, -.60), (.70, -.60)], [.02, .2, .6, .3, .08, .1, .1, .08, .3, .6, .2, .02, 0, 0])
LAMP = rounded([(.838, .716), (.859, .663), (.846, .606), (.806, .560), (.733, .508), (.649, .490), (.555, .478), (.431, .470), (.527, .506), (.591, .542), (.674, .620), (.746, .682)], [.012, .03, .04, .05, .08, .3, .5, .003, .3, .1, .15, .15])
MOUTH = [(0, .335), (.20, .343), (.38, .372), (.56, .415), (.70, .427), (.826, .404), (.846, .350), (.836, .296), (.77, .268), (.62, .222), (.47, .160), (.385, .120), (.30, .118), (0, .118)]
MOUTH = rounded(MOUTH + [(-a, b) for a, b in MOUTH[-2:0:-1]], [1, .6, .5, .4, .2, .025, .05, .020, .1, .3, .3, .012, .05, 1, .05, .012, .3, .3, .1, .020, .05, .025, .2, .4, .5, .6])
BED = [(0, .858), (.30, .858), (.50, .915), (.60, .960), (.900, .960), (.835, .82), (.822, .73), (.797, .645), (.70, .655), (.49, .690), (.32, .735), (.15, .757), (0, .760)]
BED = rounded(BED + [(-a, b) for a, b in BED[-2:0:-1]], [1, .1, .1, .02, 0, .05, .1, .015, .1, .3, .3, .3, 1, .3, .3, .3, .1, .015, .1, .05, 0, .02, .1, .1])
LINE = rounded([(.812, .832), (.806, .735), (.782, .674), (.70, .682), (.49, .715), (.345, .752)], [0, .05, .012, .1, .3, 0], closed=False)


def mirror(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    front = np.clip((-.590 - z) / .125, 0, 1)
    a = np.abs(np.stack([(x - .905 + .03 * front) / (.083 - .02 * front ** 2), (y - .885 - .10 * (x - .905)) / (.049 - .012 * front ** 2)], 1))
    f = smax(((a ** 2.8).sum(1) + front ** 3) ** (1 / 2.8) * .049 - .049, z + .590, .010)
    return smin(f, capsule(np.stack([x, y, z], 1), (.735, .795, -.600), (.850, .862, -.625), .015), .015)


def _front(x, y):
    return ahead(body, x, y, -2.7, -1.6)


def _behind(x, y):
    return ahead(body, x, y, 2.5, 1.6)


def _aside(G, z, y):
    """How far out the surface lies at these heights and places along the car."""
    z, y = np.atleast_1d(np.asarray(z, float)), np.atleast_1d(np.asarray(y, float))
    a, b = np.full(len(z), .3), np.full(len(z), 1.1)
    for _ in range(30):
        m = (a + b) / 2; out = G(np.stack([m, y, z], 1)) > 0
        a, b = np.where(out, a, m), np.where(out, m, b)
    return a


def slab(outline, y0, y1, mat):
    """A level plate with this outline (x, z), seen from above."""
    q = np.asarray(outline, float); n = len(q)
    if (q[:, 0] * np.roll(q[:, 1], -1) - np.roll(q[:, 0], -1) * q[:, 1]).sum() < 0:
        q = q[::-1]
    at = lambda y: np.stack([q[:, 0], 0 * q[:, 0] + y, q[:, 1]], 1)
    V = np.concatenate([at(y0), at(y1)])
    T = []
    for k in range(n):
        j = (k + 1) % n; T += [[k, n + k, n + j], [k, n + j, j]]
    side = shaded(V, np.array(T), mat, 30)
    f = V[side.T] if len(side.V) == len(V) else side.V[side.T]
    if ((np.cross(f[:, 1] - f[:, 0], f[:, 2] - f[:, 0]) * (f.mean(1) - V.mean(0)))[:, [0, 2]]).sum() < 0:
        side = side.flipped()
    lay = lambda y: lambda Q: np.stack([Q[:, 0], 0 * Q[:, 0] + y, Q[:, 1]], 1)
    return [side, flat(q, lay(y1), mat, (0, 1, 0)), flat(q, lay(y0), mat, (0, -1, 0))]


def build(d):
    """d: 0 near, 1 middle, 2 far. Returns {node: [pieces]} and the facts the game needs."""
    tol, lmin, cell = DETAIL[d]
    B = []
    add = B.extend
    fine = FINE[d]
    F = lambda P: smin(body(P), house(P), .035)
    s = Shell(F, (-1.05, .05, -2.55), (1.05, 1.3, 2.35), cell, tol, lmin, .14, shade=(.018, .04, None)[d])
    add(open_arches((s,), arch, d, lip=.010))
    X = lambda P: np.abs(P[:, 0])
    edge = (.03, .05, .09)[d]
    # ---- windows
    up = lambda P, N: (X(P) > .38) & (P[:, 1] > .74) & (np.abs(N[:, 0]) > .22)
    front = lambda P, N: (N[:, 2] < -.10) & (P[:, 1] > .74) & (P[:, 2] > -1.075 + (P[:, 1] - .761) * 2.12 + .36 * P[:, 0] ** 2)
    top = lambda P, N: (N[:, 1] > .25) & (P[:, 1] > .80) & (P[:, 2] > -.60)
    ws, rear = seen(WS, FRONT, False), seen(REAR, TOP, False)
    s.cut(ws, 'seal', front, 'body', fine)
    s.cut(seen(ROOF, TOP, False), 'roof', top, 'body', edge)
    for f in DLO:
        s.cut(seen(f, SIDE), 'dlo', up, 'body', min(fine, .04) if d < 2 else fine)
    for g in GLASS:
        s.cut(seen(g, SIDE), 'pane', up, 'dlo', fine)
    s.cut(rear, 'rear', top, 'roof', edge)
    if d < 2:
        s.cut(lambda P: ws(P) + .014, 'pane', front, 'seal', fine)
    else:
        s.name('pane', lambda P, N: P[:, 1] > 0, 'seal')
    s.name('pane', lambda P, N: P[:, 1] > 0, 'rear')
    add([s.part('pane', 'glass', .002 if d < 2 else 0), s.part('roof', 'gloss_black'), s.part('dlo', 'gloss_black')])
    if d < 2:
        add([s.rim('pane', None, 'rubber', .036)]); add(s.raised('seal', 'rubber', .002))
    # ---- bonnet: its middle is dark, with an air outlet across it
    lid = lambda P, N: (N[:, 1] > .3) & (P[:, 2] < -.55)
    s.cut(seen(BONNET, TOP, False), 'bonnet', lid, 'body', edge)
    if d < 2:
        slot = rounded([(-.415, -1.600), (.415, -1.600), (.440, -1.545), (-.440, -1.545)], .015)
        s.cut(seen(slot, TOP, False), 'slot', lid, 'bonnet', (.02, .03)[d], count=1)
        sink = lambda P, N: np.stack([0 * P[:, 0], -.030 * smooth(-1.605, -1.55, P[:, 2]), 0 * P[:, 0]], 1)
        p = s.part('slot', 'gap'); p.V += sink(p.V, None); add([p, s.rim('slot', sink, 'gloss_black')])
    add([s.part('bonnet', 'gloss_black')])
    # ---- flanks
    side = lambda P, N: (X(P) > .55) & (P[:, 1] > .12)
    s.cut(lambda P: _hollow(P) - .007, 'hollow', side, 'body', (.014, .03, .09)[d]); add([s.part('hollow', 'gloss_black')])
    b = solid(blade, (.70, .22, -1.02), (1.02, .68, -.54), (.035, .05, .07)[d], 'gloss_black', (.0010, .003, .008)[d], (.012, .025, .05)[d]); add([b, b.mirrored()])
    strip = _side([(.625, .588), (1.03, .604), (1.03, .515), (.625, .489)], .003)
    s.cut(strip, 'strip', side, 'body', edge); add(s.raised('strip', 'trim', .003) if d < 2 else [s.part('strip', 'trim')])
    if d == 0:
        for sg in (-1, 1):
            z = np.array([.68, .73, .78, .83, .88, .93])
            for a, c in ((.67, .735), (.75, .815), (.83, .93)):
                zz = np.linspace(a, c, 4); y = .543 + .02 * (zz - .67)
                B.append(bar([(-.006, .0), (.006, .0), (.005, .0025), (-.005, .0025)], np.stack([sg * (_aside(body, zz, y) + .003), y, zz], 1), 'steel', up=(sg, 0, 0)))
    s.cut(_side([(1.70, .540), (1.875, .546), (1.872, .614), (1.66, .604)], .004), 'fin', side, 'body', edge); add([s.part('fin', 'gap')])
    s.cut(_side([(-1.69, .566), (-1.835, .472), (-1.845, .350), (-1.74, .240), (-1.60, .24), (-1.60, .566)], [.004, .03, .05, .02, 0, 0]), 'duct', side, 'body', edge); add([s.part('duct', 'gloss_black')])
    if d < 2:
        for sg in (-1, 1):
            q = np.array([(1.735, .545), (1.80, .610)]) if d == 0 else None
            if q is not None:
                B.append(bar([(-.016, -.01), (.016, -.01), (.014, .004), (-.014, .004)], np.stack([sg * _aside(body, q[:, 0], q[:, 1]), q[:, 1], q[:, 0]], 1), 'alloy_dark', up=(sg, 0, 0)))
    sill = lambda P, N: (np.abs(P[:, 2]) < 1.05) & (P[:, 1] < .25) & (X(P) > .6)
    s.cut(lambda P: P[:, 1] - (.150 + .008 * smooth(-1, 1, P[:, 2])), 'sill', sill, 'body', edge); add([s.part('sill', 'trim')])
    # The skirt stands out from it.
    z = np.linspace(-.985, .985, (9, 5, 3)[d]); w = _aside(body, z, 0 * z + .17)
    for sg in (-1, 1):
        k = bar([(-.10, .100), (.022, .100), (.024, .108), (-.02, .120), (-.10, .120)] if sg > 0 else [(-.022, .100), (.10, .100), (.10, .120), (.02, .120), (-.024, .108)], np.stack([sg * w, 0 * z, z], 1)[::-1], 'trim', angle=35); B.append(k)
    # ---- shut lines
    if d == 0:
        gap = lambda line, view, where, only='body', **k: add(s.gap(line, view, where, only=only, **k))
        doors = lambda P, N: (np.abs(N[:, 0]) > .15) & (X(P) > .5) & (P[:, 1] > .16)
        gap(rounded([(.640, .990), (.560, .860), (.500, .795), (.432, .645)], [0, .2, .2, 0], closed=False), SIDE, doors)
        gap(rounded([(.350, .385), (.258, .160)], 0, closed=False), SIDE, doors)
        gap(rounded([(-.735, .786), (-.86, .706), (-.990, .612)], [0, .4, 0], closed=False), SIDE, doors)
    # ---- nose
    nose = lambda P, N: (N[:, 2] < -.25) & (P[:, 2] < -1.75)
    s.cut(seen(MOUTH, FRONT, False), 'mouth', nose, 'body', (.02, .04, .08)[d], count=1)
    if d < 2:
        # The paint curls in over the lower corners, from a point near the middle up to the sides.
        curl = s.rim('mouth', (0, 0, .13), 'paint'); c = curl.V[curl.T].mean(1); k = (np.abs(c[:, 0]) > .39) & (c[:, 1] < .30)
        dark = curl.copy(); dark.mat, dark.T, curl.T = 'gloss_black', curl.T[~k], curl.T[k]
        add([s.part('mouth', 'gap', (0, 0, .13)), curl, dark])
        for sg in (-1, 1):
            q = [(.836, .392), (.836, .318), (.60, .280), (.40, .288), (.20, .300), (.20, .345), (.40, .378), (.56, .416), (.70, .425)]
            deep = lambda Q: .030 + .35 * np.maximum(.345 - Q[:, 1], 0) + .0 * Q[:, 0]
            B.append(flat(np.array(q)[::sg] * [sg, 1], lambda Q: np.stack([Q[:, 0], Q[:, 1], _front(np.abs(Q[:, 0]), 0 * Q[:, 1] + .33) + deep(Q)], 1), 'gloss_black', (0, 0, -1)))
        xs = np.linspace(-.37, .37, (13, 7)[d])
        B.append(bar([(-.05, -.008), (.05, -.008), (.05, .008), (-.05, .008)], np.stack([xs, 0 * xs + .205, _front(np.abs(xs), 0 * xs + .2) + .075], 1), 'trim'))
        for x in (-.36, -.12, .12, .36):
            B.append(box((x, .20, float(_front(abs(x), .2)) + .095), (.010, .17, .08), 'trim'))
    else:          # hollow as well, or it would swallow the number plate
        add([s.part('mouth', 'gap', (0, 0, .07)), s.rim('mouth', (0, 0, .07), 'gap')])
    s.cut(lambda P: np.maximum(P[:, 1] - (.117 + .10 * np.maximum(X(P) - .42, 0)), P[:, 2] + 1.72), 'chin', None, 'body', edge); add([s.part('chin', 'trim')])
    half = [(0, -2.514), (.335, -2.508), (.46, -2.464), (.655, -2.275), (.850, -2.065), (.935, -1.880), (.935, -1.70)]
    q = rounded(half + [(.70, -1.70), (-.70, -1.70)] + [(-a, b_) for a, b_ in half[:0:-1]], [1, .2, .06, .2, .1, .1, .01, 0, 0, .01, .1, .1, .2, .06, .2], seg=4)
    add(slab(q, .074, .092, 'trim'))
    if d < 2:
        for sg in (-1, 1):
            z = np.array([-1.72, -1.86, -1.99])
            B.append(bar([(-.004, .085), (.004, .085), (.004, .135), (-.004, .135)], np.stack([sg * np.array([.930, .930, .880]), 0 * z, z], 1), 'trim'))
    zp = float(_front(0, .260)) + .02
    add(plate((0, .240, zp - .014), .440, .096, 'plate_f', False, 0, d < 1, d)); B.append(box((0, .240, zp + .02), (.40, .076, .05), 'trim'))
    # ---- headlamps: a dark hollow under a clear cover, with a line of light along its upper edge and two small lenses
    lampside = lambda P, N: (P[:, 2] < -1.55) & (P[:, 1] > .44) & (N[:, 2] < -.05)
    hl = seen(LAMP, FRONT)
    s.cut(hl, 'hl', lampside, 'body', (.016, .03, .05)[d], count=2)
    s.cut(lambda P: .560 - X(P), 'cover', lampside, 'hl', .03, count=2)
    guide = rounded([(.553, .492), (.600, .528), (.680, .604), (.752, .668), (.822, .704)], [0, .1, .2, .2, 0], closed=False)
    hz = lambda x, y: _front(np.abs(x), y)
    if d < 2:
        add([s.part('hl', 'gloss_black', (0, 0, .004)), s.rim(['hl', 'cover'], (0, 0, .035), 'gloss_black'), s.rim('cover', (0, 0, .096), 'gloss_black'), clear_cover(s.part('cover', 'lens', .001)), s.part('cover', 'trim', (0, .0, .095))])
        for sg in (-1, 1):
            g = guide[:: (1, 2)[d]]
            m = unit(np.gradient(g, axis=0)); n_ = np.stack([m[:, 1], -m[:, 0]], 1)
            a, c = g + n_ * .004, g + n_ * .019
            V = np.concatenate([np.stack([sg * q[:, 0], q[:, 1], hz(q[:, 0], q[:, 1]) + .012], 1) for q in (a, c)]); k = len(g)
            T = np.array([t for i in range(k - 1) for t in ([i, i + 1, k + i + 1], [i, k + i + 1, k + i])])
            p = shaded(V, T, 'lamp', 60); p = p if p.N[:, 2].mean() < 0 else p.flipped(); p.UV = p.V[:, :2] * 0; B.append(p)
            for x, y, r, m_ in ((.752, .604, .030, 'fog'), (.688, .545, .023, 'fog')):
                z = float(hz(x, y)) + .058          # deep enough for no part of it to reach the sloping cover
                q = r * .42          # only the middle shines: a small lens deep in a black bowl
                B.append(lathe([(q * t + 1e-4 * (t == 0), -.006) for t in (1, 0)], (18, 10)[d], m_, 20).turned(rot('y', 90)).moved((sg * x, y, z)))
                B.append(lathe([(r, .000), (r * .80, -.005), (q * 1.25, -.007)], (18, 10)[d], 'trim', 60).turned(rot('y', 90)).moved((sg * x, y, z)))
                B.append(lathe([(q * 1.25, -.007), (q * 1.2, -.003), (q * 1.02, -.003), (q, -.007)], (18, 10)[d], 'steel', 35).turned(rot('y', 90)).moved((sg * x, y, z)))
                B.append(lathe([(r + .010, -.010), (r + .008, .004), (r + .001, .002), (r, -.004)], (18, 10)[d], 'alloy_dark', 35).turned(rot('y', 90)).moved((sg * x, y, z)))
            for y0, y1, x0, x1 in ((.566, .636, .800, .834),):      # pale panels at the foot of it
                q = np.array([(x0, y0 - .003), (x1, y1 - .003), (x1, y1 + .012), (x0, y0 + .012)])
                B.append(flat(q[::sg] * [sg, 1], lambda Q: np.stack([Q[:, 0], Q[:, 1], hz(np.abs(Q[:, 0]), Q[:, 1]) + .018], 1), 'alloy', (0, 0, -1)))
    else:
        s.cut(lambda P: hl(P) + .024, 'fogs', lampside, 'cover', .04)
        s.cut(lambda P: P[:, 1] - .54 - .72 * (X(P) - .60), 'low', lampside, 'cover', .04)
        add([s.part('low', 'trim'), s.part('cover', 'lamp'), s.part('fogs', 'fog'), s.part('hl', 'trim')])
    # The indicator: a short line at the lower edge of the lamp.
    for sg, m_ in ((-1, 'amber_l'), (1, 'amber_r')):
        B.append(box((sg * .772, .556, float(_front(.772, .556)) + (.016 if d < 2 else -.002)), (.052, .007, .012), m_, 0, rot('z', sg * 38)))
        if d < 2:
            B.append(lathe([(.009, -.004), (.009, .001), (0, .002)], 10, 'trim', 40).turned(rot('y', 0 if sg > 0 else 180)).moved((sg * float(_aside(body, [-1.93], [.430])[0]), .430, -1.93)))
    # ---- tail: a dark hollow from side to side, the light line along its lower edge
    behind = lambda P, N: (P[:, 2] > 1.70) & (P[:, 1] > .60)
    bed, lip = seen(BED, FRONT, False), spline([(0, 1.998), (.30, 1.982), (.50, 1.918), (.60, 1.880), (.78, 1.828), (.90, 1.800)])
    s.cut(lambda P: smax(bed(P), lip(X(P)) - P[:, 2], .004), 'bed', behind, None, (.025, .05, .08)[d]); 
    sink = lambda P, N: np.stack([0 * P[:, 0], 0 * P[:, 0], -.040 * smooth(.62, .72, P[:, 1]) * smooth(.004, .040, .846 + .070 * smooth(.28, .56, X(P)) - P[:, 1])], 1)
    if d < 2:
        p = s.part('bed', 'gloss_black'); p.V += sink(p.V, None); add([shaded(p.V, p.T, 'gloss_black', 40), s.rim('bed', sink, 'gloss_black')])
    else:
        add([s.part('bed', 'gloss_black')])
    for sg in (-1, 1):
        g = LINE[:: (1, 1, 2)[d]]
        lift = -.004 if d < 2 else .004
        def light(q, w, mat, out=0.):
            z = _behind(q[:, 0], q[:, 1]) + lift + out
            m = np.gradient(q, axis=0); m = unit(m); n_ = np.stack([-m[:, 1], m[:, 0]], 1)
            L_ = [(w, -.02), (w, 0), (-w, 0), (-w, -.02)]
            V = np.concatenate([np.stack([sg * (q[:, 0] + n_[:, 0] * a), q[:, 1] + n_[:, 1] * a, z + b_], 1) for a, b_ in L_]); k = len(q)
            T = np.array([t for r in range(3) for i in range(k - 1) for t in ([r * k + i, r * k + i + 1, (r + 1) * k + i + 1], [r * k + i, (r + 1) * k + i + 1, (r + 1) * k + i])])
            p = shaded(V, T, mat, 30)
            if p.N[:, 2].mean() < 0:
                p = p.flipped()
            c = q.mean(0); h = np.ptp(q, axis=0) / 2 + w
            B.append(chamber(p, c[0], c[1], h[0], h[1], mat == 'reverse'))
        t = np.r_[0, np.cumsum(np.hypot(*np.diff(LINE, axis=0).T))]; t /= t[-1]
        cut = lambda a, b_, n: np.stack([np.interp(np.unique(np.r_[a, t[(t > a) & (t < b_)][::n], b_]), t, LINE[:, k]) for k in (0, 1)], 1)
        light(cut(.0, .09, 1), .010, 'amber_l' if sg < 0 else 'amber_r')
        light(cut(.10, .88, (1, 1, 2)[d]), .010, 'tail')
        light(cut(.89, 1., 1), .009, 'reverse')
        if d < 2:
            q = cut(.36, .97, 1) + [0, .040]
            z = _behind(q[:, 0], q[:, 1]) - .030
            B.append(bar([(-.004, -.01), (.004, -.01), (.004, .004), (-.004, .004)], np.stack([sg * q[:, 0], q[:, 1], z], 1), 'reflex', up=(0, 0, 1), caps=False))
    # ---- the plate in its hollow
    hollow = rounded([(-.300, .425), (.300, .425), (.285, .600), (-.285, .600)], .02)
    back = lambda P, N: (P[:, 2] > 1.7) & (N[:, 2] > .15)
    s.cut(seen(hollow, FRONT, False), 'nook', back, 'body', (.03, .06, .1)[d], count=1)
    sunk = (.020, .020, .028)[d]          # hollow in the farthest version too: the game writes the number at one depth for all
    add([s.part('nook', 'paint', (0, 0, -sunk)), s.rim('nook', (0, 0, -sunk), 'paint')])
    zq = float(_behind(0, .505)) - .012
    add(plate((0, .505, zq), .520, .110, 'plate_r', True, 0, True, d)); B.append(box((0, .505, zq - .016), (.50, .09, .026), 'trim'))
    # ---- diffuser: a tall dark pod on either side
    pod = seen(rounded([(.995, .100), (.995, .485), (.880, .485), (.824, .516), (.475, .522), (.385, .490), (.340, .390), (.322, .200), (.330, .100)], [0, 0, .03, .03, .06, .05, .2, .02, 0]), FRONT)
    where = lambda P, N: (P[:, 2] > 1.70) & (N[:, 1] < .7)
    s.cut(lambda P: np.maximum(pod(P), 1.755 + .72 * np.maximum(P[:, 1] - .27, 0) - P[:, 2]), 'pod', where, 'body', (.025, .05, .08)[d])
    add([s.part('pod', 'trim', 0)])
    if d < 2:
        add(s.raised('pod', 'trim', .006))
        # its opening below, the fog lamp above it, and two fins
        for sg in (-1, 1):
            q = rounded([(.400, .125), (.850, .150), (.850, .300), (.80, .345), (.43, .345), (.40, .30)], [0, .02, .03, .03, .03, .03])
            B.append(flat(q[::sg] * [sg, 1], lambda Q: np.stack([Q[:, 0], Q[:, 1], _behind(np.abs(Q[:, 0]), np.maximum(Q[:, 1], .16)) + .0075], 1), 'gap', (0, 0, 1)))
            xs = np.linspace(.49, .755, (9, 5)[d]); y = .440 + 0 * xs
            for w, o, m_ in ((.013, .007, 'gap'), (.0055, .010, 'reflex')):
                B.append(bar([(-w, -.01), (w, -.01), (w, .001), (-w, .001)], np.stack([sg * xs, y, _behind(xs, y) + o], 1), m_, up=(0, 0, 1)))
    for sg in (-1, 1):
        for x in ((.580,)):
            z = float(_behind(x, .30))
            q = np.array([(z - .24, .168), (z + .010, .160), (z + .036, .20), (z + .036, .325), (z + .012, .36), (z - .05, .36)])
            V = np.array([[sg * (x + o), p[1], p[0]] for o in (-.005, .005) for p in q]); m = V.mean(0); n = len(q)
            T = [[0, k, k + 1] for k in range(1, n - 1)] + [[n, n + k, n + k + 1] for k in range(1, n - 1)]
            for k in range(n):
                j = (k + 1) % n; T += [[k, j, n + j], [k, n + j, n + k]]
            T = np.array(T); c = V[T]; turn = (np.cross(c[:, 1] - c[:, 0], c[:, 2] - c[:, 0]) * (c.mean(1) - m)).sum(1) < 0; T[turn] = T[turn][:, ::-1]
            B.append(shaded(V, T, 'trim', 20))
    # ---- wing: an arched blade between two end plates, on two struts
    xs = np.linspace(-.800, .800, (25, 13, 7)[d]); y = 1.112 - .150 * np.abs(xs) ** 1.9
    B.append(loft(np.stack([xs, y], 1), 1.735 + .035 * xs ** 2, 2.030 - .02 * xs ** 2, .026, 'gloss_black', n=(5, 3, 2)[d]))
    B.append(loft(np.stack([xs, y + .022], 1), 1.985 - .02 * xs ** 2, 2.052 - .02 * xs ** 2, .010, 'gloss_black', n=(3, 2, 1)[d]))
    for sg in (-1, 1):
        q = np.array([(1.640, .966), (1.698, 1.058), (1.80, 1.062), (1.90, 1.052), (2.012, 1.092), (2.030, 1.080), (1.985, .985), (1.955, .885), (1.80, .885), (1.77, .935), (1.72, .950)])
        n = len(q); inn = lambda y: .808 - .22 * np.maximum(.99 - y, 0)
        V = np.array([[sg * (inn(p[1]) + o), p[1], p[0]] for o in (-.006, .006) for p in q]); m = np.array([0, 0, 0.])
        tri = [[0, 1, 10], [1, 2, 10], [2, 9, 10], [2, 3, 9], [3, 8, 9], [3, 7, 8], [3, 6, 7], [3, 4, 6], [4, 5, 6]]
        T = np.array([t for t in tri] + [[n + a for a in t] for t in tri]); c = V[T]; nx = np.cross(c[:, 1] - c[:, 0], c[:, 2] - c[:, 0])[:, 0]
        want = np.r_[-np.ones(len(tri)), np.ones(len(tri))] * sg; T[nx * want < 0] = T[nx * want < 0][:, ::-1]
        B.append(shaded(V, T, 'gloss_black', 20))
        R_ = np.array([t for k in range(n) for t in ([k, (k + 1) % n, n + (k + 1) % n], [k, n + (k + 1) % n, n + k])]); c = V[R_]; mid = np.array([sg * .8, 1.0, 1.84])
        o = (np.cross(c[:, 1] - c[:, 0], c[:, 2] - c[:, 0]) * (c.mean(1) - mid)).sum(1) < 0; R_[o] = R_[o][:, ::-1]
        B.append(shaded(V, R_, 'gloss_black', 20))
        p = np.array([(sg * .345, 1.085, 1.86), (sg * .335, 1.00, 1.875), (sg * .315, .90, 1.90), (sg * .305, .83, 1.92)])
        B.append(bar([(-.006, -.070), (.006, -.070), (.008, 0), (.006, .070), (-.006, .070), (-.008, 0)], p, 'gloss_black', up=(0, 0, 1), scale=[1, .75, .8, 1.1]))
    if d < 2:
        q = np.linspace(-.16, .16, 5)
        B.append(bar([(-.004, -.004), (.004, -.004), (.004, .003), (-.004, .003)], np.stack([q, 0 * q + 1.112, 0 * q + 2.030], 1), 'reflex', up=(0, 0, 1)))
    add(belly((s,), d, .30))
    # ---- parts bolted on
    lo, hi = (-1.02, .76, -.76), (1.02, .97, -.56)
    if d < 2:
        m = Shell(mirror, lo, hi, (.014, .025)[d], (.0007, .003)[d], (.008, .02)[d])
        m.drop(F) if d == 0 else None
        m.cut(lambda P: rbox(np.stack([X(P), P[:, 1] - .10 * (X(P) - .905), P[:, 2]], 1), (.905, .885, -.590), (.072, .038, .05), .020), 'glass', lambda P, N: N[:, 2] > .5, fine=.02)
        add([m.part('body', 'gloss_black'), m.part('glass', 'mirror', .003), m.rim('glass', (0, 0, -.003), 'trim')])
    else:
        add([solid(mirror, lo, hi, .035, 'gloss_black', .006, .05)])
    if d == 0:
        # The blade follows the bow of the glass.
        u = np.array([0, .90, -.43]); u /= np.linalg.norm(u)
        g = lambda x, y, up: np.stack([x, y, -1.030 + (y - .761) * 2.12 + .36 * x * x], 1) + u * up
        x = np.linspace(-.56, .16, 11); y = .862 + .012 * (x + .56)
        B.append(bar([(-.003, -.006), (.003, -.006), (.002, .004), (-.002, .004)], g(x, y, .008), 'rubber', up=u))
        B.append(bar([(-.0055, -.002), (.0055, -.002), (.004, .003), (-.004, .003)], g(x, y, .016), 'trim', up=u))
        x = np.linspace(.34, -.18, 8); y = np.linspace(.838, .868, 8)
        B.append(bar([(-.007, -.003), (.007, -.003), (.005, .004), (-.005, .004)], g(x, y, np.linspace(.014, .024, 8)[:, None]), 'trim', up=u, scale=list(np.linspace(1.2, .7, 8))))
    # ---- wheel wells, underside, inside
    for zc, r, xi, y in ((-WB + .012, .381, .62, .35), (WB, .386, .60, .364)):
        inner = both(well(r, y, zc, xi, body, d, .130))
        add(inner); add([w_.flipped() for w_ in inner] if d < 2 else [])
    B.append(box((0, .115, 0), (1.5, .02, 3.4), 'under')); 
    if d < 2:
        holes = [(seen(g, SIDE), up) for g in GLASS] + [(lambda P: ws(P) + .014, front), (rear, top)]
        keep = lambda c: (c[:, 2] < .86) & (c[:, 1] > .22) & (c[:, 2] > -.76) & ~((c[:, 1] < .76) & (c[:, 2] < -.55)) & ~((c[:, 1] < .74) & (X(c) < .60))
        add([p.as_mat('dash') for p in lining(F, holes, arch, d, keep)])
        add([p.as_mat('gap') for p in lining(F, holes, arch, d, lambda c: (c[:, 2] >= .74) & (c[:, 2] < 1.70) & (c[:, 1] > .80))])
        add(cabin(F, .15, -.76, .72, .72, .74, d))
        wall = [(-.88, .24), (.88, .24), (.88, .70), (.80, .78), (.67, .86), (.56, .98), (.42, 1.02), (-.42, 1.02), (-.56, .98), (-.67, .86), (-.80, .78), (-.88, .70)]
        for z, n in ((.730, -1), (.731, 1)):
            B.append(flat(np.array(wall), lambda Q: np.stack([Q[:, 0], Q[:, 1], 0 * Q[:, 0] + z], 1), 'dash', (0, 0, n)))
        B.append(box((0, .835, 1.30), (1.0, .02, 1.14), 'gap'))
        for x in (-.20, .20):          # covers over the machinery behind the seats
            B.append(box((x, .87, 1.15), (.30, .09, .60), 'dash', .03, rot('x', 6), seg=2 if d == 0 else 1))
        add(cowl(lambda x, y: -1.030 + (y - .761) * 2.12 + .36 * x * x, .775, -.44, .70, d))
        add(dashboard(.775, -.44, 1.34, -.36, d, .34))
        for x in (-.36, .36):
            add(seat(x, .27, .36, d, 'leather', lean=26, high=.60))
        add(steering_wheel((-.36, .735, -.20), .170, 24, d))
        if d == 0:
            B.append(box((0, 1.050, -.24), (.20, .045, .02), 'trim', .008))
    else:
        B.append(box((0, .58, .0), (1.3, .5, 1.4), 'gap')); B.append(box((0, .84, 1.2), (.80, .12, 1.1), 'gap'))
    N = {'body': [p for p in B if p is not None and len(p.T)], 'wheel_f': web_wheel(TYRE, .275, .254, .112, d), 'wheel_r': web_wheel(TYRE_R, .325, .2667, .135, d)}
    if d < 2:
        N['wheel_f'] += disc(.205, -.004, d, hat=.09); N['wheel_r'] += disc(.205, .010, d, hat=.09)
    if d == 0:
        N['hub_f'] = [caliper(.205, -.004, 0)]; N['hub_r'] = [caliper(.205, .010, 0)]
    return N, {
        'real': [4.750, 1.986, 1.208, 2.745], 'half_width': .993, 'half_width_mirrors': 1.003, 'height': 1.208, 'fog_colour': '#ffffff', 'plain_lamps': True,
        'wheels': {'radius': TYRE, 'radius_rear': TYRE_R, 'half_track_f': .826, 'half_track_r': .810, 'front_z': -WB, 'rear_z': WB},
        'headlights': [.665, .585, -2.08], 'plate_front': [0, .240, round(zp - .0165, 4), 0], 'plate_rear': [0, .505, round(zq + .0025, 4), 0], 'plate_size': [.52, .11], 'plate_size_front': [.44, .096],
        'exhausts': [], 'nose': -2.514, 'tail': 2.262, 'dark_roof': True,
    }
