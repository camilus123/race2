"""A little four-wheel drive for farms and mountain huts: short, upright and square, round lamps with the indicators above them,
thin bright bumpers, coarse tyres."""
from fleet import *

TYRE, RIM = .345, .203
AF, AR = -1.120, 1.080
ARCH, ARCH_Y = .405, .352
L0, L1 = -1.790, 1.800

low = spline([(-1.80, .765), (-1.6, .782), (-1.1, .800), (0, .806), (1.0, .804), (1.80, .785)])
crease = pline([(-1.8, .850), (1.85, .880)])
top_y = spline([(-1.82, .955), (-1.5, .985), (-1.1, 1.010), (-.8, 1.030), (0, 1.045), (1.85, 1.050)])


def side_w(z, y):
    up, down = smax(y - crease(z), 0 * y, .08), smax(crease(z) - .02 - y, 0 * y, .08)
    return low(z) - .22 * up - .9 * up * up - .03 * down - .07 * down * down


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    top = top_y(z) - .040 * (x / .76) ** 3 + .010 * smooth(.56, .50, x) * smooth(-.70, -.85, z)
    f = smax((x - side_w(z, y)) * .96, (y - top) * .97, .045)
    f = smax(f, L0 + .07 * x * x + .06 * np.abs(y - .78) ** 1.5 - z, .035)
    f = smax(f, z - (L1 - .05 * x * x - .06 * np.maximum(y - .7, 0)), .045)
    return smax(f, .335 + .10 * smooth(1.45, 1.70, np.abs(z)) - y, .02)


def house(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    h = y - 1.03
    w = .752 - .20 * h - .16 * h * h - spline([(-.7, .024), (-.2, .005), (.4, 0), (1.80, .014)])(z)
    roof = 1.632 - .026 * (np.maximum(.10 - z, 0) / .5) ** 2 - .008 * (np.maximum(z - .6, 0) / .6) ** 2 - .035 * x * x - .08 * x ** 4
    f = smax((x - w) * .96, y - roof, .060)
    f = smax(f, (-.635 + (y - 1.03) * .76 + .13 * x * x - z) * .79, .035)
    f = smax(f, (z - (1.775 - (y - 1.02) * .27 - .06 * x * x)) * .96, .055)
    return smax(f, .95 - y, .02)


FRAME = rounded([(-.520, 1.055), (-.225, 1.530), (.8, 1.540), (1.525, 1.530), (1.665, 1.075), (1.640, 1.055)], [.02, .05, 4, .05, .04, .03])
PANES = [rounded([(-.440, 1.075), (-.200, 1.505), (.400, 1.514), (.400, 1.075)], [.015, .03, .02, .02]),
         rounded([(.480, 1.080), (.480, 1.512), (1.500, 1.505), (1.628, 1.090), (1.615, 1.080)], [.04, .04, .05, .03, .02])]
WS = rounded([(-.690, 1.060), (0, 1.072), (.690, 1.060), (.610, 1.535), (0, 1.552), (-.610, 1.535)], [.04, 4, .04, .05, 4, .05])
RS = rounded([(-.620, 1.085), (.620, 1.085), (.570, 1.520), (0, 1.530), (-.570, 1.520)], [.05, .05, .05, 4, .05])


def build(d):
    c = Coach(d, lambda P: smin(body(P), house(P), .016), (-.92, .2, L0 - .12), (.92, 1.75, L1 + .12))
    c.arches(lambda P: np.minimum(low_arch(ARCH, .780, ARCH_Y, AF, square=3.0)(P), low_arch(ARCH, .770, ARCH_Y, AR, square=3.0)(P)), .030)
    c.side_windows(FRAME, PANES, 1.00)
    c.screen(WS, lambda P, N: (P[:, 2] < .1) & (N[:, 2] < -.35) & (P[:, 1] > 1.01))
    tail = lambda P, N: (N[:, 2] > .4) & (P[:, 2] > 1.4) & (P[:, 1] > .45)
    c.screen(RS, tail)
    c.glaze()
    c.gap(rounded([(-.575, 1.050), (-.610, .85), (-.610, .42)], [0, .2, 0], closed=False))
    c.gap(rounded([(.440, 1.575), (.440, 1.00), (.440, .60), (.420, .42)], [0, 0, .1, 0], closed=False))
    c.gap([(-.62, .425), (.43, .425)])
    top = lambda P, N: (N[:, 1] > .4) & (P[:, 1] > .8) & (P[:, 1] < 1.1)
    c.gap(rounded([(.690, -1.74), (.700, -.64)], [0, 0], closed=False), TOP, top)
    c.gap(rounded([(-.600, 1.58), (-.665, 1.03), (-.560, .98), (-.560, .60), (.560, .60), (.560, .98), (.665, 1.03), (.600, 1.58)], [0, .03, .03, .03, .03, .03, .03, 0], closed=False), FRONT, tail, mirrored=False)
    nose = lambda P, N: (N[:, 2] < -.4) & (P[:, 2] < -1.5) & (P[:, 1] > .5)
    c.s.cut(seen(rounded([(-.690, .660), (.690, .660), (.690, .860), (-.690, .860)], .030), FRONT, False), 'mask', nose, 'body', c.fine)
    c.lamp(lambda P: np.hypot(np.abs(P[:, 0]) - .570, P[:, 1] - .760) - .086, 'lamp', nose, only='mask', rim='chrome', fine=(.025, .05, .06)[d])
    c.patch(seen(rounded([(-.455, .680), (.455, .680), (.455, .840), (-.455, .840)], .012), FRONT, False), 'grille', 'gap', nose, only='mask', deep=.035)
    if d < 2:
        for x in np.linspace(-.42, .42, 15 if d == 0 else 9):
            c.add(box((x, .760, L0 + .012 + .07 * x * x), (.010, .162, .020), 'alloy_dark'))
    c.add(c.s.part('mask', 'trim'))
    c.lamp(rounded([(.480, .880), (.690, .880), (.690, .942), (.480, .942)], .012), 'amber', nose, fine=(.035, .04, .025)[d])
    for kind, u, v in (('amber', .860, .930), ('tail', .775, .852), ('reverse', .710, .767)):
        c.lamp(rounded([(.615, u), (.725, u), (.725, v), (.615, v)], .008), kind, tail, fine=(.03, .04, .045)[d])
    c.finish_sheets(.42)
    # bumpers: a bent rail with rubber ends
    for s, e in ((-1, L0 - .060), (1, L1 + .060)):
        x = np.array([-.790, -.760, -.690, 0, .690, .760, .790]); z = np.array([.17, .06, .010, 0, .010, .06, .17])
        if d < 2:                   # points along the straight as well, so that a knock bends it
            more = np.sort(np.concatenate([x, [-.55, -.41, -.27, -.13, .13, .27, .41, .55]])); x, z = more, np.interp(more, x, z)
        c.add(bar([(-.022, -.050), (.022, -.050), (.022, .050), (-.022, .050)], np.stack([x, 0 * x + .510, e - s * z], 1), 'alloy', up=(0, 1, 0), angle=30))
        c.add(both(box((.42, .510, e + s * .024), (.05, .13, .03), 'rubber', .008 if d == 0 else 0)), both(box((.42, .510, e - s * .06), (.06, .06, .12), 'under')))
    c.plates((0, .565, L0 - .086), (0, .690, L1 + .004))
    c.mirrors((.838, 1.110, -.420), (.075, .060, .040), arm=.06)
    c.handles([(.330, .945)], .13, .026, .012, 'trim', 2)
    if d == 0:
        g = lambda x, y: (x, y, -.635 + (y - 1.03) * .76 + .13 * x * x)
        c.add(wiper(g(-.55, 1.095), g(-.08, 1.115), (-.14, 1.060, -.63), (0, .75, -.65), 1), wiper(g(.03, 1.105), g(.49, 1.095), (.42, 1.060, -.61), (0, .75, -.65), 1))
        c.add(antenna((.66, 1.02, -.72), .55, 20, 1))
        for x, h in ((-.30, .10), (.30, .10)):          # hinges of the tailgate
            c.add(box((x, 1.565, 1.625), (.05, .02, .05), 'trim'))
    if d < 2:                                           # mudflaps
        for x, z in ((.700, AF + .43), (.700, AR + .43)):
            c.add(both(box((x, .335, z), (.20, .24, .010), 'rubber')))
    c.exhaust((-.50, .345, 1.78), .021)
    c.underneath((AF, AR), ARCH, ARCH_Y + .02, y=.33, x_in=.44, floor=.36, pipe=(-.50, 1.75), ends=(-1.60, 1.60))
    c.inside(lambda q: (q[:, 1] > .55) & (q[:, 2] > -.58) & (q[:, 2] < 1.76), .42, (-.50, 1.60), .98, .68, dash=(1.035, -.28, 1.32, .26, .22), seats=[(-.34, .66, .48), (.34, .66, .48)],
             bench_=[(.68, 1.18, 1.20)], wheel=((-.34, 1.020, -.06), .19, 30), screen=(lambda x, y: -.635 + (y - 1.03) * .76 + .13 * x * x, 1.040, -.22))
    x = .690
    if d == 2:
        return {'body': c.body() + wheels_far(TYRE, .180, RIM, [(x, AF), (x, AR)], (.75, .75, .73))}, {}
    return {'body': c.body(), 'wheel_a': steel(TYRE, .180, RIM, .060, d, 8, (.80, .80, .78), 'trim'), 'wheel_b': steel(TYRE, .180, RIM, .060, d, 8, (.40, .41, .42), 'trim'),
            'driver': driver(-.34, .66, .48, (.23, .30, .18), (.30, .30, .30), (-.34, 1.020, -.06))}, {
        'real': [3.750, 1.624, 1.632, 2.20], 'half_width': .816, 'half_width_mirrors': .918, 'height': 1.632, 'nose': L0 - .087, 'tail': L1 + .100,
        'wheels': {'radius': TYRE, 'half_track': x, 'front_z': AF, 'rear_z': AR}, 'headlights': [.57, .760, L0 + .03],
        'plate_front': [0, .565, L0 - .0890, 0], 'plate_rear': [0, .690, L1 + .0065, 0], 'plate_size': [.52, .112]}
