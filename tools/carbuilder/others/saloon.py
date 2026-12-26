"""An upright four-door saloon of the early eighties: straight lines, oblong lamps at the ends of a black grille, black bumpers."""
from fleet import *

WB, TYRE, RIM = 1.275, .296, .172
ARCH, ARCH_Y = .334, .300
L0, L1 = -2.06, 2.26

low = spline([(-2.06, .770), (-1.9, .790), (-1.5, .813), (-1.0, .828), (0, .838), (.9, .835), (1.5, .822), (1.95, .800), (2.26, .775)])
crease = pline([(-2.1, .690), (-1.0, .715), (.4, .735), (2.3, .750)])
top_y = spline([(-2.10, .800), (-1.95, .822), (-1.6, .850), (-1.2, .880), (-.9, .905), (-.6, .925), (.2, .940), (1.2, .955), (1.6, .955), (1.95, .945), (2.30, .925)])


def side_w(z, y):
    c = crease(z)
    up, down = smax(y - c, 0 * y, .08), smax(c - .02 - y, 0 * y, .08)
    x = low(z) - .16 * up - .9 * up * up - .10 * down * down
    return x - .05 * smooth(.50, .42, y) * smooth(1.70, 1.80, np.abs(z))


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    ty = top_y(z)
    top = ty - .055 * (x / .80) ** 3 + .010 * smooth(.40, .34, x) * smooth(-.80, -.95, z)
    f = smax((x - side_w(z, y)) * .97, (y - top) * .97, .045)
    f = smax(f, L0 + .035 + .10 * x * x + (y - .60) * .10 - z, .035)
    f = smax(f, z - (L1 - .045 - .06 * x * x - (y - .6) * .12), .035)
    return smax(f, .20 + .13 * smooth(1.45, 1.70, np.abs(z)) - y, .02)


def house(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    h = y - .92
    w = .782 - .25 * h - .22 * h * h - spline([(-.9, .030), (-.3, .008), (.4, 0), (1.0, .010), (1.7, .040)])(z)
    roof = 1.392 - .030 * (np.maximum(.35 - z, 0) / .6) ** 2 - .020 * (np.maximum(z - .5, 0) / .6) ** 2 - .035 * x * x - .08 * x ** 4
    f = smax((x - w) * .95, y - roof, .055)
    f = smax(f, (-.800 + (y - .92) * 1.28 + .16 * x * x - z) * .61, .04)
    f = smax(f, (z - (1.560 - (y - .95) * 1.18 - .06 * x * x)) * .64, .045)
    return smax(f, .84 - y, .02)


def bumper_f(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    bow = (y - .45) ** 2
    f = smax(x - (.825 - .02 * smooth(-1.7, -2.1, z) - .5 * bow), (L0 - .045 + .10 * x * x + .10 * x ** 6 + 1.2 * bow - z) * .96, .08)
    f = smax(f, y - .545, .022)
    return smax(smax(f, .300 - y, .025), z + 1.55, .01)


def bumper_r(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    bow = (y - .46) ** 2
    f = smax(x - (.825 - .5 * bow), (z - (L1 + .045 - .08 * x * x - .08 * x ** 6 - 1.2 * bow)) * .96, .08)
    f = smax(f, y - .555, .022)
    return smax(smax(f, .335 - y, .025), 1.55 - z, .01)


FRAME = rounded([(-.690, .930), (-.165, 1.322), (.95, 1.322), (1.330, .985), (1.300, .945)], [.02, .05, .06, .03, .03])
PANES = [rounded([(-.600, .950), (-.140, 1.298), (.215, 1.300), (.190, .950)], [.012, .03, .02, .02]),
         rounded([(.262, .950), (.285, 1.300), (.800, 1.298), (.985, 1.140), (.985, .955)], [.02, .02, .03, .03, .02]),
         rounded([(1.030, .960), (1.030, 1.130), (1.090, 1.140), (1.262, .985), (1.250, .965)], .015)]
WS = rounded([(-.722, .945), (0, .962), (.722, .945), (.600, 1.318), (0, 1.338), (-.600, 1.318)], [.04, 4, .04, .05, 4, .05])
RS = rounded([(-.655, .990), (0, .982), (.655, .990), (.560, 1.315), (0, 1.335), (-.560, 1.315)], [.05, 4, .05, .05, 4, .05])


def build(d):
    F = lambda P: smin(body(P), house(P), .018)
    ridge = lambda P, N: (np.abs(P[:, 0]) > .6) & (P[:, 1] < .8)
    c = Coach(d, F, (-.95, .1, L0 - .15), (.95, 1.5, L1 + .15), guides=[(lambda P: P[:, 1] - crease(P[:, 2]), ridge)])
    f, r = c.bumper(bumper_f, .42, -1.64), c.bumper(bumper_r, .43, 1.64)
    c.arches(circle_arch(ARCH, ARCH_Y, -WB, WB))
    c.side_windows(FRAME, PANES, .88)
    c.screen(WS, lambda P, N: (P[:, 2] < .1) & (N[:, 2] < -.25) & (P[:, 1] > .9))
    c.screen(RS, lambda P, N: (P[:, 2] > .9) & (N[:, 2] > .25) & (P[:, 1] > .955))
    c.glaze()
    flank = lambda P, N: (np.abs(N[:, 0]) > .6) & (np.abs(P[:, 0]) > .7)
    c.patch(lambda P: np.maximum(np.abs(P[:, 1] - .565) - .021, np.abs(P[:, 2]) - .905), 'rub', 'trim', flank, high=.007)
    # shut lines
    c.gap(rounded([(-.735, .925), (-.755, .70), (-.735, .30)], [0, .3, 0], closed=False))
    c.gap([(.238, 1.345), (.228, .92), (.215, .30)])
    c.gap(rounded([(1.010, 1.345), (1.005, .93), (.985, .72), (.875, .52), (.840, .30)], [0, .05, .10, .3, 0], closed=False))
    c.gap([(-.76, .305), (.86, .305)])
    top = lambda P, N: (N[:, 1] > .4) & (P[:, 1] > .7) & (P[:, 1] < 1.0)
    c.gap(rounded([(0, -1.985), (.700, -1.930), (.725, -.79)], [0, .03, 0], closed=False), TOP, top)
    c.gap(rounded([(.690, 1.60), (.680, 2.16), (0, 2.185)], [0, .03, 0], closed=False), TOP, top)
    round_ = lambda P, N: np.abs(N[:, 1]) < .7
    for q in (f, r):            # a groove along the bumpers
        c.gap([(0, .487), (1, .487)], FRONT, round_, .012, shell=q)
    # nose: a black band from lamp to lamp
    nose = lambda P, N: (N[:, 2] < -.4) & (P[:, 2] < -1.75) & (P[:, 1] > .55)
    band = rounded([(-.755, .600), (.755, .600), (.755, .765), (-.755, .765)], .014)
    c.s.cut(seen(band, FRONT, False), 'band', nose, 'body', c.fine)
    c.patch(seen(rounded([(-.405, .612), (.405, .612), (.405, .753), (-.405, .753)], .008), FRONT, False), 'grille', 'gap', nose, only='band', deep=.045)
    c.bars(-.403, .403, np.linspace(.632, .733, 5), .010)
    c.lamp(rounded([(.430, .614), (.688, .614), (.688, .751), (.430, .751)], .012), 'lamp', nose, only='band')
    c.lamp(rounded([(.698, .614), (.90, .614), (.90, .751), (.698, .751)], .010), 'amber', lambda P, N: (P[:, 2] < -1.75) & (P[:, 1] > .58) & (N[:, 1] < .7), only=['band', 'body'], upto=-1.885)
    c.add(c.s.part('band', 'trim'))
    # tail: lamps in three parts, the plate between them
    tail = lambda P, N: (N[:, 2] > .4) & (P[:, 2] > 1.9) & (P[:, 1] > .5)
    c.s.cut(seen(rounded([(.395, .615), (.768, .615), (.768, .800), (.395, .800)], .014), FRONT), 'back', tail, 'body', c.fine)
    for kind, a, b in (('reverse', .405, .485), ('tail', .493, .655), ('amber', .663, .758)):
        c.lamp(rounded([(a, .626), (b, .626), (b, .789), (a, .789)], .006), kind, tail, only='back', rim=None)
    c.add(c.s.part('back', 'trim'))
    c.patch(seen(rounded([(-.375, .625), (.375, .625), (.375, .790), (-.375, .790)], .012), FRONT, False), 'panel', 'trim', tail)
    c.plates((0, .430, L0 - .0500), (0, .708, L1 - .040))
    c.finish_sheets(.27)
    # put on
    c.mirrors((.872, .975, -.560), arm=.07)
    c.handles([(.120, .800), (.880, .815)])
    if d == 0:
        c.add(wiper((-.56, .975, -.770 + .05), (-.05, .995, -.700), (-.08, .945, -.79), (0, .6, -.78), 1), wiper((.03, .985, -.705), (.52, .975, -.70), (.46, .945, -.77), (0, .6, -.78), 1))
        c.add(antenna((.62, .935, -.85), .55, 30, 1))
    c.exhaust((-.48, .262, 2.20), .021)
    c.underneath((-WB, WB), ARCH, ARCH_Y, pipe=(-.48, 2.15), ends=(-1.85, 2.0))
    c.inside(lambda q: (q[:, 1] > .45) & (q[:, 2] > -.72) & (q[:, 2] < 1.60) & ~((q[:, 1] < .95) & (q[:, 2] > 1.40)), .28, (-.62, 1.50), .86, .71, dash=(.925, -.42, 1.40),
             seats=[(-.36, .50, .38), (.36, .50, .38)], bench_=[(.52, 1.10, 1.26)], wheel=((-.36, .885, -.22), .19, 24),
             screen=(lambda x, y: -.800 + (y - .92) * 1.28 + .16 * x * x, .925, -.36), shelf_=(.968, 1.22, .62))
    x = .700
    if d == 2:
        return {'body': c.body() + wheels_far(TYRE, .165, RIM, [(x, -WB), (x, WB)])}, {}
    return {'body': c.body(), 'wheel_a': steel(TYRE, .165, RIM, .070, d), 'wheel_b': cover(TYRE, .165, RIM, .072, d), 'driver': driver(-.36, .50, .38, wheel=(-.36, .885, -.22))}, {
        'real': [4.41, 1.676, 1.392, 2.55], 'half_width': .84, 'half_width_mirrors': .960, 'height': 1.392, 'nose': L0 - .050, 'tail': L1 + .050,
        'wheels': {'radius': TYRE, 'half_track': x, 'front_z': -WB, 'rear_z': WB}, 'headlights': [.56, .68, L0 + .02],
        'plate_front': [0, .430, L0 - .0530, 0], 'plate_rear': [0, .708, L1 - .0370, 0], 'plate_size': [.52, .112]}
