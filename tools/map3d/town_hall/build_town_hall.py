#!/usr/bin/env python3
"""Builds the town hall of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/town_hall/build_town_hall.py [out.glb]

In metres, twice life size like the houses: x to the right, y up, z towards its front, the ground at
0. An open loggia of three arches below, one room of five windows above, a covered stair at the right
end, a bell turret on the ridge. Its measures are read off the Tripo model of the same hall. Every
piece is a closed solid (`Mason.solid`), and the pieces stand in one another.
"""
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import build_palaces as bp  # noqa: E402
from build_palaces import Face  # noqa: E402

NAME = "town_hall"
FOOT = -18.0                 # the footing's bottom, as under the houses
L, D = 12.45, 7.7            # half the length and half the depth of the hall
FLOOR = 7.2                  # the upper room's floor: the loggia's ceiling
EAVE, RIDGE = 18.0, 27.1
WALL = 1.4                   # the arcade's thickness
LOGGIA = 1.0                 # z of the wall behind the loggia
BAYS = (-7.4, 0.0, 7.4)      # the three arches, along the front
ARCH, SPRING = 2.5, 4.3      # an arch's half span and where it springs
WINDOWS = (-8.0, -4.0, 0.0, 4.0, 8.0)
SILL, LIGHT_W, LIGHT_TALL = 11.1, 2.3, 3.4
COURSE = 9.0
STAIR_W, STEPS, LANDING = 5.35, 12, (-5.9, -1.0)      # the stair's width; the landing from z to z
TURRET = (1.3, 30.6, 36.0)   # its radius, the head of its posts, its tip


def arch_head(m, f, middle, half, spring, top, o0, o1, steps=10):
    """The wall over one round arch, from foot to foot."""
    rings = []
    for i in range(steps + 1):
        a = math.pi * (1.0 - i / steps)
        u, y = middle + half * math.cos(a), spring + half * math.sin(a)
        rings.append([f.p(u, y, o0), f.p(u, y, o1), f.p(u, top, o1), f.p(u, top, o0)])
    m.solid("stone", rings)


def arcade(m, f, u0, u1, middles, half, spring, top, o0, o1):
    """Piers from the footing and a round arch between each pair, from u0 to u1."""
    edge = u0
    for c in middles:
        f.box(m, edge, c - half, FOOT, top, o0, o1)
        arch_head(m, f, c, half, spring, top, o0, o1)
        f.box(m, c - half - 0.25, c - half + 0.02, spring - 0.5, spring, o0 - 0.1, o1 + 0.2, shade=1.05)   # the imposts
        f.box(m, c + half - 0.02, c + half + 0.25, spring - 0.5, spring, o0 - 0.1, o1 + 0.2, shade=1.05)
        edge = c + half
    f.box(m, edge, u1, FOOT, top, o0, o1)


def light(m, f, u, sill, w, tall, steps=4):
    """One window, made once: a pointed head, one mullion, a sill."""
    outline = [(-w / 2, 0.0)] + [(a, b + tall) for a, b in bp.pointed(w, steps)] + [(w / 2, 0.0)]
    m.solid("glass", [[f.p(u + a, sill + b, o) for a, b in outline] for o in (-0.2, 0.06)])
    bp.sweep(m, f, outline, 0.32, 0.4, u, sill, 1.04)
    f.box(m, u - w / 2 - 0.5, u + w / 2 + 0.5, sill - 0.5, sill, -0.3, 0.62, head=0.25, shade=1.04)
    f.box(m, u - 0.11, u + 0.11, sill, sill + tall + 0.55 * w, -0.1, 0.26)


def leaf(m, f, u, sill, w, tall):
    """A door's boards under a pointed head, in a plain frame."""
    outline = [(-w / 2, 0.0)] + [(a, b + tall) for a, b in bp.pointed(w, 4)] + [(w / 2, 0.0)]
    m.solid("door", [[f.p(u + a, sill + b, o) for a, b in outline] for o in (-0.2, 0.08)])
    bp.sweep(m, f, outline, 0.36, 0.45, u, sill, 1.04)


def gable(m, e, w, rise):
    """A gable's coping over the slates, its crockets and the pinnacle on its point."""
    for s in (-1, 1):
        a, b = (s * (w + 0.5), EAVE - 0.5 * rise), (0.0, RIDGE)
        m.solid("stone", [[e.p(p[0], p[1] + h, o) for p, h in ((a, 0.0), (b, 0.0), (b, 1.3), (a, 1.3))] for o in (-0.9, 0.35)], shade=1.05)
        for i in range(1, 5):
            t = i / 5
            p = e.p(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t + 1.1, -0.27)
            bp.lathe(m, p[0], p[2], [(0.0, p[1]), (0.36, p[1] + 0.4), (0.0, p[1] + 1.1)], 5, smooth=False)
    p = e.p(0, 0, -0.27)
    bp.pinnacle(m, p[0], p[2], 0.6, RIDGE + 0.5, RIDGE + 4.2)


def hall(m):
    """The room above under its roof, the closed half below it and the loggia's floor."""
    end = Face(L, 0.0, "+x")
    rise = (RIDGE - EAVE) / D
    body = [(-D, FLOOR), (D, FLOOR), (D, EAVE), (0.0, RIDGE - 0.3), (-D, EAVE)]
    m.solid("stone", [[end.p(a, b, o) for a, b in body] for o in (-2 * L, 0.0)])
    for s in (-1, 1):
        low, top = (s * (D + 0.75), EAVE - 0.75 * rise + 0.35), (0.0, RIDGE + 0.3)
        slab = lambda o: [end.p(a, b, o) for a, b in (low, top, (top[0], top[1] - 0.6), (low[0], low[1] - 0.6))]
        m.solid("slate", [slab(-2 * L + 0.3), slab(-0.3)])
    end.box(m, -0.3, 0.3, RIDGE - 0.1, RIDGE + 0.6, -2 * L + 0.3, -0.3, shade=0.8)
    m.solid("stone", [[(-L, y, -D + 0.6), (L, y, -D + 0.6), (L, y, LOGGIA), (-L, y, LOGGIA)] for y in (FOOT, FLOOR)])
    m.solid("stone", [[(-L, y, LOGGIA), (L, y, LOGGIA), (L, y, D), (-L, y, D)] for y in (FOOT, 0.3)], shade=0.85)
    for e in (Face(-L, 0.0, "-x"), end):
        gable(m, e, D, rise)
    for sx in (-1, 1):
        for sz in (-1, 1):
            bp.pinnacle(m, sx * (L - 0.1), sz * (D + 0.05), 0.62, EAVE - 1.6, EAVE + 4.6)


def faces(m):
    """The four sides: the arcades, the windows, the mouldings."""
    front, back = Face(0.0, D, "+z"), Face(0.0, -D, "-z")
    left, right = Face(-L, 0.0, "-x"), Face(L, 0.0, "+x")
    arcade(m, front, -L, L, BAYS, ARCH, SPRING, FLOOR, -WALL, 0.0)
    arcade(m, back, -L, L, BAYS, ARCH, SPRING, FLOOR, -0.6, 0.0)                    # blind: the wall stands behind it
    middle = (LOGGIA + D) / 2
    arcade(m, left, LOGGIA, D, (middle,), 1.8, SPRING, FLOOR, -WALL, 0.0)           # the loggia's open end
    left.box(m, -D, LOGGIA, FOOT, FLOOR, -0.6, 0.0)
    right.box(m, -D, D, FOOT, FLOOR, -WALL, 0.0)                                    # its other end is closed: the stair stands there
    for f in (front, back):
        for u in WINDOWS:
            light(m, f, u, SILL, LIGHT_W, LIGHT_TALL)
        bp.course(m, f, -L, L, COURSE)
        f.box(m, -L - 0.2, L + 0.2, EAVE - 0.9, EAVE, -0.4, 0.75, shade=1.04)       # the cornice under the eave
    for f in (left, right):
        bp.course(m, f, -D, D, COURSE)
        light(m, f, 0.0, 20.4, 2.2, 1.6)                                            # the gable's window
    for u in (-3.3, 0.0, 3.3):
        light(m, left, u, SILL, LIGHT_W, LIGHT_TALL)
    light(m, left, -3.3, 1.6, 2.6, 2.2)
    for f, u0, u1 in ((back, -L, L), (left, -D, LOGGIA)):
        f.box(m, u0 - 0.3, u1 + 0.3, FOOT, 0.9, -0.3, 0.35, head=0.25, shade=0.94)  # the plinth
    inner = Face(0.0, LOGGIA, "+z")                                                 # the wall behind the loggia
    leaf(m, inner, BAYS[1], 0.3, 2.8, 2.6)
    for u in (BAYS[0], BAYS[2]):
        light(m, inner, u, 1.6, 2.6, 2.2)


def dormers(m):
    rise = (RIDGE - EAVE) / D
    foot = 20.6
    for z, out in ((D - (foot - EAVE) / rise, "+z"), (-D + (foot - EAVE) / rise, "-z")):
        bp.dormer(m, Face(0.0, z, out), 0.0, foot, 2.7, 2.3, 4.0)


def turret(m):
    """The bell turret on the ridge: an eight-sided foot, eight posts, a slated spire."""
    r, spring, tip = TURRET
    y0 = RIDGE
    bp.lathe(m, 0.0, 0.0, [(r * 1.12, y0 - 3.0), (r * 1.12, y0 + 1.3)], 8, smooth=False)
    bp.lathe(m, 0.0, 0.0, [(r * 1.3, y0 + 1.1), (r * 1.3, y0 + 1.5)], 8, smooth=False, shade=1.05)
    for i in range(8):
        a = i * math.tau / 8
        Face(0.0, 0.0, (math.cos(a), 0.0, math.sin(a))).box(m, -0.16, 0.16, y0 + 1.4, spring - 0.3, r * 0.8, r * 1.1)
    bp.lathe(m, 0.0, 0.0, [(r * 1.25, spring - 0.5), (r * 1.25, spring)], 8, smooth=False, shade=1.05)
    bp.lathe(m, 0.0, 0.0, [(0.14, spring - 0.6), (0.4, spring - 1.5), (0.62, spring - 2.1), (0.62, spring - 2.2)], 8, shade=0.6)   # the bell
    bp.lathe(m, 0.0, 0.0, [(r * 1.5, spring - 0.15), (r * 0.72, spring + (tip - spring) * 0.42), (0.08, tip - 1.2)], 8, "slate", smooth=False)
    bp.lathe(m, 0.0, 0.0, [(0.0, tip - 1.8), (0.3, tip - 1.3), (0.0, tip)], 6, smooth=False, shade=0.7)


def stair(m):
    """The covered stair at the right end: twelve steps up from the front to a landing, a lean-to over it."""
    f = Face(L, 0.0, "+x")                                # u runs to the back
    run = (D - LANDING[1]) / STEPS
    for i in range(STEPS):
        f.box(m, -D + i * run, -D + (i + 1) * run, FOOT, (i + 1) * FLOOR / STEPS, 0.0, STAIR_W - 0.5, shade=0.9)
    f.box(m, -LANDING[1], -LANDING[0], FOOT, FLOOR, 0.0, STAIR_W - 0.5, shade=0.9)
    x0, x1 = L + STAIR_W - 0.5, L + STAIR_W
    rail = 1.3
    tops = ((D, FLOOR / STEPS + rail), (LANDING[1], FLOOR + rail), (LANDING[0] - 0.5, FLOOR + rail))
    m.solid("stone", [[(x0, FOOT, z), (x1, FOOT, z), (x1, y, z), (x0, y, z)] for z, y in tops])
    f.box(m, -LANDING[0], -LANDING[0] + 0.5, FOOT, FLOOR + rail, 0.0, STAIR_W - 0.5)
    leaf(m, f, -(LANDING[0] + LANDING[1]) / 2, FLOOR, 2.0, 2.4)                     # the upper room's door
    high, low, reach = 15.1, 11.2, STAIR_W + 0.55                                   # the lean-to: at the wall, at its eave
    slab = lambda z: [(L, high, z), (L + reach, low, z), (L + reach, low - 0.4, z), (L, high - 0.4, z)]
    m.solid("slate", [slab(LANDING[0] - 0.7), slab(LANDING[1] + 1.2)])
    post = L + STAIR_W - 0.25
    under = high - (post - L) * (high - low) / reach - 0.4
    for z in (LANDING[0] - 0.25, LANDING[1] + 0.75):
        m.solid("door", [[(post - 0.2, y, z - 0.2), (post + 0.2, y, z - 0.2), (post + 0.2, y, z + 0.2), (post - 0.2, y, z + 0.2)] for y in (FLOOR + rail - 0.1, under)])
    m.solid("door", [[(post - 0.2, under - 0.45, z), (post + 0.2, under - 0.45, z), (post + 0.2, under, z), (post - 0.2, under, z)]
        for z in (LANDING[0] - 0.6, LANDING[1] + 1.1)])


def town_hall(m):
    hall(m)
    faces(m)
    dormers(m)
    turret(m)
    stair(m)


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(bp.OUT, NAME, NAME + ".glb")
    m = bp.Mason()
    town_hall(m)
    points = np.array(sum((o["p"] for o in m.out.values()), []))
    tris = {s: len(o["p"]) // 3 for s, o in m.out.items()}
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    bp.write_glb(out, NAME, {s: o for s, o in m.out.items() if o["p"]})
    print(NAME, tris, sum(tris.values()), "from", points.min(0).round(2), "to", points.max(0).round(2))


if __name__ == "__main__":
    main()
