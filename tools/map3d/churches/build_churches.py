#!/usr/bin/env python3
"""Builds the four churches of the 3D map by hand, with the mason of the palaces.

  python3 tools/map3d/churches/build_churches.py [chapel church church_b church_tower] [--out folder]

In metres, twice life size like the houses: x to the right, y up, z towards the front, the ground at
0. Each church is a function at the end of this file; its plan and height are fitted to its row in
data/screens/map3d/map3d_houses.csv, which the bake kept the ground free by. `--out` writes them to
another folder and leaves the game's files alone. Needs numpy and Pillow.

Every piece is laid as a closed solid (`Mason.solid`), and the pieces stand in one another; the faces
that lie against a wall or inside it are then left out (`onto`). A wall is a skin of masonry round its
openings (`pierced`) over a core set back behind it, so that a window, a door and a belfry's louvres
lie deep in the wall. Each file holds its church four times, each time with less on
it: its four levels of detail (palaces/hand_house.py). The kinds of surface, bound in
scenes/models/buildings/<type>.tscn, their pictures in assets/3D/buildings/church_kit/ drawn here too:

  * wall: the plain walls, laid by the metre: ashlar, or rubble on the two village churches. Its vertex
    colour's fourth number is the height of the ledge over it (`under`), which the rain runs down from;
  * dressed: on the village churches the ashlar of buttresses, arches and mouldings;
  * roof: the merchants' atlas (assets/3D/buildings/town_kit/), its slates or tiles for the roofs and
    its boards for doors, louvres and the bell's beam;
  * window: coloured glass; its vertex colour is the number that it is lit by at night.
"""
import contextlib
import csv
import functools
import math
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import build_palaces as bp  # noqa: E402
import hand_house as hh  # noqa: E402
from build_palaces import Face  # noqa: E402
from hand_house import near, of  # noqa: E402

FOOT = -22.0                 # the footing's bottom, under the steepest plot
DEEP = 0.95                  # how deep a window lies in its wall
LEDGE_M = 100.0              # the height that a vertex colour's fourth number stands for at 1 (house_surface.gdshader)
RING = 0.5                   # how wide the wedge stones round an opening are
NAVE, DARK = 41, 0           # the number a church's windows are lit by together; the one that is never lit
SLATE = (0.645, 0.515, 0.371)   # the merchants' slates to the town hall's quiet grey (linear)
bp.TILE_M.update(tile=8.0, stone=8.0, rubble=6.5)      # clay tiles and rubble are surfaces beside the mason's own


class Hole:
    """An opening in a wall: `half` its half width, `sill` and `spring` the heights its sides run
    between under a pointed head; without a spring a round one about `sill`. What stands in it:
    `glass` in so many `lights`, `louvre`, `door`, or nothing (`open`)."""

    def __init__(self, u, sill, spring, half, fill="glass", lights=1, splay=0.45, hood=True, lamp=NAVE):
        self.u, self.sill, self.spring, self.half = u, sill, spring, half
        self.fill, self.lights, self.splay, self.hood, self.lamp = fill, lights, splay, hood, lamp

    def head(self, grow=0.0):
        """Its upper edge from left to right, `grow` larger all round."""
        scale = (self.half + grow) / self.half
        if self.spring is None:
            n = of(8, 5, 3, 2) * 2
            r = self.half + grow
            return [(self.u - r * math.cos(math.pi * i / n), self.sill + r * math.sin(math.pi * i / n)) for i in range(n + 1)]
        return [(self.u + a * scale, self.spring + b * scale) for a, b in bp.pointed(2 * self.half, of(6 if self.half > 1.8 else 4, 2, 1, 1))]

    def outline(self, grow=0.0):
        head = self.head(grow)
        if self.spring is None:
            return head + [(a, 2 * self.sill - b) for a, b in head[-2:0:-1]]
        return [(self.u - self.half - grow, self.sill - grow)] + head + [(self.u + self.half + grow, self.sill - grow)]


@contextlib.contextmanager
def onto(m, f, least=-0.95):
    """What is laid in here stands on the wall `f`: of its faces only those stay that look out of the
    wall by `least` or more (the cosine). At the default only the backs go; at 0.01 a skin keeps its
    face and the slanting sides of its openings."""
    before = {surface: len(o["p"]) for surface, o in m.out.items()}
    yield
    for surface, o in m.out.items():
        at = before[surface]
        stay = [k for k in range(at, len(o["p"]), 3) if float(np.dot(o["n"][k], f.out)) > least]
        for key in o:
            o[key][at:] = [row for k in stay for row in o[key][k:k + 3]]


def strip(m, near_line, far_line, toward, surface="stone", shade=1.0, at=0.0):
    """A band of stones between two lines in space, seen from `toward`: their joints run across it, as
    the wedge stones of an arch do."""
    o, tile, run = m.out[surface], bp.TILE_M[surface], at
    for a, b, c, d in zip(near_line, near_line[1:], far_line[1:], far_line):
        step, wide = float(np.linalg.norm(b + c - a - d)) / 2, float(np.linalg.norm(d - a))
        quad, laid = [a, b, c, d], [(at, run), (at, run + step), (at + wide, run + step), (at + wide, run)]
        normal = bp.newell(quad)
        if normal is None:
            continue
        if np.dot(normal, toward) < 0.0:
            quad, laid, normal = quad[::-1], laid[::-1], -normal
        for k in ((0, 1, 2), (0, 2, 3)):
            o["p"] += [list(quad[i]) for i in k]
            o["n"] += [list(normal)] * 3
            o["uv"] += [[laid[i][0] / tile, laid[i][1] / tile] for i in k]
            o["c"] += [[shade, shade, shade, 1.0]] * 3
        run += step


def surround(m, f, hole):
    """The dressed stones round an opening: the arch's ring, on rubble down to the sill too."""
    out = hole.splay
    if hole.spring is None:
        lines = [hole.outline(g) + hole.outline(g)[:1] for g in (out, out + RING)]
    else:
        lines = [hole.head(g) for g in (out, out + RING)]
        if m.body != "stone":
            lines = [[(line[0][0], hole.sill - 0.1)] + line + [(line[-1][0], hole.sill - 0.1)] for line in lines]
    strip(m, *[[f.p(u, y, 0.03) for u, y in line] for line in lines], f.out, shade=1.05, at=abs(hole.u) % 5.0)


@contextlib.contextmanager
def plain(m, f, ledge):
    """What is laid in here lies in the wall `f`: its flat face is of the church's own walling, and
    remembers the height of the ledge over it (none: no rain runs down it)."""
    o = m.out["stone"]
    before = len(o["p"])
    yield
    to = m.out[m.body]
    kept = {key: o[key][:before] for key in o}
    for k in range(before, len(o["p"]), 3):
        flat = float(np.dot(o["n"][k], f.out)) > 0.99
        for key in o:
            rows = o[key][k:k + 3]
            if flat and key == "uv":
                rows = [[v * bp.TILE_M["stone"] / bp.TILE_M[m.body] for v in row] for row in rows]
            if flat and key == "c" and ledge is not None:
                rows = [row[:3] + [min(ledge / LEDGE_M, 0.98)] for row in rows]
            (to if flat and to is not o else kept)[key].extend(rows)
    o.update(kept)


def on_wall(build):
    """A moulding on a wall, its first two arguments the mason and the wall."""
    @functools.wraps(build)
    def out(m, f, *args, **more):
        with onto(m, f):
            build(m, f, *args, **more)
    return out


def along(line, u):
    """The height of a broken line of (u, y) at u."""
    return float(np.interp(u, [p[0] for p in line], [p[1] for p in line]))


def prism(m, f, outline, o0, o1, surface="stone", shade=1.0):
    m.solid(surface, [[f.p(a, b, o) for a, b in outline] for o in (o0, o1)], shade=shade)


def band(m, f, path, wide, o0, o1, surface="stone", shade=1.0, square=True, whole=False):
    """A moulding along a path of (u, y) that runs up the left side: `wide` outward of it, `square` or
    with an edge in its middle; `whole`, seen from behind too."""
    pts = np.array(path, float)
    rings = []
    for i, p in enumerate(pts):
        after = pts[i + 1] - p if i < len(pts) - 1 else p - pts[i - 1]
        before = p - pts[i - 1] if i > 0 else after
        before, after = before / np.linalg.norm(before), after / np.linalg.norm(after)
        mid = (before + after) / np.linalg.norm(before + after)
        far = p + np.array([-mid[1], mid[0]]) * wide / max(float(mid @ before), 0.5)
        rings.append([f.p(*p, o0), f.p(*p, o1), f.p(*far, o1), f.p(*far, o0)] if square else [f.p(*p, o0), f.p(*((p + far) / 2), o1), f.p(*far, o0)])
    with contextlib.nullcontext() if whole else onto(m, f):
        m.solid(surface, rings, shade=shade)


def ring(m, f, u, y, r0, r1, o0, o1, sides):
    """A round moulding, in two halves."""
    for start in (0.0, math.pi):
        turn = [start + math.pi * i / (sides // 2) for i in range(sides // 2 + 1)]
        with onto(m, f):
            m.solid("stone", [[f.p(u + r * math.cos(a), y + r * math.sin(a), o) for r, o in ((r0, o0), ((r0 + r1) / 2, o1), (r1, o0))] for a in turn], shade=1.04)


def sheet(m, f, outline, o, surface, shade, picture=None):
    """A flat piece with nothing behind it: a window's glass. `picture`: the middle (u, y) and the size
    in metres of one repeat of its picture, where that is not laid by the metre from the wall's own zero."""
    pts = [f.p(a, b, o) for a, b in reversed(outline)]
    at = m.out[surface]
    for i in range(1, len(pts) - 1):
        q = [pts[0], pts[i], pts[i + 1]]
        at["p"] += [list(p) for p in q]
        at["n"] += [list(f.out)] * 3
        if picture:
            u, y, size = picture
            own = [outline[len(outline) - 1 - k] for k in (0, i, i + 1)]
            at["uv"] += [[(a - u) / size + 0.5, (y - b) / size + 0.5] for a, b in own]
        else:
            at["uv"] += [[u / bp.TILE_M[surface], v / bp.TILE_M[surface]] for u, v in bp.laid(q, f.out)]
        at["c"] += [[shade, shade, shade, 1.0]] * 3


def spoke(m, f, u, y, a, r0, r1, half, o0, o1):
    d, q = np.array((math.cos(a), math.sin(a))), np.array((-math.sin(a), math.cos(a))) * half
    with onto(m, f):
        prism(m, f, [np.array((u, y)) + p for p in (d * r0 - q, d * r1 - q, d * r1 + q, d * r0 + q)], o0, o1)


def moved(f, o):
    """The same face, `o` further out."""
    out = Face(0.0, 0.0, tuple(f.out))
    out.at = f.p(0.0, 0.0, o)
    return out


def tracery(m, g, hole):
    """The stonework in a window; `g` is the glass's own face."""
    w = 2 * hole.half
    bar = 0.09 + 0.022 * w
    if hole.spring is None:                                 # a rose: an eye, petals about it, a round arch at each petal's end
        r, count = hole.half, max(6, 2 * round(hole.half * 1.4))
        if r < 1.4:
            return
        ring(m, g, hole.u, hole.sill, r * 0.2, r * 0.2 + bar, 0.0, 0.42, 12)
        for i in range(count):
            a = (i + 0.5) * math.tau / count
            spoke(m, g, hole.u, hole.sill, a, r * 0.2, r * 1.02, bar * 0.5, 0.0, 0.36)
            if near(0):
                b, reach, wide = a + math.pi / count, r * 0.72, r * 0.72 * math.sin(math.pi / count)
                d, q = np.array((math.cos(b), math.sin(b))), np.array((math.sin(b), -math.cos(b)))
                path = [np.array((hole.u, hole.sill)) + d * (reach + wide * math.sin(t)) - q * wide * math.cos(t) for t in (0.0, math.pi / 4, math.pi / 2, math.pi * 3 / 4, math.pi)]
                band(m, g, path, bar * 1.1, 0.0, 0.32, square=False)
        return
    if hole.lights < 2:
        return
    each = w / hole.lights
    small = hole.half - bar / 2 if hole.lights == 2 else each - bar
    for i in range(1, hole.lights):
        at = hole.u - hole.half + each * i
        with onto(m, g):
            g.box(m, at - bar / 2, at + bar / 2, hole.sill - 0.1, hole.spring + each * 0.35, 0.0, 0.34)
    if hole.spring - hole.sill > 6.5:                        # a tall one is tied across
        y = (hole.sill + hole.spring) / 2
        with onto(m, g):
            g.box(m, hole.u - hole.half, hole.u + hole.half, y - bar / 2, y + bar / 2, 0.0, 0.3)
    if not near(0):
        return
    for i in range(hole.lights):
        at = hole.u - hole.half + each * (i + 0.5)
        band(m, g, [(at + a, hole.spring + b) for a, b in bp.pointed(small, 2)], bar * 1.1, 0.0, 0.32, square=False)
    r = hole.half * (0.34 if hole.lights == 2 else 0.42)
    top = 1.63 * hole.half
    y = hole.spring + top - r * 1.75
    ring(m, g, hole.u, y, r - bar, r, 0.0, 0.34, 12 if r > 1.2 else 8)
    if r > 1.2:
        for i in range(4):
            spoke(m, g, hole.u, y, math.pi / 4 + i * math.pi / 2, r * 0.35, r - bar * 0.5, bar * 0.4, 0.0, 0.26)


def louvres(m, g, hole):
    """Sloping boards one over another, open between them."""
    top = hole.head()[len(hole.head()) // 2][1]
    count = max(3, round((top - hole.sill) / of(1.15, 1.7, 1, 1)))
    step = (top - hole.sill) / count
    edge = hole.head()
    left = [(p[1], hole.u - p[0]) for p in edge[:len(edge) // 2 + 1]]
    for i in range(count):
        y = hole.sill + step * i
        wide = hole.half if y <= hole.spring else float(np.interp(y, [p[0] for p in left], [p[1] for p in left]))
        if wide < 0.3:
            continue
        cut = [(0.05, y + step * 0.95), (0.8, y + 0.02), (0.8, y + 0.14), (0.05, y + step * 0.95 + 0.12)]
        m.solid("door", [[g.p(hole.u + s * (wide + 0.12), b, o) for o, b in cut] for s in (-1, 1)], shade=0.42)


def filled(m, f, hole, deep):
    """What stands in an opening, at its back; from the second level on it lies on the wall instead."""
    surface = {"glass": "glass", "louvre": "door", "door": "door"}.get(hole.fill)
    # each light has a row of medallions of its own; a rose has one in its eye
    each = 2 * hole.half / hole.lights
    lit = (hole.u, hole.sill, min(hole.half * 0.9, 2.4)) if hole.spring is None else (hole.u - hole.half + each / 2, hole.sill + each / 2, each)
    lit = lit if surface == "glass" else None
    if not near(1):
        if surface and hole.half > of(0, 0, 0.35, 0.6):
            shade = (hole.lamp + 0.5) / 255.0 if surface == "glass" else 0.42 if hole.fill == "louvre" else 0.8
            sheet(m, f, hole.outline(0.1), 0.05, surface, shade, lit)
        return
    g = moved(f, -deep)
    if hole.fill == "glass":
        sheet(m, g, hole.outline(0.12), 0.06, "glass", (hole.lamp + 0.5) / 255.0, lit)
        tracery(m, g, hole)
    elif hole.fill == "louvre":
        louvres(m, g, hole)
    elif hole.fill == "door":
        sheet(m, g, hole.outline(0.12), 0.08, "door", 0.8)
        if near(0):
            g.box(m, hole.u - 0.09, hole.u + 0.09, hole.sill, hole.spring + hole.half * 1.5, 0.0, 0.2, "door")


def pierced(m, f, u0, u1, y0, top, holes=(), deep=DEEP, shade=1.0, back=None, whole=False):
    """A wall's skin, `deep` thick, from u0 to u1 and from y0 to `top` (a height, or a broken line of
    (u, y)), round its openings, whose sides splay outward. An opening that meets a corner of the line
    has its own middle there. Of the skin only what shows is laid, unless it is seen from behind too
    (`whole`)."""
    line = top if isinstance(top, list) else [(u0, top), (u1, top)]
    for hole in holes:
        filled(m, f, hole, back or deep)
    if not near(1):
        return
    with contextlib.nullcontext() if whole else onto(m, f, 0.01):
        __skin(m, f, u0, u1, y0, line, holes, deep, shade, whole)
    for hole in holes:
        out = hole.half + hole.splay
        if hole.hood and hole.fill != "door":
            surround(m, f, hole)
        if hole.hood and near(0):
            if hole.spring is None:
                ring(m, f, hole.u, hole.sill, out + RING, out + RING + 0.32, -0.2, 0.24, 24)
            else:
                band(m, f, [(hole.u - out - RING, hole.spring - 0.6)] + hole.head(hole.splay + RING) + [(hole.u + out + RING, hole.spring - 0.6)], 0.32, -0.05, 0.26, shade=1.05, square=False)


def __skin(m, f, u0, u1, y0, line, holes, deep, shade, whole):
    high = lambda u: along(line, u)
    level = line[0][1] if max(y for _, y in line) - min(y for _, y in line) < 0.01 else None

    def lay(rings, ledge=level):
        with plain(m, f, ledge):
            m.solid("stone", rings, shade=shade)

    def post(left, right):                                   # each (at the back, at the front)
        cuts = [left] + [(u, u) for u, _ in line if max(left) + 1e-6 < u < min(right) - 1e-6] + [right]
        for a, b in zip(cuts, cuts[1:]):
            if min(b[0] - a[0], b[1] - a[1]) > 0.004:
                lay([[f.p(u[0], y0, -deep), f.p(u[1], y0, 0.0), f.p(u[1], high(u[1]), 0.0), f.p(u[0], high(u[0]), -deep)] for u in (a, b)])

    edge = (u0, u0)
    for hole in sorted(holes, key=lambda h: h.u):
        out = hole.half + hole.splay
        post(edge, (hole.u - hole.half, hole.u - out))
        edge = (hole.u + hole.half, hole.u + out)
        inner, outer = hole.head(), hole.head(hole.splay)
        flat = -deep if whole else 0.0                       # a skin's own arch is a strip: its joints run across it
        lay([[f.p(*(a if whole else b), flat), f.p(*b, 0.0), f.p(b[0], high(b[0]), 0.0), f.p(a[0], high(a[0]), -deep)] for a, b in zip(inner, outer)])
        if not whole:
            strip(m, [f.p(*b, 0.0) for b in outer], [f.p(*a, -deep) for a in inner], f.out, shade=shade)
        if hole.spring is None:
            low = lambda p: (p[0], 2 * hole.sill - p[1])
            lay([[f.p(a[0], y0, -deep), f.p(b[0], y0, 0.0), f.p(*low(b), 0.0), f.p(*low(a), -deep)] for a, b in zip(inner, outer)], low(outer[len(outer) // 2])[1])
        elif hole.sill > y0 + 0.1:                           # the wall under it, its sill sloping out
            fall = 0.03 if hole.fill in ("door", "open") else min(0.55, hole.splay * 1.2)
            lay([[f.p(u, y0, -deep), f.p(u, y0, 0.0), f.p(u, hole.sill - fall, 0.0), f.p(u, hole.sill, -deep)] for u in (hole.u - out, hole.u + out)], hole.sill - fall)
    post(edge, (u1, u1))


def block(m, x0, x1, z0, z1, y0, y1, inset=(0.0, 0.0, 0.0, 0.0), surface=None, shade=1.0):
    """A plain block: the core behind a building's skins, set back by `inset` (-x, +x, -z, +z) where a
    skin stands before it."""
    if near(1):
        x0, x1, z0, z1 = x0 + inset[0], x1 - inset[1], z0 + inset[2], z1 - inset[3]
    m.solid(surface or m.body, [[(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)] for y in (y0, y1)], shade=shade)


@on_wall
def plinth(m, f, u0, u1, high=2.0, out=0.35):
    """The foot of a wall: a sloping head and a moulding over it."""
    if near(1):
        f.box(m, u0 - out, u1 + out, FOOT, high, -0.3, out, head=0.3, shade=0.95)
    if near(0):
        f.box(m, u0 - out * 0.4, u1 + out * 0.4, high - 0.1, high + 0.35, -0.3, out * 0.45, head=0.2, shade=1.05)


@on_wall
def course(m, f, u0, u1, y, out=0.28):
    if near(1):
        bp.course(m, f, u0, u1, y, out, 0.45)


@on_wall
def eaves(m, f, u0, u1, y, out=0.5, under=0.5):
    """The head of a wall: a moulding on small corbels, `under` the slope of a roof that comes down
    past it."""
    y -= under
    if near(1):
        f.box(m, u0, u1, y - 0.5, y + 0.1, -0.3, out, shade=1.04)
    if near(0):
        count = max(2, round((u1 - u0) / (3.3 if y > 25.0 else 2.2 if y > 14.0 else 1.7)))
        for i in range(count):
            at = u0 + (u1 - u0) * (i + 0.5) / count
            f.box(m, at - 0.2, at + 0.2, y - 0.9, y - 0.45, -0.2, out * 0.75, shade=0.96)


def buttress(m, f, u, half, top, reach, spire=0.0, steps=3):
    """A buttress: each stage reaches out less than the one under it and sheds the rain on a slope.
    With `spire` it carries a pinnacle that much higher."""
    if near(1):
        line = [(-0.3, FOOT), (reach + 0.3, FOOT), (reach + 0.3, 1.8), (reach, 2.15)]
        for i in range(steps):
            y = 2.0 + (top - 2.0) * (i + 1) / steps
            r, then = reach * (1 - i / steps * 0.8), reach * (1 - (i + 1) / steps * 0.8) if i < steps - 1 else 0.0
            line += [(r, y - (r - then) * 1.5), (then, y)]
        line += [(-0.3, top), (-0.3, FOOT + 1.0)]
        with onto(m, f):
            m.solid("stone", [[f.p(s, y, o) for o, y in line] for s in (u - half, u + half)])
    else:
        m.solid("stone", [[f.p(s, y, o) for o, y in ((-0.3, FOOT), (reach, FOOT), (reach, top * 0.5), (reach * 0.4, top), (-0.3, top))] for s in (u - half, u + half)])
    if spire:
        p = f.p(u, 0.0, reach * 0.12)
        spike(m, p[0], p[2], half * 0.8, top - reach * 0.8, top + spire)


def spike(m, x, z, half, y0, y1):
    """A pinnacle; from far a plain shaft under a point."""
    if near(0):
        bp.pinnacle(m, x, z, half, y0, y1)
    else:
        neck = y0 + (y1 - y0) * 0.45
        block(m, x - half, x + half, z - half, z + half, y0, neck, surface="stone")
        bp.pyramid(m, x, z, half * 1.1, neck, y1)


def cross(m, f, y0, y1, o=0.0):
    """A stone cross on a gable or a spire."""
    h = y1 - y0
    t = 0.07 * h + 0.05
    if near(1):
        f.box(m, -t, t, y0, y1, o - t, o + t)
        f.box(m, -h * 0.3, h * 0.3, y1 - h * 0.42, y1 - h * 0.42 + 2 * t, o - t * 0.95, o + t * 0.95)
    elif near(2):
        f.box(m, -t, t, y0, y1, o - t, o + t)


def finial(m, x, z, y0, y1):
    """The ball and the iron cross on a spire's point."""
    h = y1 - y0
    if near(1):
        bp.lathe(m, x, z, [(0.0, y0 - 0.5), (0.4, y0), (0.4, y0 + 0.25), (0.0, y0 + 0.7)], 8, smooth=False, shade=0.8)
    f = Face(x, z, "+z")
    t = 0.11 if near(1) else 0.16
    f.box(m, -t, t, y0 - 0.5, y1, -t, t, shade=0.5)
    if near(1):
        f.box(m, -h * 0.24, h * 0.24, y1 - h * 0.36, y1 - h * 0.36 + 0.22, -0.1, 0.1, shade=0.5)


def slope(m, f, long, a, b, surface, thick=0.45, ends=0.0):
    """One slope of a roof, from its eave `a` to its head `b`, both (u, y), running back `long` from
    the face of its end."""
    prism(m, f, [a, b, (b[0], b[1] - thick), (a[0], a[1] - thick)], -long + ends, -ends, surface)


def saddle(m, f, long, w, eave, ridge, surface, over=0.55, middle=0.0, ends=0.3):
    """A roof over a house `w` to either side of its ridge, standing `over` past the walls."""
    rise = (ridge - eave) / w
    for s in (-1, 1):
        slope(m, f, long, (middle + s * (w + over), eave - over * rise + 0.45), (middle, ridge + 0.45), surface, ends=ends)
    if near(1):
        f.box(m, middle - 0.26, middle + 0.26, ridge + 0.1, ridge + 0.72, -long + ends, -ends, surface)


def coping(m, f, line, wide=1.0, high=0.95, out=0.22, lip=False):
    """The stones on a gable over the roof's edge, along a broken line of (u, y), with a kneeler at
    each foot. They stand `out` before the wall as a square block; with `lip`, as a moulding with an
    edge in its middle, which has no underside: seen from the side a square block's underside is a
    dark line thinner than a pixel."""
    if not near(2):
        return
    band(m, f, line, high, -wide, 0.0 if lip else out, shade=1.05, whole=True)
    if lip and near(1):
        band(m, f, line, high, 0.0, out, shade=1.05, square=False)
    if near(0):
        for at in (line[0], line[-1]):
            if at[1] > min(y for _, y in line) + 0.01:
                continue
            s = 1 if at[0] > (line[0][0] + line[-1][0]) / 2 else -1
            u = sorted((at[0] - s * 0.7, at[0] + s * 0.45))
            f.box(m, u[0], u[1], at[1] - 1.0, at[1] + 0.35, -wide, out + 0.04, shade=1.05)


def gable(m, f, w, eave, ridge, tiers, y0=FOOT, middle=0.0, line=None, deep=DEEP, cap=True, whole=False, lip=False):
    """A gable wall and its coping. `tiers`: the wall in stages, (where it ends, its openings); `line`
    its outline where that is not a plain gable; `lip`: the coping's front is a moulding (`coping`)."""
    line = line or [(middle - w, eave), (middle, ridge), (middle + w, eave)]
    peak = max(y for _, y in line)
    for i, (y1, holes) in enumerate(tiers):
        y1 = y1 or peak
        us = [line[0][0]]
        for (a, ya), (b, yb) in zip(line, line[1:]):
            for y in sorted((y0, y1), reverse=yb < ya):
                if min(ya, yb) < y < max(ya, yb):
                    us.append(a + (b - a) * (y - ya) / (yb - ya))
            us.append(b)
        top = [(u, min(along(line, u), y1)) for u in us if along(line, u) >= y0 - 1e-6]
        pierced(m, f, top[0][0], top[-1][0], y0, top, holes, deep, whole=whole)
        y0 = y1
    if cap:
        coping(m, f, line, lip=lip)


def hall(m, x0, x1, z0, z1, eave, ridge, axis, skins=(1, 1, 1, 1), surface="slate", roof=True, y0=FOOT):
    """The core of a house under a saddle roof, set back behind the skins (-x, +x, -z, +z)."""
    inset = [DEEP * s for s in skins]
    block(m, x0, x1, z0, z1, y0, eave, inset)
    if not near(1):
        inset = [0.0] * 4
    f = Face((x0 + x1) / 2, z1, "+z") if axis == "z" else Face(x1, (z0 + z1) / 2, "+x")
    long, w = (z1 - z0, (x1 - x0) / 2) if axis == "z" else (x1 - x0, (z1 - z0) / 2)
    back, front = (inset[2], inset[3]) if axis == "z" else (inset[0], inset[1])
    prism(m, f, [(-w, eave), (w, eave), (0.0, ridge)], -long + back, -front, m.body)
    if roof:
        saddle(m, f, long, w, eave, ridge, surface)


def polygon(x, z, r, turn=0.0, sides=8):
    """The corners of a polygon about (x, z), `r` from its middle to its sides."""
    far = r / math.cos(math.pi / sides)
    return [(x + far * math.cos(turn + (i + 0.5) * math.tau / sides), z + far * math.sin(turn + (i + 0.5) * math.tau / sides)) for i in range(sides)]


def apse(m, x, z, r, eave, ridge, surface, hole, reach=1.4, spire=0.0, foot=2.0):
    """The rounded end of a choir towards -z: five sides of an octagon, a window in each (`hole` makes
    one), a buttress on each corner, half a pyramid for its roof."""
    side = r * math.tan(math.pi / 8)
    turns = [math.pi + i * math.pi / 4 for i in range(5)]
    inner = r - DEEP if near(1) else r
    corners = polygon(x, z, inner)
    behind = [p for p in corners if p[1] < z - 0.01]
    behind = sorted(behind, key=lambda p: math.atan2(p[1] - z, p[0] - x))
    plan = [(x - inner, z + 0.5)] + [(x - inner, z - inner * math.tan(math.pi / 8))] + behind[1:-1] + [(x + inner, z - inner * math.tan(math.pi / 8)), (x + inner, z + 0.5)]
    m.solid("stone", [[(a, y, b) for a, b in plan] for y in (FOOT, eave)])
    for a in turns:
        out = (math.cos(a), 0.0, math.sin(a))
        f = Face(x + r * out[0], z + r * out[2], out)
        half = side if 0 < turns.index(a) < 4 else side
        pierced(m, f, -half, half, FOOT, eave, [hole(0.0)])
        plinth(m, f, -half, half, foot)
        eaves(m, f, -half - 0.2, half + 0.2, eave)
    for i in range(4):
        a = math.pi + (i + 0.5) * math.pi / 4
        far = r / math.cos(math.pi / 8)
        f = Face(x + far * math.cos(a), z + far * math.sin(a), (math.cos(a), 0.0, math.sin(a)))
        buttress(m, f, 0.0, 0.6, eave - 0.6, reach, spire)
    over = r + 0.55
    rise = (ridge - eave) / r
    low = eave - 0.55 * rise + 0.45
    edge = lambda q: [(x - q, z), (x - q, z - q * math.tan(math.pi / 8))] + [(x + q / math.cos(math.pi / 8) * math.cos(a), z + q / math.cos(math.pi / 8) * math.sin(a))
        for a in (math.pi * 1.375, math.pi * 1.625)] + [(x + q, z - q * math.tan(math.pi / 8)), (x + q, z)]
    m.solid(surface, [[(a, low - 0.45, b) for a, b in edge(over)], [(a, low, b) for a, b in edge(over)], [(x, ridge + 0.45, z)] * 6])


def spire(m, x, z, r, y0, tip, square=0.0, sides=8, over=0.4):
    """A slated spire: eight sides laid in bands. With `square` it rises off a square tower of that
    half width, its corners cut back to the octagon."""
    bands = of(4, 2, 1, 1)
    at = lambda q: [(a, b) for a, b in polygon(x, z, q, 0.0, sides)]
    rings = [[(a, y0 + (tip - y0) * i / bands, b) for a, b in at(max((r + over) * (1 - i / bands), 0.05))] for i in range(bands + 1)]
    m.solid("slate", [[(a, y0 - 0.3, b) for a, b in at(r + over)]] + rings)
    if square:                                               # the broaches: half pyramids in the corners
        s = square + over
        for sx in (-1, 1):
            for sz in (-1, 1):
                cut = (r + over) * math.tan(math.pi / 8)
                high = (tip - y0) * 0.2
                lean = (r + over) * (1 - 0.2) * math.sqrt(0.5)
                foot = [(x + sx * s, y0 - 0.3, z + sz * s), (x + sx * cut, y0 - 0.3, z + sz * s), (x + sx * cut * 0.4, y0 - 0.3, z + sz * cut * 0.4), (x + sx * s, y0 - 0.3, z + sz * cut)]
                m.solid("slate", [foot, [(x + sx * lean, y0 + high, z + sz * lean)] * 4])


def bell(m, x, z, y, size):
    """A bell hung from its beam at y."""
    if near(1):
        bp.lathe(m, x, z, [(size * 0.2, y), (size * 0.55, y - size * 0.25), (size * 0.65, y - size * 1.0), (size, y - size * 1.7), (size, y - size * 1.8)], of(12, 8, 6, 6), "door", shade=0.3)


def portal(m, f, u, half, spring, deep, orders):
    """The mouldings of a great door, one within another, each lying deeper than the last."""
    if not near(1):
        return
    count = of(orders, 1, 0, 0)
    for k in range(count):
        t = (k + 0.5) / count
        hole = Hole(u, 0.5, spring, half)
        grow = (orders * 0.5) * t
        o = -deep * (1 - t)
        head = hole.head(grow)
        band(m, f, [(u - half - grow, 0.3)] + head + [(u + half + grow, 0.3)], 0.42, o - 0.5, o + 0.12, shade=1.06 - 0.03 * k)


def door_steps(m, f, u, half, reach=1.1):
    """Steps from the sill of a door `half` wide to each side, out to `reach`. They go on under the
    model's ground, for a church that stands on a slope."""
    if near(1):
        rise, run = 0.3, 0.19
        count = 1 + int((reach - 0.4) / run + 0.01)
        for i in range(count):
            top, wide = 0.5 - rise * i, half + 0.4 + 0.15 * i
            f.box(m, u - wide, u + wide, FOOT if i == count - 1 else top - rise - 0.05, top, -0.4, reach - run * (count - 1 - i), shade=0.92)


# --- the four churches ---------------------------------------------------------------------------

def chapel(m):
    """One room under slates, three narrow windows a side, a bell in a cote on the front gable."""
    m.body = "rubble"
    w, l, eave, ridge = 7.2, 13.6, 9.4, 19.4
    hall(m, -w, w, -l, l, eave, ridge, "z")
    for s, out in ((-1, "-x"), (1, "+x")):
        f = Face(s * w, 0.0, out)
        pierced(m, f, -l, l, FOOT, eave, [Hole(u, 2.8, 5.0, 0.85) for u in (-9.0, 0.0, 9.0)])
        plinth(m, f, -l, l)
        eaves(m, f, -l + 0.6, l - 0.6, eave)
        for u in (-l + 0.75, -4.5, 4.5, l - 0.75):
            buttress(m, f, u, 0.7, 7.6, 1.55, steps=2)
    front, back = Face(0.0, l, "+z"), Face(0.0, -l, "-z")
    gable(m, front, w, eave, ridge, [(8.4, [Hole(0.0, 0.5, 3.3, 1.35, "door", splay=0.75)]), (None, [Hole(0.0, 11.4, None, 1.15)])], cap=False)
    portal(m, front, 0.0, 1.35, 3.3, DEEP, 2)
    door_steps(m, front, 0.0, 1.9)
    gable(m, back, w, eave, ridge, [(None, [Hole(0.0, 4.2, 8.2, 2.2, lights=3)])])
    for f in (front, back):
        plinth(m, f, -w, -2.4) if f is front else plinth(m, f, -w, w)
        if f is front:
            plinth(m, f, 2.4, w)
        for s in (-1, 1):
            buttress(m, f, s * (w - 0.75), 0.7, 7.6, 1.1, steps=2)
    course(m, back, -w, w, 3.6)
    cross(m, back, ridge + 0.6, ridge + 2.7, -0.4)
    # the cote: a piece of wall on the gable, one arch through it
    c, foot, head, peak = 2.3, 16.0, 23.9, 26.8
    side = [(-w, eave), (0.2 - c, ridge - (c - 0.2) * (ridge - eave) / w)]
    coping(m, front, side)
    coping(m, front, [(-u, y) for u, y in reversed(side)])
    f = moved(front, 0.25)
    thick = 1.9
    if near(2):
        line = [(-c, head), (0.0, peak), (c, head)]
        hole = Hole(0.0, 20.5, 22.8, 1.05, "open", splay=0.12)
        if near(1):
            pierced(m, f, -c, c, foot, line, [hole], deep=thick, whole=True)
        else:
            for s in (-1, 1):
                f.box(m, min(s * c, s * 1.05), max(s * c, s * 1.05), foot, head, -thick, 0.0)
            f.box(m, -c, c, foot, 20.5, -thick, 0.0)
            prism(m, f, [(-c, head - 0.4), (c, head - 0.4), (c, head), (0.0, peak), (-c, head)], -thick, 0.0)
    else:
        prism(m, f, [(-c, foot), (c, foot), (c, head), (0.0, peak), (-c, head)], -thick, 0.0)
    if near(1):
        course(m, f, -c, c, 20.4, 0.22)
        course(m, moved(back, thick - 0.25 - 2 * l), -c, c, 20.4, 0.22)
        band(m, f, [(-c - 0.3, head - 0.4), (0.0, peak), (c + 0.3, head - 0.4)], 0.5, -thick - 0.2, 0.2, shade=1.05, whole=True)
        f.box(m, -1.3, 1.3, 23.1, 23.45, -thick / 2 - 0.2, -thick / 2 + 0.2, "door", 0.45)
    mid = f.p(0.0, 0.0, -thick / 2)
    bell(m, mid[0], mid[2], 23.15, 0.72)
    cross(m, f, peak + 0.2, 28.36, -thick / 2)


def quoins(m, x, z, sx, sz, y0, y1):
    """The dressed stones up a corner, long and short by turns."""
    if not near(1):
        return
    count = round((y1 - y0) / 0.8)
    for i in range(count):
        a, b = ((1.25, 0.7), (0.7, 1.25))[i % 2]
        y = y0 + (y1 - y0) * i / count
        xs, zs = sorted((x + sx * 0.05, x - sx * a)), sorted((z + sz * 0.05, z - sz * b))
        m.solid("stone", [[(xs[0], v, zs[0]), (xs[1], v, zs[0]), (xs[1], v, zs[1]), (xs[0], v, zs[1])] for v in (y, y + (y1 - y0) / count)], shade=1.03)


def square_tower(m, x, z, h, stages, top, deep=1.2, reach=1.3, feet=("+x", "-x", "+z", "-z"), half=0.95, steps=3, high=None):
    """A tower `h` to either side of its middle. `stages`: from the ground up, (where it ends, {face:
    openings}, whether the stage is hollow). Buttresses stand in pairs at its corners on `feet`."""
    faces = {"+x": Face(x + h, z, "+x"), "-x": Face(x - h, z, "-x"), "+z": Face(x, z + h, "+z"), "-z": Face(x, z - h, "-z")}
    y0 = FOOT
    for y1, holes, hollow in stages:
        if not (hollow and near(1)):
            block(m, x - h, x + h, z - h, z + h, y0, y1, (deep,) * 4)
        for side, f in faces.items():
            pierced(m, f, -h, h, y0, y1, holes.get(side, ()), deep, whole=hollow)
            if y1 < top:
                course(m, f, -h, h, y1 + 0.2, 0.35)
        y0 = y1
    if near(1):
        block(m, x - h, x + h, z - h, z + h, top - 0.5, top, (0.4,) * 4)
    for side in feet:
        for s in (-1, 1):
            buttress(m, faces[side], s * (h - half), half, high or top * 0.62, reach, steps=steps)
    return faces


def church(m):
    """A village church: one roof over nave and aisles, a lower chancel, a tower at the front under a
    cap of slates, a porch on one side and a vestry on the other."""
    m.body = "rubble"
    w, z0, z1 = 13.6, -12.6, 17.2
    knee, eave, ridge = (7.4, 17.0), 10.2, 27.4
    line = [(-w, eave), (-knee[0], knee[1]), (0.0, ridge), (knee[0], knee[1]), (w, eave)]
    front, back = Face(0.0, z1, "+z"), Face(0.0, z0, "-z")
    long = z1 - z0
    block(m, -w, w, z0, z1, FOOT, eave, (DEEP,) * 4)
    inner = DEEP if near(1) else 0.0
    prism(m, front, line, -long + inner, -inner, m.body)
    fall = (knee[1] - eave) / (w - knee[0])
    for s in (-1, 1):
        slope(m, front, long, (s * (knee[0] + 0.12), knee[1] + 0.35), (0.0, ridge + 0.45), "tile", ends=0.3)
        slope(m, front, long, (s * (w + 0.6), eave - 0.6 * fall + 0.45), (s * (knee[0] - 0.3), knee[1] + 0.3 * fall + 0.45), "tile", ends=0.3)
    if near(1):
        front.box(m, -0.26, 0.26, ridge + 0.1, ridge + 0.72, -long + 0.3, -0.3, "tile")
    gable(m, front, w, eave, ridge, [(None, [Hole(u, 3.8, 6.6, 0.95) for u in (-10.2, 10.2)])], line=line)
    gable(m, back, w, eave, ridge, [(None, [Hole(u, 3.8, 6.6, 0.95) for u in (-10.3, 10.3)])], line=line)
    bays = [z1 - long * (i + 0.5) / 4 for i in range(4)]
    for s, out in ((-1, "-x"), (1, "+x")):
        f = Face(s * w, 0.0, out)
        shut = 1 if s > 0 else 3                              # the bay the porch or the vestry stands before
        holes = [Hole(-s * z, 2.8, 5.2, 1.3, lights=2) for i, z in enumerate(bays) if i != shut]
        if s > 0:
            holes.append(Hole(-s * bays[1], 0.5, 3.3, 1.25, "door"))
        low, high = sorted((-s * z0, -s * z1))
        pierced(m, f, low, high, FOOT, eave, holes)
        plinth(m, f, low, high)
        eaves(m, f, low + 0.6, high - 0.6, eave)
        for i in range(5):
            u = -s * (z1 - long * i / 4)
            buttress(m, f, min(max(u, low + 0.75), high - 0.75), 0.7, 8.6, 1.5, steps=2)
    for f in (front, back):
        plinth(m, f, -w, w)
        for s in (-1, 1):
            buttress(m, f, s * (w - 0.75), 0.7, 8.6, 1.2, steps=2)
    # the chancel
    cw, c0, ceave, cridge = 7.2, -28.6, 10.0, 20.4
    hall(m, -cw, cw, c0, z0 + 1.0, ceave, cridge, "z", (1, 1, 1, 0), "tile")
    for s, out in ((-1, "-x"), (1, "+x")):
        f = Face(s * cw, (c0 + z0) / 2, out)
        h = (z0 - c0) / 2
        pierced(m, f, -h, h, FOOT, ceave, [Hole(u, 3.2, 5.7, 1.15, lights=2) for u in (-3.9, 3.9)])
        plinth(m, f, -h, h)
        eaves(m, f, -h + 0.5, h - 0.5, ceave)
        for u in (0.0, s * (h - 0.75)):
            buttress(m, f, u, 0.7, 8.2, 1.4, steps=2)
    f = Face(0.0, c0, "-z")
    gable(m, f, cw, ceave, cridge, [(None, [Hole(0.0, 4.2, 8.6, 2.5, lights=3)])])
    plinth(m, f, -cw, cw)
    course(m, f, -cw, cw, 3.5)
    for s in (-1, 1):
        buttress(m, f, s * (cw - 0.75), 0.7, 8.2, 1.3, steps=2)
    cross(m, f, cridge + 0.6, cridge + 2.8, -0.4)
    # the tower
    h, z, top = 6.2, 22.4, 34.0
    pair = lambda: [Hole(u, 26.9, 29.7, 1.0, "louvre", splay=0.3) for u in (-2.25, 2.25)]
    slit = lambda y, lamp=DARK: [Hole(0.0, y, y + 1.9, 0.45, splay=0.4, hood=False, lamp=lamp)]
    for sx in (-1, 1):
        for sz in (-1, 1):
            quoins(m, sx * h, z + sz * h, sx, sz, 20.0 if sz > 0 else 11.0, top - 0.6)
    faces = square_tower(m, 0.0, z, h, [
        (13.0, {"+z": [Hole(0.0, 0.5, 4.0, 1.6, "door", splay=1.0)]}, False),
        (25.6, {"+z": [Hole(0.0, 15.6, 18.6, 1.4, lights=2, lamp=DARK)], "+x": slit(18.6, 97), "-x": slit(18.6)}, False),
        (top, {k: pair() for k in ("+x", "-x", "+z", "-z")}, True)], top, reach=1.35, feet=("+x", "-x", "+z"), high=21.0)
    portal(m, faces["+z"], 0.0, 1.6, 4.0, 1.2, 2)
    door_steps(m, faces["+z"], 0.0, 2.4)
    for side, f in faces.items():
        if side == "+z":
            plinth(m, f, -h, -2.9)
            plinth(m, f, 2.9, h)
        elif side != "-z":
            plinth(m, f, -h, h)
        eaves(m, f, -h - 0.4, h + 0.4, top, under=0.0)
    over = h + 0.75
    square = lambda q, y: [(-q, y, z - q), (q, y, z - q), (q, y, z + q), (-q, y, z + q)]
    m.solid("slate", [square(over, top - 0.1), square(over, top + 0.25), square(h * 0.8, top + 2.6), square(0.08, 46.4)])
    finial(m, 0.0, z, 46.3, 48.83)
    # the stair to the bells, in an eight-sided turret at the tower's corner
    x, zt = -h - 0.7, z - h + 1.6
    for y0, y1, r in ((FOOT, 1.9, 2.1), (1.5, 24.4, 1.8)):
        m.solid("stone", [[(a, y, b) for a, b in polygon(x, zt, r)] for y in (y0, y1)])
    if near(1):
        m.solid("stone", [[(a, y, b) for a, b in polygon(x, zt, 2.05)] for y in (24.0, 24.5)], shade=1.05)
    m.solid("slate", [[(a, 24.4, b) for a, b in polygon(x, zt, 2.2)], [(a, 28.8, b) for a, b in polygon(x, zt, 0.05)]])
    # the porch
    px, pw, peave, pridge = 19.9, 3.1, 5.6, 9.8
    f = Face(px, bays[1], "+x")
    long = px - w + 1.0
    saddle(m, f, long, pw, peave, pridge, "tile")
    gable(m, f, pw, peave, pridge, [(None, [Hole(0.0, 0.3, 3.2, 1.55, "open", splay=0.3)])], deep=0.8, whole=True)
    if near(1):
        for s in (-1, 1):
            f.box(m, min(s * pw, s * (pw - 0.7)), max(s * pw, s * (pw - 0.7)), FOOT, peave, -long, -0.4)
        f.box(m, -pw + 0.3, pw - 0.3, FOOT, 0.3, -long, -0.05, shade=0.85)
    else:
        hall(m, w - 0.5, px, bays[1] - pw, bays[1] + pw, peave, pridge, "x", roof=False)
        prism(m, f, Hole(0.0, 0.3, 3.2, 1.55).outline(), -0.2, 0.05, "door", 0.5)
    for s in (-1, 1):
        plinth(m, Face(px - long / 2, bays[1] + s * pw, "+z" if s > 0 else "-z"), -long / 2, long / 2, 1.2)
        plinth(m, f, min(s * pw, s * 1.95), max(s * pw, s * 1.95), 1.2)
    # the vestry
    f = Face(-px, bays[3], "-x")
    hall(m, -px, -w + 1.0, bays[3] - pw, bays[3] + pw, 5.4, 9.6, "x", (1, 0, 1, 1), "tile")
    gable(m, f, pw, 5.4, 9.6, [(None, [Hole(0.0, 2.6, 4.0, 0.7)])])
    plinth(m, f, -pw, pw, 1.2)
    for s, out in ((1, "+z"), (-1, "-z")):
        g = Face(-(px + w) / 2, bays[3] + s * pw, out)
        long = (px - w) / 2
        pierced(m, g, -long, long, FOOT, 5.4, [Hole(-0.6, 0.5, 2.6, 0.9, "door", hood=False)] if s > 0 else [Hole(0.0, 2.4, 3.6, 0.6, hood=False)])
        plinth(m, g, -long, long, 1.2) if s < 0 else None


def basilica(m, cx, z0, z1, w, aisle, low, lean, eave, ridge, bays, surface, window, clear, reach, spire_m=0.0, half=0.8, fly=False, skip=()):
    """A nave between two lower aisles: the aisles' windows (`window` makes one at u), a buttress
    between each two bays, the clerestory's windows over the aisles' roofs. `lean` is where those
    roofs meet the nave. `skip`: (side, bay) of the aisles that something stands before."""
    long, middle = z1 - z0, (z0 + z1) / 2
    hall(m, cx - w, cx + w, z0, z1, eave, ridge, "z", surface=surface)
    for s, out in ((-1, "-x"), (1, "+x")):
        x = sorted((cx + s * (w - 0.6), cx + s * aisle))
        block(m, x[0], x[1], z0, z1, FOOT, low, (DEEP if s < 0 else 0.0, DEEP if s > 0 else 0.0, DEEP, DEEP))
        end = Face(cx, z1, "+z")
        prism(m, end, [(s * (w - 0.6), low), (s * (aisle - 0.2), low), (s * (w - 0.6), lean - 0.2)], -long + (DEEP if near(1) else 0.1), -DEEP if near(1) else -0.1)
        fall = (lean - low) / (aisle - w)
        slope(m, end, long, (s * (aisle + 0.55), low - 0.55 * fall + 0.45), (s * (w - 0.2), lean + 0.2 * fall + 0.45), surface, ends=0.1)
        f, g = Face(cx + s * aisle, middle, out), Face(cx + s * w, middle, out)
        at = [-s * (long / 2 - long * (i + 0.5) / bays) for i in range(bays)]
        pierced(m, f, -long / 2, long / 2, FOOT, low, [window(u) for i, u in enumerate(at) if (s, i) not in skip])
        pierced(m, g, -long / 2, long / 2, lean - 0.5, eave, [clear(u) for u in at])
        plinth(m, f, -long / 2, long / 2)
        eaves(m, f, -long / 2, long / 2, low)
        eaves(m, g, -long / 2, long / 2, eave)
        course(m, g, -long / 2, long / 2, lean + 1.0)
        for i in range(bays + 1):
            u = -s * (long / 2 - long * i / bays)
            u = min(max(u, -long / 2 + half), long / 2 - half)
            if (s, i) in skip and (s, i - 1) in skip:
                continue
            buttress(m, f, u, half, low + (1.2 if spire_m else -0.8), reach, spire_m)
            if near(1):                                       # the clerestory's own thin piers
                g.box(m, u - 0.45, u + 0.45, lean - 0.3, eave - 1.0, -0.3, 0.45, head=0.6)
            if fly and near(2):
                a, b = (aisle - w + 0.3, low + 2.2), (-0.2, eave - 3.2)
                pts = [(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t) for t in (0.0, 0.33, 0.67, 1.0)]
                sag = (0.0, 0.8, 0.9, 0.0) if near(1) else (0.0,) * 4
                m.solid("stone", [[g.p(v, y + d, o) for v, d in ((u - 0.45, -0.7 - 1.0 + k), (u + 0.45, -0.7 - 1.0 + k), (u + 0.45, 0.45), (u - 0.45, 0.45))]
                    for (o, y), k in zip(pts, sag)])


def church_b(m):
    """A town church: a nave with a clerestory over its aisles, a tower with a spire on one side of
    the front, a choir with a rounded end."""
    cx, w, aisle, z0, z1 = 1.35, 7.8, 15.6, -15.6, 27.4
    low, lean, eave, ridge = 10.4, 16.0, 24.2, 34.2
    basilica(m, cx, z0, z1, w, aisle, low, lean, eave, ridge, 5, "tile",
        lambda u: Hole(u, 3.0, 5.2, 1.45, lights=2), lambda u: Hole(u, 17.6, 19.4, 1.25, lights=2), 1.8, skip=((-1, 0),))
    front, back = Face(cx, z1, "+z"), Face(cx, z0, "-z")
    gable(m, front, w, eave, ridge, [(10.6, [Hole(0.0, 0.5, 4.6, 1.9, "door", splay=1.5)]), (25.4, [Hole(0.0, 12.0, 17.4, 3.3, lights=4, splay=0.6)]),
        (None, [Hole(0.0, 28.3, None, 1.2)])])
    gable(m, back, w, eave, ridge, [(None, [])])
    portal(m, front, 0.0, 1.9, 4.6, DEEP, 3)
    door_steps(m, front, 0.0, 3.2, 2.0)
    course(m, front, -w, w, 11.0)
    course(m, front, -w, w, 25.4)
    for u0, u1 in ((-w, -3.7), (3.7, w)):
        plinth(m, front, u0, u1)
    for s in (-1, 1):
        for f in (front, back):
            if f is front and s < 0:
                continue
            holes = [Hole(s * (w + aisle) / 2, 3.8, 6.8, 1.0)]
            line = sorted([(s * w, lean), (s * aisle, low)])
            pierced(m, f, line[0][0], line[1][0], FOOT, line, holes)
            coping(m, f, line)
            plinth(m, f, line[0][0], line[1][0])
            buttress(m, f, s * (aisle - 0.8), 0.8, low - 0.8, 1.6)
        if s > 0:
            buttress(m, front, w - 0.6, 0.8, 21.5, 1.6)
    if near(0):                                              # the portal's own gable
        f = moved(front, 0.0)
        band(m, f, [(-3.9, 6.6), (0.0, 11.4), (3.9, 6.6)], 0.5, -0.3, 0.7, shade=1.05)
    cross(m, front, ridge + 0.6, ridge + 3.0, -0.4)
    # the choir
    cw, end, ceave, cridge = 6.7, -20.6, 17.0, 26.0
    tall = lambda u: Hole(u, 5.2, 12.0, 1.25, lights=2)
    hall(m, cx - cw, cx + cw, end, z0 + 1.0, ceave, cridge, "z", (1, 1, 0, 0), "tile")
    for s, out in ((-1, "-x"), (1, "+x")):
        f = Face(cx + s * cw, (end + z0) / 2, out)
        h = (z0 - end) / 2
        pierced(m, f, -h, h, FOOT, ceave, [Hole(s * -0.3, 5.2, 12.0, 1.1, lights=2)])
        plinth(m, f, -h, h)
        eaves(m, f, -h, h, ceave)
    apse(m, cx, end, cw, ceave, cridge, "tile", tall, 2.0)
    # the tower
    h, x, z, top = 5.75, -11.75, 23.0, 35.0
    pair = lambda: [Hole(u, 26.0, 30.2, 0.95, "louvre", splay=0.3) for u in (-2.0, 2.0)]
    slit = lambda y, lamp=DARK: [Hole(0.0, y, y + 2.2, 0.45, splay=0.4, hood=False, lamp=lamp)]
    faces = square_tower(m, x, z, h, [
        (12.6, {"+z": [Hole(0.0, 4.2, 7.6, 1.3, lights=2, lamp=DARK)], "-x": [Hole(0.0, 4.2, 7.6, 1.3, lights=2, lamp=DARK)]}, False),
        (24.4, {"+z": slit(17.0, 97), "-x": slit(17.0), "-z": slit(19.0)}, False),
        (top, {k: pair() for k in ("+x", "-x", "+z", "-z")}, True)], top, reach=1.25, feet=("-x", "+z"), high=23.0)
    for side, f in faces.items():
        if side in ("-x", "+z"):
            plinth(m, f, -h, h)
        eaves(m, f, -h - 0.4, h + 0.4, top, under=0.0)
    spire(m, x, z, h, top + 0.1, 52.6, square=h)
    finial(m, x, z, 52.3, 54.9)


def church_tower(m):
    """The great church of a city: a tower at its front with an eight-sided belfry under a spire, a
    nave held by flying buttresses, transepts, a choir with a rounded end."""
    w, aisle, z0, z1 = 8.4, 16.2, -3.0, 26.0
    low, lean, eave, ridge = 12.4, 18.8, 30.0, 42.4
    wide = lambda u: Hole(u, 3.6, 6.9, 1.7, lights=2)
    clear = lambda u: Hole(u, 20.8, 24.4, 1.55, lights=2)
    basilica(m, 0.0, z0, z1, w, aisle, low, lean, eave, ridge, 4, "slate", wide, clear, 2.3, 6.5, fly=True)
    front = Face(0.0, z1, "+z")
    gable(m, front, w, eave, ridge, [(None, [])])
    for s in (-1, 1):
        line = sorted([(s * w, lean), (s * aisle, low)])
        pierced(m, front, line[0][0], line[1][0], FOOT, line, [Hole(s * 12.4, 4.2, 8.0, 1.4, lights=2)])
        coping(m, front, line)
        plinth(m, front, line[0][0], line[1][0])
        buttress(m, front, s * (aisle - 0.8), 0.8, low - 0.4, 2.0)
    # the transepts
    t0, t1, reach = -18.0, -3.0, 22.1
    tw, tz = (t1 - t0) / 2, (t0 + t1) / 2
    hall(m, -reach, reach, t0, t1, eave, ridge, "x")
    for s, out in ((-1, "-x"), (1, "+x")):
        f = Face(s * reach, tz, out)
        gable(m, f, tw, eave, ridge, [(11.6, [Hole(0.0, 0.5, 4.2, 1.5, "door", splay=1.0)]), (32.6, [Hole(0.0, 13.4, 21.4, 3.9, lights=4, splay=0.7)]), (None, [Hole(0.0, 35.2, None, 1.4)])])
        portal(m, f, 0.0, 1.5, 4.2, DEEP, 2)
        door_steps(m, f, 0.0, 2.4, 1.4)
        course(m, f, -tw, tw, 12.0)
        course(m, f, -tw, tw, 32.4)
        for u0, u1 in ((-tw, -2.8), (2.8, tw)):
            plinth(m, f, u0, u1)
        for q in (-1, 1):
            buttress(m, f, q * (tw - 0.9), 0.95, 27.0, 1.6)
            p = f.p(q * (tw - 0.5), 0.0, -0.8)
            spike(m, p[0], p[2], 0.95, eave - 2.0, eave + 8.6)
        cross(m, f, ridge + 0.6, ridge + 3.6, -0.4)
        for z, side in ((t1, "+z"), (t0, "-z")):              # its two long walls, clear of the aisles
            g = Face(s * (aisle + reach) / 2, z, side)
            h = (reach - aisle) / 2
            pierced(m, g, -h, h, FOOT, eave, [Hole(0.0, 17.0, 23.6, 1.2, lights=2)])
            plinth(m, g, -h, h)
            up = Face(s * (w + aisle) / 2, z, side)
            pierced(m, up, -(aisle - w) / 2, (aisle - w) / 2, low, eave, [Hole(0.0, 20.8, 24.6, 1.35, lights=2)])
            eaves(m, Face(s * (w + reach) / 2, z, side), -(reach - w) / 2, (reach - w) / 2 - 0.3, eave)
    # the choir and its aisles
    cw, end = 7.6, -34.4
    basilica(m, 0.0, end + 3.0, t0, cw, 14.4, low, lean, eave, ridge, 2, "slate", wide, clear, 2.0, 6.0, fly=True)
    hall(m, -cw, cw, end, end + 3.4, eave, ridge, "z", (0, 0, 0, 0))
    back = Face(0.0, end + 3.0, "-z")
    for s in (-1, 1):
        line = sorted([(s * cw, lean), (s * 14.4, low)])
        pierced(m, back, line[0][0], line[1][0], FOOT, line, [Hole(s * 11.2, 4.2, 8.0, 1.2, lights=2)])
        coping(m, back, line)
        plinth(m, back, line[0][0], line[1][0])
    apse(m, 0.0, end, cw, eave, ridge, "slate", lambda u: Hole(u, 9.0, 23.4, 1.6, lights=2), 1.6, 6.0)
    # the little spire over the crossing
    r = 1.7
    m.solid("slate", [[(a, y, b) for a, b in polygon(0.0, tz, q)] for q, y in ((r * 1.25, ridge - 3.0), (r, ridge + 3.0), (r, ridge + 7.0))])
    if near(1):
        m.solid("stone", [[(a, y, b) for a, b in polygon(0.0, tz, r + 0.25)] for y in (ridge + 6.6, ridge + 7.1)], shade=1.05)
    spire(m, 0.0, tz, r, ridge + 7.1, ridge + 17.0)
    finial(m, 0.0, tz, ridge + 16.8, ridge + 18.8)
    # the tower
    h, z, top = 8.2, 33.6, 60.0
    faces = square_tower(m, 0.0, z, h, [
        (15.4, {"+z": [Hole(0.0, 0.5, 6.0, 2.4, "door", splay=2.4)], "+x": [Hole(0.0, 5.0, 9.6, 1.6, lights=2, lamp=DARK)], "-x": [Hole(0.0, 5.0, 9.6, 1.6, lights=2, lamp=DARK)]}, False),
        (31.6, {"+z": [Hole(0.0, 23.4, None, 5.0, splay=0.7)], "+x": [Hole(0.0, 19.0, 25.0, 1.6, lights=2, lamp=DARK)], "-x": [Hole(0.0, 19.0, 25.0, 1.6, lights=2, lamp=DARK)]}, False),
        (44.0, {k: [Hole(u, 34.4, 39.6, 0.85, splay=0.4, lamp=DARK) for u in us] for k, us in (("+z", (-3.5, 0.0, 3.5)), ("+x", (-2.4, 2.4)), ("-x", (-2.4, 2.4)))}, False),
        (top, {k: [Hole(u, 46.6, 54.4, 1.45, "louvre", splay=0.45) for u in (-2.9, 2.9)] for k in ("+x", "-x", "+z", "-z")}, True)],
        top, deep=1.6, reach=2.0, feet=("+x", "-x", "+z"), half=1.3, steps=4, high=50.0)
    f = faces["+z"]
    portal(m, f, 0.0, 2.4, 6.0, 1.6, 4)
    door_steps(m, f, 0.0, 4.4, 1.2)
    if near(1):
        band(m, f, [(-5.6, 7.6), (0.0, 15.2), (5.6, 7.6)], 0.6, -0.3, 0.9, shade=1.05)
    for side, f in faces.items():
        if side == "+z":
            plinth(m, f, -h, -5.0)
            plinth(m, f, 5.0, h)
        elif side != "-z":
            plinth(m, f, -h, h)
        eaves(m, f, -h - 0.5, h + 0.5, top, 0.6, 0.0)
        if near(1):                                          # the parapet
            f.box(m, -h - 0.6, h + 0.6, top, top + 1.5, -0.1, 0.6)
            f.box(m, -h - 0.75, h + 0.75, top + 1.4, top + 1.75, -0.25, 0.75, head=0.12, shade=1.06)
    for sx in (-1, 1):
        for sz in (-1, 1):
            spike(m, sx * (h - 0.9), z + sz * (h - 0.9), 1.35, top - 0.5, top + 15.0)
    r, head = 5.4, 71.6
    if not near(1):
        m.solid("stone", [[(a, y, b) for a, b in polygon(0.0, z, r)] for y in (top - 0.5, head)])
    side = r * math.tan(math.pi / 8)
    for i in range(8):
        a = i * math.tau / 8
        out = (math.cos(a), 0.0, math.sin(a))
        g = Face(r * out[0], z + r * out[2], out)
        pierced(m, g, -side, side, top - 0.4, head, [Hole(0.0, 62.8, 67.4, 1.05, "louvre", splay=0.3)], 0.9, whole=True)
        eaves(m, g, -side - 0.15, side + 0.15, head, 0.4, 0.0)
        a += math.pi / 8
        if near(1):
            far = r / math.cos(math.pi / 8)
            g = Face(far * math.cos(a), z + far * math.sin(a), (math.cos(a), 0.0, math.sin(a)))
            g.box(m, -0.4, 0.4, top - 0.4, head - 0.8, -0.4, 0.45, head=0.5)
    spire(m, 0.0, z, r, head + 0.1, 89.9)
    finial(m, 0.0, z, 89.6, 92.57)


KIT = os.path.join(bp.OUT, "church_kit")


def save(name, picture):
    os.makedirs(KIT, exist_ok=True)
    Image.fromarray(np.clip(picture, 0, 255).astype(np.uint8)).save(os.path.join(KIT, name), quality=90)


def ashlar():
    """A wall of ten courses: the stones of the town walls' ashlar (assets/3D/buildings/town_wall/), each
    drawn by lot, some turned over, no two of one tone, so that a wall has eighty stones before it
    repeats. It tiles."""
    n, courses = 2048, 10
    rng = np.random.default_rng(5)
    source = [Image.open(os.path.join(bp.OUT, "town_wall", name)).convert("RGB") for name in ("ashlar.jpg", "ashlar_nrm.jpg")]
    size = source[0].size[0]
    # where the source's courses begin and, in each, where its stones do, in parts of the picture
    rows = (0.0, 0.2035, 0.4045, 0.6115, 0.8085, 1.0)
    joints = ((0.1385, 0.473, 0.777), (0.040, 0.280, 0.665, 0.842), (0.018, 0.376, 0.574), (0.310, 0.750, 0.950), (0.004, 0.182, 0.516, 0.644))
    stones = [(row, a, b) for row, at in enumerate(joints) for a, b in zip(at, at[1:] + (at[0] + 1.0,)) if b - a > 0.15]
    wide = [np.concatenate((np.asarray(p), np.asarray(p)), axis=1) for p in source]     # so that a stone may run over the edge
    out = [np.zeros((n, n, 3)), np.zeros((n, n, 3))]
    edges = np.round(np.linspace(0, n, courses + 1)).astype(int)
    last = None
    for course in range(courses):
        y0, y1 = edges[course], edges[course + 1]
        picked, length = [], 0.0
        while length < 0.93:
            stone = stones[rng.integers(len(stones))]
            if stone == last:
                continue
            last = stone
            width = (stone[2] - stone[1]) * rng.uniform(0.9, 1.12) * 0.5
            picked.append((stone, width))
            length += width
        shift = int(rng.integers(n))
        at = np.round(np.cumsum([0.0] + [w for _, w in picked]) / length * n).astype(int)
        for (stone, _), x0, x1 in zip(picked, at, at[1:]):
            row, a, b = stone
            turned = rng.random() < 0.5
            tone = rng.uniform(0.9, 1.09) * np.array([rng.uniform(0.985, 1.015), 1.0, rng.uniform(0.97, 1.03)])
            for k, picture in enumerate(wide):
                cut = Image.fromarray(picture[round(rows[row] * size):round(rows[row + 1] * size), round(a * size):round(b * size)]).resize((x1 - x0, y1 - y0), Image.LANCZOS)
                piece = np.asarray(cut).astype(float)
                if turned:
                    piece = piece[:, ::-1]
                    if k:                                    # a normal map turned over leans the other way
                        piece = np.concatenate((255.0 - piece[..., :1], piece[..., 1:]), axis=2)
                out[k][y0:y1, (np.arange(x0, x1) + shift) % n] = piece if k else piece * tone
    grey = out[0].mean(2, keepdims=True)
    save("church_ashlar.jpg", grey + (out[0] - grey) * 0.7)
    save("church_ashlar_nrm.jpg", out[1])


def rubble():
    """The town walls' rubble without its rust, whose spots would be counted from afar."""
    stone = np.asarray(Image.open(os.path.join(bp.OUT, "town_wall", "rubble.jpg")).convert("RGB")).astype(float)
    grey = stone.mean(2, keepdims=True)
    rust = np.clip((stone[..., :1] - stone[..., 2:] - 40.0) / 60.0, 0.0, 1.0)
    save("church_rubble.jpg", (grey + (stone - grey) * (0.75 - 0.5 * rust)) * (1.0 - 0.1 * np.clip((grey - 150.0) / 60.0, 0.0, 1.0)))


def glass():
    """Coloured glass in its leads, one light wide: a medallion in the middle and a quarter of one in
    each corner, small lozenges between them. It tiles."""
    n = 512
    rng = np.random.default_rng(11)
    y, x = np.mgrid[0:n, 0:n] / n
    ruby, blue, sky, gold, green, white = np.array([(158, 20, 26), (22, 44, 150), (62, 104, 190), (214, 152, 40), (30, 112, 62), (196, 196, 172)], float)
    color, lead = np.zeros((n, n, 3)), np.full((n, n), 9.0)          # lead: how far to the nearest lead, in parts of the picture
    cells = 8
    a, b = (x + y) * cells, (x - y) * cells
    ia, ib = np.floor(a).astype(int) % cells, np.floor(b).astype(int) % cells
    color[:] = np.array([ruby, blue, green, ruby, white, blue, gold, ruby])[rng.integers(0, 8, (cells, cells))[ia, ib]]
    tone = rng.uniform(0.7, 1.15, (cells, cells))[ia, ib]
    lead = np.minimum(lead, np.minimum(np.minimum(a % 1, 1 - a % 1), np.minimum(b % 1, 1 - b % 1)) / cells / math.sqrt(2))
    for cx, cy, middle, ground, rim in ((0.5, 0.5, gold, (blue, sky), ruby), (0.0, 0.0, white, (ruby, gold), blue)):
        dx, dy = (x - cx + 0.5) % 1 - 0.5, (y - cy + 0.5) % 1 - 0.5
        r, turn = np.hypot(dx, dy), (np.arctan2(dy, dx) / math.tau) % 1.0
        for r0, r1, count, colors in ((0.29, 0.335, 24, (white, white)), (0.225, 0.29, 16, (rim, rim)), (0.085, 0.225, 8, ground), (0.0, 0.085, 1, (middle, middle))):
            own = (r >= r0) & (r < r1)
            k = np.floor(turn * count).astype(int) % count
            color[own] = np.array(colors)[k % 2][own]
            tone[own] = rng.uniform(0.75, 1.15, count)[k][own]
            edge = np.minimum(r - r0 if r0 else 9.0, r1 - r)
            if count > 1:
                edge = np.minimum(edge, np.minimum(turn * count % 1, 1 - turn * count % 1) / count * math.tau * r)
            lead[own] = edge[own]
    panes = color * tone[..., None]
    line = np.clip((lead - 0.004) / 0.004, 0, 1)[..., None]
    save("church_glass.jpg", panes * line + 14 * (1 - line))


CHURCHES = {"chapel": chapel, "church": church, "church_b": church_b, "church_tower": church_tower}


def built(build):
    """`build` as hand_house.levels wants it: the church at one level, its three surfaces."""
    def at(_level):
        m = bp.Mason()
        m.body = "stone"
        for surface in ("tile", "rubble"):
            m.out[surface] = {"p": [], "n": [], "uv": [], "c": []}
        build(m)
        m.out["slate"]["c"] = [[c[0] * SLATE[0], c[1] * SLATE[1], c[2] * SLATE[2], 1.0] for c in m.out["slate"]["c"]]
        roofs = [hh.lay(m.out[kind], bp.TILE_M[kind], *hh.MERCHANTS["boards" if kind == "door" else kind]) for kind in ("slate", "tile", "door") if m.out[kind]["p"]]
        walls = {"wall": m.out["stone"]} if m.body == "stone" else {"wall": m.out[m.body], "dressed": m.out["stone"]}
        return {"roof": hh.join(*roofs), **walls, "window": m.out["glass"]}
    return at


def fitted(levels, row):
    """The church stretched, by a hundredth at most, to the width, depth and height of its row."""
    points = np.array(sum((o["p"] for o in levels[0].values()), []))
    low, high = points.min(0), points.max(0)
    fit = np.array([float(row[k]) for k in ("width_m", "height_m", "depth_m")]) / (high[0] - low[0], high[1], high[2] - low[2])
    print("fitted by", fit.round(4), "from", low.round(2), high.round(2))
    assert abs(fit - 1.0).max() < 0.01
    for level in levels:
        for o in level.values():
            o["p"] = (np.array(o["p"]) * fit).tolist()
    return levels


def main():
    args = sys.argv[1:]
    out = args.pop(args.index("--out") + 1) if "--out" in args else None
    with open(bp.ROWS, encoding="utf-8") as f:
        rows = {row["type"]: row for row in csv.DictReader(f)}
    if not out:
        ashlar()
        rubble()
        glass()
    for name in [a for a in args if a != "--out"] or CHURCHES:
        hh.write(name, "tools/map3d/churches", fitted(hh.levels(built(CHURCHES[name])), rows[name]), out and os.path.join(out, name + ".glb"))


if __name__ == "__main__":
    main()
