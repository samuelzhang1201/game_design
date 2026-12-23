"""The stone quays of a toy town beside a toy sea.

  python3 -m pytest tools/map3d/test_bake_quays.py
"""
import csv
import os

import numpy as np

import bake_quays

with open(os.path.join(bake_quays.ROOT, "data", "screens", "map3d", "map3d_bake.csv")) as f:
    RULES = {r["key"]: float(r["value"]) for r in csv.DictReader(f) if r["key"].startswith("quay_")}
WALL_M = 20.0


def row(kind, x, z, yaw=0.0):
    return {"burg_code": "toy", "type": kind, "x_m": float(x), "z_m": float(z), "yaw_deg": yaw, "stretch": 1.0}


def water(rivers=(), sea=True, ground=5.0):
    """Land north of z = 0; the sea south of it, if there is one."""
    height = np.full((60, 60), ground, np.float32)
    if sea:
        height[30:] = -5.0
    return bake_quays.Water((-250, -250, 250, 250), height, (-300.0, -300.0), 10.0, 0.0, list(rivers), RULES["quay_ease_m"])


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
