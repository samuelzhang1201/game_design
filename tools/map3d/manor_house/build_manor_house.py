#!/usr/bin/env python3
"""The manor house of the 3D map, built by hand: a lord's house in a village, not a castle.

  python3 tools/map3d/manor_house/build_manor_house.py [out.glb]

A stone hall under tiles, open to its roof, with a porch at its lower end, tall windows towards
its upper end and a great chimney on its back wall. Across the upper end stands the wing, higher
than the hall and gable to the front: stone below, an oak frame with daub above, the lord's chamber
behind the large window of its gable, and a chimney through its ridge. Door and porch face +z.

The file holds the house four times, each time with less on it: its four levels of detail
(palaces/hand_house.py). Three kinds of surface, laid on the farms' atlas
(assets/3D/buildings/town_kit/) and bound in scenes/models/buildings/manor_house.tscn: the roofs'
tiles; the walls' stone, daub, oak and boards; the town's glass, each window's vertex colour its
own number.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import hand_house as hh  # noqa: E402
from build_palaces import Face  # noqa: E402
from hand_house import Kit, block, body, door, framed, gable_frame, light, near, roof, shutters, stack  # noqa: E402

NAME = "manor_house"
FOOT = -18.0                  # the bottom of the walls, as under every house
OVER, VERGE = 0.7, 0.5        # the roofs past the eaves and past the gables
HALL = (-15.3, 4.5)           # the hall, from its lower end to the wing's wall
HALL_Z, HALL_EAVE, HALL_APEX = 6.5, 8.0, 15.5
WING_X, WING_HALF = 10.0, 5.5 # the wing across the hall's upper end: its middle and half its width
WING_Z = (-8.8, 9.2)          # it stands out before the hall and behind it
STOREY, WING_EAVE, WING_APEX = 5.6, 11.0, 18.4
PORCH_X, PORCH_HALF, PORCH_Z = -8.0, 2.6, 9.4
PORCH_EAVE, PORCH_APEX = 6.6, 10.0
CHIMNEY_X, TOP = -6.0, 22.0   # the hall's chimney on its back wall; the wing's chimney is the house's top


def hall(k):
    """The hall: its walls, roof, windows and buttresses, and the chimney on its back wall."""
    inside = HALL[1] + 4.0                                            # its upper end lies inside the wing, under the wing's roof
    end = Face(inside, 0.0, "+x")
    body(k.rock, end, HALL_Z, inside - HALL[0], FOOT, HALL_EAVE, HALL_APEX)
    roof(k, end, HALL_Z, inside - HALL[0], HALL_EAVE, HALL_APEX, OVER, VERGE)
    front, back, low = Face(0.0, HALL_Z, "+z"), Face(0.0, -HALL_Z, "-z"), Face(HALL[0], 0.0, "-x")
    for x in (-2.7, 1.5):
        light(k.oak, front, x, 3.0, 1.7, 3.4)
    light(k.oak, front, -13.1, 2.6, 1.2, 1.4)
    shutters(k, front, -13.1, 2.6, 1.2, 1.4)
    for x in (-12.2, 0.4):
        light(k.oak, back, -x, 3.0, 1.7, 3.4)
    light(k.oak, low, 0.0, 9.2, 1.4, 1.8)
    if near(1):                                                       # flat buttresses between the windows
        for f, places in ((front, (-0.6, 3.7)), (back, (12.9 - 15.0, 2.4, 9.2))):
            for u in places:
                f.box(k.rock, u - 0.6, u + 0.6, FOOT, 6.4, -0.1, 0.55, "stone", head=0.5)
    back.box(k.rock, -CHIMNEY_X - 1.6, -CHIMNEY_X + 1.6, FOOT, HALL_EAVE + 1.6, -0.1, 1.2, "stone", head=1.3)   # the hearth's breast
    stack(k, CHIMNEY_X - 0.85, CHIMNEY_X + 0.85, -HALL_Z - 1.1, -HALL_Z + 0.1, HALL_EAVE, TOP - 2.0)


def porch(k):
    """The porch before the hall's door, with a small room over it."""
    f = Face(PORCH_X, PORCH_Z, "+z")
    deep = PORCH_Z - HALL_Z + 2.6                                     # its roof runs back into the hall's
    body(k.rock, f, PORCH_HALF, deep, FOOT, PORCH_EAVE, PORCH_APEX)
    roof(k, f, PORCH_HALF, deep, PORCH_EAVE, PORCH_APEX, 0.5, VERGE, tails=False)
    door(k, f, 0.0, 2.2, 4.0)
    light(k.oak, f, 0.0, 6.5, 0.9, 1.2)


def wing(k):
    """The wing: stone below, framed above, its chimney through the ridge."""
    front, back = Face(WING_X, WING_Z[1], "+z"), Face(WING_X, WING_Z[0], "-z")
    side = Face(WING_X + WING_HALF, (WING_Z[0] + WING_Z[1]) / 2, "+x")
    deep = WING_Z[1] - WING_Z[0]
    block(k.rock, WING_X - WING_HALF - 0.1, WING_X + WING_HALF + 0.1, FOOT, STOREY, WING_Z[0] - 0.1, WING_Z[1] + 0.1, "stone")
    body(k.daub, front, WING_HALF, deep, STOREY, WING_EAVE, WING_APEX)
    roof(k, front, WING_HALF, deep, WING_EAVE, WING_APEX, OVER, VERGE)
    stack(k, WING_X - 0.8, WING_X + 0.8, WING_Z[0] + 1.6, WING_Z[0] + 3.0, WING_APEX - 2.6, TOP)
    framed(k, front, WING_HALF, STOREY, WING_EAVE, gaps=((0.0, 1.25),))
    framed(k, back, WING_HALF, STOREY, WING_EAVE, gaps=((0.0, 0.8),))
    framed(k, side, deep / 2, STOREY, WING_EAVE, gaps=((-4.2, 0.8), (4.2, 0.8)))
    for e in (front, back):
        gable_frame(k, e, WING_HALF, WING_EAVE, WING_APEX)
    light(k.oak, front, 0.0, 2.6, 1.6, 1.8)
    shutters(k, front, 0.0, 2.6, 1.6, 1.8)
    light(k.oak, front, 0.0, 7.2, 2.2, 2.5)                           # the lord's chamber
    light(k.oak, back, 0.0, 7.4, 1.3, 1.6)
    light(k.oak, side, 0.0, 2.6, 1.3, 1.5)
    for u in (-4.2, 4.2):
        light(k.oak, side, u, 7.4, 1.3, 1.6)


def built(_level):
    """The house at one level: its roof, wall and window surfaces."""
    k = Kit()
    hall(k)
    porch(k)
    wing(k)
    return k.laid("tile")


def main():
    hh.write(NAME, "tools/map3d/manor_house", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None)


if __name__ == "__main__":
    main()
