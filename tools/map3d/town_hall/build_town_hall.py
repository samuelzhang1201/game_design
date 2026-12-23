#!/usr/bin/env python3
"""Builds the town hall of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/town_hall/build_town_hall.py [out.glb]

In metres, twice life size like the houses: x to the right, y up, z towards its front, the ground at
0. An open loggia of three arches below, one room of five windows above, a covered stair at the right
end, a bell turret on the ridge. Its measures are read off the Tripo model of the same hall. Every
piece is a closed solid (`Mason.solid`), and the pieces stand in one another.

The file holds the hall four times, each time with less on it: its four levels of detail
(palaces/hand_house.py). Three kinds of surface, bound in scenes/models/buildings/town_hall.tscn:

  * wall: the town wall's ashlar, laid by the metre as the mason lays it;
  * roof: the merchants' atlas (assets/3D/buildings/town_kit/), its slates for the roofs and its
    boards for the doors and the stair's posts;
  * window: the town's glass, by the metre; each window's vertex colour is its own number.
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
# The whole blocks of the town wall's ashlar picture that are wide enough for a wedge stone, as parts
# of the picture (left, top, right, bottom), each a little inside its joints.
BLOCKS = ((0.150, 0.017, 0.454, 0.188), (0.483, 0.017, 0.761, 0.188), (0.048, 0.217, 0.268, 0.388),
    (0.297, 0.217, 0.649, 0.388), (0.034, 0.417, 0.364, 0.594), (0.323, 0.624, 0.731, 0.796), (0.191, 0.825, 0.494, 0.983))


def arch_head(m, f, middle, half, spring, top, o0, o1):
    """The wall over one round arch, from foot to foot."""
    steps = of(10, 6, 4, 2)
    rings = []
    for i in range(steps + 1):
        a = math.pi * (1.0 - i / steps)
        u, y = middle + half * math.cos(a), spring + half * math.sin(a)
        rings.append([f.p(u, y, o0), f.p(u, y, o1), f.p(u, top, o1), f.p(u, top, o0)])
    m.solid("stone", rings)


def in_block(m, f, first, last, a, pick):
    """The stone surface's corners from `first` to `last`, a piece of an arch's ring at the angle
    `a`, take their picture from inside ONE block of the ashlar, so that no joint crosses the piece:
    each flat face is laid along the ring, by the metre where a block has the room for it and
    smaller where none has. `pick` says which of the blocks that fit, and where in it."""
    o = m.out["stone"]
    zero = np.array(f.p(0.0, 0.0, 0.0))
    along, across, out = (np.array(f.p(*v)) - zero for v in
        ((-math.sin(a), math.cos(a), 0.0), (math.cos(a), math.sin(a), 0.0), (0.0, 0.0, 1.0)))
    faces = []
    for at in range(first, last, 6):                    # the mason's faces here are four-sided: six corners
        own, normal = np.array(o["p"][at:at + 6]), np.array(o["n"][at])
        flat = [axis for axis in (along, across, out) if abs(axis @ normal) < 0.7][:2]
        laid = np.column_stack([own @ axis for axis in flat])
        faces.append((at, laid - (laid.min(0) + laid.max(0)) / 2))
    need = np.max([2 * abs(laid).max(0) for _, laid in faces], axis=0)
    room = lambda block: np.array((block[2] - block[0], block[3] - block[1])) * bp.TILE_M["stone"]
    fits = [block for block in BLOCKS if (room(block) >= need).all()] or [max(BLOCKS, key=lambda block: room(block)[0])]
    block = fits[pick % len(fits)]
    scale = min(1.0, *(room(block) / need))
    spare = room(block)[0] - need[0] * scale
    middle = np.array(((block[0] + block[2]) / 2 + spare * ((pick * 0.37) % 1.0 - 0.5) / bp.TILE_M["stone"], (block[1] + block[3]) / 2))
    for at, laid in faces:
        o["uv"][at:at + 6] = (middle + laid * scale / bp.TILE_M["stone"]).tolist()


def voussoirs(m, f, middle, half, spring, o):
    """The ring of wedge stones round an arch, standing out of the wall, each stone on its own block
    of the ashlar (`in_block`). From the second level on it is one ring in six pieces."""
    wide, out = 0.6, 0.1
    at = lambda a, r, d: f.p(middle + r * math.cos(a), spring + r * math.sin(a), o + d)
    ring = lambda a: [at(a, half, -0.1), at(a, half + wide, -0.1), at(a, half + wide, out), at(a, half, out)]
    laid = m.out["stone"]["p"]
    seed = int(round(middle + 3 * half))
    if not near(0):
        first = len(laid)
        m.solid("stone", [ring(math.pi * (1.0 - i / 6)) for i in range(7)], shade=1.06)
        for k in range(6):                                 # each piece's four faces, then the two ends
            in_block(m, f, first + 24 * k, first + 24 * (k + 1), math.pi * (1.0 - (k + 0.5) / 6), seed + 3 * k)
        in_block(m, f, first + 144, first + 150, math.pi, seed)
        in_block(m, f, first + 150, len(laid), 0.0, seed + 15)
        return
    stones = 2 * int(math.pi * (half + wide / 2) / 1.3) + 1          # an odd number: one stone is the key
    joint = 0.03 / half
    for k in range(stones):
        ends = (k * math.pi / stones + joint, (k + 1) * math.pi / stones - joint)
        first = len(laid)
        m.solid("stone", [ring(a) for a in ends], shade=1.06)
        in_block(m, f, first, len(laid), sum(ends) / 2, seed + 3 * k)


def arcade(m, f, u0, u1, middles, half, spring, top, o0, o1):
    """Piers from the footing and a round arch between each pair, from u0 to u1."""
    edge = u0
    for c in middles:
        f.box(m, edge, c - half, FOOT, top, o0, o1)
        arch_head(m, f, c, half, spring, top, o0, o1)
        if near(1):
            voussoirs(m, f, c, half, spring, o1)
        if near(0):                                    # the imposts
            f.box(m, c - half - 0.25, c - half + 0.02, spring - 0.5, spring, o0 - 0.1, o1 + 0.2, shade=1.05)
            f.box(m, c + half - 0.02, c + half + 0.25, spring - 0.5, spring, o0 - 0.1, o1 + 0.2, shade=1.05)
        edge = c + half
    f.box(m, edge, u1, FOOT, top, o0, o1)


def pointed(w, tall):
    """A light's or a door's outline: up its left side, over its point and down its right."""
    return [(-w / 2, 0.0)] + [(a, b + tall) for a, b in bp.pointed(w, of(4, 3, 2, 1))] + [(w / 2, 0.0)]


def light(m, f, u, sill, w, tall, lamp=None):
    """One window, made once: a pointed head, one mullion, a sill. It lights by itself, or with the
    windows that share its `lamp`."""
    outline = pointed(w, tall)
    m.solid("glass", [[f.p(u + a, sill + b, o) for a, b in outline] for o in (-0.2, 0.06)], shade=lamp or hh.lamp(f.p(u, sill, 0.0)))
    if near(0):
        bp.sweep(m, f, outline, 0.32, 0.4, u, sill, 1.04)
    if near(1):
        f.box(m, u - w / 2 - 0.5, u + w / 2 + 0.5, sill - 0.5, sill, -0.3, 0.62, head=0.25, shade=1.04)
        f.box(m, u - 0.11, u + 0.11, sill, sill + tall + 0.55 * w, -0.1, 0.26)


def leaf(m, f, u, sill, w, tall):
    """A door's boards under a pointed head, in a plain frame."""
    outline = pointed(w, tall)
    m.solid("door", [[f.p(u + a, sill + b, o) for a, b in outline] for o in (-0.2, 0.08)])
    if near(0):
        bp.sweep(m, f, outline, 0.36, 0.45, u, sill, 1.04)


def spike(m, x, z, half, y0, y1):
    """A pinnacle; from far a plain shaft under a point."""
    if near(1):
        bp.pinnacle(m, x, z, half, y0, y1)
    elif near(2):
        neck = y0 + (y1 - y0) * 0.42
        m.solid("stone", [[(x + a * half, y, z + b * half) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for y in (y0, neck)])
        bp.pyramid(m, x, z, half, neck, y1)


def gable(m, e, w, rise):
    """A gable's coping over the slates, its crockets and the pinnacle on its point."""
    for s in (-1, 1):
        a, b = (s * (w + 0.5), EAVE - 0.5 * rise), (0.0, RIDGE)
        if near(2):
            m.solid("stone", [[e.p(p[0], p[1] + h, o) for p, h in ((a, 0.0), (b, 0.0), (b, 1.3), (a, 1.3))] for o in (-0.9, 0.35)], shade=1.05)
        for i in range(1, 5 if near(0) else 1):
            t = i / 5
            p = e.p(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t + 1.1, -0.27)
            bp.lathe(m, p[0], p[2], [(0.0, p[1]), (0.36, p[1] + 0.4), (0.0, p[1] + 1.1)], 5, smooth=False)
    p = e.p(0, 0, -0.27)
    spike(m, p[0], p[2], 0.4, RIDGE + 0.4, RIDGE + 2.9)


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
    if near(1):
        end.box(m, -0.3, 0.3, RIDGE - 0.1, RIDGE + 0.6, -2 * L + 0.3, -0.3, shade=0.8)
    m.solid("stone", [[(-L, y, -D), (L, y, -D), (L, y, LOGGIA), (-L, y, LOGGIA)] for y in (FOOT, FLOOR)])
    m.solid("stone", [[(-L, y, LOGGIA), (L, y, LOGGIA), (L, y, D), (-L, y, D)] for y in (FOOT, 0.3)], shade=0.85)
    for e in (Face(-L, 0.0, "-x"), end):
        gable(m, e, D, rise)
    for sx in (-1, 1):
        for sz in (-1, 1):
            spike(m, sx * (L - 0.1), sz * (D + 0.05), 0.62, EAVE - 1.6, EAVE + 4.6)


def faces(m):
    """The four sides: the arcades, the windows, the mouldings."""
    front, back = Face(0.0, D, "+z"), Face(0.0, -D, "-z")
    left, right = Face(-L, 0.0, "-x"), Face(L, 0.0, "+x")
    arcade(m, front, -L, L, BAYS, ARCH, SPRING, FLOOR, -WALL, 0.0)
    arcade(m, left, LOGGIA, D - WALL, ((LOGGIA + D - WALL) / 2,), 1.8, SPRING, FLOOR, -WALL, 0.0)   # the loggia's open end
    right.box(m, -D + WALL, -LOGGIA, FOOT, FLOOR, -WALL, 0.0)                       # its other end is closed: the stair stands there
    room = hh.lamp((0.0, SILL, 0.0))                                                # the great room is one room: its windows light together
    for f in (front, back):
        for u in WINDOWS:
            light(m, f, u, SILL, LIGHT_W, LIGHT_TALL, room)
        if near(1):
            bp.course(m, f, -L, L, COURSE)
            f.box(m, -L - 0.2, L + 0.2, EAVE - 0.9, EAVE, -0.4, 0.75, shade=1.04)   # the cornice under the eave
    for u in (-3.3, 0.0, 3.3):
        light(m, left, u, SILL, LIGHT_W, LIGHT_TALL, room)
    for f in (left, right):
        if near(1):
            bp.course(m, f, -D, D, COURSE)
        if near(2):
            light(m, f, 0.0, 20.4, 2.2, 1.6)                                        # the gable's window
    inner = Face(0.0, LOGGIA, "+z")                                                 # the wall behind the loggia
    leaf(m, inner, BAYS[1], 0.3, 2.8, 2.6)
    if near(2):
        light(m, left, -3.3, 1.6, 2.6, 2.2)
        for u in (BAYS[0], BAYS[2]):
            light(m, inner, u, 1.6, 2.6, 2.2)
    if near(1):
        for f, u0, u1 in ((back, -L, L), (left, -D, LOGGIA)):
            f.box(m, u0 - 0.3, u1 + 0.3, FOOT, 0.9, -0.3, 0.35, head=0.25, shade=0.94)   # the plinth


def dormer(m, f, y, w, tall, back):
    """A gabled window on the roof; from the second level on without its tracery."""
    if near(0):
        bp.dormer(m, f, 0.0, y, w, tall, back)
        return
    peak = 1.05 * w
    body = [(-w / 2, 0), (w / 2, 0), (w / 2, tall), (0, tall + peak * 0.95), (-w / 2, tall)]
    m.solid("stone", [[f.p(a, y + b, o) for a, b in body] for o in (-back, -0.3)])
    for s in (-1, 1):
        a, b = (s * (w / 2 + 0.35), tall - 0.7), (0.0, tall + peak)
        m.solid("slate", [[f.p(q[0], y + q[1] + h, o) for q, h in ((a, 0.0), (b, 0.0), (b, 0.34), (a, 0.34))] for o in (-back - 1.0, -0.2)])
    f.box(m, -w * 0.26, w * 0.26, y + 0.9, y + 0.9 + tall * 0.75, -0.35, -0.24, "glass")


def dormers(m):
    rise = (RIDGE - EAVE) / D
    foot = 20.6
    for z, out in ((D - (foot - EAVE) / rise, "+z"), (-D + (foot - EAVE) / rise, "-z")):
        dormer(m, Face(0.0, z, out), foot, 2.7, 2.3, 4.0)


def turret(m):
    """The bell turret on the ridge: a foot, posts with the sky between them, a slated spire."""
    r, spring, tip = TURRET
    y0 = RIDGE
    sides, posts = of(8, 8, 8, 4), of(8, 8, 4, 4)
    bp.lathe(m, 0.0, 0.0, [(r * 1.12, y0 - 3.0), (r * 1.12, y0 + 1.3)], sides, smooth=False)
    if near(1):
        bp.lathe(m, 0.0, 0.0, [(r * 1.3, y0 + 1.1), (r * 1.3, y0 + 1.5)], sides, smooth=False, shade=1.05)
    for i in range(posts):
        a = i * math.tau / posts
        Face(0.0, 0.0, (math.cos(a), 0.0, math.sin(a))).box(m, -0.16, 0.16, y0 + 1.3, spring - 0.3, r * 0.8, r * 1.1)
    bp.lathe(m, 0.0, 0.0, [(r * 1.25, spring - 0.5), (r * 1.25, spring)], sides, smooth=False, shade=1.05)
    if near(0):                                         # the bell
        bp.lathe(m, 0.0, 0.0, [(0.14, spring - 0.6), (0.4, spring - 1.5), (0.62, spring - 2.1), (0.62, spring - 2.2)], 8, shade=0.6)
    bp.lathe(m, 0.0, 0.0, [(r * 1.5, spring - 0.15), (r * 0.72, spring + (tip - spring) * 0.42), (0.08, tip - 1.2)], sides, "slate", smooth=False)
    if near(1):
        bp.lathe(m, 0.0, 0.0, [(0.0, tip - 1.8), (0.3, tip - 1.3), (0.0, tip)], 6, smooth=False, shade=0.7)


def stair(m):
    """The covered stair at the right end: twelve steps up from the front to a landing, a lean-to over
    it. The parapet's top is the hall's string course, which runs on round the stair's blank sides."""
    f = Face(L, 0.0, "+x")                                # u runs to the back
    x0, x1 = L + STAIR_W - 0.5, L + STAIR_W
    rail = COURSE - FLOOR
    if near(1):
        run = (D - LANDING[1]) / STEPS
        for i in range(STEPS):
            f.box(m, -D + i * run, -D + (i + 1) * run, FOOT, (i + 1) * FLOOR / STEPS, 0.0, STAIR_W - 0.5, shade=0.9)
    else:                                                 # from far the flight is one slope
        m.solid("stone", [[(x, FOOT, D), (x, FOOT, LANDING[1]), (x, FLOOR, LANDING[1]), (x, FLOOR / STEPS, D)] for x in (L, x0)], shade=0.9)
    f.box(m, -LANDING[1], -LANDING[0], FOOT, FLOOR, 0.0, STAIR_W - 0.5, shade=0.9)
    tops = ((D, FLOOR / STEPS + rail), (LANDING[1], FLOOR + rail), (LANDING[0] - 0.5, FLOOR + rail))
    m.solid("stone", [[(x0, FOOT, z), (x1, FOOT, z), (x1, y, z), (x0, y, z)] for z, y in tops])
    f.box(m, -LANDING[0], -LANDING[0] + 0.5, FOOT, FLOOR + rail, 0.0, STAIR_W - 0.5)
    if near(1):
        bp.course(m, Face(L + STAIR_W / 2, LANDING[0] - 0.5, "-z"), -STAIR_W / 2, STAIR_W / 2, COURSE)
        bp.course(m, Face(x1, 0.0, "+x"), -LANDING[1], -LANDING[0] + 0.5, COURSE)
    if near(2):
        leaf(m, f, -(LANDING[0] + LANDING[1]) / 2, FLOOR, 2.0, 2.4)                 # the upper room's door
    high, low, reach = 15.1, 11.2, STAIR_W + 0.55                                   # the lean-to: at the wall, at its eave
    slab = lambda z: [(L, high, z), (L + reach, low, z), (L + reach, low - 0.4, z), (L, high - 0.4, z)]
    m.solid("slate", [slab(LANDING[0] - 0.7), slab(LANDING[1] + 1.2)])
    post = L + STAIR_W - 0.25
    under = high - (post - L) * (high - low) / reach - 0.4
    if near(2):
        for z in (LANDING[0] - 0.25, LANDING[1] + 0.75):
            m.solid("door", [[(post - 0.2, y, z - 0.2), (post + 0.2, y, z - 0.2), (post + 0.2, y, z + 0.2), (post - 0.2, y, z + 0.2)] for y in (FLOOR + rail - 0.1, under)])
    if near(1):
        m.solid("door", [[(post - 0.2, under - 0.45, z), (post + 0.2, under - 0.45, z), (post + 0.2, under, z), (post - 0.2, under, z)]
            for z in (LANDING[0] - 0.6, LANDING[1] + 1.1)])


def town_hall(m):
    hall(m)
    faces(m)
    if near(2):
        dormers(m)
    turret(m)
    stair(m)


def built(at):
    """The hall at one level: its roof, wall and window surfaces."""
    m = bp.Mason()
    town_hall(m)
    slates = hh.lay(m.out["slate"], bp.TILE_M["slate"], *hh.MERCHANTS["slate"])
    boards = hh.lay(m.out["door"], bp.TILE_M["door"], *hh.MERCHANTS["boards"])
    return {"roof": hh.join(slates, boards), "wall": m.out["stone"], "window": m.out["glass"]}


def main():
    hh.write(NAME, "tools/map3d/town_hall", hh.levels(built), sys.argv[1] if len(sys.argv) > 1 else None)


if __name__ == "__main__":
    main()
