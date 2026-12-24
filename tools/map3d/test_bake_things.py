"""Unit tests for the things that furnish a place (bake_things.py).

  python3 -m pytest tools/map3d/test_bake_things.py
"""
import csv
import math
import os

import numpy as np

import bake_things as things
import bake_works as works
import bake_world
from bake_houses import VERTEX_M
from taken_ground import BUILDING, ROAD, STREET, TakenGround, axes, drawn_half, half_extents, rects_too_close

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
RULES = bake_world.load_rules()
TYPES = bake_world.house_types()
BOXES = {"well": (5.35, 5.0), "market_cross": (6.25, 6.25), "fountain": (9.59, 9.59), "stall_red": (5.9, 4.13), "stall_blue": (5.9, 4.13),
         "stall_gold": (5.9, 4.13), "barrels": (5.56, 2.11), "sacks": (4.26, 2.33), "crates": (3.58, 2.98), "handcart": (2.7, 5.32),
         "haystack": (8.7, 9.61), "hay_cart": (4.1, 9.19), "woodpile": (6.6, 2.8), "smithy": (17.69, 11.1), "garden": (18.24, 14.37),
         "manor_house": (32.0, 19.2), "shipyard": (45.1, 29.19), "stable": (19.4, 12.6),
         "galleried_inn": (22.8, 14.0)}   # the models' boxes, wide and deep
for _name, (_wide, _deep) in BOXES.items():
    TYPES.setdefault(_name, dict(TYPES["byre"], role="house", width_m=_wide, depth_m=_deep, footprint_m=max(_wide, _deep), **{"in": {}}))
SIDE = 121                 # the toy country's vertices a side: 2.4 km
MID = (SIDE // 2) * VERTEX_M
MARKET = (22.0, 31.0)      # half the toy market's depth and length; its church looks north to south, +z


def at(x, z, kind="cottage_a", yaw=0.0, code="home"):
    return {"burg_code": code, "x_m": x, "z_m": z, "yaw_deg": yaw, "type": kind, "scale": 1.0, "stretch": 1.0}


def country(height=None, rows=()):
    high = np.full((SIDE, SIDE), 20.0, np.float32) if height is None else height
    ground = TakenGround()
    for r in rows:
        ground.add_rect(BUILDING, r["x_m"], r["z_m"], drawn_half(r, TYPES), r["yaw_deg"])
    return works.Country(high, high > RULES["sea_y_m"], None, (0.0, 0.0), ground)


def town(group="town", code="home"):
    """A toy town about (MID, MID): a market with its church behind it and the main street before it."""
    hd, hw = MARKET
    rows = [at(MID, MID - hd - 14.0, "church", 0.0, code), at(MID - 80.0, MID + 60.0, "merchant_a", 0.0, code)]
    streets = [{"burg_code": code, "rank": "0", "half_m": "4.0", "points": "-200.0 %.1f|200.0 %.1f" % (hd + 4.5, hd + 4.5)},
               {"burg_code": code, "rank": "1", "half_m": "3.0", "points": "150.0 %.1f|150.0 160.0" % (hd + 4.5)},
               {"burg_code": code, "rank": "3", "half_m": "0.0",
                "points": "|".join("%.1f %.1f" % (c * hw, a * hd) for a, c in ((1, 1), (1, -1), (-1, -1), (-1, 1)))}]
    c = country(rows=rows)
    works.add_streets(c.ground, streets, {code: (MID, MID)})
    burg = {"burg_code": code, "group": group, "is_port": "0", "population": "6000"}
    return burg, rows, streets, c


def laid(group="town", **over):
    burg, rows, streets, c = town(group)
    out = things.lay([(burg, MID, MID)], {"home": rows}, {}, streets, over.get("seats", set()), None, RULES, TYPES, c)
    return out, rows, c


def kinds(rows):
    return sorted(r["type"] for r in rows)


def test_a_market_is_read_from_its_four_corners():
    _burg, _rows, streets, _c = town()
    x, z, hd, hw, face = things.market(streets, (MID, MID))
    assert (x, z, hd, hw) == (MID, MID, *MARKET) and face % 360.0 == 0.0
    assert things.market(streets[:2], (MID, MID)) is None


def test_a_towns_market_has_its_cross_its_well_its_stalls_and_its_goods():
    out, rows, _c = laid("town")
    got = kinds(out)
    assert got.count("market_cross") == 1 and got.count("well") == 1 and "fountain" not in got
    assert sum(k.startswith("stall_") for k in got) == RULES["thing_stalls_town"]
    assert sum(k in things.GOODS for k in got) == RULES["thing_goods"]
    assert [r["rank"] for r in out] == list(range(len(rows), len(rows) + len(out))), "ranked after the town's own rows"
    assert {r["burg_code"] for r in out} == {"home"}
    hd, hw = MARKET
    for r in out:
        if r["type"] not in ("smithy", "garden"):
            half = half_extents(TYPES[r["type"]])
            reach = max(half) if r["yaw_deg"] % 180.0 else None
            assert abs(r["x_m"] - MID) + (reach or half[1]) <= hw + 0.01 and abs(r["z_m"] - MID) + (reach or half[0]) <= hd + 0.01, \
                r["type"] + " stands on the market, all of it"


def test_a_capital_has_the_fountain_and_a_village_the_well_alone():
    assert kinds(laid("capital")[0]).count("fountain") == 1
    assert kinds(laid("village")[0]) == ["well"]


def test_nothing_stands_in_the_way_before_a_door_on_a_street_or_against_another():
    out, rows, c = laid("city")
    church = rows[0]
    hd = drawn_half(church, TYPES)[0]
    way = (church["x_m"], church["z_m"] + hd + 0.5 * RULES["thing_door_way_m"], (0.5 * RULES["thing_door_way_m"], 0.5 * RULES["thing_door_wide_m"]), 0.0)
    for r in out:
        half = half_extents(TYPES[r["type"]])
        assert not rects_too_close(r["x_m"], r["z_m"], half, r["yaw_deg"], *way, 0.0), r["type"] + " keeps out of the church door's way"
        fresh = country(rows=rows)
        works.add_streets(fresh.ground, town()[2], {"home": (MID, MID)})
        assert fresh.ground.clear(r["x_m"], r["z_m"], half, r["yaw_deg"], {STREET: 0.0, ROAD: 0.0, BUILDING: 0.0})
    for i, a in enumerate(out):
        for b in out[i + 1:]:
            assert not rects_too_close(a["x_m"], a["z_m"], half_extents(TYPES[a["type"]]), a["yaw_deg"],
                                       b["x_m"], b["z_m"], half_extents(TYPES[b["type"]]), b["yaw_deg"], 0.0)


def test_a_cross_a_well_and_a_fountain_keep_open_ground_about_them():
    out, _rows, _c = laid("capital")
    great = [r for r in out if r["type"] in things.MONUMENTS]
    assert len(great) == 3
    for m in great:
        for r in out:
            if r is not m:
                assert not rects_too_close(r["x_m"], r["z_m"], half_extents(TYPES[r["type"]]), r["yaw_deg"], m["x_m"], m["z_m"],
                                           half_extents(TYPES[m["type"]]), m["yaw_deg"], RULES["thing_monument_clear_m"] - 0.01)


def _on_the_paving(r):
    hd, hw = MARKET
    half = half_extents(TYPES[r["type"]])
    ahead, across = (half[1], half[0]) if r["yaw_deg"] % 180.0 else half
    return abs(r["z_m"] - MID) + ahead <= hd - RULES["thing_stall_edge_m"] + 0.01 \
        and abs(r["x_m"] - MID) + across <= hw - RULES["thing_stall_edge_m"] + 0.01


def test_a_stall_stands_on_the_whole_paving_with_all_its_posts():
    for group in ("town", "city", "capital"):
        stalls = [r for r in laid(group)[0] if r["type"].startswith("stall_")]
        assert len(stalls) == RULES["thing_stalls_" + group] and all(_on_the_paving(r) for r in stalls)


def test_a_row_that_does_not_fit_whole_is_a_shorter_row():
    burg, rows, streets, c = town()
    out = things.lay([(burg, MID, MID)], {"home": rows}, {}, streets, set(), None, dict(RULES, thing_stalls_town=12), TYPES, c)
    stalls = [r for r in out if r["type"].startswith("stall_")]
    assert 2 <= len(stalls) < 12 and all(_on_the_paving(r) for r in stalls)
    assert len({r["yaw_deg"] for r in stalls}) <= 2, "two rows at most"


def test_a_stall_looks_to_the_markets_middle():
    out, _rows, _c = laid("town")
    for r in [r for r in out if r["type"].startswith("stall_")]:
        (fx, fz), _ = axes(r["yaw_deg"])
        assert (MID - r["x_m"]) * fx + (MID - r["z_m"]) * fz > 0.0


def test_a_small_thing_stands_only_where_the_ground_hardly_falls():
    tilt = np.fromfunction(lambda z, x: 20.0 + x * VERTEX_M * 0.1, (SIDE, SIDE), dtype=np.float32).astype(np.float32)
    burg, rows, streets, _c = town()
    c = country(tilt, rows)
    works.add_streets(c.ground, streets, {"home": (MID, MID)})
    out = things.lay([(burg, MID, MID)], {"home": rows}, {}, streets, set(), None, RULES, TYPES, c)
    assert not [r["type"] for r in out if r["type"] in things.FOLLOW], "a fall of 1 in 10 bears no thing without a footing"
    assert "smithy" in kinds(out), "...but a house's footing bears it"


def test_the_smithy_stands_at_a_streets_end_off_the_market_and_the_merchants():
    out, rows, _c = laid("town")
    smithy, = [r for r in out if r["type"] == "smithy"]
    assert math.hypot(smithy["x_m"] - MID, smithy["z_m"] - MID) >= RULES["street_market_reach"] * things._reach(rows, (MID, MID))
    merchant = rows[1]
    assert math.hypot(smithy["x_m"] - merchant["x_m"], smithy["z_m"] - merchant["z_m"]) >= RULES["thing_smithy_merchant_m"]
    assert abs(smithy["x_m"] - (MID + 150.0)) < 25.0 and abs(smithy["z_m"] - (MID + 160.0)) < 25.0, "at the side street's end"
    assert "smithy" not in kinds(laid("village")[0])


def test_a_garden_lies_behind_a_merchants_house_with_its_gate_to_it():
    burg, rows, streets, c = town()
    out = things.lay([(burg, MID, MID)], {"home": rows}, {}, streets, set(), None, dict(RULES, thing_garden_share=1.0), TYPES, c)
    garden, = [r for r in out if r["type"] == "garden"]
    merchant = rows[1]
    assert garden["yaw_deg"] == merchant["yaw_deg"] and garden["x_m"] == merchant["x_m"] and garden["z_m"] < merchant["z_m"]
    none = things.lay([(burg, MID, MID)], {"home": rows}, {}, streets, set(), None, dict(RULES, thing_garden_share=0.0), TYPES, town()[3])
    assert "garden" not in kinds(none)


def test_a_seat_among_the_villages_has_its_manor_house_facing_it():
    out, _rows, _c = laid("village", seats={"home"})
    manor, = [r for r in out if r["type"] == "manor_house"]
    (fx, fz), _ = axes(manor["yaw_deg"])
    assert (MID - manor["x_m"]) * fx + (MID - manor["z_m"]) * fz > 0.0
    assert "manor_house" not in kinds(laid("town", seats={"home"})[0])


def test_an_inn_has_its_stable_across_the_yard_behind_it_with_its_doors_to_the_inn():
    burg, rows, streets, c = town()
    inn = at(MID + 90.0, MID + 80.0, "galleried_inn", 30.0)
    rows.append(inn)
    c.ground.add_rect(BUILDING, inn["x_m"], inn["z_m"], drawn_half(inn, TYPES), inn["yaw_deg"])
    out = things.lay([(burg, MID, MID)], {"home": rows}, {}, streets, set(), None, RULES, TYPES, c)
    stable, = [r for r in out if r["type"] == "stable"]
    (fx, fz), (sx, sz) = axes(inn["yaw_deg"])
    dx, dz = stable["x_m"] - inn["x_m"], stable["z_m"] - inn["z_m"]
    yard = -(dx * fx + dz * fz) - half_extents(TYPES["galleried_inn"])[0] - half_extents(TYPES["stable"])[0]
    assert abs(yard - RULES["thing_stable_yard_m"]) < 0.02 and abs(dx * sx + dz * sz) < 0.02, "straight behind, the yard between"
    assert stable["yaw_deg"] == inn["yaw_deg"], "its doors look the way the inn's front does: to the inn"
    assert "stable" not in kinds(laid()[0]), "no inn, no stable"


def test_a_manor_house_has_its_stable_across_the_yard_from_one_end_with_its_doors_to_the_house():
    out, _rows, _c = laid("village", seats={"home"})
    manor, = [r for r in out if r["type"] == "manor_house"]
    stable, = [r for r in out if r["type"] == "stable"]
    (fx, fz), (sx, sz) = axes(manor["yaw_deg"])
    dx, dz = stable["x_m"] - manor["x_m"], stable["z_m"] - manor["z_m"]
    yard = abs(dx * sx + dz * sz) - half_extents(TYPES["manor_house"])[1] - half_extents(TYPES["stable"])[0]
    assert abs(yard - RULES["thing_stable_yard_m"]) < 0.02 and abs(dx * fx + dz * fz) < 0.02, "level with the house, the yard between"
    (ax, az), _ = axes(stable["yaw_deg"])
    assert -(dx * ax + dz * az) > 0.0, "its doors to the house"
    assert "stable" not in kinds(laid("village")[0]), "no manor house, no stable"


def farm(code="manor_7", x=600.0, z=600.0):
    return [at(x, z, "farmhouse_a", 0.0, code), at(x + 30.0, z + 20.0, "byre", 270.0, code)]


def test_a_farmyard_has_one_to_three_things_each_of_its_own_kind():
    for n in range(12):
        code = "manor_%d" % n
        rows = farm(code)
        out = things.lay([], {}, {code: rows}, [], set(), None, RULES, TYPES, country(rows=rows))
        got = kinds(out)
        assert 1 <= len(got) <= RULES["thing_farm_max"] and len(set(got)) == len(got)
        assert set(got) <= {"haystack", "hay_cart", "woodpile"} and {r["burg_code"] for r in out} == {code}
        fresh = country(rows=rows)
        for r in out:
            lean = RULES["thing_lean_m"] if r["type"] == "woodpile" else RULES["thing_clear_m"]
            assert fresh.ground.clear(r["x_m"], r["z_m"], half_extents(TYPES[r["type"]]), r["yaw_deg"], {BUILDING: lean - 0.01})


def test_a_place_is_furnished_the_same_whatever_else_is():
    one = farm("manor_1")
    alone = things.lay([], {}, {"manor_1": one}, [], set(), None, RULES, TYPES, country(rows=one))
    other = farm("manor_2", 1500.0, 1500.0)
    both = things.lay([], {}, {"manor_2": other, "manor_1": one}, [], set(), None, RULES, TYPES, country(rows=one + other))
    assert [r for r in both if r["burg_code"] == "manor_1"] == alone
    assert things.lay([], {}, {"manor_1": one}, [], set(), None, RULES, TYPES, country(rows=one)) == alone


def test_a_rick_stands_on_the_edge_of_a_mown_field_near_the_farm():
    rows = farm("manor_3")
    meadow = np.zeros((SIDE, SIDE), bool)
    meadow[36:44, 36:44] = True                                  # 720 to 860 m: its near corner 170 m off the farm
    c = country(rows=rows)
    out = things.lay([], {}, {"manor_3": rows}, [], set(), meadow, dict(RULES, thing_farm_max=1), TYPES, c)
    ricks = [r for r in out if r["type"] == "haystack" and math.hypot(r["x_m"] - 600.0, r["z_m"] - 600.0) > 100.0]
    assert len(ricks) == 1
    vx, vz = ricks[0]["x_m"] / VERTEX_M, ricks[0]["z_m"] / VERTEX_M
    assert meadow[int(vz), int(vx)] and (vx in (36.0, 43.0) or vz in (36.0, 43.0)), "on the meadow's own edge"
    far = np.zeros((SIDE, SIDE), bool)
    far[100:110, 100:110] = True
    out = things.lay([], {}, {"manor_3": rows}, [], set(), far, dict(RULES, thing_farm_max=1), TYPES, country(rows=rows))
    assert all(math.hypot(r["x_m"] - 600.0, r["z_m"] - 600.0) < 100.0 for r in out), "none past thing_rick_reach_m"


def test_a_larger_harbours_shipyard_has_its_slip_in_the_sea_and_its_yard_dry():
    sea = RULES["sea_y_m"]
    shore = np.fromfunction(lambda z, x: sea + 3.0 - (x - 70.0) * VERTEX_M * 0.25, (SIDE, SIDE), dtype=np.float32)
    high = np.clip(shore, sea - 6.0, sea + 3.0).astype(np.float32)   # land to the west, the sea from x = 1,640 m on
    rows = [at(1500.0, MID, "merchant_a", 0.0, "port"), at(1500.0, MID + 40.0, "church", 0.0, "port")]
    c = country(high, rows)
    burg = {"burg_code": "port", "group": "city", "is_port": "1", "population": "20000"}
    out = things.lay([(burg, 1500.0, MID)], {"port": rows}, {}, [], set(), None, RULES, TYPES, c)
    yard, = [r for r in out if r["type"] == "shipyard"]
    hd, hw = half_extents(TYPES["shipyard"])
    _, (wx, wz) = axes(yard["yaw_deg"])
    assert wx > 0.9, "its +x looks east, to the water"
    assert c.height_at(yard["x_m"] + wx * (hw - 1.0), yard["z_m"] + wz * (hw - 1.0)) < sea
    assert c.height_at(yard["x_m"] - wx * (hw - 1.0), yard["z_m"] - wz * (hw - 1.0)) > sea
    small = dict(burg, group="town", population="3000")
    assert "shipyard" not in kinds(things.lay([(small, 1500.0, MID)], {"port": rows}, {}, [], set(), None, RULES, TYPES, country(high, rows)))


def test_the_things_that_follow_the_ground_are_the_tables_ground_rows():
    with open(os.path.join(ROOT, "data", "screens", "map3d", "map3d_houses.csv")) as f:
        seated = {r["type"] for r in csv.DictReader(f) if r.get("seat") == "ground"}
    assert seated == set(things.FOLLOW)
