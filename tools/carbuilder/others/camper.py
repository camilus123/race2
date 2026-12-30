"""A camper made from a flat-nosed bus with its engine behind: round lamps far apart in a black band, a tall white roof with a
window over the cab, curtains, an awning along the right-hand side, the upper half in cream."""
from fleet import *

TYRE, RIM = .325, .185
AF, AR = -1.220, 1.210
ARCH, ARCH_Y = .372, .332
L0, L1 = -2.170, 2.190
Z0 = -2.080
CREAM = (.86, .84, .77)

low = spline([(-2.2, .800), (-2.0, .838), (-1.6, .868), (-1.0, .884), (0, .890), (1.3, .888), (1.9, .872), (2.2, .840)])


def side_w(z, y):
    up, down = smax(y - 1.05, 0 * y, .08), smax(.62 - y, 0 * y, .08)
    return low(z) - .13 * up - .10 * up * up - .05 * down - .08 * down * down


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    f = smax((x - side_w(z, y)) * .97, y - 1.20, .03)
    f = smax(f, (L0 + .015 + .15 * x * x + .06 * x ** 6 + .13 * np.maximum(y - .74, 0) + .06 * np.maximum(.55 - y, 0) - z) * .97, .110)
    f = smax(f, z - (L1 - .01 - .06 * x * x - .05 * np.maximum(y - .9, 0)), .100)
    return smax(f, .25 + .09 * smooth(1.50, 2.0, np.abs(z)) + .08 * smooth(1.80, 2.08, np.abs(z)) - y, .02)


def house(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    roof = 1.850 - .060 * (np.maximum(-1.2 - z, 0) / .6) ** 2 - .070 * x * x - .10 * x ** 4
    f = smax((x - side_w(z, y)) * .97, y - roof, .090)
    f = smax(f, (Z0 + (y - 1.12) * .50 + .17 * x * x + .06 * x ** 6 - z) * .89, .070)
    f = smax(f, z - (L1 - .03 - .07 * x * x - .13 * np.maximum(y - 1.05, 0)), .090)
    return smax(f, 1.07 - y, .02)


def high(P):
    """The roof put on: moulded in one piece, its front sloping over the cab."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    f = smax(x - (.765 - .16 * np.maximum(y - 1.80, 0) - .30 * np.maximum(y - 1.95, 0) ** 2), y - (2.262 - .10 * x * x - .012 * (z - .4) ** 2), .080)
    f = smax(f, (-1.560 + (y - 1.78) * .85 + .20 * x * x - z) * .76, .090)
    f = smax(f, z - (2.010 - .30 * np.maximum(y - 1.80, 0) - .08 * x * x), .080)
    return smax(f, 1.755 - y, .02)


FRAME = rounded([(-1.930, 1.155), (-1.655, 1.690), (-.985, 1.700), (-.985, 1.150)], [.03, .06, .03, .03])
PANES = [rounded([(-1.820, 1.178), (-1.620, 1.660), (-1.020, 1.668), (-1.020, 1.178)], [.03, .05, .02, .02])]
LONG = [rounded([(a, 1.165), (b, 1.165), (b - k, 1.690), (a, 1.690)], .06) for a, b, k in ((-.800, .420, 0), (.560, 1.900, .06))]
WS = rounded([(-.765, 1.185), (0, 1.200), (.765, 1.185), (.700, 1.690), (0, 1.720), (-.700, 1.690)], [.07, 4, .07, .08, 4, .08])
RS = rounded([(-.660, 1.200), (.660, 1.200), (.610, 1.670), (0, 1.690), (-.610, 1.670)], [.07, .07, .08, 4, .08])
UPFRONT = rounded([(-.400, 1.905), (.400, 1.905), (.350, 2.110), (-.350, 2.110)], .04)


def build(d):
    c = Coach(d, lambda P: smin(body(P), house(P), .020), (-1.0, .1, L0 - .12), (1.0, 2.0, L1 + .12))
    c.give = (.20, .24, .31)[d]
    c.arches(circle_arch(ARCH, ARCH_Y, AF, AR), .028)
    up = lambda P, N: (np.abs(P[:, 0]) > .5) & (P[:, 1] > 1.10) & (np.abs(N[:, 0]) > .22)
    c.side_windows(FRAME, PANES, 1.10)
    for g in LONG:
        c.s.cut(seen(g, SIDE), 'pane' if d == 2 else 'seal', up, 'body', c.fine)
        if d < 2:
            i = lambda P, g=g: seen(g, SIDE)(P) + .022
            c.s.cut(i, 'pane', up, 'seal', c.fine); c.openings.append((i, up))
    c.screen(WS, lambda P, N: (P[:, 2] < -1.4) & (N[:, 2] < -.2) & (P[:, 1] > 1.14), .022)
    tail = lambda P, N: (N[:, 2] > .4) & (P[:, 2] > 1.8) & (P[:, 1] > .4)
    c.screen(RS, tail)
    c.glaze()
    c.gap(rounded([(-1.955, 1.115), (-1.950, .86), (-1.640, .72), (-1.600, .40)], [0, .1, .2, 0], closed=False))
    c.gap(rounded([(-.945, 1.745), (-.945, .72), (-.900, .55), (-.880, .40)], [0, .2, .2, 0], closed=False))
    c.gap([(-.88, .400), (.82, .400)])
    right = lambda P, N: (N[:, 0] > .3) & (P[:, 1] > .2)
    c.gap([(.490, 1.745), (.490, .40)], where=right)
    c.gap(rounded([(-.690, 1.76), (-.745, 1.12), (-.720, .80), (.720, .80), (.745, 1.12), (.690, 1.76)], [0, .1, .06, .06, .1, 0], closed=False), FRONT, tail, mirrored=False)
    c.gap(rounded([(-.700, .770), (.700, .770), (.690, .560), (-.690, .560), (-.700, .770)], [0, .03, .03, .03, 0], closed=False), FRONT, tail, mirrored=False)
    if d < 2:
        c.add(bar([(-.014, -.010), (.014, -.010), (.014, .010), (-.014, .010)], [(c.wide(z, 1.095) + .004, 1.095, z) for z in (.53, 1.2, 1.90)], 'gap' if d == 0 else 'trim', up=(1, 0, 0)))
    # nose
    nose = lambda P, N: (N[:, 2] < -.4) & (P[:, 2] < -1.8) & (P[:, 1] > .40)
    c.s.cut(seen(rounded([(-.735, .775), (.735, .775), (.735, .975), (-.735, .975)], .030), FRONT, False), 'mask', nose, 'body', c.fine)
    c.lamp(lambda P: np.hypot(np.abs(P[:, 0]) - .600, P[:, 1] - .875) - .090, 'lamp', nose, only='mask', rim='chrome', fine=(.025, .05, .06)[d])
    c.bars(-.480, .480, np.linspace(.800, .950, 6), -.004, h=.005, deep=.006)
    c.add(c.s.part('mask', 'trim'))
    c.patch(seen(rounded([(-.430, .590), (.430, .590), (.430, .685), (-.430, .685)], .015), FRONT, False), 'slot', 'gap', nose, deep=.03)
    c.bars(-.427, .427, (.622, .653), .010, h=.005)
    c.lamp(rounded([(.500, .600), (.660, .600), (.660, .668), (.500, .668)], .012), 'amber', nose, fine=.04)
    for kind, a, b, u, v in (('tail', .725, .815, .730, .850), ('amber', .725, .815, .858, .940), ('reverse', .725, .815, .660, .722)):
        c.lamp(rounded([(a, u), (b, u), (b, v), (a, v)], .010), kind, tail, fine=(.03, .04, .045)[d])
    c.s.cut(lambda P: 1.045 - P[:, 1], 'upper', None, 'body', (.05, .12, .2)[d])
    c.add(tint(c.s.part('upper', 'white_plastic'), *CREAM))
    c.finish_sheets(.31)
    # bumpers, black, with a step up at the corners
    for z0, s in ((L0 - .065, -1), (L1 + .060, 1)):
        x = np.array([-.880, -.850, -.760, -.40, 0, .40, .760, .850, .880]); q = np.array([.34, .20, .095, .025, 0, .025, .095, .20, .34])
        c.add(bar([(-.030, -.085), (.022, -.085), (.030, -.060), (.030, .060), (.022, .085), (-.030, .085)], np.stack([x, 0 * x + .455, z0 - s * q], 1), 'trim', up=(0, 1, 0), angle=30))
    c.plates((0, .465, L0 - .1005), (0, .640, L1 + .004))
    # the high roof, with its window; the awning; a vent on top
    lo, hi = (-.90, 1.70, -1.75), (.90, 2.36, 2.15)
    r = Shell(high, lo, hi, (.07, .10, .16)[d], (.004, .008, .016)[d], (.03, .06, .12)[d], (.2, .3, .5)[d], shade=(.04, .08, None)[d]); r.loose = c.loose * (1 if c.d < 2 else 2)
    r.cut(seen(UPFRONT, FRONT, False), 'pane', lambda P, N: (N[:, 2] < -.3) & (P[:, 2] < 0), 'body', (.04, .08, .1)[d])
    for g in (rounded([(-.30, 1.900), (.42, 1.900), (.42, 2.060), (-.30, 2.060)], .04), rounded([(.85, 1.900), (1.45, 1.900), (1.45, 2.060), (.85, 2.060)], .04)):
        r.cut(seen(g, SIDE), 'pane', lambda P, N: np.abs(N[:, 0]) > .3, 'body', (.04, .06, .08)[d])
    c.add(tint(r.part('body', 'white_plastic'), .90, .90, .87), r.part('pane', 'window' if d == 2 else 'gloss_black'))
    if d == 0:
        c.add(r.rim('pane', None, 'rubber', .004))
    c.add(tint(box((0, 2.272, .75), (.42, .060, .42), 'white_plastic', .02 if d == 0 else 0), .82, .82, .80))
    c.add(tint(box((.850, 1.822, .55), (.095, .100, 2.50), 'white_plastic', .02 if d < 2 else 0), .80, .80, .77))
    if d < 2:
        for z in (-.55, .55, 1.65):
            c.add(box((.810, 1.800, z), (.06, .05, .05), 'trim'))
        for sg in (-1, 1):                              # curtains
            for a, b in ((-.790, -.62), (.25, .410), (.57, .74), (1.68, 1.83)):
                n = 9 if d == 0 else 4
                z = np.linspace(a, b, n); x = sg * (.795 - .012 * (np.arange(n) % 2))
                p = np.stack([np.concatenate([x + sg * .030, x - sg * .03]), np.repeat([1.185, 1.665], n), np.tile(z, 2)], 1)
                T = np.array([t for i in range(n - 1) for t in ([i, i + 1, n + i + 1], [i, n + i + 1, n + i])])
                q = shaded(p, T, 'cloth', 60)
                c.add(tint([q, q.flipped()], .72, .40, .18, mat='cloth'))
    c.mirrors((.955, 1.225, -1.735), (.080, .100, .035), arm=.06)
    c.handles([(-1.060, 1.000)], .13, .030, .014, 'chrome')
    if d == 0:
        c.add(box((c.wide(-.70, 1.000) + .008, 1.000, -.78), (.03, .032, .14), 'chrome', .006), box((0, .905, L1 + .000), (.16, .035, .03), 'chrome', .006))
        g = lambda x, y: (x, y, Z0 + (y - 1.12) * .50 + .17 * x * x + .06 * x ** 6)
        c.add(wiper(g(-.64, 1.215), g(-.06, 1.245), (-.12, 1.135, -2.08), (0, .89, -.45), 1), wiper(g(.02, 1.235), g(.60, 1.215), (.52, 1.135, -2.03), (0, .89, -.45), 1))
        for k in range(5):                              # air for the engine behind the side windows
            c.add(both(box((c.wide(1.60 + k * .045, 1.110) + .001, 1.110, 1.60 + k * .045), (.012, .085, .022), 'gap')))
    c.exhaust((-.42, .300, 2.14), .022)
    c.underneath((AF, AR), ARCH, ARCH_Y, y=.25, x_in=.52, floor=.27, pipe=(-.42, 2.10), ends=(-1.95, 1.95))
    c.inside(lambda q: (q[:, 1] > .55) & (q[:, 2] > -2.0) & (q[:, 2] < 2.10), .46, (-1.93, 2.05), 1.08, .80, dash=(1.120, -1.66, 1.56, .30, .22), seats=[(-.42, .84, -.90), (.42, .84, -.90)],
             bench_=[(.84, 1.45, 1.30)], wheel=((-.42, 1.130, -1.43), .205, 50), screen=(lambda x, y: Z0 + (y - 1.12) * .50 + .17 * x * x + .06 * x ** 6, 1.125, -1.55), cloth='cloth_light')
    if d < 2:
        c.add(tint(box((-.55, .82, .30), (.45, .72, 1.05), 'white_plastic'), .50, .36, .22))       # cupboard and stove
    x = .770
    if d == 2:
        return {'body': c.body() + wheels_far(TYRE, .185, RIM, [(x, AF), (x, AR)], (.80, .80, .78))}, {}
    return {'body': c.body(), 'wheel_a': steel(TYRE, .185, RIM, .072, d, 12, (.80, .80, .78), 'chrome'), 'wheel_b': steel(TYRE, .185, RIM, .072, d, 12, (.55, .56, .57), 'trim'),
            'driver': driver(-.42, .84, -.90, (.60, .42, .16), (.42, .40, .38), (-.42, 1.130, -1.43))}, {
        'real': [4.61, 1.796, 2.300, 2.43], 'half_width': .902, 'half_width_mirrors': 1.040, 'height': 2.300, 'nose': L0 - .095, 'tail': L1 + .090,
        'wheels': {'radius': TYRE, 'half_track': x, 'front_z': AF, 'rear_z': AR}, 'headlights': [.60, .875, L0 + .04],
        'plate_front': [0, .465, L0 - .1030, 0], 'plate_rear': [0, .640, L1 + .0065, 0], 'plate_size': [.52, .112]}
