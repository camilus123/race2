"""Corsaire 16S: a warm five-door hatchback of about 1990: a smooth wedge with trapezoid lamps, painted bumpers and skirts,
one small vent in the bonnet, a black band between the tail lamps and a spoiler on two feet."""
import numpy as np
from shape import *
from mesh import *
from parts import *
from coach import *

NAME = 'corsaire_16s'
WB = 1.272
TYRE = .288
ARCH = .350
ARCH_Y = .290

# ---------------------------------------------------------------- lines of the body, front to back
low = spline([(-2.1, .722), (-1.93, .768), (-1.75, .799), (-1.5, .826), (-1.27, .839), (-.95, .847), (-.5, .844), (0, .838), (.6, .828), (1.0, .819), (1.27, .810), (1.5, .791), (1.7, .765), (1.9, .731), (2.1, .688)])
lean = pline([(-2.0, .44), (-1.7, .27), (-1.2, .10), (-.7, .05), (1.2, .05), (1.9, .10)])
belt_y = spline([(-2.08, .645), (-1.91, .690), (-1.72, .742), (-1.43, .803), (-1.12, .862), (-.87, .902), (-.6, .918), (0, .925), (1.2, .940), (1.5, .955), (1.8, .985), (2.1, .990)])
top_y = spline([(-2.08, .700), (-1.92, .784), (-1.74, .856), (-1.4, .935), (-1.0, .982), (-.8, .992), (0, .995), (1.2, 1.0), (1.7, 1.020), (2.1, 1.022)])


def side_w(z, y):
    u = smax(y - .55, 0 * y, .10); v = np.maximum(.55 - y, 0)
    x = low(z) - lean(z) * u - .27 * u * u - .85 * v * v
    # The skirt below the doors leans out again towards the road.
    skirt = pline([(-.95, .782), (.97, .766)])(z) + .15 * (.283 - y) - 1.2 * np.maximum(.215 - y, 0) ** 1.3
    x = smax(x, np.where(np.abs(z) < 1.18, skirt, -1), .010)
    return x - .07 * smooth(.50, .42, y) * smooth(1.60, 1.70, np.abs(z))


def flare(P):
    """The wheel openings' lip: a soft swelling."""
    y = np.maximum(P[:, 1] - ARCH_Y, 0)
    r = np.where(P[:, 2] < 0, np.hypot(P[:, 2] + WB, y), np.hypot(P[:, 2] - WB, y * 1.05)) - ARCH + np.where(P[:, 2] > 0, .015, 0)
    return .011 * np.exp(-(np.maximum(r - .010, 0) / .050) ** 2)


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    by, ty = belt_y(z), top_y(z)
    bx = side_w(z, by)
    top = ty - (ty - by) * (x / bx) ** 2.8
    f = smax((x - side_w(z, y) - flare(P)) * .96, (y - top) * .96, .055)
    nose = -2.041 + .54 * (y - .576) + .15 * x * x + .20 * x ** 6 + .16 * smooth(.50, .42, y)
    f = smax(f, (nose - z) * .87, .045)
    tail = 2.050 - .09 * (y - .70) - .15 * x * x - .60 * x ** 6 - .90 * np.maximum(y - .87, 0) ** 1.5 - .12 * smooth(.62, .54, y)
    f = smax(f, (z - tail) * .97, .030 + .03 * smooth(.92, .84, y))
    return smax(f, .188 + .12 * smooth(1.40, 1.60, np.abs(z)) - y, .02)


def house(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    h = y - .93
    w = .754 - .29 * h - .42 * h * h - spline([(-.9, .040), (-.6, .022), (-.15, .006), (.3, 0), (1.0, 0), (1.3, .003), (1.5, .018), (1.7, .060), (1.9, .100)])(z) - .5 * smax(.90 - y, 0 * y, .06)
    side = (x - w) * .94
    roof = 1.408 - .020 * (np.maximum(.35 - z, 0) / .5) ** 2 - .030 * (np.maximum(z - .5, 0) / .65) ** 2 - .085 * x * x - .15 * x ** 4
    f = smax(side, y - roof, .055)
    ws = -.8645 + (y - .935) * 1.50 + .22 * x * x
    f = smax(f, (ws - z) * .55, .045)
    rs = 1.850 - (y - 1.025) * 2.27 - .06 * x * x
    f = smax(f, (z - rs) * .40, .045)
    f = smax(f, z - 1.92, .02)          # below the screen it ends inside the tail
    return smax(f, .90 - .12 * smooth(1.0, 1.2, z) - y, .02)          # behind the doors it runs smoothly into the wing


def bumper_f(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    bow = (y - .47) ** 2
    w = spline([(-2.1, .770), (-1.9, .796), (-1.63, .815), (-1.35, .830)])(z) - .45 * bow + .008 * smooth(.335, .30, y)
    w = w + smooth(.40, .48, y) * (flare(P) + .005 * smooth(-1.95, -1.80, z))          # stands clear of the wing right up to the wheel
    n = -2.090 + .09 * x * x + .11 * x ** 6 + 1.0 * bow - .016 * smooth(.335, .30, y)       # the lip stands forward again
    f = smax(x - w, (n - z) * .97, .13)
    f = smax(f, y - .566 + .052 * smooth(-1.95, -1.60, z), .014)
    f = smax(f, .188 - y, .016)
    return smax(f, z + 1.35, .01)


def bumper_r(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    bow = (y - .54) ** 2
    lip = smooth(.352, .322, y)                  # below a fold the skirt stands out a little
    w = spline([(1.40, .816), (1.55, .812), (1.75, .806), (2.0, .778)])(z) - .50 * bow + .010 * lip
    n = 2.072 - .055 * x * x - .10 * x ** 6 - .75 * bow + .012 * lip
    f = smax(x - w, (z - n) * .97, .12)
    f = smax(f, y - .652 + .056 * smooth(1.66, 1.50, z), .022)
    f = smax(f, .252 - y, .014)
    return smax(f, 1.35 - z, .01)


# ---------------------------------------------------------------- outlines
DLO = [rounded([(-.672, .918), (-.185, 1.305), (.274, 1.322), (.135, .920)], [.012, .05, .014, .014]),
       rounded([(.318, .922), (.354, 1.323), (.850, 1.323), (1.142, 1.055), (1.136, .940)], [.014, .014, .045, .05, .03])]
GLASS = [rounded([(-.480, .940), (-.480, 1.045), (-.178, 1.285), (.250, 1.305), (.121, .938)], [.012, .02, .04, .012, .012]),
         rounded([(.338, .939), (.371, 1.306), (.868, 1.306), (.868, .952)], .012),
         rounded([(.896, .953), (.896, 1.258), (1.124, 1.050), (1.120, .958)], [.012, .012, .035, .02])]
WS = rounded([(-.700, .944), (0, .972), (.700, .944), (.533, 1.328), (0, 1.366), (-.533, 1.328)], [.04, 4, .04, .05, 4, .05])
RS = rounded([(-.602, 1.034), (0, 1.028), (.602, 1.034), (.500, 1.306), (0, 1.336), (-.500, 1.306)], [.05, 4, .05, .05, 4, .05])
LAMP = rounded([(.332, .580), (.90, .540), (.90, .680), (.366, .698)], [.012, .01, .01, .022])
BAND = rounded([(-.90, .662), (.90, .662), (.90, .846), (.700, .874), (0, .892), (-.700, .874), (-.90, .846)], [.01, .01, .01, .2, 6, .2, .01])
_front, _rear = circle_arch(ARCH, ARCH_Y, -WB, -WB), low_arch(.335, .612, ARCH_Y, WB, square=2.3)


def arch(P):
    return np.where(P[:, 2] < 0, _front(P), _rear(P))


def mirror(P):
    """A rounded housing, flat at the back, on a foot in the corner of the door."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    front = np.clip((-.505 - z) / .115, 0, 1)
    a = np.abs(np.stack([(x - .892) / (.100 - .020 * front ** 2), (y - .958) / (.066 - .016 * front ** 2)], 1))
    f = smax(((a ** 2.9).sum(1) + front ** 2.6) ** (1 / 2.75) * .066 - .066, z + .488, .010)
    s = 1 - .62 * smooth(.745, .86, x)
    arm = (np.hypot((y - .938 - .015 * (1 - s)) / (.036 * s), (z + .555 - .015 * (1 - s)) / (.050 * s)) - 1) * .036 * s
    return smin(f, smax(arm, np.maximum(x - .87, .66 - x), .012), .035)


def spoiler(d):
    """One blade on two feet; its ends bend down to the body's corners."""
    n = (13, 7, 4)[d]
    x = np.linspace(0, .545, n); top = 1.128 - .030 * (x / .6) ** 2
    a = np.linspace(0, np.radians(62), (7, 4, 3)[d])[1:]
    bend = np.stack([.545 + .070 * np.sin(a), top[-1] - .070 * (1 - np.cos(a))], 1)
    tip = np.array([[.632, 1.028]])
    half = np.concatenate([np.stack([x, top], 1), bend, tip])
    path = np.concatenate([half[:0:-1] * [-1, 1], half])
    q = np.abs(path[:, 0]); drop = np.maximum(top[-1] - path[:, 1], 0)
    thick = .026 + .012 * smooth(.0, .05, drop); thick[[0, -1]] = .003
    P = [loft(path, 1.862 - .05 * q * q + .55 * drop, 2.052 - .06 * q * q - .10 * drop, thick, 'paint', n=(5, 3, 2)[d])]
    F = lambda p: rbox(np.stack([np.abs(p[:, 0]) - .330, p[:, 1] - 1.050, p[:, 2] - 1.925 + .25 * (p[:, 1] - 1.05)], 1), (0, 0, 0), (.022, .072, .050), .016)
    P.append(solid(F, (-.40, .95, 1.80), (.40, 1.16, 2.05), (.022, .03, .05)[d], 'paint', (.0008, .003, .006)[d], (.01, .03, .05)[d]))
    return P


def build(d):
    """d: 0 near, 1 middle, 2 far. Returns {node: [pieces]} and the facts the game needs."""
    tol, lmin, cell = DETAIL[d]
    B = []
    add = B.extend
    fine = FINE[d]
    F = lambda P: smin(body(P), house(P), .016 + .02 * smooth(1.0, 1.6, P[:, 2]))
    sill = lambda P, N: (np.abs(P[:, 0]) > .6) & (np.abs(P[:, 2]) < 1.1)
    guides = [((lambda P, e=e: P[:, 1] - e), sill) for e in (.300, .222)]
    s = Shell(F, (-.95, .1, -2.25), (.95, 1.5, 2.3), cell, tol, lmin, .14, guides=guides if d < 2 else (), shade=(.018, .04, None)[d])
    bf = smooth_sheet(bumper_f, d, .47, -1.45, 97, turn=.08, keep=(.335, .3175, .30), fan=True)
    br = smooth_sheet(bumper_r, d, .52, 1.45, 97, turn=.08, keep=(.352, .337, .322), fan=True)
    s.drop(bumper_f); s.drop(bumper_r); bf.drop(body); br.drop(body)
    add(open_arches((s, bf, br), arch, d))
    # ---- windows: two frames a side, the doors' painted frames between them
    up = lambda P, N: (np.abs(P[:, 0]) > .42) & (P[:, 1] > .86) & (np.abs(N[:, 0]) > .22)
    front = lambda P, N: (P[:, 2] < .1) & (N[:, 2] < -.25) & (P[:, 1] > .88)
    rear = lambda P, N: (P[:, 2] > .95) & (N[:, 2] > .20) & (P[:, 1] > .97)
    for f in DLO:
        s.cut(seen(f, SIDE), 'dlo', up, 'body', fine)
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
    # ---- the thin strip along the doors
    flank = lambda P, N: (np.abs(N[:, 0]) > .5) & (np.abs(P[:, 0]) > .7)
    rub = lambda P: np.maximum(np.maximum(np.abs(P[:, 1] - .4925 - .0205 * P[:, 2]) - .010, -.945 - P[:, 2]), P[:, 2] - .975)
    if d < 2:
        s.trace([(-1.0, .472), (1.0, .513)], SIDE, flank, 'body', (.05, .08)[d]); s.cut(rub, 'rub', flank, 'body', (.03, .035)[d]); add(s.raised('rub', 'trim', .004))
    # ---- shut lines
    if d == 0:
        gap = lambda line, view, where, **k: add(s.gap(line, view, where, **k))
        door = lambda P, N: (np.abs(N[:, 0]) > .3) & (np.abs(P[:, 0]) > .5) & (P[:, 1] > .22)
        curve = lambda p, n=26: np.stack([spline(np.stack([np.linspace(0, 1, len(p)), np.array(p)[:, k]], 1))(np.linspace(0, 1, n)) for k in (0, 1)], 1)
        gap(curve([(-.758, .925), (-.780, .85), (-.805, .69), (-.820, .50), (-.838, .303)]), SIDE, door)
        gap(rounded([(.338, 1.350), (.222, .903), (.212, .79), (.180, .303)], [0, .3, .5, 0], closed=False), SIDE, door)
        gap(curve([(.868, 1.348), (1.030, 1.215), (1.176, 1.085), (1.226, .985), (1.230, .845), (1.210, .690), (1.140, .585), (1.03, .46), (.965, .303)], 40), SIDE, door)
        gap([(-1.02, .305), (1.02, .305)], SIDE, door)
        top = lambda P, N: (N[:, 1] > .3) & (P[:, 1] > .62)
        gap(rounded([(.690, -.80), (.684, -1.0), (.662, -1.43), (.624, -1.906)], [0, .6, .8, 0], closed=False), TOP, top)
        lid = lambda P, N: (P[:, 2] > 1.80) & (P[:, 1] < 1.04) & (P[:, 1] > .60)
        gap(rounded([(.600, 1.03), (.612, .96), (.615, .888)], [0, .05, 0], closed=False), FRONT, lid)
        a = np.linspace(0, 2 * np.pi, 33)
        gap(np.stack([1.658 + .073 * np.cos(a), .736 + .073 * np.sin(a)], 1), SIDE, lambda P, N: (P[:, 0] > .5) & (N[:, 0] > .3), width=.0032)
    # ---- the vent in the bonnet, on one side: a ramp down to a slot
    if d < 2:
        s.cut(seen(rounded([(.130, -1.395), (.290, -1.395), (.272, -1.305), (.148, -1.305)], [.016, .016, .02, .02]), TOP, False), 'vent', lambda P, N: N[:, 1] > .5, 'body', (.02, .04)[d])
        sink = lambda z: .030 * smooth(-1.300, -1.360, z)
        p = s.part('vent', 'paint'); p.V[:, 1] -= sink(p.V[:, 2]); q = shaded(p.V, p.T, 'paint', 40)
        k = q.V[q.T].mean(1)[:, 2] < -1.372
        dark = Piece(q.V, q.N, q.T[k], 'gap'); q.T = q.T[~k]
        add([q, dark, s.rim('vent', lambda P, N: np.stack([0 * P[:, 0], -sink(P[:, 2]) - .0004, 0 * P[:, 0]], 1), 'trim')])
    # ---- nose: lamps in black frames, a dark slot under the bonnet's edge
    nose = lambda P, N: (P[:, 2] < -1.75) & (P[:, 1] > .52) & (N[:, 1] < .93)
    zn = lambda x, y: ahead(body, x, y, -2.4, -1.6)
    lamp_ = seen(LAMP, FRONT)
    end = lambda P: np.maximum(lamp_(P), P[:, 2] + 2.131 - .36 * P[:, 1])
    s.cut(end, 'frame', nose, 'body', (.02, .05, .06)[d], count=2)
    if d < 2:
        s.cut(lambda P: end(P) + .013, 'hl', nose, 'frame', (.02, .04)[d], count=2)
        add([s.part('frame', 'trim')])
        f = s.part('hl', 'lens', .004); f.UV = f.V[:, :2].copy(); B.append(f)
        add([s.rim('hl', (0, 0, .070), 'alloy_dark')])
        for sg in (-1, 1):
            # Two reflectors side by side, the outer one following the lamp round the corner.
            for x0, rx, z0 in ((.440, .092, .034), (.632, .096, .046)):
                w = bowl(sg * x0, .628, rx, .058, float(zn(x0, .628)) + z0, .050, 'lamp', d, power=4.5)
                w.V[:, 2] += (np.abs(w.V[:, 0]) - x0) * (.10 if x0 < .5 else .26) + (w.V[:, 1] - .628) * .45
                B.append(w); B.append(w.flipped().as_mat('alloy_dark').moved((0, 0, .002)))
                if d == 0:
                    B.append(lathe([(.013, -.036), (.013, -.012), (.009, -.006), (0, -.005)], 12, 'chrome', 40).turned(rot('y', 90)).moved((sg * x0, .628, float(zn(x0, .628)) + z0)))
        add([s.part('hl', 'alloy_dark', (0, 0, .100))])
    else:
        # Dark all round and between the bowls, or a pale car seems to have no lamps in the sun.
        s.cut(lambda P: np.maximum(end(P) + .022, .012 - np.abs(np.abs(P[:, 0]) - .530)), 'hl', nose, 'frame', .022, count=4)
        add([s.part('frame', 'trim'), s.part('hl', 'lamp')])
    if d < 2:
        s.trace([(-.36, .576), (.36, .576)], FRONT, nose, 'body', (.05, .08)[d], False)
    s.cut(seen(rounded([(-.330, .569), (.330, .569), (.330, .583), (-.330, .583)], .005, seg=2), FRONT, False), 'slot', nose, 'body', (.03, .06, .1)[d]) if d < 2 else None
    if d < 2:
        add([s.part('slot', 'gap', (0, 0, .030)), s.rim('slot', (0, 0, .030), 'gap')])
    # ---- front bumper: indicators, thin strip, painted slats with yellow fog lamps between, slots in the lip
    face = lambda P, N: (N[:, 2] < -.2) & (P[:, 2] < -1.75)
    round_ = lambda P, N: np.abs(N[:, 1]) < .7
    bf.cut(lambda P: P[:, 1] - .234, 'low', None, 'body', (.03, .08, .1)[d])
    zb = lambda x, y: ahead(bumper_f, x, y, -2.4, -1.6)
    bf.cut(seen(rounded([(.430, .446), (.560, .446), (.560, .502), (.430, .502)], .007), FRONT), 'ind', face, 'body', (.03, .05, .06)[d], count=2)
    if d < 2:
        bf.trace([(-.9, .462), (.9, .462)], FRONT, round_, 'body', (.05, .08)[d], False)
        bf.cut(lambda P: np.maximum(np.abs(P[:, 1] - .462) - .0075, P[:, 2] + 1.60), 'strip', round_, 'body', (.03, .06)[d])
        add(bf.raised('strip', 'alloy', .003))
    for sg, mat in ((-1, 'amber_l'), (1, 'amber_r')):
        bf.name(mat, lambda P, N: P[:, 0] * sg > 0, 'ind'); add([chamber(bf.part(mat, mat, (.003, 0, 0)[d]), .495, .474, .065, .028)])
    if d < 2:
        add([bf.rim(['amber_l', 'amber_r'], (0, 0, .008), 'trim')])
    bf.cut(seen(rounded([(-.716, .318), (.716, .318), (.700, .414), (-.700, .414)], [.012, .012, .02, .02]), FRONT, False), 'hole', face, 'body', (.03, .06, .1)[d], count=1)
    slits = [rounded([(.470, .262), (.660, .266), (.690, .284), (.676, .300), (.470, .294)], [.008, .01, .008, .008, .01], seg=3), rounded([(.300, .272), (.350, .273), (.350, .296), (.300, .295)], .009, seg=3)]
    if d < 2:
        for h in slits[:2 - d]:
            bf.cut(seen(h, FRONT), 'slit', face, 'body', .03)
        add([bf.part('slit', 'gap', (0, 0, .035)), bf.rim('slit', (0, 0, .035), 'trim')])
        add([bf.part('hole', 'gap', (0, 0, .065)), bf.rim('hole', (0, 0, .065), 'trim')])
        for y in (.342, .366, .390):
            for a, b in ((-.452, .452), (.662, .706), (-.706, -.662)):
                xs = np.linspace(a, b, (13, 7)[d] if b - a > .5 else 3)
                B.append(bar([(-.016, -.0045), (.016, -.0045), (.016, .0045), (-.016, .0015)], np.stack([xs, xs * 0 + y, zb(np.abs(xs), xs * 0 + .366) + .020], 1), 'paint', angle=30))
        for sg in (-1, 1):
            # each fog lamp: black housing, bowl, glass
            z = float(zb(.555, .366)); tilt = .13
            at = lambda x: z + tilt * (np.abs(x) - .555)
            def lay(p):
                p.V[:, 2] += at(p.V[:, 0]); return p
            B.append(lay(box((sg * .555, .366, .036), (.198, .090, .050), 'trim', .006)))
            w = lay(bowl(sg * .555, .366, .088, .036, .000, .010, 'fog', d, power=7)); B.append(w)
            f = lay(flat(rounded([(sg * .467, .330), (sg * .643, .330), (sg * .643, .402), (sg * .467, .402)][::sg], .006, seg=2), lambda Q: np.stack([Q[:, 0], Q[:, 1], 0 * Q[:, 0] - .002], 1), 'lens', (0, 0, -1)))
            f.UV = f.V[:, :2].copy(); B.append(f)
    else:
        add([bf.part('hole', 'gap')])
        for sg in (-1, 1):
            B.append(box((sg * .555, .366, float(zb(.555, .366)) + .004), (.18, .076, .01), 'fog'))
    B.append(box((0, .470, -2.095), (.535, .120, .026), 'trim', .004 if d == 0 else 0))
    add(plate((0, .470, -2.1120), .520, .110, 'plate_f', False, 0, d < 1, d))
    # ---- tail: a black band with the plate in it, a lamp at each end
    back = lambda P, N: (P[:, 2] > 1.80) & ((N[:, 2] > .3) | (np.abs(P[:, 0]) > .6)) & (N[:, 1] < .7)
    band = seen(BAND, FRONT, False)
    s.cut(lambda P: np.maximum(band(P), 1.872 + .06 * (P[:, 1] - .7) - P[:, 2]), 'band', back, 'body', (.025, .06, .06)[d])
    s.cut(lambda P: .452 - np.abs(P[:, 0]), 'tl', back, 'band', .05, count=2)
    s.cut(lambda P: P[:, 1] - .752, 'lo', back, 'tl', .05)
    s.cut(lambda P: np.abs(P[:, 0]) - .574, 'rev', back, 'lo', .05, count=2); s.cut(lambda P: np.abs(P[:, 0]) - .550, 'tl1', back, 'tl', .05, count=2)
    s.name('al', lambda P, N: P[:, 0] < 0, 'lo'); s.name('ar', lambda P, N: P[:, 0] > 0, 'lo')
    lamps = (('tl', 'tail', .632, .812, .080, .056), ('tl1', 'tail', .501, .815, .047, .056), ('rev', 'reverse', .513, .707, .060, .042), ('al', 'amber_l', .645, .707, .070, .042), ('ar', 'amber_r', .645, .707, .070, .042))
    for tag, mat, x, y, w, h in lamps:
        add([chamber(s.part(tag, mat, (.003, 0, 0)[d]), x, y, w, h, tag in ('rev', 'al', 'ar'))])      # the indicator's lens is smoked grey, too, and only its light amber
    if d == 0:
        add([s.rim([t[0] for t in lamps], None, 'trim', .008)])
    add([s.part('band', 'gloss_black')])
    zt = lambda x, y: ahead(body, x, y, 2.4, 1.7)
    add(plate((0, .765, float(zt(0, .765)) + .006), .520, .112, 'plate_r', True, 5, True, d))
    if d == 0:
        B.append(lathe([(.012, 0), (.011, .004), (0, .005)], 14, 'steel', 40).turned(rot('y', -90)).moved((0, .925, float(zt(0, .925)) - .001)))
    # ---- rear bumper, twin pipes in a notch
    if d < 2:
        br.trace([(-.9, .528), (.9, .528)], FRONT, round_, 'body', (.05, .08)[d], False)
        br.cut(lambda P: np.maximum(np.abs(P[:, 1] - .528) - .0075, 1.66 - P[:, 2]), 'strip', round_, 'body', (.03, .06)[d])
        add(br.raised('strip', 'alloy', .003))
    br.cut(seen(rounded([(-.565, .20), (-.360, .20), (-.378, .300), (-.547, .300)], [0, 0, .025, .025]), FRONT, False), 'notch', lambda P, N: (P[:, 2] > 1.8) & (P[:, 0] < 0), 'body', (.03, .08, .1)[d])
    add([br.part('notch', 'gap', (0, 0, -.10)), br.rim('notch', (0, 0, -.10), 'paint')])
    for x in (-.497, -.428):
        add(tailpipe((x, .245, 2.062), .0275, .30, d))
    add(belly((s, bf, br), d, .26, dark='low'))
    # ---- parts bolted on
    add(spoiler(d))
    lo, hi = (-1.03, .82, -.68), (1.03, 1.07, -.42)
    if d < 2:
        m = Shell(mirror, lo, hi, (.022, .03)[d], (.0007, .003)[d], (.008, .02)[d])
        m.cut(lambda P: smax(((np.abs(np.stack([(np.abs(P[:, 0]) - .892) / .086, (P[:, 1] - .958) / .053], 1)) ** 2.9).sum(1)) ** (1 / 2.9) * .05 - .05, -.50 - P[:, 2], .002), 'glass', lambda P, N: N[:, 2] > .5, fine=.02)
        m.cut(lambda P: np.minimum(P[:, 1] - .925 - .30 * np.maximum(.80 - np.abs(P[:, 0]), 0), np.abs(P[:, 0]) - .775), 'foot', None, 'body', .03)
        add([m.part('body', 'paint'), m.part('foot', 'trim'), m.part('glass', 'mirror', .005), m.rim('glass', (0, 0, -.005), 'trim')])
    else:
        add([solid(mirror, lo, hi, .05, 'paint', .006, .05)])
    wide = lambda z, y: float(side_w(np.array([z]), np.array([y]))[0])
    for z, y in ((.045, .830), (1.048, .864)):
        add(both(handle((wide(z, y) - .002, y, z), .165, .046, .009, 'trim', d, 8)))
    if d == 0:
        for sg in (-1, 1):
            x = wide(-.928, .627)
            B.append(box((sg * (x + .001), .627, -.929), (.012, .036, .088), 'trim', .004)); B.append(box((sg * (x + .004), .627, -.929), (.014, .026, .076), 'amber_l' if sg < 0 else 'amber_r', .004))
        g = lambda x, y: (x, y, -.8645 + (y - .935) * 1.50 + .22 * x * x - .002)
        lift = (0, .55, -.83)
        add(wiper(g(-.60, .985), g(-.04, 1.012), (-.12, .960, -.875), lift, d)); add(wiper(g(.05, 1.005), g(.56, .985), (.46, .952, -.830), lift, d))
        r = lambda x, y: (x, y, 1.850 - (y - 1.025) * 2.27 - .06 * x * x + .004)
        add(wiper(r(-.36, 1.075), r(.10, 1.066), (.04, 1.036, 1.838), (0, .91, .40), d))
        add(antenna((.0, 1.392, -.10), .42, 62, d))
    # ---- wheel wells, underside, inside
    solidF = lambda P: np.minimum(body(P), np.minimum(bumper_f(P), bumper_r(P)))
    for sz in (-WB, WB):
        inner = both(well(ARCH + (.012 if sz < 0 else .004), ARCH_Y, sz, .47, solidF, d, .225))
        add(inner); add([w.flipped() for w in inner] if d < 2 else [])        # seen from across the car as well
    add(underbody(d, -1.90, 1.95, .185, -.46, 1.95, (-WB, WB)))
    if d < 2:
        holes = [(seen(g, SIDE), up) for g in GLASS] + [((lambda P, f=f: f(P) + .017), w) for f, w in screens]
        add(lining(F, holes, arch, d, lambda c: (c[:, 1] > .42) & (c[:, 2] > -.72) & (c[:, 2] < 1.86) & ~((c[:, 1] < .95) & (c[:, 2] > 1.42)) & ~((c[:, 1] < .92) & (np.abs(c[:, 0]) < .62))))
        add(cabin(F, .27, -.66, 1.50, .88, .70, d))
        add(cowl(lambda x, y: -.8645 + (y - .935) * 1.50 + .22 * x * x, .936, -.36, .68, d))
        add(dashboard(.945, -.43, 1.36, -.37, d, .34))
        for x in (-.37, .37):
            add(seat(x, .50, .36, d, 'cloth'))
        add(bench(.52, 1.12, 1.24, d, 'cloth'))
        add(shelf(F, 1.010, 1.30, .60, d))
        add(steering_wheel((-.37, .905, -.23), .19, 24, d))
        if d == 0:
            B.append(box((0, 1.300, -.05), (.24, .06, .02), 'trim', .008))
    else:
        B.append(box((0, .62, .30), (1.32, .5, 1.8), 'gap'))
    wheel = lambda: notched_wheel(TYRE, .195, .1905, .082, d)
    N = {'body': [p for p in B if p is not None and len(p.T)], 'wheel_f': wheel(), 'wheel_r': wheel()}
    if d < 2:
        N['wheel_f'] += disc(.130, -.012, d); N['wheel_r'] += disc(.119, -.012, d)
    if d == 0:
        N['hub_f'] = [caliper(.130, -.012, 0)]; N['hub_r'] = [caliper(.119, -.012, 0)]
    zp = float(zt(0, .765))
    return N, {
        'real': [4.162, 1.696, 1.412, 2.544], 'half_width': .848, 'half_width_mirrors': .994, 'height': 1.412, 'fog_colour': '#f0c84a',
        'wheels': {'radius': TYRE, 'half_track_f': .713, 'half_track_r': .7085, 'front_z': -WB, 'rear_z': WB},
        'headlights': [.53, .628, -1.98], 'plate_front': [0, .470, -2.1145, 0], 'plate_rear': [0, .765, round(zp + .0085, 4), 5], 'plate_size': [.52, .112], 'plate_size_front': [.52, .110],
        'exhausts': [[-.497, .245, 2.062], [-.428, .245, 2.062]], 'nose': -2.090, 'tail': 2.072,
    }
