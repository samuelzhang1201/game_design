#!/usr/bin/env python3
"""Builds the market hall of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/market_hall/build_market_hall.py [out.glb]

In metres, twice life size like the houses: x to the right, y up, z towards its front, the ground at
0. Two rows of oak posts on stone pads, and one more post in the middle of each gable end, carry one
framed room under a long tiled roof; the ground floor is open on all four sides, with room for
stalls, and a stair goes up inside the last bay. Every piece is a closed solid (`Mason.solid`), and
the pieces stand in one another.

The file holds the hall four times, each time with less on it: its four levels of detail
(palaces/hand_house.py). Three kinds of surface, bound in scenes/models/buildings/market_hall.tscn,
all from the merchants' atlas (assets/3D/buildings/town_kit/) but the glass:

  * roof: its red tiles;
  * wall: its dark oak for the frame, its lighter oak for the stair and the dormers, its daub
    between the studs, its stone under the posts;
  * window: the town's glass, by the metre; each window's vertex colour is its own number.

Three masons build it, so that each timber and each stone gets its own picture: `under` the room
(stone and dark oak), the `room` itself (daub, dark oak, tiles, glass), and the `joinery` (lighter oak).
"""
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import build_palaces as bp  # noqa: E402
import hand_house as hh  # noqa: E402
from build_palaces import Face  # noqa: E402
from hand_house import near, of  # noqa: E402

NAME = "market_hall"
FOOT = -18.0                  # the footing's bottom, as under the houses
L, D = 15.0, 8.0              # half the length and half the depth of the room
PAVING = 0.3
POSTS_X = (-14.0, -8.4, -2.8, 2.8, 8.4, 14.0)
ROWS_Z = (-7.0, 7.0)          # the two rows of posts; the gable ends have one more post between them
POST = 0.42                   # half a post's side
BEAM, JOIST = 7.0, 7.8        # the underside of the beams on the posts; of the joists across them
ROOM = 8.4                    # the room's floor
EAVE, APEX = 14.2, 21.4
RISE = (APEX - EAVE) / D
BAYS = (-11.2, -5.6, 0.0, 5.6, 11.2)
SILL, LIGHT_W, LIGHT_TALL = 10.2, 2.4, 2.3
TIMBER = "door"               # the mason's surface that timber is laid on


def block(m, x0, x1, y0, y1, z0, z1, surface=TIMBER):
    m.solid(surface, [[(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)] for y in (y0, y1)])


def brace(m, x, z, toward, reach, y0, y1):
    """A curved brace from a post at (x, y0, z) up to the beam `reach` away along `toward` (x, z)."""
    steps = of(4, 2, 2, 2)
    toward = np.array([toward[0], 0.0, toward[1]], float)
    side = np.cross([0.0, 1.0, 0.0], toward) * 0.16
    rings = []
    for i in range(steps + 1):
        a = 0.5 * math.pi * i / steps
        at = np.array([x, y0, z]) + toward * (POST * 0.6 + reach * (1.0 - math.cos(a))) + np.array([0.0, (y1 - y0) * math.sin(a), 0.0])
        slope = toward * reach * math.sin(a) + np.array([0.0, (y1 - y0) * math.cos(a), 0.0])
        slope /= np.linalg.norm(slope)
        thick = np.cross(side, slope) / 0.16 * 0.22
        rings.append([at - thick - side, at + thick - side, at + thick + side, at - thick + side])
    m.solid(TIMBER, rings)


def floor(m):
    """The paving, the posts on their pads, the beams, the joists and the braces under the room."""
    block(m, -L - 0.4, L + 0.4, FOOT, PAVING, -D - 0.4, D + 0.4, "stone")
    posts = [(x, z) for x in POSTS_X for z in ROWS_Z] + [(x, 0.0) for x in (POSTS_X[0], POSTS_X[-1])]
    for x, z in posts:
        if near(1):
            block(m, x - 0.7, x + 0.7, PAVING - 0.1, 1.3, z - 0.7, z + 0.7, "stone")
        block(m, x - POST, x + POST, 1.2 if near(1) else PAVING - 0.1, BEAM, z - POST, z + POST)
    for x in POSTS_X:
        if near(2) or x in (POSTS_X[0], POSTS_X[-1]):                 # a joist across; the two end ones lie on three posts
            block(m, x - 0.36, x + 0.36, JOIST, ROOM, -D, D)
    for z in ROWS_Z:
        block(m, POSTS_X[0] - POST, POSTS_X[-1] + POST, BEAM, JOIST if near(2) else ROOM, z - 0.36, z + 0.36)
    if not near(1):
        return
    for x in POSTS_X:
        for z, s in ((ROWS_Z[0], 1.0), (ROWS_Z[-1], -1.0)):
            brace(m, x, z, (0.0, s), 2.0, 4.6, JOIST)
    for x in (POSTS_X[0], POSTS_X[-1]):
        for s in (-1.0, 1.0):
            brace(m, x, 0.0, (0.0, s), 2.0, 4.6, JOIST)
    for z in ROWS_Z:
        for i, x in enumerate(POSTS_X):
            for s in ((1.0,) if i == 0 else (-1.0,) if i == len(POSTS_X) - 1 else (-1.0, 1.0)):
                brace(m, x, z, (s, 0.0), 1.9, 4.6, BEAM)


def light(m, f, u, sill, w, tall):
    """One window, made once: three lights in an oak frame."""
    f.box(m, u - w / 2, u + w / 2, sill, sill + tall, -0.2, 0.05, "glass", shade=hh.lamp(f.p(u, sill, 0.0)))
    if not near(1):
        return
    bars = [(-w / 2 - 0.22, -w / 2), (w / 2, w / 2 + 0.22)]
    if near(0):
        bars += [(-w / 6 - 0.07, -w / 6 + 0.07), (w / 6 - 0.07, w / 6 + 0.07)]
    for a, b in bars:
        f.box(m, u + a, u + b, sill, sill + tall, -0.1, 0.2, TIMBER)
    f.box(m, u - w / 2 - 0.22, u + w / 2 + 0.22, sill + tall, sill + tall + 0.24, -0.1, 0.24, TIMBER)
    f.box(m, u - w / 2 - 0.3, u + w / 2 + 0.3, sill - 0.26, sill, -0.1, 0.34, TIMBER, head=0.1)


def frame(m, f, half, windows, step=1.4):
    """A wall's timbers: the beam it stands on, the plate under the eave, a rail and the studs."""
    f.box(m, -half - 0.1, half + 0.1, ROOM - 0.1, ROOM + 0.6, -0.2, 0.22, TIMBER)
    if near(2):
        f.box(m, -half - 0.1, half + 0.1, EAVE - 0.5, EAVE, -0.2, 0.2, TIMBER)
    if near(1):
        f.box(m, -half, half, SILL - 0.75, SILL - 0.5, -0.2, 0.14, TIMBER)
    count = round(2 * half / step)
    for i in range(count + 1):
        corner = i in (0, count)
        u = -half + 0.25 + i * (2 * half - 0.5) / count
        if not near(1 if not corner else 2) or any(abs(u - c) < LIGHT_W / 2 + 0.3 for c in windows):
            continue
        wide = 0.4 if corner else 0.25
        f.box(m, u - wide, u + wide, ROOM + 0.5, EAVE - 0.4, -0.2, 0.2 if corner else 0.14, TIMBER)
    for c in windows:
        light(m, f, c, SILL, LIGHT_W, LIGHT_TALL)


def room(m):
    """The room on the joists, jettied past the posts, and its roof."""
    end = Face(L, 0.0, "+x")
    body = [(-D, ROOM), (D, ROOM), (D, EAVE), (0.0, APEX), (-D, EAVE)]
    m.solid("stone", [[end.p(a, b, o) for a, b in body] for o in (-2 * L, 0.0)])
    for s in (-1, 1):
        low, top = (s * (D + 0.9), EAVE - 0.9 * RISE + 0.35), (0.0, APEX + 0.5)
        slab = lambda o: [end.p(a, b, o) for a, b in (low, top, (top[0], top[1] - 0.55), (low[0], low[1] - 0.55))]
        m.solid("slate", [slab(-2 * L - 0.7), slab(0.7)])
    if near(1):
        end.box(m, -0.3, 0.3, APEX + 0.25, APEX + 0.6, -2 * L - 0.7, 0.7, "slate")
    for z, out in ((D, "+z"), (-D, "-z")):
        frame(m, Face(0.0, z, out), L, BAYS)
    for e in (end, Face(-L, 0.0, "-x")):
        frame(m, e, D, (-3.4, 3.4))
        if near(1):
            e.box(m, -D + 0.7, D - 0.7, EAVE - 0.1, EAVE + 0.5, -0.2, 0.2, TIMBER)        # the tie beam, its ends under the tiles
            e.box(m, -0.3, 0.3, EAVE + 0.4, APEX - 0.4, -0.2, 0.16, TIMBER)               # the king post
        for s in (-1, 1):
            if near(0):
                m.solid(TIMBER, [[e.p(s * a, b, o) for a, b in ((3.9, EAVE + 0.4), (4.5, EAVE + 0.4), (0.9, APEX - 2.6), (0.3, APEX - 2.6))] for o in (-0.2, 0.14)])
            if near(2):
                a, b = (s * (D + 0.9), EAVE - 0.9 * RISE - 0.2), (0.0, APEX - 0.05)        # the barge board under the verge
                m.solid(TIMBER, [[e.p(p[0], p[1] + h, o) for p, h in ((a, -0.5), (b, -0.5), (b, 0.0), (a, 0.0))] for o in (0.42, 0.7)])


def dormers(m):
    """One small gabled window in the middle of each slope."""
    foot, w, tall = 16.4, 2.6, 1.9
    for s, out in ((1, "+z"), (-1, "-z")):
        f = Face(0.0, s * (D - (foot - EAVE) / RISE + 0.5), out)
        f.box(m, -w / 2, w / 2, foot - 0.4, foot + tall, -3.0, 0.0, TIMBER)
        f.box(m, -w / 2 + 0.3, w / 2 - 0.3, foot + 0.2, foot + tall - 0.2, -0.2, 0.06, "glass", shade=hh.lamp(f.p(0.0, foot, 0.0)))
        gable = [(-w / 2 - 0.35, foot + tall - 0.15), (w / 2 + 0.35, foot + tall - 0.15), (0.0, foot + tall + 1.35)]
        m.solid("slate", [[f.p(a, b, o) for a, b in gable] for o in (-4.2, 0.4)])


def stair(m):
    """The stair to the room: one flight between two strings, inside the last bay at the back."""
    x0, x1, z0, z1 = 4.2, 12.4, -4.6, -2.4
    if not near(1):                                                   # from far one sloping board
        m.solid(TIMBER, [[(a, b, q) for a, b in ((x0, PAVING), (x0 + 0.8, PAVING), (x1 + 0.8, ROOM), (x1, ROOM))] for q in (z0, z1)])
        return
    steps = of(14, 7)
    for z in (z0, z1):
        string = [(x0, PAVING), (x0 + 0.8, PAVING), (x1 + 0.8, ROOM), (x1, ROOM)]
        m.solid(TIMBER, [[(a, b, q) for a, b in string] for q in (z - 0.12, z + 0.12)])
        if near(0):
            m.solid(TIMBER, [[(a, b + 2.1, q) for a, b in ((x0, PAVING), (x0, PAVING + 0.22), (x1, ROOM - 0.3), (x1, ROOM - 0.52))] for q in (z - 0.09, z + 0.09)])
            for x, y in ((x0 + 0.2, PAVING), ((x0 + x1) / 2, (PAVING + ROOM) / 2)):
                block(m, x - 0.1, x + 0.1, y, y + 2.2, z - 0.1, z + 0.1)
    for i in range(steps):
        x = x0 + 0.4 + (x1 - x0) * i / steps
        y = PAVING + (ROOM - PAVING) * (i + 1) / steps
        block(m, x, x + (x1 - x0) / steps + 0.1, y - 0.2, y, z0, z1)


def built(at):
    """The hall at one level: its roof, wall and window surfaces."""
    under, hall, joinery = bp.Mason(), bp.Mason(), bp.Mason()
    floor(under)
    room(hall)
    if near(2):
        dormers(joinery)
        stair(joinery)
    kit = hh.MERCHANTS
    tiles = hh.lay(hh.join(hall.out["slate"], joinery.out["slate"]), bp.TILE_M["slate"], *kit["tile"])
    oak = hh.lay(hh.join(under.out[TIMBER], hall.out[TIMBER]), bp.TILE_M[TIMBER], *kit["beam"], grain=True)
    light_oak = hh.lay(joinery.out[TIMBER], bp.TILE_M[TIMBER], *kit["plank"], grain=True)
    daub = hh.lay(hall.out["stone"], bp.TILE_M["stone"], *kit["daub"])
    stone = hh.lay(under.out["stone"], bp.TILE_M["stone"], *kit["stone"])
    return {"roof": tiles, "wall": hh.join(daub, oak, light_oak, stone), "window": hh.join(hall.out["glass"], joinery.out["glass"])}


def main():
    hh.write(NAME, "tools/map3d/market_hall", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None)


if __name__ == "__main__":
    main()
