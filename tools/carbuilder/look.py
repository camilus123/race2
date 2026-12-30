"""What the parts are made of. All hard parts of a car share one material, "parts": the colour comes from
the corners of the triangles, roughness and metal from a small table that the texture coordinate points into."""
import numpy as np

# name: (red, green, blue as seen on screen, roughness, metal)
PARTS = {
    'rubber': (.045, .045, .048, .75, 0), 'trim': (.055, .055, .058, .55, 0), 'gloss_black': (.03, .03, .032, .18, 0),
    'gap': (.02, .02, .022, .9, 0), 'under': (.05, .05, .052, .9, 0), 'liner': (.04, .04, .042, .95, 0),
    'cloth': (.17, .17, .185, .95, 0), 'cloth_light': (.33, .34, .37, .95, 0), 'dash': (.075, .075, .08, .8, 0), 'headlining': (.42, .41, .39, .95, 0),
    'carpet': (.07, .07, .075, 1, 0), 'chrome': (.86, .87, .88, .12, 1), 'alloy': (.66, .67, .69, .36, .55), 'alloy_bright': (.86, .87, .88, .18, .9),
    'alloy_dark': (.25, .255, .265, .45, .8), 'steel': (.52, .51, .5, .38, 1), 'iron': (.2, .19, .18, .6, .7), 'pipe': (.62, .6, .57, .28, 1),
    'tyre': (.062, .062, .065, .88, 0), 'plate': (.9, .9, .88, .4, 0), 'plate_back': (.9, .9, .88, .4, 0), 'gauge': (.9, .9, .86, .6, 0),
    'reflector': (.9, .9, .9, .1, 1), 'bulb': (.95, .93, .85, .15, 0), 'mirror': (.75, .8, .84, .03, 1), 'caliper': (.35, .35, .36, .5, .6),
    'grille': (.05, .05, .053, .45, 0), 'smoke': (.1, .04, .04, .15, 0), 'white_plastic': (.75, .75, .73, .3, 0), 'leather': (.09, .09, .095, .5, 0),
    'reflex': (.40, .022, .028, .28, 0), 'wheel_grey': (.40, .405, .42, .42, .35),
}
NAMES = list(PARTS)
# Materials the game treats on its own.
OWN = ['paint', 'glass', 'lamp', 'fog', 'lens', 'tail', 'reverse', 'amber_l', 'amber_r', 'plate_f', 'plate_r', 'window']


def srgb_to_linear(c):
    c = np.asarray(c, float)
    return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)


def linear_to_srgb(c):
    c = np.clip(np.asarray(c, float), 0, 1)
    return np.where(c <= .0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - .055)
