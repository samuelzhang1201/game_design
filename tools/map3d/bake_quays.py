"""The stone quays: where a town's own ground meets the sea or a river, inside its wall or without
one, its bank is a wall along the water (docs/design/ART_DIRECTION.md). bake_world.settle asks here
for each town's line, raises the ground behind it (raise_ground), keeps its walk free (keep_walk) and
writes quays.csv (table): one stage a row, burg_code, top_m (its walk's height), points ("x z y|x z y",
metres from the settlement's point, y the water's height there; the water on the right of the way)
and gaps ("kind middle length|...", metres along the line: `pier` where a pier meets the quay,
`steps` where a flight goes down to the water). Rules: data/screens/map3d/map3d_bake.csv's quay_*.
"""
import math

import numpy as np

from taken_ground import ROAD, TakenGround, drawn_half

GRID_M = 4.0       # the water round a town is looked at this finely
WALLS = ("wall", "wall_gate")
AFLOAT = ("cog", "fishing_boat", "pier", "pier_cliff", "pier_stair")
GROUPS = ("town", "city", "capital")   # a village keeps its natural bank
WALK_M = 14.0      # the paved walk behind the quay's face (Map3DQuays.WALK_M)
SAMPLE_M = 5.0     # the ground behind a quay is fitted at spots this far apart
DIG_M = 9.0        # no bed is dug deeper than this for a quay's face, nor a bank deeper than this under the water
PAVED_M = 0.08     # the paving lies this far under the walk's edge (Map3DQuays.__profile)
CLEAR_M = 0.2      # the ground stays this far under the paving, and under the water before the face


class Water:
    """Where the water round one town lies: 1 on it, 0 on land, eased between."""

    def __init__(self, box, height, corner, vertex_m, sea_y, rivers, rules):
        self.x0, self.z0, self.sea_y = box[0], box[1], sea_y
        nx, nz = (int((box[i + 2] - box[i]) / GRID_M) + 1 for i in (0, 1))
        xs, zs = self.x0 + np.arange(nx) * GRID_M, self.z0 + np.arange(nz) * GRID_M
        gx, gz = np.meshgrid((xs - corner[0]) / vertex_m, (zs - corner[1]) / vertex_m)
        ix = np.clip(gx.astype(int), 0, height.shape[1] - 2)
        iz = np.clip(gz.astype(int), 0, height.shape[0] - 2)
        fx, fz = gx - ix, gz - iz
        ground = (height[iz, ix] * (1 - fx) + height[iz, ix + 1] * fx) * (1 - fz) \
            + (height[iz + 1, ix] * (1 - fx) + height[iz + 1, ix + 1] * fx) * fz
        self.ground = ground
        wet = ground <= sea_y + 0.05
        self.level = np.full(wet.shape, sea_y)
        px, pz = np.meshgrid(xs, zs)
        near = np.full(wet.shape, np.inf)
        for r in rivers:
            p = np.asarray(r["points"], float)
            if p[:, 0].max() < xs[0] - 100 or p[:, 0].min() > xs[-1] + 100 or \
                    p[:, 1].max() < zs[0] - 100 or p[:, 1].min() > zs[-1] + 100:
                continue
            for a, b in zip(p[:-1], p[1:]):
                if min(a[0], b[0]) > xs[-1] + 100 or max(a[0], b[0]) < xs[0] - 100 or \
                        min(a[1], b[1]) > zs[-1] + 100 or max(a[1], b[1]) < zs[0] - 100:
                    continue
                dx, dz = b[0] - a[0], b[1] - a[1]
                t = np.clip(((px - a[0]) * dx + (pz - a[1]) * dz) / max(dx * dx + dz * dz, 1e-9), 0, 1)
                wide = a[3] + t * (b[3] - a[3])
                d = np.hypot(px - a[0] - t * dx, pz - a[1] - t * dz) - 0.5 * wide
                d += np.minimum(rules["quay_river_in"] * wide, rules["quay_river_in_max_m"])
                closer = d < near
                near = np.where(closer, d, near)
                self.level = np.where(closer & (d < 30.0) & ~wet, a[2] + t * (b[2] - a[2]), self.level)
        soft = (wet | (near <= 0.0)).astype(float)
        self.wet = soft > 0.5
        r = max(int(round(rules["quay_ease_m"] / GRID_M)), 1)
        kernel = np.ones(2 * r + 1) / (2 * r + 1)
        for _ in range(2):
            for axis in (0, 1):
                pad = [(r, r) if i == axis else (0, 0) for i in (0, 1)]
                soft = np.apply_along_axis(np.convolve, axis, np.pad(soft, pad, mode="edge"), kernel, "valid")
        self.soft = soft

    def cell(self, x, z):
        return (int(np.clip(round((z - self.z0) / GRID_M), 0, self.wet.shape[0] - 1)),
                int(np.clip(round((x - self.x0) / GRID_M), 0, self.wet.shape[1] - 1)))

    def shores(self):
        """The lines between land and water, the water on the right of the way."""
        s = self.soft - 0.5
        joined = {}

        def cut(a, b):
            (i, j), (m, n) = a, b
            t = s[i, j] / (s[i, j] - s[m, n])
            return (self.x0 + (j + t * (n - j)) * GRID_M, self.z0 + (i + t * (m - i)) * GRID_M)
        for i, j in zip(*np.nonzero((np.minimum.reduce([s[:-1, :-1], s[1:, :-1], s[:-1, 1:], s[1:, 1:]]) < 0)
                                    & (np.maximum.reduce([s[:-1, :-1], s[1:, :-1], s[:-1, 1:], s[1:, 1:]]) >= 0))):
            ring = [(i, j), (i, j + 1), (i + 1, j + 1), (i + 1, j)]
            # each crossing on its own grid edge, named so that the next cell finds it
            into, out = [], []
            for a, b in zip(ring, ring[1:] + ring[:1]):
                if (s[a] >= 0) != (s[b] >= 0):
                    (out if s[a] >= 0 else into).append((tuple(sorted((a, b))), cut(a, b)))
            for a, b in zip(into, out):
                joined[b[0]] = (a[0], b[1])
                joined.setdefault(a[0], (None, a[1]))
        lines, heads = [], set(joined) - {v[0] for v in joined.values()}
        left = dict(joined)
        for head in sorted(heads) + sorted(joined):
            line = []
            while head in left:
                head, p = left.pop(head)
                line.append(p)
            if len(line) > 1:
                lines.append(np.asarray(line))
        for k, line in enumerate(lines):
            m = len(line) // 2
            d = line[m] - line[m - 1]
            d /= max(np.hypot(*d), 1e-9)
            right = np.array([-d[1], d[0]]) * GRID_M   # x east, z south; a near look, for a narrow river's far bank is close
            if self.soft[self.cell(*(line[m] + right))] < self.soft[self.cell(*(line[m] - right))]:
                lines[k] = line[::-1]
        return lines


def _apart(p, a, b):
    d = b - a
    t = np.clip(np.dot(p - a, d) / max(np.dot(d, d), 1e-9), 0, 1)
    return float(np.hypot(*(p - a - t * d)))


def _simple(line, tol):
    """`line` with no more points than keep it within `tol` metres."""
    if len(line) < 3:
        return line
    far = [_apart(p, line[0], line[-1]) for p in line]
    k = int(np.argmax(far))
    if far[k] <= tol:
        return line[[0, -1]]
    return np.vstack([_simple(line[:k + 1], tol)[:-1], _simple(line[k:], tol)])


def _cross(a, b, c, d):
    def side(p, q, r):
        return (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])
    return side(a, b, c) * side(a, b, d) < 0 and side(c, d, a) * side(c, d, b) < 0


def quays(rows, water, rules, wall_m):
    """The stages of one town's quays: [(top, points (x, z, the water's height))]. `rows`: its houses.csv rows."""
    homes = np.array([(r["x_m"], r["z_m"]) for r in rows if not r["type"].startswith("wall") and r["type"] not in AFLOAT])
    walls = []
    for r in rows:
        if r["type"] in WALLS:
            yaw, half = math.radians(r["yaw_deg"]), 0.5 * wall_m * r["stretch"]
            along = np.array((math.cos(yaw), -math.sin(yaw))) * half
            at = np.array((r["x_m"], r["z_m"]))
            walls.append((at - along, at + along))
    reach, out = rules["quay_reach_m"], []

    def fronts(p):
        """Whether a building of this bank, on this side of the wall, stands behind `p`."""
        far = np.hypot(*(homes - p).T)
        for k in np.argsort(far)[:6]:
            if far[k] > reach:
                return False
            way = homes[k] - p
            if any(water.wet[water.cell(*(p + way * t))] for t in np.arange(12.0, far[k], GRID_M) / far[k]):
                continue
            if not any(_cross(p, homes[k], a, b) for a, b in walls):
                return True
        return False

    for line in water.shores():
        far = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(line, axis=0).T))])
        n = max(int(far[-1] / 6.0), 1)
        at = np.linspace(0, far[-1], n + 1)
        line = np.stack([np.interp(at, far, line[:, c]) for c in (0, 1)], axis=1)
        built = np.array([fronts(p) for p in line])
        ahead = np.gradient(line, axis=0)
        inland = line + np.stack([ahead[:, 1], -ahead[:, 0]], axis=1) / np.maximum(np.hypot(*ahead.T), 1e-9)[:, None] * 14.0
        hangs = np.array([water.level[water.cell(*p)] - water.ground[water.cell(*q)] > rules["quay_hang_m"] for p, q in zip(line, inland)])
        if (built & hangs).any():
            print("bake_quays: %s: the water stands over the bank along %.0f m; no quay there" % (rows[0]["burg_code"], 6.0 * (built & hangs).sum()))
        built &= ~hangs

        def runs(mask):
            edge = np.flatnonzero(np.diff(np.concatenate([[0], mask.astype(int), [0]])))
            return list(zip(edge[::2], edge[1::2]))
        for a, b in runs(~built):
            if a > 0 and b < len(line) and (b - a) * 6.0 < rules["quay_gap_m"]:
                built[a:b] = ~hangs[a:b]
        for a, b in runs(built.copy()):
            if (b - a) * 6.0 < rules["quay_min_m"]:
                continue
            # on to where the wall comes down to the water
            for step in (-1, 1):
                end = a if step < 0 else b - 1
                for k in range(1, int(rules["quay_end_m"] / 6.0)):
                    q = end + step * k
                    if not 0 <= q < len(line):
                        break
                    if any(_apart(line[q], *w) < 9.0 for w in walls):
                        a, b = (q, b) if step < 0 else (a, q + 1)
                        break
            part = line[a:b]
            level = np.array([water.level[water.cell(*p)] for p in part])
            # one level walk as long as the water under it falls no more than quay_fall_m
            starts = [0]
            for i in range(1, len(part)):
                own = level[starts[-1]:i + 1]
                if own.max() - own.min() > rules["quay_fall_m"]:
                    starts.append(i - 1)
            for i, j in zip(starts, starts[1:] + [len(part) - 1]):
                if j <= i:
                    continue
                course = rules["quay_course_m"]
                top = water.sea_y + math.ceil((level[i:j + 1].max() - water.sea_y) / course - 0.1) * course + rules["quay_high_m"]
                run = _simple(part[i:j + 1], rules["quay_bend_m"])
                out.append((top, np.column_stack([run, [water.level[water.cell(*p)] for p in run]])))
    return out


def town_water(rows, height, corner, vertex_m, rivers, rules):
    """The Water round a town's `rows` (world metres)."""
    xs, zs = [r["x_m"] for r in rows], [r["z_m"] for r in rows]
    box = (min(xs) - 160, min(zs) - 160, max(xs) + 160, max(zs) + 160)
    wide = [r for r in rivers if max(p[3] for p in r["points"]) >= rules["quay_river_m"]]
    return Water(box, height, corner, vertex_m, rules["sea_y_m"], wide, rules)


def beside(points, stages):
    """For each of `points` (n x 2) the nearest quay: (metres behind its face, less than 0 over the
    water; metres past its end, 0 beside it; its top; its water)."""
    p = np.asarray(points, float)
    best, side, past, top, level = (np.full(len(p), v) for v in (np.inf, 0.0, 0.0, 0.0, 0.0))
    for high, line in stages:
        for i, (a, b) in enumerate(zip(line[:-1], line[1:])):
            v = b[:2] - a[:2]
            long = max(float(np.hypot(*v)), 1e-9)
            v = v / long
            rel = p - a[:2]
            along, off = rel @ v, rel @ np.array([v[1], -v[0]])   # x east, z south: the land on the left
            t = np.clip(along, 0.0, long)
            d = np.hypot(along - t, off)
            # at a corner both stretches are as near: the one that sees the point squarer has its side
            won = (d < best - 1e-6) | ((d < best + 1e-6) & (np.abs(off) > np.abs(side)))
            best = np.where(won, d, best)
            side = np.where(won, off, side)
            over = np.maximum(-along if i == 0 else 0.0, along - long if i == len(line) - 2 else 0.0)
            past = np.where(won, np.maximum(over, 0.0), past)
            top = np.where(won, high, top)
            level = np.where(won, a[2] + (b[2] - a[2]) * t / long, level)
    return np.where(side < 0, -best, best), past, top, level


def _outs(line):
    """At each point of a quay's line the way out over the water, so long that both stretches keep
    their breadth round the bend (Map3DQuays.__outs)."""
    way = np.diff(line[:, :2], axis=0)
    way = way / np.maximum(np.hypot(*way.T), 1e-9)[:, None]
    before, after = np.vstack([way[:1], way]), np.vstack([way, way[-1:]])
    middle = before + after
    middle = middle / np.maximum(np.hypot(*middle.T), 1e-9)[:, None]
    return np.stack([-middle[:, 1], middle[:, 0]], axis=1) / np.maximum((middle * before).sum(axis=1), 0.5)[:, None]


def strip(line, first, last, step):
    """Spots at most `step` metres apart along a quay, from `first` to `last` metres behind its face
    (less than 0: over the water): (points n x 2, metres behind the face, the water's height)."""
    out, spots, deep, level = _outs(line), [], [], []
    for a, b, oa, ob in zip(line[:-1], line[1:], out[:-1], out[1:]):
        along = np.linspace(0.0, 1.0, int(np.hypot(*(b - a)[:2]) / step) + 2)
        t, d = (m.ravel() for m in np.meshgrid(along, np.append(np.arange(first, last, step), last)))
        spots.append((a[:2] - oa * d[:, None]) * (1.0 - t)[:, None] + (b[:2] - ob * d[:, None]) * t[:, None])
        deep.append(d)
        level.append(a[2] * (1.0 - t) + b[2] * t)
    return np.vstack(spots), np.concatenate(deep), np.concatenate(level)


def _limits(stages, open_water, corner, vertex_m, nx, ny):
    """What the ground may not rise over: under a walk its paving, before a face the water, and on the
    `open_water` (points, heights) past a quay's end what it has there. -> (the three
    vertices of the triangle each spot lies in, their shares, the height), each spot twice, for the
    terrain cuts its squares one way or the other. `corner`: the grid's (nx x ny vertices)."""
    spots, most = [open_water[0]], [open_water[1]]
    for top, line in stages:
        at, d, level = strip(line, -3.0, WALK_M - CLEAR_M, 2.0)
        spots.append(at)
        most.append(np.where(d >= 0.0, top - PAVED_M, level) - CLEAR_M)
    gx, gz = ((np.vstack(spots) - corner) / vertex_m).T
    i, j = np.clip(gx.astype(int), 0, nx - 2), np.clip(gz.astype(int), 0, ny - 2)
    u, v = gx - i, gz - j
    a = j * nx + i
    near, right = u + v <= 1.0, u >= v
    corners = np.hstack([np.stack([np.where(near, a, a + nx + 1), a + 1, a + nx]),
                         np.stack([a, np.where(right, a + 1, a + nx), a + nx + 1])])
    share = np.hstack([np.stack([np.abs(1.0 - u - v), np.where(near, u, 1.0 - v), np.where(near, v, 1.0 - u)]),
                       np.stack([1.0 - np.maximum(u, v), np.abs(u - v), np.minimum(u, v)])])
    return corners, share, np.tile(np.concatenate(most), 2)


def _press(h, limits, floor, rounds):
    """The vertices of `h` pressed down, in place, until no triangle stands over its limit."""
    corners, share, most = limits
    whole = (share * share).sum(axis=0)
    for _ in range(rounds):
        over = (h[corners] * share).sum(axis=0) - most
        bad = over > 0.01
        if not bad.any():
            return
        down = np.zeros_like(h)
        np.maximum.at(down, corners[:, bad].ravel(), (over[bad] * share[:, bad] / whole[bad]).ravel())
        np.maximum(h - down, floor, out=h)


def raise_ground(height, corner, vertex_m, stages, water, rules):
    """The ground behind a town's quays brought up, or cut down, to their walks, in place: level
    with the walk at its back edge and the land's own height quay_ground_m further on. The vertices
    stand wider apart than a walk is deep, so they are fitted to spots SAMPLE_M apart, and pressed
    down wherever a triangle would come up through the paving or out of the water before the face
    (_limits): behind a walk the ground may then lie lower than it, never on it.
    -> the box of vertices touched (y0, y1, x0, x1)."""
    pts = np.vstack([line[:, :2] for _top, line in stages])
    ease = rules["quay_ground_m"]
    lo = np.floor((pts.min(axis=0) - corner - WALK_M - ease - 40.0) / vertex_m).astype(int)
    hi = np.ceil((pts.max(axis=0) - corner + WALK_M + ease + 40.0) / vertex_m).astype(int) + 1
    x0, y0 = np.maximum(lo, 0)
    x1, y1 = min(hi[0], height.shape[1]), min(hi[1], height.shape[0])
    part = height[y0:y1, x0:x1].astype(float)
    nx, ny = x1 - x0, y1 - y0
    own_corner = np.array([corner[0] + x0 * vertex_m, corner[1] + y0 * vertex_m])
    gx, gz = np.meshgrid(np.arange(0.5 * SAMPLE_M, (nx - 1) * vertex_m, SAMPLE_M), np.arange(0.5 * SAMPLE_M, (ny - 1) * vertex_m, SAMPLE_M))
    at = np.stack([gx.ravel(), gz.ravel()], axis=1) + own_corner
    d, past, top, level = beside(at, stages)
    near = np.abs(d) < WALK_M + ease + 40.0
    at, d, past, top, level = at[near], d[near], past[near], top[near], level[near]
    fx, fz = ((at - own_corner) / vertex_m).T
    ix, iz = np.minimum(fx.astype(int), nx - 2), np.minimum(fz.astype(int), ny - 2)
    fx, fz = fx - ix, fz - iz
    corners = np.stack([iz * nx + ix, iz * nx + ix + 1, (iz + 1) * nx + ix, (iz + 1) * nx + ix + 1])
    share = np.stack([(1 - fx) * (1 - fz), fx * (1 - fz), (1 - fx) * fz, fx * fz])
    h = part.ravel().copy()
    own = (h[corners] * share).sum(axis=0)
    row = np.clip(((at[:, 1] - water.z0) / GRID_M).round().astype(int), 0, water.wet.shape[0] - 1)
    col = np.clip(((at[:, 0] - water.x0) / GRID_M).round().astype(int), 0, water.wet.shape[1] - 1)
    wet = water.wet[row, col] & (d < 3.0)
    here = past <= 0.0
    t = np.clip((d - WALK_M) / ease, 0.0, 1.0)
    t = t * t * (3.0 - 2.0 * t)
    aim = np.where(here & (d >= WALK_M - 1.0), (top - 0.12) * (1.0 - t) + own * t, own)
    under = here & (d >= 0.0) & (d < WALK_M - 1.0)
    front = here & (d < 0.0) & ((d > -3.0) | (wet & (d > -20.0)))
    aim = np.where(under, top - 0.6, np.where(front, level - 0.5, aim))
    # a spot under the walk or before the face has only to stay low enough
    weight = np.where(under, 4.0, np.where(front, 12.0, np.where(here, 1.0, 0.4)))
    weight = np.where(wet & ~front, 0.1, weight)
    down = under | front
    total = np.bincount(corners.ravel(), (share * weight).ravel(), nx * ny)
    seen = total > 1e-9
    vx, vz = np.meshgrid(np.arange(nx) * vertex_m, np.arange(ny) * vertex_m)
    by = beside(np.stack([vx.ravel(), vz.ravel()], axis=1) + own_corner, stages)[3]   # the water of the quay each vertex is by
    floor = np.minimum(part.ravel(), by) - DIG_M
    bare = water.wet[row, col] & ~here
    limits = _limits(stages, (at[bare], np.maximum(own, level - CLEAR_M)[bare]), own_corner, vertex_m, nx, ny)
    for _ in range(5):
        for _ in range(60):
            now = (h[corners] * share).sum(axis=0)
            off = np.where(down, np.minimum(aim - now, 0.0), aim - now)
            # what the vertices leave open under the walk leans to its height
            off = np.where(under & (off == 0.0), 0.01 * (aim - now), off)
            h[seen] += (np.bincount(corners.ravel(), (share * weight * off).ravel(), nx * ny)[seen] / total[seen])
            np.maximum(h, floor, out=h)
        _press(h, limits, floor, 400)
    height[y0:y1, x0:x1] = h.reshape(ny, nx)
    return y0, y1, x0, x1


def keep_walk(ground, stages):
    """The walks taken as ways, so that nothing is built on them. Rectangles and not a course: a
    road's course would become a main street and get a gate in the town wall."""
    for _top, line in stages:
        for a, b in zip(line[:-1], line[1:]):
            v = b[:2] - a[:2]
            long = float(np.hypot(*v))
            if long < 1e-6:
                continue
            land = np.array([v[1], -v[0]]) / long
            mid = 0.5 * (a[:2] + b[:2]) + land * WALK_M * 0.5
            ground.add_rect(ROAD, float(mid[0]), float(mid[1]), (WALK_M * 0.5, 0.5 * long), math.degrees(math.atan2(land[0], land[1])))


def off_walk(rows, stages, x, z, types):
    """`rows` (in offsets from (x, z)) without the houses that stand on a walk."""
    ground = TakenGround()
    keep_walk(ground, stages)
    return [r for r in rows if types[r["type"]]["role"] not in ("house", "barn")
            or ground.clear(x + r["x_m"], z + r["z_m"], drawn_half(r, types), r["yaw_deg"], {ROAD: 0.0})]


def face_at(stages, x, z, reach):
    """The spot of a quay's face nearest (x, z), within `reach` and off its ends, and the way out
    over the water there: (x, z, out x, out z), or None."""
    best, out = reach, None
    for _top, line in stages:
        far = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(line[:, :2], axis=0).T))])
        for s in np.arange(12.0, far[-1] - 12.0, 2.0):
            p, before, after = (np.array([np.interp(q, far, line[:, c]) for c in (0, 1)]) for q in (s, s - 7.0, s + 7.0))
            d = math.hypot(p[0] - x, p[1] - z)
            if d < best:
                v = (after - before) / max(np.hypot(*(after - before)), 1e-9)
                best, out = d, (float(p[0]), float(p[1]), float(-v[1]), float(v[0]))
    return out


def table(code, stages, piers, x, z, rules):
    """The rows of quays.csv of one town at (x, z); `piers`: [(landward end x, z, breadth)]. All in
    world metres but what is written."""
    out = []
    for top, line in stages:
        far = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(line[:, :2], axis=0).T))])
        gaps = []
        for px, pz, wide in piers:
            at = np.arange(0.0, far[-1], 1.0)
            d = np.hypot(np.interp(at, far, line[:, 0]) - px, np.interp(at, far, line[:, 1]) - pz)
            k = int(d.argmin())
            if d[k] < 6.0 and 0.5 * wide + 2.0 < at[k] < far[-1] - 0.5 * wide - 2.0:
                gaps.append(("pier", float(at[k]), wide))
        long, free = rules["quay_steps_m"], []
        for a, b in zip(far[:-1], far[1:]):   # on a straight stretch, clear of the piers and their ships
            s = 0.5 * (a + b)
            if b - a >= long + 4.0 and all(abs(s - g[1]) > rules["quay_steps_pier_m"] for g in gaps):
                free.append(float(s))
        last = -math.inf
        for s in free:
            if s - last >= rules["quay_steps_every_m"]:
                gaps.append(("steps", s, long))
                last = s
        out.append({"burg_code": code, "top_m": "%.2f" % top,
                    "points": "|".join("%.1f %.1f %.2f" % (p[0] - x, p[1] - z, p[2]) for p in line),
                    "gaps": "|".join("%s %.1f %.1f" % g for g in sorted(gaps, key=lambda g: g[1]))})
    return out
