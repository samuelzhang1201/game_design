#!/usr/bin/env python3
"""A row house of the 3D map's towns, built by hand: a narrow house, its gable to the street.

  python3 tools/map3d/row_house/build_row_house.py [out.glb]

Two storeys under a steep roof of tiles, its ridge running back from the street. The ground
storey is plastered, on a low stone footing, with an oak post at each corner; its door stands to
the left of the front and a small window to the right. The upper storey is an oak frame with
daub, jettied over the street on the ends of its joists and a bracket at each corner post, and a
little to each side; long braces run from its corner posts down to its sill beam, as the frames
of the time have them. One window in the gable's storey, one in each long wall, a shuttered
window in the ground storey's right wall, a chimney at the back. Door and gable face +z.

The file holds the house four times, each time with less on it: its four levels of detail
(palaces/hand_house.py). Three kinds of surface, laid on the dwellings' atlas
(assets/3D/buildings/town_kit/) and bound in scenes/models/buildings/row_house.tscn: the roof's
tiles; the walls' stone, daub, oak and boards; the town's glass, each window's vertex colour its
own number. Its size and proportions are those of the model Tripo made of the reference picture
(assets/3D/model_wip/tripo_inbox/buildings/rowhouse/, a local work folder), one of it to nineteen
metres.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import hand_house as hh  # noqa: E402
from build_palaces import Face  # noqa: E402
from hand_house import TIMBER, Kit, block, body, door, framed, gable_frame, light, near, roof, shutters, stack, timber  # noqa: E402

NAME = "row_house"
FOOT = -18.0                  # the bottom of the walls, as under every house
HX, HZ = 4.5, 5.8             # half the upper storey: across the street's side, and from front to back
SIDE, SET_BACK = 0.4, 1.2     # the ground storey inside the upper storey: at each side, and at the front
GX, GZ = HX - SIDE, HZ - SET_BACK
STONE = 1.7                   # the footing's top
JETTY, EAVE, APEX = 6.5, 12.9, 18.9
OVER, VERGE = 1.0, 0.8        # the roof past the eaves and past the gables
DOOR_U, WINDOW_U = -1.3, 1.9  # the door and the window of the ground storey's front
STACK_X = 2.2                 # the chimney, in the roof's right slope at the back


def ground(k):
    """The ground storey: the footing, the plastered walls, the corner posts, door and windows."""
    front, right = Face(0.0, GZ, "+z"), Face(GX, (GZ - HZ) / 2, "+x")
    block(k.rock, -GX - 0.15, GX + 0.15, FOOT, STONE, -HZ - 0.15, GZ - 0.3, "stone")
    for a, b in ((-GX - 0.15, DOOR_U - 1.1), (DOOR_U + 1.1, GX + 0.15)):       # the doorway left in the footing's front
        block(k.rock, a, b, FOOT, STONE, GZ - 0.3, GZ + 0.15, "stone")
    block(k.daub, -GX, GX, STONE, JETTY, -HZ, GZ, "stone")
    door(k, front, DOOR_U, 2.2, 4.5)
    light(k.oak, front, WINDOW_U, 2.9, 1.4, 1.9)
    light(k.oak, right, -0.6, 2.7, 1.6, 2.2)
    shutters(k, right, -0.6, 2.7, 1.6, 2.2)
    if not near(2):
        return
    for sx in (-1, 1):
        for z in (GZ, -HZ):                                                   # a post at each corner, on the footing
            a, b = sorted((sx * (GX - 0.5), sx * (GX + 0.1)))
            c, d = sorted((z - (0.5 if z > 0 else -0.5), z + (0.1 if z > 0 else -0.1)))
            block(k.oak, a, b, STONE, JETTY, c, d)
    if near(1):
        front.box(k.oak, -GX, GX, STONE - 0.1, STONE + 0.3, -0.2, 0.14, TIMBER)                # the sill beam on the footing


def jetty(k):
    """What carries the upper storey over the street: the bressummer, the joists' ends, the brackets."""
    front = Face(0.0, HZ, "+z")
    block(k.oak, -HX - 0.1, HX + 0.1, JETTY - 0.55, JETTY, GZ - 0.2, HZ + 0.1)                # the floor's timbers, seen from below
    if not near(1):
        return
    for sx in (-1, 1):
        timber(k.oak, (sx * (GX - 0.2), 4.3, GZ + 0.05), (sx * (GX - 0.2), JETTY - 0.55, HZ - 0.2), 0.3, 0.34)
    if near(0):
        for u in (-2.6, -0.9, 0.9, 2.6):                                      # the joists' ends
            front.box(k.oak, u - 0.17, u + 0.17, JETTY - 0.5, JETTY - 0.12, 0.1, 0.3, TIMBER)


def braced(k, f, half, gap):
    """The long braces of a framed wall: from each corner post's head down to the sill beam."""
    if not near(1):
        return
    for s in (-1, 1):
        timber(k.oak, f.p(s * (half - 0.45), EAVE - 0.9, 0.06), f.p(s * (gap + 0.75), JETTY + 0.4, 0.06), 0.2, 0.34)


def upper(k):
    """The upper storey and the roof: the frame and its braces, the windows, the chimney."""
    front, back = Face(0.0, HZ, "+z"), Face(0.0, -HZ, "-z")
    right, left = Face(HX, 0.0, "+x"), Face(-HX, 0.0, "-x")
    body(k.daub, front, HX, 2 * HZ, JETTY, EAVE, APEX)
    roof(k, front, HX, 2 * HZ, EAVE, APEX, OVER, VERGE)
    for end in (front, back):
        framed(k, end, HX, JETTY, EAVE, gaps=((0.0, 1.2),), rail=False)
        gable_frame(k, end, HX, EAVE, APEX)
        light(k.oak, end, 0.0, 9.3, 1.9, 2.5)
        braced(k, end, HX, 1.2)
    for side, u in ((right, 1.4), (left, -1.4)):
        framed(k, side, HZ, JETTY, EAVE, gaps=((u, 1.1),), rail=False)
        light(k.oak, side, u, 9.6, 1.7, 2.2)
        if near(1):
            for s in (-1, 1):
                timber(k.oak, side.p(s * (HZ - 0.45), EAVE - 0.9, 0.06), side.p(s * (HZ - 3.0), JETTY + 0.4, 0.06), 0.2, 0.34)
    stack(k, STACK_X - 0.75, STACK_X + 0.75, -HZ + 0.6, -HZ + 2.2, EAVE - 1.0, APEX + 1.3)


def built(_level):
    """The house at one level: its roof, wall and window surfaces."""
    k = Kit()
    ground(k)
    jetty(k)
    upper(k)
    return k.laid("tile")


def main():
    hh.write(NAME, "tools/map3d/row_house", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None)


if __name__ == "__main__":
    main()
