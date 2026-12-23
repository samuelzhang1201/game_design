#!/usr/bin/env python3
"""Builds the walled garden of the 3D map's towns by hand, with the mason of the palaces.

  python3 tools/map3d/street/build_garden.py [out.glb]

In metres, twice life size like the houses: x to the right, y up, z towards the street, the ground
at 0. A stone wall with a coping round a plot, a board gate between two piers on the street; inside,
flagged paths crossing at a round dipping well, four beds edged with boards (cabbages, leeks,
flowers, herbs), an arbour with a bench against the back wall and four small apple trees.

Four levels of detail in one file (palaces/hand_house.py), one kind of surface, `wall` (the shared
street_merchants.tres, yard.py). The atlas has no leaf: the greenery is solid clumps, dyed.
"""
import math
import sys

import numpy as np

from yard import DARK, HEMP, ON, PALE, WEATHERED, Yard, box, ring, turned  # noqa: I001
import hand_house as hh
from hand_house import near, of, timber

NAME = "garden"
FOOT = -18.0
L, D, T = 9.0, 7.0, 0.8       # half the length and the depth, outside; the wall's thickness
TOP = 2.1                     # the wall's, under its coping
GATE = 1.35                   # half the gate's opening
SOIL, GRASS = (0.32, 0.24, 0.17), (0.4, 0.6, 0.2)
LEAF, DEEP, PALE_LEAF = (0.42, 0.72, 0.2), (0.24, 0.46, 0.15), (0.75, 1.0, 0.42)
BEDS = ((-4.6, -3.0), (4.6, -3.0), (-4.6, 2.9), (4.6, 2.9))          # their middles
BED = (2.45, 1.75)            # half their size


def clump(m, at, r, tall, sides, seed, small=False):
    """A leafy clump: a round solid with a ragged outline; `small`: a plant's, with less of it."""
    profile = ((0.55, 0.0), (1.0, 0.34), (0.86, 0.7), (0.3, 1.0)) if near(1) and not small else ((0.8, 0.0), (0.9, 0.55), (0.25, 1.0)) if near(2) else ((0.9, 0.0), (0.55, 1.0))
    rings = []
    for k, (q, h) in enumerate(profile):
        rings.append([(at[0] + q * r * (0.84 + 0.32 * ((seed * 7 + i * 5 + k * 3) % 8) / 8) * math.cos(math.tau * (i + 0.5 * (k % 2)) / sides),
            at[1] + tall * h, at[2] - q * r * (0.84 + 0.32 * ((seed * 5 + i * 3 + k * 7) % 8) / 8) * math.sin(math.tau * (i + 0.5 * (k % 2)) / sides)) for i in range(sides)])
    m.solid(ON, rings, smooth=True, shade=0.86 + 0.14 * ((seed * 3) % 5) / 4)


def walls(y):
    stone, pale = y.on("stone", (1.1, 1.06, 0.98), near(2)), y.on("daub", (1.2, 1.15, 1.05), near(1))
    runs = ((-L, L, -D, -D + T), (-L, -L + T, -D + T, D), (L - T, L, -D + T, D), (-L + T, -GATE, D - T, D), (GATE, L - T, D - T, D))
    for x0, x1, z0, z1 in runs if near(2) else runs[:3] + ((-L + T, L - T, D - T, D),):
        box(stone, x0, x1, FOOT, TOP, z0, z1)
        if near(1):                                                        # the coping, sloped both ways
            e, along = 0.12, x1 - x0 > z1 - z0
            if along:
                cut = [(TOP - 0.02, z0 - e), (TOP - 0.02, z1 + e), (TOP + 0.14, z1 + e), (TOP + 0.38, (z0 + z1) / 2), (TOP + 0.14, z0 - e)]
                pale.solid(ON, [[(x, h, z) for h, z in cut] for x in (x0 - (e if x0 == -L else 0.0), x1 + (e if x1 == L else 0.0))])
            else:
                cut = [(TOP - 0.02, x0 - e), (TOP - 0.02, x1 + e), (TOP + 0.14, x1 + e), (TOP + 0.38, (x0 + x1) / 2), (TOP + 0.14, x0 - e)]
                pale.solid(ON, [[(x, h, z) for h, x in cut] for z in (z0, z1 + e)])
    for s in (-1, 1) if near(2) else ():                                   # the gate's piers and its two leaves
        x = s * (GATE + 0.42)
        box(pale, x - 0.55, x + 0.55, 0.0, 3.0, D - T - 0.12, D + 0.12)
        if near(2):
            box(pale, x - 0.68, x + 0.68, 2.95, 3.2, D - T - 0.25, D + 0.25, shade=0.94)
        if near(1):
            turned(pale, (x, 3.2, D - T / 2), (0, 1, 0), [(0.2, 0.0), (0.38, 0.3), (0.3, 0.58), (0.05, 0.75)], of(8, 6))
        board = y.on("plank", WEATHERED)
        a, b = sorted((s * 0.03, s * (GATE - 0.12)))
        if near(1):
            count = of(4, 1)
            for i in range(count):
                u0, u1 = a + (b - a) * i / count, a + (b - a) * (i + 1) / count
                box(board, u0, u1 - 0.03, 0.15, 2.35, D - 0.55, D - 0.43, shade=(1.0, 0.86)[i % 2])
        else:
            box(board, a, b, 0.0, 2.3, D - 0.6, D - 0.4)
        if near(0):
            for h in (0.55, 1.8):
                box(y.on("iron"), a, b, h, h + 0.14, D - 0.45, D - 0.39)


def ground(y):
    box(y.on("daub", GRASS, near(1)), -L + 0.2, L - 0.2, FOOT if near(3) else -1.0, 0.06, -D + 0.2, D - 0.2)
    if not near(2):
        return
    flags = y.on("stone", (1.25, 1.2, 1.08), near(1))
    box(flags, -0.95, 0.95, 0.0, 0.12, -D + T, D + 0.2)
    box(flags, -L + T, L - T, 0.0, 0.11, -0.95, 0.75)


def beds(y):
    board, soil = y.on("plank", WEATHERED), y.on("daub", SOIL)
    w, d = BED
    for k, (x, z) in enumerate(BEDS):
        if near(1):
            box(soil, x - w + 0.05, x + w - 0.05, 0.0, 0.42, z - d + 0.05, z + d - 0.05)
            for s in (-1, 1):
                box(board, x - w - 0.06, x + w + 0.06, 0.0, 0.55, *sorted((z + s * d, z + s * (d - 0.13))))
                box(board, *sorted((x + s * w, x + s * (w - 0.13))), 0.0, 0.54, z - d, z + d)
        else:
            box(soil if near(2) else y.on("cloth", DEEP), x - w, x + w, 0.0, 0.45, z - d, z + d)
        if not near(2):
            continue
        rows, count = of(3, 3, 3), of(4, 4, 1)
        for r in range(rows):
            v = z - d + 0.55 + r * (2 * d - 1.1) / (rows - 1)
            for i in range(count):
                u = x + (0.0 if count == 1 else -w + 0.5 + i * (2 * w - 1.0) / (count - 1))
                seed = i + 5 * r + 11 * k
                if count == 1:                                             # a row in one piece
                    box(y.on("cloth", (PALE_LEAF, DEEP, LEAF, DEEP)[k]), x - w + 0.25, x + w - 0.25, 0.4, 0.85, v - 0.25, v + 0.25)
                elif k == 0:                                               # cabbages
                    clump(y.on("cloth", PALE_LEAF if (i + r) % 3 else (0.6, 0.85, 0.5)), (u, 0.38, v), 0.42, 0.5, of(5, 4), seed, True)
                elif k == 1:                                               # leeks: a fan of upright leaves
                    for q in (-1, 1) if near(0) else (0,):
                        timber(y.on("cloth", LEAF), (u, 0.38, v), (u + 0.24 * q, 1.25, v + 0.08 * q), 0.16, 0.08, taper=0.3)
                elif k == 2:                                               # flowers over their leaves
                    clump(y.on("cloth", DEEP), (u, 0.38, v), 0.36, 0.5, of(5, 4), seed, True)
                    if near(0):
                        clump(y.on("cloth", ((1.9, 0.35, 0.25), (2.2, 1.9, 1.3), (1.0, 0.45, 1.3))[(i + 2 * r) % 3]), (u, 0.78, v), 0.24, 0.24, 4, seed + 3, True)
                else:                                                      # herbs
                    clump(y.on("cloth", (LEAF, (0.5, 0.65, 0.42))[(i + r) % 2]), (u, 0.38, v), 0.38, 0.42 + 0.25 * (r % 2), of(5, 4), seed, True)


def dipping_well(y):
    pale, sides = y.on("daub", PALE), of(8, 8, 6, 6)
    if near(2):
        ring(y.on("stone", (1.1, 1.06, 1.0)), 0.72, 1.12, 0.0, 1.15, sides)
        ring(pale, 0.66, 1.22, 1.13, 1.35, sides)
        turned(y.on("daub", (0.12, 0.2, 0.22)), (0, 0, 0), (0, 1, 0), [(0.8, 0.1), (0.8, 0.85)], sides)


def arbour(y):
    """Posts and laths against the back wall, a bench under them, a vine over them."""
    oak, leaf = y.on("beam", WEATHERED), y.on("cloth", LEAF)
    z0, z1, w, h = -D + T + 0.15, -D + T + 2.1, 2.3, 3.9
    if near(2):
        for x in (-w, w):
            for z in (z0, z1):
                box(oak, x - 0.13, x + 0.13, 0.0, h, z - 0.13, z + 0.13)
    if near(1):
        for z in (z0, z1):
            timber(oak, (-w - 0.4, h, z), (w + 0.4, h, z), 0.2, 0.22)
        for i in range(of(7, 4)):
            x = -w + 2 * w * i / of(6, 3)
            timber(oak, (x, h + 0.16, z0 - 0.3), (x, h + 0.16, z1 + 0.4), 0.12, 0.14)
        box(y.on("plank", WEATHERED), -1.6, 1.6, 0.85, 1.0, z0 + 0.1, z0 + 0.8)
        for x in (-1.35, 1.35):
            box(oak, x - 0.12, x + 0.12, 0.0, 0.87, z0 + 0.15, z0 + 0.75)
        for x in (-w, w):                                                  # the vine's stems up the front posts
            timber(y.on("plank"), (x + 0.2, 0.0, z1 + 0.15), (x - 0.1, h, z1 + 0.18), 0.12, 0.12)
        for i in range(of(8, 6)):
            u = -w - 0.1 + (2 * w + 0.2) * ((i * 0.618) % 1.0)
            v = z0 + 0.2 + (z1 - z0) * ((i * 0.414 + 0.1) % 1.0)
            clump(y.on("cloth", LEAF if i % 3 else DEEP), (u, h + 0.02, v), 0.8, 0.6, of(5, 4), i)
        for x in (-w, w) if near(0) else ():
            for k in range(2):
                clump(leaf, (x, 0.9 + 1.4 * k, z1 + 0.05), 0.42, 1.35, 4, k + 4)
    elif near(2):
        box(leaf, -w - 0.4, w + 0.4, h, h + 0.5, z0 - 0.2, z1 + 0.3)


def tree(y, x, z, seed):
    trunk = y.on("plank", (0.8, 0.75, 0.68))
    turned(trunk, (x, 0.0, z), (0.06, 1, 0.04), [(0.24, 0.0), (0.15, 0.5), (0.14, 2.6)] if near(2) else [(0.2, 0.0), (0.2, 2.6)], of(6, 5, 4, 3))
    if near(1):
        for q in (-1, 1):
            timber(trunk, (x + 0.1, 2.0, z), (x + q * 0.75, 3.0, z + q * 0.35), 0.12, 0.12)
    crowns = ((0.0, 2.5, 0.0, 1.15, 1.75), (0.6, 2.3, 0.5, 0.95, 1.35), (-0.6, 2.25, -0.4, 1.0, 1.4), (-0.15, 2.4, 0.8, 0.75, 1.1), (0.2, 2.5, -0.8, 0.8, 1.15))
    for k, (dx, h, dz, r, tall) in enumerate(crowns[:of(3, 3, 1, 1)]):
        big = 1.0 if near(1) else 1.3
        clump(y.on("cloth", (LEAF, DEEP, (0.5, 0.78, 0.24))[k % 3]), (x + 0.1 + dx, h + 0.1, z + dz), r * big, tall * (1.0 if near(1) else 1.1), of(6, 6, 5, 4), seed + k)
    for i in range(of(4, 0, 0, 0)):                                        # apples
        a, up = seed + i * 2.399, 2.95 + 0.16 * i
        turned(y.on("cloth", (1.6, 0.3, 0.14)), (x + 0.1 + 1.02 * math.cos(a), up, z + 1.02 * math.sin(a)), (0, 1, 0), [(0.08, 0.0), (0.14, 0.12), (0.06, 0.24)], 4)


def built(at):
    """The garden at one level."""
    y = Yard()
    ground(y)
    walls(y)
    beds(y)
    dipping_well(y)
    arbour(y)
    for i, (x, z) in enumerate(((-7.1, -5.1), (7.1, -5.1), (-7.1, 5.0), (7.1, 5.0))):
        tree(y, x, z, 3 * i + 1)
    if near(0):                                                            # a watering jar and a basket by the well
        turned(y.on("cloth", (1.25, 0.6, 0.32)), (1.5, 0.1, 0.35), (0, 1, 0), [(0.2, 0.0), (0.33, 0.35), (0.18, 0.7), (0.22, 0.78)], 7)
        turned(y.on("cloth", HEMP), (-1.5, 0.1, 0.3), (0, 1, 0), [(0.3, 0.0), (0.42, 0.4)], 8)
        turned(y.on("cloth", PALE_LEAF), (-1.5, 0.48, 0.3), (0, 1, 0), [(0.38, 0.0), (0.12, 0.2)], 7)
    return {"wall": y.laid()}


def main():
    hh.write(NAME, "tools/map3d/street", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None)


if __name__ == "__main__":
    main()
