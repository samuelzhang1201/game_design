#!/usr/bin/env python3
"""Builds the harbour crane of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/harbour_crane/build_harbour_crane.py [out.glb] [--whole]

In metres, twice life size like the houses: x along the quay's wall, y up, z towards the water. y 0
is the quay's walk and z 0 the wall's edge, so the crane stands on any walk; its feet lie within
9 x 9 m behind the edge and its hook hangs 7.5 m out over the water.

It is an open treadwheel crane of the kind the Flemish ports had, built like a post mill:

  * the TRESTLE: two crossed sills, a short king post on their crossing, four struts; the sill's
    end away from the water is the shorter, so that a cart passes behind the crane. The post goes
    down into the quay as deep as a house's footing;
  * the BODY, which sits on the post's head and would turn on it: an open cage of four posts with
    a small boarded roof, its gable open to the water, and a tail pole to turn it by;
  * the WHEELS: one axle along the wall, borne in the cage's two sides over the post's head, its
    middle the rope's drum, a treadwheel on each end outside the cage. Axle, drum and wheels are
    all that turns; they are built round the axle's middle (`turning`) and stand at AXLE;
  * the JIB: two legs, their heels apart on the cage's front sill, meeting at the head, with cross
    pieces between them like a ladder that narrows. Each leg is held back by its own tie from the
    cage's top, so that the legs are pressed and the ties are pulled;
  * the ROPE: off the drum, up between the legs, over the sheave that turns between them at the
    head, down to the block and the hook.

Every piece is a closed solid (`Mason.solid`), and the pieces stand in one another. The crane is
built four times, each time with less on it: its four levels of detail (palaces/hand_house.py).

The file holds two meshes, each four times: `harbour_crane_export`, all that stands, and the node
`harbour_crane_wheel` at the axle's middle, all that turns. Each is one kind of surface, wall,
bound in scenes/models/buildings/harbour_crane.tscn to the merchants' atlas
(assets/3D/buildings/town_kit/) with the trim's tint: its dark oak for the frame, its lighter oak
for the treads, the roof's boards and the rope, its dark swatch for the iron at the hook, the
sheave and the axle's ends. Each timber is laid by itself along its grain; no picture is turned over.

`--whole` writes one mesh with the wheels standing in it: to look at the crane where nothing draws
the second node yet. The game's file is the one without it.
"""
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import build_palaces as bp  # noqa: E402
import hand_house as hh  # noqa: E402
from hand_house import near, of  # noqa: E402

NAME = "harbour_crane"
OAK, BOARD, ROPE, IRON = "door", "slate", "stone", "glass"     # the mason's surfaces the dark oak, the lighter boards, the rope and the iron are laid on
MIDDLE = -4.7                 # z of the king post: the middle of the feet
FOOT = -18.0                  # the king post's foot in the ground, as deep as the houses' footings
SILL = 8.5                    # a sill's length
BACK = 3.25                   # the sill's end away from the water is shorter: a cart passes behind the crane
POST_HEAD = 6.2               # the king post's head, where the body sits
CAGE = (1.5, 1.9)             # the cage's posts: half its width, half its depth
CAGE_Y = (3.6, 12.0)          # the cage's bottom frame and its top plates
AXLE = (0.0, 7.6, MIDDLE)     # the axle's middle
WHEEL_R, WHEEL_W, WHEEL_X = 3.8, 1.6, 2.75      # a treadwheel's radius, its width, its middle along the axle
DRUM_R = 0.6
HEEL = (0.0, 4.0, MIDDLE + CAGE[1])             # the middle between the jib's two heels, on the cage's front sill
LEGS, HEAD = 1.5, 0.42                          # half the distance between the two legs: at the heels, as wide as the cage; at the head, the sheave between them
TIP = (0.0, 22.5, 7.0)                          # the jib's head
SHEAVE = (0.0, 22.1, 7.1)                       # the sheave under it; the rope hangs from its front
HOOK_Y = 4.4
RIDGE, EAVE_X = 14.0, 2.0


def timber(m, a, b, wide, tall, surface=OAK, taper=1.0):
    """A squared timber from a to b, `wide` across and `tall` upright; `taper`: its size at b."""
    a, b = np.array(a, float), np.array(b, float)
    along = (b - a) / np.linalg.norm(b - a)
    side = np.cross(along, (0.0, 1.0, 0.0))
    if np.linalg.norm(side) < 1e-6:                    # an upright timber
        side = np.array((1.0, 0.0, 0.0))
    side /= np.linalg.norm(side)
    top = np.cross(side, along)
    ring = lambda at, k: [at + side * wide / 2 * i * k + top * tall / 2 * j * k for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    m.solid(surface, [ring(a, 1.0), ring(b, taper)])


def round_x(m, x0, x1, r, sides, surface=OAK, at=(0.0, 0.0, 0.0)):
    """A round piece along x: an axle, a drum, a sheave."""
    ring = lambda x: [(at[0] + x, at[1] + r * math.cos(math.tau * i / sides), at[2] + r * math.sin(math.tau * i / sides)) for i in range(sides)]
    m.solid(surface, [ring(x0), ring(x1)], smooth=True)


def hoop(m, x0, x1, r0, r1, sides, surface):
    """A ring round the axle from x0 to x1, between the radii r0 and r1."""
    rings = []
    for i in range(sides + 1):
        c, s = math.cos(math.tau * i / sides), math.sin(math.tau * i / sides)
        rings.append([(x0, r0 * c, r0 * s), (x1, r0 * c, r0 * s), (x1, r1 * c, r1 * s), (x0, r1 * c, r1 * s)])
    m.solid(surface, rings)


def trestle(m):
    """The sills, the king post and its struts: the only feet."""
    half = SILL / 2
    if near(2):
        timber(m, (-half, 0.25, MIDDLE), (half, 0.25, MIDDLE), 0.6, 0.5)
        timber(m, (0.0, 0.25, MIDDLE - BACK), (0.0, 0.25, MIDDLE + half), 0.6, 0.5)
    timber(m, (0.0, FOOT, MIDDLE), (0.0, POST_HEAD, MIDDLE), 0.9, 0.9)       # the king post stands deep in the quay
    for dx, dz, reach in ((1, 0, half), (-1, 0, half), (0, 1, half), (0, -1, BACK)):
        foot = (dx * (reach - 0.3), 0.4, MIDDLE + dz * (reach - 0.3))
        timber(m, foot, (dx * 0.3, 3.3, MIDDLE + dz * 0.3), 0.54, 0.6)


def cage(m):
    """The body's open frame: four posts, a bottom frame round the king post, the crown beam on the
    post's head, the two rails the axle turns in, the top plates."""
    w, d = CAGE
    low, top = CAGE_Y
    front, back = MIDDLE + d, MIDDLE - d
    if near(2):
        for x in (-w, w):
            for z in (back, front):
                timber(m, (x, low - 0.2, z), (x, top + 0.2, z), 0.4, 0.4)
    else:                                                  # far off the body is one thin core under its roof
        timber(m, (0.0, POST_HEAD, MIDDLE), (0.0, top + 0.2, MIDDLE), 0.9, 0.9)
        return
    for x in (-w, w):                                      # the rails the axle turns in
        timber(m, (x, AXLE[1], back), (x, AXLE[1], front), 0.36, 0.7)
    if not near(1):
        return
    for y in (low, top):
        for x in (-w, w):
            timber(m, (x, y, back), (x, y, front), 0.36, 0.4)
        for z in (back, front):
            timber(m, (-w, y, z), (w, y, z), 0.36, 0.4)
    for z in (back, front):                                # the rails that bear the crown beam
        timber(m, (-w, POST_HEAD + 0.3, z), (w, POST_HEAD + 0.3, z), 0.36, 0.6)
    timber(m, (0.0, POST_HEAD + 0.3, back), (0.0, POST_HEAD + 0.3, front), 0.7, 0.6)
    if near(0):                                            # knee braces under the top plates
        for x in (-w, w):
            for z, to in ((back, 1), (front, -1)):
                timber(m, (x, top - 1.5, z), (x, top - 0.1, z + to * 1.4), 0.2, 0.26)
        for z in (back, front):
            for x, to in ((-w, 1), (w, -1)):
                timber(m, (x, top - 1.5, z), (x + to * 1.2, top - 0.1, z), 0.2, 0.26)


def roof(m):
    """A small boarded saddle roof over the cage, its ridge towards the water, its gables open."""
    z0, z1 = MIDDLE - CAGE[1] - 0.6, MIDDLE + CAGE[1] + 0.6
    eave = CAGE_Y[1] + 0.25
    if not near(2):                                        # far off: a plain wedge
        m.solid(BOARD, [[(-EAVE_X, eave, z), (EAVE_X, eave, z), (0.0, RIDGE, z)] for z in (z0, z1)])
        return
    for s in (-1, 1):
        m.solid(BOARD, [[(0.0, RIDGE, z), (s * EAVE_X, eave, z), (s * EAVE_X, eave - 0.14, z), (0.0, RIDGE - 0.14, z)] for z in (z0, z1)])
    if near(1):
        timber(m, (0.0, RIDGE + 0.05, z0 - 0.1), (0.0, RIDGE + 0.05, z1 + 0.1), 0.24, 0.3)     # the ridge piece
        for z in (MIDDLE - CAGE[1], MIDDLE + CAGE[1]):                                           # a pair of rafters in each gable
            for s in (-1, 1):
                timber(m, (s * CAGE[0], eave - 0.2, z), (0.0, RIDGE - 0.25, z), 0.22, 0.26)


def jib(m):
    """The jib's two legs from their heels to the head, the cross pieces between them, each leg's
    tie, the tail pole."""
    heel, tip = np.array(HEEL), np.array(TIP)
    top = CAGE_Y[1] + 0.4
    share = (top - heel[1]) / (tip[1] - heel[1])           # where the legs pass the ties' height
    apart = lambda f: LEGS + (HEAD - LEGS) * f
    for s in (-1, 1):
        timber(m, heel + (s * LEGS, 0.0, 0.0), tip + (s * HEAD, 0.0, 0.0), 0.6, 0.7, taper=0.8)
        x = s * (apart(share) + 0.47)                      # the tie lies along its leg's outer side
        timber(m, (x, top, MIDDLE - CAGE[1] - 0.3), (x, top, heel[2] + (tip[2] - heel[2]) * share + 0.6), 0.3, 0.4)
    if near(2):
        for f in (0.28, 0.5, 0.72):
            at = heel + (tip - heel) * f
            timber(m, at - (apart(f), 0.0, 0.0), at + (apart(f), 0.0, 0.0), 0.36, 0.3)
        timber(m, tip + (-HEAD - 0.34, 0.2, 0.0), tip + (HEAD + 0.34, 0.2, 0.0), 0.5, 0.26)      # the head piece over the sheave
    if near(1):
        at = heel + (tip - heel) * share
        reach = apart(share) + 0.75
        timber(m, at + (-reach, 0.0, 0.15), at + (reach, 0.0, 0.15), 0.14, 0.14, IRON)            # the pin through ties and legs
        timber(m, (0.0, POST_HEAD + 0.4, MIDDLE - CAGE[1]), (0.0, 1.5, MIDDLE - BACK + 0.1), 0.28, 0.3, taper=0.7)


def rope(m):
    """Off the drum, up between the legs, over the sheave at the jib's head, down to the block and
    the hook."""
    if not near(2):
        return
    hang = SHEAVE[2] + 0.4
    thick = of(0.12, 0.12, 0.14, 0.14)
    timber(m, (0.0, AXLE[1] + DRUM_R * 0.8, AXLE[2] + DRUM_R * 0.6), (0.0, SHEAVE[1] + 0.4, SHEAVE[2]), thick, thick, ROPE)
    timber(m, (0.0, SHEAVE[1], hang), (0.0, HOOK_Y + 1.6, hang), thick, thick, ROPE)
    if not near(1):
        timber(m, (0.0, HOOK_Y + 1.6, hang), (0.0, HOOK_Y + 0.6, hang), 0.4, 0.4, IRON)          # block and hook as one piece
        return
    round_x(m, -0.12, 0.12, 0.4, of(10, 8), IRON, SHEAVE)
    if near(0):
        round_x(m, -HEAD - 0.36, HEAD + 0.36, 0.08, 6, IRON, SHEAVE)                             # its pin, through both legs
    timber(m, (0.0, HOOK_Y + 1.6, hang), (0.0, HOOK_Y + 0.9, hang), 0.34, 0.5, OAK)              # the block
    steps = of(6, 4)
    bend = [(0.0, HOOK_Y + 0.55 + 0.32 * math.cos(a), hang + 0.32 * math.sin(a)) for a in (math.pi * 1.5 * i / steps for i in range(steps + 1))]
    for a, b in zip([(0.0, HOOK_Y + 0.9, hang)] + bend, bend):     # the hook, bent round under the block
        timber(m, a, b, 0.1, 0.1, IRON)


def turning(m):
    """All that turns, round the axle's middle: the axle, the drum, the two treadwheels."""
    reach = WHEEL_X + WHEEL_W / 2 + 0.35
    round_x(m, -reach, reach, 0.35, of(8, 6, 4, 4))
    if near(1):
        for s in (-1, 1):                                  # the iron bands on the axle's ends
            round_x(m, s * reach - 0.3, s * reach + 0.06, 0.42, of(8, 6), IRON)
        round_x(m, -1.0, 1.0, DRUM_R, of(10, 8))
        for x in (-1.0, 0.88):                             # the drum's cheeks, which keep the rope on it
            round_x(m, x, x + 0.12, DRUM_R + 0.2, of(10, 8))
    sides = of(16, 12, 10, 8)
    arms = of(8, 6, 0, 0)
    for s in (-1, 1):
        x0, x1 = s * WHEEL_X - WHEEL_W / 2, s * WHEEL_X + WHEEL_W / 2
        hoop(m, x0, x1, WHEEL_R - 0.42, WHEEL_R - 0.3, sides, BOARD)            # the boards the men tread
        if near(1):
            for a, b in ((x0, x0 + 0.26), (x1 - 0.26, x1)):                     # the two rims
                hoop(m, a, b, WHEEL_R - 0.42, WHEEL_R, sides, OAK)
        reach = WHEEL_R - 0.36
        for x in of((x0 + 0.13, x1 - 0.13), (x0 + 0.13, x1 - 0.13), (x0 + 0.13, x1 - 0.13), (s * WHEEL_X,)):
            for i in range(arms):                                               # the arms, from the axle to the rim
                a = math.tau * (i + 0.5) / arms
                timber(m, (x, 0.2 * math.cos(a), 0.2 * math.sin(a)), (x, reach * math.cos(a), reach * math.sin(a)), 0.2, 0.26)
            if not near(1):                                                     # far off: one cross of two planks
                for a in (math.pi * 0.25, math.pi * 0.75):
                    end = np.array((0.0, math.cos(a), math.sin(a))) * (WHEEL_R - 0.6)       # inside the tread, not through it
                    timber(m, (x, 0.0, 0.0) - end, (x, 0.0, 0.0) + end, 0.3, of(0.3, 0.3, 0.3, 0.4))


def laid(m):
    """A mason's pieces on the merchants' atlas: each timber by itself, along its grain."""
    kit = hh.MERCHANTS
    return hh.join(hh.lay(m.out[OAK], bp.TILE_M[OAK], *kit["beam"], grain=True),
        hh.lay(hh.join(m.out[BOARD], m.out[ROPE]), bp.TILE_M[BOARD], *kit["plank"], grain=True),
        hh.lay(m.out[IRON], bp.TILE_M[IRON], *kit["iron"]))


def built(at):
    """The crane at one level: the standing part, and the turning part round the axle's middle."""
    standing, wheels = bp.Mason(), bp.Mason()
    for part in (trestle, cage, roof, jib, rope):
        part(standing)
    turning(wheels)
    return {"wall": laid(standing)}, {"wall": laid(wheels)}


def main():
    args = [a for a in sys.argv[1:] if a != "--whole"]
    both = hh.levels(built)
    stands, turns = [standing for standing, _ in both], [wheels for _, wheels in both]
    if "--whole" in sys.argv:
        there = lambda o: dict(o, p=(np.array(o["p"]) + AXLE).tolist())
        hh.write(NAME, "tools/map3d/harbour_crane", [{"wall": hh.join(a["wall"], there(b["wall"]))} for a, b in both], args[0], origin=(0.0, 0.0, 0.0))
        return
    hh.write(NAME, "tools/map3d/harbour_crane", stands, args[0] if args else None, origin=(0.0, 0.0, 0.0),
        parts={NAME + "_wheel": (AXLE, turns)})


if __name__ == "__main__":
    main()
