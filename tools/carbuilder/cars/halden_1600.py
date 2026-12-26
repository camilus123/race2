"""Halden 1600: an early-nineties four-door saloon, the plain one: lamps behind one glass, a thin twin grille in the bonnet's
front edge, bumpers with dark lower halves, steel wheels under covers."""
import numpy as np
from shape import *
from mesh import *
from parts import *
from coach import *

NAME = 'halden_1600'
WB = 1.350
TYRE = .307
ARCH = .352
ARCH_Y = .314

# ---------------------------------------------------------------- lines of the body, front to back
low = spline([(-2.12, .660), (-2.0, .708), (-1.8, .757), (-1.6, .788), (-1.35, .808), (-1.0, .824), (-.75, .833), (0, .843), (.4, .843), (1.0, .836), (1.35, .826), (1.6, .810), (1.8, .789), (2.1, .737), (2.26, .700)])
crease = spline([(-2.1, .56), (-1.8, .622), (-1.5, .690), (-1.157, .718), (-.75, .747), (.33, .796), (1.3, .840), (2.1, .860), (2.3, .862)])
belt_y = spline([(-2.1, .632), (-1.95, .672), (-1.8, .712), (-1.673, .744), (-1.5, .778), (-1.265, .820), (-1.0, .860), (-.78, .892), (-.5, .905), (.3, .915), (1.3, .960), (1.7, .976), (2.26, .968)])
top_y = spline([(-2.12, .662), (-2.02, .702), (-1.85, .755), (-1.57, .819), (-1.29, .866), (-1.07, .893), (-.8, .925), (-.3, .945), (1.2, 1.010), (1.6, 1.022), (1.9, 1.013), (2.26, .990)])
lean = pline([(-1.0, .30), (-.7, .20), (.4, .18), (1.2, .20), (1.8, .40), (2.2, .50)])
fold = pline([(-2.05, .292), (-.85, .462)])
STEP = .004


def side_w(z, y):
    w, yc = low(z), crease(z)
    # The line along the side is an undercut of a few millimetres. It ends before the front wheel and at the rear lamps.
    here = smooth(-1.25, -1.08, z) * smooth(2.34, 2.22, z)
    up, down = smax(y - yc, 0 * y, .07 * (1 - here)), np.maximum(yc - y, 0)       # where it ends the bend is a round one
    x = w - lean(z) * up - 1.8 * up * up - STEP * here * smooth(yc + .003, yc - .009, y) + .003 - .125 * down * down
    # Behind the bumpers it is narrower, so that nothing shows through their openings.
    return x - .07 * smooth(.505, .43, y) * smooth(1.68, 1.78, np.abs(z))


def flare(P):
    """The wheel openings' soft lip."""
    y = np.maximum(P[:, 1] - ARCH_Y, 0)
    r = np.where(P[:, 2] < 0, np.hypot(P[:, 2] + WB, y), np.hypot(P[:, 2] - WB, y * 1.07)) - ARCH
    return .009 * np.exp(-(np.maximum(r - .008, 0) / .042) ** 2)


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    by, ty = belt_y(z), top_y(z)
    bx = side_w(z, by)
    top = ty - (ty - by) * (x / bx) ** 2.8 + .007 * smooth(fold(z) + .022, fold(z) - .022, x) * smooth(-.85, -1.0, z)
    f = smax((x - side_w(z, y) - flare(P)) * .96, (y - top) * .97, .050)
    kidney = .050 * smooth(.315, .262, x) * smooth(.72, .67, y)
    nose = -2.026 + .30 * x * x + (y - .555) * .24 - kidney + .20 * smooth(.505, .43, y)
    f = smax(f, (nose - z) * .97, .034 + .05 * smooth(.55, .68, x))
    tail = 2.262 - .045 * x * x - .13 * x ** 6 - .12 * smooth(.575, .49, y)
    f = smax(f, z - tail, .028 + .05 * smooth(.5, .68, x) * smooth(.98, .9, y))
    return smax(f, .188 + .13 * smooth(1.42, 1.62, np.abs(z)) - y, .02)


def house(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    h = y - .905
    w = .803 - .25 * h - .42 * h * h - spline([(-.9, .042), (-.6, .030), (-.12, .012), (.35, 0), (1.0, .008), (1.3, .018), (1.8, .050)])(z)
    side = (x - w) * .93
    roof = 1.391 - .036 * (np.maximum(.45 - z, 0) / .6) ** 2 - .027 * (np.maximum(z - .5, 0) / .6) ** 2 - .045 * x * x - .09 * x ** 4
    f = smax(side, y - roof, .060)
    ws = -.828 + (y - .907) * 1.60 + .22 * x * x
    f = smax(f, (ws - z) * .53, .045)
    rs = 1.725 - (y - 1.03) * 2.10 - .06 * x * x
    f = smax(f, (z - rs) * .43, .05)
    return smax(f, .82 + .11 * smooth(1.35, 1.75, z) - y, .02)          # towards the tail lamps it would stand out of the wing


def bumper_f(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    bow = (y - .47) ** 2         # no part of it is quite flat: reflections run clean along it then
    w = spline([(-2.1, .765), (-1.85, .801), (-1.68, .817), (-1.40, .834)])(z) - .50 * bow
    n = -2.115 + .40 * x * x + .16 * x ** 6 + 1.4 * bow
    f = smax(x - w, (n - z) * .95, .10)
    top = .523 + .022 * smooth(.25, .75, x)
    f = smax(f, y - top, .018)
    f = smax(f, .206 - y, .018)
    return smax(f, z + 1.40, .01)


def bumper_r(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    bow = (y - .555) ** 2
    w = spline([(1.40, .846), (1.7, .840), (1.95, .822), (2.3, .772)])(z) - .60 * bow
    n = 2.318 - .055 * x * x - .06 * x ** 6 - 1.3 * bow
    f = smax(x - w, (z - n) * .96, .14)
    f = smax(f, y - .592, .018)
    f = smax(f, .264 - y, .014)
    return smax(f, 1.40 - z, .01)


# ---------------------------------------------------------------- outlines
DLO = rounded([(-.705, .886), (-.110, 1.291), (.30, 1.308), (.68, 1.314), (.955, 1.309), (1.335, 1.010), (1.245, .950), (.40, .908)], [.012, .06, 2, 2, .05, .05, .03, 2])
GLASS = [rounded([(-.470, .914), (-.450, 1.045), (-.098, 1.279), (.380, 1.298), (.282, .919)], [.010, .03, .04, .012, .012]),
         rounded([(.424, .925), (.474, 1.300), (.68, 1.302), (.930, 1.298), (1.000, 1.230), (.970, .951)], [.012, .012, 2, .03, .012, .012]),
         rounded([(.995, .953), (1.024, 1.213), (1.313, 1.008), (1.240, .964)], [.010, .010, .035, .03])]
WS = rounded([(-.735, .915), (0, .945), (.735, .915), (.590, 1.291), (0, 1.322), (-.590, 1.291)], [.04, 4, .04, .05, 4, .05])
RS = rounded([(-.628, 1.036), (0, 1.024), (.628, 1.036), (.508, 1.303), (0, 1.325), (-.508, 1.303)], [.05, 4, .05, .05, 4, .05])
LAMP = rounded([(.316, .556), (.90, .546), (.90, .634), (.660, .672), (.324, .674)], [.008, .01, .01, .10, .008])
TAIL = rounded([(.418, .690), (.90, .690), (.90, .868), (.500, .868), (.466, .848)], [.008, .01, .01, .03, .03])
FLAP = rounded([(1.612, .672), (1.782, .678), (1.782, .806), (1.610, .800)], .022)
_front, _rear = circle_arch(ARCH, ARCH_Y, -WB, -WB), low_arch(.360, .643, ARCH_Y, WB, square=2.05)


def arch(P):
    return np.where(P[:, 2] < 0, _front(P), _rear(P))


def mirror(P):
    """A housing with a flat back on a foot in the corner of the door."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    front = np.clip((-.540 - z) / .105, 0, 1)
    a = np.abs(np.stack([(x - .888) / (.088 - .020 * front ** 2), (y - .958) / (.066 - .018 * front ** 2)], 1))
    f = smax(((a ** 4.0).sum(1) + front ** 3.0) ** (1 / 4) * .066 - .066, z + .528, .010)
    s = 1 - .65 * smooth(.755, .86, x)
    arm = (np.hypot((y - .930 - .02 * (1 - s)) / (.032 * s), (z + .585 - .02 * (1 - s)) / (.045 * s)) - 1) * .032 * s
    return smin(f, smax(arm, np.maximum(x - .87, .66 - x), .012), .040)


def build(d):
    """d: 0 near, 1 middle, 2 far. Returns {node: [pieces]} and the facts the game needs."""
    tol, lmin, cell = DETAIL[d]
    B = []
    add = B.extend
    fine = FINE[d]
    F = lambda P: smin(body(P), house(P), .016)
    side = lambda P, N: (np.abs(P[:, 0]) > .6) & (P[:, 2] > -1.2) & (P[:, 2] < 2.24)
    bonnet = lambda P, N: (N[:, 1] > .5) & (P[:, 2] < -.85) & (P[:, 1] > .6)
    guides = [*[(lambda P, e=e: P[:, 1] - crease(P[:, 2]) - e, side) for e in (-.0095, -.003, .0035)], *[(lambda P, e=e: np.abs(P[:, 0]) - fold(P[:, 2]) - e, bonnet) for e in (-.02, 0, .02)]]
    s = Shell(F, (-.95, .1, -2.25), (.95, 1.5, 2.4), cell, tol, lmin, .14, guides=guides if d < 2 else (), shade=(.018, .04, None)[d])
    bf = smooth_sheet(bumper_f, d, .46, -1.50, 97, fan=True)
    br = smooth_sheet(bumper_r, d, .50, 1.50, 97, fan=True)
    s.drop(bumper_f); s.drop(bumper_r); bf.drop(body); br.drop(body)
    add(open_arches((s, bf, br), arch, d))
    # ---- windows: one black frame a side, with three panes in it
    up = lambda P, N: (np.abs(P[:, 0]) > .42) & (P[:, 1] > .84) & (np.abs(N[:, 0]) > .22)
    front = lambda P, N: (P[:, 2] < .1) & (N[:, 2] < -.25) & (P[:, 1] > .86)
    rear = lambda P, N: (P[:, 2] > .95) & (N[:, 2] > .20) & (P[:, 1] > .97)
    s.cut(seen(DLO, SIDE), 'dlo', up, 'body', fine)
    if d < 2:
        for g in GLASS:
            s.cut(seen(g, SIDE), 'pane', up, 'dlo', fine)
    else:
        s.name('pane', lambda P, N: P[:, 1] > 0, 'dlo')
    screens = [(seen(WS, FRONT, False), front), (seen(RS, FRONT, False), rear)]
    for f, w in screens:
        s.cut(f, 'seal', w, 'body', fine)
        if d < 2:
            s.cut(lambda P: f(P) + .017, 'pane', w, 'seal', fine)
    if d == 2:
        s.name('pane', lambda P, N: P[:, 1] > 0, 'seal')
    add([s.part('pane', 'glass', .005 if d < 2 else 0)])
    if d < 2:
        add([s.rim('pane', None, 'rubber', .042)]); add(s.raised('dlo', 'trim', .0025)); add(s.raised('seal', 'rubber', .002))
    # ---- the rubbing strip along the doors
    flank = lambda P, N: (np.abs(N[:, 0]) > .5) & (np.abs(P[:, 0]) > .7)
    rub = lambda P: np.maximum(np.maximum(np.abs(P[:, 1] - .507 - .030 * P[:, 2]) - .017, -.957 - P[:, 2]), P[:, 2] - 1.20)
    s.cut(rub, 'rub', flank, 'body', (.03, .035, .035)[d])
    add(s.raised('rub', 'trim', .006) if d < 2 else [s.part('rub', 'trim')])
    # ---- shut lines
    if d == 0:
        gap = lambda line, view, where, **k: add(s.gap(line, view, where, **k))
        door = lambda P, N: (np.abs(N[:, 0]) > .3) & (np.abs(P[:, 0]) > .5) & (P[:, 1] > .22)
        curve = lambda p, n=26: np.stack([spline(np.stack([np.linspace(0, 1, len(p)), np.array(p)[:, k]], 1))(np.linspace(0, 1, n)) for k in (0, 1)], 1)
        gap(curve([(-.712, .902), (-.748, .80), (-.760, .66), (-.752, .48), (-.730, .304)]), SIDE, door)
        gap(rounded([(.446, 1.345), (.346, .912), (.328, .74), (.303, .313)], [0, .3, .5, 0], closed=False), SIDE, door)
        gap(curve([(1.085, 1.345), (1.158, 1.306), (1.262, 1.200), (1.360, 1.065), (1.350, .955), (1.300, .830), (1.208, .720), (1.103, .640), (1.022, .546), (.968, .430), (.944, .323)], 40), SIDE, door)
        gap([(-1.02, .3015), (1.02, .3240)], SIDE, door)
        top = lambda P, N: (N[:, 1] > .3) & (P[:, 1] > .62)
        gap(rounded([(0, -1.990), (.255, -1.972), (.335, -1.938), (.590, -1.866), (.662, -1.812), (.700, -1.40), (.728, -1.0), (.738, -.775)], [0, .1, .1, .5, .05, .6, .6, 0], closed=False), TOP, top)
        boot = lambda P, N: (N[:, 1] > .3) & (P[:, 2] > 1.6) & (P[:, 1] > .85) & (P[:, 1] < 1.06)
        gap([(.634, 1.665), (.622, 2.0), (.602, 2.30)], TOP, boot)
        lid = lambda P, N: (N[:, 2] > .4) & (P[:, 2] > 2.1)
        gap([(.601, 1.0), (.574, .87)], FRONT, lid)
        gap(rounded([(.424, .692), (.408, .656), (0, .650)], [0, .02, 0], closed=False), FRONT, lid)
        gap(np.concatenate([FLAP, FLAP[:1]]), SIDE, lambda P, N: (P[:, 0] > .5) & (N[:, 0] > .3), width=.0032)
    # ---- nose: the twin grille with its thin bright frame
    nose = lambda P, N: (N[:, 2] < -.3) & (P[:, 2] < -1.70)
    zn = lambda x, y: ahead(body, x, y, -2.4, -1.6)
    kid = [(.015, .532), (.236, .532), (.248, .640), (.240, .669), (.015, .669)]
    s.cut(seen(rounded(kid, [.012, .035, .03, .03, .012]), FRONT), 'ring', nose, 'body', (.02, .04, .05)[d], count=2)
    s.cut(seen(rounded([(.023, .541), (.230, .541), (.239, .638), (.232, .661), (.023, .661)], [.010, .030, .026, .024, .010]), FRONT), 'kid', nose, 'ring', (.02, .04, .05)[d], count=2)
    if d < 2:
        add(s.raised('ring', 'chrome', .004))
        add([s.part('kid', 'gap', (0, 0, .055)), s.rim('kid', (0, 0, .055), 'trim')])
        for x in np.linspace(.036, .222, 13 if d == 0 else 7):
            for sg in (-1, 1):
                ys = np.linspace(.536, .666, 4)
                B.append(bar([(-.0018, -.012), (.0018, -.012), (.0018, .012), (-.0018, .012)], np.stack([sg * x + 0 * ys, ys, zn(x + 0 * ys, ys) + .024], 1), 'grille', up=(0, 0, 1), angle=30, caps=False))
    else:
        add([s.part('ring', 'chrome'), s.part('kid', 'gap')])
    # ---- lamps: two round bowls behind one glass, the indicator at its end round the corner
    lamp_ = seen(LAMP, FRONT)
    s.cut(lambda P: np.maximum(lamp_(P), P[:, 2] + 1.763 + .31 * (P[:, 1] - .545)), 'hl', lambda P, N: (P[:, 2] < -1.65) & (P[:, 1] > .52) & (N[:, 1] < .9), 'body', (.02, .05, .06)[d], count=2)
    s.cut(lambda P: .656 - np.abs(P[:, 0]), 'ind', lambda P, N: P[:, 2] < -1.65, 'hl', .05, count=2)
    for sg, mat in ((-1, 'amber_l'), (1, 'amber_r')):
        s.name(mat, lambda P, N: P[:, 0] * sg > 0, 'ind'); add([chamber(s.part(mat, mat, (.003, 0, 0)[d]), .712, .608, .054, .058)])
    if d < 2:
        add([s.rim(['amber_l', 'amber_r'], (0, 0, .010), 'trim')])
        f = s.part('hl', 'lens', .002); f.UV = f.V[:, :2].copy(); B.append(f)
        add([s.rim('hl', (0, 0, .084), 'trim'), s.part('hl', 'trim', (0, 0, .082))])
        for x, r in ((.415, .047), (.571, .059)):
            z = float(zn(x, .612)) + .030
            for sg in (-1, 1):
                w = bowl(sg * x, .612, r, r, z, .046, 'lamp', d, power=2)
                B.append(w)
                B.append(lathe([(r, -.004), (r + .003, -.004), (r + .003, .006), (r, .006)], (28, 16)[d], 'alloy_dark', 40).turned(rot('y', 90)).moved((sg * x, .612, z)))
                if d == 0:
                    B.append(lathe([(.014, -.036), (.014, -.010), (.010, -.004), (0, -.003)], 12, 'chrome', 40).turned(rot('y', 90)).moved((sg * x, .612, z)))
    else:
        s.cut(seen([(.367, .563), (.626, .557), (.626, .666), (.367, .660)], FRONT), 'bowls', lambda P, N: P[:, 2] < -1.65, 'hl', .05, count=2)
        add([s.part('hl', 'trim'), s.part('bowls', 'lamp')])
    # ---- front bumper: a black band round it, the lower half dark, slots and fog lamps in that
    face = lambda P, N: (N[:, 2] < -.2) & (P[:, 2] < -1.75)
    round_ = lambda P, N: np.abs(N[:, 1]) < .7
    bf.cut(lambda P: np.abs(P[:, 1] - .477 - .022 * smooth(.25, .75, np.abs(P[:, 0]))) - .023, 'band', round_, 'body', (.03, .08, .1)[d])
    bf.cut(lambda P: P[:, 1] - .394 - .006 * smooth(.25, .75, np.abs(P[:, 0])), 'low', None, 'body', (.03, .08, .1)[d])
    add(bf.raised('band', 'trim', .004) if d < 2 else [bf.part('band', 'trim')])
    zb = lambda x, y: ahead(bumper_f, x, y, -2.4, -1.6)
    holes = [[(-.283, .262), (.283, .262), (.283, .384), (-.283, .384)], [(.325, .285), (.482, .290), (.482, .345), (.325, .345)], [(-.482, .290), (-.325, .285), (-.325, .345), (-.482, .345)]]
    for h in holes:
        bf.cut(seen(rounded(h, .009, seg=3), FRONT, False), 'hole', face, 'low', (.03, .06, .1)[d])
    fog = seen(rounded([(.512, .264), (.672, .270), (.690, .300), (.690, .338), (.505, .338)], [.012, .02, .02, .012, .012], seg=3), FRONT)
    bf.cut(fog, 'fogs', face, 'low', (.03, .05, .05)[d], count=2)
    if d < 2:
        add([bf.part('hole', 'gap', (0, 0, .055)), bf.rim('hole', (0, 0, .055), 'trim')])
        for y, a, b in ((.302, -.281, .281), (.343, -.281, .281), (.315, .326, .481), (.315, -.481, -.326)):
            xs = np.linspace(a, b, 7)
            B.append(bar([(-.012, -.004), (.012, -.004), (.012, .004), (-.012, .003)], np.stack([xs, xs * 0 + y, zb(np.abs(xs), xs * 0 + y) + .020], 1), 'grille', angle=30))
        add([bf.rim('fogs', (0, 0, .024), 'trim')])
        f = bf.part('fogs', 'lens', .006); f.UV = f.V[:, :2].copy(); B.append(f)
        for sg in (-1, 1):
            w = bowl(sg * .597, .303, .083, .032, 0, .030, 'fog', d, power=7)
            w.V[:, 2] += zb(np.abs(w.V[:, 0]), w.V[:, 1]) + .012; B.append(w)
    else:
        add([bf.part('hole', 'gap'), bf.part('fogs', 'fog')])
    B.append(box((0, .447, -2.110), (.535, .122, .024), 'trim', .004 if d == 0 else 0))
    add(plate((0, .447, -2.1260), .520, .112, 'plate_f', False, 0, d < 1, d))
    # ---- tail lamps in three rows; the plate in a hollow of the boot lid under a black grip
    back = lambda P, N: (P[:, 2] > 2.04) & ((N[:, 2] > .3) | (np.abs(P[:, 0]) > .6)) & (N[:, 1] < .7)
    tl = seen(TAIL, FRONT)
    s.cut(lambda P: np.maximum(tl(P), 2.078 + .27 * (P[:, 1] - .696) - P[:, 2]), 'tl0', back, 'body', (.025, .06, .06)[d], count=2)
    s.cut(lambda P: .746 - P[:, 1], 'tl1', back, 'tl0', .05); s.cut(lambda P: .801 - P[:, 1], 'tl2', back, 'tl1', .05)
    s.cut(lambda P: np.abs(P[:, 0]) - .558 - .25 * (P[:, 1] - .80), 'rev', back, 'tl2', .05, count=2)
    s.name('al', lambda P, N: P[:, 0] < 0, 'tl2'); s.name('ar', lambda P, N: P[:, 0] > 0, 'tl2')
    for tag, mat, x, y, w, h in (('tl0', 'tail', .585, .718, .165, .027), ('tl1', 'tail', .590, .773, .160, .027), ('rev', 'reverse', .515, .835, .048, .033), ('al', 'amber_l', .660, .835, .090, .033), ('ar', 'amber_r', .660, .835, .090, .033)):
        add([chamber(s.part(tag, mat, (.003, 0, 0)[d]), x, y, w, h, tag == 'rev')])
    if d == 0:
        add([s.rim(['tl0', 'tl1', 'rev', 'al', 'ar'], None, 'trim', .006)])
    zt = lambda x, y: ahead(body, x, y, 2.5, 1.9)
    s.cut(seen(rounded([(-.275, .678), (.275, .678), (.275, .812), (-.275, .812)], .016), FRONT, False), 'rec', back, 'body', .05)
    add([s.part('rec', 'paint', .016), s.rim('rec', (0, 0, -.016), 'paint')] if d < 2 else [s.part('rec', 'paint')])
    add(plate((0, .744, 2.2560 if d < 2 else 2.268), .520, .112, 'plate_r', True, 0, True, d))
    xs = np.array([-.258, -.250, -.235, 0, .235, .250, .258]); ys = np.array([.800, .820, .831, .834, .831, .820, .800])
    B.append(bar([(-.012, -.012), (.012, -.012), (.012, .008), (.006, .012), (-.006, .012), (-.012, .008)], np.stack([xs, ys, xs * 0 + 2.266], 1), 'trim', up=(0, 0, 1), angle=40))
    if d == 0:
        B.append(lathe([(.011, 0), (.010, .003), (0, .0035)], 14, 'steel', 40).turned(rot('y', -90)).moved((0, .868, float(zt(0, .868)) - .0005)))
    # ---- rear bumper and pipe
    br.cut(lambda P: np.abs(P[:, 1] - .549) - .025, 'band', round_, 'body', (.03, .08, .1)[d])
    br.cut(lambda P: P[:, 1] - .420, 'low', None, 'body', (.03, .08, .1)[d])
    add(br.raised('band', 'trim', .004) if d < 2 else [br.part('band', 'trim')])
    add(tailpipe((-.50, .232, 2.235), .022, .30, d))
    add(belly((s, bf, br), d, .32, dark='low'))
    # ---- parts bolted on
    lo, hi = (-1.02, .82, -.70), (1.02, 1.07, -.46)
    if d < 2:
        m = Shell(mirror, lo, hi, (.022, .03)[d], (.0007, .003)[d], (.008, .02)[d])
        m.cut(lambda P: rbox(np.stack([np.abs(P[:, 0]), P[:, 1], P[:, 2]], 1), (.888, .958, -.528), (.074, .051, .05), .020), 'glass', lambda P, N: N[:, 2] > .5, fine=.02)
        add([m.part('body', 'trim'), m.part('glass', 'mirror', .005), m.rim('glass', (0, 0, -.005), 'trim')])
    else:
        add([solid(mirror, lo, hi, .05, 'trim', .006, .05)])
    wide = lambda z, y: float(side_w(np.array([z]), np.array([y]))[0])
    for z, y in ((.166, .812), (1.082, .846)):
        add(both(handle((wide(z, y) - .002, y, z), .188, .040, .010, 'trim', d, 7)))
    if d == 0:
        for sg in (-1, 1):
            B.append(box((sg * (wide(-.888, .546) - .002), .546, -.888), (.016, .032, .124), 'trim', .004)); B.append(box((sg * (wide(-.900, .546) + .003), .546, -.905), (.014, .020, .072), 'amber_l' if sg < 0 else 'amber_r', .003))
        g = lambda x, y: (x, y, -.828 + (y - .907) * 1.60 + .22 * x * x - .002)
        lift = (0, .53, -.85)
        add(wiper(g(-.63, .962), g(-.06, .990), (-.10, .930, -.840), lift, d)); add(wiper(g(.03, .985), g(.55, .960), (.44, .925, -.800), lift, d))
        add(antenna((.0, 1.352, 1.02), .16, 40, d))
    # ---- wheel wells, underside, inside
    solidF = lambda P: np.minimum(body(P), np.minimum(bumper_f(P), bumper_r(P)))
    for sz in (-WB, WB):
        inner = both(well(ARCH + (.012 if sz < 0 else .030), ARCH_Y, sz, .47, solidF, d, .225, .024))
        add(inner); add([w.flipped() for w in inner] if d < 2 else [])        # seen from across the car as well
    add(underbody(d, -1.95, 2.15, .190, -.45, 2.20, (-WB, WB)))
    if d < 2:
        holes = [(seen(g, SIDE), up) for g in GLASS] + [((lambda P, f=f: f(P) + .017), w) for f, w in screens]
        add(lining(F, holes, arch, d, lambda c: (c[:, 1] > .42) & (c[:, 2] > -.68) & (c[:, 2] < 1.80) & ~((c[:, 1] < .95) & (c[:, 2] > 1.52)) & ~((c[:, 1] < .90) & (np.abs(c[:, 0]) < .62))))
        add(cabin(F, .28, -.62, 1.62, .86, .72, d))
        add(cowl(lambda x, y: -.828 + (y - .907) * 1.60 + .22 * x * x, .908, -.33, .70, d))
        add(dashboard(.930, -.40, 1.40, -.38, d, .34))
        for x in (-.38, .38):
            add(seat(x, .49, .42, d, 'cloth'))
        add(bench(.52, 1.17, 1.28, d, 'cloth'))
        add(shelf(F, 1.022, 1.38, 0.62, d))
        add(steering_wheel((-.38, .890, -.19), .19, 24, d))
        B.append(box((0, .940, 1.52), (1.26, .02, .44), 'cloth'))
        if d == 0:
            B.append(box((0, 1.285, -.02), (.24, .06, .02), 'trim', .008))
    else:
        B.append(box((0, .62, .35), (1.36, .5, 1.8), 'gap'))
    wheel = lambda: covered_wheel(TYRE, .185, .1905, .074, d)
    N = {'body': [p for p in B if p is not None and len(p.T)], 'wheel_f': wheel(), 'wheel_r': wheel()}
    if d < 2:
        N['wheel_f'] += disc(.143, .020, d); N['wheel_r'] += disc(.120, .020, d)
    if d == 0:
        N['hub_f'] = [caliper(.143, .020, 0)]; N['hub_r'] = [caliper(.120, .020, 0)]
    return N, {
        'real': [4.433, 1.698, 1.393, 2.700], 'half_width': .849, 'half_width_mirrors': .966, 'height': 1.393, 'fog_colour': '#c4c2b6',
        'wheels': {'radius': TYRE, 'half_track_f': .709, 'half_track_r': .7155, 'front_z': -WB, 'rear_z': WB},
        'headlights': [.50, .612, -1.95], 'plate_front': [0, .447, -2.1285, 0], 'plate_rear': [0, .744, 2.2585, 0], 'plate_size': [.52, .112],
        'exhausts': [[-.50, .232, 2.235]], 'nose': -2.115, 'tail': 2.318,
    }
