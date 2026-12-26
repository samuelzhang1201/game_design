"""Unit tests for the walls the open settlements would have (bake_walls.py), and for the table that was baked.

  python3 -m pytest tools/map3d/test_bake_walls.py
"""
import csv
import math
import os

import numpy as np

import bake_streets
import bake_walls as walls
import bake_works as works
import bake_world
from bake_houses import VERTEX_M
from taken_ground import BUILDING, TakenGround, drawn_half, rects_too_close

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BAKE = os.path.join(ROOT, "assets", "3D", "terrain", "beria", "bake")
RULES = bake_world.load_rules()
TYPES = bake_world.house_types()
SIDE = 121                    # the toy country's vertices a side: 2.4 km
K = 2.5                       # its vertices to a pack pixel
MID = (SIDE // 2) * VERTEX_M


def at(x, z, kind="cottage_a", yaw=0.0, rank=0):
    return {"burg_code": "home", "rank": rank, "x_m": MID + x, "z_m": MID + z, "yaw_deg": yaw, "type": kind, "scale": 1.0,
            "height_scale": 1.0, "stretch": 1.0}


def houses(n=16, r=90.0):
    return [at(0.0, 0.0, "church")] + [at(r * math.cos(i * math.tau / n), r * math.sin(i * math.tau / n), rank=i + 1) for i in range(n)]


def planned(rows, things=(), streets=(), features=""):
    ground = TakenGround()
    for r in list(rows) + list(things):
        ground.add_rect(BUILDING, r["x_m"], r["z_m"], drawn_half(r, TYPES), r["yaw_deg"])
    high = np.full((SIDE, SIDE), 20.0, np.float32)
    country = works.Country(high, high > RULES["sea_y_m"], None, (0.0, 0.0), ground)
    burg = {"burg_code": "home", "group": "town", "features": features, "x": MID / VERTEX_M / K, "y": MID / VERTEX_M / K}
    return walls.lay([(burg, MID, MID)], {"home": rows}, {"home": list(things)}, list(streets), RULES, TYPES, country, K)


def kinds(rows):
    return {r["type"] for r in rows}


def clashes(wall, rows):
    return [(q["type"], r["type"]) for q in wall for r in rows if math.hypot(q["x_m"] - r["x_m"], q["z_m"] - r["z_m"]) < 80.0 and
            rects_too_close(q["x_m"], q["z_m"], drawn_half(q, TYPES), q["yaw_deg"], r["x_m"], r["z_m"], drawn_half(r, TYPES), r["yaw_deg"], 0.0)]


def test_an_open_town_gets_a_wall_round_its_houses():
    rows = houses()
    wall = planned(rows)
    assert kinds(wall) == set(walls.KINDS)
    assert not clashes(wall, rows)
    assert min(math.hypot(q["x_m"] - MID, q["z_m"] - MID) for q in wall) > 90.0


def test_its_rows_are_ranked_after_the_towns_own():
    rows = houses()
    ranks = [q["rank"] for q in planned(rows)]
    assert ranks == list(range(len(rows), len(rows) + len(ranks)))


def test_a_place_with_works_or_with_too_few_houses_gets_none():
    assert planned(houses(), features="walls") == []
    assert planned(houses(), features="plaza|citadel") == []
    assert planned(houses(n=3)) == []
    assert planned([]) == []


def test_the_line_goes_round_a_smithy_at_the_edge():
    smithy = at(114.0, 0.0, "smithy", rank=17)
    assert clashes(planned(houses()), [smithy]), "premise: it stands where the line would run"
    assert not clashes(planned(houses(), [smithy]), houses() + [smithy])


def test_a_main_street_goes_out_by_a_gate_and_a_lane_stays_inside():
    main = {"burg_code": "home", "rank": "0", "half_m": "4.0", "points": "0.0 40.0|0.0 400.0"}
    gate = [q for q in planned(houses(), streets=[main]) if q["type"] == "wall_gate"]
    assert any(abs(q["x_m"] - MID) < 14.0 and q["z_m"] > MID for q in gate)
    lane = {"burg_code": "home", "rank": "2", "half_m": "2.0", "points": "60.0 60.0|105.0 105.0"}
    ring = [q for q in planned(houses(), streets=[lane]) if q["x_m"] > MID and q["z_m"] > MID]
    corner = min(ring, key=lambda q: abs((q["x_m"] - MID) - (q["z_m"] - MID)))
    assert math.hypot(corner["x_m"] - MID, corner["z_m"] - MID) > math.hypot(105.0, 105.0)


def test_a_street_town_and_an_open_one_share_their_walls_numbers():
    rules = bake_streets.wall_rules(RULES)
    assert [rules[k] for k in ("wall_margin_m", "wall_dilate_bins", "wall_smooth_passes")] == \
        [RULES["street_" + k] for k in ("wall_margin_m", "wall_dilate_bins", "wall_smooth_passes")]


def read(path):
    with open(path, encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def numbers(r):
    return dict(r, **{k: float(r[k]) for k in ("x_m", "z_m", "yaw_deg", "scale") if r.get(k)}, stretch=float(r.get("stretch") or 1.0))


def test_the_baked_table_has_a_wall_for_every_open_settlement_and_none_through_a_house_of_its_own():
    baked = works.by_code([numbers(r) for r in read(os.path.join(BAKE, "town_walls.csv"))])
    burgs = {b["burg_code"]: b for b in read(os.path.join(ROOT, "data", "maps", "beria", "political", "burgs.csv"))}
    own = works.by_code([numbers(r) for r in read(os.path.join(BAKE, "houses.csv")) if r["burg_code"] in burgs])
    open_ones = {c for c, b in burgs.items() if walls.is_open(b) and
                 sum(TYPES[r["type"]]["role"] in walls.STANDS for r in own.get(c, [])) >= int(RULES["wall_min_houses"])}
    assert set(baked) == open_ones
    through = {}
    for code, wall in baked.items():
        assert kinds(wall) <= set(walls.KINDS) and "wall_gate" in kinds(wall), code
        assert min(int(q["rank"]) for q in wall) > max(int(r["rank"]) for r in own[code]), code
        hit = clashes(wall, [r for r in own[code] if TYPES[r["type"]]["role"] in walls.STANDS])
        if hit:
            through[code] = hit
    assert through == {}
