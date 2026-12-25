"""What stands in a 3D map settlement beside its plan (bake_streets.py): which type a
plot takes, its variants, the landmark's terrace, the wall, a port's pier and ships.

Pure: given a burg, the tuning rules, the type table and the bake's own
vertex-resolution masks, it returns rows with their offsets from the burg's point in
metres. It never touches the world frame, never reads a file and never draws —
bake_world.py adds the world origin and writes the CSV. Roads, rivers and other
buildings are asked of one map, taken_ground.TakenGround, in offsets from the burg's
point.
"""
import bisect
import hashlib
import math
import statistics

import numpy as np
from scipy import ndimage

import bake_quays
import taken_ground
from taken_ground import BUILDING, RIVER, ROAD, axes as _axes, half_extents

VERTEX_M = 20.0          # Terrain3D vertex_spacing, as bake_world.py
GROUP_ORDER = ["village", "fort", "town", "city", "capital"]


def _seed(code):
    """A stable 64-bit seed per burg: the same village every re-bake, and a
    different one per burg. Python's hash() is salted per process, so it
    cannot be used."""
    return int.from_bytes(hashlib.blake2b(code.encode("utf-8"), digest_size=8).digest(), "big")


def _group_allows(group, min_group):
    try:
        return GROUP_ORDER.index(group) >= GROUP_ORDER.index(min_group)
    except ValueError:
        return min_group == "village"


def landmark_height_scale(row, rules):
    """A landmark's height over its model's: its row's own `landmark_height_scale`
    (1.0, the proportion it was modelled in: stretched upright its towers read
    thin and false), house_height_max where the row names none."""
    own = str(row.get("landmark_height_scale", "") or "").strip()
    return float(own) if own else float(rules["house_height_max"])


def _pick(rng, types, role, group, quarter, tables=None):
    """One type of this role that a settlement of this `group` builds in a `quarter`
    (a column of map3d_quarters.csv), by its share there; None where it has none.
    `tables` ({} to begin with) keeps the shares between the draws of one settlement."""
    if tables is None:
        tables = {}
    if (role, quarter) not in tables:
        tables[(role, quarter)] = _shares(types, role, group, quarter)
    keys, upto = tables[(role, quarter)]
    return keys[bisect.bisect_right(upto, rng.random())] if keys else None


def _shares(types, role, group, quarter):
    """(the types of `role` this group draws from, each one's running share): see _pick."""
    keys, ws = [], []
    for k in sorted(types):
        r = types[k]
        w = float(r.get("in", {}).get(quarter, 0.0))
        if r["role"] == role and w > 0.0 and _group_allows(group, r["min_group"]):
            keys.append(k)
            ws.append(w)
    w = np.array(ws, dtype=np.float64)
    upto = np.cumsum(w / w.sum()) if keys else w
    return keys, (upto / upto[-1]).tolist() if keys else []


def palette_of(code, salt, palettes):
    """Which of `palettes` colour palettes a settlement wears: a stable hash
    of its code, `salt` apart for the wall and the roof."""
    return _seed("%s|%s" % (code, salt)) % max(int(palettes), 1)


def assign_variants(rows, code, rules, types, people=None):
    """Give every row of one settlement its `wall` and `roof` tint index
    so that its houses do not repeat: the settlement wears one
    wall palette (palette_of) and the roof palette of its `people` (their number; a
    hash of its code without one),
    each house a colour of those, and no house takes the (type, wall, roof) of another within
    `house_variant_clear_m` while another pair of the palette is free.
    Deterministic from the burg's code and the rows' order. Positions are in
    metres in any one frame."""
    pw, sw = int(rules.get("house_wall_palettes", 1)), int(rules.get("house_wall_palette_size", 1))
    pr, sr = int(rules.get("house_roof_palettes", 1)), int(rules.get("house_roof_palette_size", 1))
    if pw * sw <= 1 and pr * sr <= 1:
        return rows
    clear = float(rules.get("house_variant_clear_m", 0.0))
    wall0 = palette_of(code, "wall", pw) * sw
    roof0 = (palette_of(code, "roof", pr) if people is None else people % max(pr, 1)) * sr
    rng = np.random.default_rng(_seed(code + "|variants"))
    pairs = [(wall0 + a, roof0 + b) for a in range(sw) for b in range(sr)]
    placed = []   # (x, z, type, wall, roof)
    for r in rows:
        if types.get(r["type"], {}).get("role") not in ("house", "barn", "landmark"):
            continue
        near = {(t, w, f) for x, z, t, w, f in placed
                if math.hypot(x - r["x_m"], z - r["z_m"]) < clear}
        free = [p for p in pairs if (r["type"], p[0], p[1]) not in near]
        w, f = (free or pairs)[int(rng.integers(len(free or pairs)))]
        r["wall"], r["roof"] = w, f
        placed.append((r["x_m"], r["z_m"], r["type"], w, f))
    return rows


def identical_neighbours(rows, clear):
    """Pairs of rows of one settlement with the same type, wall and roof
    within `clear` metres (what assign_variants avoids)."""
    out = []
    for i, a in enumerate(rows):
        for b in rows[i + 1:]:
            if a.get("wall") is None or a["type"] != b["type"]:
                continue
            if (a["wall"], a["roof"]) == (b["wall"], b["roof"]) \
                    and math.hypot(a["x_m"] - b["x_m"], a["z_m"] - b["z_m"]) < clear:
                out.append((a, b))
    return out


def _pick_landmark(types, group, code=""):
    """The building at a settlement's centre: a landmark of the HIGHEST rank
    its group allows, never a weighted draw across ranks.

    A town and a capital may lie close in size, so
    the centrepiece is what tells a capital from a town — and a weighted draw
    among every allowed landmark would give most capitals a plain church,
    which is what a TOWN shows, or a chapel, which is what a VILLAGE shows.
    Ranking by `min_group` gives capital → palace, city → church tower,
    town and fort → church, village → chapel.

    Several landmarks of that one rank are VARIANTS (the
    church and the palace keep every Tripo version):
    the settlement's `code` picks one by weight through its stable _seed, so
    the same burg shows the same building every bake. Without a code, weight
    then name decide, as before."""
    keys = [t for t, r in types.items()
            if r["role"] == "landmark" and _group_allows(group, r["min_group"])]
    if not keys:
        return None

    def rank(t):
        g = types[t]["min_group"]
        return GROUP_ORDER.index(g) if g in GROUP_ORDER else -1
    top = max(rank(t) for t in keys)
    same = sorted((t for t in keys if rank(t) == top), key=lambda t: (float(types[t]["weight"]), t))
    if not code or len(same) == 1:
        return same[-1]
    w = np.array([float(types[t]["weight"]) for t in same], dtype=np.float64)
    u = (_seed("landmark:" + code) % 1_000_003) / 1_000_003.0
    return same[int(np.searchsorted(np.cumsum(w / w.sum()), u, side="right").clip(0, len(same) - 1))]


def _slope(height, vx, vy, vw, vh):
    """The ground's gradient (rise over run) at a vertex, from the bake's own
    heightmap — the field the rivers are already carved into."""
    x0, x1 = max(int(vx) - 1, 0), min(int(vx) + 1, vw - 1)
    y0, y1 = max(int(vy) - 1, 0), min(int(vy) + 1, vh - 1)
    dx = (float(height[int(vy), x1]) - float(height[int(vy), x0])) / max((x1 - x0) * VERTEX_M, 1e-6)
    dy = (float(height[y1, int(vx)]) - float(height[y0, int(vx)])) / max((y1 - y0) * VERTEX_M, 1e-6)
    return math.hypot(dx, dy)


def _height_at(height, vx, vy, vw, vh):
    """The heightmap bilinear at a fractional vertex position, clamped to the grid."""
    vx = min(max(vx, 0.0), vw - 1.001)
    vy = min(max(vy, 0.0), vh - 1.001)
    x0, y0 = int(vx), int(vy)
    ax, ay = vx - x0, vy - y0
    return (float(height[y0, x0]) * (1 - ax) * (1 - ay) + float(height[y0, x0 + 1]) * ax * (1 - ay)
            + float(height[y0 + 1, x0]) * (1 - ax) * ay + float(height[y0 + 1, x0 + 1]) * ax * ay)


def _footprint_drop(height, vx, vy, half, yaw_deg, vw, vh):
    """How far the ground falls across a building's own rotated rectangle
    (`half` = (half_depth, half_width), metres) centred on vertex (vx, vy):
    highest minus lowest of a 3 x 3 grid over it. The runtime stands a house
    on its HIGHEST ground and builds a foundation down to its lowest, so no part of it is hidden by the ground: this drop is that foundation's height."""
    (fx, fz), (rx, rz) = _axes(yaw_deg)
    hd, hw = half
    ys = []
    for a in (-1.0, 0.0, 1.0):
        for b in (-1.0, 0.0, 1.0):
            ox = fx * hd * a + rx * hw * b
            oz = fz * hd * a + rz * hw * b
            ys.append(_height_at(height, vx + ox / VERTEX_M, vy + oz / VERTEX_M, vw, vh))
    return max(ys) - min(ys)


def _dry(land, vx, vy, vw, vh, shore_m):
    """True when every vertex within shore_m of this point is land."""
    rad = max(int(math.ceil(shore_m / VERTEX_M)), 0)
    x0, x1 = int(vx) - rad, int(vx) + rad + 1
    y0, y1 = int(vy) - rad, int(vy) + rad + 1
    # an unmodelled edge is not known to be dry: refuse rather than judge a
    # candidate on a window silently shrunk by clamping to the array bounds
    if x0 < 0 or x1 > vw or y0 < 0 or y1 > vh:
        return False
    return bool(np.all(land[y0:y1, x0:x1] > 0.5))


def _footprint_dry(land, vx, vy, half, yaw_deg, vw, vh, shore_m):
    """Whether the whole of a building's rectangle, and `shore_m` round it, is land."""
    (fx, fz), (rx, rz) = _axes(yaw_deg)
    hd, hw = half[0] + shore_m, half[1] + shore_m
    nd, nw = (max(int(math.ceil(2.0 * h / (0.5 * VERTEX_M))), 1) for h in (hd, hw))
    a = (hd * (2.0 * np.arange(nd + 1) / nd - 1.0))[:, None]
    b = hw * (2.0 * np.arange(nw + 1) / nw - 1.0)
    ix = np.rint(vx + (fx * a + rx * b) / VERTEX_M).astype(np.int64)
    iy = np.rint(vy + (fz * a + rz * b) / VERTEX_M).astype(np.int64)
    if ix.min() < 0 or ix.max() >= vw or iy.min() < 0 or iy.max() >= vh:
        return False
    return bool((land[iy, ix] >= 0.5).all())


def level_pad(height, vx, vy, half, yaw_deg, rules, land=None, wet=None):
    """Level the ground under a landmark and its square IN PLACE (a palace on a hillside would stand on a tower of its own stone
    footing and read as a skyscraper): every vertex inside the landmark's
    rectangle grown by house_plaza_m and one vertex takes the mean height
    there — cut on the uphill side, fill on the downhill — and the ground
    eases back to the hill over house_pad_blend_m. The sea and a river's
    channel and banks (`land`, `wet`) are never touched, and by the water the
    terrace falls to the strand (_strand). `vx`, `vy` are the
    landmark's vertex coordinates, `half` its (along, across) half-extents."""
    vh, vw = height.shape
    a = half[0] + float(rules["house_plaza_m"]) + VERTEX_M
    c = half[1] + float(rules["house_plaza_m"]) + VERTEX_M
    blend = float(rules["house_pad_blend_m"])
    reach = (math.hypot(a, c) + blend) / VERTEX_M + 1
    x0, x1 = max(int(vx - reach), 0), min(int(vx + reach) + 2, vw)
    y0, y1 = max(int(vy - reach), 0), min(int(vy + reach) + 2, vh)
    if x0 >= x1 or y0 >= y1:
        return
    yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
    dx, dz = (xx - vx) * VERTEX_M, (yy - vy) * VERTEX_M
    (fx, fz), (rx, rz) = _axes(yaw_deg)
    u, v = np.abs(dx * fx + dz * fz), np.abs(dx * rx + dz * rz)
    out = np.hypot(np.maximum(u - a, 0.0), np.maximum(v - c, 0.0))   # metres outside the pad
    sub = height[y0:y1, x0:x1]
    inside = out <= 0.0
    if not inside.any():
        return
    target = float(sub[inside].mean())
    t = np.clip(out / max(blend, 1e-6), 0.0, 1.0)
    w = 1.0 - t * t * (3.0 - 2.0 * t)
    if land is not None:
        w = w * (land[y0:y1, x0:x1] >= 0.5)
    if wet is not None:
        w = w * (1.0 - np.clip(wet[y0:y1, x0:x1], 0.0, 1.0))
    new = sub + (target - sub) * w
    most = _strand(land, (y0, y1, x0, x1), rules) if land is not None else None
    if most is not None:   # ground that stood higher keeps its height
        new = np.minimum(new, np.maximum(sub, most))
    height[y0:y1, x0:x1] = new


def _strand(land, box, rules):
    """How high ground may be filled by the water, for the vertices of `box` (y0, y1, x0, x1): shore_m
    over the sea coast_ramp_m from the edge, house_pad_shore_rise a metre from there on; None where no
    water is near. Ground that stands high one vertex from the water draws the water's edge along the
    grid's corners, in teeth."""
    y0, y1, x0, x1 = box
    n = 10   # vertices
    ya, xa = max(y0 - n, 0), max(x0 - n, 0)
    dry = land[ya:y1 + n, xa:x1 + n] >= 0.5
    if dry.all():
        return None
    off = np.maximum(ndimage.distance_transform_edt(dry) - 0.5, 0.0)[y0 - ya:y1 - ya, x0 - xa:x1 - xa] * VERTEX_M
    ramp = rules["coast_ramp_m"]
    return rules["sea_y_m"] + rules["shore_m"] * np.minimum(off / ramp, 1.0) + rules["house_pad_shore_rise"] * np.maximum(off - ramp, 0.0)


# -- walls and piers ------------------------------------------------------------------
# A town with walls gets a wall round its edge, and a town with a harbour
# gets a pier out into the sea. Both are extra rows of the
# settlement's houses.csv (roles `wall` / `pier` in data/screens/map3d/map3d_houses.csv), so the
# runtime's houses layer draws them with no new layer; every number is
# data/screens/map3d/map3d_bake.csv's wall_* / pier_*.

def _half_reach(t):
    """Half a building's diagonal, metres: how far its corners reach."""
    w = float(t.get("width_m") or t["footprint_m"])
    d = float(t.get("depth_m") or t["footprint_m"])
    return 0.5 * math.hypot(w, d)


def _on_land(land, wet, vx, vy, vw, vh):
    ix, iy = int(round(vx)), int(round(vy))
    if ix < 0 or iy < 0 or ix >= vw or iy >= vh:
        return False
    if land[iy, ix] < 0.5:
        return False
    return wet is None or wet[iy, ix] < 0.5


def _wall_half(types):
    """Half a town wall's thickness, metres."""
    return 0.5 * float(types["wall"].get("depth_m") or 0.0) if "wall" in types else 0.0


def _far_wall(row, half, centre, rays):
    """How far out along each bearing of `rays` (radians) from `centre` a
    building's far wall stands, 0 where the bearing misses it."""
    (fx, fz), (rx, rz) = _axes(row["yaw_deg"])
    dx, dz = np.cos(rays), np.sin(rays)
    near, far = np.zeros(len(rays)), np.full(len(rays), np.inf)
    for (ax, az), h in (((fx, fz), half[0]), ((rx, rz), half[1])):
        p = (centre[0] - row["x_m"]) * ax + (centre[1] - row["z_m"]) * az
        d = dx * ax + dz * az
        d = np.where(np.abs(d) < 1e-9, 1e-9, d)
        t0, t1 = (-h - p) / d, (h - p) / d
        near, far = np.maximum(near, np.minimum(t0, t1)), np.minimum(far, np.maximum(t0, t1))
    return np.where(near <= far, far, 0.0)


def _hull_reach(r, rays):
    """How far out along each bearing the convex hull of the points `r` out along
    `rays` stands (the centre inside it)."""
    n = len(rays)
    x, z = r * np.cos(rays), r * np.sin(rays)
    out = r.copy()
    for i in range(n):
        for gap in range(2, n // 2):   # the chord from i to i + gap over the bearings between
            a, b = i, (i + gap) % n
            mid = [(i + g) % n for g in range(1, gap)]
            cross = x[a] * z[b] - z[a] * x[b]
            if cross <= 0.0:
                break
            ex, ez = x[b] - x[a], z[b] - z[a]
            den = np.cos(rays[mid]) * ez - np.sin(rays[mid]) * ex
            out[mid] = np.maximum(out[mid], cross / np.maximum(den, 1e-9))
    return out


def wall_ring(rows, types, rules, centre, dry_at=None, river_at=None, within=()):
    """The wall's line round a settlement's houses: for each of wall_bins
    bearings from `centre` the farthest wall and corner of any building, spread over wall_dilate_bins either way and smoothed (a circular
    [1, 2, 1] pass, wall_smooth_passes times), drawn wall_hull_share of the way out to
    the convex hull — never pulled back inside that
    spread, so never inside a building — plus wall_margin_m, never under
    wall_min_r_m. Then each bearing's line is pulled back to the last point
    walking out that `dry_at` ((x, z) -> bool: the coast's land with its shore
    buffer) holds, from its own buildings out — and, when that is no more than
    wall_river_pull_m back, short of where `river_at` (a river's channel)
    begins, past the spread — so the wall runs along the shore and a river's
    near bank, crosses a river that runs through the town (fortify's water
    gate), and always CLOSES, never inside a
    building's own corner; the pulled-back line is eased, only inwards.
    It runs round the spots of `within` too, (x, z, metres round it).
    Returns the ring's points, offsets in metres."""
    n = max(int(rules["wall_bins"]), 8)
    raw = np.zeros(n)
    cx, cz = centre
    # a building holds the line off on every bearing its walls stand on: the
    # landmark, round the centre, on all of them
    rays = 2 * math.pi * np.arange(n) / n
    off = float(rules["wall_clear_m"]) + _wall_half(types)
    for r in rows:
        if r["type"] in types:
            hd, hw = taken_ground.drawn_half(r, types)
            raw = np.maximum(raw, _far_wall(r, (hd + off, hw + off), centre, rays))
    pts = [(r["x_m"], r["z_m"], _half_reach(types[r["type"]])) for r in rows if r["type"] in types]
    for x, z, half in pts + list(within):
        dx, dz = x - cx, z - cz
        reach = math.hypot(dx, dz) + half
        b = int(round(math.atan2(dz, dx) / (2 * math.pi) * n)) % n
        raw[b] = max(raw[b], reach)
    k = int(rules["wall_dilate_bins"])
    env = np.max(np.stack([np.roll(raw, i) for i in range(-k, k + 1)]), axis=0)
    # masons take the short way: the line bridges a hollow between the houses
    r = env + float(rules.get("wall_hull_share", 0.0)) * (_hull_reach(env, rays) - env)
    for _ in range(int(rules["wall_smooth_passes"])):
        r = 0.25 * np.roll(r, 1) + 0.5 * r + 0.25 * np.roll(r, -1)
    r = np.maximum(r, env)   # never pulled back inside a building's spread bearings
    r = np.maximum(r + float(rules["wall_margin_m"]), float(rules["wall_min_r_m"]))
    step = 0.25 * VERTEX_M
    floor = np.max(np.stack([np.roll(raw, i) for i in range(-2, 3)]), axis=0) + step

    def walk(i, d, ok):
        ca, sa = math.cos(2 * math.pi * i / n), math.sin(2 * math.pi * i / n)
        while d + step <= r[i] and ok(cx + (d + step) * ca, cz + (d + step) * sa):
            d += step
        return d
    for i in range(n):
        lim = r[i]
        if dry_at is not None:
            lim = min(lim, walk(i, floor[i], dry_at))
        if river_at is not None:
            bank = walk(i, env[i] + step, lambda x, z: not river_at(x, z))
            if bank >= r[i] - float(rules["wall_river_pull_m"]):
                lim = min(lim, bank)
        r[i] = max(lim, floor[i])
    for _ in range(int(rules["wall_smooth_passes"])):
        # the pulled-back line eased, only ever further in (never out over
        # the water it was pulled back from), never inside a building
        r = np.maximum(np.minimum(r, 0.25 * np.roll(r, 1) + 0.5 * r + 0.25 * np.roll(r, -1)), floor)
    return [(cx + r[i] * math.cos(2 * math.pi * i / n), cz + r[i] * math.sin(2 * math.pi * i / n))
            for i in range(n)]


def wall_sides(ring, tol, min_len, bad, clear):
    """The corners of the wall's straight sides: `ring` (wall_ring's points) cut
    to as few points as leave no point of it farther than `tol` metres off its
    side, then a side shorter than `min_len` joined to its neighbour where that
    still holds. A side never comes nearer a building than `clear` ((a, b) ->
    bool) allows, and runs over no more bad ground (`bad`, a point -> bool: the
    sea, a cliff, a river's channel) than the stretch of ring it stands for."""
    n = len(ring)

    def off(p, a, b):
        vx, vz = b[0] - a[0], b[1] - a[1]
        t = max(0.0, min(1.0, ((p[0] - a[0]) * vx + (p[1] - a[1]) * vz) / max(vx * vx + vz * vz, 1e-9)))
        return math.hypot(p[0] - a[0] - t * vx, p[1] - a[1] - t * vz)

    def bad_m(a, b):
        c = max(int(math.hypot(b[0] - a[0], b[1] - a[1]) / 4.0), 1)
        return sum(4.0 for i in range(c) if bad((a[0] + (b[0] - a[0]) * (i + 0.5) / c, a[1] + (b[1] - a[1]) * (i + 0.5) / c)))
    rough = [bad_m(ring[i], ring[(i + 1) % n]) for i in range(n)]

    def holds(i, j, reach):
        a, b = ring[i % n], ring[j % n]
        return max((off(ring[k % n], a, b) for k in range(i + 1, j)), default=0.0) <= reach and \
            clear(a, b) and bad_m(a, b) <= sum(rough[k % n] for k in range(i, j)) + 4.0

    def cut(i, j):
        if j - i < 2 or holds(i, j, tol):
            return [i]
        a, b = ring[i % n], ring[j % n]
        k = max(range(i + 1, j), key=lambda q: off(ring[q % n], a, b))
        return cut(i, k) + cut(k, j)

    def far(p):
        return max(range(n), key=lambda q: math.hypot(ring[q][0] - p[0], ring[q][1] - p[1]))
    first = far(ring[0])
    second = far(ring[first])
    if second < first:
        second += n
    at = cut(first, second) + cut(second, first + n)
    k = 0
    while k < len(at) and len(at) > 4:
        i, j = at[k], at[(k + 1) % len(at)]
        a, b = ring[i % n], ring[j % n]
        if math.hypot(b[0] - a[0], b[1] - a[1]) < min_len:
            before, after = at[k - 1], at[(k + 2) % len(at)]
            # drop whichever end leaves a side that holds
            if holds(i, i + (after - i) % n, tol * 1.5):
                at.pop((k + 1) % len(at))
                continue
            if holds(before, before + (j - before) % n, tol * 1.5):
                at.pop(k)
                k = 0
                continue
        k += 1
    return [ring[i % n] for i in at]


def _wall_modules(side, crossings, seg_len):
    """One straight side of a wall cut into modules: (start, end, whether a
    gate), metres along it. A gate stands astride each of `crossings` (metres
    along the side where a road or river crosses), two nearer each other than
    a gate share one, and the wall between is cut evenly."""
    if side <= 1.5 * seg_len:
        return [(0.0, side, bool(crossings))]
    gates = []   # [first crossing, last crossing] each gate spans
    for c in sorted(crossings):
        if gates and c - gates[-1][0] < seg_len:
            gates[-1][1] = c
        else:
            gates.append([c, c])
    out, at = [], 0.0

    def fill(to):
        n = max(int(round((to - at) / seg_len)), 1)
        out.extend((at + (to - at) * i / n, at + (to - at) * (i + 1) / n, False) for i in range(n))
    for i, (c0, c1) in enumerate(gates):
        start = min(max(0.5 * (c0 + c1 - seg_len), at), side - seg_len * (len(gates) - i))
        if start < at:
            continue   # no room left for another gate on this side
        # a sliver of wall beside a gate is given up to it
        if start - at < 0.25 * seg_len:
            start = at
        elif side - start - seg_len < 0.25 * seg_len:
            start = side - seg_len
        if start > at:
            fill(start)
        out.append((start, start + seg_len, True))
        at = start + seg_len
    if side - at > 1e-6:
        fill(side)
    return out


def open_at_water(segs, wet, span_m, island_m):
    """Break the wall's closed line of modules (`segs`, in order: a, b, mid, len, gate) where it
    runs over water, in place: `wet` ((x, z) -> bool). A stream no wider than `span_m` keeps its
    module, an arch over it; wider water takes away the modules on it, and the wall's line on
    either side ends at the bank. A stretch shorter than `island_m` between two waters goes too.
    A module taken away is marked `gone`. -> the points where the wall ends."""
    step = 2.0
    line = []   # (module, metres along it, wet)
    for i, s in enumerate(segs):
        n = max(int(math.ceil(s["len"] / step)), 1)
        for c in range(n):
            t = (c + 0.5) / n
            line.append([i, t, bool(wet(s["a"][0] + (s["b"][0] - s["a"][0]) * t, s["a"][1] + (s["b"][1] - s["a"][1]) * t)),
                         s["len"] / n])

    def runs(value):
        """The stretches of the closed line whose wetness is `value`: lists of samples."""
        first = next((i for i in range(len(line)) if line[i][2] == value and line[i - 1][2] != value), None)
        if first is None:
            return [line] if line and line[0][2] == value else []
        found, at = [], None
        for q in line[first:] + line[:first]:
            if q[2] != value:
                at = None
            elif at is None:
                at = [q]
                found.append(at)
            else:
                at.append(q)
        return found
    for run in runs(True):
        if sum(q[3] for q in run) <= span_m:
            for q in run:
                q[2] = False
    for run in runs(False):
        if len(run) < len(line) and sum(q[3] for q in run) < island_m:
            for q in run:
                q[2] = True
    ends = []
    for i, s in enumerate(segs):
        own = [q for q in line if q[0] == i]
        dry = [q[1] for q in own if not q[2]]
        if len(dry) == len(own):
            continue
        half = 0.5 / len(own)
        # the bank lies inside this module: it keeps its dry end
        from_a, to_b = not own[0][2], not own[-1][2]
        if s["gate"] or not dry or from_a == to_b or len(dry) * step < 0.3 * s["len"]:
            s["gone"] = True
            continue
        t0, t1 = min(dry) - half, max(dry) + half
        a, b = (tuple(s["a"][c] + (s["b"][c] - s["a"][c]) * t for c in (0, 1)) for t in (t0, t1))
        s.update(a=a, b=b, mid=((a[0] + b[0]) / 2, (a[1] + b[1]) / 2), len=s["len"] * (t1 - t0))
        ends.append(b if from_a else a)
    n = len(segs)
    for i, s in enumerate(segs):
        if s.get("gone") and not segs[i - 1].get("gone") and segs[i - 1]["b"] not in ends:
            ends.append(segs[i - 1]["b"])
        if s.get("gone") and not segs[(i + 1) % n].get("gone") and segs[(i + 1) % n]["a"] not in ends:
            ends.append(segs[(i + 1) % n]["a"])
    return ends


def fortify(burg, rows, rules, types, land, k, vw, vh, ground=None, height=None, centre=None, within=()):
    """A walled settlement's wall as house rows: straight sides that
    turn at their corners (wall_sides of wall_ring), each cut into whole `wall`
    modules of about wall_len_m (`stretch` makes them fit), a `wall_gate`
    standing astride each drawn road that crosses the line (at least one, on
    the side nearest a road) and each stream (a water gate), a `wall_tower`
    at every corner of wall_tower_turn_deg or more and along a side no more than
    wall_tower_every modules apart, never on a road or in a river, nor within
    wall_tower_gap_m of another tower or a gate. The line keeps wall_shore_m back from the sea,
    off a river's water and, given `height`, back from ground steeper than
    wall_max_slope — a cliff's edge, where a wall would hang
    down the drop (wall_ring). Where it still meets the sea or a river wider than a gate
    the wall stops at the bank, a tower at its end, and the water stays open
    (open_at_water). Every row faces OUT
    (yaw puts the module's front, +Z, along its outward normal). `ground` is
    the taken ground in offsets from the burg's point. The ring is drawn round
    `centre`, the landmark without it, and round `within` (wall_ring). [] for a settlement
    without walls or with too few houses to ring."""
    feats = str(burg.get("features", "")).split("|")
    if "walls" not in feats or len(rows) < int(rules["wall_min_houses"]):
        return []
    centre = centre or (rows[0]["x_m"], rows[0]["z_m"])
    bx, bz = float(burg["x"]) * k, float(burg["y"]) * k
    shore = float(rules["wall_shore_m"])
    ground = ground or taken_ground.TakenGround()
    bank = {RIVER: float(rules.get("house_river_clear_m", 0.0))}

    def river(x, z):
        return not ground.clear(x, z, (0.0, 0.0), 0.0, bank)

    def dry(x, z):
        # the coast's land with a shore buffer, as a house's own test (_dry):
        # at the bare point a module on the shore's last vertex can stand in
        # a cell the game counts as sea (the cell index is 50 m a pixel, the
        # bake 20)
        vx, vy = bx + x / VERTEX_M, bz + z / VERTEX_M
        return _on_land(land, None, vx, vy, vw, vh) and _dry(land, vx, vy, vw, vh, shore) and \
            (height is None or _slope(height, vx, vy, vw, vh) <= float(rules["wall_max_slope"]))
    ring = wall_ring(rows, types, rules, centre, dry, river, within)
    seg_len = float(types["wall"]["footprint_m"]) if "wall" in types else float(rules["wall_len_m"])
    built = {BUILDING: float(rules["wall_clear_m"])}
    thick = _wall_half(types)

    def clear(a, b):
        vx, vz = b[0] - a[0], b[1] - a[1]
        return ground.clear(a[0] + 0.5 * vx, a[1] + 0.5 * vz, (thick, 0.5 * math.hypot(vx, vz)),
                            math.degrees(math.atan2(vz, -vx)), built)
    corners = wall_sides(ring, float(rules["wall_corner_tol_m"]), float(rules["wall_side_min_m"]),
                         lambda p: not dry(*p) or river(*p), clear)
    every = max(int(rules["wall_tower_every"]), 1)
    segs, stands = [], []   # stands: the modules whose first end a tower may take, the corners first
    for i, a in enumerate(corners):
        b = corners[(i + 1) % len(corners)]
        side = math.hypot(b[0] - a[0], b[1] - a[1])
        spans_of = _wall_modules(side, [t * side for kind in (ROAD, RIVER) for t in ground.crossings(kind, a, b)],
                                 seg_len)
        count = len(spans_of)
        runs = int(math.ceil(count / every))
        stands += [(1, len(segs) + int(round(t * count / runs))) for t in range(1, runs)]
        stands.append((0, len(segs)))
        ox, oz = (b[1] - a[1]) / max(side, 1e-9), -(b[0] - a[0]) / max(side, 1e-9)
        if (0.5 * (a[0] + b[0]) - centre[0]) * ox + (0.5 * (a[1] + b[1]) - centre[1]) * oz < 0:
            ox, oz = -ox, -oz
        for s0, s1, gate in spans_of:
            p, q = ((a[0] + (b[0] - a[0]) * s / max(side, 1e-9), a[1] + (b[1] - a[1]) * s / max(side, 1e-9))
                    for s in (s0, s1))
            segs.append({"a": p, "b": q, "mid": ((p[0] + q[0]) / 2, (p[1] + q[1]) / 2), "out": (ox, oz),
                         "len": s1 - s0, "gate": gate})

    def wet(x, z):
        return not _on_land(land, None, bx + x / VERTEX_M, bz + z / VERTEX_M, vw, vh) \
            or not ground.clear(x, z, (0.0, 0.0), 0.0, {RIVER: 0.0})
    ends = open_at_water(segs, wet, seg_len, float(rules["wall_side_min_m"]))
    left = [s for s in segs if not s.get("gone")]
    if not left:
        return []
    if not any(s["gate"] for s in left):
        inner = [s for s in left if all(math.dist(s["mid"], p) > 2.0 * seg_len for p in ends)] or left
        away = ground.distances(ROAD, [s["mid"] for s in inner], 4.0 * max(math.hypot(*p) for p in ring))
        inner[int(np.argmin(away))]["gate"] = True
    out = []
    rank = max((int(r["rank"]) for r in rows), default=0) + 1
    code = str(burg["burg_code"])

    def add(kind, p, out_dir, stretch=1.0):
        nonlocal rank
        out.append({"burg_code": code, "rank": rank, "x_m": float(round(p[0], 2)),
                    "z_m": float(round(p[1], 2)),
                    "yaw_deg": float(round(math.degrees(math.atan2(out_dir[0], out_dir[1])), 2)),
                    "type": kind, "scale": 1.0, "height_scale": 1.0, "stretch": float(round(stretch, 3))})
        rank += 1
    for s in left:
        if s["gate"]:
            add("wall_gate", s["mid"], s["out"])
        else:
            add("wall", s["mid"], s["out"], s["len"] / seg_len)
    turn_min = math.radians(float(rules["wall_tower_turn_deg"]))
    gap_min = float(rules.get("wall_tower_gap_m", 0.0))
    tower = half_extents(types["wall_tower"]) if "wall_tower" in types else (0.0, 0.0)
    for p in ends:
        s = min(left, key=lambda q: min(math.dist(p, q["a"]), math.dist(p, q["b"])))
        # no second tower where a gatehouse already ends the wall, and none in a house by the bank
        gated = any(q["gate"] and math.dist(q["mid"], p) < 0.75 * seg_len + tower[1] for q in left)
        yaw = math.degrees(math.atan2(*s["out"]))
        if not gated and ground.clear(p[0], p[1], tower, yaw, {BUILDING: 0.0}):
            add("wall_tower", p, s["out"])
    for between, j in sorted(stands):
        prev, nxt = segs[j - 1], segs[j]
        if prev["gate"] or nxt["gate"] or prev.get("gone") or nxt.get("gone"):
            continue
        t0 = math.atan2(prev["b"][1] - prev["a"][1], prev["b"][0] - prev["a"][0])
        t1 = math.atan2(nxt["b"][1] - nxt["a"][1], nxt["b"][0] - nxt["a"][0])
        turn = abs((t1 - t0 + math.pi) % (2 * math.pi) - math.pi)
        if between or turn >= turn_min:
            p = nxt["a"]
            if not ground.clear(p[0], p[1], tower, 0.0, {ROAD: 0.0, RIVER: 0.0}):
                continue
            if any(r["type"] != "wall" and math.hypot(r["x_m"] - p[0], r["z_m"] - p[1]) < gap_min for r in out):
                continue
            o = ((prev["out"][0] + nxt["out"][0]) / 2, (prev["out"][1] + nxt["out"][1]) / 2)
            add("wall_tower", p, o)
    return out


# A cliff harbour (pier_cliff, while pier_cliff_landings is 1) where a port's shore is a
# cliff and the port has a citadel, and SHIPS moored in every port, one or two by
# the town's size: rows of role `ship` the runtime floats and rocks on the sea.
# The harbour is part of the town: a pier stands on the shore NEAREST THE
# HOUSES and a ship lies square alongside it. A cliff harbour keeps its own
# proportions and a walled town's wall closes round its houses (fortify), a
# pier's quay gate in it (clear_under). Every number is
# data/screens/map3d/map3d_bake.csv's pier_*, pier_cliff_* / ship_*.

# A ship's berths in its pier's own frame — the model's Blender metres at
# scale 1, +X out to sea, +Y the model's left: (point on the quay's face,
# the face's outward normal, the hull's long axis). A plain pier's two sides
# of the deck (6.2 m either side of its axis); the small landing's jetty (y
# -2 to 15.5, x 0 to 30); the cliff harbour's timber arm
# (x 66) and its slanting quay. The models are built to them (tools/map3d/piers).
_BERTHS = {"pier": [((-2.0, 6.2), (0.0, 1.0), (1.0, 0.0)), ((-2.0, -6.2), (0.0, -1.0), (1.0, 0.0))],
           "pier_stair": [((20.0, 15.5), (0.0, 1.0), (1.0, 0.0)), ((20.0, -2.0), (0.0, -1.0), (1.0, 0.0))],
           "pier_cliff": [((66.0, 21.0), (1.0, 0.0), (0.0, 1.0)),
                          ((48.5, -10.0), (0.845, -0.535), (0.535, 0.845))]}


def _local(d, x, y):
    """A pier-frame (Blender x, y) offset as world (x, z) metres, the pier's
    +X along the unit bearing `d`: Blender +Y is Godot -Z, which the yaw turns
    onto (d.z, -d.x)."""
    return (x * d[0] + y * d[1], x * d[1] - y * d[0])


def _ship_types(types, group):
    """The ship types a group allows, the grandest first: the highest
    min_group, then the heaviest weight (a town's merchant cog before its
    longship)."""
    def rank(t):
        g = types[t]["min_group"]
        return GROUP_ORDER.index(g) if g in GROUP_ORDER else -1
    return sorted((t for t, r in types.items() if r["role"] == "ship" and _group_allows(group, r["min_group"])),
                  key=lambda t: (-rank(t), -float(types[t]["weight"]), t))


def _yaw_onto(v):
    """The yaw turning a mesh's +X onto world (x, z) direction `v`."""
    return math.degrees(math.atan2(-v[1], v[0]))


def _moor(burg, types, rules, rank, water_at, origin, d, kind, scale):
    """1-2 ship rows (ship_count_<group>): the grandest type the group allows
    first, then one of its allowed types by weight. Beside a pier each takes a
    berth (_BERTHS, scaled with its pier) and lies ALONGSIDE it, its hull
    ship_gap_m off the quay's face; a berth whose hull is not all water (or
    would cross a ship already moored) slides along the quay by ship_step_m
    (at most ship_tries each way), then tries the pier's other berths, and is
    otherwise given up. At a port with no pier (kind None) the ships ride side
    by side ship_anchor_m off the open shore, walked out by ship_step_m. Water
    is a 5 x 3 grid over the hull grown ship_margin_m all round."""
    group = str(burg.get("group", "village"))
    allowed = _ship_types(types, group)
    n = int(rules.get("ship_count_" + group, 0))
    if not allowed or n <= 0:
        return []
    rng = np.random.default_rng(_seed(str(burg["burg_code"]) + ":ships"))
    picks = [allowed[0]]
    while len(picks) < n:
        w = np.array([float(types[t]["weight"]) for t in allowed])
        picks.append(allowed[int(rng.choice(len(allowed), p=w / w.sum()))])
    gap, step = float(rules["ship_gap_m"]), float(rules["ship_step_m"])
    margin = float(rules.get("ship_margin_m", 0.0))
    out = []
    placed = []   # (x, z, half length, half beam) of each ship moored so far

    def fits(cx, cz, t_ax, n_ax, half_l, half_b):
        hl, hb = half_l + margin, half_b + margin
        return all(water_at(cx + t_ax[0] * a * hl + n_ax[0] * b * hb, cz + t_ax[1] * a * hl + n_ax[1] * b * hb)
                   for a in (-1.0, -0.5, 0.0, 0.5, 1.0) for b in (-1.0, 0.0, 1.0))
    for i, t in enumerate(picks):
        half_l = 0.5 * float(types[t]["width_m"] or types[t]["footprint_m"])
        half_b = 0.5 * float(types[t]["depth_m"] or types[t]["footprint_m"])
        flip = 180.0 if rng.random() < 0.5 else 0.0
        tries = []
        if kind is None:
            side = 1.0 if i % 2 == 0 else -1.0
            n_ax = (-d[1], d[0])
            for k in range(int(rules["ship_tries"]) + 1):
                a_m = float(rules["ship_anchor_m"]) + half_l + k * step
                o = side * (half_b + gap)
                tries.append(((origin[0] + d[0] * a_m + n_ax[0] * o, origin[1] + d[1] * a_m + n_ax[1] * o), d, n_ax))
        else:
            # its own berth first, then the others (a quay whose one side
            # runs too close to the shore still takes its ship on the other)
            berths = _BERTHS[kind]
            for b in range(len(berths)):
                (px, py), (nx, ny), (tx, ty) = berths[(i + b) % len(berths)]
                p = _local(d, px * scale, py * scale)
                n_ax, t_ax = _local(d, nx, ny), _local(d, tx, ty)
                c0 = (origin[0] + p[0] + n_ax[0] * (gap + half_b), origin[1] + p[1] + n_ax[1] * (gap + half_b))
                for k in [0] + [j * sgn for j in range(1, int(rules["ship_tries"]) + 1) for sgn in (1, -1)]:
                    tries.append(((c0[0] + t_ax[0] * k * step, c0[1] + t_ax[1] * k * step), t_ax, n_ax))
        for (cx, cz), t_ax, n_ax in tries:
            if fits(cx, cz, t_ax, n_ax, half_l, half_b) and not any(
                    abs((cx - qx) * t_ax[0] + (cz - qz) * t_ax[1]) < half_l + ql
                    and abs((cx - qx) * n_ax[0] + (cz - qz) * n_ax[1]) < half_b + qb + gap
                    for qx, qz, ql, qb in placed):
                placed.append((cx, cz, half_l, half_b))
                out.append({"burg_code": str(burg["burg_code"]), "rank": rank + len(out),
                            "x_m": float(round(cx, 2)), "z_m": float(round(cz, 2)),
                            "yaw_deg": float(round((_yaw_onto(t_ax) + flip + 180.0) % 360.0 - 180.0, 2)),
                            "type": t, "scale": 1.0, "height_scale": 1.0})
                break
    return out


def _houses_of(rows, types):
    """The (x, z) of a settlement's own buildings — houses, barns, its landmark."""
    return [(r["x_m"], r["z_m"]) for r in rows
            if types.get(r["type"], {}).get("role") in ("house", "barn", "landmark")]


# A cliff landing's HEAD — the masonry the stair climbs to: the cliff
# harbour's castle, the small landing's gate — in the model's own frame
# (Blender metres at scale 1, as _BERTHS): x0, x1, y0, y1 and the height its
# lowest course stands at over the deck. Measured off the models
# (tools/map3d/piers); re-measure them if one changes.
_HEADS = {"pier_cliff": (-50.0, 15.0, -45.0, 45.0, 38.0),
          "pier_stair": (-28.0, -5.0, -21.0, 21.0, 19.0)}
def _head_corners(kind, at, d, sc):
    x0, x1, y0, y1 = (v * sc for v in _HEADS[kind][:4])
    return [(at[0] + o[0], at[1] + o[1]) for o in
            (_local(d, x, y) for x in (x0, 0.5 * (x0 + x1), x1) for y in (y0, 0.0, y1))]


def _head_mid(kind, at, d, sc):
    """The middle of a cliff landing's head, world (x, z) offsets."""
    x0, x1 = _HEADS[kind][0] * sc, _HEADS[kind][1] * sc
    return (at[0] + d[0] * 0.5 * (x0 + x1), at[1] + d[1] * 0.5 * (x0 + x1))


def harbour(burg, rows, rules, land, height, k, vw, vh, sea_y, water=None, types=None, sea_cells=None, taken=None, quays=()):
    """A port's pier and its moored ships as house rows. From the
    settlement's centre every bearing (pier_bearing_step_deg) is walked to
    its shore within pier_search_m. A LOW shore — its ground no more than
    pier_max_shore_m over the sea, the next pier_len_m out all water — takes
    the timber `pier`, its landward end pier_root_m inland. A CLIFF shore —
    pier_cliff_min_shore_m or more over the sea — may take a cliff landing (when
    `types` has it and the group allows it). `pier_cliff` is a castle and a
    harbour in one: a port with a citadel takes it, whatever low shore it has
    too, where the ground pier_cliff_back_m behind the shore is that high (the
    shore itself is eased). A cliff harbour keeps its own proportions (pier_cliff_scale,
    pier_cliff_height_scale: a castle
    grown to the plateau would stand three houses tall): its rock stands out from
    the shore, its centre pier_cliff_root_m inland (negative: out to sea),
    walked further out by pier_cliff_root_step_m (at most pier_cliff_root_max_m)
    until no ground behind it rises over its castle's lowest course (the
    terrain's own cliff would bury it). Of each kind the one NEAREST THE
    SETTLEMENT'S HOUSES wins — a pier by its shore, a cliff harbour by its
    castle (the nearest shore without `types`). A port whose houses stand
    pier_stair_town_rise_m or more over the sea — a town on a cliff top — takes the small cliff
    landing `pier_stair` off its cliff instead of a timber pier below it,
    placed the same way (pier_stair_root_*), its gate nearest the houses.
    pier_cliff_landings 0 turns both cliff landings off (a cliff port is
    lowered first by port_plain and takes the timber pier). Then 1-2 ships (_moor) alongside the pier
    or, for a port that found none, off its nearest open shore. `water`, when
    given, is where BOTH the coastline and the game's cell index say water;
    without it, water is wherever `land` is not. `sea_cells`, when given, is
    the game's own cell index at pack resolution (True: no cell, the sea),
    which a timber pier's head must stand over; without it, `water`. `taken`
    is the taken ground in offsets from the burg's point: a timber pier never
    runs under the landmark while another shore takes it, and gives a house's
    spot up for one up to pier_house_clear_m farther. Where the shore is one of the town's `quays`
    (bake_quays.quays, in offsets too) the pier runs square off the quay's face. [] for a settlement that is not a port."""
    if not int(burg.get("is_port", 0) or 0) or not rows:
        return []
    types = types or {}
    cx, cz = rows[0]["x_m"], rows[0]["z_m"]
    bx, bz = float(burg["x"]) * k, float(burg["y"]) * k
    step = float(rules["pier_step_m"])
    plen = float(rules["pier_len_m"])
    reach = float(rules["pier_search_m"])
    max_shore = float(rules["pier_max_shore_m"])
    group = str(burg.get("group", "village"))
    cliff_min = float(rules.get("pier_cliff_min_shore_m", 1e9))
    cliff_back = float(rules.get("pier_cliff_back_m", 0.0))
    sc = float(rules.get("pier_cliff_scale", 1.0))
    hs = float(rules.get("pier_cliff_height_scale", 1.0))
    # each cliff landing the group allows: its scale, height scale, the roots
    # walked out to sea, its half length, its head's lowest course
    landings = {}
    # pier_cliff_landings 0: never a
    # cliff landing — bake_houses.port_plain lowers a cliff port instead
    cliff_kinds = (("pier_cliff", (sc, hs)), ("pier_stair", (1.0, 1.0))) \
        if int(rules.get("pier_cliff_landings", 1)) else ()
    # once takes_cliff has said which castle a port has, the houses do not change it
    citadel = burg.get("cliff_castle", "citadel" in str(burg.get("features") or "").split("|"))
    for kind, (s_k, h_k) in cliff_kinds:
        if kind == "pier_cliff" and not citadel or kind not in types or not _group_allows(group, types[kind]["min_group"]):
            continue
        r0 = float(rules.get(kind + "_root_m", 0.0))
        roots = np.arange(r0, float(rules.get(kind + "_root_max_m", r0)) - 1e-6,
                          -abs(float(rules.get(kind + "_root_step_m", 10.0))))
        landings[kind] = (s_k, h_k, roots, 0.5 * float(types[kind].get("width_m") or 140.0),
                          sea_y + _HEADS[kind][4] * s_k * h_k)
    taken = taken or taken_ground.TakenGround()
    lm = taken_ground.TakenGround()
    if rows[0]["type"] in types:
        taken_ground.add_building(lm, rows[0], types)

    def nearness(root, gap, shore):
        """How good a timber pier's place is, the least the best: off the
        landmark, then near the houses without standing on one."""
        if "pier" not in types:
            return 0, gap, shore
        at = (root[0] + root[2] * plen / 2, root[1] + root[3] * plen / 2, half_extents(types["pier"]),
              _yaw_onto((root[2], root[3])))
        on_house = not taken.clear(*at, {BUILDING: 0.0})
        return (int(not lm.clear(*at, {BUILDING: 0.0})),
                gap + (float(rules.get("pier_house_clear_m", 0.0)) if on_house else 0.0), shore)
    open_reach = float(rules.get("ship_anchor_m", 0.0)) + 2.0 * float(rules.get("ship_step_m", 0.0))
    homes = _houses_of(rows, types)
    root_m = float(rules["pier_root_m"])
    scan = float(rules.get("pier_root_scan_m", step))
    back = float(rules.get("pier_root_back_m", 0.0))
    out_max = float(rules.get("pier_root_out_max_m", 0.0))
    side = float(rules.get("pier_side_clear_m", 0.0))
    skew_max = float(rules.get("pier_max_skew_deg", 180.0))
    # the highest ground a pier's deck may meet: none without the deck's height
    deck_top = sea_y + float(rules["map3d_pier_deck_m"]) + float(rules.get("pier_root_rise_m", 0.0)) \
        if "map3d_pier_deck_m" in rules else None

    def land_at(x, z):
        ix, iy = int(round(bx + x / VERTEX_M)), int(round(bz + z / VERTEX_M))
        if ix < 0 or iy < 0 or ix >= vw or iy >= vh:
            return None
        is_land = (not water[iy, ix]) if water is not None else land[iy, ix] >= 0.5
        return is_land, float(height[iy, ix])

    def water_at(x, z):
        v = land_at(x, z)
        return v is not None and not v[0]

    def head_at_sea(x, z):
        """A pier's head stands where the game's cell index has no cell (what
        MapManors.cell_at reads), else where `water` is."""
        if sea_cells is None:
            return water_at(x, z)
        px, py = int(math.floor(bx / k + x / (VERTEX_M * k))), int(math.floor(bz / k + z / (VERTEX_M * k)))
        return 0 <= py < sea_cells.shape[0] and 0 <= px < sea_cells.shape[1] and bool(sea_cells[py, px])

    def clear(dx, dz, shore, length):
        s = shore
        while s <= shore + length:
            if not water_at(cx + dx * s, cz + dz * s):
                return False
            s += step
        return True

    def near_houses(x, z):
        return min((math.hypot(x - hx, z - hz) for hx, hz in homes), default=0.0)

    def shores_along(dx, dz, limit):
        """(distance, ground height of the last land cell, where that run of
        land began) at each land-to-water change along a bearing from the
        centre, out to `limit`, nearest first."""
        d, last_h, run = 0.0, None, 0.0
        while d <= limit:
            v = land_at(cx + dx * d, cz + dz * d)
            if v is None:
                return
            if v[0]:
                if last_h is None:
                    run = d
                last_h = v[1]
            elif last_h is not None:
                yield d, last_h, run
                last_h = None
            d += step

    def ground(x, z):
        """The ground's height at (x, z), bilinear between the vertices (what
        the terrain draws), or None off the map."""
        fx, fz = bx + x / VERTEX_M, bz + z / VERTEX_M
        i, j = int(math.floor(fx)), int(math.floor(fz))
        if i < 0 or j < 0 or i + 1 >= vw or j + 1 >= vh:
            return None
        a, b = fx - i, fz - j
        return float(height[j, i] * (1 - a) * (1 - b) + height[j, i + 1] * a * (1 - b)
                     + height[j + 1, i] * (1 - a) * b + height[j + 1, i + 1] * a * b)

    def pier_root(dx, dz, shore, run):
        """Where a timber pier found on a bearing stands: (landward end x,
        z, deck direction ux, uz), or None. The masks' shore is a cell edge,
        not the drawn waterline: walking landward from it (no further than
        the run of land it ends, `run`), the first ground at or over the sea
        IS the waterline — a run of "land" that never rises out of the sea
        (a shoal the coarse cell index calls land) has none and is no shore.
        The end stands pier_root_m inland of it. The deck runs on the bearing
        unless that is more than pier_max_skew_deg off the ground's fall
        there (the bearing met the shore obliquely: a deck along the beach),
        when it is turned down the fall. Then the end walks out along the
        deck by pier_root_scan_m (at most pier_root_m + pier_root_out_max_m)
        until no ground from pier_root_back_m behind it to its head stands
        over its deck (map3d_pier_deck_m over the sea) by more than
        pier_root_rise_m — the deck never runs into the bank — and the
        ground pier_side_clear_m either side of its outer half is under the
        sea."""
        s, s_w = shore, None
        while s >= run - 1e-6:
            g = ground(cx + dx * s, cz + dz * s)
            if g is None:
                return None
            if g >= sea_y:
                s_w = s
                break
            s -= scan
        if s_w is None:
            return None
        px, pz = cx + dx * (s_w - root_m), cz + dz * (s_w - root_m)
        face = bake_quays.face_at(quays, px, pz, float(rules["quay_pier_reach_m"])) if quays else None
        if deck_top is None:
            return px, pz, dx, dz
        ux, uz = dx, dz
        if skew_max < 180.0:
            e = max(back, scan)
            g = [ground(px + e, pz), ground(px - e, pz), ground(px, pz + e), ground(px, pz - e)]
            if None in g:
                return None
            fx, fz = g[1] - g[0], g[3] - g[2]   # the fall: minus the gradient
            n = math.hypot(fx, fz)
            if n > 1e-6 and (fx * dx + fz * dz) / n < math.cos(math.radians(skew_max)):
                ux, uz = fx / n, fz / n

        if face:
            px, pz, ux, uz = face

        def under_deck(x, z):
            t = 4.0 if face else -back   # a quay's own stones carry the landward end
            while t <= plen + 1e-6:
                g = ground(x + ux * t, z + uz * t)
                if g is None or g > deck_top:
                    return False
                t += scan
            # its head over the game's own open water (both masks: the cell
            # index calls it sea), its outer half over the drawn water, with
            # water either side (pier_side_clear_m off its axis)
            if not head_at_sea(x + ux * (plen - scan), z + uz * (plen - scan)):
                return False
            t = plen / 2
            while t <= plen + 1e-6:
                g = ground(x + ux * t, z + uz * t)
                if g is None or g >= sea_y:
                    return False
                for sgn in ((-1.0, 1.0) if side > 0.0 else ()):
                    g = ground(x + ux * t - uz * sgn * side, z + uz * t + ux * sgn * side)
                    if g is None or g >= sea_y:
                        return False
                t += scan
            return True
        k = 0.0
        while not under_deck(px + ux * k, pz + uz * k):
            k += scan
            if face or k > root_m + out_max + 1e-6:
                return None
        return px + ux * k, pz + uz * k, ux, uz

    def head_clear(kind, at, d):
        # no ground under the head's footprint over its lowest course
        for x, z in _head_corners(kind, at, d, landings[kind][0]):
            v = land_at(x, z)
            if v is None or v[1] > landings[kind][4]:
                return False
        return True
    low = anywhere = None
    best = {}
    deg = 0.0
    while deg < 360.0:
        a = math.radians(deg)
        dx, dz = math.cos(a), math.sin(a)
        d = 0.0
        shore = None
        last_h = None
        while d <= reach:
            v = land_at(cx + dx * d, cz + dz * d)
            if v is None:
                break
            if not v[0]:
                shore = d
                break
            last_h = v[1]
            d += step
        if shore is not None and last_h is not None:
            rise = last_h - sea_y
            gap = near_houses(cx + dx * shore, cz + dz * shore) if types else shore
            if rise <= max_shore and clear(dx, dz, shore, plen):
                root = pier_root(dx, dz, shore, 0.0)
                if root is not None and (low is None or nearness(root, gap, shore) < low[0]):
                    low = (nearness(root, gap, shore), (root[0] + root[2] * plen / 2, root[1] + root[3] * plen / 2)) + root[2:]
            # the shore itself is eased and low, so the cliff harbour's cliff is read behind it
            behind = land_at(cx + dx * (shore - cliff_back), cz + dz * (shore - cliff_back))
            lofty_by = {"pier_stair": rise, "pier_cliff": behind[1] - sea_y if behind and behind[0] else 0.0}
            for kind, (s_k, _h, roots, front, _f) in landings.items():
                if lofty_by[kind] < cliff_min:
                    continue
                for root in roots:
                    mid = shore - root * s_k
                    at = (cx + dx * mid, cz + dz * mid)
                    if head_clear(kind, at, (dx, dz)) and clear(dx, dz, shore, (front - root) * s_k):
                        cg = near_houses(*_head_mid(kind, at, (dx, dz), s_k))
                        if kind not in best or (cg, shore) < best[kind][0]:
                            best[kind] = ((cg, shore), mid, dx, dz)
                        break
            if (anywhere is None or shore < anywhere[1]) and clear(dx, dz, shore, open_reach):
                anywhere = ((gap, shore), shore, dx, dz)
        deg += float(rules["pier_bearing_step_deg"])
    fallback = float(rules.get("pier_search_fallback_m", 0.0))
    if low is None and fallback > reach:
        # no low shore within pier_search_m: look further out for one, so the
        # port still takes the normal timber pier (never a cliff landing)
        deg = 0.0
        while deg < 360.0:
            a = math.radians(deg)
            dx, dz = math.cos(a), math.sin(a)
            # every shore on the bearing, nearest first: a river or a lake
            # edge with high banks is walked PAST (it is no sea), and the
            # first shore that is low and open for the pier's length wins
            for shore, last_h, run in shores_along(dx, dz, fallback):
                root = pier_root(dx, dz, shore, run) \
                    if last_h - sea_y <= max_shore and clear(dx, dz, shore, plen) else None
                if root is not None:
                    gap = near_houses(cx + dx * shore, cz + dz * shore) if types else shore
                    if low is None or nearness(root, gap, shore) < low[0]:
                        low = (nearness(root, gap, shore), (root[0] + root[2] * plen / 2, root[1] + root[3] * plen / 2)) + root[2:]
                    break
            deg += float(rules["pier_bearing_step_deg"])
    lofty = statistics.median([land_at(x, z)[1] if land_at(x, z) else sea_y for x, z in homes] or [sea_y]) \
        - sea_y >= float(rules.get("pier_stair_town_rise_m", 1e9))
    pick = None
    cliff, stair = best.get("pier_cliff"), best.get("pier_stair")
    if cliff is not None:
        pick = ("pier_cliff", sc, hs) + cliff[1:]
    elif stair is not None and (lofty or low is None):
        pick = ("pier_stair", 1.0, 1.0) + stair[1:]
    elif low is not None:
        pick = ("pier", 1.0, 1.0) + low[1:]
    rank = max((int(r["rank"]) for r in rows), default=0) + 1
    out = []
    if pick is not None:
        kind, s, h, mid, dx, dz = pick
        # a timber pier's spot is its own (pier_root); a cliff landing's a
        # distance on its bearing
        at = mid if isinstance(mid, tuple) else (cx + dx * mid, cz + dz * mid)
        out.append({"burg_code": str(burg["burg_code"]), "rank": rank,
                    "x_m": float(round(at[0], 2)), "z_m": float(round(at[1], 2)),
                    # the pier runs along the mesh's +X: yaw turns +X onto (dx, dz)
                    "yaw_deg": float(round(_yaw_onto((dx, dz)), 2)),
                    "type": kind, "scale": float(round(s, 3)), "height_scale": float(round(h, 3))})
        out += _moor(burg, types, rules, rank + 1, water_at, at, (dx, dz), kind, s)
    elif anywhere is not None:
        shore, dx, dz = anywhere[1:4]
        out += _moor(burg, types, rules, rank, water_at, (cx + dx * shore, cz + dz * shore), (dx, dz), None, 1.0)
    return out


def takes_cliff(burg, **where):
    """Whether a port's castle is the cliff harbour (`where`: harbour's arguments but `rows`), asked
    before anything of it stands: read from the settlement's own point."""
    stub = [{"rank": 0, "x_m": 0.0, "z_m": 0.0, "type": ""}]
    return any(r["type"] == "pier_cliff" for r in harbour(burg, stub, **where))


def _frame(p):
    """A laid row's mesh +X as a world (x, z) unit bearing."""
    yaw = math.radians(float(p["yaw_deg"]))
    return (math.cos(yaw), -math.sin(yaw))


def _pier_root(p, types):
    """Where a pier meets the land, world (x, z) offsets: a timber pier's
    landward end, a small cliff landing's gate (its stair's head)."""
    d = _frame(p)
    if p["type"] in _HEADS:
        return _head_mid(p["type"], (p["x_m"], p["z_m"]), d, float(p["scale"]))
    half = 0.5 * float(types[p["type"]]["width_m"] or types[p["type"]]["footprint_m"]) * float(p["scale"])
    return (p["x_m"] - d[0] * half, p["z_m"] - d[1] * half)


def pier_foot(p, types, x, z):
    """Where a pier meets the land, and its breadth, for a settlement at world (x, z)."""
    at = _pier_root(p, types)
    return x + at[0], z + at[1], 2.0 * taken_ground.drawn_half(p, types)[0]


def clear_under(rows, laid, types, rules=None):
    """`rows` less every building that stands on a laid pier and every wall
    module whose centre does — a timber pier's own rectangle (its table width x depth at its
    scale), a cliff landing's head (_HEADS; its rock stands against the
    land's own cliff) — never the landmark; a tower set where the wall it cut now ends; the wall module
    nearest a pier's landward end made a gate (the quay gate, within
    pier_gate_reach_m); then the
    ranks renumbered densely, `laid` after them."""
    keep = []
    piers = [r for r in laid if types.get(r["type"], {}).get("role") == "pier"]

    def box(p):
        sc = float(p["scale"])
        if p["type"] in _HEADS:
            return tuple(v * sc for v in _HEADS[p["type"]][:4])
        t = types[p["type"]]
        hw = 0.5 * float(t["width_m"] or t["footprint_m"]) * sc
        hd = 0.5 * float(t["depth_m"] or t["footprint_m"]) * sc
        return (-hw, hw, -hd, hd)
    piers_taken = taken_ground.TakenGround()
    for p in piers:
        if p["type"] not in _HEADS:
            taken_ground.add_building(piers_taken, p, types)
    for r in rows:
        under = False
        if int(r["rank"]) != 0:
            for p in piers:
                d = _frame(p)
                ox, oz = r["x_m"] - p["x_m"], r["z_m"] - p["z_m"]
                u = ox * d[0] + oz * d[1]
                v = ox * d[1] - oz * d[0]
                x0, x1, y0, y1 = box(p)
                if x0 <= u <= x1 and y0 <= v <= y1 or p["type"] not in _HEADS and \
                        types[r["type"]]["role"] != "wall" and not piers_taken.clear(
                            r["x_m"], r["z_m"], taken_ground.drawn_half(r, types), r["yaw_deg"], {BUILDING: 0.0}):
                    under = True
                    break
        if not under:
            keep.append(r)
    # a wall the harbour cut ends on a tower, as a wall stopping at the water does
    cut = [r for r in rows if r not in keep and r["type"] == "wall"]
    ends = []
    for r in keep:
        if r["type"] != "wall" or not cut:
            continue
        yaw = math.radians(float(r["yaw_deg"]))
        half = 0.5 * float(types["wall"]["width_m"] or types["wall"]["footprint_m"]) * float(r.get("stretch", 1.0))
        for sgn in (-1.0, 1.0):
            e = (r["x_m"] + sgn * half * math.cos(yaw), r["z_m"] - sgn * half * math.sin(yaw))
            if any(math.hypot(c["x_m"] - e[0], c["z_m"] - e[1]) < half + 2.0 for c in cut):
                ends.append(dict(r, type="wall_tower", stretch=1.0, x_m=float(round(e[0], 2)), z_m=float(round(e[1], 2))))
    keep += ends
    # the quay gate: the wall module nearest each pier's landward end (a
    # small landing's stair head), within pier_gate_reach_m of it
    for p in piers:
        walls = [r for r in keep if r["type"] in ("wall", "wall_gate")]
        if p["type"] == "pier_cliff" or not walls:   # the capital's castle is its own gate
            continue
        a = _pier_root(p, types)
        w = min(walls, key=lambda r: math.hypot(r["x_m"] - a[0], r["z_m"] - a[1]))
        if math.hypot(w["x_m"] - a[0], w["z_m"] - a[1]) <= float((rules or {}).get("pier_gate_reach_m", 0.0)):
            w["type"], w["stretch"] = "wall_gate", 1.0
    out = sorted(keep, key=lambda r: int(r["rank"])) + sorted(laid, key=lambda r: int(r["rank"]))
    for i, r in enumerate(out):
        r["rank"] = i
    return out
