#!/usr/bin/env python3
"""The works that stand by themselves, in the rows of houses.csv: the treadwheel cranes on the ports'
quays, the watermills on the rivers and the windmills on the heights over the fields.

A crane (cranes) belongs to its town and carries the town's code; its row says how high it stands
(`y_m`, its quay's walk). A mill stands in the open country, so it carries a code of its own (mill_code)
and the game draws it as it draws a farmstead. The watermills (lay_watermills) are placed with the
settlements, before the fields are sown, which keep off them; the windmills (lay_windmills) after the
farmsteads and the fields they stand by. Everything here is pure: positions are world metres, the ground is asked through
Country, and a type that map3d_houses.csv does not have is not placed. Numbers:
data/screens/map3d/map3d_bake.csv's crane_*, watermill_*, windmill_*.

Run bare it lays them on the committed bake and says how many found a place; it writes the rows
only where --to asks, and the watermills' lanes with --streets:

  python3 tools/map3d/bake_works.py [--map ID] [--to works.csv] [--streets lanes.csv]
"""
import argparse
import csv
import json
import math
import os
import sys

import numpy as np

import bake_houses
from bake_houses import VERTEX_M
from bake_quays import WALK_M, keep_walk
from taken_ground import BUILDING, RIVER, ROAD, STREET, add_building, axes, drawn_half, half_extents, rects_too_close

CRANE, WATERMILL, WINDMILL = "harbour_crane", "watermill", "windmill"
MILL = "mill_"              # what a mill's code begins with (Map3DHouses.LONE)
CRANE_GROUPS = ("town", "city", "capital")
WATERMILL_GROUPS = ("village", "town")
STEP_M = 6.0                # a watermill is offered this often along a river
FARTHER_M = (0.0, 2.0, 4.0)   # ...and with its wall this much farther out, for a wheel the shore is too shallow for
LANE = 2                    # streets.csv's rank of a back lane


def mill_code(code, which):
    """The code of a mill of the settlement or farmstead `code`: `which` is "water" or a windmill's number."""
    return "%s%s_%s" % (MILL, code, which)


def _row(code, rank, x, z, yaw, kind, y=None):
    out = {"burg_code": code, "rank": rank, "x_m": round(float(x), 2), "z_m": round(float(z), 2),
           "yaw_deg": round(float(yaw) % 360.0, 2), "type": kind, "scale": 1.0, "height_scale": 1.0, "stretch": 1.0}
    if y is not None:
        out["y_m"] = round(float(y), 2)
    return out


# ---- the cranes ----

def crane_count(burg, rules):
    """How many cranes a settlement's quays carry."""
    if burg["group"] not in CRANE_GROUPS or not int(burg.get("is_port") or 0):
        return 0
    return 2 if float(burg["population"] or 0) >= rules["crane_second_people"] else 1


def _stage(row):
    """A row of quays.csv: (its line n x 2, the metres along it at each point, [(kind, middle, length)],
    its water's highest)."""
    line = np.array([[float(v) for v in p.split()[:2]] for p in row["points"].split("|")])
    far = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(line, axis=0).T))])
    gaps = [(g.split()[0], float(g.split()[1]), float(g.split()[2])) for g in row["gaps"].split("|") if g]
    return line, far, gaps, max(float(p.split()[2]) for p in row["points"].split("|"))


def cranes(burg, quays, rows, rules, types):
    """The cranes of a port: rows of houses.csv in offsets from the settlement, ranked after `rows`, its
    own. `quays`: its rows of quays.csv. Each stands on a straight stretch of the wall, clear of the piers,
    the steps and all that lies at the quay, by water that ships come up to from the sea; the first as near the port's pier as that allows."""
    n = crane_count(burg, rules) if CRANE in types else 0
    if not n:
        return []
    half = half_extents(types[CRANE])
    clear = rules["crane_clear_m"]
    piers = [(r["x_m"], r["z_m"]) for r in rows if types[r["type"]]["role"] == "pier"]
    spots = []
    for q in quays:
        line, far, gaps, water = _stage(q)
        if water > rules["sea_y_m"] + rules["crane_water_over_m"]:
            continue
        for a, b, s0, s1 in zip(line, line[1:], far, far[1:]):
            way = (b - a) / max(s1 - s0, 1e-9)
            for s in np.arange(s0 + half[1] + 1.0, s1 - half[1] - 1.0 + 1e-6, 2.0):
                if any(abs(s - mid) < 0.5 * long + half[1] + clear for _kind, mid, long in gaps):
                    continue
                x, z = a + way * (s - s0)
                spots.append((min((math.hypot(x - px, z - pz) for px, pz in piers), default=abs(s - 0.5 * far[-1])),
                              float(x), float(z), math.degrees(math.atan2(-way[1], way[0])), float(q["top_m"])))
    out = []
    for _d, x, z, yaw, top in sorted(spots):
        if any(math.hypot(x - c["x_m"], z - c["z_m"]) < rules["crane_apart_m"] for c in out):
            continue
        if any(rects_too_close(x, z, half, yaw, r["x_m"], r["z_m"], drawn_half(r, types), r["yaw_deg"], clear) for r in rows):
            continue
        out.append(_row(burg["burg_code"], len(rows) + len(out), x, z, yaw, CRANE, top))
        if len(out) == n:
            break
    return out


# ---- the mills ----

class Country:
    """The bake's grids and its taken ground, asked in world metres. `field_m`: the metres from each vertex to
    the edge of its field, less than 0 outside. `origin`: the world place of vertex (0, 0)."""

    def __init__(self, height, land, field_m, origin, ground):
        self.height, self.land, self.field_m, self.origin, self.ground = height, land, field_m, origin, ground
        self.vh, self.vw = height.shape

    def at(self, x, z):
        return (x - self.origin[0]) / VERTEX_M, (z - self.origin[1]) / VERTEX_M

    def height_at(self, x, z):
        return bake_houses._height_at(self.height, *self.at(x, z), self.vw, self.vh)

    def field_at(self, x, z):
        return bake_houses._height_at(self.field_m, *self.at(x, z), self.vw, self.vh)

    def dry(self, x, z, half, yaw, shore):
        return bake_houses._footprint_dry(self.land, *self.at(x, z), half, yaw, self.vw, self.vh, shore)

    def drop(self, x, z, half, yaw):
        return bake_houses._footprint_drop(self.height, *self.at(x, z), half, yaw, self.vw, self.vh)


def add_streets(ground, streets, places):
    """The settlements' streets (streets.csv's rows) taken; `places`: {code: its place}."""
    for s in streets:
        if int(s["rank"]) <= LANE and s["burg_code"] in places:
            p = np.array([[float(v) for v in q.split()] for q in s["points"].split("|")])
            ground.add_line(STREET, p + places[s["burg_code"]], float(s["half_m"]))


def _off_boxes(rows, x, z):
    """The metres from (x, z) to the nearest building's middle, and where that is."""
    at = np.array([(r["x_m"], r["z_m"]) for r in rows])
    d = np.hypot(at[:, 0] - x, at[:, 1] - z)
    i = int(d.argmin())
    return float(d[i]), at[i]


def _box(x, z, yaw, half, rules):
    """The middle of a watermill's box whose wheel's wall stands at (x, z): the wheel and its pier reach
    watermill_out_m over the water, the rest of the box lies behind."""
    (fx, fz), _ = axes(yaw)
    back = half[0] - rules["watermill_out_m"]
    return x - fx * back, z - fz * back


def _lane(x, z, yaw, half, rules, country):
    """A straight lane from the door at a watermill's back to the nearest way: its two ends, or None
    where none is near or something stands between."""
    (fx, fz), _ = axes(yaw)
    back = 2.0 * half[0] - rules["watermill_out_m"] + 1.0
    door = np.array((x - fx * back, z - fz * back))
    reach, wide = rules["watermill_lane_m"], rules["street_lane_half_m"]
    ends = sorted((math.hypot(px - door[0], pz - door[1]), px, pz) for kind in (ROAD, STREET)
                  for run, _half in country.ground.courses_near(kind, door[0], door[1], reach, 10.0) for px, pz, _b in run)
    for long, px, pz in ends:
        if long < 1.0 or (px - door[0]) * fx + (pz - door[1]) * fz > 0.0:   # behind the mill, not round it
            continue
        mid = 0.5 * (door + (px, pz))
        turn = math.degrees(math.atan2(px - door[0], pz - door[1]))
        if not country.ground.clear(mid[0], mid[1], (0.5 * long, wide), turn, {BUILDING: 1.0, RIVER: 1.0}):
            continue
        n = max(int(long / 10.0), 1)
        ys = [country.height_at(*(door + (np.array((px, pz)) - door) * i / n)) for i in range(n + 1)]
        if max(abs(b - a) for a, b in zip(ys, ys[1:])) <= rules["watermill_lane_grade"] * long / n:
            return door, np.array((px, pz))
    return None


def _on_bank(x, z, yaw, water, half, rules, country):
    """Whether a watermill may stand with its wheel's wall at (x, z), the water toward `yaw`: the bed before
    it under water, the bank behind it dry and of the right height, the stream straight along it."""
    (fx, fz), (rx, rz) = axes(yaw)
    ground, out = country.ground, rules["watermill_out_m"]
    deep = 2.0 * half[0] - out   # from the wall back to the foot of the stair

    def over(back, side):
        return country.height_at(x - fx * back + rx * side, z - fz * back + rz * side) - water

    if over(-out, 0.0) > -rules["watermill_deep_m"]:
        return False
    behind = [over(deep, side) for side in (-half[1], 0.0, half[1])]
    if min(behind) < rules["watermill_bank_min_m"] or max(behind) > rules["watermill_bank_max_m"]:
        return False
    if max(over(0.5 * deep, side) for side in (-half[1], 0.0, half[1])) > rules["watermill_bank_max_m"]:
        return False
    # the back half of the house stands on land; the wall has the stream along all of it
    bx, bz = x - fx * 0.75 * deep, z - fz * 0.75 * deep
    if not country.dry(bx, bz, (0.25 * deep, half[1]), yaw, 0.0) or not ground.clear(bx, bz, (0.25 * deep, half[1]), yaw, {RIVER: 0.0}):
        return False
    ends = [(x + fx + rx * side, z + fz + rz * side) for side in (-half[1], half[1])]
    if (ground.distances(RIVER, ends, 5.0) > 0.0).any():
        return False
    road = rules["watermill_road_clear_m"]
    return ground.clear(*_box(x, z, yaw, half, rules), half, yaw, {ROAD: road, STREET: road, BUILDING: rules["watermill_house_clear_m"]})


def river_spots(rivers, rules):
    """Where a watermill's wall may stand on every river wide enough, on either side: n x 4 (x, z, the yaw
    to the water, the water's height)."""
    out = [np.zeros((0, 4))]
    for r in rivers:
        p = np.asarray(r["points"], float)
        if len(p) < 2 or p[:, 3].max() < rules["watermill_river_m"]:
            continue
        far = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(p[:, :2], axis=0).T))])
        s = np.arange(0.0, far[-1], STEP_M)
        x, z, water, wide = (np.interp(s, far, p[:, c]) for c in range(4))
        ahead, behind = ([np.interp(s + d, far, p[:, c]) for c in (0, 1)] for d in (10.0, -10.0))
        vx, vz = ahead[0] - behind[0], ahead[1] - behind[1]
        long = np.maximum(np.hypot(vx, vz), 1e-9)
        # where the drawn water is full: it fades out toward its edge, as at a quay
        inset = np.minimum(rules["quay_river_in"] * wide, rules["quay_river_in_max_m"])
        for side in (1.0, -1.0):
            ox, oz = side * vz / long, -side * vx / long   # from the middle to the bank
            for farther in FARTHER_M:
                off = 0.5 * wide - inset - farther
                rows = np.stack([x + ox * off, z + oz * off, np.degrees(np.arctan2(-ox, -oz)), water], axis=1)
                out.append(rows[wide >= rules["watermill_river_m"]])
    return np.concatenate(out)


def watermill(code, rows, spots, rules, types, country):
    """The watermill of a settlement whose buildings are `rows`: (its row, its lane's two ends or None), or
    None where its river has no site. The nearest site, one with a lane before one without."""
    half = half_extents(types[WATERMILL])
    reach = rules["watermill_reach_m"]
    at = np.array([(r["x_m"], r["z_m"]) for r in rows])
    lo, hi = at.min(axis=0) - reach, at.max(axis=0) + reach
    near = spots[(spots[:, 0] > lo[0]) & (spots[:, 0] < hi[0]) & (spots[:, 1] > lo[1]) & (spots[:, 1] < hi[1])]
    ranked = sorted((_off_boxes(rows, x, z)[0], i) for i, (x, z) in enumerate(near[:, :2].tolist()))
    alone = None
    for d, i in ranked:
        if d > reach:
            break
        x, z, yaw, water = near[i].tolist()
        if not _on_bank(x, z, yaw, water, half, rules, country):
            continue
        (fx, fz), _ = axes(yaw)
        if country.ground.crossings(RIVER, (x - fx * 2.0 * half[0], z - fz * 2.0 * half[0]), _off_boxes(rows, x, z)[1]):
            continue   # on the far bank
        row = _row(mill_code(code, "water"), 0, x, z, yaw, WATERMILL, water)
        lane = _lane(x, z, yaw, half, rules, country)
        if lane is not None:
            return row, lane
        alone = alone or (row, None)
    return alone


def windmill_count(group, people, rules):
    """How many windmills stand round a settlement."""
    if group == "village":
        return int(people >= rules["windmill_people"])
    if group == "town":
        return 2 if people >= rules["windmill_second_people"] else 1
    return 3 if group in ("city", "capital") else 0


def windmills(code, rows, n, rules, types, country, others):
    """Up to `n` windmills round the buildings `rows`, each on the highest free spot by the fields,
    windmill_apart_m from the next and from `others` ([(x, z)], added to)."""
    half = half_extents(types[WINDMILL])
    wide = math.hypot(*half)
    clear, reach = rules["windmill_clear_m"] + wide, rules["windmill_reach_m"]
    at = np.array([(r["x_m"], r["z_m"]) for r in rows])
    (x0, z0), (x1, z1) = (country.at(*p) for p in (at.min(axis=0) - reach, at.max(axis=0) + reach))
    x0, z0 = max(int(math.ceil(x0)), 1), max(int(math.ceil(z0)), 1)
    x1, z1 = min(int(x1), country.vw - 2), min(int(z1), country.vh - 2)
    if x1 < x0 or z1 < z0:
        return []
    part = np.s_[z0:z1 + 1, x0:x1 + 1]
    high, field = country.height[part], country.field_m[part]
    free = (country.land[part] > 0.5) & (field <= rules["windmill_field_in_m"]) & (field >= -rules["windmill_field_out_m"])
    vz, vx = np.nonzero(free)
    if not len(vx):
        return []
    y = high[vz, vx].astype(float)
    pts = np.stack([(vx + x0) * VERTEX_M + country.origin[0], (vz + z0) * VERTEX_M + country.origin[1]], axis=1)
    # its own settlement's buildings within reach, and none too near
    own = np.full(len(pts), np.inf)
    for a in at:
        own = np.minimum(own, np.hypot(pts[:, 0] - a[0], pts[:, 1] - a[1]))
    ok = own <= reach
    for kind, gap in ((BUILDING, clear), (ROAD, clear), (STREET, clear), (RIVER, rules["windmill_river_clear_m"] + wide)):
        ok[ok] = country.ground.distances(kind, pts[ok], gap) >= gap
    rng = np.random.default_rng(bake_houses._seed(code + "|windmill"))
    out = []
    for i in np.flatnonzero(ok)[np.argsort(-y[ok], kind="stable")]:
        if len(out) == n:
            break
        x, z = pts[i].tolist()
        if any(math.hypot(x - ox, z - oz) < rules["windmill_apart_m"] for ox, oz in others):
            continue
        # the sails look into the wind, which blows toward windmill_wind_deg (from east toward south)
        blows = math.radians(rules["windmill_wind_deg"])
        yaw = math.degrees(math.atan2(-math.cos(blows), -math.sin(blows))) \
            + float(rng.uniform(-1.0, 1.0)) * rules["windmill_turn_deg"]
        if country.drop(x, z, half, yaw) > rules["house_max_drop_m"] or not country.dry(x, z, half, yaw, rules["house_shore_min_m"]):
            continue
        out.append(_row(mill_code(code, len(out) + 1), 0, x, z, yaw, WINDMILL))
        others.append((x, z))
    return out


def _take(row, rules, types, country):
    """The ground a mill stands on taken."""
    half, x, z = half_extents(types[row["type"]]), row["x_m"], row["z_m"]
    if row["type"] == WATERMILL:
        x, z = _box(x, z, row["yaw_deg"], half, rules)
    country.ground.add_rect(BUILDING, x, z, half, row["yaw_deg"])


def lay_watermills(burgs, settled, rivers, rules, types, country):
    """The watermills of the villages and towns: (rows of houses.csv, rows of streets.csv: their lanes, which
    are their settlements'). `burgs`: [(burgs.csv's row, x, z)]; `settled`: {code: its rows}. The mills and
    their lanes are taken in the country's ground as they are laid."""
    rows, lanes = [], []
    if WATERMILL not in types:
        return rows, lanes
    spots = river_spots(rivers, rules)
    for b, x, z in burgs:
        code = b["burg_code"]
        got = watermill(code, settled[code], spots, rules, types, country) \
            if b["group"] in WATERMILL_GROUPS and settled.get(code) else None
        if got is None:
            continue
        rows.append(got[0])
        _take(got[0], rules, types, country)
        if got[1] is not None:
            lanes.append({"burg_code": code, "rank": LANE, "half_m": rules["street_lane_half_m"],
                          "points": "|".join("%.1f %.1f" % (p[0] - x, p[1] - z) for p in got[1])})
    add_streets(country.ground, lanes, {b["burg_code"]: (x, z) for b, x, z in burgs})
    return rows, lanes


def lay_windmills(burgs, settled, farms, rules, types, country):
    """The windmills round the settlements and a few of the farmsteads (`farms`, as `settled`): rows of
    houses.csv, taken in the country's ground as they are laid."""
    if WINDMILL not in types:
        return []
    wanted = [(b["burg_code"], settled.get(b["burg_code"]), windmill_count(b["group"], float(b["population"] or 0), rules))
              for b, _x, _z in burgs]
    wanted += [(code, own, int(np.random.default_rng(bake_houses._seed(code + "|mill")).random() < rules["windmill_farm_share"]))
               for code, own in farms.items()]
    rows, others = [], []
    for code, own, n in wanted:
        for row in windmills(code, own, n, rules, types, country, others) if n and own else []:
            rows.append(row)
            _take(row, rules, types, country)
    return rows


def by_code(rows):
    """{code: its rows}, in order."""
    out = {}
    for r in rows:
        out.setdefault(r["burg_code"], []).append(r)
    return out


def tally(rows):
    """The works among `rows` in words, for the bake's print."""
    kinds = [r["type"] for r in rows]
    return ", ".join("%d %ss" % (kinds.count(k), k.replace("_", " ")) for k in (CRANE, WATERMILL, WINDMILL))


def main(argv=None):
    # bake_world is asked for the readers it has of the tables
    from PIL import Image
    import bake_farmsteads
    import bake_world
    import taken_ground
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--map", default="")
    ap.add_argument("--to", default="", help="write the works' rows to this file")
    ap.add_argument("--streets", default="", help="write the lanes' rows to this file")
    args = ap.parse_args(argv)
    map_id = args.map or bake_world.default_pack()
    bake = os.path.join(bake_world.map3d_dir(map_id), "bake")
    tables = os.path.join(bake_world.ROOT, "data", "maps", map_id)

    def read(*path):
        with open(os.path.join(*path), newline="") as f:
            return list(csv.DictReader(f))

    with open(os.path.join(bake, "world.json")) as f:
        world = json.load(f)
    with open(os.path.join(bake, "rivers.json")) as f:
        rivers = json.load(f)["rivers"]
    vw, vh = world["vertices"]
    k, origin = world["m_per_px"] / VERTEX_M, world["pack_origin"]
    rules, types = bake_world.load_rules(), bake_world.house_types()
    height = np.fromfile(os.path.join(bake, "height_war.r16"), np.float16).reshape(vh, vw).astype(np.float32)
    edges = np.asarray(Image.open(os.path.join(bake, "field_edges.png")).convert("L"), np.float32)
    ground = taken_ground.TakenGround()
    taken_ground.add_ways(ground, taken_ground.drawn_routes(
        os.path.join(tables, "geography", "routes.csv"), origin, world["m_per_px"], bake_world.data_index.balance()), rivers)
    rows = [dict(r, x_m=float(r["x_m"]), z_m=float(r["z_m"]), yaw_deg=float(r["yaw_deg"])) for r in read(bake, "houses.csv")
            if r["type"] not in (CRANE, WATERMILL, WINDMILL)]
    for r in rows:
        add_building(ground, r, types)
    burgs = [(b, origin[0] + float(b["x"]) * world["m_per_px"], origin[1] + float(b["y"]) * world["m_per_px"])
             for b in read(tables, "political", "burgs.csv")]
    places = {b["burg_code"]: (x, z) for b, x, z in burgs}
    groups = by_code(rows)
    farms = {c: r for c, r in groups.items() if c.startswith(bake_farmsteads.code_of(0)[:-1])}
    quays, laid = by_code(read(bake, "quays.csv")), []
    for b, x, z in burgs:
        code = b["burg_code"]
        stages = [(float(q["top_m"]), np.array([[float(v) for v in p.split()] for p in q["points"].split("|")]) + (x, z, 0.0))
                  for q in quays.get(code, [])]
        keep_walk(ground, stages)
        own = [dict(r, x_m=r["x_m"] - x, z_m=r["z_m"] - z) for r in groups.get(code, [])]
        laid += [dict(r, x_m=round(r["x_m"] + x, 2), z_m=round(r["z_m"] + z, 2))
                 for r in cranes(b, quays.get(code, []), own, rules, types)]
    add_streets(ground, read(bake, "streets.csv"), places)
    # `land` is not kept by a bake: what stands over the sea
    country = Country(height, height > world["sea_y"], (edges - bake_world.EDGE_MAP_ZERO) / bake_world.EDGE_MAP_PER_M, origin, ground)
    mills, lanes = lay_watermills(burgs, groups, rivers, rules, types, country)
    laid += mills + lay_windmills(burgs, groups, farms, rules, types, country)
    print("bake_works: %s, %d lanes" % (tally(laid), len(lanes)))
    for path, fields, out in ((args.to, ["burg_code", "rank", "x_m", "z_m", "yaw_deg", "type", "scale", "height_scale", "stretch", "y_m"], laid),
                              (args.streets, ["burg_code", "rank", "half_m", "points"], lanes)):
        if path:
            with open(path, "w", newline="") as f:
                w = csv.DictWriter(f, fields, lineterminator="\n")
                w.writeheader()
                w.writerows(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
