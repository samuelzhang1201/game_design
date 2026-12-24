"""What the two cliff harbours are built from beside pier_parts.py: the rock they stand on, stairs of
stone up its face, and the walls, towers and roofs on its head.

  * `cliff`: a rock from an outline at its foot to an outline at its head, in ribs and gullies, each
    facet with a shade of its own, wet at the tide and green where it lies flat enough for grass;
  * `flight`: a flight of steps as solid stone with a breastwork on its open side;
  * `curtain`, `tower`, `block_tower`: walls and towers with battlements;
  * `hall`: a small house under a tiled roof, on `Works`, a yard that also carries tiles.
"""
import math

import numpy as np

import pier_parts as pp
from pier_parts import DARK, IRON, OAK, STONE, bp, chance, hh
from hand_house import near, of, timber

ROCK = (0.98, 0.93, 0.84)
GRASS = (0.5, 0.56, 0.27)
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


def along(outline, n):
    """`n` points spaced evenly along a closed outline (x, z), from its first point on."""
    pts = np.array(list(outline) + [outline[0]], float)
    at = np.concatenate(([0.0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))))
    s = np.arange(n) / n * at[-1]
    return np.column_stack([np.interp(s, at, pts[:, k]) for k in (0, 1)])


def facets(triangles, colour):
    """Flat triangles laid on the atlas's plain plaster, each with one colour: `colour(middle,
    normal, i)`."""
    rect, px, _ = hh.MERCHANTS["daub"]
    px = px * 0.33                                         # a rock's grain is coarser than a wall's
    room = np.array((rect[2] - rect[0] - 2 * hh.EDGE_PX, rect[3] - rect[1] - 2 * hh.EDGE_PX), float)
    p, n, uv, c, t = [], [], [], [], []
    for i, tri in enumerate(triangles):
        q = np.array(tri, float)
        normal = np.cross(q[1] - q[0], q[2] - q[0])
        size = np.linalg.norm(normal)
        if size < 1e-4:
            continue
        normal /= size
        side = np.cross((0.0, 1.0, 0.0), normal) if abs(normal[1]) < 0.95 else np.array((1.0, 0.0, 0.0))
        side /= np.linalg.norm(side)
        up = np.cross(normal, side)
        at = np.column_stack((q @ side, -(q @ up)))
        at -= at.min(0)
        at *= min(px, *(room / np.maximum(at.max(0), 1e-6)))
        spare = room - at.max(0)
        at += np.array(rect[:2]) + hh.EDGE_PX + spare * (chance(i, 1.3), chance(i, 2.9))
        rgb = colour(q, normal, i)
        p += q.tolist()
        n += [normal.tolist()] * 3
        uv += (at / hh.ATLAS).tolist()
        c += [list(rgb[k]) + [1.0] for k in range(3)]
        t += [list(side) + [1.0]] * 3
    return {"p": p, "n": n, "uv": uv, "c": c, "t": t}


def cliff(yard, foot, head, y0, y1, points, rows, rib=2.6, seed=0, dome=0.5, steep=0.55):
    """A rock between two closed outlines, both seen from above and starting at the same corner.
    `points` round it and `rows` up it; `rib`: how far its ribs stand out; `steep`: how soon it
    draws in to the head (1: evenly)."""
    a, b = along(foot, points), along(head, points)
    middle = b.mean(0)
    out = a - a.mean(0)
    out /= np.linalg.norm(out, axis=1)[:, None]
    ring = []
    for j in range(rows + 1):
        # the face climbs in steps: a steep band, then a ledge that draws in and hardly rises
        ledge = rows > 3 and j % 2 == 0 and 0 < j < rows
        t = (j - 0.55) / rows if ledge else j / rows
        lean = (min(j + (0.45 if ledge else -0.35 if 0 < j < rows else 0.0), rows) / rows) ** (1.0 / steep)
        amount = rib * (1.0 - j / rows) ** 0.5
        row = []
        for k in range(points):
            u = k / points
            swell = math.sin(math.tau * (u * 5 + chance(seed))) * 0.5 + math.sin(math.tau * (u * 11 + chance(seed, 2) + j * 0.07)) * 0.45
            wave = swell + 1.5 * (chance(k, seed + 1.1) - 0.5) + 1.1 * (chance(k, j, seed) - 0.5)
            p = a[k] * (1 - lean) + b[k] * lean + out[k] * amount * (wave - 0.75)
            y = y0 + (y1 - y0) * (t + (0.0 if j in (0, rows) else 0.75 / rows * (chance(k // 2, j, seed + 3.3) - 0.5)))
            row.append((p[0], y, p[1]))
        ring.append(row)
    sides, top = [], []
    for j in range(rows):
        for k in range(points):
            q = [ring[j][k], ring[j][(k + 1) % points], ring[j + 1][(k + 1) % points], ring[j + 1][k]]
            sides += [(q[0], q[1], q[2]), (q[0], q[2], q[3])] if (j + k) % 2 else [(q[0], q[1], q[3]), (q[1], q[2], q[3])]
    for k in range(points):
        top.append((ring[-1][k], ring[-1][(k + 1) % points], (middle[0], y1 + dome, middle[1])))
    centre = np.array((middle[0], (y0 + y1) / 2, middle[1]))
    turn = lambda tri: tri if np.dot(np.cross(np.subtract(tri[1], tri[0]), np.subtract(tri[2], tri[0])),
        np.mean(tri, axis=0) - centre) > 0 else (tri[0], tri[2], tri[1])
    flip = turn(sides[0]) != sides[0]                      # the outline runs one way round: one answer for all
    order = (lambda tri: (tri[0], tri[2], tri[1])) if flip else (lambda tri: tri)

    def colour(q, normal, i, grown=True):
        shade = 0.8 + 0.3 * chance(i // 2, seed + 7.7)
        shade *= 0.86 + 0.2 * max(normal[1], 0.0)
        rock = [c * shade for c in ROCK]
        green = min(max((normal[1] - 0.45) / 0.25, 0.0), 1.0) * (1.0 if q[:, 1].min() > pp.SEA + 4.0 else 0.0)
        rgb = [r * (1 - green) + g * (0.85 + 0.3 * chance(i, 4.1) if grown else 0.98) * green for r, g in zip(rock, GRASS)]
        return [pp.tide(rgb, y) for y in q[:, 1]]
    yard.rock(facets([order(x) for x in sides], colour))
    up = [x if np.cross(np.subtract(x[1], x[0]), np.subtract(x[2], x[0]))[1] > 0 else (x[0], x[2], x[1]) for x in top]
    yard.rock(facets(up, lambda q, normal, i: colour(q, normal, 0, False)))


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
