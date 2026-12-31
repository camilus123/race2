"""The CAT's body as one distance field, in centimetres of an ordinary cat: x right, y up, forward is -z, the ground is y = 0.
Everything else (mesh, fur, colours, bones) is worked out from it. The game draws it SCALE metres to the centimetre."""
import math
import numpy as np
from numba import njit, prange

# The head has its own frame: origin in the middle of the skull.
HEAD = np.array([0.0, 30.6, -20.6])
EYE = np.array([2.08, 0.42, -2.72])       # of the right eye, in the head's frame
EYE_R = 1.14
# Where the tail runs, and how thick it is.
TAIL = np.array([[0, 23.2, 15.5], [0, 22.0, 19.5], [0.1, 18.3, 23.0], [0.4, 14.0, 25.8], [0.9, 10.3, 29.2], [1.6, 8.3, 33.3], [2.4, 8.4, 37.6], [3.1, 10.6, 41.2], [3.5, 14.2, 43.2]], float)
TAIL_R = np.array([2.5, 1.95, 1.75, 1.68, 1.66, 1.66, 1.64, 1.56, 1.2])
_t = np.linspace(0, len(TAIL) - 1, 33)
from scipy.interpolate import CubicSpline
TAIL = CubicSpline(np.arange(len(TAIL)), TAIL)(_t); TAIL_R = np.interp(_t, np.arange(len(TAIL_R)), TAIL_R)
# Each leg: where its joints are (hip or shoulder, elbow or knee, wrist or hock, ankle over the paw) and how thick there.
LEGS = np.array([
    [[3.7, 17.0, -11.8], [4.1, 11.6, -10.4], [3.7, 5.2, -11.7], [3.7, 1.9, -12.4]],         # front right
    [[-3.7, 17.0, -12.2], [-4.1, 11.6, -11.6], [-3.6, 5.2, -13.9], [-3.6, 1.9, -14.7]],     # front left
    [[3.6, 17.5, 11.5], [4.5, 11.8, 9.2], [4.1, 6.8, 14.6], [4.1, 2.0, 13.4]],              # hind right
    [[-3.6, 17.5, 11.5], [-4.5, 11.6, 6.8], [-4.1, 6.6, 11.0], [-4.1, 2.0, 9.4]],           # hind left
], float)
LEG_R = np.array([[4.0, 3.1, 2.25, 2.0], [4.0, 3.1, 2.25, 2.0], [5.4, 4.1, 2.05, 1.85], [5.4, 4.1, 2.05, 1.85]])
PAWS = np.array([[3.75, 0.0, -14.0, 0.05], [-3.65, 0.0, -16.3, -0.05], [4.25, 0.0, 12.2, 0.08], [-4.25, 0.0, 8.1, -0.08]])     # x, y, z, turned out


LONGER = 2.4
LARGER = 0.12
def stretch(p):
    """The body is modelled on short legs; this makes them longer. Hands back the places and how much the height is stretched there."""
    t = np.clip((p[:, 1] - 2.5) / 10.0, 0, 1); q = p.copy(); q[:, 1] += LONGER * t * t * (3 - 2 * t)
    s = 1 + LONGER * 6 * t * (1 - t) / 10.0
    # And the head larger, growing from where it sits on the neck.
    a = (p - HEAD) @ np.array([0.0, -0.80, 0.60]); w = np.clip((7.5 - a) / 7.0, 0, 1); w = w * w * (3 - 2 * w) * (np.linalg.norm(p - HEAD, axis=1) < 16)
    q += (p - (HEAD + [0, -2.6, 3.2])) * (LARGER * w)[:, None]
    return q, s


@njit(cache=True, fastmath=True)
def smin(a, b, k):
    h = max(k - abs(a - b), 0.0) / k
    return min(a, b) - h * h * h * k / 6.0


@njit(cache=True, fastmath=True)
def smax(a, b, k):
    return -smin(-a, -b, k)


@njit(cache=True, fastmath=True)
def ball(x, y, z, cx, cy, cz, rx, ry, rz):
    x -= cx; y -= cy; z -= cz
    a = math.sqrt((x / rx) ** 2 + (y / ry) ** 2 + (z / rz) ** 2)
    b = math.sqrt((x / rx ** 2) ** 2 + (y / ry ** 2) ** 2 + (z / rz ** 2) ** 2)
    return a * (a - 1.0) / b if b > 1e-6 else -min(rx, ry, rz)


@njit(cache=True, fastmath=True)
def cone(x, y, z, a, b, ra, rb):
    """A limb: a capsule that goes from one thickness to another."""
    dx = b[0] - a[0]; dy = b[1] - a[1]; dz = b[2] - a[2]
    px = x - a[0]; py = y - a[1]; pz = z - a[2]
    t = (px * dx + py * dy + pz * dz) / (dx * dx + dy * dy + dz * dz)
    t = min(max(t, 0.0), 1.0)
    qx = px - dx * t; qy = py - dy * t; qz = pz - dz * t
    return math.sqrt(qx * qx + qy * qy + qz * qz) - (ra + (rb - ra) * t)


@njit(cache=True, fastmath=True)
def paw(x, y, z, p):
    c = math.cos(p[3]); s = math.sin(p[3])
    x -= p[0]; z -= p[2]
    x, z = c * x + s * z, -s * x + c * z
    d = ball(x, y, z, 0, 1.35, 0.9, 2.15, 1.55, 2.5)
    # Four toes side by side, the middle two further forward.
    for i in range(4):
        u = i - 1.5
        tz = -1.05 + 0.42 * abs(u) ** 1.6
        d = smin(d, ball(x, y, z, u * 1.12, 1.12, tz, 0.80, 1.12, 1.6), 0.34)
    return smax(d, -y, 0.25)


@njit(cache=True, fastmath=True)
def ear(x, y, z, inner):
    """The right ear in the head's frame: a hollow leaf that opens forward and out."""
    # Its own frame: u across, v up to the tip, w the way it opens.
    x -= 2.75; y -= 2.35; z -= 0.35
    a = -0.34; c = math.cos(a); s = math.sin(a)                 # leans outwards
    x, y = c * x + s * y, -s * x + c * y
    a = 0.50; c = math.cos(a); s = math.sin(a)                  # turned out
    x, z = c * x + s * z, -s * x + c * z
    a = -0.10; c = math.cos(a); s = math.sin(a)                 # leans forward
    y, z = c * y + s * z, -s * y + c * z
    H = 5.0
    v = min(max(y / H, 0.0), 1.0)
    half = 2.35 * (1.0 - v ** 1.55) ** 0.80 + 0.03
    deep = 1.55 * (1.0 - v) ** 0.75 + 0.05
    # A cup: half of an elliptic cone behind the opening.
    r = math.sqrt((x / half) ** 2 + (z / deep) ** 2)
    out = (r - 1.0) * min(half, deep) * 0.8
    out = max(out, y - H)
    out = max(out, -z - 0.25)
    if inner:
        return out + 0.24
    hollow = max((r - 1.0) * min(half, deep) * 0.8 + 0.24, -(y - 0.7))
    return smax(max(out, -y - 2.0), -hollow, 0.10)


@njit(cache=True, fastmath=True)
def lid_gap(x, y, z):
    """Where the lids of the right eye are open (below 0), in the head's frame; measured across the way the eye looks."""
    x -= 2.08; y -= 0.42; z -= -2.72
    a = 0.20; c = math.cos(a); s = math.sin(a)                  # the eye looks a little outwards
    u = c * x + s * z; w = -s * x + c * z
    a = 0.27; c = math.cos(a); s = math.sin(a)                  # its outer corner lies higher
    u, y = c * u + s * y, -s * u + c * y
    if w > 0.0: return 9.0
    u /= 0.90; y = (y + 0.06) / 0.80
    # Two arcs that meet in the corners: the upper one is the rounder.
    u += 0.02
    upper = math.sqrt(u * u + (y + 0.62) ** 2) - 1.31
    lower = math.sqrt((u - 0.05) ** 2 + (y - 0.40) ** 2) - 1.17
    return smax(upper, lower, 0.12) * 0.85


@njit(cache=True, fastmath=True)
def head(x, y, z):
    """In the head's frame, both halves alike."""
    X = x; x = math.sqrt(x * x + 0.0004)
    d = ball(x, y, z, 0, 0.75, 0.75, 3.75, 3.35, 3.95)                         # skull
    d = smin(d, ball(x, y, z, 0, 1.55, -1.35, 2.75, 2.15, 2.5), 1.2)           # forehead
    d = smin(d, ball(x, y, z, 2.75, -1.05, -0.65, 2.15, 2.45, 2.65), 1.5)      # cheeks
    d = smin(d, ball(x, y, z, 0, -2.15, -1.7, 2.25, 1.65, 2.9), 1.2)           # jaw
    d = smin(d, cone(x, y, z, np.array((0.0, 1.1, -2.9)), np.array((0.0, -0.62, -4.95)), 1.15, 0.66), 0.9)      # bridge of the nose
    d = smin(d, ball(x, y, z, 2.15, 0.55, -1.75, 1.95, 1.75, 1.75), 0.9)       # round the eye
    d = smin(d, ball(x, y, z, 1.75, 1.50, -2.55, 1.45, 0.62, 0.95), 0.7)       # brow
    d = smin(d, ball(x, y, z, 1.75, -1.0, -2.95, 1.15, 0.95, 1.2), 1.0)       # below the eye
    d = smin(d, ball(x, y, z, 1.75, -1.9, -2.5, 1.25, 1.1, 1.6), 1.0)          # behind the corner of the mouth
    # The eye sits in a hollow, and the lids lie on the ball.
    ex = x - EYE[0]; ey = y - EYE[1]; ez = z - EYE[2]
    e = math.sqrt(ex * ex + ey * ey + ez * ez)
    d = smax(d, -(math.sqrt((ex + 0.62) ** 2 + (ey + 0.10) ** 2 + (ez + 0.95) ** 2) - 0.62), 0.55)    # the hollow at the inner corner
    d = smin(d, e - (EYE_R + 0.15), 0.40)
    g = lid_gap(x, y, z)
    d = smax(d, -max(g, ez + 0.1), 0.09) if e < 2.2 else d
    d = max(d, -(e - EYE_R - 0.005))
    # Muzzle: the pads the whiskers grow from, the chin, the lips.
    m = ball(x, y, z, 0.80, -1.80, -4.45, 1.12, 0.90, 1.30)
    m = smin(m, ball(x, y, z, 0.0, -1.3, -4.4, 0.95, 0.9, 1.35), 0.5)
    chin = ball(x, y, z, 0, -2.72, -4.10, 0.98, 0.78, 1.18)
    chin = smin(chin, ball(x, y, z, 0, -2.6, -2.8, 1.75, 0.95, 1.7), 0.8)
    m = smin(m, chin, 0.30)
    d = smin(d, m, 0.75)
    # The mouth: from under the nose down, then out to both sides and a little up at its ends.
    if z < -2.5:
        fall = -1.62 - 0.70 * (1.0 - math.exp(-x * 1.9)) - 0.12 * x + 0.17 * max(x - 0.85, 0.0) ** 2 * 2.2
        line = math.sqrt((y - (fall - 0.18)) ** 2 + max(x - 1.72, 0.0) ** 2) - 0.025
        d = smax(d, -max(line, abs(d + 0.02) - 0.14), 0.13)
        slit = math.sqrt(x * x + max(abs(y + 1.62) - 0.26, 0.0) ** 2) - 0.025
        d = smax(d, -max(slit, abs(d) - 0.14), 0.12)
    # The nose: a soft triangle, with its nostrils opening to the sides.
    if z < -3.5:
        n = ball(x, y, z, 0.0, -0.80, -5.38, 0.62, 0.42, 0.55)
        n = smin(n, ball(x, y, z, 0.40, -0.86, -5.28, 0.38, 0.33, 0.42), 0.22)
        n = smin(n, ball(x, y, z, 0.0, -1.22, -5.40, 0.24, 0.30, 0.36), 0.22)
        d = smin(d, n, 0.13)
        hole = ball(x, y, z, 0.34, -0.96, -5.80, 0.15, 0.10, 0.36)
        hole = smin(hole, ball(x, y, z, 0.54, -0.93, -5.56, 0.17, 0.055, 0.25), 0.08)
        d = smax(d, -hole, 0.07)
    # Ears.
    er = ear(x, y, z, False)
    root = ball(x, y, z, 2.35, 2.25, 1.0, 1.7, 1.15, 1.6)
    inside = ear(x, y, z, True)
    d = smin(d, smax(root, -max(inside, -(y - 3.3)), 0.4), 0.9)
    d = smin(d, er, 0.35)
    return d


@njit(cache=True, fastmath=True)
def body(x, y, z):
    ax = math.sqrt(x * x + 0.01)
    d = ball(x, y, z, 0, 18.4, -8.0, 6.6, 7.9, 9.5)                            # ribs
    d = smin(d, ball(x, y, z, 0, 18.2, 2.0, 7.0, 7.3, 12.0), 3.0)              # middle
    d = smin(d, ball(x, y, z, 0, 19.2, 10.5, 6.2, 7.0, 7.8), 3.0)              # hips
    d = smin(d, ball(x, y, z, 0, 13.6, 3.0, 5.4, 4.2, 9.5), 3.0)               # the loose belly
    d = smin(d, ball(x, y, z, 0, 18.6, -13.4, 5.7, 7.0, 4.9), 3.0)             # breast
    d = smin(d, ball(ax, y, z, 3.9, 19.0, -10.6, 3.1, 6.6, 4.4), 2.6)          # shoulder blades
    d = smin(d, ball(ax, y, z, 3.8, 16.2, 10.6, 3.6, 6.6, 5.6), 2.6)           # thighs
    # The neck goes up from the breast, thick.
    n = cone(x, y, z, np.array((0.0, 21.5, -11.2)), np.array((0.0, 28.6, -17.7)), 6.7, 4.9)
    d = smin(d, n, 4.0)
    for l in range(4):
        q = LEGS[l]; r = LEG_R[l]
        k = cone(x, y, z, q[0], q[1], r[0], r[1])
        k = smin(k, cone(x, y, z, q[1], q[2], r[1] * 0.95, r[2]), 1.8)
        k = smin(k, cone(x, y, z, q[2], q[3], r[2], r[3]), 1.2)
        if l >= 2:                      # the point of the heel
            k = smin(k, ball(x, y, z, q[2][0], q[2][1] + 0.3, q[2][2] + 0.75, 1.2, 1.7, 1.3), 1.2)
        k = smin(k, paw(x, y, z, PAWS[l]), 1.1)
        d = smin(d, k, 2.6)
    if z > 10.0:
        t = 1e9
        for i in range(len(TAIL_R) - 1):
            t = smin(t, cone(x, y, z, TAIL[i], TAIL[i + 1], TAIL_R[i], TAIL_R[i + 1]), 0.2)
        d = smin(d, t, 2.4)
    return d


@njit(cache=True, fastmath=True)
def sdf(x, y, z):
    d = body(x, y, z)
    hx = x - HEAD[0]; hy = y - HEAD[1]; hz = z - HEAD[2]
    if hx * hx + hy * hy + hz * hz < 225.0:
        d = smin(d, head(hx, hy, hz), 1.6 if hz > 0.5 else 0.3 + 1.3 * max(0.0, 1.0 + (hz - 0.5) / 2.5))
    return d


@njit(parallel=True, cache=True, fastmath=True)
def grid(lo, step, nx, ny, nz):
    out = np.empty((nx, ny, nz), np.float32)
    for i in prange(nx):
        for j in range(ny):
            for k in range(nz):
                out[i, j, k] = sdf(lo[0] + i * step, lo[1] + j * step, lo[2] + k * step)
    return out


@njit(parallel=True, cache=True, fastmath=True)
def values(p):
    out = np.empty(len(p))
    for i in prange(len(p)): out[i] = sdf(p[i, 0], p[i, 1], p[i, 2])
    return out


@njit(parallel=True, cache=True, fastmath=True)
def normals(p, e=0.02):
    out = np.empty((len(p), 3))
    for i in prange(len(p)):
        x, y, z = p[i, 0], p[i, 1], p[i, 2]
        a = sdf(x + e, y, z) - sdf(x - e, y, z); b = sdf(x, y + e, z) - sdf(x, y - e, z); c = sdf(x, y, z + e) - sdf(x, y, z - e)
        l = math.sqrt(a * a + b * b + c * c) + 1e-9
        out[i, 0] = a / l; out[i, 1] = b / l; out[i, 2] = c / l
    return out


@njit(parallel=True, cache=True, fastmath=True)
def look(eye, right, up, ahead, w, h, tan, light):
    """A quick grey picture of the shape, for judging it."""
    im = np.zeros((h, w))
    for j in prange(h):
        for i in range(w):
            u = (2 * (i + 0.5) / w - 1) * tan * w / h; v = (1 - 2 * (j + 0.5) / h) * tan
            dx = ahead[0] + right[0] * u + up[0] * v; dy = ahead[1] + right[1] * u + up[1] * v; dz = ahead[2] + right[2] * u + up[2] * v
            l = math.sqrt(dx * dx + dy * dy + dz * dz); dx /= l; dy /= l; dz /= l
            t = 0.0; hit = False
            for _ in range(220):
                x = eye[0] + dx * t; y = eye[1] + dy * t; z = eye[2] + dz * t
                s = sdf(x, y, z)
                # the eyeballs
                for sg in (-1.0, 1.0):
                    s = min(s, math.sqrt((x - sg * EYE[0]) ** 2 + (y - HEAD[1] - EYE[1]) ** 2 + (z - HEAD[2] - EYE[2]) ** 2) - EYE_R)
                if s < 0.004: hit = True; break
                t += s * 0.7
                if t > 400: break
            if not hit:
                im[j, i] = 0.12 if dy < 0 else 0.25
                continue
            e = 0.01
            a = sdf(x + e, y, z) - sdf(x - e, y, z); b = sdf(x, y + e, z) - sdf(x, y - e, z); c = sdf(x, y, z + e) - sdf(x, y, z - e)
            n = math.sqrt(a * a + b * b + c * c) + 1e-9; a /= n; b /= n; c /= n
            ao = 1.0
            for q in (0.15, 0.4, 0.9, 1.8):
                ao -= max(0.0, q - sdf(x + a * q, y + b * q, z + c * q)) / q * 0.16
            im[j, i] = (0.18 + 0.12 * b + 0.62 * max(0.0, a * light[0] + b * light[1] + c * light[2])) * max(ao, 0.0)
            eyeball = min(math.sqrt((x - EYE[0]) ** 2 + (y - HEAD[1] - EYE[1]) ** 2 + (z - HEAD[2] - EYE[2]) ** 2), math.sqrt((x + EYE[0]) ** 2 + (y - HEAD[1] - EYE[1]) ** 2 + (z - HEAD[2] - EYE[2]) ** 2))
            if eyeball < EYE_R + 0.006: im[j, i] *= 0.45
    return im


def picture(eye, at, fov, w, h):
    eye = np.array(eye, float); f = np.array(at, float) - eye; f /= np.linalg.norm(f)
    r = np.cross(f, [0, 1, 0]); r /= np.linalg.norm(r); u = np.cross(r, f)
    l = r * -0.45 + u * 0.65 - f * 0.6; l /= np.linalg.norm(l)
    return look(eye, r, u, f, w, h, math.tan(math.radians(fov / 2)), l)


if __name__ == '__main__':
    import sys, cv2
    out = sys.argv[1]
    H = HEAD
    def sheet(shots, name):
        rows = [np.hstack([picture(*s) for s in row]) for row in shots]
        cv2.imwrite(out + '/' + name, (np.clip(np.vstack(rows), 0, 1) ** (1 / 2.2) * 255).astype(np.uint8))
    if 'body' in sys.argv: sheet([[((-150, 22, 5), (0, 19, 8), 26, 760, 520), ((-62, 26, -95), (0, 18, 2), 30, 760, 520)], [((0, 25, -130), (0, 20, 0), 26, 760, 520), ((90, 60, 90), (0, 16, 8), 28, 760, 520)]], 'body.png')
    if 'head' in sys.argv: sheet([[((0, H[1], -80), H + [0, .8, 0], 12, 620, 620), ((-34, H[1], -48), H + [0, .8, 0], 15, 620, 620)], [((-60, H[1], -20), H + [0, .8, 0], 15, 620, 620), ((-18, H[1] - 3, -36), H + [0, -1, -3], 11, 620, 620)]], 'head.png')
