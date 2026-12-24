"""What the things of the streets share (build_things.py, build_smithy.py, build_fountain.py,
build_garden.py).

Everything is laid on the merchants' atlas (assets/3D/buildings/town_kit/) and drawn with one
material, town_kit/street_merchants.tres, so that hundreds of things on the map share one set of
pictures. That material lifts the atlas (LIFT, its albedo_color, ABOVE 1 on purpose): the atlas has
no cloth and no leaf, and a vertex colour can only darken. A `Yard` keeps one mason for each picture
and dye, and divides the lift out again, so a dye of 1 shows the atlas as the houses do.
"""
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import build_palaces as bp  # noqa: E402
import hand_house as hh  # noqa: E402

# The pictures: the merchants' own, and two of them at another size.
PICTURES = dict(hh.MERCHANTS, cloth=(hh.MERCHANTS["daub"][0], 9.0, None))      # the daub, its grain drawn out until it is a weave
LIFT = 2.6                    # linear; street_merchants.tres says it in sRGB, albedo_color 1.516
ON = "door"                   # the one surface every mason here lays on
ANY = ((None, True), (None, True))        # a picture repeating both ways

CREASE = 0.6                  # the cosine of the sharpest edge a round thing is lit across

OAK, WEATHERED = (1.0, 1.0, 1.0), (1.0, 1.08, 1.2)       # dyes: linear multipliers of the atlas's picture
PALE = (1.35, 1.3, 1.2)       # dressed stone
HEMP = (1.7, 1.35, 0.85)      # sacking, on the cloth
LINEN = (2.1, 1.92, 1.52)      # undyed cloth, on the cloth
MADDER, WOAD, WELD = (1.45, 0.25, 0.15), (0.32, 0.52, 1.0), (1.75, 1.02, 0.24)      # dyed, on the cloth
DARK = (0.12, 0.12, 0.13)     # the inside of a vessel


class Yard:
    """The masons of one thing, by picture and dye."""

    def __init__(self):
        self.masons = {}

    def on(self, picture, dye=OAK, repeat=False):
        """The mason that lays `picture` in `dye`; `repeat`: for faces larger than the picture."""
        return self.masons.setdefault((picture, tuple(dye), repeat), bp.Mason())

    def laid(self):
        """All of it as one surface."""
        out = []
        for (picture, dye, repeat), m in self.masons.items():
            rect, px_m, own = PICTURES[picture]
            o = hh.lay(m.out[ON], bp.TILE_M[ON], rect, px_m, (own or ANY) if repeat else None, grain=picture in ("beam", "plank"))
            out.append(hh.dyed(o, [k / LIFT for k in dye]))
        return hh.join(*out)


def turned(m, at, axis, profile, sides, smooth=True, shade=1.0, flat=1.0, turn=0.0):
    """A round solid along `axis` from the point `at`: `profile` its radius and way along the axis.
    `flat`: how much of its breadth it keeps the other way. `smooth` lights it as one curve along
    its profile too, but over an edge sharper than CREASE."""
    at, axis = np.array(at, float), np.array(axis, float)
    axis /= np.linalg.norm(axis)
    side = np.cross(axis, (0.0, 1.0, 0.0) if abs(axis[1]) < 0.9 else (0.0, 0.0, 1.0))
    side /= np.linalg.norm(side)
    up = np.cross(side, axis)
    ring = lambda r, h: [at + axis * h + side * r * math.cos(turn + math.tau * i / sides) + up * r * flat * math.sin(turn + math.tau * i / sides) for i in range(sides)]
    o = m.out[ON]
    first = len(o["p"])
    m.solid(ON, [ring(r, h) for r, h in profile], smooth=smooth, shade=shade)
    if not smooth:
        return
    out = []                                                               # each stretch of the profile, the way it looks: (outwards, along)
    for (r0, h0), (r1, h1) in zip(profile, profile[1:]):
        long = math.hypot(r1 - r0, h1 - h0)
        out.append(((h1 - h0) / long, (r0 - r1) / long))
    for k in range(first, len(o["p"]), 3):
        p = np.array(o["p"][k:k + 3])
        flat_n = np.cross(p[1] - p[0], p[2] - p[0])
        if abs(np.dot(flat_n, axis)) > 0.999 * np.linalg.norm(flat_n):     # a cap
            continue
        along = (p - at) @ axis
        rings = [min(range(len(profile)), key=lambda i: abs(profile[i][1] - h) + 1e-3 * abs(profile[i][0])) for h in along]
        own = min(rings)
        if own >= len(out):
            continue
        for j in range(3):
            i = rings[j]
            beside = out[own] if i in (0, len(out)) else out[i - 1] if own == i else out[i]
            both = (out[own][0] + beside[0], out[own][1] + beside[1]) if out[own][0] * beside[0] + out[own][1] * beside[1] > CREASE else out[own]
            away = p[j] - at - axis * along[j]
            if np.linalg.norm(away) < 1e-6:
                continue
            u, v = away @ side, away @ up / flat ** 2
            n = (side * u + up * v) / math.hypot(u, v) * both[0] + axis * both[1]
            o["n"][k + j] = list(map(float, n / np.linalg.norm(n)))


def ring(m, r0, r1, y0, y1, sides, shade=1.0, x=0.0, z=0.0, turn=0.0):
    """A round wall about an upright axis, between the radii r0 and r1."""
    rings = []
    for i in range(sides + 1):
        s, c = math.sin(turn + math.tau * i / sides), math.cos(turn + math.tau * i / sides)
        rings.append([(x + r * s, y, z + r * c) for r, y in ((r0, y0), (r1, y0), (r1, y1), (r0, y1))])
    m.solid(ON, rings, shade=shade)


def box(m, x0, x1, y0, y1, z0, z1, shade=1.0):
    m.solid(ON, [[(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)] for y in (y0, y1)], shade=shade)


def sheet(m, stations, thick, shade=1.0):
    """A sheet bent along lines: `stations` its upper lines, one after the other, each of as many
    points; `thick` straight down. (A mason's own cap would close the bend at the ends.)"""
    top = np.array(stations, float)
    low = top - (0.0, thick, 0.0)
    quads = []
    for a, b, c, d in zip(top, top[1:], low, low[1:]):
        for j in range(len(a) - 1):
            quads += [((a[j], b[j], b[j + 1], a[j + 1]), 1), ((c[j], c[j + 1], d[j + 1], d[j]), -1)]
        quads += [((a[0], c[0], d[0], b[0]), 0), ((a[-1], b[-1], d[-1], c[-1]), 0)]
    for a, c in ((top[0], low[0]), (top[-1], low[-1])):
        quads += [((a[j], a[j + 1], c[j + 1], c[j]), 0) for j in range(len(a) - 1)]
    o, middle = m.out[ON], top.reshape(-1, 3).mean(0)
    for q, looks in quads:
        q = [np.asarray(p) for p in q]
        n = bp.newell(q)
        away = n[1] * looks if looks else np.dot(n, sum(q) / 4 - middle)
        if away < 0.0:
            q, n = q[::-1], -n
        uv = bp.laid(q, n)
        for tri in ((0, 1, 2), (0, 2, 3)):
            o["p"] += [list(map(float, q[k])) for k in tri]
            o["n"] += [list(map(float, n))] * 3
            o["uv"] += [[uv[k][0] / bp.TILE_M[ON], uv[k][1] / bp.TILE_M[ON]] for k in tri]
            o["c"] += [[shade, shade, shade, 1.0]] * 3
