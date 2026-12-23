"""House placement for the 3D map's settlements: lanes, not a jittered grid.

Pure: given a burg, the tuning rules, the type table and the bake's own
vertex-resolution masks, it returns the houses of one cluster with their
offsets from the burg's centre in metres. It never touches the world frame,
never reads a file and never draws — bake_world.py adds the world origin and
writes the CSV.

"never in the sea" is structural here: a candidate is tested against the very
land mask the footprint was multiplied by, so nothing downstream can place a
house the footprint did not claim. Roads, rivers and other buildings are asked
of one map, taken_ground.TakenGround, in offsets from the burg's point.

The count is a target per settlement GROUP, never derived from population, and
the positions are baked once, never recomputed. A town must look medieval —
compact, messy, lanes between the houses, uneven heights — so the layout
GROWS A LANE NETWORK
out from the centre first, then packs house rectangles along its frontage,
then fills whatever block remains between lanes: compact, messy, with real
negative space (the lanes themselves) and uneven roofs (`height_scale`).
"""
import bisect
import hashlib
import math
import statistics

import numpy as np

import taken_ground
from taken_ground import BUILDING, RIVER, ROAD, SQUARE, axes as _axes, half_extents

VERTEX_M = 20.0          # Terrain3D vertex_spacing, as bake_world.py
GROUP_ORDER = ["village", "fort", "town", "city", "capital"]


def _seed(code):
    """A stable 64-bit seed per burg: the same village every re-bake, and a
    different one per burg. Python's hash() is salted per process, so it
    cannot be used."""
    return int.from_bytes(hashlib.blake2b(code.encode("utf-8"), digest_size=8).digest(), "big")


def house_count(burg, rules):
    """The TARGET number of houses a settlement's cluster shows — fixed by
    its group (village/fort/town/city/capital), never by its population: two
    burgs of the same group get the same target however far apart their
    populations sit. An unknown group falls back to the village count."""
    group = str(burg.get("group", "village"))
    return int(rules.get("house_count_%s" % group, rules["house_count_village"]))


def house_m2_each(burg, rules):
    """The ground a house is given, in square metres — PER GROUP
    (`house_m2_each_<group>`), the village value the fallback. One shared density could not serve both ends:
    a settlement at full fill has exactly this much ground per house BY
    CONSTRUCTION, so the value a small awkward village site needs to fill
    at all (loose) is the very value that would leave a capital — which
    reaches full fill at any value — sitting sparse. Per group, a capital
    is packed tight and a village stays loose enough to fill its site."""
    group = str(burg.get("group", "village"))
    return float(rules.get("house_m2_each_%s" % group, rules["house_m2_each_village"]))


def house_radius_m(burg, rules):
    """The cluster's own radius: derived straight from the group's fixed
    house COUNT and that group's per-house density — never from population,
    and never through the footprint. r = sqrt(count * m2_each / pi), the
    radius of a circle whose area holds `count` houses at that density."""
    return math.sqrt(max(house_count(burg, rules), 0) * house_m2_each(burg, rules) / math.pi)


def footprint_radius_m(burg, rules):
    """The built ground's radius — the same formula bake_world.py uses; kept
    here so this module stands alone, and asserted equal by the bake's test.
    The house cluster grown out by a buffer ring, `house_built_share` the
    cluster's own share of it: the footprint is DOWNSTREAM of the houses,
    not the other way around."""
    return house_radius_m(burg, rules) / rules["house_built_share"]


def _square_reach(types, group, rules, code=""):
    """(half along, half across) of a landmark's open square out to the far
    kerb of the lane round it — the ground no house of this settlement may
    take — or None when the group has no landmark."""
    lm = _pick_landmark(types, group, code)
    if lm is None:
        return None
    hx, hz = half_extents(types[lm])
    e = float(rules["house_plaza_m"]) + 2.0 * float(rules["lane_half_width_m"])
    return hx + e, hz + e


def cluster_radius_m(burg, rules, types):
    """house_radius_m grown by the landmark's open square (house_plaza_m):
    the houses keep the ground their group's density gives
    them, and the square is added to it rather than taken out of it."""
    r = house_radius_m(burg, rules)
    reach = _square_reach(types, str(burg.get("group", "village")), rules, str(burg.get("burg_code", "")))
    if reach is None:
        return r
    return math.sqrt(r * r + 4.0 * reach[0] * reach[1] / math.pi)


def town_reach_m(burg, rules, types):
    """How far from its landmark a settlement's houses and wall may take ground
    or ask who took it."""
    built = [t for t in types.values() if t["role"] in ("house", "barn", "landmark")]
    half = max((math.hypot(half_extents(t)[0], half_extents(t)[1] * (1.0 + float(t.get("stretch") or 0.0)))
                for t in built), default=0.0)
    return max(cluster_radius_m(burg, rules, types) + half, float(rules["wall_min_r_m"])) \
        + float(rules["wall_margin_m"]) + 2.0 * (float(rules["wall_clear_m"]) + _wall_half(types)) \
        + float(rules["house_gap_m"])


def square_inner_m(burg, rules, types):
    """How near its landmark's centre the first house can stand: the square's
    shorter reach (0 with no landmark). The ring quotas start here."""
    reach = _square_reach(types, str(burg.get("group", "village")), rules, str(burg.get("burg_code", "")))
    return 0.0 if reach is None else min(reach)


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


def _pick(rng, types, role, group, t=0.0, rules=None, tables=None):
    """One type of this role by weight. `t` is how far out the house stands
    (0 the core, 1 the rim of the cluster): past `house_rim_frac` a type's
    `rim_mul` scales its weight (cottages crowd the edge, townhouses thin
    out); inside it a type the group does NOT allow may stray in by its
    `stray_weight` (a workshop in a village's core). A table without those
    columns draws by `weight` alone. `tables` ({} to begin with) keeps the
    shares between the draws of one settlement."""
    rim = t >= float((rules or {}).get("house_rim_frac", 1.0))
    if tables is None:
        tables = {}
    if (role, rim) not in tables:
        tables[(role, rim)] = _shares(types, role, group, rim)
    keys, upto = tables[(role, rim)]
    return keys[bisect.bisect_right(upto, rng.random())] if keys else None


def _shares(types, role, group, rim):
    """(the types of `role` this group draws from, each one's running share of
    their weights): see _pick."""
    keys, ws = [], []
    for k in sorted(types):
        r = types[k]
        if r["role"] != role:
            continue
        if _group_allows(group, r["min_group"]):
            w = float(r["weight"]) * (float(r.get("rim_mul") or 1.0) if rim else 1.0)
        elif not rim and role == "house":
            w = float(r.get("stray_weight") or 0.0)
        else:
            w = 0.0
        if w > 0.0:
            keys.append(k)
            ws.append(w)
    w = np.array(ws, dtype=np.float64)
    upto = np.cumsum(w / w.sum()) if keys else w
    return keys, (upto / upto[-1]).tolist() if keys else []


def palette_of(code, salt, palettes):
    """Which of `palettes` colour palettes a settlement wears: a stable hash
    of its code, `salt` apart for the wall and the roof."""
    return _seed("%s|%s" % (code, salt)) % max(int(palettes), 1)


def assign_variants(rows, code, rules, types):
    """Give every row of one settlement its `wall` and `roof` tint index
    so that its houses do not repeat: the settlement wears one
    wall palette and one roof palette (palette_of), each house a colour of
    those, and no house takes the (type, wall, roof) of another within
    `house_variant_clear_m` while another pair of the palette is free.
    Deterministic from the burg's code and the rows' order. Positions are in
    metres in any one frame."""
    pw, sw = int(rules.get("house_wall_palettes", 1)), int(rules.get("house_wall_palette_size", 1))
    pr, sr = int(rules.get("house_roof_palettes", 1)), int(rules.get("house_roof_palette_size", 1))
    if pw * sw <= 1 and pr * sr <= 1:
        return rows
    clear = float(rules.get("house_variant_clear_m", 0.0))
    wall0 = palette_of(code, "wall", pw) * sw
    roof0 = palette_of(code, "roof", pr) * sr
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

    The per-group house counts lie close together (house_count_<group>), so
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


def _find_landmark_spot(cx, cy, land, vw, vh, shore_m, bound_m, free=None, drop=None,
                        max_drop=None, room=None, room_share=1.0, off_street=None, step=11.0):
    """The nearest point to the burg's own centre that stands on land with
    its shore buffer clear, searched in rings out to bound_m; None if
    nothing within it passes ("never in the sea" is structural even for the
    landmark).

    `free(ox, oz)` refuses taken ground as well: the pack's roads meet AT a
    burg's own point, and a riverside burg's lies ON its river, so the one
    building a settlement is read by would stand in the crossing or the water.

    `drop(ox, oz)` is how far the ground falls across the landmark's own
    footprint there (the runtime
    stands it on its highest ground over a foundation down to its lowest,
    and a church across a 155 m fall would stand on a tower of stone). The nearest
    spot within `max_drop` wins; when none is, the flattest spot searched.

    `room(ox, oz)` is the share of the settlement's ground round a spot that
    can be built on: a spot with less than `room_share` of the best one's is
    passed over, so a town is not laid out over a cliff or a bay for the sake
    of a few metres. `off_street(spots)` is what each of the spots left costs
    in metres for standing back from a road, added to how far off it is."""
    def _ok(vx, vy):
        if not (0 <= vx < vw and 0 <= vy < vh):
            return False
        if float(land[int(vy), int(vx)]) < 0.5:
            return False
        if not _dry(land, vx, vy, vw, vh, shore_m):
            return False
        return True

    level = []    # (room, ox, oz) of every spot that will do, the nearest first
    best = None   # (drop, ox, oz) of the flattest spot that passed _ok
    candidates = [(0.0, 0.0)]
    ring = 1
    while (ring - 1) * step < bound_m:
        rad = min(ring * step, bound_m)
        for a in range(16):
            ang = a * (2.0 * math.pi / 16.0)
            candidates.append((rad * math.cos(ang), rad * math.sin(ang)))
        if rad >= bound_m:
            break
        ring += 1
    for ox, oz in candidates:
        vx, vy = cx + ox / VERTEX_M, cy + oz / VERTEX_M
        if not _ok(vx, vy) or (free is not None and not free(ox, oz)):
            continue
        d = 0.0 if drop is None else drop(ox, oz)
        if max_drop is None or d <= max_drop:
            if room is None:
                return ox, oz
            level.append((room(ox, oz), ox, oz))
            continue
        if best is None or d < best[0]:
            best = (d, ox, oz)
    if level:
        enough = room_share * max(r for r, _x, _z in level)
        spots = [(ox, oz) for r, ox, oz in level if r >= enough]
        far = np.hypot(*np.array(spots).T) + (0.0 if off_street is None else off_street(spots))
        return spots[int(np.argmin(far))]
    return None if best is None else (best[1], best[2])


def _walk_lane(rng, lanes, x0, z0, bearing, r_house, step, wander,
               branch_chance, max_depth, depth, max_steps):
    """One lane, grown as a random walk from (x0, z0) outward on `bearing`
    (degrees, 0 = +z, 90 = +x — the same convention a house's own facing
    yaw uses), heading perturbed by up to ±wander a step; a child lane may
    fork off at each step while depth allows, with a shorter step budget
    than its parent so the network thins as it branches rather than filling
    the whole cluster with backbone. Appends every lane of at least one
    step (its own and every child's) to `lanes` in place."""
    pts = [(x0, z0, bearing)]
    x, z = x0, z0
    steps = 0
    while math.hypot(x, z) <= r_house and steps < max_steps:
        bearing = bearing + rng.uniform(-wander, wander)
        rad = math.radians(bearing)
        x = x + step * math.sin(rad)
        z = z + step * math.cos(rad)
        pts.append((x, z, bearing))
        steps += 1
        if depth < max_depth and rng.random() < branch_chance:
            side = 1.0 if rng.random() < 0.5 else -1.0
            child_bearing = bearing + side * rng.uniform(40.0, 70.0)
            child_budget = max(int((max_steps - steps) * 0.6), 2)
            _walk_lane(rng, lanes, x, z, child_bearing, r_house, step, wander,
                       branch_chance, max_depth, depth + 1, child_budget)
    if len(pts) > 1:
        lanes.append(pts)


def _grow_lanes(rng, r_house, rules):
    """The settlement's lane network: lane_seeds lanes leave the centre on
    roughly even bearings (each jittered so they are not a spoked wheel),
    each a branching random walk out to r_house. Baked once per burg from
    its own seeded stream, never recomputed at runtime."""
    lanes = []
    n_seeds = max(int(rules["lane_seeds"]), 1)
    step = float(rules["lane_step_m"])
    wander = float(rules["lane_wander_deg"])
    branch_chance = float(rules["lane_branch_chance"])
    max_depth = int(rules["lane_max_depth"])
    # generous: the walk wanders rather than making straight for the rim, so
    # its step BUDGET must outlast the distance test that actually stops it
    max_steps = max(int(math.ceil(r_house / max(step, 1e-6))) * 4 + 4, 4)
    base = rng.uniform(0.0, 360.0)
    for i in range(n_seeds):
        bearing = base + i * (360.0 / n_seeds) + rng.uniform(-15.0, 15.0)
        _walk_lane(rng, lanes, 0.0, 0.0, bearing, r_house, step, wander,
                   branch_chance, max_depth, 0, max_steps)
    return lanes


def _resample_lane(lane, plot_step_m):
    """(x, z, bearing_deg) every plot_step_m of arc length along a lane's
    own polyline — the frontage a house can stand against."""
    if len(lane) < 2:
        return []
    cum = [0.0]
    for i in range(len(lane) - 1):
        x0, z0, _ = lane[i]
        x1, z1, _ = lane[i + 1]
        cum.append(cum[-1] + math.hypot(x1 - x0, z1 - z0))
    total = cum[-1]
    if total < 1e-6:
        return []
    out = []
    d = 0.0
    seg = 0
    n_seg = len(lane) - 1
    while d <= total:
        while seg < n_seg - 1 and cum[seg + 1] < d:
            seg += 1
        x0, z0, _ = lane[seg]
        x1, z1, b1 = lane[seg + 1]
        seg_len = max(cum[seg + 1] - cum[seg], 1e-6)
        t = (d - cum[seg]) / seg_len
        out.append((x0 + (x1 - x0) * t, z0 + (z1 - z0) * t, b1))
        d += plot_step_m
    return out


def _frontage_candidates(lanes, plot_step_m, r_house):
    """(d0, x, z, bearing_deg, side) for every plot offered along every
    lane's own frontage, both sides, sorted nearest-centre first — geometry
    only, before any type is picked or any mask applied (`side` is +1/-1,
    the perpendicular a house at that plot would face: bearing + side*90)."""
    out = []
    for lane in lanes:
        for x, z, bearing in _resample_lane(lane, plot_step_m):
            d0 = math.hypot(x, z)
            if d0 > r_house:
                continue
            for side in (1.0, -1.0):
                out.append((d0, x, z, bearing, side))
    out.sort(key=lambda c: (c[0], c[3], c[4]))
    return out


def _nearest_lanes(lanes, points):
    """(distance_m, bearing_deg), an array each, of the lane point nearest each
    of `points` (n x 2) — the local street's own direction, for a block-fill
    house that reads as belonging to that street rather than spun by its own
    hash. The distances are inf with no lanes at all."""
    segs = np.array([(x0, z0, x1 - x0, z1 - z0, b1) for lane in lanes
                     for (x0, z0, _b0), (x1, z1, b1) in zip(lane, lane[1:])], np.float64).reshape(-1, 5)
    near, bearing = np.full(len(points), np.inf), np.zeros(len(points))
    if not len(segs):
        return near, bearing
    x0, z0, dx, dz, turn = segs.T
    len2 = dx * dx + dz * dz
    flat = len2 < 1e-9
    for i in range(0, len(points), 1024):
        x, z = points[i:i + 1024, 0, None], points[i:i + 1024, 1, None]
        t = np.where(flat, 0.0, np.clip(((x - x0) * dx + (z - z0) * dz) / np.where(flat, 1.0, len2), 0.0, 1.0))
        ox, oz = x - (x0 + t * dx), z - (z0 + t * dz)
        d = np.hypot(ox, oz)
        best = np.argmin(d, axis=1)
        least = d[np.arange(len(d)), best]
        # two segments meet at a lane's bend, and a point nearest the bend is as
        # far from both but for the last bit: math.hypot, the same on every
        # machine, says which
        level = d <= least[:, None] + 1e-6
        for j in np.flatnonzero(level.sum(axis=1) > 1):
            best[j] = min(np.flatnonzero(level[j]), key=lambda s: math.hypot(ox[j, s], oz[j, s]))
        near[i:i + 1024], bearing[i:i + 1024] = least, turn[best]
    return near, bearing


class _Site:
    """The ground a settlement may build on, by the bake's vertices: dry with
    `shore_m` round it (_dry) and no steeper than house_max_slope (_slope), read
    once for the square of `reach_m` round the vertex (cx, cy)."""

    def __init__(self, foot, land, height, cx, cy, reach_m, shore_m, rules, vw, vh):
        r = int(math.ceil(reach_m / VERTEX_M)) + 1
        self.x0, self.x1 = max(int(cx) - r, 0), min(int(cx) + r + 1, vw)
        self.y0, self.y1 = max(int(cy) - r, 0), min(int(cy) + r + 1, vh)
        ys, xs = np.arange(self.y0, max(self.y1, self.y0)), np.arange(self.x0, max(self.x1, self.x0))
        self.__foot = foot[np.ix_(ys, xs)].astype(np.float64)
        e, w = np.minimum(xs + 1, vw - 1), np.maximum(xs - 1, 0)
        s, n = np.minimum(ys + 1, vh - 1), np.maximum(ys - 1, 0)

        def ground(iy, ix):
            return height[np.ix_(iy, ix)].astype(np.float64)
        dx = (ground(ys, e) - ground(ys, w)) / np.maximum((e - w) * VERTEX_M, 1e-6)
        dy = (ground(s, xs) - ground(n, xs)) / np.maximum((s - n) * VERTEX_M, 1e-6)[:, None]
        firm = np.hypot(dx, dy) <= rules["house_max_slope"]
        rad = max(int(math.ceil(shore_m / VERTEX_M)), 0)
        for oy in range(-rad, rad + 1):
            for ox in range(-rad, rad + 1):
                iy, ix = ys + oy, xs + ox
                inside = ((iy >= 0) & (iy < vh))[:, None] & ((ix >= 0) & (ix < vw))
                firm &= inside & (land[np.ix_(np.clip(iy, 0, vh - 1), np.clip(ix, 0, vw - 1))] > 0.5)
        self.__firm = firm

    def built_on(self, foot_min):
        """The mask of its vertices that will do where the built ground is
        `foot_min` or more."""
        return self.__firm & (self.__foot >= foot_min)


def _landmark_site(burg, rules, types, land, height, k, vw, vh, ground, yaw0, r_house):
    """(landmark type, yaw, (x_m, z_m) from the burg's point) for a
    settlement: the nearest spot to the burg's own point clear of the drawn
    roads, the rivers and other settlements, facing the nearest road (`yaw0`
    with none by); the spot is None when no ground within reach takes it, and
    the type None when the group allows no landmark at all."""
    group = str(burg.get("group", "village"))
    landmark = _pick_landmark(types, group, str(burg["burg_code"]))
    if landmark is None:
        return None, 0.0, None
    cx, cy = float(burg["x"]) * k, float(burg["y"]) * k
    shore_m = (rules["house_port_shore_min_m"] if int(burg.get("is_port", 0) or 0)
               else rules["house_shore_min_m"])
    # the landmark stands within the cluster it is meant to stand in, so the
    # burg's own point stays in its town
    search_m = min(float(rules["house_landmark_search_m"]), r_house)
    half = half_extents(types[landmark])
    road, river = float(rules.get("house_road_clear_m", 0.0)), float(rules.get("house_river_clear_m", 0.0))
    gap = float(rules["house_gap_m"])

    turn = 0.0

    streets = {}   # the bearing to the nearest road from each spot asked

    def yaw_at(ox, oz):
        if (ox, oz) not in streets:
            streets[(ox, oz)] = ground.bearing_to_line(ROAD, ox, oz, r_house)
        b = streets[(ox, oz)]
        return yaw0 if b is None else float(round((b + turn) % 360.0, 2))

    def drop(ox, oz):
        return _footprint_drop(height, cx + ox / VERTEX_M, cy + oz / VERTEX_M, half, yaw_at(ox, oz), vw, vh)

    # the ground the settlement could build on round a spot, by the vertex
    reach = int(math.ceil((max(search_m, float(rules["house_landmark_search_m"])) + r_house) / VERTEX_M)) + 1
    x0, y0 = int(cx) - reach, int(cy) - reach
    yy, xx = np.mgrid[y0:y0 + 2 * reach + 1, x0:x0 + 2 * reach + 1]
    ix, iy = np.clip(xx, 1, vw - 2), np.clip(yy, 1, vh - 2)
    fall = np.hypot(height[iy, ix + 1] - height[iy, ix - 1], height[iy + 1, ix] - height[iy - 1, ix]) / (2.0 * VERTEX_M)
    good = (land[iy, ix] > 0.5) & (fall <= rules["house_max_slope"]) & (ix == xx) & (iy == yy)

    def room(ox, oz):
        near = np.hypot(xx - cx - ox / VERTEX_M, yy - cy - oz / VERTEX_M) * VERTEX_M <= r_house
        return float(good[near].mean())
    # a walled town's wall runs between its landmark and the shore
    walled = "walls" in str(burg.get("features", "")).split("|")
    own_shore = max(shore_m, float(rules["house_shore_min_m"])) if walled else shore_m

    def dry(ox, oz):
        return _footprint_dry(land, cx + ox / VERTEX_M, cy + oz / VERTEX_M, half, yaw_at(ox, oz), vw, vh, own_shore)

    def off_street(spots):
        back = ground.distances(ROAD, spots, 2.0 * r_house) - half[0] - road
        return float(rules.get("house_landmark_street_weight", 0.0)) * np.clip(back, 0.0, r_house)

    def search(gaps, whole, step=11.0, side=0.0, bound=search_m):
        nonlocal turn
        turn = side
        spot = _find_landmark_spot(cx, cy, land, vw, vh, shore_m, bound,
                                   free=lambda ox, oz: ground.clear(ox, oz, half, yaw_at(ox, oz), gaps)
                                   and (not whole or dry(ox, oz)),
                                   step=step, room=room, room_share=float(rules.get("house_landmark_room_share", 1.0)),
                                   off_street=off_street,
                                   drop=drop, max_drop=float(rules["house_landmark_max_drop_m"]))
        return None if spot is None else \
            (landmark, yaw_at(*spot), (float(round(spot[0], 2)), float(round(spot[1], 2))))

    others = {BUILDING: gap, SQUARE: gap}
    clear = {ROAD: road, RIVER: river, **others}
    site = search(clear, True)
    if site is not None:
        return site
    # A settlement always shows its landmark. Clear ground is a look rule and
    # the sea gate the structural one: a cluster with no dry spot at all has
    # no landmark, and in any other the search goes on — in finer rings, with
    # the landmark's side to the road, then past its own cluster — and where
    # all of that fails the road gives way, then the river and the shore under
    # its own walls, rather than the settlement disappearing.
    last = search({BUILDING: gap}, False)
    if last is None:
        return landmark, yaw0, None
    return search(clear, True, step=3.0) or search(clear, True, step=3.0, side=90.0) \
        or search(clear, True, bound=float(rules["house_landmark_search_m"])) \
        or search({RIVER: river, **others}, True) or last


def _draw_plan(burg, rules, types):
    """The first draws of a settlement's own stream: (rng, its lanes, the yaw
    its landmark takes with no road by)."""
    rng = np.random.default_rng(_seed(str(burg["burg_code"])))
    lanes = _grow_lanes(rng, cluster_radius_m(burg, rules, types), rules)
    return rng, lanes, float(round(rng.uniform(0.0, 360.0), 2))


def landmark_of(burg, rules, types, land, height, k, vw, vh, ground=None):
    """(type, yaw, spot) of this settlement's landmark — the spot in metres
    from the burg's own point, None when nothing takes it — so the bake can
    stamp the built ground round it and level its terrace BEFORE the houses
    are placed, then hand it to place() as `site`. The landmark and its open
    square are taken on `ground` (in offsets from the burg's point)."""
    ground = ground or taken_ground.TakenGround()
    yaw0 = _draw_plan(burg, rules, types)[2]
    site = _landmark_site(burg, rules, types, land, height, k, vw, vh, ground, yaw0,
                          cluster_radius_m(burg, rules, types))
    if site[2] is not None:
        (hd, hw), plaza = half_extents(types[site[0]]), float(rules["house_plaza_m"])
        ground.add_rect(BUILDING, site[2][0], site[2][1], (hd, hw), site[1])
        ground.add_rect(SQUARE, site[2][0], site[2][1], (hd + plaza, hw + plaza), site[1])
    return site


def level_pad(height, vx, vy, half, yaw_deg, rules, land=None, wet=None):
    """Level the ground under a landmark and its square IN PLACE (a palace on a hillside would stand on a tower of its own stone
    footing and read as a skyscraper): every vertex inside the landmark's
    rectangle grown by house_plaza_m and one vertex takes the mean height
    there — cut on the uphill side, fill on the downhill — and the ground
    eases back to the hill over house_pad_blend_m. The sea and a river's
    channel and banks (`land`, `wet`) are never touched. `vx`, `vy` are the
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
    height[y0:y1, x0:x1] = sub + (target - sub) * w


def _port_bearing(vx, vy, rules, height, sea_y, water):
    """The bearing a port's pier would take from its centre (vertex coords
    `vx`, `vy`), walked as harbour() walks it: (rise, shore_m, dx, dz) of the
    NEAREST low shore (pier_max_shore_m or less over the sea, `rise` 0) with
    pier_len_m of open `water` beyond it, else of the nearest high one, or
    None when no bearing within pier_search_m has open water."""
    vh, vw = height.shape
    step, plen = float(rules["pier_step_m"]), float(rules["pier_len_m"])
    reach, max_shore = float(rules["pier_search_m"]), float(rules["pier_max_shore_m"])

    def at(d, dx, dz):
        ix, iy = int(round(vx + dx * d / VERTEX_M)), int(round(vy + dz * d / VERTEX_M))
        if ix < 0 or iy < 0 or ix >= vw or iy >= vh:
            return None
        return bool(water[iy, ix]), float(height[iy, ix])

    low = high = None
    deg = 0.0
    while deg < 360.0:
        a = math.radians(deg)
        dx, dz = math.cos(a), math.sin(a)
        d, shore, last_h = 0.0, None, None
        while d <= reach:
            v = at(d, dx, dz)
            if v is None:
                break
            if v[0]:
                shore = d
                break
            last_h = v[1]
            d += step
        if shore is not None and last_h is not None:
            s, clear = shore, True
            while s <= shore + plen:
                v = at(s, dx, dz)
                if v is None or not v[0]:
                    clear = False
                    break
                s += step
            if clear:
                rise = last_h - sea_y
                if rise <= max_shore:
                    if low is None or shore < low[1]:
                        low = (0.0, shore, dx, dz)
                elif high is None or shore < high[1]:
                    high = (rise, shore, dx, dz)
        deg += float(rules["pier_bearing_step_deg"])
    return low if low is not None else high


def port_plain(burg, height, vx, vy, rules, types, sea_y, water, land=None, wet=None):
    """Lower a cliff port onto a coastal plain IN PLACE: a cliff-edge
    port stands on plain ground and takes the timber pier.

    A port is lowered when its harbour bearing (_port_bearing) rises over
    pier_max_shore_m, OR — while port_plain_lofty is 1 — when its built ground (cluster_radius_m /
    house_built_share round its landmark at `vx`, `vy`) stands, by its median,
    pier_stair_town_rise_m or more over the sea though a low shore is in reach
    (a town on a cliff top). Its built ground and a corridor from there to the
    shore — port_plain_corridor_m wide, and never narrower than the built
    ground, so the plain opens to the sea as a cove, not a bowl — are cut to
    sea_y + port_plain_rise_m. The ground eases back over a blend of
    max(port_plain_blend_m, 1.5 * cut / port_plain_max_grade) (smoothstep's
    steepest is 1.5 / blend) and the cut there never passes the deepest cut,
    so a hill behind the town is lowered with it, never sliced. Cut only,
    never a fill; the sea and a river's channel (`land`, `wet`) are never
    touched, nor its wet band while port_plain_keep_river_band is 1. A port whose cut would pass port_plain_max_cut_m is left.
    `water` is open water (bake_world's open_water).

    Returns {"cut", "blend", "window", "w"}: the deepest cut in metres (0.0
    nothing to do, None given up — then "need" is the cut it would take), the blend used, the (y0, y1, x0, x1)
    window cut and the cut's weight over it (the texture pass greens the cut
    face by it); window and w are None when nothing was cut."""
    none = {"cut": 0.0, "blend": 0.0, "window": None, "w": None}
    if not int(burg.get("is_port", 0) or 0):
        return none
    bearing = _port_bearing(vx, vy, rules, height, sea_y, water)
    if bearing is None:
        return none
    rise_m, shore, dx, dz = bearing
    target = sea_y + float(rules["port_plain_rise_m"])
    grade = float(rules["port_plain_max_grade"])
    max_cut = float(rules["port_plain_max_cut_m"])
    r_built = cluster_radius_m(burg, rules, types) / float(rules["house_built_share"])
    half_w = max(0.5 * float(rules["port_plain_corridor_m"]), r_built)
    vh, vw = height.shape
    # the widest blend any allowed cut takes, so one window holds every case
    blend_max = max(float(rules["port_plain_blend_m"]), 1.5 * max_cut / grade)
    reach = (max(r_built, shore + half_w) + blend_max) / VERTEX_M + 1
    x0, x1 = max(int(vx - reach), 0), min(int(vx + reach) + 2, vw)
    y0, y1 = max(int(vy - reach), 0), min(int(vy + reach) + 2, vh)
    if x0 >= x1 or y0 >= y1:
        return none
    yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
    px, pz = (xx - vx) * VERTEX_M, (yy - vy) * VERTEX_M
    sub = height[y0:y1, x0:x1]
    keep = np.ones_like(sub)
    if land is not None:
        keep = keep * (land[y0:y1, x0:x1] >= 0.5)
    if wet is not None:
        band = np.clip(wet[y0:y1, x0:x1], 0.0, 1.0)
        # port_plain_keep_river_band 1: a river's channel AND its whole wet
        # band stand untouched; 0: the band takes a cut eased by its wetness
        keep = keep * ((band <= 0.0) if int(rules.get("port_plain_keep_river_band", 1)) else (1.0 - band))
    disc = np.hypot(px, pz) - r_built
    if rise_m <= 0.0:
        # the town's median ground over all its land, the river's band too
        dry = (disc <= 0.0) if land is None else (disc <= 0.0) & (land[y0:y1, x0:x1] >= 0.5)
        ground = sub[dry]
        lofty = ground.size and float(np.median(ground)) - sea_y >= float(rules["pier_stair_town_rise_m"])
        # port_plain_lofty 0: a port with a low shore in reach is never cut
        if not lofty or not int(rules.get("port_plain_lofty", 0)):
            return none
    # metres outside the built disc, and outside the corridor (the segment
    # from the centre to the shore, grown by half its width)
    out_disc = np.maximum(disc, 0.0)
    t_seg = np.clip(px * dx + pz * dz, 0.0, shore)
    out_lane = np.maximum(np.hypot(px - t_seg * dx, pz - t_seg * dz) - half_w, 0.0)
    out = np.minimum(out_disc, out_lane)
    raw = np.maximum(sub - target, 0.0)
    inside = (out <= 0.0) & (keep > 0.0)
    deepest = float(raw[inside].max()) if inside.any() else 0.0
    if deepest <= 0.0:
        return none
    if deepest > max_cut:
        return {"cut": None, "blend": 0.0, "window": None, "w": None, "need": deepest}
    blend = max(float(rules["port_plain_blend_m"]), 1.5 * deepest / grade)
    # the rim's cut is capped at the deepest: a hill behind the town comes
    # down with it, its added slope at most `grade`, never sliced flat
    over = np.minimum(raw, deepest)
    t = np.clip(out / max(blend, 1e-6), 0.0, 1.0)
    w = (1.0 - t * t * (3.0 - 2.0 * t)) * keep
    height[y0:y1, x0:x1] = sub - over * w
    return {"cut": deepest, "blend": blend, "window": (y0, y1, x0, x1), "w": w}


def _square_lane(a, c, yaw_deg, step):
    """A closed lane round a landmark's square: a rectangle `a` out along
    the landmark's facing axis and `c` across it, turned with it, as
    (x, z, bearing_deg) points no more than `step` apart."""
    (fx, fz), (rx, rz) = _axes(yaw_deg)
    corners = [(a, c), (-a, c), (-a, -c), (a, -c), (a, c)]
    pts = []
    for (u0, v0), (u1, v1) in zip(corners, corners[1:]):
        x0, z0 = fx * u0 + rx * v0, fz * u0 + rz * v0
        x1, z1 = fx * u1 + rx * v1, fz * u1 + rz * v1
        bearing = math.degrees(math.atan2(x1 - x0, z1 - z0))
        n = max(int(math.ceil(math.hypot(x1 - x0, z1 - z0) / max(step, 1e-6))), 1)
        for i in range(n):
            t = i / n
            pts.append((x0 + (x1 - x0) * t, z0 + (z1 - z0) * t, bearing))
    pts.append((pts[0][0], pts[0][1], pts[-1][2]))
    return pts


def place(burg, rules, types, foot, land, height, k, vw, vh, debug_counts=None, ground=None, site=None):
    """The houses of one settlement, ranked from the centre outward.

    `foot`, `land`, `height` are the bake's vertex-resolution arrays; `k` is
    vertices per pack px. Offsets come back in metres from the burg's centre,
    +x east and +z south, matching the world frame's axes.

    A settlement whose own centre, and everything within
    min(house_landmark_search_m, r_house) of it, is water gets no landmark
    and no houses: an empty list. The landmark's own search never reaches
    past r_house, so it can never land in the buffer ring beyond the
    cluster's own houses.

    The layout, centred on the landmark's own spot (which moves off water
    or a slope; the houses move with it): an open square round the
    landmark (house_plaza_m) ringed by a lane, a branching lane network
    grown out from the centre, house rectangles packed first along the
    drawn roads that pass (`ground`'s: the town's main streets, which the
    houses front and never stand on), then along the lanes' frontage (both
    sides, oriented to face the lane), then whatever block is left between lanes filled with a jittered
    close-spaced grid — oriented to the nearest lane, not spun independently
    — until the group's target count is reached or candidates run out.

    `ground` is the taken ground in offsets from the burg's point, and every
    house placed is added to it; `site` is what landmark_of chose there, its
    landmark already taken on it.

    `debug_counts`, if a dict is passed, is updated in place with
    {"frontage": n, "infill": n} — how many non-landmark houses each pass
    actually placed (test-only introspection; the returned rows are
    unchanged either way, so a caller that never passes it sees no
    difference).
    """
    code = str(burg["burg_code"])
    group = str(burg.get("group", "village"))
    ground = ground or taken_ground.TakenGround()
    if site is None:
        site = landmark_of(burg, rules, types, land, height, k, vw, vh, ground)
    rng, lanes, _yaw = _draw_plan(burg, rules, types)
    cx, cy = float(burg["x"]) * k, float(burg["y"]) * k
    r_house = cluster_radius_m(burg, rules, types)
    r_inner = square_inner_m(burg, rules, types)
    shore_m = (rules["house_port_shore_min_m"] if int(burg.get("is_port", 0) or 0)
               else rules["house_shore_min_m"])

    rows = []
    pass_counts = {"frontage": 0, "infill": 0}

    landmark, yaw0, spot = site
    if landmark is not None and spot is None:
        return []
    # THE SETTLEMENT STANDS ROUND ITS LANDMARK, not round its burg's point (a palace moved 59 m
    # onto level ground would have every house to one side of it). Everything below is laid out in a frame
    # centred on the landmark's own spot, and shifted back at the end.
    lx, lz = spot if spot is not None else (0.0, 0.0)
    cx, cy = cx + lx / VERTEX_M, cy + lz / VERTEX_M
    ground = ground.at(lx, lz)
    half_w = float(rules["lane_half_width_m"])
    if landmark is not None:
        rows.append({"burg_code": code, "rank": 0, "x_m": 0.0, "z_m": 0.0, "yaw_deg": yaw0,
                     "type": landmark, "scale": 1.0,
                     "height_scale": landmark_height_scale(types[landmark], rules)})
        # an open square round it, and a lane round the square: the first
        # houses face the landmark from every side rather than all turning
        # to whichever radial lane happens to pass
        hx, hz = half_extents(types[landmark])
        plaza = float(rules["house_plaza_m"])
        lanes = lanes + [_square_lane(hx + plaza + half_w, hz + plaza + half_w, yaw0,
                                      float(rules["lane_step_m"]))]

    n_target = house_count(burg, rules)
    gap = float(rules["house_gap_m"])
    road_clear = float(rules.get("house_road_clear_m", 0.0))
    gaps = {ROAD: road_clear, RIVER: float(rules.get("house_river_clear_m", 0.0)), BUILDING: gap, SQUARE: gap}
    jitter = float(rules["house_yaw_jitter_deg"])
    street_jitter = float(rules.get("house_street_jitter_deg", jitter))
    # the drawn roads through the settlement: its main streets
    streets = ground.courses_near(ROAD, 0.0, 0.0, r_house, float(rules["lane_step_m"]))
    barn_r = rules["house_barn_ratio"] * r_house
    hmin, hmax = float(rules["house_height_min"]), float(rules["house_height_max"])
    span = hmax - hmin
    scale_min = float(rules["house_edge_scale_min"])
    sj = float(rules.get("house_scale_jitter", 0.08))
    vrng = np.random.default_rng(_seed(code + "|stretch"))

    # Filling greedily nearest-first up to a flat
    # n_target and then stopping would cut a hard circle -- full density right up
    # to whatever radius the count happens to run out at, then NOTHING,
    # however far short of r_house that falls. So
    # instead of one flat budget the target is split into
    # house_edge_rings concentric quotas, richest at the centre and thinning
    # by house_edge_falloff_gamma toward the rim -- even where the outer
    # rings' own quotas round down to a handful or to zero (a village's 8
    # rings at gamma 1.5 round to [8,6,4,3,2,1,1,0]), the uncapped top-up
    # (see the "3b. TOP UP" comment below) still spends there, so the
    # cluster is designed to reach close to r_house rather than stopping
    # wherever a single dense core exhausts the count.
    n_rings = max(int(rules["house_edge_rings"]), 1)
    gamma = float(rules["house_edge_falloff_gamma"])
    weights = [(1.0 - (i + 0.5) / n_rings) ** gamma for i in range(n_rings)]
    wsum = sum(weights) or 1.0
    quotas = [int(round(n_target * w / wsum)) for w in weights]
    diff = n_target - sum(quotas)
    guard = 0
    while diff != 0 and guard < 10 * n_rings:
        idx = guard % n_rings
        if diff > 0:
            quotas[idx] += 1
            diff -= 1
        elif quotas[idx] > 0:
            quotas[idx] -= 1
            diff += 1
        guard += 1
    ring_counts = [0] * n_rings
    tables = {}   # _pick's

    # Lane frontage alone can supply essentially
    # the WHOLE target before block fill ever gets a slot, and then the blocks
    # between lanes stay empty and the town
    # reads as a starburst of strings rather than a compact, messy mass.
    # house_frontage_share caps what frontage may take of EACH ring's own
    # quota (not a single flat share of the total), so the cap works WITH
    # the edge-feathering rings rather than against them -- a ring's leftover
    # share is always available to block fill (frontage is gated on this
    # smaller share; infill is still gated on the ring's FULL quota, so it
    # picks up whatever frontage did not spend, including all of it if
    # frontage's own lanes never reached that ring at all).
    frontage_share = float(rules["house_frontage_share"])
    frontage_cap = [int(round(q * frontage_share)) for q in quotas]

    def _ring_of(d):
        # the rings span the ground OUTSIDE the landmark's square, so the
        # richest quota is the first row of houses round it, not the square
        idx = int((d - r_inner) / max(r_house - r_inner, 1e-6) * n_rings)
        return min(max(idx, 0), n_rings - 1)

    # the least ground any house here takes, whichever way it is turned
    core = min((min(half_extents(t)[0], half_extents(t)[1] * (1.0 - float(t.get("stretch") or 0.0)))
                for t in types.values() if t["role"] in ("house", "barn")), default=0.0)
    core_gaps = {kind: g + core for kind, g in gaps.items()}

    firm = _Site(foot, land, height, cx, cy, r_house, shore_m, rules, vw, vh)
    settled = firm.built_on(rules["house_foot_min"])

    def _open_ground(ox, oz):
        """Whether any house at all could stand at a spot."""
        d = math.hypot(ox, oz)
        vx, vy = cx + ox / VERTEX_M, cy + oz / VERTEX_M
        if d > r_house or d < 1e-6 or not (0 <= vx < vw and 0 <= vy < vh):
            return False
        return bool(settled[int(vy) - firm.y0, int(vx) - firm.x0]) \
            and ground.clear(ox, oz, (0.0, 0.0), 0.0, core_gaps)

    def _open_spots(spots, foot_min):
        """Those of `spots` ((n x 3): how far out, x, z) where any house at all
        could stand: what is cheap to ask before a type is picked and a lane
        found."""
        vx, vy = cx + spots[:, 1] / VERTEX_M, cy + spots[:, 2] / VERTEX_M
        spots = spots[(vx >= 0) & (vx < vw) & (vy >= 0) & (vy < vh)]
        ix = (cx + spots[:, 1] / VERTEX_M).astype(np.int64) - firm.x0
        iy = (cy + spots[:, 2] / VERTEX_M).astype(np.int64) - firm.y0
        spots = spots[(settled if foot_min is None else firm.built_on(foot_min))[iy, ix]]
        return spots[ground.open_points(spots[:, 1:], core_gaps)]

    def _try_place(ox, oz, yaw, pick, ring, known_open=False):
        d = math.hypot(ox, oz)
        # the type's own width stretch: drawn from its own
        # stream so the layout's rng is untouched; the rectangle reserved is
        # the stretched one
        st = float(types[pick].get("stretch") or 0.0)
        stretch = 1.0 + float(vrng.uniform(-st, st)) if st > 0.0 else 1.0
        if not known_open and not _open_ground(ox, oz):
            return None
        vx, vy = cx + ox / VERTEX_M, cy + oz / VERTEX_M
        half = half_extents(types[pick])
        half = (half[0], half[1] * stretch)
        # (no part may sink under the ground): the runtime stands a house on
        # its highest ground over a foundation down to its lowest, so a plot
        # the ground falls across by more than this would stand on a tower
        # of stone -- the house is placed elsewhere instead
        if _footprint_drop(height, vx, vy, half, yaw, vw, vh) > rules["house_max_drop_m"]:
            return None
        if not ground.clear(ox, oz, half, yaw, gaps):
            return None
        # taper size AND height into the rim ("visibly smaller and lower",
        # not merely sparser) -- against
        # the nominal r_house, which the ring quotas reach
        t = float(np.clip(d / max(r_house, 1e-6), 0.0, 1.0))
        base_h = hmax - span * t
        hj = float(rules.get("house_height_jitter", 0.3))
        h_jitter = rng.uniform(-hj * span, hj * span) if span > 0 else 0.0
        height_scale = float(np.clip(base_h + h_jitter, hmin, hmax))
        base_scale = 1.0 - (1.0 - scale_min) * t
        ground.add_rect(BUILDING, ox, oz, half, yaw)
        rows.append({"burg_code": code, "rank": 0, "x_m": float(round(ox, 2)),
                     "z_m": float(round(oz, 2)), "yaw_deg": float(round(yaw % 360.0, 2)),
                     "type": pick, "stretch": float(round(stretch, 3)),
                     "scale": float(round(base_scale * rng.uniform(1.0 - sj, 1.0 + sj), 3)),
                     "height_scale": float(round(height_scale, 3))})
        ring_counts[ring] += 1
        return half

    # 2. pack houses along their frontage, both sides, nearest to the centre
    # first, gated by each candidate's own ring quota rather than a flat cap
    plot_step = float(rules["plot_step_m"])
    frontage = [c + (None,) for c in _frontage_candidates(lanes, plot_step, r_house)]
    street_front = [c + (wide,) for run, wide in streets for c in _frontage_candidates([run], plot_step, r_house)]
    street_front.sort(key=lambda c: c[:5])
    frontage = street_front + frontage   # a main street is built up before the back lanes

    def _frontage_pass(enforce_quota):
        for d0, x, z, bearing, side, street in frontage:
            if sum(pass_counts.values()) >= n_target:
                break
            ring = _ring_of(d0)
            # capped by its OWN share of the ring's quota, not the ring's
            # full quota -- the rest is reserved for block fill; the leftover pass below (enforce_quota=False)
            # is what lets frontage claim more if infill can't spend it
            if enforce_quota and ring_counts[ring] >= frontage_cap[ring]:
                continue   # frontage's own share of this band is spent
            role = "barn" if d0 > barn_r else "house"
            pick = _pick(rng, types, role, group, d0 / max(r_house, 1e-6), rules, tables)
            if pick is None:
                continue
            turn = rng.uniform(-jitter, jitter)
            if street is None:
                offset = half_w + 0.5 * float(types[pick]["footprint_m"])
            else:
                # its front on the street's edge, however it is turned
                turn *= street_jitter / max(jitter, 1e-6)
                hd, hw = half_extents(types[pick])
                hw *= 1.0 + float(types[pick].get("stretch") or 0.0)
                offset = street + road_clear + 0.05 + hd * abs(math.cos(math.radians(turn))) \
                    + hw * abs(math.sin(math.radians(turn)))
            perp = math.radians(bearing + side * 90.0)
            ox, oz = x + offset * math.sin(perp), z + offset * math.cos(perp)
            # face the lane, not away from it: forward is (sin(yaw), cos(yaw))
            # (_axes' own convention), and the lane sits back along -side*90
            # from the outward perpendicular the plot was offset along, so
            # the house faces its own street
            yaw = bearing - side * 90.0 + turn
            if _try_place(ox, oz, yaw, pick, ring) is not None:
                pass_counts["frontage"] += 1

    _frontage_pass(enforce_quota=True)

    # 3. fill the leftover block between lanes with a jittered close-spaced
    # grid, oriented to the nearest lane rather than spun on its own, same
    # per-ring quota gate topping up whatever frontage left short
    def _build_grid(step):
        """The grid's spots, nearest first, as _open_spots takes them."""
        reach_g = int(math.ceil(r_house / step))
        g = np.arange(-reach_g, reach_g + 1)
        shift = rng.uniform(-0.4, 0.4, (len(g), len(g), 2)) * step
        ox, oz = (g * step + shift[..., 0]).ravel(), (g[:, None] * step + shift[..., 1]).ravel()
        d = np.hypot(ox, oz)
        near = (d <= r_house) & (d >= 1e-6)
        out = np.stack([d, ox, oz], axis=1)[near]
        return out[np.argsort(out[:, 0], kind="stable")]

    grid = _build_grid(plot_step)
    ways = lanes + [run for run, _wide in streets]

    def _infill_pass(enforce_quota, candidates=None, foot_min=None):
        spots = _open_spots(grid if candidates is None else candidates, foot_min)
        still = np.ones(len(spots), bool)   # not taken by a house of this very pass
        lane_ds, lane_bearings = (a.tolist() for a in _nearest_lanes(ways, spots[:, 1:]))
        for i, (d, ox, oz) in enumerate(spots.tolist()):
            if sum(pass_counts.values()) >= n_target:
                break
            ring = _ring_of(d)
            if enforce_quota and ring_counts[ring] >= quotas[ring]:
                continue
            if not still[i]:
                continue
            role = "barn" if d > barn_r else "house"
            pick = _pick(rng, types, role, group, d / max(r_house, 1e-6), rules, tables)
            if pick is None:
                continue
            half = 0.5 * float(types[pick]["footprint_m"])
            if lane_ds[i] < half_w + half:
                continue   # sits over a lane's own clear strip: leave it be
            base_yaw = lane_bearings[i] if ways else float(rng.uniform(0.0, 360.0))
            yaw = base_yaw + rng.uniform(-jitter, jitter)
            taken = _try_place(ox, oz, yaw, pick, ring, known_open=True)
            if taken is not None:
                pass_counts["infill"] += 1
                still &= ~taken_ground.points_too_close(spots[:, 1], spots[:, 2], ox, oz, taken, yaw,
                                                        core_gaps[BUILDING])

    if sum(pass_counts.values()) < n_target:
        _infill_pass(enforce_quota=True)

    # 3b. TOP UP: real terrain (shore, slope, a small island) can leave a
    # ring's own band without enough valid ground to meet its quota, and
    # unlike a single flat budget that shortfall is not automatically spent
    # elsewhere -- so if there is still room after both quota-gated passes,
    # spend it on whatever ring still has candidates, favouring the nearest
    # candidate. This only ever runs once the
    # quota-respecting passes above have genuinely exhausted every ring's
    # own allowance or its own ground -- a settlement with room to spare
    # never reaches here (both loops break out via the count reaching
    # n_target on their very first check)
    # infill runs first here: frontage already had first pick of every ring
    # in pass 2 above, so handing the quota-respecting shortfall to infill
    # FIRST means frontage's uncapped top-up (next) only ever receives what
    # infill genuinely could not place (a block too small, ground infill
    # refuses) -- reversed, frontage's untried candidates soak up nearly
    # every leftover slot before infill gets a turn, far past
    # house_frontage_share
    if sum(pass_counts.values()) < n_target:
        _infill_pass(enforce_quota=False)
    if sum(pass_counts.values()) < n_target:
        _frontage_pass(enforce_quota=False)

    # 3c. FINE-GRID TOP UP: a small or awkwardly
    # shaped site (a harbour village whose buildable land is a narrow wedge,
    # most of its nominal r_house being open water) can leave the whole
    # settlement stuck at the landmark plus one house, not because it has no
    # room, but because the 10 m infill grid never happens to land a
    # candidate in the sliver of land that IS buildable (measured on one
    # such village: the coarse grid found 4 valid spots out of 96 candidates;
    # a grid a third as coarse found 49 out of ~1500). Only runs when the
    # settlement is still short after every pass above -- a normal
    # settlement never reaches here, so this changes nothing for the vast
    # majority that already meet their target
    if sum(pass_counts.values()) < n_target:
        fine_step = plot_step * float(rules["house_small_site_grid_ratio"])
        if fine_step > 1e-6:
            _infill_pass(enforce_quota=False, candidates=_build_grid(fine_step))

    # 3d. LAST-RESORT RELAXED FOOTPRINT: a settlement can also fall short
    # for a second, DIFFERENT cause (seen at chawbigdon, a city):
    # not water, not slope (both fine everywhere in its disc), but the
    # footprint/built-ground mask itself sits at ~0.48 at the settlement's OWN
    # centre and only falls further outward -- the built-ground fray
    # (bake_world.py's own footprint_edge_noise, out of this module's scope)
    # lands low across this settlement's whole disc, on land that is
    # otherwise flat, dry and unremarkable. No amount of denser sampling
    # helps here (100% of even the fine grid fails on foot_min alone), so
    # this is the one hard-coded relaxation: only in this absolute last
    # resort, only after every other pass and the fine grid have all failed,
    # house_foot_min is scaled down by house_small_site_foot_min_ratio. A
    # settlement whose disc is genuinely too steep
    # is correctly left at its landmark: this never
    # touches the slope or shore tests, so a real cliff or a real sea still
    # refuses a house.
    if sum(pass_counts.values()) < n_target:
        relaxed_foot_min = rules["house_foot_min"] * float(rules["house_small_site_foot_min_ratio"])
        fine_step = plot_step * float(rules["house_small_site_grid_ratio"])
        if fine_step > 1e-6:
            _infill_pass(enforce_quota=False, candidates=_build_grid(fine_step), foot_min=relaxed_foot_min)

    # 4. rank dense from the centre out, the landmark pinned at 0
    if landmark is not None:
        rest = rows[1:]
        rest.sort(key=lambda r: math.hypot(r["x_m"], r["z_m"]))
        for i, r in enumerate(rest):
            r["rank"] = i + 1
        rows = [rows[0]] + rest
    else:
        rows.sort(key=lambda r: math.hypot(r["x_m"], r["z_m"]))
        for i, r in enumerate(rows):
            r["rank"] = i

    assign_variants(rows, code, rules, types)
    for r in rows:   # back from the landmark's frame to the burg's own point
        r["x_m"] = float(round(r["x_m"] + lx, 2))
        r["z_m"] = float(round(r["z_m"] + lz, 2))
    if debug_counts is not None:
        debug_counts.update(pass_counts)
    return rows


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


def wall_ring(rows, types, rules, centre, dry_at=None, river_at=None):
    """The wall's line round a settlement's houses: for each of wall_bins
    bearings from `centre` the farthest wall and corner of any building, spread over wall_dilate_bins either way and smoothed (a circular
    [1, 2, 1] pass, wall_smooth_passes times) — never pulled back inside that
    spread, so never inside a building — plus wall_margin_m, never under
    wall_min_r_m. Then each bearing's line is pulled back to the last point
    walking out that `dry_at` ((x, z) -> bool: the coast's land with its shore
    buffer) holds, from its own buildings out — and, when that is no more than
    wall_river_pull_m back, short of where `river_at` (a river's channel)
    begins, past the spread — so the wall runs along the shore and a river's
    near bank, crosses a river that runs through the town (fortify's water
    gate), and always CLOSES, never inside a
    building's own corner; the pulled-back line is eased, only inwards.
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
    for x, z, half in pts:
        dx, dz = x - cx, z - cz
        reach = math.hypot(dx, dz) + half
        b = int(round(math.atan2(dz, dx) / (2 * math.pi) * n)) % n
        raw[b] = max(raw[b], reach)
    k = int(rules["wall_dilate_bins"])
    env = np.max(np.stack([np.roll(raw, i) for i in range(-k, k + 1)]), axis=0)
    r = env.copy()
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


def fortify(burg, rows, rules, types, land, k, vw, vh, ground=None, height=None, centre=None):
    """A walled settlement's wall as house rows: straight sides that
    turn at their corners (wall_sides of wall_ring), each cut into whole `wall`
    modules of about wall_len_m (`stretch` makes them fit), a `wall_gate`
    standing astride each drawn road that crosses the line (at least one, on
    the side nearest a road) and each river (a water gate), a `wall_tower`
    at every corner of wall_tower_turn_deg or more and along a side no more than
    wall_tower_every modules apart, never on a road or in a river, nor within
    wall_tower_gap_m of another tower or a gate. The line keeps wall_shore_m back from the sea,
    off a river's water and, given `height`, back from ground steeper than
    wall_max_slope — a cliff's edge, where a wall would hang
    down the drop (wall_ring) — so the circuit is whole: no
    module is ever left out. Every row faces OUT
    (yaw puts the module's front, +Z, along its outward normal). `ground` is
    the taken ground in offsets from the burg's point. The ring is drawn round
    `centre`, the landmark without it. [] for a settlement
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
    ring = wall_ring(rows, types, rules, centre, dry, river)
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
    if not any(s["gate"] for s in segs):
        away = ground.distances(ROAD, [s["mid"] for s in segs], 4.0 * max(math.hypot(*p) for p in ring))
        segs[int(np.argmin(away))]["gate"] = True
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
    for s in segs:
        if s["gate"]:
            add("wall_gate", s["mid"], s["out"])
        else:
            add("wall", s["mid"], s["out"], s["len"] / seg_len)
    turn_min = math.radians(float(rules["wall_tower_turn_deg"]))
    gap_min = float(rules.get("wall_tower_gap_m", 0.0))
    tower = half_extents(types["wall_tower"]) if "wall_tower" in types else (0.0, 0.0)
    for between, j in sorted(stands):
        prev, nxt = segs[j - 1], segs[j]
        if prev["gate"] or nxt["gate"]:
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
# cliff — the capital's first — and SHIPS moored in every port, one or two by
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
# (x 66) and its slanting quay. Measured off the models (tripo_harbour).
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
# (tripo_harbour); re-measure them if one changes.
_HEADS = {"pier_cliff": (-50.0, 15.0, -45.0, 45.0, 38.0),
          "pier_stair": (-28.0, -5.0, -21.0, 21.0, 19.0)}
_CASTLE = _HEADS["pier_cliff"]


def _head_corners(kind, at, d, sc):
    x0, x1, y0, y1 = (v * sc for v in _HEADS[kind][:4])
    return [(at[0] + o[0], at[1] + o[1]) for o in
            (_local(d, x, y) for x in (x0, 0.5 * (x0 + x1), x1) for y in (y0, 0.0, y1))]


def _head_mid(kind, at, d, sc):
    """The middle of a cliff landing's head, world (x, z) offsets."""
    x0, x1 = _HEADS[kind][0] * sc, _HEADS[kind][1] * sc
    return (at[0] + d[0] * 0.5 * (x0 + x1), at[1] + d[1] * 0.5 * (x0 + x1))


def harbour(burg, rows, rules, land, height, k, vw, vh, sea_y, water=None, types=None, sea_cells=None, taken=None):
    """A port's pier and its moored ships as house rows. From the
    settlement's centre every bearing (pier_bearing_step_deg) is walked to
    its shore within pier_search_m. A LOW shore — its ground no more than
    pier_max_shore_m over the sea, the next pier_len_m out all water — takes
    the timber `pier`, its landward end pier_root_m inland. A CLIFF shore —
    pier_cliff_min_shore_m or more over the sea — takes `pier_cliff` (when
    `types` has it and the group allows it): a capital takes the cliff when it
    has one (pier_cliff_capital_first), any other port only when it has no low
    shore. A cliff harbour keeps its own proportions (pier_cliff_scale,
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
    spot up for one up to pier_house_clear_m farther. [] for a settlement that is not a port."""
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
    sc = float(rules.get("pier_cliff_scale", 1.0))
    hs = float(rules.get("pier_cliff_height_scale", 1.0))
    # each cliff landing the group allows: its scale, height scale, the roots
    # walked out to sea, its half length, its head's lowest course
    landings = {}
    # pier_cliff_landings 0: never a
    # cliff landing — bake_houses.port_plain lowers a cliff port instead
    cliff_kinds = (("pier_cliff", (sc, hs)), ("pier_stair", (1.0, 1.0))) \
        if int(rules.get("pier_cliff_landings", 1)) else ()
    for kind, (s_k, h_k) in cliff_kinds:
        if kind not in types or not _group_allows(group, types[kind]["min_group"]):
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

        def under_deck(x, z):
            t = -back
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
            if k > root_m + out_max + 1e-6:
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
            for kind, (s_k, _h, roots, front, _f) in landings.items() if rise >= cliff_min else ():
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
    if cliff is not None and group == "capital" and int(rules.get("pier_cliff_capital_first", 0)):
        pick = ("pier_cliff", sc, hs) + cliff[1:]
    elif stair is not None and (lofty or low is None):
        pick = ("pier_stair", 1.0, 1.0) + stair[1:]
    elif low is not None:
        pick = ("pier", 1.0, 1.0) + low[1:]
    elif cliff is not None:
        pick = ("pier_cliff", sc, hs) + cliff[1:]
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
