"""The castles and the bell towers, on the toy ground of test_bake_streets.

  python3 -m pytest tools/map3d/test_bake_castles.py
"""
import math

import numpy as np
import pytest

import bake_castles
import bake_houses
import bake_streets
import taken_ground
from test_bake_streets import CROSSROADS, N, RULES, TYPES, burg, plan

PLACES = [("village", 900, "keep_round"), ("fort", 900, "keep_round"), ("town", 9000, "keep_round"),
          ("city", 20000, "keep_square"), ("capital", 30000, "keep_square")]


def hill():
    yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)
    return 50.0 + 12.0 * np.exp(-((xx - 116) ** 2 + (yy - 104) ** 2) / 300.0)


def kinds(p, *names):
    return [r for r in p.rows + p.wall if r["type"] in names]


def rect(r):
    return r["x_m"], r["z_m"], taken_ground.drawn_half(r, TYPES), r["yaw_deg"]


@pytest.mark.parametrize("walls", ["walls|citadel", "citadel"])
@pytest.mark.parametrize("group,people,keep", PLACES)
def test_a_citadel_has_one_keep_and_a_garrisoned_one_its_barracks(group, people, keep, walls):
    p, _ = plan(burg(group=group, people=people, features=walls), height=hill(), roads=CROSSROADS)
    assert [r["type"] for r in kinds(p, "keep_square", "keep_round")] == [keep]
    assert len(kinds(p, "barracks")) == (group != "village")
    if group != "village":
        (kx, kz, kh, ky), (bx, bz, bh, _yaw) = rect(kinds(p, keep)[0]), rect(kinds(p, "barracks")[0])
        assert abs(math.dist((kx, kz), (bx, bz)) - kh[1] - RULES["castle_court_m"] - bh[0]) < 1.0, "a court between them"
    assert [r["rank"] for r in p.rows + p.wall] == list(range(len(p.rows) + len(p.wall)))


@pytest.mark.parametrize("group,people,keep", PLACES)
def test_no_castle_without_a_citadel_and_none_beside_a_cliff_harbour(group, people, keep):
    for b in (burg(group=group, people=people), dict(burg(group=group, people=people, features="citadel"), cliff_castle=True)):
        assert not kinds(plan(b, roads=CROSSROADS)[0], "keep_square", "keep_round", "barracks")


@pytest.mark.parametrize("group,people,keep", PLACES)
def test_the_castle_of_an_open_place_has_the_only_wall_and_nothing_else_in_it(group, people, keep):
    p, _ = plan(burg(group=group, people=people, features="citadel"), height=hill(), roads=CROSSROADS)
    own = kinds(p, keep, "barracks", "stable")
    ring = [(r["x_m"], r["z_m"]) for r in p.wall if r["type"] != "wall_tower"]
    assert len(ring) >= 5 and len(kinds(p, "wall_gate")) >= 1
    mid = np.mean(ring, axis=0)
    ring.sort(key=lambda q: math.atan2(q[1] - mid[1], q[0] - mid[0]))

    def inside(x, z):
        odd = False
        for (ax, az), (bx, bz) in zip(ring, ring[1:] + ring[:1]):
            if (az > z) != (bz > z) and x < ax + (z - az) * (bx - ax) / (bz - az):
                odd = not odd
        return odd
    assert all(inside(r["x_m"], r["z_m"]) for r in own if r["type"] != "stable")
    assert not [r["type"] for r in p.rows if inside(r["x_m"], r["z_m"]) and r not in own]
    for r in p.rows:
        for q in p.wall:
            assert not taken_ground.rects_too_close(*rect(r), *rect(q), -0.5), (r["type"], q["type"])


def test_a_walled_town_takes_its_castle_in():
    p, _ = plan(burg(people=9000, features="walls|citadel"), height=hill(), roads=CROSSROADS)
    keep, mid = kinds(p, "keep_round")[0], p.middle()
    far = math.dist((keep["x_m"], keep["z_m"]), mid)
    way = math.atan2(keep["z_m"] - mid[1], keep["x_m"] - mid[0])
    beside = [math.dist((q["x_m"], q["z_m"]), mid) for q in p.wall
              if abs((math.atan2(q["z_m"] - mid[1], q["x_m"] - mid[0]) - way + math.pi) % (2 * math.pi) - math.pi) < 0.25]
    assert beside and min(beside) > far


@pytest.mark.parametrize("group,people,keep", PLACES)
def test_a_way_leads_from_the_castle_to_the_main_street_through_no_building(group, people, keep):
    p, _ = plan(burg(group=group, people=people, features="citadel"), height=hill(), roads=CROSSROADS)
    x, z = kinds(p, keep)[0]["x_m"], kinds(p, keep)[0]["z_m"]
    main = [q for s in p.streets if s.rank == 0 for q in s.points]
    ways = [s for s in p.streets if s.rank == 1 and math.dist(s.points[0], (x, z)) < 130.0 and min(math.dist(s.points[-1], q) for q in main) < 0.1]
    assert ways
    assert any(not any(taken_ground.rects_too_close(px, pz, (1.0, 1.0), 0.0, *rect(r), 0.0) for px, pz in s.points for r in p.rows)
               for s in ways)


def test_a_capitals_castle_stands_across_the_town_from_its_palace():
    p, _ = plan(burg(group="capital", people=30000, features="walls|citadel"), height=hill(), roads=CROSSROADS)
    mx, mz = p.market[:2]
    a, b = (math.atan2(q["z_m"] - mz, q["x_m"] - mx) for q in (p.castle, kinds(p, "keep_square")[0]))
    assert abs((a - b + math.pi) % (2 * math.pi) - math.pi) > math.radians(75.0)


def test_a_city_has_its_bell_tower_by_the_market_and_a_town_none():
    for group, people in (("city", 20000), ("capital", 30000)):
        p, _ = plan(burg(group=group, people=people), roads=CROSSROADS)
        tower = kinds(p, "belfry")
        assert len(tower) == 1
        x, z, hd, hw, _face = p.market
        assert math.dist((tower[0]["x_m"], tower[0]["z_m"]), (x, z)) < math.hypot(hd, hw) + 40.0
    assert not kinds(plan(burg(), roads=CROSSROADS)[0], "belfry")


def test_the_minster_stands_in_two_places_in_place_of_the_church():
    table = [{"burg_code": c, "kingdom_code": k, "group": g, "population": n} for c, k, g, n in (
        ("seat", "home", "capital", "5"), ("other", "far", "capital", "90"), ("great", "far", "city", "60"), ("less", "home", "city", "50"))]
    assert bake_streets.minsters(table, "home") == {"seat", "great"}
    for group, people in (("city", 30000), ("capital", 30000)):
        p, _ = plan(dict(burg(group=group, people=people), minster=True), roads=CROSSROADS)
        assert len(kinds(p, "minster")) == 1 and not [r for r in p.rows if r["type"].startswith("church")]
    assert not kinds(plan(burg(group="city", people=30000), roads=CROSSROADS)[0], "minster")


def test_no_place_picks_a_minster_by_itself():
    assert {bake_houses._pick_landmark(TYPES, "city", "c%d" % i) for i in range(50)} == {"church_tower"}


@pytest.mark.parametrize("group,people", [("city", 30000), ("capital", 30000), ("city", 60000)])
@pytest.mark.parametrize("code", ["a", "b", "c", "d"])
def test_nothing_but_the_market_stands_before_a_minsters_front(group, people, code):
    b = dict(burg(group=group, people=people), minster=True)
    b["burg_code"] = code
    p, _ = plan(b, roads=CROSSROADS)
    m, (_x, _z, deep, _w, face) = kinds(p, "minster")[0], p.market
    half = taken_ground.drawn_half(m, TYPES)
    ahead = half[0] + 4.0 + deep
    x, z = m["x_m"] + ahead * math.sin(math.radians(face)), m["z_m"] + ahead * math.cos(math.radians(face))
    before = [r["type"] for r in p.rows if r is not m and taken_ground.rects_too_close(x, z, (deep, half[1]), face, *rect(r), -0.1)]
    assert set(before) <= {"market_hall"}, before
    far = math.dist((x, z), (m["x_m"], m["z_m"]))
    for r in kinds(p, "belfry", "town_hall"):
        dx, dz = r["x_m"] - m["x_m"], r["z_m"] - m["z_m"]
        across = dx * math.cos(math.radians(face)) - dz * math.sin(math.radians(face))
        assert abs(across) > half[1] or math.hypot(dx, dz) < far - deep, r["type"]


def test_a_castles_court_holds_all_its_buildings():
    p, _ground = plan(burg(group="town", people=9000, features="citadel"), roads=CROSSROADS)
    x, z, half, yaw = bake_castles.court(p.rows, TYPES)
    own = kinds(p, "keep_round", "barracks", "stable")
    (ax, az), (bx, bz) = bake_castles.axes(yaw)
    assert own
    for q in own:
        ox, oz = q["x_m"] - x, q["z_m"] - z
        assert abs(ox * ax + oz * az) < half[0] and abs(ox * bx + oz * bz) < half[1]
    assert bake_castles.court([q for q in p.rows if q not in own], TYPES) is None
