#!/usr/bin/env python3
"""Builds the capital's cliff harbour of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/piers/build_pier_cliff.py [out.glb]

In metres, twice life size: x out to sea, y 0 the deck, the water 1.6 m under it (pier_parts.py).
A rock with a castle on its head. A stone quay slants along its foot; from the quay a boarded arm
on piles runs across the bay to a round stone head with a fire basket, and what lies between arm
and rock is sheltered water. Three flights of steps climb the rock from the quay to the castle's
gate; a treadwheel crane and a round tower stand on the quay's other end. The castle stands inside
bake_houses' `_HEADS["pier_cliff"]` box; ships lie along the arm's outer side and along the
slanting quay (`_BERTHS`).

The file holds the harbour four times, its four levels of detail (palaces/hand_house.py), three
surfaces each: wall, laid on the merchants' atlas (assets/3D/buildings/town_kit/), and the rock's two,
trim and dressed (rock.py), in the land's own pictures; all are bound in scenes/models/buildings/pier_cliff.tscn.
"""
import sys

import numpy as np

import cliff_parts as cp
import pier_parts as pp
from pier_parts import DARK, OAK, SEA, STONE, bp
from hand_house import block, near, of, timber
from rock import rock

NAME = "pier_cliff"
FOOT = -9.52
TOP = 38.0                    # the rock's head, and the castle's ground
OUT = np.array((0.845, 0.535))          # the slanting quay's face looks this way (x, z)
WAY = np.array((-0.535, 0.845))         # and runs this way
BERTH = np.array((48.5, 10.0))
ARM = (54.0, 65.4, -43.5, -16.7)        # x, z of the boarded arm
RISE = TOP / 3                # one flight
BOX = (-70.23, 60.0, -64.75, 64.75)     # the rock's own room: the table's width and depth
BEDS = ((0.06, 0.22), (0.25, 0.14), (0.46, 0.27), (0.74, 0.17), (1.0, 0.0))      # and its beds (rock.rock)


def at(s, d, y=None):
    """A place on the slanting quay: `s` along its face from the berth, `d` in from the face."""
    p = BERTH + WAY * s - OUT * d
    return (p[0], p[1]) if y is None else (p[0], y, p[1])


QUAY = [(ARM[1], ARM[3]), at(38.0, 0.0), at(38.0, 21.0), at(10.0, 24.0), at(-20.0, 16.0), (ARM[0] - 3.0, ARM[3])]


def quay(yard):
    m = yard.wood
    pp.quay_wall(yard, QUAY, FOOT, batter=0.0)
    if near(2):
        for s in of((-22.0, -11.0, 0.0, 11.0, 22.0, 33.0), (-22.0, -11.0, 0.0, 11.0, 22.0, 33.0), (-15.0, 5.0, 28.0)):
            pp.bollard(m, *at(s, 1.3))
    if near(1):
        for s in of((-24.0, -16.0, -8.0, 0.0, 8.0, 16.0, 24.0, 32.0), (-20.0, -5.0, 10.0, 25.0)):
            pp.fender(m, *at(s, -0.1), OUT, FOOT, 0.1)
    if near(0):
        for s in (-19.5, 13.5):
            pp.ladder(m, *at(s, -0.1), OUT, SEA - 0.6)
    if near(2):
        pp.treadwheel_crane(m, 57.7, at(23.0, 6.0, 0.0))
    x, z = at(34.0, 7.0)
    if not near(2):
        cp.stump(yard.stone, x - 4.4, x + 4.4, -0.6, 14.6, z - 4.4, z + 4.4)
        return
    cp.tower(yard, x, z, 4.6, -0.6, 13.0, crown=0.6)
    if near(1):
        for s, d in ((-24.0, 6.0), (-22.6, 5.2), (-23.2, 7.0), (13.0, 9.4), (14.4, 8.6)):
            pp.barrel(m, *at(s, d))
        for s, d, turn in ((-17.0, 7.4, 20.0), (-15.6, 6.4, -30.0), (12.6, 6.0, 50.0), (31.0, 3.6, 10.0)):
            pp.crate(m, *at(s, d), turn=turn)
        pp.sacks(yard, [(*at(-8.0, 6.4, 0.0), 40.0), (*at(-7.0, 6.2, 0.0), 30.0), (*at(-7.5, 6.3, 0.6), 36.0)])


def arm(yard):
    x0, x1, z0, z1 = ARM
    m, mid, half = yard.wood, (x0 + x1) / 2, (x1 - x0) / 2
    pp.deck(yard, z0, z1, lambda z: half, board=of(1.05, 2.1, 5.0, 40.0), along="z", mid=mid)
    if near(2):
        zs = np.linspace(z0 + 1.4, z1 - 2.4, of(6, 6, 3))
        for i, z in enumerate(zs):
            pp.trestle(m, (mid, z), half + 0.3, FOOT, across=(1.0, 0.0), rise=1.25 if i % 2 == 0 or not near(1) else 0.35)
            if near(1):
                timber(m, (mid, FOOT, z), (mid, -0.4, z), 0.6, 0.6, DARK)
        for s in (-1, 1):
            timber(m, (mid + s * (half - 0.1), -0.5, z0), (mid + s * (half - 0.1), -0.5, z1), 0.4, 0.62, DARK)
    if near(1):
        for s in (-1, 1):
            timber(m, (mid + s * (half - 0.18), 0.12, z0), (mid + s * (half - 0.18), 0.12, z1), 0.3, 0.3, OAK)
            timber(m, (mid + s * (half + 0.66), SEA + 0.35, z0), (mid + s * (half + 0.66), SEA + 0.35, z1), 0.24, 0.42, OAK)
        for x, z in ((56.4, -26.0), (57.6, -27.2), (56.2, -27.8)):
            pp.barrel(m, x, z)
        pp.crate(m, 57.0, -36.0, turn=14.0)
    pp.coil(m, 63.0, -39.0)
    n = of(16, 12, 8, 5)                                   # the round head
    a = np.arange(n) * 2 * np.pi / n
    pp.quay_wall(yard, [(59.7 + 10.0 * np.cos(q), -52.4 + 10.0 * np.sin(q)) for q in a], FOOT, batter=0.0)
    if near(2):
        for q in (-0.4, 0.5, 2.7, 3.7):
            pp.bollard(m, 59.7 + 8.4 * np.cos(q), -52.4 + 8.4 * np.sin(q))
        pp.beacon(m, 59.7, -52.4)


def stair(yard):
    """Three flights to and fro, all one mass of stone against the rock, and the landings between."""
    low, high = -12.0, 8.0
    lane = lambda i: 12.4 + 4.8 * i
    if not near(2):                                        # from very far two masses, one behind the other
        cp.slab(yard.stone, at(high + 5.0, lane(0), RISE), at(low - 5.0, lane(0), 2.0), 4.8, -0.5, 0.0)
        cp.slab(yard.stone, at(high + 5.0, lane(2) - 2.4, TOP), at(low - 5.0, lane(2) - 2.4, TOP - RISE), 9.6, -0.5, 0.0)
        return
    for i in range(3):
        a, b = (low, high) if i % 2 == 0 else (high, low)
        y = RISE * i
        cp.flight(yard, at(a, lane(i), y), at(b, lane(i), y + RISE), 4.2, -0.5, wall=(-1,) if i % 2 == 0 else (1,))
    for i, s0, s1 in ((1, high, high + 5.0), (2, low - 5.0, low), (3, high, high + 5.0)):
        d0, d1 = lane(i - 1) - 2.1, (lane(i) + 2.1 if i < 3 else lane(2) + 6.0)
        own = bp.Mason()
        mid = (d0 + d1) / 2
        cp.slab(own, at(s0, mid, RISE * i), at(s1, mid, RISE * i), d1 - d0, -0.5, 0.0)
        pp.merge(yard.stone, pp.shown(own, lambda n: n[1] < -0.5))
        if near(2):                                        # its breastworks: outward, and at its end
            end = s1 + 0.3 if s0 == high else s0 - 0.3
            cp.slab(yard.stone, at(s0, d0 - 0.3, RISE * i + 1.5), at(s1, d0 - 0.3, RISE * i + 1.5), 0.6, -0.5, 0.0, shade=1.04)
            cp.slab(yard.stone, at(end, d0 - 0.6, RISE * i + 1.5), at(end, d1, RISE * i + 1.5), 0.6, -0.5, 0.0, shade=1.04)


def castle(yard):
    x0, x1, z0, z1 = -46.0, 11.0, -41.0, 41.0
    low, walk, head = TOP - 1.5, TOP + 8.0, TOP + 11.0
    towers = [(x0, z0, 3.6), (x0, z1, 3.6), (x1, z0, 3.6), (x1, z1, 3.6)]
    if not near(2):                                        # from very far the castle is one block with its towers
        cp.stump(yard.stone, x0, x1, low, walk, z0, z1)
        for x, z, r in towers:
            cp.stump(yard.stone, x - r, x + r, low, head + 1.2, z - r, z + r)
        cp.stump(yard.stone, 4.0, 14.6, low, TOP + 15.0, 1.0, 12.0)
        cp.stump(yard.stone, -36.5, -21.5, low, 62.36, 16.5, 31.5)
        return
    own = bp.Mason()                                       # the court is cobbled
    cp.slab(own, (x0, TOP + 0.7, 0.0), (x1, TOP + 0.7, 0.0), z1 - z0, TOP, 0.0, shade=0.8)
    pp.merge(yard.stone, pp.shown(own, lambda n: n[1] < 0.5))
    for a, b, n in (((x1, z0), (x1, 1.5), 6), ((x1, 11.5), (x1, z1), 5), ((x1, z1), (x0, z1), 0), ((x0, z1), (x0, z0), 0), ((x0, z0), (x1, z0), 0)):
        cp.curtain(yard, a, b, low, walk, thick=2.4, out=-1, slits=n)
    for x, z, r in towers + [(x0, 0.0, 3.4), (-18.0, z0, 3.4)]:
        cp.tower(yard, x, z, r, low, head)
    cp.block_tower(yard, 4.6, 14.4, 1.4, 11.6, low, TOP + 13.4)
    cp.gate(yard, 14.4, 6.5, TOP, 3.6, 3.6, (1, 0))
    if near(0):
        for z in (4.2, 6.5, 8.8):
            timber(yard.wood, (14.5, TOP + 9.0, z), (14.5, TOP + 11.0, z), 0.6, 0.2, pp.IRON)
    cp.tower(yard, -29.0, 24.0, 7.6, low, 60.6, crown=0.7, teeth=1.76)          # the great tower
    cp.hall(yard, -42.0, -29.0, -36.0, 6.0, low, TOP + 7.0, TOP + 14.0)
    cp.hall(yard, -13.0, -4.0, -36.0, -16.0, low, TOP + 5.0, TOP + 10.0)
    if near(1):
        for x, z in ((-20.0, 0.0), (-18.6, -0.8), (-8.0, 30.0)):
            pp.barrel(yard.wood, x, z, TOP + 0.3)


FOOTLINE = [(8, -56), (15, -62.5), (27, -61), (38, -54), (35, -45), (41, -38), (40, -26), (34, -10), (27, 2), (22, 14), (20, 26), (16, 41), (9, 55),
    (-4, 63.5), (-15, 59), (-26, 64), (-40, 62.5), (-51, 55), (-64, 53), (-69.2, 40), (-65, 24), (-69.5, 10), (-69, -11), (-63, -23), (-68, -38),
    (-62, -55), (-47, -59), (-36, -64), (-24, -59), (-9, -63.5)]
HEADLINE = [(8, -46), (15.5, -44.5), (17, -32), (18, -18), (21, -6), (23, 3), (21, 12), (17, 20), (16.5, 34), (15, 45), (5, 46.3), (-20, 46.3),
    (-44, 46.3), (-50, 44), (-51, 16), (-51, -14), (-50.5, -42), (-44, -46.3), (-22, -46.3), (-4, -46.3)]


def built(at_):
    yard = cp.Works()
    quay(yard)
    arm(yard)
    stair(yard)
    castle(yard)
    return {"wall": yard.surface(), **rock(FOOTLINE, HEADLINE, FOOT, TOP, BOX, BEDS, seed=8, keep_off=[QUAY], blocks=18)}


def main():
    import hand_house as hh
    hh.write(NAME, "tools/map3d/piers", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None, origin=(0.0, 0.0, 0.0))


if __name__ == "__main__":
    main()
