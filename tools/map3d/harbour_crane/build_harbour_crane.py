#!/usr/bin/env python3
"""Builds the harbour crane of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/harbour_crane/build_harbour_crane.py OUT_DIR

In metres, twice life size like the houses: x along the quay's wall, y up, z towards the water. y 0
is the quay's walk and z 0 the wall's edge, so the crane stands on any walk; its feet lie within
9 x 9 m behind the edge and its hook hangs 7.5 m out over the water.

It is an open treadwheel crane of the kind the Flemish ports had, built like a post mill:

  * the TRESTLE: two crossed sills, a short king post on their crossing, four struts;
  * the BODY, which sits on the post's head and would turn on it: an open cage of four posts with
    a small boarded roof, its gable open to the water, and a tail pole to turn it by;
  * the WHEELS: one axle along the wall, borne in the cage's two sides over the post's head, its
    middle the rope's drum, a treadwheel on each end outside the cage. Axle, drum and wheels are
    all that turns; they are built round the axle's middle (`turning`) and stand at AXLE;
  * the JIB: its heel on the cage's front sill, held back by a pair of tie beams from the cage's
    top, so that the jib is pressed and the ties are pulled;
  * the ROPE: off the drum, between the ties, over the sheave at the jib's head, down to the block
    and the hook.

Every piece is a closed solid (`Mason.solid`), and the pieces stand in one another. The crane is
built four times, each time with less on it: its four levels of detail (palaces/hand_house.py).

So far this writes the grey model: OUT_DIR/harbour_crane_level<n>.glb, the standing crane and the
turning part as two surfaces, with no pictures on them.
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
OAK, BOARD, ROPE = "door", "slate", "stone"     # the mason's surfaces the dark oak, the lighter boards and the rope are laid on
MIDDLE = -4.7                 # z of the king post: the middle of the feet
SILL = 8.5                    # a sill's length
POST_HEAD = 6.2               # the king post's head, where the body sits
CAGE = (1.5, 1.9)             # the cage's posts: half its width, half its depth
CAGE_Y = (3.6, 12.0)          # the cage's bottom frame and its top plates
AXLE = (0.0, 7.6, MIDDLE)     # the axle's middle
WHEEL_R, WHEEL_W, WHEEL_X = 3.8, 1.6, 2.75      # a treadwheel's radius, its width, its middle along the axle
DRUM_R = 0.6
HEEL = (0.0, 4.0, MIDDLE + CAGE[1])             # the jib's heel, on the cage's front sill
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
        timber(m, (0.0, 0.25, MIDDLE - half), (0.0, 0.25, MIDDLE + half), 0.6, 0.5)
    timber(m, (0.0, 0.0, MIDDLE), (0.0, POST_HEAD, MIDDLE), 0.9, 0.9)
    for dx, dz in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        foot = (dx * (half - 0.3), 0.4, MIDDLE + dz * (half - 0.3))
        timber(m, foot, (dx * 0.3, 3.3, MIDDLE + dz * 0.3), 0.4, 0.45)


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
    """The jib from its heel to its head, the pair of ties that holds it back, the tail pole."""
    heel, tip = np.array(HEEL), np.array(TIP)
    timber(m, heel, tip, 0.75, 0.85, taper=0.6)
    top = CAGE_Y[1] + 0.2
    at = heel + (tip - heel) * (top - heel[1]) / (tip[1] - heel[1])        # where the jib passes the ties' height
    for x in (-0.56, 0.56):
        timber(m, (x, top, MIDDLE - CAGE[1] - 0.3), (x, top, at[2] + 0.6), 0.3, 0.4)
    if near(1):
        timber(m, (0.0, top, at[2] + 0.1), (0.0, top, at[2] + 0.2), 1.7, 0.16, ROPE)             # the pin through ties and jib
        timber(m, (0.0, POST_HEAD + 0.4, MIDDLE - CAGE[1]), (0.0, 1.3, MIDDLE - SILL / 2 + 0.2), 0.28, 0.3, taper=0.7)


def rope(m):
    """Off the drum, over the sheave at the jib's head, down to the block and the hook."""
    if not near(2):
        return
    hang = SHEAVE[2] + 0.4
    thick = of(0.12, 0.12, 0.14, 0.14)
    timber(m, (0.0, AXLE[1] + DRUM_R * 0.8, AXLE[2] + DRUM_R * 0.6), (0.0, SHEAVE[1] + 0.4, SHEAVE[2]), thick, thick, ROPE)
    timber(m, (0.0, SHEAVE[1], hang), (0.0, HOOK_Y + 1.6, hang), thick, thick, ROPE)
    if not near(1):
        timber(m, (0.0, HOOK_Y + 1.6, hang), (0.0, HOOK_Y + 0.6, hang), 0.4, 0.4, ROPE)          # block and hook as one piece
        return
    round_x(m, -0.12, 0.12, 0.4, of(10, 8), ROPE, SHEAVE)
    for x in (-0.2, 0.2):                                  # the cheeks the sheave turns in
        timber(m, (x, SHEAVE[1] - 0.5, SHEAVE[2] - 0.15), (x, TIP[1] + 0.1, TIP[2] - 0.05), 0.1, 0.5)
    timber(m, (0.0, HOOK_Y + 1.6, hang), (0.0, HOOK_Y + 0.9, hang), 0.34, 0.5, OAK)              # the block
    steps = of(6, 4)
    bend = [(0.0, HOOK_Y + 0.55 + 0.32 * math.cos(a), hang + 0.32 * math.sin(a)) for a in (math.pi * 1.5 * i / steps for i in range(steps + 1))]
    for a, b in zip([(0.0, HOOK_Y + 0.9, hang)] + bend, bend):     # the hook, bent round under the block
        timber(m, a, b, 0.1, 0.1, ROPE)


def turning(m):
    """All that turns, round the axle's middle: the axle, the drum, the two treadwheels."""
    reach = WHEEL_X + WHEEL_W / 2 + 0.35
    round_x(m, -reach, reach, 0.35, of(8, 6, 4, 4))
    if near(1):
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


def built(at):
    """The crane at one level: the standing part, and the turning part round the axle's middle."""
    standing, wheels = bp.Mason(), bp.Mason()
    for part in (trestle, cage, roof, jib, rope):
        part(standing)
    turning(wheels)
    return standing, wheels


def one(m):
    """A mason's surfaces as one."""
    return {k: sum((m.out[s][k] for s in bp.SURFACES), []) for k in ("p", "n", "uv", "c")}


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for at, (standing, wheels) in enumerate(hh.levels(built)):
        frame, wheel = one(standing), one(wheels)
        wheel["p"] = (np.array(wheel["p"]) + AXLE).tolist()
        bp.write_glb(os.path.join(out, "%s_level%d.glb" % (NAME, at)), NAME, {"frame": frame, "wheel": wheel})
        points = np.array(frame["p"] + wheel["p"])
        print("level", at, "standing", len(frame["p"]) // 3, "turning", len(wheel["p"]) // 3, "triangles;",
            "x %.2f..%.2f, y %.2f..%.2f, z %.2f..%.2f" % tuple(np.column_stack((points.min(0), points.max(0))).reshape(-1)))


if __name__ == "__main__":
    main()
