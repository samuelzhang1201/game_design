"""The stonework the castle's buildings share (build_keeps.py, build_barracks.py, build_belfry.py).

Walls are the town wall's rubble, laid by the metre as its towers have it (RUBBLE_M), and all that a
mason dresses is its ashlar, in courses of 0.92 m: corners, windows, doors, strings, copings,
steps. Openings are cut into the wall (`hand_house.shell`): a slit is a dark shaft in the stone, a
window's glass and a door's boards stand back in theirs. Slates, boards, oak and iron are the
merchants' atlas (assets/3D/buildings/town_kit/). `Works.surfaces` gives a level's four kinds of
surface, bound in scenes/models/buildings/<type>.tscn:

  * wall: the rubble (town_kit/rubble_castle.tres);
  * trim: the dressed stone (town_kit/ashlar_castle.tres);
  * roof: slates, boards, oak and iron (town_kit/slate_merchants.tres);
  * window: the town's glass; each window's vertex colour is its own number. A slit has no glass
    and stays dark.
"""
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import build_palaces as bp  # noqa: E402
import hand_house as hh  # noqa: E402
from build_palaces import lathe  # noqa: E402
from hand_house import arch_head, block, near, of  # noqa: E402

FOOT = -18.0                 # the footing's bottom, as under the houses
RUBBLE_M = 6.5               # metres to the rubble's picture (scenes/map3d/materials/town_wall.tres)
COURSE = 0.92                # one course of the ashlar's picture
PROUD = 0.08                 # how far dressed stone stands out of the rubble
WORN, SHADED = 1.0, 0.86     # the vertex colour of trodden stone, and of all other dressed stone


class Works:
    """The masons of one building: rubble, dressed stone, slate, boards, oak, iron and glass."""

    def __init__(self):
        self.wall, self.trim, self.roof, self.boards, self.oak, self.metal = (bp.Mason() for _ in range(6))
        self.round = False           # whether its slates lie on a cone

    def surfaces(self):
        kit = hh.MERCHANTS
        rubble = dict(self.wall.out["stone"])
        rubble["uv"] = (np.array(rubble["uv"]) * bp.TILE_M["stone"] / RUBBLE_M).tolist()
        slates = hh.lay(self.roof.out["slate"], bp.TILE_M["slate"], *kit["slate"])
        if self.round:
            slates = rounded_cap(slates)
        boards = hh.lay(self.boards.out["door"], bp.TILE_M["door"], *kit["boards"])
        oak = hh.lay(self.oak.out["door"], bp.TILE_M["door"], *kit["beam"], grain=True)
        iron = hh.lay(self.metal.out["door"], bp.TILE_M["door"], *kit["iron"])
        return {"roof": hh.join(slates, boards, oak, iron), "wall": rubble, "trim": self.trim.out["stone"], "window": self.trim.out["glass"]}


def rounded_cap(slates):
    """A cone's slates lit as one curve: its flat faces are laid, then their normals turned outward
    from the building's middle."""
    p, n = np.array(slates["p"]), np.array(slates["n"])
    out = np.hypot(p[:, 0], p[:, 2])
    level = np.hypot(n[:, 0], n[:, 2])
    for i in np.flatnonzero((out > 0.5) & (n[:, 1] > 0.2) & (level > 0.2)):
        if (p[i, 0] * n[i, 0] + p[i, 2] * n[i, 2]) / (out[i] * level[i]) > 0.955:      # a dormer's slope looks aside
            n[i, 0], n[i, 2] = p[i, 0] / out[i] * level[i], p[i, 2] / out[i] * level[i]
    return dict(slates, n=n.tolist())


def slit(u, y, tall=3.2):
    """An arrow slit's hole for `shell`; less deep than a turret stands out of the body."""
    wide = of(0.3, 0.3, 0.42, 0.5)
    return (u - wide, u + wide, y, y + tall, 0.9)


def slit_dressing(w, f, u, y, tall=3.2):
    if not near(1):
        return
    for s in (-1, 1):
        f.box(w.trim, u + s * 0.62 - 0.32, u + s * 0.62 + 0.32, y, y + tall, -0.5, PROUD, shade=SHADED)
    f.box(w.trim, u - 1.15, u + 1.15, y + tall, y + tall + 0.6, -0.5, PROUD, shade=SHADED)
    f.box(w.trim, u - 1.15, u + 1.15, y - 0.45, y, -0.5, PROUD + 0.1, shade=SHADED, head=0.1)


def opening(u, sill, half, spring):
    """A round-headed window's or door's hole for `shell`, up to the top of its head."""
    return (u - half, u + half, sill, spring + half + 0.1, 1.3)


def round_arch(w, f, u, half, spring, wide, out, stones):
    """The ring of wedge stones over an arch, standing `out` of the wall."""
    count = stones if near(0) else 1
    steps = 1 if near(0) else of(1, 6, 4, 2)
    for k in range(count):
        a0, a1 = math.pi * k / count, math.pi * (k + 1) / count
        rings = []
        for i in range(steps + 1):
            a = a0 + (a1 - a0) * i / steps
            c, s = math.cos(a), math.sin(a)
            rings.append([f.p(u + r * c, spring + r * s, o) for r, o in ((half, -0.4), (half, out), (half + wide, out), (half + wide, -0.4))])
        w.trim.solid("stone", rings, shade=SHADED + 0.09 * ((k * 7) % 3 - 1))


def jambs(w, f, u, half, sill, spring, wide=0.55):
    """Dressed stones up both sides of an opening, long and short by courses, and its sill."""
    if near(0):
        y, k = sill, 0
        while y < spring - 0.05:
            head = min(y + COURSE, spring)
            for s in (-1, 1):
                a, b = sorted((u + s * half, u + s * (half + wide * (1.0 if k % 2 else 1.65))))
                f.box(w.trim, a, b, y, head, -0.4, PROUD, shade=SHADED)
            y, k = head, k + 1
    elif near(1):
        for s in (-1, 1):
            a, b = sorted((u + s * half, u + s * (half + wide)))
            f.box(w.trim, a, b, sill, spring, -0.4, PROUD, shade=SHADED)
    if near(1):
        f.box(w.trim, u - half - wide - 0.25, u + half + wide + 0.25, sill - 0.5, sill, -0.9, 0.42, head=0.2, shade=SHADED)


def window(w, f, u, sill, half, spring, lights):
    """A window in its opening: the great arch at the wall's face, one light or a pair under it with
    a round shaft between them, the glass behind. The whole opening lights as one window."""
    m = w.trim
    back = -0.85 if near(2) else 0.05                                      # from far there is no opening: the glass lies on the wall
    f.box(m, u - half, u + half, sill, spring + half + 0.1, back - 0.15, back, "glass", shade=hh.lamp(f.p(u, sill, 0.0)))
    if not near(2):
        return
    arch_head(m, f, u, half, spring, spring + half + 0.1, -0.62, -0.01, SHADED * 0.95)
    jambs(w, f, u, half, sill, spring)
    if near(1):
        round_arch(w, f, u, half, spring, 0.62, PROUD + 0.04, 9 if half > 1.2 else 7)
    if lights == 1 or not near(1):
        return
    each = half / 2 - 0.13                                                 # two small arches in a plate set back
    low = spring - 0.25
    for s in (-1, 1):
        arch_head(m, f, u + s * (each + 0.26 - 0.13), each, low, spring + half * 0.98, -0.8, -0.35, SHADED)
    f.box(m, u - 0.16, u + 0.16, low - 0.05, spring + half * 0.98, -0.8, -0.35, shade=SHADED)
    for s in (-1, 1):
        a, b = sorted((u + s * (2 * each + 0.13), u + s * half))
        f.box(m, a, b, sill, spring + half * 0.6, -0.8, -0.35, shade=SHADED)
    p = f.p(u, 0.0, -0.57)
    f.box(m, u - 0.28, u + 0.28, low - 0.45, low, -0.82, -0.32, shade=WORN)
    lathe(m, p[0], p[2], [(0.24, sill), (0.16, sill + 0.3), (0.16, low - 0.7), (0.24, low - 0.4)], of(8, 5), shade=WORN)


def string(w, f, u0, u1, y, out=0.24, tall=0.46):
    """A moulding along a wall, sloped to shed the rain."""
    f.box(w.trim, u0, u1, y - tall, y, -0.3, out, head=0.18, shade=SHADED)


def corner(w, x, z, sx, sz, y0, y1, teeth=True):
    """A corner's dressed stones: `sx`, `sz` say which way out it points. Long and short by courses
    on each side, laid on the picture's own courses; without `teeth` one strip."""
    m, long, short = w.trim, 1.5, 0.75
    ex, ez = x + sx * PROUD, z + sz * PROUD
    piece = lambda a, b, y, head: block(m, *sorted((ex, x - sx * a)), y, head, *sorted((ez, z - sz * b)), "stone")
    piece(short, short, y0, y1)
    if not (teeth and near(0)):
        return
    k = math.ceil(y0 / COURSE)
    while (k + 1) * COURSE <= y1:
        if k % 2:
            block(m, *sorted((x - sx * short, x - sx * long)), k * COURSE, (k + 1) * COURSE, *sorted((ez, z - sz * short)), "stone")
        else:
            block(m, *sorted((ex, x - sx * short)), k * COURSE, (k + 1) * COURSE, *sorted((z - sz * short, z - sz * long)), "stone")
        k += 1


def merlon(w, f, u0, u1, y, y0, o0, o1):
    """One merlon from the parapet's gap at `y0` to its coping."""
    f.box(w.wall, u0, u1, y0, y - 0.3, o0, o1)
    if near(1):
        f.box(w.trim, u0 - 0.12, u1 + 0.12, y - 0.34, y, o0 - 0.12, o1 + 0.14, head=0.16, shade=WORN)


def door(w, f, u, sill, half, spring, deep):
    """Boards in an opening, with iron bands."""
    f.box(w.boards, u - half, u + half, sill, spring + half + 0.1, -deep - 0.3, -deep, "door")
    if near(0):
        for y in (sill + 0.7, sill + (spring - sill) * 0.85):
            f.box(w.metal, u - half, u + half, y, y + 0.22, -deep - 0.1, -deep + 0.06, "door")


def pointed_head(m, f, middle, half, spring, top, o0, o1, shade=1.0):
    """The wall over one pointed arch, from foot to foot."""
    rings = [[f.p(middle + u, spring + y, o0), f.p(middle + u, spring + y, o1), f.p(middle + u, top, o1), f.p(middle + u, top, o0)]
        for u, y in bp.pointed(2 * half, of(3, 2, 2, 1))]
    m.solid("stone", rings, shade=shade)


def square_window(w, f, u, sill, half, head, shutters=True):
    """A straight-headed window in its opening (u - half, u + half, sill, head, 0.8): the glass set
    back behind iron bars, dressed stones round it, and boards that close it folded open."""
    back = -0.5 if near(2) else 0.05                                       # from far there is no opening
    f.box(w.trim, u - half, u + half, sill, head, back - 0.15, back, "glass", shade=hh.lamp(f.p(u, sill, 0.0)))
    if not near(1):
        return
    for s in (-1, 1):
        f.box(w.trim, *sorted((u + s * half, u + s * (half + 0.42))), sill, head, -0.4, PROUD, shade=SHADED)
    f.box(w.trim, u - half - 0.65, u + half + 0.65, head, head + 0.6, -0.4, PROUD + 0.04, shade=WORN)
    f.box(w.trim, u - half - 0.6, u + half + 0.6, sill - 0.4, sill, -0.6, 0.34, head=0.14, shade=WORN)
    for i in range(3 if near(0) else 0):
        at = u + half * (i - 1) * 0.5
        f.box(w.metal, at - 0.05, at + 0.05, sill, head, -0.3, -0.2, "door")
    if near(0):
        f.box(w.metal, u - half, u + half, (sill + head) / 2 - 0.05, (sill + head) / 2 + 0.05, -0.32, -0.18, "door")
    for s in (-1, 1) if shutters else ():
        f.box(w.boards, *sorted((u + s * (half + 0.46), u + s * (2 * half + 0.46))), sill, head, -0.05, PROUD + 0.1, "door")


def square_door(w, f, u, sill, half, head):
    """A straight-headed door in its opening (u - half, u + half, sill, head, 0.8)."""
    f.box(w.boards, u - half, u + half, sill, head, -0.9, -0.4 if near(2) else 0.05, "door")
    if near(1):
        for s in (-1, 1):
            f.box(w.trim, *sorted((u + s * half, u + s * (half + 0.55))), sill, head, -0.45, PROUD, shade=SHADED)
        f.box(w.trim, u - half - 0.8, u + half + 0.8, head, head + 0.75, -0.45, PROUD + 0.05, shade=WORN)
    if near(0):
        for y in (sill + 0.5, head - 0.7):
            f.box(w.metal, u - half, u + half, y, y + 0.18, -0.45, -0.34, "door")


def flight(w, x0, x1, top, z0, z1, wall0, wall1, steps):
    """A stone stair along x from `top` at x0 down to the ground at x1, between z0 and z1, its foot
    down in the earth; a parapet on its `wall0` side (z0) and `wall1` side (z1) where they are
    wanted. The treads are worn pale."""
    m, down = w.wall, 1.0 if x1 > x0 else -1.0
    m.solid("stone", [[(a, b, z) for a, b in ((x0, FOOT), (x1, FOOT), (x1, -0.4), (x0, top - 0.4))] for z in (z0, z1)])
    run, rise = (x1 - x0) / steps, top / steps
    for i in range(steps if near(1) else 0):
        a, y = x0 + run * i, top - rise * i
        w.trim.solid("stone", [[(a - 0.12 * down, y - rise - 0.3, z), (a + run, y - rise - 0.3, z), (a + run, y - 0.02, z), (a - 0.12 * down, y, z)]
            for z in (z0 + (0.5 if wall0 else 0.0), z1 - (0.5 if wall1 else 0.0))], shade=WORN)
    for za, zb in [pair for pair, wanted in (((z0, z0 + 0.5), wall0), ((z1 - 0.5, z1), wall1)) if wanted and near(2)]:
        m.solid("stone", [[(a, b, z) for a, b in ((x0, top - 0.6), (x1, -0.6), (x1, 1.4), (x0, top + 1.4))] for z in (za, zb)])
        if near(1):
            w.trim.solid("stone", [[(a, b, zb + 0.08), (a, b, za - 0.08), (a, b + 0.22, za - 0.08), (a, b + 0.22, zb + 0.08)]
                for a, b in ((x0, top + 1.4), (x1 + 0.08 * down, 1.4))], shade=WORN)
