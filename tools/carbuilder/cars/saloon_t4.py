"""Corsaire T4: a late-eighties four-door turbo saloon with slim one-piece lamps, a slot for a grille, side skirts and a low boot wing."""
import numpy as np
from shape import *
from mesh import *
from parts import *
from coach import *

NAME = 'saloon_t4'
WB = 1.300
TYRE = .310
ARCH = .343
ARCH_Y = .316
SHIFT = -.03        # the drawing has its middle between the axles; the game's car has them at -1.33 and +1.27

# ---------------------------------------------------------------- lines of the body, front to back
low = spline([(-2.30, .715), (-2.1, .776), (-1.85, .808), (-1.6, .824), (-1.3, .838), (-.9, .838), (0, .843), (1.1, .842), (1.5, .837), (1.9, .826), (2.25, .806)])
belt_x = spline([(-2.30, .655), (-2.086, .702), (-1.7, .757), (-1.3, .787), (-.9, .802), (0, .812), (1.1, .807), (1.6, .802), (2.25, .790)])
belt_y = spline([(-2.30, .632), (-2.2, .688), (-2.086, .735), (-1.7, .795), (-1.3, .838), (-.9, .872), (0, .900), (1.1, .921), (1.6, .924), (2.25, .905)])
top_y = spline([(-2.32, .640), (-2.22, .712), (-2.12, .768), (-1.8, .826), (-1.4, .872), (-.95, .915), (0, .930), (1.5, .945), (2.0, .945), (2.25, .936)])
LEDGE = .578


def side_w(z, y):
    w, bx, by = low(z), belt_x(z), belt_y(z)
    k = np.clip((y - .60) / (by - .60), 0, 1.2)
    upper = w + (bx - w) * k + .032 * k * (1 - k)
    # Below a line along the doors the side stands out a little, then falls away to the skirt.
    out = .015 * smooth(LEDGE + .020, LEDGE - .020, y)
    x = upper + out - .30 * np.maximum(LEDGE - .03 - y, 0) ** 1.35
    # Behind the bumpers it is narrower, so that nothing shows through their openings.
    x = x - .07 * smooth(.545, .47, y) * smooth(1.62, 1.72, np.abs(z))
    skirt = w - .045 + (.300 - y) * .28
    return smax(x, np.where(np.abs(z) < 1.25, np.where(y < .303, skirt, -1), -1), .003)


def flare(P):
    """A narrow raised lip round the wheel openings."""
    z = P[:, 2]
    dz = np.minimum(np.abs(z + WB), np.abs(z - WB))
    r = np.hypot(dz, np.maximum(P[:, 1] - ARCH_Y, 0)) - ARCH
    return .009 * np.exp(-(np.maximum(r - .012, 0) / .020) ** 2)


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    bx, by, ty = belt_x(z), belt_y(z), top_y(z)
    top = ty - (ty - by) * (x / bx) ** 2.6
    f = smax((x - side_w(z, y) - flare(P)) * .97, (y - top) * .97, .036)
    nose = -2.272 + .16 * x * x + .39 * x ** 6 + (y - .60) * .14 + .16 * smooth(.545, .46, y)
    f = smax(f, nose - z, .045)
    tail = 2.204 - .03 * x * x - .20 * x ** 6 - .12 * smooth(.585, .50, y)
    f = smax(f, z - tail, .035)
    return smax(f, .195 - y, .02)


def house(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    h = y - .90
    w = .792 - .355 * h - .166 * h * h - .014 * smooth(.6, 1.7, z) - .010 * smooth(.0, -.7, z)
    side = (x - w) * .93
    roof = 1.386 - .014 * (np.maximum(.2 - z, 0) / .5) ** 2 - .016 * (np.maximum(z - .5, 0) / .6) ** 2 - .050 * x * x - .07 * x ** 4
    f = smax(side, y - roof, .055)
    ws = -1.066 + (y - .908) * 1.639 + .22 * x * x
    f = smax(f, (ws - z) * .52, .045)
    rs = 1.663 - (y - 1.023) * 1.68 - .15 * x * x
    f = smax(f, (z - rs) * .51, .05)
    return smax(f, .80 - y, .02)


def bumper_f(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    tuck, lip = smooth(.392, .335, y), smooth(.282, .232, y)
    w = spline([(-2.35, .700), (-2.1, .792), (-1.85, .823), (-1.55, .838)])(z) - .034 * tuck + .020 * lip
    n = -2.296 + .12 * x * x + .22 * x ** 6 + .070 * tuck - .038 * lip
    f = smax(x - w, (n - z) * .97, .10)
    f = smax(f, y - .533 + .02 * x * x, .020)
    f = smax(f, .188 - y, .020)
    return smax(f, z + 1.36, .01)


def bumper_r(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    tuck, lip = smooth(.40, .33, y), smooth(.315, .285, y)
    w = spline([(1.45, .846), (1.9, .838), (2.3, .800)])(z) - .022 * tuck + .014 * lip
    n = 2.222 - .04 * x * x - .08 * x ** 6 - .030 * tuck + .018 * lip
    f = smax(x - w, (z - n) * .97, .07)
    f = smax(f, y - .578, .018)
    f = smax(f, .262 - y, .012)
    return smax(f, 1.36 - z, .01)


# ---------------------------------------------------------------- outlines
WIN = [rounded([(-.770, .896), (-.185, 1.314), (.281, 1.340), (.157, .914)], [.012, .05, .025, .015]),
       rounded([(.270, .916), (.374, 1.343), (.842, 1.336), (1.052, .930)], [.015, .025, .04, .015]),
       rounded([(1.140, .934), (.934, 1.330), (.962, 1.329), (1.432, .944)], [.012, .012, .02, .02])]
WS = rounded([(-.722, .905), (0, .928), (.722, .905), (.590, 1.345), (0, 1.366), (-.590, 1.345)], [.04, 4, .04, .05, 4, .05])
RS = rounded([(-.706, 1.006), (0, .985), (.706, 1.006), (.575, 1.342), (0, 1.360), (-.575, 1.342)], [.05, 4, .05, .05, 4, .05])
LAMP = rounded([(.302, .570), (.90, .580), (.90, .690), (.312, .687)], [.010, .01, .01, .012])
TAIL = rounded([(-.90, .662), (.90, .662), (.90, .864), (-.90, .864)], .012)
arch = circle_arch(ARCH, ARCH_Y, -WB, WB)


def wing(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    yb = 1.008 - .018 * np.clip((2.24 - z) / .22, 0, 1) - .012 * (x / .7) ** 2
    blade = smax(np.abs(y - yb) - (.016 - .003 * smooth(2.12, 2.25, z)), smax(np.abs(z - 2.124) - .095, x - .700, .02), .010)
    feet = np.minimum(np.abs(x - .670) - .034, np.abs(x - .235) - .020)
    leg = smax(feet, smax((2.030 - 1.1 * (1.0 - y) - z) * .67, z - 2.208 + .15 * (1.0 - y), .015), .012)
    leg = smax(leg, np.maximum(y - yb - .008, .90 - y), .010)
    return smin(blade, leg, .024)


def mirror(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    q = np.stack([x - .902, y - .960, z + .640], 1)
    r = .034
    front = np.maximum(-q[:, 2] - .01, 0)
    h = np.stack([np.abs(q[:, 0]) - .098 + r + .35 * front, np.abs(q[:, 1]) - .062 + r + .30 * front, np.abs(q[:, 2]) - .062 + r], 1)
    f = np.linalg.norm(np.maximum(h, 0), axis=1) + np.minimum(h.max(1), 0) - r
    foot = smax(np.maximum(np.abs(q[:, 0] + .100) - .055, np.abs(q[:, 1] + .034 - .20 * (q[:, 0] + .10)) - .020), np.abs(q[:, 2] + .012) - .040, .016)
    return smin(f, foot, .030)


def build(d):
    """d: 0 near, 1 middle, 2 far. Returns {node: [pieces]} and the facts the game needs."""
    tol, lmin, cell = DETAIL[d]
    B = []
    add = B.extend
    F = lambda P: smin(body(P), house(P), .010)
    ledge = lambda P, N: (np.abs(P[:, 0]) > .6) & (np.abs(P[:, 2]) < 2.2)
    guides = [(lambda P: P[:, 1] - LEDGE - .020, ledge), (lambda P: P[:, 1] - LEDGE + .020, ledge), (lambda P: P[:, 1] - .303, lambda P, N: (np.abs(P[:, 0]) > .6) & (np.abs(P[:, 2]) < 1.3))]
    s = Shell(F, (-.95, .1, -2.4), (.95, 1.5, 2.35), cell, tol, lmin, .14, guides=guides if d == 0 else (), shade=.018 if d == 0 else None)
    bf = Shell(bumper_f, (-.95, .1, -2.45), (.95, .62, -1.3), cell * .8, tol, lmin, .14, shade=.018 if d == 0 else None)
    br = Shell(bumper_r, (-.95, .1, 1.3), (.95, .66, 2.35), cell * .8, tol, lmin, .14, shade=.018 if d == 0 else None)
    s.drop(bumper_f); s.drop(bumper_r); bf.drop(body); br.drop(body)
    add(open_arches((s, bf, br), arch, d))
    fine = FINE[d]
    # ---- windows: each in its own rubber, painted pillars between
    up = lambda P, N: (np.abs(P[:, 0]) > .45) & (P[:, 1] > .84) & (np.abs(N[:, 0]) > .22)
    front = lambda P, N: (P[:, 2] < -.1) & (N[:, 2] < -.25) & (P[:, 1] > .86)
    rear = lambda P, N: (P[:, 2] > .95) & (N[:, 2] > .25) & (P[:, 1] > .95)
    panes = [(seen(p, SIDE), up) for p in WIN] + [(seen(WS, FRONT, False), front), (seen(RS, FRONT, False), rear)]
    for n, (f, w) in enumerate(panes):
        s.cut(lambda P: f(P) - (.013 if n < 3 else 0), 'seal', w, 'body', fine)
        if d < 2:
            s.cut(lambda P: f(P) + (0 if n < 3 else .022), 'pane', w, 'seal', fine)
    if d == 2:
        s.name('pane', lambda P, N: P[:, 1] > 0, 'seal')
    add([s.part('pane', 'glass', .005 if d < 2 else 0)])
    if d < 2:
        add([s.rim('pane', None, 'rubber', .042)]); add(s.raised('seal', 'rubber', .0022))
    # ---- shut lines
    if d == 0:
        gap = lambda line, view, where, **k: add(s.gap(line, view, where, **k))
        door = lambda P, N: (np.abs(N[:, 0]) > .3) & (np.abs(P[:, 0]) > .5) & (P[:, 1] > .22)
        gap(rounded([(-.80, .876), (-.892, .845), (-.906, .60), (-.905, .50), (-.886, .299)], [0, .05, .3, .3, 0], closed=False), SIDE, door)
        gap(rounded([(.330, 1.352), (.214, .905), (.178, .62), (.163, .299)], [0, .08, .4, 0], closed=False), SIDE, door)
        gap(rounded([(.890, 1.350), (1.096, .932), (1.147, .880), (1.152, .70), (1.140, .628)], [0, .06, .06, .2, 0], closed=False), SIDE, door)
        gap([(-1.02, .299), (1.02, .301)], SIDE, door)
        top = lambda P, N: (N[:, 1] > .3) & (P[:, 1] > .66)
        gap(rounded([(0, -1.075), (.45, -1.030), (.708, -.985), (.722, -1.3), (.704, -1.75), (.676, -2.082), (.40, -2.132), (0, -2.148)], [0, .5, .03, .5, .5, .045, .8, 0], closed=False), TOP, top)
        boot = lambda P, N: (N[:, 1] > .3) & (P[:, 2] > 1.5) & (P[:, 1] > .85) & (P[:, 1] < .98)
        gap(rounded([(.735, 1.62), (.752, 1.80), (.748, 2.25)], [0, .1, 0], closed=False), TOP, boot)
        flap = rounded([(1.545, .672), (1.712, .676), (1.706, .812), (1.545, .808)], .022)
        gap(np.concatenate([flap, flap[:1]]), SIDE, lambda P, N: (P[:, 0] > .5) & (N[:, 0] > .3), width=.0032)
    # ---- nose: a slot between two slim lamps that reach round the corners
    nose = lambda P, N: (N[:, 2] < -.15) & (P[:, 2] < -1.95)
    lamp_ = seen(LAMP, FRONT)
    s.cut(lambda P: np.maximum(lamp_(P), P[:, 2] + 2.069 - .10 * (P[:, 1] - .57)), 'hl', lambda P, N: (P[:, 2] < -1.95) & (P[:, 1] > .54), 'body', (.02, .06, .2)[d])
    slot = seen(rounded([(-.294, .50), (.294, .50), (.290, .642), (-.290, .642)], .012), FRONT, False)
    s.cut(slot, 'slot', nose, 'body', (.03, .08, .2)[d])
    zn = lambda x, y: ahead(body, x, y, -2.5, -1.7)
    if d < 2:
        add([s.part('slot', 'gap', (0, 0, .06)), s.rim('slot', (0, 0, .06), 'paint')])
        for y in (.556, .582, .608)[:3 if d == 0 else 2]:
            xs = np.linspace(-.292, .292, 7)
            B.append(bar([(-.014, -.004), (.012, -.004), (.012, .003), (-.014, .001)], np.stack([xs, xs * 0 + y, zn(xs, xs * 0 + y) + .030], 1), 'grille', angle=30))
        f = s.part('hl', 'lens', .002); f.UV = f.V[:, :2].copy(); B.append(f)
        add([s.rim('hl', (0, 0, .080), 'trim')])
        inner = lambda x, y, dep: zn(x, y) + dep
        # The box behind the lens, then the reflectors in it: a driving lamp, the main lamp, the indicator.
        B.append(s.part('hl', 'trim', (0, 0, .078)))
        for sg in (-1, 1):
            for x, rx, mat in ((.366, .050, 'lamp'), (.532, .108, 'lamp'), (.700, .052, 'reverse')):
                w = bowl(sg * x, .629, rx, .050, 0, .0, mat, d, power=7)
                rel = np.maximum(np.abs(w.V[:, 0] - sg * x) / rx, np.abs(w.V[:, 1] - .629) / .050)
                lens = zn(np.minimum(np.abs(w.V[:, 0]), .76), w.V[:, 1])
                w.V[:, 2] = lens + .012 + .055 * (1 - rel ** 2) * min(1, rx / .08)
                w = shaded(w.V, w.T, mat, 80)
                if w.N[:, 2].mean() > 0:
                    w = w.flipped()
                w.UV = w.V[:, :2].copy(); B.append(w)
                if d == 0 and mat == 'lamp':
                    B.append(lathe([(.015, -.02), (.015, .012), (.010, .018), (0, .019)], 12, 'chrome', 40).turned(rot('y', 90)).moved((sg * x, .629, float(zn(x, .629)) + .045)))
            z = float(zn(.70, .629))
            B.append(lathe([(.024, -.03), (.024, .008), (.016, .018), (0, .021)], (16, 10)[d], 'amber_l' if sg < 0 else 'amber_r', 40).turned(rot('y', 90)).moved((sg * .705, .629, z + .034)))
            B.append(box((sg * .640, .629, float(zn(.64, .629)) + .014), (.003, .108, .018), 'smoke'))
    else:
        add([s.part('slot', 'gap')])
        s.name('hla', lambda P, N: np.abs(P[:, 0]) > .66, 'hl')
        for sg, mat in ((-1, 'amber_l'), (1, 'amber_r')):
            s.name(mat, lambda P, N: P[:, 0] * sg > 0, 'hla'); add([s.part(mat, mat)])
        add([s.part('hl', 'lamp')])
    # ---- front bumper and dam: openings with fog lamps in them, slots in the lip
    face = lambda P, N: (N[:, 2] < -.2) & (P[:, 2] < -1.9)
    holes = [[(-.215, .275), (.215, .275), (.215, .334), (-.215, .334)], [(.262, .275), (.560, .283), (.548, .334), (.262, .334)], [(-.560, .283), (-.262, .275), (-.262, .334), (-.548, .334)],
             [(.300, .222), (.545, .222), (.538, .242), (.300, .242)], [(-.545, .222), (-.300, .222), (-.300, .242), (-.538, .242)]]
    for h in holes if d < 2 else holes[:3]:
        bf.cut(seen(rounded(h, .007, seg=3), FRONT, False), 'hole', face, 'body', (.03, .06, .2)[d])
    if d < 2:
        add([bf.part('hole', 'gap', (0, 0, .055)), bf.rim('hole', (0, 0, .055), 'trim')])
        zb = lambda x, y: ahead(bumper_f, x, y, -2.5, -1.7)
        for sg in (-1, 1):
            w = bowl(sg * .395, .304, .066, .026, 0, .025, 'fog', d, power=8)
            w.V[:, 2] += zb(w.V[:, 0], np.full(len(w.V), .304)) + .022; B.append(w)
            g = bowl(sg * .395, .304, .067, .027, 0, -.003, 'lens', d, power=8)
            g.V[:, 2] += zb(g.V[:, 0], np.full(len(g.V), .304)) + .020; B.append(g if g.N[:, 2].mean() < 0 else g.flipped())
        if d == 0:
            for y in (.294, .315):
                xs = np.linspace(-.21, .21, 5)
                B.append(bar([(-.010, -.003), (.010, -.003), (.010, .003), (-.010, .002)], np.stack([xs, xs * 0 + y, zb(xs, xs * 0 + .30) + .028], 1), 'grille', angle=30))
    else:
        add([bf.part('hole', 'gap')])
    add(plate((0, .447, -2.3065), .520, .112, 'plate_f', False, 0, True, d))
    # ---- tail: a black band with four-part lamps, the plate in its middle
    back = lambda P, N: (P[:, 2] > 2.073) & ((N[:, 2] > .3) | (np.abs(P[:, 0]) > .6))
    band = seen(TAIL, FRONT, False)
    s.cut(lambda P: np.maximum(band(P), 2.106 - P[:, 2]), 'band', back, 'body', (.025, .06, .2)[d])
    zt = lambda x, y: ahead(body, x, y, 2.5, 1.9)
    cells = [('tail', .375, .574, .670, .770), ('tail', .584, .90, .670, .770), ('reverse', .375, .574, .776, .856), ('amber', .584, .90, .776, .856)]
    names = []
    for n, (mat, x0, x1, y0, y1) in enumerate(cells):
        f = seen(rounded([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], .006, seg=2), FRONT)
        s.cut(f, 'c%d' % n, back, 'band', (.03, .08, .2)[d]); names.append('c%d' % n)
    s.name('al', lambda P, N: P[:, 0] < 0, 'c3'); s.name('ar', lambda P, N: P[:, 0] > 0, 'c3')
    names = names[:3] + ['al', 'ar']
    for tag, mat in zip(names, ('tail', 'tail', 'reverse', 'amber_l', 'amber_r')):
        add([s.part(tag, mat, (.013, .0, .0)[d], (0, 1))])
    if d == 0:
        add([s.rim(names, None, 'trim', .014), clear_cover(s.part(names, 'lens', -.0005))])
    rec = seen(rounded([(-.272, .672), (.272, .672), (.272, .800), (-.272, .800)], .010), FRONT, False)
    s.cut(rec, 'rec', back, 'band', .05)
    add([s.part('rec', 'trim', (0, 0, -.018)), s.rim('rec', (0, 0, -.018), 'trim'), s.part('band', 'gloss_black')])
    add(plate((0, .733, 2.1905), .520, .112, 'plate_r', True, 0, True, d))
    if d == 0:
        B.append(box((0, .806, 2.204), (.30, .014, .022), 'trim', .004))
        B.append(lathe([(.012, 0), (.011, .003), (0, .0035)], 14, 'chrome', 40).turned(rot('y', -90)).moved((0, .888, float(zt(0, .888)) - .0005)))
    # ---- rear bumper and pipes
    notch = seen(rounded([(-.560, .20), (-.330, .20), (-.345, .315), (-.545, .315)], [0, 0, .03, .03]), FRONT, False)
    br.cut(notch, 'notch', lambda P, N: (P[:, 2] > 2.0) & (P[:, 0] < 0), 'body', .03 if d == 0 else .1)
    add([br.part('notch', 'gap', (0, 0, -.10)), br.rim('notch', (0, 0, -.10), 'paint')])
    for x in (-.482, -.408):
        add(tailpipe((x, .268, 2.218), .029, .30, d))
    add(belly((s, bf, br), d, .34))
    # ---- parts bolted on
    if d < 2:
        add([solid(wing, (-.8, .86, 1.85), (.8, 1.08, 2.32), .017 if d == 0 else .03, 'paint', tol * 1.2, lmin * 1.2, .14)])
        m = Shell(mirror, (-1.08, .82, -.76), (1.08, 1.08, -.52), .03, tol, lmin)
        m.cut(lambda P: rbox(np.stack([np.abs(P[:, 0]), P[:, 1], P[:, 2]], 1), (.902, .960, -.578), (.084, .048, .05), .026), 'glass', lambda P, N: N[:, 2] > .5, fine=.02)
        add([m.part('body', 'paint'), m.part('glass', 'mirror', .006), m.rim('glass', (0, 0, -.006), 'trim')])
    else:
        B.append(box((0, 1.0, 2.14), (1.40, .026, .19), 'paint'))
        for sg in (-1, 1):
            B.append(box((sg * .665, .955, 2.12), (.07, .08, .20), 'paint')); B.append(box((sg * .902, .96, -.64), (.19, .12, .11), 'paint'))
    wide = lambda z, y: float(side_w(np.array([z]), np.array([y]))[0])
    for z, y in ((.090, .795), (1.040, .812)):
        add(both(handle((wide(z, y) - .003, y, z), .128, .036, .010, 'steel', d, 4)))
        if d == 0:
            add(both(box((wide(z, y) + .004, y + .004, z), (.010, .016, .098), 'trim', .003)))
    if d == 0:
        for sg in (-1, 1):
            B.append(box((sg * (wide(-.99, .625) - .001), .625, -.990), (.016, .030, .066), 'amber_l' if sg < 0 else 'amber_r', .005))
            B.append(box((sg * (wide(-.99, .650) - .002), .649, -.990), (.014, .014, .070), 'trim', .003))
        add(both(lathe([(.011, 0), (.010, .003), (0, .0035)], 12, 'steel', 40).moved((wide(.115, .742) - .0005, .742, .115))))
        g = lambda x, y: (x, y, -1.066 + (y - .908) * 1.639 + .22 * x * x - .002)
        lift = (0, .52, -.85)
        add(wiper(g(-.63, .955), g(-.06, .985), (-.10, .925, -1.075), lift, d)); add(wiper(g(.03, .980), g(.55, .955), (.44, .920, -1.030), lift, d))
        add(antenna((.0, 1.383, -.10), .36, 50, d))
    # ---- wheel wells, underside, inside
    solidF = lambda P: np.minimum(body(P), np.minimum(bumper_f(P), bumper_r(P)))
    for sz in (-WB, WB):
        inner = both(well(ARCH + .012, ARCH_Y, sz, .47, solidF, d, .22))
        add(inner); add([w.flipped() for w in inner] if d < 2 else [])        # seen from across the car as well
    add(underbody(d, -2.1, 2.1, .195, -.445, 2.15, (-WB, WB)))
    if d < 2:
        holes = [(f, w) if n < 3 else ((lambda P, f=f: f(P) + .022), w) for n, (f, w) in enumerate(panes)]
        add(lining(F, holes, arch, d, lambda c: (c[:, 1] > .42) & (c[:, 2] > -.90) & (c[:, 2] < 1.72) & ~((c[:, 1] < .93) & (c[:, 2] > 1.50)) & ~((c[:, 1] < .90) & (np.abs(c[:, 0]) < .62))))
        add(cabin(F, .28, -.82, 1.55, .86, .72, d))
        add(dashboard(.935, -.62, 1.40, -.38, d, .34))
        for x in (-.38, .38):
            add(seat(x, .50, .22, d, 'cloth'))
        add(bench(.53, 1.08, 1.30, d, 'cloth'))
        add(steering_wheel((-.38, .895, -.40), .19, 24, d))
        B.append(box((0, .935, 1.44), (1.32, .02, .46), 'cloth'))
        if d == 0:
            B.append(box((0, 1.285, -.22), (.24, .06, .02), 'trim', .008))
    else:
        B.append(box((0, .62, .2), (1.36, .5, 1.9), 'gap'))
    wheel = slotted_wheel(TYRE, .195, .1905, .086, d)
    N = {'body': [p.moved((0, 0, SHIFT)) for p in B if p is not None and len(p.T)], 'wheel_f': wheel, 'wheel_r': slotted_wheel(TYRE, .195, .1905, .086, d)}
    if d < 2:
        N['wheel_f'] += disc(.140, .026, d); N['wheel_r'] += disc(.127, .026, d)
    if d == 0:
        N['hub_f'] = [caliper(.140, .026, 0)]; N['hub_r'] = [caliper(.127, .026, 0)]
    facts = {
        'real': [4.510, 1.722, 1.385, 2.600], 'half_width': .866, 'half_width_mirrors': 1.01, 'height': 1.390, 'fog_colour': '#e9c545',
        'wheels': {'radius': TYRE, 'half_track_f': .735, 'half_track_r': .728, 'front_z': -WB + SHIFT, 'rear_z': WB + SHIFT},
        'headlights': [.50, .629, -2.27 + SHIFT], 'plate_front': [0, .447, -2.309 + SHIFT, 0], 'plate_rear': [0, .733, 2.193 + SHIFT, 0], 'plate_size': [.52, .112],
        'exhausts': [[-.482, .268, 2.218 + SHIFT], [-.408, .268, 2.218 + SHIFT]], 'nose': -2.30 + SHIFT, 'tail': 2.225 + SHIFT,
    }
    return N, facts
