"""Steps every body goes through: wheel arches, windows, shut lines, belly, lining. A car's own file says where."""
import numpy as np
from shape import *
from mesh import *

DETAIL = ((.0016, .013, .055), (.004, .025, .07), (.012, .07, .10))       # tolerance, shortest side, first grid, by level
FINE = (.03, .08, .2)                                                      # how finely edges are cut, by level


def smooth_sheet(F, d, y, z, reach, **k):
    """A bumper (see Shell.swept): in rows from close up, coarser further away. turn: see there, for the near version."""
    turn = (k.pop('turn', .10), .24, .6)[d]
    return Shell.swept(F, y, (0, z), reach, turn=turn, longest=((.05, .10), (.09, .16), (.2, .3))[d], shade=.018 if d == 0 else None, **k)


def circle_arch(r, y0, front, back, inner=.50):
    """The field inside the wheel openings: round above the axle, straight down below it."""
    def f(P):
        z = P[:, 2]
        dz = np.minimum(np.abs(z - front), np.abs(z - back))
        return np.maximum(np.hypot(dz, np.maximum(P[:, 1] - y0, 0)) - r, inner - np.abs(P[:, 0]))
    return f


def low_arch(half, top, y0, z0, inner=.50, square=2.4):
    """An opening lower and flatter than a circle. half: half its width, top: height of its highest point."""
    def f(P):
        a, b = np.abs(P[:, 2] - z0) / half, np.maximum(P[:, 1] - y0, 0) / (top - y0)
        return np.maximum(((a ** square + b ** square) ** (1 / square) - 1) * half, inner - np.abs(P[:, 0]))
    return f


def open_arches(shells, arch, d, lip=.034, inner=.60):
    """Cuts the wheel openings and folds their edge inwards, by lip (metres, or a function of the place)."""
    out = []
    for q in shells:
        q.cut(arch, drop=True, fine=FINE[d])
        if d == 2:
            continue
        edge = walls(q.V, q.T, q.L == q.L, lambda P, N: np.stack([-np.sign(P[:, 0]) * (lip(P) if callable(lip) else lip), 0 * P[:, 1], 0 * P[:, 2]], 1), 'paint', q.F, True)
        # Only the round of the arch gets a lip, not the edges where bumper and body meet.
        T = edge.V[edge.T]
        edge.T = edge.T[(np.abs(arch(edge.V))[edge.T].max(1) < .03) & (np.abs(T[:, :, 0]).min(1) > inner)]
        out.append(edge)
    return out


def belly(shells, d, below=.25, facing=-.70, dark=None, fine=None):
    """What faces the road is not painted. dark: the label of a lower part that is unpainted plastic."""
    out = []
    for q in shells:
        q.cut(lambda P: unit(gradient(q.F, P))[:, 1] - facing, 'belly', lambda P, N: P[:, 1] < below, ['body', dark] if dark else 'body', fine=fine or (.05, .1, .3)[d])
        if dark and (q.L == dark).any():
            out.append(q.part(dark, 'trim'))
        out += [q.part('body', 'paint'), q.part('belly', 'under')]
    return out


def lining(F, holes, arch, d, keep, depth=.030, lo=(-1.1, .05, -2.5), hi=(1.1, 1.6, 2.6), grid=(.06, .003, .04)):
    """The shell seen from inside: roof lining, pillars, door panels. holes: [(field, where), ...] of the windows.
    keep(centres) says which part of the shell belongs to the cabin. lo, hi: a box round the body."""
    i = Shell(lambda P: F(P) + depth, lo, hi, *grid, .2)
    out = lambda P: P + unit(gradient(F, P)) * depth        # openings lie straight behind those outside
    for f, where in holes:
        i.cut(lambda P: f(out(P)), 'open', where, fine=.05)
    i.cut(lambda P: arch(P) - .03, 'open', fine=.06)
    c = i.centres()
    k = (i.L == 'body') & keep(c)
    return [i._piece(k & w, m).flipped() for m, w in (('headlining', c[:, 1] > .95), ('dash', c[:, 1] <= .95))]
