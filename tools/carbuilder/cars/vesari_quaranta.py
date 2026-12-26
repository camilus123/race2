"""Vesari Quaranta: a low mid-engined wedge of the late eighties: a flat nose with lamps that fold away, a cabin far forward,
a clear, slotted cover over the engine and a wing that grows out of the rear wings."""
import numpy as np
from shape import *
from mesh import *
from parts import *
from coach import *

NAME = 'vesari_quaranta'
WB = 1.225
TYRE, TYRE_R = .314, .333
ARCH_Y = .320
HALF_F, TOP_F = .362, .652          # wheel openings: half their width, height of the top
HALF_R, TOP_R = .378, .690

# ---------------------------------------------------------------- lines of the body, front to back
wide = spline([(-2.2, .862), (-1.9, .893), (-1.55, .904), (-1.2, .912), (-.83, .922), (-.3, .930), (.3, .937), (.6, .950), (.85, .962), (1.2, .992), (1.55, .972), (1.8, .930), (2.06, .892)])
deck = spline([(-2.25, .330), (-2.19, .384), (-2.137, .425), (-2.0, .496), (-1.893, .548), (-1.598, .660), (-1.40, .713), (-1.15, .765), (-.95, .794), (-.75, .788), (-.45, .752), (0, .755), (.5, .776), (1.0, .792), (1.5, .800), (1.8, .796), (2.06, .788)])
roof = spline([(-.5, 1.03), (-.25, 1.102), (.05, 1.120), (.30, 1.124), (.52, 1.117), (.70, 1.096), (.95, 1.045), (1.2, .978), (1.5, .890), (1.75, .825), (2.0, .769)])
_rf, _rr = low_arch(HALF_F, TOP_F, ARCH_Y, -WB + .012, square=2.1), low_arch(HALF_R, TOP_R, ARCH_Y, WB - .010, square=2.1)
SEAM_F, SEAM_R, CREASE = .388, .482, .466


def lean(z, y):
    u = smax(y - .52, 0 * y, .06)
    return (.10 + .05 * smooth(.3, .8, z) - .09 * smooth(.85, 1.15, z) * smooth(1.75, 1.45, z)) * u + .10 * np.maximum(.20 - y, 0) ** 2


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    w = wide(z) - lean(z, y)
    crest = .046 * smooth(-1.62, -1.02, z) * smooth(-.58, -.80, z) * smooth(.36, .60, x)
    top = deck(z) + crest - .05 * np.maximum(x - .45, 0) ** 2
    r = .20 - .06 * smooth(-1.0, -.4, z) - .04 * smooth(.3, .9, z)
    f = smax((x - w) * .98, (y - top) * .92, r)
    nose = -2.236 + .030 * smooth(.10, .40, y) + .06 * x ** 2 + .16 * x ** 8
    f = smax(f, (nose - z) * .96, .24 - .20 * smooth(.45, .36, y) * smooth(.60, .30, x))
    f = smax(f, (z - 2.076 + .05 * x ** 6 - .022 * smooth(SEAM_R - .004, SEAM_R - .024, y)) * .98, .035 - .020 * smooth(.70, .76, y))
    f = smin(f, wing(P), .040)
    low = .132 - .032 * smooth(-1.50, -1.62, z) + .035 * smooth(1.40, 1.62, z) + .080 * smooth(1.6, 2.05, z)
    tunnel = .335 - .03 * smooth(1.95, 1.75, z)
    low = low + (tunnel - low) * smooth(1.58, 1.70, z) * smooth(.605, .575, x + .10 * (y - .30))
    boss = np.maximum(.262 - y, x - .165 - .75 * np.maximum(y - .275, 0))
    f = smax(f, np.where(z > 1.5, smin(low - y, smax(boss, 1.70 - z, .01), .008), low - y), .010)
    return scoops(P, f)


def side_wedge(P, z0, y0, z1, ya, yb, deep, r=.006):
    """What a scoop takes out of the side: nothing at its tip (z0, y0), and `deep` at its upright rear edge z1, from ya to yb."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    t = (z - z0) / (z1 - z0)
    f = wide(z) - lean(z, y) - deep * np.clip(t, 0, 1.2) ** 1.15 - x          # below zero further out than the floor of the scoop
    f = smax(f, (y0 + (yb - y0) * t) * -1 + y, .012)
    f = smax(f, (y0 + (ya - y0) * t) - y, .012)
    return np.maximum(np.maximum(f, z - z1 - .04 * np.maximum(wide(z) - x, 0)), z0 - z)


def scoops(P, f):
    """Hollows that lead air into the car: in the doors, in the sills, behind the front wheels, and two in the bonnet."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    f = smax(f, -side_wedge(P, -.50, .690, .520, .592, .768, .095), .008)
    f = smax(f, -side_wedge(P, .300, .345, .675, .285, .430, .080), .008)
    vent = np.maximum(wide(z) - lean(z, y) - .058 * np.clip((-.42 - z) / .41, 0, 1) ** 1.6 - x, np.maximum(-.832 - z, z + .40))
    vent = np.maximum(vent, np.maximum(y - .765, .205 - y))
    f = smax(f, -vent, .006)
    t = (z + 1.605) / .205
    naca = np.maximum(deck(z) - .038 * np.clip(t, 0, 1) - y, np.maximum(np.abs(x - .272) - .004 - .048 * np.clip(t, 0, 1) ** 1.3, np.maximum(-1.605 - z, z + 1.400)))
    return smax(f, -naca, .006)


def wing(P):
    """The rear wing: two uprights that carry the sides on upwards, and the blade between them, in one piece."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    out = .892 - .128 * np.maximum(y - .52, 0) - .30 * np.maximum(y - .90, 0) ** 2 - x
    out = -out
    thick = pline([(.70, .110), (.80, .092), (.90, .075), (1.0, .062), (1.11, .052)])(y)
    front = spline([(.74, 1.40), (.79, 1.50), (.83, 1.60), (.90, 1.682), (1.0, 1.757), (1.095, 1.822), (1.15, 1.86)])(y)
    rear = 2.052 - .02 * (y - .8) - .10 * np.maximum(y - 1.02, 0)
    f = smax(np.abs(out + thick / 2) - thick / 2, smax((front - z) * .8, z - rear, .02), .022)
    f = smax(f, np.maximum(y - 1.113, .60 - y), .022)
    by = 1.090 + .012 * smooth(1.80, 2.04, z)
    blade = smax(np.abs(y - by) - .021 + .012 * smooth(1.95, 2.05, z), np.abs(z - 1.925) - .122, .022)
    return smin(f, smax(blade, x - .78, .01), .030)


def house(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    w = .713 - .60 * (y - .735) - .18 * np.maximum(y - .90, 0) ** 2 - spline([(-1.0, .03), (-.6, .004), (-.2, 0), (.3, 0), (.6, .008), (.9, .030), (1.3, .040), (1.7, .045)])(z)
    f = smax((x - w) * .87, (y - roof(z) + .05 * x * x) * .93, .085)
    ws = -1.007 + (y - .762) * 2.20 + .52 * x * x
    f = smax(f, (ws - z) * .41, .030)
    return smax(smax(f, z - 1.78, .02), .60 - y, .02)


def cover(P):
    """The clear cover over the engine: lies a little proud of the falling roof."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    return y - roof(z) + .05 * x * x


# ---------------------------------------------------------------- outlines
DLO = [rounded([(-.655, .722), (-.225, 1.010), (-.13, 1.062), (0, 1.078), (.25, 1.078), (.425, 1.066), (.330, .765)], [.012, .10, .12, .3, .5, .014, .014]),
       rounded([(.350, .768), (.445, 1.064), (.527, 1.058), (.722, .970), (.860, .885), (.912, .812)], [.012, .012, .05, .3, .2, .020])]
GLASS = [rounded([(-.600, .742), (-.215, .995), (-.12, 1.040), (0, 1.055), (.25, 1.055), (.400, 1.045), (.312, .782)], [.010, .08, .10, .3, .5, .012, .012]),
         rounded([(.372, .785), (.458, 1.045), (.522, 1.038), (.710, .955), (.845, .873), (.890, .826)], [.010, .010, .04, .3, .2, .016])]
WS = rounded([(-.690, .768), (0, .800), (.690, .768), (.462, 1.082), (0, 1.108), (-.462, 1.082)], [.03, 6, .03, .05, 6, .05])
COVER_TOP = rounded([(-.445, .735), (0, .715), (.445, .735), (.535, 1.10), (.600, 1.47), (.555, 1.60), (.30, 1.700), (0, 1.720), (-.30, 1.700), (-.555, 1.60), (-.600, 1.47), (-.535, 1.10)], [.05, 5, .05, 1, .10, .10, 1, 5, 1, .10, .10, 1])
LAMP = rounded([(.515, -2.128), (.741, -2.040), (.787, -1.843), (.525, -1.893)], [.016, .05, .016, .016])
LID = rounded([(.523, -1.840), (.800, -1.800), (.837, -1.584), (.535, -1.575)], .012)


def arch(P):
    return np.where(P[:, 2] < 0, _rf(P), _rr(P))


def mirror(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    front = np.clip((-.545 - z) / .105, 0, 1)
    a = np.abs(np.stack([(x - .915) / (.088 - .012 * front ** 2), (y - .848) / (.054 - .008 * front ** 2)], 1))
    f = smax(((a ** 3.0).sum(1) + front ** 3) ** (1 / 3) * .054 - .054, z + .545, .012)
    arm = capsule(np.stack([x, y, z], 1), (.760, .722, -.575), (.870, .826, -.585), .021)
    return smin(f, arm, .025)


HINGE, RAISE = np.array([0, .655, -1.580]), 38          # where the lids turn, and how far they rise


def seam(P):
    """Height of the black groove around the car."""
    x, z = np.abs(P[:, 0]), P[:, 2]
    front = SEAM_F - .024 * smooth(.62, .15, x) * smooth(-1.9, -2.1, z)
    return front + (CREASE - SEAM_F) * smooth(-1.4, -1.0, z) + (SEAM_R - CREASE) * smooth(1.0, 1.4, z)


def block(q, y, sg, x0, x1, mat):
    """A block between two sides: q its outline seen from the side, (z, y)."""
    n = len(q)
    V = np.array([[sg * x, p[1], p[0]] for x in (x0, x1) for p in q]); m = V.mean(0)
    T = [[0, k, k + 1] for k in range(1, n - 1)] + [[n, n + k, n + k + 1] for k in range(1, n - 1)]
    for k in range(n):
        j = (k + 1) % n
        T += [[k, j, n + j], [k, n + j, n + k]]
    T = np.array(T); c = V[T]
    out = (np.cross(c[:, 1] - c[:, 0], c[:, 2] - c[:, 0]) * (c.mean(1) - m)).sum(1) < 0
    T[out] = T[out][:, ::-1]
    return shaded(V, T, mat, 20)


def lids(s, d):
    """The lamps that fold away, as they lie when shut."""
    down = lambda p: p.turned(rot('x', -RAISE), about=HINGE)
    out = [s.part('lid', 'paint')]
    if d < 2:
        out.append(s.rim('lid', (0, -.014, 0), 'paint', flip=True)); out.append(out[0].flipped().as_mat('gap').moved((0, -.013, 0)))
    front = lambda x: -1.840 + .145 * (x - .523)
    up = rot('x', RAISE)
    for sg in (-1, 1):
        # Everything here stands as it does when raised; `down` folds it into the nose.
        edge = np.array([(x, float(deck(front(x))), front(x)) for x in (.533, .787)])
        e = (edge - HINGE * [0, 1, 1]) @ up.T + HINGE * [0, 1, 1]
        foot = .578
        for x, w in ((.533, .008), (.787, -.008)):
            z = float(np.interp(x, e[:, 0], e[:, 2])); y = float(np.interp(x, e[:, 0], e[:, 1]))
            q = [(HINGE[2] - .01, HINGE[1] - .012), (z + .012, y - .009), (z + .014, foot), (HINGE[2] - .03, foot + .02)]
            out.append(down(block(q, 0, sg, x, x + w, 'paint')))
        zf = lambda x: np.interp(np.abs(x), e[:, 0], e[:, 2]) + .018
        yf = lambda x: np.interp(np.abs(x), e[:, 0], e[:, 1]) - .013
        low = float(yf(.782))
        mid, h = (foot + low) / 2, (low - foot) / 2 - .010
        face = lambda q, back, mat: out.append(down(flat(np.array(q)[::sg] * [sg, 1], lambda Q: np.stack([Q[:, 0], Q[:, 1], zf(Q[:, 0]) + back], 1), mat, (0, 0, -1))))
        if d == 2:
            face([(.538, foot), (.782, foot), (.782, yf(.782)), (.538, yf(.538))], 0, 'trim')
            face([(.553, mid - h), (.769, mid - h), (.769, mid + h), (.553, mid + h)], -.006, 'lamp')
            continue
        face([(.538, foot), (.782, foot), (.782, yf(.782) - .035), (.538, yf(.538) - .035)], .055, 'gap')
        # The black frame around the two lamps.
        face([(.534, foot), (.786, foot), (.786, mid - h), (.534, mid - h)], 0, 'trim')
        face([(.534, mid + h), (.786, mid + h), (.786, yf(.786)), (.534, yf(.534))], 0, 'trim')
        for x0, x1 in ((.534, .553), (.654, .667), (.769, .786)):
            face([(x0, mid - h), (x1, mid - h), (x1, mid + h), (x0, mid + h)], 0, 'trim')
        for cx in (.603, .718):
            lamp = bowl(sg * cx, mid, .053, h, float(zf(cx)) + .003, .046, 'lamp', d, power=7)
            glass = flat(rounded([(sg * cx - .052, mid - h), (sg * cx + .052, mid - h), (sg * cx + .052, mid + h), (sg * cx - .052, mid + h)], .006, seg=2), lambda Q: np.stack([Q[:, 0], Q[:, 1], 0 * Q[:, 0] + float(zf(cx)) + .001], 1), 'lens', (0, 0, -1))
            glass.UV = glass.V[:, :2].copy()
            for p in (lamp, glass):
                p.V[:, 2] += .145 * (np.abs(p.V[:, 0]) - cx); out.append(down(p))
    return out


def engine(d):
    """What shows under the clear cover: two coolers, pipes, a brace, the silencer under its shield."""
    P = [box((0, .640, 1.22), (1.14, .02, 1.02), 'gap')]
    low = lambda z: float(roof(z)) - .05
    for sg in (-1, 1):
        P.append(box((sg * .245, low(1.17) - .075, 1.13), (.20, .10, .30), 'alloy', .010, rot('x', 14)))
        P.append(box((sg * .245, low(1.33) - .070, 1.315), (.19, .09, .07), 'alloy_bright', .02, rot('x', 14)))
        if d == 0:
            for k in range(9):
                P.append(box((sg * .245, low(1.17) - .0235 - (k - 4) * .0082, 1.130 + (k - 4) * .031), (.196, .008, .008), 'alloy_dark', 0, rot('x', 14)))
        P.append(bar(ring((10, 6)[d], .034), [(sg * .24, .80, 1.35), (sg * .20, .769, 1.44), (sg * .10, .755, 1.50), (sg * .04, .745, 1.56)], 'alloy', up=(0, 1, 0)))
        P.append(bar(ring((8, 5)[d], .014), [(sg * .53, .86, .80), (sg * .06, .90, 1.10)], 'trim', up=(0, 1, 0)))
        P.append(bar(ring((8, 5)[d], .014), [(sg * .06, .90, 1.10), (sg * .54, .76, 1.44)], 'trim', up=(0, 1, 0)))
        P.append(lathe([(.045, -.05), (.045, .015), (.038, .022), (0, .022)], (16, 8)[d], 'steel', 40).turned(rot('z', 90)).moved((sg * .47, .765, 1.42)))
    P.append(box((0, .845, 1.12), (.17, .13, .42), 'alloy', .035, seg=2 if d == 0 else 1))
    P.append(box((0, .745, 1.58), (.86, .10, .20), 'steel', .045, seg=2 if d == 0 else 1))
    P.append(box((0, .70, 1.00), (.80, .10, .50), 'iron', .02))
    return P


def build(d):
    """d: 0 near, 1 middle, 2 far. Returns {node: [pieces]} and the facts the game needs."""
    tol, lmin, cell = DETAIL[d]
    B = []
    add = B.extend
    fine = FINE[d]
    F = lambda P: smin(body(P), house(P), .025)
    s = Shell(F, (-1.05, .05, -2.35), (1.05, 1.2, 2.2), cell, tol, lmin, .14, shade=(.018, .04, None)[d], dense=((0, .74, .86, .02), (1, 1.04, 1.13, .02)) if d < 2 else ((0, .74, .86, .03), (1, 1.04, 1.13, .03)))
    add(open_arches((s,), arch, d, lip=.018))
    X = lambda P: np.abs(P[:, 0])
    sideways = lambda v: (lambda P, N: np.stack([-v * np.sign(P[:, 0]), 0 * P[:, 0], 0 * P[:, 0]], 1))
    # ---- windows
    up = lambda P, N: (X(P) > .40) & (P[:, 1] > .70) & (np.abs(N[:, 0]) > .22) & (np.abs(N[:, 2]) < .8)
    front = lambda P, N: (P[:, 2] < -.05) & (N[:, 2] < -.10) & (P[:, 1] > .74) & (P[:, 2] > -1.032 + (P[:, 1] - .762) * 2.20 + .52 * P[:, 0] ** 2)
    top = lambda P, N: (N[:, 1] > .3) & (P[:, 1] > .70) & (P[:, 2] > .60)
    for f in DLO:
        s.cut(seen(f, SIDE), 'dlo', up, 'body', min(fine, .04) if d < 2 else fine)
    if d < 2:
        for g in GLASS:
            s.cut(seen(g, SIDE), 'pane', up, 'dlo', fine)
    else:
        s.name('pane', lambda P, N: P[:, 1] > 0, 'dlo')
    ws, cov = seen(WS, FRONT, False), seen(COVER_TOP, TOP, False)
    s.cut(ws, 'seal', front, 'body', fine)
    if d < 2:
        s.cut(lambda P: ws(P) + .017, 'pane', front, 'seal', fine)
    s.cut(cov, 'cseal', top, 'body', (.03, .06, .12)[d])
    s.cut(lambda P: cov(P) + (.010, .014, .02)[d], 'clear', top, 'cseal', (.03, .06, .12)[d])
    if d == 2:
        s.name('pane', lambda P, N: P[:, 1] > 0, 'seal')
    add([s.part('pane', 'glass', .004 if d < 2 else 0)])
    add([s.part('clear', 'glass', .003 if d < 2 else 0)])
    if d < 2:
        add([s.rim('pane', None, 'rubber', .042), s.rim('clear', None, 'rubber', .034)]); add(s.raised('dlo', 'trim', .0025)); add(s.raised('seal', 'rubber', .003)); add(s.raised('cseal', 'trim', .002))
        bar_ = lambda z, y: _aside(F, z, y)
        for sg in (-1, 1):         # the post of the small front window
            q = np.array([(-.236, 1.012), (-.36, .885), (-.480, .762)])
            B.append(bar([(-.011, -.002), (.011, -.002), (.011, .004), (-.011, .004)], np.stack([sg * bar_(q[:, 0], q[:, 1]), q[:, 1], q[:, 0]], 1), 'trim', up=(sg, 0, 0)))
        # Louvres in the clear cover: five on either side of its spine and a wide one behind them.
        for z, x0, x1 in [(z, .055, w) for z, w in ((.80, .40), (.90, .425), (1.00, .45), (1.12, .475), (1.25, .50))] + [(1.40, -.42, .42)]:
            for sg in ((-1, 1) if x0 > 0 else (1,)):
                xs = np.linspace(x0, x1, (7, 4)[d]) * sg
                y = roof(z) - .05 * xs ** 2
                B.append(bar([(-.017, .003), (.017, .003), (.022, .006), (.010, .021), (-.012, .017)], np.stack([xs, y, 0 * xs + z], 1), 'alloy_dark', up=(0, 1, 0), angle=50))
                B.append(bar([(-.011, .0), (.011, .0), (.011, .004), (-.011, .004)], np.stack([xs, y, 0 * xs + z + .034], 1), 'gap', up=(0, 1, 0)))
    # ---- the black strip around the car: laid on, for a groove this narrow would come out broken
    if d < 2:
        n = (1, 2)[d]
        for sg in (-1, 1):
            for z0, z1 in ((-2.02, -1.60), (-.835, .835), (1.62, 1.97)):
                z = np.linspace(z0, z1, max(3, int(24 * (z1 - z0)) // n)); y = seam(np.stack([0 * z + .9, z, z], 1))
                Q = np.stack([sg * _aside(body, z, y), y, z], 1)
                if z0 < -1 or z0 > 1:
                    a = np.radians(np.linspace(0, 90, (15, 8)[d]))[1:]          # on around the corner to the middle of the car
                    e = -1 if z0 < 0 else 1; c = np.array([.55, e * 1.70]); w = np.stack([np.cos(a), e * np.sin(a)], 1)
                    more = np.array([_round(body, c, v, seam) for v in w])
                    xs = np.linspace(.55, 0, (9, 5)[d])[1:]; more = np.concatenate([more, [_round(body, np.array([x, e * 1.70]), np.array([0, e]), seam) for x in xs]])
                    keep = np.abs(Q[:, 2]) < 1.93
                    Q = Q[keep]; Q = Q if e > 0 else Q[::-1]
                    more = more[(np.abs(more[:, 2]) > 1.945) | (more[:, 0] < .7)]
                    Q = np.concatenate([Q, more * [sg, 1, 1]])
                m = np.gradient(Q, axis=0); m = np.stack([-m[:, 2], 0 * m[:, 0], m[:, 0]], 1)
                if (m * (Q - [0, 0, 0]) * [1, 0, 1]).sum() < 0:
                    m = -m
                P_ = Q + unit(m) * .0008
                s_ = np.array([(-.0045, -.003), (.0045, -.003), (.0045, .0012), (-.0045, .0012)])
                k = len(Q); V = np.concatenate([P_ + np.array([0, 1, 0]) * a_ + unit(m) * b_ for a_, b_ in s_])
                T = []
                for r in range(4):
                    u, v = r * k, (r + 1) % 4 * k
                    for t in range(k - 1):
                        T += [[u + t, v + t, v + t + 1], [u + t, v + t + 1, u + t + 1]]
                T = np.array(T); f = V[T]; mid = np.tile(P_, (4, 1))[T].mean(1)
                turn = (np.cross(f[:, 1] - f[:, 0], f[:, 2] - f[:, 0]) * (f.mean(1) - mid)).sum(1) < 0
                T[turn] = T[turn][:, ::-1]
                B.append(shaded(V, T, 'gap', 30))
    # ---- shut lines
    if d == 0:
        gap = lambda line, view, where, **k: add(s.gap(line, view, where, **k))
        side = lambda P, N: (np.abs(N[:, 0]) > .3) & (X(P) > .5) & (P[:, 1] > .20)
        gap(rounded([(.330, .752), (.388, .750), (.375, .632), (.329, .466), (.282, .365), (.163, .244), (-.752, .244)], [0, .01, .3, .4, .2, .06, 0], closed=False), SIDE, side)
        gap(rounded([(.853, .655), (.930, .745), (.913, .835), (.718, 1.115)], [0, .06, .03, 0], closed=False), SIDE, side)
        ontop = lambda P, N: (N[:, 1] > .3) & (P[:, 1] > .6)
        gap([(.885, -.762), (.80, -.755), (.705, -.742)], TOP, ontop)
        for z in (-.20, .700):
            gap([(-.57, z), (.57, z)], TOP, lambda P, N: (N[:, 1] > .5) & (P[:, 1] > .95), mirrored=False)
    # ---- openings: behind the front wheels, in the doors, in the sills, in the bonnet
    F_ = (.02, .04, .08)[d]
    far_ = lambda P, N: X(P) > .75            # too coarse for the walls themselves: dark patches where they are
    s.cut(seen(np.array([(-.90, .215), (-.70, .215), (-.70, .752), (-.90, .752)]), SIDE), 'vent', lambda P, N: (N[:, 2] > .5) & (X(P) > .80), 'body', F_) if d < 2 else s.cut(seen(np.array([(-.845, .21), (-.77, .21), (-.77, .745), (-.845, .745)]), SIDE), 'vent', far_, 'body', .05)
    add([s.part('vent', 'gap')])
    if d < 2:
        w = lambda y: float(wide(-.83)) - float(lean(np.array([-.83]), np.array([y]))[0])
        for y in np.linspace(.245, .705, (15, 8)[d]):
            for sg in (-1, 1):
                B.append(box((sg * (w(y) - .052), y, -.822), (.046, .006, .024), 'trim', 0, rot('x', 25)))
    for n_, q in (('duct', [(.49, .58), (.56, .58), (.56, .78), (.49, .78)]), ('sill', [(.64, .27), (.71, .27), (.71, .45), (.64, .45)])):
        s.cut(seen(np.array(q), SIDE), n_, lambda P, N: (N[:, 2] < -.6) & (X(P) > .80), 'body', F_) if d < 2 else s.cut(seen(np.array(q) - [(.05, 0)] * 4, SIDE), n_, far_, 'body', .05); add([s.part(n_, 'gap')])
    if d < 2:
        s.cut(seen(np.array([(.20, -1.42), (.34, -1.42), (.34, -1.38), (.20, -1.38)]), TOP), 'naca', lambda P, N: (N[:, 2] < -.5) & (P[:, 1] > .6), 'body', .015); add([s.part('naca', 'gap')])
    # ---- the lids and the fixed lamps under their clear covers
    nose = lambda P, N: (N[:, 1] > .3) & (P[:, 2] < -1.45) & (P[:, 1] > .36)
    well_ = lambda P, N: np.stack([0 * P[:, 0], -.17 + .05 * smooth(-1.70, -1.58, P[:, 2]), 0 * P[:, 0]], 1)
    lid = seen(LID, TOP)
    s.cut(lid, 'hole', nose, 'body', (.03, .05, .06)[d], count=2)
    add([s.rim('hole', well_, 'gap')])
    p = s.part('hole', 'gap'); p.V += well_(p.V, None); add([p])
    if d < 2:
        s.cut(lambda P: lid(P) + (.0032, .0036)[d], 'lid', nose, 'hole', .03, count=2)
    else:
        s.name('lid', lambda P, N: P[:, 1] > 0, 'hole')
    popup = lids(s, d)
    lamp_ = seen(LAMP, TOP)
    s.cut(lamp_, 'frame', nose, 'body', (.02, .04, .06)[d], count=2)
    if d < 2:
        s.cut(lambda P: lamp_(P) + .008, 'cover', nose, 'frame', (.02, .04)[d], count=2)
        add(s.raised('frame', 'trim', .0015))
        add([clear_cover(s.part('cover', 'lens')), s.rim('cover', (0, -.080, 0), 'trim'), s.part('cover', 'trim', (0, -.080, 0))])
        for sg in (-1, 1):
            f = lambda x, z: float(deck(z)) - .080
            p = bowl(sg * .588, f(0, -1.98) + .040, .044, .032, -1.985, .040, 'fog', d, power=6); B.append(p); B.append(p.flipped().as_mat('trim').moved((0, 0, .001)))
            g = flat(rounded([(sg * .588 - .044, f(0, -1.98) + .008), (sg * .588 + .044, f(0, -1.98) + .008), (sg * .588 + .044, f(0, -1.98) + .072), (sg * .588 - .044, f(0, -1.98) + .072)], .008, seg=2), lambda Q: np.stack([Q[:, 0], Q[:, 1], 0 * Q[:, 0] - 1.988], 1), 'lens', (0, 0, -1))
            g.UV = g.V[:, :2].copy(); B.append(g)
            B.append(box((sg * .588, f(0, -1.98) + .040, -1.925), (.030, .040, .040), 'trim', .004))
            B.append(chamber(box((sg * .700, f(0, -1.95) + .034, -1.948), (.098, .050, .055), 'amber_l' if sg < 0 else 'amber_r', .005, rot('y', -sg * 14)), .700, f(0, -1.95) + .034, .049, .025))
    else:
        s.cut(lambda P: np.maximum(np.maximum(P[:, 2] + 1.945, -1.99 - P[:, 2]), np.abs(X(P) - .595) - .038), 'fogs', nose, 'frame', .025, count=2)
        s.cut(lambda P: np.maximum(P[:, 2] + 1.900, -1.990 - P[:, 2]), 'ind', lambda P, N: nose(P, N) & (X(P) > .642), 'frame', .025)
        for sg, m in ((-1, 'amber_l'), (1, 'amber_r')):
            s.name(m, lambda P, N: P[:, 0] * sg > 0, 'ind'); add([chamber(s.part(m, m), .69, .5, .05, .04)])
        add([s.part('frame', 'trim'), s.part('fogs', 'fog')])
    # ---- front: grille, brake ducts, black lip, plate
    face = lambda P, N: (N[:, 2] < -.3) & (P[:, 2] < -1.8) & (P[:, 1] > .13)
    zf = lambda x, y: ahead(body, x, y, -2.6, -1.8)
    for n_, q, m in (('grille', rounded([(-.420, .222), (.420, .222), (.468, .306), (-.468, .306)], .022), False), ('brake', rounded([(.572, .208), (.708, .232), (.722, .311), (.584, .305)], .010), True)):
        s.cut(seen(q, FRONT, m), n_, face, 'body', (.02, .04, .08)[d], count=2 if m else 1)
        if d < 2:
            add([s.part(n_, 'grille', (0, 0, .048)), s.rim(n_, (0, 0, .048), 'paint')])
        else:
            add([s.part(n_, 'gap')])
    if d == 0:         # wire mesh in the big opening
        for k in range(-17, 18):
            x = k * .026
            y1 = .306 if abs(x) < .45 else .27
            B.append(box((x, (.222 + y1) / 2, float(zf(abs(x), .26)) + .042), (.0028, y1 - .222, .003), 'trim'))
        for y in (.243, .264, .285):
            xs = np.linspace(-.44, .44, 13)
            B.append(bar([(-.0014, -.0015), (.0014, -.0015), (.0014, .0015), (-.0014, .0015)], np.stack([xs, 0 * xs + y, zf(np.abs(xs), 0 * xs + .26) + .042], 1), 'trim', caps=False))
    # The lip: a black strip that stands out along the lower edge, from wheel to wheel.
    xs = np.linspace(0, .80, (15, 9, 5)[d]); zs = np.linspace(-2.02, -1.64, (7, 4, 2)[d])
    q = np.concatenate([np.stack([xs, zf(xs, 0 * xs + .125)], 1), np.stack([_aside(body, zs, 0 * zs + .125), zs], 1)])
    q = np.concatenate([(q * [-1, 1])[:0:-1], q])
    B.append(bar([(.05, .100), (.05, .126), (-.012, .126), (-.042, .117), (-.045, .106), (-.036, .098)][::-1], np.stack([q[:, 0], 0 * q[:, 0], q[:, 1]], 1), 'trim', up=(0, 1, 0), angle=35))
    zp = float(zf(0, .182))
    add(plate((0, .180, zp - .010), .460, .100, 'plate_f', False, 0, d < 1, d)); B.append(box((0, .180, zp + .004), (.44, .08, .020), 'trim'))
    # ---- rear: a dark panel with round lamps in it
    back = lambda P, N: (N[:, 2] > .5) & (P[:, 2] > 1.95)
    zr = 2.076
    s.cut(seen(rounded([(-.838, .560), (.838, .560), (.800, .772), (-.800, .772)], .030), FRONT, False), 'panel', back, 'body', (.03, .06, .1)[d], count=1)
    deep = (.034, .034, .004)[d]
    add([s.part('panel', 'grille', (0, 0, -deep))])
    if d < 2:
        add([s.rim('panel', (0, 0, -deep), 'paint')])
    if d == 0:
        for k in range(-25, 26):           # the mesh
            x = k * .031
            if abs(abs(x) - .628) > .175 and abs(x) > .26:
                B.append(box((x, .672, zr - deep - .003 - .05 * x ** 6), (.003, .218, .003), 'trim'))
        for y in np.linspace(.585, .76, 7):
            for a, b in ((-.46, .46),):
                B.append(box((0, y, zr - deep - .003), (b - a, .003, .003), 'trim'))
    n = (32, 18, 10)[d]
    to = rot('y', -90)
    for sg in (-1, 1):
        for x, m in ((.717, 'amber_l' if sg < 0 else 'amber_r'), (.538, 'tail')):
            z = zr - .05 * x ** 6
            at = (sg * x, .677, z)
            if d < 2:
                B.append(lathe([(.088, -deep), (.088, -.012), (.084, -.004), (.076, -.002), (.073, -.008)], n, 'trim', 35).turned(to).moved(at))
            hole_ = .031 if m != 'tail' else 0
            k = np.linspace(1, 0, (6, 4, 2)[d])
            q = [(hole_ + (.073 - hole_) * t, -.008 + .016 * (1 - ((hole_ + (.073 - hole_) * t) / .073) ** 2)) for t in k]
            B.append(chamber(lathe(q, n, m, 70).turned(to).moved(at), x, .677, .073, .073))
            if hole_:
                B.append(chamber(lathe([(hole_, q[-1][1]), (0, .0095)], n, 'reverse', 70).turned(to).moved(at), x, .677, hole_, hole_, True))
        # fog lamps in the bumper, and the catches at its corners
        z = float(ahead(body, .707, .388, 2.4, 1.8))
        B.append(box((sg * .707, .388, z - .004), (.142, .066, .014), 'trim', .003 if d == 0 else 0)); B.append(box((sg * .707, .388, z + .001), (.128, .054, .012), 'reflex', .004 if d == 0 else 0))
    add(plate((0, .671, zr - .004), .520, .110, 'plate_r', True, 0, True, d)); B.append(box((0, .671, zr - .022), (.50, .09, .034), 'trim'))
    if d < 2:
        for z, y0, y1 in ((-.875, .468, .548), (1.985, .488, .574)):
            for sg in (-1, 1):
                B.append(box((sg * (float(_aside(body, [z], [(y0 + y1) / 2])[0]) + .001), (y0 + y1) / 2, z), (.012, y1 - y0, .016), 'trim', .003 if d == 0 else 0))
        # slots in the sides behind the wheels, and in the deck
        side = lambda P, N: (np.abs(N[:, 0]) > .5) & (P[:, 2] > 1.6)
        for k in range(4):
            z = 1.772 + k * .049
            s.cut(seen(rounded([(z, .552), (z + .023, .548), (z + .036, .742), (z + .013, .744)], .007, seg=3), SIDE), 'slit', side, 'body', (.02, .03)[d], count=2)
        p = s.part('slit', 'gap'); p.V[:, 0] -= .030 * np.sign(p.V[:, 0]); add([p, s.rim('slit', sideways(.030), 'paint')])
        deck_ = lambda P, N: (N[:, 1] > .6) & (P[:, 2] > 1.6) & (P[:, 1] < .90)
        for z, x0, x1 in ((1.835, .40, .63), (1.875, .34, .65), (1.915, .28, .67)):
            s.cut(seen(rounded([(x0, z), (x1, z), (x1, z + .016), (x0, z + .016)], .006, seg=3), TOP), 'dslot', deck_, 'body', (.011, .014)[d], count=2)
        add([s.part('dslot', 'gap', (0, -.025, 0)), s.rim('dslot', (0, -.025, 0), 'gap')])
    # ---- three pipes in the middle, in one oval frame
    zx = float(ahead(body, 0, .342, 2.4, 1.6))
    oval = lambda a, b: rounded([(-a, -b), (a, -b), (a, b), (-a, b)], b * .98, seg=(8, 5, 2)[d])
    lay = lambda q, z: np.stack([q[:, 0], q[:, 1] + .342, 0 * q[:, 0] + z], 1)
    B.append(flat(oval(.150, .054), lambda q: lay(q, zx + .003), 'gap', (0, 0, 1)))
    if d < 2:
        q = lay(oval(.147, .051), zx + .006); q = np.concatenate([q, q[:2]])
        B.append(bar(ring(6, .0055), q, 'trim', up=(0, 0, 1), caps=False))
    for x, a, b in ((-.082, .050, .036), (.082, .050, .036), (0, .024, .024)):
        q = ring((20, 12, 6)[d], a, b)
        for t, m in ((1, 'steel'), (.88, 'gap')):
            B.append(flat(q * t, lambda Q: np.stack([Q[:, 0] + x, Q[:, 1] + .342, 0 * Q[:, 0] + zx + (.016 if m == 'steel' else .0165)], 1), m, (0, 0, 1)))
        if d < 2:
            B.append(bar(q, [(x, .342, zx + .016), (x, .342, zx - .02)], 'steel', up=(0, 1, 0), caps=False))
    add(belly((s,), d, .30))
    # ---- parts bolted on
    lo, hi = (-1.03, .69, -.70), (1.03, .93, -.52)
    if d < 2:
        m = Shell(mirror, lo, hi, (.025, .03)[d], (.0007, .003)[d], (.008, .02)[d])
        m.drop(F)
        m.cut(lambda P: rbox(np.stack([X(P), P[:, 1], P[:, 2]], 1), (.915, .848, -.545), (.076, .042, .05), .014), 'glass', lambda P, N: N[:, 2] > .5, fine=.02)
        add([m.part('body', 'paint'), m.part('glass', 'mirror', .004), m.rim('glass', (0, 0, -.004), 'trim')])
    else:
        add([solid(mirror, lo, hi, .05, 'paint', .006, .05)])
    if d == 0:
        for sg in (-1, 1):
            x = float(_aside(body, [-1.62], [.488])[0])
            B.append(lathe([(.017, -.004), (.017, .003), (.010, .007), (0, .008)], 16, 'amber_l' if sg < 0 else 'amber_r', 60).turned(rot('y', 0 if sg > 0 else 180)).moved((sg * x, .488, -1.62)))
        g = lambda x, y: (x, y, -1.007 + (y - .762) * 2.20 + .52 * x * x - .008)
        add(wiper(g(-.42, .800), g(.30, .835), (.02, .769, -.985), (0, .91, -.41), d))
    # ---- wheel wells, underside, engine, inside
    for zc, r, xi, y in ((-WB + .012, .375, .56, ARCH_Y), (WB - .010, .390, .615, ARCH_Y)):
        inner = both(well(r, y, zc, xi, body, d, .150))
        add(inner); add([w.flipped() for w in inner] if d < 2 else [])
    add(underbody(d, -1.80, 1.70, .120, -.10, 1.85, (-WB, WB)))
    if d < 2:
        add(engine(d))
        holes = [(seen(g, SIDE), up) for g in GLASS] + [(lambda P: ws(P) + .017, front), (lambda P: cov(P) + .012, top)]
        keep = lambda c: (c[:, 2] < .78) & (c[:, 1] > .22) & (c[:, 2] > -.74) & ~((c[:, 1] < .78) & (c[:, 2] < -.52)) & ~((c[:, 1] < .70) & (X(c) < .60))
        add(lining(F, holes, arch, d, keep))
        add([p.as_mat('gap') for p in lining(F, holes, arch, d, lambda c: (c[:, 2] >= .69) & (c[:, 2] < 1.80) & (c[:, 1] > .66))])
        add(cabin(F, .17, -.74, .66, .70, .72, d))
        wall = [(-.80, .28), (.80, .28), (.82, .46), (.82, .72), (.66, .75), (.60, .86), (.50, 1.02), (.42, 1.055), (-.42, 1.055), (-.50, 1.02), (-.60, .86), (-.66, .75), (-.82, .72), (-.82, .46)]
        for z, n in ((.676, -1), (.677, 1)):
            B.append(flat(np.array(wall), lambda Q: np.stack([Q[:, 0], Q[:, 1], 0 * Q[:, 0] + z], 1), 'gap', (0, 0, n)))
        add(cowl(lambda x, y: -1.007 + (y - .762) * 2.20 + .52 * x * x, .772, -.46, .68, d))
        add(dashboard(.769, -.46, 1.30, -.34, d, .32))
        for x in (-.34, .34):
            for p in seat(x, .27, .30, d, 'cloth', lean=26, high=.56):
                if p.mat == 'cloth':
                    p.C = np.tile([11., .8, .9], (len(p.V), 1))          # red
                B.append(p)
        add(steering_wheel((-.34, .725, -.24), .175, 24, d))
        if d == 0:
            B.append(box((0, 1.050, -.19), (.20, .050, .02), 'trim', .008))
    else:
        B.append(box((0, .55, .0), (1.24, .46, 1.3), 'gap')); B.append(box((0, .80, 1.20), (.94, .12, 1.0), 'gap'))
    N = {'body': [p for p in B if p is not None and len(p.T)], 'popup': popup, 'wheel_f': split_wheel(TYRE, .245, .2159, .098, d, .170, .040), 'wheel_r': split_wheel(TYRE_R, .335, .2159, .130, d, .158, .078)}
    if d < 2:
        N['wheel_f'] += disc(.150, -.024, d, hat=.07); N['wheel_r'] += disc(.148, -.034, d, hat=.07)
    if d == 0:
        N['hub_f'] = [caliper(.150, -.024, 0)]; N['hub_r'] = [caliper(.148, -.034, 0)]
    return N, {
        'real': [4.358, 1.970, 1.124, 2.450], 'half_width': .985, 'half_width_mirrors': 1.003, 'height': 1.124, 'fog_colour': '#fff1cf',
        'wheels': {'radius': TYRE, 'radius_rear': TYRE_R, 'half_track_f': .785, 'half_track_r': .800, 'front_z': -WB, 'rear_z': WB},
        'headlights': [.665, .640, -1.825], 'popup': [float(HINGE[1]), float(HINGE[2]), RAISE],
        'plate_front': [0, .180, round(zp - .0125, 4), 0], 'plate_rear': [0, .671, round(zr - .0015, 4), 0], 'plate_size': [.52, .11], 'plate_size_front': [.46, .10],
        'exhausts': [[-.082, .342, 2.11], [.082, .342, 2.11]], 'nose': -2.265, 'tail': 2.094,
    }


def _aside(G, z, y):
    """How far out the surface lies at these heights and places along the car."""
    z, y = np.atleast_1d(np.asarray(z, float)), np.atleast_1d(np.asarray(y, float))
    a, b = np.full(len(z), .3), np.full(len(z), 1.1)
    for _ in range(30):
        m = (a + b) / 2; out = G(np.stack([m, y, z], 1)) > 0
        a, b = np.where(out, a, m), np.where(out, m, b)
    return a


def _round(G, c, way, height):
    """Where a level ray from c (x, z) comes out of the surface, at the height that belongs to that place."""
    a, b = 0., 1.2
    for _ in range(30):
        m = (a + b) / 2; q = c + way * m
        p = np.array([[q[0], 0, q[1]]]); p[0, 1] = height(p)[0]
        if G(p)[0] > 0:
            b = m
        else:
            a = m
    return p[0]
