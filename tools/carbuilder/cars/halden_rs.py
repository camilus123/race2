"""Halden RS: a late-eighties two-door sports saloon with box-flared arches, a boot wing and a deep air dam."""
import numpy as np
from shape import *
from mesh import *
from parts import *
from coach import *

NAME = 'halden_rs'
WB = 1.281          # half the wheelbase: axles at -WB and +WB
TYRE = 0.308
ARCH = 0.334
ARCH_Y = 0.314

# ---------------------------------------------------------------- lines of the body, front to back
low = spline([(-2.05, .665), (-1.9, .715), (-1.6, .802), (-1.28, .838), (-.98, .822), (-.70, .795), (-.2, .788), (.35, .789), (.65, .803), (.95, .828), (1.28, .840), (1.6, .826), (1.9, .775), (2.25, .690)])
sho = spline([(-2.05, .600), (-1.6, .645), (-1.28, .668), (-.72, .694), (.48, .720), (1.3, .734), (2.25, .742)])
belt_x = spline([(-2.05, .585), (-1.9, .620), (-1.5, .665), (-1.0, .700), (-.6, .714), (.3, .716), (1.2, .702), (1.7, .682), (2.25, .640)])
belt_y = spline([(-2.05, .625), (-1.95, .660), (-1.8, .697), (-1.5, .742), (-1.1, .780), (-.7, .803), (.45, .838), (1.3, .858), (1.8, .868), (2.25, .868)])
top_y = spline([(-2.05, .702), (-1.97, .718), (-1.85, .740), (-1.6, .784), (-1.2, .840), (-.85, .880), (-.4, .895), (1.0, .905), (1.7, .908), (2.25, .893)])
fold = pline([(-2.0, .165), (-.8, .36)])
crease = spline([(-1.0, .436), (0, .448), (1.0, .464)])


def side_w(z, y):
    w, ys = low(z), sho(z)
    yc = crease(z)
    under = np.maximum(yc - y, 0)
    calm = 1 - smooth(.55, 1.0, np.abs(z)) * .7
    lower = w - .034 * calm * (under / .175) ** 1.35 - .0055 * (1 - smooth(yc - .020, yc + .008, y))
    lower = lower - .030 * np.maximum(y - yc, 0) ** 2
    bx, by = belt_x(z), belt_y(z)
    k = (y - ys) / (by - ys)
    ledge = w + (bx - w) * k + (.012 - .036 * smooth(.35, .90, np.abs(z))) * np.clip(k, 0, 1.3) * (1.3 - np.clip(k, 0, 1.3))
    # The flat shoulder over the wheels meets the side in a firm edge, softer along the door.
    x = smin(lower, ledge, .040 - .026 * smooth(.35, .85, np.abs(z)))
    # The sill: a skirt that leans out again below the doors.
    skirt = w - .052 + (.280 - y) * .42
    return smax(x, np.where(np.abs(z) < 1.2, skirt, -1), .012)


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    bx, by, ty = belt_x(z), belt_y(z), top_y(z)
    top = ty - (ty - by) * (x / bx) ** 2.3
    top = top + .005 * (1 - smooth(fold(z) - .022, fold(z) + .022, x)) * smooth(-.78, -.95, z)
    f = smax((x - side_w(z, y)) * .97, (y - top) * .97, .05)
    nose = -1.985 + .20 * x * x + .25 * x ** 6 + (.67 - y) * .15
    f = smax(f, nose - z, .034)
    tail = 2.222 - .05 * x * x - .12 * np.maximum(y - .74, 0)
    f = smax(f, z - tail, .06)
    return smax(f, .185 + .07 * smooth(1.42, 1.60, z) - y, .03)


def house(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    h = y - .80
    w = .716 - .325 * h - .17 * h * h - .022 * smooth(.5, 1.6, z) - .014 * smooth(.0, -.6, z)
    side = (x - w) * .93
    roof = 1.353 - .030 * (np.maximum(.35 - z, 0) / .65) ** 2 - .042 * (np.maximum(z - .35, 0) / .9) ** 2 - .062 * x * x - .12 * x ** 4
    f = smax(side, y - roof, .062)
    ws = -.862 + (y - .885) * 1.30 + .40 * x * x
    f = smax(f, (ws - z) * .61, .05)
    rs = 1.655 - (y - .905) * 1.22 - .10 * x * x - .35 * x ** 4
    f = smax(f, (z - rs) * .63, .07)
    return smax(f, .70 - y, .02)


def bumper_f(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    w = spline([(-2.1, .725), (-1.85, .775), (-1.55, .806)])(z) - .028 * smooth(.37, .22, y) + .022 * smooth(.23, .175, y)
    n = -2.050 + .17 * x * x + .12 * x ** 6 + .040 * smooth(.375, .24, y) - .036 * smooth(.245, .175, y)
    f = smax(x - w, (n - z), .13)
    f = smax(f, y - .480, .018)
    f = smax(f, .165 - y, .012)
    return smax(f, z + 1.35, .01)


def bumper_r(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    # Flat below the strip, leaning in a little, down to a lip with a firm edge.
    lean = np.clip((.435 - y) / .20, 0, 1.2)
    w = spline([(1.55, .815), (1.9, .775), (2.3, .710)])(z) - .014 * lean + .012 * smooth(.272, .246, y)
    n = 2.277 - .06 * x * x - .10 * x ** 6 - .034 * lean + .018 * smooth(.272, .246, y)
    f = smax(x - w, (z - n), .11)
    f = smax(f, y - .497, .018)
    f = smax(f, .222 - y, .012)
    return smax(f, 1.35 - z, .01)


# ---------------------------------------------------------------- outlines
# The rear edge of the side windows runs down and back, then turns forward just above the sill.
DLO = rounded([(-.690, .797), (-.150, 1.268), (.40, 1.300), (.932, 1.292), (1.284, .950), (1.226, .863)], [.012, .05, 1.2, .05, .050, .022])
GLASS_F = rounded([(-.592, .822), (-.128, 1.248), (.503, 1.279), (.408, .857)], [.01, .045, .012, .012])
GLASS_R = rounded([(.594, 1.279), (.922, 1.272), (1.256, .948), (1.212, .884), (.500, .860)], [.012, .042, .036, .012, .012])
WS = rounded([(-.665, .868), (0, .892), (.665, .868), (.508, 1.286), (0, 1.310), (-.508, 1.286)], [.05, 3, .05, .05, 3, .05])
RS = rounded([(-.605, .905), (0, .925), (.605, .905), (.486, 1.262), (0, 1.285), (-.486, 1.262)], [.06, 3, .06, .06, 3, .06])
DOOR = rounded([(-.690, .80), (-.728, .70), (-.726, .45), (-.712, .279), (.440, .279), (.466, .45), (.483, .72), (.455, .842)], .05, closed=False)
PANEL = rounded([(-.668, .503), (.668, .503), (.632, .652), (.17, .676), (-.17, .676), (-.632, .652)], [.03, .03, .035, .5, .5, .035])
LAMP_R = rounded([(.283, .584), (.80, .584), (.80, .734), (.283, .734)], [.008, .03, .03, .008])



arch = circle_arch(ARCH, ARCH_Y, -WB, WB)


def wing(d):
    """The boot wing: one blade, whose ends bend down and sweep forward onto the boot."""
    n = (15, 7, 4)[d]
    x = np.linspace(0, .560, n); top = .978 - .012 * (x / .6) ** 2
    a = np.linspace(0, np.pi / 2, (8, 4, 2)[d])[1:]
    bend = np.stack([.560 + .050 * np.sin(a), top[-1] - .050 * (1 - np.cos(a))], 1)
    foot = np.array([[.614, .890], [.620, .845]]) if d < 2 else np.array([[.618, .86]])
    half = np.concatenate([np.stack([x, top], 1), bend, foot])
    path = np.concatenate([half[:0:-1] * [-1, 1], half])
    drop = np.maximum(top[-1] - path[:, 1], 0)
    thick = .034 + .016 * smooth(.0, .06, drop)
    return loft(path, 2.042 - 1.75 * drop, 2.242 - .30 * drop, thick, 'paint', n=(5, 3, 2)[d])


def mirror(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    q = np.stack([x - .800, y - .915, z + .475], 1)
    r = .024
    h = np.stack([np.abs(q[:, 0]) - .094 + r + .10 * np.maximum(-q[:, 2] - .0, 0), np.abs(q[:, 1]) - .058 + r + .22 * np.maximum(-q[:, 2], 0), np.abs(q[:, 2]) - .048 + r], 1)
    f = np.linalg.norm(np.maximum(h, 0), axis=1) + np.minimum(h.max(1), 0) - r
    foot = smax(np.maximum(np.abs(q[:, 0] + .13) - .05, np.abs(q[:, 1] + .028) - .032 + .1 * np.maximum(q[:, 0] + .13, -1)), np.abs(q[:, 2] - .005) - .034, .02)
    return smin(f, foot, .025)


def build(d):
    """d: 0 near, 1 middle, 2 far. Returns {node: [pieces]} and the facts the game needs."""
    tol, lmin, cell = DETAIL[d]
    B = []
    add = B.extend
    F = lambda P: smin(body(P), house(P), .012)
    guides = [(lambda P: P[:, 1] - crease(P[:, 2]) + .007, lambda P, N: (np.abs(P[:, 0]) > .6) & (np.abs(P[:, 2]) < 1.5)),
              (lambda P: P[:, 1] - crease(P[:, 2]) - .001, lambda P, N: (np.abs(P[:, 0]) > .6) & (np.abs(P[:, 2]) < 1.5)),
              (lambda P: np.abs(P[:, 0]) - fold(P[:, 2]), lambda P, N: (N[:, 1] > .5) & (P[:, 2] < -.85) & (P[:, 1] > .6))]
    s = Shell(F, (-.9, .1, -2.15), (.9, 1.45, 2.35), cell, tol, lmin, .14, guides=guides if d == 0 else (), shade=(.018, .04, None)[d])
    bf = smooth_sheet(bumper_f, d, .43, -1.45, 97)
    br = smooth_sheet(bumper_r, d, .43, 1.45, 97)
    s.drop(bumper_f); s.drop(bumper_r); bf.drop(body); br.drop(body)
    add(open_arches((s, bf, br), arch, d))
    # ---- windows
    up = lambda P, N: (np.abs(P[:, 0]) > .42) & (P[:, 1] > .76) & (np.abs(N[:, 0]) > .22)
    fine = FINE[d]
    s.cut(seen(DLO, SIDE), 'dlo', up, 'body', fine)
    if d < 2:
        s.cut(seen(GLASS_F, SIDE), 'glass_f', up, 'dlo', fine)
        s.cut(seen(GLASS_R, SIDE), 'glass_r', up, 'dlo', fine)
    else:
        s.name('glass_f', lambda P, N: P[:, 1] > 0, 'dlo')
    front = lambda P, N: (P[:, 2] < -.1) & (N[:, 2] < -.25) & (P[:, 1] > .82)
    rear = lambda P, N: (P[:, 2] > 1.0) & (N[:, 2] > .25) & (P[:, 1] > .87)
    for poly, w, tag in ((WS, front, 'ws'), (RS, rear, 'rs')):
        f = seen(poly, FRONT, False)
        s.cut(f, tag, w, 'body', fine)
        if d < 2:
            s.cut(lambda P: f(P) + .017, tag + '_glass', w, tag, fine)
        else:
            s.name(tag + '_glass', lambda P, N: P[:, 1] > 0, tag)
    glazed = ['glass_f', 'glass_r', 'ws_glass', 'rs_glass']
    add([s.part(glazed, 'glass', .005 if d < 2 else 0)])
    if d < 2:
        add([s.rim(glazed, None, 'rubber', .042)])
        add(s.raised('dlo', 'trim', .0025)); add(s.raised(['ws', 'rs'], 'rubber', .002))
        if d == 0:
            gap_b = s.gap([(.454, .838), (.549, 1.288)], SIDE, up, width=.006, only='dlo', paint='trim', depth=.006); add(gap_b)
    # ---- shut lines
    if d == 0:
        gap = lambda line, view, where, **k: add(s.gap(line, view, where, **k))
        low_side = lambda P, N: (np.abs(N[:, 0]) > .3) & (np.abs(P[:, 0]) > .55) & (P[:, 1] > .24)
        gap(DOOR, SIDE, low_side)
        gap([(-.99, .278), (-.712, .278)], SIDE, low_side); gap([(.440, .278), (.99, .278)], SIDE, low_side)
        top = lambda P, N: (N[:, 1] > .35) & (P[:, 1] > .60)
        bonnet = rounded([(0, -.915), (.36, -.880), (.655, -.775), (.668, -1.1), (.655, -1.5), (.628, -1.80), (.608, -2.02)], [0, .5, .04, .5, .5, .5, 0], closed=False)
        gap(bonnet, TOP, top)
        back = lambda P, N: (N[:, 1] > .35) & (P[:, 2] > 1.5) & (P[:, 1] > .8)
        gap(rounded([(.60, 1.60), (.652, 1.74), (.648, 2.0), (.628, 2.26)], [0, .05, .3, 0], closed=False), TOP, back)
        tail = lambda P, N: (N[:, 2] > .4) & (P[:, 2] > 2.0)
        gap(rounded([(.629, .905), (.632, .740), (.276, .740), (.276, .49)], [0, .02, .02, 0], closed=False), FRONT, tail)
        flap = rounded([(1.578, .566), (1.738, .572), (1.722, .706), (1.576, .702)], .03)
        gap(np.concatenate([flap, flap[:1]]), SIDE, lambda P, N: (P[:, 0] > .5) & (N[:, 0] > .3), width=.0032)
    # ---- nose: a black panel with slats, twin upright grilles and four round lamps
    nose = lambda P, N: (N[:, 2] < -.3) & (P[:, 2] < -1.75)
    s.cut(seen(PANEL, FRONT, False), 'panel', nose, 'body', (.02, .06, .07)[d])
    zn = lambda x, y: -1.985 + .20 * x * x + .25 * np.abs(x) ** 6 + (.67 - y) * .15
    if d < 2:
        add([s.part('panel', 'gap', (0, 0, .05)), s.rim('panel', (0, 0, .05), 'trim')])
        n = 9 if d == 0 else 5
        for y in np.linspace(.522, .642, n):
            for sg in (-1, 1):
                h = np.sqrt(max(.081 ** 2 - (y - .577) ** 2, 0))
                for a, b in ((.150, .402 - h), (.402 + h, .572 - h), (.572 + h, .636 - .22 * (y - .522))) if h else ((.150, .636 - .22 * (y - .522)),):
                    if b - a > .008:
                        B.append(bar([(-.012, -.0035), (.010, -.0035), (.010, .0035), (-.012, .002)], [(sg * x, y, zn(x, y) + .020) for x in np.linspace(a, b, max(2, int((b - a) / .07) + 1))], 'grille', angle=30))
        for sg in (-1, 1):
            for x, r, back_ in ((.402, .066, .020), (.572, .066, .020)):
                z = zn(x, .578) + .012
                B.append(lathe([(r + .0085, -.030), (r + .0085, -.004), (r + .005, .0)], 32, 'trim', 40).turned(rot('y', 90)).moved((sg * x, .577, z)))
                add(round_lamp((sg * x, .577, z), r, .055, d))
            k = rounded([(.014, .492), (.120, .492), (.134, .655), (.128, .676), (.014, .680)], [.014, .018, .02, .02, .012], seg=4)
            path = [(sg * a, b, zn(a, b) - .018 - .010 * smooth(.6, .67, b)) for a, b in k]
            path = path + path[:2]
            B.append(bar([(-.004, -.006), (.004, -.006), (.005, .002), (.002, .006), (-.002, .006), (-.005, .002)], path, 'chrome', up=(0, 0, -1), angle=50, caps=False))
            wall = np.array(path)[:-1]
            m = len(wall)
            V = np.concatenate([wall + (0, 0, .004), wall + (0, 0, .05)])
            T = []
            for i in range(m - 1):
                T += [[i, i + 1, m + i + 1], [i, m + i + 1, m + i]]
            p = shaded(V, np.array(T), 'gloss_black', 40)
            B.append(p); q = p.flipped(); q.V = q.V + q.N * .0015; B.append(q)
            for x in np.linspace(.026, .122, 9 if d == 0 else 5):
                B.append(box((sg * x, .584, zn(x, .58) + .012), (.0045, .165, .030), 'grille', .001))
    else:
        add([s.part('panel', 'gap')])
        for sg in (-1, 1):
            for x in (.402, .572):
                add(round_lamp((sg * x, .577, zn(x, .577) - .004), .066, .05, d))
            B.append(box((sg * .072, .585, zn(.07, .58) - .006), (.115, .17, .012), 'chrome')); B.append(box((sg * .072, .585, zn(.07, .58) - .010), (.095, .15, .012), 'gap'))
    # ---- front bumper: strip, indicators, fog lamps, air intakes
    face = lambda P, N: (N[:, 2] < -.25) & (P[:, 2] < -1.8)
    if d < 2:
        ind = seen(rounded([(.480, .364), (.606, .364), (.606, .418), (.480, .418)], .006), FRONT)
        bf.cut(ind, 'ind', face, 'body', .03)
        bf.strip([(-.46, .430), (.46, .430)], FRONT, .019, 'strip', face, 'body', .03, False)
        bf.strip([(-2.04, .430), (-1.645, .430)], SIDE, .019, 'strip', lambda P, N: np.abs(N[:, 1]) < .6, 'body', .03, limit=lambda P: .640 - np.abs(P[:, 0]))
        add(bf.raised('strip', 'trim', .003))
        fog = seen(rounded([(.490, .250), (.632, .250), (.632, .326), (.490, .326)], .006), FRONT)
        bf.cut(fog, 'fogs', face, 'body', .03)
        holes = [[(-.165, .302), (-.060, .302), (-.060, .352), (-.165, .352)], [(-.050, .302), (.050, .302), (.050, .352), (-.050, .352)], [(.060, .302), (.165, .302), (.165, .352), (.060, .352)],
                 [(-.185, .222), (-.066, .222), (-.066, .258), (-.175, .258)], [(-.054, .222), (.054, .222), (.054, .258), (-.054, .258)], [(.066, .222), (.185, .222), (.175, .258), (.066, .258)],
                 [(-.375, .285), (-.300, .285), (-.300, .350), (-.375, .350)]]
        for h in holes:
            bf.cut(seen(rounded(h, .006, seg=3), FRONT, False), 'hole', face, 'body', .03)
        add([bf.part('hole', 'gap', (0, 0, .05)), bf.rim('hole', (0, 0, .05), 'trim')])
        for tag, mat, dep in (('fogs', 'fog', .045),):
            add([bf.rim(tag, (0, 0, .022), 'trim')])
            f = bf.part(tag, 'lens', .008); f.UV = f.V[:, :2].copy(); B.append(f)
            for sg in (-1, 1):
                b_ = bowl(sg * .561, .288, .074, .041, 0, .030, mat, d, power=9); b_.V[:, 2] += ahead(bumper_f, b_.V[:, 0], b_.V[:, 1], -2.3, -1.7) + .012; B.append(b_)
        for sg, mat in ((-1, 'amber_l'), (1, 'amber_r')):
            bf.name('ind' + mat, lambda P, N: P[:, 0] * sg > 0, 'ind')
            add([chamber(bf.part('ind' + mat, mat, .003), .543, .391, .063, .027), bf.rim('ind' + mat, (0, 0, .006), 'trim')])
    else:
        bf.cut(seen([(.480, .364), (.606, .364), (.606, .418), (.480, .418)], FRONT), 'ind', face, 'body', .06, count=2)
        for sg, mat in ((-1, 'amber_l'), (1, 'amber_r')):
            bf.name(mat, lambda P, N: P[:, 0] * sg > 0, 'ind'); add([chamber(bf.part(mat, mat), .543, .391, .063, .027)])
        bf.cut(seen([(-.18, .23), (.18, .23), (.18, .35), (-.18, .35)], FRONT, False), 'hole', face, 'body', .2); add([bf.part('hole', 'gap')])
        bf.cut(seen([(.490, .250), (.632, .250), (.632, .326), (.490, .326)], FRONT), 'fog', face, 'body', .06, count=2); add([bf.part('fog', 'fog')])
    add(plate((0, .396, -2.0625), .440, .098, 'plate_f', False, 3, True, d))
    # ---- tail lamps, plate recess
    tail = lambda P, N: (P[:, 2] > 2.05) & ((N[:, 2] > .3) | (np.abs(P[:, 0]) > .6))
    s.cut(lambda P: np.maximum(seen(LAMP_R, FRONT)(P), 2.128 - P[:, 2]), 'tl', tail, 'body', (.025, .06, .2)[d])
    for f, a, b in ((lambda P: np.abs(P[:, 0]) - .345, 'tl_rev', 'tl_red'), (lambda P: .590 - np.abs(P[:, 0]), 'tl_amb', None)):
        s.cut(f, a, tail, 'tl', .05 if d == 0 else .2)
    s.name('tl_l', lambda P, N: P[:, 0] < 0, 'tl_amb'); s.name('tl_r', lambda P, N: P[:, 0] > 0, 'tl_amb')
    # The red field has two chambers, one above the other.
    s.cut(lambda P: .660 - P[:, 1], 'tl_up', tail, 'tl', .05 if d == 0 else .2)
    for tag, mat, x, y, w, h in (('tl', 'tail', .4675, .622, .1225, .038), ('tl_up', 'tail', .4675, .697, .1225, .037), ('tl_rev', 'reverse', .314, .659, .031, .075),
                                 ('tl_l', 'amber_l', .695, .659, .105, .075), ('tl_r', 'amber_r', .695, .659, .105, .075)):
        add([chamber(s.part(tag, mat, (.003, 0, 0)[d]), x, y, w, h)])
    if d == 0:
        add([s.rim(['tl', 'tl_up', 'tl_rev', 'tl_l', 'tl_r'], None, 'trim', .006)])
        for x in (.345, .590):
            for sg in (-1, 1):
                B.append(box((sg * x, .659, zt(x) - .003), (.0022, .146, .004), 'smoke'))
    s.cut(seen(rounded([(-.268, .556), (.268, .556), (.268, .724), (-.268, .724)], .010), FRONT, False), 'rec', tail, 'body', .05)
    if d < 2:
        add([s.part('rec', 'paint', .016), s.rim('rec', (0, 0, -.016), 'paint')])
    else:
        add([s.part('rec', 'paint')])
    add(plate((0, .634, 2.2085), .520, .112, 'plate_r', True, 0, True, d))
    if d == 0:
        B.append(box((0, .735, 2.214), (.16, .018, .026), 'trim', .004))
        B.append(lathe([(.011, 0), (.010, .003), (0, .0035)], 14, 'chrome', 40).turned(rot('y', -90)).moved((0, .775, 2.2165)))
    # ---- rear bumper: strip, cut-out and pipes
    rear_face = lambda P, N: np.abs(N[:, 1]) < .5
    br.trace([(-.9, .450), (.9, .450)], FRONT, lambda P, N: rear_face(P, N) & (P[:, 2] > 1.55), 'body', (.04, .1, .2)[d], False)
    br.cut(lambda P: np.maximum(np.abs(P[:, 1] - .450) - .010, 1.628 - P[:, 2]), 'strip', rear_face, 'body', (.04, .1, .2)[d])
    add(br.raised('strip', 'trim', .003) if d < 2 else [br.part('strip', 'trim')])
    notch = seen(rounded([(-.560, .15), (-.365, .15), (-.385, .268), (-.540, .268)], [0, 0, .03, .03]), FRONT, False)
    br.cut(notch, 'notch', lambda P, N: (P[:, 2] > 2.0) & (P[:, 0] < 0), 'body', .03 if d == 0 else .1)
    add([br.part('notch', 'gap', (0, 0, -.10)), br.rim('notch', (0, 0, -.10), 'paint')])
    for x in (-.497, -.428):
        add(tailpipe((x, .212, 2.262), .0275, .30, d))
    # ---- paint, belly
    add(belly((s, bf, br), d))
    if d < 2:
        fw, fr = seen(WS, FRONT, False), seen(RS, FRONT, False)
        holes = [(seen(GLASS_F, SIDE), up), (seen(GLASS_R, SIDE), up), (lambda P: fw(P) + .017, front), (lambda P: fr(P) + .017, rear)]
        add(lining(F, holes, arch, d, lambda c: (c[:, 1] > .42) & (c[:, 2] > -.80) & (c[:, 2] < 1.62) & ~((c[:, 1] < .93) & (c[:, 2] > 1.45)) & ~((c[:, 1] < .84) & (np.abs(c[:, 0]) < .60))))
    # ---- parts bolted on
    if d < 2:
        w = [wing(d)]
        m = Shell(mirror, (-1.0, .8, -.60), (1.0, 1.05, -.36), .03, tol, lmin)
        m.cut(lambda P: rbox(np.stack([np.abs(P[:, 0]), P[:, 1], P[:, 2]], 1), (.800, .915, -.42), (.082, .046, .05), .018), 'glass', lambda P, N: N[:, 2] > .5, fine=.02)
        w += [m.part('body', 'paint'), m.part('glass', 'mirror', .006), m.rim('glass', (0, 0, -.006), 'trim')]
        add(w)
    else:
        add([wing(d), solid(mirror, (-1.0, .8, -.60), (1.0, 1.05, -.36), .05, 'paint', .006, .05)])
    for a in both(handle((side_w(np.array([.384]), np.array([.742]))[0] - .006, .742, .384), .158, .044, .012, 'gloss_black', d, 14)):
        B.append(a)
    if d == 0:
        for sg in (-1, 1):
            x = side_w(np.array([-.84]), np.array([.505]))[0]
            B.append(box((sg * (x - .001), .505, -.845), (.018, .034, .118), 'gloss_black', .004)); B.append(box((sg * (x + .006), .502, -.850), (.010, .018, .085), 'amber_l' if sg < 0 else 'amber_r', .003))
            B.append(lathe([(.011, 0), (.010, .003), (0, .0035)], 12, 'steel', 40).moved((side_w(np.array([.43]), np.array([.675]))[0] - .0005, .672, .43)) if sg > 0 else lathe([(.011, 0), (.010, .003), (0, .0035)], 12, 'steel', 40).moved((side_w(np.array([.43]), np.array([.675]))[0] - .0005, .672, .43)).mirrored())
        g = lambda x, y: (x, y, -.862 + (y - .885) * 1.30 + .40 * x * x - .002)
        lift = (0, .61, -.79)
        add(wiper(g(-.58, .925), g(-.05, .945), (-.16, .902, -.875), lift, d)); add(wiper(g(.02, .940), g(.50, .925), (.36, .896, -.835), lift, d))
        add(antenna((.0, 1.352, -.18), .40, 58, d))
    # ---- wheel wells, underside, inside
    for sz in (-WB, WB):
        inner = both(well(ARCH + .012, ARCH_Y, sz, .47, lambda P: np.minimum(body(P), np.minimum(bumper_f(P), bumper_r(P))), d))
        add(inner); add([w.flipped() for w in inner] if d < 2 else [])        # seen from across the car as well
    add(underbody(d, -2.0, 2.2, .175, -.46, 2.2, (-WB, WB)))
    if d < 2:
        add(cabin(F, .27, -.76, 1.45, .80, .64, d))
        add(cowl(lambda x, y: -.862 + (y - .885) * 1.30 + .40 * x * x, .876, -.45, .60, d))
        add(dashboard(.885, -.50, 1.26, -.36, d, .30))
        for x in (-.36, .36):
            add(seat(x, .47, .28, d, 'cloth'))
        add(bench(.50, 1.05, 1.16, d, 'cloth'))
        add(shelf(F, 0.937, 1.24, 0.57, d))
        add(steering_wheel((-.36, .855, -.32), .185, 22, d))
        B.append(box((0, .872, 1.38), (1.18, .02, .42), 'cloth'))
        if d == 0:
            B.append(box((0, 1.225, -.25), (.24, .06, .02), 'trim', .008))
    else:
        B.append(box((0, .6, .2), (1.2, .5, 1.8), 'gap'))
    face_f, face_r = .092, .092
    wheel = lambda out: lattice_wheel(TYRE, .205, .1905, out, d, 20)
    N = {'body': [p for p in B if p is not None and len(p.T)], 'wheel_f': wheel(face_f), 'wheel_r': wheel(face_r)}
    if d < 2:
        N['wheel_f'] += disc(.140, .030, d); N['wheel_r'] += disc(.141, .030, d)
    if d == 0:
        N['hub_f'] = [caliper(.140, .030, 0)]; N['hub_r'] = [caliper(.141, .030, 0)]
    facts = {
        'real': [4.345, 1.680, 1.370, 2.562], 'half_width': .845, 'half_width_mirrors': .905, 'height': 1.365, 'fog_colour': '#eceade',
        'wheels': {'radius': TYRE, 'half_track_f': .712, 'half_track_r': .718, 'front_z': -WB, 'rear_z': WB},
        'headlights': [.487, .577, -1.99], 'plate_front': [0, .396, -2.065, 3], 'plate_rear': [0, .634, 2.211, 0], 'plate_size': [.52, .112], 'plate_size_front': [.44, .098],
        'exhausts': [[-.497, .212, 2.262], [-.428, .212, 2.262]], 'nose': -2.055, 'tail': 2.277,
    }
    return N, facts


def zt(x):
    return 2.222 - .05 * x * x
