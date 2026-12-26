"""Falkner Turbo: a rear-engined coupe of the late seventies: round lamps in raised front wings, a long falling back, very broad
rear wings, bumpers with black bellows, a big rear spoiler edged in rubber."""
import numpy as np
from shape import *
from mesh import *
from parts import *
from coach import *

NAME = 'falkner_turbo'
WB = 1.136
TYRE = .314
ARCH_Y = .314
HALF_F, TOP_F = .345, .634          # wheel openings: half their width, height of the top
HALF_R, TOP_R = .365, .618

# ---------------------------------------------------------------- lines of the body, front to back
wide = spline([(-1.95, .705), (-1.80, .735), (-1.60, .776), (-1.40, .815), (-1.136, .840), (-.90, .824), (-.65, .807), (-.3, .806), (.1, .807), (.45, .812), (.70, .838), (.95, .878), (1.136, .8900), (1.35, .8835), (1.6, .845), (1.8, .792), (2.0, .735)])
bonnet = spline([(-2.0, .380), (-1.94, .430), (-1.885, .487), (-1.80, .553), (-1.62, .620), (-1.3, .705), (-1.0, .768), (-.8, .802), (-.5, .845), (-.2, .870)])
back = spline([(-.6, 1.05), (-.10, 1.252), (.10, 1.292), (.30, 1.3095), (.50, 1.305), (.72, 1.279), (.933, 1.222), (1.15, 1.123), (1.45, .950), (1.65, .835), (1.80, .750), (1.95, .668), (2.08, .598)])
haunch = spline([(-.5, .850), (.2, .857), (.6, .864), (.95, .868), (1.25, .850), (1.50, .795), (1.70, .727), (1.90, .652), (2.05, .600)])
_rf, _rr = low_arch(HALF_F, TOP_F, ARCH_Y, -WB - .010, square=2.15), low_arch(HALF_R, TOP_R, ARCH_Y, WB, square=2.15)
EYE = (.605, .637, -1.752)          # middle of a headlamp's glass; it leans back
LEAN = np.radians(20)
RING = .118


def tail_plan(x):
    return 2.092 - 1.31 * np.abs(x) ** 5.8


def side_w(z, y):
    u, v = smax(y - .57, 0 * y, .08), np.maximum(.57 - y, 0)
    bulge = (wide(z) - .806) / .08
    behind = .06 * smooth(1.84, 1.90, z) * smooth(.52, .49, y)       # room for the bumper and its bellows
    return wide(z) - behind - .10 * u - .85 * u * u - (.50 - .30 * smax(bulge, smooth(-1.25, -1.45, z), .5)) * v * v


def wing(P):
    """The front wing: a tube that begins as the ring of the lamp, and sinks into the body towards the windscreen."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    ax = spline([(-1.8, .604), (-1.5, .616), (-1.2, .625), (-.8, .630), (-.3, .600)])(z)
    top = spline([(-1.80, .735), (-1.70, .752), (-1.55, .768), (-1.35, .783), (-1.15, .796), (-.95, .809), (-.70, .825), (-.45, .836), (-.2, .840)])(z)
    r = spline([(-1.8, RING), (-1.5, .138), (-1.2, .165), (-.8, .20), (-.3, .24)])(z)
    f = np.hypot(x - ax, y - top + r) - r + .09 * smooth(-.95, -.14, z)
    front = -(z - EYE[2] - .006) * np.cos(LEAN) + (y - EYE[1]) * np.sin(LEAN)
    return smax(f, np.maximum(front, z + .1), .014)


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    w = side_w(z, y)
    t = smooth(-.75, -.35, z)
    hump = .022 * smooth(-1.75, -.95, z) * smooth(.300, .255, x + .06 * smooth(-1.0, -1.8, z))
    front = bonnet(z) - .07 * x * x - .30 * np.maximum(x - .40, 0) ** 2 + hump
    rear = haunch(z) - .10 * np.maximum(x - .45, 0) ** 2
    top = front * (1 - t) + rear * t
    r = .13 + .16 * smooth(.4, 1.1, z)
    f = smax((x - w) * .97, (y - top) * .95, r)
    nose = -1.945 + .20 * x ** 3 + .28 * x ** 6 + .14 * np.maximum(.455 - y, 0) - .035 * smooth(.255, .165, y)
    f = smax(f, (nose - z) * .94, .05)
    f = smin(f, wing(P), .060)
    f = smax(f, (z - tail_plan(x)) * .90, .020)
    low = .160 + .012 * smooth(-1.45, -1.30, z) + .105 * smooth(1.0, 1.75, z)
    return smax(f, low - y, .014)


def house(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    h = y - .829
    w = .690 - .36 * smax(-h, 0 * h, .03) - .325 * h - .12 * h * h - spline([(-.8, .030), (-.45, .006), (0, 0), (.6, .002), (.95, .012), (1.2, .040), (1.45, .090), (1.7, .140), (2.1, .185)])(z)
    side = (x - w) * .95
    roof = back(z) - .10 * x * x - .22 * x ** 4
    f = smax(side, (y - roof) * .88, .09 + .07 * smooth(1.0, 1.5, z))
    ws = -.560 + (y - .83) * .97 + .18 * x * x
    f = smax(f, (ws - z) * .72, .035)
    f = smax(f, (z - tail_plan(x)) * .9, .02)
    return smax(f, .55 - y, .02)


def bumper_f(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    n = -2.043 + .24 * x * x + 2.2 * x ** 12 + 3.2 * (y - .415) ** 2
    w = .757 - 2.5 * (y - .415) ** 2 + .06 * (z + 1.7)
    f = smax(x - w, (n - z) * .95, .09)
    f = smax(f, y - .478, .022)
    f = smax(f, .345 - y, .016)
    return smax(f, z + 1.60, .01)


def bumper_r(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    n = 2.120 - .05 * x * x - 5.0 * np.maximum(x - .50, 0) ** 3 - 1.6 * np.maximum(.40 - y, 0) ** 2 - 1.5 * np.maximum(y - .44, 0) ** 2
    w = .778 - 1.2 * (y - .43) ** 2 - .14 * np.maximum(z - 1.93, 0)
    f = smax(x - w, (z - n) * .95, .14)
    f = smax(f, y - .497, .020)
    f = smax(f, .262 + .072 * smooth(.38, .62, x) - y, .016)
    return smax(f, 1.922 - z, .01)


def pedestal(P):
    """What carries the spoiler: grows out of the engine lid and widens upwards, hollow at its back."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    rear = pline([(.60, 1.790), (.74, 1.795), (.80, 1.815), (.84, 1.850), (.87, 1.905), (.90, 1.99)])(y) - .10 * x ** 4
    w = pline([(.60, .486), (.74, .492), (.80, .506), (.85, .530), (.90, .565)])(y) - .09 * smooth(1.70, 1.45, z)
    f = smax((x - w) * .9, (z - rear) * .85, .050)
    f = smax(f, 1.40 - z, .02)
    return smax(smax(f, y - .890, .01), .60 - y, .01)


def tray(P):
    """The rubber-edged top of the spoiler: rises towards its rear edge and falls away to rounded tips."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    w = spline([(1.40, .672), (1.65, .672), (1.81, .668), (1.95, .645), (2.06, .580), (2.14, .535)])(z)
    rear = 2.150 - .10 * x * x - .55 * np.maximum(x - .42, 0) ** 2
    lipy = spline([(1.40, .880), (1.60, .906), (1.80, .930), (2.0, .960), (2.14, .986)])(z)
    tip = np.maximum(x - .44, 0)
    top = lipy + .10 * tip ** 2
    dish = .013 * smooth(0, .050, np.minimum(w - .035 - x, (rear - .045 - z))) * smooth(1.54, 1.60, z)
    thick = lipy - spline([(1.40, .835), (1.60, .856), (1.85, .864), (2.02, .870), (2.10, .880), (2.15, .900)])(z)
    under = top - smax(thick - 1.2 * tip ** 2, .040 + 0 * x, .012)          # thinner at the tips, which curl up, but never so thin that the edge breaks up
    f = smax((x - w) * .9, (z - rear) * .95, .07)
    f = smax(f, y - top + dish, .022)
    f = smax(f, under - y, .026)
    return smax(f, 1.42 + 1.5 * np.maximum(x - .45, 0) - z, .03)       # the front edge runs back towards the tips


# ---------------------------------------------------------------- outlines
DLO = [rounded([(-.420, .820), (-.105, 1.150), (.02, 1.186), (.30, 1.182), (.650, 1.138), (.545, .826)], [.012, .05, .25, .5, .016, .016]),
       rounded([(.571, .827), (.674, 1.134), (.88, 1.072), (1.075, .990), (1.200, .918), (1.170, .858), (1.02, .838)], [.012, .012, .4, .3, .055, .055, .3])]
GLASS = [rounded([(-.262, .838), (-.262, .960), (-.082, 1.140), (.02, 1.168), (.30, 1.165), (.629, 1.123), (.533, .842)], [.010, .010, .04, .25, .5, .012, .012]),
         rounded([(.587, .844), (.684, 1.113), (.88, 1.052), (1.065, .974), (1.180, .912), (1.155, .871), (1.01, .853)], [.012, .012, .4, .3, .042, .042, .3])]
VENT = rounded([(-.392, .838), (-.278, .838), (-.278, .955)], [.012, .006, .006])
WS = rounded([(-.660, .838), (0, .862), (.660, .838), (.517, 1.188), (0, 1.228), (-.517, 1.188)], [.05, 5, .05, .07, 5, .07])
RS = rounded([(-.505, .950), (0, .944), (.505, .950), (.508, 1.070), (.480, 1.155), (0, 1.218), (-.480, 1.155), (-.508, 1.070)], [.05, 6, .05, .3, .07, 5, .07, .3])


def arch(P):
    return np.where(P[:, 2] < 0, _rf(P), _rr(P))


def mirror(P):
    """A flat, square housing on a foot in the corner of the door."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    # Not held at 1 where the housing ends: ahead of that the field would be nought all along the middle, and a loose lump grow there.
    front = np.maximum((-.375 - z) / .085, 0); k = np.minimum(front, 1) ** 2
    a = np.abs(np.stack([(x - .772) / (.090 - .012 * k), (y - .872) / (.056 - .010 * k)], 1))
    f = smax(((a ** 4.5).sum(1) + front ** 3.2) ** (1 / 4) * .056 - .056, z + .365, .010)
    # The foot ends inside the housing, well behind its front, or the two would meet there in a lump.
    arm = (np.hypot((x - .735 + .28 * (y - .80)) / (.030), (z + .406) / (.030)) - 1) * .028
    return smin(f, smax(arm, np.maximum(y - .845, .765 - y), .012), .018)


def _above(G, x, z):
    """Height of the surface G = 0 over (x, z)."""
    x = np.atleast_1d(np.asarray(x, float)); z = np.broadcast_to(z, x.shape)
    a, b = np.full(len(x), .3), np.full(len(x), 1.5)
    for y in np.linspace(1.5, .3, 61):          # from above down to the first point inside
        k = G(np.stack([x, np.full(len(x), y), z], 1)) > 0
        b = np.where(k & (b > y - 1e-9) & (np.abs(b - y) < .021), y, b)
    a = b - .02
    for _ in range(20):
        m = (a + b) / 2; out = G(np.stack([x, m, z], 1)) > 0
        a, b = np.where(out, a, m), np.where(out, m, b)
    return a


def _behind(G, x, y):
    """How far back the surface G = 0 lies at (x, y)."""
    return ahead(G, abs(x), y, 2.4, .4)


def _aside(G, y):
    """Half width of G = 0 at the heights y."""
    a, b = np.full(len(y), .3), np.full(len(y), 1.0)
    for _ in range(24):
        m = (a + b) / 2; out = G(np.stack([m, y], 1)) > 0
        a, b = np.where(out, a, m), np.where(out, m, b)
    return a


def horn(P):
    """A rubber block on the rear bumper."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    f = smax(np.abs(x - .420) - .073 - .05 * np.minimum(y - .44, 0) * 0, (z - 2.236 + .8 * np.maximum(.33 - y, 0) ** 1.5 + .35 * (x - .42) ** 2 * 4) * .96, .030)
    f = smax(f, y - .492 + .16 * (z - 2.12), .028)
    return smax(smax(f, .300 - y, .024), 2.05 - z, .01)


def build(d):
    """d: 0 near, 1 middle, 2 far. Returns {node: [pieces]} and the facts the game needs."""
    tol, lmin, cell = DETAIL[d]
    B = []
    add = B.extend
    fine = FINE[d]
    shell = lambda P: smin(body(P), house(P), .030)
    F = lambda P: smin(shell(P), pedestal(P), .020)
    s = Shell(F, (-1.0, .1, -2.1), (1.0, 1.45, 2.2), cell, tol, lmin, .14, shade=(.018, .04, None)[d])
    bf = smooth_sheet(bumper_f, d, .415, -1.68, 97, deep=.10, keep=(.460, .361), fan=True)
    br = smooth_sheet(bumper_r, d, .41, 2.00, 97, deep=.10, keep=(.478,), fan=True)
    s.drop(bumper_f); s.drop(bumper_r); bf.drop(body); br.drop(body)
    # Broad low down, where one looks in past it at the bellows; narrow above, where the tyre stands close behind.
    add(open_arches((s,), arch, d, lip=lambda P: .003 + .017 * smooth(.50, .42, P[:, 1])))
    # ---- windows
    up = lambda P, N: (np.abs(P[:, 0]) > .42) & (P[:, 1] > .80) & (np.abs(N[:, 0]) > .22)
    front = lambda P, N: (P[:, 2] < .1) & (N[:, 2] < -.25) & (P[:, 1] > .80)
    rear = lambda P, N: (P[:, 2] > .75) & (N[:, 1] > .20) & (P[:, 1] > .85) & (P[:, 2] < 1.52)
    for f in DLO:
        s.cut(seen(f, SIDE), 'dlo', up, 'body', min(fine, .04) if d < 2 else fine)
    panes = GLASS + ([VENT] if d < 2 else [])
    if d < 2:
        for g in panes:
            s.cut(seen(g, SIDE), 'pane', up, 'dlo', fine)
    else:
        s.name('pane', lambda P, N: P[:, 1] > 0, 'dlo')
    screens = [(seen(WS, FRONT, False), front), (seen(RS, FRONT, False), rear)]
    for f, w in screens:
        s.cut(f, 'seal', w, 'body', fine)
        if d < 2:
            s.cut(lambda P: f(P) + .015, 'pane', w, 'seal', fine)
    if d == 2:
        s.name('pane', lambda P, N: P[:, 1] > 0, 'seal')
    add([s.part('pane', 'glass', .004 if d < 2 else 0)])
    if d < 2:
        add([s.rim('pane', None, 'rubber', .042)]); add(s.raised('dlo', 'trim', .0025)); add(s.raised('seal', 'rubber', .003))
        rail = rounded([(-.455, .835), (-.128, 1.176), (.02, 1.216), (.30, 1.212), (.66, 1.166), (.90, 1.094), (1.10, 1.010), (1.250, .915)], [0, .06, .3, .8, .8, .6, .5, 0], closed=False)
        s.strip(rail, SIDE, .011, 'rail', up, 'body', (.03, .05)[d]); add(s.raised('rail', 'paint', .004))
    # ---- shut lines
    if d == 0:
        gap = lambda line, view, where, **k: add(s.gap(line, view, where, **k))
        curve = lambda p, n=26: np.stack([spline(np.stack([np.linspace(0, 1, len(p)), np.array(p)[:, k]], 1))(np.linspace(0, 1, n)) for k in (0, 1)], 1)
        door = lambda P, N: (np.abs(N[:, 0]) > .2) & (np.abs(P[:, 0]) > .5) & (P[:, 1] > .22)
        gap(np.concatenate([curve([(-.452, .826), (-.535, .812), (-.608, .765), (-.648, .68), (-.660, .55), (-.650, .42), (-.635, .292)]), [(-.4, .2915), (0, .2915), (.30, .2915)], curve([(.345, .300), (.400, .345), (.455, .420), (.515, .540), (.547, .655), (.562, .760), (.556, .822)])]), SIDE, door)
        top = lambda P, N: (N[:, 1] > .25) & (P[:, 1] > .48) & (P[:, 2] < -.5)
        gap(np.concatenate([curve([(-.603, -.712), (-.50, -.752), (-.36, -.786), (0, -.808), (.36, -.786), (.50, -.752), (.603, -.712)], 40), [(.398, -1.93)]]), TOP, top)
        lid = lambda P, N: (P[:, 2] > 1.4) & (P[:, 1] > .592) & (N[:, 1] > .1)
        gap(rounded([(0, 1.492), (.527, 1.482), (.522, 1.80), (.474, 2.10)], [0, .05, 1.0, 0], closed=False), TOP, lid)
        gap([(-.474, .5905), (.474, .5905)], FRONT, lambda P, N: (P[:, 2] > 1.9) & (P[:, 1] > .55), mirrored=False, width=.006)
        gap(curve([(1.485, .420), (1.60, .446), (1.70, .472), (1.80, .492)]), SIDE, lambda P, N: (np.abs(N[:, 0]) > .3) & (P[:, 2] > 1.2))
        gap(rounded([(-.945, .762), (-.768, .762), (-.768, .835), (-.945, .835)], .034), SIDE, lambda P, N: (P[:, 0] < -.5) & (P[:, 1] > .6), width=.0036)
    # ---- unpainted guards: in front of the rear wheels and along the sills, and the lip of the nose up to the front wheels
    side = lambda P, N: (np.abs(N[:, 0]) > .2) & (np.abs(P[:, 0]) > .6)
    guard = seen(rounded([(-.95, .248), (.95, .248), (.95, .575), (.742, .562), (.520, .296), (.470, .284), (-.95, .284)], [0, 0, 0, .020, .06, .05, 0]), SIDE)
    s.cut(guard, 'guard', side, 'body', (.025, .05, .08)[d]); add(s.raised('guard', 'trim', .005) if d < 2 else [s.part('guard', 'trim')])
    chin = lambda P: np.maximum(P[:, 1] - (.205 + .075 * smooth(.42, .62, np.abs(P[:, 0])) + .200 * smooth(.63, .705, np.abs(P[:, 0]))), P[:, 2] + 1.30)
    s.cut(chin, 'chin', None, 'body', (.025, .05, .1)[d]); 
    s.cut(lambda P: unit(gradient(F, P))[:, 1] + .80, 'chin_low', lambda P, N: P[:, 1] < .25, 'chin', .08)
    add([s.part('chin', 'trim'), s.part('chin_low', 'under')])
    # ---- headlamps in their painted rings
    a = rot('x', np.degrees(LEAN)); c0 = np.array(EYE)
    def disc_(P):
        q = (P * [1, 1, 1] - c0 * [0, 1, 1]); q[:, 0] = np.abs(P[:, 0]) - EYE[0]
        q = q @ a
        return np.hypot(q[:, 0], q[:, 1])
    nose = lambda P, N: (P[:, 2] < -1.62) & (P[:, 2] > -1.88) & (N[:, 2] < -.2) & (P[:, 1] > .5)
    r0 = .1010
    s.cut(lambda P: disc_(P) - r0, 'hl', nose, 'body', (.015, .03, .06)[d], count=2)
    axis = a @ np.array([0, 0, 1.])
    if d < 2:
        add([s.rim('hl', tuple(axis * .040), 'paint')]); s.part('hl', 'gap')
        for sg in (-1, 1):
            c = np.array([sg * EYE[0], EYE[1], EYE[2]]) + axis * .010
            add([q.turned(a, about=c) for q in round_lamp(c, .0925, .060, d, bulge=.016)])
        if d == 1:
            add([s.part('hl', 'gap', tuple(axis * .012))])
    else:
        s.cut(lambda P: disc_(P) - .080, 'bowls', nose, 'hl', .035, count=2)
        add([s.part('hl', 'trim'), s.part('bowls', 'lamp')])
    # ---- bonnet: air slots behind its raised middle
    zt = lambda x, y: ahead(body, x, y, 2.3, 1.5)
    yt = lambda G, x, z: _above(G, x, z)
    if d < 2:
        s.cut(seen(rounded([(-.252, -.796), (.252, -.796), (.244, -.742), (-.244, -.742)], .010), TOP, False), 'vent', lambda P, N: (N[:, 1] > .3) & (P[:, 1] > .7), 'body', (.02, .03)[d], count=1)
        add([s.part('vent', 'gap', (0, -.018, 0)), s.rim('vent', (0, -.018, 0), 'trim')])
        for z in (-.784, -.769, -.754):
            xs = np.linspace(-.244, .244, 7)
            B.append(bar([(-.0035, -.012), (.0035, -.012), (.0025, .001), (-.0025, .001)], np.stack([xs, yt(F, xs, z), xs * 0 + z], 1), 'trim', up=(0, 1, 0), caps=False))
    # ---- nose: rubber along the bumper, fog lamps in the apron
    s.cut(lambda P: np.maximum(P[:, 1] - .492, P[:, 2] + 1.66), 'lip', lambda P, N: P[:, 1] > .40, 'body', (.03, .06, .12)[d]); add([s.part('lip', 'trim')])
    zn = lambda x, y: ahead(body, x, y, -2.3, -1.5)
    apron = lambda P, N: (N[:, 2] < -.3) & (P[:, 1] < .36) & (P[:, 2] < -1.7)
    s.cut(seen(rounded([(.408, .246), (.545, .246), (.580, .333), (.408, .333)], .006), FRONT), 'fog_', apron, 'body', (.02, .04, .05)[d], count=2)
    if d < 2:
        add([s.part('fog_', 'trim', (0, 0, .034)), s.rim('fog_', (0, 0, .034), 'trim')])
        for sg in (-1, 1):
            z = float(zn(.485, .290))
            lay = lambda p: (p.V.__setitem__((slice(None), 2), p.V[:, 2] + z + .55 * (np.abs(p.V[:, 0]) - .485)), p)[1]
            B.append(lay(bowl(sg * .482, .290, .060, .032, .004, .020, 'fog', d, power=8)))
            B.append(B[-1].flipped().as_mat('trim').moved((0, 0, .001)))
            f = lay(flat(rounded([(sg * .421, .257), (sg * .543, .257), (sg * .543, .323), (sg * .421, .323)][::sg], .005, seg=2), lambda Q: np.stack([Q[:, 0], Q[:, 1], 0 * Q[:, 0] + .001], 1), 'lens', (0, 0, -1)))
            f.UV = f.V[:, :2].copy(); B.append(f)
    else:
        s.cut(seen(np.array([(.428, .262), (.540, .262), (.540, .318), (.428, .318)]), FRONT), 'fogs', apron, 'fog_', .04, count=2)
        add([s.part('fog_', 'trim'), s.part('fogs', 'fog')])
    zp = float(zn(0, .262))
    add(plate((0, .262, zp - .012), .520, .110, 'plate_f', False, 0, d < 1, d)); B.append(box((0, .262, zp + .002), (.50, .090, .020), 'trim'))
    # ---- front bumper: indicators in a rubber strip
    face = lambda P, N: (np.abs(N[:, 1]) < .75) & (P[:, 1] > .34)
    bf.cut(seen(rounded([(.535, .377), (.702, .379), (.702, .443), (.535, .441)], .006), FRONT), 'ind', lambda P, N: (N[:, 2] < -.2) & face(P, N), 'body', (.02, .04, .05)[d], count=2)
    for sg, mat in ((-1, 'amber_l'), (1, 'amber_r')):
        bf.name(mat, lambda P, N: P[:, 0] * sg > 0, 'ind'); add([chamber(bf.part(mat, mat, (-.004, 0, 0)[d]), .618, .410, .082, .031)])
    if d < 2:
        add([bf.rim(['amber_l', 'amber_r'], (0, 0, -.004), 'trim')])
    bf.cut(lambda P: np.maximum(np.maximum(np.abs(P[:, 1] - .410) - .035, P[:, 2] + 1.700), np.minimum(np.abs(P[:, 0]) - .528, .709 - np.abs(P[:, 0]))), 'strip', face, 'body', (.03, .035, .04)[d])
    add(bf.raised('strip', 'trim', .008) if d < 2 else [bf.part('strip', 'trim')])
    # ---- rear bumper: rubber strip between bellows and blocks, plate between the blocks
    br.cut(lambda P: np.maximum(np.maximum(np.abs(P[:, 1] - .412) - .040, 1.930 - P[:, 2]), .40 - np.abs(P[:, 0])), 'strip', face, 'body', (.03, .035, .04)[d], count=2)
    add(br.raised('strip', 'trim', .012) if d < 2 else [br.part('strip', 'trim')])
    zb = lambda x, y: ahead(bumper_r, x, y, 2.4, 1.6)
    if d == 0:
        br_low = lambda P, N: (np.abs(P[:, 0]) < .345) & (P[:, 2] > 1.95)
        add(br.gap([(-.34, .306), (.34, .306)], FRONT, br_low, mirrored=False, width=.006))
        for sg in (-1, 1):
            B.append(box((sg * .590, .412, float(zb(.590, .412)) + .011), (.056, .036, .010), 'reflex', .003, rot('y', sg * 5)))
    b = solid(horn, (.33, .27, 2.03), (.51, .52, 2.26), (.03, .045, .06)[d], 'trim', (.0008, .003, .008)[d], (.010, .025, .05)[d]); add([b, b.mirrored()])
    zq = float(zb(0, .395))
    add(plate((0, .395, zq + .012), .520, .110, 'plate_r', True, 0, True, d)); B.append(box((0, .395, zq), (.50, .09, .020), 'trim'))
    # ---- bellows
    for G, z0, z1 in ((bumper_f, -1.702, -1.565), (bumper_r, 1.812, 1.938)):
        n = 7 if d == 0 else 1
        h = (z1 - z0) / n
        ys = np.linspace(.332, .492, (9, 6, 4)[d]) if z0 < 0 else np.linspace(.330, .490, (9, 6, 4)[d])
        half = lambda S, z: _aside(lambda P: S(np.stack([P[:, 0], P[:, 1], P[:, 0] * 0 + z], 1)), ys)
        ends = (half(G, z0 - .004), half(body, z1)) if z0 < 0 else (half(body, z0), half(G, z1 + .006))
        for i in range(n):
            z = z0 + h * (i + .5)
            t = (i + .5) / n
            x = np.maximum(ends[0] * (1 - t) + ends[1] * t, half(body, z)) + (.004 if d == 0 else .008)
            sec = [(-h * .5, -.03), (h * .5, -.03), (h * .5, -.008), (h * .30, .002), (-h * .30, .002), (-h * .5, -.008)] if d == 0 else [(-h * .5, -.03), (h * .5, -.03), (h * .5, 0), (-h * .5, 0)]
            p = bar(sec, np.stack([x, ys, z + 0 * ys], 1), 'trim', up=(1, 0, 0), angle=30); add([p, p.mirrored()])
    # ---- rear lamps: a band from side to side
    back_ = lambda P, N: (P[:, 2] > 1.70) & (N[:, 2] > -.1) & (N[:, 1] < .8)
    s.cut(lambda P: np.maximum(np.abs(P[:, 1] - .540) - .0535, 1.810 - P[:, 2]), 'band', back_, 'body', (.025, .05, .06)[d])
    ax = lambda P: np.abs(P[:, 0])
    s.cut(lambda P: np.maximum(np.abs(P[:, 1] - .5405) - .0455, ax(P) - .470), 'panel', back_, 'band', (.03, .05, .06)[d], count=1)
    s.cut(lambda P: np.maximum(np.maximum(np.abs(P[:, 1] - .5405) - .0455, .482 - ax(P)), 1.820 - P[:, 2]), 'tl', back_, 'band', (.02, .04, .05)[d], count=2)
    s.cut(lambda P: .5655 - ax(P), 'rv', back_, 'tl', .03, count=2); s.cut(lambda P: .608 - ax(P), 'am', back_, 'rv', .03, count=2)
    s.name('al', lambda P, N: P[:, 0] < 0, 'am'); s.name('ar', lambda P, N: P[:, 0] > 0, 'am')
    for tag, mat, x, w in (('tl', 'tail', .524, .042), ('rv', 'reverse', .587, .021), ('al', 'amber_l', .672, .064), ('ar', 'amber_r', .672, .064)):
        add([chamber(s.part(tag, mat, (.003, 0, 0)[d]), x, .5405, w, .046, tag == 'rv')])
    add([shaded_by(s.part('panel', 'reflex', (.002, 0, 0)[d]), 2.6), s.part('band', 'trim')])
    if d == 0:
        add([s.rim(['tl', 'rv', 'al', 'ar', 'panel'], None, 'trim', .006)])
        for x in (-.396, .396):
            B.append(box((x, .5405, float(ahead(body, abs(x), .5405, 2.4, 1.6)) + .0025), (.0035, .090, .003), 'trim'))
    # ---- spoiler: black top with a grille over the engine
    tr = Shell(tray, (-.75, .75, 1.3), (.75, 1.1, 2.25), (.045, .06, .09)[d], (.0010, .003, .008)[d], (.012, .025, .06)[d], .10, shade=(.02, .05, None)[d],
               dense=((1, .84, 1.0, (.008, .012, .016)[d]), (0, .46, .70, (.018, .028, .045)[d])))          # it is thinner than a cell
    g = rounded([(-.405, 1.600), (.405, 1.600), (.470, 1.985), (-.470, 1.985)], .025)
    tr.cut(seen(g, TOP, False), 'grille', lambda P, N: N[:, 1] > .5, 'body', (.03, .05, .1)[d])
    if d < 2:
        add([tr.part('grille', 'gap', (0, -.016, 0)), tr.rim('grille', (0, -.016, 0), 'trim')])
        for z in np.linspace(1.618, 1.968, (16, 8)[d]):
            w = .405 + .065 * (z - 1.600) / .385 - .002
            xs = np.linspace(-w, w, (9, 3)[d]); q = (.0065, .011)[d]
            B.append(bar([(-q * .8, -.012), (q * .8, -.012), (q, .0005), (-q, .0005)], np.stack([xs, _above(tray, xs, z), xs * 0 + z], 1), 'trim', up=(0, 1, 0), caps=False))
    else:
        add([tr.part('grille', 'gap')])
    add([shaded_by(tr.part('body', 'trim'), 2.2)])          # rubber gone grey, or its shape is lost in black
    if d == 0:
        gap(rounded([(-.512, .7455), (.512, .7455)], 0, closed=False), FRONT, lambda P, N: (P[:, 2] > 1.70) & (np.abs(P[:, 0]) < .515), mirrored=False)
    add(tailpipe((-.642, .262, 2.090), .036, .26, d)); add(tailpipe((-.712, .262, 2.050), .036, .24, d))
    B.append(box((-.60, .262, 1.90), (.34, .12, .12), 'iron', .03 if d == 0 else 0))
    if d < 2:
        B.append(box((-.545, .268, 2.095), (.094, .078, .022), 'reflex', .012 if d == 0 else 0)); B.append(box((-.545, .272, 2.070), (.098, .084, .036), 'trim', .010 if d == 0 else 0))
    add(belly((s,), d, .30)); add([bf.part('body', 'paint'), br.part('body', 'paint')])
    # ---- parts bolted on
    lo, hi = (-.92, .74, -.50), (.92, .96, -.33)
    if d < 2:
        m = Shell(mirror, lo, hi, (.022, .03)[d], (.0007, .003)[d], (.008, .02)[d])
        m.drop(F)
        m.cut(lambda P: rbox(np.stack([np.abs(P[:, 0]), P[:, 1], P[:, 2]], 1), (.772, .872, -.365), (.079, .045, .05), .012), 'glass', lambda P, N: N[:, 2] > .5, fine=.02)
        add([m.part('body', 'paint'), m.part('glass', 'mirror', .005), m.rim('glass', (0, 0, -.005), 'trim')])
    else:
        add([solid(mirror, lo, hi, .05, 'paint', .006, .05)])
    wide_ = lambda z, y: float(side_w(np.array([z]), np.array([y]))[0])
    if d < 2:
        for sg in (-1, 1):
            x = wide_(.42, .722)
            B.append(bar([(-.010, -.006), (.010, -.006), (.008, .007), (-.008, .007)], [(sg * (x - .001), .722, .352), (sg * (x + .016), .722, .366), (sg * (x + .019), .722, .415), (sg * (x + .018), .722, .460)], 'trim', up=(sg, 0, 0)))
            B.append(lathe([(.014, -.01), (.014, .018), (.011, .021), (0, .021)], (14, 8)[d], 'trim', 40).turned(rot('y', 0 if sg > 0 else 180)).moved((sg * x, .722, .470)))
    if d == 0:
        for sg in (-1, 1):
            x = wide_(-.784, .668) + .001
            B.append(box((sg * x, .668, -.784), (.012, .036, .056), 'trim', .004)); B.append(box((sg * (x + .004), .668, -.784), (.014, .028, .046), 'amber_l' if sg < 0 else 'amber_r', .004))
        ws = lambda x, y: (x, y, -.560 + (y - .83) * .97 + .18 * x * x - .002)
        lift = (0, .72, -.70)
        add(wiper(ws(.17, .905), ws(-.36, .885), (.205, .850, -.590), lift, d)); add(wiper(ws(-.22, .892), ws(-.625, .875), (-.170, .850, -.590), lift, d))
        r = lambda x, y: (x, y, float(_behind(shell, x, y)) + .003)
        add(wiper(r(-.440, 1.130), r(-.400, .985), (-.130, .925, float(_behind(shell, -.130, .925)) + .003), (0, .87, .50), d))
        for x in (-.565, .565):
            B.append(lathe([(.012, 0), (.009, .006), (0, .008)], 10, 'trim', 40).turned(rot('z', 90)).moved((x, .474, -1.955)))
    # ---- wheel wells, underside, inside
    solidF = lambda P: np.minimum(body(P), np.minimum(bumper_f(P), bumper_r(P)))
    for zc, r in ((-WB - .010, .352), (WB, .372)):
        inner = both(well(r, ARCH_Y, zc, .46, solidF, d, .172))
        add(inner); add([w.flipped() for w in inner] if d < 2 else [])
    add(underbody(d, -1.75, 1.70, .165, -.40, 1.75, (-WB, WB)))
    if d < 2:
        holes = [(seen(g, SIDE), up) for g in panes] + [((lambda P, f=f: f(P) + .015), w) for f, w in screens]
        add(lining(F, holes, arch, d, lambda c: (c[:, 1] > .28) & (c[:, 2] > -.42) & (c[:, 2] < 1.47) & ~((c[:, 1] < .82) & (c[:, 2] > 1.05)) & ~((c[:, 1] < .82) & (np.abs(c[:, 0]) < .60)) & ~((c[:, 1] < .84) & (c[:, 2] < -.30))))
        add(cabin(F, .24, -.42, 1.10, .80, .68, d))
        add(cowl(lambda x, y: -.560 + (y - .83) * .97 + .18 * x * x, .842, -.14, .64, d))
        add(dashboard(.850, -.17, 1.26, -.34, d, .30))
        for x in (-.34, .34):
            add(seat(x, .42, .50, d, 'leather', lean=20, high=.58))
        add(bench(.50, .98, 1.06, d, 'leather', high=.34, lean=16))
        add(shelf(shell, .925, 1.02, .56, d))
        wall = [(-.72, .45), (.72, .45), (.72, .79), (.668, .835), (.622, .924), (-.622, .924), (-.668, .835), (-.72, .79)]       # behind the rear seats
        B.append(flat(np.array(wall), lambda Q: np.stack([Q[:, 0], Q[:, 1], np.full(len(Q), 1.05)], 1), 'dash', (0, 0, -1))); B.append(B[-1].flipped().moved((0, 0, .003)))
        add(steering_wheel((-.34, .815, .00), .185, 22, d))
        if d == 0:
            B.append(box((0, 1.165, .02), (.22, .055, .02), 'trim', .008))
    else:
        B.append(box((0, .57, .35), (1.24, .46, 1.4), 'gap'))
    N = {'body': [p for p in B if p is not None and len(p.T)], 'wheel_f': petal_wheel(TYRE, .195, .2032, .092, d, .147, .040, grey=16), 'wheel_r': petal_wheel(TYRE, .230, .2032, .104, d, .138, .078, grey=16)}
    if d < 2:
        N['wheel_f'] += disc(.140, -.050, d, hat=.07); N['wheel_r'] += disc(.140, -.066, d, hat=.07)
    if d == 0:
        N['hub_f'] = [caliper(.140, -.050, 0)]; N['hub_r'] = [caliper(.140, -.066, 0)]
    return N, {
        'real': [4.291, 1.775, 1.310, 2.272], 'half_width': .8875, 'half_width_mirrors': .890, 'height': 1.310, 'fog_colour': '#fff1cf',
        'wheels': {'radius': TYRE, 'half_track_f': .716, 'half_track_r': .7505, 'front_z': -WB, 'rear_z': WB},
        'headlights': [EYE[0], EYE[1], -1.75], 'plate_front': [0, .262, round(zp - .0145, 4), 0], 'plate_rear': [0, .395, round(zq + .0145, 4), 0], 'plate_size': [.52, .11],
        'exhausts': [[-.642, .262, 2.09], [-.712, .262, 2.05]], 'nose': -2.045, 'tail': 2.236,
    }
