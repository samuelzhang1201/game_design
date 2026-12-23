#!/usr/bin/env python3
"""The small things of a farmyard on the 3D map, built by hand: a haystack, a hay cart, a woodpile.

  python3 tools/map3d/farm_things/build_farm_things.py [name ...]
  python3 tools/map3d/farm_things/build_farm_things.py --out <folder> [name ...]

Hundreds of each stand on the map, so each is small (under 800 triangles near, under 100 on its
last level) and all three are laid on the strip the barns' atlas shares with every town kit atlas
(assets/3D/buildings/town_kit/): its oak for timber and logs, its palest oak for hay, its boards,
its stone. One kind of surface, `wall`, bound in scenes/models/buildings/<name>.tscn to the one
material the three share (assets/3D/buildings/farm_things/farm_things.tres). No picture of the
strip is hay, so that material lifts the palest oak to straw (its albedo_color, over 1) and takes
the vertex colour: hay is left white, and everything else is dyed back by as much (`REST`).

  * haystack: a round rick under a thatched cone, on a round stone base, a ladder against it;
  * hay_cart: a two-wheeled cart loaded with hay, its shafts on the ground, the bed on a prop;
  * woodpile: round logs stacked between four stakes on two bearers, under a board cover.

Each is built four times, with less on it each time (palaces/hand_house.py). Like a house, each
stands on a footing that reaches under the steepest plot: the rick's base, and a stone pad under
the cart and the pile, level with their highest ground.
"""
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import build_palaces as bp  # noqa: E402
import hand_house as hh  # noqa: E402
from hand_house import TIMBER, Kit, block, hoop, near, of, round_x, timber  # noqa: E402

FOOT = -18.0                  # the bottom of every footing, as under the houses
STRAW = (1.7, 1.7, 1.38)      # farm_things.tres's albedo_color, as written there: the palest oak as straw
# Timber and stone as their pictures are. The file's colour is sRGB and the shader multiplies in
# linear light, so what a vertex colour has to undo is the colour's linear value.
REST = tuple(((v + 0.055) / 1.055) ** -2.4 for v in STRAW)
EARTH = (1.5, 1.05, 0.62)     # a pad's stone as trodden earth


def haystack(k, h):
    """A round rick: the hay's wall leaning out, its thatch a cone that overhangs it."""
    sides = of(14, 12, 8, 6)
    bp.lathe(k.rock, 0.0, 0.0, [(3.5, FOOT), (3.5, 0.35)], sides, "stone")
    bp.lathe(h.straw, 0.0, 0.0, [(3.3, 0.35), (3.95, 3.0), (4.0, 4.5)], sides, TIMBER)
    bp.lathe(h.straw, 0.0, 0.0, [(4.35, 4.2), (2.3, 7.2), (0.35, 8.9)], sides, TIMBER)
    if near(1):
        bp.pyramid(h.straw, 0.0, 0.0, 0.45, 8.7, 9.6, TIMBER)         # the knot the thatch is tied in
    if near(0):                                                       # a ladder against it
        foot, head = np.array((0.0, 0.0, 5.3)), np.array((0.0, 5.3, 3.6))
        for s in (-1, 1):
            timber(k.oak, foot + (s * 0.45, 0.0, 0.0), head + (s * 0.45, 0.0, 0.0), 0.12, 0.14)
        for i in range(1, 7):
            at = foot + (head - foot) * i / 7.0
            timber(k.pale, at - (0.5, 0.0, 0.0), at + (0.5, 0.0, 0.0), 0.09, 0.09)


def wheels(k, track, r):
    """The cart's two wheels and their axle, built about the axle's middle, the axle along x."""
    if near(2):
        round_x(k.oak, -track - 0.28, track + 0.28, 0.14, 4, TIMBER)
    for x in (-track, track):
        if not near(1):                                               # from far a wheel is a disc
            round_x(k.oak, x - 0.13, x + 0.13, r, of(8, 8, 8, 6), TIMBER)
            continue
        hoop(k.oak, x - 0.13, x + 0.13, r - 0.26, r, of(12, 10), TIMBER)
        round_x(k.oak, x - 0.3, x + 0.3, 0.27, 6, TIMBER)
        for i in range(of(6, 4)):
            a = math.tau * i / of(6, 4)
            c, s = math.cos(a), math.sin(a)
            timber(k.pale, (x, 0.24 * c, 0.24 * s), (x, (r - 0.24) * c, (r - 0.24) * s), 0.14, 0.14)


def hay_cart(k, h):
    """A two-wheeled cart, its length along z and its shafts towards +z, loaded with hay."""
    block(k.daub, -2.1, 2.1, FOOT, 0.0, -3.4, 6.2, "stone")
    if near(2):
        block(k.pale, -1.25, 1.25, 1.5, 1.75, -3.0, 3.0)
    load = ((1.2, 2.9, 1.75), (1.85, 3.3, 2.7), (1.7, 3.0, 3.9), (0.9, 1.8, 4.7))
    if not near(2):                                                   # from far the load has one ring less
        load = (load[0], load[1], load[3])
    count = of(10, 8, 8, 6)
    ring = lambda rx, rz, y: [(rx * math.cos(math.tau * i / count), y, rz * math.sin(math.tau * i / count)) for i in range(count)]
    h.straw.solid(TIMBER, [ring(*row) for row in load], smooth=True)
    for s in (-1, 1):
        if near(2):
            timber(k.oak, (s * 1.0, 1.62, 2.9), (s * 0.8, 0.18, 6.0), 0.18, 0.2)                 # a shaft, its end on the ground
            timber(k.oak, (s * 1.7, 3.0, -3.1), (s * 1.7, 3.0, 3.1), 0.14, 0.14)                 # the side's top rail
        if near(1):
            for i in range(of(5, 3)):
                z = -2.8 + 5.6 * i / (of(5, 3) - 1)
                timber(k.pale, (s * 1.25, 1.7, z), (s * 1.7, 3.0, z), 0.1, 0.1)
    if near(1):
        timber(k.oak, (0.0, 1.5, 2.7), (0.0, 0.05, 3.1), 0.14, 0.14)                             # the prop the bed rests on


def woodpile(k, _h):
    """Round logs along x between four stakes, on two bearers, under a board cover."""
    block(k.daub, -3.3, 3.3, FOOT, 0.0, -1.45, 1.45, "stone")
    if not near(2):                                                   # from far the logs are one block
        block(k.oak, -3.1, 3.1, 0.0, 3.4, -1.05, 1.05)
    else:
        for x in (-2.0, 2.0):
            block(k.oak, x - 0.15, x + 0.15, 0.0, 0.3, -1.2, 1.2)
        for row in range(5):
            places = (-0.74, 0.0, 0.74) if row % 2 == 0 else (-0.37, 0.37)
            for j, z in enumerate(places):
                shift = 0.22 * ((row * 3 + j * 5) % 3 - 1)            # no two ends in a line
                m = k.oak if (row + j) % 3 else k.pale
                round_x(m, -3.0 + shift, 3.0 + shift, 0.36, of(6, 6, 4), TIMBER, at=(0.0, 0.66 + row * 0.62, z))
        if near(1):
            for x in (-2.5, 2.5):
                for z in (-1.22, 1.22):
                    timber(k.oak, (x, 0.0, z), (x, 3.75, z), 0.16, 0.16)
    lid = [(-1.4, 3.92), (1.4, 3.55), (1.4, 3.67), (-1.4, 4.04)]
    k.boards.solid(TIMBER, [[(x, y, z) for z, y in lid] for x in (-3.3, 3.3)])


def laid(k, at=(0.0, 0.0, 0.0)):
    """A kit's masons as one laid surface, set down at `at`: its stone and timber dyed back to
    their pictures, and its daub, which is a pad here, to earth."""
    def one(o, rect, rgb, **how):
        o = hh.lay(o, bp.TILE_M["stone" if "stone" in how else TIMBER], *rect, **{n: v for n, v in how.items() if n != "stone"})
        return hh.dyed(dict(o, p=(np.array(o["p"]).reshape(-1, 3) + at).tolist()), rgb)
    kit = hh.MERCHANTS
    earth = tuple(a * b for a, b in zip(REST, EARTH))
    return hh.join(one(k.rock.out["stone"], kit["stone"][:2], REST, stone=True),
        one(k.daub.out["stone"], kit["stone"][:2], earth, stone=True),
        one(k.oak.out[TIMBER], kit["beam"], REST, grain=True),
        one(k.pale.out[TIMBER], kit["plank"], REST, grain=True),
        one(k.boards.out[TIMBER], kit["boards"][:2], REST),
        one(k.straw.out[TIMBER], kit["pale_oak"], (1.0, 1.0, 1.0), grain=True))


def built(name):
    """The thing at each of its levels: one kind of surface, `wall`."""
    def at(_level):
        k, h = Kit(), Kit()
        THINGS[name](k, h)
        parts = [laid(k), laid(h)]
        if name == "hay_cart":
            w = Kit()
            wheels(w, 1.75, 1.3)
            parts.append(laid(w, (0.0, 1.3, -0.2)))
        return {"wall": hh.join(*parts)}
    return hh.levels(at)


THINGS = {"haystack": haystack, "hay_cart": hay_cart, "woodpile": woodpile}


def main():
    names = sys.argv[1:]
    out = names[1] if names[:1] == ["--out"] else None
    for name in names[2 if out else 0:] or THINGS:
        hh.write(name, "tools/map3d/farm_things", built(name), os.path.join(out, name + ".glb") if out else None)


if __name__ == "__main__":
    main()
