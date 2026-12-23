"""Unit tests for the taken ground (taken_ground.py).

  python3 -m pytest tools/map3d/test_taken_ground.py
"""
import math

import numpy as np

import taken_ground
from taken_ground import BUILDING, RIVER, ROAD, TakenGround


def _outline(x, z, half, yaw, n=60):
    (fx, fz), (rx, rz) = taken_ground.axes(yaw)
    t = np.linspace(-1.0, 1.0, n)
    a = np.concatenate([t, t, -np.ones(n), np.ones(n)]) * half[0]
    b = np.concatenate([-np.ones(n), np.ones(n), t, t]) * half[1]
    return np.stack([x + fx * a + rx * b, z + fz * a + rz * b], axis=1)


def test_a_building_and_a_road_are_as_far_apart_as_their_edges():
    rng = np.random.default_rng(4)
    for _ in range(200):
        x, z, yaw = rng.uniform(-60, 60), rng.uniform(-60, 60), rng.uniform(0, 360)
        half = (rng.uniform(3, 20), rng.uniform(3, 20))
        a, b = rng.uniform(-90, 90, 2), rng.uniform(-90, 90, 2)
        got = taken_ground.rect_segment_m(x, z, half, yaw, a, b)
        t = np.linspace(0, 1, 400)[:, None]
        line = a + (b - a) * t
        edge = _outline(x, z, half, yaw)
        brute = np.hypot(edge[:, None, 0] - line[None, :, 0], edge[:, None, 1] - line[None, :, 1]).min()
        if got == 0.0:
            continue   # they meet, or the line runs wholly inside
        assert abs(got - brute) < 0.6, (got, brute)


def test_clear_keeps_the_gap_of_each_kind():
    g = TakenGround()
    g.add_line(ROAD, [(-500.0, 0.0), (500.0, 0.0)], 9.0)
    g.add_rect(BUILDING, 0.0, 40.0, (5.0, 5.0), 0.0)
    assert g.clear(100.0, 19.5, (8.0, 6.0), 0.0, {ROAD: 2.0})       # its wall 2.5 m off the road's edge
    assert not g.clear(100.0, 18.5, (8.0, 6.0), 0.0, {ROAD: 2.0})   # 1.5 m
    assert g.clear(100.0, 18.5, (8.0, 6.0), 0.0, {RIVER: 2.0})      # nothing of that kind
    assert not g.clear(10.5, 40.0, (5.0, 5.0), 0.0, {BUILDING: 1.0})
    assert g.clear(11.5, 40.0, (5.0, 5.0), 0.0, {BUILDING: 1.0})


def test_a_river_a_vertex_grid_would_miss_is_seen():
    g = TakenGround()
    g.add_line(RIVER, [(-300.0, 7.0), (300.0, 13.0)], [3.0, 3.0])   # 6 m wide, between two 20 m vertices
    assert not g.clear(0.0, 0.0, (8.0, 8.0), 30.0, {RIVER: 0.0})


def test_the_same_map_is_read_from_a_settlements_own_point():
    g = TakenGround()
    here = g.at(1000.0, -2000.0)
    here.add_rect(BUILDING, 5.0, 5.0, (4.0, 4.0), 0.0)
    assert not g.clear(1005.0, -1995.0, (1.0, 1.0), 0.0, {BUILDING: 0.0})
    assert g.at(1005.0, -1995.0).distances(BUILDING, [(10.0, 0.0)], 50.0)[0] == 6.0


def test_distances_and_clear_agree():
    rng = np.random.default_rng(7)
    g = TakenGround()
    g.add_line(ROAD, np.cumsum(rng.uniform(-40, 60, (30, 2)), axis=0), 9.0)
    for _ in range(40):
        g.add_rect(ROAD, *rng.uniform(-200, 600, 2), tuple(rng.uniform(4, 40, 2)), rng.uniform(0, 360))
    p = rng.uniform(-300, 700, (400, 2))
    d = g.distances(ROAD, p, 30.0)
    for (x, z), m in zip(p, d):
        # a point as a rectangle of no size; the separating axes read a corner's gap a little short
        if m < 30.0 and m > 0.0:
            assert g.clear(x, z, (0.0, 0.0), 0.0, {ROAD: m * 0.70})
        if m == 0.0:
            assert not g.clear(x, z, (0.0, 0.0), 0.0, {ROAD: 0.01})


def test_crossings_are_where_the_line_crosses_the_middle():
    g = TakenGround()
    g.add_line(ROAD, [(30.0, -100.0), (30.0, 100.0)], 9.0)
    g.add_line(RIVER, [(60.0, -100.0), (60.0, 100.0)], 9.0)
    assert np.allclose(g.crossings(ROAD, (0.0, 0.0), (100.0, 0.0)), [0.3])
    assert g.crossings(ROAD, (40.0, 0.0), (100.0, 0.0)) == []


def test_a_course_near_a_town_comes_as_runs_with_its_bearing():
    g = TakenGround()
    g.add_line(ROAD, [(-1000.0, 10.0), (1000.0, 10.0)], 4.5)
    (run, wide), = g.courses_near(ROAD, 0.0, 0.0, 100.0, 20.0)
    assert wide == 4.5
    assert all(math.hypot(x, z) <= 100.0 and abs(b - 90.0) < 1e-6 for x, z, b in run)
    assert run[-1][0] - run[0][0] > 150.0


def test_smooth_open_is_the_runtimes_b_spline():
    # MapGeometry.smooth_open: clamped uniform cubic B-spline, ends kept
    out = taken_ground.smooth_open([(0.0, 0.0), (3.0, 0.0), (3.0, 3.0)], 1)
    assert np.allclose(out[0], (0.0, 0.0)) and np.allclose(out[-1], (3.0, 3.0))
    assert len(taken_ground.smooth_open([(0.0, 0.0), (1.0, 1.0)], 4)) == 2   # too short: as is


def test_only_what_is_drawn_on_the_land_is_a_way(tmp_path):
    path = tmp_path / "routes.csv"
    path.write_text("route_code,group,points\nr,roads,0 0|10 0\nt,trails,0 0|0 10\ns,searoutes,0 0|10 10\n")
    got = taken_ground.drawn_routes(str(path), (100.0, 200.0), 50.0, {
        "map_route_smoothing_steps": 3, "map3d_road_width_m": 18.0, "map3d_trail_width_m": 9.0})
    assert [(g, h) for g, _p, h in got] == [("roads", 9.0), ("trails", 4.5)]
    assert np.allclose(got[0][1][-1], (600.0, 200.0))


def test_many_spots_at_once_are_judged_as_one_by_one():
    rng = np.random.default_rng(8)
    g = TakenGround()
    g.add_line(ROAD, rng.uniform(-150, 150, (6, 2)), 6.0)
    g.add_line(RIVER, rng.uniform(-150, 150, (4, 2)), [4.0, 5.0, 7.0, 9.0])
    for x, z in rng.uniform(-150, 150, (12, 2)):
        g.add_rect(BUILDING, x, z, tuple(rng.uniform(3, 15, 2)), rng.uniform(0, 360))
    gaps = {ROAD: 5.0, RIVER: 8.0, BUILDING: 6.0}
    here, spots = g.at(20.0, -10.0), rng.uniform(-150, 150, (3000, 2))
    one = [here.clear(x, z, (0.0, 0.0), 0.0, gaps) for x, z in spots]
    assert here.open_points(spots, gaps).tolist() == one
    assert 200 < sum(one) < 2800
