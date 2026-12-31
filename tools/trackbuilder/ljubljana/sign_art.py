"""The pictures of the signs on Ljubljana's houses: drawn here, letter by letter, from plain words and simple shapes.
No logo files and no fonts of others: the letters are DejaVu (free licence, comes with matplotlib), narrowed or slanted.

draw(what, w, h, ppm) gives the picture of a sign w by h metres. `what` is a list: the kind of picture, then its words."""
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFont
import matplotlib

FONTS = os.path.join(matplotlib.get_data_path(), "fonts", "ttf")
FACES = {"sans": "DejaVuSans-Bold.ttf", "slant": "DejaVuSans-BoldOblique.ttf", "serif": "DejaVuSerif-Bold.ttf", "script": "DejaVuSerif-BoldItalic.ttf", "thin": "DejaVuSans.ttf"}
CAP = 0.729                     # height of a capital, over the size of the letters
WHITE, BLACK = (255, 255, 255), (20, 20, 22)
_held = {}


def font(face, size):
    if (face, size) not in _held:
        _held[face, size] = ImageFont.truetype(os.path.join(FONTS, FACES[face]), size)
    return _held[face, size]


def wide(text, face="sans", space=0.0):
    """Width of a word over the height of its capitals."""
    return (font(face, 200).getlength(text) / 200 + space * max(len(text) - 1, 0)) / CAP


def word(im, text, cx, cy, room, cap, ink, face="sans", least=0.72, space=0.0, side="middle"):
    """A word with capitals `cap` dots high about (cx, cy), narrowed down to `least` of its width and then made smaller to fit `room`."""
    if not text or cap < 2 or room < 2:
        return 0
    natural = wide(text, face, space) * cap
    narrow = min(1.0, max(room / natural, least))
    cap = min(cap, cap * room / (natural * narrow))
    size = 128
    f = font(face, size)
    length = f.getlength(text) + space * size * max(len(text) - 1, 0)
    mask = Image.new("L", (int(length) + 40, int(size * 1.7)), 0)
    d = ImageDraw.Draw(mask)
    foot = int(size * 1.2)
    if space:
        x = 20
        for c in text:
            d.text((x, foot), c, fill=255, font=f, anchor="ls")
            x += f.getlength(c) + space * size
    else:
        d.text((20, foot), text, fill=255, font=f, anchor="ls")
    k = cap / (size * CAP)
    w, h = max(int(mask.width * k * narrow), 1), max(int(mask.height * k), 1)
    mask = mask.resize((w, h), Image.LANCZOS)
    x = cx - w / 2 if side == "middle" else cx - 20 * k * narrow if side == "left" else cx - w + 20 * k * narrow
    y = cy + cap / 2 - foot * k
    im.paste(Image.new("RGBA", mask.size, (*ink, 255)), (int(round(x)), int(round(y))), mask)
    return length * k * narrow


def shade(c, by):
    return tuple(int(np.clip(v * by if by < 1 else 255 - (255 - v) / by, 0, 255)) for v in c)


def light(c):
    return 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2]


def field(W, H, back):
    return Image.new("RGBA", (W, H), (*back, 255))


def open_field(W, H, ink):
    """Nothing but the letters: what is left clear is not there. Its colour is the ink's, so that no dark rim shows."""
    return Image.new("RGBA", (W, H), (*ink, 0))


def two(text):
    """A long name in two lines of about the same length."""
    parts = text.split()
    best = min(range(1, len(parts)), key=lambda i: abs(len(" ".join(parts[:i])) - len(" ".join(parts[i:])))) if len(parts) > 1 else 0
    return (" ".join(parts[:best]), " ".join(parts[best:])) if best else (text, "")


def label(W, H, text, second, back, ink, face="sans", look=0, lines=1):
    """A plain shop sign: the name on a coloured field, in one of a few ways."""
    im = field(W, H, back)
    d = ImageDraw.Draw(im)
    e = max(H // 26, 1)
    if look == 1:
        d.rectangle([e * 2, e * 2, W - 1 - e * 2, H - 1 - e * 2], outline=(*ink, 255), width=e)
    elif look == 2:
        d.rectangle([0, H - e * 3, W, H], fill=(*ink, 255))
    elif look == 3:
        d.rectangle([0, 0, W, e], fill=(*shade(back, 0.7), 255))
        d.rectangle([0, H - e, W, H], fill=(*shade(back, 0.6), 255))
    room = W - H * 0.55
    if lines == 2:
        a, b = two(text)
        cap = H * 0.29
        k = min(1.0, room / max(wide(a, face) * cap * 0.75, 1), room / max(wide(b, face) * cap * 0.75, 1))
        word(im, a, W / 2, H * 0.29, room, cap * k, ink, face, 0.75)
        word(im, b, W / 2, H * 0.71, room, cap * k, ink, face, 0.75)
    elif second:
        word(im, text, W / 2, H * 0.37, room, H * 0.40, ink, face)
        word(im, second, W / 2, H * 0.78, room, H * 0.17, ink, "thin")
    else:
        word(im, text, W / 2, H * (0.5 if look != 2 else 0.47), room, H * 0.46, ink, face)
    return im


def cut(W, H, text, ink, face="sans", space=0.0):
    im = open_field(W, H, ink)
    word(im, text, W / 2, H / 2, W * 0.98, H * 0.66, ink, face, 0.8, space)
    return im


def cross(d, x, y, r, colour):
    d.rectangle([x - r, y - r / 3, x + r, y + r / 3], fill=(*colour, 255))
    d.rectangle([x - r / 3, y - r, x + r / 3, y + r], fill=(*colour, 255))


def pharmacy(W, H, text, second, back, ink):
    im = field(W, H, back)
    d = ImageDraw.Draw(im)
    cross(d, H * 0.52, H * 0.5, H * 0.32, ink)
    word(im, text, (W + H * 0.9) / 2, H * (0.5 if not second else 0.38), W - H * 1.5, H * (0.44 if not second else 0.38), ink)
    if second:
        word(im, second, (W + H * 0.9) / 2, H * 0.78, W - H * 1.5, H * 0.17, ink, "thin")
    return im


def post(W, H, text, second, back, ink):
    im = field(W, H, back)
    d = ImageDraw.Draw(im)
    x, y, r, t = H * 0.62, H * 0.50, H * 0.20, max(int(H * 0.07), 1)          # a horn: a ring, its mouth and its bell
    d.ellipse([x - r, y - r, x + r, y + r], outline=(*ink, 255), width=t)
    d.line([x - r * 1.9, y - r * 0.9, x, y - r + t / 2], fill=(*ink, 255), width=t)
    d.polygon([(x, y - r), (x + r * 1.9, y - r * 1.55), (x + r * 1.9, y - r * 0.2), (x, y - r + t)], fill=(*ink, 255))
    word(im, text, (W + H * 1.0) / 2, H * (0.5 if not second else 0.4), W - H * 1.5, H * (0.42 if not second else 0.36), ink)
    if second:
        word(im, second, (W + H * 1.0) / 2, H * 0.78, W - H * 1.5, H * 0.17, ink, "thin")
    return im


def hofer(W, H, text="HOFER"):
    im = field(W, H, (238, 118, 36))
    d = ImageDraw.Draw(im)
    b = max(int(min(W, H) * 0.05), 1)
    d.rectangle([b, b, W - 1 - b, H - 1 - b], fill=(214, 44, 38, 255))
    b = int(b * 2.0)
    d.rectangle([b, b, W - 1 - b, H - 1 - b], fill=(10, 32, 92, 255))
    s = min(W, H)
    for i in range(4):                                                     # slanted bars, as wide as each other
        x = W / 2 - s * 0.20 + i * s * 0.115
        top, foot, t = H * 0.17 + i * s * 0.045, H * 0.55, s * 0.062
        lean = (foot - top) * 0.42
        d.polygon([(x + lean, top), (x + lean + t, top), (x + t, foot), (x, foot)], fill=(66, 176, 236, 255))
    word(im, text, W / 2, H * 0.72, W - b * 3.2, H * 0.155, WHITE)
    return im


def dm(W, H):
    im = field(W, H, (250, 250, 250))
    d = ImageDraw.Draw(im)
    word(im, "dm", W / 2, H * 0.44, W * 0.66, H * 0.46, (24, 34, 110), "script", 0.8)
    x = np.linspace(W * 0.17, W * 0.84, 40)
    t = (x - x[0]) / (x[-1] - x[0])
    y = H * 0.80 - np.sin(t * np.pi * 1.6) * H * 0.055
    for up, thick, c in ((0.0, 0.055, (226, 30, 44)), (-0.075, 0.022, (250, 176, 20))):
        k = np.sin(np.clip(t, 0.02, 1) * np.pi) ** 0.6 * thick * H
        d.polygon([(a, b + up * H - q / 2) for a, b, q in zip(x, y, k)] + [(a, b + up * H + q / 2) for a, b, q in zip(x[::-1], y[::-1], k[::-1])], fill=(*c, 255))
    d.rectangle([0, 0, W - 1, H - 1], outline=(206, 206, 206, 255), width=max(H // 60, 1))
    return im


def lidl(W, H):
    im = field(W, H, (0, 80, 170))
    d = ImageDraw.Draw(im)
    r = min(W, H) * 0.43
    x, y = W / 2, H / 2
    d.ellipse([x - r, y - r, x + r, y + r], fill=(226, 30, 40, 255))
    r *= 0.88
    d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 238, 0, 255))
    word(im, "LiDL", x, y, r * 1.7, r * 0.62, (0, 80, 170))
    return im


def offer(W, H, k):
    """A discounter's poster of the week, no words: blue with a yellow field and some goods, or from 6 on six other drawings."""
    if k >= 6:
        return poster(W, H, k)
    im = field(W, H, (22, 84, 170))
    d = ImageDraw.Draw(im)
    r = np.random.default_rng(int(k) + 5)
    d.ellipse([W * 0.12, H * 0.10, W * 0.80, H * 0.92], fill=(252, 216, 30, 255))
    for i in range(6):
        x, y, q = W * (0.24 + 0.09 * i), H * (0.45 + 0.2 * r.random()), H * (0.10 + 0.08 * r.random())
        d.rounded_rectangle([x, y - q, x + W * 0.08, y + q * 0.8], W * 0.012, fill=(*[(206, 40, 44), (70, 140, 64), (244, 240, 230), (232, 130, 40), (120, 70, 44), (90, 160, 210)][int(r.integers(6))], 255))
    d.rectangle([W * 0.80, H * 0.08, W * 0.96, H * 0.30], fill=(214, 34, 40, 255))
    d.rectangle([0, 0, W - 1, H - 1], outline=(230, 232, 234, 255), width=max(H // 40, 1))
    return im


def poster(W, H, k):
    """Big plain drawings for boards along a road: bottles, apples, bread, carrots, a cup, a price tag with flowers."""
    white, blue, red, green, yellow, brown, orange = (246, 244, 238, 255), (22, 84, 170, 255), (206, 40, 44, 255), (66, 136, 62, 255), (252, 206, 40, 255), (128, 78, 42, 255), (236, 128, 34, 255)
    im = field(W, H, [(196, 34, 40), (238, 226, 190), (250, 200, 44), (52, 118, 66), (126, 190, 214), (240, 240, 236)][k - 6])
    d = ImageDraw.Draw(im)
    X, Y = lambda x: W / 2 + x * H, lambda y: H * y                        # in heights of the board from its middle
    oval = lambda x, y, rx, ry, c: d.ellipse([X(x - rx), Y(y - ry), X(x + rx), Y(y + ry)], fill=c)
    box = lambda x0, y0, x1, y1, r, c: d.rounded_rectangle([X(x0), Y(y0), X(x1), Y(y1)], H * r, fill=c)
    if k == 6:                                                             # three bottles on red
        oval(0, .55, .75, .36, white)
        for x, c in ((-.38, green), (0, blue), (.38, brown)):
            box(x - .10, .34, x + .10, .86, .05, c)
            box(x - .04, .14, x + .04, .40, .02, c)
            box(x - .10, .50, x + .10, .68, .0, yellow)
    elif k == 7:                                                           # apples
        d.rectangle([0, Y(.80), W, H], fill=green)
        for x, y, c in ((-.42, .56, red), (.02, .60, green), (.44, .55, red), (-.20, .34, yellow), (.24, .33, red)):
            oval(x, y, .19, .20, c)
            d.line([(X(x), Y(y - .17)), (X(x + .04), Y(y - .27))], fill=brown, width=max(int(H * .02), 1))
    elif k == 8:                                                           # a loaf on yellow
        d.polygon([(0, H), (0, Y(.62)), (W, Y(.80)), (W, H)], fill=red)
        oval(0, .48, .66, .27, brown)
        oval(0, .45, .62, .22, (196, 134, 72, 255))
        for x in (-.36, -.12, .12, .36):
            d.line([(X(x - .05), Y(.33)), (X(x + .06), Y(.52))], fill=(244, 214, 160, 255), width=max(int(H * .035), 1))
    elif k == 9:                                                           # carrots on green
        oval(0, .5, .85, .40, (232, 226, 196, 255))
        for x in (-.46, -.15, .16, .47):
            d.polygon([(X(x - .10), Y(.36)), (X(x + .10), Y(.36)), (X(x + .02), Y(.84))], fill=orange)
            for q in (-.09, 0, .09):
                d.line([(X(x), Y(.37)), (X(x + q), Y(.17))], fill=green, width=max(int(H * .03), 1))
    elif k == 10:                                                          # a cup on pale blue
        d.rectangle([0, Y(.82), W, H], fill=white)
        d.arc([X(.18), Y(.40), X(.52), Y(.70)], 0, 360, fill=white, width=max(int(H * .05), 1))
        box(-.34, .32, .34, .82, .10, white)
        box(-.34, .50, .34, .62, .0, red)
        for x in (-.16, .02, .20):
            d.arc([X(x - .07), Y(.06), X(x + .07), Y(.28)], 90, 270, fill=white, width=max(int(H * .025), 1))
    else:                                                                  # flowers and a red tag
        d.rectangle([0, Y(.86), W, H], fill=blue)
        for x, y, c in ((-.55, .36, red), (-.22, .28, yellow), (.10, .38, (170, 90, 170, 255))):
            d.line([(X(x), Y(y)), (X(-.2 + x * .2), Y(.88))], fill=green, width=max(int(H * .03), 1))
            for i in range(6):
                a = i * np.pi / 3
                oval(x + .10 * np.cos(a), y + .10 * np.sin(a), .07, .07, c)
            oval(x, y, .06, .06, orange)
        d.polygon([(X(.34), Y(.22)), (X(.86), Y(.22)), (X(.86), Y(.58)), (X(.34), Y(.58)), (X(.24), Y(.40))], fill=red)
        oval(.33, .40, .03, .03, white)
    d.rectangle([0, 0, W - 1, H - 1], outline=(230, 232, 234, 255), width=max(H // 40, 1))
    return im


def mercator(W, H, text="Mercator"):
    im = field(W, H, (212, 24, 32))
    d = ImageDraw.Draw(im)
    x, y, s = H * 0.62, H * 0.5, H * 0.27                                   # an M of two peaks
    d.line([(x - s, y + s), (x - s * 0.55, y - s), (x, y + s * 0.35), (x + s * 0.55, y - s), (x + s, y + s)], fill=(255, 255, 255, 255), width=max(int(H * 0.09), 1), joint="curve")
    word(im, text, (W + H * 1.0) / 2, H * 0.5, W - H * 1.6, H * 0.42, WHITE)
    return im


def arches(W, H):
    """Two yellow arches and the name."""
    im = field(W, H, (38, 62, 44))
    d = ImageDraw.Draw(im)
    y = (255, 199, 44, 255)
    s = min(H * 0.36, W * 0.2)
    x0, t = H * 0.65 if W > 1.6 * H else W / 2, max(int(s * 0.26), 1)
    cy = H * 0.5 if W > 1.6 * H else H * 0.42
    for k in (-1, 1):
        cx = x0 + k * s * 0.52
        d.arc([cx - s * 0.62, cy - s, cx + s * 0.62, cy + s * 3.0], 180, 360, fill=y, width=t)
    d.rectangle([x0 - s * 1.4, cy + s, x0 + s * 1.4, cy + s * 3], fill=(38, 62, 44, 255))
    if W > 1.6 * H:
        word(im, "McDonald's", (W + H * 1.2) / 2, H * 0.5, W - H * 1.8, H * 0.36, WHITE)
    else:
        word(im, "McDonald's", W / 2, H * 0.84, W * 0.8, H * 0.12, WHITE)
    return im


def vet(W, H):
    im = field(W, H, (30, 196, 74))
    d = ImageDraw.Draw(im)
    x, y, s, t = H * 1.55, H * 0.5, H * 0.30, max(int(H * 0.055), 1)
    d.line([(x - s, y - s * 0.7), (x, y + s * 1.05), (x + s, y - s * 0.7)], fill=(255, 255, 255, 255), width=t * 2, joint="curve")
    d.line([(x - s * 0.62, y + s * 1.0), (x, y - s * 0.25), (x + s * 0.62, y + s * 1.0)], fill=(255, 255, 255, 255), width=t, joint="curve")
    d.ellipse([x - s * 0.28, y - s * 1.18, x + s * 0.24, y - s * 0.66], fill=(255, 255, 255, 255))      # a head with an ear and a nose
    d.polygon([(x + s * 0.1, y - s * 1.0), (x + s * 0.62, y - s * 0.86), (x + s * 0.1, y - s * 0.7)], fill=(255, 255, 255, 255))
    d.polygon([(x - s * 0.24, y - s * 1.0), (x - s * 0.16, y - s * 1.42), (x + s * 0.05, y - s * 1.1)], fill=(255, 255, 255, 255))
    word(im, "CENTER ZA ŽIVALI MOSTE", H * 2.75, H * 0.53, W - H * 3.3, H * 0.44, WHITE, "sans", 0.72, 0.03, "left")
    return im


def tile(W, H, letter, back, ink):
    im = field(W, H, back)
    word(im, letter, W / 2, H * 0.5, W * 0.76, H * 0.62, ink)
    return im


def fascia(W, H, brand):
    """The edge of a petrol station's roof, all along one side."""
    d_ = lambda im: ImageDraw.Draw(im)
    if brand == "INA":
        im = field(W, H, (28, 32, 48)); d = d_(im)
        d.rectangle([0, H * 0.56, W, H * 0.90], fill=(22, 66, 176, 255))
        x = min(H * 1.0, W * 0.05)
        n = word(im, "INA", x, H * 0.46, W * 0.4, H * 0.50, WHITE, "sans", 0.8, 0.0, "left")
        x += n + H * 0.3
        if W > 7 * H:
            w = H * 3.3
            d.rounded_rectangle([x, H * 0.18, x + w, H * 0.80], H * 0.31, fill=(96, 184, 236, 255))
            d.ellipse([x + H * 0.08, H * 0.24, x + H * 0.58, H * 0.74], fill=(28, 60, 150, 255))
            word(im, "PAY&GO", x + H * 0.72, H * 0.49, w - H * 0.95, H * 0.30, WHITE, "slant", 0.7, 0.0, "left")
        return im
    if brand == "MOL":
        im = field(W, H, (248, 248, 248)); d = d_(im)
        d.rectangle([0, H * 0.80, W, H], fill=(0, 132, 64, 255))
        d.rectangle([0, H * 0.70, W, H * 0.80], fill=(212, 28, 38, 255))
        word(im, "MOL", W * 0.5, H * 0.38, W * 0.8, H * 0.46, (212, 28, 38))
        return im
    im = field(W, H, (222, 40, 44)); d = d_(im)                                # Petrol: red, a thin white line, a blue foot; the name at one end
    d.rectangle([0, H * 0.74, W, H * 0.79], fill=(246, 246, 246, 255))
    d.rectangle([0, H * 0.79, W, H], fill=(34, 42, 150, 255))
    word(im, brand, H * 0.8, H * 0.39, W * 0.8, H * 0.36, WHITE, "sans", 0.8, 0.0, "left")
    return im


def tank_mark(W, H):
    im = open_field(W, H, (206, 88, 44))
    d = ImageDraw.Draw(im)
    for r, c in ((0.49, (204, 84, 42)), (0.37, (236, 176, 116)), (0.335, (222, 128, 60)), (0.22, (240, 206, 140)), (0.12, (252, 246, 226))):
        d.ellipse([W * (0.5 - r), H * (0.5 - r), W * (0.5 + r), H * (0.5 + r)], fill=(*c, 255))
    return im


def chip(W, H, back, *points):
    im = open_field(W, H, tuple(back))
    ImageDraw.Draw(im).polygon([(x * W, y * H) for x, y in points], fill=(*back, 255))
    return im


def tyre_board(W, H):
    """The board of a tyre shop on a wall by the road: a dark head with the name, a tyre on a road into the evening."""
    im = field(W, H, (40, 42, 46))
    a = np.zeros((H, W, 3), np.float32)
    y = np.linspace(0, 1, H)[:, None]
    x = np.linspace(-1, 1, W)[None]
    sky = np.array([92, 100, 116.]) * (1 - y[..., None]) + np.array([244, 186, 110.]) * y[..., None]
    a[:] = np.where(y[..., None] < 0.62, np.clip(sky * (0.75 + 0.5 * np.exp(-x[..., None] ** 2 * 6)), 0, 255), np.array([72, 92, 44.]) * (1.2 - 0.5 * y[..., None]))
    road = np.abs(x + 0.05) < (y - 0.60) * 1.5
    a[road & (y > 0.62)] = (92, 80, 72)
    line = np.abs(np.abs(x + 0.05) - (y - 0.60) * 1.25) < (y - 0.6) * 0.05
    a[line & (y > 0.62)] = (232, 220, 196)
    im.paste(Image.fromarray(a.astype(np.uint8)).convert("RGBA"), (0, 0))
    d = ImageDraw.Draw(im)
    r = np.random.default_rng(3)
    for k in range(46):                                                        # houses far off
        x0 = int(W * k / 46)
        d.rectangle([x0, H * (0.62 - 0.03 - 0.13 * r.random() * (1 - abs(k - 24) / 30)), x0 + W // 50, H * 0.625], fill=(104, 88, 84, 255))
    d.polygon([(0, 0), (W, 0), (W, H * 0.13), (W * 0.45, H * 0.32), (0, H * 0.24)], fill=(34, 37, 42, 255))
    d.line([(0, H * 0.245), (W * 0.45, H * 0.325), (W, H * 0.135)], fill=(250, 200, 30, 255), width=max(H // 60, 1), joint="curve")
    cx, cy, s = W * 0.46, H * 0.66, H * 0.30                                    # the tyre
    for k, c in ((1.0, (26, 27, 29)), (0.93, (44, 45, 48)), (0.88, (30, 31, 33)), (0.62, (18, 18, 20)), (0.58, (128, 132, 138)), (0.50, (62, 65, 70))):
        d.ellipse([cx - s * k * 0.86, cy - s * k, cx + s * k * 0.86, cy + s * k], fill=(*c, 255))
    for k in range(10):
        t = k * np.pi / 5
        d.line([(cx, cy), (cx + np.cos(t) * s * 0.47, cy + np.sin(t) * s * 0.55)], fill=(150, 154, 160, 255), width=max(int(s * 0.07), 1))
    d.ellipse([cx - s * 0.12, cy - s * 0.13, cx + s * 0.12, cy + s * 0.13], fill=(56, 58, 62, 255))
    for k in range(48):
        t = k * np.pi / 24
        d.line([(cx + np.cos(t) * s * 0.80, cy + np.sin(t) * s * 0.93), (cx + np.cos(t + .06) * s * 0.86, cy + np.sin(t + .06) * s)], fill=(14, 14, 15, 255), width=max(int(s * 0.03), 1))
    x0, y0 = W * 0.22, H * 0.135
    d.polygon([(x0, y0 + H * 0.06), (x0 + H * 0.05, y0 - H * 0.065), (x0 + H * 0.09, y0 - H * 0.065), (x0 + H * 0.04, y0 + H * 0.06)], fill=(250, 200, 30, 255))
    n = word(im, "GumeNaDom", x0 + H * 0.11, y0, W * 0.44, H * 0.115, WHITE, "slant", 0.7, 0.0, "left")
    word(im, ".si", x0 + H * 0.11 + n, y0 + H * 0.013, W * 0.1, H * 0.085, WHITE, "slant", 0.7, 0.0, "left")
    d.rectangle([W * 0.12, H * 0.53, W * 0.33, H * 0.65], fill=(22, 60, 150, 255))
    word(im, "GOODYEAR", W * 0.225, H * 0.59, W * 0.19, H * 0.07, (255, 210, 30), "slant", 0.7)
    d.rounded_rectangle([W * 0.65, H * 0.50, W * 0.87, H * 0.645], H * 0.07, fill=(248, 248, 248, 255))
    word(im, "Kupi gume!", W * 0.76, H * 0.572, W * 0.18, H * 0.065, (30, 32, 36), "slant")
    d.rectangle([0, 0, W - 1, H - 1], outline=(150, 154, 158, 255), width=max(H // 90, 1))
    return im


def car_wash(W, H):
    im = field(W, H, (30, 33, 37))
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, W - 1, H - 1], outline=(204, 170, 60, 255), width=max(H // 24, 1))
    d.ellipse([H * 0.16, H * 0.20, H * 0.76, H * 0.80], outline=(230, 224, 204, 255), width=max(H // 12, 1))
    word(im, "AvtoStop", (W + H) / 2, H * 0.29, W * 0.5, H * 0.20, (250, 200, 30), "slant")
    word(im, "AVTOPRALNICA", (W + H * 0.8) / 2, H * 0.68, W - H * 1.3, H * 0.27, WHITE)
    return im


def scene(W, H, k):
    """What a home store shows on its walls: a shed, tools, flowers, a bathroom, a lamp, boxes of paint."""
    k = int(k)
    back = [(206, 214, 190), (232, 226, 214), (244, 240, 232), (222, 230, 234), (236, 224, 204), (226, 226, 230)][k % 6]
    im = field(W, H, back)
    d = ImageDraw.Draw(im)
    box = lambda x0, y0, x1, y1, c: d.rectangle([W * x0, H * y0, W * x1, H * y1], fill=(*c, 255))
    poly = lambda c, *q: d.polygon([(W * x, H * y) for x, y in q], fill=(*c, 255))
    dot = lambda x, y, r, c: d.ellipse([W * x - H * r, H * (y - r), W * x + H * r, H * (y + r)], fill=(*c, 255))
    r = np.random.default_rng(k)
    if k % 6 == 0:
        box(0, 0.70, 1, 1, (110, 134, 70)); box(0.24, 0.36, 0.78, 0.80, (122, 84, 54)); poly((78, 60, 48), (0.18, 0.38), (0.51, 0.14), (0.84, 0.38)); box(0.42, 0.48, 0.60, 0.80, (70, 50, 38))
        for i in range(9): box(0.24 + i * 0.06, 0.38, 0.245 + i * 0.06, 0.80, (98, 66, 42))
    elif k % 6 == 1:
        for i in range(5):
            for j in range(4): box(0.08 + i * 0.17, 0.10 + j * 0.21, 0.22 + i * 0.17, 0.26 + j * 0.21, tuple(int(v) for v in r.integers(60, 220, 3) * np.array([1.0, 0.72, 0.66])))
        box(0, 0.93, 1, 1, (200, 30, 36))
    elif k % 6 == 2:
        for i in range(26):
            x, y = 0.5 + 0.30 * r.normal() * 0.6, 0.42 + 0.24 * r.normal() * 0.6
            poly((74, 116, 52), (x - .01, y), (x + .01, y), (0.51, 0.82), (0.49, 0.82)); dot(x, y, 0.055, [(224, 60, 66), (248, 190, 50), (232, 120, 160), (250, 246, 236)][int(r.integers(4))])
        poly((168, 96, 62), (0.36, 0.72), (0.64, 0.72), (0.58, 0.95), (0.42, 0.95))
    elif k % 6 == 3:
        box(0, 0.76, 1, 1, (150, 160, 164)); d.rounded_rectangle([W * 0.14, H * 0.52, W * 0.72, H * 0.82], H * 0.08, fill=(250, 250, 250, 255)); box(0.80, 0.18, 0.92, 0.76, (120, 150, 160)); box(0.20, 0.14, 0.62, 0.42, (184, 206, 214)); box(0.66, 0.36, 0.68, 0.54, (120, 124, 128))
    elif k % 6 == 4:
        box(0.10, 0.55, 0.90, 0.62, (120, 84, 56)); box(0.16, 0.62, 0.20, 0.92, (100, 70, 48)); box(0.80, 0.62, 0.84, 0.92, (100, 70, 48)); poly((226, 150, 40), (0.38, 0.12), (0.62, 0.12), (0.70, 0.34), (0.30, 0.34)); box(0.49, 0.34, 0.51, 0.55, (60, 60, 62)); dot(0.24, 0.49, 0.06, (190, 50, 44))
    else:
        for i in range(4): d.rounded_rectangle([W * (0.08 + i * 0.22), H * 0.46, W * (0.26 + i * 0.22), H * 0.82], H * 0.02, fill=(*[(210, 40, 44), (36, 96, 168), (240, 190, 40), (60, 140, 80)][i], 255)); box(0.08 + i * 0.22, 0.56, 0.26 + i * 0.22, 0.70, (246, 246, 244))
    d.rectangle([0, 0, W - 1, H - 1], outline=(246, 246, 246, 255), width=max(H // 40, 1))
    return im


def price(W, H):
    """The yellow poster by a discounter's door."""
    im = field(W, H, (250, 224, 40))
    word(im, "HOFER", W / 2, H * 0.34, W * 0.8, H * 0.13, (16, 52, 130))
    word(im, "CENA", W / 2, H * 0.60, W * 0.8, H * 0.15, (16, 52, 130))
    return im


def ikea(W, H):
    im = field(W, H, (0, 81, 186))
    d = ImageDraw.Draw(im)
    d.ellipse([W * 0.05, H * 0.10, W * 0.95, H * 0.90], fill=(255, 218, 26, 255))
    word(im, "IKEA", W / 2, H * 0.5, W * 0.74, H * 0.36, (0, 81, 186), "sans", 0.7)
    return im


def wave(W, H, text):
    """A small blue flag of a sign with a wavy edge."""
    im = open_field(W, H, (28, 60, 150))
    x = np.linspace(0, W, 40)
    y = np.sin(x / W * 2 * np.pi) * H * 0.08
    ImageDraw.Draw(im).polygon([(a, H * 0.12 + b) for a, b in zip(x, y)] + [(a, H * 0.88 + b) for a, b in zip(x[::-1], y[::-1])], fill=(28, 60, 150, 255))
    word(im, text, W / 2, H * 0.5, W * 0.86, H * 0.24, WHITE)
    return im


def garden(W, H):
    """The green word with a red flower of the garden shop."""
    im = open_field(W, H, (30, 150, 62))
    word(im, "Vrt", W * 0.5, H * 0.68, W * 0.96, H * 0.46, (30, 150, 62), "slant")
    ImageDraw.Draw(im).polygon([(W * 0.62, H * 0.38), (W * 0.52, H * 0.10), (W * 0.64, H * 0.18), (W * 0.72, H * 0.02), (W * 0.80, H * 0.18), (W * 0.93, H * 0.12), (W * 0.82, H * 0.38)], fill=(214, 40, 44, 255))
    return im


def union(W, H):
    """White handwriting with a small line below and a golden beast with wings above, our own drawing."""
    im = open_field(W, H, WHITE)
    d = ImageDraw.Draw(im)
    gold = (206, 164, 84, 255)
    p = lambda *q: [(W * x, H * y) for x, y in q]
    d.polygon(p((.36, .40), (.40, .27), (.47, .22), (.50, .12), (.55, .07), (.60, .09), (.63, .13), (.58, .14), (.56, .20), (.60, .28), (.68, .30), (.76, .26), (.83, .30), (.88, .24), (.86, .36), (.76, .37), (.70, .41)), fill=gold)
    d.polygon(p((.47, .24), (.42, .10), (.31, .02), (.33, .10), (.25, .09), (.30, .17), (.22, .19), (.31, .24), (.27, .30), (.38, .30)), fill=gold)
    word(im, "Union", W * 0.5, H * 0.62, W * 0.96, H * 0.36, WHITE, "slant", 0.9)
    d.line(p((.10, .90), (.30, .86)), fill=(*WHITE, 255), width=max(int(H * .012), 1))
    word(im, "PIVOVARNA", W * 0.56, H * 0.89, W * 0.44, H * 0.055, WHITE, "sans", 0.9, 0.12)
    return im


def ford(W, H):
    """A blue oval with a white rim and white handwriting."""
    im = open_field(W, H, WHITE)
    d = ImageDraw.Draw(im)
    d.ellipse([0, 0, W - 1, H - 1], fill=(0, 45, 125, 255))
    d.ellipse([W * .02, H * .05, W * .98, H * .95], fill=(*WHITE, 255))
    d.ellipse([W * .035, H * .085, W * .965, H * .915], fill=(0, 51, 141, 255))
    word(im, "Ford", W * .5, H * .52, W * .66, H * .5, WHITE, "slant", 0.9)
    return im


def ears(W, H):
    """A round mark of a mill: a brown ring, pale inside, three ears of corn. No words."""
    im = open_field(W, H, (110, 62, 40))
    d = ImageDraw.Draw(im)
    brown = (112, 60, 38, 255)
    d.ellipse([0, 0, W - 1, H - 1], fill=brown)
    d.ellipse([W * .07, H * .07, W * .93, H * .93], fill=(236, 224, 188, 255))
    d.ellipse([W * .11, H * .11, W * .89, H * .89], outline=brown, width=max(int(W * .015), 1))
    for x, lean in ((.5, 0), (.34, -.09), (.66, .09)):
        d.line([(W * .5, H * .82), (W * (x + lean), H * .28)], fill=brown, width=max(int(W * .02), 1))
        for i in range(6):
            t = i / 6
            a, b = W * (x + lean * (1 - t) - (x - .5) * t * .5), H * (.26 + t * .30)
            for s in (-1, 1):
                d.ellipse([a + s * W * .035 - W * .028, b - H * .035, a + s * W * .035 + W * .028, b + H * .035], fill=brown)
    return im


def script(W, H, text, back, ink):
    """One word in handwriting across a plain board."""
    im = field(W, H, tuple(back))
    word(im, text, W / 2, H / 2, W * 0.86, H * 0.46, tuple(ink), "slant", 0.85)
    return im


def draw(what, w, h, ppm):
    big = 2                                                                    # drawn twice as large, then made smaller
    W, H = max(int(round(w * ppm)), 4) * big, max(int(round(h * ppm)), 4) * big
    im = globals()[what[0]](W, H, *what[1:])
    a = np.asarray(im, np.float32)
    a = a.reshape(H // big, big, W // big, big, 4).mean((1, 3))
    return Image.fromarray((a + 0.5).astype(np.uint8), "RGBA")
