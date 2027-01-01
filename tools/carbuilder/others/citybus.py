"""A low city bus of twelve metres in the green of Ljubljana's: tall panes in one dark band, three doors on the right, the number of its
line in amber over the windscreen, and a white line under the glass."""
from fleet import *
from mesh import thin

TYRE, RIM = .485, .290
AF, AR = -3.260, 2.640
ARCH, ARCH_Y = .560, .490
L0, L1 = -5.960, 5.960
WIDE = 1.250
Z0 = L0 + .050                    # the windscreen, nearly upright
BELT, TOP = 1.080, 2.480
DOORS = [(-5.480, -4.300), (-.900, .420), (4.060, 5.280)]        # on the right, from and to


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    f = smax(x - (WIDE - .045 * smooth(1.3, 3.0, y)), y - (3.020 - .05 * x * x), .150)
    f = smax(f, L0 + .070 * x * x + .05 * x ** 6 + .10 * np.maximum(y - 1.0, 0) ** 1.4 * .7 - z, .170)
    f = smax(f, z - (L1 - .04 * x * x - .03 * np.maximum(y - 1.0, 0)), .110)
    return smax(f, .300 - y, .03)


FRAME = rounded([(-5.640, BELT), (-5.560, TOP), (5.420, TOP), (5.420, BELT)], [.05, .08, .08, .05])
EDGES = [-5.560, -4.240, -2.980, -1.700, -.960, .480, 1.740, 2.980, 4.000, 5.360]
PANES = [rounded([(a + .035, BELT + .035), (a + .035, TOP - .035), (b - .035, TOP - .035), (b - .035, BELT + .035)], .03) for a, b in zip(EDGES, EDGES[1:])]
WS = rounded([(-1.090, .980), (0, .970), (1.090, .980), (1.060, 2.760), (0, 2.790), (-1.060, 2.760)], [.12, 4, .12, .12, 4, .12])
RS = rounded([(-.930, 1.680), (.930, 1.680), (.900, 2.420), (-.900, 2.420)], .07)


def line(x0, z0, z1, y0, y1, mat='white_plastic'):
    return box((x0, (y0 + y1) / 2, (z0 + z1) / 2), (.008, y1 - y0, z1 - z0), mat)


def build(d):
    c = Coach(d, body, (-1.36, .20, L0 - .12), (1.36, 3.14, L1 + .12), detail=((.0055, .060, .11), (.020, .16, .16), (.030, .28, .24)))        # large and plain: coarser than a car
    c.give, c.fine = (.34, .40, .40)[d], (.12, .24, .40)[d]
    c.grid = (.12, .010, .14)
    c.arches(circle_arch(ARCH, ARCH_Y, AF, AR), .022)
    c.side_windows(FRAME, PANES, .95, .9, .3)
    if d == 1:          # one opening in the lining for all panes: their outlines are what it has most of its triangles for
        c.openings[:] = [(seen(FRAME, SIDE), c.openings[0][1])]
    front, tail = (lambda P, N: (N[:, 2] < -.4) & (P[:, 2] < L0 + .5) & (P[:, 1] > .32)), (lambda P, N: (N[:, 2] > .4) & (P[:, 2] > L1 - .4) & (P[:, 1] > .32))
    c.screen(WS, front, .022)
    c.screen(RS, tail, .022)
    c.glaze()
    # lamps
    c.s.cut(seen(rounded([(-1.120, .560), (1.120, .560), (1.120, .840), (-1.120, .840)], .060), FRONT, False), 'mask', front, 'body', c.fine)
    c.lamp(lambda P: np.hypot(np.abs(P[:, 0]) - .800, P[:, 1] - .700) - .092, 'lamp', front, only='mask', rim='chrome', fine=(.03, .06, .07)[d])
    c.lamp(rounded([(.935, .620), (1.060, .620), (1.060, .780), (.935, .780)], .020), 'amber', front, only='mask', fine=(.035, .07, .07)[d])
    c.add(c.s.part('mask', 'trim'))
    for kind, u, v in (('tail', 1.020, 1.240), ('amber', 1.260, 1.420), ('reverse', .900, 1.000)):
        c.lamp(rounded([(1.010, u), (1.150, u), (1.150, v), (1.010, v)], .012), kind, tail, fine=(.03, .07, .07)[d])
    c.patch(seen(rounded([(-.880, .620), (.880, .620), (.880, 1.420), (-.880, 1.420)], .03), FRONT, False), 'engine', 'trim', tail)
    c.finish_sheets(.36)
    if d == 0:
        for y in np.linspace(.70, 1.34, 7):
            c.add(box((0, y, L1 + .004), (1.66, .030, .016), 'grille'))
    # over the windscreen, and at the back and the side: the number of its line and where it goes
    def board(x, y, z, wide, high, way, marks):
        out = [box((x, y, z), (wide, high, .012), 'gap')]
        for u, w in marks if d < 2 else ():
            out.append(tint(box((x + u, y, z + way * .008), (w, high * .56, .006), 'white_plastic'), .98, .60, .10))
        return out
    c.add(*board(0, 2.615, c.front(0, 2.615, z0=L0 - .5, z1=L0 + 1.5) + .030, 1.72, .215, -1, [(.72, .10), (.58, .10)] + [(.36 - k * .135, .085 if k % 3 else .11) for k in range(9)]))
    c.add(*board(.62, 2.560, L1 - .035, .52, .170, 1, [(-.10, .10), (.06, .10)]))
    # doors: dark leaves with tall panes, a bright edge between them
    for a, b in DOORS:
        m = (a + b) / 2
        w = WIDE + .004
        c.add(line(w, a, b, .345, BELT + .02, 'trim'))
        if d < 2:
            for u, v in ((a + .07, m - .05), (m + .05, b - .07)):
                c.add(tint(line(w + .005, u, v, .47, BELT - .03, 'white_plastic'), .07, .08, .09))
            c.add(line(w + .006, m - .014, m + .014, .36, 2.36, 'rubber'), line(w - .006, a - .012, a + .012, .36, 2.46, 'rubber'), line(w - .006, b - .012, b + .012, .36, 2.46, 'rubber'))
    # the white line, broken by the doors
    stops = [L0 + .32] + [q for a, b in DOORS for q in (a - .02, b + .02)] + [L1 - .22]
    n = (.34, 2., 2.)[d]
    c.add(slab((-WIDE - .001, .960, 0), (.008, .070, L1 - L0 - .54), 'white_plastic', n))
    for a, b in zip(stops[::2], stops[1::2]):
        if b - a > .1:
            c.add(slab((WIDE + .001, .960, (a + b) / 2), (.008, .070, b - a), 'white_plastic', n))
    # roof: air conditioning and hatches
    c.add(box((0, 3.060, -1.900), (1.62, .20, 2.30), 'white_plastic', .07 if d == 0 else 0), box((0, 3.030, 3.700), (1.50, .15, 1.50), 'white_plastic', .05 if d == 0 else 0))
    c.plates((0, .470, L0 - .012), (0, .520, L1 + .006))
    if d == 0:
        g = lambda x, y: (x, y, c.front(abs(x), y, z0=L0 - .5, z1=L0 + 1.5) - .014)
        c.add(wiper(g(-.98, 1.060), g(-.12, 1.090), (-.55, .940, L0 + .02), (0, .10, -1), 1), wiper(g(.10, 1.070), g(.96, 1.050), (.55, .940, L0 + .02), (0, .10, -1), 1))
    c.mirrors((1.330, 2.180, L0 - .060), (.090, .190, .040), arm=.05)
    c.underneath((AF, AR), ARCH, ARCH_Y, y=.33, x_in=.72, floor=.42, pipe=(-.80, 5.6), ends=(L0 + .25, L1 - .25))
    c.inside(lambda q: q[:, 1] > .60, .38, (L0 + .30, L1 - .35), 1.02, 1.12, dash=(1.060, L0 + .52, 1.9, .40, .30), seats=[(-.68, .94, -4.700)],
             wheel=((-.68, 1.180, -5.170), .235, 62) if d == 0 else None)
    if d < 2:
        blue, rail = (.12, .30, .22), (.90, .74, .12)
        for z in (-2.45, -1.65, .95, 1.75, 2.55, 3.35, 4.9):
            for x in (-.92, -.48)[:2 - d] + ((.48, .92)[d:] if not any(a - .3 < z < b + .3 for a, b in DOORS) else ()):
                c.add(tint(box((x, .82, z), (.40, .07, .40), 'cloth'), *blue, mat='cloth'), tint(box((x, 1.12, z + .20), (.40, .58, .06), 'cloth'), *blue, mat='cloth'))
            if d == 0:
                c.add(tint(box((-.27, 1.52, z + .20), (.028, 2.28, .028), 'white_plastic'), *rail))
        c.add(box((0, .60, 4.4), (2.1, .44, 2.6), 'carpet'))
        if d == 0:
            c.add(both(tint(box((.27, 2.24, -.2), (.028, .028, 9.4), 'white_plastic'), *rail)))
    x = 1.075
    if d == 2:
        return {'body': c.body() + wheels_far(TYRE, .275, RIM, [(x, AF), (x, AR)])}, {}
    shell = c.body()
    if d == 1:          # dents do not show from 22 m: the inside needs no points for them
        inside = ('headlining', 'dash', 'carpet', 'liner', 'under', 'trim')
        shell = [p for p in shell if p.mat not in inside] + [thin(p, .030, 1.5) for p in c.P if p is not None and len(p.T) and p.mat in inside]
    return {'body': shell, 'wheel_a': deep(TYRE, .275, RIM, .110, d, 10, .090), 'wheel_b': deep(TYRE, .275, RIM, .085, d, 10, .100, (.60, .60, .58)),
            'driver': driver(-.68, .94, -4.700, (.30, .42, .55), (.12, .10, .08), (-.68, 1.180, -5.170))}, {
        'real': [11.95, 2.50, 3.12, 5.90], 'half_width': WIDE + .012, 'half_width_mirrors': 1.43, 'height': 3.160, 'nose': L0 - .10, 'tail': L1 + .015,
        'wheels': {'radius': TYRE, 'half_track': x, 'front_z': AF, 'rear_z': AR}, 'headlights': [.800, .700, L0 + .02],
        'plate_front': [0, .470, L0 - .0145, 0], 'plate_rear': [0, .520, L1 + .0085, 0], 'plate_size': [.52, .112]}
