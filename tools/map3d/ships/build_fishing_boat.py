#!/usr/bin/env python3
"""Builds the fishing boat of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/ships/build_fishing_boat.py [out.glb]

In metres, twice life size: the bow towards +x, y 0 the waterline (ship_parts.py). An open boat of
about 1450 for inshore fishing, six metres long in life: clinker built, sharp at both ends, a rudder
hung on the sternpost, one short mast with a small square sail tanned red-brown in oak bark, two
oars laid along the thwarts, a heap of net, a basket and a barrel for the catch.

The file holds the boat four times, its four levels of detail (palaces/hand_house.py). Two kinds of
surface, both laid on the merchants' atlas (assets/3D/buildings/town_kit/) and bound in
scenes/models/ships/fishing_boat.tscn: wall, the boat, and cloth, its sail.
"""
import sys

import numpy as np

import ship_parts as sp
from ship_parts import DARK, GOLD, IRON, OAK, bp, curve, hh
from hand_house import block, near, of, timber

NAME = "fishing_boat"
KEEL = -0.6
HEAD = 7.55                   # the mast's head: the boat's height
MAST = 0.9                    # x of the mast
YARD_Y, YARD = 6.75, 2.79     # the yard's height and half its length: half the boat's whole breadth
TAN = (0.62, 0.33, 0.23)      # a sail tanned in oak bark


def lines():
    return sp.Lines(keel=curve([(-1, KEEL), (1, KEEL)]),
        sheer=curve([(-1, 2.05), (-0.6, 1.5), (0.0, 1.25), (0.6, 1.65), (1, 2.5)]),
        bow=curve([(KEEL, 4.3), (0.0, 5.1), (1.2, 5.6), (2.5, 5.85)]),
        stern=curve([(KEEL, -4.7), (0.6, -5.15), (2.05, -5.5)]),
        breadth=curve([(-1, 0.0), (-0.92, 0.75), (-0.7, 1.6), (-0.35, 2.15), (0.0, 2.3), (0.35, 2.15), (0.7, 1.45), (0.92, 0.6), (1, 0.0)]),
        full=curve([(-1, 1.15), (-0.4, 1.9), (0.0, 2.2), (0.4, 1.9), (1, 1.1)]))


def gear(m, shape):
    """Stem, sternpost, keel, thwarts, mast, yard, rudder, oars and the catch."""
    top = 2.72
    steps = of(5, 4, 3, 2)
    bow = [(shape.bow(y), y) for y in np.linspace(KEEL + 0.08, 2.5, steps)] + [(5.86, top)]
    stern = [(shape.stern(y), y) for y in np.linspace(2.05, KEEL + 0.08, steps)]
    sp.post(m, bow, 0.2, 0.14, 0.26, OAK, 0.16)
    sp.post(m, [(-5.52, 2.3)] + stern, 0.2, 0.12, 0.26, OAK)
    if near(2):
        sp.plate(m, [(-5.52, 1.95), (-6.0, 1.75), (-5.8, 0.4), (-5.5, KEEL + 0.05), (-4.75, KEEL + 0.05), (-5.15, 0.5)], -0.08, 0.08, OAK)
    sp.spar(m, (MAST, 0.0, 0.0), (MAST, HEAD, 0.0), 0.15, 0.08, of(7, 5, 4, 3))
    sp.spar(m, (MAST + 0.16, YARD_Y, -YARD), (MAST + 0.16, YARD_Y, YARD), 0.06, 0.06, of(6, 5, 4, 3), OAK, middle=0.1 if near(1) else None)
    if near(1):
        timber(m, (-5.6, 1.95, 0.0), (-4.3, 2.2, 0.0), 0.1, 0.1, GOLD)                        # the tiller
        for x in (-3.0, -0.9, MAST, 2.9):                                                     # the thwarts; the mast stands in one
            u = x / (5.4 if x > 0 else 5.2)
            half = shape.half(u, 0.95) - 0.1
            timber(m, (x, 0.95, -half), (x, 0.95, half), 0.42, 0.1, GOLD)
        for s in (-1, 1):                                                                     # shrouds and the fore stay
            u = 0.06
            sp.rope(m, (0.3, shape.sheer(u) + 0.1, s * (shape.half(u, shape.sheer(u)) - 0.05)), (MAST, 6.95, 0.0), 0.08)
        sp.rope(m, (5.6, 2.55, 0.0), (MAST, 7.0, 0.0), 0.08)
    if near(0):
        for s, a, b in ((1, -3.6, 2.6), (1, -3.3, 3.0)):                                       # two oars on the thwarts
            z = 0.95 if a < -3.5 else 1.25
            sp.spar(m, (a, 1.08, z), (b, 1.12, z - 0.35), 0.055, 0.055, 3, GOLD)
            timber(m, (b - 0.1, 1.12, z - 0.35), (b + 1.0, 1.16, z - 0.42), 0.26, 0.05, GOLD)
        for s in (-1, 1):                                                                     # the frames inside
            for u in (-0.62, -0.32, 0.3, 0.6):
                low, high = 0.35, shape.sheer(u) - 0.05
                a, b = shape.at(u, low, s, -0.27), shape.at(u, high, s, -0.27)
                timber(m, a, b, 0.14, 0.12, OAK)
        bp.lathe(m, -1.9, -0.75, [(0.3, 0.3), (0.38, 0.75), (0.3, 1.2)], 7, GOLD)              # a barrel for the catch
        bp.lathe(m, 1.9, 0.55, [(0.26, 0.3), (0.38, 0.8)], 6, OAK)                             # a basket


def net(m):
    """The net, a heap between the thwarts."""
    if near(1):
        ring = lambda y, k: [(-2.0 + k * 0.8 * a, y + 0.05 * (i % 2), 0.55 + k * 0.72 * b) for i, (a, b) in enumerate(((1, 0.1), (0.6, 0.8), (-0.3, 1), (-1, 0.4), (-0.8, -0.7), (0.4, -0.9)))]
        m.solid(DARK, [ring(0.25, 1.0), ring(0.62, 0.85), ring(0.95, 0.35)])


def built(at):
    shape = lines()
    stations = of((-1, -0.94, -0.78, -0.5, -0.18, 0.15, 0.48, 0.76, 0.93, 1), (-1, -0.93, -0.75, -0.45, -0.1, 0.25, 0.6, 0.87, 1), (-1, -0.85, -0.4, 0.2, 0.7, 1), (-1, -0.6, 0.45, 1))
    hull = sp.Hull(shape, stations, of(5, 4, 3, 2), of(0.1, 0.0, 0.0, 0.0), lambda u: 0.32, thick=0.12, wood="gold", inside="plank",
        tone=(0.86, 0.84, 0.8), rail=(0.1, 0.18), planks=of(2, 2, 1, 1), far=at > 1)
    m = bp.Mason()
    gear(m, shape)
    net(m)
    cloth, _ = sp.sail([(MAST + 0.24, YARD_Y - 0.08, -2.55), (MAST + 0.24, YARD_Y - 0.08, 2.55), (MAST + 0.5, 2.35, 2.35), (MAST + 0.5, 2.35, -2.35)],
        (0.95, 0.0, 0.0), of(5, 4, 3, 1), of(5, 3, 2, 2), TAN, scoop=0.25)
    return {"wall": sp.finish(hull, m), "cloth": cloth}


def main():
    hh.write(NAME, "tools/map3d/ships", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None, origin=(0.0, 0.0, 0.0), folder=sp.FOLDER)


if __name__ == "__main__":
    main()
