#!/usr/bin/env python3
"""A galleried inn of the 3D map's towns, built by hand: a long range with a way through to its yard.

  python3 tools/map3d/galleried_inn/build_galleried_inn.py [out.glb]

Two storeys under tiles, its ridge along the street. The ground storey is of stone, and a round
arch wide enough for a cart leads through it from the street to the yard; the taproom's door is
in the end beside the arch. The upper storey is an oak frame with daub, a little over the street.
On the yard's side the roof comes down over an open gallery in front of the chambers' doors: a
floor on braces, posts under the eaves' plate, a rail with its balusters, and a stair up to it
from the yard at one end. Three chimneys on the ridge, two dormers over the gallery, a sign board
on a bracket beside the arch. The arch and the street face +z, the gallery and the yard -z.

The file holds the house four times, each time with less on it: its four levels of detail
(palaces/hand_house.py). Three kinds of surface, laid on the trades' atlas
(assets/3D/buildings/town_kit/) and bound in scenes/models/buildings/galleried_inn.tscn: the
roof's tiles; the walls' stone, daub, oak and boards; the town's glass, each window's vertex
colour its own number. Its size and proportions are those of the model Tripo made of the
reference picture (assets/3D/model_wip/tripo_inbox/buildings/inn/, a local work folder), one of
it to twenty-five metres, turned so that its long side with the arch is the front.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import hand_house as hh  # noqa: E402
from build_palaces import Face  # noqa: E402
from hand_house import TIMBER, Kit, block, body, door, framed, gable_frame, light, near, roof, stack, timber  # noqa: E402

NAME = "galleried_inn"
FOOT = -18.0                  # the bottom of the walls, as under every house
HX, HZ = 10.6, 5.5            # half of what the roof covers: along the street, and from the front wall to the gallery's edge
GALLERY = 1.7                 # the gallery's depth
BACK = -HZ + GALLERY          # the chambers' wall on the gallery
SET_BACK = 0.35               # the stone storey inside the upper storey
GX, GZ, GB = HX - 0.2, HZ - SET_BACK, BACK + SET_BACK     # the stone storey: half its length, its front, its back
JETTY, EAVE, APEX = 6.3, 10.7, 16.3
OVER, VERGE = 0.9, 0.8        # the roof past the eaves and past the gables
ARCH_X, ARCH_HALF, SPRING = 1.6, 2.8, 2.6                 # the way through: its middle, half its width, where its arch springs
STAIR_FOOT, STAIR_TOP = -10.0, -3.6                       # the stair to the gallery, along the yard's wall
POSTS = (-10.4, -6.9, -3.4, 0.1, 3.6, 7.1, 10.4)          # the posts under the eaves' plate on the yard's side
RAIL = 2.0                    # the gallery's rail over its floor
CHAMBERS = (-6.6, 0.0, 6.6)   # the upper storey's windows to the street


def ground(k):
    """The stone storey: its two halves, the arch between them, the floor of the way through."""
    front, back, end = Face(0.0, GZ, "+z"), Face(0.0, GB, "-z"), Face(GX, (GZ + GB) / 2, "+x")
    block(k.rock, -GX - 0.15, GX + 0.15, FOOT, 0.0, GB - 0.15, GZ + 0.15, "stone")
    block(k.rock, -GX, ARCH_X - ARCH_HALF, 0.0, JETTY, GB, GZ, "stone")
    block(k.rock, ARCH_X + ARCH_HALF, GX, 0.0, JETTY, GB, GZ, "stone")
    hh.arch_head(k.rock, front, ARCH_X, ARCH_HALF, SPRING, JETTY, GB - GZ, 0.0)
    for u in (-7.6, -4.0, 7.4):
        light(k.oak, front, u, 2.6, 1.4, 2.0)
    light(k.oak, back, -7.4, 2.6, 1.4, 2.0)
    door(k, back, 1.4, 2.0, 4.2)
    door(k, end, 0.0, 2.2, 4.3)
    if near(1):                                                       # the sign: a board on a bracket beside the arch
        x = ARCH_X + ARCH_HALF + 1.3
        timber(k.oak, (x, 7.6, HZ + 0.1), (x, 7.6, HZ + 2.1), 0.16, 0.2)
        timber(k.oak, (x, 6.5, HZ + 0.1), (x, 7.5, HZ + 1.2), 0.12, 0.16)
        block(k.boards, x - 0.06, x + 0.06, 6.1, 7.4, HZ + 0.7, HZ + 2.0)


def floors(k):
    """The upper storey's floor timbers, over the street and out under the gallery, and what carries them."""
    front = Face(0.0, HZ, "+z")
    block(k.oak, -HX - 0.1, HX + 0.1, JETTY - 0.5, JETTY, BACK - 0.1, HZ + 0.1)
    block(k.oak, STAIR_TOP, HX + 0.1, JETTY - 0.5, JETTY, -HZ, BACK - 0.1)                   # the gallery's floor
    if not near(1):
        return
    for x in POSTS:
        if x > STAIR_TOP:                                             # the braces under the gallery
            timber(k.oak, (x, 3.9, GB - 0.05), (x, JETTY - 0.5, -HZ + 0.3), 0.24, 0.3)
    if near(0):
        for i in range(12):                                           # the joists' ends over the street
            u = -9.9 + i * 1.8
            front.box(k.oak, u - 0.17, u + 0.17, JETTY - 0.45, JETTY - 0.1, 0.1, 0.3, TIMBER)


def gallery(k):
    """The gallery under the roof: the plate and its posts, the rail, the balusters, the stair."""
    edge = Face(0.0, -HZ, "-z")                                       # along it u runs to -x
    if near(3):
        edge.box(k.oak, -HX, HX, EAVE - 0.4, EAVE, -0.34, 0.0, TIMBER)
        for x in POSTS:
            foot = JETTY if x > STAIR_TOP else 0.0                    # by the stair the posts stand in the yard
            edge.box(k.oak, -x - 0.17, -x + 0.17, foot, EAVE - 0.4, -0.34, 0.0, TIMBER)
    middle = (-HZ + BACK) / 2
    if not near(1):                                                   # from far the stair is one sloping board
        timber(k.boards, (STAIR_FOOT, 0.0, middle), (STAIR_TOP, JETTY - 0.2, middle), GALLERY - 0.3, 0.4)
        return
    edge.box(k.oak, -HX, -STAIR_TOP, JETTY + RAIL - 0.1, JETTY + RAIL + 0.1, -0.3, -0.08, TIMBER)
    steps = 14
    going, rise = (STAIR_TOP - STAIR_FOOT) / steps, JETTY / steps
    for z in (-HZ + 0.3, BACK - 0.2):                                 # the two bearers, under the steps
        timber(k.oak, (STAIR_FOOT, -0.3, z), (STAIR_TOP, JETTY - 0.3, z), 0.18, 0.4)
    for i in range(steps):                                            # the steps: baulks of oak, their ends out over the bearer
        x, y = STAIR_FOOT + i * going, (i + 1) * rise
        block(k.pale, x, x + going + 0.05, y - rise, y, -HZ + 0.04, BACK - 0.05)
    newels = (0, 5, 10) if near(0) else (0,)                         # the rail on the yard's side, on its posts
    for i in newels:
        x, y = STAIR_FOOT + (i + 0.5) * going, (i + 1) * rise
        edge.box(k.oak, -x - 0.09, -x + 0.09, y, y + RAIL + 0.1, -0.2, -0.04, TIMBER)
    timber(k.oak, (STAIR_FOOT + going / 2, rise + RAIL, -HZ + 0.12), (STAIR_TOP, JETTY + RAIL, -HZ + 0.12), 0.14, 0.2)
    if near(0):
        count = round((HX + STAIR_TOP) / 0.8)
        for i in range(1, count):                                     # the balusters
            u = -HX + i * (HX - STAIR_TOP) / count
            if all(abs(u + x) > 0.3 for x in POSTS):
                edge.box(k.oak, u - 0.07, u + 0.07, JETTY, JETTY + RAIL - 0.1, -0.26, -0.12, TIMBER)


def upper(k):
    """The upper storey and the roof: the chambers, the frame, the windows, dormers and chimneys."""
    front, back = Face(0.0, HZ, "+z"), Face(0.0, BACK, "-z")
    right, left = Face(HX, 0.0, "+x"), Face(-HX, 0.0, "-x")
    block(k.daub, -HX, HX, JETTY, EAVE, BACK, HZ, "stone")
    body(k.daub, right, HZ, 2 * HX, EAVE - 0.02, EAVE, APEX)                                # the roof's room, over chambers and gallery
    roof(k, right, HZ, 2 * HX, EAVE, APEX, OVER, VERGE)
    framed(k, front, HX, JETTY, EAVE, gaps=tuple((u, 1.1) for u in CHAMBERS))
    framed(k, back, HX, JETTY, EAVE, gaps=((-7.0, 1.1), (-3.6, 1.0), (0.0, 1.1), (3.6, 1.0), (7.0, 1.1)), rail=False)
    for u in CHAMBERS:
        light(k.oak, front, u, 7.9, 1.7, 2.0)
    for u in (-7.0, 0.0, 7.0):
        light(k.oak, back, u, 8.0, 1.4, 1.8)
    for u in (-3.6, 3.6):                                             # the chambers' doors on the gallery
        door(k, back, u, 1.7, 3.5, y=JETTY)
    for end, s in ((right, 1), (left, -1)):
        wall = Face(s * HX, (HZ + BACK) / 2, "+x" if s > 0 else "-x")
        framed(k, wall, (HZ - BACK) / 2, JETTY, EAVE, gaps=((0.0, 1.2),))
        light(k.oak, wall, 0.0, 7.9, 1.8, 2.0)
        gable_frame(k, end, HZ, EAVE, APEX)
        light(k.oak, end, 0.0, 12.2, 1.1, 1.5)
        if near(2):
            end.box(k.oak, -HZ, HZ, EAVE - 0.4, EAVE, -0.2, 0.2, TIMBER)                    # the tie beam, out over the gallery
    if near(1):
        for s in (-1, 1):                                             # the long braces of the street's frame
            timber(k.oak, front.p(s * (HX - 0.45), EAVE - 0.9, 0.06), front.p(s * (HX - 2.9), JETTY + 0.4, 0.06), 0.2, 0.34)
            timber(k.oak, front.p(s * 3.3, EAVE - 0.9, 0.06), front.p(s * 1.5, JETTY + 0.4, 0.06), 0.2, 0.34)
    for x in (-7.2, 0.4, 7.2):
        stack(k, x - 0.7, x + 0.7, -1.3, -0.1, APEX - 2.2, APEX + 2.3)
    if near(2):
        for x in (-3.6, 3.6):                                         # the dormers over the gallery
            d = Face(x, -3.4, "-z")
            body(k.daub, d, 0.95, 2.4, 12.9, 14.3, 15.3)
            roof(k, d, 0.95, 2.4, 14.3, 15.3, 0.25, 0.3, tails=False, back=0.0)
            light(k.oak, d, 0.0, 13.1, 0.9, 1.1)


def built(_level):
    """The house at one level: its roof, wall and window surfaces."""
    k = Kit()
    ground(k)
    floors(k)
    gallery(k)
    upper(k)
    return k.laid("tile")


def main():
    hh.write(NAME, "tools/map3d/galleried_inn", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None)


if __name__ == "__main__":
    main()
