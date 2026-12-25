#!/usr/bin/env python3
"""Builds the small cliff landing of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/piers/build_pier_stair.py [out.glb]

In metres, twice life size: x out to sea, y 0 the deck, the water 1.6 m under it (pier_parts.py).
The harbour of a town that stands on a cliff: a jetty of piles and boards runs out from a stone
quay; from the quay a stair climbs the rock in two flights with a landing between them; on the
rock's head a small walled court, its gate at the stair's top, a round tower on each corner. The
court stands inside bake_houses' `_HEADS["pier_stair"]` box, and ships lie along the jetty's two
sides (`_BERTHS`).

The file holds the harbour four times, its four levels of detail (palaces/hand_house.py), three
surfaces each: wall, laid on the merchants' atlas (assets/3D/buildings/town_kit/), and the rock's two,
trim and dressed (rock.py), in the land's own pictures; all are bound in scenes/models/buildings/pier_stair.tscn.
"""
import sys

import numpy as np

import cliff_parts as cp
import pier_parts as pp
from pier_parts import DARK, OAK, SEA, bp, hh
from hand_house import block, near, of, timber
from rock import rock

NAME = "pier_stair"
FOOT = -7.14
TOP = 19.0                    # the rock's head, and the court's ground
JETTY = (10.0, 29.7, -14.2, 0.6)        # x, z of the boarded jetty
QUAY = (-9.0, 10.4, -19.2, 4.6)         # and of the stone quay
MID = 9.5                     # the landing between the two flights
BOX = (-30.05, 6.0, -28.55, 28.55)      # the rock's own room: the table's width and depth
BEDS = ((0.09, 0.22), (0.32, 0.22), (0.55, 0.22), (0.8, 0.14), (1.0, 0.0))      # and its beds (rock.rock)


def jetty(yard):
    x0, x1, z0, z1 = JETTY
    m, mid, half = yard.wood, (z0 + z1) / 2, (z1 - z0) / 2
    pp.deck(yard, x0, x1, lambda x: half, board=of(1.05, 2.1, 5.0, 40.0), mid=mid)
    xs = np.linspace(x0 + 2.4, x1 - 0.4, of(5, 5, 3, 2))
    for i, x in enumerate(xs if near(2) else []):
        pp.trestle(m, (x, mid), half + 0.3, FOOT, rise=1.25 if i % 2 == 0 or not near(1) else 0.35)
        if near(1):
            timber(m, (x, FOOT, mid), (x, -0.4, mid), 0.6, 0.6, DARK)
    if near(2):
        for s in (-1, 1):
            timber(m, (x0, -0.5, mid + s * (half - 0.1)), (x1, -0.5, mid + s * (half - 0.1)), 0.4, 0.62, DARK)
    if near(1):
        for s in (-1, 1):
            timber(m, (x0, 0.12, mid + s * (half - 0.18)), (x1, 0.12, mid + s * (half - 0.18)), 0.3, 0.3, OAK)
            timber(m, (x0, SEA + 0.35, mid + s * (half + 0.66)), (x1, SEA + 0.35, mid + s * (half + 0.66)), 0.24, 0.42, OAK)
    if near(2):
        for x, z in ((14.0, -11.8), (15.4, -12.2), (14.8, -10.6)):
            pp.barrel(m, x, z)
        pp.crate(m, 22.6, -1.6, turn=14.0)
        pp.crate(m, 24.2, -2.2, size=(1.2, 1.0, 1.1), turn=-10.0)
    if near(1):
        pp.sacks(yard, [(19.0, 0.0, -11.6, 0.0), (19.1, 0.0, -10.5, 8.0), (19.0, 0.6, -11.0, -4.0)])
    pp.coil(m, 27.0, -11.0)


def quay(yard):
    x0, x1, z0, z1 = QUAY
    m = yard.wood
    pp.quay_wall(yard, [(x0, z0), (x1, z0), (x1, z1), (x0, z1)], FOOT, batter=0.0)
    if near(2):
        for x, z in ((9.2, 3.2), (9.2, -17.8), (4.6, 3.6)):
            pp.bollard(m, x, z)
    if near(1):
        pp.fender(m, x1, z0 + 2.0, (1, 0), FOOT, 0.1)
        pp.fender(m, x1, z1 - 2.0, (1, 0), FOOT, 0.1)
    if near(0):
        pp.ladder(m, 6.8, z1, (0, 1), SEA - 0.6)
        pp.barrel(m, 5.2, -17.4)
        pp.barrel(m, 3.8, -17.8)
        pp.crate(m, 7.0, -16.4, turn=30.0)


def stair(yard):
    """Two flights and the landing between them, all one mass of stone against the rock."""
    cp.flight(yard, (0.0, 0.0, 1.8), (0.0, MID, -10.2), 4.0, -0.5, wall=(-1,))
    cp.flight(yard, (-4.0, MID, -10.2), (-4.0, TOP, 1.8), 4.0, -0.5, wall=())
    own = bp.Mason()
    block(own, -8.0, 2.0, -0.5, MID, -15.0, -10.2, pp.STONE)
    block(own, -9.0, -2.0, -0.5, TOP, 1.8, 7.4, pp.STONE)
    pp.merge(yard.stone, pp.shown(own, lambda n: n[1] < -0.5))
    if near(2):                                            # breastworks round the landings
        cp.slab(yard.stone, (2.3, MID + 1.5, -15.3), (2.3, MID + 1.5, -10.2), 0.6, -0.5, 0.0, shade=1.04)
        cp.slab(yard.stone, (-8.0, MID + 1.5, -15.3), (2.6, MID + 1.5, -15.3), 0.6, -0.5, 0.0, shade=1.04)
        cp.slab(yard.stone, (-1.7, TOP + 1.5, 1.8), (-1.7, TOP + 1.5, 7.7), 0.6, -0.5, 0.0, shade=1.04)
        cp.slab(yard.stone, (-7.4, TOP + 1.5, 7.7), (-1.4, TOP + 1.5, 7.7), 0.6, -0.5, 0.0, shade=1.04)


def court(yard):
    """The walled court on the rock's head."""
    x0, x1, z0, z1 = -23.4, -8.4, -16.0, 16.0
    low, walk = TOP - 1.0, TOP + 6.4
    if not near(2):                                        # from very far the court is one block with its towers
        cp.stump(yard.stone, x0, x1, low, walk + 0.8, z0, z1)
        for x, z in ((x0, z0), (x0, z1), (x1, z0), (x1, z1)):
            cp.stump(yard.stone, x - 2.4, x + 2.4, low, TOP + 9.8, z - 2.4, z + 2.4)
        cp.stump(yard.stone, -12.4, -7.2, low, 32.76, 0.8, 8.2)
        return
    for a, b, n in (((x1, z0), (x1, 1.0), 5), ((x1, 8.0), (x1, z1), 2), ((x1, z1), (x0, z1), 0), ((x0, z1), (x0, z0), 0), ((x0, z0), (x1, z0), 0)):
        cp.curtain(yard, a, b, low, walk, out=-1, slits=n if near(1) else 0)
    for x, z in ((x0, z0), (x0, z1), (x1, z0), (x1, z1)):
        cp.tower(yard, x, z, 2.5, low, TOP + 8.6)
    cp.block_tower(yard, -12.4, -7.2, 0.8, 8.2, low, 31.0, teeth=1.76)
    cp.gate(yard, -7.2, 4.5, TOP, 2.8, 3.0, (1, 0))
    if near(0):
        for z in (3.0, 6.0):
            timber(yard.wood, (-7.1, TOP + 8.0, z), (-7.1, TOP + 9.8, z), 0.5, 0.2, pp.IRON)
    cp.hall(yard, -22.4, -16.4, -12.0, 8.0, low, TOP + 4.6, TOP + 8.0)
    if near(0):
        pp.barrel(yard.wood, -15.0, -14.5, TOP + 0.2)
        pp.barrel(yard.wood, -13.6, -15.2, TOP + 0.2)


def built(at):
    yard = cp.Works()
    jetty(yard)
    quay(yard)
    stair(yard)
    foot = [(-3.0, -27.6), (4.8, -25.0), (3.0, -19.0), (-3.0, -12.0), (-3.0, 4.0), (5.0, 8.0), (3.4, 15.0), (5.0, 22.0), (-1.0, 28.4), (-9.0, 26.0),
        (-17.0, 29.0), (-27.0, 27.6), (-29.0, 18.0), (-28.6, 8.0), (-29.0, -10.0), (-28.6, -24.6), (-20.0, -28.8), (-11.0, -25.6)]
    head = [(-10.0, -20.4), (-4.6, -19.8), (-3.6, -15.0), (-6.2, -10.0), (-6.2, 6.0), (-4.0, 11.0), (-3.6, 18.0), (-9.0, 20.4),
        (-18.0, 20.6), (-26.4, 19.6), (-27.4, 8.0), (-27.4, -8.0), (-26.6, -19.4), (-18.0, -20.6)]
    court(yard)
    x0, x1, z0, z1 = QUAY
    outline = [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]
    return {"wall": yard.surface(), **rock(foot, head, FOOT, TOP, BOX, BEDS, block=6.5, bulk=2.2, cut=0.0, seed=3, keep_off=[outline], blocks=12)}


def main():
    hh.write(NAME, "tools/map3d/piers", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None, origin=(0.0, 0.0, 0.0))


if __name__ == "__main__":
    main()
