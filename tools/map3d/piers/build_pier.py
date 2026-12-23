#!/usr/bin/env python3
"""Builds the pier of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/piers/build_pier.py [out.glb]

In metres, twice life size: x out to sea, y 0 the deck, the water 1.6 m under it (pier_parts.py).
A port's jetty as one stood about 1450: a stone landing at the shore, which a town's quay steps down
to; bents of oak piles with the water open between them, a deck of boards; a rounded head of
coursed stone with an iron fire basket to steer by. A treadwheel crane stands on the deck, its jib
turned towards the ship that lies alongside. The two berths (tools/map3d/bake_houses.py, _BERTHS)
lie 6.2 m either side of the axis: the piles there are what a ship leans on.

The file holds the pier four times, its four levels of detail (palaces/hand_house.py), one surface
each: wall, laid on the merchants' atlas (assets/3D/buildings/town_kit/) and bound in
scenes/models/buildings/pier.tscn.
"""
import math
import sys

import numpy as np

import pier_parts as pp
from pier_parts import DARK, GOLD, IRON, OAK, SEA, bp, hh
from hand_house import block, near, of, timber

NAME = "pier"
FOOT = -5.89
LAND, BOARDS, STONE_HEAD, TIP = -30.0, -25.4, 20.6, 29.86
HALF = 5.55                   # the deck's half breadth; the piles stand just outside it, at the berths' line
HEAD = 7.55                   # the stone head's


def built(at):
    yard = pp.Yard()
    m = yard.wood
    # the landing and the head
    pp.quay_wall(yard, [(LAND + 0.15, -HALF - 0.1), (BOARDS, -HALF - 0.1), (BOARDS, HALF + 0.1), (LAND + 0.15, HALF + 0.1)], FOOT, batter=0.0)
    n = of(8, 5, 4, 3)
    arc = [(TIP - 5.0 + 5.0 * math.sin(a), -HEAD + 5.0 - 5.0 * math.cos(a)) for a in np.linspace(0, math.pi / 2, n)]
    outline = [(STONE_HEAD, -HEAD + 1.6), (STONE_HEAD + 1.6, -HEAD)] + arc + [(x, -z) for x, z in arc[::-1]] + [(STONE_HEAD + 1.6, HEAD), (STONE_HEAD, HEAD - 1.6)]
    pp.quay_wall(yard, outline, FOOT, batter=0.0)
    # the jetty between them
    pp.deck(yard, BOARDS, STONE_HEAD, lambda x: HALF, board=of(1.05, 1.9, 4.6, 46.0))
    xs = np.linspace(BOARDS + 2.2, STONE_HEAD - 2.2, of(10, 10, 5, 2))
    for i, x in enumerate(xs):
        pp.trestle(m, (x, 0.0), HALF + 0.35, FOOT, rise=of(1.25, 1.25, 1.1, 0.9) if i % 2 or not near(1) else 0.35)
    for s in (-1, 1):
        if near(2):
            timber(m, (BOARDS, -0.5, s * (HALF - 0.1)), (STONE_HEAD, -0.5, s * (HALF - 0.1)), 0.4, 0.62, DARK)       # the outer beams
        if near(1):
            timber(m, (BOARDS, 0.12, s * (HALF - 0.18)), (STONE_HEAD, 0.12, s * (HALF - 0.18)), 0.3, 0.3, OAK)         # the kerb
            timber(m, (BOARDS, SEA + 0.35, s * (HALF + 0.72)), (STONE_HEAD, SEA + 0.35, s * (HALF + 0.72)), 0.24, 0.42, OAK)      # the wale ships rub on
    if near(0):
        for x in xs[1::2]:                                                                    # an iron band round each tall pile's head
            for s in (-1, 1):
                band = bp.Mason()
                block(band, x - 0.36, x + 0.36, 0.98, 1.12, s * (HALF + 0.35) - 0.36, s * (HALF + 0.35) + 0.36, IRON)
                pp.merge(m, pp.shown(band, lambda n: abs(n[1]) > 0.9))
    # the head: bollards, fenders, the ladder, the fire basket
    for x, z in ((22.6, -6.2), (22.6, 6.2), (27.6, -4.6), (27.6, 4.6)):
        if near(2):
            pp.bollard(m, x, z)
    if near(1):
        for s in (-1, 1):
            pp.fender(m, 23.4, s * (HEAD + 0.1), (0, s), FOOT, 0.1)
        pp.fender(m, TIP - 0.12, 0.0, (1, 0), FOOT, 0.1)
    pole = (28.2, 0.0)
    timber(m, (pole[0], -0.1, 0.0), (pole[0], 6.2, 0.0), 0.36, 0.36, DARK, taper=0.75)
    if near(2):
        bp.lathe(m, pole[0], 0.0, [(0.3, 6.1), (0.75, 7.3)], of(8, 6, 4), IRON, smooth=False)
        bp.lathe(m, pole[0], 0.0, [(0.55, 7.2), (0.3, 7.7)], of(7, 5, 4), GOLD, smooth=False)       # the billets in it
    if near(0):
        for dx, dz in ((1.2, 0), (-1.2, 0), (0, 1.2), (0, -1.2)):
            timber(m, (pole[0] + dx, 0.0, dz), (pole[0], 1.7, 0.0), 0.2, 0.24, DARK)
        pp.ladder(m, 26.2, HEAD - 0.6, (0.28, 0.96), SEA - 0.4)
    # the crane and what it has landed
    pp.treadwheel_crane(m, -90.0 + 26.0, (7.2, 0.0, -0.4))
    if near(2):
        for x, z in ((-13.0, -3.6), (-11.6, -4.0), (-12.2, -2.5), (13.6, 3.9)):
            pp.barrel(m, x, z)
        pp.crate(m, -17.2, 3.4, turn=12.0)
        pp.crate(m, -15.4, 3.9, size=(1.3, 1.0, 1.1), turn=-8.0)
    if near(1):
        pp.crate(m, -16.9, 3.5, y=1.2, size=(1.1, 0.8, 0.9), turn=30.0)
        pp.sacks(yard, [(15.6, 0.0, -3.8, 10.0), (15.4, 0.0, -2.7, -6.0), (15.5, 0.6, -3.25, 4.0), (17.2, 0.0, -3.4, 80.0)])
    pp.coil(m, 24.4, -4.4)
    return {"wall": yard.surface()}


def main():
    hh.write(NAME, "tools/map3d/piers", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None, origin=(0.0, 0.0, 0.0))


if __name__ == "__main__":
    main()
