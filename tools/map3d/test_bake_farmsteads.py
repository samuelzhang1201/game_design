"""Unit tests for the farmsteads (bake_farmsteads.py).

  python3 -m pytest tools/map3d/test_bake_farmsteads.py
"""
import math
import os

import numpy as np

import bake_farmsteads as farms
import bake_houses
import bake_world
import taken_ground
from bake_houses import VERTEX_M
from taken_ground import BUILDING, RIVER, ROAD, TakenGround, axes, half_extents, rects_too_close

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
RULES = bake_world.load_rules()
TYPES = bake_world.house_types()
K = 2.5              # vertices per pack px, as the bake's
SIDE = 20            # a toy manor's side in pack px: 1 km
ACROSS, DOWN = 4, 3  # the toy country's manors
MANORS = list(range(ACROSS * DOWN))


def country(tilt=0.0):
    """A country of square manors on one even slope: (land, height, cell_of)."""
    cell_of = np.arange(ACROSS * DOWN).reshape(DOWN, ACROSS).repeat(SIDE, 0).repeat(SIDE, 1)
    vh, vw = int(DOWN * SIDE * K), int(ACROSS * SIDE * K)
    height = 50.0 + tilt * VERTEX_M * np.arange(vw, dtype=np.float32)[None, :].repeat(vh, 0)
    return np.ones((vh, vw), bool), height, cell_of


def laid(ground=None, tilt=0.0, field_m=None, manors=None, counts=None, land=None):
    dry, height, cell_of = country(tilt)
    return farms.lay(MANORS if manors is None else manors, RULES, TYPES, dry if land is None else land, height, cell_of, K,
                     ground or TakenGround(), field_m, counts)


def by_farm(rows):
    out = {}
    for r in rows:
        out.setdefault(r["burg_code"], []).append(r)
    return out


def test_every_manor_gets_one_farm_on_its_own_ground():
    farmed = by_farm(laid())
    assert set(farmed) == {farms.code_of(c) for c in MANORS}
    _land, _height, cell_of = country()
    for code, rows in farmed.items():
        assert [r["rank"] for r in rows] == list(range(len(rows)))
        roles = [TYPES[r["type"]]["role"] for r in rows if r["type"] != "dovecote"]
        assert roles in (["house", "barn"], ["house", "barn", "house"])
        assert all(TYPES[r["type"]]["min_group"] == "village" for r in rows), "no townhouse on a farm"
        cells = farms.cells_at(cell_of, K, np.array([r["x_m"] for r in rows]) / VERTEX_M,
                               np.array([r["z_m"] for r in rows]) / VERTEX_M)
        assert {farms.code_of(c) for c in cells} == {code}


def test_a_farm_has_the_columns_of_a_house():
    for r in laid():
        assert set(r) == {"burg_code", "rank", "x_m", "z_m", "yaw_deg", "type", "scale", "height_scale", "stretch",
                          "wall", "roof"}


def test_the_buildings_stand_round_the_yard_and_face_it():
    """Over many plans: no two walls meet, and each front looks on the yard."""
    for n in range(300):
        rng = np.random.default_rng(n)
        planned = farms.plan(rng, RULES, TYPES)
        yaw = float(rng.uniform(0.0, 360.0))
        for p in (planned, farms.hill_plan(planned, RULES, TYPES)):
            built = farms.stand(p, 500.0, 300.0, yaw, RULES, TYPES)
            for i, (a, ah) in enumerate(built):
                (fx, fz), _ = axes(a["yaw_deg"])
                ahead = (500.0 - a["x_m"]) * fx + (300.0 - a["z_m"]) * fz
                assert ahead > ah[0], "%s of plan %d has its back to the yard" % (a["type"], n)
                for b, bh in built[i + 1:]:
                    assert not rects_too_close(a["x_m"], a["z_m"], ah, a["yaw_deg"],
                                               b["x_m"], b["z_m"], bh, b["yaw_deg"], RULES["house_gap_m"]), n


def test_the_same_manor_has_the_same_farm_whoever_its_neighbours_are():
    whole = by_farm(laid())
    alone = by_farm(laid(manors=[5]))
    assert alone == {farms.code_of(5): whole[farms.code_of(5)]}
    assert len({tuple(sorted(r["type"] for r in rows)) for rows in whole.values()}) > 1, "the farms are not all one"


def test_a_farm_stands_by_the_road_and_opens_on_it():
    ground = TakenGround()
    ground.add_line(ROAD, [(0.0, 1500.0), (4000.0, 1500.0)], 9.0)   # through the middle row of manors
    counts = {}
    farmed = by_farm(laid(ground, counts=counts))
    assert counts == {farms.ROADSIDE: ACROSS, farms.OPEN: len(MANORS) - ACROSS}
    for c in range(ACROSS, 2 * ACROSS):
        rows = farmed[farms.code_of(c)]
        house = rows[0]
        assert abs(house["z_m"] - 1500.0) < 9.0 + RULES["farmstead_road_gap_m"] + 2.0 * RULES["farmstead_yard_max_m"]
        (_fx, fz), _ = axes(house["yaw_deg"])
        assert fz * (1500.0 - house["z_m"]) > 0.0, "the house looks to the road"
        for r in rows:
            assert ground.clear(r["x_m"], r["z_m"], taken_ground.drawn_half(r, TYPES), r["yaw_deg"],
                                {ROAD: RULES["house_road_clear_m"]})


def test_a_farm_stands_at_the_edge_of_its_field_and_not_in_it():
    land, height, _cells = country()
    xs = np.arange(height.shape[1]) * VERTEX_M
    field_m = (300.0 - np.abs(xs - 2000.0))[None, :].repeat(height.shape[0], 0).clip(-64.0, 64.0)   # from 1700 to 2300 m
    counts = {}
    farmed = by_farm(laid(field_m=field_m, counts=counts))
    assert counts[farms.FIELDSIDE] == 2 * DOWN, "the two middle manors of each row have a field"
    for rows in farmed.values():
        for r in rows:
            assert 300.0 - abs(r["x_m"] - 2000.0) <= RULES["farmstead_field_in_m"] + 0.1


def test_a_farm_keeps_off_water_and_towns():
    land, _height, _cells = country()
    land[:, :40] = False   # the sea, over most of the first manors
    ground = TakenGround()
    ground.add_line(RIVER, [(1500.0, 0.0), (1500.0, 3000.0)], 12.0)
    ground.add_rect(BUILDING, 2500.0, 500.0, (20.0, 20.0), 30.0)
    rows = laid(ground, land=land)
    vh, vw = land.shape
    assert rows
    for r in rows:
        half = taken_ground.drawn_half(r, TYPES)
        assert ground.clear(r["x_m"], r["z_m"], half, r["yaw_deg"],
                            {RIVER: RULES["farmstead_river_clear_m"], BUILDING: RULES["farmstead_settlement_clear_m"]})
        assert bake_houses._footprint_dry(land, r["x_m"] / VERTEX_M, r["z_m"] / VERTEX_M, half, r["yaw_deg"],
                                          vw, vh, RULES["house_shore_min_m"])


def test_a_hill_manor_gets_the_small_farm_and_a_cliff_none():
    # A barn's end would hang over the house rules' fall, a byre's does not.
    barn = 2.0 * half_extents(TYPES["barn_b"])[0] * RULES["farmstead_scale"]
    tilt = 1.1 * RULES["house_max_drop_m"] / barn
    rows = laid(tilt=tilt)
    assert len(by_farm(rows)) == len(MANORS)
    _land, height, _cells = country(tilt)
    vh, vw = height.shape
    for r in rows:
        assert bake_houses._footprint_drop(height, r["x_m"] / VERTEX_M, r["z_m"] / VERTEX_M,
                                           taken_ground.drawn_half(r, TYPES), r["yaw_deg"], vw, vh) \
            <= RULES["house_max_drop_m"] + 0.01
    counts = {}
    assert laid(tilt=RULES["house_max_slope"] + 0.1, counts=counts) == []
    assert counts == {None: len(MANORS)}


def test_only_the_manors_without_a_settlement_are_empty():
    assert farms.empty_manors([7, 3, 5, 9], [5, 5, -1]) == [3, 7, 9]


def test_some_farms_have_one_dovecote_and_stand_as_they_would_without_it():
    none = dict(RULES, farmstead_lone_share=0.0)
    every = dict(RULES, farmstead_lone_share=1.0)
    land, height, cell_of = country()
    bare, full = (farms.lay(MANORS, r, TYPES, land, height, cell_of, K, TakenGround()) for r in (none, every))
    assert [r for r in full if r["type"] != "dovecote"] == bare
    for rows in by_farm(full).values():
        assert [r["type"] for r in rows].count("dovecote") == 1 and rows[-1]["type"] == "dovecote"
        for i, a in enumerate(rows):
            for b in rows[:i]:
                assert not rects_too_close(a["x_m"], a["z_m"], taken_ground.drawn_half(a, TYPES), a["yaw_deg"],
                                           b["x_m"], b["z_m"], taken_ground.drawn_half(b, TYPES), b["yaw_deg"], 0.0)
