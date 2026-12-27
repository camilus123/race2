"""A small, tall car for everyone, thirty years in the making: a sloping bonnet, round lamps in an oval frame, three thin windows
a side, narrow wheels, bumpers like pipes."""
from fleet import *

WB, TYRE, RIM = 1.205, .302, .170
ARCH, ARCH_Y = .335, .305
L0, L1 = -1.765, 1.800

low = spline([(-1.80, .610), (-1.6, .660), (-1.3, .705), (-.9, .728), (-.4, .738), (.3, .741), (1.0, .737), (1.5, .722), (1.80, .690)])
top_y = spline([(-1.85, .780), (-1.72, .822), (-1.5, .868), (-1.2, .912), (-.9, .948), (-.65, .970), (0, .970), (1.0, .960), (1.85, .950)])


def side_w(z, y):
    up, down = smax(y - .60, 0 * y, .08), smax(.56 - y, 0 * y, .08)
    return low(z) - .10 * up - .20 * up * up - .10 * down - .12 * down * down


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    k = smooth(-.75, -1.05, z)
    # The bonnet lies between the wings like a lid with a rounded top.
    top = top_y(z) - (.060 + .050 * k) * (x / .70) ** 3 + .020 * k * smooth(.44, .36, x)
    f = smax((x - side_w(z, y)) * .97, (y - top) * .96, .055)
    f = smax(f, L0 + .02 + .16 * x * x + .55 * np.maximum(y - .60, 0) ** 2 + .10 * np.maximum(.55 - y, 0) - z, .055)
    f = smax(f, z - (L1 - .01 - .08 * x * x - .16 * np.maximum(y - .70, 0) - .10 * np.maximum(.45 - y, 0)), .050)
    return smax(f, .235 + .12 * smooth(1.30, 1.55, np.abs(z)) - y, .02)


def house(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    h = y - .95
    w = .695 - .155 * h - .10 * h * h - spline([(-.8, .020), (-.2, .004), (.5, 0), (1.2, .008), (1.8, .030)])(z)
    k = smooth(.78, .96, y)                             # its foot runs into the doors without a step
    w = k * w + (1 - k) * (side_w(z, y) - .003)
    roof = 1.512 - .040 * (np.maximum(.10 - z, 0) / .6) ** 2 - .020 * (np.maximum(z - .5, 0) / .7) ** 2 - .050 * x * x - .10 * x ** 4
    f = smax((x - w) * .97, y - roof, .075)
    f = smax(f, (-.705 + (y - .97) * .74 + .15 * x * x - z) * .80, .045)
    f = smax(f, (z - (1.765 - (y - .95) * .46 - .10 * x * x - .12 * smooth(.89, .78, y))) * .90, .070)
    return smax(f, .74 - y, .02)


def pipe(z, y, turn, d, r=.032):
    """A bumper bent from one pipe, round both corners."""
    a = np.linspace(0, np.pi / 2, (6, 4, 3)[d])
    x = np.concatenate([np.linspace(0, turn - .13, 4)[:-1], turn - .13 + .10 * np.sin(a), [turn - .13]])
    out = np.concatenate([np.zeros(3), .10 * (1 - np.cos(a)), [.30]]) + .10 * x * x + r
    x, out = np.concatenate([-x[:0:-1], x]), np.concatenate([out[:0:-1], out])
    return bar(ring((10, 6, 4)[d], r, r / .62), np.stack([x, 0 * x + y, np.sign(z) * (abs(z) - out)], 1), 'chrome' if d < 2 else 'alloy', up=(0, 1, 0), angle=50)


FRAME = rounded([(-.585, .985), (-.310, 1.420), (.18, 1.432), (.80, 1.432), (1.405, 1.412), (1.560, 1.010), (1.520, .985)], [.02, .05, 2, 2, .05, .05, .03])
PANES = [rounded([(-.520, 1.005), (-.280, 1.395), (.170, 1.408), (.160, 1.005)], [.02, .04, .02, .02]),
         rounded([(.225, 1.005), (.235, 1.408), (.830, 1.408), (.830, 1.005)], .025),
         rounded([(.905, 1.010), (.905, 1.405), (1.372, 1.390), (1.500, 1.030), (1.485, 1.010)], [.03, .03, .05, .04, .02])]
WS = rounded([(-.645, .995), (0, 1.010), (.645, .995), (.580, 1.420), (0, 1.440), (-.580, 1.420)], [.05, 4, .05, .06, 4, .06])
RS = rounded([(-.545, 1.040), (.545, 1.040), (.500, 1.395), (0, 1.408), (-.500, 1.395)], [.05, .05, .06, 4, .06])


def build(d):
    c = Coach(d, lambda P: smin(body(P), house(P), .020), (-.85, .1, L0 - .12), (.85, 1.6, L1 + .12))
    c.arches(circle_arch(ARCH, ARCH_Y, -WB, WB), .022)
    c.side_windows(FRAME, PANES, .93)
    c.screen(WS, lambda P, N: (P[:, 2] < .1) & (N[:, 2] < -.35) & (P[:, 1] > .95))
    tail = lambda P, N: (N[:, 2] > .4) & (P[:, 2] > 1.3) & (P[:, 1] > .4)
    c.screen(RS, tail)
    c.glaze()
    c.gap(rounded([(-.655, .955), (-.690, .80), (-.690, .30)], [0, .2, 0], closed=False))
    c.gap([(.198, 1.448), (.192, .90), (.185, .30)])
    c.gap(rounded([(.868, 1.448), (.868, .74), (.800, .55), (.780, .30)], [0, .15, .2, 0], closed=False))
    c.gap([(-.70, .305), (.79, .305)])
    top = lambda P, N: (N[:, 1] > .3) & (P[:, 1] > .60) & (P[:, 1] < 1.05)
    c.gap(rounded([(.40, -1.80), (.470, -1.55), (.540, -.68)], [0, .3, 0], closed=False), TOP, top)
    c.gap(rounded([(-.600, 1.44), (-.635, .95), (-.560, .47), (.560, .47), (.635, .95), (.600, 1.44)], [0, .2, .06, .06, .2, 0], closed=False), FRONT, tail, mirrored=False)
    if d < 2:                                           # a rubber line along the sides
        z = np.linspace(-.86, .86, 9 if d == 0 else 5)
        c.add(both(bar([(-.012, -.011), (.007, -.011), (.007, .011), (-.012, .011)], [(c.wide(q, .640), .640, q) for q in z], 'trim', up=(0, 1, 0))))
    # nose: one oval frame round lamps and grille
    nose = lambda P, N: (N[:, 2] < -.30) & (P[:, 2] < -1.45) & (P[:, 1] > .5)
    oval = lambda hw, y0, y1: seen(rounded([(-hw, y0), (hw, y0), (hw, y1), (-hw, y1)], (y1 - y0) * .49, seg=8), FRONT, False)
    c.s.cut(oval(.590, .585, .795), 'frame', nose, 'body', c.fine)
    c.s.cut(oval(.578, .597, .783), 'mask', nose, 'frame', c.fine)
    c.lamp(lambda P: np.hypot(np.abs(P[:, 0]) - .480, P[:, 1] - .690) - .080, 'lamp', nose, only='mask', rim='chrome', fine=(.025, .05, .06)[d])
    c.bars(-.385, .385, np.linspace(.617, .763, 6), -.004, 'alloy_dark', .004, .006, n=7)
    c.add(c.s.part('frame', 'chrome'), c.s.part('mask', 'gap'))
    c.lamp(rounded([(.470, .500), (.590, .500), (.590, .550), (.470, .550)], .012), 'amber', lambda P, N: (N[:, 2] < -.3) & (P[:, 2] < -1.4), fine=.04)
    # tail
    for kind, u, v in (('amber', .745, .815), ('tail', .650, .742), ('reverse', .600, .647)):
        c.lamp(rounded([(.585, u), (.672, u), (.672, v), (.585, v)], .008), kind, tail, fine=(.03, .04, .045)[d])
    c.plates((0, .415, L0 - .066), (0, .545, L1 - .0050))
    c.finish_sheets(.29)
    c.add(pipe(L0 - .055, .455, .655, d), pipe(L1 + .055, .440, .690, d))
    c.mirrors((.765, 1.030, -.480), (.062, .050, .035), arm=.055)
    c.handles([(.090, .880), (.770, .880)], .10, .022, .012, 'chrome', 0)
    if d == 0:
        g = lambda x, y: (x, y, -.705 + (y - .97) * .74 + .15 * x * x)
        c.add(wiper(g(-.52, 1.030), g(-.10, 1.060), (-.16, .995, -.70), (0, .75, -.65), 1), wiper(g(.03, 1.040), g(.45, 1.030), (.38, .995, -.68), (0, .75, -.65), 1))
    c.exhaust((-.38, .275, 1.76), .018)
    c.underneath((-WB, WB), ARCH, ARCH_Y, x_in=.44, floor=.25, pipe=(-.38, 1.72), ends=(-1.60, 1.60))
    c.inside(lambda q: (q[:, 1] > .45) & (q[:, 2] > -.65) & (q[:, 2] < 1.78), .30, (-.56, 1.55), .90, .63, dash=(.945, -.38, 1.22, .24, .20), seats=[(-.32, .56, .38), (.32, .56, .38)],
             bench_=[(.58, 1.12, 1.16)], wheel=((-.32, .930, -.16), .19, 34), screen=(lambda x, y: -.705 + (y - .97) * .74 + .15 * x * x, .960, -.30), shelf_=(.985, 1.30, .54), cloth='cloth_light')
    x = .640
    if d == 2:
        return {'body': c.body() + wheels_far(TYRE, .140, RIM, [(x, -WB), (x, WB)], (.80, .80, .78))}, {}
    return {'body': c.body(), 'wheel_a': steel(TYRE, .140, RIM, .055, d, 8, (.80, .80, .77), 'chrome'), 'wheel_b': steel(TYRE, .140, RIM, .055, d, 8, (.30, .31, .32), 'chrome'),
            'driver': driver(-.32, .56, .38, (.72, .68, .58), (.55, .54, .52), (-.32, .930, -.16))}, {
        'real': [L1 - L0 + .175, 1.482, 1.512, 2.41], 'half_width': .745, 'half_width_mirrors': .832, 'height': 1.512, 'nose': L0 - .087, 'tail': L1 + .087,
        'wheels': {'radius': TYRE, 'half_track': x, 'front_z': -WB, 'rear_z': WB}, 'headlights': [.48, .690, L0 + .03],
        'plate_front': [0, .415, L0 - .0690, 0], 'plate_rear': [0, .545, L1 - .0020, 0], 'plate_size': [.52, .112]}
