#!/usr/bin/env python3
"""Builds the fountain of the 3D map's market places by hand, with the mason of the palaces.

  python3 tools/map3d/street/build_fountain.py [out.glb]

In metres, twice life size like the houses: x to the right, y up, z towards the front, the ground at
0. Two eight-sided steps, an eight-sided basin with a panel in every side, and in its middle a
square pillar with gables and a finial; four bronze spouts throw their water into the basin.

Four levels of detail in one file (palaces/hand_house.py), two kinds of surface: wall (the shared
street_merchants.tres, yard.py) and trim, the water (town_kit/street_water.tres).
"""
import math
import sys

import numpy as np

from yard import ON, PALE, Yard, box, ring, turned  # noqa: I001
import hand_house as hh
from build_palaces import Face
from hand_house import near, of, timber

NAME = "fountain"
FOOT = -18.0
SIDES = 8
TURN = math.tau / 16          # a side to the front, not a corner
RIM, WATER = 2.35, 2.0        # the basin's top, the water in it
OUT, IN = 3.5, 2.85           # its radii at the corners
BRONZE = (1.7, 1.25, 0.6)     # on the iron
FLAT = math.cos(math.tau / 16)            # a side's distance from the middle, of the corner's


def steps(y):
    stone, pale = y.on("stone", (1.15, 1.12, 1.05), near(1)), y.on("daub", PALE, near(2))
    for i, (r, low, top) in enumerate(((5.1, FOOT, 0.45), (4.35, 0.3, 0.9))):
        turned(stone, (0, 0, 0), (0, 1, 0), [(r, low), (r, top)], SIDES, smooth=False, turn=TURN)
        if near(1):
            turned(pale, (0, 0, 0), (0, 1, 0), [(r + 0.09, top - 0.17), (r + 0.09, top - 0.04), (r + 0.03, top + 0.01)], SIDES, smooth=False, turn=TURN)


def basin(y, water):
    pale, dark = y.on("daub", PALE, near(2)), y.on("daub", (1.0, 0.96, 0.88), near(2))
    if near(2):
        ring(dark, IN, OUT - 0.14, 0.85, RIM - 0.2, SIDES, turn=TURN)
        ring(pale, IN - 0.1, OUT + 0.14, RIM - 0.26, RIM, SIDES, turn=TURN)
    else:
        turned(pale, (0, 0, 0), (0, 1, 0), [(OUT, 0.8), (OUT, WATER - 0.02)], SIDES, smooth=False, turn=TURN)
    if near(1):
        ring(pale, OUT - 0.3, OUT + 0.12, 0.85, 1.12, SIDES, turn=TURN)
        for i in range(SIDES):
            a = TURN + math.tau * i / SIDES
            f = Face(math.sin(a) * (OUT - 0.1), math.cos(a) * (OUT - 0.1), (math.sin(a), 0.0, math.cos(a)))
            f.box(pale, -0.2, 0.2, 1.1, RIM - 0.24, -0.25, 0.1, ON, shade=0.96)          # a pier on each corner
            b = TURN + math.tau * (i + 0.5) / SIDES
            g = Face(math.sin(b) * (OUT - 0.14) * FLAT, math.cos(b) * (OUT - 0.14) * FLAT, (math.sin(b), 0.0, math.cos(b)))
            if near(0):                                                    # a lozenge in each panel, with a rose on it
                centre, w, h = 1.62, 0.62, 0.38
                rim = lambda k, o: [g.p(u * k, centre + v * k, o) for u, v in ((-w, 0), (0, -h), (w, 0), (0, h))]
                pale.solid(ON, [rim(1.0, -0.05), rim(1.0, 0.05), rim(0.8, 0.1)])
                turned(pale, g.p(0.0, centre, 0.08), g.out, [(0.17, 0.0), (0.08, 0.1)], 6, smooth=False)
    sea = water.on("daub", (0.2, 0.42, 0.46), near(2))
    turned(sea, (0, 0, 0), (0, 1, 0), [(IN + 0.05 if near(2) else IN, WATER - 0.4), (IN + 0.05 if near(2) else IN, WATER)], SIDES, smooth=False, turn=TURN)


def pillar(y):
    pale, stone = y.on("daub", PALE, near(1)), y.on("daub", (1.15, 1.1, 1.0))
    if not near(2):
        box(pale, -0.6, 0.6, WATER - 0.5, 5.6, -0.6, 0.6)
        pale.solid(ON, [[(-0.8, 5.5, -0.8), (0.8, 5.5, -0.8), (0.8, 5.5, 0.8), (-0.8, 5.5, 0.8)], [(0.0, 8.3, 0.0)] * 4])
        return
    square = lambda k, h: [(-k, h, -k), (k, h, -k), (k, h, k), (-k, h, k)]
    pale.solid(ON, [square(k, h) for k, h in ((0.95, 1.5), (0.95, 2.55), (0.68, 2.85), (0.6, 5.3), (0.86, 5.6), (0.86, 5.85))])
    if near(1):
        pale.solid(ON, [square(k, h) for k, h in ((0.72, 3.05), (0.78, 3.12), (0.72, 3.2))])
        for a in (0, 1, 2, 3):
            out = ((0, 0, 1), (1, 0, 0), (0, 0, -1), (-1, 0, 0))[a]
            f = Face(out[0] * 0.62, out[2] * 0.62, out)
            for u in (-0.42, 0.42):                                        # the framed face behind each spout
                f.box(stone, u - 0.09, u + 0.09, 3.2, 5.2, -0.1, 0.09, ON)
            gable = [(-0.86, 5.84), (0.86, 5.84), (0.0, 7.0)]              # its gable
            pale.solid(ON, [[Face(0, 0, out).p(u, h, o) for u, h in gable] for o in (0.5, 0.88)])
            if near(0):
                turned(stone, Face(0, 0, out).p(0.0, 6.2, 0.86), out, [(0.24, 0.0), (0.16, 0.09)], 8, smooth=False)
        for sx in (-1, 1):
            for sz in (-1, 1):                                             # a pinnacle on each corner
                pale.solid(ON, [[(sx * 0.8 + dx * k, h, sz * 0.8 + dz * k) for dx, dz in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for k, h in ((0.13, 5.8), (0.13, 6.5), (0.01, 7.1))])
    pale.solid(ON, [square(k, h) for k, h in ((0.62, 5.8), (0.5, 6.6), (0.13, 8.2))])
    turned(pale, (0, 8.1, 0), (0, 1, 0), [(0.14, 0.0), (0.33, 0.25), (0.26, 0.5), (0.05, 0.95)], of(8, 6, 4))


def spouts(y, water):
    if not near(2):
        return
    bronze, foam = y.on("iron", BRONZE), water.on("daub", (1.5, 1.8, 1.85))
    for a in range(4):
        out = np.array(((0, 0, 1), (1, 0, 0), (0, 0, -1), (-1, 0, 0))[a], float)
        side = np.cross((0, 1, 0), out)
        at = lambda o, h: out * o + np.array((0.0, h, 0.0))
        if near(1):
            turned(bronze, at(0.6, 4.05), out, [(0.3, 0.0), (0.3, 0.07), (0.17, 0.16)], 8, smooth=False)
        timber(bronze, at(0.6, 4.05), at(1.15, 4.12), 0.15, 0.15)
        count = of(6, 4, 2)
        rings = []
        for i in range(count + 1):
            k = i / count                                                  # it leaves level and falls
            r = 0.055 + 0.06 * k
            c = at(1.1 + 1.0 * k, 4.12 - 2.13 * k * k)
            slope = np.array((0.0, 2 * 2.13 * k, 0.0)) + out * 0.0
            up = out * slope[1] + np.array((0.0, 1.0, 0.0))
            up /= np.linalg.norm(up)
            rings.append([c + side * r * u + up * r * v for u, v in ((-1, 0), (0, -1), (1, 0), (0, 1))])
        foam.solid(ON, rings, smooth=True)
        if near(1):
            turned(foam, at(2.1, WATER - 0.02), (0, 1, 0), [(0.42, 0.0), (0.38, 0.035), (0.12, 0.11)], 8, shade=0.7)


def built(at):
    """The fountain at one level."""
    y, water = Yard(), Yard()
    steps(y)
    basin(y, water)
    pillar(y)
    spouts(y, water)
    return {"wall": y.laid(), "trim": water.laid()}


def main():
    hh.write(NAME, "tools/map3d/street", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None)


if __name__ == "__main__":
    main()
