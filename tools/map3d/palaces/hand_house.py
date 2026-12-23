"""What the houses built by hand with the mason (build_palaces.py) share.

  * the level of detail being built (`near`, `of`, `levels`): a builder leaves a piece out, or makes
    it plainer, from a level on;
  * laying a surface on a rectangle of a town kit atlas (`lay`, `MERCHANTS`);
  * writing the house (`write`): its levels as surfaces named the way
    tools/map3d/house_lods_import.gd folds them (hh_roof2_<type>: the roof of level 2), and its
    entry in assets/3D/buildings/houses.json.
"""
import json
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
    "iron": ((1444, 1014, 1541, 1148), 36.0, None),        # one flat dark colour: iron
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


def write(name, source, built, out=None, origin=None, parts=None):
    """Write the house: `built` is, for each level, {kind: surface} with the kinds roof, wall and
    window. The plot's middle becomes the origin, or `origin` where the house has a point of its
    own to stand by. `parts`: further meshes that are nodes of their own in the file, for what
    moves by itself: {node's name: (where it stands, its levels as `built`)}. Without `out` the file
    is the game's, and the house's entry in houses.json is written with it: its size is the whole
    house's, its `tris` those of the house's own mesh, the one the map draws for every house."""
    parts = parts or {}
    points = np.array(sum((o["p"] for o in built[0].values()), []))
    for at, own in parts.values():
        points = np.vstack([points, np.array(sum((o["p"] for o in own[0].values()), [])) + at])
    low, high = points.min(0), points.max(0)
    shift = np.array([(low[0] + high[0]) / 2, 0.0, (low[2] + high[2]) / 2] if origin is None else origin, float)
    tris = [{} for _ in built]

    def levelled(levels, by):
        surfaces = {}
        for at, kinds in enumerate(levels):
            for kind, o in kinds.items():
                tris[at][kind] = tris[at].get(kind, 0) + len(o["p"]) // 3
                surfaces["%s%d" % (kind, at)] = dict(o, p=(np.array(o["p"]) - by).tolist())
        return surfaces

    path = out or os.path.join(bp.OUT, name, name + ".glb")
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    bp.write_glb(path, name, levelled(built, shift),
        {called: (np.array(at) - shift, levelled(own, 0.0)) for called, (at, own) in parts.items()})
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
        "height_m": round(float(high[1]), 3), "source": source, "tris": sum(len(o["p"]) // 3 for o in built[0].values())}
    with open(manifest, "w") as f:
        f.write(json.dumps(houses, indent=1, sort_keys=True) + "\n")
