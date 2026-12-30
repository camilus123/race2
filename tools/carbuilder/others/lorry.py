"""A light lorry of the seventies and eighties: a rounded cab over the engine, a flat bed with drop sides and a tarpaulin on hoops."""
from fleet import *

TYRE, RIM = .400, .235
AF, AR = -1.900, 1.650
ARCH, ARCH_Y = .475, .415
L0, L1 = -2.880, -1.180           # the cab
B0, B1 = -1.060, 3.180            # the bed
Z0 = -2.800                       # foot of the windscreen, at a height of 1.42
TARP = (.47, .50, .44)

low = spline([(-2.9, .860), (-2.7, .915), (-2.4, .950), (-2.0, .965), (-1.1, .965)])


def side_w(z, y):
    up, down = smax(y - 1.40, 0 * y, .08), smax(.85 - y, 0 * y, .08)
    return low(z) - .10 * up - .08 * up * up - .04 * down - .05 * down * down


def cab(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    roof = 2.245 - .070 * (np.maximum(-1.9 - z, 0) / .6) ** 2 - .060 * x * x - .06 * x ** 4
    f = smax((x - side_w(z, y)) * .97, y - roof, .110)
    lean = np.maximum(y - 1.36, 0)
    f = smax(f, (L0 + .13 * x * x + .06 * x ** 6 + .05 * np.maximum(1.0 - y, 0) ** 2 + .30 * smax(lean - .03, 0 * y, .05) - z) * .95, .120)
    f = smax(f, z - L1, .060)
    return smax(f, .53 - y, .03)


FRAME = rounded([(-2.590, 1.440), (-2.420, 2.040), (-1.480, 2.050), (-1.480, 1.420)], [.04, .08, .06, .04])
PANES = [rounded([(-2.330, 1.462), (-2.270, 2.012), (-1.520, 2.018), (-1.520, 1.462)], [.03, .05, .05, .03]),
         rounded([(-2.545, 1.462), (-2.400, 1.985), (-2.330, 2.000), (-2.385, 1.462)], [.03, .03, .02, .02])]
WS = rounded([(-.830, 1.450), (0, 1.465), (.830, 1.450), (.770, 2.040), (0, 2.075), (-.770, 2.040)], [.09, 4, .09, .10, 4, .10])
RS = rounded([(-.42, 1.56), (.42, 1.56), (.42, 1.98), (-.42, 1.98)], .05)


def build(d):
    c = Coach(d, cab, (-1.08, .40, L0 - .14), (1.08, 2.36, L1 + .12), dense=[(2, AF - .7, AF + .7, .045)] if d == 1 else ())
    c.give, c.behind = (.20, .17, .22)[d], (.02, .05, .02)[d]       # the middle version has few points to bend at round its arches
    c.arches(circle_arch(ARCH, ARCH_Y, AF, AF), .030)
    c.side_windows(FRAME, PANES, 1.36)
    c.screen(WS, lambda P, N: (P[:, 2] < -2.2) & (N[:, 2] < -.4) & (P[:, 1] > 1.38), .024)
    c.screen(RS, lambda P, N: (N[:, 2] > .6) & (P[:, 2] > -1.4) & (P[:, 1] > 1.3))
    c.glaze()
    c.gap(rounded([(-2.640, 1.400), (-2.660, 1.05), (-2.420, .93), (-2.330, .66)], [0, .1, .15, 0], closed=False))
    c.gap(rounded([(-1.425, 2.090), (-1.425, 1.05), (-1.450, .66)], [0, .1, 0], closed=False))
    nose = lambda P, N: (N[:, 2] < -.4) & (P[:, 2] < -2.5) & (P[:, 1] > .55)
    # nose: a wide black grille with round lamps in it, indicators outside
    c.s.cut(seen(rounded([(-.800, .905), (.800, .905), (.800, 1.165), (-.800, 1.165)], .060), FRONT, False), 'mask', nose, 'body', c.fine)
    c.lamp(lambda P: np.hypot(np.abs(P[:, 0]) - .665, P[:, 1] - 1.035) - .098, 'lamp', nose, only='mask', rim='chrome', fine=(.025, .05, .06)[d])
    c.bars(-.545, .545, np.linspace(.945, 1.125, 6), .004, h=.007)
    c.add(c.s.part('mask', 'trim'))
    c.gap(rounded([(-.700, 1.405), (-.720, 1.205), (.720, 1.205), (.700, 1.405)], [0, .04, .04, 0], closed=False), FRONT, nose, mirrored=False)
    c.lamp(rounded([(.700, .800), (.850, .800), (.850, .865), (.700, .865)], .012), 'amber', nose, fine=.04)
    c.finish_sheets(.56)
    x = np.array([-1.000, -.960, -.850, -.45, 0, .45, .850, .960, 1.000]); q = np.array([.44, .26, .115, .030, 0, .030, .115, .26, .44])
    c.add(bar([(-.030, -.105), (.030, -.105), (.030, .105), (-.030, .105)], np.stack([x, 0 * x + .610, L0 - .085 + q], 1), 'trim', up=(0, 1, 0), angle=30))
    c.plates((0, .610, L0 - .119), (.0, .600, B1 + .010))
    c.mirrors((1.105, 1.690, -2.560), (.080, .165, .030), arm=.10)
    c.handles([(-1.560, 1.210)], .15, .034, .014)
    if d == 0:
        g = lambda x, y: (x, y, c.front(abs(x), y) - .012)
        for a, b in ((-.70, -.08), (.02, .64)):
            c.add(wiper(g(a, 1.500), g(b, 1.520), (b - .06, 1.420, L0 - .01), (0, .30, -.95), 1))
    # frame, tank, mudguards, tail
    c.add(both(box((.38, .600, .90), (.075, .19, 4.50), 'under')), box((0, .47, .20), (.13, .13, 2.6), 'under'))
    c.add(box((0, .415, AR), (1.30, .13, .13), 'under'), box((0, .415, AR), (.34, .32, .34), 'under', .06 if d < 2 else 0), box((0, .415, AF), (1.40, .11, .11), 'under'))
    c.add(box((.74, .590, .10), (.46, .38, .90), 'under', .05 if d < 2 else 0), box((-.74, .610, .05), (.40, .30, .52), 'under'))
    if d < 2:
        c.add(both(box((.760, .575, AR + .62), (.44, .46, .012), 'rubber')), box((0, .90, -1.12), (1.2, .55, .10), 'under'))
    c.add(slab((0, .615, B1 - .045), (2.04, .150, .06), 'trim', (.13, .2, .4)[d]))        # with points enough to give way in a knock, as the bed below
    for sg, m in ((-1, 'amber_l'), (1, 'amber_r')):
        c.add(box((sg * .925, .620, B1 - .010), (.090, .092, .022), m), box((sg * .815, .620, B1 - .010), (.110, .092, .022), 'tail'), box((sg * .715, .620, B1 - .010), (.070, .092, .022), 'reverse'))
    # bed with drop sides
    wood, most = (.40, .31, .21), (.15, .20, .30)[d]
    c.add(tint(slab((0, .822, (B0 + B1) / 2), (1.900, .075, B1 - B0 - .03), 'white_plastic', most), *wood))
    for i in range(3):
        y = .945 + i * .135
        c.add(both(slab((1.045, y, (B0 + B1) / 2), (.032, .127, B1 - B0), 'paint', most)), slab((0, y, B1 - .010), (2.120, .127, .032), 'paint', most), slab((0, y, B0 + .010), (2.120, .127, .032), 'paint', most))
    if d < 2:
        for z in np.linspace(B0 + .05, B1 - .05, 4):
            c.add(both(box((1.062, 1.075, z), (.026, .42, .050), 'trim')))
        for z in np.linspace(B0 + .75, B1 - .75, 3):
            c.add(both(box((1.064, .885, z), (.022, .11, .035), 'steel')))
        c.add(both(box((.70, 1.080, B1 + .012), (.040, .40, .022), 'trim')))
    # the tarpaulin: taut over its hoops, hollow between them
    def tarp(P):
        x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
        sag = .020 * (.5 - .5 * np.cos((z - B0) / (B1 - B0) * 8 * np.pi)) * smooth(1.35, 1.7, y)
        f = smax(x - (1.055 - sag), y - (2.930 - 1.4 * sag - .070 * x * x), .130)
        f = smax(f, np.abs(z - (B0 + B1) / 2) - (B1 - B0) / 2 + .002 + .02 * smooth(1.4, 2.2, y) * smooth(1.0, .3, x), .050)
        return smax(f, 1.240 - y, .01)             # its lower edge is behind the boards
    c.add(tint(solid(tarp, (-1.2, 1.2, B0 - .15), (1.2, 3.05, B1 + .15), (.09, .13, .22)[d], 'white_plastic', (.004, .010, .025)[d], (.05, .12, .3)[d]), *TARP, mat='cloth'))
    if d == 0:                                          # ropes and eyelets along the lower edge
        for z in np.linspace(B0 + .15, B1 - .15, 13):
            c.add(both(box((1.060, 1.330, z), (.012, .070, .012), 'headlining')))
        c.add(both(box((1.063, 1.372, (B0 + B1) / 2), (.008, .010, B1 - B0 - .1), 'headlining')))
        for x in np.linspace(-.9, .9, 7):
            c.add(box((x, 1.330, B1 + .008), (.012, .070, .012), 'headlining'))
    c.underneath((AF,), ARCH, ARCH_Y, y=.56, x_in=.55, floor=.55, pipe=(-.45, -1.3), ends=(-2.70, -1.30))
    c.inside(lambda q: (q[:, 1] > .8) & (q[:, 2] > -2.72) & (q[:, 2] < -1.10), .78, (-2.65, -1.24), 1.38, .86, dash=(1.430, -2.42, 1.70, .30, .24), seats=[(-.50, 1.10, -1.62), (.46, 1.10, -1.62)],
             wheel=((-.50, 1.400, -2.16), .225, 58), screen=(lambda x, y: L0 + .13 * x * x + .30 * max(y - 1.39, 0) if np.isscalar(y) else L0 + .13 * x * x + .30 * np.maximum(y - 1.39, 0), 1.420, -2.36))
    x = .830
    if d == 2:
        return {'body': c.body() + wheels_far(TYRE, .235, RIM, [(x, AF), (x, AR)], (.62, .60, .55))}, {}
    return {'body': c.body(), 'wheel_a': deep(TYRE, .235, RIM, .100, d, 10, .070, (.72, .70, .64)), 'wheel_b': deep(TYRE, .235, RIM, .100, d, 6, .070, (.50, .14, .10)),
            'driver': driver(-.50, 1.10, -1.62, (.36, .38, .42), (.25, .22, .20), (-.50, 1.400, -2.16))}, {
        'real': [6.20, 2.13, 2.93, 3.55], 'half_width': 1.075, 'half_width_mirrors': 1.190, 'height': 2.930, 'nose': L0 - .116, 'tail': B1 + .025,
        'wheels': {'radius': TYRE, 'half_track': x, 'front_z': AF, 'rear_z': AR}, 'headlights': [.665, 1.035, L0 + .05],
        'plate_front': [0, .610, L0 - .1215, 0], 'plate_rear': [0, .600, B1 + .0125, 0], 'plate_size': [.52, .112]}
