"""Looks at every place where scan_cars.py thinks a car stands and says how likely it is one: a small neural net on the piece
of the aerial photo there, 12 by 8 m, turned the way the car would stand. car_judge.npz holds what it learned.

  python judge_cars.py --learn     learns it anew from car_judge.txt (needs torch): places that somebody looked at, with a car or without"""
from common import *
import cv2, sys
import numpy as np

LONG, WIDE = 48, 32                 # pixels of 25 cm
FILE = os.path.join(HERE, "car_judge.npz")


class Photo:
    def __init__(self):
        self.tiles = {}

    def tile(self, e, n):
        if (e, n) not in self.tiles:
            if len(self.tiles) > 12:
                self.tiles.pop(next(iter(self.tiles)))
            f = os.path.join(RAW, "dof025", f"{e}_{n}.png")
            self.tiles[e, n] = cv2.imread(f) if os.path.exists(f) else np.zeros((2000, 2000, 3), np.uint8)
        return self.tiles[e, n]

    def cut(self, e, n, c, s, long=LONG, wide=WIDE, res=.25):
        """The photo at one place, turned so that the direction (c, s) goes to the right."""
        r = np.hypot(long, wide) * res / 2 + 1
        a0, b0 = int((e - r) // 500 * 500), int((n - r) // 500 * 500)
        a1, b1 = int((e + r) // 500 * 500), int((n + r) // 500 * 500)
        big = self.tile(a0, b0) if a0 == a1 and b0 == b1 else np.vstack([np.hstack([self.tile(a, b) for a in range(a0, a1 + 1, 500)]) for b in range(b1, b0 - 1, -500)])
        x, y = (e - a0) * 4 - .5, (b1 + 500 - n) * 4 - .5
        k = res * 4
        M = np.array([[c * k, s * k, x - (c * (long - 1) + s * (wide - 1)) * k / 2], [-s * k, c * k, y - (-s * (long - 1) + c * (wide - 1)) * k / 2]])
        return cv2.warpAffine(big, M, (long, wide), flags=cv2.INTER_LINEAR | cv2.WARP_INVERSE_MAP)

    def cuts(self, rows):
        """rows: easting, northing, direction (two numbers)."""
        out = np.zeros((len(rows), WIDE, LONG, 3), np.uint8)
        for k in np.lexsort((rows[:, 1] // 500, rows[:, 0] // 500)):
            out[k] = self.cut(*rows[k])
        return out


def ready(x):
    x = x.astype(np.float32) / 255
    m = x.mean((1, 2, 3), keepdims=True)
    return ((x - m) / .2).transpose(0, 3, 1, 2)


def layer(x, w, b):
    """A step of two, 3 by 3."""
    x = np.pad(x, ((0, 0), (0, 0), (1, 1), (1, 1)))
    v = np.lib.stride_tricks.sliding_window_view(x, (3, 3), (2, 3))[:, :, ::2, ::2]
    n, c, h, l = v.shape[:4]
    return np.maximum(v.transpose(0, 2, 3, 1, 4, 5).reshape(n * h * l, -1) @ w.reshape(len(w), -1).T + b, 0).reshape(n, h, l, -1).transpose(0, 3, 1, 2)


def judge(cuts):
    """0 to 1 for each. Both ways round, as a car looks the same from behind."""
    W = {k: v.astype(np.float32) for k, v in np.load(FILE).items()}
    out = []
    for a in range(0, len(cuts), 512):
        s = 0
        for q in (cuts[a:a + 512], cuts[a:a + 512, ::-1, ::-1]):
            x = ready(q)
            for k in (0, 1, 2):
                x = layer(x, W[f"w{k}"], W[f"b{k}"])
            x = np.maximum(x.reshape(len(x), -1) @ W["w3"].T + W["b3"], 0)
            s = s + (x @ W["w4"].T + W["b4"])[:, 0] / 2
        out.append(1 / (1 + np.exp(-np.clip(s, -30, 30))))
    return np.concatenate(out) if out else np.zeros(0)


def learn():
    import torch
    from torch import nn
    torch.manual_seed(1)
    torch.set_num_threads(2)
    P = Photo()
    rows = np.loadtxt(os.path.join(HERE, "car_judge.txt"))
    dice = np.random.default_rng(1)
    test = dice.random(len(rows)) < (.2 if "--test" in sys.argv else 0)
    many = 24
    X, Y = [], []
    for k in np.flatnonzero(~test):                                # each a little moved, turned, brighter or darker
        e, n, c, s, y = rows[k]
        for _ in range(many):
            a = dice.normal(0, .06)
            u, v = np.clip(dice.normal(0, .22, 2), -.5, .5)
            q = P.cut(e + c * u - s * v, n + s * u + c * v, c * np.cos(a) - s * np.sin(a), s * np.cos(a) + c * np.sin(a))
            q = q[::dice.choice((1, -1))][:, ::dice.choice((1, -1))]
            X.append(np.clip((q - 128.) * dice.uniform(.8, 1.2) + 128 + dice.normal(0, 10) + dice.normal(0, 3, 3), 0, 255).astype(np.uint8))
            Y.append(y)
    X, Y = torch.from_numpy(ready(np.array(X))), torch.tensor(np.array(Y), dtype=torch.float32)
    net = nn.Sequential(nn.Conv2d(3, 16, 3, 2, 1), nn.ReLU(), nn.Dropout2d(.05), nn.Conv2d(16, 32, 3, 2, 1), nn.ReLU(), nn.Dropout2d(.1), nn.Conv2d(32, 48, 3, 2, 1), nn.ReLU(), nn.Flatten(), nn.Dropout(.4),
                        nn.Linear(48 * 4 * 6, 48), nn.ReLU(), nn.Dropout(.3), nn.Linear(48, 1))
    turns = 14
    step = torch.optim.AdamW(net.parameters(), 2e-3, weight_decay=2e-2)
    plan = torch.optim.lr_scheduler.OneCycleLR(step, 4e-3, total_steps=turns * (len(X) // 128 + 1))
    for t in range(turns):
        net.train()
        order, total = torch.randperm(len(X)), 0
        for a in range(0, len(X), 128):
            i = order[a:a + 128]
            loss = nn.functional.binary_cross_entropy_with_logits(net(X[i])[:, 0], Y[i] * .96 + .02)
            step.zero_grad(); loss.backward(); step.step(); plan.step()
            total += float(loss) * len(i)
        print(f"  {t}: {total / len(X):.3f}", flush=True)
    net.eval()
    L = [m for m in net if hasattr(m, "weight")]
    np.savez_compressed(FILE, **{f"{a}{k}": getattr(m, n).detach().numpy().astype(np.float16) for k, m in enumerate(L) for a, n in (("w", "weight"), ("b", "bias"))})
    if test.any():
        y = rows[test, 4]
        p = judge(P.cuts(rows[test, :4]))
        for t in (.3, .5, .7, .85):
            print(f"  not learned from, {t}: {(p > t).sum()} called cars, {(y[p > t]).mean():.2f} of them are, {(p[y > 0] > t).mean():.2f} of {int(y.sum())} found")
        np.savez(os.path.join(OUT, "judge_test.npz"), rows=rows[test], p=p)


if __name__ == "__main__" and "--learn" in sys.argv:
    learn()
