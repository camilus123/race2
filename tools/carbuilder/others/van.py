"""A delivery van of the eighties: a short, sloping nose, tall sides with pressed panels, a sliding door on the right and two
doors at the back."""
from fleet import *

TYRE, RIM = .322, .185
AF, AR = -1.330, 1.200
ARCH, ARCH_Y = .372, .328
L0, L1 = -2.150, 2.150
Z0 = -1.700                       # foot of the windscreen, at a height of 1.13

low = spline([(-2.18, .785), (-2.0, .825), (-1.7, .860), (-1.2, .884), (-.6, .892), (.8, .893), (1.8, .890), (2.2, .880)])
bonnet = spline([(-2.20, .955), (-2.05, 1.010), (-1.9, 1.065), (-1.7, 1.120), (-1.4, 1.170), (-1.0, 1.20), (2.2, 1.20)])


def side_w(z, y):
    up, down = smax(y - 1.02, 0 * y, .08), smax(.60 - y, 0 * y, .08)
    return low(z) - .060 * up - .045 * up * up - .05 * down - .06 * down * down


def sheet(P):
    """The panels between the ribs of the sides lie a little deeper."""
    y, z = P[:, 1], P[:, 2]
    d = np.maximum(np.abs(z - 1.42) - .56, np.abs(y - 1.440) - .27)
    e = np.maximum(np.abs(z - .26) - .46, np.abs(y - 1.440) - .27)
    return .008 * smooth(.022, -.012, np.minimum(d, e))


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    top = bonnet(z) - .060 * (x / .80) ** 3
    f = smax((x - side_w(z, y)) * .97, (y - top) * .92, .070)
    f = smax(f, L0 + .02 + .13 * x * x + .30 * np.maximum(y - .72, 0) ** 1.6 - z, .075)
    f = smax(f, z - (L1 - .03 * x * x), .045)
    return smax(f, .24 + .08 * smooth(1.45, 2.15, np.abs(z)) - y, .02)


def house(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    roof = 1.952 - .050 * (np.maximum(-.7 - z, 0) / .6) ** 2 - .040 * x * x - .06 * x ** 4 + .004 * np.cos(np.clip(x, 0, .62) * 2 * np.pi / .155) * smooth(-.9, -.7, z) * smooth(2.02, 1.9, z)
    f = smax((x - side_w(z, y) + sheet(P)) * .97, y - roof, .085)
    f = smax(f, (Z0 + (y - 1.13) * .60 + .17 * x * x - z) * .85, .055)
    f = smax(f, z - (L1 - .03 * x * x - .035 * np.maximum(y - 1.0, 0)), .060)
    return smax(f, .95 - y, .02)


def bumper_f(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    bow = (y - .46) ** 2
    f = smax(x - (.878 - .4 * bow), (L0 - .060 + .13 * x * x + .06 * x ** 6 + .9 * bow - z) * .96, .09)
    return smax(smax(smax(f, y - .585, .03), .315 - y, .03), z + 1.60, .01)


FRAME = rounded([(-1.560, 1.165), (-1.150, 1.745), (-.560, 1.755), (-.530, 1.725), (-.530, 1.150)], [.03, .06, .03, .03, .03])
PANES = [rounded([(-1.440, 1.185), (-1.120, 1.715), (-.575, 1.722), (-.575, 1.180)], [.03, .05, .02, .02])]
WS = rounded([(-.790, 1.170), (0, 1.190), (.790, 1.170), (.735, 1.755), (0, 1.785), (-.735, 1.755)], [.06, 4, .06, .07, 4, .07])


def build(d):
    c = Coach(d, lambda P: smin(body(P), house(P), .020), (-1.0, .1, L0 - .12), (1.0, 2.05, L1 + .12))
    c.give = (.28, .24, .22)[d]
    f = c.bumper(bumper_f, .45, -1.72)
    c.arches(circle_arch(ARCH, ARCH_Y, AF, AR), .028)
    c.side_windows(FRAME, PANES, 1.10)
    c.screen(WS, lambda P, N: (P[:, 2] < -.6) & (N[:, 2] < -.4) & (P[:, 1] > 1.13), .022)
    tail = lambda P, N: (N[:, 2] > .4) & (P[:, 2] > 1.9) & (P[:, 1] > .4)
    for sg in (-1, 1):
        g = rounded([(sg * .070, 1.180), (sg * .690, 1.180), (sg * .660, 1.700), (sg * .070, 1.700)][::sg], .05)
        c.screen(g, tail)
    c.glaze()
    c.patch(lambda P: np.maximum.reduce([np.abs(P[:, 1] - .640) - .030, np.abs(P[:, 2]) - 2.03, .390 - np.abs(P[:, 2] - AF), .390 - np.abs(P[:, 2] - AR)]), 'rub', 'trim', lambda P, N: (np.abs(N[:, 0]) > .6) & (np.abs(P[:, 2]) < 2.12), high=.008)
    # doors: at the front on both sides, sliding on the right, two at the back
    c.gap(rounded([(-1.610, 1.120), (-1.650, .90), (-1.020, .80), (-.955, .55), (-.945, .36)], [0, .06, .15, .2, 0], closed=False))
    c.gap([(-.505, 1.800), (-.505, 1.10), (-.505, .36)])
    c.gap([(-.95, .365), (.72, .365)])
    right = lambda P, N: (N[:, 0] > .3) & (P[:, 1] > .2)
    c.gap([(.745, 1.800), (.745, .36)], where=right)
    if d < 2:
        c.add(bar([(-.016, -.010), (.016, -.010), (.016, .010), (-.016, .010)], [(c.wide(z, 1.100) + .004, 1.100, z) for z in (.78, 1.4, 2.03)], 'gap' if d == 0 else 'trim', up=(1, 0, 0)))
    if d == 0:                      # between the two doors: the shell has only one half, and a line cut along its edge breaks up
        c.add(bar([(-.0045, -.004), (.0045, -.004), (.0045, .004), (-.0045, .004)], [(0, y, L1 - .035 * max(y - 1.0, 0) + .008 * np.exp(-((y - 1.06) / .13) ** 2)) for y in np.linspace(.525, 1.85, 24)], 'gap', up=(0, 0, 1)))
    c.gap(rounded([(.735, 1.86), (.800, 1.10), (.800, .52), (0, .52)], [0, .1, .03, 0], closed=False), FRONT, tail)
    top = lambda P, N: (N[:, 1] > .3) & (P[:, 1] > .8) & (P[:, 1] < 1.2)
    c.gap(rounded([(0, -2.085), (.640, -2.030), (.720, -1.690)], [0, .06, 0], closed=False), TOP, top)
    # nose
    nose = lambda P, N: (N[:, 2] < -.4) & (P[:, 2] < -1.8) & (P[:, 1] > .58)
    c.s.cut(seen(rounded([(-.775, .660), (.775, .660), (.755, .860), (-.755, .860)], .025), FRONT, False), 'mask', nose, 'body', c.fine)
    c.lamp(rounded([(.425, .678), (.655, .678), (.650, .842), (.425, .842)], .016), 'lamp', nose, only='mask')
    c.lamp(rounded([(.668, .678), (.762, .678), (.746, .842), (.663, .842)], .012), 'amber', nose, only='mask', fine=.04)
    c.patch(seen(rounded([(-.405, .678), (.405, .678), (.405, .842), (-.405, .842)], .012), FRONT, False), 'grille', 'gap', nose, only='mask', deep=.045)
    c.bars(-.402, .402, np.linspace(.706, .814, 4), .012, h=.009)
    c.add(c.s.part('mask', 'trim'))
    c.patch(seen(rounded([(-.42, .360), (.42, .360), (.42, .420), (-.42, .420)], .015), FRONT, False), 'slot', 'gap', lambda P, N: N[:, 2] < -.4, shell=f)
    # tail: slim upright lamps outside the doors
    for kind, u, v in (('amber', .930, 1.030), ('tail', .795, .922), ('reverse', .705, .787)):
        c.lamp(rounded([(.815, u), (.872, u), (.872, v), (.815, v)], .006), kind, tail, fine=(.025, .035, .04)[d])
    c.finish_sheets(.30)
    c.add(box((0, .430, L1 + .035), (1.66, .115, .100), 'trim', .02 if d < 2 else 0))
    c.plates((0, .490, L0 - .0625), (-.36, .760, L1 + .003))
    c.mirrors((.975, 1.235, -1.395), (.075, .115, .035), arm=.06)
    c.handles([(-.600, 1.035)], .14, .030, .012)
    if d < 2:
        c.add(box((c.wide(-.40, 1.035) + .006, 1.035, -.38), (.03, .035, .15), 'trim', .006), box((.055, 1.045, L1 + .008), (.045, .15, .03), 'trim', .006))
    if d == 0:
        g = lambda x, y: (x, y, Z0 + (y - 1.13) * .60 + .17 * x * x)
        c.add(wiper(g(-.66, 1.215), g(-.06, 1.245), (-.12, 1.165, -1.69), (0, .85, -.52), 1), wiper(g(.02, 1.235), g(.62, 1.215), (.54, 1.165, -1.65), (0, .85, -.52), 1))
        for sg in (-1, 1):
            for y in (.70, 1.12, 1.62):
                c.add(box((sg * (.822 - .05 * max(y - 1, 0)), y, L1 + .004), (.030, .07, .022), 'paint', .004))
    c.exhaust((-.55, .290, 2.10), .022)
    c.underneath((AF, AR), ARCH, ARCH_Y, y=.23, x_in=.52, floor=.26, pipe=(-.55, 2.05), ends=(-1.95, 1.95))
    c.inside(lambda q: (q[:, 1] > .55) & (q[:, 2] > -1.62) & (q[:, 2] < 2.10), .42, (-1.55, 2.05), 1.10, .80, dash=(1.120, -1.24, 1.56, .34, .24), seats=[(-.42, .78, -.52), (.42, .78, -.52)],
             wheel=((-.42, 1.110, -1.03), .205, 42), screen=(lambda x, y: Z0 + (y - 1.13) * .60 + .17 * x * x, 1.130, -1.16))
    if d < 2:
        c.add(box((.35, .72, .95), (.80, .55, .70), 'headlining'), box((-.40, .62, 1.45), (.60, .36, .60), 'cloth'), box((-.30, .58, .55), (.50, .28, .45), 'headlining'))
    x = .765
    if d == 2:
        return {'body': c.body() + wheels_far(TYRE, .185, RIM, [(x, AF), (x, AR)])}, {}
    return {'body': c.body(), 'wheel_a': deep(TYRE, .185, RIM, .074, d, 10, .050), 'wheel_b': steel(TYRE, .185, RIM, .074, d, 12, (.72, .72, .70)),
            'driver': driver(-.42, .78, -.52, (.18, .24, .42), (.12, .09, .07), (-.42, 1.110, -1.03))}, {
        'real': [4.445, 1.786, 1.952, 2.53], 'half_width': .898, 'half_width_mirrors': 1.055, 'height': 1.952, 'nose': L0 - .060, 'tail': L1 + .085,
        'wheels': {'radius': TYRE, 'half_track': x, 'front_z': AF, 'rear_z': AR}, 'headlights': [.54, .760, L0 + .04],
        'plate_front': [0, .490, L0 - .0655, 0], 'plate_rear': [-.36, .760, L1 + .0055, 0], 'plate_size': [.52, .112]}
