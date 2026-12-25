#!/usr/bin/env python3
"""The castles of the settlements, and the cities' bell towers.

A settlement has a castle where the pack says `citadel` (burgs.csv, `features`), the word the siege reads
too. It is a keep at the edge of the place, on the highest free ground there, its front to the market, and
beside it across a court the barracks. A walled town's wall is drawn round all its rows, so it takes the
castle in; the castle of a place without a wall has a small wall of its own, the only one the place has. A port on
a cliff has castle and harbour in one, `pier_cliff` (bake_houses.harbour), and no keep.

lay_belfry() and lay_castle() lay their rows into a bake_streets.Plan; every number is
data/screens/map3d/map3d_bake.csv's castle_*.
"""
import math

import bake_houses
from taken_ground import BUILDING, RIVER, ROAD, SQUARE, axes

KEEPS = {"city": "keep_square", "capital": "keep_square"}   # the greater keep; every other place has the round one
ROUND_KEEP, BARRACKS, STABLE, BELFRY = "keep_round", "barracks", "stable", "belfry"
SEAT = "citadel"          # the feature that asks for a castle
SHARES = (0.7, 0.8, 0.9, 1.0, 1.1)   # how far out it may stand, in the place's own reach
FALLS_M = (3.0, 5.0, 10.0, 25.0)     # the fall of the ground under it, the gentlest first


def _turn(ahead, across, yaw):
    """(ahead, across) of a yaw as an offset."""
    (ax, az), (bx, bz) = axes(yaw)
    return ahead * ax + across * bx, ahead * az + across * bz


def wants(burg):
    """Whether a settlement has a castle of its own building: a citadel that is no cliff harbour."""
    return SEAT in str(burg.get("features") or "").split("|") and not burg.get("cliff_castle")


def lay_belfry(plan):
    """The bell tower of a city: on the plot at the market's sides, or over the street from it, that is
    nearest the town hall, its front to the market. None where no plot is free: before a minster's front
    there is none, and its towers do a belfry's work."""
    if plan.group not in KEEPS or not plan.market or BELFRY not in plan.types:
        return
    r, half = plan.rules, bake_houses.half_extents(plan.types[BELFRY])
    x, z, hd, hw, face = plan.market
    side = plan.market_side()
    spots = [(a * hd, s * (side + half[0] + 0.6), face - 90.0 * s) for a in (0.6, 0.0, -0.6, 1.0, -1.0) for s in (1, -1)]
    spots += [(hd + 2.0 * r["street_main_half_m"] + half[0] + 1.0, c * hw, face + 180.0) for c in ((0.0, 0.5, -0.5, 0.9, -0.9) if side == hw else ())]
    if side > hw:
        spots += [(hd + 2.0 * r["street_main_half_m"] + half[0] + 1.0, s * (side + half[1] + 1.0), face + 180.0) for s in (1, -1)]
    spots = [(x + ox, z + oz, yaw) for ox, oz, yaw in (_turn(a, c, face) + (yaw,) for a, c, yaw in spots)]
    hall = next((q for q in plan.rows if q["type"] == "town_hall"), None)
    if hall is not None:
        spots.sort(key=lambda s: math.dist(s[:2], (hall["x_m"], hall["z_m"])))
    for sx, sz, yaw in spots:
        if plan.buildable(sx, sz, half, yaw, {ROAD: 0.3, RIVER: r["house_river_clear_m"], BUILDING: 1.0, SQUARE: 0.3},
                          0.5 * r["house_landmark_max_drop_m"]):
            plan.add(BELFRY, sx, sz, yaw, 1.0, 1.0, half)
            return


def lay_castle(plan):
    """Keep and barracks, the wall of a place that has no other, and the street down to the main street."""
    if not wants(plan.burg):
        return
    r, types = plan.rules, plan.types
    keep = KEEPS.get(plan.group, ROUND_KEEP)
    half, barrack = bake_houses.half_extents(types[keep]), bake_houses.half_extents(types[BARRACKS])
    guarded = plan.group != "village"
    # the castle's rectangle: the keep at one end, the barracks across the court at the other
    court = r["castle_court_m"]
    wide = half[1] + 0.5 * ((court + 2.0 * barrack[0]) if guarded else 0.0)
    deep = max(half[0], barrack[1]) if guarded else half[0]
    alone = "walls" not in plan.features
    room = r["castle_wall_off_m"] + bake_houses._wall_half(types) if alone else 0.0
    grown = (deep + room, wide + room)
    found = _spot(plan, grown)
    if found is None:
        return
    x, z, face, side = found
    first, yard = len(plan.rows), None
    kx, kz = _turn(0.0, -side * (wide - half[1]), face)
    plan.add(keep, x + kx, z + kz, face, 1.0, 1.0, half)
    if guarded:
        bx, bz = _turn(0.0, side * (wide - barrack[0]), face)
        plan.add(BARRACKS, x + bx, z + bz, face - 90.0 * side, 1.0, 1.0, barrack)
        yard = _stable(plan, x, z, face, side * (2.0 * half[1] + 0.5 * court - wide), deep, room)
    gate = None
    if alone:
        own = dict(r, wall_margin_m=r["castle_wall_off_m"], wall_dilate_bins=r["street_wall_dilate_bins"],
                   wall_smooth_passes=r["street_wall_smooth_passes"], wall_min_houses=1,
                   wall_min_r_m=r["castle_wall_side_m"], wall_side_min_m=r["castle_wall_side_m"])
        plan.wall = plan.fortified(own, plan.rows[first:], (x, z))
        gates = [q for q in plan.wall if q["type"] == "wall_gate"]
        if gates:
            g = min(gates, key=lambda q: math.dist(plan.nearest_main(q["x_m"], q["z_m"]), (q["x_m"], q["z_m"])))
            out = _turn(bake_houses.half_extents(types["wall_gate"])[0] + 2.0, 0.0, g["yaw_deg"])
            gate = (g["x_m"] + out[0], g["z_m"] + out[1])
        for q in plan.wall:
            plan.ground.add_rect(BUILDING, q["x_m"], q["z_m"], bake_houses.half_extents(types[q["type"]]), q["yaw_deg"])
    # nothing else stands in the court, nor inside the castle's own wall
    plan.ground.add_rect(BUILDING, x, z, grown, face)
    if yard is not None:
        plan.ground.add_rect(BUILDING, *yard, face)
    if gate is None:
        ox, oz = _turn(deep + 4.0, 0.0, face)
        gate = (x + ox, z + oz)
    plan.lead_up(gate)


def court(rows, types):
    """The rectangle round a castle's own buildings among a settlement's `rows`: (x, z, its half-extents
    along and across, its yaw), or None where there is no keep."""
    own = [q for q in rows if q["type"] in (ROUND_KEEP, BARRACKS, STABLE) or q["type"] in KEEPS.values()]
    keep = next((q for q in own if q["type"] not in (BARRACKS, STABLE)), None)
    if keep is None:
        return None
    (ax, az), (bx, bz) = axes(keep["yaw_deg"])
    ahead, across = [], []
    for q in own:
        half = bake_houses.half_extents(types[q["type"]])
        for a, b in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
            ox, oz = _turn(a * half[0], b * half[1], q["yaw_deg"])
            x, z = q["x_m"] + ox, q["z_m"] + oz
            ahead.append(x * ax + z * az)
            across.append(x * bx + z * bz)
    x, z = _turn(0.5 * (min(ahead) + max(ahead)), 0.5 * (min(across) + max(across)), keep["yaw_deg"])
    return x, z, (0.5 * (max(ahead) - min(ahead)), 0.5 * (max(across) - min(across))), keep["yaw_deg"]


def _spot(plan, half):
    """Where the castle's rectangle stands: (x, z, its yaw, which side of the keep the barracks is on)."""
    mx, mz = plan.market[:2] if plan.market else plan.mid
    palace, spots = plan.castle, []
    for share in SHARES:
        for turn in range(0, 360, 10):
            x, z = _turn(share * plan.reach, 0.0, float(turn))
            if palace is not None:   # the other side of the town from the palace
                away = math.degrees(math.atan2(palace["x_m"] - mx, palace["z_m"] - mz))
                if abs((away - turn + 180.0) % 360.0 - 180.0) < 90.0:
                    continue
            up = plan.height_at(mx + x, mz + z) - 0.02 * plan.reach * share
            spots += [(up, mx + x, mz + z, turn + 180.0, side) for side in (1, -1)]
    spots.sort(reverse=True)
    for fall in FALLS_M:
        for _up, x, z, face, side in spots:
            if plan.buildable(x, z, half, face, {ROAD: 6.0, RIVER: 10.0, BUILDING: 14.0, SQUARE: 6.0}, fall):
                return x, z, face, side
    return None


def _stable(plan, x, z, face, middle, deep, room):
    """The stable at the back of the court, behind the backs of keep and barracks, its doors to the court,
    where the ground is free for it and for the wall round it (`room`): that ground, (x, z, half), or None
    where there is none. `middle`: the court's own, across the castle."""
    if STABLE not in plan.types:
        return None
    half = bake_houses.half_extents(plan.types[STABLE])
    ox, oz = _turn(-(deep + 1.0 + half[0]), middle, face)
    # from the backs of the keep and the barracks to the wall's far side
    bx, bz = _turn(-(deep + 1.0 + half[0] + 0.5 * room), middle, face)
    yard = (half[0] + 0.5 * room, half[1] + room)
    if not plan.buildable(x + bx, z + bz, yard, face, {ROAD: 6.0, RIVER: 10.0, BUILDING: 0.0, SQUARE: 6.0}):
        return None
    plan.add(STABLE, x + ox, z + oz, face, 1.0, 1.0, half)
    return x + bx, z + bz, yard
