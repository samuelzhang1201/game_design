#!/usr/bin/env python3
"""Builds the watermill of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/watermill/build_watermill.py [out.glb]

In metres, twice life size like the houses: x along the bank, y up, z towards the water. The origin
is on the water line, at the middle of the wall the wheel turns before; the house stands behind it,
on the land. It is an undershot mill: the stream runs along the wall and pushes the wheel's floats
at the bottom. The wheel's shaft goes through the wall into the stone storey, where the gear
stands, and its outer end lies on a stone pier in the stream.

The stone storey is higher than the highest bank the mill is set against (BANK), so all that the
ground buries, on the land side and at both ends, is stone. The door is on the land side at the
framed storey's floor, and a stone stair runs down from it along the wall; the bank buries as much
of the stair as it is high. Walls, pier and stair go down to FOOT under the water.

The file holds the mill four times, each time with less on it: its four levels of detail
(palaces/hand_house.py). Four kinds of surface, bound in scenes/models/buildings/watermill.tscn:
roof, wall and window as the market hall's, and wheel, all that turns about the axle (AXLE, along
z): the shaft, the two rims with their arms, and the floats.
"""
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
for other in ("palaces", "harbour_crane", "market_hall"):
    sys.path.insert(0, os.path.join(os.path.dirname(HERE), other))
import build_palaces as bp  # noqa: E402
import hand_house as hh  # noqa: E402
from build_harbour_crane import hoop, round_x, timber  # noqa: E402
from build_market_hall import block, light  # noqa: E402
from build_palaces import Face  # noqa: E402
from hand_house import near, of  # noqa: E402

NAME = "watermill"
FOOT = -18.0                  # the bottom of walls, pier and stair, as under the houses
BANK = 5.0                    # the highest bank the mill is set against
L, D = 8.0, 12.0              # half the house's length along the water; its depth back from it
FLOOR = 6.0                   # the stone storey's top, the framed storey's floor: a metre over BANK
JETTY = 0.2                   # how far the framed storey stands out over the stone
EAVE, APEX = 10.4, 16.0
RISE = (APEX - EAVE) / (D / 2 + JETTY)
SILL, LIGHT_W, LIGHT_TALL = 7.5, 1.5, 1.7
AXLE = (3.0, 3.2, 1.5)        # the wheel's middle: 3 m towards the gear's end, 0.8 m of it in the water
WHEEL_R, WHEEL_W = 4.0, 1.8
SHAFT = (-2.1, 2.2)           # the shaft's ends along the axle, from the wheel's middle: in the wall, on the pier
DOOR_X = -4.0                 # the door, on the land side, in the miller's end
STAIR = (-2.6, 5.1)           # the flight along the land wall, from the landing down
STAIR_W, LAND = 1.7, 0.5      # how far the stair stands out from the wall; its lowest step over the water
TIMBER = "door"               # the mason's surface that timber is laid on


def stone(m):
    """The stone storey, the shaft's and the hatch's surrounds, and the pier in the stream."""
    block(m, -L, L, FOOT, FLOOR, -D, 0.0, "stone")
    front = Face(0.0, 0.0, "+z")
    if near(2):
        for f, half in ((front, L), (Face(0.0, -D, "-z"), L), (Face(L, -D / 2, "+x"), D / 2), (Face(-L, -D / 2, "-x"), D / 2)):
            f.box(m, -half - 0.15, half + 0.15, FLOOR - 0.5, FLOOR, -0.2, 0.15, "stone", shade=1.05, head=0.15)
    block(m, AXLE[0] - 0.6, AXLE[0] + 0.6, FOOT, AXLE[1] - 0.8, 2.8, 3.9, "stone")             # the pier, lower than the hub
    block(m, AXLE[0] - 0.5, AXLE[0] + 0.5, AXLE[1] - 0.8, AXLE[1] - 0.4, 2.9, 3.8)             # the block the shaft's end turns on
    if not near(1):
        return
    front.box(m, AXLE[0] - 1.0, AXLE[0] + 1.0, AXLE[1] - 1.0, AXLE[1] + 1.1, -0.2, 0.22, "stone", shade=1.05, head=0.1)
    front.box(m, -4.3, -2.3, 2.3, 2.6, -0.2, 0.3, "stone", shade=1.05, head=0.1)                # the hatch's sill and head
    front.box(m, -4.3, -2.3, 4.0, 4.3, -0.2, 0.3, "stone", shade=1.05, head=0.1)


def stair(m):
    """The landing before the door and the flight down along the land wall, stone to the bottom."""
    z0, z1 = -D - STAIR_W, -D
    block(m, DOOR_X - 1.3, STAIR[0], FOOT, FLOOR, z0, z1, "stone")
    if not near(1):                                                   # from far one sloping block
        m.solid("stone", [[(a, b, z) for a, b in ((STAIR[0], FOOT), (STAIR[1], FOOT), (STAIR[1], LAND), (STAIR[0], FLOOR))] for z in (z0, z1)])
        return
    steps = of(11, 6)
    run, rise = (STAIR[1] - STAIR[0]) / steps, (FLOOR - LAND) / steps
    for i in range(steps):
        block(m, STAIR[0] + run * i, STAIR[0] + run * (i + 1), FOOT, FLOOR - rise * (i + 1), z0, z1, "stone")


def rail(m):
    """An oak rail on the stair's open side."""
    z = -D - STAIR_W + 0.12
    for x, y in ((DOOR_X - 1.2, FLOOR), (STAIR[0], FLOOR), ((STAIR[0] + STAIR[1]) / 2, (FLOOR + LAND) / 2), (STAIR[1] - 0.2, LAND)):
        timber(m, (x, y - 0.3, z), (x, y + 1.9, z), 0.2, 0.2, TIMBER)
    timber(m, (DOOR_X - 1.3, FLOOR + 1.8, z), (STAIR[0], FLOOR + 1.8, z), 0.16, 0.2, TIMBER)
    timber(m, (STAIR[0], FLOOR + 1.8, z), (STAIR[1], LAND + 1.8, z), 0.16, 0.2, TIMBER)


def frame(m, f, half, windows, door=None):
    """A wall's timbers: the beam it stands on, the plate under the eave, a rail and the studs."""
    f.box(m, -half - 0.1, half + 0.1, FLOOR - 0.1, FLOOR + 0.5, -0.2, 0.22, TIMBER)
    if near(2):
        f.box(m, -half - 0.1, half + 0.1, EAVE - 0.45, EAVE, -0.2, 0.2, TIMBER)
    if near(1):
        f.box(m, -half, half, SILL - 0.7, SILL - 0.45, -0.2, 0.14, TIMBER)
    count = round(2 * half / 1.4)
    for i in range(count + 1):
        corner = i in (0, count)
        u = -half + 0.25 + i * (2 * half - 0.5) / count
        taken = any(abs(u - c) < LIGHT_W / 2 + 0.3 for c in windows) or (door is not None and abs(u - door) < 1.2)
        if not near(1 if not corner else 2) or taken:
            continue
        wide = 0.36 if corner else 0.22
        f.box(m, u - wide, u + wide, FLOOR + 0.4, EAVE - 0.4, -0.2, 0.2 if corner else 0.14, TIMBER)
    for c in windows:
        light(m, f, c, SILL, LIGHT_W, LIGHT_TALL)


def house(m):
    """The framed storey on the stone, jettied a little, and its roof."""
    half = D / 2 + JETTY
    end = Face(L + JETTY, -D / 2, "+x")
    body = [(-half, FLOOR), (half, FLOOR), (half, EAVE), (0.0, APEX), (-half, EAVE)]
    m.solid("stone", [[end.p(a, b, o) for a, b in body] for o in (-2 * (L + JETTY), 0.0)])
    for s in (-1, 1):
        low, top = (s * (half + 0.8), EAVE - 0.8 * RISE + 0.35), (0.0, APEX + 0.5)
        slab = lambda o: [end.p(a, b, o) for a, b in (low, top, (top[0], top[1] - 0.5), (low[0], low[1] - 0.5))]
        m.solid("slate", [slab(-2 * (L + JETTY) - 0.6), slab(0.6)])
    if near(1):
        end.box(m, -0.3, 0.3, APEX + 0.25, APEX + 0.6, -2 * (L + JETTY) - 0.6, 0.6, "slate")
    frame(m, Face(0.0, JETTY, "+z"), L + JETTY, (-5.2, -1.0))
    frame(m, Face(0.0, -D - JETTY, "-z"), L + JETTY, (-3.5,), door=-DOOR_X)
    for e, windows in ((end, ()), (Face(-L - JETTY, -D / 2, "-x"), (0.0,))):
        frame(m, e, half, windows)
        if near(1):
            e.box(m, -half + 0.6, half - 0.6, EAVE - 0.1, EAVE + 0.45, -0.2, 0.2, TIMBER)       # the tie beam, its ends under the tiles
            for s in (-1, 1):                                                                    # a post each side of the gable's window
                e.box(m, s * 1.2 - 0.2, s * 1.2 + 0.2, EAVE + 0.4, APEX - 1.2 * RISE - 0.3, -0.2, 0.16, TIMBER)
        light(m, e, 0.0, EAVE + 1.5, 1.2, 1.4)
        for s in (-1, 1):
            if near(2):
                a, b = (s * (half + 0.8), EAVE - 0.8 * RISE - 0.2), (0.0, APEX - 0.05)            # the barge board under the verge
                m.solid(TIMBER, [[e.p(p[0], p[1] + h, o) for p, h in ((a, -0.45), (b, -0.45), (b, 0.0), (a, 0.0))] for o in (0.34, 0.6)])


def joinery(m, doors):
    """The door on the land side, the hatch's shutter beside the wheel, and the stair's rail."""
    back = Face(0.0, -D - JETTY, "-z")
    back.box(doors, -DOOR_X - 0.75, -DOOR_X + 0.75, FLOOR + 0.1, FLOOR + 3.3, -0.2, 0.08, TIMBER)
    if near(1):
        for s in (-1, 1):
            back.box(m, -DOOR_X + s * 0.95 - 0.2, -DOOR_X + s * 0.95 + 0.2, FLOOR + 0.1, FLOOR + 3.5, -0.2, 0.22, TIMBER)
        back.box(m, -DOOR_X - 1.15, -DOOR_X + 1.15, FLOOR + 3.3, FLOOR + 3.6, -0.2, 0.24, TIMBER)
        Face(0.0, 0.0, "+z").box(doors, -4.1, -2.5, 2.6, 4.0, -0.2, 0.08, TIMBER)
    if near(0):
        rail(m)


def turning(m):
    """All that turns, built about the wheel's middle with the axle along x: the shaft, two rims
    with their arms, and the floats between them."""
    sides = of(24, 12, 8, 8)
    round_x(m, SHAFT[0], SHAFT[1], 0.4, of(8, 8, 6, 4), TIMBER)
    edge = WHEEL_W / 2
    if near(1):
        for i in range(of(24, 16)):                                   # the floats, boards the stream pushes
            a = math.tau * i / of(24, 16)
            c, s = math.cos(a), math.sin(a)
            timber(m, (0.0, (WHEEL_R - 0.95) * c, (WHEEL_R - 0.95) * s), (0.0, WHEEL_R * c, WHEEL_R * s), WHEEL_W, 0.1, "slate")
    elif near(2):
        hoop(m, -edge, edge, WHEEL_R - 0.7, WHEEL_R - 0.1, sides, "slate")
    for x in (-edge + 0.14, edge - 0.14):
        hoop(m, x - 0.11, x + 0.11, WHEEL_R - 0.6, WHEEL_R - 0.15, sides, TIMBER)
        if near(1):
            for i in range(of(8, 6)):
                a = math.tau * i / of(8, 6)
                timber(m, (x, 0.3 * math.cos(a), 0.3 * math.sin(a)), (x, (WHEEL_R - 0.5) * math.cos(a), (WHEEL_R - 0.5) * math.sin(a)), 0.2, 0.3, TIMBER)
        else:
            for a in (0.25 * math.pi, 0.75 * math.pi):                # from far one cross of two planks
                end = np.array((0.0, (WHEEL_R - 0.5) * math.cos(a), (WHEEL_R - 0.5) * math.sin(a)))
                timber(m, (x, 0.0, 0.0) - end, (x, 0.0, 0.0) + end, 0.2, 0.36, TIMBER)


def along_z(o):
    """A surface built with its axle along x, turned so that the axle lies along z, and set at AXLE."""
    turn = np.array(((0.0, 0.0, -1.0), (0.0, 1.0, 0.0), (1.0, 0.0, 0.0)))
    out = dict(o, p=(np.array(o["p"]) @ turn.T + AXLE).tolist(), n=(np.array(o["n"]) @ turn.T).tolist())
    if "t" in o:
        t = np.array(o["t"])
        out["t"] = np.concatenate((t[:, :3] @ turn.T, t[:, 3:]), 1).tolist()
    return out


def built(at):
    """The mill at one level: its roof, wall and window surfaces, and the wheel."""
    under, hall, wood, doors, wheel = bp.Mason(), bp.Mason(), bp.Mason(), bp.Mason(), bp.Mason()
    stone(under)
    stair(under)
    house(hall)
    joinery(wood, doors)
    turning(wheel)
    kit = hh.MERCHANTS
    tiles = hh.lay(hall.out["slate"], bp.TILE_M["slate"], *kit["tile"])
    oak = hh.lay(hh.join(under.out[TIMBER], hall.out[TIMBER]), bp.TILE_M[TIMBER], *kit["beam"], grain=True)
    light_oak = hh.lay(wood.out[TIMBER], bp.TILE_M[TIMBER], *kit["plank"], grain=True)
    boards = hh.lay(doors.out[TIMBER], bp.TILE_M[TIMBER], *kit["boards"])
    daub = hh.lay(hall.out["stone"], bp.TILE_M["stone"], *kit["daub"])
    rock = hh.lay(under.out["stone"], bp.TILE_M["stone"], *kit["stone"])
    turns = hh.join(hh.lay(wheel.out[TIMBER], bp.TILE_M[TIMBER], *kit["beam"], grain=True),
        hh.lay(wheel.out["slate"], bp.TILE_M["slate"], *kit["plank"], grain=True))
    return {"roof": tiles, "wall": hh.join(daub, oak, light_oak, boards, rock), "window": hall.out["glass"], "wheel": along_z(turns)}


def main():
    hh.write(NAME, "tools/map3d/watermill", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None, origin=(0.0, 0.0, 0.0))


if __name__ == "__main__":
    main()
