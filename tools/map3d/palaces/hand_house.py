"""What the houses built by hand with the mason (build_palaces.py) share.

  * the level of detail being built (`near`, `of`, `levels`): a builder leaves a piece out, or makes
    it plainer, from a level on;
  * a house of walls under a pitched roof (`Kit`, one mason for each picture of the kit's strip, and
    `body`, `roof`, `door`, `shutters`, `stack`, `framed`, `gable_frame`);
  * the pieces they are made of (`block`, `timber`, `round_x`, `hoop`, `light`): timber goes on the
    mason's surface "door" unless another is named;
  * a masonry body whose openings are cut into it (`shell`), and the wall over a round arch
    (`arch_head`);
  * laying a surface on a rectangle of a town kit atlas (`lay`, `MERCHANTS`), a strip that bends
    along one (`band`), and colouring it (`dyed`);
  * writing the house (`write`): its levels as surfaces named the way
    tools/map3d/house_lods_import.gd folds them (hh_roof2_<type>: the roof of level 2), and its
    entry in assets/3D/buildings/houses.json.
"""
import json
import math
import os

import numpy as np

import build_palaces as bp

LEVELS = 4
ATLAS = 2048.0               # a town kit atlas's side, in pixels
EDGE_PX = 6.0                # kept free inside a rectangle, so that no mip bleeds from its neighbour

# The merchants' atlas (assets/3D/buildings/town_kit/merchants_atlas.jpg): each picture's rectangle
# in pixels from the top left, the pixels a metre the houses lay it at, and how it repeats on a face
# larger than itself: None where the face is laid smaller until it fits, else for along and for down
# (the step in pixels, None for the whole rectangle; whether every other repeat is turned over). A
# roof's rows repeat as they are, at a whole number of them. The tiles' ribs are 21.53 pixels apart,
# so along the roof they repeat as they are too, at 46 ribs; the slates have no such step and are
# turned over along, so that the picture's light and dark meet themselves. Daub and stone are
# turned both ways.
MERCHANTS = {
    "slate": ((1035, 1581, 2037, 2037), 45.0, ((None, True), (384.0, False))),
    "tile": ((6, 1581, 1018, 2037), 45.0, ((990.0, False), (435.0, False))),
    "stone": ((7, 1019, 753, 1563), 36.0, ((None, True), (None, True))),
    "daub": ((880, 1394, 987, 1556), 36.0, ((None, True), (None, True))),
    "boards": ((762, 1014, 1440, 1196), 36.0, None),       # upright boards: doors
    "beam": ((1441, 1468, 2048, 1568), 36.0, None),        # dark oak, its grain along the rectangle
    "plank": ((1441, 1366, 2048, 1468), 36.0, None),       # lighter oak, its grain along the rectangle
    "pale_oak": ((1441, 1264, 2048, 1366), 36.0, None),    # the palest oak, its grain along the rectangle: straw and hay too
    "iron": ((1444, 1014, 1541, 1148), 36.0, None),        # one flat dark colour: iron
    "gold": ((1441, 1264, 2048, 1366), 36.0, None),        # fresh golden oak, its grain along the rectangle
}

level = 0                    # the level of detail being built: 0 is the nearest


def near(n):
    """Whether a piece that stays up to level `n` is on the house at the level being built."""
    return level <= n


def of(*by_level):
    """One value for each level: the one of the level being built."""
    return by_level[level]


def levels(build):
    """[build(level)] for every level, each built with `near` and `of` answering for it."""
    global level
    out = []
    for level in range(LEVELS):
        out.append(build(level))
    level = 0
    return out


def lamp(p):
    """A window's own number, from where it stands, as its glass's vertex colour: the night lights
    each number by itself (house_surface.gdshader, lamp_each), and every level gives a window the same."""
    return (1 + int(round(p[0] * 73 + p[1] * 31 + p[2] * 57)) % 250 + 0.5) / 255.0


def join(*surfaces):
    """Several laid surfaces as one."""
    return {k: sum((s[k] for s in surfaces), []) for k in ("p", "n", "uv", "c", "t") if all(k in s for s in surfaces)}


def dyed(o, rgb):
    """A laid surface with its vertex colour multiplied: wet or weathered, where its material
    takes the vertex colour (house_surface.gdshader, use_vertex_color)."""
    return dict(o, c=[[c[0] * rgb[0], c[1] * rgb[1], c[2] * rgb[2], c[3]] for c in o["c"]])


def block(m, x0, x1, y0, y1, z0, z1, surface="door"):
    m.solid(surface, [[(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)] for y in (y0, y1)])


def timber(m, a, b, wide, tall, surface="door", taper=1.0):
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


def round_x(m, x0, x1, r, sides, surface="door", at=(0.0, 0.0, 0.0)):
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


def arch_head(m, f, middle, half, spring, top, o0, o1, shade=1.0):
    """The wall over one round arch, from foot to foot."""
    steps = of(10, 6, 4, 2)
    rings = []
    for i in range(steps + 1):
        a = math.pi * (1.0 - i / steps)
        u, y = middle + half * math.cos(a), spring + half * math.sin(a)
        rings.append([f.p(u, y, o0), f.p(u, y, o1), f.p(u, top, o1), f.p(u, top, o0)])
    m.solid("stone", rings, shade=shade)


def shell(m, sides, y0, y1, smooth=False, shade=1.0, dark=0.12):
    """A masonry body from y0 to y1 with its openings cut into it, closed at its foot and its head.

    `sides` go once round it, each a (at, u0, u1, holes): at(u, y, o) is the point at u along that
    side, y up and o out of it, and a side ends where the next begins. A hole is (u0, u1, y0, y1,
    deep): the wall is really open there, down to a dark stone `deep` behind the face, so what
    stands in the opening (a window, a door) goes before that. `smooth`: a round body's sides are
    lit as one curve. The stone is laid by the metre, its courses at the heights the mason's other
    pieces have them. Every side is cut along the same heights and at every edge of its holes, so no
    corner stands on another's edge and no crack opens."""
    ys = sorted({y0, y1} | {y for side in sides for hole in side[3] for y in hole[2:4]})
    laid, run = [], 0.0
    for at, u0, u1, holes in sides:
        us = sorted({u0, u1} | {u for hole in holes for u in hole[:2]})
        out = bp.newell([at(u0, y0, 0.0), at(u1, y0, 0.0), at(u1, y1, 0.0), at(u0, y1, 0.0)])
        laid.append((at, us, holes, out, run - u0))
        run += u1 - u0
    normal = lambda k: laid[k % len(laid)][3]
    o = m.out["stone"]

    def face(corners, normals, uv, tone):
        for tri in ((0, 1, 2), (0, 2, 3)):
            o["p"] += [list(map(float, corners[i])) for i in tri]
            o["n"] += [list(map(float, normals[i])) for i in tri]
            o["uv"] += [[uv[i][0] / bp.TILE_M["stone"], uv[i][1] / bp.TILE_M["stone"]] for i in tri]
            o["c"] += [[tone, tone, tone, 1.0]] * 3

    def flat(corners, tone):
        n = bp.newell(corners)
        face(corners, [n] * 4, bp.laid(corners, n), tone)

    for k, (at, us, holes, out, start) in enumerate(laid):
        inside = lambda i, j: next((h for h in holes if 0 <= i < len(us) - 1 and 0 <= j < len(ys) - 1
            and h[0] <= us[i] < h[1] and h[2] <= ys[j] < h[3]), None)
        for i in range(len(us) - 1):
            a, b = us[i], us[i + 1]
            ends = (bp.rounded(out, normal(k - 1)) if smooth and i == 0 else out,
                bp.rounded(out, normal(k + 1)) if smooth and i == len(us) - 2 else out)
            for j in range(len(ys) - 1):
                low, high, hole = ys[j], ys[j + 1], inside(i, j)
                deep = -hole[4] if hole else 0.0
                face([at(a, low, deep), at(b, low, deep), at(b, high, deep), at(a, high, deep)], [out if hole else ends[0],
                    out if hole else ends[1], out if hole else ends[1], out if hole else ends[0]],
                    [(start + a, -low), (start + b, -low), (start + b, -high), (start + a, -high)], dark if hole else shade)
                if not hole:
                    continue
                if inside(i - 1, j) != hole:
                    flat([at(a, low, 0.0), at(a, low, deep), at(a, high, deep), at(a, high, 0.0)], shade)
                if inside(i + 1, j) != hole:
                    flat([at(b, low, deep), at(b, low, 0.0), at(b, high, 0.0), at(b, high, deep)], shade)
                if inside(i, j - 1) != hole:
                    flat([at(a, low, 0.0), at(b, low, 0.0), at(b, low, deep), at(a, low, deep)], shade)
                if inside(i, j + 1) != hole:
                    flat([at(a, high, deep), at(b, high, deep), at(b, high, 0.0), at(a, high, 0.0)], shade)
    for y, up in ((y0, -1.0), (y1, 1.0)):
        rim = [at(u, y, 0.0) for at, us, _, _, _ in laid for u in us[:-1]]
        middle = np.mean(rim, axis=0)
        for i, p in enumerate(rim):
            q = rim[(i + 1) % len(rim)]
            tri = [middle, p, q] if up > 0.0 else [middle, q, p]
            o["p"] += [list(map(float, x)) for x in tri]
            o["n"] += [[0.0, up, 0.0]] * 3
            o["uv"] += [[x[0] / bp.TILE_M["stone"], x[2] / bp.TILE_M["stone"]] for x in tri]
            o["c"] += [[shade, shade, shade, 1.0]] * 3


def light(m, f, u, sill, w, tall, lit=True):
    """One window, made once: three lights in an oak frame. Not `lit`: its number is 0, which
    the night leaves dark, for a barn or a stable."""
    f.box(m, u - w / 2, u + w / 2, sill, sill + tall, -0.2, 0.05, "glass", shade=lamp(f.p(u, sill, 0.0)) if lit else 0.0)
    if not near(1):
        return
    bars = [(-w / 2 - 0.22, -w / 2), (w / 2, w / 2 + 0.22)]
    if near(0):
        bars += [(-w / 6 - 0.07, -w / 6 + 0.07), (w / 6 - 0.07, w / 6 + 0.07)]
    for a, b in bars:
        f.box(m, u + a, u + b, sill, sill + tall, -0.1, 0.2, "door")
    f.box(m, u - w / 2 - 0.22, u + w / 2 + 0.22, sill + tall, sill + tall + 0.24, -0.1, 0.24, "door")
    f.box(m, u - w / 2 - 0.3, u + w / 2 + 0.3, sill - 0.26, sill, -0.1, 0.34, "door", head=0.1)


def __tangents(p, n, uv):
    """Each corner's tangent, as glTF has it: the way its own triangle's picture runs to the right,
    and in the fourth number which way it runs down. The engine makes a tangent for a corner from
    all the triangles that share it; where every other repeat of a picture is turned over, the
    corners on the line between two repeats would be shared by triangles whose pictures run
    opposite ways, and a normal map would fade out between that line and the next. A tangent of
    its own keeps such corners apart (build_palaces.write_glb)."""
    e1, e2 = p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]
    d1, d2 = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
    det = d1[:, 0] * d2[:, 1] - d1[:, 1] * d2[:, 0]
    det = np.where(abs(det) < 1e-12, 1e-12, det)[:, None]
    right, down = (e1 * d2[:, 1:] - e2 * d1[:, 1:]) / det, (e2 * d1[:, :1] - e1 * d2[:, :1]) / det
    out = np.zeros((len(p), 3, 4))
    for corner in range(3):
        normal = n[:, corner]
        along = right - normal * (right * normal).sum(1)[:, None]
        along /= np.maximum(np.linalg.norm(along, axis=1), 1e-12)[:, None]
        out[:, corner, :3] = along
        out[:, corner, 3] = np.where((np.cross(normal, along) * down).sum(1) > 0.0, -1.0, 1.0)
    return out


def __clip(poly, axis, low, high):
    """The part of a polygon (rows of numbers, `axis` the column cut along) between two lines."""
    for bound, sign in ((low, 1.0), (high, -1.0)):
        out = []
        for i in range(len(poly)):
            a, b = poly[i], poly[(i + 1) % len(poly)]
            da, db = sign * (a[axis] - bound), sign * (b[axis] - bound)
            if da >= 0.0:
                out.append(a)
            if da * db < 0.0:
                out.append(a + (b - a) * (da / (da - db)))
        poly = out
        if len(poly) < 3:
            return []
    return poly


def __cells(rows, cell, turned):
    """A triangle cut along the picture's repeats, each piece brought back onto the picture."""
    out = []
    first = np.floor(rows[:, :2].min(0) / cell + 1e-6).astype(int)
    last = np.ceil(rows[:, :2].max(0) / cell - 1e-6).astype(int)
    for i in range(first[0], max(last[0], first[0] + 1)):
        strip = __clip(list(rows), 0, i * cell[0], (i + 1) * cell[0])
        for j in range(first[1], max(last[1], first[1] + 1)):
            piece = __clip(strip, 1, j * cell[1], (j + 1) * cell[1]) if strip else []
            for k in range(1, len(piece) - 1):
                tri = np.array([piece[0], piece[k], piece[k + 1]])
                tri[:, :2] -= (i * cell[0], j * cell[1])
                tri[:, :2] = np.where((turned[0] and i % 2, turned[1] and j % 2), cell - tri[:, :2], tri[:, :2])
                out.append(tri)
    return out


def __faces(p):
    """Which flat face each triangle belongs to: triangles that share a corner are one face."""
    first, face = {}, list(range(len(p)))

    def root(i):
        while face[i] != i:
            face[i] = face[face[i]]
            i = face[i]
        return i
    for i, tri in enumerate(np.round(p, 3)):
        for corner in map(tuple, tri):
            face[root(i)] = root(first.setdefault(corner, i))
    return np.array([root(i) for i in range(len(p))])


def lay(o, tile, rect, px_m, repeat=None, grain=False):
    """A mason's surface (laid by the metre, `tile` metres to the picture) laid on one rectangle of
    an atlas instead, at `px_m` pixels a metre. With `repeat` (MERCHANTS) all that lies in one plane
    is laid together from the rectangle's top left, and the picture repeats, cut where it starts
    again. Without it each flat face is laid by itself, smaller if it must be to fit. With `grain` a
    face's longer side lies along the rectangle, as a timber's grain does."""
    if not o["p"]:
        return dict(o, t=[])
    count = len(o["p"]) // 3
    p, n = np.array(o["p"]).reshape(count, 3, 3), np.array(o["n"]).reshape(count, 3, 3)
    uv, c = np.array(o["uv"]).reshape(count, 3, 2) * tile, np.array(o["c"]).reshape(count, 3, 4)
    plane = np.round(np.column_stack((n[:, 0], (n[:, 0] * p[:, 0]).sum(1))) * (20, 20, 20, 5)).astype(int)
    room = np.array((rect[2] - rect[0] - 2 * EDGE_PX, rect[3] - rect[1] - 2 * EDGE_PX))
    if repeat:
        cell = np.array([step or room[k] for k, (step, _) in enumerate(repeat)])
        turned = [turn for _, turn in repeat]
    laid = []
    _, group = np.unique(plane, axis=0, return_inverse=True)
    group = group.reshape(-1) if repeat else group.reshape(-1) * count + __faces(p)
    for key in np.unique(group):
        own = np.flatnonzero(group == key)
        at = uv[own] - uv[own].min((0, 1))
        if grain and at[..., 1].max() > at[..., 0].max():
            at = at[..., ::-1]
        span = np.maximum(at.max((0, 1)), 1e-6)
        rows = np.concatenate((at * (px_m if repeat else min(px_m, *(room / span))), p[own], n[own], c[own]), axis=2)
        for tri in rows:
            laid += __cells(tri, cell, turned) if repeat else [tri]
    laid = np.array([t for t in laid if np.linalg.norm(np.cross(t[1, 2:5] - t[0, 2:5], t[2, 2:5] - t[0, 2:5])) > 1e-6])
    laid[:, :, :2] = (np.array(rect[:2]) + EDGE_PX + laid[:, :, :2]) / ATLAS
    tangents = __tangents(laid[:, :, 2:5], laid[:, :, 5:8], laid[:, :, :2])
    flat = laid.reshape(-1, 12)
    return {"p": flat[:, 2:5].tolist(), "n": flat[:, 5:8].tolist(), "uv": flat[:, :2].tolist(), "c": flat[:, 8:].tolist(),
        "t": tangents.reshape(-1, 4).tolist()}


LIFT, CAP = 0.45, 0.25        # a roof's top over its gable's apex, and the ridge's cap over the roof
SLAB = 0.5                    # a roof's thickness, measured upright
TIMBER = "door"               # the mason's surface that timber is laid on
UPRIGHT = ((None, True), (None, True))   # boards laid as they stand, the picture repeating both ways


class Kit:
    """One mason for each picture of the kit's strip the house is laid on."""

    def __init__(self):
        self.rock, self.daub, self.oak, self.pale, self.boards, self.straw, self.tiles, self.dark = (bp.Mason() for _ in range(8))

    def laid(self, roof):
        """The house's three kinds of surface; `roof`: the strip's picture its roof is laid on."""
        kit, t = MERCHANTS, bp.TILE_M
        whole = lambda name, level: kit[name] if near(level) else kit[name][:2]    # from far each face is one piece, uncut
        wall = join(lay(self.rock.out["stone"], t["stone"], *whole("stone", 2)),
            lay(self.daub.out["stone"], t["stone"], *whole("daub", 1)),
            lay(self.oak.out[TIMBER], t[TIMBER], *kit["beam"], grain=True),
            lay(self.pale.out[TIMBER], t[TIMBER], *kit["plank"], grain=True),
            lay(self.boards.out[TIMBER], t[TIMBER], kit["boards"][0], kit["boards"][1], UPRIGHT if near(2) else None),
            lay(self.straw.out[TIMBER], t[TIMBER], *kit["pale_oak"], grain=True),
            lay(self.dark.out[TIMBER], t[TIMBER], *kit["iron"]))             # the dark of a room seen through an opening
        return {"roof": lay(self.tiles.out["slate"], t["slate"], *whole(roof, 2)), "wall": wall, "window": self.oak.out["glass"]}


def body(m, end, half, length, y0, eave, apex):
    """A house's walls as one solid behind the gable `end`: `half` wide each side, `length` deep."""
    ring = [(-half, y0), (half, y0), (half, eave), (0.0, apex), (-half, eave)]
    m.solid("stone", [[end.p(a, b, o) for a, b in ring] for o in (-length, 0.0)])


def roof(k, end, half, length, eave, apex, over, verge, tails=True, back=None, bare=None):
    """Two slabs over the body behind `end`, `over` past the eaves and `verge` past the gables,
    with the ridge's cap, a barge board under each verge and, with `tails`, the rafters' feet.
    `back`: how far the roof goes past its far end instead of `verge`; none or less where it runs
    into another roof, and then that end has no barge board. `bare`: (side, o0, o1), the stretch of
    one side (-1 or 1, along `end`) whose slab stops at the wall, because a gable stands in the
    wall there."""
    rise = (apex - eave) / half
    back = verge if back is None else back
    for s in (-1, 1):
        low, top = (s * (half + over), eave - over * rise + LIFT), (0.0, apex + LIFT)
        foot = lambda reach: (s * (half + reach), eave - reach * rise + LIFT)
        slab = lambda o, reach=over: [end.p(a, b, o) for a, b in (foot(reach), top, (top[0], top[1] - SLAB), (foot(reach)[0], foot(reach)[1] - SLAB))]
        runs = [(-length - back, verge, over)]
        if bare and bare[0] == s:
            runs = [(a, b, reach) for a, b, reach in ((-length - back, bare[1], over), (bare[1], bare[2], 0.0), (bare[2], verge, over)) if b - a > 1e-6]
        for a, b, reach in runs:
            k.tiles.solid("slate", [slab(a, reach), slab(b, reach)])
        if not near(1):
            continue
        a, b = (low[0], low[1] - SLAB - 0.15), (0.0, apex + LIFT - SLAB)
        for o in (verge - 0.26, -length - back) if back > 0.0 else (verge - 0.26,):
            k.oak.solid(TIMBER, [[end.p(p[0], p[1] + h, at) for p, h in ((a, -0.4), (b, -0.4), (b, 0.0), (a, 0.0))] for at in (o, o + 0.26)])
    if near(1):
        end.box(k.tiles, -0.3, 0.3, apex + LIFT - 0.1, apex + LIFT + CAP, -length - back, verge, "slate")
    if tails and near(0):                                             # the rafters' feet under each eave
        count = round(length / 1.45)
        for i in range(count):
            o = -length + (i + 0.5) * length / count
            for s in (-1, 1):
                if bare and bare[0] == s and bare[1] <= o <= bare[2]:
                    continue
                under = lambda u: apex + LIFT - SLAB - u * rise - 0.12
                timber(k.oak, end.p(s * (half - 0.15), under(half - 0.15), o), end.p(s * (half + over - 0.2), under(half + over - 0.2), o), 0.17, 0.22)


def door(k, f, u, wide, tall, y=0.0, split=None):
    """A board door in an oak frame on a door stone; `split`: the height its lower leaf ends at."""
    f.box(k.boards, u - wide / 2, u + wide / 2, y, y + tall, -0.2, 0.08, TIMBER)
    if not near(1):
        return
    for s in (-1, 1):
        f.box(k.oak, u + s * (wide / 2 + 0.17) - 0.17, u + s * (wide / 2 + 0.17) + 0.17, y, y + tall + 0.1, -0.2, 0.2, TIMBER)
    f.box(k.oak, u - wide / 2 - 0.5, u + wide / 2 + 0.5, y + tall, y + tall + 0.36, -0.2, 0.24, TIMBER)
    if split:
        f.box(k.oak, u - wide / 2, u + wide / 2, y + split - 0.09, y + split + 0.09, -0.2, 0.15, TIMBER)
    if near(0):
        f.box(k.rock, u - wide / 2 - 0.45, u + wide / 2 + 0.45, y - 0.4, y + 0.12, -0.1, 0.45, "stone")


def shutters(k, f, u, sill, w, tall):
    """A board shutter folded back each side of a window."""
    if near(0):
        for s in (-1, 1):
            f.box(k.boards, u + s * (w / 2 + 0.6) - 0.32, u + s * (w / 2 + 0.6) + 0.32, sill - 0.06, sill + tall + 0.06, 0.0, 0.07, TIMBER)


def stack(k, x0, x1, z0, z1, y0, top):
    """A chimney's stone stack, with a band under its top."""
    block(k.rock, x0, x1, y0, top, z0, z1, "stone")
    if near(1):
        block(k.rock, x0 - 0.14, x1 + 0.14, top - 0.62, top - 0.26, z0 - 0.14, z1 + 0.14, "stone")


def framed(k, f, half, y0, y1, gaps=(), rail=True):
    """A wall's oak frame: the sill beam, the plate, the corner posts, the studs between them
    (none where `gaps`, (u, half its width), leaves a door or a window) and a rail."""
    if not near(2):
        return
    f.box(k.oak, -half - 0.08, half + 0.08, y0 - 0.1, y0 + 0.36, -0.2, 0.2, TIMBER)
    f.box(k.oak, -half - 0.08, half + 0.08, y1 - 0.4, y1, -0.2, 0.2, TIMBER)
    count = round(2 * half / 1.6)
    for i in range(count + 1):
        corner = i in (0, count)
        u = -half + 0.28 + i * (2 * half - 0.56) / count
        if any(abs(u - c) < w + 0.25 for c, w in gaps) or not (corner or near(0) or (near(1) and i % 2 == 0)):
            continue
        wide = 0.3 if corner else 0.18
        f.box(k.oak, u - wide, u + wide, y0 + 0.36, y1 - 0.4, -0.2, 0.2 if corner else 0.14, TIMBER)
    if rail and near(0):
        middle = (y0 + y1) / 2
        f.box(k.oak, -half, half, middle - 0.13, middle + 0.13, -0.2, 0.12, TIMBER)


def gable_frame(k, e, half, eave, apex):
    """A framed gable's timbers over the plate: a king post, two struts and a collar."""
    if near(1):
        e.box(k.oak, -0.2, 0.2, eave, apex - 0.5, -0.2, 0.14, TIMBER)
        for s in (-1, 1):
            timber(k.oak, e.p(s * 0.6, eave + 0.2, 0.05), e.p(s * half * 0.56, eave + (apex - eave) * 0.4, 0.05), 0.18, 0.3)
    if near(0):
        e.box(k.oak, -half * 0.5, half * 0.5, eave + (apex - eave) * 0.5 - 0.14, eave + (apex - eave) * 0.5 + 0.14, -0.2, 0.12, TIMBER)


def band(low, high, normal_low, normal_high, rect, px_m, colour_low, colour_high, start=(0.0, 0.0)):
    """A strip that bends, laid along a rectangle of an atlas as one piece: a ship's plank, a cloth
    of a sail. `low` and `high` are its two edges, the same number of points in each, with a normal
    and a colour (r, g, b) for every point; its length runs along the rectangle, from `start` (in
    pixels), and it is laid smaller if it must be to fit. The normals say which side is out."""
    low, high = np.asarray(low, float), np.asarray(high, float)
    n0, n1 = np.asarray(normal_low, float), np.asarray(normal_high, float)
    c0, c1 = np.asarray(colour_low, float), np.asarray(colour_high, float)
    middle = (low + high) / 2
    along = np.concatenate(([0.0], np.cumsum(np.linalg.norm(np.diff(middle, axis=0), axis=1))))
    across = np.linalg.norm(high - low, axis=1)
    room = np.array((rect[2] - rect[0] - 2 * EDGE_PX - start[0], rect[3] - rect[1] - 2 * EDGE_PX - start[1]))
    px = min(px_m, room[0] / max(along[-1], 1e-6), room[1] / max(across.max(), 1e-6))
    base = np.array(rect[:2]) + EDGE_PX + np.array(start)
    uv0 = np.column_stack((along * px, across * px)) + base
    uv1 = np.column_stack((along * px, across * 0.0)) + base
    p, n, uv, c = [], [], [], []
    for i in range(len(low) - 1):
        quad = [(low, n0, uv0, c0, i), (low, n0, uv0, c0, i + 1), (high, n1, uv1, c1, i + 1), (high, n1, uv1, c1, i)]
        for corners in ((0, 1, 2), (0, 2, 3)):
            tri = [quad[k] for k in corners]
            at = np.array([q[0][q[4]] for q in tri])
            face = np.cross(at[1] - at[0], at[2] - at[0])
            if np.linalg.norm(face) < 1e-6:
                continue
            if np.dot(face, sum(q[1][q[4]] for q in tri)) < 0.0:
                tri = tri[::-1]
            p += [q[0][q[4]] for q in tri]
            n += [q[1][q[4]] for q in tri]
            uv += [q[2][q[4]] / ATLAS for q in tri]
            c += [list(q[3][q[4]]) + [1.0] for q in tri]
    count = len(p) // 3
    p, n, uv = np.array(p), np.array(n), np.array(uv)
    t = __tangents(p.reshape(count, 3, 3), n.reshape(count, 3, 3), uv.reshape(count, 3, 2))
    return {"p": p.tolist(), "n": n.tolist(), "uv": uv.tolist(), "c": c, "t": t.reshape(-1, 4).tolist()}


def write(name, source, built, out=None, origin=None, folder=None):
    """Write the house: `built` is, for each level, {kind: surface} with the kinds roof, wall and
    window, dressed for a church's dressed stone, trim for a part with a material of its own, wheel
    for what turns about an axle,
    and cloth for a ship's sails; a kind has something at every level. The plot's middle becomes
    the origin, or `origin` where the house has a point of its own to stand by. Without `out` the file is the
    game's, and the house's entry in houses.json is written with it. `folder`: where the game keeps
    its own folder, when it is not among the buildings (a ship: assets/3D/ships)."""
    points = np.array(sum((o["p"] for o in built[0].values()), []))
    low, high = points.min(0), points.max(0)
    shift = np.array([(low[0] + high[0]) / 2, 0.0, (low[2] + high[2]) / 2] if origin is None else origin, float)
    surfaces, tris = {}, []
    for at, kinds in enumerate(built):
        tris.append({kind: len(o["p"]) // 3 for kind, o in kinds.items()})
        for kind, o in kinds.items():
            surfaces["%s%d" % (kind, at)] = dict(o, p=(np.array(o["p"]) - shift).tolist())
    path = out or os.path.join(folder or bp.OUT, name, name + ".glb")
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    bp.write_glb(path, name, surfaces)
    size = high - low
    for at, count in enumerate(tris):
        print(name, "level", at, count, sum(count.values()))
    print("wide %.2f, deep %.2f, high %.2f, footing %.2f" % (size[0], size[2], high[1], -low[1]))
    if out:
        return
    manifest = os.path.join(bp.OUT, "houses.json")
    with open(manifest) as f:
        houses = json.load(f)
    houses[name] = {"footing_m": round(float(-low[1]), 3) + 0.0, "footprint_m": round(float(max(size[0], size[2])), 2),
        "height_m": round(float(high[1]), 3), "source": source, "tris": sum(tris[0].values())}
    with open(manifest, "w") as f:
        f.write(json.dumps(houses, indent=1, sort_keys=True) + "\n")
