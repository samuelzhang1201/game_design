#!/usr/bin/env python3
"""Builds the shipwright's yard of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/shipyard/build_shipyard.py [out.glb]

In metres, twice life size: +x to the water, y 0 the yard's ground. A paved yard on a wall that goes
down to FOOT, so that it stands on a sloping shore, and before it the slip that runs down into the
water. On the slip a merchant ship is building as one was about 1450: keel, stem and sternpost stand
on blocks, the frames are up, ribbands hold them, the planking has reached the turn of the bilge,
shores prop her on both sides and a staging of poles stands along one. She goes into the water stern
first. Sheerlegs stand over her, a frame in their tackle. Along the yard's side the sawyers' open
shed under tiles, its end boarded up for the loft where the moulds are kept; round it logs, sawn
planks in a stack, a sawing trestle, a pitch pot on its hearth.

Everything is built with the water towards -x, as the ship's lines have their bow at +x
(ships/ship_parts.py), and turned about at the end. The file holds the yard four times, its four
levels of detail (palaces/hand_house.py), one surface each: wall, laid on the merchants' atlas
(assets/3D/buildings/town_kit/) and bound in scenes/models/buildings/shipyard.tscn.
"""
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "piers"))
import cliff_parts as cp  # noqa: E402
import pier_parts as pp  # noqa: E402
import ship_parts as sp  # noqa: E402
from pier_parts import DARK, GOLD, IRON, OAK, STONE, bp, chance, hh  # noqa: E402
from hand_house import block, near, of, timber  # noqa: E402
from ship_parts import curve  # noqa: E402

NAME = "shipyard"
FOOT = -18.0                  # the bottom of its walls, as under the houses
YARD = (-13.0, 19.0, -18.0, 11.0)       # x, z of the paved ground
SLIP = (-26.0, 5.2)           # where the slip ends in the water, and half its breadth
FALL = 0.055                  # the ship's keel and the ways fall towards the water
KEEL = 1.5
NEW = (1.0, 0.95, 0.84)       # new-sawn oak, paler than what has weathered
UP = 0.5                      # how far up the frames the planking has come


def ground(x):
    """The slip's height: level in the yard, then down into the water."""
    return 0.0 if x > YARD[0] else (x - YARD[0]) * 0.2


def lines():
    return sp.Lines(keel=curve([(-1, KEEL), (-0.5, KEEL), (0.7, KEEL), (1, KEEL + 0.3)]),
        sheer=curve([(-1, 8.6), (-0.6, 7.3), (-0.1, 6.4), (0.4, 6.7), (0.8, 8.0), (1, 9.0)]),
        bow=curve([(KEEL, 8.6), (4.0, 10.2), (9.0, 12.0)]),
        stern=curve([(KEEL, -9.8), (8.6, -11.4)]),
        breadth=curve([(-1, 0.0), (-0.9, 1.7), (-0.6, 3.4), (-0.1, 4.2), (0.4, 4.0), (0.8, 2.2), (1, 0.0)]),
        full=curve([(-1, 1.0), (-0.7, 1.5), (-0.2, 2.6), (0.3, 2.5), (0.75, 1.5), (1, 1.0)]))


class Planked(sp.Lines):
    """The part of a hull that has its planks: the same skin, its rail at the share UP of the frames."""

    def __init__(self, whole):
        super().__init__(whole.keel, lambda u: whole.height(u, UP), whole.bow, whole.stern, whole.breadth, whole.full)
        self.whole = whole

    def height(self, u, t):
        return self.whole.height(u, UP * t)

    def half(self, u, y):
        return self.whole.half(u, y)


def fallen(o):
    """The ship's pieces, let down towards the water by FALL."""
    return dict(o, p=[[x, y + x * FALL, z] for x, y, z in o["p"]])


def ship(yard):
    """The ship on the stocks: skin, frames, ribbands, posts."""
    shape, frames, posts = lines(), bp.Mason(), bp.Mason()
    if near(1):
        us = of(np.linspace(-1, 1, 19), np.linspace(-1, 1, 13))
    else:
        us = of((), (), np.linspace(-1, 1, 7), (-1, -0.45, 0.35, 1))
    hull = sp.Hull(Planked(shape), us, of(6, 4, 1, 1), 0.07 if near(1) else 0.0, lambda u: shape.height(u, UP * 0.5), thick=0.2,
        wood="gold", inside="gold", tone=NEW, rail=(0.02, 0.1), planks=of(3, 2, 1, 1), far=not near(1))
    n = of(6, 4, 2, 1)
    for i, u in enumerate(np.linspace(-0.86, 0.86, of(17, 11, 7, 3))):
        t = np.linspace(UP * (0.55 if near(1) else 0.9), 1.0 + 0.03 * chance(i, 2.2), n + 1)
        for s in (-1, 1):
            pts = [shape.at(u, min(shape.height(u, min(k, 1.0)), shape.sheer(u)) + max(k - 1.0, 0.0) * 9.0, s, -0.2) for k in t]
            for a, b in zip(pts, pts[1:]):
                own = bp.Mason()
                timber(own, a, b, 0.34 if near(2) else 0.6, 0.36, GOLD)
                pp.merge(frames, own)
        if near(1) and i % 3 == 1:                          # a cross beam that holds the frames apart
            y = shape.sheer(u) - 0.7
            timber(frames, shape.at(u, y, -1, 0.25), shape.at(u, y, 1, 0.25), 0.3, 0.34, GOLD)
    if near(2):
        for share in of((0.68, 0.9), (0.68, 0.9), (0.85,)):  # the ribbands
            for s in (-1, 1):
                pts = [shape.at(u, shape.height(u, share), s, 0.08) for u in np.linspace(-0.97, 0.97, of(11, 7, 4))]
                for a, b in zip(pts, pts[1:]):
                    timber(frames, a, b, 0.14, 0.3, OAK)
        k = of(6, 4, 2)
        sp.post(posts, [(shape.bow(y), y) for y in np.linspace(KEEL, 9.0, k + 1)] + [(12.4, 9.8)], 0.35, 0.35, 0.5, GOLD)
        sp.post(posts, [(shape.stern(y), y) for y in np.linspace(9.3, KEEL, k)], 0.35, 0.35, 0.5, GOLD)
        timber(posts, (-10.1, KEEL - 0.2, 0.0), (8.9, KEEL - 0.2, 0.0), 0.5, 0.5, GOLD)
    skin = [fallen(o) for o in hull.skin]
    yard.more += skin
    for m in (frames, posts):
        for k in m.out:
            m.out[k] = fallen(m.out[k])
        yard.boards(m, NEW, "gold")


def slipway(yard):
    """The ways she stands and slides on, the blocks, the shores and the staging."""
    m = yard.wood
    x0 = SLIP[0]
    if near(2):
        for s in (-1, 1):
            timber(m, (15.0, 0.3, s * 1.7), (YARD[0], 0.3, s * 1.7), 0.5, 0.5, DARK)
            timber(m, (YARD[0], 0.3, s * 1.7), (x0 + 0.5, ground(x0 + 0.5) + 0.3, s * 1.7), 0.5, 0.5, DARK)
        for x in np.arange(x0 + 2.0, 15.0, of(2.6, 4.0, 9.0)):
            timber(m, (x, ground(x) + 0.12, -3.0), (x, ground(x) + 0.12, 3.0), 0.5, 0.3, OAK)
        for x in np.linspace(-8.6, 7.6, of(7, 5, 3)):
            block(m, x - 0.35, x + 0.35, 0.0, KEEL - 0.4 + x * FALL, -0.6, 0.6, OAK)
    if not near(1):
        return
    shape = lines()
    for s in (-1, 1):
        for u in of((-0.72, -0.4, -0.08, 0.24, 0.56), (-0.6, 0.0, 0.5)):
            p = shape.at(u, shape.height(u, UP * 1.02), s, 0.1)
            p[1] += p[0] * FALL
            timber(m, (p[0], ground(p[0]), s * (abs(p[2]) + 2.6)), p, 0.28, 0.28, OAK)
    z0, z1, xs = 5.6, 7.4, of(np.linspace(-10.4, 1.6, 4), np.linspace(-10.4, 1.6, 3))      # it ends before the sheerlegs' foot
    for x in xs:                                           # the staging: poles, putlogs, two walks of boards
        for z in (z0, z1):
            timber(m, (x, 0.0, z), (x, 7.4, z), 0.24, 0.24, DARK)
        for y in (2.9, 5.5):
            timber(m, (x, y, z0 - 0.4), (x, y, z1 + 0.4), 0.2, 0.2, DARK)
    for y in (3.0, 5.6):
        own = bp.Mason()
        for z in of((5.95, 6.5, 7.05), (6.5,)):
            block(own, -11.2, 2.4, y, y + 0.12, z - (0.24 if near(0) else 0.8), z + (0.24 if near(0) else 0.8), GOLD)
        yard.boards(own, (0.8, 0.78, 0.74), "gold")
    for a, b in ((0, 1), (len(xs) - 1, len(xs) - 2)):
        timber(m, (xs[a], 0.2, z1 + 0.15), (xs[b], 5.4, z1 + 0.15), 0.18, 0.18, OAK)
    if near(0):
        for x in (-4.9, -3.9):                              # the ladder up to its boards
            timber(m, (x, 0.0, 9.0), (x, 6.8, 7.5), 0.16, 0.16, OAK)
        for i in range(10):
            y = 0.6 + i * 0.62
            timber(m, (-4.9, y, 9.0 - y * 0.22), (-3.9, y, 9.0 - y * 0.22), 0.1, 0.1, GOLD)


def sheers(yard):
    """Two spars lashed at their heads over the ship, and a frame hanging in the tackle."""
    m, top = yard.wood, np.array((1.5, 19.0, 0.0))
    n = of(8, 6, 4, 3)
    for s in of((-1, 1), (-1, 1), (-1, 1), (-1,)):
        sp.spar(m, (4.6, 0.0, s * 8.9 if s < 0 else 10.0), top + (0.0, 0.9, -s * 0.5), 0.34, 0.24, n, OAK)
    if not near(1):
        return
    sp.rope(m, top, (17.6, 0.3, 0.0), 0.12)
    sp.rope(m, top, (-12.4, 0.2, -8.0), 0.12)
    for x, z in ((17.6, 0.0), (-12.4, -8.0)):               # the stakes that hold the stays
        timber(m, (x, 0.0, z), (x, 1.0, z), 0.36, 0.36, DARK)
    timber(m, top + (0.0, -1.3, 0.0), top + (0.0, -0.4, 0.0), 0.4, 0.5, DARK)
    sp.rope(m, top + (0.0, -1.2, 0.0), top + (0.0, -5.6, 0.0), 0.12)
    timber(m, top + (0.0, -6.3, 0.0), top + (0.0, -5.5, 0.0), 0.36, 0.44, DARK)
    own = bp.Mason()
    arc = [(z, 12.7 - 0.09 * z * z) for z in np.linspace(-3.2, 3.2, of(6, 4))]
    for (za, ya), (zb, yb) in zip(arc, arc[1:]):
        timber(own, (1.5, ya, za), (1.5, yb, zb), 0.3, 0.4, GOLD)
    yard.boards(own, NEW, "gold")


def shed(yard):
    """The sawyers' shed along the yard's side: open bays, and the boarded loft at its landward end."""
    m = yard.wood
    x0, x1, xl, z0, z1, eave, ridge = -10.0, 17.0, 7.5, -17.2, -10.2, 4.6, 8.9
    zm, over = (z0 + z1) / 2, 0.7
    drop = (ridge - eave) / (zm - z0) * over
    for s, z in ((-1, z0), (1, z1)):
        edge = z + s * over
        yard.tiles.solid(cp.TILE, [[(x, ridge, zm), (x, eave - drop, edge), (x, eave - drop - 0.28, edge), (x, ridge - 0.28, zm)] for x in (x0 - over, x1 + over)])
    boards = bp.Mason()                                    # the loft's walls
    boards.solid(GOLD, [[(x, 0.0, z0 + 0.1), (x, 0.0, z1 - 0.1), (x, eave, z1 - 0.1), (x, ridge - 0.3, zm), (x, eave, z0 + 0.1)] for x in (xl, x1)])
    yard.boards(boards, (0.72, 0.7, 0.68), "boards")
    if not near(2):
        return
    for x in np.linspace(x0, x1, of(7, 7, 4)):
        for z in (z0, z1):
            timber(m, (x, 0.0, z), (x, eave - 0.6, z), 0.42, 0.42, DARK)
        if near(1):
            timber(m, (x, eave - 0.6, z0), (x, eave - 0.6, z1), 0.32, 0.4, DARK)
            if x < xl:
                for s in (-1, 1):
                    timber(m, (x, eave - 0.1, zm + s * 3.4), (x, ridge - 0.45, zm), 0.26, 0.3, DARK)
                    timber(m, (x, eave - 1.6, zm + s * 3.45), (x, eave - 0.3, zm + s * 2.2), 0.22, 0.24, DARK)
    for z in (z0, z1):
        timber(m, (x0 - 0.4, eave - 0.55, z), (x1 + 0.4, eave - 0.55, z), 0.36, 0.42, DARK)
    if not near(1):
        return
    if near(0):                                            # door and shutters of the loft
        block(m, 10.2, 12.2, 0.0, 3.5, z1 - 0.2, z1 + 0.06, DARK)
        for x in (14.6,):
            block(m, x - 0.7, x + 0.7, 1.7, 3.2, z1 - 0.2, z1 + 0.08, DARK)
        block(m, x1 - 0.1, x1 + 0.1, 5.0, 6.6, zm - 0.8, zm + 0.8, DARK)
    for x in (-7.0, -1.2):                                 # the sawing trestle, a balk on it half sawn
        for s in (-1, 1):
            timber(m, (x, 0.0, zm + s * 1.3), (x, 2.7, zm + s * 0.2), 0.26, 0.26, DARK)
        timber(m, (x, 2.5, zm - 1.0), (x, 2.5, zm + 1.0), 0.3, 0.3, DARK)
    own = bp.Mason()
    block(own, -8.6, 0.6, 2.7, 3.4, zm - 0.45, zm + 0.45, GOLD)
    yard.boards(own, NEW, "gold")
    if near(0):
        timber(m, (-3.6, 0.8, zm), (-3.6, 4.9, zm), 0.05, 0.4, IRON)
        for y in (0.8, 4.9):
            timber(m, (-3.6, y, zm - 0.5), (-3.6, y, zm + 0.5), 0.1, 0.1, OAK)


def stores(yard):
    """Logs, sawn planks, the pitch pot, barrels of tar."""
    m = yard.wood
    if near(2):
        r = 0.62
        for i, (z, y) in enumerate(((-7.9, r), (-6.6, r), (-5.3, r), (-7.25, r * 2.7), (-5.95, r * 2.7)) if near(1) else ((-6.6, r * 1.4),)):
            a = 9.8 + 0.6 * chance(i, 1.1)
            sp.spar(m, (a, y, z), (a + 7.2, y, z), r if near(1) else r * 2, (r if near(1) else r * 2) * 0.9, of(8, 6, 5), OAK)
        planks = bp.Mason()
        for i in range(of(5, 3, 1)):
            t = of(0.26, 0.44, 1.3)
            y = 0.1 + i * (t + of(0.08, 0.1, 0.0))
            block(planks, 11.4 + 0.3 * chance(i, 3.0), 18.2, y, y + t, 6.6, 9.6, GOLD)
        yard.boards(planks, NEW, "gold")
    if near(1):
        for x, z in ((-11.4, -8.8), (-10.2, -9.2), (-11.0, -7.6)):
            pp.barrel(m, x, z)
        x, z = -11.2, 7.6                                   # the hearth and the pot
        own = bp.Mason()
        bp.lathe(own, x, z, [(1.25, 0.0), (1.15, 1.1), (0.75, 1.1), (0.7, 0.4)], of(9, 6), STONE, smooth=False)
        pp.merge(yard.stone, own)
        bp.lathe(m, x, z, [(0.35, 0.95), (0.8, 1.2), (0.85, 1.75), (0.7, 1.9)], of(9, 6), IRON)
    if near(0):
        pp.crate(m, 8.2, 9.4, turn=18.0)
        pp.coil(m, -12.0, 4.6)


def pavement(yard):
    """The yard's ground on its wall, and the slip that runs down before it."""
    x0, x1, z0, z1 = YARD
    pp.quay_wall(yard, [(x0, z0), (x1, z0), (x1, z1), (x0, z1)], FOOT, batter=0.0)
    a, half = SLIP
    own = bp.Mason()
    cp.slab(own, (x0, 0.0, 0.0), (a, ground(a), 0.0), half * 2, FOOT, 0.0, shade=0.94)
    pp.merge(yard.stone, pp.shown(own, lambda n: n[1] < -0.5))


def about(o):
    """Turned about the upright, so that the water lies towards +x."""
    turn = lambda rows: [[-v[0], v[1], -v[2]] + list(v[3:]) for v in rows]
    return dict(o, p=turn(o["p"]), n=turn(o["n"]), t=turn(o["t"]))


def built(at):
    yard = cp.Works()
    for part in (pavement, slipway, ship, sheers, shed, stores):
        part(yard)
    return {"wall": about(yard.surface())}


def main():
    hh.write(NAME, "tools/map3d/shipyard", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None, origin=(0.0, 0.0, 0.0))


if __name__ == "__main__":
    main()
