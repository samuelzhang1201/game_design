"""Settlements laid out by their streets, on a toy ground.

  python3 -m pytest tools/map3d/test_bake_streets.py
"""
import math

import numpy as np
import pytest

import bake_streets
import bake_world
import taken_ground
from taken_ground import BUILDING, RIVER, ROAD

N, K, MID = 200, 2.5, 100.0
RULES, TYPES = bake_world.load_rules(), bake_world.house_types()


def burg(code="toy", group="town", people=9000, port=0, features="walls"):
    return {"burg_code": code, "population": people, "group": group, "is_port": port, "x": MID / K, "y": MID / K, "features": features}


def plan(b, height=None, land=None, roads=(), rivers=()):
    ground = taken_ground.TakenGround()
    for line in roads:
        ground.add_line(ROAD, line, 9.0)
    for line, width in rivers:
        ground.add_line(RIVER, line, width / 2)
    land = np.ones((N, N), np.float32) if land is None else land
    height = np.full((N, N), 50.0, np.float32) if height is None else height
    return bake_streets.place(b, RULES, TYPES, land, height, K, N, N, ground), ground


def role(p, *roles):
    return [r for r in p.rows if TYPES[r["type"]]["role"] in roles]


CROSSROADS = ([(-1500.0, 0.0), (1500.0, 30.0)],)


def test_a_town_fills_its_streets():
    p, _ = plan(burg(), roads=CROSSROADS)
    assert p.rows[0]["type"].startswith("church") and p.market
    assert len(role(p, "house")) >= 0.9 * p.target
    assert {s.rank for s in p.streets} >= {0, 2}


def test_every_town_house_fronts_a_street_or_the_market():
    p, _ = plan(burg(), roads=CROSSROADS)
    for r in role(p, "house"):
        (ax, az), _side = taken_ground.axes(r["yaw_deg"])
        half = taken_ground.drawn_half(r, TYPES)[0]
        fx, fz = r["x_m"] + ax * half, r["z_m"] + az * half
        near = min(math.hypot(x - fx, z - fz) - s.half for s in p.streets for x, z, _y, _g in s.walk(3.0))
        mx, mz, hd, hw, _face = p.market
        assert near < 6.0 or math.hypot(fx - mx, fz - mz) < math.hypot(hd, hw) + 8.0, r


@pytest.mark.parametrize("group,people", [("village", 900), ("town", 9000), ("capital", 30000)])
def test_nothing_stands_on_anything_else(group, people):
    p, _ = plan(burg(group=group, people=people), roads=CROSSROADS, rivers=[([(-900.0, 260.0), (900.0, 200.0)], 40.0)])
    ways = taken_ground.TakenGround()
    ways.add_line(ROAD, CROSSROADS[0], 9.0)
    ways.add_line(RIVER, [(-900.0, 260.0), (900.0, 200.0)], 20.0)
    for r in p.rows:
        half = taken_ground.drawn_half(r, TYPES)
        assert ways.clear(r["x_m"], r["z_m"], half, r["yaw_deg"], {ROAD: 0.0, RIVER: 0.0, BUILDING: 0.0}), r
        ways.add_rect(BUILDING, r["x_m"], r["z_m"], (half[0] - 0.05, half[1] - 0.05), r["yaw_deg"])


@pytest.mark.parametrize("code", ["alerid", "birham", "bridle"])
def test_every_street_of_a_town_whose_road_ends_there_leads_to_it_and_through_no_building(code):
    p, _ = plan(burg(code), roads=([(0.0, 0.0), (1500.0, 30.0)],))
    led = [s for s in p.streets if s.rank == 0]
    for s in led:
        led += [o for o in p.streets if o not in led and bake_streets._meet(o, s)]
    assert len(led) == len(p.streets)
    for r in role(p, "house", "landmark"):
        half = taken_ground.drawn_half(r, TYPES)
        assert all(taken_ground.rect_segment_m(r["x_m"], r["z_m"], half, r["yaw_deg"], a, b) > 0.0
                   for s in p.streets for a, b in zip(s.points, s.points[1:])), r


def test_the_same_settlement_twice_and_two_that_differ():
    a, b, c = (plan(burg(code), roads=CROSSROADS)[0] for code in ("one", "one", "two"))
    assert a.rows == b.rows and a.rows != c.rows


def test_a_village_is_one_street_with_yards():
    p, _ = plan(burg(group="village", people=1200, features=""))
    assert p.rows[0]["type"] == "chapel" and not p.wall
    assert all(s.rank == 0 for s in p.streets)
    assert role(p, "barn")


def test_a_capital_has_its_palace_apart_and_a_church_on_the_market():
    yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)
    height = 50.0 + 25.0 * np.exp(-((xx - 112) ** 2 + (yy - 100) ** 2) / 90.0)
    p, _ = plan(burg(group="capital", people=30000), height=height, roads=CROSSROADS)
    marks = role(p, "landmark")
    assert p.rows[0] is marks[0] and marks[0]["type"].startswith("palace") and marks[1]["type"].startswith("church")
    assert [r["rank"] for r in p.rows] == list(range(len(p.rows)))


def test_streets_and_houses_keep_to_gentle_ground():
    xx = np.mgrid[0:N, 0:N][1].astype(np.float32)
    height = 50.0 + 0.25 * bake_streets.VERTEX_M * np.maximum(xx - MID - 6, 0.0)   # a hillside of 1 in 4 to the east
    p, _ = plan(burg(), height=height)
    for s in p.streets:
        for (x0, z0), (x1, z1) in zip(s.points, s.points[1:]):
            climb = abs(p.height_at(x1, z1) - p.height_at(x0, z0)) / math.dist((x0, z0), (x1, z1))
            assert climb <= RULES["street_lane_grade_max"] + 1e-6 or s.rank < 0


def test_a_town_whose_point_is_in_the_river_stands_beside_it():
    p, _ = plan(burg(), rivers=[([(-1500.0, 0.0), (1500.0, 0.0)], 90.0)])
    assert len(role(p, "house")) > 0.5 * p.target


def test_the_shelf_never_lies_under_its_river():
    yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)
    fall = 0.2 * bake_streets.VERTEX_M * (N - yy)   # the river falls 1 in 5 to the south, steeper than a shelf
    height = 10.0 + fall + 0.3 * bake_streets.VERTEX_M * np.abs(xx - MID)
    was, mid = height.copy(), int(MID)
    origin = (0.0, 0.0)
    river = {"points": [[mid * bake_streets.VERTEX_M, y * bake_streets.VERTEX_M, float(was[y, mid]) + 1.0, 20.0, 0.0] for y in range(0, N, 3)]}
    line = bake_streets.river_line([river], origin)
    assert bake_streets.ease_ground(burg(), RULES, np.ones((N, N), np.float32), height, K, 300.0, line=line) > 5.0
    water = np.interp(yy[:, 0], line[:, 1], line[:, 2])[:, None]
    assert (height >= np.minimum(was, water + RULES["street_river_over_m"]) - 1.0).all()
    assert np.abs(height - was)[:, mid].max() < 1.0


def test_a_village_whose_road_runs_along_the_shore_stands_beside_it_on_land():
    yy = np.mgrid[0:N, 0:N][0].astype(np.float32)
    land = (yy < MID).astype(np.float32)
    height = np.where(land > 0, 12.0, 1.0).astype(np.float32)
    p, _ = plan(burg(group="village", people=1200, port=1, features=""), height=height, land=land, roads=CROSSROADS)
    assert len(role(p, "house")) >= 7
    assert all(p.height_at(r["x_m"], r["z_m"]) > RULES["sea_y_m"] for r in p.rows)


def test_the_shelf_is_gentle_and_leaves_the_shore():
    xx = np.mgrid[0:N, 0:N][1].astype(np.float32)
    height = 5.0 + 0.4 * bake_streets.VERTEX_M * np.maximum(xx - 80.0, 0.0)
    land = (xx >= 80.0).astype(np.float32)
    height[land == 0] = -10.0
    was = height.copy()
    cut = bake_streets.ease_ground(burg(), RULES, land, height, K, 200.0)
    assert cut > 10.0
    assert np.array_equal(height[land == 0], was[land == 0]) and np.array_equal(height[:, 80], was[:, 80])
    inner = height[96:105, 96:105]
    assert np.abs(np.diff(inner, axis=1)).max() / bake_streets.VERTEX_M < 0.2
    assert height[0, 0] == was[0, 0] and height[-1, -1] == was[-1, -1]


def test_the_rows_of_streets_csv():
    p, _ = plan(burg(), roads=CROSSROADS)
    rows = bake_streets.street_rows(p)
    market = [r for r in rows if r["rank"] == 3]
    assert len(market) == 1 and market[0]["points"].count("|") == 3
    assert len(rows) == len(p.streets) + 1


def test_a_place_builds_of_what_it_has():
    places = bake_streets.load_places(bake_world.os.path.join(bake_world.ROOT, "data", "screens", "map3d", "map3d_places.csv"))
    assert bake_streets.place_of(burg(), 700.0, {"grain": 5}, RULES) == "highland"
    assert bake_streets.place_of(burg(port=1), 10.0, {"grain": 5}, RULES) == "coast"
    assert bake_streets.place_of(burg(), 60.0, {"wood": 5, "grain": 1}, RULES) == "forest"
    assert bake_streets.place_of(burg(), 60.0, {}, RULES) == "plain"
    share = {}
    for place in ("highland", "forest"):
        # several towns: one alone is a roll of the dice
        homes = [r for i in range(6) for r in role(plan(dict(burg("toy%d" % i), place=places[place]), roads=CROSSROADS)[0], "house")]
        share[place] = sum(TYPES[r["type"]]["wall"] == "house_wall_daub" for r in homes) / len(homes)
    assert share["highland"] < 0.25 < 0.6 < share["forest"]


def test_a_people_has_its_roofs():
    a, b = (plan(dict(burg(code), people=2), roads=CROSSROADS)[0] for code in ("one", "two"))
    size = int(RULES["house_roof_palette_size"])
    assert {r["roof"] // size for p in (a, b) for r in role(p, "house")} == {2}


def test_each_quarter_of_a_town_has_its_houses():
    far = {}
    for i in range(6):   # several towns: one alone is a roll of the dice
        p, _ground = plan(burg("quarters%d" % i, "city", 20000))
        for r in role(p, "house"):
            far.setdefault(r["type"].rsplit("_", 1)[0], []).append(math.dist((r["x_m"], r["z_m"]), p.market[:2]))
    assert np.median(far["merchant"]) < np.median(far["dwelling"]), "merchants live round the market"
    assert np.median(far["farmhouse"] + far["cottage"]) > np.median(far["dwelling"]), "farmhouses and cottages at the edge"
    corners = [r for r in p.rows if r["type"].startswith("corner")]
    assert corners, "a corner house where two streets meet"
    assert not any(r["type"].startswith("warehouse") for r in p.rows), "no warehouse without water"


@pytest.mark.parametrize("group,people,halls", [("town", 5000, []), ("town", 6000, ["market_hall"]),
                                                ("town", 9000, ["market_hall", "town_hall"]), ("city", 14000, ["market_hall", "town_hall"]),
                                                ("capital", 30000, ["market_hall", "town_hall"]), ("village", 1900, [])])
def test_the_halls_come_with_the_people(group, people, halls):
    p, _ = plan(burg(group=group, people=people), roads=CROSSROADS)
    assert sorted(r["type"] for r in p.rows if r["type"].endswith("_hall")) == halls


@pytest.mark.parametrize("code", ["toy", "tay", "tey", "tiy"])
def test_the_halls_stand_at_the_market_and_leave_its_fire_room(code):
    p, _ = plan(burg(code), roads=CROSSROADS)
    x, z, hd, hw, face = p.market
    at = {r["type"]: r for r in p.rows}
    ahead, across = taken_ground.axes(face)
    for name in ("town_hall", "market_hall"):
        r = at[name]
        (fx, fz), _side = taken_ground.axes(r["yaw_deg"])
        dx, dz = x - r["x_m"], z - r["z_m"]
        assert fx * dx + fz * dz > 0.99 * math.hypot(dx, dz), "its front to the middle of the market"
    off = [abs((at[n]["x_m"] - x) * across[0] + (at[n]["z_m"] - z) * across[1]) for n in ("market_hall", "town_hall")]
    assert off[0] < hw < off[1], "one on the market, one at its head"
    # the great fire's own places (Map3DTownFires.__on_market) and the room it asks for
    corners = [(a * hd, c * hw) for a, c in ((1, 1), (1, -1), (-1, -1), (-1, 1))]
    room = [min(math.dist((x + ahead[0] * s * a + across[0] * s * c, z + ahead[1] * s * a + across[1] * s * c), (r["x_m"], r["z_m"]))
                - 0.5 * TYPES[r["type"]]["footprint_m"] for r in p.rows) for a, c in corners for s in (0.0, 0.5)]
    assert max(room) > 10.0


def test_some_villages_have_one_dovecote_and_no_other_place_has():
    got = [len([r for r in plan(burg("v%d" % i, "village", 900), roads=CROSSROADS)[0].rows if r["type"] == "dovecote"]) for i in range(60)]
    assert max(got) == 1 and 4 <= sum(got) <= 24
    assert not [r for r in plan(burg(), roads=CROSSROADS)[0].rows if r["type"] == "dovecote"]


@pytest.mark.parametrize("group,people", [("village", 900), ("town", 9000), ("city", 20000), ("capital", 30000)])
def test_nothing_stands_on_ground_taken_as_a_way(group, people):
    """A strip taken as rectangles of ROAD (a paved walk) stays free of the market, the halls, the
    church and every house, and is no road of the town's own."""
    for i in range(4):
        ground = taken_ground.TakenGround()
        ground.add_line(ROAD, CROSSROADS[0], 9.0)
        strip = [(x, 45.0 + 0.2 * x, (7.0, 6.0), math.degrees(math.atan2(1.0, 0.2)) - 90.0) for x in range(-400, 401, 10)]
        for x, z, half, yaw in strip:
            ground.add_rect(ROAD, float(x), z, half, yaw)
        b = burg("walk%d" % i, group, people)
        p = bake_streets.place(b, RULES, TYPES, np.ones((N, N), np.float32), np.full((N, N), 50.0, np.float32), K, N, N, ground)
        assert len(role(p, "house")) > 0.5 * p.target
        assert all(s.rank for s in p.streets if s.points[0][1] > 40.0 and abs(s.points[-1][0] - s.points[0][0]) > 300.0)
        taken = [(r["x_m"], r["z_m"], taken_ground.drawn_half(r, TYPES), r["yaw_deg"], r["type"]) for r in role(p, "house", "barn", "landmark")]
        if p.market:
            x, z, hd, hw, face = p.market
            taken.append((x, z, (hd, hw), face, "market"))
        for x, z, half, yaw, name in taken:
            for sx, sz, shalf, syaw in strip:
                assert not taken_ground.rects_too_close(x, z, half, yaw, float(sx), sz, shalf, syaw, 0.0), (b["burg_code"], name, x, z)
