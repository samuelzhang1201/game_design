"""The ground that is taken: roads as they are drawn, rivers, buildings.

One map, asked by everything the bake stands on the ground — landmarks, houses,
walls, piers, woods — so no two of them claim the same spot. Lines (a road, a
river) are courses with a half-width at each point; buildings are rectangles
turned by their yaw. Every distance is exact, in world metres, never read off
the bake's 20 m vertices.

A settlement's layout works in offsets from its own point: `at(x, z)` is the
same map read from there.

Map3DCampGround (scripts/map3d/map3d_camp_ground.gd) keeps the camps off the
same things while the game runs.
"""
import csv
import math

import numpy as np

ROAD, RIVER, BUILDING, SQUARE = "road", "river", "building", "square"
STREET = "street"   # a settlement's own streets and lanes (streets.csv), which are no country road
CELL_M = 64.0   # the look-up grid's cell
# routes.csv's groups that are drawn on the land, and the width each is drawn at
DRAWN_ROUTES = {"roads": "map3d_road_width_m", "trails": "map3d_trail_width_m"}


def axes(yaw_deg):
    """A footprint's two unit axes: the way its building faces, and across."""
    r = math.radians(yaw_deg)
    return (math.sin(r), math.cos(r)), (math.cos(r), -math.sin(r))


def rects_too_close(ax, az, ahalf, ayaw, bx, bz, bhalf, byaw, gap):
    """Oriented rectangle overlap: true when two footprints (centre, half
    extents, yaw in degrees) come closer than `gap` metres apart, tested by
    the separating axis theorem over each box's own two edge normals — a
    circle-distance bound is not tight enough for rotated rectangles (two
    boxes can sit closer, corner to corner, than the sum of their
    half-widths would suggest along an axis).

    `ahalf` / `bhalf` are (half_depth, half_width): half extents along the
    building's own FACING axis and across it. A scalar is accepted as a
    square, for a type with no depth."""
    aux, auz = axes(ayaw)
    bux, buz = axes(byaw)
    ad, aw = (ahalf, ahalf) if np.isscalar(ahalf) else ahalf
    bd, bw = (bhalf, bhalf) if np.isscalar(bhalf) else bhalf
    ad, aw = ad + gap * 0.5, aw + gap * 0.5
    bd, bw = bd + gap * 0.5, bw + gap * 0.5
    tx, tz = bx - ax, bz - az
    for lx, lz in (aux, auz, bux, buz):
        t = abs(tx * lx + tz * lz)
        ra = ad * abs(aux[0] * lx + aux[1] * lz) + aw * abs(auz[0] * lx + auz[1] * lz)
        rb = bd * abs(bux[0] * lx + bux[1] * lz) + bw * abs(buz[0] * lx + buz[1] * lz)
        if t > ra + rb:
            return False   # a separating axis: the two rectangles clear each other
    return True


def points_too_close(px, pz, bx, bz, bhalf, byaw, gap):
    """rects_too_close of rectangles with no size, unturned, at arrays of points."""
    axis = axes(byaw)
    tx, tz = bx - px, bz - pz
    g = gap * 0.5
    out = tx * tx + tz * tz <= (math.hypot(*bhalf) + gap) ** 2   # as clear() asks only what is near
    for lx, lz in ((0.0, 1.0), (1.0, 0.0)) + axis:
        rb = sum((h + g) * abs(ux * lx + uz * lz) for h, (ux, uz) in zip(bhalf, axis))
        out &= np.abs(tx * lx + tz * lz) <= g * (abs(lx) + abs(lz)) + rb
    return out


def _point_segment(px, pz, ax, az, bx, bz):
    """(distance, share along) of a point from a segment."""
    vx, vz = bx - ax, bz - az
    t = min(1.0, max(0.0, ((px - ax) * vx + (pz - az) * vz) / max(vx * vx + vz * vz, 1e-12)))
    return math.hypot(px - ax - t * vx, pz - az - t * vz), t


def rect_segment_m(x, z, half, yaw_deg, a, b):
    """Metres between a rectangle and a segment, 0 where they meet."""
    (fx, fz), (rx, rz) = axes(yaw_deg)
    hd, hw = half
    # the segment in the rectangle's own frame: (along its facing, across)
    au, av = (a[0] - x) * fx + (a[1] - z) * fz, (a[0] - x) * rx + (a[1] - z) * rz
    bu, bv = (b[0] - x) * fx + (b[1] - z) * fz, (b[0] - x) * rx + (b[1] - z) * rz
    lo, hi = 0.0, 1.0   # the share of the segment inside the box (Liang-Barsky)
    for p, d, h in ((au, bu - au, hd), (av, bv - av, hw)):
        if abs(d) < 1e-12:
            if abs(p) > h:
                lo = 2.0
            continue
        t0, t1 = sorted(((-h - p) / d, (h - p) / d))
        lo, hi = max(lo, t0), min(hi, t1)
    if lo <= hi:
        return 0.0
    out = min(math.hypot(max(abs(u) - hd, 0.0), max(abs(v) - hw, 0.0)) for u, v in ((au, av), (bu, bv)))
    for su in (-hd, hd):
        for sv in (-hw, hw):
            out = min(out, _point_segment(su, sv, au, av, bu, bv)[0])
    return out


class TakenGround:
    def __init__(self):
        self.__origin = (0.0, 0.0)
        self.__shapes = {}    # kind -> [(x, z, reach from there, shape)]
        self.__cells = {}     # kind -> {cell: [index into shapes]}
        self.__courses = {}   # kind -> [(points n x 2, half-widths n)]

    def at(self, x, z):
        """This same map, read and added to in offsets from (x, z)."""
        out = TakenGround()
        out.__origin = (self.__origin[0] + x, self.__origin[1] + z)
        out.__shapes, out.__cells, out.__courses = self.__shapes, self.__cells, self.__courses
        return out

    def add_line(self, kind, points, half):
        """A course: `half` metres of it either side, one number or one per point."""
        pts = np.asarray(points, np.float64) + self.__origin
        halfs = np.broadcast_to(np.asarray(half, np.float64), (len(pts),)).copy()
        self.__courses.setdefault(kind, []).append((pts, halfs))
        p, h = pts.tolist(), halfs.tolist()
        for a, b, ha, hb in zip(p, p[1:], h, h[1:]):
            # cut to cells' length, so a long straight does not fill a square of them
            n = max(int(math.ceil(math.hypot(b[0] - a[0], b[1] - a[1]) / CELL_M)), 1)
            for i in range(n):
                s, t = i / n, (i + 1) / n
                c = (a[0] + (b[0] - a[0]) * s, a[1] + (b[1] - a[1]) * s)
                d = (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
                wide = max(ha + (hb - ha) * s, ha + (hb - ha) * t)
                self.__add(kind, 0.5 * (c[0] + d[0]), 0.5 * (c[1] + d[1]),
                           0.5 * math.hypot(d[0] - c[0], d[1] - c[1]) + wide, ("line", c, d, wide))

    def add_rect(self, kind, x, z, half, yaw_deg):
        """A building: `half` = (half depth, half width) about its centre."""
        x, z = x + self.__origin[0], z + self.__origin[1]
        self.__add(kind, x, z, math.hypot(*half), ("rect", x, z, tuple(half), yaw_deg))

    def count(self, kind):
        """How many shapes of `kind` are taken."""
        return len(self.__shapes.get(kind, []))

    def shapes_from(self, kind, first):
        """The shapes of `kind` taken since count() was `first`, for add_shapes
        of the same map in another process."""
        return self.__shapes.get(kind, [])[first:]

    def add_shapes(self, kind, shapes):
        """Take what shapes_from gave."""
        for x, z, reach, shape in shapes:
            self.__add(kind, x, z, reach, shape)

    def __add(self, kind, x, z, reach, shape):
        shapes = self.__shapes.setdefault(kind, [])
        cells = self.__cells.setdefault(kind, {})
        for cell in self.__cells_of(x, z, reach):
            cells.setdefault(cell, []).append(len(shapes))
        shapes.append((x, z, reach, shape))

    @staticmethod
    def __cells_of(x, z, reach):
        for cz in range(int(math.floor((z - reach) / CELL_M)), int(math.floor((z + reach) / CELL_M)) + 1):
            for cx in range(int(math.floor((x - reach) / CELL_M)), int(math.floor((x + reach) / CELL_M)) + 1):
                yield cx, cz

    def __near(self, kind, x, z, reach):
        """The shapes of `kind` that may come within `reach` of world (x, z)."""
        shapes, cells = self.__shapes.get(kind, []), self.__cells.get(kind, {})
        seen = set()
        for cell in self.__cells_of(x, z, reach):
            for i in cells.get(cell, ()):
                if i in seen:
                    continue
                seen.add(i)
                sx, sz, sr, shape = shapes[i]
                if (sx - x) ** 2 + (sz - z) ** 2 <= (sr + reach) ** 2:
                    yield shape

    def __around(self, kind, x0, z0, x1, z1, reach):
        """The shapes of `kind`, as they are kept, that may come within `reach`
        of a box: by the cells it covers, or all of them where those are more."""
        shapes, cells = self.__shapes.get(kind, []), self.__cells.get(kind, {})
        cx0, cz0, cx1, cz1 = (int(math.floor(v / CELL_M)) for v in (x0 - reach, z0 - reach, x1 + reach, z1 + reach))
        if (cx1 - cx0 + 1) * (cz1 - cz0 + 1) > len(shapes):
            return shapes
        return [shapes[i] for i in sorted({i for cz in range(cz0, cz1 + 1) for cx in range(cx0, cx1 + 1)
                                           for i in cells.get((cx, cz), ())})]

    def clear(self, x, z, half, yaw_deg, gaps):
        """Whether a rectangle keeps `gaps` ({kind: metres}) from every taken
        thing of those kinds."""
        x, z = x + self.__origin[0], z + self.__origin[1]
        for kind, gap in gaps.items():
            for s in self.__near(kind, x, z, math.hypot(*half) + gap):
                if s[0] == "line":
                    if rect_segment_m(x, z, half, yaw_deg, s[1], s[2]) < s[3] + gap:
                        return False
                elif rects_too_close(x, z, half, yaw_deg, s[1], s[2], s[3], s[4], gap):
                    return False
        return True

    def open_points(self, points, gaps):
        """For each of `points` (n x 2) whether it keeps `gaps` from every taken
        thing: clear() of a rectangle with no size, for many spots at once."""
        p = np.asarray(points, np.float64).reshape(-1, 2) + self.__origin
        out = np.ones(len(p), bool)
        if not len(p):
            return out
        lo, hi = p.min(axis=0), p.max(axis=0)
        (x, z), reach = 0.5 * (lo + hi), 0.5 * math.hypot(*(hi - lo))
        for kind, gap in gaps.items():
            for s in self.__near(kind, float(x), float(z), reach + gap):
                q = p[out]
                if s[0] == "line":
                    a, v = np.array(s[1]), np.array(s[2]) - s[1]
                    t = np.clip(((q - a) @ v) / max(float(v @ v), 1e-12), 0.0, 1.0)
                    out[out] = np.hypot(*(q - a - t[:, None] * v).T) >= s[3] + gap
                else:
                    out[out] = ~points_too_close(q[:, 0], q[:, 1], s[1], s[2], s[3], s[4], gap)
        return out

    def bearing_to_line(self, kind, x, z, reach):
        """The way (degrees, as a yaw) from (x, z) to the nearest edge of a
        course of `kind`, or None with none within `reach`."""
        x, z = x + self.__origin[0], z + self.__origin[1]
        best, bearing = reach, None
        for s in self.__near(kind, x, z, reach):
            if s[0] != "line":
                continue
            (ax, az), (bx, bz) = s[1], s[2]
            d, t = _point_segment(x, z, ax, az, bx, bz)
            if d - s[3] < best:
                best = d - s[3]
                bearing = math.degrees(math.atan2(ax + (bx - ax) * t - x, az + (bz - az) * t - z))
        return bearing

    def courses_near(self, kind, x, z, reach, step):
        """The runs of every course of `kind` within `reach` of (x, z), a point
        every `step` metres or less: [([(x, z, bearing_deg)], half-width)]."""
        ox, oz = self.__origin
        c = np.array([x + ox, z + oz])
        out = []
        for pts, halfs in self.__courses.get(kind, []):
            if (pts.min(axis=0) > c + reach).any() or (pts.max(axis=0) < c - reach).any():
                continue
            run, wide = [], 0.0
            for a, b, ha, hb in zip(pts, pts[1:], halfs, halfs[1:]):
                if _point_segment(c[0], c[1], a[0], a[1], b[0], b[1])[0] > reach:
                    if len(run) > 1:
                        out.append((run, wide))
                    run, wide = [], 0.0
                    continue
                bearing = math.degrees(math.atan2(b[0] - a[0], b[1] - a[1]))
                n = max(int(math.ceil(math.hypot(*(b - a)) / step)), 1)
                for i in range(0 if not run else 1, n + 1):
                    p = a + (b - a) * (i / n)
                    if math.hypot(*(p - c)) <= reach:
                        run.append((float(p[0] - ox), float(p[1] - oz), bearing))
                        wide = max(wide, float(ha), float(hb))
                    elif run:
                        if len(run) > 1:
                            out.append((run, wide))
                        run, wide = [], 0.0
            if len(run) > 1:
                out.append((run, wide))
        return out

    def crossings(self, kind, a, b):
        """Where the segment from `a` to `b` crosses the middle of a course of
        `kind`: the shares along it, in order."""
        ax, az = a[0] + self.__origin[0], a[1] + self.__origin[1]
        rx, rz = b[0] - a[0], b[1] - a[1]
        out = set()
        for s in self.__near(kind, ax + 0.5 * rx, az + 0.5 * rz, 0.5 * math.hypot(rx, rz)):
            if s[0] != "line":
                continue
            sx, sz = s[2][0] - s[1][0], s[2][1] - s[1][1]
            den = rx * sz - rz * sx
            if abs(den) < 1e-9:
                continue
            t = ((s[1][0] - ax) * sz - (s[1][1] - az) * sx) / den
            u = ((s[1][0] - ax) * rz - (s[1][1] - az) * rx) / den
            if 0.0 <= t <= 1.0 and 0.0 <= u <= 1.0:
                out.add(t)
        return sorted(out)

    def distances(self, kind, points, reach):
        """For each of `points` (n x 2) the metres to the nearest edge of a
        thing of `kind`, 0 inside one and inf past `reach`."""
        p = np.asarray(points, np.float64).reshape(-1, 2) + self.__origin
        out = np.full(len(p), np.inf)
        if not len(p):
            return out
        cell = np.floor(p / CELL_M).astype(np.int64)
        lo = cell.min(axis=0)
        wide = int(cell[:, 0].max() - lo[0]) + 1
        key = (cell[:, 1] - lo[1]) * wide + (cell[:, 0] - lo[0])
        order = np.argsort(key, kind="stable")
        key = key[order]
        for sx, sz, sr, s in self.__around(kind, *p.min(axis=0).tolist(), *p.max(axis=0).tolist(), reach):
            r = sr + reach
            x0, x1 = (int(math.floor((sx + g * r) / CELL_M)) - int(lo[0]) for g in (-1, 1))
            z0, z1 = (int(math.floor((sz + g * r) / CELL_M)) - int(lo[1]) for g in (-1, 1))
            x0, x1 = max(x0, 0), min(x1, wide - 1)
            if x0 > x1:
                continue
            got = [order[np.searchsorted(key, z * wide + x0):np.searchsorted(key, z * wide + x1, side="right")]
                   for z in range(max(z0, 0), z1 + 1)]
            i = np.concatenate(got) if got else np.zeros(0, np.int64)
            if not len(i):
                continue
            q = p[i]
            if s[0] == "line":
                a, v = np.array(s[1]), np.array(s[2]) - s[1]
                t = np.clip(((q - a) @ v) / max(float(v @ v), 1e-12), 0.0, 1.0)
                d = np.hypot(*(q - a - t[:, None] * v).T) - s[3]
            else:
                f, w = axes(s[4])
                rel = q - (s[1], s[2])
                d = np.hypot(np.maximum(np.abs(rel @ np.array(f)) - s[3][0], 0.0),
                             np.maximum(np.abs(rel @ np.array(w)) - s[3][1], 0.0))
            out[i] = np.minimum(out[i], np.maximum(d, 0.0))
        out[out > reach] = np.inf
        return out


def smooth_open(pts, steps):
    """MapGeometry.smooth_open, the curve a river and a road are drawn on: a
    clamped uniform cubic B-spline, `steps` points per segment, the last point
    kept. The pack stores a course as a raw polyline whose corners read as
    kinks."""
    p = np.asarray(pts, dtype=np.float64)
    n = len(p)
    if n < 3 or steps < 1:
        return p
    t = np.arange(steps) / steps
    t2, t3 = t * t, t * t * t
    basis = np.stack([1 - 3 * t + 3 * t2 - t3, 4 - 6 * t2 + 3 * t3,
                      1 + 3 * t + 3 * t2 - 3 * t3, t3], axis=1) / 6.0   # (steps, 4)
    idx = np.clip(np.arange(-2, n - 1)[:, None] + np.arange(4)[None, :], 0, n - 1)  # (n+1, 4)
    out = np.einsum("sk,ikd->isd", basis, p[idx]).reshape(-1, 2)
    return np.vstack([out, p[-1:]])


def drawn_routes(path, origin, m_per_px, balance):
    """routes.csv's roads and trails as Map3DLayerRoads draws them: [(group,
    points n x 2 in world metres, half the drawn width)]."""
    out = []
    with open(path) as f:
        for r in csv.DictReader(f):
            if r["group"] not in DRAWN_ROUTES:
                continue
            pts = [tuple(float(v) for v in p.split()) for p in r["points"].split("|") if p.strip()]
            line = smooth_open(pts, int(balance["map_route_smoothing_steps"]))
            if len(line) >= 2:
                out.append((r["group"], line * m_per_px + np.asarray(origin),
                            0.5 * float(balance[DRAWN_ROUTES[r["group"]]])))
    return out


def add_ways(ground, routes, rivers):
    """Take the drawn routes (drawn_routes) and rivers.json's rivers."""
    for _group, line, half in routes:
        ground.add_line(ROAD, line, half)
    for river in rivers:
        p = np.array(river["points"], np.float64)
        if len(p) >= 2:
            ground.add_line(RIVER, p[:, :2], p[:, 3] * 0.5)


def drawn_half(row, types):
    """half_extents of a houses.csv row at the size it is drawn."""
    hd, hw = half_extents(types[row["type"]])
    sc = float(row.get("scale") or 1.0)
    return hd * sc, hw * sc * float(row.get("stretch") or 1.0)


def add_building(ground, row, types):
    """Take the ground a houses.csv row's building is drawn on."""
    ground.add_rect(BUILDING, float(row["x_m"]), float(row["z_m"]), drawn_half(row, types), float(row["yaw_deg"]))


def half_extents(row):
    """(half along the building's facing axis, half across it) for one type
    of data/screens/map3d/map3d_houses.csv. The mesh faces +Z and Map3DLayerHouses turns
    it about the vertical by the row's yaw, so the mesh's own Z span lies
    along `axes(yaw)`'s first axis and its X span along the second.

    `width_m` / `depth_m` are MEASURED off the built mesh (they are written
    by tools/map3d/scale_houses.py, like height_m); a table that carries
    neither falls back to the square of footprint_m."""
    w = float(row.get("width_m") or 0.0) or float(row["footprint_m"])
    d = float(row.get("depth_m") or 0.0) or float(row["footprint_m"])
    return 0.5 * d, 0.5 * w
