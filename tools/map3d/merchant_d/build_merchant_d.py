#!/usr/bin/env python3
"""A merchant's house of the 3D map's cities, built by hand: three storeys, two gables to the street.

  python3 tools/map3d/merchant_d/build_merchant_d.py [out.glb]

A ground storey of stone with a round-arched doorway in its middle, its two-leaved door set back
in the wall, and a window each side. Over it two storeys of oak frame and daub, each jettied over
the one below on its joists' ends and a bracket at each corner; the lower has a wide window each
side of a narrow one, the upper a window under each gable. The roof is of slate, its ridge along
the street, and two gables stand to the street side by side, their roofs running back into it
with a valley between them. A stone stack stands against each end wall and rises past the ridge.
Door and gables face +z.

The file holds the house four times, each time with less on it: its four levels of detail
(palaces/hand_house.py). Three kinds of surface, laid on the merchants' atlas
(assets/3D/buildings/town_kit/) and bound in scenes/models/buildings/merchant_d.tscn: the
roofs' slate; the walls' stone, daub, oak and boards; the town's glass, each window's vertex
colour its own number. Its size and proportions are those of the model Tripo made of the
reference picture (assets/3D/model_wip/tripo_inbox/buildings/merchant_house/, a local work
folder), one of it to twenty-four metres.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import hand_house as hh  # noqa: E402
from build_palaces import Face  # noqa: E402
from hand_house import TIMBER, Kit, block, body, door, framed, gable_frame, light, near, roof, stack, timber  # noqa: E402

NAME = "merchant_d"
FOOT = -18.0                  # the bottom of the walls, as under every house
HX = 8.3                      # half the top storey along the street
BACK = -5.2                   # the back wall of both upper storeys
FRONT = (4.3, 5.2, 5.7)       # each storey's front: the stone storey, the first jetty, the second
HALF = (7.9, 8.1, HX)         # half each storey along the street
FLOOR = (0.0, 6.1, 11.3)      # each storey's foot
EAVE, APEX = 14.2, 22.0
DEPTH = (FRONT[2] - BACK) / 2 # half the roof from front to back
MIDDLE = (FRONT[2] + BACK) / 2
GABLE_HALF, GABLE_APEX, GABLE_LENGTH = HX / 2, 19.7, 4.4
DOOR_HALF, DOOR_SPRING, DOOR_DEEP = 1.6, 3.0, 0.6
WINDOW_X = 4.6                # the windows each side of the door, and over them
STACK = 0.9                   # a chimney's stack outside its end wall


def ground(k):
    """The stone storey: the arched doorway with its door set back, a window each side."""
    front = Face(0.0, FRONT[0], "+z")
    half = HALF[0]
    block(k.rock, -half - 0.15, half + 0.15, FOOT, 0.0, BACK + 0.15, FRONT[0] + 0.15, "stone")
    block(k.rock, -half, half, 0.0, FLOOR[1], BACK + 0.3, FRONT[0] - DOOR_DEEP, "stone")
    for s in (-1, 1):
        a, b = sorted((s * DOOR_HALF, s * half))
        block(k.rock, a, b, 0.0, FLOOR[1], FRONT[0] - DOOR_DEEP, FRONT[0], "stone")
    hh.arch_head(k.rock, front, 0.0, DOOR_HALF, DOOR_SPRING, FLOOR[1], -DOOR_DEEP, 0.0)
    recess = Face(0.0, FRONT[0] - DOOR_DEEP, "+z")
    recess.box(k.boards, -DOOR_HALF, DOOR_HALF, 0.0, DOOR_SPRING + DOOR_HALF, 0.0, 0.1, TIMBER)
    if near(1):
        recess.box(k.oak, -0.1, 0.1, 0.0, DOOR_SPRING + DOOR_HALF, 0.1, 0.18, TIMBER)          # where the two leaves meet
        recess.box(k.oak, -DOOR_HALF, DOOR_HALF, DOOR_SPRING - 0.12, DOOR_SPRING + 0.12, 0.1, 0.2, TIMBER)
    if near(0):
        front.box(k.rock, -DOOR_HALF - 0.5, DOOR_HALF + 0.5, -0.4, 0.14, -0.1, 0.5, "stone")       # the door stone
    for s in (-1, 1):
        light(k.oak, front, s * WINDOW_X, 1.9, 2.2, 2.7)
    light(k.oak, Face(0.0, BACK + 0.3, "-z"), -WINDOW_X, 2.2, 1.8, 2.4)
    light(k.oak, Face(0.0, BACK + 0.3, "-z"), WINDOW_X, 2.2, 1.8, 2.4)


def storey(k, n, top, wide, narrow, yard):
    """One framed storey over the one below: its floor's timbers, its frame, its windows to the street
    (`wide`, `narrow`: width, height, sill over the floor) and to the yard (`yard`: height, sill)."""
    half, z = HALF[n], FRONT[n]
    front, back = Face(0.0, z, "+z"), Face(0.0, BACK, "-z")
    block(k.oak, -half - 0.1, half + 0.1, FLOOR[n] - 0.5, FLOOR[n], BACK - 0.1, z + 0.1)
    block(k.daub, -half, half, FLOOR[n], top, BACK, z, "stone")
    gaps = tuple((s * WINDOW_X, wide[0] / 2 + 0.1) for s in (-1, 1)) + (((0.0, narrow[0] / 2 + 0.1),) if narrow else ())
    framed(k, front, half, FLOOR[n], top, gaps=gaps)
    framed(k, back, half, FLOOR[n], top, gaps=((-WINDOW_X, 1.0), (WINDOW_X, 1.0)), rail=False)
    for s in (-1, 1):
        light(k.oak, front, s * WINDOW_X, FLOOR[n] + wide[2], wide[0], wide[1])
        light(k.oak, back, s * WINDOW_X, FLOOR[n] + yard[1], 1.6, yard[0])
        end = Face(s * half, (z + BACK) / 2, "+x" if s > 0 else "-x")
        framed(k, end, (z - BACK) / 2, FLOOR[n], top, rail=False)
    if narrow:
        light(k.oak, front, 0.0, FLOOR[n] + narrow[2], narrow[0], narrow[1])
    if not near(1):
        return
    below = FRONT[n - 1]
    for s in (-1, 1):                                                 # the bracket under each corner
        timber(k.oak, (s * (HALF[n - 1] - 0.25), FLOOR[n] - 2.0, below + 0.05), (s * (HALF[n - 1] - 0.25), FLOOR[n] - 0.5, z - 0.15), 0.3, 0.34)
        timber(k.oak, front.p(s * (half - 0.45), top - 0.6, 0.06), front.p(s * (half - 2.2), FLOOR[n] + 0.4, 0.06), 0.2, 0.34)
    if near(0):
        for i in range(9):                                            # the joists' ends
            u = -half + 0.5 + i * (2 * half - 1.0) / 8
            front.box(k.oak, u - 0.17, u + 0.17, FLOOR[n] - 0.45, FLOOR[n] - 0.1, 0.1, 0.3, TIMBER)


def roofs(k):
    """The roof along the street, the two gables to it, the stacks at the ends."""
    right = Face(HX, MIDDLE, "+x")
    body(k.daub, right, DEPTH, 2 * HX, EAVE - 0.02, EAVE, APEX)
    roof(k, right, DEPTH, 2 * HX, EAVE, APEX, 0.8, 0.5, bare=(-1, -2 * HX - 0.5, 0.5))
    for end in (right, Face(-HX, MIDDLE, "-x")):
        gable_frame(k, end, DEPTH, EAVE, APEX)
        light(k.oak, end, 0.0, 16.4, 1.3, 1.8)
    for s in (-1, 1):
        gable = Face(s * GABLE_HALF, FRONT[2], "+z")
        body(k.daub, gable, GABLE_HALF, GABLE_LENGTH, EAVE - 0.3, EAVE, GABLE_APEX)
        roof(k, gable, GABLE_HALF, GABLE_LENGTH, EAVE, GABLE_APEX, 0.3, 0.7, tails=False, back=0.0)
        gable_frame(k, gable, GABLE_HALF, EAVE, GABLE_APEX)
        light(k.oak, gable, 0.0, 15.6, 1.2, 1.6)
        x = s * (HX + STACK / 2 - 0.2)
        stack(k, x - STACK / 2 - 0.3, x + STACK / 2 + 0.3, MIDDLE - 1.3, MIDDLE + 1.3, FOOT, APEX + 2.2)


def built(_level):
    """The house at one level: its roof, wall and window surfaces."""
    k = Kit()
    ground(k)
    storey(k, 1, FLOOR[2], (2.7, 2.4, 1.9), (1.5, 2.2, 2.1), (2.0, 1.9))
    storey(k, 2, EAVE, (2.7, 1.5, 1.0), None, (1.5, 0.9))
    roofs(k)
    return k.laid("slate")


def main():
    hh.write(NAME, "tools/map3d/merchant_d", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None)


if __name__ == "__main__":
    main()
