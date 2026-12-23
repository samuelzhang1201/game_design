"""Unit tests for the cranes, the watermills and the windmills (bake_works.py).

  python3 -m pytest tools/map3d/test_bake_works.py
"""
import math
import os
import re

import numpy as np

import bake_quays
import bake_works as works
import bake_world
from bake_houses import VERTEX_M
from taken_ground import BUILDING, RIVER, ROAD, STREET, TakenGround, axes, drawn_half, half_extents

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
RULES = bake_world.load_rules()
TYPES = bake_world.house_types()
for _name, _wide, _deep in ((works.WINDMILL, 21.0, 17.5), (works.WATERMILL, 17.6, 17.6)):   # the models' boxes
    TYPES.setdefault(_name, dict(TYPES["cottage_a"], width_m=_wide, depth_m=_deep, footprint_m=max(_wide, _deep)))
PORT = {"burg_code": "port", "group": "town", "is_port": "1", "population": "5000"}
SIDE = 121                 # the toy country's vertices a side: 2.4 km
MID = (SIDE // 2) * VERTEX_M


def at(x, z, kind="cottage_a", yaw=0.0, code="home"):
    return {"burg_code": code, "x_m": x, "z_m": z, "yaw_deg": yaw, "type": kind, "scale": 1.0, "stretch": 1.0}


# ---- the cranes ----

def quay(gaps="", points="-150.0 0.0 5.00|150.0 0.0 5.00"):
    """A straight quay from west to east: the water on its right, the south."""
    return {"burg_code": "port", "top_m": "9.10", "points": points, "gaps": gaps}


def test_a_crane_looks_over_the_water_from_the_walks_height():
    crane, = works.cranes(PORT, [quay()], [at(0.0, -60.0), at(20.0, -60.0)], RULES, TYPES)
    assert crane["z_m"] == 0.0 and crane["yaw_deg"] == 0.0   # +z: the water
    assert crane["y_m"] == 9.1 and crane["rank"] == 2 and crane["burg_code"] == "port"


def test_a_quays_points_keep_the_water_on_the_cranes_side():
    """The side bake_quays.face_at calls out over the water is the side the crane looks to."""
    line = np.array([[0.0, 0.0, 5.0], [0.0, 200.0, 5.0]])
    face = bake_quays.face_at([(9.1, line)], 0.0, 100.0, 20.0)
    crane, = works.cranes(PORT, [quay(points="0.0 0.0 5.00|0.0 200.0 5.00")], [], RULES, TYPES)
    (fx, fz), _ = axes(crane["yaw_deg"])
    assert (round(fx, 6), round(fz, 6)) == (round(face[2], 6), round(face[3], 6))


def test_a_crane_is_clear_of_piers_steps_and_ships_and_near_the_pier():
    pier = at(0.0, 30.0, "pier", 90.0)
    ship = at(24.0, 14.0, "cog", 90.0)
    rows = [pier, ship]
    crane, = works.cranes(PORT, [quay("pier 150.0 15.4|steps 120.0 12.0")], rows, RULES, TYPES)
    half, clear = half_extents(TYPES[works.CRANE]), RULES["crane_clear_m"]
    along = crane["x_m"] + 150.0
    assert abs(along - 150.0) >= 7.7 + half[1] + clear and abs(along - 120.0) >= 6.0 + half[1] + clear
    ground = TakenGround()
    ground.add_rect(BUILDING, ship["x_m"], ship["z_m"], drawn_half(ship, TYPES), ship["yaw_deg"])
    assert ground.clear(crane["x_m"], crane["z_m"], half, crane["yaw_deg"], {BUILDING: clear})
    assert abs(crane["x_m"]) < 70.0


def test_no_crane_by_a_river_high_over_the_sea():
    high = RULES["sea_y_m"] + RULES["crane_water_over_m"] + 1.0
    assert works.cranes(PORT, [quay(points="-150.0 0.0 %.2f|150.0 0.0 %.2f" % (high, high))], [], RULES, TYPES) == []


def test_a_cart_passes_behind_a_crane():
    assert bake_quays.WALK_M - half_extents(TYPES[works.CRANE])[0] >= 5.0


def test_no_crane_where_the_wall_bends_too_often():
    bent = "|".join("%.1f %.1f 5.00" % (10.0 * i, 3.0 * (i % 2)) for i in range(30))
    assert works.cranes(PORT, [quay(points=bent)], [], RULES, TYPES) == []


def test_cranes_by_the_ports_size():
    def n(**kw):
        return len(works.cranes(dict(PORT, **kw), [quay()], [], RULES, TYPES))
    assert (n(), n(group="city", population="20000"), n(group="village"), n(is_port="0")) == (1, 2, 0, 0)
    a, b = works.cranes(dict(PORT, population="20000"), [quay()], [], RULES, TYPES)
    assert abs(a["x_m"] - b["x_m"]) >= RULES["crane_apart_m"] and [a["rank"], b["rank"]] == [0, 1]


# ---- the watermills ----

WIDE, WATER = 30.0, 20.0


def valley(bank=2.0, bed=3.0, width=WIDE, houses=((0.0, 120.0),), road=None):
    """A river from north to south at MID, its bank `bank` over the water and its bed `bed` under it, and a village
    `houses` (offsets from the river's middle): (country, rivers, settled)."""
    x = np.arange(SIDE) * VERTEX_M - MID
    high = np.where(np.abs(x) < 0.5 * width, WATER - bed, WATER + bank).astype(np.float32)
    ground = TakenGround()
    line = [[MID, z, WATER, width, 0.0] for z in np.arange(0.0, (SIDE - 1) * VERTEX_M, 40.0)]
    ground.add_line(RIVER, [p[:2] for p in line], 0.5 * width)
    rows = [at(MID + dx, MID + dz) for dz, dx in houses]
    for r in rows:
        ground.add_rect(BUILDING, r["x_m"], r["z_m"], drawn_half(r, TYPES), 0.0)
    if road is not None:
        ground.add_line(ROAD, [(MID + road, 0.0), (MID + road, 2.0 * MID)], 6.0)
    high = np.repeat(high[None, :], SIDE, 0)
    country = works.Country(high, np.ones(high.shape, bool), None, (0.0, 0.0), ground)
    return country, [{"points": line}], {"home": rows}


def watermills(group="village", **kw):
    country, rivers, settled = valley(**kw)
    burg = {"burg_code": "home", "group": group, "population": "1500"}
    return works.lay_watermills([(burg, MID, MID)], settled, rivers, RULES, TYPES, country) + (country,)


def test_a_watermill_stands_at_the_waters_edge_on_its_villages_bank():
    (mill,), _lanes, _country = watermills()
    assert mill["burg_code"] == "mill_home_water" and mill["y_m"] == WATER
    assert abs(mill["yaw_deg"] - 270.0) < 0.01, "the river is west of it"
    assert 0.0 < mill["x_m"] - MID <= 0.5 * WIDE
    assert abs(mill["z_m"] - MID) < RULES["watermill_reach_m"]


def test_a_watermill_wants_water_a_bank_and_a_wide_river():
    assert watermills()[0]
    assert not watermills(bed=0.2)[0], "a bed with no water"
    assert not watermills(bank=0.2)[0], "a bank under the stair"
    assert not watermills(bank=RULES["watermill_bank_max_m"] + 1.0)[0], "a bank over the stone storey"
    assert not watermills(width=RULES["watermill_river_m"] - 2.0)[0], "a brook"
    assert not watermills(houses=((0.0, RULES["watermill_reach_m"] + 60.0),))[0], "a river out of reach"
    assert not watermills(group="city")[0]


def test_a_watermill_keeps_off_houses_and_roads():
    close = [(dz, 26.0) for dz in range(-60, 61, 20)]
    (mill,), _lanes, country = watermills(houses=close)
    half = half_extents(TYPES[works.WATERMILL])
    assert abs(mill["z_m"] - MID) >= 60.0 + 6.0 + half[1] + RULES["watermill_house_clear_m"]
    assert not watermills(road=20.0)[0], "a road along the bank"


def test_a_lane_leads_from_a_watermill_to_the_road_behind_it():
    (mill,), (lane,), country = watermills(road=90.0)
    ends = [tuple(float(v) for v in p.split()) for p in lane["points"].split("|")]
    assert lane["burg_code"] == "home" and lane["rank"] == works.LANE
    assert abs(ends[1][0] - 90.0) < 0.1 and math.dist(*ends) <= RULES["watermill_lane_m"]
    assert math.dist(ends[0], (mill["x_m"] - MID, mill["z_m"] - MID)) < 20.0
    assert country.ground.count(STREET), "taken, so that no windmill stands on it"
    assert not watermills()[1], "no way near, no lane"


# ---- the windmills ----

def hills(rows, field=-20.0, peak=(300.0, 0.0), road=None):
    """Even country by the fields with one low hill at `peak` from the middle."""
    zz, xx = np.mgrid[0:SIDE, 0:SIDE] * VERTEX_M
    high = (60.0 - 0.02 * np.hypot(xx - MID - peak[0], zz - MID - peak[1])).astype(np.float32)
    ground = TakenGround()
    for r in rows:
        ground.add_rect(BUILDING, r["x_m"], r["z_m"], drawn_half(r, TYPES), r["yaw_deg"])
    if road is not None:
        ground.add_line(ROAD, [(MID + road, 0.0), (MID + road, 2.0 * MID)], 6.0)
    return works.Country(high, np.ones(high.shape, bool), np.full(high.shape, field, np.float32), (0.0, 0.0), ground)


def windmills(group="town", people=9000, farms=None, rows=None, **kw):
    rows = [at(MID, MID), at(MID + 30.0, MID)] if rows is None else rows
    burg = {"burg_code": "home", "group": group, "population": str(people)}
    return works.lay_windmills([(burg, MID, MID)], {"home": rows}, farms or {}, RULES, TYPES, hills(rows, **kw))


def test_a_windmill_takes_the_highest_ground_in_reach():
    mill, = windmills(peak=(200.0, 40.0))
    assert math.dist((mill["x_m"], mill["z_m"]), (MID + 200.0, MID + 40.0)) <= VERTEX_M
    far, = windmills(peak=(900.0, 0.0))
    assert RULES["windmill_reach_m"] - 2 * VERTEX_M <= far["x_m"] - MID - 30.0 <= RULES["windmill_reach_m"]


def test_a_windmill_keeps_off_houses_and_roads():
    wide = math.hypot(*half_extents(TYPES[works.WINDMILL]))
    mill, = windmills(peak=(0.0, 0.0))
    assert math.dist((mill["x_m"], mill["z_m"]), (MID, MID)) >= RULES["windmill_clear_m"] + wide
    mill, = windmills(peak=(200.0, 0.0), road=200.0)
    assert abs(mill["x_m"] - MID - 200.0) >= RULES["windmill_clear_m"] + 6.0 + wide


def test_a_windmill_stands_by_the_fields():
    assert not windmills(field=-RULES["windmill_field_out_m"] - 1.0)
    assert not windmills(field=RULES["windmill_field_in_m"] + 1.0)


def test_the_sails_look_into_the_maps_wind():
    with open(os.path.join(ROOT, "scripts", "map3d", "map3d_layer_wind.gd")) as f:
        assert float(re.search(r"^@export var deg := ([\d.]+)", f.read(), re.M).group(1)) == RULES["windmill_wind_deg"]
    blows = math.radians(RULES["windmill_wind_deg"])
    for mill in windmills("city", 20000):
        (fx, fz), _ = axes(mill["yaw_deg"])
        assert fx * -math.cos(blows) + fz * -math.sin(blows) >= math.cos(math.radians(RULES["windmill_turn_deg"])) - 1e-6


def test_windmills_by_the_settlements_size():
    assert [len(windmills(g, p)) for g, p in (("village", 600), ("village", 1900), ("town", 2500), ("town", 9000), ("city", 20000), ("capital", 30000), ("fort", 900))] \
        == [0, 1, 0, 1, 2, 3, 0]
    three = windmills("capital", 30000)
    assert {m["burg_code"] for m in three} == {"mill_home_1", "mill_home_2", "mill_home_3"}
    assert min(math.dist((a["x_m"], a["z_m"]), (b["x_m"], b["z_m"])) for a in three for b in three if a is not b) >= RULES["windmill_apart_m"]


def test_a_few_farmsteads_have_a_windmill():
    farms = {"manor_%d" % n: [at(MID, MID, code="manor_%d" % n)] for n in range(400)}
    rules = dict(RULES, windmill_apart_m=0.0, windmill_clear_m=0.0)
    asked = [c for c in farms if np.random.default_rng(works.bake_houses._seed(c + "|mill")).random() < rules["windmill_farm_share"]]
    assert 3 <= len(asked) <= 20
    mills = works.lay_windmills([], {}, {c: farms[c] for c in asked[:3]}, rules, TYPES, hills([]))
    assert [m["burg_code"] for m in mills] == [works.mill_code(c, 1) for c in asked[:3]]


def test_a_type_without_a_model_is_not_placed():
    bare = {k: v for k, v in TYPES.items() if k not in (works.CRANE, works.WATERMILL, works.WINDMILL)}
    country, rivers, settled = valley()
    burg = ({"burg_code": "home", "group": "town", "population": "5000"}, MID, MID)
    assert works.cranes(PORT, [quay()], [], RULES, bare) == []
    assert works.lay_watermills([burg], settled, rivers, RULES, bare, country) == ([], [])
    assert works.lay_windmills([burg], settled, {}, RULES, bare, country) == []
