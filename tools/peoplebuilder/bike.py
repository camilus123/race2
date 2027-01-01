"""The bikes people ride through the city: an upright city bike with mudguards, rack, lamp, chain guard and basket.
Zero is on the ground half-way between the wheels, +z ahead. What turns says so: part 1 front wheel, 2 rear wheel,
3 cranks, 4 and 5 the pedals, which stay level; `hub` is what it turns about."""
import numpy as np
from props import Shape, unit
from bake import CRANK, CRANK_LONG, GRIPS, PEDAL_OUT, SADDLE
R, FRONT, REAR = .335, np.array([0, .335, .55]), np.array([0, .335, -.53])
OWN, DARK, STEEL, SEAT = (-1, 0, 0), (.06, .06, .065), (.55, .56, .58), (.20, .12, .07)
V = lambda *a: np.array(a, float)


def ring(s, hub, r, half, thick, col, n, sides=6, a0=0, a1=2 * np.pi):
    at = lambda k, j: (lambda a, b: (hub + V(0, np.cos(a), np.sin(a)) * (r + np.cos(b) * thick) + V(np.sin(b) * half, 0, 0), V(np.sin(b), np.cos(a) * np.cos(b), np.sin(a) * np.cos(b))))(a0 + (a1 - a0) * k / n, j * 2 * np.pi / sides)
    for k in range(n):
        for j in range(sides):
            q = [at(k, j), at(k + 1, j), at(k + 1, j + 1), at(k, j + 1)]
            s.face(np.array([c[0] for c in q]), np.array([unit(c[1]) for c in q]), col)


def box(s, c, h, col):
    for i in range(3):
        for w in (1, -1):
            d = np.zeros(3); d[i] = w
            u, v = np.roll([1.0, 0, 0], (i + 1) % 3), np.roll([1.0, 0, 0], (i + 2) % 3)
            s.face(np.array([c + d * h + u * h * a + v * h * b for a, b in ((-1, -1), (-1, 1), (1, 1), (1, -1))]), d, col)


def bike(fine=True):
    parts = []
    n, m = (28, 6) if fine else (12, 4)
    def part(k, hub, s): parts.append((k, hub, *s.done()))
    for k, hub in ((1, FRONT), (2, REAR)):
        s = Shape()
        ring(s, hub, R - .018, .019, .018, DARK, n, m)
        ring(s, hub, R - .045, .011, .010, STEEL, n, 4)
        s.rod(hub - V(.035, 0, 0), hub + V(.035, 0, 0), .02, .02, STEEL, m)
        for i in range(18 if fine else 6):
            a = i * 2 * np.pi / (18 if fine else 6)
            s.rod(hub + V(.025 * (-1) ** i, 0, 0), hub + V(0, np.cos(a), np.sin(a)) * (R - .05), .0014 if fine else .002, .0014 if fine else .002, STEEL, 3)
        part(k, hub, s)
    s = Shape()
    j = 8 if fine else 4
    head_top, head_low = V(0, .93, .36), V(0, .70, .43)
    seat = SADDLE - V(0, .07, 0)
    lug = CRANK + (seat - CRANK) * .62
    s.rod(head_low, CRANK, .019, .019, OWN, j)                      # low step-through frame
    s.rod(head_low + V(0, .07, -.02), CRANK + (seat - CRANK) * .30, .016, .016, OWN, j)
    s.rod(CRANK, lug, .017, .017, OWN, j)
    s.rod(lug, seat, .013, .013, STEEL, j)
    s.rod(head_low - (head_top - head_low) * .05, head_top, .021, .021, OWN, j)
    for x in (-1, 1):
        s.rod(CRANK + V(.02 * x, 0, 0), REAR + V(.055 * x, 0, 0), .010, .009, OWN, j)
        s.rod(lug + V(.012 * x, 0, 0), REAR + V(.055 * x, 0, 0), .008, .008, OWN, j)
        s.rod(head_low + V(.05 * x, -.02, .005), FRONT + V(.052 * x, 0, 0), .012, .009, OWN, j)
        s.rod(REAR + V(.06 * x, .02, 0), REAR + V(.07 * x, .40, -.04), .005, .005, DARK, 4)
        s.rod(V(.06 * x, .735, -.30), V(.06 * x, .735, -.78), .006, .006, DARK, 4)
        # handlebars swept back
        g = GRIPS * (x, 1, 1)
        s.rod(head_top + V(0, .10, .02), head_top + V(.16 * x, .13, .06), .011, .011, STEEL, j)
        s.rod(head_top + V(.16 * x, .13, .06), g + V(-.02 * x, .005, .13), .011, .011, STEEL, j)
        s.rod(g + V(-.02 * x, .005, .13), g + V(0, 0, .05), .011, .011, STEEL, j)
        s.rod(g + V(0, 0, .05), g - V(0, .008, .08), .016, .016, DARK, j)
    s.rod(head_low + V(-.055, -.02, .005), head_low + V(.055, -.02, .005), .014, .014, OWN, j)
    s.rod(head_top, head_top + V(0, .10, .02), .013, .013, STEEL, j)
    for z in (-.36, -.50, -.64, -.78):
        s.rod(V(-.06, .735, z), V(.06, .735, z), .005, .005, DARK, 4)
    ring(s, FRONT, R + .022, .028, .005, OWN, n // 2, 4, -1.9, .75)
    ring(s, REAR, R + .022, .028, .005, OWN, n // 2, 4, -2.0, .95)
    # saddle
    for a, b, r0, r1 in ((V(0, .955, -.40), V(0, .965, -.30), .085, .07), (V(0, .965, -.30), V(0, .960, -.13), .07, .022)):
        k = len(s.c)
        s.rod(a, b, r0, r1, SEAT, 10 if fine else 6)
        for i in range(k, len(s.c)):
            s.c[i] = s.c[i] * (1, .38, 1) + V(0, .96 * .62, 0)
    s.face(np.array([V(np.cos(q) * .085, .958 + np.sin(q) * .032, -.40) for q in np.arange(10) * np.pi / 5]), V(0, 0, -1), SEAT)
    # chain guard, lamps, basket
    box(s, (CRANK + REAR) / 2 + V(-.055, .035, .02), V(.008, .05, .22), OWN)
    box(s, V(0, .80, .50), V(.03, .03, .025), DARK); box(s, V(0, .80, .528), V(.024, .024, .004), (.85, .85, .80))
    box(s, V(0, .68, -.82), V(.035, .02, .012), (.55, .03, .03))
    b0, b1 = V(0, .84, .61), V(0, 1.06, .63)
    for lo, hi in ((0, .03), (.10, .12), (.20, .23)):
        w = .14 + .03 * lo / .2
        for d, h in ((V(0, 0, 1), V(w, 0, 0)), (V(1, 0, 0), V(0, 0, w * .8))):
            for sg in (1, -1):
                o = b0 + d * sg * (w * .8 if d[2] else w)
                for side in (1, -1):
                    s.face(np.array([o - h + V(0, lo, 0), o + h + V(0, lo, 0), o + h + V(0, hi, 0), o - h + V(0, hi, 0)]), d * sg * side, DARK)
    for sg in (1, -1):
        for x in np.linspace(-.14, .14, 7 if fine else 3):
            s.rod(b0 + V(x, 0, .115 * sg), b0 + V(x * 1.15, .22, .135 * sg), .003, .003, DARK, 3)
    s.face(np.array([b0 + V(-.14, 0, -.11), b0 + V(.14, 0, -.11), b0 + V(.14, 0, .11), b0 + V(-.14, 0, .11)]), V(0, -1, 0), DARK)
    s.face(np.array([b0 + V(-.14, .002, -.11), b0 + V(.14, .002, -.11), b0 + V(.14, .002, .11), b0 + V(-.14, .002, .11)]), V(0, 1, 0), DARK)
    part(0, V(0, 0, 0), s)
    s = Shape()
    ring(s, CRANK - V(.045, 0, 0), .085, .003, .006, STEEL, n // 2, 4)
    for x in (1, -1):
        s.rod(CRANK + V(0, 0, 0), CRANK + V(.07 * x, 0, 0), .014, .014, STEEL, m)
        s.rod(CRANK + V(.07 * x, 0, 0), CRANK + V(.08 * x, CRANK_LONG * x, 0), .010, .008, STEEL, 4)
    part(3, CRANK, s)
    for k, x in ((4, 1), (5, -1)):
        s = Shape()
        box(s, CRANK + V(PEDAL_OUT * x, CRANK_LONG * x, 0), V(.045, .011, .04), DARK)
        part(k, CRANK, s)
    out = [[], [], [], [], [], []]
    for k, hub, c, nn, col, t in parts:
        b = sum(len(x) for x in out[0])
        out[0].append(c); out[1].append(nn); out[2].append(np.array(col, float)); out[3].append(t + b)
        out[4].append(np.full(len(c), float(k))); out[5].append(np.tile(hub[1:], (len(c), 1)))
    return [np.concatenate(x) for x in out]
