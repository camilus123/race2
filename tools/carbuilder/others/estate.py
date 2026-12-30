"""A big, square estate of the seventies that was still being made in the nineties: an upright grille in a bright frame, long
bumpers standing off the body, three windows a side, an upright tail with lamps at the corners."""
from fleet import *

WB, TYRE, RIM = 1.325, .312, .180
ARCH, ARCH_Y = .350, .317
L0, L1 = -2.22, 2.25
AF, AR = -1.355, 1.295

low = spline([(-2.25, .790), (-2.0, .808), (-1.5, .832), (-1.0, .846), (0, .855), (1.2, .853), (1.9, .845), (2.28, .828)])
crease = pline([(-2.2, .735), (0, .765), (2.3, .790)])
top_y = spline([(-2.25, .845), (-2.0, .865), (-1.6, .885), (-1.2, .905), (-.9, .925), (-.5, .945), (.4, .955), (2.3, .965)])


def side_w(z, y):
    up, down = smax(y - crease(z), 0 * y, .08), smax(crease(z) - .015 - y, 0 * y, .08)
    return low(z) - .20 * up - .8 * up * up - .05 * down - .10 * down * down


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    top = top_y(z) - .040 * (x / .80) ** 3 + .018 * smooth(.36, .28, x) * smooth(-.82, -1.0, z)
    f = smax((x - side_w(z, y)) * .97, (y - top) * .97, .040)
    f = smax(f, L0 + .05 * x * x + (y - .60) * .04 + .05 * smooth(.30, .36, x) - z, .030)
    f = smax(f, z - (L1 - .05 * x * x - .03 * (y - .6)), .040)
    return smax(f, .21 + .13 * smooth(1.55, 1.80, np.abs(z)) + .06 * smooth(1.85, 2.12, np.abs(z)) - y, .02)


def house(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    h = y - .94
    w = .800 - .22 * h - .16 * h * h - spline([(-.9, .030), (-.3, .006), (.4, 0), (1.4, .004), (2.3, .020)])(z)
    roof = 1.445 - .032 * (np.maximum(.25 - z, 0) / .6) ** 2 - .010 * (np.maximum(z - .8, 0) / .8) ** 2 - .030 * x * x - .07 * x ** 4
    f = smax((x - w) * .96, y - roof, .055)
    f = smax(f, (-.815 + (y - .94) * 1.26 + .13 * x * x - z) * .62, .035)
    f = smax(f, (z - (2.235 - (y - .92) * .30 - .06 * x * x)) * .95, .050)
    return smax(f, .86 - y, .02)


def bumper(z0, s, wide):
    def f(P):
        x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2] * s
        bow = (y - .455) ** 2
        g = smax(x - (wide - .4 * bow), (z - (z0 - .06 * x * x - .08 * x ** 6 - .8 * bow)) * .97, .06)
        return smax(smax(smax(g, y - .545, .025), .365 - y, .025), 1.50 - z, .01)
    return f


bumper_f, bumper_r = bumper(2.350, -1, .845), bumper(2.375, 1, .850)

FRAME = rounded([(-.700, .955), (-.215, 1.370), (.9, 1.378), (1.970, 1.366), (2.105, .985), (2.075, .960)], [.02, .05, 4, .05, .04, .03])
PANES = [rounded([(-.605, .975), (-.190, 1.345), (.235, 1.352), (.225, .975)], [.012, .03, .02, .02]),
         rounded([(.285, .975), (.292, 1.352), (.985, 1.354), (1.030, 1.320), (1.030, .975)], [.02, .02, .03, .03, .02]),
         rounded([(1.095, .978), (1.095, 1.352), (1.945, 1.342), (2.070, .990), (2.055, .980)], [.03, .03, .04, .03, .02])]
WS = rounded([(-.740, .965), (0, .980), (.740, .965), (.640, 1.372), (0, 1.390), (-.640, 1.372)], [.04, 4, .04, .05, 4, .05])
RS = rounded([(-.690, 1.010), (.690, 1.010), (.625, 1.365), (0, 1.378), (-.625, 1.365)], [.05, .05, .05, 4, .05])

SPLIT = [(lambda P: (P[:, 2] < -2.10) & (np.abs(P[:, 0]) < .34) & (P[:, 1] > .57) & (P[:, 1] < .86), .085)]        # the grille, to be dented with the nose


def build(d):
    c = Coach(d, lambda P: smin(body(P), house(P), .016), (-.97, .1, L0 - .12), (.97, 1.55, L1 + .12), guides=[(lambda P: P[:, 1] - crease(P[:, 2]), lambda P, N: (np.abs(P[:, 0]) > .6) & (P[:, 1] < .85))])
    c.give = (.20, .42, .22)[d]
    f, r = c.bumper(bumper_f, .45, -1.72), c.bumper(bumper_r, .45, 1.72)
    c.arches(lambda P: np.where(P[:, 2] < 0, circle_arch(ARCH, ARCH_Y, AF, AF)(P), low_arch(.360, .650, ARCH_Y, AR)(P)), .024)
    c.side_windows(FRAME, PANES, .90)
    c.screen(WS, lambda P, N: (P[:, 2] < .1) & (N[:, 2] < -.25) & (P[:, 1] > .92))
    tail = lambda P, N: (N[:, 2] > .4) & (P[:, 2] > 1.8) & (P[:, 1] > .5)
    c.screen(RS, tail)
    c.glaze()
    c.patch(lambda P: np.maximum(np.maximum(np.abs(P[:, 1] - .590) - .022, -.955 - P[:, 2]), P[:, 2] - .900), 'rub', 'trim', lambda P, N: (np.abs(N[:, 0]) > .6) & (np.abs(P[:, 0]) > .7), high=.007)
    c.gap(rounded([(-.770, .950), (-.790, .70), (-.775, .30)], [0, .3, 0], closed=False))
    c.gap([(.255, 1.395), (.250, .92), (.240, .30)])
    c.gap(rounded([(1.060, 1.395), (1.060, .92), (1.020, .72), (.920, .55), (.890, .30)], [0, .05, .12, .2, 0], closed=False))
    c.gap([(-.79, .305), (.905, .305)])
    top = lambda P, N: (N[:, 1] > .4) & (P[:, 1] > .7) & (P[:, 1] < 1.0)
    c.gap(rounded([(.340, -2.20), (.725, -2.150), (.745, -.81)], [0, .03, 0], closed=False), TOP, top)
    c.gap(rounded([(-.655, 1.42), (-.720, .95), (-.640, .90), (-.640, .57), (.640, .57), (.640, .90), (.720, .95), (.655, 1.42)], [0, .03, .03, .03, .03, .03, .03, 0], closed=False), FRONT, tail, mirrored=False)
    # nose: an upright grille in a bright frame, oblong lamps, tall indicators round the corners
    nose = lambda P, N: (N[:, 2] < -.4) & (P[:, 2] < -2.0) & (P[:, 1] > .54)
    c.patch(seen(rounded([(-.312, .590), (.312, .590), (.312, .835), (-.312, .835)], .014), FRONT, False), 'ring', 'chrome', nose, high=.006)
    if d < 2:
        c.add(box((0, .7125, L0 - .008), (.580, .206, .004), 'gap'))
        n = 21 if d == 0 else 11
        for x in np.linspace(-.275, .275, n):
            c.add(box((x, .7125, L0 - .013), (.007, .206, .012), 'trim'))
        c.add(box((0, .7125, L0 - .019), (.022, .206, .010), 'chrome'))
    c.lamp(rounded([(.350, .610), (.645, .610), (.645, .800), (.350, .800)], .014), 'lamp', nose, rim='chrome')
    c.lamp(rounded([(.665, .610), (.92, .610), (.92, .800), (.665, .800)], .010), 'amber', lambda P, N: (P[:, 2] < -1.9) & (P[:, 1] > .55) & (N[:, 1] < .7), upto=-2.085)
    # tail: tall lamps at the corners, from the bumper to the window
    c.s.cut(lambda P: np.maximum(seen(rounded([(.665, .600), (.92, .600), (.92, .945), (.665, .945)], .012), FRONT)(P), 2.130 - P[:, 2]), 'back', lambda P, N: (P[:, 2] > 1.9) & (P[:, 1] > .5) & (N[:, 1] < .7), 'body', c.fine)
    for kind, u, v in (('amber', .848, .935), ('tail', .705, .838), ('reverse', .612, .695)):
        c.lamp(lambda P: np.maximum(np.maximum(np.abs(P[:, 1] - (u + v) / 2) - (v - u) / 2, .675 - np.abs(P[:, 0])), 2.142 - P[:, 2]), kind, lambda P, N: P[:, 2] > 1.9, only='back', rim=None, fine=(.035, .05, .05)[d])
    c.add(c.s.part('back', 'trim'))
    c.plates((0, .452, -2.354), (0, .735, L1 + .004))
    c.add(bar([(-.013, -.012), (.013, -.012), (.013, .012), (-.013, .012)], [(-.30, .822, L1 + .004), (.30, .822, L1 + .004)], 'chrome', up=(0, 0, 1)))
    for q in (f, r):
        c.gap([(0, .490), (1, .490)], FRONT, lambda P, N: np.abs(N[:, 1]) < .7, .020, shell=q)
    c.finish_sheets(.28, bumpers='trim')
    # rails along the roof
    if d < 2:
        for sg in (-1, 1):
            z = np.linspace(-.05, 1.92, 9)
            y = np.array([1.476, 1.498, 1.500, 1.500, 1.500, 1.500, 1.498, 1.494, 1.462])
            c.add(bar(ring(6, .013), np.stack([0 * z + sg * .600, y, z], 1), 'trim', up=(0, 1, 0)))
            for q in (.45, .95, 1.45):
                c.add(box((sg * .600, 1.465, q), (.022, .055, .040), 'trim'))
    c.mirrors((.902, 1.010, -.565), (.092, .060, .045), arm=.07)
    c.handles([(.130, .845), (.930, .850)], .16, .030, .012, 'chrome', 2)
    if d == 0:
        g = lambda x, y: (x, y, -.815 + (y - .94) * 1.26 + .13 * x * x)
        c.add(wiper(g(-.58, .990), g(-.05, 1.010), (-.10, .960, -.82), (0, .6, -.78), 1), wiper(g(.02, 1.005), g(.54, .990), (.44, .960, -.80), (0, .6, -.78), 1))
        c.add(wiper((-.10, 1.035, 2.215), (.36, 1.060, 2.205), (0, .985, 2.225), (0, .25, .95), 1), antenna((-.66, .935, -.92), .60, 25, 1))
    c.exhaust((-.52, .270, 2.24), .023)
    c.underneath((AF, AR), ARCH + .006, ARCH_Y, pipe=(-.52, 2.2), ends=(-2.05, 2.05))
    c.inside(lambda q: (q[:, 1] > .45) & (q[:, 2] > -.74) & (q[:, 2] < 2.22), .29, (-.64, 2.10), .88, .73, dash=(.945, -.42, 1.44), seats=[(-.37, .52, .40), (.37, .52, .40)],
             bench_=[(.54, 1.12, 1.32)], wheel=((-.37, .905, -.20), .195, 24), screen=(lambda x, y: -.815 + (y - .94) * 1.26 + .13 * x * x, .945, -.36))
    if d < 2:
        c.add(box((0, .70, 1.72), (1.36, .04, .86), 'carpet'), box((.20, .83, 1.70), (.62, .24, .42), 'cloth', .03), box((-.38, .80, 1.62), (.36, .17, .50), 'leather', .04))
    x = .712
    if d == 2:
        return {'body': c.body() + wheels_far(TYRE, .185, RIM, [(x, AF), (x, AR)], (.30, .31, .32))}, {}
    return {'body': c.body(), 'wheel_a': steel(TYRE, .185, RIM, .074, d, 12, (.34, .35, .37), 'chrome'), 'wheel_b': star(TYRE, .185, RIM, .080, d, 5),
            'driver': driver(-.37, .52, .40, (.20, .26, .20), (.35, .27, .18), (-.37, .905, -.20))}, {
        'real': [4.725, 1.710, 1.513, 2.65], 'half_width': .858, 'half_width_mirrors': 1.000, 'height': 1.513, 'nose': -2.350, 'tail': 2.375,
        'wheels': {'radius': TYRE, 'half_track': x, 'front_z': AF, 'rear_z': AR}, 'headlights': [.50, .705, L0 + .03],
        'plate_front': [0, .452, -2.3565, 0], 'plate_rear': [0, .735, L1 + .0065, 0], 'plate_size': [.52, .112]}
