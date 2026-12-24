#!/usr/bin/env python3
"""Builds the smithy of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/street/build_smithy.py [out.glb]

In metres, twice life size like the houses: x to the right, y up, z towards the street, the ground
at 0. Three stone walls under a slate roof, the fourth side open to the street under a heavy beam on
oak posts. The map is seen from above, so what tells a smithy stands at the street: the forge with
its hood and chimney against the left wall, open to the street and the room, the bellows behind it, the anvil on its
stump, the quenching trough, the tools on the wall, bars and horseshoes. At the right end a lean-to
over the charcoal and the logs. The live coals are a surface of their own (town_kit/embers.tres):
dull red by day, and lit every night.

Four levels of detail in one file (palaces/hand_house.py), four kinds of surface: wall (the shared
street_merchants.tres, yard.py), roof (slate_merchants.tres), trim (the live coals) and window
(window_town.tres).
"""
import math
import sys

from yard import DARK, WEATHERED, Yard, bp, box, turned  # noqa: I001
import hand_house as hh
from build_palaces import Face
from hand_house import near, of, timber

NAME = "smithy"
FOOT = -18.0
L, D, T = 6.6, 4.8, 0.85      # half the length and the depth to the walls' outer faces; the walls' thickness
EAVE, APEX = 5.6, 10.6
RISE = (APEX - EAVE) / D
FORGE = (-5.85, -3.3, 0.9, 4.1)     # x0, x1, z0, z1 of the hearth
BED = 1.9                     # its top
SOOT = (0.5, 0.48, 0.47)
SHED = 3.4                    # how far the lean-to stands out


def walls(y, glass):
    stone, oak, pale = y.on("stone", repeat=near(1)), y.on("beam"), y.on("daub", (1.25, 1.2, 1.1))
    box(y.on("stone", (0.8, 0.77, 0.72), near(1)), -L, L, FOOT, 0.12, -D, D)       # the floor, on its footing
    box(stone, -L, L, 0.0, EAVE, -D, -D + T)
    for s in (-1, 1):
        a, b = sorted((s * L, s * (L - T)))
        ring_ = [(-D, 0.0), (D, 0.0), (D, EAVE), (0.0, APEX), (-D, EAVE)]
        stone.solid("door", [[(x, h, z) for z, h in ring_] for x in (a, b)])
        f = Face(s * L, 0.0, "+x" if s > 0 else "-x")
        if near(2):
            f.box(glass, -0.5, 0.5, 7.0, 8.3, -0.2, 0.05, "glass", shade=hh.lamp(f.p(0.0, 7.0, 0.0)))
        if near(1):
            for u in (-0.62, 0.62):
                f.box(oak, u - 0.12, u + 0.12, 6.9, 8.4, -0.1, 0.16, "door")
            f.box(oak, -0.85, 0.85, 8.3, 8.55, -0.1, 0.2, "door")
            f.box(pale, -0.85, 0.85, 6.75, 7.0, -0.1, 0.28, "door")
        if near(0):
            f.box(oak, -0.05, 0.05, 7.0, 8.3, 0.0, 0.12, "door")
    if near(1):                                                            # dressed stones on the corners to the street
        for s in (-1, 1):
            for i in range(of(6, 1)):
                tall = (EAVE - 0.1) / of(6, 1)
                deep = (1.2, 0.8)[i % 2]
                box(pale, *sorted((s * (L + 0.06), s * (L - T - 0.05))), i * tall, (i + 1) * tall, D - deep, D + 0.06, shade=(1.0, 0.92)[i % 2])


def front(y):
    oak = y.on("beam", WEATHERED)
    box(oak, -L - 0.5, L + 0.5, EAVE - 0.85, EAVE - 0.05, D - 0.75, D + 0.1)
    for x in (-2.2, 2.2) if near(2) else ():
        box(oak, x - 0.28, x + 0.28, 0.4, EAVE - 0.8, D - 0.65, D - 0.1)
        if near(1):
            box(y.on("daub", (1.2, 1.15, 1.05)), x - 0.5, x + 0.5, 0.0, 0.7, D - 0.87, D + 0.12)
            for q in (-1, 1):
                timber(oak, (x + q * 0.1, EAVE - 2.2, D - 0.38), (x + q * 1.35, EAVE - 0.75, D - 0.38), 0.24, 0.3)


def roof(y, slates):
    over, verge, lift = 0.75, 0.55, 0.35
    for s in (-1, 1):
        low, top = (EAVE - over * RISE + lift, s * (D + over)), (APEX + lift, 0.0)
        slab = lambda x: [(x, *low), (x, *top), (x, top[0] - 0.4, 0.0), (x, low[0] - 0.35, low[1])]
        slates.solid("slate", [slab(-L - verge), slab(L + verge)])
        if near(1):
            for q in (-1, 1):                                              # barge boards
                at = q * (L + verge)
                y.on("beam").solid("door", [[(x, low[0] - 0.5, low[1]), (x, top[0] - 0.5, 0.0), (x, top[0] + 0.06, 0.0), (x, low[0] + 0.06, low[1])] for x in (at - 0.02 * q, at + 0.14 * q)])
        for i in range(8 if near(0) else 0):                               # rafters' feet
            x = -L + 0.6 + i * (2 * L - 1.2) / 7
            under = lambda z: EAVE + lift - 0.52 - (z - D) * RISE
            timber(y.on("beam"), (x, under(D - 0.9), s * (D - 0.9)), (x, under(D + over - 0.1), s * (D + over - 0.1)), 0.2, 0.24)
    if near(1):
        box(y.on("iron", (1.6, 1.7, 1.9)), -L - verge, L + verge, APEX + lift - 0.12, APEX + lift + 0.14, -0.2, 0.2)


def forge(y, embers):
    x0, x1, z0, z1 = FORGE
    stone, soot = y.on("stone", (0.9, 0.86, 0.8), near(1)), y.on("stone", SOOT, near(1))
    mid, cz = x0 + 1.0, z0 + 0.75
    stack = lambda half, h: [(mid - half, h, cz - half), (mid + half, h, cz - half), (mid + half, h, cz + half), (mid - half, h, cz + half)]
    if near(2):
        box(stone, x0, x1, 0.0, BED, z0, z1)
        box(soot, x0, x1, BED - 0.05, 3.7, z0 - 0.15, z0 + 0.4)            # the wall behind the fire, and the hood over it
        hood = [(x0, 3.6, z0 - 0.15), (x1 - 0.2, 3.6, z0 - 0.15), (x1 - 0.2, 3.6, z1 - 1.0), (x0, 3.6, z1 - 1.0)]
        soot.solid("door", [hood, [(x, 3.95, z) for x, _, z in hood], stack(0.95, 6.4)])
        if near(1):
            timber(y.on("iron"), (x1 - 0.3, BED, z1 - 1.1), (x1 - 0.3, 3.65, z1 - 1.1), 0.12, 0.12)
    soot.solid("door", [stack(1.0, 6.3 if near(2) else 0.0), stack(0.9, 12.6)])
    box(y.on("stone", (0.42, 0.4, 0.4)), mid - 1.15, mid + 1.15, 12.5, 13.1, cz - 1.15, cz + 1.15)
    if near(1):
        box(soot, mid - 1.06, mid + 1.06, 11.6, 11.85, cz - 1.06, cz + 1.06)
        for q in (-1, 1):                                                  # two pots, dark within
            turned(y.on("cloth", (0.7, 0.35, 0.22)), (mid + q * 0.5, 13.0, cz), (0, 1, 0), [(0.36, 0.0), (0.28, 0.8)], 8)
    fire = (x0 + 0.2, x1 - 0.3, z0 + 0.55, z1 - 0.2)
    if near(2):
        box(y.on("daub", DARK), fire[0] - 0.05, fire[1] + 0.05, BED - 0.02, BED + 0.12, fire[2] - 0.05, fire[3] + 0.05)
    count = of(22, 12, 5, 1)
    for i in range(count):                                                 # dead coals round the rim, live ones heaped in the middle
        a, r = i * 2.399, math.sqrt((i + 0.5) / count)
        live = r < 0.8
        at = ((fire[0] + fire[1]) / 2 + r * math.cos(a) * (fire[1] - fire[0]) * 0.46, BED + 0.06 + 0.22 * (1.0 - r), (fire[2] + fire[3]) / 2 + r * math.sin(a) * (fire[3] - fire[2]) * 0.46)
        lump = [(0.17, 0.0), (0.23, 0.17), (0.1, 0.36)] if near(1) else [(0.36, 0.0), (0.22, 0.36)]
        turned(embers.on("cloth", ((2.5, 0.42, 0.08), (2.6, 0.8, 0.16), (1.5, 0.2, 0.06))[i % 3]) if live else y.on("daub", DARK), at, (0.2 * math.cos(a), 1, 0.2 * math.sin(a)), lump, 5, smooth=False)


def bellows(y):
    """Behind the forge, their nose through the wall behind the fire."""
    if not near(1):
        return
    h = 2.1
    at = lambda along, up, side: (-4.55 + side, h + up, -1.35 - along)
    for k in (0.0, 0.75):                                                  # two boards and the leather between them
        rim = lambda up, q=1.0: [at(a, up * lift, s * q) for a, lift, s in ((-1.0, 0.4, -0.14), (0.6, 1.0, -0.75), (1.7, 1.1, -0.55), (1.7, 1.1, 0.55), (0.6, 1.0, 0.75), (-1.0, 0.4, 0.14))]
        y.on("plank", WEATHERED).solid("door", [rim(k), [(a, b + 0.12, c) for a, b, c in rim(k)]])
        if k == 0.0:
            y.on("cloth", (0.55, 0.3, 0.17)).solid("door", [rim(0.08, 0.92), rim(0.42, 0.72), rim(0.78, 0.92)])
    timber(y.on("iron"), at(-0.95, 0.2, 0.0), at(-2.3, 0.0, 0.0), 0.2, 0.2)
    for s in (-1, 1):
        box(y.on("beam"), -4.67 + s * 0.98, -4.43 + s * 0.98, 0.0, 3.6, -2.3, -2.05)
    timber(y.on("beam"), (-5.8, 3.55, -2.18), (-3.3, 3.55, -2.18), 0.2, 0.22)
    timber(y.on("plank"), at(1.9, 1.85, 0.0), at(-1.3, 1.4, 1.75), 0.14, 0.14)          # the pole that works them


def anvil(y):
    iron = y.on("iron", (1.7, 1.75, 1.85))
    x, z = -0.35, 3.35
    turned(y.on("plank"), (x, 0.0, z), (0, 1, 0), [(0.62, 0.0), (0.55, 1.15)], of(10, 8, 6))
    if not near(1):
        box(iron, x - 0.7, x + 0.7, 1.1, 1.75, z - 0.2, z + 0.2)
        return
    box(iron, x - 0.42, x + 0.42, 1.12, 1.28, z - 0.3, z + 0.3)
    box(iron, x - 0.22, x + 0.26, 1.26, 1.5, z - 0.16, z + 0.16)
    box(iron, x - 0.5, x + 0.72, 1.46, 1.8, z - 0.22, z + 0.22)
    turned(iron, (x - 0.48, 1.65, z), (-1, 0.05, 0), [(0.16, 0.0), (0.03, 0.72)], 6)
    if near(0):
        timber(y.on("plank"), (x + 0.1, 1.86, z + 0.5), (x + 0.35, 1.86, z - 0.4), 0.08, 0.08)          # the hammer lying on it
        box(iron, x + 0.2, x + 0.5, 1.8, 1.98, z - 0.5, z - 0.3)


def trough(y):
    """The quenching trough at the street, a stone block hollowed out."""
    stone = y.on("daub", (1.15, 1.1, 1.0))
    x0, x1, z0, z1 = 3.4, 5.5, 2.6, 3.7
    if not near(1):
        box(stone, x0, x1, 0.0, 1.3, z0, z1)
        return
    for a, b, c, d in ((x0, x1, z0, z0 + 0.2), (x0, x1, z1 - 0.2, z1), (x0, x0 + 0.2, z0 + 0.2, z1 - 0.2), (x1 - 0.2, x1, z0 + 0.2, z1 - 0.2)):
        box(stone, a, b, 0.0, 1.35, c, d)
    box(y.on("daub", (0.16, 0.24, 0.26)), x0 + 0.1, x1 - 0.1, 0.1, 1.12, z0 + 0.1, z1 - 0.1)


def tools(y):
    """What hangs and leans inside: tongs and hammers on a rail, bars, wheels' tyres, the bench."""
    iron, oak, plank = y.on("iron", (1.4, 1.45, 1.55)), y.on("beam"), y.on("plank")
    if not near(1):
        return
    back = -D + T
    box(plank, 2.6, 5.7, 1.65, 1.85, back, back + 1.25)
    for x in (2.8, 5.5):
        box(oak, x - 0.12, x + 0.12, 0.0, 1.7, back + 0.9, back + 1.15)
    box(oak, 2.4, 5.7, 3.7, 3.9, back, back + 0.12)
    for i in range(of(8, 4)):
        x = 2.65 + 2.9 * i / of(7, 3)
        long = (1.0, 0.75, 1.2, 0.9)[i % 4]
        timber(iron if i % 2 else plank, (x, 3.75, back + 0.2), (x + 0.06, 3.75 - long, back + 0.17), 0.09, 0.07)
        if i % 2 == 0:
            box(iron, x - 0.18, x + 0.24, 3.65 - long, 3.85 - long, back + 0.08, back + 0.28)
    if near(0):
        for i in range(4):                                                 # iron bars against the side wall
            timber(iron, (4.6 + 0.2 * i, 0.1, 0.4 + 0.3 * i), (L - T - 0.06, 3.4 + 0.25 * i, 0.2 + 0.32 * i), 0.09, 0.09)
        for i in range(3):                                                 # horseshoes on the front beam's post
            f = Face(2.2, D - 0.1, "+z")
            for u, v, w, h in ((-0.17, 0.0, 0.07, 0.3), (0.17, 0.0, 0.07, 0.3), (0.0, 0.27, 0.41, 0.08)):
                f.box(iron, u - w / 2, u + w / 2, 2.2 + 0.55 * i + v, 2.2 + 0.55 * i + v + h, -0.02, 0.07, "door")


def lean_to(y):
    """Boards on posts at the right end, over the charcoal and the logs."""
    oak, plank = y.on("beam", WEATHERED), y.on("plank", WEATHERED)
    x0, x1, high, low, half = L, L + SHED, 5.0, 3.5, 3.0
    fall = (high - low) / SHED
    slab = lambda z: [(x0 - 0.1, high, z), (x1 + 0.4, low - 0.4 * fall, z), (x1 + 0.4, low - 0.4 * fall + 0.2, z), (x0 - 0.1, high + 0.2, z)]
    strips = of(6, 3, 1, 1)
    for i in range(strips):                                                # its boards, one over the next
        a, b = -half - 0.3 + (2 * half + 0.6) * i / strips, -half - 0.3 + (2 * half + 0.6) * (i + 1) / strips
        lift = 0.07 * (i % 2)
        plank.solid("door", [[(p, h + lift, z) for p, h, z in slab(a - 0.04)], [(p, h + lift, z) for p, h, z in slab(b + 0.04)]], shade=(1.0, 0.88)[i % 2])
    for z in (-half + 0.2, half - 0.2):
        box(oak, x1 - 0.32, x1 - 0.02, -1.5 if near(2) else 0.0, low, z - 0.15, z + 0.15)
        if near(1):
            timber(oak, (x1 - 0.17, low - 1.2, z), (x1 - 1.3, low + 0.45, z), 0.16, 0.18)
    if near(1):
        timber(oak, (x1 - 0.17, low - 0.05, -half - 0.2), (x1 - 0.17, low - 0.05, half + 0.2), 0.24, 0.26)
        logs = y.on("plank", (1.1, 1.0, 0.9))
        for row in range(3):
            for i in range(of(6, 4) - row):
                r = of(0.26, 0.38)
                turned(logs, (x0 + 0.35, r + row * r * 1.72, -2.45 + r + (2 * i + row) * r), (1, 0, 0), [(r, 0.0), (r, 2.1)], of(6, 5), shade=(1.0, 0.85, 0.93)[(i + row) % 3])
    else:
        box(y.on("plank", (0.9, 0.85, 0.75)), x0, x0 + 2.4, 0.0, 1.2, -2.45, 0.5)
    if near(2):
        turned(y.on("daub", DARK), (x0 + 1.5, -0.1, 1.7), (0, 1, 0), [(1.15, 0.0), (0.7, 0.65), (0.15, 1.05)], of(9, 7, 5), smooth=False)          # the charcoal


def built(at):
    """The smithy at one level."""
    y, embers, other = Yard(), Yard(), bp.Mason()
    walls(y, other)
    front(y)
    roof(y, other)
    forge(y, embers)
    if near(2):
        anvil(y)
        trough(y)
    bellows(y)
    tools(y)
    lean_to(y)
    if not near(2):
        f = Face(-L, 0.0, "-x")
        f.box(other, -0.5, 0.5, 7.0, 8.3, -0.2, 0.05, "glass", shade=hh.lamp(f.p(0.0, 7.0, 0.0)))
    kit = hh.MERCHANTS["slate"]
    return {"roof": hh.lay(other.out["slate"], bp.TILE_M["slate"], *(kit if near(2) else kit[:2])), "wall": y.laid(), "trim": embers.laid(), "window": other.out["glass"]}


def main():
    hh.write(NAME, "tools/map3d/street", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None)


if __name__ == "__main__":
    main()
