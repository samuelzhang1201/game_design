#!/usr/bin/env python3
"""The farmsteads: one on each manor that has no settlement.

A farmstead is a house and a barn or byre round a small yard, now and then
with a second cottage, in the rows of houses.csv. The yard opens on a road
that passes, or on the fields it works, else on the easiest ground of the
manor. lay() is pure: it is given the bake's own grids and the taken ground
(taken_ground.py) and draws, for each manor, from a stream seeded by the
manor's cell alone. No farmstead looks at another: each keeps back from its
manor's border instead (farmstead_border_m), so a change on one manor moves
nothing on the next.

Run bare it lays them on the committed bake and says how many found a place;
it writes the rows only where --to asks:

  python3 tools/map3d/bake_farmsteads.py [--map ID] [--to farmsteads.csv]
"""
import argparse
import csv
import json
import math
import os
import sys
import time

import numpy as np

import bake_houses
from bake_houses import VERTEX_M
from taken_ground import BUILDING, RIVER, ROAD, TakenGround, axes, half_extents, rects_too_close

ROAD_STEP_M = 25.0   # how often along a road a yard is offered, on either side
ROADSIDE, FIELDSIDE, OPEN = "road", "field", "open"


def code_of(cell):
    """The code a manor's farmstead carries in houses.csv's burg_code."""
    return "manor_%d" % cell


def empty_manors(manors, burg_cells):
    """The manors with no settlement on them, in order."""
    return sorted(set(manors) - set(burg_cells))


def cells_at(cell_of, k, vx, vy):
    """The manor (-1 for none) at each vertex position, by the pack's cell index."""
    ph, pw = cell_of.shape
    ix, iy = (np.asarray(np.floor(np.asarray(v) / k), np.int64) for v in (vx, vy))
    ok = (ix >= 0) & (iy >= 0) & (ix < pw) & (iy < ph)
    return np.where(ok, cell_of[np.clip(iy, 0, ph - 1), np.clip(ix, 0, pw - 1)], -1)


def by_cell(cells, wanted):
    """{manor: the places in `cells` that are its}, for the manors `wanted`."""
    order = np.argsort(cells, kind="stable")
    at = cells[order]
    return {c: order[np.searchsorted(at, c):np.searchsorted(at, c, side="right")] for c in wanted}


def road_spots(ground, rules, depth, centre, reach):
    """A yard on either side of every road and trail, every ROAD_STEP_M: n x 3
    (x, z, the yaw that faces the road)."""
    out = []
    for run, half in ground.courses_near(ROAD, centre[0], centre[1], reach, ROAD_STEP_M):
        for x, z, bearing in run:
            for side in (90.0, -90.0):
                (ax, az), _ = axes(bearing + side)
                off = half + rules["farmstead_road_gap_m"] + 0.5 * depth
                out.append((x + ax * off, z + az * off, bearing + side + 180.0))
    return np.array(out, np.float64).reshape(-1, 3)


def fits(x, z, half, yaw, rules, land, height, field_m, vw, vh, ground):
    """Whether one building may stand here, in metres from the pack's corner:
    by the houses' own rules, clear of all that is taken and not out in the corn."""
    vx, vy = x / VERTEX_M, z / VERTEX_M
    if field_m is not None and bake_houses._height_at(field_m, vx, vy, vw, vh) > rules["farmstead_field_in_m"]:
        return False
    return (bake_houses._footprint_dry(land, vx, vy, half, yaw, vw, vh, rules["house_shore_min_m"])
            and bake_houses._height_at(height, vx, vy, vw, vh) <= rules["farmstead_max_height_m"]
            and bake_houses._slope(height, vx, vy, vw, vh) <= rules["house_max_slope"]
            and bake_houses._footprint_drop(height, vx, vy, half, yaw, vw, vh) <= rules["house_max_drop_m"]
            and ground.clear(x, z, half, yaw, {ROAD: rules["house_road_clear_m"], RIVER: rules["farmstead_river_clear_m"],
                                               BUILDING: rules["farmstead_settlement_clear_m"]}))


def plan(rng, rules, types):
    """One farmstead before it has a place: the yard's (depth, width) and its
    buildings, [(type, scale, stretch, height_scale, side, turn)], the house
    first. `side` is 0 behind the yard, 1 or -1 along it."""
    lo, hi = rules["farmstead_yard_min_m"], rules["farmstead_yard_max_m"]
    yard = (float(rng.uniform(lo, hi)), float(rng.uniform(lo, hi)))
    barn_side = 1 if rng.random() < 0.5 else -1
    sides = [("house", 0), ("barn", barn_side)]
    if rng.random() < rules["farmstead_second_share"]:
        sides.append(("house", -barn_side))
    out = []
    for role, side in sides:
        # at the rim of a village's cluster: its cottages, never a stray townhouse
        kind = bake_houses._pick(rng, types, role, "village", "farm")
        st = float(types[kind].get("stretch") or 0.0)
        sj, turn = rules["house_scale_jitter"], rules["farmstead_turn_deg"]
        out.append((kind, float(round(rules["farmstead_scale"] * rng.uniform(1.0 - sj, 1.0 + sj), 3)),
                    float(round(1.0 + rng.uniform(-st, st), 3)),
                    float(round(rng.uniform(rules["house_height_min"], rules["house_height_max"]), 3)),
                    side, float(rng.uniform(-turn, turn))))
    return yard, out


def hill_plan(planned, rules, types):
    """The same farm where the ground falls: the least house and the least
    barn or byre there is, as small as they are built, and no second cottage."""
    def least(kind):
        same = [t for t in sorted(types) if types[t]["role"] == types[kind]["role"]
                and bake_houses._group_allows("village", types[t]["min_group"])
                and types[t].get("in", {}).get("farm", 0.0) > 0.0]
        return min(same, key=lambda t: math.hypot(*half_extents(types[t])))
    yard, buildings = planned
    out = []
    for kind, _scale, _stretch, *rest in buildings[:2]:
        kind = least(kind)
        out.append((kind, float(round(rules["farmstead_scale"] * (1.0 - rules["house_scale_jitter"]), 3)),
                    float(round(1.0 - float(types[kind].get("stretch") or 0.0), 3)), *rest))
    return yard, out


def stand(planned, x, z, yaw, rules, types):
    """The rows of a farmstead whose yard's middle is (x, z) and opens toward
    `yaw`, each with its half extents."""
    (depth, width), buildings = planned
    (fx, fz), (rx, rz) = axes(yaw)
    # the room between the house's front and a side building's end, however both are turned
    corner = rules["house_gap_m"] + 2.0 * math.sin(math.radians(rules["farmstead_turn_deg"])) \
        * max(max(half_extents(types[p[0]])) for p in buildings)
    out = []
    for kind, scale, stretch, tall, side, turn in buildings:
        hd, hw = half_extents(types[kind])
        half = (hd * scale, hw * scale * stretch)
        if side == 0:
            along, across = -(0.5 * depth + half[0]), 0.0
        else:   # its front on the yard, beginning where the house's front ends
            along, across = half[1] - 0.5 * depth + corner, side * (0.5 * width + half[0])
        faces = (yaw - 90.0 * side + turn) % 360.0
        out.append(({"x_m": float(round(x + fx * along + rx * across, 2)),
                     "z_m": float(round(z + fz * along + rz * across, 2)), "yaw_deg": float(round(faces, 2)),
                     "type": kind, "scale": scale, "height_scale": tall, "stretch": stretch}, half))
    return out


def lay(manors, rules, types, land, height, cell_of, k, ground, field_m=None, counts=None):
    """The farmsteads of `manors` (cell ids): houses.csv rows in metres from
    the pack's corner, which `ground` is read from too (TakenGround.at).

    `land` and `height` are the bake's grids at its vertices, `cell_of` the
    pack's cell index (-1 on water), `k` its vertices per pack px, and
    `field_m` the metres from each vertex to the edge of its field, less than
    0 outside every field (None: no field is known). `counts`, a dict, is told
    how many stand by a road, by a field, in the open, and nowhere."""
    vh, vw = height.shape
    border = rules["farmstead_border_m"]
    ring = [(border * math.cos(a), border * math.sin(a)) for a in np.arange(8) * math.pi / 4.0]

    def inside(x, z, cells):
        """Whether each spot is its manor's own ground, and all round it."""
        ok = np.ones(len(x), bool)
        for ox, oz in ring:
            ok &= cells_at(cell_of, k, (x + ox) / VERTEX_M, (z + oz) / VERTEX_M) == cells
        return ok

    gy, gx = np.gradient(height.astype(np.float32), VERTEX_M)
    slope = np.hypot(gx, gy)
    vy, vx = np.nonzero((land > 0.5) & (slope <= rules["house_max_slope"]))
    spot_cell = cells_at(cell_of, k, vx, vy)
    field = np.full(len(vx), -np.inf) if field_m is None else field_m[vy, vx].astype(np.float64)
    keep = field < rules["farmstead_field_in_m"]
    vx, vy, spot_cell, field = vx[keep], vy[keep], spot_cell[keep], field[keep]
    of_cell = by_cell(spot_cell, manors)

    roads = road_spots(ground, rules, rules["farmstead_yard_max_m"],
                       (0.5 * vw * VERTEX_M, 0.5 * vh * VERTEX_M), math.hypot(vw, vh) * VERTEX_M)
    road_cell = cells_at(cell_of, k, roads[:, 0] / VERTEX_M, roads[:, 1] / VERTEX_M)
    road_of = by_cell(road_cell, manors)

    tries = int(rules["farmstead_tries"])
    rows = []
    for cell in manors:
        code = code_of(cell)
        rng = np.random.default_rng(bake_houses._seed(code))
        planned = plan(rng, rules, types)

        def easiest(x, z):
            """The spots inside the manor, the most level first, give or take farmstead_spot_slope."""
            at = (np.clip(np.rint(v / VERTEX_M).astype(np.int64), 0, n - 1) for v, n in ((z, vh), (x, vw)))
            order = np.argsort(slope[tuple(at)] + rules["farmstead_spot_slope"] * rng.random(len(x)), kind="stable")
            return order[inside(x[order], z[order], cell)][:tries]

        def uphill(a, x, z):
            """The yaw `a` rises toward at a spot; any where it is level."""
            i, j = int(z / VERTEX_M), int(x / VERTEX_M)
            dx = float(a[i, min(j + 1, vw - 1)] - a[i, max(j - 1, 0)])
            dz = float(a[min(i + 1, vh - 1), j] - a[max(i - 1, 0), j])
            return math.degrees(math.atan2(dx, dz)) if math.hypot(dx, dz) > 1e-6 else float(rng.uniform(0.0, 360.0))

        def offered():
            """The spots to try, kind by kind: [(x, z, the yaw the yard opens to)]."""
            x, z, yaw = roads[road_of[cell]].T
            yield ROADSIDE, [(float(x[j]), float(z[j]), float(yaw[j])) for j in easiest(x, z)]
            i = of_cell[cell]
            x, z = vx[i] * VERTEX_M, vy[i] * VERTEX_M
            by_field = field[i] >= -rules["farmstead_field_out_m"]
            xs, zs = x[by_field], z[by_field]   # open on the field: toward its middle
            yield FIELDSIDE, [(float(xs[j]), float(zs[j]), uphill(field_m, xs[j], zs[j])) for j in easiest(xs, zs)]
            xs, zs = x[~by_field], z[~by_field]   # down the hill
            yield OPEN, [(float(xs[j]), float(zs[j]), uphill(height, xs[j], zs[j]) + 180.0) for j in easiest(xs, zs)]

        def free(r, half):
            return fits(r["x_m"], r["z_m"], half, r["yaw_deg"], rules, land, height, field_m, vw, vh, ground)

        def built(plans, spots):
            """The first of `spots` where one of `plans` may stand whole: (its rows, each with its
            half extents; its yard and where that lies), or None."""
            for p in plans:
                for x, z, yaw in spots:
                    farm = stand(p, x, z, yaw, rules, types)
                    if all(free(r, half) for r, half in farm):
                        return farm, (p[0], x, z, yaw)
            return None

        def with_lone(farm, yard, x, z, yaw):
            """The farm's rows, and on some farms one lone building, a dovecote, by the yard: at
            the first of its corners with room, never in the way of the farm itself."""
            rows = [r for r, _half in farm]
            chance = np.random.default_rng(bake_houses._seed(code + "|lone"))   # the farm stands as it would without
            kind = bake_houses._pick(chance, types, "barn", "village", "lone") if chance.random() < rules["farmstead_lone_share"] else None
            if kind is None:
                return rows
            half = half_extents(types[kind])
            (fx, fz), (rx, rz) = axes(yaw)
            along, across = 0.5 * yard[0], 0.5 * yard[1] + half[1] + rules["house_gap_m"]
            for a, c in ((along - half[0], across), (along - half[0], -across), (-along, across), (-along, -across),
                         (-along - 24.0, across), (-along - 24.0, -across), (along, across + 24.0), (along, -across - 24.0)):
                r = {"x_m": float(round(x + fx * a + rx * c, 2)), "z_m": float(round(z + fz * a + rz * c, 2)), "yaw_deg": float(round(yaw % 360.0, 2)),
                     "type": kind, "scale": 1.0, "height_scale": 1.0, "stretch": 1.0}
                if free(r, half) and not any(rects_too_close(r["x_m"], r["z_m"], half, r["yaw_deg"], q["x_m"], q["z_m"], h, q["yaw_deg"], rules["house_gap_m"])
                                             for q, h in farm):
                    return rows + [r]
            return rows

        plans = (planned, hill_plan(planned, rules, types))
        got, by = None, None
        for by, spots in offered():
            got = built(plans, spots)
            if got:
                break
        if counts is not None:
            counts[by if got else None] = counts.get(by if got else None, 0) + 1
        if got:
            own = [dict({"burg_code": code, "rank": n}, **r) for n, r in enumerate(with_lone(got[0], *got[1]))]
            rows.extend(bake_houses.assign_variants(own, code, rules, types))
    return rows


def main(argv=None):
    # bake_world is asked for the readers it has of the tables; lay() needs none of it
    from PIL import Image
    import bake_world
    import taken_ground
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--map", default="")
    ap.add_argument("--to", default="", help="write the rows to this file")
    args = ap.parse_args(argv)
    map_id = args.map or bake_world.default_pack()
    bake = os.path.join(bake_world.map3d_dir(map_id), "bake")
    tables = os.path.join(bake_world.ROOT, "data", "maps", map_id)
    with open(os.path.join(bake, "world.json")) as f:
        world = json.load(f)
    vw, vh = world["vertices"]
    k, origin = world["m_per_px"] / VERTEX_M, world["pack_origin"]
    rules, types = bake_world.load_rules(), bake_world.house_types()
    height = np.fromfile(os.path.join(bake, "height_war.r16"), np.float16).reshape(vh, vw).astype(np.float32)
    idx = np.asarray(Image.open(os.path.join(bake_world.ROOT, "assets", "maps", map_id, "world_cell_index.png"))
                     .convert("RGB")).astype(np.int64)
    cell_of = np.where((idx == 255).all(axis=2), -1, idx[..., 0] | (idx[..., 1] << 8))
    yy, xx = np.mgrid[0:vh, 0:vw]
    land = (height > world["sea_y"]) & (cells_at(cell_of, k, xx, yy) >= 0)
    del yy, xx
    edges = np.asarray(Image.open(os.path.join(bake, "field_edges.png")).convert("L"), np.float32)
    field_m = (edges - bake_world.EDGE_MAP_ZERO) / bake_world.EDGE_MAP_PER_M

    ground = TakenGround()
    with open(os.path.join(bake, "rivers.json")) as f:
        taken_ground.add_ways(ground, taken_ground.drawn_routes(
            os.path.join(tables, "geography", "routes.csv"), origin, world["m_per_px"],
            bake_world.data_index.balance()), json.load(f)["rivers"])
    with open(os.path.join(bake, "houses.csv")) as f:
        for r in csv.DictReader(f):
            taken_ground.add_building(ground, r, types)
    with open(os.path.join(bake, "manor_land.csv")) as f:
        manors = [int(r["cell_id"]) for r in csv.DictReader(f)]
    with open(os.path.join(tables, "political", "burgs.csv")) as f:
        at = np.array([(float(b["x"]) * k, float(b["y"]) * k) for b in csv.DictReader(f)])
    empty = empty_manors(manors, cells_at(cell_of, k, at[:, 0], at[:, 1]).tolist())

    started, counts = time.perf_counter(), {}
    rows = lay(empty, rules, types, land, height, cell_of, k, ground.at(*origin), field_m, counts)
    print("bake_farmsteads: %d of %d manors without a settlement: %d by a road, %d by a field, %d in the open; %d buildings; %.1f s"
          % (sum(v for n, v in counts.items() if n), len(empty), counts.get(ROADSIDE, 0), counts.get(FIELDSIDE, 0),
             counts.get(OPEN, 0), len(rows), time.perf_counter() - started))
    if args.to:
        with open(args.to, "w", newline="") as f:
            w = csv.DictWriter(f, ["burg_code", "rank", "x_m", "z_m", "yaw_deg", "type", "scale", "height_scale",
                                   "stretch", "wall", "roof"], lineterminator="\n")
            w.writeheader()
            for r in rows:
                w.writerow(dict(r, x_m=round(r["x_m"] + origin[0], 2), z_m=round(r["z_m"] + origin[1], 2)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
