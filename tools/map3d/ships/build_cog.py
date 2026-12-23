#!/usr/bin/env python3
"""Builds the cog of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/ships/build_cog.py [out.glb]

In metres, twice life size: the bow towards +x, y 0 the waterline (ship_parts.py). The merchant ship
of the northern ports, as one was still built about 1450: clinker planked, flat in the floor and
high in the side, a straight raking stem and sternpost, the ends of its cross beams showing through
the planks, one mast with a tub to fight from and one great square sail, a toothed castle on posts
over the stern, with the deck open below it, and a small one over the bow.

The file holds the cog four times, its four levels of detail (palaces/hand_house.py). Two kinds of
surface, both laid on the merchants' atlas (assets/3D/buildings/town_kit/) and bound in
scenes/models/ships/cog.tscn: wall, the ship, and cloth, its sail.
"""
import sys

import numpy as np

import ship_parts as sp
from ship_parts import DARK, GOLD, IRON, OAK, bp, curve, hh
from hand_house import block, near, of, timber

NAME = "cog"
KEEL = -1.84
HEAD = 21.95                  # the mast's head: the ship's height
MAST = 0.4
YARD_Y, YARD = 16.6, 8.05     # the yard's height and half its length: half the ship's whole breadth
CANVAS = (1.04, 0.95, 0.78)
AFT = ((-13.0, 2.6), (-6.4, 3.75))      # the stern castle's floor: (x, half its width) at its two ends
AFT_Y = 6.3
FORE = ((8.6, 2.7), (13.1, 1.1))
FORE_Y = 6.7


def lines():
    return sp.Lines(keel=curve([(-1, KEEL), (1, KEEL)]),
        sheer=curve([(-1, 4.9), (-0.6, 3.7), (-0.1, 3.1), (0.45, 3.6), (1, 5.6)]),
        bow=curve([(KEEL, 8.7), (5.8, 12.6)]),
        stern=curve([(KEEL, -10.6), (5.0, -12.7)]),
        breadth=curve([(-1, 0.0), (-0.95, 1.0), (-0.8, 2.75), (-0.5, 4.0), (-0.1, 4.4), (0.35, 4.2), (0.7, 3.0), (0.9, 1.45), (1, 0.0)]),
        full=curve([(-1, 1.2), (-0.5, 2.5), (0.0, 3.1), (0.5, 2.4), (1, 1.15)]))


def deck(u):
    return 1.9 + 0.9 * max(abs(u) - 0.5, 0.0)


def timbers(m, shape):
    """Stem, sternpost, rudder, the cross beams' ends, the fenders."""
    n = of(4, 3, 2, 2)
    sp.post(m, [(shape.bow(y), y) for y in np.linspace(KEEL + 0.1, 5.6, n)] + [(12.75, 6.1)], 0.3, 0.26, 0.5, OAK, 0.3)
    sp.post(m, [(-12.85, 5.6)] + [(shape.stern(y), y) for y in np.linspace(4.9, KEEL + 0.1, n)], 0.3, 0.22, 0.46, OAK)
    if near(2):
        sp.plate(m, [(-12.55, 5.0), (-13.5, 4.7), (-13.2, 1.0), (-12.4, KEEL + 0.1), (-10.5, KEEL + 0.1), (shape.stern(1.5) + 0.15, 1.5)], -0.16, 0.16, OAK)
    if near(1):
        for x in (-6.2, -2.9, 2.6, 5.6):
            u = x / (11.6 if x < 0 else 10.8)
            half = shape.half(u, 2.35) + 0.42
            timber(m, (x, 2.35, -half), (x, 2.35, half), 0.5, 0.46, DARK)
    if near(0):
        for s in (-1, 1):
            for y in (0.9, 3.0):                                                              # the rudder's irons
                timber(m, (shape.stern(y) + 0.3, y, s * 0.24), (shape.stern(y) - 0.75, y, s * 0.24), 0.08, 0.16, IRON)
            for u in (-0.33, -0.12, 0.3):                                               # upright fenders on the side
                low, high = shape.at(u, 1.3, s, 0.16), shape.at(u, shape.sheer(u) - 0.05, s, 0.16)
                timber(m, low, high, 0.22, 0.2, DARK)


def castles(m, shape):
    """The toothed castles on their posts: the deck under them stays open."""
    for (x0, w0), (x1, w1), y, tall, legs in ((*AFT, AFT_Y, 0.95, (-12.0, -9.4, -6.8)), (*FORE, FORE_Y, 0.8, (9.1, 11.2))):
        outline = [(x0, -w0), (x1, -w1), (x1, w1), (x0, w0)]
        if not near(2):
            m.solid(OAK, [[(x, h, z) for x, z in outline] for h in (y - 0.3, y + tall)])      # from far one block
            continue
        sp.platform(m, outline, y, surface=GOLD)
        teeth = of(0.55, 0.55, 0.0)
        ring = [(x0, w0), (x0, -w0), (x1, -w1)] if y == AFT_Y else [(x0, -w0), (x1, -w1), (x1, w1), (x0, w0)]
        sp.parapet(m, ring, y, tall, merlon=teeth, step=of(1.5, 2.4, 1.0))
        if y == AFT_Y:
            sp.parapet(m, [(x0, w0), (x1, w1)], y, tall, merlon=teeth, step=of(1.5, 2.4, 1.0))
            if near(1):
                timber(m, (x1, y + tall - 0.1, -w1), (x1, y + tall - 0.1, w1), 0.16, 0.16, OAK)       # an open rail towards the waist
        if not near(1):
            continue
        for x in legs:
            half = w0 + (w1 - w0) * (x - x0) / (x1 - x0) - 0.25
            u = x / (12.6 if x < 0 else 12.0)
            foot = shape.sheer(max(min(u, 1), -1)) - 0.1
            timber(m, (x, y - 0.35, -half - 0.35), (x, y - 0.35, half + 0.35), 0.34, 0.34, DARK)
            for s in (-1, 1):
                inside = min(half, max(shape.half(u, foot) - 0.05, 0.4))
                timber(m, (x, foot, s * inside), (x, y - 0.3, s * half), 0.32, 0.32, DARK)


def rigging(m, shape):
    """The mast and its top, the yard, the bowsprit, shrouds and stays, sheets and braces."""
    sp.spar(m, (MAST, 1.6, 0.0), (MAST, HEAD, 0.0), 0.46, 0.16, of(10, 8, 5, 4))
    sp.spar(m, (MAST + 0.5, YARD_Y, -YARD), (MAST + 0.5, YARD_Y, YARD), 0.14, 0.14, of(6, 5, 4, 3), OAK, middle=0.26 if near(1) else None)
    sp.spar(m, (10.7, 6.5, 0.0), (13.4, 9.3, 0.0), 0.26, 0.15, of(6, 5, 4, 3))
    if near(2):
        sp.top(m, (MAST, 18.5, 0.0), 1.15, 1.25, of(10, 8, 6))
    if not near(1):
        return
    head = (MAST, 18.3, 0.0)
    for s in (-1, 1):
        us = of((-0.16, -0.1, -0.04, 0.02), (-0.16, 0.02))
        sp.shrouds(m, [shape.at(u, shape.sheer(u), s, 0.12) for u in us], (MAST - 0.1, 18.3, s * 0.2), of(7, 0), 0.12)
        sp.rope(m, (MAST + 0.5, YARD_Y, s * (YARD - 0.4)), (MAST, 18.7, s * 0.2), 0.09)          # the yard's lifts
        sp.rope(m, (MAST + 0.5, YARD_Y, s * (YARD - 0.2)), (-6.6, AFT_Y + 1.0, s * 3.6), 0.09)   # and its braces
        sp.rope(m, (MAST + 1.1, 6.3, s * 6.6), (-4.6, 3.6, s * 4.0), 0.09)                       # the sail's sheets
    sp.rope(m, (13.2, 9.1, 0.0), head, 0.12)
    sp.rope(m, (-12.8, AFT_Y + 0.9, 0.0), head, 0.12)


def cargo(m):
    """The hatch, the windlass under the stern castle, barrels and chests on the open deck."""
    if near(1):
        block(m, 2.6, 5.6, 1.8, 2.3, -1.3, 1.3, GOLD)
        sp.spar(m, (-8.2, 3.0, -2.2), (-8.2, 3.0, 2.2), 0.3, 0.3, of(8, 5), GOLD)
    if near(0):
        for s in (-1, 1):
            block(m, -8.5, -7.9, 1.9, 3.3, s * 2.2 - 0.12, s * 2.2 + 0.12, DARK)
        for x, z, r in ((-3.4, 2.3, 0.62), (-4.7, 2.0, 0.62), (6.8, -1.0, 0.55)):
            bp.lathe(m, x, z, [(r * 0.8, 1.85), (r, 2.5), (r * 0.8, 3.15)], 8, GOLD)
        for y in (2.5, 3.9):                                                                  # the ladder up to the castle
            block(m, -6.35, -5.75, y, y + 0.1, -0.6, 0.6, OAK)
        for s in (-1, 1):
            timber(m, (-5.1, 1.9, s * 0.65), (-6.35, AFT_Y, s * 0.65), 0.12, 0.24, OAK)


def built(at):
    shape = lines()
    stations = of((-1, -0.95, -0.82, -0.62, -0.38, -0.12, 0.14, 0.4, 0.62, 0.8, 0.93, 1), (-1, -0.93, -0.7, -0.35, 0.05, 0.45, 0.72, 0.9, 1), (-1, -0.85, -0.35, 0.3, 0.75, 1), (-1, -0.7, 0.55, 1))
    hull = sp.Hull(shape, stations, of(7, 6, 3, 2), of(0.14, 0.0, 0.0, 0.0), deck, thick=0.24, wood="plank", inside="plank",
        tone=(0.94, 0.92, 0.9), rail=(0.16, 0.3), planks=of(3, 2, 1, 1), deck_tone=(1.15, 1.12, 1.05), far=at > 1)
    m = bp.Mason()
    timbers(m, shape)
    castles(m, shape)
    rigging(m, shape)
    cargo(m)
    head, foot = YARD_Y - 0.25, 6.4
    cloth, _ = sp.sail([(MAST + 0.75, head, -7.5), (MAST + 0.75, head, 7.5), (MAST + 1.3, foot, 6.9), (MAST + 1.3, foot, -6.9)],
        (2.5, 0.0, 0.0), of(7, 6, 4, 2), of(5, 4, 3, 2), CANVAS, scoop=0.9, thick=0.08)
    return {"wall": sp.finish(hull, m), "cloth": cloth}


def main():
    hh.write(NAME, "tools/map3d/ships", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None, origin=(0.0, 0.0, 0.0), folder=sp.FOLDER)


if __name__ == "__main__":
    main()
