#!/usr/bin/env python3
"""A shop of the 3D map's towns, built by hand: a house that sells to the street.

  python3 tools/map3d/shop/build_shop.py [out.glb]

Two storeys under tiles, its ridge along the street. The ground storey stands on a stone footing
as high as its counters; its front is set back under the upper storey and is open to the street
each side of the door. Each opening has its two boards as a shop of the time had them: the lower
let down on brackets as the counter, with the wares on it, the upper hooked up under the lintel;
behind them the room is dark. A pent roof of tiles runs along the front and round both ends, on braces, and keeps
the rain off the counters. The upper storey is an oak frame with daub; over its left half a gable
stands to the street with a window in it, and a dormer sits in the roof beside it. Door and
counters face +z.

The file holds the house four times, each time with less on it: its four levels of detail
(palaces/hand_house.py). Three kinds of surface, laid on the trades' atlas
(assets/3D/buildings/town_kit/) and bound in scenes/models/buildings/shop.tscn: the roofs' tiles;
the walls' stone, daub, oak and boards; the town's glass, each window's vertex colour its own
number. Its size and proportions are those of the model Tripo made of the reference picture
(assets/3D/model_wip/tripo_inbox/buildings/shop/, a local work folder), one of it to twenty metres.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import hand_house as hh  # noqa: E402
from build_palaces import Face  # noqa: E402
from hand_house import TIMBER, Kit, block, body, door, framed, gable_frame, light, near, roof, timber  # noqa: E402

NAME = "shop"
FOOT = -18.0                  # the bottom of the walls, as under every house
HX, HZ = 6.6, 4.8             # half the upper storey: along the street, and from front to back
SET_BACK = 1.1                # the ground storey's front behind the upper storey's
GZ = HZ - SET_BACK
SILL, HEAD = 2.1, 5.8         # a counter's opening: the footing's top, and its lintel's foot
JETTY, EAVE, APEX = 8.6, 13.4, 19.2
OVER, VERGE = 0.9, 0.7        # the roof past the eaves and past the gables
ROOM = 2.2                    # how far the room behind a counter is seen into
OPEN = (1.9, 5.7)             # a counter's opening, from the door's middle, each side of it
GABLE_HALF, GABLE_APEX = 3.6, 18.55                   # the gable to the street: under the ridge, so its roof ends in the roof
GABLE_X = -HX + GABLE_HALF    # it stands over the left end of the front
WINDOW_X = 3.5                # the upper storey's other window, and the dormer over it
PENT_TOP, PENT_LOW, PENT_THICK = 8.55, 6.9, 0.4
PENT_FRONT, PENT_SIDE = 1.2, 1.8                      # the pent roof past the upper storey's front, and past its ends


def footing(k):
    """The stone the house stands on, as high as the counters, with the doorway left in its front."""
    block(k.rock, -HX - 0.15, HX + 0.15, FOOT, SILL, -HZ - 0.15, GZ - 0.3, "stone")
    for s in (-1, 1):
        a, b = sorted((s * 1.0, s * (HX + 0.15)))
        block(k.rock, a, b, FOOT, SILL, GZ - 0.3, GZ + 0.15, "stone")


def ground(k):
    """The ground storey: the door, a counter each side of it open to the room, their leaves."""
    front = Face(0.0, GZ, "+z")
    room = hh.of(ROOM, ROOM, 0.0, 0.0)                                # from far the room is a dark board in the wall
    block(k.daub, -HX, HX, SILL, JETTY, -HZ, GZ - room, "stone")
    if room:
        for a, b in ((-HX, -OPEN[1]), (-OPEN[0], OPEN[0]), (OPEN[1], HX)):                   # the piers
            block(k.daub, a, b, SILL, JETTY, GZ - room, GZ, "stone")
        for s in (-1, 1):
            a, b = sorted((s * OPEN[0], s * OPEN[1]))
            block(k.daub, a, b, HEAD, JETTY, GZ - room, GZ, "stone")                       # the wall over the opening
            front.box(k.dark, a, b, SILL, HEAD, -room, -room + 0.06, TIMBER)               # the room: its back, its ends, its ceiling
            front.box(k.dark, a, a + 0.06, SILL, HEAD, -room, -0.3, TIMBER)
            front.box(k.dark, b - 0.06, b, SILL, HEAD, -room, -0.3, TIMBER)
            front.box(k.dark, a, b, HEAD - 0.06, HEAD, -room, -0.3, TIMBER)
    else:
        for s in (-1, 1):
            a, b = sorted((s * OPEN[0], s * OPEN[1]))
            front.box(k.dark, a, b, SILL, HEAD, 0.0, 0.05, TIMBER)
    door(k, front, 0.0, 2.0, 4.6)
    back = Face(0.0, -HZ, "-z")
    framed(k, back, HX, SILL, JETTY, rail=False)
    for s in (-1, 1):
        framed(k, Face(s * HX, (GZ - HZ) / 2, "+x" if s > 0 else "-x"), (GZ + HZ) / 2, SILL, JETTY, rail=False)
    if near(2):
        front.box(k.oak, -HX - 0.05, HX + 0.05, HEAD, HEAD + 0.5, -0.2, 0.22, TIMBER)      # the lintel over door and counters
        for s in (-1, 1):
            a, b = sorted((s * (HX - 0.55), s * (HX + 0.05)))
            front.box(k.oak, a, b, SILL, HEAD, -0.2, 0.2, TIMBER)
    if not near(1):
        return
    for s in (-1, 1):
        a, b = sorted((s * OPEN[0], s * OPEN[1]))
        front.box(k.boards, a, b, SILL, SILL + 0.2, -0.7, 1.0, TIMBER)                      # the lower board, let down: the counter
        front.box(k.boards, a, b, HEAD - 0.16, HEAD, 0.0, 1.2, TIMBER)                      # the upper board, hooked up
        post = sorted((s * 1.45, s * 1.9))
        front.box(k.oak, post[0], post[1], SILL, HEAD, -0.2, 0.18, TIMBER)
        if near(0):
            for u in (a + 0.3, b - 0.3):                                                   # the counter's brackets
                timber(k.oak, front.p(u, 0.9, 0.16), front.p(u, SILL, 0.9), 0.18, 0.2)
            wares(k, front, (a + b) / 2)


def wares(k, front, u):
    """What stands on a counter: two chests, a keg on its side, a stack of bolts of cloth."""
    top = SILL + 0.2
    front.box(k.straw, u - 1.5, u - 0.6, top, top + 0.6, -0.3, 0.5, TIMBER)
    front.box(k.pale, u - 1.35, u - 0.75, top + 0.6, top + 1.0, -0.2, 0.35, TIMBER)
    hh.round_x(k.oak, u - 0.25, u + 0.65, 0.4, 8, TIMBER, at=(0.0, top + 0.4, GZ + 0.3))
    for i in range(3):
        front.box(k.straw, u + 0.95, u + 1.55, top + i * 0.2, top + i * 0.2 + 0.18, -0.2 + i * 0.05, 0.6 - i * 0.05, TIMBER)


def pent(k):
    """The pent roof: one slope along the front, one round each end, meeting in a hip; its braces."""
    xo, zo = HX + PENT_SIDE, HZ + PENT_FRONT
    ring = lambda top, low: [top, low, (low[0], low[1] - PENT_THICK, low[2]), (top[0], top[1] - PENT_THICK, top[2])]
    slope = lambda a_top, a_low, b_top, b_low: k.tiles.solid("slate", [ring(a_top, a_low), ring(b_top, b_low)])
    slope((-HX, PENT_TOP, HZ), (-xo, PENT_LOW, zo), (HX, PENT_TOP, HZ), (xo, PENT_LOW, zo))
    for s in (-1, 1):
        slope((s * HX, PENT_TOP, HZ), (s * xo, PENT_LOW, zo), (s * HX, PENT_TOP, -HZ), (s * xo, PENT_LOW, -HZ))
    if not near(1):
        return
    under = PENT_LOW - PENT_THICK - 0.12
    timber(k.oak, (-xo + 0.1, under, zo - 0.2), (xo - 0.1, under, zo - 0.2), 0.24, 0.24)                    # the plate under the eaves
    for s in (-1, 1):
        timber(k.oak, (s * (xo - 0.2), under, zo - 0.1), (s * (xo - 0.2), under, -HZ), 0.24, 0.24)
        for z in (-3.6, 0.0, 3.4):                                                                         # the braces
            timber(k.oak, (s * HX, 4.6, z), (s * (xo - 0.25), under, z), 0.22, 0.26)
        for x in (HX - 0.25, 1.65):
            timber(k.oak, (s * x, 4.4, GZ + 0.1), (s * x, under, zo - 0.25), 0.22, 0.26)


def upper(k):
    """The upper storey and the roof: the frame, the windows, the gable to the street, the dormer."""
    front, back = Face(0.0, HZ, "+z"), Face(0.0, -HZ, "-z")
    right, left = Face(HX, 0.0, "+x"), Face(-HX, 0.0, "-x")
    body(k.daub, right, HZ, 2 * HX, JETTY, EAVE, APEX)
    roof(k, right, HZ, 2 * HX, EAVE, APEX, OVER, VERGE, bare=(-1, -2 * HX - VERGE, GABLE_X + GABLE_HALF - HX))
    framed(k, front, HX, JETTY, EAVE, gaps=((GABLE_X, 1.3), (WINDOW_X, 1.3)))
    framed(k, back, HX, JETTY, EAVE, gaps=((-WINDOW_X, 1.0),))
    for u in (GABLE_X, WINDOW_X):
        light(k.oak, front, u, 10.4, 2.2, 2.3)
    light(k.oak, back, -WINDOW_X, 10.6, 1.5, 2.0)
    for end in (right, left):
        framed(k, end, HZ, JETTY, EAVE, gaps=((0.0, 1.4),))
        gable_frame(k, end, HZ, EAVE, APEX)
        light(k.oak, end, 0.0, 10.4, 2.4, 2.3)
        light(k.oak, end, 0.0, 15.2, 1.1, 1.5)
    gable = Face(GABLE_X, HZ, "+z")                                   # the gable to the street, its roof ending in the roof
    body(k.daub, gable, GABLE_HALF, HZ - 0.3, EAVE - 0.3, EAVE, GABLE_APEX)
    roof(k, gable, GABLE_HALF, HZ - 0.3, EAVE, GABLE_APEX, 0.5, VERGE + 0.2, tails=False, back=0.0)
    gable_frame(k, gable, GABLE_HALF, EAVE, GABLE_APEX)
    light(k.oak, gable, 0.0, 15.0, 1.0, 1.5)
    if near(2):                                                       # the dormer
        d = Face(WINDOW_X, 3.7, "+z")
        body(k.daub, d, 0.95, 2.6, 14.9, 16.6, 17.9)
        roof(k, d, 0.95, 2.6, 16.6, 17.9, 0.25, 0.3, tails=False, back=0.0)
        light(k.oak, d, 0.0, 15.3, 0.9, 1.2)


def built(_level):
    """The house at one level: its roof, wall and window surfaces."""
    k = Kit()
    footing(k)
    ground(k)
    pent(k)
    upper(k)
    return k.laid("tile")


def main():
    hh.write(NAME, "tools/map3d/shop", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None)


if __name__ == "__main__":
    main()
