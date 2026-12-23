#!/usr/bin/env python3
"""Builds the carrack of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/ships/build_carrack.py [out.glb]

In metres, twice life size: the bow towards +x, y 0 the waterline (ship_parts.py). A great ship of
about 1450, as Genoa and Castile sailed them: carvel planked, the planks edge to edge, with thick
wales along the side and upright skids over them; a round stern under a castle of two decks, a high
three-cornered castle that leans out over the stem; a very large mainmast with one great square
sail, a small square foresail, a small lateen sail on the mizzen, a bowsprit without a sail of its
own, and tubs to fight from on the main and the foremast. No topsails, no gun ports, no gilding:
those are a later time's.

The file holds the ship four times, its four levels of detail (palaces/hand_house.py). Two kinds of
surface, both laid on the merchants' atlas (assets/3D/buildings/town_kit/) and bound in
scenes/models/ships/carrack.tscn: wall, the ship, and cloth, its sails and its streamer.
"""
import sys

import numpy as np

import ship_parts as sp
from ship_parts import DARK, GOLD, IRON, OAK, bp, curve, hh
from hand_house import block, near, of, timber

NAME = "carrack"
KEEL = -3.55
HEAD = 30.64                  # the mainmast's head: the ship's height
MAIN, FORE, MIZZEN = 0.6, 11.4, -11.6
YARD_Y, YARD = 21.6, 10.95    # the main yard's height and half its length: half the ship's whole breadth
CANVAS = (1.02, 0.94, 0.8)
STREAMER = (0.8, 0.2, 0.14)
HALF_DECK, POOP, FORE_DECK = 9.6, 12.1, 10.0


def lines():
    return sp.Lines(keel=curve([(-1, KEEL + 0.3), (-0.5, KEEL), (0.7, KEEL), (1, KEEL + 0.5)]),
        sheer=curve([(-1, 8.0), (-0.6, 6.3), (-0.15, 5.0), (0.3, 5.1), (0.7, 6.6), (1, 8.2)]),
        bow=curve([(KEEL, 9.6), (-1.0, 12.6), (3.0, 14.7), (8.2, 15.9)]),
        stern=curve([(KEEL, -13.4), (3.0, -14.8), (8.0, -16.4)]),
        breadth=curve([(-1, 0.0), (-0.96, 2.3), (-0.84, 3.7), (-0.55, 5.1), (-0.1, 5.75), (0.35, 5.5), (0.7, 4.1), (0.9, 2.1), (1, 0.0)]),
        full=curve([(-1, 1.0), (-0.75, 1.35), (-0.2, 2.35), (0.2, 2.35), (0.7, 1.55), (1, 1.05)]))


def deck(u):
    return 3.4 + 1.6 * max(abs(u) - 0.45, 0.0)


def timbers(m, shape):
    """Stem, sternpost, rudder, skids and channels; from very far the hull alone draws them."""
    if not near(2):
        return
    n = of(7, 5, 3)
    sp.post(m, [(shape.bow(y), y) for y in np.linspace(KEEL + 0.45, 8.2, n)] + [(16.2, 8.9)], 0.4, 0.34, 0.7, DARK, 0.42)
    sp.post(m, [(shape.stern(y), y) for y in np.linspace(8.0, KEEL + 0.2, n)], 0.4, 0.3, 0.64, DARK)
    sp.plate(m, [(shape.stern(5.6) + 0.1, 5.6), (-16.6, 5.4), (-16.5, 1.0), (-15.6, KEEL + 0.1), (-13.2, KEEL + 0.1), (shape.stern(-1.2) + 0.2, -1.2), (shape.stern(1.8) + 0.2, 1.8)], -0.22, 0.22, OAK)
    if not near(1):
        return
    for s in (-1, 1):
        for u in of((-0.46, -0.34, -0.12, 0.24, 0.36, 0.5), (-0.4, 0.3)):                     # the skids, upright over the wales
            ys = np.linspace(1.0, shape.sheer(u) - 0.1, of(4, 2))
            pts = [shape.at(u, y, s, 0.2) for y in ys]
            for a, b in zip(pts, pts[1:]):
                timber(m, a, b, 0.32, 0.3, DARK)
        a, b = shape.at(-0.27, 5.0, s, 0.35), shape.at(0.03, 5.0, s, 0.35)                    # the channel the shrouds stand on
        timber(m, a, b, 0.9, 0.2, DARK)
    if near(0):
        for s in (-1, 1):
            for y in (0.6, 2.6, 4.6):                                                         # the rudder's irons
                timber(m, (shape.stern(y) + 0.4, y, s * 0.3), (shape.stern(y) - 1.3, y, s * 0.3), 0.1, 0.22, IRON)
            timber(m, shape.at(0.93, 6.2, s, 0.1), shape.at(0.93, 6.2, s, 1.1), 0.36, 0.36, DARK)                 # the catheads and their anchors
            p = shape.at(0.93, 6.2, s, 1.0)
            timber(m, p, p + (0.0, -2.6, 0.0), 0.16, 0.16, IRON)
            timber(m, p + (-0.75, -2.0, 0.0), p + (0.0, -2.7, 0.0), 0.16, 0.18, IRON)
            timber(m, p + (0.75, -2.0, 0.0), p + (0.0, -2.7, 0.0), 0.16, 0.18, IRON)
            timber(m, p + (0.0, -0.4, -0.7), p + (0.0, -0.4, 0.7), 0.2, 0.2, DARK)


def castles(m, paint, shape):
    """The stern castle of two decks and the three-cornered castle over the stem, their boarded
    sides, breastworks with painted shields, doors and small windows."""
    aft = of((-0.985, -0.93, -0.8, -0.62, -0.44), (-0.985, -0.9, -0.7, -0.44), (-0.985, -0.8, -0.44), (-0.985, -0.44))
    after = of((-0.985, -0.93, -0.82, -0.69), (-0.985, -0.9, -0.69), (-0.985, -0.69), (-0.985, -0.69))
    half_deck = sp.castle(m, shape, aft, HALF_DECK, 0.1, 0.5)
    k = len(aft)
    x_front = half_deck[k - 1][0]
    # the poop, a deck higher and shorter, hangs out over the stern
    out = [(shape.at(u, shape.sheer(u))[0] - (1.6 if u == after[0] else 0.0), shape.half(u, shape.sheer(u)) + (0.7 if u == after[0] else 0.12)) for u in after]
    port, starboard = [(x, -z) for x, z in out], [(x, z) for x, z in out[::-1]]
    poop = port + starboard
    m.solid(OAK, [[(x + (0.9 if i in (0, len(poop) - 1) else 0.0), HALF_DECK - 1.6, z * 0.96) for i, (x, z) in enumerate(poop)], [(x, POOP, z) for x, z in poop]])
    lead = [(9.0, 4.7), (12.4, 4.4), (15.8, 2.5), (18.3, 0.5)]                                 # the fore castle's plan
    low = [(9.2, 5.9, 3.9), (12.2, 6.6, 3.4), (14.7, 7.5, 1.7), (16.0, 8.2, 0.3)]
    if not near(2):
        lead, low = [lead[0], (17.6, 1.5)], [low[0], low[3]]
    fore = [(x, -z) for x, z in lead] + [(x, z) for x, z in lead[::-1]]
    m.solid(OAK, [[(x, y, -z) for x, y, z in low] + [(x, y, z) for x, y, z in low[::-1]], [(x, FORE_DECK, z) for x, z in fore]])
    if not near(2):
        return
    tall = 1.25
    sp.parapet(m, [half_deck[k - 1], half_deck[k - 2]] if near(1) else half_deck[k - 2:k], HALF_DECK, tall)
    sp.parapet(m, half_deck[k:k + 2], HALF_DECK, tall)
    n = len(port)
    sp.parapet(m, port[::-1] + starboard[::-1], POOP, tall)
    sp.parapet(m, fore, FORE_DECK, tall)
    if not near(1):
        return
    for (y, xs, width) in ((HALF_DECK, x_front, half_deck[k][1]), (POOP, port[-1][0], port[-1][1])):
        timber(m, (xs, y + tall - 0.1, -abs(width)), (xs, y + tall - 0.1, abs(width)), 0.2, 0.2, DARK)     # open rails at the decks' fore ends
        timber(m, (xs, y - 0.12, -abs(width) - 0.2), (xs, y - 0.12, abs(width) + 0.2), 0.3, 0.4, DARK)
    for line, y in ((port[::-1] + starboard[::-1], POOP), (fore, FORE_DECK)):                  # a moulding under each deck
        sp.parapet(m, line, y - 0.35, 0.35, thick=0.36, surface=DARK)
    shields(paint, m, (port, starboard[::-1], fore[:4], fore[4:][::-1]), tall)
    if near(0):
        for s in (-1, 1):
            for u in (-0.9, -0.78, -0.66, -0.54):                                             # small windows in the castle's side
                p = shape.at(u, shape.sheer(u), s)
                z = s * (abs(p[2]) + 0.12)
                block(m, p[0] - 0.34, p[0] + 0.34, 8.35, 9.0, z - 0.1, z + 0.1, IRON)
                block(m, p[0] - 0.5, p[0] + 0.5, 8.18, 8.35, z - 0.14, z + 0.14, DARK)
        for x in (12.6, 14.6, 16.4):                                                          # the beams the fore castle rests on
            half = np.interp(x, [a for a, _ in lead], [b for _, b in lead]) + 0.12
            timber(m, (x, FORE_DECK - 0.55, -half), (x, FORE_DECK - 0.55, half), 0.3, 0.34, DARK)
        for x, way in ((x_front, 1), (9.0, -1)):                                              # the doors to the waist
            for z in (-1.7, 1.7):
                block(m, x - 0.12, x + 0.12, 4.0, 6.7 if way > 0 else 7.2, z - 0.7, z + 0.7, DARK)
        for s in (-1, 1):                                                                     # the ladders up to the half deck
            for z in (s * 3.4, s * 4.4):
                timber(m, (x_front + 3.2, 3.6, z), (x_front, HALF_DECK, z), 0.14, 0.3, GOLD)
            for i in range(6):
                f = (i + 0.7) / 6.5
                block(m, x_front + 3.2 * (1 - f) - 0.16, x_front + 3.2 * (1 - f) + 0.16, 3.6 + (HALF_DECK - 3.6) * f - 0.05, 3.6 + (HALF_DECK - 3.6) * f + 0.05, s * 3.9 - 0.5, s * 3.9 + 0.5, GOLD)


def shields(paint, m, lines_, tall):
    """The soldiers' shields hung outside the breastworks, every other one painted red."""
    y = (POOP, POOP, FORE_DECK, FORE_DECK)
    count = 0
    for line, floor, s in zip(lines_, y, (-1, 1, -1, 1)):
        for a, b in zip(line, line[1:]):
            a, b = np.array(a, float), np.array(b, float)
            length = np.linalg.norm(b - a)
            n = int(length / of(1.25, 1.25, 9.0, 9.0))
            out = np.array((-(b - a)[1], (b - a)[0])) / length
            if out[1] * s < 0:
                out = -out
            for i in range(n):
                p, q = a + (b - a) * (i + 0.14) / n + out * 0.14, a + (b - a) * (i + 0.86) / n + out * 0.14
                count += 1
                timber(paint if count % 2 else m, (p[0], floor + tall * 0.56, p[1]), (q[0], floor + tall * 0.56, q[1]), 0.1, 1.15, GOLD)


def rigging(m, shape):
    """Three masts, their yards and tops, the bowsprit, shrouds, stays, sheets and braces."""
    sp.spar(m, (MAIN, 3.0, 0.0), (MAIN, HEAD, 0.0), 0.8, 0.2, of(12, 9, 6, 4))
    sp.spar(m, (FORE, 7.0, 0.0), (FORE, 21.6, 0.0), 0.42, 0.14, of(8, 6, 4, 3))
    sp.spar(m, (MIZZEN, 8.0, 0.0), (MIZZEN, 21.4, 0.0), 0.4, 0.14, of(8, 6, 4, 3))
    sp.spar(m, (13.6, FORE_DECK + 0.1, 0.0), (19.9, 15.0, 0.0), 0.36, 0.16, of(8, 6, 4, 3))
    if not near(2):                                                                            # the sails' heads stand for the yards
        return
    sp.spar(m, (-15.5, POOP + 0.2, 0.0), (-20.0, POOP + 0.9, 0.0), 0.2, 0.12, of(6, 4, 3, 3))          # the mizzen sheet's boom
    middle = lambda r: r if near(1) else None
    sp.spar(m, (MAIN + 0.95, YARD_Y, -YARD), (MAIN + 0.95, YARD_Y, YARD), 0.2, 0.2, of(8, 6, 4, 3), OAK, middle=middle(0.42))
    sp.spar(m, (FORE + 0.55, 18.2, -5.4), (FORE + 0.55, 18.2, 5.4), 0.13, 0.13, of(6, 5, 4, 3), OAK, middle=middle(0.24))
    sp.spar(m, (-7.2, 13.4, 0.5), (-16.4, 22.4, 0.5), 0.12, 0.1, of(6, 5, 4, 3), OAK, middle=middle(0.22))
    sp.top(m, (MAIN, 24.2, 0.0), 2.0, 1.7, of(14, 10, 6))
    sp.top(m, (FORE, 19.1, 0.0), 1.0, 1.05, of(10, 8, 5))
    if not near(1):
        return
    if near(0):                                                                                # a band round the tub's head
        bp.lathe(m, MAIN, 0.0, [(1.95, 25.5), (2.12, 25.5), (2.12, 25.95), (1.95, 25.95)], 14, DARK, smooth=False)
    for s in (-1, 1):
        us = of((-0.25, -0.2, -0.15, -0.1, -0.05, 0.0), (-0.25, -0.12, 0.0))
        sp.shrouds(m, [shape.at(u, 5.1, s, 0.6) for u in us], (MAIN - 0.3, 24.1, s * 0.3), of(13, 3), 0.15, 0.7)
        sp.shrouds(m, [(FORE + d, FORE_DECK + 1.2, s * 4.35) for d in of((-1.6, -0.8, 0.0), (-1.6, 0.0))], (FORE - 0.1, 19.0, s * 0.15), of(6, 0), 0.12, 0.4)
        sp.shrouds(m, [(MIZZEN + d, POOP + 1.1 if d < 0.4 else POOP, s * 4.0) for d in of((-1.4, -0.7, 0.0), (-1.4, 0.0))], (MIZZEN, 20.2, s * 0.12), 0, 0.12, 0.4)
        sp.rope(m, (MAIN + 0.95, YARD_Y, s * (YARD - 0.5)), (MAIN, 24.4, s * 0.3), 0.12)        # the yards' lifts
        sp.rope(m, (MAIN + 0.95, YARD_Y, s * (YARD - 0.2)), (-8.2, HALF_DECK + 1.2, s * 5.0), 0.12)
        sp.rope(m, (MAIN + 1.7, 8.0, s * 9.0), (-6.0, 6.4, s * 5.2), 0.13)                      # the mainsail's sheets
        sp.rope(m, (FORE + 0.55, 18.2, s * 5.1), (FORE, 20.3, s * 0.1), 0.1)
        sp.rope(m, (FORE + 0.95, 12.2, s * 4.6), (8.9, 9.0, s * 4.7), 0.1)
        sp.rope(m, (FORE + 0.55, 18.2, s * 5.2), (MAIN, 17.5, s * 0.4), 0.1)
    sp.rope(m, (MAIN, 24.0, 0.0), (FORE - 0.4, FORE_DECK + 0.4, 0.0), 0.18)                     # the stays
    sp.rope(m, (FORE, 19.6, 0.0), (19.6, 14.7, 0.0), 0.13)
    sp.rope(m, (MIZZEN, 20.0, 0.0), (MAIN - 1.2, 5.0, 0.0), 0.12)
    sp.rope(m, (-17.0, 13.9, 0.6), (-19.8, POOP + 0.9, 0.0), 0.1)


def waist(m):
    """What stands on the open deck: the hatch, the capstan, barrels and chests."""
    if near(1):
        block(m, 3.0, 6.6, 3.4, 3.95, -1.7, 1.7, GOLD)
        block(m, -5.2, -2.6, 3.4, 3.9, -1.4, 1.4, GOLD)
    if near(0):
        bp.lathe(m, 8.0, 0.0, [(0.55, 3.4), (0.4, 4.4), (0.6, 4.7), (0.55, 5.1)], 10, OAK)
        for a in (0.4, 2.0):
            d = np.array((np.cos(a), 0.0, np.sin(a))) * 1.6
            timber(m, np.array((8.0, 4.85, 0.0)) - d, np.array((8.0, 4.85, 0.0)) + d, 0.14, 0.14, GOLD)
        for x, z, r in ((4.0, 3.6, 0.68), (2.6, 3.8, 0.68), (3.3, -3.8, 0.68), (-3.0, 4.0, 0.62), (7.0, -3.2, 0.62)):
            bp.lathe(m, x, z, [(r * 0.8, 3.35), (r, 4.1), (r * 0.8, 4.85)], 9, GOLD)
        block(m, -2.4, -0.9, 3.4, 4.4, -4.6, -3.3, OAK)
        block(m, 5.0, 6.3, 3.4, 4.3, 3.0, 4.2, OAK)


def sails():
    x = MAIN + 1.4
    main, _ = sp.sail([(x, YARD_Y - 0.4, -10.2), (x, YARD_Y - 0.4, 10.2), (x + 0.7, 8.1, 9.4), (x + 0.7, 8.1, -9.4)],
        (3.6, 0.0, 0.0), of(12, 8, 4, 2), of(8, 5, 3, 2), CANVAS, scoop=1.4, thick=0.1)
    x = FORE + 0.85
    fore, _ = sp.sail([(x, 17.95, -4.9), (x, 17.95, 4.9), (x + 0.3, 12.3, 4.6), (x + 0.3, 12.3, -4.6)],
        (1.6, 0.0, 0.0), of(6, 4, 2, 1), of(5, 4, 2, 1), CANVAS, scoop=0.5, thick=0.08)
    mizzen, _ = sp.sail([(-7.6, 13.5, 0.55), (-16.2, 21.9, 0.55), (-17.0, 13.9, 0.6), (-8.6, 13.4, 0.55)],
        (0.0, 0.0, 1.0), of(6, 4, 2, 1), of(5, 3, 2, 1), CANVAS, thick=0.08)
    parts = [main, fore, mizzen]
    if near(2):
        streamer, _ = sp.sail([(MAIN + 0.2, 30.4, 0.0), (MAIN + 5.6, 29.6, 0.5), (MAIN + 5.6, 29.3, 0.5), (MAIN + 0.2, 29.2, 0.0)],
            (0.0, 0.0, 0.45), of(5, 4, 2), 1, STREAMER, thick=0.05)
        parts.append(streamer)
    return hh.join(*parts)


def built(at):
    shape = lines()
    stations = of((-1, -0.975, -0.92, -0.82, -0.69, -0.54, -0.38, -0.21, -0.04, 0.13, 0.3, 0.46, 0.6, 0.73, 0.84, 0.92, 0.97, 1),
        (-1, -0.95, -0.82, -0.6, -0.3, 0.0, 0.3, 0.58, 0.78, 0.92, 1), (-1, -0.9, -0.55, 0.0, 0.5, 0.85, 1), (-1, -0.75, 0.6, 1))
    hull = sp.Hull(shape, stations, of(12, 8, 3, 2), 0.0, deck, thick=0.32, wood="plank", inside="plank", tone=(0.8, 0.74, 0.7),
        rail=(0.2, 0.4), planks=of(4, 2, 1, 1), wales=of((6, 8, 10), (4, 6), (), ()), deck_tone=(1.2, 1.18, 1.12), far=at > 1)
    m, paint = bp.Mason(), bp.Mason()
    timbers(m, shape)
    castles(m, paint, shape)
    rigging(m, shape)
    waist(m)
    return {"wall": sp.finish(hull, m, {OAK: (0.95, 0.9, 0.86)}, sp.painted(paint, sp.RED, (0.62, 0.5, 0.46))), "cloth": sails()}


def main():
    hh.write(NAME, "tools/map3d/ships", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None, origin=(0.0, 0.0, 0.0), folder=sp.FOLDER)


if __name__ == "__main__":
    main()
