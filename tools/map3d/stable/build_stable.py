#!/usr/bin/env python3
"""A stable of the 3D map, built by hand: for an inn's yard, a manor and a castle's bailey.

  python3 tools/map3d/stable/build_stable.py [out.glb]

A long low range of rubble stone under tiles, a hay loft in its roof. Three stalls' doors in the
front, each of two leaves: the lower shut, the upper swung back flat against the wall, so that
one looks over it into the stalls, at the manger along the back wall and the litter on the floor
(the byre's, cottages/build_cottages.py). At the right end a bay stands open on an oak post for
the cart and the hay, with the ladder to the loft. Over the middle door a gabled loft door breaks
the eaves, a hoist beam over it. Before the front a stone trough and a mounting block. One small
light in the left gable, which the night leaves dark: a stable shows no lit window. The doors
face +z.

The file holds the stable four times, each time with less on it: its four levels of detail
(palaces/hand_house.py). Three kinds of surface, laid on the barns' atlas
(assets/3D/buildings/town_kit/) and bound in scenes/models/buildings/stable.tscn: the roof's
tiles; the walls' stone, oak and boards; the town's glass. It has no picture to be built from:
its sizes are a horse's, twice over as every house's are (a stall 3.8 m wide, a door 2 m).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "cottages"))
import build_palaces as bp  # noqa: E402
import hand_house as hh  # noqa: E402
from build_cottages import stall  # noqa: E402
from build_palaces import Face  # noqa: E402
from hand_house import TIMBER, Kit, block, body, light, near, roof, timber  # noqa: E402

NAME = "stable"
FOOT = -18.0                  # the bottom of the walls, as under every house
HX, HZ = 9.2, 5.0             # half the range: along its front, and from front to back
WALL, FLOOR = 0.8, 0.12       # the walls' thickness; the floor over the ground
EAVE, APEX = 5.6, 11.0
OVER, VERGE = 0.7, 0.5        # the roof past the eaves and past the gables
PART = 3.4                    # where the stalls end: the wall between them and the open bay begins
DOORS = (-7.2, -3.0, 1.2)     # the stalls' doors
DOOR, LEAF, HEAD = 2.0, 2.3, 4.3                          # a door's width, its lower leaf's top, its opening's top
LOFT_X, LOFT_HALF, LOFT_EAVE, LOFT_APEX, LOFT_DEEP = DOORS[1], 1.4, 7.6, 8.9, 3.0


def walls(k):
    """The footing, the back wall, the gables, the wall between stalls and bay, the stalls' front."""
    block(k.rock, -HX, HX, FOOT, FLOOR, -HZ, HZ, "stone")
    block(k.rock, -HX + WALL, HX - WALL, FLOOR, EAVE, -HZ, -HZ + WALL, "stone")
    gable = [(-HZ, FLOOR), (HZ, FLOOR), (HZ, EAVE), (0.0, APEX), (-HZ, EAVE)]
    for e in (Face(HX, 0.0, "+x"), Face(-HX, 0.0, "-x"), Face(PART + WALL, 0.0, "+x")):
        k.rock.solid("stone", [[e.p(a, b, o) for a, b in gable] for o in (-WALL, 0.0)])
    edges = [-HX + WALL] + [x + s * DOOR / 2 for x in DOORS for s in (-1, 1)] + [PART]
    for a, b in zip(edges[0::2], edges[1::2]):                        # the piers between the doors
        block(k.rock, a, b, FLOOR, EAVE, HZ - WALL, HZ, "stone")
    for x in DOORS:
        block(k.rock, x - DOOR / 2, x + DOOR / 2, HEAD, EAVE, HZ - WALL, HZ, "stone")
    block(k.pale, -HX + WALL, PART, EAVE - 0.3, EAVE, -HZ + WALL, HZ - WALL)                    # the loft's floor over the stalls


def doors(k):
    """Each stall's door: the lower leaf shut, the upper swung back against the wall; frame and lintel."""
    front = Face(0.0, HZ, "+z")
    for x in DOORS:
        front.box(k.boards, x - DOOR / 2, x + DOOR / 2, FLOOR, LEAF, -0.4, -0.3, TIMBER)
        front.box(k.boards, x + DOOR / 2 + 0.12, x + 3 * DOOR / 2 + 0.02, LEAF, HEAD - 0.05, 0.0, 0.09, TIMBER)
        if not near(1):
            continue
        for s in (-1, 1):
            front.box(k.oak, x + s * (DOOR / 2 - 0.1) - 0.1, x + s * (DOOR / 2 - 0.1) + 0.1, FLOOR, HEAD, -0.45, 0.04, TIMBER)
        front.box(k.oak, x - DOOR / 2 - 0.3, x + DOOR / 2 + 0.3, HEAD - 0.02, HEAD + 0.36, -0.45, 0.08, TIMBER)
        if near(0):
            front.box(k.rock, x - DOOR / 2 - 0.3, x + DOOR / 2 + 0.3, FLOOR - 0.4, FLOOR + 0.06, -0.5, 0.4, "stone")
            for y in (LEAF + 0.4, HEAD - 0.5):                        # the open leaf's ledges
                front.box(k.oak, x + DOOR / 2 + 0.16, x + 3 * DOOR / 2 - 0.02, y - 0.09, y + 0.09, 0.09, 0.15, TIMBER)


def bay(k):
    """The open bay: its plate on a post, the tie beam and rafters seen from below, hay and the ladder."""
    front = Face(0.0, HZ, "+z")
    x0, x1 = PART + WALL, HX - WALL
    middle = (x0 + x1) / 2
    if near(2):
        front.box(k.oak, x0, x1, EAVE - 0.45, EAVE, -0.45, 0.0, TIMBER)
        front.box(k.oak, middle - 0.22, middle + 0.22, FLOOR, EAVE - 0.45, -0.45, -0.01, TIMBER)
        block(k.straw, x0 + 0.2, x1 - 0.2, FLOOR, FLOOR + 0.14, -HZ + WALL, HZ - 1.2)                # the litter
        bp.pyramid(k.straw, x0 + 1.5, -HZ + WALL + 1.5, 1.4, FLOOR, 2.6, TIMBER)                    # the hay
    if not near(1):
        return
    front.box(k.rock, middle - 0.36, middle + 0.36, FLOOR, FLOOR + 0.34, -0.6, 0.0, "stone")
    timber(k.oak, (middle, EAVE - 0.2, -HZ + WALL), (middle, EAVE - 0.2, HZ - 0.4), 0.3, 0.34)
    for s in (-1, 1):
        timber(k.oak, front.p(middle + s * 0.2, EAVE - 1.5, -0.22), front.p(middle + s * 1.2, EAVE - 0.5, -0.22), 0.16, 0.22)
        if near(0):
            timber(k.oak, (middle, EAVE, s * (HZ - 0.4)), (middle, APEX - 0.15, 0.0), 0.2, 0.26)
    z = -HZ + WALL + 0.25                                             # the ladder to the loft, against the back wall
    for x in (x1 - 1.4, x1 - 0.6):
        timber(k.pale, (x, FLOOR, z + 1.0), (x, EAVE + 0.6, z), 0.1, 0.14)
    for i in range(8 if near(0) else 0):
        y = FLOOR + 0.6 + i * 0.68
        timber(k.pale, (x1 - 1.4, y, z + 1.0 - (y - FLOOR) / (EAVE + 0.6 - FLOOR)), (x1 - 0.6, y, z + 1.0 - (y - FLOOR) / (EAVE + 0.6 - FLOOR)), 0.08, 0.08)


def loft(k):
    """The loft door breaking the eaves over the middle stall, its hoist beam; the gable's dark light."""
    d = Face(LOFT_X, HZ, "+z")
    body(k.rock, d, LOFT_HALF, LOFT_DEEP, EAVE - 0.2, LOFT_EAVE, LOFT_APEX)
    roof(k, d, LOFT_HALF, LOFT_DEEP, LOFT_EAVE, LOFT_APEX, 0.3, 0.5, tails=False, back=0.0)
    d.box(k.boards, -0.8, 0.8, EAVE - 0.1, LOFT_EAVE - 0.1, -0.1, 0.07, TIMBER)
    if near(1):
        d.box(k.oak, -1.0, 1.0, LOFT_EAVE - 0.1, LOFT_EAVE + 0.2, -0.1, 0.14, TIMBER)
        timber(k.oak, (LOFT_X, LOFT_EAVE + 0.55, HZ - 0.3), (LOFT_X, LOFT_EAVE + 0.55, HZ + 1.7), 0.22, 0.26)
    light(k.oak, Face(-HX, 0.0, "-x"), 0.0, 7.0, 0.9, 0.9, lit=False)


def yard(k):
    """What stands before the front: a stone trough between two doors, a mounting block by the bay."""
    if not near(1):
        return
    x, z = (DOORS[0] + DOORS[1]) / 2, HZ + 0.5                        # clear of both doors: a horse is led out past it
    block(k.rock, x - 1.0, x + 1.0, FLOOR - 0.3, 1.25, z, z + 1.2, "stone")
    block(k.dark, x - 0.8, x + 0.8, 1.25, 1.27, z + 0.2, z + 1.0)                                   # the water in it
    x = (DOORS[2] + DOOR / 2 + PART) / 2                              # on the pier between the last door and the bay
    block(k.rock, x - 0.55, x + 0.55, FLOOR - 0.3, 0.8, HZ + 0.1, HZ + 1.9, "stone")
    block(k.rock, x - 0.55, x + 0.55, 0.8, 1.6, HZ + 0.1, HZ + 1.0, "stone")


def built(_level):
    """The stable at one level: its roof, wall and window surfaces."""
    k = Kit()
    walls(k)
    end = Face(HX, 0.0, "+x")
    roof(k, end, HZ, 2 * HX, EAVE, APEX, OVER, VERGE, bare=(-1, LOFT_X - LOFT_HALF - HX, LOFT_X + LOFT_HALF - HX))
    doors(k)
    stall(k, HX, HZ, WALL, PART, FLOOR, EAVE)
    bay(k)
    loft(k)
    yard(k)
    return k.laid("tile")


def main():
    hh.write(NAME, "tools/map3d/stable", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None)


if __name__ == "__main__":
    main()
