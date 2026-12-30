"""A five-door family hatchback of the middle eighties: round lamps in a black grille, thick rear pillars, short tail."""
from fleet import *

WB, TYRE, RIM = 1.235, .292, .168
ARCH, ARCH_Y = .330, .297
L0, L1 = -1.99, 1.90

low = spline([(-2.0, .755), (-1.8, .785), (-1.4, .812), (-1.0, .826), (0, .832), (.9, .830), (1.4, .820), (1.9, .790)])
crease = pline([(-2.0, .640), (-1.0, .655), (.4, .665), (1.95, .680)])
top_y = spline([(-2.05, .772), (-1.9, .792), (-1.55, .828), (-1.2, .862), (-.9, .893), (-.6, .915), (.2, .930), (1.2, .945), (1.95, .950)])


def side_w(z, y):
    up, down = smax(y - crease(z), 0 * y, .08), smax(crease(z) - .02 - y, 0 * y, .08)
    return low(z) - .13 * up - .55 * up * up - .13 * down * down - .05 * smooth(.48, .40, y) * smooth(1.62, 1.74, np.abs(z))


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    top = top_y(z) - .045 * (x / .78) ** 3 + .008 * smooth(.50, .44, x) * smooth(-.80, -.95, z)
    f = smax((x - side_w(z, y)) * .97, (y - top) * .97, .060)
    f = smax(f, L0 + .03 + .11 * x * x + (y - .60) * .12 - z, .055)
    f = smax(f, z - (L1 - .02 - .06 * x * x - .10 * (y - .6) ** 2), .050)
    return smax(f, .20 + .13 * smooth(1.40, 1.62, np.abs(z)) - y, .02)


def house(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    h = y - .92
    w = .782 - .24 * h - .24 * h * h - spline([(-.9, .028), (-.3, .006), (.4, 0), (1.0, .008), (1.9, .045)])(z)
    roof = 1.413 - .030 * (np.maximum(.30 - z, 0) / .6) ** 2 - .016 * (np.maximum(z - .4, 0) / .6) ** 2 - .035 * x * x - .09 * x ** 4
    f = smax((x - w) * .95, y - roof, .070)
    f = smax(f, (-.790 + (y - .92) * 1.24 + .17 * x * x - z) * .62, .045)
    f = smax(f, (z - (1.895 - (y - .90) * .50 - .10 * x * x)) * .89, .060)
    return smax(f, .84 - y, .02)


def bumper_f(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    bow = (y - .44) ** 2
    f = smax(x - (.815 - .5 * bow), (L0 - .050 + .12 * x * x + .12 * x ** 6 + 1.1 * bow - z) * .96, .09)
    f = smax(f, y - .545, .025)
    return smax(smax(f, .265 - y, .03), z + 1.50, .01)


def bumper_r(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    bow = (y - .45) ** 2
    f = smax(x - (.818 - .5 * bow), (z - (L1 + .055 - .09 * x * x - .10 * x ** 6 - 1.1 * bow)) * .96, .09)
    f = smax(f, y - .555, .025)
    return smax(smax(f, .315 - y, .03), 1.50 - z, .01)


FRAME = rounded([(-.680, .935), (-.175, 1.342), (1.015, 1.346), (1.130, 1.300), (1.215, .990), (1.180, .950)], [.02, .06, .06, .06, .04, .03])
PANES = [rounded([(-.585, .955), (-.150, 1.318), (.225, 1.322), (.205, .955)], [.012, .03, .02, .02]),
         rounded([(.275, .955), (.292, 1.322), (.985, 1.322), (1.095, 1.285), (1.175, .985), (1.155, .965)], [.02, .02, .05, .05, .03, .02])]
WS = rounded([(-.722, .945), (0, .962), (.722, .945), (.605, 1.338), (0, 1.358), (-.605, 1.338)], [.05, 4, .05, .06, 4, .06])
RS = rounded([(-.655, .985), (0, .978), (.655, .985), (.575, 1.322), (0, 1.342), (-.575, 1.322)], [.06, 4, .06, .06, 4, .06])


def build(d):
    c = Coach(d, lambda P: smin(body(P), house(P), .020), (-.95, .1, L0 - .15), (.95, 1.5, L1 + .15))
    f, r = c.bumper(bumper_f, .40, -1.60), c.bumper(bumper_r, .43, 1.60)
    c.arches(circle_arch(ARCH, ARCH_Y, -WB, WB))
    c.side_windows(FRAME, PANES, .88)
    c.screen(WS, lambda P, N: (P[:, 2] < .1) & (N[:, 2] < -.25) & (P[:, 1] > .9))
    c.screen(RS, lambda P, N: (P[:, 2] > 1.3) & (N[:, 2] > .5) & (P[:, 1] > .93))
    c.glaze()
    flank = lambda P, N: (np.abs(N[:, 0]) > .6) & (np.abs(P[:, 0]) > .7)
    c.patch(lambda P: np.maximum(np.abs(P[:, 1] - .520) - .024, np.abs(P[:, 2]) - .87), 'rub', 'trim', flank, high=.007)
    c.gap(rounded([(-.725, .930), (-.742, .70), (-.715, .30)], [0, .3, 0], closed=False))
    c.gap([(.250, 1.368), (.236, .92), (.205, .30)])
    c.gap(rounded([(1.165, 1.20), (1.200, .95), (1.150, .74), (.900, .56), (.835, .44), (.820, .30)], [0, .05, .15, .2, .1, 0], closed=False))
    c.gap([(-.735, .305), (.84, .305)])
    top = lambda P, N: (N[:, 1] > .4) & (P[:, 1] > .7) & (P[:, 1] < 1.0)
    c.gap(rounded([(0, -1.905), (.655, -1.850), (.715, -.79)], [0, .05, 0], closed=False), TOP, top)
    tail = lambda P, N: (N[:, 2] > .4) & (P[:, 2] > 1.6) & (P[:, 1] > .5)
    c.gap(rounded([(-.690, 1.38), (-.715, .930), (-.420, .925), (-.405, .585), (.405, .585), (.420, .925), (.715, .930), (.690, 1.38)], [0, .03, .03, .03, .03, .03, .03, 0], closed=False), FRONT, tail, mirrored=False)
    for q in (f, r):
        c.gap([(0, .478), (1, .478)], FRONT, lambda P, N: np.abs(N[:, 1]) < .7, .014, shell=q)
    # nose: round lamps in a black band
    nose = lambda P, N: (N[:, 2] < -.4) & (P[:, 2] < -1.70) & (P[:, 1] > .55)
    front = lambda P, N: (N[:, 2] < -.3) & (P[:, 2] < -1.70) & (P[:, 1] > .46)       # well past the band's lower edge, or that edge comes out in teeth
    c.s.cut(seen(rounded([(-.735, .570), (.735, .570), (.735, .752), (-.735, .752)], .020), FRONT, False), 'band', front, 'body', c.fine)
    c.lamp(lambda P: np.hypot(np.abs(P[:, 0]) - .610, P[:, 1] - .661) - .078, 'lamp', nose, only='band', rim='alloy_dark', fine=(.025, .05, .06)[d])
    c.patch(seen(rounded([(-.505, .585), (.505, .585), (.505, .738), (-.505, .738)], .010), FRONT, False), 'grille', 'gap', nose, only='band', deep=.040)
    c.bars(-.502, .502, np.linspace(.603, .720, 6), .008, h=.0045)
    c.add(c.s.part('band', 'trim'))
    low_ = lambda P, N: (N[:, 2] < -.4) & (P[:, 1] > .3)
    c.lamp(rounded([(.480, .392), (.640, .392), (.640, .448), (.480, .448)], .010), 'amber', low_, shell=f, fine=.04)
    c.patch(seen(rounded([(-.40, .330), (.40, .330), (.40, .375), (-.40, .375)], .010), FRONT, False), 'slot', 'gap', low_, shell=f)
    # tail
    c.s.cut(seen(rounded([(.435, .600), (.755, .600), (.755, .795), (.435, .795)], .018), FRONT), 'back', tail, 'body', c.fine)
    for kind, a, b, u, v in (('tail', .445, .600, .610, .695), ('reverse', .445, .600, .703, .785), ('amber', .608, .745, .703, .785), ('tail', .608, .745, .610, .695)):
        c.lamp(rounded([(a, u), (b, u), (b, v), (a, v)], .008), kind, tail, only='back', rim=None)
    c.add(c.s.part('back', 'trim'))
    c.plates((0, .430, L0 - .0535), (0, .690, L1 - .0165))
    c.add(bar([(-.013, -.010), (.013, -.010), (.013, .010), (-.013, .010)], [(-.27, .765, L1 - .012), (.27, .765, L1 - .012)], 'trim', up=(0, 0, 1)))
    c.finish_sheets(.27)
    c.mirrors((.872, .985, -.545), arm=.07)
    c.handles([(.115, .790), (.985, .800)])
    if d == 0:
        g = lambda x, y: (x, y, -.790 + (y - .92) * 1.24 + .17 * x * x)
        c.add(wiper(g(-.58, .965), g(-.05, .990), (-.10, .940, -.80), (0, .6, -.78), 1), wiper(g(.02, .980), g(.52, .965), (.44, .940, -.78), (0, .6, -.78), 1))
        c.add(wiper((-.05, 1.000, 1.855), (.42, 1.040, 1.815), (0, .955, 1.875), (0, .4, .9), 1), antenna((0, 1.405, 1.30), .38, 35, 1))
    c.exhaust((-.45, .270, 1.90), .020)
    c.underneath((-WB, WB), ARCH, ARCH_Y, pipe=(-.45, 1.85), ends=(-1.80, 1.70))
    c.inside(lambda q: (q[:, 1] > .45) & (q[:, 2] > -.72) & (q[:, 2] < 1.88), .28, (-.62, 1.60), .86, .71, dash=(.925, -.41, 1.40), seats=[(-.36, .50, .36), (.36, .50, .36)],
             bench_=[(.52, 1.06, 1.26)], wheel=((-.36, .885, -.22), .19, 24), screen=(lambda x, y: -.790 + (y - .92) * 1.24 + .17 * x * x, .925, -.36), shelf_=(.955, 1.20, .60))
    x = .700
    if d == 2:
        return {'body': c.body() + wheels_far(TYRE, .165, RIM, [(x, -WB), (x, WB)])}, {}
    return {'body': c.body(), 'wheel_a': cover(TYRE, .165, RIM, .072, d, 16, (.030, .0065)), 'wheel_b': steel(TYRE, .165, RIM, .070, d, 14), 'driver': driver(-.36, .50, .36, (.52, .20, .16), (.22, .15, .08), (-.36, .885, -.22))}, {
        'real': [L1 - L0 + .105, 1.664, 1.413, 2.47], 'half_width': .834, 'half_width_mirrors': .960, 'height': 1.413, 'nose': L0 - .053, 'tail': L1 + .058,
        'wheels': {'radius': TYRE, 'half_track': x, 'front_z': -WB, 'rear_z': WB}, 'headlights': [.61, .661, L0 + .03],
        'plate_front': [0, .430, L0 - .0565, 0], 'plate_rear': [0, .690, L1 - .0135, 0], 'plate_size': [.52, .112]}
