"""Corsaire Mistral T: a small upright two-door hatchback of the late eighties with a turbocharger: broad plastic arches, skirts,
a deep front bumper with fog lamps in it, tall lamps beside the tailgate."""
import numpy as np
from shape import *
from mesh import *
from parts import *
from coach import *

NAME = 'corsaire_mistral'
WB = 1.2035
TYRE = .272
ARCH_Y = .272
HALF_F, TOP_F = .322, .586          # wheel openings: half their width, height of the top
HALF_R, TOP_R = .328, .574

# ---------------------------------------------------------------- lines of the body, front to back
low = spline([(-1.8, .690), (-1.65, .728), (-1.5, .748), (-1.2, .763), (-.8, .771), (0, .776), (.8, .774), (1.2, .767), (1.5, .756), (1.75, .738)])
groove = spline([(-1.0, .524), (-.72, .535), (.49, .570), (1.0, .583)])
belt_y = spline([(-1.72, .665), (-1.64, .698), (-1.5, .738), (-1.3, .780), (-1.0, .822), (-.72, .845), (-.3, .853), (.45, .860), (1.2, .876), (1.6, .90)])
top_y = spline([(-1.76, .660), (-1.68, .722), (-1.54, .784), (-1.37, .838), (-1.07, .888), (-.83, .918), (-.4, .930), (1.6, .940)])
tail_z = spline([(.55, 1.748), (.62, 1.737), (.68, 1.712), (.80, 1.638), (.90, 1.562), (1.0, 1.478), (1.15, 1.335), (1.312, 1.150), (1.40, 1.045)])
_rf, _rr = low_arch(HALF_F, TOP_F, ARCH_Y, -WB, square=2.5), low_arch(HALF_R, TOP_R, ARCH_Y, WB, square=2.5)


def side_w(z, y):
    u, v = smax(y - .55, 0 * y, .06), np.maximum(.55 - y, 0)
    x = low(z) - .035 * u - .10 * u * u - .10 * v * v
    return x - .06 * smooth(.50, .42, y) * smooth(1.52, 1.60, np.abs(z))


def band(P):
    """How far a place on the side is outside the plastic round the wheels. Behind the rear wheel its upper edge runs level to the tail."""
    x = P * [0, 1, 1] + [1, 0, 0]
    r = np.where(P[:, 2] < 0, _rf(x), np.where(P[:, 2] < WB, _rr(x), (P[:, 1] - TOP_R) * 1.05 - .010 * smooth(WB, WB + .3, P[:, 2])))
    return r - .092 - .012 * smooth(.45, .30, P[:, 1])


def swell(P):
    """That plastic stands proud, with a slanting edge."""
    return .027 * smooth(.010, -.024, band(P))


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    by, ty = belt_y(z), top_y(z)
    bx = side_w(z, by)
    top = ty - (ty - by) * (x / bx) ** 2.8
    w = side_w(z, y) + swell(P)
    # The skirt: a ledge below the doors, then nearly upright, tucked in underneath.
    ledge = smin(.797 - .9 * np.maximum(.215 - y, 0) ** 1.2, .775 + (.292 - y) * .75, .008)
    w = smax(w, np.where(np.abs(z) < 1.05, ledge, -1), .006)
    f = smax((x - w) * .97, (y - top) * .96, .045)
    nose = -1.750 + .35 * (y - .564) + .10 * x * x + .10 * x ** 6 + .22 * smooth(.505, .41, y)
    f = smax(f, (nose - z) * .94, .040)
    tail = tail_z(y) - .05 * x * x - .90 * x ** 6 - .22 * smooth(.600, .52, y)
    f = smax(f, (z - tail) * .80, .034)
    return smax(f, .184 + .10 * np.maximum(smooth(-1.36, -1.52, z), smooth(1.00, 1.28, z)) - y, .015)


def house(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    h = y - .86
    w = .753 - .36 * smax(-h, 0 * h, .03) - .30 * h - .17 * h * h - spline([(-.9, .030), (-.6, .012), (-.2, .001), (.3, 0), (.9, 0), (1.3, .010), (1.6, .024)])(z)
    side = (x - w) * .95
    roof = 1.366 - .024 * (np.maximum(.2 - z, 0) / .55) ** 2 - .018 * (np.maximum(z - .5, 0) / .6) ** 2 - .05 * x * x - .22 * x ** 4
    f = smax(side, y - roof, .045)
    ws = -.800 + (y - .85) * .97 + .20 * x * x
    f = smax(f, (ws - z) * .72, .045)
    tail = tail_z(y) - .05 * x * x - .90 * x ** 6
    f = smax(f, (z - tail) * .72, .034)
    return smax(f, .70 - y, .02)          # below the windows it runs smoothly into the side


def bumper_f(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    bow = (y - .43) ** 2
    lip = smooth(.250, .192, y)
    w = spline([(-1.8, .752), (-1.6, .785), (-1.45, .796), (-1.25, .797)])(z) - .9 * np.where(y < .43, bow, .25 * bow)
    n = -1.795 + .13 * x * x + .10 * x ** 6 + 1.4 * bow - .060 * lip * smooth(.72, .58, x)
    f = smax(x - w, (n - z) * .97, .13)
    f = smax(f, y - .514 - .012 * smooth(.3, .75, x), .018)
    f = smax(f, .160 - y, .010)
    return smax(f, z + 1.25, .01)


def bumper_r(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    v = np.maximum(.555 - y, 0)
    w = spline([(1.20, .796), (1.4, .794), (1.6, .776), (1.8, .734)])(z) - .70 * v * v - .10 * np.maximum(y - .555, 0) ** 2
    n = 1.795 - .075 * x * x - .15 * x ** 6 - .100 * smooth(.590, .300, y) - .3 * (y - .56) ** 2
    f = smax(x - w, (z - n) * .90, .105)
    f = smax(f, y - .612 + .010 * smooth(1.5, 1.3, z), .018)
    f = smax(f, .262 + .018 * smooth(.50, .68, x) - y, .010)
    return smax(f, 1.25 - z, .01)


# ---------------------------------------------------------------- outlines
DLO = [rounded([(-.655, .866), (-.215, 1.262), (.392, 1.280), (.318, .868)], [.012, .05, .014, .014]),
       rounded([(.474, .872), (.486, 1.284), (.985, 1.284), (1.290, .905), (1.262, .872)], [.010, .010, .050, .035, .035])]
GLASS = [rounded([(-.500, .884), (-.500, .990), (-.205, 1.244), (.371, 1.262), (.305, .885)], [.012, .02, .04, .012, .012]),
         rounded([(.492, .892), (.503, 1.265), (.976, 1.265), (1.263, .908), (1.250, .892)], [.012, .012, .040, .025, .02])]
WS = rounded([(-.686, .882), (0, .910), (.686, .882), (.578, 1.276), (0, 1.318), (-.578, 1.276)], [.06, 4, .06, .05, 4, .05])
RS = rounded([(-.532, .897), (0, .890), (.532, .897), (.468, 1.276), (0, 1.300), (-.468, 1.276)], [.05, 4, .05, .05, 4, .05])
LAMP = rounded([(.398, .562), (.679, .562), (.655, .700), (.413, .700)], [.008, .010, .020, .024])
IND = rounded([(.537, .521), (.90, .527), (.90, .564), (.537, .556)], .006)


def arch(P):
    return np.where(P[:, 2] < 0, _rf(P), _rr(P))


def mirror(P):
    """A boxy housing on a foot in the corner of the door."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    front = np.clip((-.520 - z) / .095, 0, 1)
    a = np.abs(np.stack([(x - .862) / (.090 - .014 * front ** 2), (y - .902 - .10 * (x - .862)) / (.056 - .012 * front ** 2)], 1))
    f = smax(((a ** 3.6).sum(1) + front ** 2.9) ** (1 / 3.5) * .056 - .056, z + .505, .010)
    s = 1 - .60 * smooth(.735, .84, x)
    arm = (np.hypot((y - .885 - .010 * (1 - s)) / (.030 * s), (z + .560 - .015 * (1 - s)) / (.044 * s)) - 1) * .030 * s
    return smin(f, smax(arm, np.maximum(x - .85, .64 - x), .012), .030)


def screen_frame(d):
    """The plastic frame round the top of the rear window: across under the roof and a little way down each side."""
    at = lambda x, y: (x, y, float(tail_z(y)) - .05 * x * x - .90 * x ** 6 + .012)
    half = [at(.060, 1.324), at(.25, 1.322), at(.40, 1.316), at(.470, 1.308), at(.508, 1.288), at(.522, 1.255), at(.538, 1.20), at(.548, 1.155)]
    if d == 1:
        half = [half[i] for i in (0, 2, 3, 5, 7)]
    if d == 2:
        half = [half[i] for i in (0, 3, 7)]
    path = np.array([(-x, y, z) for x, y, z in half[::-1]] + half)
    out = np.stack([path[:, 0] * .5, 0 * path[:, 0] + .72, 0 * path[:, 0] + .70], 1).mean(0)
    s = np.ones(len(path)); s[[0, -1]] = .35
    return [bar([(-.017, -.020), (.017, -.020), (.017, .008), (.011, .015), (-.011, .015), (-.017, .008)], path, 'paint', up=out, angle=35, scale=s)]


def build(d):
    """d: 0 near, 1 middle, 2 far. Returns {node: [pieces]} and the facts the game needs."""
    tol, lmin, cell = DETAIL[d]
    B = []
    add = B.extend
    fine = FINE[d]
    F = lambda P: smin(body(P), house(P), .014)
    sill = lambda P, N: (np.abs(P[:, 0]) > .6) & (np.abs(P[:, 2]) < .95) & (P[:, 1] < .33)
    edge = lambda P, N: (np.abs(P[:, 0]) > .7) & (P[:, 1] > .25)
    guides = [*[(lambda P, e=e: P[:, 1] - e, sill) for e in (.292, .263)], *[(lambda P, e=e: band(P) - e, edge, .022) for e in (-.024, -.0155, -.007, .0015, .010)]]
    s = Shell(F, (-.95, .1, -1.95), (.95, 1.5, 1.95), cell, tol, lmin, .14, guides=guides if d < 2 else (), shade=(.018, .04, None)[d])
    bf = smooth_sheet(bumper_f, d, .43, -1.35, 97, deep=.13, keep=(.250, .221, .192), fan=True)
    br = smooth_sheet(bumper_r, d, .41, 1.35, 97, deep=.15, fan=True)
    s.drop(bumper_f); s.drop(bumper_r); bf.drop(body); br.drop(body)
    add(open_arches((s, bf, br), arch, d))
    # ---- windows
    up = lambda P, N: (np.abs(P[:, 0]) > .42) & (P[:, 1] > .84) & (np.abs(N[:, 0]) > .22)
    front = lambda P, N: (P[:, 2] < .0) & (N[:, 2] < -.25) & (P[:, 1] > .84)
    rear = lambda P, N: (P[:, 2] > .95) & (N[:, 2] > .20) & (P[:, 1] > .84)
    for f in DLO:
        s.cut(seen(f, SIDE), 'dlo', up, 'body', min(fine, .04) if d < 2 else fine)
    if d < 2:
        for g in GLASS:
            s.cut(seen(g, SIDE), 'pane', up, 'dlo', fine)
    else:
        s.name('pane', lambda P, N: P[:, 1] > 0, 'dlo')
    screens = [(seen(WS, FRONT, False), front), (seen(RS, FRONT, False), rear)]
    for f, w in screens:
        s.cut(f, 'seal', w, 'body', fine)
        if d < 2:
            s.cut(lambda P: f(P) + .017, 'pane', w, 'seal', fine)
    if d == 2:
        s.name('pane', lambda P, N: P[:, 1] > 0, 'seal')
    add([s.part('pane', 'glass', .005 if d < 2 else 0)])
    if d < 2:
        add([s.rim('pane', None, 'rubber', .042)]); add(s.raised('dlo', 'trim', .0025)); add(s.raised('seal', 'rubber', .002))
    # ---- the black rain gutter from the foot of the pillar along the roof
    if d < 2:
        rail = rounded([(-.705, .868), (-.232, 1.294), (.45, 1.309), (1.085, 1.304)], [0, .06, 2, 0], closed=False)
        high = lambda P, N: (np.abs(P[:, 0]) > .45) & (P[:, 1] > .84) & (np.abs(N[:, 0]) > .2)
        s.strip(rail, SIDE, .007, 'rail', high, 'body', (.03, .05)[d]); add(s.raised('rail', 'trim', .005))
    # ---- shut lines
    if d == 0:
        gap = lambda line, view, where, **k: add(s.gap(line, view, where, **k))
        door = lambda P, N: (np.abs(N[:, 0]) > .3) & (np.abs(P[:, 0]) > .5) & (P[:, 1] > .22)
        curve = lambda p, n=26: np.stack([spline(np.stack([np.linspace(0, 1, len(p)), np.array(p)[:, k]], 1))(np.linspace(0, 1, n)) for k in (0, 1)], 1)
        gap(curve([(-.712, .855), (-.744, .775), (-.762, .67), (-.768, .53), (-.760, .40), (-.738, .294)]), SIDE, door)
        gap([(.4595, 1.300), (.452, .860), (.461, .294)], SIDE, door)
        gap([(-.80, .2935), (.80, .2935)], SIDE, door)
        top = lambda P, N: (N[:, 1] > .3) & (P[:, 1] > .62)
        gap(rounded([(.690, -.735), (.694, -.95), (.680, -1.35), (.657, -1.56), (.645, -1.628)], [0, .6, .8, .3, 0], closed=False), TOP, top)
        lid = lambda P, N: (P[:, 2] > 1.0) & (P[:, 1] < 1.31) & (P[:, 1] > .60) & (N[:, 2] > .3)
        gap(rounded([(.556, 1.150), (.588, .985), (.617, .690), (.622, .605)], [0, 1.5, .3, 0], closed=False), FRONT, lid)
        gap([(-.612, .686), (.612, .686)], FRONT, lid, mirrored=False)
        a = np.linspace(0, 2 * np.pi, 33)
        gap(np.stack([1.395 + .066 * np.cos(a), .757 + .066 * np.sin(a)], 1), SIDE, lambda P, N: (P[:, 0] > .5) & (N[:, 0] > .3), width=.0032)
        # The fine groove pressed into the doors.
        zs = np.linspace(-.752, .885, 40)
        s.strip(np.stack([zs, groove(zs)], 1), SIDE, .0032, 'groove', door, 'body', .02); add(s.raised('groove', 'paint', -.0025))
    # ---- the hollow behind the door that serves as its handle
    if d < 2:
        s.cut(seen(rounded([(.4665, .625), (.500, .635), (.504, .728), (.4665, .735)], [.004, .012, .012, .004]), SIDE), 'grip', lambda P, N: np.abs(N[:, 0]) > .5, 'body', (.02, .04)[d], count=2)
        inward = lambda P, N: np.stack([-.022 * np.sign(P[:, 0]), 0 * P[:, 0], 0 * P[:, 0]], 1)
        p = s.part('grip', 'trim'); p.V[:, 0] -= .022 * np.sign(p.V[:, 0]); add([p, s.rim('grip', inward, 'paint')])
    # ---- nose: rectangular lamps, long indicators under their outer halves, a painted grille with dark slots
    nose = lambda P, N: (P[:, 2] < -1.55) & (P[:, 1] > .49) & (N[:, 1] < .9)
    zn = lambda x, y: ahead(body, x, y, -2.1, -1.3)
    ind = seen(IND, FRONT)
    s.cut(lambda P: np.maximum(ind(P), P[:, 2] + 1.622), 'ind', nose, 'body', (.02, .03, .06)[d], count=2)
    for sg, mat in ((-1, 'amber_l'), (1, 'amber_r')):
        s.name(mat, lambda P, N: P[:, 0] * sg > 0, 'ind'); add([chamber(s.part(mat, mat, (.002, 0, 0)[d]), .650, .538, .112, .022)])
    lamp_ = seen(LAMP, FRONT)
    s.cut(lamp_, 'hl', nose, 'body', (.02, .05, .06)[d], count=2)
    if d < 2:
        add([s.rim(['amber_l', 'amber_r'], (0, 0, .010), 'trim')])
        f = s.part('hl', 'lens', .002); f.UV = f.V[:, :2].copy(); B.append(f)
        add([s.rim('hl', (0, 0, .070), 'trim'), s.part('hl', 'alloy_dark', (0, 0, .068))])
        for sg in (-1, 1):
            w = bowl(sg * .536, .631, .124, .062, float(zn(.536, .631)) + .018, .042, 'lamp', d, power=6)
            w.V[:, 2] += (np.abs(w.V[:, 0]) - .536) * .14 + (w.V[:, 1] - .631) * .35
            B.append(w)
            if d == 0:
                B.append(lathe([(.014, -.036), (.014, -.010), (.010, -.004), (0, -.003)], 12, 'chrome', 40).turned(rot('y', 90)).moved((sg * .536, .631, float(zn(.536, .631)) + .018)))
    else:
        # A dark border, or a pale car seems to have no lamps in the sun.
        s.cut(lambda P: lamp_(P) + .022, 'bowls', nose, 'hl', .035, count=2)
        add([s.part('hl', 'trim'), s.part('bowls', 'lamp')])
    slots = [[(-.388, .634), (.388, .634), (.392, .658), (-.392, .658)], [(-.376, .596), (.376, .596), (.380, .621), (-.380, .621)], [(-.512, .538), (.512, .538), (.516, .557), (-.516, .557)]]
    for q in slots:
        if d < 2:
            s.cut(seen(rounded(q, .008, seg=3), FRONT, False), 'slot', nose, 'body', .02)
        else:                                 # too narrow to cut into the coarse body: dark bands laid on it
            xs = np.linspace(q[0][0], q[1][0], 7); y = (q[0][1] + q[2][1]) / 2; h = (q[2][1] - q[0][1]) / 2
            B.append(bar([(-h, -.01), (h, -.01), (h, .004), (-h, .004)], np.stack([xs, xs * 0 + y, zn(np.abs(xs), xs * 0 + y)], 1), 'gap', up=(0, 0, -1), angle=30))
    if d < 2:
        add([s.part('slot', 'gap', (0, 0, .040)), s.rim('slot', (0, 0, .040), 'trim')])
    if d == 0:
        for y in (.646, .6085):
            for x in (-.19, 0, .19):
                B.append(box((x, y, float(zn(abs(x), y)) + .022), (.006, .030, .014), 'grille'))
        gap([(-.402, .678), (.402, .678)], FRONT, nose, mirrored=False)
    # ---- front bumper: dark strip, a long mouth with a fog lamp at each end
    face = lambda P, N: (N[:, 2] < -.2) & (P[:, 2] < -1.5)
    round_ = lambda P, N: np.abs(N[:, 1]) < .7
    bf.cut(lambda P: np.maximum(np.abs(P[:, 1] - .400 - .012 * smooth(.3, .75, np.abs(P[:, 0]))) - .024, P[:, 2] + 1.515), 'strip', round_, 'body', (.03, .04, .04)[d])
    add(bf.raised('strip', 'trim', .003) if d < 2 else [bf.part('strip', 'trim')])
    zb = lambda x, y: ahead(bumper_f, x, y, -2.1, -1.3)
    bf.cut(seen(rounded([(-.624, .256), (.624, .256), (.621, .324), (-.621, .324)], .010), FRONT, False), 'hole', face, 'body', (.03, .06, .1)[d], count=1)
    if d < 2:
        add([bf.part('hole', 'gap', (0, 0, .060)), bf.rim('hole', (0, 0, .060), 'trim')])
        for y in (.268, .288, .308):
            xs = np.linspace(-.460, .460, (13, 7)[d])
            B.append(bar([(-.016, -.0040), (.016, -.0065), (.016, .0065), (-.016, .0045)], np.stack([xs, xs * 0 + y, zb(np.abs(xs), xs * 0 + .29) + .019], 1), 'paint', angle=30))
        for sg in (-1, 1):
            z = float(zb(.548, .289))
            def lay(p):
                p.V[:, 2] += z + .014 + .19 * (np.abs(p.V[:, 0]) - .548); return p
            B.append(lay(box((sg * .548, .289, .034), (.160, .070, .046), 'trim', .005)))
            B.append(lay(bowl(sg * .548, .289, .066, .029, .000, .010, 'fog', d, power=8)))
            f = lay(flat(rounded([(sg * .482, .260), (sg * .614, .260), (sg * .614, .318), (sg * .482, .318)][::sg], .005, seg=2), lambda Q: np.stack([Q[:, 0], Q[:, 1], 0 * Q[:, 0] - .002], 1), 'lens', (0, 0, -1)))
            f.UV = f.V[:, :2].copy(); B.append(f)
    else:
        add([bf.part('hole', 'gap')])
        for sg in (-1, 1):
            B.append(box((sg * .548, .289, float(zb(.548, .289)) + .004), (.134, .060, .01), 'fog'))
    B.append(box((0, .388, -1.796), (.535, .120, .024), 'trim', .004 if d == 0 else 0))
    add(plate((0, .388, -1.8110), .520, .110, 'plate_f', False, 0, d < 1, d))
    # ---- tall tail lamps, red round the corner; the plate in a hollow of the tailgate
    back = lambda P, N: (P[:, 2] > 1.25) & ((N[:, 2] > .2) | (np.abs(P[:, 0]) > .55)) & (N[:, 1] < .85)
    edge_in = lambda y: .621 - .100 * (y - .683)
    lamp_r = lambda P: np.maximum(np.maximum(edge_in(P[:, 1]) - np.abs(P[:, 0]), np.abs(P[:, 1] - .8275) - .1445), 1.548 - .620 * (P[:, 1] - .683) - P[:, 2])
    s.cut(lamp_r, 'tl', back, 'body', (.025, .05, .06)[d], count=2)
    s.cut(lambda P: P[:, 1] - .765, 'tl1', back, 'tl', .05); s.cut(lambda P: .830 - P[:, 1], 'tl3', back, 'tl', .05); s.cut(lambda P: .888 - P[:, 1], 'tl4', back, 'tl3', .05)
    outer = lambda P: np.abs(P[:, 0]) - (.706 - .150 * (P[:, 1] - .683))
    s.cut(outer, 'rev', back, 'tl1', .05, count=2); s.cut(outer, 'amb', back, 'tl3', .05, count=2)
    s.name('al', lambda P, N: P[:, 0] < 0, 'amb'); s.name('ar', lambda P, N: P[:, 0] > 0, 'amb')
    lamps = (('tl', 'tail', .665, .7975, .070, .032), (['tl4', 'tl3'], 'tail', .645, .929, .060, .042), ('tl1', 'tail', .725, .724, .030, .040), ('rev', 'reverse', .660, .724, .042, .040), ('al', 'amber_l', .645, .859, .040, .028), ('ar', 'amber_r', .645, .859, .040, .028))
    for tag, mat, x, y, w, h in lamps:
        add([chamber(s.part(tag, mat, (.003, 0, 0)[d]), x, y, w, h, tag == 'rev')])
    if d == 0:
        add([s.rim(['tl', 'tl1', 'tl3', 'tl4', 'rev', 'al', 'ar'], None, 'trim', .006)])
    zt = lambda x, y: ahead(body, x, y, 2.0, 1.2)
    s.cut(seen(rounded([(-.300, .700), (.300, .700), (.280, .852), (-.280, .852)], .018), FRONT, False), 'rec', back, 'body', .05)
    lean = 34
    p0 = float(zt(0, .776))
    if d < 2:
        # The hollow gets deeper towards its foot, where a shelf closes it.
        deep = lambda y: .040 * smooth(.860, .690, y) + .006
        p = s.part('rec', 'paint'); p.V[:, 2] -= deep(p.V[:, 1]); add([shaded(p.V, p.T, 'paint', 40), s.rim('rec', lambda P, N: np.stack([0 * P[:, 0], 0 * P[:, 0], -deep(P[:, 1])], 1), 'paint')])
        c = (0, .776, p0 - .012)
        lean = 22
    else:
        add([s.part('rec', 'paint')]); c = (0, .776, p0 + .006)
    add(plate(c, .520, .112, 'plate_r', True, lean, True, d))
    # ---- rear bumper: strip, ribbed panel, one big pipe
    br.cut(lambda P: np.maximum(np.abs(P[:, 1] - .572) - .018, 1.328 + 16 * (P[:, 1] - .572) ** 2 - P[:, 2]), 'strip', round_, 'body', (.03, .035, .035)[d])
    add(br.raised('strip', 'trim', .003) if d < 2 else [br.part('strip', 'trim')])
    zr = lambda x, y: ahead(bumper_r, x, y, 2.0, 1.4)
    on_back = lambda P, N: (P[:, 2] > 1.5) & (N[:, 2] > .2)
    br.cut(seen(rounded([(-.480, .20), (-.315, .20), (-.330, .310), (-.465, .310)], [0, 0, .045, .045]), FRONT, False), 'notch', on_back, 'body', (.03, .06, .1)[d])
    add([br.part('notch', 'gap', (0, 0, -.10)), br.rim('notch', (0, 0, -.10), 'paint')])
    if d < 2:
        br.cut(seen(rounded([(-.572, .322), (.572, .322), (.572, .398), (-.572, .398)], .008), FRONT, False), 'ribs', on_back, 'body', (.03, .06)[d], count=1)
        add([br.part('ribs', 'paint', (0, 0, -.010)), br.rim('ribs', (0, 0, -.010), 'paint')])
        for y in (.337, .3535, .370, .3865):
            xs = np.linspace(-.569, .569, (15, 7)[d])
            B.append(bar([(-.0035, -.006), (.0035, -.006), (.0030, .004), (-.0030, .004)], np.stack([xs, xs * 0 + y, zr(np.abs(xs), xs * 0 + y) - .005], 1), 'paint', up=(0, 0, 1), angle=30, caps=False))
    add(tailpipe((-.397, .272, 1.700), .036, .30, d))
    add(belly((s, bf, br), d, .275))
    # ---- parts bolted on
    add(screen_frame(d))
    lo, hi = (-1.0, .80, -.66), (1.0, 1.00, -.44)
    if d < 2:
        m = Shell(mirror, lo, hi, (.022, .03)[d], (.0007, .003)[d], (.008, .02)[d])
        m.cut(lambda P: rbox(np.stack([np.abs(P[:, 0]), P[:, 1] - .10 * (np.abs(P[:, 0]) - .862), P[:, 2]], 1), (.862, .902, -.505), (.078, .044, .05), .016), 'glass', lambda P, N: N[:, 2] > .5, fine=.02)
        m.cut(lambda P: np.abs(P[:, 0]) - .768, 'foot', None, 'body', .03)
        add([m.part('body', 'paint'), m.part('foot', 'trim'), m.part('glass', 'mirror', .005), m.rim('glass', (0, 0, -.005), 'trim')])
    else:
        add([solid(mirror, lo, hi, .05, 'paint', .006, .05)])
    wide = lambda z, y: float(side_w(np.array([z]), np.array([y]))[0])
    if d == 0:
        lock = lathe([(.012, 0), (.011, .003), (0, .0035)], 14, 'steel', 40).moved((wide(.365, .742) - .0008, .742, .365))
        add([lock, lock.mirrored()])
        for sg in (-1, 1):
            x = wide(-.822, .613)
            B.append(box((sg * (x + .001), .613, -.822), (.012, .034, .062), 'trim', .004)); B.append(box((sg * (x + .004), .613, -.822), (.014, .026, .052), 'amber_l' if sg < 0 else 'amber_r', .004))
        g = lambda x, y: (x, y, -.800 + (y - .85) * .97 + .20 * x * x - .002)
        lift = (0, .70, -.72)
        add(wiper(g(-.56, .912), g(-.06, .945), (-.02, .895, -.790), lift, d)); add(wiper(g(.04, .940), g(.55, .915), (.55, .868, -.745), lift, d))
        r = lambda x, y: (x, y, float(tail_z(y)) - .05 * x * x - .90 * x ** 6 + .004)
        add(wiper(r(-.02, .935), r(.46, .940), (-.155, .872, float(tail_z(.872)) + .004), (0, .68, .73), d))
        B.append(lathe([(.013, 0), (.012, .003), (0, .004)], 14, 'steel', 40).turned(rot('y', -90)).turned(rot('x', -24)).moved((0, .652, float(zt(0, .652)) - .001)))
        add(antenna((.0, 1.338, -.17), .42, 62, d))
    # ---- wheel wells, underside, inside
    solidF = lambda P: np.minimum(body(P), np.minimum(bumper_f(P), bumper_r(P)))
    for sz in (-WB, WB):
        inner = both(well(.332, ARCH_Y, sz, .44, solidF, d, .205))
        add(inner); add([w.flipped() for w in inner] if d < 2 else [])        # seen from across the car as well
    add(underbody(d, -1.65, 1.60, .180, -.397, 1.55, (-WB, WB)))
    if d < 2:
        holes = [(seen(g, SIDE), up) for g in GLASS] + [((lambda P, f=f: f(P) + .017), w) for f, w in screens]
        add(lining(F, holes, arch, d, lambda c: (c[:, 1] > .28) & (c[:, 2] > -.62) & (c[:, 2] < 1.58) & ~((c[:, 1] < .86) & (c[:, 2] > 1.20)) & ~((c[:, 1] < .84) & (np.abs(c[:, 0]) < .62))))
        add(cabin(F, .25, -.62, 1.34, .82, .68, d))
        add(cowl(lambda x, y: -.800 + (y - .85) * .97 + .20 * x * x, .872, -.32, .66, d))
        add(dashboard(.885, -.38, 1.32, -.35, d, .32))
        for x in (-.35, .35):
            add(seat(x, .46, .42, d, 'cloth', high=.60))
        add(bench(.48, 1.06, 1.18, d, 'cloth', high=.46))
        add(shelf(F, .872, 1.20, .60, d))
        add(steering_wheel((-.35, .860, -.19), .185, 26, d))
        if d == 0:
            B.append(box((0, 1.262, -.17), (.23, .055, .02), 'trim', .008))
    else:
        B.append(box((0, .57, .30), (1.24, .5, 1.6), 'gap'))
    wheel = lambda: star_wheel(TYRE, .195, .1651, .082, d)
    N = {'body': [p for p in B if p is not None and len(p.T)], 'wheel_f': wheel(), 'wheel_r': wheel()}
    if d < 2:
        N['wheel_f'] += disc(.119, .000, d, hat=.06); N['wheel_r'] += disc(.119, .000, d, hat=.06)
    if d == 0:
        N['hub_f'] = [caliper(.119, .000, 0)]; N['hub_r'] = [caliper(.119, .000, 0)]
    a = np.radians(lean)
    return N, {
        'real': [3.590, 1.595, 1.366, 2.407], 'half_width': .7975, 'half_width_mirrors': .952, 'height': 1.366, 'fog_colour': '#f0c84a',
        'wheels': {'radius': TYRE, 'half_track_f': .660, 'half_track_r': .655, 'front_z': -WB, 'rear_z': WB},
        'headlights': [.536, .631, -1.72], 'plate_front': [0, .388, -1.8135, 0], 'plate_rear': [0, round(.776 + .0025 * float(np.sin(a)), 4), round(p0 - .012 + .0025 * float(np.cos(a)), 4), lean], 'plate_size': [.52, .112], 'plate_size_front': [.52, .110],
        'exhausts': [[-.397, .272, 1.700]], 'nose': -1.795, 'tail': 1.795,
    }
