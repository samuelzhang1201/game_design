"""The rock the two cliff harbours stand on (build_pier_cliff.py, build_pier_stair.py).

A rock as weather leaves it, from an outline at its foot to one at its head, both seen from above:

  * it is widest at the bottom of the sea and draws in from there up: the lowest ledge is the waves', and
    blocks that fell from it lie at its foot;
  * it lies in BEDS, each a steep face and over it a ledge, here broad and there narrow;
  * it is cracked from head to foot by JOINTS, so each bed is blocks that stand out or back by
    themselves, with a sharp edge at the joint;
  * gullies run down it between buttresses, deepest at the foot, and die out under the head,
    where the masonry stands.

It is one skin, a grid of columns round the rock and rows up it, lit as one body and creased only
where it turns sharply. Its picture is the land's own cliff (the terrain's p3_rock_face), laid by
the metre round the rock and up it, so it meets itself and no face shows it anew. The vertex colour
takes the rest: the beds' own shades, damp in the gullies and joints, the tide, tufts on the broad
ledges. It is the surface `trim`; its head is turf, the surface `dressed`, in the picture of the
land's own high grass (aerial_upland). Their materials are assets/3D/buildings/town_kit/
rock_cliff.tres and turf_cliff.tres. The normal maps are the terrain's files; the colours are copies
beside the materials, for a building's colour picture is imported in another format than the terrain's.

  python3 tools/map3d/piers/rock.py         # writes the two colour pictures again; needs Pillow
"""
import math
import os

import numpy as np

import pier_parts as pp
from pier_parts import chance
from hand_house import near

D3 = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "assets", "3D")
PICTURES = {"p3_rock_face": "rock_cliff", "aerial_upland": "turf_cliff"}     # the terrain's: the copy's
PICTURE_M = 64.0              # metres to the rock's picture: 32 texels a metre
TURF_M = 60.0                 # and to the turf's
SLANT = 2                     # pictures it climbs on its way round: no patch of it stands twice at one height
CREASE = math.cos(math.radians(38.0))   # a sharper turn is an edge
LEAN = 0.12                   # metres a face runs outward for each metre down, at the least
SKIRT = 0.08                  # the share of the way in to the head that it draws in under the water
GRASS = np.array((0.62, 0.7, 0.42))
SOAK = 1.2                    # the lowest bed begins this far under the water: below it nothing shows


def along(outline, s):
    """The points of a closed outline (x, z) at the shares `s` of its length."""
    pts = np.array(list(outline) + [outline[0]], float)
    at = np.concatenate(([0.0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))))
    return np.column_stack([np.interp(np.asarray(s) % 1.0 * at[-1], at, pts[:, k]) for k in (0, 1)]), at[-1]


def wave(s, turns, *key):
    """A smooth line round the rock, -1 to 1, with `turns` places it goes through at random."""
    at = np.asarray(s) * turns
    i = np.floor(at).astype(int)
    f = at - i
    f = f * f * (3.0 - 2.0 * f)
    v = np.array([chance(k + 0.37, *key) for k in range(turns)]) * 2.0 - 1.0
    return v[i % turns] * (1.0 - f) + v[(i + 1) % turns] * f


def columns(length, block, seed):
    """Where the skin's columns stand, as shares of the way round, and which block each is of: two
    close together at every joint, one on each side of it, and a few across each block."""
    count = max(int(round(length / block)), 6)
    joints = np.cumsum([0.55 + 0.9 * chance(i, seed + 0.7) for i in range(count)])
    joints = np.concatenate(([0.0], joints / joints[-1]))
    lip = 0.45 / length
    at, own = [], []
    for i in range(count):
        a, b = joints[i] + lip, joints[i + 1] - lip
        n = max(int(round((b - a) * length / 3.4)), 1)
        for k in range(n + 1):
            at.append(a + (b - a) * k / n)
            own.append(i)
    return np.array(at), np.array(own), count


def facing(a, head):
    """For each point at the foot the head's point straight up the slope from it, on the same bearing from
    the rock's middle, and the way out from that middle."""
    edge = along(head, np.linspace(0.0, 1.0, 1440, endpoint=False))[0]
    mid = edge.mean(0)
    bearing = lambda p: np.arctan2(*(p - mid).T)
    off = np.abs((bearing(edge)[None, :] - bearing(a)[:, None] + np.pi) % (2.0 * np.pi) - np.pi)
    return edge[off.argmin(1)], (a - mid) / np.linalg.norm(a - mid, axis=1)[:, None]


def skin(foot, head, y0, y1, beds, block, bulk, cut, seed, box):
    """The rock's points [row, column] with, for each, how far it lies back in the rock (0 to 1), and each
    column's place round it and its block, each row's bed, and the way round the foot."""
    _, length = along(foot, [0.0])
    s, own, count = columns(length, block, seed)
    a = along(foot, s)[0]
    b, out = facing(a, head)
    gap = np.einsum("ij,ij->i", a - b, out)
    turns = max(int(round(length / 34.0)), 5)
    each = lambda *key: np.array([chance(i, *key) for i in range(count)])[own]      # one number a block
    # the gullies: narrow where the wave crosses 0, broad buttresses between
    gully = 1.0 - np.minimum(np.abs(wave(s, turns, seed + 1.1)) * 2.4, 1.0)
    swell = 0.5 + 0.5 * wave(s, turns * 2, seed + 2.3)
    low = pp.SEA - SOAK
    tops = [low] + [low + (y1 - low) * top for top, _ in beds]      # bed j lies between tops[j] and tops[j + 1]
    faces = 1.0 - SKIRT - sum(ledge for _, ledge in beds)           # what the faces lean in, all together

    def broad(j):
        """How much of its breadth the ledge on bed j has: here half, there half as much again."""
        return np.clip(1.0 + 0.8 * wave(s, turns, seed + 5.3, j), 0.45, 1.5)

    def lift(j):
        """No two blocks break off at one height: how far over tops[j] each does."""
        if j in (0, len(beds)):
            return np.zeros(len(s))
        ragged = np.array([chance(k, j, seed + 2.6) for k in range(len(s))]) - 0.5
        return (0.34 * (each(j, seed + 4.4) - 0.5) + 0.22 * wave(s, turns, seed + 7.7, j) + 0.1 * ragged) * min(2.0 * (tops[j] - tops[j - 1]), tops[j + 1] - tops[j])

    def inside(p):
        return np.clip(p, (box[0], box[2]), (box[1], box[3]))

    points, back, bed_of = [np.insert(inside(a), 1, y0, axis=1)], [np.zeros(len(s))], [0]
    drawn = np.full(len(s), SKIRT)                                  # how far in to the head it stands so far
    for j, (top, ledge) in enumerate(beds):
        last = j == len(beds) - 1
        under = tops[j] + lift(j) + 0.15
        over = tops[j + 1] + lift(j + 1) - (1.3 if last else 0.35)
        leans = faces * (tops[j + 1] - tops[j]) / (y1 - low)
        on = beds[j - 1][1] if j else 0.0                           # the ledge its foot stands back on
        for part, share in enumerate((0.0, 0.52, 1.0)):             # its foot, its face's middle, its edge
            y = under + (over - under) * share
            t = np.clip((y - low) / (y1 - low), 0.0, 1.0)
            into = 0.4 * swell + 0.45 * each(j, seed + 4.9) + 0.35 * each(seed + 2.2)
            into += 0.22 * (np.array([chance(k, 3 * j + part + 1, seed + 6.1) for k in range(len(s))]) - 0.5) - 0.3
            into *= 0.35 if j == 0 else 1.0                         # the waves wear the foot even
            into += 2.5 * gully * (0.45 + 0.55 * (1.0 - t))
            fade = np.minimum((1.0 - t) * 3.0 + 0.12, 1.0)          # under the head the rock keeps to its line
            lean = np.minimum(drawn + leans * share, 1.0)[:, None]
            p = inside(a * (1.0 - lean) + b * lean - out * (into * fade * bulk)[:, None])
            points.append(np.insert(p, 1, y, axis=1))
            back.append(np.clip(gully * (0.5 + 0.5 * (1.0 - t)) + (min(on * 2.0, 0.4) if part == 0 else 0.0), 0.0, 1.0))
            bed_of.append(j)
        drawn = np.minimum(drawn + leans + ledge * broad(j), 1.0)
    points.append(np.insert(inside(b), 1, y1 - 0.7 * each(seed + 3.8) - 0.35 * swell, axis=1))
    back.append(np.zeros(len(s)))
    bed_of.append(len(beds) - 1)
    points = np.array(points)
    # from the head down no row stands back under the one above it: a face leans, and a ledge has its
    # breadth; only the gullies are cut in deeper, `cut` metres behind the head's own line at the most
    reach = lambda r: np.einsum("ij,ij->i", points[r][:, (0, 2)], out)
    for r in range(len(points) - 2, 0, -1):
        ledge = beds[bed_of[r]][1] * 0.45 * gap if bed_of[r + 1] > bed_of[r] else 0.0
        short = np.maximum(reach(r + 1) + ledge + LEAN * (points[r + 1][:, 1] - points[r][:, 1]) - reach(r), 0.0)
        neck = reach(len(points) - 1) + LEAN * (y1 - points[r][:, 1]) - cut * gully - reach(r)
        short = np.minimum(np.maximum(short * (1.0 - 0.75 * gully), neck), np.maximum(reach(0) - reach(r), 0.0))
        points[r][:, (0, 2)] = inside(points[r][:, (0, 2)] + out * short[:, None])
    # its widest places touch its room's sides, for the table holds its size
    for axis, low_, high_ in ((0, box[0], None), (2, box[2], box[3])):
        v = points[..., axis]
        v *= np.where(v < 0.0, low_ / v.min(), high_ / v.max() if high_ else 1.0)
    return points, np.array(back), s, own, np.array(bed_of), length


def kept(rows, own):
    """The rows and the columns of the skin that this level keeps: all of them near by, from far the
    foot and the ledge of each bed at the two sides of each joint, from very far every other one."""
    r, first = np.arange(rows), np.flatnonzero(np.diff(own, prepend=-1))
    if near(1):
        return r, np.arange(len(own))
    ends = (r == 0) | (r == rows - 1)
    if near(2):
        return r[ends | ((r - 1) % 3 != 1)], np.unique(np.concatenate((first, first - 1)) % len(own))
    return r[ends | ((r - 1) % 6 == 0)], first[::2]


def lit(p, faces):
    """Each corner's normal: the mean of the faces round its point that turn from its own by less
    than a crease."""
    q = p[faces]
    n = np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0])
    size = np.linalg.norm(n, axis=1)
    unit = n / np.maximum(size, 1e-9)[:, None]
    round_ = [[] for _ in range(len(p))]
    for f, tri in enumerate(faces):
        for v in tri:
            round_[v].append(f)
    out = np.empty((len(faces), 3, 3))
    for f, tri in enumerate(faces):
        for c, v in enumerate(tri):
            by = np.array(round_[v])
            by = by[unit[by] @ unit[f] > CREASE]
            m = n[by].sum(0)
            out[f, c] = m / max(np.linalg.norm(m), 1e-9)
    return out


def fallen(points, box, keep_off, seed, many):
    """The blocks that lie at its foot, half in the water: in heaps, at the mouths of the gullies first.
    `points` is the skin, `keep_off` the outlines (x, z) of what stands in the water before the rock."""
    line, deep = points[1][:, (0, 2)], points[0][:, (0, 2)]
    out = deep - points[0][:, (0, 2)].mean(0)
    out /= np.linalg.norm(out, axis=1)[:, None]
    n = len(line)
    free = [k for k in range(n) if not any(within(line[k] + out[k] * r, o) for o in keep_off for r in (0.0, 4.0, 8.0))]
    reach = np.einsum("ij,ij->i", line, out)
    hollow = {k: np.mean([reach[(k + d) % n] for d in (-4, 4)]) - reach[k] for k in free}
    heaps = []
    for k in sorted(free, key=lambda k: -hollow[k]):
        if all(min((k - h) % n, (h - k) % n) > n * 0.07 for h in heaps):
            heaps.append(k)
    tris = []
    for i in range(many if heaps else 0):
        h = heaps[i % min(len(heaps), max(many // 3, 1))]
        k = (h + int(round((chance(i, seed + 1.9) - 0.5) * 7))) % n
        if k not in hollow:
            continue
        size = 1.5 + 2.4 * chance(i, seed + 2.7) ** 1.6
        x, z = line[k] + out[k] * (0.4 + 0.75 * size * chance(i, seed + 3.3))
        block = np.array(boulder((x, pp.SEA + size * (0.35 * chance(i, seed + 4.1) - 0.15), z), size, seed + 11.0 * i))
        for axis, low, high in ((0, *box[:2]), (2, *box[2:])):
            block[..., axis] += max(low - block[..., axis].min(), 0.0) + min(high - block[..., axis].max(), 0.0)
        tris.append(block)
    return np.array(tris).reshape(-1, 3, 3)


def within(p, outline):
    """Whether the point lies inside the closed outline."""
    inside, q = False, outline[-1]
    for r in outline:
        if (r[1] > p[1]) != (q[1] > p[1]) and p[0] < (q[0] - r[0]) * (p[1] - r[1]) / (q[1] - r[1]) + r[0]:
            inside = not inside
        q = r
    return inside


def boulder(at, size, seed):
    """A block broken off along its joints: a box with its corners knocked about, tipped over."""
    corner = np.array([(x, y, z) for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)], float)
    corner *= (1.0, 0.62 + 0.3 * chance(seed, 1.3), 0.7 + 0.3 * chance(seed, 2.3))
    corner *= 1.0 - 0.42 * np.array([[chance(seed, i, k + 3.3) for k in range(3)] for i in range(8)])
    for axis, most in ((0, 0.7), (2, 0.7), (1, 6.28)):
        q = (chance(seed, axis + 7.7) - 0.5) * most
        i, k = [m for m in range(3) if m != axis]
        corner[:, i], corner[:, k] = corner[:, i] * math.cos(q) - corner[:, k] * math.sin(q), corner[:, i] * math.sin(q) + corner[:, k] * math.cos(q)
    sides = ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3))
    return [corner[[s[0], *two]] * size + at for s in sides for two in (s[1:3], s[2:4])]


def rock(foot, head, y0, y1, box, beds, block=11.0, bulk=3.2, cut=4.0, seed=0, keep_off=(), blocks=0):
    """The whole rock, its two surfaces by kind. `beds`: for each from the lowest, how high its top lies (0 the
    water, 1 the head) and how much of the way in to the head the ledge on it takes; `block` metres from joint
    to joint, `bulk` metres its blocks and gullies stand in and out, `cut` metres a gully
    may cut in behind the head's line, `box`: x0, x1, z0, z1 it keeps within;
    `blocks` lie fallen at its foot, clear of the outlines `keep_off`."""
    points, back, s, own, bed_of, length = skin(foot, head, y0, y1, beds, block, bulk, cut, seed, box)
    lying = fallen(points, box, keep_off, seed, blocks if near(1) else blocks // 2 if near(2) else 0)
    up = np.concatenate(([0.0], np.cumsum(np.linalg.norm(np.diff(points, axis=0), axis=2).mean(1))))
    r, cols = kept(len(points), own)
    points, back, s, own, bed_of, up = points[r][:, cols], back[r][:, cols], s[cols], own[cols], bed_of[r], up[r]
    rows, n = points.shape[:2]
    across = length * 0.94                                  # the picture's way round, half up the rock
    turns = max(int(round(across / PICTURE_M)), 1)
    p = points.reshape(-1, 3)
    faces, uv = [], []
    turn = lambda corner: s[corner[1]] + (1.0 if corner[2] else 0.0)
    for j in range(rows - 1):
        for k in range(n):
            q = [(j, k, 0), (j, (k + 1) % n, k + 1 == n), (j + 1, (k + 1) % n, k + 1 == n), (j + 1, k, 0)]
            at = [p[a * n + b] for a, b, _ in q]
            # cut the short way, so that no thin sliver bridges a joint
            cut = np.linalg.norm(at[0] - at[2]) <= np.linalg.norm(at[1] - at[3])
            for tri in ((0, 1, 2), (0, 2, 3)) if cut else ((0, 1, 3), (1, 2, 3)):
                faces.append([q[c][0] * n + q[c][1] for c in tri])
                uv.append([(turn(q[c]) * turns, SLANT * turn(q[c]) - up[q[c][0]] / PICTURE_M) for c in tri])
    skin_faces = len(faces)
    # the head: a strip of turf inside its edge, then one lid
    top = (rows - 1) * n
    mid = points[-1].mean(0)
    ring = points[-1] + (mid - points[-1]) * 0.16
    ring[:, 1] = y1 + 0.25
    base = len(p)
    p = np.vstack((p, ring, [[mid[0], y1 + 0.5, mid[2]]]))
    flat = lambda i: (p[i, 0] / TURF_M, p[i, 2] / TURF_M)
    for k in range(n):
        m = (k + 1) % n
        for tri in ((top + k, top + m, base + m), (top + k, base + m, base + k), (base + k, base + m, base + n)):
            faces.append(list(tri))
            uv.append([flat(i) for i in tri])
    faces, uv = np.array(faces), np.array(uv)
    q = p[faces]
    n_ = np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0])
    if (n_[:, 1] * (q[:, :, 1].mean(1) > y1)).sum() < 0:    # the outline runs one way round: one answer for all
        faces, uv = faces[:, ::-1], uv[:, ::-1]
    size = np.linalg.norm(np.cross(p[faces][:, 1] - p[faces][:, 0], p[faces][:, 2] - p[faces][:, 0]), axis=1)
    turf = np.arange(len(faces)) >= skin_faces
    faces, uv, turf = faces[size > 1e-4], uv[size > 1e-4], turf[size > 1e-4]
    normals = lit(p, faces)
    out = dressed(p, faces, uv, normals, back, own, bed_of, n, rows, seed)
    if len(lying):
        out = {key: np.concatenate((rows_, more)) for (key, rows_), more in zip(out.items(), strewn(lying, seed))}
        turf = np.concatenate((turf, np.zeros(len(lying), bool)))
    part = lambda which: {key: np.array(rows_)[np.repeat(which, 3)].tolist() for key, rows_ in out.items()}
    return {"dressed": part(turf), "trim": part(~turf)}


def strewn(tris, seed):
    """The fallen blocks as p, n, uv, c, each side in the picture by the metre."""
    n = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    n /= np.linalg.norm(n, axis=1)[:, None]
    uv = np.empty((len(tris), 3, 2))
    c = np.ones((len(tris), 3, 4))
    for f, tri in enumerate(tris):
        i, k = [m for m in range(3) if m != np.argmax(np.abs(n[f]))]
        uv[f] = tri[:, (k, i) if i == 1 else (i, k)] * (1, -1) / PICTURE_M * 1.6 + chance(f // 12, seed + 5.9)
        shade = 0.72 + 0.24 * chance(f // 12, seed + 6.3)
        for v in range(3):
            c[f, v, :3] = pp.tide([shade] * 3, tri[v, 1])
    return tris.reshape(-1, 3), np.repeat(n, 3, axis=0), uv.reshape(-1, 2), c.reshape(-1, 4)


def dressed(p, faces, uv, normals, back, own, bed_of, n, rows, seed):
    """The surface with its colours: each corner's by its bed, its block, how deep it lies and how flat."""
    back = np.concatenate((back.reshape(-1), np.zeros(len(p) - rows * n)))
    c = np.empty((len(faces), 3, 4))
    for f, tri in enumerate(faces):
        for i, v in enumerate(tri):
            y, up = p[v, 1], normals[f, i, 1]
            shade, warm = 1.0, 0.0
            if v < rows * n:
                j, k = divmod(v, n)
                bed = bed_of[j]
                shade = 0.86 + 0.16 * chance(bed, seed + 8.1) + 0.12 * (chance(own[k], bed, seed + 8.7) - 0.5)
                warm = 0.05 * (chance(bed, seed + 9.3) - 0.5)
            shade *= 1.0 - 0.42 * back[v]
            rgb = np.array((shade * (1.0 + warm), shade, shade * (1.0 - warm)))
            wild = 0.5 + 0.5 * math.sin(p[v, 0] * 0.31 + 1.7 * math.sin(p[v, 2] * 0.23))
            if v >= rows * n or len(set(tri) - set(range((rows - 1) * n))) == 3:
                rgb = np.ones(3) * (0.92 + 0.16 * wild)     # the head's own turf, coloured by its picture
            else:                                           # and here and there a tuft on a broad ledge
                turf = min(max((up - 0.6 - 0.35 * wild) / 0.2, 0.0), 1.0) * min(max((y - pp.SEA - 8.0) / 8.0, 0.0), 1.0)
                rgb = rgb * (1.0 - turf) + GRASS * turf
            c[f, i, :3] = pp.tide(list(rgb), y)
            c[f, i, 3] = 1.0
    return {"p": p[faces].reshape(-1, 3).tolist(), "n": normals.reshape(-1, 3).tolist(), "uv": uv.reshape(-1, 2).tolist(), "c": c.reshape(-1, 4).tolist()}


def pictures():
    """The terrain's colours without the heights in their alpha, for the materials of the rock and its turf."""
    from PIL import Image
    for ground, name in PICTURES.items():
        picture = Image.open(os.path.join(D3, "terrain", "textures", ground + "_alb_ht.png")).convert("RGB")
        picture.save(os.path.join(D3, "buildings", "town_kit", name + ".jpg"), quality=88)


if __name__ == "__main__":
    pictures()
