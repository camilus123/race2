"""The pictures walls and roofs are drawn with: data/textures/facade_detail.png and facade_relief.png.

    python tools/trackbuilder/ljubljana/build_facades.py <folder with the Poly Haven files>

Four surfaces share one picture, a channel each, as how much lighter or darker a spot is than the surface as a whole:
the colour itself comes from the building. Sources (CC0, Poly Haven, 1k JPG): clay_roof_tiles_03, painted_plaster_wall,
red_brick_03, concrete_wall_008. The signs on the houses are drawn by signs.py and sign_art.py."""
import os, sys
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

HERE = os.path.dirname(os.path.abspath(__file__))
TO = os.path.join(HERE, "..", "..", "..", "data", "textures")
SIZE = 1024


def picture(folder, name):
    for f in (os.path.join(folder, name + ".jpg"), os.path.join(TO, name + ".jpg")):
        if os.path.exists(f):
            return np.asarray(Image.open(f).convert("RGB").resize((SIZE, SIZE), Image.LANCZOS), np.float32) / 255
    sys.exit(f"{name}.jpg is missing in {folder}")


def shares(rgb, smooth, strength=1.0):
    g = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4) @ np.array([0.3, 0.59, 0.11])
    g = g / gaussian_filter(g, smooth, mode="wrap")
    g = g / g.mean()
    return np.clip((1 + (g - 1) * strength) * 0.5, 0, 1)


def main():
    folder = sys.argv[1]
    brick = lambda a: np.tile(a[::2, ::2], (2, 2) + (1,) * (a.ndim - 2))          # two metres of a one-metre picture
    d = [shares(picture(folder, "clay_roof_tiles_03_diff"), 90), shares(picture(folder, "painted_plaster_wall_diff"), 120, 1.3), brick(shares(picture(folder, "red_brick_03_diff"), 160)), shares(picture(folder, "concrete_wall_008_diff"), 120)]
    Image.fromarray((np.stack(d, -1) * 255 + 0.5).astype(np.uint8), "RGBA").save(os.path.join(TO, "facade_detail.png"), optimize=True)
    t, b = picture(folder, "clay_roof_tiles_03_nor")[..., :2], brick(picture(folder, "red_brick_03_nor")[..., :2])
    Image.fromarray((np.concatenate([t, b], -1) * 255 + 0.5).astype(np.uint8), "RGBA").save(os.path.join(TO, "facade_relief.png"), optimize=True)


if __name__ == "__main__":
    main()
