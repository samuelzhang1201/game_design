"""Unit tests for what stands beside a settlement's plan: types, variants, walls, piers.

  python3 -m pytest tools/map3d/test_bake_houses.py
"""
import csv
import math
import os

import numpy as np

import bake_houses
import taken_ground

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

VW = VH = 64
K = 2.5           # vertices per pack px, as bake_world.py's k
CENTRE = 32.0     # vertex coords of the toy burg
CENTRE_COL = 32   # the column the toy sea stops at

RULES = {
    "house_max_slope": 0.38, "house_max_drop_m": 8.0, "house_landmark_max_drop_m": 10.0,
    "house_shore_min_m": 25, "house_port_shore_min_m": 6, "house_plaza_m": 8, "house_pad_blend_m": 60,
    "house_height_min": 0.75, "house_height_max": 1.5,
}

TYPES = {
    "cottage_a": {"role": "house", "weight": 1.0, "footprint_m": 7.0, "min_group": "village"},
    # a big house-role type, mirroring the real map3d_houses.csv's longhouse
    # (16 m) -- without one, this fixture is too small to ever expose the
    # frontage slack (the frontage offset can push a house-role candidate
    # well past the barn ring before its role, decided from a SMALLER
    # assumed size, is even chosen)
    "longhouse": {"role": "house", "weight": 0.4, "footprint_m": 16.0, "min_group": "village"},
    "barn":      {"role": "barn",  "weight": 1.0, "footprint_m": 13.0, "min_group": "village"},
    "chapel":    {"role": "landmark", "weight": 1.0, "footprint_m": 10.0, "min_group": "village"},
    "palace":    {"role": "landmark", "weight": 1.0, "footprint_m": 34.0, "min_group": "capital"},
}


def burg(code="toy", pop=4000, group="town", port=0, x=CENTRE / K, y=CENTRE / K):
    return {"burg_code": code, "population": pop, "group": group,
            "is_port": port, "x": x, "y": y}


def flat_world(land_value=1.0):
    foot = np.zeros((VH, VW), np.float32)
    yy, xx = np.mgrid[0:VH, 0:VW].astype(np.float32)
    d = np.hypot(xx - CENTRE, yy - CENTRE)
    foot[:] = np.clip(1.0 - d / 20.0, 0, 1)
    land = np.full((VH, VW), land_value, np.float32)
    height = np.zeros((VH, VW), np.float32)
    return foot, land, height


def _ways(roads=(), rivers=(), half=9.0):
    """The taken ground of a toy settlement: `roads` ([points]) of `half`
    metres either side, `rivers` ([(points, width)]), offsets from its point."""
    ground = taken_ground.TakenGround()
    for line in roads:
        ground.add_line(taken_ground.ROAD, line, half)
    for line, width in rivers:
        ground.add_line(taken_ground.RIVER, line, width / 2)
    return ground


# ---- lanes, not a grid ----

if __name__ == "__main__":
    for name, fn in sorted(globals().items()):
        if name.startswith("test_") and callable(fn):
            fn()
            print("ok", name)


def test_a_landmark_stands_on_a_levelled_terrace():
    """A palace on a hillside must not stand on a tower of its own
    footing: level_pad cuts and fills the ground under the landmark and its
    square to one height and eases back to the hill; the sea is untouched."""
    height = np.tile(np.arange(VW, dtype=np.float32) * 6.0, (VH, 1))   # a 0.3 slope
    land = np.ones((VH, VW), np.float32)
    land[:, :4] = 0.0
    before = height.copy()
    half = bake_houses.half_extents(TYPES["palace"])
    bake_houses.level_pad(height, CENTRE, CENTRE, half, 0.0, RULES, land=land)
    pad = height[int(CENTRE) - 1:int(CENTRE) + 2, int(CENTRE) - 1:int(CENTRE) + 2]
    assert pad.max() - pad.min() < 1e-3, "the ground under the landmark is level"
    assert abs(float(pad.mean()) - float(before[int(CENTRE), int(CENTRE)])) < 6.0, "cut and fill, not a mound"
    assert np.array_equal(height[:, :4], before[:, :4]), "the sea is never touched"
    far = int(CENTRE + (max(half) + RULES["house_plaza_m"] + 20 + RULES["house_pad_blend_m"]) / 20) + 2
    assert np.array_equal(height[:, far:], before[:, far:]), "past the blend the hill is as it was"


def test_a_landmarks_terrace_leaves_the_shore_its_strand():
    """By the water the terrace falls to the strand and does not run level to the last vertex on land:
    ground that stands high one vertex from the water draws its edge along the grid's corners."""
    inland = np.maximum(np.arange(VW, dtype=np.float32) - (CENTRE - 3.0), 0.0)   # vertices from the water
    height = np.tile(np.where(inland > 0.0, np.minimum(2.0 * inland ** 2, 30.0), -4.0).astype(np.float32), (VH, 1))
    land = np.tile((inland > 0.0).astype(np.float32), (VH, 1))
    before = height.copy()
    rules = dict(RULES, sea_y_m=0.0, shore_m=4.0, coast_ramp_m=40.0, house_pad_shore_rise=1.0)
    bake_houses.level_pad(height, CENTRE, CENTRE, bake_houses.half_extents(TYPES["palace"]), 0.0, rules, land=land)
    first = int(np.argmax(land[0] > 0.0))
    row = height[int(CENTRE)]
    assert row[first] <= max(before[int(CENTRE), first], rules["shore_m"]) and row[first] < 5.0
    assert row[int(CENTRE)] > 12.0, "the terrace itself keeps its height"


def test_landmark_variants_of_one_rank_are_picked_per_settlement():
    """The church and the palace keep every Tripo version as
    a VARIANT of the same rank. A capital still shows a palace (never a lower
    rank), the same burg shows the same palace every bake, and across burgs
    every variant turns up."""
    types = dict(TYPES)
    types["palace_b"] = dict(TYPES["palace"])
    types["palace_c"] = dict(TYPES["palace"])
    picks = [bake_houses._pick_landmark(types, "capital", "cap%03d" % i) for i in range(300)]
    assert set(picks) == {"palace", "palace_b", "palace_c"}
    assert all(bake_houses._pick_landmark(types, "capital", "cap%03d" % i) == p
               for i, p in enumerate(picks))
    for name in ("palace", "palace_b", "palace_c"):
        assert 50 < picks.count(name) < 150, (name, picks.count(name))
    # a lower rank never draws a capital's variants, and a lone rank is untouched
    assert bake_houses._pick_landmark(types, "village", "v1") == "chapel"
    # weight 0 retires a variant without deleting it
    types["palace_c"] = dict(TYPES["palace"], weight=0.0)
    assert "palace_c" not in {bake_houses._pick_landmark(types, "capital", "cap%03d" % i) for i in range(300)}


def test_the_real_table_gives_every_capital_a_palace_variant():
    """Over the real data/screens/map3d/map3d_houses.csv every rank keeps its centrepiece
    kind: capital → a palace variant, fort/town → a church variant."""
    with open(os.path.join(ROOT, "data", "screens", "map3d", "map3d_houses.csv"), newline="") as f:
        types = {r["type"]: r for r in csv.DictReader(f)}
    caps = {bake_houses._pick_landmark(types, "capital", "c%d" % i) for i in range(200)}
    towns = {bake_houses._pick_landmark(types, "town", "t%d" % i) for i in range(200)}
    assert caps == {"palace", "palace_b", "palace_c"}
    assert towns == {"church", "church_b"}
    assert bake_houses._pick_landmark(types, "city", "x") == "church_tower"
    assert bake_houses._pick_landmark(types, "village", "x") == "chapel"


def test_a_landmark_keeps_its_own_height_scale_when_its_row_names_one():
    """Every landmark stands in the proportion it was modelled in (1.0); a row
    that names no scale takes house_height_max."""
    assert bake_houses.landmark_height_scale({"landmark_height_scale": "1.0"}, RULES) == 1.0
    assert bake_houses.landmark_height_scale({"landmark_height_scale": ""}, RULES) == RULES["house_height_max"]
    assert bake_houses.landmark_height_scale({}, RULES) == RULES["house_height_max"]
    with open(os.path.join(ROOT, "data", "screens", "map3d", "map3d_houses.csv"), newline="") as f:
        types = {r["type"]: r for r in csv.DictReader(f)}
    for t in ("palace", "palace_b", "palace_c", "church", "church_b", "church_tower", "chapel"):
        assert bake_houses.landmark_height_scale(types[t], RULES) == 1.0


def test_the_world_bake_hands_the_landmark_height_scale_through():
    """bake_world reads the house table for the bake: it must carry the
    landmarks' own landmark_height_scale."""
    import bake_world
    types = bake_world.house_types()
    for t in ("palace", "palace_b", "palace_c", "church", "church_b", "church_tower", "chapel"):
        assert bake_houses.landmark_height_scale(types[t], RULES) == 1.0


# -- walls and piers ------------------------------------------------
WALL_RULES = dict(RULES, wall_bins=64, wall_dilate_bins=2, wall_smooth_passes=4, wall_margin_m=18,
                  wall_min_r_m=60, wall_len_m=24, wall_tower_turn_deg=12, wall_tower_every=4,
                  wall_corner_tol_m=14, wall_side_min_m=60, wall_clear_m=6, wall_tower_gap_m=42,
                  wall_min_houses=8, wall_shore_m=30, wall_river_pull_m=40, pier_len_m=60, pier_root_m=6, pier_search_m=700,
                  pier_step_m=10, pier_bearing_step_deg=5, pier_max_shore_m=6)
WALL_TYPES = dict(TYPES,
                  wall={"role": "wall", "weight": 1.0, "footprint_m": 24.0, "width_m": 24.0, "depth_m": 5.0, "min_group": "village"},
                  wall_gate={"role": "wall", "weight": 1.0, "footprint_m": 23.0, "width_m": 23.0, "depth_m": 15.0, "min_group": "village"},
                  wall_tower={"role": "wall", "weight": 1.0, "footprint_m": 14.0, "width_m": 14.0, "depth_m": 14.0, "min_group": "village"},
                  pier={"role": "pier", "weight": 1.0, "footprint_m": 60.0, "width_m": 60.0, "depth_m": 15.0, "min_group": "village"})


def _toy_town(n=30, r=90.0):
    rows = [{"burg_code": "toy", "rank": 0, "x_m": 0.0, "z_m": 0.0, "yaw_deg": 0.0, "type": "chapel",
             "scale": 1.0, "height_scale": 1.5}]
    for i in range(n):
        a = 2 * math.pi * i / n
        d = r * (0.4 + 0.6 * ((i * 7) % n) / n)
        rows.append({"burg_code": "toy", "rank": i + 1, "x_m": d * math.cos(a), "z_m": d * math.sin(a),
                     "yaw_deg": 0.0, "type": "cottage_a", "scale": 1.0, "height_scale": 1.0})
    return rows


def test_a_walled_town_is_ringed_outside_its_houses_with_a_gate_on_its_road():
    _, land, _ = flat_world()
    rows = _toy_town()
    b = dict(burg(), features="walls|plaza")
    road = [[(0.0, 0.0), (600.0, 0.0)]]          # a road leaving due east
    out = bake_houses.fortify(b, rows, WALL_RULES, WALL_TYPES, land, K, VW, VH, _ways(roads=road))
    kinds = {r["type"] for r in out}
    assert {"wall", "wall_gate", "wall_tower"} <= kinds
    for r in out:
        # outside every house on its own bearing (within the wall_dilate_bins spread, ~11 degrees)
        a = math.atan2(r["z_m"], r["x_m"])
        near = [h for h in rows if abs((math.atan2(h["z_m"], h["x_m"]) - a + math.pi) % (2 * math.pi) - math.pi) < 0.19]
        far = max((math.hypot(h["x_m"], h["z_m"]) + bake_houses._half_reach(WALL_TYPES[h["type"]]) for h in near), default=0.0)
        assert math.hypot(r["x_m"], r["z_m"]) > far, f"{r['type']} stands outside the houses on its bearing"
        # its front (+Z after the yaw) faces away from the town
        yaw = math.radians(r["yaw_deg"])
        assert math.sin(yaw) * r["x_m"] + math.cos(yaw) * r["z_m"] > 0
    gates = [r for r in out if r["type"] == "wall_gate"]
    assert any(abs(math.atan2(g["z_m"], g["x_m"])) < 0.35 for g in gates), "a gate stands on the east road"
    ranks = [r["rank"] for r in out]
    assert ranks == list(range(len(rows), len(rows) + len(out))), "ranks run on densely after the houses"


def _circuit_closes(out, gap=5.0):
    """Every wall module's two ends touch another module (or a gate): the
    circuit is whole."""
    segs = []
    for r in out:
        if r["type"] not in ("wall", "wall_gate"):
            continue
        half = 0.5 * WALL_TYPES[r["type"]]["width_m"] * r["stretch"]
        yaw = math.radians(r["yaw_deg"])
        a = (r["x_m"] - half * math.cos(yaw), r["z_m"] + half * math.sin(yaw))
        b = (r["x_m"] + half * math.cos(yaw), r["z_m"] - half * math.sin(yaw))
        segs.append((a, b))

    def dist(p, s):
        (ax, az), (bx, bz) = s
        vx, vz = bx - ax, bz - az
        t = max(0.0, min(1.0, ((p[0] - ax) * vx + (p[1] - az) * vz) / max(vx * vx + vz * vz, 1e-9)))
        return math.hypot(p[0] - ax - t * vx, p[1] - az - t * vz)
    return all(any(j != i and dist(e, t) < gap for j, t in enumerate(segs)) for i, s in enumerate(segs) for e in s)


def test_a_wall_is_straight_sides_that_turn_at_towers():
    _, land, _ = flat_world()
    rows = _toy_town()
    out = bake_houses.fortify(dict(burg(), features="walls"), rows, WALL_RULES, WALL_TYPES, land, K, VW, VH)
    ring = [r for r in out if r["type"] != "wall_tower"]
    towers = [r for r in out if r["type"] == "wall_tower"]
    corners = 0
    for a, b in zip(ring, ring[1:] + ring[:1]):
        turn = abs((b["yaw_deg"] - a["yaw_deg"] + 180.0) % 360.0 - 180.0)
        if turn < 0.1:
            continue
        corners += 1
        assert turn > 12.0, "the line is straight or it turns, never a slow bend"
        if "wall_gate" in (a["type"], b["type"]):
            continue
        yaw = math.radians(a["yaw_deg"])
        half = 12.0 * a["stretch"]
        ends = [(a["x_m"] + g * half * math.cos(yaw), a["z_m"] - g * half * math.sin(yaw)) for g in (-1, 1)]
        assert any(math.hypot(t["x_m"] - e[0], t["z_m"] - e[1]) < 43.0 for t in towers for e in ends), "a corner has its tower"
    assert 4 <= corners <= 12


def test_a_town_without_walls_gets_none_and_a_walled_shore_town_closes_its_wall_on_the_bank():
    _, land, _ = flat_world()
    rows = _toy_town()
    assert bake_houses.fortify(burg(), rows, WALL_RULES, WALL_TYPES, land, K, VW, VH) == []
    sea = land.copy()
    sea[:, : CENTRE_COL - 6] = 0.0                # the sea comes to 120 m west of the centre
    b = dict(burg(), features="walls")
    out = bake_houses.fortify(b, rows, WALL_RULES, WALL_TYPES, sea, K, VW, VH)
    assert out and _circuit_closes(out), "the wall closes, along the shore"
    for r in out:
        vx = CENTRE + r["x_m"] / bake_houses.VERTEX_M
        assert vx >= CENTRE_COL - 6, f"{r['type']} stands on the land"
    assert any(r["type"] == "wall_gate" for r in out), "a wall with no road still has a gate"
    assert _circuit_closes(bake_houses.fortify(b, rows, WALL_RULES, WALL_TYPES, land, K, VW, VH)), \
        "an inland wall closes too"


def _river_town(width):
    _, land, _ = flat_world()
    river = [([(-700.0, 0.0), (700.0, 0.0)], width)]   # running east-west through the centre
    rows = [r for r in _toy_town() if abs(r["z_m"]) > 35.0 or r["rank"] == 0]
    return bake_houses.fortify(dict(burg(), features="walls"), rows, WALL_RULES, WALL_TYPES, land,
                               K, VW, VH, _ways(rivers=river))


def test_a_stream_through_a_walled_town_takes_a_water_gate():
    out = _river_town(14.0)
    assert _circuit_closes(out)
    on_river = [r for r in out if r["type"] == "wall_gate" and abs(r["z_m"]) < 15.0]
    assert len(on_river) == 2, "a water gate where the wall crosses the stream, each side of the town"


def test_the_wall_stops_at_a_wide_river_with_a_tower_on_each_bank():
    out = _river_town(60.0)
    for r in out:
        half = 0.5 * WALL_TYPES[r["type"]]["width_m"] * r["stretch"] if r["type"] != "wall_tower" else 0.0
        reach = abs(half * math.sin(math.radians(r["yaw_deg"])))
        assert abs(r["z_m"]) - reach > 26.0, f"{r['type']} keeps out of the river"
    banks = [r for r in out if r["type"] == "wall_tower" and abs(r["z_m"]) < 40.0]
    assert sorted((r["x_m"] > 0, r["z_m"] > 0) for r in banks) == \
        [(False, False), (False, True), (True, False), (True, True)], "a tower ends the wall on each bank"


def test_a_port_runs_its_pier_from_the_shore_out_to_sea():
    _, land, height = flat_world()
    height[:] = 6.0
    sea = land.copy()
    sea[:, : CENTRE_COL - 8] = 0.0                # the shore 160 m west of the centre
    rows = _toy_town()
    assert bake_houses.harbour(burg(), rows, WALL_RULES, sea, height, K, VW, VH, 5.0) == []
    out = bake_houses.harbour(burg(port=1), rows, WALL_RULES, sea, height, K, VW, VH, 5.0)
    assert len(out) == 1 and out[0]["type"] == "pier"
    p = out[0]
    yaw = math.radians(p["yaw_deg"])
    along = (math.cos(yaw), -math.sin(yaw))       # the mesh's +X: out to sea
    assert along[0] < -0.9, "the pier runs west, out to the sea"
    head_vx = CENTRE + (p["x_m"] + along[0] * 28.0) / bake_houses.VERTEX_M
    root_vx = CENTRE + (p["x_m"] - along[0] * 30.0) / bake_houses.VERTEX_M
    assert head_vx < CENTRE_COL - 8, "its head is over the water"
    assert root_vx >= CENTRE_COL - 8 - 0.5, "its landward end meets the bank"


# -- cliff harbours and ships ----------------------------------------
SHIP_RULES = dict(WALL_RULES, pier_cliff_min_shore_m=20, pier_cliff_back_m=20, pier_cliff_root_m=-25,
                  pier_cliff_scale=1.0, pier_cliff_height_scale=1.0,
                  pier_cliff_root_max_m=-65, pier_cliff_root_step_m=10, pier_gate_reach_m=100,
                  pier_stair_town_rise_m=30, pier_stair_root_m=-10, pier_stair_root_max_m=-40,
                  pier_stair_root_step_m=10,
                  ship_count_village=1, ship_count_fort=1, ship_count_town=1,
                  ship_count_city=2, ship_count_capital=2, ship_gap_m=1.5, ship_step_m=8, ship_tries=5,
                  ship_anchor_m=30, ship_margin_m=3)
SHIP_TYPES = dict(WALL_TYPES,
                  pier={"role": "pier", "weight": 1.0, "footprint_m": 60.0, "width_m": 60.0, "depth_m": 15.4, "min_group": "village"},
                  pier_cliff={"role": "pier", "weight": 1.0, "footprint_m": 140.0, "width_m": 140.0, "depth_m": 130.0, "min_group": "town",
                              "height_m": 62.4},
                  fishing_boat={"role": "ship", "weight": 1.0, "footprint_m": 16.0, "width_m": 16.0, "depth_m": 7.5, "min_group": "village"},
                  cog={"role": "ship", "weight": 1.0, "footprint_m": 36.0, "width_m": 36.0, "depth_m": 21.5, "min_group": "town"},
                  longship={"role": "ship", "weight": 0.6, "footprint_m": 40.0, "width_m": 40.0, "depth_m": 21.4, "min_group": "town"},
                  carrack={"role": "ship", "weight": 1.0, "footprint_m": 56.0, "width_m": 56.0, "depth_m": 30.7, "min_group": "city"})


def _west_sea(shore_h=6.0):
    _, land, height = flat_world()
    height[:] = shore_h
    sea = land.copy()
    sea[:, : CENTRE_COL - 8] = 0.0                # the shore 160 m west of the centre
    height[:, : CENTRE_COL - 8] = 0.0
    return sea, height


def _hull_on_water(r, sea):
    t = SHIP_TYPES[r["type"]]
    yaw = math.radians(r["yaw_deg"])
    along, across = (math.cos(yaw), -math.sin(yaw)), (math.sin(yaw), math.cos(yaw))
    for a in (-1, 0, 1):
        for b in (-1, 0, 1):
            x = r["x_m"] + along[0] * a * t["width_m"] / 2 + across[0] * b * t["depth_m"] / 2
            z = r["z_m"] + along[1] * a * t["width_m"] / 2 + across[1] * b * t["depth_m"] / 2
            vx, vy = int(round(CENTRE + x / bake_houses.VERTEX_M)), int(round(CENTRE + z / bake_houses.VERTEX_M))
            if sea[vy, vx] >= 0.5:
                return False
    return True


def test_a_port_moors_ships_by_its_size_on_the_water():
    sea, height = _west_sea()
    rows = _toy_town()
    for group, n, first in (("village", 1, "fishing_boat"), ("town", 1, "cog"), ("city", 2, "carrack"),
                            ("capital", 2, "carrack")):
        out = bake_houses.harbour(burg(port=1, group=group), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                                  types=SHIP_TYPES)
        assert out[0]["type"] == "pier", group + "'s low shore takes the timber pier"
        ships = [r for r in out if SHIP_TYPES[r["type"]]["role"] == "ship"]
        assert len(ships) == n, f"a {group} moors {n} ship(s)"
        assert ships[0]["type"] == first, f"a {group}'s first ship is the grandest it allows"
        for s in ships:
            assert bake_houses._group_allows(group, SHIP_TYPES[s["type"]]["min_group"])
            assert _hull_on_water(s, sea), f"{s['type']} at a {group} floats, its whole hull on water"
        assert [r["rank"] for r in out] == list(range(len(rows), len(rows) + len(out)))


def citadel(group):
    return dict(burg(port=1, group=group), features="citadel")


def test_a_cliff_shore_takes_the_cliff_harbour_with_its_rock_to_the_land():
    sea, height = _west_sea(shore_h=40.0)
    rows = _toy_town()
    out = bake_houses.harbour(citadel("town"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                              types=SHIP_TYPES)
    assert out[0]["type"] == "pier_cliff", "a 35 m cliff takes the cliff harbour, never the timber pier"
    yaw = math.radians(out[0]["yaw_deg"])
    assert math.cos(yaw) < -0.9, "its quay (+X) runs west, out to the sea; its rock to the land"
    assert all(_hull_on_water(s, sea) for s in out[1:]), "its ship rides on the water"
    # a village may not raise a cliff harbour: its boat rides off the open shore
    out = bake_houses.harbour(citadel("village"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                              types=SHIP_TYPES)
    assert [r["type"] for r in out] == ["fishing_boat"]
    assert _hull_on_water(out[0], sea)


def test_a_citadel_takes_its_cliff_over_a_nearer_low_shore():
    sea, height = _west_sea()                    # a low shore 160 m west ...
    sea[: CENTRE_COL - 12, :] = 0.0              # ... and a sea 240 m north
    height[: CENTRE_COL - 12, :] = 0.0
    height[CENTRE_COL - 12: CENTRE_COL - 8, CENTRE_COL - 4:] = 40.0   # under a cliff (the north shore only)
    rows = _toy_town()
    town = bake_houses.harbour(burg(port=1, group="town"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                               types=SHIP_TYPES)
    assert town[0]["type"] == "pier", "a town without a citadel takes its nearer low shore"
    cap = bake_houses.harbour(citadel("capital"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                              types=SHIP_TYPES)
    assert cap[0]["type"] == "pier_cliff", "the citadel is the cliff harbour"
    assert math.sin(math.radians(cap[0]["yaw_deg"])) > 0.9, "out to the north sea (+X onto -z)"


def test_a_port_whose_castle_is_a_keep_takes_no_cliff_harbour_as_well():
    sea, height = _west_sea(shore_h=40.0)
    where = dict(rules=SHIP_RULES, land=sea, height=height, k=K, vw=VW, vh=VH, sea_y=5.0, types=SHIP_TYPES)
    assert bake_houses.takes_cliff(citadel("town"), **where) and not bake_houses.takes_cliff(burg(port=1, group="town"), **where)
    out = bake_houses.harbour(dict(citadel("town"), cliff_castle=False), _toy_town(), **where)
    assert "pier_cliff" not in [r["type"] for r in out]


def test_a_ship_lies_alongside_its_pier():
    """A ship lies close alongside its pier: parallel to it,
    its hull ship_gap_m off the deck's side."""
    sea, height = _west_sea()
    rows = _toy_town()
    out = bake_houses.harbour(burg(port=1, group="city"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                              types=SHIP_TYPES)
    pier = out[0]
    yaw = math.radians(pier["yaw_deg"])
    d = (math.cos(yaw), -math.sin(yaw))
    for s in out[1:]:
        sy = math.radians(s["yaw_deg"])
        assert abs(math.cos(sy) * d[0] - math.sin(sy) * d[1]) > 0.99, f"{s['type']} lies parallel to the pier"
        off = abs((s["x_m"] - pier["x_m"]) * d[1] - (s["z_m"] - pier["z_m"]) * d[0])
        want = 6.2 + 1.5 + SHIP_TYPES[s["type"]]["depth_m"] / 2
        assert abs(off - want) < 0.5, f"{s['type']} is moored {off:.1f} m off the pier's axis, not {want:.1f}"
        along = (s["x_m"] - pier["x_m"]) * d[0] + (s["z_m"] - pier["z_m"]) * d[1]
        assert abs(along) < 30.0 + 8.0 * 4, f"{s['type']} stays beside the pier, not off its head"


def test_a_pier_takes_the_shore_nearest_the_houses():
    """A harbour is one with its town: the town lies
    to the north, by a north sea; the west sea is nearer its centre, but the
    pier goes north, to the houses."""
    _, land, height = flat_world()
    height[:] = 6.0
    sea = land.copy()
    sea[:, : CENTRE_COL - 8] = 0.0                # 160 m west of the centre ...
    sea[: CENTRE_COL - 14, :] = 0.0               # ... and 280 m north
    height[sea < 0.5] = 0.0
    rows = [dict(r, z_m=r["z_m"] - 150.0) if r["rank"] else r for r in _toy_town(r=60.0)]
    out = bake_houses.harbour(burg(port=1, group="town"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                              types=SHIP_TYPES)
    yaw = math.radians(out[0]["yaw_deg"])
    assert out[0]["type"] == "pier" and math.sin(yaw) > 0.7, "the pier runs out north, from beside the houses"


def test_a_cliff_harbour_keeps_its_proportions_clear_of_a_taller_cliff():
    """On a 170 m plateau the harbour is
    never grown or stretched to the top — it keeps scale 1 and stands out
    from the cliff, walked out to sea until no ground rises over its castle's
    lowest course."""
    sea, height = _west_sea(shore_h=170.0)
    rows = _toy_town()
    p = bake_houses.harbour(citadel("capital"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                            types=SHIP_TYPES)[0]
    assert p["type"] == "pier_cliff" and p["scale"] == 1.0 and p["height_scale"] == 1.0
    d = bake_houses._frame(p)
    for x, z in bake_houses._head_corners("pier_cliff", (p["x_m"], p["z_m"]), d, 1.0):
        vx, vy = int(round(CENTRE + x / bake_houses.VERTEX_M)), int(round(CENTRE + z / bake_houses.VERTEX_M))
        assert height[vy, vx] <= 5.0 + bake_houses._HEADS["pier_cliff"][4], "no cliff buries its castle"
    assert p["x_m"] < -160.0 - 50.0, "walked out past its first root, off the 170 m cliff"
    # on a 40 m cliff its castle clears at once: it stands at its first root
    sea, height = _west_sea(shore_h=40.0)
    q = bake_houses.harbour(citadel("town"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                            types=SHIP_TYPES)[0]
    assert -160.0 - 70.0 < q["x_m"] < -160.0, "just off the low cliff, its rock against it"
    assert q["x_m"] > p["x_m"] + 20.0, "further out off the taller cliff"


def test_a_walled_capital_closes_its_wall_with_its_cliff_harbour_below():
    """The capital's wall closes round its
    houses; its cliff harbour stands below on the shore, outside it, and the
    ranks stay dense from the landmark."""
    sea, height = _west_sea(shore_h=40.0)
    rows = _toy_town()
    b = dict(burg(port=1, group="capital"), features="walls|citadel")
    laid = bake_houses.harbour(b, rows, SHIP_RULES, sea, height, K, VW, VH, 5.0, types=SHIP_TYPES)
    walls = bake_houses.fortify(b, rows, SHIP_RULES, SHIP_TYPES, sea, K, VW, VH)
    merged = bake_houses.clear_under(rows + walls, laid, SHIP_TYPES, SHIP_RULES)
    assert laid[0]["type"] == "pier_cliff"
    assert merged[0]["type"] == "chapel" and [r["rank"] for r in merged] == list(range(len(merged)))
    assert _circuit_closes([r for r in merged if SHIP_TYPES[r["type"]]["role"] == "wall"])
    assert len([r for r in merged if r["type"] in ("wall", "wall_gate")]) == \
        len([r for r in walls if r["type"] in ("wall", "wall_gate")]), "the harbour cuts no module"


def test_a_walled_port_opens_a_quay_gate_on_its_pier():
    sea, height = _west_sea()
    rows = _toy_town()
    b = dict(burg(port=1), features="walls")
    laid = bake_houses.harbour(b, rows, SHIP_RULES, sea, height, K, VW, VH, 5.0, types=SHIP_TYPES)
    walls = bake_houses.fortify(b, rows, SHIP_RULES, SHIP_TYPES, sea, K, VW, VH)
    merged = bake_houses.clear_under(rows + walls, laid, SHIP_TYPES, SHIP_RULES)
    root = bake_houses._pier_root(laid[0], SHIP_TYPES)
    gate = min((r for r in merged if r["type"] in ("wall", "wall_gate")),
               key=lambda r: math.hypot(r["x_m"] - root[0], r["z_m"] - root[1]))
    assert gate["type"] == "wall_gate", "the module nearest the pier is its quay gate"


# -- small cliff landings ---------
STAIR_TYPES = dict(SHIP_TYPES, pier_stair={"role": "pier", "weight": 1.0, "footprint_m": 60.0, "width_m": 60.0,
                                           "depth_m": 57.1, "min_group": "village", "height_m": 32.8})


def test_a_cliff_top_town_takes_the_small_landing_its_gate_clear():
    """A town on a 40 m cliff top takes pier_stair off its cliff, its quay out
    to sea, no cliff burying its gate, its ship alongside on the water; a
    citadel still takes its cliff harbour."""
    sea, height = _west_sea(shore_h=40.0)
    rows = _toy_town()
    out = bake_houses.harbour(burg(port=1, group="town"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                              types=STAIR_TYPES)
    p = out[0]
    assert p["type"] == "pier_stair" and p["scale"] == 1.0
    d = bake_houses._frame(p)
    assert d[0] < -0.9, "its jetty (+X) runs west, out to the sea"
    for x, z in bake_houses._head_corners("pier_stair", (p["x_m"], p["z_m"]), d, 1.0):
        vx, vy = int(round(CENTRE + x / bake_houses.VERTEX_M)), int(round(CENTRE + z / bake_houses.VERTEX_M))
        assert height[vy, vx] <= 5.0 + bake_houses._HEADS["pier_stair"][4], "no cliff buries its gate"
    ships = out[1:]
    assert ships and all(_hull_on_water(s, sea) for s in ships)
    cap = bake_houses.harbour(citadel("capital"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                              types=STAIR_TYPES)
    assert cap[0]["type"] == "pier_cliff"


def test_a_low_town_keeps_its_timber_pier_and_a_walled_cliff_town_its_quay_gate():
    sea, height = _west_sea()                       # a town 1 m over the sea
    rows = _toy_town()
    out = bake_houses.harbour(burg(port=1, group="town"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                              types=STAIR_TYPES)
    assert out[0]["type"] == "pier", "a low town keeps its timber pier"
    sea, height = _west_sea(shore_h=40.0)
    b = dict(burg(port=1, group="town"), features="walls")
    laid = bake_houses.harbour(b, rows, SHIP_RULES, sea, height, K, VW, VH, 5.0, types=STAIR_TYPES)
    walls = bake_houses.fortify(b, rows, SHIP_RULES, STAIR_TYPES, sea, K, VW, VH)
    merged = bake_houses.clear_under(rows + walls, laid, STAIR_TYPES, SHIP_RULES)
    head = bake_houses._pier_root(laid[0], STAIR_TYPES)
    gate = min((r for r in merged if r["type"] in ("wall", "wall_gate")),
               key=lambda r: math.hypot(r["x_m"] - head[0], r["z_m"] - head[1]))
    assert gate["type"] == "wall_gate", "the wall opens on the landing's stair head"
    assert _circuit_closes([r for r in merged if STAIR_TYPES[r["type"]]["role"] == "wall"])


# -- variants (so the houses do not repeat) ---------------------------

VARIANT_RULES = dict(RULES, house_wall_palettes=4, house_wall_palette_size=4,
                     house_roof_palettes=4, house_roof_palette_size=3,
                     house_variant_clear_m=45,
                     house_scale_jitter=0.12, house_height_jitter=0.4)

def test_identical_neighbours_is_found_when_they_exist():
    a = {"type": "cottage_a", "x_m": 0.0, "z_m": 0.0, "wall": 1, "roof": 2}
    b = dict(a, x_m=20.0)
    assert bake_houses.identical_neighbours([a, b], 45.0) == [(a, b)]
    assert bake_houses.identical_neighbours([a, dict(b, wall=2)], 45.0) == []
    assert bake_houses.identical_neighbours([a, dict(b, x_m=90.0)], 45.0) == []


def test_a_quarter_builds_its_own_houses_by_their_shares():
    types = {"cottage": {"role": "house", "min_group": "village", "in": {"edge": 3.0, "street": 0.0}},
             "dwelling": {"role": "house", "min_group": "town", "in": {"edge": 1.0, "street": 1.0}}}
    rng, tables = np.random.default_rng(1), {}
    drawn = [bake_houses._pick(rng, types, "house", "town", "edge", tables) for _ in range(400)]
    assert 0.65 < drawn.count("cottage") / 400 < 0.85
    assert bake_houses._pick(rng, types, "house", "town", "street", tables) == "dwelling"
    assert bake_houses._pick(rng, types, "house", "village", "street") is None, "a village builds no townhouse"


# -- port plains (every cliff-edge port on plain ground) --------
PLAIN_RULES = dict(SHIP_RULES, pier_cliff_landings=0, port_plain_rise_m=3, port_plain_blend_m=120,
                   port_plain_corridor_m=80, port_plain_max_cut_m=350, port_plain_max_grade=0.5,
                   port_plain_keep_river_band=1, port_plain_lofty=1)


def test_with_cliff_landings_off_a_cliff_port_never_takes_a_cliff_model():
    sea, height = _west_sea(shore_h=40.0)
    out = bake_houses.harbour(burg(port=1, group="capital"), _toy_town(), PLAIN_RULES, sea, height,
                              K, VW, VH, 5.0, types=STAIR_TYPES)
    assert not [r for r in out if r["type"] in ("pier_cliff", "pier_stair")]
    assert out and all(STAIR_TYPES[r["type"]]["role"] == "ship" for r in out), "its ships ride off the shore"


# -- every port gets the normal pier (a far landing before none) ------
def _piers(out):
    return [r for r in out if STAIR_TYPES[r["type"]]["role"] == "pier"]


def test_a_port_with_only_a_far_low_shore_takes_one_normal_pier_by_the_fallback():
    """The only sea is 520 m west, past pier_search_m (300): without the
    fallback the port moors ships off its shore and has no pier; with
    pier_search_fallback_m the normal timber pier lands there."""
    sea, height = _west_sea()
    sea[:, :] = 1.0
    sea[:, :6] = 0.0
    height[:, :6] = 0.0
    height[:, 6:] = 6.0
    rules = dict(PLAIN_RULES, pier_search_m=300, pier_search_fallback_m=0)
    out = bake_houses.harbour(burg(port=1), _toy_town(), rules, sea, height, K, VW, VH, 5.0,
                              water=sea < 0.5, types=STAIR_TYPES)
    assert _piers(out) == [], "no pier within pier_search_m"
    out = bake_houses.harbour(burg(port=1), _toy_town(), dict(rules, pier_search_fallback_m=2000), sea, height,
                              K, VW, VH, 5.0, water=sea < 0.5, types=STAIR_TYPES)
    assert [r["type"] for r in _piers(out)] == ["pier"], "one normal timber pier, never a cliff landing"
    assert _piers(out)[0]["x_m"] < -300.0, "it stands out at the far shore"


def test_the_fallback_walks_past_a_high_banked_river_to_the_low_sea():
    """Every bearing meets inland water first (a river, high banks). The
    sea lies beyond, past a low
    plain: the walk must continue past the river to it."""
    sea, height = _west_sea()
    sea[:, :] = 1.0
    height[:, :] = 40.0
    sea[:, :6] = 0.0                  # the sea, far west
    height[:, :6] = 0.0
    height[:, 6:22] = 6.0             # a low plain before it
    sea[:, 22:24] = 0.0               # a river between the town and the plain
    height[:, 22:24] = 0.0
    rules = dict(PLAIN_RULES, pier_search_m=300, pier_search_fallback_m=2000)
    out = bake_houses.harbour(burg(port=1), _toy_town(), rules, sea, height, K, VW, VH, 5.0,
                              water=sea < 0.5, types=STAIR_TYPES)
    assert [r["type"] for r in _piers(out)] == ["pier"], "the river bank is no sea: the walk goes on"
    assert _piers(out)[0]["x_m"] < -300.0, "the pier stands at the sea, beyond the river"


# -- a pier's root on the drawn shore -------------------------
ROOT_RULES = dict(PLAIN_RULES, map3d_pier_deck_m=1.6, pier_root_scan_m=2, pier_root_back_m=10,
                  pier_root_rise_m=1.0, pier_root_out_max_m=20)


def _ground(height, x, z):
    fx, fz = CENTRE + x / bake_houses.VERTEX_M, CENTRE + z / bake_houses.VERTEX_M
    i, j = int(math.floor(fx)), int(math.floor(fz))
    a, b = fx - i, fz - j
    return float(height[j, i] * (1 - a) * (1 - b) + height[j, i + 1] * a * (1 - b)
                 + height[j + 1, i] * (1 - a) * b + height[j + 1, i + 1] * a * b)


def _root_and_axis(p):
    yaw = math.radians(p["yaw_deg"])
    d = (math.cos(yaw), -math.sin(yaw))
    return (p["x_m"] - d[0] * 30.0, p["z_m"] - d[1] * 30.0), d


def test_a_fallback_pier_never_roots_on_a_shoal_out_in_the_strait():
    """Past the town's cliff and the strait lies
    a SHOAL the coarse cell index calls land (its ground under the sea): a
    pier rooted there would float. A run of land that never rises out of the
    sea is no shore: the pier lands on the real low shore, its root on ground
    at or over the sea."""
    sea, height = _west_sea()
    sea[:, :] = 1.0
    height[:, :] = 40.0               # the town on a cliff-top plateau
    sea[:, 22:25] = 0.0               # a strait under the cliff
    height[:, 22:25] = 0.0
    height[:, 16:22] = 4.0            # a shoal: "land" in the mask, 1 m under the sea
    sea[:, :16] = 0.0                 # open sea beyond it
    height[:, :16] = 0.0
    height[:, 50:56] = 6.0            # a real low strand far east
    sea[:, 56:] = 0.0
    height[:, 56:] = 0.0
    rules = dict(ROOT_RULES, pier_search_m=300, pier_search_fallback_m=2000)
    out = bake_houses.harbour(burg(port=1), _toy_town(), rules, sea, height, K, VW, VH, 5.0,
                              water=sea < 0.5, types=STAIR_TYPES)
    piers = _piers(out)
    assert [r["type"] for r in piers] == ["pier"]
    (rx, rz), _d = _root_and_axis(piers[0])
    assert rx > 0.0, "the pier lands on the east strand, not on the shoal in the west"
    assert _ground(height, rx, rz) >= 5.0, "its landward end stands on the shore, not out over the water"


def test_a_pier_deck_never_runs_into_the_bank_behind_its_shore():
    """The shore's ground is low enough (pier_max_shore_m) but the
    bank behind it rises steeply, and the deck — 1.6 m over the sea — must
    not run into it. No ground from pier_root_back_m behind the landward end out to
    the head stands over the deck by more than pier_root_rise_m, and the end
    stays within pier_root_out_max_m of the drawn waterline."""
    sea, height = _west_sea()
    height[:, :] = 40.0               # a steep bank ...
    height[:, CENTRE_COL - 8] = 11.0  # ... over a low shore vertex (6 m over the sea)
    height[:, : CENTRE_COL - 8] = 4.8  # a shallow sea, just under the plane
    out = bake_houses.harbour(burg(port=1), _toy_town(), ROOT_RULES, sea, height, K, VW, VH, 5.0,
                              water=sea < 0.5, types=STAIR_TYPES)
    piers = _piers(out)
    assert [r["type"] for r in piers] == ["pier"]
    (rx, rz), d = _root_and_axis(piers[0])
    top = 5.0 + 1.6 + 1.0
    for t in range(-10, 61, 2):
        g = _ground(height, rx + d[0] * t, rz + d[1] * t)
        assert g <= top + 1e-6, f"ground {g:.1f} m {t} m along the pier stands over its deck"
    behind = [_ground(height, rx - d[0] * t, rz - d[1] * t) for t in range(0, 27, 2)]
    assert max(behind) >= 5.0, "the landward end stands at the waterline, not afloat"


def test_a_pier_never_runs_along_a_beach():
    """The bearing from the town meets its beach obliquely: the
    deck runs out from the shore, never along it. The ground pier_side_clear_m
    either side of a pier's outer half lies under the sea."""
    sea, height = _west_sea()
    height[:, : CENTRE_COL - 8] = 4.0
    # a spit runs west out to sea 80 m north, beside the bearing the houses pick
    sea[CENTRE_COL - 4, CENTRE_COL - 16: CENTRE_COL - 8] = 1.0
    height[CENTRE_COL - 4, CENTRE_COL - 16: CENTRE_COL - 8] = 11.0
    rules = dict(ROOT_RULES, pier_side_clear_m=16)
    out = bake_houses.harbour(burg(port=1), _toy_town(), rules, sea, height, K, VW, VH, 5.0,
                              water=sea < 0.5, types=STAIR_TYPES)
    piers = _piers(out)
    assert [r["type"] for r in piers] == ["pier"]
    (rx, rz), d = _root_and_axis(piers[0])
    for t in range(30, 61, 2):
        for sgn in (-1.0, 1.0):
            x, z = rx + d[0] * t - d[1] * sgn * 16.0, rz + d[1] * t + d[0] * sgn * 16.0
            assert _ground(height, x, z) < 5.0, f"land {16} m beside the pier's outer half at {t} m"


def test_a_pier_runs_down_the_shore_not_across_it():
    """The houses' nearest shore meets its bearing
    obliquely. The ground here falls to the west and +z; the pier runs out
    within pier_max_skew_deg of that fall."""
    sea, height = _west_sea()
    yy, xx = np.mgrid[0:VH, 0:VW].astype(np.float32)
    # the masks' coast runs north-south (_west_sea), the ground falls to -x, +z
    height[:] = np.clip(5.0 + 0.5 * ((xx - (CENTRE_COL - 8)) - (yy - CENTRE)), 0.0, 40.0)
    rules = dict(ROOT_RULES, pier_max_skew_deg=35)
    out = bake_houses.harbour(burg(port=1), _toy_town(), rules, sea, height, K, VW, VH, 5.0,
                              water=sea < 0.5, types=STAIR_TYPES)
    piers = _piers(out)
    assert [r["type"] for r in piers] == ["pier"]
    _root, d = _root_and_axis(piers[0])
    fall = (-math.sqrt(0.5), math.sqrt(0.5))
    skew = math.degrees(math.acos(d[0] * fall[0] + d[1] * fall[1]))
    assert skew <= 35.0 + 1e-6, f"the pier runs {skew:.0f} deg off the ground's fall"


def test_a_pier_head_stands_over_the_games_own_sea_cells():
    """The game reads its cell index (MapManors.cell_at) at pack resolution:
    a pier's head must stand where that index has no cell, though the
    vertex masks call the water open nearer in."""
    sea, height = _west_sea()
    height[:, : CENTRE_COL - 8] = 4.0
    cells = np.ones((int(VH / K) + 1, int(VW / K) + 1), dtype=bool)
    cells[:, int((CENTRE_COL - 8) / K) - 1:] = False   # one pack px of cells off the shore
    out = bake_houses.harbour(burg(port=1), _toy_town(), ROOT_RULES, sea, height, K, VW, VH, 5.0,
                              water=sea < 0.5, types=STAIR_TYPES, sea_cells=cells)
    piers = _piers(out)
    assert [r["type"] for r in piers] == ["pier"]
    (rx, rz), d = _root_and_axis(piers[0])
    hx, hz = rx + d[0] * 58.0, rz + d[1] * 58.0
    px, py = int(math.floor(CENTRE / K + hx / (bake_houses.VERTEX_M * K))), \
        int(math.floor(CENTRE / K + hz / (bake_houses.VERTEX_M * K)))
    assert cells[py, px], "its head stands over a pack pixel with no cell"


# -- the taken ground: roads, rivers, the landmark's own walls ---------------------------

ROAD_RULES = dict(WALL_RULES, house_road_clear_m=2, house_river_clear_m=4, house_street_jitter_deg=6,
                  house_landmark_room_share=0.8, wall_clear_m=6)


def _rect(r, types):
    return r["x_m"], r["z_m"], taken_ground.drawn_half(r, types), r["yaw_deg"]


def test_a_wall_clears_the_whole_landmark_on_every_bearing():
    """A big landmark with houses on one side only, the sea close on the other:
    the wall is held off by all of it, not by its centre."""
    _, land, _ = flat_world()
    types = dict(WALL_TYPES, chapel=dict(WALL_TYPES["chapel"], width_m=90.0, depth_m=60.0, footprint_m=90.0))
    rows = [_toy_town()[0]] + [r for r in _toy_town() if r["x_m"] > 50.0]
    sea = land.copy()
    sea[:, : CENTRE_COL - 4] = 0.0   # 80 m west of the centre
    ground = _ways()
    for r in rows:
        taken_ground.add_building(ground, r, types)
    out = bake_houses.fortify(dict(burg(), features="walls"), rows, dict(ROAD_RULES, wall_min_houses=3), types, sea,
                              K, VW, VH, ground)
    assert out
    for r in out:
        assert ground.clear(*_rect(r, types), {taken_ground.BUILDING: 0.0}), f"{r['type']} runs through a building"


def test_a_gate_stands_astride_its_road_and_no_tower_on_it():
    _, land, _ = flat_world()
    ground = _ways(roads=[[(-700.0, 37.0), (700.0, 45.0)]])
    out = bake_houses.fortify(dict(burg(), features="walls"), _toy_town(), ROAD_RULES, WALL_TYPES, land,
                              K, VW, VH, ground)
    assert _circuit_closes(out)
    off = [abs(r["z_m"] - 41.0 - 4.0 * r["x_m"] / 700.0) for r in out if r["type"] == "wall_gate"]
    assert len(off) == 2 and max(off) < 8.0, off
    for r in out:
        if r["type"] == "wall_tower":
            assert ground.clear(*_rect(r, WALL_TYPES), {taken_ground.ROAD: 0.0})


def test_a_walls_side_is_cut_round_its_gates():
    got = bake_houses._wall_modules(200.0, [60.0, 70.0, 150.0], 24.0)
    assert got[0][0] == 0.0 and got[-1][1] == 200.0
    assert all(abs(a[1] - b[0]) < 1e-9 for a, b in zip(got, got[1:])), "whole, end to end"
    assert [(round(a), round(b)) for a, b, gate in got if gate] == [(53, 77), (138, 162)]
    assert bake_houses._wall_modules(20.0, [], 24.0) == [(0.0, 20.0, False)]
