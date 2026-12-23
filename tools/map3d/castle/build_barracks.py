#!/usr/bin/env python3
"""Builds the barracks of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/castle/build_barracks.py [out.glb]

In metres, twice life size like the houses: x along the house, y up, z towards its front, the ground
at 0. A long stone house under slates, for a garrison: below the armoury and the stores, each with a
door of its own; above one dormitory, a barred window with shutters to every pair of beds, reached
by a stone stair along the front wall; four hearths on the ridge. At its right end a lean-to on oak
posts, open on three sides, with the rack the spears stand in. The proportions are read off the
Tripo model of the same house.

The stone, the openings and the surfaces are stonework.py's. The file holds the house four times,
each time with less on it: its four levels of detail (palaces/hand_house.py).
"""
import sys

import numpy as np

from stonework import FOOT, PROUD, SHADED, WORN, Works, corner, flight, slit, slit_dressing, square_door, square_window, string  # noqa: I001
import hand_house as hh
from build_palaces import Face
from hand_house import block, near, of, shell, timber

NAME = "barracks"
L, D = 14.0, 6.2             # half the house's length; half its depth
UPPER = 5.6                  # the dormitory's floor
EAVE, RIDGE = 10.2, 17.2
RISE = (RIDGE - EAVE) / D
WINDOWS = (6.6, 0.72, 8.7)   # the dormitory's windows: sill, half their width, head
FRONT = (-11.6, -3.4, 0.6, 4.6, 8.6, 12.0)
BACK = (-11.6, -7.0, -2.4, 2.4, 7.0, 11.6)
LOFT = (12.4, 0.5, 14.1)     # the loft's window in each gable
DOORS = (4.6, 9.8)           # the ground floor's doors on the front
STAIR_DOOR = -7.6            # the dormitory's door, over the landing
LANDING = (-9.4, -6.0)
STAIR_W, STAIR_FOOT = 2.6, 2.6
HEARTHS = (-13.0, -5.0, 4.0, 13.0)
SHED, SHED_D = 5.0, 4.6      # how far the lean-to stands out at the right end; half its depth
SHED_HIGH, SHED_LOW = 8.0, 4.9


def walls(w):
    front, right, back, left = Face(0.0, D, "+z"), Face(L, 0.0, "+x"), Face(0.0, -D, "-z"), Face(-L, 0.0, "-x")
    sill, half, head = WINDOWS
    cut = near(2)
    holes = {"front": [(u - half, u + half, sill, head, 0.8) for u in FRONT if cut], "back": [(u - half, u + half, sill, head, 0.8) for u in BACK if cut],
        "right": [], "left": []}
    if cut:
        holes["front"] += [(u - 0.95, u + 0.95, 0.35, 3.95, 0.8) for u in DOORS] + [(STAIR_DOOR - 0.9, STAIR_DOOR + 0.9, UPPER, UPPER + 3.3, 0.8)]
        holes["back"].append((-0.95, 0.95, 0.35, 3.95, 0.8))
        holes["right"].append((-0.95, 0.95, 0.35, 3.95, 0.8))
    if near(1):
        for side, f, us in (("front", front, (7.2, 12.4)), ("back", back, (-9.4, -5.0, 5.0, 9.4)), ("left", left, (-2.6, 2.6))):
            for u in us:
                holes[side].append(slit(u, 1.7, 2.0))
                slit_dressing(w, f, u, 1.7, 2.0)
    shell(w.wall, [(front.p, -L, L, holes["front"]), (right.p, -D, D, holes["right"]), (back.p, -L, L, holes["back"]), (left.p, -D, D, holes["left"])], FOOT, EAVE)
    gables(w)
    for u in FRONT:
        square_window(w, front, u, *WINDOWS)
    for u in BACK:
        square_window(w, back, u, *WINDOWS)
    if near(2):
        for u in DOORS:
            square_door(w, front, u, 0.35, 0.95, 3.95)
        square_door(w, front, STAIR_DOOR, UPPER, 0.9, UPPER + 3.3)
        square_door(w, back, 0.0, 0.35, 0.95, 3.95)
        square_door(w, right, 0.0, 0.35, 0.95, 3.95)
        for f, half_long in ((front, L), (back, L)):
            string(w, f, -half_long, half_long, EAVE + 0.02, 0.3, 0.4)
    if near(1):
        for f, us in ((front, DOORS), (back, (0.0,))):
            for u in us:                                                   # the step before a door
                f.box(w.trim, u - 1.5, u + 1.5, FOOT, 0.35, -0.3, 1.0, shade=WORN)
        for f, y in ((right, LOFT[0]), (left, LOFT[0])):                         # the loft's window in each gable
            square_window(w, f, 0.0, y, LOFT[1], y + LOFT[2] - LOFT[0], shutters=False)
        for sx in (-1, 1):
            for sz in (-1, 1):
                corner(w, sx * L, sz * D, sx, sz, 0.0, EAVE - 0.4)
        for f in (front, back):
            f.box(w.trim, -L - 0.12, L + 0.12, FOOT, 0.9, -0.3, 0.2, head=0.2, shade=SHADED)


def gables(w):
    """The two gables, with the loft's window cut through the near part of each wall."""
    y0, half, y1 = LOFT
    under = lambda u: RIDGE - 0.1 - abs(u) * (RIDGE - EAVE) / D
    whole = [(-D, EAVE - 0.1), (D, EAVE - 0.1), (0.0, RIDGE - 0.1)]
    for f in (Face(L, 0.0, "+x"), Face(-L, 0.0, "-x")):
        prism = lambda outline, o0, o1: w.wall.solid("stone", [[f.p(a, b, o) for a, b in outline] for o in (o0, o1)])
        if not near(1):
            prism(whole, -1.5, 0.0)
            continue
        prism(whole, -1.5, -0.8)
        for s in (-1, 1):
            prism([(s * D, EAVE - 0.1), (s * half, EAVE - 0.1), (s * half, under(half))], -0.8, 0.0)
        prism([(-half, EAVE - 0.1), (half, EAVE - 0.1), (half, y0), (-half, y0)], -0.8, 0.0)
        prism([(-half, y1), (half, y1), (half, under(half)), (0.0, under(0.0)), (-half, under(half))], -0.8, 0.0)


def roof(w):
    end = Face(L, 0.0, "+x")
    for s in (-1, 1):
        low, top = (s * (D + 0.75), EAVE - 0.75 * RISE + 0.32), (0.0, RIDGE + 0.32)
        slab = lambda o: [end.p(a, b, o) for a, b in (low, top, (top[0], top[1] - 0.45), (low[0], low[1] - 0.4))]
        w.roof.solid("slate", [slab(-2 * L + 0.35), slab(-0.35)])
        for o in ((-0.6, 0.22), (-2 * L - 0.22, -2 * L + 0.6)) if near(2) else ():          # the gables' copings, over the slates
            a, b = (s * (D + 0.55), EAVE - 0.55 * RISE), (0.0, RIDGE)
            w.trim.solid("stone", [[end.p(p[0], p[1] + h, q) for p, h in ((a, 0.0), (b, 0.0), (b, 0.85), (a, 0.85))] for q in o], shade=SHADED)
            if near(1):                                                    # and the stone each stands on
                end.box(w.trim, *sorted((s * (D - 0.2), s * (D + 0.8))), EAVE - 0.9, EAVE + 0.35, *o, shade=SHADED)
    if near(1):
        end.box(w.metal, -0.16, 0.16, RIDGE + 0.2, RIDGE + 0.48, -2 * L + 0.6, -0.6, "door")
    for x in HEARTHS:
        block(w.wall, x - 0.85, x + 0.85, RIDGE - 1.6, RIDGE + 2.2, -0.8, 0.8, "stone")
        if near(2):
            block(w.trim, x - 1.1, x + 1.1, RIDGE + 2.2, RIDGE + 2.6, -1.05, 1.05, "stone")
        if near(1):
            f = Face(x, 0.0, "+z")
            w.trim.solid("stone", [[(x - r, y, -r + 0.05), (x + r, y, -r + 0.05), (x + r, y, r - 0.05), (x - r, y, r - 0.05)] for r, y in ((1.0, RIDGE + 2.55), (0.6, RIDGE + 3.1))])
            f.box(w.trim, -1.0, 1.0, RIDGE + 1.0, RIDGE + 1.25, -0.95, 0.95, shade=SHADED)


def stair(w):
    """The dormitory's stair: a landing before its door and a flight down along the front wall."""
    a, b = LANDING
    z0, z1 = D - 0.3, D + STAIR_W
    block(w.wall, a, b, FOOT, UPPER - 0.35, z0, z1, "stone")
    block(w.trim, a - 0.1, b, UPPER - 0.4, UPPER, z0, z1 + 0.1, "stone")
    flight(w, b, STAIR_FOOT, UPPER, z0, z1, False, True, of(12, 6, 1, 1))
    if near(2):
        block(w.wall, a, b, UPPER - 0.1, UPPER + 1.4, z1 - 0.5, z1, "stone")
        block(w.wall, a, a + 0.5, UPPER - 0.1, UPPER + 1.4, z0, z1 - 0.5, "stone")
    if near(1):
        block(w.trim, a - 0.08, b, UPPER + 1.4, UPPER + 1.62, z1 - 0.58, z1 + 0.08, "stone")
        block(w.trim, a - 0.08, a + 0.58, UPPER + 1.4, UPPER + 1.62, z0, z1 - 0.58, "stone")
        corner(w, a, z1, -1, 1, 0.0, UPPER - 0.5)


def lean_to(w):
    """The open shed at the right end: slates on oak posts, the garrison's spears in their rack."""
    x0, x1 = L, L + SHED
    fall = (SHED_HIGH - SHED_LOW) / SHED
    roofed = lambda z: [(x0 - 0.2, SHED_HIGH + 0.2 * fall, z), (x1 + 0.6, SHED_LOW - 0.6 * fall, z), (x1 + 0.6, SHED_LOW - 0.6 * fall + 0.35, z), (x0 - 0.2, SHED_HIGH + 0.2 * fall + 0.35, z)]
    w.roof.solid("slate", [roofed(-SHED_D - 0.5), roofed(SHED_D + 0.5)])
    posts = (-SHED_D + 0.3, 0.0, SHED_D - 0.3) if near(2) else (-SHED_D + 0.3, SHED_D - 0.3)
    post = x1 - 0.3
    for z in posts:
        block(w.oak, post - 0.26, post + 0.26, 0.3, SHED_LOW, z - 0.26, z + 0.26)
        if near(2):
            block(w.trim, post - 0.5, post + 0.5, FOOT, 0.5, z - 0.5, z + 0.5, "stone")
            timber(w.oak, (x0 - 0.1, SHED_HIGH - 0.25, z), (x1 + 0.4, SHED_LOW - 0.4 * fall - 0.05, z), 0.3, 0.34)          # a rafter
        if near(1):
            timber(w.oak, (post, SHED_LOW - 1.5, z), (post - 1.5, SHED_LOW + 0.55, z), 0.22, 0.26)                         # its brace
            for s in (-1, 1):
                if abs(z + s * 1.4) < SHED_D:
                    timber(w.oak, (post, SHED_LOW - 1.5, z), (post, SHED_LOW - 0.2, z + s * 1.3), 0.22, 0.24)
    if near(2):
        timber(w.oak, (post, SHED_LOW - 0.1, -SHED_D - 0.3), (post, SHED_LOW - 0.1, SHED_D + 0.3), 0.36, 0.4)                # the plate
        timber(w.oak, (x0 + 0.15, SHED_HIGH - 0.35, -SHED_D - 0.3), (x0 + 0.15, SHED_HIGH - 0.35, SHED_D + 0.3), 0.3, 0.4)
    if near(1):                                                                                                         # the rack
        a, b = 1.7, SHED_D - 0.4
        for y in (1.3, 3.0):
            timber(w.oak, (x0 + 0.75, y, a), (x0 + 0.75, y, b), 0.16, 0.2)
        for z in (a, b):
            timber(w.oak, (x0 + 0.75, 0.0, z), (x0 + 0.75, 3.2, z), 0.2, 0.2)
        for i in range(of(7, 4)):
            z = a + 0.3 + (b - a - 0.6) * i / of(6, 3)
            timber(w.oak, (x0 + 1.15, 0.0, z), (x0 + 0.6, 4.7, z), 0.09, 0.09)
            timber(w.metal, (x0 + 0.62, 4.6, z), (x0 + 0.53, 5.3, z), 0.2, 0.06, taper=0.15)


def built(at):
    """The house at one level."""
    w = Works()
    walls(w)
    roof(w)
    stair(w)
    lean_to(w)
    return w.surfaces()


def main():
    hh.write(NAME, "tools/map3d/castle", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None)


if __name__ == "__main__":
    main()
