#!/usr/bin/env python3
"""Builds the windmill of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/windmill/build_windmill.py [out.glb]

In metres, twice life size like the houses: x to the right, y up, z towards the wind, the ground at
0. A post mill: all that grinds is in a boarded body that hangs on the head of one post and is
turned into the wind by its tail pole. The post stands on two crossed timbers on four stone piers
and is held upright by four quarter bars; one looks through this trestle under the body. A ladder
goes up to the door at the back, and the tail pole runs down through it.

The piers go down to FOOT as the footing; the ladder's foot stands on two posts that go into the
ground, so that it meets a slope. The file's origin is the plot's middle (hand_house.write); the
builder prints where the axle then is.

The file holds the mill four times, each time with less on it: its four levels of detail
(palaces/hand_house.py). Four kinds of surface, all but the glass from the merchants' atlas
(assets/3D/buildings/town_kit/), bound in scenes/models/buildings/windmill.tscn:

  * roof: the mill's weathered skin, which is more than its roof: the body's upright boards, the
    roof's boards, the body's own timbers and the tail pole. Its material is the mill's own and
    lifts the atlas's brown boards to a weathered grey (windmill_boards.tres, albedo_color);
  * wall: all else that stands, as the merchants' wall: the piers' stone, the trestle's dark oak,
    the lighter oak of ladder and landing, the door's boards;
  * window: the town's glass; each window's vertex colour is its own number;
  * wheel, all that turns about the axle (AXLE, along z): the shaft's head and the four sails,
    each a stock with a lattice on one side and its cloth spread on two thirds of it. The cloth is
    laid on the atlas's daub. The sails stand upright as a +, so that the model's box holds them at
    every angle.
"""
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import build_palaces as bp  # noqa: E402
import hand_house as hh  # noqa: E402
from build_palaces import Face  # noqa: E402
from hand_house import block, light, near, of, timber  # noqa: E402

NAME = "windmill"
FOOT = -18.0                  # the piers' bottom, as under the houses
ARM = 3.2                     # a cross tree's end from the post, along x and along z: the trees lie corner to corner
TREES = (1.2, 1.8)            # the middle of the lower and of the upper cross tree
POST = (1.5, 9.5)             # the post's foot and its head, inside the body
BODY_X, BODY_Z = 2.75, 3.5    # half the body's width and half its depth
FLOOR, EAVE, APEX = 5.0, 14.0, 16.5
RISE = (APEX - EAVE) / BODY_X
AXLE = (0.0, 13.5, 5.1)       # the sails' middle: 1.6 m before the body's front, clear of the trestle
SAIL, SAIL_FROM, SAIL_W = 10.5, 2.0, 2.2      # a sail's tip, where its lattice begins, the lattice's width
LADDER = ((5.0, -4.6), (0.0, -10.0))          # the ladder's head and foot: (y, z)
TAIL = ((4.6, -3.0), (1.0, -11.5))            # the tail pole's ends
TIMBER, BOARDS = "door", "stone"              # the mason's surfaces timber and the body's boards are laid on
CLOTH = "stone"               # and, in the sails' own mason, the cloth
CLOTH_SHARE = 2.0 / 3.0       # how much of the lattice's width the cloth is spread on: the bars' ends show from the front too
# No atlas of the town kit has a grey board or a cloth, so the mill's two own materials lift the
# merchants' atlas: windmill_boards.tres and windmill_wheel.tres have an albedo_color ABOVE 1, on
# purpose. Set back to 1, the boards are brown again and the cloth is daub. These vertex colours
# then say how much of the sails' lift each piece keeps.
WORN = (0.7, 0.67, 0.58)      # the cloth: a worn off-white, dull enough not to outshine a lit window at night
LATTICE = (0.43, 0.7, 1.0)    # stocks, laths and bars: the lighter oak brought back down, and greyed


def trestle(m):
    """Four piers, two crossed timbers on them, the post, and the quarter bars that hold it."""
    for sx in (-1, 1):
        for sz in (-1, 1):
            y = TREES[0 if sx == sz else 1]
            at = np.array((sx * (ARM - 0.3), 0.0, sz * (ARM - 0.3)))
            block(m, at[0] - 0.75, at[0] + 0.75, FOOT, y - 0.3, at[2] - 0.75, at[2] + 0.75, "stone")
            timber(m, at + (0.0, y + 0.3, 0.0), (sx * 0.35, 4.6, sz * 0.35), 0.45, 0.5)
    if near(2):
        timber(m, (-ARM, TREES[0], -ARM), (ARM, TREES[0], ARM), 0.6, 0.6)
        timber(m, (-ARM, TREES[1], ARM), (ARM, TREES[1], -ARM), 0.6, 0.6)
    timber(m, (0.0, POST[0], 0.0), (0.0, POST[1], 0.0), 1.1, 1.1)


def body(m):
    """The boarded body under its boarded roof, its corner posts, sill and rail, and its windows."""
    front, back = Face(0.0, BODY_Z, "+z"), Face(0.0, -BODY_Z, "-z")
    shape = [(-BODY_X, FLOOR), (BODY_X, FLOOR), (BODY_X, EAVE), (0.0, APEX - 0.2), (-BODY_X, EAVE)]
    m.solid(BOARDS, [[front.p(a, b, o) for a, b in shape] for o in (-2 * BODY_Z, 0.0)])
    for s in (-1, 1):
        low, top = (s * (BODY_X + 0.4), EAVE - 0.4 * RISE + 0.25), (0.0, APEX + 0.3)
        slab = lambda o: [front.p(a, b, o) for a, b in (low, top, (top[0], top[1] - 0.35), (low[0], low[1] - 0.35))]
        m.solid("slate", [slab(-2 * BODY_Z - 0.45), slab(0.45)])
    sides = (Face(BODY_X, 0.0, "+x"), Face(-BODY_X, 0.0, "-x"))
    for f in sides:
        light(m, f, 0.0, 10.4, 0.9, 1.0)
    light(m, front, 0.0, 14.55, 0.8, 0.8)
    timber(m, (0.0, TAIL[0][0], TAIL[0][1]), (0.0, TAIL[1][0], TAIL[1][1]), 0.36, 0.36, taper=0.7)      # the tail pole
    if not near(2):
        return
    for f, half in ((front, BODY_X), (back, BODY_X), (sides[0], BODY_Z), (sides[1], BODY_Z)):
        f.box(m, -half - 0.12, half + 0.12, FLOOR - 0.25, FLOOR + 0.2, -0.2, 0.14, TIMBER)
    if not near(1):
        return
    for sx in (-1, 1):
        timber(m, (sx * 0.95, FLOOR - 0.42, -BODY_Z - 0.2), (sx * 0.95, FLOOR - 0.42, BODY_Z + 0.2), 0.4, 0.4)   # the beams the floor lies on
        for sz in (-1, 1):
            block(m, sx * BODY_X - 0.18, sx * BODY_X + 0.18, FLOOR, EAVE, sz * BODY_Z - 0.18, sz * BODY_Z + 0.18)
    for f in sides:
        f.box(m, -BODY_Z, BODY_Z, 9.3, 9.6, -0.2, 0.1, TIMBER)
        f.box(m, -BODY_Z - 0.12, BODY_Z + 0.12, EAVE - 0.35, EAVE, -0.2, 0.12, TIMBER)


def ladder(m, doors):
    """The door at the back, the landing before it, and the ladder down to the ground."""
    back = Face(0.0, -BODY_Z, "-z")
    back.box(doors, -0.7, 0.7, FLOOR + 0.1, FLOOR + 2.7, -0.2, 0.08, TIMBER)
    (top_y, top_z), (foot_y, foot_z) = LADDER
    if not near(1):                                                   # from far one board
        m.solid(TIMBER, [[(x, y, z) for y, z in ((top_y, top_z), (top_y - 0.3, top_z), (foot_y - 0.3, foot_z), (foot_y, foot_z))] for x in (-0.8, 0.8)])
        return
    for s in (-1, 1):
        back.box(m, s * 0.9 - 0.16, s * 0.9 + 0.16, FLOOR + 0.1, FLOOR + 2.9, -0.2, 0.16, TIMBER)
        timber(m, (s * 0.85, top_y - 0.1, top_z + 0.2), (s * 0.85, foot_y - 0.1, foot_z), 0.16, 0.42)
        timber(m, (s * 0.85, 0.6, foot_z + 0.1), (s * 0.85, -4.0, foot_z + 0.1), 0.3, 0.3)              # the posts its foot stands on
    back.box(m, -1.06, 1.06, FLOOR + 2.7, FLOOR + 2.95, -0.2, 0.18, TIMBER)
    block(m, -1.1, 1.1, FLOOR - 0.2, FLOOR, top_z - 0.1, -BODY_Z)
    steps = of(12, 6)
    for i in range(steps):
        t = (i + 0.5) / steps
        y, z = top_y + (foot_y - top_y) * t, top_z + (foot_z - top_z) * t
        block(m, -0.85, 0.85, y - 0.06, y + 0.06, z - 0.28, z + 0.28)


def plank(m, a, b, across, thick, surface, front=0.0):
    """A flat piece of a sail from a to b in the sails' plane: `across` wide in the plane, `thick`
    through it, its middle `front` before the plane."""
    a, b = np.array((a[0], a[1], front), float), np.array((b[0], b[1], front), float)
    along = (b - a) / np.linalg.norm(b - a)
    side, out = np.array((-along[1], along[0], 0.0)) * across / 2, np.array((0.0, 0.0, thick / 2))
    m.solid(surface, [[at - side - out, at + side - out, at + side + out, at - side + out] for at in (a, b)])


def sails(m):
    """All that turns, built about the sails' middle: the shaft's head, and four sails as a +."""
    timber(m, (0.0, 0.0, -2.4), (0.0, 0.0, 0.85), 0.8, 0.8)
    for k in range(4):
        d = np.array(((1.0, 0.0), (0.0, 1.0), (-1.0, 0.0), (0.0, -1.0))[k])
        q = np.array((d[1], -d[0]))                                   # the side the lattice lies on: the same way round for all four
        front = 0.2 + 0.34 * (k % 2)                                  # one pair of stocks lies before the other
        plank(m, d * -0.4, d * SAIL, of(0.34, 0.34, 0.4, 0.5), 0.34, TIMBER, front)
        cloth = SAIL_W * CLOTH_SHARE
        plank(m, d * SAIL_FROM + q * (cloth / 2 + 0.1), d * SAIL + q * (cloth / 2 + 0.1), cloth, 0.04, CLOTH, front + 0.1)
        if not near(2):
            continue
        plank(m, d * SAIL_FROM + q * (SAIL_W + 0.1), d * SAIL + q * (SAIL_W + 0.1), 0.14, 0.12, TIMBER, front)
        bars = of(9, 6, 2)
        for i in range(bars):
            r = SAIL_FROM + 0.07 + (SAIL - SAIL_FROM - 0.14) * i / (bars - 1)
            plank(m, d * r + q * 0.1, d * r + q * (SAIL_W + 0.17), 0.14, 0.1, TIMBER, front)
        if near(1):
            for off in (SAIL_W / 3 + 0.1, 2 * SAIL_W / 3 + 0.1):
                plank(m, d * SAIL_FROM + q * off, d * SAIL + q * off, 0.1, 0.1, TIMBER, front)


def built(at):
    """The mill at one level: its weathered skin, all else that stands, its windows, and the sails."""
    under, house, wood, doors, wheel = bp.Mason(), bp.Mason(), bp.Mason(), bp.Mason(), bp.Mason()
    trestle(under)
    body(house)
    ladder(wood, doors)
    sails(wheel)
    kit = hh.MERCHANTS
    both_ways = ((None, True), (None, True))
    boards = hh.join(house.out[BOARDS], house.out["slate"])
    skin = hh.join(hh.lay(boards, bp.TILE_M[BOARDS], kit["boards"][0], kit["boards"][1], both_ways),
        hh.lay(house.out[TIMBER], bp.TILE_M[TIMBER], *kit["beam"], grain=True))
    stands = hh.join(hh.lay(under.out["stone"], bp.TILE_M["stone"], *kit["stone"]),
        hh.lay(under.out[TIMBER], bp.TILE_M[TIMBER], *kit["beam"], grain=True),
        hh.lay(wood.out[TIMBER], bp.TILE_M[TIMBER], *kit["plank"], grain=True),
        hh.lay(doors.out[TIMBER], bp.TILE_M[TIMBER], *kit["boards"]))
    turns = hh.join(hh.dyed(hh.lay(wheel.out[TIMBER], bp.TILE_M[TIMBER], *kit["plank"], grain=True), LATTICE),
        hh.dyed(hh.lay(wheel.out[CLOTH], bp.TILE_M[CLOTH], kit["daub"][0], kit["daub"][1]), WORN))
    return {"roof": skin, "wall": stands, "window": house.out["glass"], "wheel": dict(turns, p=(np.array(turns["p"]) + AXLE).tolist())}


def main():
    both = hh.levels(built)
    points = np.array(sum((o["p"] for o in both[0].values()), []))
    middle = (points.min(0) + points.max(0)) / 2
    hh.write(NAME, "tools/map3d/windmill", both, sys.argv[1] if len(sys.argv) > 1 else None)
    print("axle at (%.2f, %.2f, %.2f), along z" % (AXLE[0] - middle[0], AXLE[1], AXLE[2] - middle[2]))


if __name__ == "__main__":
    main()
