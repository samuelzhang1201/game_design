#!/usr/bin/env python3
"""Builds the two castle keeps of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/castle/build_keeps.py [keep_square] [keep_round] [--out folder]

In metres, twice life size like the houses: x to the right, y up, z towards the front, where the
entrance is, the ground at 0 and the origin in the middle of the keep (its stair stands out before
it). Walls go down to FOOT.

  * keep_square: a hall keep with a turret at each corner and flat buttresses between them. A stair
    along the front wall climbs to a landing on open arches and the door on the first floor. Behind
    the battlement one walks round a low slate roof; doors lead from the walk into the turrets.
  * keep_round: a great tower on a sloping foot. Its battlement stands out on corbels, open between
    them, and a steep slate cap stands back behind the walk. A straight stair and a bridge of oak
    lead to the door on the first floor.

Their stone, openings and surfaces are stonework.py's. The file holds each keep four times, each
time with less on it: its four levels of detail (palaces/hand_house.py).

The flag is the game's: it hangs from POLE, the point each keep's pole ends at.
"""
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import build_palaces as bp  # noqa: E402
import hand_house as hh  # noqa: E402
from build_palaces import Face, lathe  # noqa: E402
from hand_house import arch_head, block, near, of, shell, timber  # noqa: E402
from stonework import (FOOT, PROUD, SHADED, WORN, Works, corner, door, jambs, merlon, opening, round_arch,  # noqa: E402
    slit, slit_dressing, string, window)

SILL, CREST = 1.8, 3.6       # a battlement's height over its walk: at a gap, at a merlon

# keep_square
HALF, TURRET = 11.0, 5.8     # half the body's side; a turret's side
REACH = 12.0                 # from the middle to a turret's outer face
WALK, TOP = 48.0, 56.0       # the walk on the body; the turrets' own
FLOOR = 9.0                  # the first floor: the door's sill and the landing
BAY = 3.55                   # from a face's middle to the middle of each of its two bays
POLE = {"keep_square": (-9.1, 72.0, -9.1), "keep_round": (0.0, 64.0, 0.0)}


def pole(w, name, foot):
    """The flagpole; the flag comes from the game."""
    x, top, z = POLE[name]
    if near(2):
        lathe(w.oak, x, z, [(0.22, foot), (0.14, top - 0.4)], of(8, 6, 4), "door")
        lathe(w.metal, x, z, [(0.0, top - 0.5), (0.3, top - 0.25), (0.0, top)], of(8, 6, 4), "door")
    else:
        block(w.oak, x - 0.2, x + 0.2, foot, top, z - 0.2, z + 0.2)


# --- the square keep -------------------------------------------------------------------------------

def square_faces(half, at=(0.0, 0.0)):
    """The four sides of a square, once round it as `shell` wants them."""
    x, z = at
    return {"front": Face(x, z + half, "+z"), "right": Face(x + half, z, "+x"), "back": Face(x, z - half, "-z"), "left": Face(x - half, z, "-x")}


def battered(m, x, z, half, out, top):
    """A sloping foot: `out` at the ground, none at `top`."""
    ring = lambda r, y: [(x - r, y, z - r), (x + r, y, z - r), (x + r, y, z + r), (x - r, y, z + r)]
    m.solid("stone", [ring(half + out, FOOT), ring(half + out, 0.0), ring(half, top)])


HALL = (23.0, 1.75, 27.6)            # the hall's pairs: sill, half the opening, where the arch springs
UPPER = (35.5, 0.95, 38.2)           # the upper chambers' single windows


def square_body(w):
    faces = square_faces(HALF)
    openings = {}
    for side, f in faces.items():
        holes = []
        for s in (-1, 1):
            u = s * BAY
            if near(2):
                holes.append(opening(u, *HALL))
                if not (side == "back" and s > 0):
                    holes.append(opening(u, *UPPER))
            if near(2) and not (side == "front" and s < 0):
                holes.append(slit(u, 12.5))
                if near(1):
                    slit_dressing(w, f, u, 12.5)
        openings[side] = holes
    openings["front"].append((-BAY - 1.25, -BAY + 1.25, FLOOR, FLOOR + 4.95, 1.3))
    shell(w.wall, [(f.p, -HALF, HALF, openings[side]) for side, f in faces.items()], FOOT, WALK if near(2) else WALK + SILL)
    if near(2):
        battered(w.wall, 0.0, 0.0, HALF, 1.5, 6.5)
    else:
        battered(w.wall, 0.0, 0.0, REACH, 1.4, 6.5)                        # from far one foot under body and turrets,
        block(w.trim, -HALF - 0.24, HALF + 0.24, WALK - 0.9, WALK - 0.4, -HALF - 0.24, HALF + 0.24, "stone")     # and one string
    for side, f in faces.items():
        inner = REACH - TURRET + 0.3                                       # as far as the turrets
        for s in (-1, 1):
            window(w, f, s * BAY, *HALL, 2)
            if near(2) and not (side == "back" and s > 0):
                window(w, f, s * BAY, *UPPER, 1)
        for y in (20.5, 33.0, WALK - 0.4) if near(2) else ():
            string(w, f, -inner, inner, y)
        for top, out in ((34.0, 0.85), (45.0, 0.5)):                      # the flat buttress, in two stages
            if near(2):
                f.box(w.wall, -1.15, 1.15, FOOT, top, -0.3, out, head=0.9 * out + 0.4)
        if near(2):
            f.box(w.wall, -1.5, 1.5, FOOT, 7.0, -0.3, 2.0, head=5.5)
        for s in (-1, 1):
            if near(1):
                f.box(w.trim, *sorted((s * 1.15 + s * PROUD * 0.5, s * 0.62)), 5.5, 33.4, -0.2, 0.85 + PROUD * 0.5, shade=SHADED)


def square_battlement(w):
    """The walk's paving, its parapet, and the low roof inside it."""
    edge = REACH - TURRET
    if near(2):
        block(w.trim, -HALF, HALF, WALK - 0.2, WALK + 0.06, -HALF, HALF, "stone")
    for f in square_faces(HALF).values() if near(2) else ():
        f.box(w.wall, -edge - 0.3, edge + 0.3, WALK - 0.4, WALK + SILL, -1.1, 0.12)
        count = 3
        wide, step = 2.5, 2 * edge / count
        for i in range(count):
            u = -edge + step * (i + 0.5)
            merlon(w, f, u - wide / 2, u + wide / 2, WALK + CREST, WALK + SILL, -1.1, 0.12)
        if near(1):
            for i in range(count + 1):                                    # the gaps' sills
                u = -edge + step * i
                f.box(w.trim, max(u - (step - wide) / 2, -edge - 0.2), min(u + (step - wide) / 2, edge + 0.2), WALK + SILL - 0.04, WALK + SILL + 0.14, -1.2, 0.24, head=0.06, shade=WORN)
    inner, eave, ridge, long = 7.4, WALK + 1.5, WALK + 7.6, 2.6
    if near(2):
        block(w.wall, -inner + 0.4, inner - 0.4, WALK - 0.2, eave + 0.2, -inner + 0.4, inner - 0.4, "stone")
    ring = lambda r, y: [(-r, y, -r), (r, y, -r), (r, y, r), (-r, y, r)]
    w.roof.solid("slate", [ring(inner, eave), ring(inner, eave + 0.3), [(-long, ridge, -0.05), (long, ridge, -0.05), (long, ridge, 0.05), (-long, ridge, 0.05)]])
    if near(1):
        block(w.metal, -long - 0.15, long + 0.15, ridge - 0.1, ridge + 0.18, -0.2, 0.2)
        for x in (-3.4, 3.4):                                              # the hall's two hearths
            block(w.trim, x - 0.75, x + 0.75, eave, WALK + 8.6, -4.4, -2.9, "stone")
            block(w.trim, x - 0.95, x + 0.95, WALK + 7.7, WALK + 8.15, -4.6, -2.7, "stone")


# A turret's slits, on its front or back and on its side, between the strings.
TURRET_SLITS = {(-1, 1): ((14.0, 28.5, 41.0), (9.0, 23.5, 36.5)), (1, 1): ((16.0, 25.0, 38.5), (10.5, 28.0, 42.5)),
    (1, -1): ((12.0, 26.0, 40.0), (16.0, 23.0, 36.0)), (-1, -1): ((15.5, 28.5, 42.0), (11.0, 24.5, 37.5))}


def turret(w, sx, sz):
    x, z, half = sx * (REACH - TURRET / 2), sz * (REACH - TURRET / 2), TURRET / 2
    m = w.wall
    if not near(2):
        block(m, x - half, x + half, FOOT, TOP + 1.5, z - half, z + half, "stone")
        for a in (-1, 1):
            for b in (-1, 1):
                block(m, *sorted((x + a * 1.2, x + a * (half + 0.16))), TOP + 1.5, TOP + 4.0, *sorted((z + b * 1.2, z + b * (half + 0.16))), "stone")
        return
    battered(m, x, z, half, 1.4, 6.5)
    faces = square_faces(half, (x, z))
    outer = {"front": sz > 0, "back": sz < 0, "right": sx > 0, "left": sx < 0}
    sides = []
    for side, f in faces.items():
        holes = []
        if outer[side] and near(2):
            for y in TURRET_SLITS[(sx, sz)][side in ("left", "right")]:
                holes.append(slit(0.0, y, 2.8))
                slit_dressing(w, f, 0.0, y, 2.8)
        if near(1):
            if outer[side]:
                holes.append(opening(0.0, 50.6, 0.5, 52.6))
            else:                                                          # out onto the walk, beside the roof
                u = f.side[0] * sx * 0.7 + f.side[2] * sz * 0.7
                holes.append((u - 0.65, u + 0.65, WALK + 0.06, WALK + 3.1, 0.5))
                f.box(w.boards, u - 0.65, u + 0.65, WALK + 0.06, WALK + 3.1, -0.6, -0.3, "door")
                f.box(w.trim, u - 1.0, u + 1.0, WALK + 3.1, WALK + 3.6, -0.3, PROUD, shade=SHADED)
        sides.append((f.p, -half, half, holes))
        if near(1) and outer[side]:
            window(w, f, 0.0, 50.6, 0.5, 52.6, 1)
        if near(2):
            for y in (20.5, 33.0, WALK - 0.4, TOP - 0.5) if outer[side] else (TOP - 0.5,):
                string(w, f, -half - 0.24, half + 0.24, y)
    shell(m, sides, FOOT, TOP)
    if near(2):
        corner(w, x + sx * half, z + sz * half, sx, sz, 4.6, TOP - 0.9)
    if near(1):
        for cx, cz, low in ((sx, -sz, 6.4), (-sx, sz, 6.4), (-sx, -sz, WALK)):
            corner(w, x + cx * half, z + cz * half, cx, cz, low, TOP - 0.9, teeth=False)
    block(w.trim, x - half, x + half, TOP - 0.3, TOP + 0.05, z - half, z + half, "stone")
    for f in faces.values():
        f.box(m, -half - 0.16, half + 0.16, TOP - 0.4, TOP + 1.5, -0.85, 0.16)
        merlon(w, f, half - 1.35, half + 0.16, TOP + 4.0, TOP + 1.5, -0.85, 0.16)
        merlon(w, f, -half - 0.16, -half + 1.35, TOP + 4.0, TOP + 1.5, -0.85, 0.16)
        merlon(w, f, -0.65, 0.65, TOP + 4.0, TOP + 1.5, -0.85, 0.16)


STAIR_OUT, STAIR_IN = 15.6, 12.0     # the stair along the front: z of its open side and of the wall's
LANDING = (-6.2, -0.7)               # the landing before the door, from x to x
STAIR_FOOT = 14.4                    # where the flight begins


def square_stair(w):
    """The landing on two open arches, the flight up to it along the wall, and their parapet."""
    x0, x1 = LANDING
    m = w.wall
    head, front = FLOOR - 0.55, Face(0.0, STAIR_OUT, "+z")
    end = Face(x0, 0.0, "-x")                                              # its u runs along +z
    if near(2):
        front.box(m, x0, x0 + 1.1, FOOT, head, -1.1, 0.0)                  # the corner pier
        arch_head(m, front, (x0 + 1.1 + x1) / 2, (x1 - x0 - 1.1) / 2, 5.3, head, -1.1, 0.0)
        middle, half = (HALF + 0.6 + STAIR_OUT - 1.1) / 2, (STAIR_OUT - 1.1 - HALF - 0.6) / 2
        arch_head(m, end, middle, half, 6.2, head, -1.1, 0.0)
        end.box(m, HALF - 0.4, HALF + 0.6, FOOT, head, -1.1, 0.0)
        if near(1):
            round_arch(w, front, (x0 + 1.1 + x1) / 2, (x1 - x0 - 1.1) / 2, 5.3, 0.6, PROUD, 9)
            round_arch(w, end, middle, half, 6.2, 0.6, PROUD, 7)
            corner(w, x0, STAIR_OUT, -1, 1, 0.0, head, teeth=False)
        block(w.trim, x0 - 0.1, x1, head, FLOOR, HALF - 0.3, STAIR_OUT + 0.1, "stone")
    else:
        block(m, x0, x1, FOOT, FLOOR, HALF - 0.3, STAIR_OUT, "stone")
    steps = of(15, 8, 1, 1)
    run, rise = (STAIR_FOOT - x1) / steps, FLOOR / steps
    slope = lambda up: [(a, b + up) for a, b in ((x1, FLOOR - 0.4), (STAIR_FOOT, -0.4))]
    m.solid("stone", [[(a, b, z) for a, b in ((x1, FOOT), (STAIR_FOOT, FOOT), *reversed(slope(0.0)))] for z in (HALF - 0.3, STAIR_OUT)])
    for i in range(steps if near(1) else 0):
        top = FLOOR - rise * i
        m_x = x1 + run * i
        w.trim.solid("stone", [[(m_x - 0.12, top - rise - 0.3, z), (m_x + run, top - rise - 0.3, z), (m_x + run, top - 0.02, z), (m_x - 0.12, top, z)]
            for z in (HALF - 0.2, STAIR_OUT - 0.5)], shade=WORN)
    if near(2):                                                            # the parapet on its open side
        rail = 1.7
        m.solid("stone", [[(a, b, z) for a, b in ((x1, FLOOR - 0.6), (STAIR_FOOT, -0.6), (STAIR_FOOT, rail), (x1, FLOOR + rail))] for z in (STAIR_OUT - 0.6, STAIR_OUT)])
        block(m, x0, x1, FLOOR - 0.1, FLOOR + rail, STAIR_OUT - 0.6, STAIR_OUT, "stone")
        block(m, x0, x0 + 0.6, FLOOR - 0.1, FLOOR + rail, HALF - 0.2, STAIR_OUT - 0.6, "stone")
    if near(1):
        w.trim.solid("stone", [[(x, y + h, z) for h, z in ((0.0, STAIR_OUT - 0.72), (0.0, STAIR_OUT + 0.12), (0.2, STAIR_OUT + 0.12), (0.28, STAIR_OUT - 0.72))]
            for x, y in ((x0 - 0.12, FLOOR + rail), (x1, FLOOR + rail), (STAIR_FOOT + 0.1, rail))], shade=WORN)
        block(w.trim, x0 - 0.12, x0 + 0.72, FLOOR + rail, FLOOR + rail + 0.22, HALF, STAIR_OUT - 0.72, "stone")
        block(w.wall, STAIR_FOOT - 0.35, STAIR_FOOT + 0.65, FOOT, 2.3, STAIR_OUT - 0.85, STAIR_OUT + 0.15, "stone")       # the newel at its foot
        block(w.trim, STAIR_FOOT - 0.5, STAIR_FOOT + 0.8, 2.3, 2.6, STAIR_OUT - 1.0, STAIR_OUT + 0.3, "stone")


def garderobe(w):
    """The upper chambers' privy, on corbels at the back."""
    f, u = square_faces(HALF)["back"], BAY
    f.box(w.wall, u - 1.3, u + 1.3, 36.0, 41.2, -0.3, 1.5, head=1.3)
    if near(1):
        for s in (-1, 0, 1):
            f.box(w.trim, u + s * 1.0 - 0.25, u + s * 1.0 + 0.25, 35.2, 36.0, -0.3, 1.35, shade=SHADED)
            f.box(w.trim, u + s * 1.0 - 0.25, u + s * 1.0 + 0.25, 34.4, 35.2, -0.3, 0.75, shade=SHADED)
        w.trim.solid("stone", [[f.p(a, y, o) for y, o in ((41.35, -0.1), (39.85, 1.72), (39.6, 1.72), (41.05, -0.1))] for a in (u - 1.5, u + 1.5)], shade=WORN)


def keep_square(w):
    square_body(w)
    square_battlement(w)
    for sx in (-1, 1):
        for sz in (-1, 1):
            turret(w, sx, sz)
    square_stair(w)
    if near(2):
        garderobe(w)
    f = square_faces(HALF)["front"]
    if near(2):
        arch_head(w.trim, f, -BAY, 1.25, FLOOR + 3.6, FLOOR + 4.95, -0.7, -0.01, SHADED * 0.95)
        jambs(w, f, -BAY, 1.25, FLOOR, FLOOR + 3.6, 0.7)
        door(w, f, -BAY, FLOOR, 1.25, FLOOR + 3.6, 0.9)
    if near(1):
        round_arch(w, f, -BAY, 1.25, FLOOR + 3.6, 0.7, PROUD + 0.1, 9)
        round_arch(w, f, -BAY, 1.95, FLOOR + 3.6, 0.4, PROUD + 0.26, 11)
    pole(w, "keep_square", TOP)


# --- the round keep --------------------------------------------------------------------------------

ROUND = 10.5                 # the drum's radius
SLOPE = 9.0                  # the top of its sloping foot, below the door's sill
SPREAD = 2.4                 # how far the foot stands out at the ground
DOOR = 10.0                  # the door's sill, the landing's and the bridge's top
HEAD = 38.0                  # the walk
GALLERY = (11.15, 12.2)      # the parapet's inner and outer face: the walk is open between the drum and it
EAVE, TIP = 41.4, 55.0
BAYS = 6                     # window bays round the drum, the first over the door
BAY_ARC = math.radians(23.0)
PAIRS, SINGLES = (18.0, 1.6, 22.0), (27.6, 0.95, 30.2)
STAGE = (15.6, 18.7)         # the free-standing stair: z of its near and its far side
STAGE_HALF, FLIGHT_END = 2.0, 15.0


def drum_angles():
    """The corners round the drum, from the front towards +x: a wide flat face for each window bay
    and two narrower ones between two bays; from far one corner a bay and one between."""
    out = []
    for bay in range(BAYS):
        middle, gap = math.tau * bay / BAYS, math.tau / BAYS - BAY_ARC
        out += of(*3 * [[middle - BAY_ARC / 2, middle + BAY_ARC / 2, middle + BAY_ARC / 2 + gap / 2]], [middle - BAY_ARC / 2, middle + BAY_ARC / 2])
    return out


def turned(m, profile, surface="stone", shade=1.0, smooth=True):
    """A closed round solid on the drum's own corners; `profile`: its radius and height, upwards."""
    m.solid(surface, [[(r * math.sin(a), y, r * math.cos(a)) for a in drum_angles()] for r, y in profile], smooth=smooth, shade=shade)


def outward(a, r=0.0):
    """The face that looks out at the angle `a`, `r` from the middle."""
    return Face(r * math.sin(a), r * math.cos(a), (math.sin(a), 0.0, math.cos(a)))


def sector(m, r0, r1, a0, a1, y0, y1, steps, shade=1.0, fall=0.0):
    """A piece of a round wall; `fall`: how far its top falls towards its outer face."""
    rings = []
    for i in range(steps + 1):
        s, c = math.sin(a0 + (a1 - a0) * i / steps), math.cos(a0 + (a1 - a0) * i / steps)
        rings.append([(r0 * s, y0, r0 * c), (r1 * s, y0, r1 * c), (r1 * s, y1 - fall, r1 * c), (r0 * s, y1, r0 * c)])
    m.solid("stone", rings, shade=shade)


def drum(w):
    angles = drum_angles()
    sides, faces = [], {}
    for k, a in enumerate(angles):
        b = angles[(k + 1) % len(angles)] + (math.tau if k == len(angles) - 1 else 0.0)
        f, half = outward((a + b) / 2, ROUND * math.cos((b - a) / 2)), ROUND * math.sin((b - a) / 2)
        bay, part = divmod(k, 3)
        holes = []
        if near(2):
            if part == 0:
                holes = [opening(0.0, *PAIRS), opening(0.0, *SINGLES)]
                if bay == 0:
                    holes.append(opening(0.0, DOOR, 1.15, DOOR + 3.3))
                faces[bay] = f
            else:                                                          # slits up the turning stair, and low ones between
                ys = (12.0 + 1.9 * bay, 28.0 + 0.9 * bay) if part == 1 else (31.0 - 1.4 * bay,)
                for y in ys if near(1) else ys[:part % 2]:
                    holes.append(slit(0.0, y, 2.6))
                    slit_dressing(w, f, 0.0, y, 2.6)
        elif k % 2 == 0:
            faces[k // 2] = f
        sides.append((f.p, -half, half, holes))
    shell(w.wall, sides, FOOT, HEAD, smooth=True)
    turned(w.wall, [(ROUND + SPREAD, FOOT), (ROUND + SPREAD, 0.0), (ROUND + 0.05, SLOPE)])
    for y in (SLOPE + 0.2, 16.6, 26.2) if near(2) else ():
        turned(w.trim, [(ROUND - 0.3, y - 0.45), (ROUND + 0.26, y - 0.4), (ROUND + 0.26, y - 0.1), (ROUND - 0.3, y + 0.15)], shade=SHADED)
    for bay, f in faces.items():
        window(w, f, 0.0, *PAIRS, 2)
        if near(2):
            window(w, f, 0.0, *SINGLES, 1)
    return faces


def gallery(w):
    """The battlement on its corbels: a parapet out before the drum, little arches from corbel to
    corbel under it, and the gap one looks and throws down through."""
    r0, r1 = GALLERY
    if not near(2):
        turned(w.wall, [(ROUND, HEAD - 2.6), (r1, HEAD - 1.4), (r1, HEAD + SILL)])
        for i in range(6):
            a = math.tau * (i + 0.5) / 6
            outward(a).box(w.wall, -1.6, 1.6, HEAD + SILL - 0.1, HEAD + CREST, r1 - 1.4, r1 - 0.1)
        return
    count = of(24, 24, 12)
    for i in range(count):
        a = math.tau * (i + 0.5) / count
        f = outward(a)
        if near(1):
            for y, reach in ((HEAD - 1.75, r1 - 0.1), (HEAD - 2.5, r1 - 0.75), (HEAD - 3.25, r1 - 1.3)):     # three steps to a corbel
                f.box(w.trim, -0.38, 0.38, y - 0.02, y + 0.75, ROUND - 0.4, reach, shade=SHADED)
            g, half = outward(math.tau * i / count), r0 * math.sin(math.pi / count) - 0.3
            arch_head(w.trim, g, 0.0, half, HEAD - 1.0, HEAD + 0.35, r0 - 0.02, r1 - 0.14, SHADED)
            f.box(w.trim, -0.42, 0.42, HEAD - 1.0, HEAD + 0.35, r0, r1 - 0.12, shade=SHADED)
        else:
            f.box(w.trim, -0.5, 0.5, HEAD - 2.8, HEAD - 0.9, ROUND - 0.4, r1 - 0.3, shade=SHADED)
            f.box(w.trim, -0.4, 0.4, HEAD - 0.1, HEAD + 0.3, ROUND - 0.4, r1 - 0.3)                           # the walk's stones
    steps = of(24, 24, 18)
    low = HEAD + 0.3 if near(1) else HEAD - 1.0
    sector(w.wall, r0, r1, 0.0, math.tau, low, HEAD + SILL, steps)
    sector(w.trim, r0 - 0.08, r1 + 0.16, 0.0, math.tau, HEAD + 0.25, HEAD + 0.6, steps, SHADED, 0.1)
    merlons = 14
    for i in range(merlons):
        a, arc = math.tau * (i + 0.5) / merlons, 0.29 * math.tau / merlons
        sector(w.wall, r0, r1, a - arc, a + arc, HEAD + SILL - 0.05, HEAD + CREST - 0.3, of(2, 1, 1))
        if near(1):
            sector(w.trim, r0 - 0.12, r1 + 0.14, a - arc - 0.012, a + arc + 0.012, HEAD + CREST - 0.34, HEAD + CREST, of(2, 1), WORN, 0.16)
            b = a + math.pi / merlons
            sector(w.trim, r0 - 0.08, r1 + 0.1, b - math.pi / merlons + arc, b + math.pi / merlons - arc, HEAD + SILL - 0.04, HEAD + SILL + 0.14, 1, WORN, 0.06)
        if near(0):
            f = outward(a, r1)                                             # a cross slit in every merlon
            f.box(w.trim, -0.12, 0.12, HEAD + SILL + 0.1, HEAD + CREST - 0.6, -0.3, 0.0, shade=0.15)


def cap(w):
    """The steep slate roof behind the walk, on a wall of its own, its dormers and its chimney."""
    inner = 8.2
    if not near(2):
        turned(w.roof, [(inner + 0.6, EAVE - 0.35), (0.16, TIP)], "slate", smooth=False)
        return
    turned(w.trim, [(ROUND - 0.02, HEAD - 0.1), (ROUND - 0.02, HEAD + 0.05)])
    turned(w.wall, [(inner, HEAD - 0.2), (inner, EAVE + 0.3)])
    turned(w.roof, [(inner + 0.75, EAVE - 0.35), (inner + 0.75, EAVE - 0.05), (inner - 0.9, EAVE + 2.3), (0.16, TIP)], "slate", smooth=False)
    lathe(w.metal, 0.0, 0.0, [(0.0, TIP - 1.0), (0.5, TIP - 0.7), (0.24, TIP + 0.1), (0.42, TIP + 0.5), (0.0, TIP + 0.9)], of(8, 6, 4), "door")
    if near(1):
        f = outward(math.pi)                                               # the door from the turning stair to the walk
        f.box(w.boards, -0.7, 0.7, HEAD + 0.05, HEAD + 2.7, inner - 0.3, inner + 0.12, "door")
        f.box(w.trim, -1.0, 1.0, HEAD + 2.7, HEAD + 3.1, inner - 0.3, inner + 0.2, shade=SHADED)
    for bay in (0, 2, 4):
        f, wide, base = outward(math.tau * bay / BAYS), 1.05, EAVE + 1.7
        body = [(-wide, base - 1.5), (wide, base - 1.5), (wide, base + 1.8), (0.0, base + 3.4), (-wide, base + 1.8)]
        w.trim.solid("stone", [[f.p(a, b, o) for a, b in body] for o in (2.5, inner - 0.45)], shade=SHADED)
        for s in (-1, 1):
            low, top = (s * (wide + 0.3), base + 1.8 - 0.3 * 1.52 + 0.1), (0.0, base + 3.55)
            slab = lambda o: [f.p(a, b, o) for a, b in (low, top, (top[0], top[1] + 0.25), (low[0], low[1] + 0.25))]
            w.roof.solid("slate", [slab(2.0), slab(inner - 0.1)])
        f.box(w.trim, -0.55, 0.55, base, base + 1.7, inner - 0.6, inner - 0.38, "glass", shade=hh.lamp(f.p(0.0, base, inner)))
        if near(1):
            for s in (-1, 1):
                f.box(w.trim, s * 0.55 - 0.09, s * 0.55 + 0.09, base - 0.1, base + 1.8, inner - 0.6, inner - 0.3, shade=WORN)
            f.box(w.trim, -0.75, 0.75, base - 0.3, base, inner - 0.6, inner - 0.2, shade=WORN)
    x, z = 5.6 * math.sin(math.radians(150.0)), 5.6 * math.cos(math.radians(150.0))
    lathe(w.trim, x, z, [(1.0, EAVE + 1.0), (0.92, EAVE + 10.2)], of(12, 8, 6), shade=SHADED)
    if near(1):
        for y in (EAVE + 8.6, EAVE + 10.0):
            lathe(w.trim, x, z, [(1.15, y), (1.2, y + 0.4)], of(12, 8), shade=WORN)


def round_stair(w, front):
    """The stone stage before the door with its flight down along +x, and the oak bridge from it
    over to the door: whoever holds the keep can take the bridge away."""
    m, (z0, z1), x = w.wall, STAGE, STAGE_HALF
    block(m, -x, x, FOOT, DOOR - 0.4, z0, z1, "stone")
    block(w.trim, -x - 0.12, x, DOOR - 0.45, DOOR, z0 - 0.12, z1 + 0.12, "stone")
    steps = of(16, 8, 1, 1)
    run, rise = (FLIGHT_END - x) / steps, DOOR / steps
    m.solid("stone", [[(a, b, z) for a, b in ((x, FOOT), (FLIGHT_END, FOOT), (FLIGHT_END, -0.4), (x, DOOR - 0.4))] for z in (z0, z1)])
    for i in range(steps if near(1) else 0):
        a, top = x + run * i, DOOR - rise * i
        w.trim.solid("stone", [[(a - 0.12, top - rise - 0.3, z), (a + run, top - rise - 0.3, z), (a + run, top - 0.02, z), (a - 0.12, top, z)]
            for z in (z0 + 0.5, z1 - 0.5)], shade=WORN)
    if near(2):
        rail = 1.6
        for za, zb in ((z0, z0 + 0.6), (z1 - 0.6, z1)):
            m.solid("stone", [[(a, b, z) for a, b in ((x, DOOR - 0.6), (FLIGHT_END, -0.6), (FLIGHT_END, rail), (x, DOOR + rail))] for z in (za, zb)])
            if near(1):
                w.trim.solid("stone", [[(a, b, zb + 0.1), (a, b, za - 0.1), (a, b + 0.24, za - 0.1), (a, b + 0.24, zb + 0.1)] for a, b in ((x, DOOR + rail), (FLIGHT_END + 0.1, rail))], shade=WORN)
        block(m, -x, x, DOOR - 0.1, DOOR + rail, z1 - 0.6, z1, "stone")
        block(m, -x, -x + 0.6, DOOR - 0.1, DOOR + rail, z0, z1 - 0.6, "stone")
        if near(1):
            block(w.trim, -x - 0.1, x, DOOR + rail, DOOR + rail + 0.24, z1 - 0.7, z1 + 0.1, "stone")
            block(w.trim, -x - 0.1, -x + 0.7, DOOR + rail, DOOR + rail + 0.24, z0 - 0.1, z1 - 0.7, "stone")
            for s in (-1, 1):
                corner(w, s * x, z1, s, 1, 0.0, DOOR - 0.5, teeth=s < 0)
            corner(w, -x, z0, -1, -1, 0.0, DOOR - 0.5, teeth=False)
    wall = ROUND - 1.0
    for s in (-1, 1) if near(2) else ():                                    # the bridge: two beams, its boards, a rail each side
        timber(w.oak, (s * 0.95, DOOR - 0.5, wall), (s * 0.95, DOOR - 0.5, z0 + 0.6), 0.35, 0.5)
        if near(1):
            timber(w.oak, (s * 1.15, DOOR + 1.45, ROUND - 0.1), (s * 1.15, DOOR + 1.45, z0 + 0.3), 0.14, 0.18)
            for z in (ROUND + 0.4, (ROUND + z0) / 2, z0 - 0.1):
                timber(w.oak, (s * 1.15, DOOR - 0.5, z), (s * 1.15, DOOR + 1.5, z), 0.18, 0.18)
    planks = of(13, 1, 1, 1)
    long = (z0 + 0.3 - wall) / planks
    for i in range(planks):
        block(w.oak, -1.2, 1.2, DOOR - 0.24, DOOR - 0.02, wall + long * i, wall + long * (i + 1) - (0.05 if near(0) else 0.0))
    f = front
    if near(2):
        spring = DOOR + 3.3
        arch_head(w.trim, f, 0.0, 1.15, spring, spring + 1.25, -0.7, -0.01, SHADED * 0.95)
        jambs(w, f, 0.0, 1.15, DOOR, spring, 0.55)
        door(w, f, 0.0, DOOR, 1.15, spring, 0.9)
        if near(1):
            round_arch(w, f, 0.0, 1.15, spring, 0.55, PROUD + 0.1, 9)


def keep_round(w):
    w.round = True
    faces = drum(w)
    gallery(w)
    cap(w)
    round_stair(w, faces[0])
    pole(w, "keep_round", TIP - 1.5)


KEEPS = {"keep_square": keep_square, "keep_round": keep_round}


def built(name):
    def at(level):
        w = Works()
        KEEPS[name](w)
        return w.surfaces()
    return at


def main():
    words = sys.argv[1:]
    out = words.pop(words.index("--out") + 1) if "--out" in words else None
    for name in [word for word in words if word != "--out"] or KEEPS:
        hh.write(name, "tools/map3d/castle", hh.levels(built(name)), out and os.path.join(out, name + ".glb"), origin=(0.0, 0.0, 0.0))


if __name__ == "__main__":
    main()
