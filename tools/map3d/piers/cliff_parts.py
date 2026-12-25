"""What the two cliff harbours are built from beside pier_parts.py and their rock (rock.py): stairs of
stone up its face, and the walls, towers and roofs on its head.

  * `flight`: a flight of steps as solid stone with a breastwork on its open side;
  * `curtain`, `tower`, `block_tower`: walls and towers with battlements;
  * `hall`: a small house under a tiled roof, on `Works`, a yard that also carries tiles.
"""
import math

import numpy as np

import pier_parts as pp
from pier_parts import DARK, IRON, OAK, STONE, bp, hh
from hand_house import near, of, timber

TILE = "slate"                # the roof mason's surface, laid on the atlas's red tiles


class Works(pp.Yard):
    """A yard with tiled roofs as well."""

    def __init__(self):
        super().__init__()
        self.tiles = bp.Mason()

    def surface(self, warm=pp.WARM):
        if self.tiles.out[TILE]["p"]:
            rect, px, repeat = hh.MERCHANTS["tile"]
            self.more.append(hh.lay(self.tiles.out[TILE], bp.TILE_M[TILE], rect, px, repeat if near(2) else None))
        return super().surface(warm)


def stump(m, x0, x1, y0, y1, z0, z1):
    """A block for the farthest level, without its underside."""
    own = bp.Mason()
    hh.block(own, x0, x1, y0, y1, z0, z1, STONE)
    pp.merge(m, pp.shown(own, lambda n: n[1] < -0.5))


def slab(m, a, b, wide, y_low, thick, surface=STONE, shade=1.0):
    """A block along a line from a to b (x, y, z: its top's middle), `wide` across, its underside
    `thick` below its top, or level at `y_low`."""
    a, b = np.array(a, float), np.array(b, float)
    d = np.array((b[0] - a[0], 0.0, b[2] - a[2]))
    d /= np.linalg.norm(d)
    side = np.array((-d[2], 0.0, d[0])) * wide / 2
    ring = lambda p: [p - side, p + side, *[np.array((q[0], q[1] - thick if y_low is None else y_low, q[2])) for q in (p + side, p - side)]]
    m.solid(surface, [ring(a), ring(b)], shade=shade)


def flight(yard, a, b, wide, y_low, rise=0.5, wall=(1,)):
    """A flight of steps up from a to b (x, y, z: the middle of its foot and its head), solid down to
    `y_low`; `wall`: the sides that have a breastwork, 1 to the right of the way up."""
    a, b = np.array(a, float), np.array(b, float)
    n = max(2, int(round((b[1] - a[1]) / (rise * of(1.0, 2.0, 6.0, 40.0)))))
    d = (b - a) / n
    flat = np.array((d[0], 0.0, d[2]))
    if near(2):
        for i in range(n):
            own = bp.Mason()
            p = a + d * i
            top = p[1] + d[1]
            slab(own, (p[0], top, p[2]), (p[0] + flat[0], top, p[2] + flat[2]), wide, y_low, 0.0, shade=1.08 if i % 2 else 1.0)
            back = -flat / np.linalg.norm(flat)
            pp.merge(yard.stone, pp.shown(own, lambda q: q[1] < -0.5 or np.dot(q, back) < -0.5))
    else:
        slab(yard.stone, a, b, wide, y_low, 0.0)
    side = np.cross(flat / np.linalg.norm(flat), (0.0, 1.0, 0.0))
    if near(2):
        for s in wall:
            off = side * s * (wide / 2 + 0.3)
            slab(yard.stone, a + off + (0, 1.5, 0), b + off + (0, 1.5, 0), 0.6, y_low, 0.0, shade=1.04)


def merlons(m, a, b, y, thick, tall=1.7, step=2.6):
    """The battlements' teeth along a wall's outer edge from a to b (x, z)."""
    a, b = np.array(a, float), np.array(b, float)
    length = np.linalg.norm(b - a)
    n = max(1, int(round(length / (step * of(1.0, 1.0, 1.7, 4.0)))))
    for i in range(n):
        p, q = a + (b - a) * (i + 0.22) / n, a + (b - a) * (i + 0.78) / n
        own = bp.Mason()
        slab(own, (p[0], y + tall, p[1]), (q[0], y + tall, q[1]), thick, y - 0.05, 0.0, shade=1.06)
        pp.merge(m, pp.shown(own, lambda n_: n_[1] < -0.5))


def curtain(yard, a, b, y0, y1, thick=1.8, out=1, slits=0):
    """A wall from a to b (x, z) from y0 to its walk at y1, battlements on its outer edge (`out`:
    1 to the right of the way from a to b), a string course under them."""
    a, b = np.array(a, float), np.array(b, float)
    d = (b - a) / np.linalg.norm(b - a)
    side = np.array((-d[1], d[0])) * out
    lift = lambda p, y: (p[0], y, p[1])
    slab(yard.stone, lift(a, y1), lift(b, y1), thick, y0, 0.0)
    if near(1):
        own = bp.Mason()
        off = side * (thick / 2 + 0.1)
        slab(own, lift(a + off, y1 - 0.5), lift(b + off, y1 - 0.5), 0.4, None, 0.5, shade=1.12)
        pp.merge(yard.stone, own)
    if near(2):
        off = side * (thick / 2 - 0.35)
        merlons(yard.stone, a + off, b + off, y1, 0.7)
    if near(0):
        for i in range(slits):
            p = a + (b - a) * (i + 0.5) / slits + side * thick / 2
            timber(yard.wood, lift(p, y0 + (y1 - y0) * 0.45), lift(p, y0 + (y1 - y0) * 0.45 + 1.5), 0.34, 0.12, IRON)


def tower(yard, x, z, r, y0, y1, crown=0.45, teeth=1.6):
    """A round tower with battlements on a corbelled crown; from very far a plain drum."""
    n = of(14, 10, 7, 5)
    m = bp.Mason()
    if near(1):
        bp.lathe(m, x, z, [(r + 0.5, y0), (r, y0 + 2.5), (r, y1 - 1.3), (r + crown, y1 - 0.7), (r + crown, y1)], n, STONE)
    else:
        bp.lathe(m, x, z, [(r, y0), (r + crown * 0.6, y1)], n, STONE)
    pp.merge(yard.stone, pp.shown(m, lambda q: q[1] < -0.95))
    if near(2):
        k = of(7, 7, 4)
        for i in range(k):
            a, b = math.tau * (i + 0.2) / k, math.tau * (i + 0.8) / k
            q = r + crown - 0.35
            own = bp.Mason()
            slab(own, (x + q * math.cos(a), y1 + teeth, z + q * math.sin(a)), (x + q * math.cos(b), y1 + teeth, z + q * math.sin(b)), 0.7, y1 - 0.05, 0.0, shade=1.06)
            pp.merge(yard.stone, pp.shown(own, lambda q_: q_[1] < -0.5))
    if near(0):
        for i, a in enumerate((0.4, 2.4, 4.4)):
            y = y0 + (y1 - y0) * (0.45 + 0.14 * i)
            at = (x + (r + 0.02) * math.cos(a), z + (r + 0.02) * math.sin(a))
            timber(yard.wood, (at[0], y, at[1]), (at[0], y + 1.5, at[1]), 0.3, 0.3, IRON)


def block_tower(yard, x0, x1, z0, z1, y0, y1, teeth=1.7):
    """A square tower or gatehouse with battlements all round."""
    corners = [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]
    m = bp.Mason()
    hh.block(m, x0, x1, y0, y1, z0, z1, STONE)
    if near(1):
        hh.block(m, x0 - 0.3, x1 + 0.3, y1 - 0.9, y1, z0 - 0.3, z1 + 0.3, STONE)
    pp.merge(yard.stone, pp.shown(m, lambda q: q[1] < -0.95 and False))
    if near(2):
        for a, b in zip(corners, corners[1:] + corners[:1]):
            merlons(yard.stone, a, b, y1, 0.7, teeth, 2.2)


def gate(yard, x, z, y, wide, tall, way):
    """A pointed gate in a wall that faces `way` (x, z): oak leaves under two rings of stone."""
    face = bp.Face(x, z, (way[0], 0.0, way[1]))
    arch = [(-wide / 2, 0.0)] + [(u, v + tall) for u, v in bp.pointed(wide, of(5, 3, 2, 1))] + [(wide / 2, 0.0)]
    leaf = bp.Mason()
    leaf.solid(DARK, [[face.p(u, y + v, o) for u, v in arch] for o in (-0.3, 0.08)])
    yard.boards(leaf, (0.62, 0.55, 0.5), "boards")
    if near(1):
        bp.sweep(yard.stone, face, arch, 0.45, 0.42, 0.0, y, 1.12)
    if near(0):
        for v in (0.8, tall - 0.4):
            face.box(yard.wood, -wide / 2 + 0.15, -0.12, y + v, y + v + 0.18, 0.0, 0.16, IRON)
            face.box(yard.wood, 0.12, wide / 2 - 0.15, y + v, y + v + 0.18, 0.0, 0.16, IRON)


def hall(yard, x0, x1, z0, z1, y, eave, ridge):
    """A small stone house, its ridge along z, under red tiles."""
    xm = (x0 + x1) / 2
    yard.stone.solid(STONE, [[(x0, y, z), (x1, y, z), (x1, eave, z), (xm, ridge - 0.3, z), (x0, eave, z)] for z in (z0, z1)])
    over = 0.6
    drop = (ridge - eave) / (xm - x0) * over
    for s, x in ((-1, x0), (1, x1)):
        edge = x + s * over
        yard.tiles.solid(TILE, [[(xm, ridge, z), (edge, eave - drop, z), (edge, eave - drop - 0.3, z), (xm, ridge - 0.3, z)] for z in (z0 - over, z1 + over)])
    if near(0):
        for z in np.linspace(z0 + 2.0, z1 - 2.0, 3):
            timber(yard.wood, (x1, y + 2.2, z), (x1, y + 3.7, z), 0.9, 0.16, IRON)
            hh.block(yard.wood, x1, x1 + 0.2, y + 2.0, y + 2.2, z - 0.65, z + 0.65, OAK)
