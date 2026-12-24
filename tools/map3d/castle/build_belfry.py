#!/usr/bin/env python3
"""Builds the town belfry of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/castle/build_belfry.py [out.glb]

In metres, twice life size like the houses: x to the right, y up, z towards its front, the ground
at 0. The town's own tower, which strikes its hours and calls its watch: three storeys under a bell
stage of two pointed arches a side, open right through, the bells hung in an oak frame; over it a
battlement on corbels with a capped turret at each corner, and an eight-sided lantern under a
slate spire. The clock on the front has one hand, as clocks have about 1450. The proportions are
read off the Tripo model of the same tower.

The stone, the openings and the surfaces are stonework.py's. The file holds the tower four times,
each time with less on it: its four levels of detail (palaces/hand_house.py).
"""
import math
import sys

from stonework import (FOOT, PROUD, SHADED, WORN, Works, corner, jambs, merlon, pointed_head, slit, slit_dressing,  # noqa: I001
    string)
import build_palaces as bp
import hand_house as hh
from build_palaces import Face, lathe
from hand_house import block, near, of, round_x, shell, timber

NAME = "belfry"
HALF = 5.3                   # half the tower's side
STRINGS = (8.6, 16.2, 23.8)  # the storeys
BELLS, SPRING, STAGE = 24.2, 29.4, 33.8      # the bell stage: its floor, its arches' spring, its head
PIER, MULLION = 1.7, 0.45    # a corner pier's side; half the pier between two arches
WALK = 35.0
LANTERN, LANTERN_TOP, TIP = 2.9, 40.6, 53.0  # the lantern's radius and its head, the spire's tip
TURRET, TURRET_TOP, TURRET_TIP = 1.15, 39.4, 44.4
LANCET = (0.62, 2.6)         # a window's half width, its height to the spring
SIDES = ("+z", "+x", "-z", "-x")


def face(side, half=HALF):
    return Face(half if side == "+x" else -half if side == "-x" else 0.0, half if side == "+z" else -half if side == "-z" else 0.0, side)


def hole(u, sill, half, spring, deep=1.0):
    """A pointed opening's hole for `shell`."""
    return (u - half, u + half, sill, spring + 1.62 * half, deep)


def hood(w, f, u, sill, half, spring, wide):
    """The moulding round a pointed opening."""
    arch = [(-half, 0.0)] + [(a, b + spring - sill) for a, b in bp.pointed(2 * half, of(3, 2, 2, 1))] + [(half, 0.0)]
    bp.sweep(w.trim, f, arch, wide, PROUD + 0.14, u, sill, SHADED)


def lancet(w, f, u, sill):
    half, tall = LANCET
    spring = sill + tall
    back = -0.6 if near(2) else 0.05                                       # from far there is no opening
    f.box(w.trim, u - half, u + half, sill, spring + 1.62 * half, back - 0.15, back, "glass", shade=hh.lamp(f.p(u, sill, 0.0)))
    if near(2):
        pointed_head(w.trim, f, u, half, spring, spring + 1.62 * half, -0.5, -0.01, SHADED)
    jambs(w, f, u, half, sill, spring, 0.42)


def body(w):
    """The three storeys, their door, windows and clock."""
    half, tall = LANCET
    sides = []
    for side in SIDES:
        f = face(side)
        front = side == "+z"
        sills = (10.6,) if front else (3.4, 10.6, 18.2) if side == "-z" else (10.6, 18.2)
        holes = [hole(0.0, y, half, y + tall) for y in sills] if near(2) else []
        if near(2) and front:
            holes.append(hole(0.0, 0.4, 1.3, 3.5))
        if near(1) and side in ("+x", "-x"):
            holes.append(slit(0.0, 3.6, 2.6))
            slit_dressing(w, f, 0.0, 3.6, 2.6)
        sides.append((f.p, -HALF, HALF, holes))
        for y in sills:
            lancet(w, f, 0.0, y)
        for y in STRINGS if near(2) else ():
            string(w, f, -HALF - 0.26, HALF + 0.26, y, 0.26, 0.5)
        if near(2):
            f.box(w.trim, -HALF - 0.4, HALF + 0.4, FOOT, 1.3, -0.3, 0.4, head=0.35, shade=SHADED)
    shell(w.wall, sides, FOOT, STRINGS[2] + 0.1 if near(2) else WALK)
    if near(2):
        for sx in (-1, 1):
            for sz in (-1, 1):
                corner(w, sx * HALF, sz * HALF, sx, sz, 1.2, STRINGS[2] - 0.5)
    f = face("+z")
    if near(2):                                                            # the door
        f.box(w.boards, -1.3, 1.3, 0.4, 5.7, -0.95, -0.55, "door")
        pointed_head(w.trim, f, 0.0, 1.3, 3.5, 3.5 + 1.62 * 1.3, -0.45, -0.01, SHADED)
        f.box(w.trim, -2.2, 2.2, FOOT, 0.4, -0.3, 1.5, shade=WORN)
    if near(1):
        hood(w, f, 0.0, 0.4, 1.3, 3.5, 0.55)
        grown = [(-1.95, 0.0)] + [(a * 1.5, b * 1.5 + 3.1) for a, b in bp.pointed(2.6, 3)] + [(1.95, 0.0)]
        bp.sweep(w.trim, f, grown, 0.3, PROUD + 0.34, 0.0, 0.4, SHADED)
    if near(0):
        for y in (1.1, 3.1):                                               # its hinges
            f.box(w.metal, -1.3, 1.3, y, y + 0.2, -0.6, -0.48, "door")
        f.box(w.metal, -0.04, 0.04, 0.4, 5.5, -0.6, -0.52, "door")
    clock(w, f)


def clock(w, f):
    """A stone dial with twelve iron strokes and one hand, in the storey under the bells."""
    y, r = 20.1, 1.95
    around = lambda radius, o, count: [f.p(radius * math.sin(math.tau * i / count), y + radius * math.cos(math.tau * i / count), o) for i in range(count)]
    if not near(2):
        return
    count = of(16, 12, 10)
    w.trim.solid("stone", [around(r + 0.35, -0.2, count), around(r + 0.35, 0.26, count), around(r, 0.34, count), around(r, 0.12, count)], shade=SHADED)
    w.trim.solid("stone", [around(r + 0.02, -0.1, count), around(r + 0.02, 0.14, count)], shade=WORN)
    if not near(1):
        return
    for i in range(12):
        a = math.tau * i / 12
        s, c = math.sin(a), math.cos(a)
        long, wide = (0.5, 0.09) if i % 3 == 0 else (0.32, 0.06)
        ring = lambda q: [f.p(s * q + c * wide * e, y + c * q - s * wide * e, o) for e, o in ((-1, 0.1), (1, 0.1), (1, 0.2), (-1, 0.2))]
        w.metal.solid("door", [ring(r - 0.15 - long), ring(r - 0.15)])
    a = math.tau * 10 / 12                                                 # ten o'clock
    s, c = math.sin(a), math.cos(a)
    at = lambda q, e, o: f.p(s * q + c * e, y + c * q - s * e, o)
    w.metal.solid("door", [[at(-0.55, -0.1, o), at(-0.55, 0.1, o), at(0.9, 0.09, o), at(1.0, 0.24, o), at(1.5, 0.0, o), at(1.0, -0.24, o), at(0.9, -0.09, o)] for o in (0.16, 0.3)])


def bell_stage(w):
    """Four corner piers and one in the middle of each side carry pointed arches; the stage is open
    from side to side, the bells hang in it."""
    if not near(2):                                                        # from far a dark band says that it is open
        for side in SIDES:
            f = face(side)
            for s in (-1, 1):
                f.box(w.metal, *sorted((s * MULLION, s * (HALF - PIER))), BELLS + 0.8, SPRING + 1.4, -0.1, 0.04, "door")
        return
    inner = HALF - PIER
    for sx in (-1, 1):
        for sz in (-1, 1):
            block(w.wall, *sorted((sx * inner, sx * HALF)), STRINGS[2] - 0.3, STAGE + 0.6, *sorted((sz * inner, sz * HALF)), "stone")
            corner(w, sx * HALF, sz * HALF, sx, sz, STRINGS[2] + 0.1, STAGE, teeth=False)
    block(w.trim, -HALF, HALF, STRINGS[2] - 0.2, BELLS, -HALF, HALF, "stone")                                  # its floor
    block(w.wall, -HALF, HALF, STAGE - 0.1, WALK - 0.1, -HALF, HALF, "stone")                                  # and its ceiling
    half = (inner - MULLION) / 2
    for side in SIDES:
        f = face(side)
        f.box(w.trim, -MULLION, MULLION, BELLS, STAGE, -1.1, -0.1, shade=SHADED)
        for s in (-1, 1):
            u = s * (MULLION + half)
            pointed_head(w.wall, f, u, half, SPRING, STAGE, -1.1, 0.0)
            if near(1):
                hood(w, f, u, BELLS + 1.0, half - 0.02, SPRING, 0.4)
                f.box(w.wall, u - half, u + half, BELLS - 0.1, BELLS + 0.9, -0.9, -0.25)                        # the breast wall
                f.box(w.trim, u - half, u + half, BELLS + 0.9, BELLS + 1.12, -1.0, -0.15, shade=WORN)
    for x in (-1.5, 1.5):                                                  # the frame, and a bell on each side of it
        timber(w.oak, (x * 1.9, BELLS, 0.0), (x * 1.9, SPRING + 0.6, 0.0), 0.4, 0.4)
        lathe(w.metal, x, 0.0, [(0.12, SPRING + 0.3), (0.5, SPRING - 0.1), (0.62, SPRING - 1.2), (0.98, SPRING - 2.0), (0.9, SPRING - 2.02)][::-1], of(10, 8, 6), "door")
    timber(w.oak, (-3.3, SPRING + 0.4, 0.0), (3.3, SPRING + 0.4, 0.0), 0.4, 0.5)
    if near(1):
        for x in (-1.5, 1.5):                                              # each bell's half wheel for its rope
            round_x(w.oak, -0.08, 0.08, 0.95, of(8, 6), at=(x + 0.95 * (1 if x > 0 else -1), SPRING + 0.4, 0.0))


def battlement(w):
    out = 0.5
    if not near(2):
        block(w.trim, -HALF - out, HALF + out, WALK - 0.6, WALK + 1.6, -HALF - out, HALF + out, "stone")
    for side in SIDES if near(2) else ():
        f = face(side)
        f.box(w.trim, -HALF - out, HALF + out, WALK - 0.75, WALK - 0.25, -0.4, out, shade=SHADED)
        f.box(w.wall, -HALF - out, HALF + out, WALK - 0.3, WALK + 1.3, -0.35, out)
        count = 7
        for i in range(count if near(1) else 0):
            u = (i - (count - 1) / 2) * 1.3
            w.trim.solid("stone", [[f.p(u + a, y, o) for y, o in ((WALK - 2.2, -0.2), (WALK - 2.1, 0.12), (WALK - 1.3, out - 0.08), (WALK - 0.7, out - 0.08), (WALK - 0.7, -0.2))]
                for a in (-0.24, 0.24)], shade=SHADED)
        for i in range(3):
            u = (i - 1) * 2.5
            merlon(w, f, u - 0.8, u + 0.8, WALK + 2.9, WALK + 1.3, -0.35, out)
    if near(2):
        block(w.trim, -HALF, HALF, WALK - 0.2, WALK + 0.04, -HALF, HALF, "stone")
    sides = of(8, 8, 6, 4)
    for sx in (-1, 1):
        for sz in (-1, 1):
            x, z = sx * (HALF + 0.15), sz * (HALF + 0.15)
            low = [(0.0, WALK - 3.4), (TURRET * 0.55, WALK - 2.5), (TURRET, WALK - 1.4)] if near(2) else [(TURRET, WALK - 1.6)]
            lathe(w.wall, x, z, low + [(TURRET, TURRET_TOP)], sides)
            lathe(w.roof, x, z, [(TURRET + 0.3, TURRET_TOP - 0.1), (0.05, TURRET_TIP)], sides, "slate", smooth=False)
            if near(1):
                for y in (WALK - 1.3, TURRET_TOP - 0.4):
                    lathe(w.trim, x, z, [(TURRET + 0.14, y), (TURRET + 0.14, y + 0.35)], sides, shade=SHADED)
                lathe(w.metal, x, z, [(0.0, TURRET_TIP - 0.4), (0.13, TURRET_TIP - 0.1), (0.0, TURRET_TIP + 0.8)], 5, "door", smooth=False)
                g = Face(x, z, (sx * math.sqrt(0.5), 0.0, sz * math.sqrt(0.5)))
                g.box(w.trim, -0.12, 0.12, WALK + 1.2, WALK + 2.9, TURRET - 0.3, TURRET + 0.02, shade=0.12)


def lantern(w):
    """The watchman's lantern: eight sides, a lit window in every other, and the spire."""
    turn = math.tau / 16
    ring = lambda r, y: [(r * math.sin(turn + math.tau * i / 8), y, r * math.cos(turn + math.tau * i / 8)) for i in range(8)]
    apothem = LANTERN * math.cos(turn)
    side = LANTERN * math.sin(turn)
    walls, glass = [], (0.42, WALK + 2.0, WALK + 3.9)
    for i in range(8):
        a = math.tau * i / 8
        f = Face(apothem * math.sin(a), apothem * math.cos(a), (math.sin(a), 0.0, math.cos(a)))
        lit = i % 2 == 0
        walls.append((f.p, -side, side, [hole(0.0, glass[1], glass[0], glass[2], 0.6)] if lit and near(2) else []))
        if lit and near(2):
            f.box(w.trim, -glass[0], glass[0], glass[1], glass[2] + 1.62 * glass[0], -0.5, -0.35, "glass", shade=hh.lamp(f.p(0.0, glass[1], 0.0)))
            pointed_head(w.trim, f, 0.0, glass[0], glass[2], glass[2] + 1.62 * glass[0], -0.32, -0.01, SHADED)
        if near(0):
            b = a + turn
            along = [(r * math.sin(b), y, r * math.cos(b)) for r, y in ((LANTERN + 0.7, LANTERN_TOP - 0.12), (LANTERN - 0.75, LANTERN_TOP + 3.0), (0.1, TIP))]
            for low, high in zip(along, along[1:]):                        # the ribs on the spire's edges
                timber(w.oak, low, high, 0.18, 0.18)
    shell(w.wall, walls, WALK - 0.2, LANTERN_TOP)
    if near(1):
        w.trim.solid("stone", [ring(LANTERN + r, y) for r, y in ((0.2, LANTERN_TOP - 0.7), (0.3, LANTERN_TOP - 0.1))], shade=SHADED)
    skirt = [ring(LANTERN + 0.7, LANTERN_TOP - 0.35), ring(LANTERN + 0.7, LANTERN_TOP - 0.12), ring(LANTERN - 0.75, LANTERN_TOP + 3.0), ring(0.1, TIP)]
    w.roof.solid("slate", skirt if near(2) else [skirt[1], skirt[3]])
    if near(2):
        lathe(w.metal, 0.0, 0.0, [(0.0, TIP - 0.8), (0.34, TIP - 0.4), (0.12, TIP + 0.1), (0.24, TIP + 0.5), (0.05, TIP + 0.8), (0.0, TIP + 2.2)], of(6, 5, 4), "door", smooth=False)


def built(at):
    """The tower at one level."""
    w = Works()
    body(w)
    bell_stage(w)
    battlement(w)
    lantern(w)
    return w.surfaces()


def main():
    hh.write(NAME, "tools/map3d/castle", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None, origin=(0.0, 0.0, 0.0))


if __name__ == "__main__":
    main()
