#!/usr/bin/env python3
"""Builds the small things of the 3D map's streets by hand, with the mason of the palaces.

  python3 tools/map3d/street/build_things.py [name ...] [--out folder]

In metres, twice life size like the houses: x to the right, y up, z towards the front, the ground at
0. Each follows the ground (seat `ground` in map3d_houses.csv) and has no footing: what stands on the
ground goes FOOT into it, so that nothing floats where the ground falls a little across it. Every thing is one surface on one shared material (yard.py), at most 800
triangles near and 100 at the last of its four levels (palaces/hand_house.py).

  * well: a stone curb, a tiled roof on two oak posts, a windlass with its crank and bucket;
  * stall_red, stall_blue, stall_gold: a trestle under a cloth roof dyed with madder, woad or weld,
    each with wares of its own: loaves and baskets, bolts of cloth, crocks and cheeses;
  * market_cross: a stone cross on three eight-sided steps;
  * barrels, sacks, crates: a stack of each;
  * handcart: a two-wheeled cart on its rests, two sacks in it.
"""
import math
import os
import sys

from yard import (DARK, HEMP, LINEN, MADDER, OAK, PALE, WEATHERED, WELD, WOAD, Yard, box, ring, sheet, turned)  # noqa: I001
import hand_house as hh
from hand_house import near, of, timber

FOOT = -0.3                   # between half and the whole of map3d_bake.csv ground_max_drop_m (test_map3d_houses_meshes.gd)


def well(y):
    stone, pale, oak, tile, iron = y.on("stone", repeat=near(0)), y.on("daub", PALE), y.on("beam"), y.on("tile"), y.on("iron")
    sides = of(12, 10, 8, 6)
    if near(2):
        ring(stone, 1.2, 1.7, FOOT, 1.75, sides)
    else:
        turned(stone, (0, 0, 0), (0, 1, 0), [(1.75, FOOT), (1.75, 1.9)], sides)
    if near(2):
        ring(pale, 1.1, 1.82, 1.75, 2.0, sides)
        turned(y.on("daub", DARK), (0, 0.4, 0), (0, 1, 0), [(1.3, 0.0), (1.3, 0.1)], sides)
    else:
        turned(y.on("daub", DARK), (0, 1.5, 0), (0, 1, 0), [(1.2, 0.0), (1.2, 0.42)], sides)
    if near(0):
        ring(y.on("daub"), 1.6, 2.5, FOOT, 0.12, sides)
    eave, apex, deep, end = 4.7, 6.3, 1.9, 2.5
    for s in (-1, 1):
        box(oak, s * 1.95 - 0.17, s * 1.95 + 0.17, FOOT, 5.9 if near(2) else 5.5, -0.17, 0.17)
        slab = lambda x: [(x, eave, s * deep), (x, apex, 0.0), (x, apex - 0.22, 0.0), (x, eave - 0.18, s * deep)]
        tile.solid("door", [slab(-end), slab(end)])
        if near(1):
            for q in (-1, 1):                                              # braces out to the plates
                timber(oak, (s * 1.95, 3.9, 0.0), (s * 1.95, 4.95, q * 1.25), 0.16, 0.18)
            timber(oak, (-end + 0.1, 4.85, s * 1.25), (end - 0.1, 4.85, s * 1.25), 0.18, 0.2)
    if near(1):
        box(y.on("tile", (0.8, 0.8, 0.8)), -end, end, apex - 0.1, apex + 0.12, -0.16, 0.16)
        turned(y.on("plank"), (-1.8, 3.3, 0), (1, 0, 0), [(0.24, 0.0), (0.24, 3.6)], of(8, 6))      # the windlass
        timber(iron, (2.1, 3.3, 0.0), (2.4, 3.3, 0.0), 0.1, 0.1)
        timber(iron, (2.4, 3.3, 0.0), (2.4, 2.75, 0.3), 0.1, 0.1)
        timber(y.on("plank"), (2.36, 2.75, 0.3), (2.85, 2.75, 0.3), 0.14, 0.14)
    if near(0):
        timber(y.on("cloth", HEMP), (0.2, 3.3, 0.24), (0.2, 2.65, 0.24), 0.07, 0.07)
        turned(y.on("plank"), (0.2, 2.05, 0.24), (0, 1, 0), [(0.24, 0.0), (0.32, 0.55)], 8)
        ring(iron, 0.29, 0.35, 2.38, 2.48, 8, x=0.2, z=0.24)
        turned(y.on("daub", DARK), (0.2, 2.6, 0.24), (0, 1, 0), [(0.29, 0.0), (0.29, 0.02)], 8)


def cloth(y, dye, wide, line, widths, thick=0.07):
    """A cloth roof of `widths` lengths sewn together, hanging along the points `line` (y, z)."""
    for i in range(widths):
        a, b = -wide / 2 + wide * i / widths, -wide / 2 + wide * (i + 1) / widths
        tone = (1.0, 0.9)[i % 2] if near(1) else 0.95
        stations = [(a, 0.0), ((a + b) / 2, -0.07), (b, 0.0)] if near(0) else [(a, 0.0), (b, 0.0)]
        sheet(y.on("cloth", dye), [[(x, h + drop, z) for h, z in line] for x, drop in stations], thick, shade=tone)


def loaf(y, x, h, z, r=0.2, dye=(1.5, 0.8, 0.35)):
    turned(y.on("cloth", dye), (x, h, z), (0, 1, 0), [(r, 0.0), (r * 0.8, r * 0.55), (r * 0.3, r * 0.8)], 6)


def basket(y, x, h, z, r=0.42, tall=0.42, fill=None):
    turned(y.on("plank", (1.3, 1.2, 1.0)), (x, h, z), (0, 1, 0), [(r * 0.8, 0.0), (r, tall)], 8)
    if fill:
        turned(y.on("cloth", fill), (x, h + tall - 0.02, z), (0, 1, 0), [(r * 0.88, 0.0), (r * 0.3, 0.16)], 8)


def stall(y, dye, wares):
    oak, plank = y.on("beam", WEATHERED), y.on("plank", WEATHERED)
    wide, front, back, ridge = 5.6, 1.8, -1.6, (5.1, -0.1)
    for sx in (-1, 1):
        timber(oak, (sx * 2.6, FOOT, front - 0.1), (sx * 2.6, 3.95, front - 0.1), 0.18, 0.18)
        timber(oak, (sx * 2.6, FOOT, back + 0.1), (sx * 2.6, 3.85, back + 0.1), 0.18, 0.18)
        if near(1):
            timber(oak, (sx * 2.6, 3.66, front - 0.1), (sx * 2.6, 4.82, ridge[1]), 0.12, 0.14)
            timber(oak, (sx * 2.6, 3.56, back + 0.1), (sx * 2.6, 4.82, ridge[1]), 0.12, 0.14)
    eaves = ((3.98, front + 0.35), (3.88, back - 0.3))
    if near(1):                                                            # the cloth sags between ridge and eave
        for z, h in ((front - 0.1, 3.86), (back + 0.1, 3.76)):
            timber(oak, (-2.9, h, z), (2.9, h, z), 0.12, 0.12)
        line = [eaves[1], (4.32, -1.0), ridge, (4.4, 0.9), eaves[0]] if near(0) else [eaves[1], ridge, eaves[0]]
        cloth(y, dye, wide + 0.3, line, 4)
        h, z = eaves[0]                                                    # its valance, undyed, cut in tongues
        tongues, half = of(6, 1), (wide + 0.3) / 2
        for i in range(tongues):
            a, b = -half + 2 * half * i / tongues, -half + 2 * half * (i + 1) / tongues
            rim = [(a, h), (b, h), (b, h - 0.3), ((a + b) / 2, h - 0.55), (a, h - 0.3)]
            y.on("cloth", LINEN).solid("door", [[(u, v, z + o) for u, v in rim] for o in (-0.02, 0.04)], shade=(1.0, 0.93)[i % 2])
        box(y.on("cloth", LINEN), -half, half, eaves[1][0] - 0.35, eaves[1][0], eaves[1][1] - 0.04, eaves[1][1] + 0.02, shade=0.9)
    else:
        cloth(y, dye, wide + 0.3, [eaves[1], ridge, eaves[0]], 1, 0.3)
    box(plank, -2.5, 2.5, 1.7, 1.86, 0.35, 1.6)                            # the board on its trestles
    if near(1):
        for x in (-1.9, 1.9):
            for q in (-1, 1):
                timber(oak, (x, FOOT, 0.95 + q * 0.5), (x, 1.72, 0.95 + q * 0.12), 0.14, 0.14)
        box(y.on("cloth", LINEN), -2.52, 2.52, 1.0 if near(0) else 1.2, 1.88, 1.58, 1.63, shade=0.8)
    else:
        box(plank, -2.4, 2.4, FOOT, 1.72, 0.5, 1.5, shade=0.45)
    if near(2):
        wares(y)


def bread(y):
    for i, x in enumerate((-1.9, -0.95) if near(1) else (-1.4,)):
        basket(y, x, 1.86, 0.95, 0.42, 0.34, (1.5, 0.8, 0.35))
    for i in range(of(5, 4, 0, 0)):
        loaf(y, 0.0 + 0.05 + 0.56 * (i % 3) + 0.28 * (i // 3), 1.86, 0.72 + 0.46 * (i // 3), 0.25)


def bolts(y):
    dyes = (MADDER, WELD, LINEN, (0.35, 0.65, 0.3), WOAD, (1.0, 0.45, 0.4), LINEN)
    for i in range(of(7, 4, 1, 0)):
        turned(y.on("cloth", dyes[i]), (-2.0 + 0.62 * i, 2.08, 0.5), (0, 0, 1), [(0.22, 0.0), (0.22, 0.95)], of(6, 5, 4))
    for i in range(of(4, 0, 0, 0)):                                        # and folded lengths over a rail behind
        x = -1.9 + 1.25 * i
        box(y.on("cloth", dyes[i + 1]), x - 0.45, x + 0.45, 1.9, 3.3, -1.46, -1.36)
    if near(0):
        timber(y.on("beam", WEATHERED), (-2.6, 3.3, -1.4), (2.6, 3.3, -1.4), 0.1, 0.1)


def crocks(y):
    clay = y.on("cloth", (1.25, 0.6, 0.32))
    for i in range(of(3, 3, 1, 0)):
        turned(clay, (-2.0 + 0.7 * i, 1.86, 0.8 + 0.25 * (i % 2)), (0, 1, 0), [(0.14, 0.0), (0.25, 0.26), (0.13, 0.5), (0.17, 0.58)][:of(4, 3, 3, 3)], of(6, 6, 5))
    for i in range(of(3, 2, 0, 0)):                                        # cheeses, cut and whole
        turned(y.on("cloth", (2.2, 1.6, 0.7)), (0.95 + 0.6 * (i % 2), 1.86 + 0.24 * (i // 2), 0.95), (0, 1, 0), [(0.28, 0.0), (0.28, 0.23)], 8)
    if near(0):
        turned(clay, (-1.3, 0.0, -0.8), (0, 1, 0), [(0.3, 0.0), (0.5, 0.6), (0.3, 1.1), (0.36, 1.2)], 8)


def market_cross(y):
    pale, stone = y.on("daub", PALE), y.on("stone", (1.2, 1.18, 1.1))
    turn, sides = math.tau / 16, 8
    tiers = ((3.3, FOOT, 0.55), (2.55, 0.5, 1.1), (1.8, 1.05, 1.65))
    for i, (r, y0, y1) in enumerate(tiers if near(2) else ((3.0, FOOT, 1.65),)):
        turned(stone, (0, 0, 0), (0, 1, 0), [(r, y0), (r, y1 - (0.14 if near(1) else 0.0))] , sides, smooth=False, turn=turn)
        if near(1):                                                        # a tread standing out over each riser
            turned(pale, (0, 0, 0), (0, 1, 0), [(r + 0.08, y1 - 0.16), (r + 0.08, y1 - 0.04), (r + 0.02, y1)], sides, smooth=False, turn=turn)
    box(pale, -0.75, 0.75, 1.6, 2.9, -0.75, 0.75)
    if near(1):
        for h, r in ((1.65, 0.9), (2.75, 0.88)):
            box(pale, -r, r, h, h + 0.24, -r, r, shade=0.93)
    turned(pale, (0, 0, 0), (0, 1, 0), [(0.5, 2.9), (0.44, 3.3), (0.3, 8.0)] if near(1) else [(0.46, 2.8), (0.3, 8.7)], of(8, 8, 6, 4), smooth=False, turn=turn)
    if near(2):
        turned(pale, (0, 0, 0), (0, 1, 0), [(0.3, 7.8), (0.62, 8.15), (0.62, 8.35), (0.3, 8.6)], of(8, 8, 6), smooth=False, turn=turn, shade=0.95)
    arm = lambda a, b, w0, w1: pale.solid("door", [[(a[0] + n[0] * w * q, a[1] + n[1] * w * q, d * 0.17) for q, d in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        for a, w in ((a, w0), (b, w1))]) if (n := ((b[1] - a[1]), -(b[0] - a[0]))) and (n := (n[0] / math.hypot(*n), n[1] / math.hypot(*n))) else None
    heart = (0.0, 9.9)
    arm((0.0, 8.4), heart, 0.2, 0.19)                                      # the cross, its arms wider at their ends
    for end in ((0.0, 11.3), (-1.25, 9.9), (1.25, 9.9)):
        arm(heart, end, 0.17, 0.32)
    if near(0):
        turned(pale, (0, 9.9, -0.24), (0, 0, 1), [(0.36, 0.0), (0.36, 0.48)], 8)
        for q in (-1, 1):                                                  # offerings on the steps
            basket(y, q * 1.4, 1.1, 1.55, 0.26, 0.24, (1.75, 0.35, 0.2) if q > 0 else (0.6, 0.9, 0.25))


def barrel(y, at, axis, r, long, sides, hoops=True):
    turned(y.on("plank"), at, axis, [(r * 0.84, 0.0), (r, long * 0.35), (r, long * 0.65), (r * 0.84, long)] if near(1) else [(r * 0.93, 0.0), (r * 0.93, long)], sides)
    if hoops and near(1):
        for a, b, k0, k1 in ((0.05, 0.13, 0.885, 0.93), (0.87, 0.95, 0.93, 0.885)) + (((0.29, 0.36, 1.0, 1.03), (0.64, 0.71, 1.03, 1.0)) if near(0) else ()):
            turned(y.on("iron"), at, axis, [(r * k0 + 0.02, long * a), (r * k1 + 0.02, long * b)], sides)


def barrels(y):
    r, long, n = 0.72, 2.0, of(8, 7, 6, 5)
    for x in (-0.76, 0.76):
        barrel(y, (x, r, -1.0), (0, 0, 1), r, long, n)
    barrel(y, (0.0, r + 1.27, -0.95), (0, 0, 1), r, long, n)
    barrel(y, (2.25, 0.0, 0.35), (0, 1, 0), r, long, n)
    if near(0):
        for z in (-0.5, 0.55):                                             # what they lie on, and the wedges
            box(y.on("beam"), -1.7, 1.7, FOOT, 0.07, z - 0.12, z + 0.12)
        turned(y.on("daub", DARK), (2.25, 2.0, 0.35), (0, 1, 0), [(0.52, 0.0), (0.52, 0.01)], n)
    if near(1):
        barrel(y, (-2.1, 0.0, 0.5), (0, 1, 0), 0.45, 1.15, of(8, 6), hoops=False)


def sack(y, at, lean, size=1.0, dye=HEMP, sides=8, open_=None):
    """A full sack standing or lying along `lean`, tied at its neck, or with its mouth rolled open."""
    k = size
    if not near(1):
        profile = [(0.5 * k, 0.0), (0.56 * k, 0.6 * k), (0.3 * k, 1.3 * k)][:of(3, 3, 3, 3)]
    elif open_:
        profile = [(0.46 * k, 0.0), (0.58 * k, 0.35 * k), (0.52 * k, 0.95 * k), (0.6 * k, 1.08 * k), (0.56 * k, 1.2 * k)]
    else:
        profile = [(0.4 * k, 0.0), (0.58 * k, 0.3 * k), (0.52 * k, 0.95 * k), (0.15 * k, 1.3 * k), (0.27 * k, 1.52 * k)]
    if at[1] < 0.1 and near(2):                                            # one that stands goes a little into the ground
        profile[0] = (profile[0][0], FOOT * 0.6)                         # less than FOOT: it leans, and its rim goes deeper
    turned(y.on("cloth", dye), at, lean, profile, sides, flat=0.8)
    if open_ and near(1):
        turned(y.on("daub", open_), (at[0], at[1] + 1.2 * k, at[2]), (0, 1, 0), [(0.5 * k, 0.0), (0.2 * k, 0.12 * k)], sides, flat=0.8)


def sacks(y):
    n, brown = of(8, 6, 5, 4), (1.35, 1.0, 0.6)
    sack(y, (-1.35, -0.05, 0.0), (0.12, 1, 0.0), 1.1, HEMP, n)
    sack(y, (-0.2, -0.05, -0.15), (-0.05, 1, 0.05), 1.15, brown, n)
    sack(y, (0.95, -0.05, 0.05), (-0.2, 1, 0.0), 1.05, HEMP, n)
    if near(2):
        sack(y, (-0.95, 0.42, 1.0), (1, 0.05, 0.12), 1.05, HEMP, n)
        sack(y, (1.75, 0.0, 0.95), (0, 1, 0), 0.95, brown, n, open_=(2.2, 1.6, 0.7))
    if near(1):
        sack(y, (0.35, -0.05, 1.35), (0.05, 1, -0.3), 0.8, HEMP, n)


def crate(y, x, h, z, w, d, tall, turn=0.0, lid=True, fill=None, rails=True):
    c, s = math.cos(turn), math.sin(turn)
    p = lambda a, v, b: (x + a * c + b * s, h + v, z - a * s + b * c)
    solid = lambda m, a0, a1, v0, v1, b0, b1, shade=1.0: m.solid("door", [[p(a0, v, b0), p(a1, v, b0), p(a1, v, b1), p(a0, v, b1)] for v in (v0, v1)], shade=shade)
    board, bar = y.on("boards", (1.35, 1.3, 1.2)), y.on("plank", (1.2, 1.15, 1.05))
    w, d = w / 2, d / 2
    solid(board, -w, w, 0.0 if h else FOOT, tall - (0.0 if lid else 0.22), -d, d)
    if near(1):
        for a in (-1, 1):
            for b in (-1, 1):
                solid(bar, *sorted((a * (w + 0.05), a * (w - 0.13))), -0.02, tall + 0.03, *sorted((b * (d + 0.05), b * (d - 0.13))))
    if rails and near(0):
        for v in (0.02, tall - 0.18) if lid else (tall - 0.4,):
            for b in (-1, 1):
                solid(bar, -w, w, v, v + 0.16, *sorted((b * (d + 0.04), b * (d - 0.06))))
                solid(bar, *sorted((b * (w + 0.04), b * (w - 0.06))), v, v + 0.16, -d, d)
    if fill and near(1):
        for i in range(of(6, 2)):
            a, b = (-w + 0.32 + (i % 3) * (w - 0.32), -d * 0.45 + (i // 3) * d * 0.9) if near(0) else ((i - 0.5) * w, 0.0)
            q = p(a, tall - 0.3, b)
            turned(y.on("cloth", fill), q, (0, 1, 0), [(0.18, 0.0), (0.27, 0.16), (0.1, 0.34)], 5)


def crates(y):
    crate(y, -0.85, 0.0, -0.1, 1.7, 1.5, 1.25)
    crate(y, 0.95, 0.0, 0.0, 1.5, 1.4, 1.05, 0.12, lid=False, fill=(0.62, 1.0, 0.35))
    crate(y, -0.75, 1.27, -0.1, 1.35, 1.2, 0.95, -0.2)
    if near(1):
        crate(y, 0.5, 0.0, 1.45, 1.1, 0.8, 0.6, 0.35, lid=False, fill=(1.75, 0.38, 0.18), rails=False)


def handcart(y):
    oak, plank, iron = y.on("beam", WEATHERED), y.on("plank", WEATHERED), y.on("iron")
    r, axle = 0.95, (0.95, 0.15)                                           # a wheel's radius; the axle's height and z
    for s in (-1, 1):
        x = s * 1.18
        if near(2):
            hoop_at(oak, x - 0.08, x + 0.08, r - 0.17, r, of(12, 10, 8), axle)
            for i in range(of(4, 3, 2)):                                   # spokes, each right across the hub
                a = math.pi * i / of(4, 3, 2)
                u = (0.0, math.cos(a) * (r - 0.1), math.sin(a) * (r - 0.1))
                timber(oak, (x, axle[0] - u[1], axle[1] - u[2]), (x, axle[0] + u[1], axle[1] + u[2]), 0.1, 0.12)
            if near(1):
                turned(iron, (x - 0.16, *axle), (1, 0, 0), [(0.17, 0.0), (0.17, 0.32)], 6)
        else:
            turned(oak, (x - 0.08, *axle), (1, 0, 0), [(r, 0.0), (r, 0.16)], 6)
        if near(2):                                                        # a side of the box, and the shaft under it
            box(plank, s * 0.92 - 0.05, s * 0.92 + 0.05, 1.12, 1.85, -1.5, 1.75)
        timber(oak, (s * 0.8, 1.05, -1.7), (s * 0.62, 1.4, 3.6), 0.15, 0.17)
        if near(1):
            timber(oak, (s * 0.74, 1.15, 1.95), (s * 0.74, FOOT, 2.05), 0.13, 0.13)
            for z in (-1.35, 0.1, 1.6):
                box(oak, s * 0.98 - 0.05, s * 0.98 + 0.05, 1.0, 2.0, z - 0.07, z + 0.07)
    box(plank, -0.95, 0.95, 1.08, 1.2 if near(2) else 1.8, -1.55, 1.8)
    if near(2):
        timber(oak, (-1.35, *axle), (1.35, *axle), 0.18, 0.18)
        for z in (-1.52, 1.75):
            box(plank, -0.95, 0.95, 1.12, 1.72, z - 0.05, z + 0.05)
        sack(y, (-0.45, 1.5, -1.2), (0.05, 0.1, 1), 1.0, HEMP, of(7, 6, 4))
        sack(y, (0.42, 1.5, 1.4), (0.0, 0.1, -1), 1.0, (1.35, 1.0, 0.6), of(7, 6, 4))
    if near(1):
        timber(oak, (-0.62, 1.38, 3.3), (0.62, 1.38, 3.3), 0.12, 0.12)


def hoop_at(m, x0, x1, r0, r1, sides, at):
    """A wheel's rim about an axle along x at (y, z)."""
    rings = []
    for i in range(sides + 1):
        c, s = math.cos(math.tau * i / sides), math.sin(math.tau * i / sides)
        rings.append([(x, at[0] + r * c, at[1] + r * s) for x, r in ((x0, r0), (x1, r0), (x1, r1), (x0, r1))])
    m.solid("door", rings)


THINGS = {"well": well, "stall_red": lambda y: stall(y, MADDER, bread), "stall_blue": lambda y: stall(y, WOAD, bolts),
    "stall_gold": lambda y: stall(y, WELD, crocks), "market_cross": market_cross, "barrels": barrels, "sacks": sacks,
    "crates": crates, "handcart": handcart}


def built(name):
    def at(level):
        y = Yard()
        THINGS[name](y)
        return {"wall": y.laid()}
    return at


def main():
    words = sys.argv[1:]
    out = words.pop(words.index("--out") + 1) if "--out" in words else None
    for name in [word for word in words if word != "--out"] or THINGS:
        hh.write(name, "tools/map3d/street", hh.levels(built(name)), out and os.path.join(out, name + ".glb"))


if __name__ == "__main__":
    main()
