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
    # Below a line along the doors the side stands out a little, then falls away to the skirt. The line starts
    # inside the front wheel opening: ahead of it, it would make a dent where it meets the opening's lip.
    out = .012 * smooth(LEDGE + .030, LEDGE - .030, y) * smooth(-1.35, -1.25, z)
    x = upper + out - .30 * np.maximum(LEDGE - .03 - y, 0) ** 1.35
    # Behind the bumpers it is narrower, so that nothing shows through their openings.
    x = x - .07 * smooth(.545, .47, y) * smooth(1.62, 1.72, np.abs(z))
    skirt = w - .043 + (.300 - y) * .30
    return smax(x, np.where(np.abs(z) < 1.25, skirt, -1), .012)


def flare(P):
    """A narrow raised lip round the front wheel openings; the rear ones are cut plainly into the side."""
    r = np.hypot(P[:, 2] + WB, np.maximum(P[:, 1] - ARCH_Y, 0)) - ARCH
    return np.where(P[:, 2] < 0, .009 * np.exp(-(np.maximum(r - .012, 0) / .024) ** 2), 0)


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    bx, by, ty = belt_x(z), belt_y(z), top_y(z)
    top = ty - (ty - by) * (x / bx) ** 2.6
    f = smax((x - side_w(z, y) - flare(P)) * .97, (y - top) * .97, .036)
    nose = -2.272 + .16 * x * x + .39 * x ** 6 + (y - .60) * .14 + .16 * smooth(.545, .46, y)
    f = smax(f, nose - z, .045)
    tail = 2.204 - .03 * x * x - .20 * x ** 6 - .12 * smooth(.585, .50, y)
    f = smax(f, z - tail, .035)
    # The floor rises behind the rear wheels, or it would hang out below the bumper.
    return smax(f, .195 + .13 * smooth(1.42, 1.60, z) - y, .02)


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
    tuck, lip = smooth(.408, .352, y), smooth(.306, .262, y)
    # Two centimetres wider than the wings ahead of the wheel, almost level with them where it meets the opening.
    w = low(z) + flare(P) + .003 + .019 * smooth(-1.70, -1.98, z) - .024 * smooth(-2.12, -2.35, z) - .034 * tuck + .020 * lip
    n = -2.296 + .12 * x * x + .22 * x ** 6 + .070 * tuck - .038 * lip
    f = smax(x - w, (n - z) * .97, .10)
    f = smax(f, y - .533 + .02 * x * x, .020)
    f = smax(f, .222 - y, .018)
    return smax(f, z + 1.36, .01)


def bumper_r(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    tuck, lip = smooth(.40, .33, y), smooth(.350, .270, y)
    w = spline([(1.45, .861), (1.9, .856), (2.3, .815)])(z) - .022 * tuck + .014 * lip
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
_front, _rear = circle_arch(ARCH, ARCH_Y, -WB, -WB), low_arch(.336, .628, ARCH_Y, WB, square=2.7)


def arch(P):
    return np.where(P[:, 2] < 0, _front(P), _rear(P))


def wing(d):
    """A low boot wing as wide as the car: its ends come down onto the corners of the boot, two feet stand between."""
    n = (17, 7, 4)[d]
    x = np.linspace(0, .712, n); top = .986 - .010 * (x / .7) ** 2
    a = np.linspace(0, np.pi / 2, (8, 4, 2)[d])[1:]
    bend = np.stack([.712 + .056 * np.sin(a), top[-1] - .045 * (1 - np.cos(a))], 1)
    foot = np.array([[.774, .915], [.780, .862]]) if d < 2 else np.array([[.76, .90]])
    half = np.concatenate([np.stack([x, top], 1), bend, foot])
    path = np.concatenate([half[:0:-1] * [-1, 1], half])
    drop = np.maximum(top[-1] - path[:, 1], 0)
    P = [loft(path, 2.028 - 1.55 * drop, 2.226 - .16 * drop, .030 + .016 * smooth(.0, .06, drop), 'paint', n=(5, 3, 2)[d])]
    if d < 2:
        for sg in (-1, 1):
            P.append(box((sg * .245, .954, 2.125), (.034, .055, .115), 'paint', .008))
    return P


def mirror(P):
    """A smooth teardrop on a broad foot that grows out of the corner of the door."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    front = np.clip((-.590 - z) / .115, 0, 1)
    a = np.abs(np.stack([(x - .880) / (.103 - .030 * front ** 2), (y - .962) / (.066 - .020 * front ** 2)], 1))
    f = smax(((a ** 3.2).sum(1) + front ** 2.6) ** (1 / 3) * .066 - .066, z + .578, .012)      # rounded all over, cut off flat for the glass
    # Round, and tapering away inside the shell, so that no edge and no end of it shows in the bend.
    s = 1 - .65 * smooth(.77, .88, x)
    arm = (np.hypot((y - .938 - .02 * (1 - s)) / (.040 * s), (z + .642 - .02 * (1 - s)) / (.050 * s)) - 1) * .040 * s
    return smin(f, smax(arm, np.maximum(x - .89, .66 - x), .012), .050)      # it ends inside the door


def build(d):
    """d: 0 near, 1 middle, 2 far. Returns {node: [pieces]} and the facts the game needs."""
    tol, lmin, cell = DETAIL[d]
    B = []
    add = B.extend
    F = lambda P: smin(body(P), house(P), .010)
    ledge = lambda P, N: (np.abs(P[:, 0]) > .6) & (np.abs(P[:, 2]) < 2.2)
    guides = [*[(lambda P, e=e: P[:, 1] - LEDGE - e, ledge) for e in (-.030, -.019, -.010, 0, .010, .019, .030)], (lambda P: P[:, 1] - .262, lambda P, N: (np.abs(P[:, 0]) > .6) & (np.abs(P[:, 2]) < 1.3))]
    s = Shell(F, (-.95, .1, -2.4), (.95, 1.5, 2.35), cell, tol, lmin, .14, guides=guides if d == 0 else (), shade=(.018, .04, None)[d])
    bf = smooth_sheet(bumper_f, d, .46, -1.47, 97, turn=.08, keep=(.306, .284, .262), fan=True)
    br = smooth_sheet(bumper_r, d, .48, 1.47, 97)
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
            for x, rx, mat in ((.364, .054, 'lamp'), (.530, .108, 'lamp'), (.700, .056, 'amber')):
                w = bowl(sg * x, .629, rx, .056, 0, .0, mat, d, power=7)
                rel = np.maximum(np.abs(w.V[:, 0] - sg * x) / rx, np.abs(w.V[:, 1] - .629) / .056)
                lens = zn(np.minimum(np.abs(w.V[:, 0]), .76), w.V[:, 1])
                w.V[:, 2] = lens + .012 + .055 * (1 - rel ** 2) * min(1, rx / .08)
                w = shaded(w.V, w.T, mat, 80)
                if w.N[:, 2].mean() > 0:
                    w = w.flipped()
                w.UV = w.V[:, :2].copy()
                if mat == 'amber':       # clear glass over the indicator; only its light is amber
                    w.mat = 'amber_l' if sg < 0 else 'amber_r'; chamber(w, x, .629, rx, .050, True)
                B.append(w)
                if d == 0 and mat == 'lamp':
                    B.append(lathe([(.015, -.02), (.015, .012), (.010, .018), (0, .019)], 12, 'chrome', 40).turned(rot('y', 90)).moved((sg * x, .629, float(zn(x, .629)) + .045)))
            B.append(box((sg * .640, .629, float(zn(.64, .629)) + .014), (.003, .108, .018), 'smoke'))
    else:
        add([s.part('slot', 'gap')])
        s.cut(lambda P: .645 - np.abs(P[:, 0]), 'hla', lambda P, N: P[:, 2] < -1.9, 'hl', .1, count=2)
        for sg, mat in ((-1, 'amber_l'), (1, 'amber_r')):
            s.name(mat, lambda P, N: P[:, 0] * sg > 0, 'hla'); add([chamber(s.part(mat, mat), .70, .629, .052, .050, True)])
        add([s.part('hl', 'lamp')])
    # ---- front bumper and dam: openings with fog lamps in them, slots in the lip
    face = lambda P, N: (N[:, 2] < -.2) & (P[:, 2] < -1.9)
    holes = [[(-.215, .300), (.215, .300), (.215, .352), (-.215, .352)], [(.262, .300), (.560, .307), (.548, .352), (.262, .352)], [(-.560, .307), (-.262, .300), (-.262, .352), (-.548, .352)],
             [(.300, .249), (.545, .249), (.538, .268), (.300, .268)], [(-.545, .249), (-.300, .249), (-.300, .268), (-.538, .268)]]
    for h in holes if d < 2 else holes[:3]:
        bf.cut(seen(rounded(h, .007, seg=3), FRONT, False), 'hole', face, 'body', (.03, .06, .2)[d])
    if d < 2:
        add([bf.part('hole', 'gap', (0, 0, .055)), bf.rim('hole', (0, 0, .055), 'trim')])
        zb = lambda x, y: ahead(bumper_f, x, y, -2.5, -1.7)
        for sg in (-1, 1):
            w = bowl(sg * .395, .327, .066, .023, 0, .025, 'fog', d, power=8)
            w.V[:, 2] += zb(w.V[:, 0], np.full(len(w.V), .327)) + .022; B.append(w)
            g = bowl(sg * .395, .327, .067, .024, 0, -.003, 'lens', d, power=8)
            g.V[:, 2] += zb(g.V[:, 0], np.full(len(g.V), .327)) + .020; B.append(g if g.N[:, 2].mean() < 0 else g.flipped())
        if d == 0:
            for y in (.317, .335):
                xs = np.linspace(-.21, .21, 5)
                B.append(bar([(-.010, -.003), (.010, -.003), (.010, .003), (-.010, .002)], np.stack([xs, xs * 0 + y, zb(xs, xs * 0 + .325) + .028], 1), 'grille', angle=30))
    else:
        bf.cut(seen([(.329, .304), (.461, .304), (.461, .350), (.329, .350)], FRONT), 'fog', face, 'hole', .05, count=2)
        add([bf.part('hole', 'gap'), bf.part('fog', 'fog')])
    add(plate((0, .447, -2.3065), .520, .112, 'plate_f', False, 0, True, d))
    # ---- tail: a black band with four-part lamps, the plate in its middle
    back = lambda P, N: (P[:, 2] > 2.073) & ((N[:, 2] > .3) | (np.abs(P[:, 0]) > .6))
    band = seen(TAIL, FRONT, False)
    s.cut(lambda P: np.maximum(band(P), 2.106 - P[:, 2]), 'band', back, 'body', (.025, .06, .2)[d])
    zt = lambda x, y: ahead(body, x, y, 2.5, 1.9)
    cells = [('tail', .372, .560, .670, .786), ('tail', .570, .90, .670, .786), ('reverse', .372, .560, .790, .856), ('amber', .570, .90, .790, .856)]
    names = []
    for n, (mat, x0, x1, y0, y1) in enumerate(cells):
        f = seen(rounded([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], .006, seg=2), FRONT)
        s.cut(f, 'c%d' % n, back, 'band', (.03, .06, .06)[d], count=2); names.append('c%d' % n)
    s.name('al', lambda P, N: P[:, 0] < 0, 'c3'); s.name('ar', lambda P, N: P[:, 0] > 0, 'c3')
    names = names[:3] + ['al', 'ar']
    for tag, mat, n in zip(names, ('tail', 'tail', 'reverse', 'amber_l', 'amber_r'), (0, 1, 2, 3, 3)):
        _, x0, x1, y0, y1 = cells[n]; x1 = min(x1, .80)
        add([chamber(s.part(tag, mat, (.003, .0, .0)[d]), (x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) / 2, (y1 - y0) / 2, n > 1)])
    if d == 0:
        add([s.rim(names, None, 'trim', .006)])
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
        add(wing(d))
        m = Shell(mirror, (-1.08, .82, -.76), (1.08, 1.08, -.52), (.022, .03)[d], (.0007, .003)[d], (.008, .02)[d])
        m.cut(lambda P: rbox(np.stack([np.abs(P[:, 0]), P[:, 1], P[:, 2]], 1), (.880, .962, -.578), (.083, .047, .05), .030), 'glass', lambda P, N: N[:, 2] > .5, fine=.02)
        add([m.part('body', 'paint'), m.part('glass', 'mirror', .006), m.rim('glass', (0, 0, -.006), 'trim')])
    else:
        add(wing(d) + [solid(mirror, (-1.08, .82, -.76), (1.08, 1.08, -.52), .05, 'paint', .006, .05)])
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
        inner = both(well(ARCH + (.012 if sz < 0 else .030), ARCH_Y, sz, .47, solidF, d, .225))
        add(inner); add([w.flipped() for w in inner] if d < 2 else [])        # seen from across the car as well
    add(underbody(d, -2.1, 2.1, .195, -.445, 2.15, (-WB, WB)))
    if d < 2:
        holes = [(f, w) if n < 3 else ((lambda P, f=f: f(P) + .022), w) for n, (f, w) in enumerate(panes)]
        add(lining(F, holes, arch, d, lambda c: (c[:, 1] > .42) & (c[:, 2] > -.90) & (c[:, 2] < 1.72) & ~((c[:, 1] < .93) & (c[:, 2] > 1.50)) & ~((c[:, 1] < .90) & (np.abs(c[:, 0]) < .62))))
        add(cabin(F, .28, -.82, 1.55, .86, .72, d))
        add(cowl(lambda x, y: -1.066 + (y - .908) * 1.639 + .22 * x * x, .905, -.55, .70, d))
        add(dashboard(.935, -.62, 1.40, -.38, d, .34))
        for x in (-.38, .38):
            add(seat(x, .50, .22, d, 'cloth'))
        add(bench(.53, 1.08, 1.30, d, 'cloth'))
        add(shelf(F, 1.004, 1.30, 0.66, d))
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
