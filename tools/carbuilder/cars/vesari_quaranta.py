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
wide = spline([(-2.2, .862), (-1.9, .893), (-1.55, .904), (-1.2, .912), (-.83, .922), (-.3, .930), (.3, .937), (.6, .950), (.85, .962), (1.2, .985), (1.55, .966), (1.8, .930), (2.06, .892)])
deck = spline([(-2.25, .330), (-2.19, .384), (-2.137, .425), (-2.0, .496), (-1.893, .548), (-1.598, .660), (-1.40, .713), (-1.15, .765), (-.95, .794), (-.75, .788), (-.45, .752), (0, .755), (.5, .776), (1.0, .792), (1.5, .800), (1.8, .796), (2.06, .788)])
roof = spline([(-.5, 1.03), (-.25, 1.102), (.05, 1.120), (.30, 1.124), (.52, 1.117), (.70, 1.096), (.95, 1.045), (1.2, .978), (1.5, .890), (1.75, .825), (2.0, .775)])
_rf, _rr = low_arch(HALF_F, TOP_F, ARCH_Y, -WB + .012, square=2.1), low_arch(HALF_R, TOP_R, ARCH_Y, WB - .010, square=2.1)
SEAM_F, SEAM_R, CREASE = .388, .482, .466


def lean(z, y):
    u = smax(y - .52, 0 * y, .06)
    return (.10 + .05 * smooth(.3, 1.2, z)) * u + .10 * np.maximum(.20 - y, 0) ** 2


def body(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    w = wide(z) - lean(z, y)
    crest = .046 * smooth(-1.62, -1.02, z) * smooth(-.58, -.80, z) * smooth(.36, .60, x)
    top = deck(z) + crest - .05 * np.maximum(x - .45, 0) ** 2
    r = .20 - .06 * smooth(-1.0, -.4, z) - .04 * smooth(.3, .9, z)
    f = smax((x - w) * .98, (y - top) * .92, r)
    nose = -2.225 + .035 * smooth(.10, .40, y) + .06 * x ** 2 + .16 * x ** 8 + .045 * np.exp(-((y - SEAM_F + .02) / .05) ** 2) * 0
    f = smax(f, (nose - z) * .96, .24 - .20 * smooth(.45, .36, y) * smooth(.60, .30, x))
    f = smax(f, (z - 2.066 + .05 * x ** 6) * .98, .035)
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
    vent = np.maximum(vent, np.maximum(y - .765, .150 - y))
    f = smax(f, -vent, .006)
    t = (z + 1.605) / .205
    naca = np.maximum(deck(z) - .038 * np.clip(t, 0, 1) - y, np.maximum(np.abs(x - .272) - .004 - .048 * np.clip(t, 0, 1) ** 1.3, np.maximum(-1.605 - z, z + 1.400)))
    return smax(f, -naca, .006)


def wing(P):
    """The rear wing: two uprights that carry the sides on upwards, and the blade between them, in one piece."""
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    out = .892 - .128 * np.maximum(y - .52, 0) - .30 * np.maximum(y - .90, 0) ** 2 - x
    out = -out - .02 * smooth(2.0, 1.6, z) * 0
    thick = pline([(.70, .110), (.80, .092), (.90, .075), (1.0, .062), (1.11, .052)])(y)
    front = spline([(.74, 1.40), (.79, 1.50), (.83, 1.60), (.90, 1.682), (1.0, 1.757), (1.095, 1.822), (1.15, 1.86)])(y)
    rear = 2.052 - .02 * (y - .8) - .10 * np.maximum(y - 1.02, 0)
    f = smax(np.abs(out + thick / 2) - thick / 2, smax((front - z) * .8, z - rear, .02), .030)
    f = smax(f, np.maximum(y - 1.113, .60 - y), .030)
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
LAMP = rounded([(.515, -2.145), (.741, -2.040), (.787, -1.843), (.525, -1.893)], [.016, .05, .016, .016])
LID = rounded([(.523, -1.840), (.800, -1.800), (.837, -1.584), (.535, -1.575)], .012)


def arch(P):
    return np.where(P[:, 2] < 0, _rf(P), _rr(P))


def mirror(P):
    x, y, z = np.abs(P[:, 0]), P[:, 1], P[:, 2]
    front = np.clip((-.545 - z) / .105, 0, 1)
    a = np.abs(np.stack([(x - .915) / (.088 - .012 * front ** 2), (y - .820) / (.054 - .008 * front ** 2)], 1))
    f = smax(((a ** 3.0).sum(1) + front ** 3) ** (1 / 3) * .054 - .054, z + .545, .012)
    arm = capsule(P * [1, 1, 1] if False else np.stack([x, y, z], 1), (.760, .722, -.575), (.870, .800, -.585), .021)
    return smin(f, arm, .025)


def build(d):
    """d: 0 near, 1 middle, 2 far. Returns {node: [pieces]} and the facts the game needs."""
    tol, lmin, cell = DETAIL[d]
    B = []
    add = B.extend
    fine = FINE[d]
    shell = lambda P: smin(body(P), house(P), .025)
    F = shell
    s = Shell(F, (-1.05, .05, -2.35), (1.05, 1.2, 2.2), cell, tol, lmin, .14, shade=(.018, .04, None)[d])
    add(open_arches((s,), arch, d))
    B.append(solid(mirror, (.70, .68, -.70), (1.03, .90, -.52), .03, 'paint', .001, .01)); B.append(B[-1].mirrored())
    add(belly((s,), d, .30)); add([s.part('body', 'paint')])
    N = {'body': [p for p in B if p is not None and len(p.T)], 'wheel_f': star_wheel_(d, True), 'wheel_r': star_wheel_(d, False)}
    return N, {
        'real': [4.358, 1.970, 1.124, 2.450], 'half_width': .985, 'half_width_mirrors': 1.00, 'height': 1.124, 'fog_colour': '#ffffff',
        'wheels': {'radius': TYRE, 'radius_rear': TYRE_R, 'half_track_f': .797, 'half_track_r': .803, 'front_z': -WB, 'rear_z': WB},
        'headlights': [.67, .72, -1.70], 'plate_front': [0, .20, -2.24, 0], 'plate_rear': [0, .671, 2.07, 0], 'plate_size': [.52, .11],
        'exhausts': [[-.08, .342, 2.09], [.08, .342, 2.09]], 'nose': -2.25, 'tail': 2.07,
    }


def star_wheel_(d, front):
    return [tyre(TYRE if front else TYRE_R, .245 if front else .335, .2159, d)]
