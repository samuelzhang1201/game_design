#!/usr/bin/env python3
"""Builds the longship of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/ships/build_longship.py [out.glb]

In metres, twice life size: the bow towards +x, y 0 the waterline (ship_parts.py). The oared ship of
the northern isles as it lived on to about 1450, the galley of the lords of the western sea: long,
low and clinker planked, sharp at both ends under high plain posts, a bank of oars on each side
through ports in the upper strake, one mast with one square sail of white and red cloths, and what tells it from the ships
of five hundred years before: a rudder hung on the sternpost. No beast's head and no row of shields.

The file holds the ship four times, its four levels of detail (palaces/hand_house.py). Two kinds of
surface, both laid on the merchants' atlas (assets/3D/buildings/town_kit/) and bound in
scenes/models/ships/longship.tscn: wall, the ship, and cloth, its sail.
"""
import sys

import numpy as np

import ship_parts as sp
from ship_parts import DARK, GOLD, IRON, OAK, bp, curve, hh
from hand_house import block, near, of, timber

NAME = "longship"
KEEL = -1.36
HEAD = 19.70                  # the mast's head: the ship's height
MAST = 0.6
YARD_Y, YARD = 17.6, 7.6      # the yard's height and half its length
REACH = 8.02                  # how far the oars' blades stand out: half the ship's whole breadth
OARS = 9                      # on each side
WOOL, RED = (1.0, 0.94, 0.82), (0.66, 0.36, 0.3)      # the sail's cloths, every other one dyed red


def lines():
    return sp.Lines(keel=curve([(-1, KEEL + 0.35), (-0.7, KEEL), (0.7, KEEL), (1, KEEL + 0.35)]),
        sheer=curve([(-1, 4.6), (-0.8, 2.9), (-0.45, 2.05), (0.0, 1.85), (0.45, 2.1), (0.8, 3.1), (1, 5.0)]),
        bow=curve([(KEEL, 10.6), (0.0, 12.3), (2.5, 13.7), (5.0, 14.2)]),
        stern=curve([(KEEL, -11.4), (0.0, -12.7), (2.5, -13.6), (4.6, -13.9)]),
        breadth=curve([(-1, 0.0), (-0.93, 0.8), (-0.75, 1.75), (-0.4, 2.65), (0.0, 2.95), (0.4, 2.65), (0.75, 1.65), (0.93, 0.7), (1, 0.0)]),
        full=curve([(-1, 1.1), (-0.5, 1.7), (0.0, 2.1), (0.5, 1.7), (1, 1.1)]))


def deck(u):
    return 0.75 + 1.1 * max(abs(u) - 0.55, 0.0)


def timbers(m, shape):
    """The high posts, the rudder with its tiller, the benches."""
    n = of(6, 5, 3, 2)
    sp.post(m, [(shape.bow(y), y) for y in np.linspace(KEEL + 0.4, 5.0, n)] + [(14.6, 6.5), (14.78, 7.6)][:of(2, 2, 1, 1)], 0.26, 0.2, 0.42, OAK, 0.24)
    sp.post(m, [(-14.0, 6.6), (-14.0, 5.4)][of(0, 0, 1, 1):] + [(shape.stern(y), y) for y in np.linspace(4.6, KEEL + 0.4, n)], 0.26, 0.2, 0.42, OAK)
    if near(2):
        sp.plate(m, [(shape.stern(3.6), 3.6), (-14.8, 3.55), (-15.0, 0.4), (-14.2, KEEL + 0.05), (-11.9, KEEL + 0.05), (shape.stern(0.4), 0.4)], -0.13, 0.13, OAK)
    if near(1):
        timber(m, (-14.55, 3.55, 0.0), (-14.55, 5.0, 0.0), 0.2, 0.2, DARK)
        timber(m, (-14.6, 4.9, 0.0), (-11.4, 5.1, 0.35), 0.16, 0.16, GOLD)
    if near(0):
        for y in (0.4, 2.8):
            timber(m, (shape.stern(y) + 0.35, y, 0.0), (shape.stern(y) - 0.7, y, 0.0), 0.36, 0.16, IRON)
    if near(1):
        for x in np.linspace(-8.0, 8.8, OARS)[::of(1, 2)]:                                     # the rowers' benches
            u = x / (13.0 if x > 0 else 13.2)
            half = shape.half(u, 1.3) - 0.12
            timber(m, (x - 0.55, 1.3, -half), (x - 0.55, 1.3, half), 0.5, 0.14, GOLD)


def oars(m, shape):
    """The banks of oars, held out level over the water: from far every other one."""
    if not near(2):
        return
    for i, x in enumerate(np.linspace(-8.0, 8.8, OARS)):
        if not near(1) and i % 2:
            continue
        for s in (-1, 1):
            u = x / (13.0 if x > 0 else 13.2)
            port = shape.sheer(u) - 0.3
            inside = np.array((x, port + 0.34, s * (shape.half(u, port) - 1.35)))
            blade = np.array((x - 1.3, 0.62, s * (REACH - 0.1)))
            neck = inside + (blade - inside) * of(0.8, 0.8, 1.0)
            sp.spar(m, inside, neck, 0.075, 0.065, of(4, 3, 3), GOLD)
            if near(1):
                timber(m, neck, blade, 0.36, 0.09, GOLD)
            if near(0):
                p = inside + (blade - inside) * ((shape.half(u, port) + 0.1 - abs(inside[2])) / (abs(blade[2]) - abs(inside[2])))
                timber(m, p + (-0.24, 0.0, 0.0), p + (0.24, 0.0, 0.0), 0.12, 0.34, DARK)        # the port's lid, behind the oar


def rigging(m, shape):
    """The mast, the yard, shrouds and stays, sheets and braces."""
    sp.spar(m, (MAST, 0.4, 0.0), (MAST, HEAD, 0.0), 0.36, 0.14, of(9, 7, 5, 4))
    sp.spar(m, (MAST + 0.42, YARD_Y, -YARD), (MAST + 0.42, YARD_Y, YARD), 0.12, 0.12, of(6, 5, 4, 3), OAK, middle=0.24 if near(1) else None)
    if not near(1):
        return
    head = (MAST, 18.5, 0.0)
    for s in (-1, 1):
        for u in of((-0.2, -0.12, -0.04), (-0.16,)):
            sp.rope(m, shape.at(u, shape.sheer(u), s, 0.06), (MAST - 0.1, 18.4, s * 0.12), 0.12)
        sp.rope(m, (MAST + 0.42, YARD_Y, s * (YARD - 0.4)), (MAST, 18.9, s * 0.1), 0.09)
        sp.rope(m, (MAST + 0.42, YARD_Y, s * (YARD - 0.2)), shape.at(-0.8, shape.sheer(-0.8) + 0.05, s, -0.05), 0.09)
        sp.rope(m, (MAST + 1.0, 6.0, s * 6.5), shape.at(-0.5, shape.sheer(-0.5) + 0.05, s, -0.05), 0.09)
    sp.rope(m, (14.2, 5.6, 0.0), head, 0.12)
    sp.rope(m, (-13.9, 5.2, 0.0), head, 0.12)


def cargo(m):
    """Sea chests, a water cask, the anchor on the fore deck."""
    if not near(0):
        return
    for x, z in ((-4.6, 0.0), (-2.4, 0.3), (3.4, -0.2), (5.6, 0.1)):
        block(m, x - 0.55, x + 0.55, 0.75, 1.45, z - 0.38, z + 0.38, OAK)
    bp.lathe(m, 2.0, 0.9, [(0.36, 0.7), (0.46, 1.2), (0.36, 1.75)], 8, GOLD)
    timber(m, (9.8, 1.55, 0.0), (11.9, 2.1, 0.0), 0.14, 0.14, IRON)
    timber(m, (9.9, 1.6, -0.7), (9.9, 1.6, 0.7), 0.16, 0.16, IRON)


def built(at):
    shape = lines()
    stations = of((-1, -0.965, -0.88, -0.74, -0.55, -0.32, -0.08, 0.16, 0.4, 0.6, 0.77, 0.9, 0.97, 1), (-1, -0.94, -0.78, -0.45, 0.0, 0.45, 0.78, 0.94, 1),
        (-1, -0.85, -0.4, 0.4, 0.85, 1), (-1, -0.7, 0.7, 1))
    hull = sp.Hull(shape, stations, of(6, 5, 2, 2), of(0.12, 0.0, 0.0, 0.0), deck, thick=0.18, wood="plank", inside="plank",
        tone=(0.86, 0.82, 0.78), rail=(0.12, 0.22), planks=of(3, 2, 1, 1), deck_tone=(1.15, 1.12, 1.05), far=at > 1)
    m = bp.Mason()
    timbers(m, shape)
    oars(m, shape)
    rigging(m, shape)
    cargo(m)
    x, head, foot = MAST + 0.68, YARD_Y - 0.22, 6.0
    cloth, _ = sp.sail([(x, head, -7.1), (x, head, 7.1), (x + 0.4, foot, 6.7), (x + 0.4, foot, -6.7)],
        (2.6, 0.0, 0.0), of(9, 9, 9, 2), of(5, 3, 2, 2), WOOL if near(2) else [w * (1 + d) / 2 for w, d in zip(WOOL, RED)], scoop=0.9, thick=0.08,
        stripe=(2, RED, 0) if near(2) else None)
    return {"wall": sp.finish(hull, m), "cloth": cloth}


def main():
    hh.write(NAME, "tools/map3d/ships", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None, origin=(0.0, 0.0, 0.0), folder=sp.FOLDER)


if __name__ == "__main__":
    main()
