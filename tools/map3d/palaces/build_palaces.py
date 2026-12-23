#!/usr/bin/env python3
"""Builds the three palaces of the 3D map as clean masonry.

  python3 tools/map3d/palaces/build_palaces.py [palace palace_b palace_c]

Each palace is a list of halls, towers, turrets and gates at the end of this file, in metres:
x to the right, y up, z towards its front, the floor of the house at 0. It is written to
assets/3D/buildings/<type>/<type>.glb and its triangle count to houses.json; its materials are the
scene's (scenes/models/buildings/<type>.tscn). The plan is fitted to the width, depth and height of
its row in data/screens/map3d/map3d_houses.csv, which the bake kept the ground free by. The glass's
and the door's pictures are drawn here too (assets/3D/buildings/palace_kit/). Needs numpy and Pillow.

Every piece is a CLOSED solid, a row of rings of the same number of points with a cap on either
end (`Mason.solid`), and the pieces stand in one another. So no edge is open, however they meet
(tests/map3d/test_map3d_houses_meshes.gd). UV is in metres over TILE_M, u level along the face and
v down it: every course runs level and the stone is as large as the town walls'.
"""
import csv
import json
import math
import os
import struct
import sys

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
OUT = os.path.join(ROOT, "assets", "3D", "buildings")
ROWS = os.path.join(ROOT, "data", "screens", "map3d", "map3d_houses.csv")
SURFACES = ("slate", "stone", "glass", "door")
TILE_M = {"slate": 8.0, "stone": 4.6, "glass": 2.4, "door": 4.0}
FOOT = -29.0     # the footing's bottom, under the steepest plot
PLINTH = 5.0     # the top of the battered foot every wall stands on
FLOOR = 0.4      # the paving of the courts


class Mason:
    """The surfaces as they are laid, triangle by triangle."""

    def __init__(self):
        self.out = {s: {"p": [], "n": [], "uv": [], "c": []} for s in SURFACES}

    def solid(self, surface, rings, smooth=False, shade=1.0):
        """A closed solid through `rings`; `smooth` rounds it across the points of a ring."""
        rings = np.asarray(rings, float)
        count, n = rings.shape[0], rings.shape[1]
        faces = []
        for k in range(count - 1):
            a, b = rings[k], rings[k + 1]
            band = [(a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]) for i in range(n)]
            faces += [(q, ("band", k, i)) for i, q in enumerate(band)]
        faces.append((tuple(rings[0][::-1]), ("cap", 0, 0)))
        faces.append((tuple(rings[-1]), ("cap", 1, 0)))
        middle = rings.reshape(-1, 3).mean(0)
        volume = 0.0
        for q, _ in faces:
            for j in range(1, len(q) - 1):
                volume += np.dot(q[0] - middle, np.cross(q[j] - middle, q[j + 1] - middle))
        if volume < 0.0:
            faces = [(q[::-1], (kind, k, i)) for q, (kind, k, i) in faces]
        normals = {}
        for q, key in faces:
            normals[key] = newell(q)
        for q, (kind, k, i) in faces:
            normal = normals[(kind, k, i)]
            if normal is None:
                continue
            q = [np.asarray(p) for p in q]
            if smooth and kind == "band":
                before = normals[(kind, k, (i - 1) % n)]
                after = normals[(kind, k, (i + 1) % n)]
                start, end = rounded(normal, before), rounded(normal, after)
                flipped = volume < 0.0
                at = [start, end, end, start]
                reach = 0.5 * (np.linalg.norm(rings[k][i] - rings[k][(i + 1) % n])
                    + np.linalg.norm(rings[k + 1][i] - rings[k + 1][(i + 1) % n]))
                slant = np.linalg.norm(0.5 * (rings[k][i] + rings[k][(i + 1) % n] - rings[k + 1][i] - rings[k + 1][(i + 1) % n]))
                low = rings[k][:, 1].mean() < rings[k + 1][:, 1].mean()
                foot = -min(rings[k][:, 1].mean(), rings[k + 1][:, 1].mean())
                v0, v1 = (foot, foot - slant) if low else (foot - slant, foot)
                uv = [(i * reach, v0), ((i + 1) * reach, v0), ((i + 1) * reach, v1), (i * reach, v1)]
                if flipped:
                    at, uv = at[::-1], uv[::-1]
            else:
                at = [normal] * len(q)
                uv = laid(q, normal)
            for j in range(1, len(q) - 1):
                self.__triangle(surface, [q[0], q[j], q[j + 1]], [at[0], at[j], at[j + 1]], [uv[0], uv[j], uv[j + 1]], shade)

    def __triangle(self, surface, p, n, uv, shade):
        if min(np.linalg.norm(p[0] - p[1]), np.linalg.norm(p[1] - p[2]), np.linalg.norm(p[2] - p[0])) < 2e-3:
            return
        o = self.out[surface]
        o["p"] += [list(x) for x in p]
        o["n"] += [list(x) for x in n]
        o["uv"] += [[x[0] / TILE_M[surface], x[1] / TILE_M[surface]] for x in uv]
        o["c"] += [[shade, shade, shade, 1.0]] * 3


def newell(q):
    q = np.asarray(q)
    n = np.zeros(3)
    for i in range(1, len(q) - 1):
        n += np.cross(q[i] - q[0], q[i + 1] - q[0])
    size = np.linalg.norm(n)
    return None if size < 1e-9 else n / size


def rounded(a, b):
    if b is None:
        return a
    n = a + b
    return n / np.linalg.norm(n)


def laid(q, normal):
    """Metres along a flat face and down it."""
    if abs(normal[1]) > 0.98:
        return [(p[0], p[2]) for p in q]
    along = np.cross([0.0, 1.0, 0.0], normal)
    along /= np.linalg.norm(along)
    down = np.cross(along, normal)
    if down[1] > 0.0:
        down = -down
    return [(float(np.dot(p, along)), float(np.dot(p, down))) for p in q]


class Face:
    """A wall's face: u along it from its middle, y up, o out of it."""

    def __init__(self, x, z, out):
        self.at = np.array([x, 0.0, z], float)
        self.out = {"+x": (1, 0, 0), "-x": (-1, 0, 0), "+z": (0, 0, 1), "-z": (0, 0, -1)}[out] if isinstance(out, str) else out
        self.out = np.array(self.out, float)
        self.side = np.cross([0.0, 1.0, 0.0], self.out)

    def p(self, u, y, o):
        return self.at + self.side * u + self.out * o + np.array([0.0, y, 0.0])

    def box(self, m, u0, u1, y0, y1, o0, o1, surface="stone", shade=1.0, head=0.0):
        """A block; `head`: how far its top falls towards the front, to shed the rain."""
        ring = lambda u: [self.p(u, y0, o0), self.p(u, y0, o1), self.p(u, y1 - head, o1), self.p(u, y1, o0)]
        m.solid(surface, [ring(u0), ring(u1)], shade=shade)


def pyramid(m, x, z, half, y0, y1, surface="stone", shade=1.0):
    ring = [(x - half, y0, z - half), (x + half, y0, z - half), (x + half, y0, z + half), (x - half, y0, z + half)]
    m.solid(surface, [ring, [(x, y1, z)] * 4], shade=shade)


def lathe(m, x, z, profile, sides, surface="stone", smooth=True, shade=1.0):
    rings = [[(x + r * math.cos(i * math.tau / sides), y, z - r * math.sin(i * math.tau / sides)) for i in range(sides)]
        for r, y in profile]
    m.solid(surface, rings, smooth=smooth, shade=shade)


def pointed(w, steps):
    """A pointed arch over a span of w, from its left foot over its point to its right: (u, y)."""
    r = 0.86 * w
    c = r - 0.5 * w                      # each arc's centre lies past the middle
    top = math.acos(c / r)
    right = [(r * math.cos(top * i / steps) - c, r * math.sin(top * i / steps)) for i in range(steps + 1)]
    return [(-u, y) for u, y in right[:-1]] + right[::-1]


def sweep(m, face, path, inner, deep, u, y, shade=1.0, back=-0.3):
    """A moulding along `path` (u, y): from the path outward by `inner`, standing out by `deep`, its
    inner edge cut back."""
    pts = np.array(path, float)
    rings = []
    for i, p in enumerate(pts):
        before = pts[i] - pts[i - 1] if i > 0 else pts[1] - pts[0]
        after = pts[i + 1] - pts[i] if i < len(pts) - 1 else before
        before, after = before / np.linalg.norm(before), after / np.linalg.norm(after)
        mid = (before + after) / np.linalg.norm(before + after)
        out = np.array([-mid[1], mid[0]]) * inner / max(float(np.dot(mid, before)), 0.4)
        far = p + out
        rings.append([face.p(u + p[0], y + p[1], back), face.p(u + p[0], y + p[1], deep * 0.45),
            face.p(u + p[0] + out[0] * 0.45, y + p[1] + out[1] * 0.45, deep), face.p(u + far[0], y + far[1], deep), face.p(u + far[0], y + far[1], back)])
    m.solid("stone", rings, shade=shade)


def window(m, face, u, sill, w, tall, lights=2, transoms=1, steps=5, hood=True):
    """A pointed window `w` wide, `tall` from its sill to where its arch springs."""
    arch = pointed(w, steps)
    outline = [(-w / 2, 0.0)] + [(a, b + tall) for a, b in arch] + [(w / 2, 0.0)]
    ring = 0.1 * w + 0.28
    deep = 0.34 + 0.05 * w
    m.solid("glass", [[face.p(u + a, sill + b, -0.2) for a, b in outline], [face.p(u + a, sill + b, 0.06) for a, b in outline]])
    sweep(m, face, outline, ring, deep, u, sill, 1.04)
    if hood:
        arched = [(a * (1 + 2.6 * ring / w), b * (1 + 2.6 * ring / w) + tall) for a, b in arch]
        sweep(m, face, arched, 0.28, deep + 0.22, u, sill, 0.94)
    face.box(m, u - w / 2 - ring * 1.5, u + w / 2 + ring * 1.5, sill - 0.75, sill, -0.3, deep + 0.35, head=0.35, shade=1.04)
    bar = 0.07 + 0.026 * w
    each = w / lights
    for i in range(1, lights):
        at = -w / 2 + each * i
        face.box(m, u + at - bar, u + at + bar, sill - 0.1, sill + tall + each * 0.3, -0.1, deep * 0.62)
    for i in range(1, transoms + 1):
        y = sill + tall * i / (transoms + 1)
        face.box(m, u - w / 2, u + w / 2, y - bar, y + bar, -0.1, deep * 0.55)
    if w < 2.2:
        return
    for i in range(lights):               # each light's own small arch
        at = -w / 2 + each * (i + 0.5)
        sweep(m, face, pointed(each - bar, 3), bar * 1.7, deep * 0.6, u + at, sill + tall, back=-0.1)
    rose = 0.2 * w if lights > 2 else 0.15 * w  # the rose over them
    top = arch[steps][1]
    middle = sill + tall + top - rose * 2.0 - bar
    loop = [[], [], [], []]
    for i in range(12):
        a = i * math.tau / 12
        for k, (r, o) in enumerate(((rose - bar * 1.7, -0.1), (rose - bar * 1.7, deep * 0.6), (rose, deep * 0.6), (rose, -0.1))):
            loop[k].append(face.p(u + r * math.cos(a), middle + r * math.sin(a), o))
    torus(m, loop)
    for i in range(3):
        a = math.pi / 2 + i * math.pi / 3
        d = np.array([math.cos(a), math.sin(a)]) * (rose - bar)
        q = np.array([-math.sin(a), math.cos(a)]) * bar * 0.75
        ends = []
        for s in (-1.0, 1.0):
            ends.append([face.p(u + s * d[0] + t * q[0], middle + s * d[1] + t * q[1], o) for t, o in ((-1, -0.1), (-1, deep * 0.5), (1, deep * 0.5), (1, -0.1))])
        m.solid("stone", ends)


def torus(m, loop):
    """A closed ring of four edges, `loop[k][i]`; in halves, so that each is a solid with ends."""
    n = len(loop[0])
    half = n // 2
    for start in (0, half):
        m.solid("stone", [[loop[k][(start + i) % n] for k in range(4)] for i in range(half + 1)])


def square_window(m, face, u, sill, w, tall):
    """A window under a straight head, with a cross of stone."""
    m.solid("glass", [[face.p(u + a, sill + b, o) for a, b in ((-w / 2, 0), (-w / 2, tall), (w / 2, tall), (w / 2, 0))] for o in (-0.2, 0.06)])
    sweep(m, face, [(-w / 2, 0.0), (-w / 2, tall), (w / 2, tall), (w / 2, 0.0)], 0.5, 0.5, u, sill, 1.04)
    sweep(m, face, [(-w / 2 - 0.75, tall - 1.0), (-w / 2 - 0.75, tall + 0.75), (w / 2 + 0.75, tall + 0.75), (w / 2 + 0.75, tall - 1.0)], 0.3, 0.75, u, sill, 0.94)
    face.box(m, u - w / 2 - 0.8, u + w / 2 + 0.8, sill - 0.7, sill, -0.3, 0.8, head=0.3, shade=1.04)
    face.box(m, u - 0.16, u + 0.16, sill, sill + tall, -0.1, 0.32)
    face.box(m, u - w / 2, u + w / 2, sill + tall * 0.6 - 0.15, sill + tall * 0.6 + 0.15, -0.1, 0.3)


def door(m, face, u, sill, w, tall):
    """A gate's leaves under orders of mouldings, each standing out over the last."""
    outline = [(-w / 2, 0.0)] + [(a, b + tall) for a, b in pointed(w, 7)] + [(w / 2, 0.0)]
    m.solid("door", [[face.p(u + a, sill + b, o) for a, b in outline] for o in (-0.2, 0.08)])
    face.box(m, u - 0.12, u + 0.12, sill, sill + tall + 0.6 * w, -0.1, 0.2, "door")
    grown = outline
    for k in range(3):
        sweep(m, face, grown, 0.62, 0.5 + 0.35 * k, u, sill, 1.05 - 0.06 * k)
        s = 1.0 + 2 * 0.6 * (k + 1) / w
        grown = [(-w / 2 * s, 0.0)] + [(a * s, b * s + tall) for a, b in pointed(w, 7)] + [(w / 2 * s, 0.0)]


def crest(m, face, u, y, w):
    """A shield in its frame over a gate."""
    face.box(m, u - w / 2 - 0.6, u + w / 2 + 0.6, y - 0.7, y, -0.2, 0.9, head=0.3)
    face.box(m, u - w / 2, u + w / 2, y, y + w * 1.15, -0.2, 0.25, shade=0.86)
    for s in (-1, 1):
        face.box(m, u + s * w / 2 - 0.35, u + s * w / 2 + 0.35, y, y + w * 1.2, -0.2, 0.75)
    face.box(m, u - w / 2 - 0.6, u + w / 2 + 0.6, y + w * 1.15, y + w * 1.15 + 0.7, -0.2, 1.0, head=0.4)
    shield = [(-0.32, 0.98), (0.32, 0.98), (0.32, 0.55), (0.2, 0.28), (0.0, 0.1), (-0.2, 0.28), (-0.32, 0.55)]
    m.solid("stone", [[face.p(u + a * w, y + b * w, o) for a, b in shield] for o in (0.0, 0.7)], shade=1.08)


def pinnacle(m, x, z, half, y0, y1):
    """A square shaft with a gablet on each side and a spire on it."""
    neck = y0 + (y1 - y0) * 0.42
    m.solid("stone", [[(x + a * half, y, z + b * half) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for y in (y0, neck)])
    for out in ("+x", "-x", "+z", "-z"):
        f = Face(x, z, out)
        g = half * 1.12
        m.solid("stone", [[f.p(-g, neck - g * 0.3, o), f.p(g, neck - g * 0.3, o), f.p(0, neck + g * 1.7, o)] for o in (half * 0.4, half * 1.18)], shade=1.04)
    pyramid(m, x, z, half * 0.86, neck, y1 - half * 0.5)
    lathe(m, x, z, [(0.0, y1 - half * 1.5), (half * 0.42, y1 - half * 0.9), (0.0, y1)], 6, smooth=False)


def buttress(m, face, u, half, top, reach=3.0, spire=8.0):
    """A buttress in three stages, each shedding the rain off a sloped head, and its pinnacle."""
    face.box(m, u - half - 0.45, u + half + 0.45, FOOT, PLINTH, -0.5, reach + 0.7, head=0.6, shade=0.94)
    y = FOOT
    for share, out in ((0.42, reach), (0.72, reach * 0.74), (1.0, reach * 0.5)):
        face.box(m, u - half, u + half, y, top * share, -0.5, out, head=(reach * 0.55))
        face.box(m, u - half - 0.2, u + half + 0.2, top * share - reach * 0.55 - 0.55, top * share - reach * 0.55, -0.4, out + 0.2, shade=1.05)
        y = top * share - reach * 0.55 - 0.4
    if spire > 0.0:
        p = face.p(u, 0, reach * 0.12)
        pinnacle(m, p[0], p[2], half * 0.72, top - reach * 0.9, top + spire)


def plinth(m, face, u0, u1, out=0.7):
    """The battered foot of a wall, down into the ground, with its moulding."""
    face.box(m, u0 - out, u1 + out, FOOT, PLINTH, -0.5, out, head=0.4, shade=0.94)
    face.box(m, u0 - out * 0.5, u1 + out * 0.5, PLINTH - 0.4, PLINTH + 0.5, -0.4, out * 0.55, head=0.25, shade=1.04)


def course(m, face, u0, u1, y, out=0.4, tall=0.6, shade=1.05):
    """A string course: a moulding along a wall."""
    face.box(m, u0 - out, u1 + out, y - tall, y, -0.3, out, head=tall * 0.4, shade=shade)


def cornice(m, face, u0, u1, y, kind):
    """The head of a wall at `y`: small corbels, a table on them, and a parapet: `crenel` or `rail`."""
    out = 0.95
    face.box(m, u0 - out, u1 + out, y - 0.9, y, -0.4, out, shade=1.04)
    n = max(2, round((u1 - u0) / 1.9))
    step = (u1 - u0) / n
    for i in range(n):
        at = u0 + step * (i + 0.5)
        face.box(m, at - 0.36, at + 0.36, y - 2.1, y - 0.85, -0.3, out * 0.82, shade=0.95)
    if kind == "crenel":
        face.box(m, u0 - out, u1 + out, y - 0.1, y + 1.3, 0.15, out)
        n = max(2, round((u1 - u0) / 3.6))
        step = (u1 - u0) / n
        for i in range(n):
            at = u0 + step * (i + 0.5)
            face.box(m, at - step * 0.29, at + step * 0.29, y + 1.2, y + 2.9, 0.15, out)
            face.box(m, at - step * 0.29 - 0.12, at + step * 0.29 + 0.12, y + 2.8, y + 3.15, 0.05, out + 0.12, head=0.15, shade=1.06)
    elif kind == "rail":
        for i in range(n + 1):
            at = u0 + step * i
            face.box(m, at - 0.2, at + 0.2, y - 0.1, y + 1.7, 0.3, 0.75)
        face.box(m, u0 - out, u1 + out, y + 1.6, y + 2.1, 0.1, out, head=0.12, shade=1.06)


def dormer(m, face, u, y, w, tall, back):
    """A gabled window standing on the wall's head, its roof running `back` into the hall's."""
    peak = 1.05 * w
    body = [(-w / 2, 0), (w / 2, 0), (w / 2, tall), (0, tall + peak * 0.95), (-w / 2, tall)]
    m.solid("stone", [[face.p(u + a, y + b, o) for a, b in body] for o in (-back, -0.3)])
    for s in (-1, 1):
        a = np.array([s * (w / 2 + 0.35), tall - 0.35 * 2.0])
        b = np.array([0.0, tall + peak])
        lift = np.array([0.0, 0.34])
        slab = lambda o: [face.p(u + q[0], y + q[1], o) for q in (a, b, b + lift, a + lift)]
        m.solid("slate", [slab(-back - 1.0), slab(-0.45)])
        cope = [a + (0, -0.15), b + (0, -0.15), b + lift * 2.3, a + lift * 2.3]
        m.solid("stone", [[face.p(u + q[0], y + q[1], o) for q in cope] for o in (-0.65, 0.1)], shade=1.06)
    p = face.p(u, 0, -0.27)
    pinnacle(m, p[0], p[2], 0.3, y + tall + peak + 0.3, y + tall + peak + 3.0)
    f = Face(0, 0, tuple(face.out))
    f.at = face.p(0, 0, -0.3)
    window(m, f, u, y + 0.9, w * 0.52, tall * 0.62, 2, 0, 3, hood=False)


def chimney(m, x, z, half, y0, y1):
    f = Face(x, z, "+z")
    f.box(m, -half, half, y0, y1, -half * 0.8, half * 0.8)
    f.box(m, -half - 0.3, half + 0.3, y1 - 2.4, y1 - 1.8, -half * 0.8 - 0.3, half * 0.8 + 0.3, shade=1.05)
    f.box(m, -half - 0.35, half + 0.35, y1 - 0.6, y1, -half * 0.8 - 0.35, half * 0.8 + 0.35, shade=1.05)
    for s in (-0.5, 0.5):
        lathe(m, x + s * half, z, [(half * 0.36, y1 - 0.1), (half * 0.3, y1 + 1.6)], 8, shade=0.8)


class Hall:
    """A long house under one roof: x0..x1 by z0..z1, its ridge along `axis`."""

    def __init__(self, m, x0, x1, z0, z1, eave, ridge, axis, ends="gg"):
        self.m, self.eave, self.ridge, self.axis = m, eave, ridge, axis
        cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
        self.long = (x1 - x0) if axis == "x" else (z1 - z0)
        self.wide = (z1 - z0) if axis == "x" else (x1 - x0)
        w = self.wide / 2
        self.end = [Face(x0, cz, "-x"), Face(x1, cz, "+x")] if axis == "x" else [Face(cx, z0, "-z"), Face(cx, z1, "+z")]
        self.side = [Face(cx, z0, "-z"), Face(cx, z1, "+z")] if axis == "x" else [Face(x0, cz, "-x"), Face(x1, cz, "+x")]
        profile = [(-w, FOOT), (w, FOOT), (w, eave), (0.0, ridge - 0.3), (-w, eave)]
        f = self.end[1]
        m.solid("stone", [[f.p(a, b, o) for a, b in profile] for o in (-self.long, 0.0)])
        rise = (ridge - eave) / w
        for s in (-1, 1):                 # the slates, a slab on each slope
            low, top = (s * (w + 0.1), eave - 0.1 * rise + 0.35), (0.0, ridge + 0.3)
            slab = lambda o: [f.p(a, b, o) for a, b in (low, top, (top[0], top[1] - 0.6), (low[0], low[1] - 0.6))]
            m.solid("slate", [slab(-self.long + 0.3), slab(-0.3)])
        f.box(m, -0.35, 0.35, ridge - 0.1, ridge + 0.75, -self.long + 0.3, -0.3, shade=0.8)
        for k, e in enumerate(self.end):
            if ends[k] == "g":
                self.__gable(e, w, rise)
        for s in self.side:
            plinth(m, s, -self.long / 2, self.long / 2)

    def __gable(self, e, w, rise):
        m = self.m
        plinth(m, e, -w, w)
        for s in (-1, 1):                 # the coping, standing over the slates
            a, b = (s * (w + 0.5), self.eave - 0.5 * rise), (0.0, self.ridge)
            m.solid("stone", [[e.p(p[0], p[1] + h, o) for p, h in ((a, 0.0), (b, 0.0), (b, 1.5), (a, 1.5))] for o in (-1.0, 0.45)], shade=1.05)
            steps = 6
            for i in range(1, steps):     # crockets up the slope
                t = i / steps
                p = e.p(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t + 1.3, -0.27)
                lathe(m, p[0], p[2], [(0.0, p[1]), (0.42, p[1] + 0.45), (0.0, p[1] + 1.3)], 5, smooth=False)
        course(m, e, -w, w, self.eave - 0.5)
        p = e.p(0, 0, -0.3)
        pinnacle(m, p[0], p[2], 0.75, self.ridge + 0.6, self.ridge + 6.5)

    def corners(self, end, top=None, spire=8.0, half=1.5):
        """Buttresses at a gable's two corners."""
        for s in (-1, 1):
            buttress(self.m, self.end[end], s * (self.wide / 2 - half * 0.6), half, top or self.eave + 1.0, 3.0, spire)

    def bays(self, side, u0, u1, count, kind, head="rail", dormers=True, piers=True, spire=8.0):
        """One side from u0 to u1 in `count` bays: `tall`, one great window each, or `two` floors."""
        m, f = self.m, self.side[side]
        step = (u1 - u0) / count
        eave = self.eave
        cornice(m, f, u0, u1, eave, head)
        for i in range(count + 1):
            if piers:
                buttress(m, f, u0 + step * i, 1.15, eave - 0.6, 2.7, spire)
        for i in range(count):
            u = u0 + step * (i + 0.5)
            if kind == "tall":
                w = min(step * 0.46, 6.4)
                window(m, f, u, PLINTH + 3.4, w, eave - PLINTH - 3.4 - 0.75 * w - 4.6, 3 if w > 4.4 else 2, 2)
            else:
                w = min(step * 0.34, 4.6)
                high = eave * 0.53
                square_window(m, f, u, PLINTH + 2.6, w * 0.9, high - PLINTH - 6.6)
                window(m, f, u, high + 1.6, w, eave - high - 1.6 - 0.75 * w - 3.6, 2, 1)
            if dormers:
                dormer(m, f, u, eave + 0.1, min(step * 0.3, 4.0), 4.6, 5.0)
        if kind == "two":
            course(m, f, u0, u1, eave * 0.53)

    def front(self, end, w, sill=9.0, lights=4, upper=True, balcony=False):
        """The great window of a gable, a small one over it."""
        m, f = self.m, self.end[end]
        spring = self.eave - sill - 0.75 * w - 1.5
        window(m, f, 0, sill, w, spring, lights, 2, 7)
        if upper:
            u = min(w * 0.42, 3.6)
            y = self.eave + 2.0
            window(m, f, 0, y, u, (self.ridge - self.eave) * 0.22, 2, 0, 4)
            if balcony:
                f.box(m, -u * 1.5, u * 1.5, y - 1.6, y - 0.8, -0.3, 2.2, shade=1.05)
                f.box(m, -u * 1.5, u * 1.5, y + 0.3, y + 0.7, 1.8, 2.2, shade=1.05)
                for i in range(9):
                    at = -u * 1.5 + 0.2 + (u * 3.0 - 0.4) * i / 8
                    f.box(m, at - 0.14, at + 0.14, y - 0.9, y + 0.4, 1.85, 2.15)
                for s in (-1, 0, 1):
                    f.box(m, s * u * 1.1 - 0.35, s * u * 1.1 + 0.35, y - 3.2, y - 1.5, -0.3, 1.6)


def cone(m, x, z, r, y0, y1, sides):
    """A slated cone, laid in bands so that its slates stay of a size, and its finial."""
    bands = 4
    slant = math.hypot(r, y1 - y0)
    lathe(m, x, z, [(r * (1 - i / bands) + (0.12 if i == bands else 0.0), y0 + (y1 - y0) * i / bands) for i in range(bands + 1)], sides, "slate")
    lathe(m, x, z, [(0.0, y1 - 0.9), (0.4, y1 - 0.5), (0.14, y1 + 0.2), (0.36, y1 + 0.7), (0.0, y1 + 0.02 * slant + 2.2)], 6, smooth=False, shade=0.6)


def drum(m, x, z, r, y0, y1, tip, slits=(), hang=False):
    """A round tower from y0 (`hang`: a turret growing out of a wall there) to its battlements at y1,
    a cone of slate in them up to `tip`."""
    sides = 20
    if hang:
        lathe(m, x, z, [(0.0, y0 - r * 1.5), (r * 0.45, y0 - r * 1.0), (r * 0.75, y0 - r * 0.45), (r, y0)], sides, shade=0.95)
        lathe(m, x, z, [(r + 0.25, y0 - 0.5), (r + 0.25, y0 + 0.1)], sides, shade=1.05)
        foot = y0 - 0.2
    else:
        lathe(m, x, z, [(r + 1.0, FOOT), (r + 1.0, PLINTH - 1.0), (r, PLINTH + 0.6)], sides, shade=0.94)
        foot = FOOT
    lathe(m, x, z, [(r, foot), (r, y1 - 1.0)], sides)
    if not hang:
        for y in (y0 + (y1 - y0) * 0.36, y0 + (y1 - y0) * 0.68):
            lathe(m, x, z, [(r + 0.3, y - 0.5), (r + 0.3, y), (r - 0.1, y + 0.3)], sides, shade=1.05)
    out = r + 0.17 * r + 0.25
    corbels = max(8, round(math.tau * r / 1.7))
    for i in range(corbels):
        a = i * math.tau / corbels
        f = Face(x, z, (math.cos(a), 0.0, math.sin(a)))
        f.box(m, -0.3, 0.3, y1 - 2.2, y1 - 0.9, r - 0.4, out - 0.12, shade=0.95)
    lathe(m, x, z, [(out, y1 - 1.0), (out, y1 + 1.2)], sides, shade=1.02)
    merlons = max(6, round(math.tau * r / 3.4))
    for i in range(merlons):
        a0, a1 = (i + 0.0) * math.tau / merlons, (i + 0.58) * math.tau / merlons
        rings = []
        for k in range(4):
            a = a0 + (a1 - a0) * k / 3
            c, s = math.cos(a), math.sin(a)
            rings.append([(x + q * c, y, z + q * s) for q, y in ((out - 0.6, y1 + 1.1), (out, y1 + 1.1), (out, y1 + 2.7), (out - 0.6, y1 + 2.95))])
        m.solid("stone", rings, shade=1.03)
    cone(m, x, z, out - 0.75, y1 + 1.0, tip, sides)
    for y, a in slits:
        f = Face(x, z, (math.cos(a), 0.0, math.sin(a)))
        f.at = f.p(0, 0, r * 0.985)
        window(m, f, 0, y, min(1.3, r * 0.3), 2.2, 1, 0, 3, hood=False)


def tower(m, x0, x1, z0, z1, top, windows, turret, bare=False):
    """A square tower to its battlements at `top`. windows: (face, y, w, tall, how many side by
    side). turret: (r, from y, top, tip); from y None stands them on the ground."""
    cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    hx, hz = (x1 - x0) / 2, (z1 - z0) / 2
    m.solid("stone", [[(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)] for y in (FOOT, top)])
    faces = {"+x": (Face(x1, cz, "+x"), hz), "-x": (Face(x0, cz, "-x"), hz), "+z": (Face(cx, z1, "+z"), hx), "-z": (Face(cx, z0, "-z"), hx)}
    for f, h in faces.values():
        plinth(m, f, -h, h)
        cornice(m, f, -h, h, top, "crenel")
        for y in (top * 0.45, top * 0.74):
            course(m, f, -h, h, y)
    if not bare:                          # a low roof within the battlements
        ring = lambda q, y: [(cx - hx * q, y, cz - hz * q), (cx + hx * q, y, cz - hz * q), (cx + hx * q, y, cz + hz * q), (cx - hx * q, y, cz + hz * q)]
        m.solid("slate", [ring(0.97, top - 0.2), ring(0.97, top + 0.3), ring(0.05, top + 3.2)])
    for side, y, w, tall, many in windows:
        f, h = faces[side]
        for i in range(many):
            u = (i - (many - 1) / 2) * w * 2.1
            window(m, f, u, y, w, tall, 4 if w > 6 else (3 if w > 4.4 else 2), 2 if tall > 9 else 0, 6 if w > 4 else 4)
    r, low, head, tip = turret
    for sx in (-1, 1):
        for sz in (-1, 1):
            a = math.atan2(sz, sx)
            drum(m, cx + sx * (hx - 0.2 * r), cz + sz * (hz - 0.2 * r), r, low or 0.0, head, tip, [((low or top) + 2.0, a)], hang=low is not None)


def fleche(m, x, z, r, y0, spring, tip, surface):
    """An open lantern of eight posts on a roof's ridge, and its spire."""
    lathe(m, x, z, [(r * 1.25, y0 - 4.0), (r * 1.1, y0 + 1.6), (r * 1.25, y0 + 1.8), (r * 1.25, y0 + 2.4)], 8, smooth=False)
    lathe(m, x, z, [(r * 0.45, y0 + 2.0), (r * 0.45, spring)], 8, smooth=False, shade=0.55)
    for i in range(8):
        a = (i + 0.0) * math.tau / 8
        f = Face(x, z, (math.cos(a), 0.0, math.sin(a)))
        f.box(m, -r * 0.13, r * 0.13, y0 + 2.2, spring, r * 0.82, r * 1.12)
        p = f.p(0, 0, r * 1.12)
        pinnacle(m, p[0], p[2], r * 0.13, spring - 0.6, spring + r * 1.7)
        mid = a + math.tau / 16
        g = Face(x, z, (math.cos(mid), 0.0, math.sin(mid)))
        half = r * 0.44
        m.solid("stone", [[g.p(s, y, o) for s, y in ((-half, spring - 1.0), (half, spring - 1.0), (0.0, spring + r * 1.15))] for o in (r * 0.7, r * 0.98)], shade=1.04)
    lathe(m, x, z, [(r * 1.15, spring - 0.9), (r * 1.15, spring)], 8, smooth=False)
    lathe(m, x, z, [(r * 0.9, spring - 0.2), (r * 0.5, spring + (tip - spring) * 0.4), (0.1, tip - 2.0)], 8, surface, smooth=False)
    lathe(m, x, z, [(0.0, tip - 3.0), (0.42, tip - 2.4), (0.12, tip - 1.7), (0.3, tip - 1.2), (0.0, tip)], 6, smooth=False, shade=0.7)


def court_wall(m, x0, x1, z0, z1, top, windows=0, square=False, faces=("+z",)):
    """A lower range between two houses, battlemented."""
    m.solid("stone", [[(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)] for y in (FOOT, top)])
    h = (x1 - x0) / 2
    for side in ("+z", "-z"):
        f = Face((x0 + x1) / 2, z1 if side == "+z" else z0, side)
        cornice(m, f, -h, h, top, "crenel")
        if side not in faces:
            continue
        plinth(m, f, -h, h)
        for i in range(windows):
            u = (i - (windows - 1) / 2) * (x1 - x0) / windows
            if square:
                course(m, f, -h, h, top * 0.55)
                square_window(m, f, u, PLINTH + 2.2, 3.2, 4.6)
                square_window(m, f, u, top * 0.55 + 2.0, 3.2, 4.6)
            else:
                window(m, f, u, PLINTH + 3.0, min(4.2, (x1 - x0) / windows * 0.5), top * 0.3, 2, 1)


def gate(m, x, z, apart, r, top, tip, deep, w):
    """Two round towers and the gate between them, a shield over its door."""
    half = apart / 2
    m.solid("stone", [[(x - half, y, z - deep), (x + half, y, z - deep), (x + half, y, z + r * 0.55), (x - half, y, z + r * 0.55)] for y in (FOOT, top - 3.0)])
    for out, at, o in (("+z", z + r * 0.55, 1), ("-z", z - deep, 1)):
        f = Face(x, at, out)
        cornice(m, f, -half, half, top - 3.0, "crenel")
        f.box(m, -half + r, half - r, FOOT, 0.45, -0.5, 2.2)
        door(m, f, 0, 0.5, w, w * 0.95)
        crest(m, f, 0, w * 2.35, min(w * 0.72, top - 8.5 - w * 2.35))
    for s in (-1, 1):
        lean = math.pi / 2 - s * 0.5
        drum(m, x + s * half, z, r, 0.0, top, tip, [(9.0, lean), (19.0, lean)])


def paving(m, x0, x1, z0, z1):
    m.solid("stone", [[(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)] for y in (FOOT, FLOOR)], shade=0.8)


# --- the three palaces ---------------------------------------------------------------------------

def palace(m):
    """A courtyard behind a gate, a keep over it and a chapel beside the keep."""
    paving(m, -32, 32, -30, 42)
    west = Hall(m, -50.5, -31, -39.5, 43.5, 31, 47, "z", "ng")
    west.bays(0, -31.5, 41, 5, "two")
    west.bays(1, -41, 5, 3, "two", piers=False)
    west.corners(1)
    west.front(1, 6.0, 9.0, 3)
    north = Hall(m, -50.5, -10, -49, -30, 34, 49, "x", "gn")
    north.bays(0, -20, 12, 2, "two")
    north.corners(0)
    north.front(0, 8.0)
    east = Hall(m, 31, 50.5, -30, 43.5, 31, 47, "z", "ng")
    east.bays(1, -36, 30, 5, "two")
    east.bays(0, -33, 12, 3, "two", piers=False)
    east.corners(1)
    east.front(1, 6.0, 9.0, 3)
    chapel = Hall(m, 8, 50.5, -49, -27, 41, 60, "x", "ng")
    chapel.bays(0, -17, 21, 3, "tall")
    chapel.bays(1, -14, 0, 1, "tall", piers=False, dormers=False)
    chapel.corners(1)
    chapel.front(1, 9.0, 10.0)
    tower(m, -15, 12, -44, -15, 76.0, [("+z", 34, 7.6, 12, 1), ("+z", 60, 3.4, 4.5, 3), ("-z", 28, 6, 10, 1), ("-z", 60, 3.4, 4.5, 3),
        ("+x", 62, 3.4, 4.5, 2), ("-x", 60, 3.4, 4.5, 2)], (3.9, 68.0, 81.0, 94.2))
    door(m, Face(-1.5, -15, "+z"), 0, 0.5, 6.0, 6.0)
    fleche(m, 33, -38, 2.6, 60, 70, 96.4, "slate")
    court_wall(m, -32, 32, 38, 43, 21, 0)
    for x in (-24.5, 24.5):
        window(m, Face(x, 43, "+z"), 0, 8, 2.6, 5.0, 2, 1)
    gate(m, 0, 44, 26, 6.4, 32, 48, 5, 7.0)
    for x, z in ((-40.7, 16), (-40.7, -8), (40.7, 14), (40.7, -10)):
        chimney(m, x, z, 1.5, 43, 54)


def palace_b(m):
    """Three great gables to the front, a tower at the back and two spires of stone."""
    paving(m, -27, 27, -22, 46)
    west = Hall(m, -49.5, -25, -20, 47, 33, 47.5, "z", "ng")
    west.bays(0, -29, 32, 5, "tall", spire=5.0)
    west.bays(1, -32, 25, 4, "tall", piers=False)
    west.corners(1, spire=9)
    west.front(1, 8.0, 8.0, balcony=True)
    east = Hall(m, 25, 49.5, -47, 47, 33, 47.5, "z")
    east.bays(1, -44, 44, 7, "tall", spire=5.0)
    east.bays(0, -20, 44, 4, "tall", piers=False)
    for end in (0, 1):
        east.corners(end, spire=9)
        east.front(end, 8.0, 8.0, balcony=True)
    north = Hall(m, -28, 37, -41, -20, 33, 47.4, "x", "nn")
    north.bays(0, -19.5, -9.5, 1, "tall", piers=False)
    north.bays(0, 18.5, 27.5, 1, "tall", piers=False)
    north.bays(1, -27.5, -16.5, 1, "tall", piers=False)
    north.bays(1, 8.5, 19.5, 1, "tall", piers=False)
    cross = Hall(m, -9, 13, -51, -4, 32, 47, "z")
    for end in (0, 1):
        cross.corners(end, spire=7)
        cross.front(end, 7.6, 8.0, balcony=end == 0)
    tower(m, -49.5, -24, -42, -15, 58.0, [("-x", 34, 3.4, 4.0, 1), ("-x", 47, 3.2, 3.4, 1), ("-z", 8, 7.6, 14, 1), ("-z", 34, 3.4, 4.0, 1), ("-z", 47, 3.2, 3.4, 1),
        ("+z", 49, 3.2, 3.2, 1), ("+x", 49, 3.2, 3.2, 1), ("-x", 9, 6, 13, 1)], (3.7, None, 64.0, 73.0))
    for x0, x1 in ((-24, -9), (13, 26)):
        court_wall(m, x0, x1, -49, -40, 19, 1, faces=("-z",))
    fleche(m, 37.2, -10, 2.7, 47, 58, 83.9, "stone")
    fleche(m, 2, -30.5, 2.4, 47, 56, 77.5, "stone")
    court_wall(m, -26, 26, 41, 46, 19, 0)
    for x in (-20.5, 20.5):
        window(m, Face(x, 46, "+z"), 0, 8, 2.8, 4.0, 2, 1)
    gate(m, 0, 46.6, 23.5, 5.6, 28, 39, 5, 7.0)
    for x, z in ((-49, 4), (-49, 22), (25.5, 3), (26, -30)):
        chimney(m, x + (1.8 if x < 0 else 1.8), z, 1.4, 33, 50)


def palace_c(m):
    """Two towers on the west, a tall range on the east and a slated spire over the crossing."""
    paving(m, -24, 27, -26, 36)
    west = Hall(m, -46.5, -22, -26, 32, 40, 54.5, "z", "nn")
    west.bays(0, -26, 25, 5, "tall")
    west.bays(1, -28, 26, 4, "tall", piers=False)
    east = Hall(m, 25, 48.5, -40, 38, 39, 54.5, "z")
    east.bays(1, -36, 37, 4, "tall")
    east.bays(0, -35, 17, 3, "tall", piers=False)
    for end in (0, 1):
        east.corners(end)
        east.front(end, 9.4, 10.0, upper=False)
        crest(m, east.end[end], 0, 42.0, 4.6)
    north = Hall(m, -22, 36.7, -39.5, -20.5, 38, 54.4, "x", "nn")
    north.bays(0, -16.5, -9.5, 1, "two", piers=False)
    north.bays(0, 11.5, 19.5, 1, "two", piers=False)
    north.bays(1, 5, 17, 1, "tall", piers=False)
    cross = Hall(m, -9, 12, -50.5, -17, 37, 54.4, "z")
    for end in (0, 1):
        cross.corners(end)
        cross.front(end, 7.4, 10.0, 3)
    tower(m, -43, -18, -48.5, -24, 69.5, [("-z", 10, 8.4, 17, 1), ("-z", 41, 3.2, 3.4, 1), ("-z", 53, 3.2, 4, 2), ("-x", 10, 7.0, 17, 1), ("-x", 41, 3.2, 3.4, 1), ("-x", 53, 3.2, 4, 2),
        ("+z", 56, 3.2, 4, 2), ("+x", 56, 3.2, 4, 2)], (3.4, None, 73.5, 80.0))
    tower(m, -47, -25, 26, 47.5, 55.0, [("+z", 10, 7.4, 17, 1), ("+z", 41, 3.0, 3.4, 1), ("-x", 10, 7.4, 17, 1), ("-x", 41, 3.0, 3.4, 1), ("+x", 41, 3.0, 3.4, 1)],
        (3.3, 48.0, 58.5, 66.0), bare=True)
    x, z, h = -36.0, 36.75, 9.6
    ring = lambda q, y: [(x - h * q, y, z - h * q), (x + h * q, y, z - h * q), (x + h * q, y, z + h * q), (x - h * q, y, z + h * q)]
    m.solid("slate", [ring(0.98, 54.8), ring(0.98, 55.4), ring(0.5, 65.4), ring(0.02, 75.4)])
    pinnacle(m, x, z, 0.5, 74.6, 78.4)
    fleche(m, 1.5, -30, 2.7, 54.5, 65, 94.1, "slate")
    court_wall(m, -24, 26, 31, 38, 27, 0)
    f = Face(17, 38, "+z")
    for u in (-5, 5):
        square_window(m, f, u, 8.0, 3.4, 5.6)
        square_window(m, f, u, 17.6, 3.4, 5.0)
    course(m, f, -9, 9, 15.6)
    gate(m, -9, 44, 24.5, 6.1, 33, 47, 9, 7.2)
    for x, z in ((37, -8), (47, -30), (18, -38.5)):
        chimney(m, x, z, 1.6, 38, 61)


PALACES = {"palace": palace, "palace_b": palace_b, "palace_c": palace_c}


def write_glb(path, name, surfaces, parts=None):
    """One mesh, a primitive a surface, in the order they come in. Corners that are the same in
    everything are written once. A surface may bring its corners' tangents (`t`, four numbers
    each); one that brings none leaves them to the engine. `parts`: further meshes, each a node
    of its own beside the first, {node's name: (where it stands, its surfaces)}."""
    blob, views, accessors, materials = b"", [], [], []

    def add(values, kind, target, component, bounds=False):
        nonlocal blob
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": values.nbytes, "target": target})
        entry = {"bufferView": len(views) - 1, "componentType": component, "count": len(values), "type": kind}
        if bounds:
            entry["min"], entry["max"] = values.min(0).tolist(), values.max(0).tolist()
        accessors.append(entry)
        blob += values.tobytes() + b"\0" * (-values.nbytes % 4)
        return len(accessors) - 1

    def mesh(called, surfaces):
        primitives = []
        for surface, o in surfaces.items():
            parts = [("POSITION", "p", 3, "VEC3"), ("NORMAL", "n", 3, "VEC3"), ("TEXCOORD_0", "uv", 2, "VEC2"), ("COLOR_0", "c", 4, "VEC4")]
            if "t" in o:
                parts.append(("TANGENT", "t", 4, "VEC4"))
            rows = np.hstack([np.asarray(o[k], np.float32).reshape(-1, size) for _, k, size, _ in parts])
            rows = np.round(rows, 5) + 0.0
            unique, index = np.unique(rows, axis=0, return_inverse=True)
            attributes, a = {}, 0
            for key, _, size, kind in parts:
                b = a + size
                attributes[key] = add(np.ascontiguousarray(unique[:, a:b]), kind, 34962, 5126, key == "POSITION")
                a = b
            primitives.append({"attributes": attributes, "material": len(materials),
                "indices": add(index.reshape(-1).astype(np.uint32), "SCALAR", 34963, 5125)})
            materials.append({"name": "hh_%s_%s" % (surface, called), "doubleSided": True})
        return {"name": called, "primitives": primitives}

    meshes, nodes = [mesh(name, surfaces)], [{"mesh": 0, "name": name + "_export"}]
    for called, (at, own) in (parts or {}).items():
        nodes.append({"mesh": len(meshes), "name": called, "translation": [float(v) for v in at]})
        meshes.append(mesh(called, own))
    head = {"asset": {"version": "2.0", "generator": "tools/map3d"}, "scene": 0,
        "scenes": [{"nodes": list(range(len(nodes)))}], "nodes": nodes,
        "meshes": meshes, "materials": materials,
        "accessors": accessors, "bufferViews": views, "buffers": [{"byteLength": len(blob)}]}
    text = json.dumps(head, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(blob)))
        f.write(struct.pack("<I4s", len(text), b"JSON") + text)
        f.write(struct.pack("<I4s", len(blob), b"BIN\0") + blob)


def pictures():
    """Leaded lights, and a door's boards with their iron bands and nails; both tile."""
    n = 512
    rng = np.random.default_rng(7)
    y, x = np.mgrid[0:n, 0:n] / n
    a, b = x * 6 + y * 6, x * 6 - y * 6          # small lozenges, six across
    ia, ib = np.floor(a).astype(int) % 6, np.floor(b).astype(int) % 6
    tone = 0.8 + 0.45 * rng.random((6, 6))[ia, ib]
    edge = np.minimum(np.minimum(a % 1.0, 1 - a % 1.0), np.minimum(b % 1.0, 1 - b % 1.0))
    lead = np.clip((edge - 0.045) / 0.03, 0, 1)[..., None]
    glass = np.array([46, 58, 74]) * tone[..., None]
    save("palace_glass.jpg", glass * lead + np.array([24, 25, 28]) * (1 - lead))
    boards = 10
    board = np.floor(x * boards).astype(int)
    grain = np.zeros((n, n))
    for size, gain in ((8, 0.10), (32, 0.08), (128, 0.05)):
        rows = rng.random((max(2, size // 8), size * 2))
        grain += gain * (rows[(y * rows.shape[0]).astype(int), (x * size * 2).astype(int)] - 0.5)
    gap = np.clip(np.minimum((x * boards) % 1.0, 1 - (x * boards) % 1.0) / 0.07, 0.25, 1)
    wood = np.array([104, 74, 48]) * ((0.82 + 0.36 * rng.random(boards)[board] + grain) * gap)[..., None]
    band = (np.abs((y * 2) % 1.0 - 0.5) < 0.05)[..., None]
    nail = (np.hypot((x * boards) % 1.0 - 0.5, (((y * 2) % 1.0) - 0.5) * boards / 2) < 0.16)[..., None]
    wood = np.where(band, np.array([44, 42, 42]), wood)
    save("palace_door.jpg", np.where(nail, np.array([86, 84, 82]), wood))


def save(name, picture):
    folder = os.path.join(OUT, "palace_kit")
    os.makedirs(folder, exist_ok=True)
    Image.fromarray(np.clip(picture, 0, 255).astype(np.uint8)).save(os.path.join(folder, name), quality=92)


def main():
    manifest = os.path.join(OUT, "houses.json")
    with open(manifest) as f:
        houses = json.load(f)
    with open(ROWS, encoding="utf-8") as f:
        rows = {row["type"]: row for row in csv.DictReader(f)}
    pictures()
    for name in sys.argv[1:] or PALACES:
        m = Mason()
        PALACES[name](m)
        points = np.array(sum((o["p"] for o in m.out.values()), []))
        low, high = points.min(0), points.max(0)
        size = np.array([float(rows[name][k]) for k in ("width_m", "height_m", "depth_m")])
        fit = size / np.array([high[0] - low[0], high[1], high[2] - low[2]])
        shift = np.array([(low[0] + high[0]) / 2, 0.0, (low[2] + high[2]) / 2])
        for o in m.out.values():
            o["p"] = ((np.array(o["p"]) - shift) * fit).tolist()
        tris = {s: len(o["p"]) // 3 for s, o in m.out.items()}
        write_glb(os.path.join(OUT, name, name + ".glb"), name, m.out)
        houses[name] = {"footing_m": round(-low[1] * fit[1], 3), "footprint_m": 110.0, "height_m": round(size[1], 3),
            "source": "tools/map3d/palaces", "tris": sum(tris.values())}
        print(name, tris, sum(tris.values()), "fitted by", fit.round(3))
    with open(manifest, "w") as f:
        f.write(json.dumps(houses, indent=1, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
