"""The stone quays of a toy town beside a toy sea.

  python3 -m pytest tools/map3d/test_bake_quays.py
"""
import numpy as np

import bake_quays
import bake_world
import taken_ground

RULES = dict(bake_world.load_rules(), sea_y_m=0.0)
WALL_M = 20.0


def row(kind, x, z, yaw=0.0):
    return {"burg_code": "toy", "type": kind, "x_m": float(x), "z_m": float(z), "yaw_deg": yaw, "stretch": 1.0}


def water(rivers=(), sea=True, ground=5.0):
    """Land north of z = 0; the sea south of it, if there is one."""
    height = np.full((60, 60), ground, np.float32)
    if sea:
        height[30:] = -5.0
    return bake_quays.Water((-250, -250, 250, 250), height, (-300.0, -300.0), 10.0, 0.0, list(rivers), RULES)


HOUSES = [row("house", x, -40) for x in range(-100, 101, 20)]


def test_a_quay_runs_before_the_houses_with_the_water_on_its_right():
    stages = bake_quays.quays(HOUSES, water(), RULES, WALL_M)
    assert len(stages) == 1
    top, line = stages[0]
    assert top == RULES["quay_high_m"]
    assert line[0][0] < line[-1][0]      # eastward: the south is on the right
    assert np.ptp(line[:, 0]) > 200 and np.abs(line[:, 1]).max() < 15
    assert np.ptp(line[:, 0]) < 200 + 2 * RULES["quay_reach_m"] + 12


def test_no_quay_without_houses_near():
    far = [row("house", x, -40 - RULES["quay_reach_m"]) for x in range(-100, 101, 20)]
    assert bake_quays.quays(far, water(), RULES, WALL_M) == []


def test_no_quay_where_the_town_wall_stands_between():
    wall = [row("wall", x, -20) for x in range(-240, 241, 20)]
    assert bake_quays.quays(HOUSES + wall, water(), RULES, WALL_M) == []


def river(fall):
    return {"points": [[-300, 0, fall, 40], [300, 0, 0.0, 40]]}


def test_a_falling_river_steps_the_quay():
    stages = bake_quays.quays(HOUSES, water([river(9.0)], sea=False, ground=9.0), RULES, WALL_M)
    tops = {round(top, 2) for top, _ in stages}
    assert len(tops) > 1
    for top, line in stages:
        assert top >= line[:, 2].max() + RULES["quay_high_m"] - RULES["quay_course_m"]
        assert np.ptp(line[:, 2]) <= RULES["quay_fall_m"]


def test_no_quay_where_the_water_stands_over_the_bank():
    high = {"points": [[-300, 0, 20.0, 40], [300, 0, 20.0, 40]]}
    assert bake_quays.quays(HOUSES, water([high], sea=False), RULES, WALL_M) == []


def at(height, x, z):
    """The drawn ground at (x, z) of a 60 x 60 grid of 10 m from (-300, -300)."""
    gx, gz = (x + 300.0) / 10.0, (z + 300.0) / 10.0
    i, j = int(gx), int(gz)
    fx, fz = gx - i, gz - j
    return (height[j, i] * (1 - fx) + height[j, i + 1] * fx) * (1 - fz) + (height[j + 1, i] * (1 - fx) + height[j + 1, i + 1] * fx) * fz


def raised():
    height = np.full((60, 60), 1.0, np.float32)
    height[30:] = -5.0
    line = np.array([(-120.0, -3.0, 0.0), (120.0, -3.0, 0.0)])
    bake_quays.raise_ground(height, (-300.0, -300.0), 10.0, [(4.0, line)], water(), RULES)
    return height, line


def test_the_ground_comes_up_to_the_walk_and_stays_under_the_water_before_it():
    height, _line = raised()
    for x in range(-90, 91, 15):
        assert abs(at(height, x, -3.0 - bake_quays.WALK_M - 3.0) - 4.0) < 0.6, x
        assert at(height, x, -10.0) < 4.0
        assert at(height, x, -1.0) < 0.0
    assert abs(at(height, 0.0, -120.0) - 1.0) < 0.05   # inland it is as it was
    assert abs(at(height, 260.0, -40.0) - 1.0) < 0.05


def drawn(height, x, z, vertex_m, corner):
    """The highest the two ways of cutting a square into triangles draw the ground at (x, z)."""
    gx, gz = (x - corner[0]) / vertex_m, (z - corner[1]) / vertex_m
    i, j = int(gx), int(gz)
    u, v = gx - i, gz - j
    a, b, c, d = (float(height[j + n, i + m]) for n, m in ((0, 0), (0, 1), (1, 0), (1, 1)))
    one = a + (b - a) * u + (c - a) * v if u + v <= 1.0 else d + (c - d) * (1.0 - u) + (b - d) * (1.0 - v)
    other = a + (b - a) * u + (d - b) * v if u >= v else a + (d - c) * u + (c - a) * v
    return max(one, other)


def test_no_triangle_of_the_ground_comes_through_a_walk_on_the_maps_own_vertices():
    """Vertices 20 m apart, wider than a walk is deep, a hill of 30 m behind and a quay that runs askew."""
    corner = (-300.0, -300.0)
    gx, gz = np.meshgrid(np.arange(31) * 20.0 - 300.0, np.arange(31) * 20.0 - 300.0)
    line = np.array([(-160.0, 60.0, 0.0), (0.0, -20.0, 0.0), (150.0, -50.0, 0.0)])
    behind = bake_quays.beside(np.stack([gx.ravel(), gz.ravel()], 1), [(4.0, line)])[0].reshape(gx.shape)
    height = np.where(behind > 0.0, np.minimum(behind, 30.0), -5.0).astype(np.float32)
    wide = bake_quays.Water((-250, -250, 250, 250), height, corner, 20.0, 0.0, [], RULES)
    bake_quays.raise_ground(height, corner, 20.0, [(4.0, line)], wide, RULES)
    for spots, deep, water_y in (bake_quays.strip(line, 0.5, bake_quays.WALK_M - 0.5, 1.0), bake_quays.strip(line, -2.5, -1.0, 1.0)):
        for (x, z), d, y in zip(spots, deep, water_y):
            assert drawn(height, x, z, 20.0, corner) < (4.0 - 0.08 if d > 0.0 else y), (x, z, d)


def test_a_bank_is_dug_no_deeper_under_a_high_river_than_under_the_sea():
    corner, line = (-300.0, -300.0), np.array([(-160.0, 0.0, 40.0), (160.0, 0.0, 40.0)])
    height = np.full((31, 31), 60.0, np.float32)
    high = bake_quays.Water((-250, -250, 250, 250), height, corner, 20.0, 0.0, [], RULES)
    bake_quays.raise_ground(height, corner, 20.0, [(44.0, line)], high, RULES)
    assert height.min() >= 40.0 - bake_quays.DIG_M


def test_the_walk_is_kept_free():
    _height, line = raised()
    ground = taken_ground.TakenGround()
    bake_quays.keep_walk(ground, [(4.0, line)])
    assert not ground.clear(0.0, -10.0, (1.0, 1.0), 0.0, {taken_ground.ROAD: 0.0})
    assert ground.clear(0.0, -20.0, (1.0, 1.0), 0.0, {taken_ground.ROAD: 0.0})
    assert ground.clear(0.0, 5.0, (1.0, 1.0), 0.0, {taken_ground.ROAD: 0.0})


def test_gaps_are_left_for_the_pier_and_the_steps():
    _height, line = raised()
    assert bake_quays.face_at([(4.0, line)], 10.0, -8.0, 30.0) == (10.0, -3.0, 0.0, 1.0)
    row = bake_quays.table("toy", [(4.0, line)], [(100.0, -3.0, 14.0)], 0.0, 0.0, RULES)[0]
    assert row["gaps"] == "steps 120.0 12.0|pier 220.0 14.0"


def test_a_house_on_the_walk_goes():
    _height, line = raised()
    types = bake_world.house_types()
    rows = [dict(row("dwelling_a", x, z), scale=1.0) for x, z in ((0, -8), (0, -60))] + [dict(row("wall", 40, -8), scale=1.0)]
    assert bake_quays.off_walk(rows, [(4.0, line)], 0.0, 0.0, types) == rows[1:]


def test_a_narrow_rivers_two_quays_each_have_the_water_on_the_right():
    narrow = {"points": [[-300, 0, 0.0, 24], [300, 0, 0.0, 24]]}
    houses = HOUSES + [row("house", x, 40) for x in range(-100, 101, 20)]
    stages = bake_quays.quays(houses, water([narrow], sea=False, ground=0.5), RULES, WALL_M)
    assert len(stages) == 2
    for _top, line in stages:
        way = 1.0 if line[-1][0] > line[0][0] else -1.0
        assert way == (1.0 if line[:, 1].mean() < 0.0 else -1.0)
