"""The 3D map's land: the low ground, the valleys, the running water.

  python3 -m pytest tools/map3d/test_landform.py
"""
import numpy as np

import landform

RULES = {"river_depth_m": 3.0, "valley_floor_slope": 0.02, "valley_rise_m": 100.0, "valley_blend_m": 40.0, "valley_wobble": 0.3,
         "river_wet_m": 120.0, "valley_reach_m": 3600.0, "valley_spread_low_m": 1100.0, "valley_spread_high_m": 420.0,
         "valley_high_m": 900.0, "river_head_m": 2500.0, "river_head_share": 0.25,
         "sea_y_m": 5.0, "bank_over_sea_m": 1.5,
         "erosion_strength": 1.0, "erosion_cell_m": 40.0, "erosion_iters": 6, "erosion_k": 2.5, "erosion_m_exp": 0.5,
         "erosion_talus": 0.9, "erosion_max_cut_m": 100.0, "erosion_from_m": 200.0, "erosion_full_m": 600.0,
         "erosion_seed": 7, "erosion_creep": 0.12}


def _plateau(level, size=460):
    """A plateau with a river along its middle, west to east: (heights, wet)."""
    h, wet = np.full((size, size), level, np.float32), np.zeros((size, size), np.float32)
    pts = np.stack([np.arange(20.0, size - 20.0), np.full(size - 40, size / 2.0)], axis=1)
    landform.valley(h, wet, pts, np.full(len(pts), 20.0), np.full(len(pts), 3.0), RULES)
    return h, wet


def test_the_low_ground_lies_flatter_and_the_peaks_stay():
    m = np.array([-50.0, 0.0, 100.0, 1000.0, 1900.0, 2500.0])
    out = landform.ease_low_ground(m, {"relief_low_share": 0.4, "relief_low_to_m": 1900.0})
    assert list(out[[0, 1, 4, 5]]) == [-50.0, 0.0, 1900.0, 2500.0]
    assert 40.0 <= out[2] < 45.0
    assert np.all(np.diff(out) > 0.0), "nothing higher ends lower"


def test_a_valley_has_no_wall_anywhere():
    """300 m of plateau over the river, higher than the old bank could climb in its
    reach: the valley's sides meet the plateau without a step."""
    h, _wet = _plateau(320.0)
    across = h[:, 300]
    assert across[230] == 20.0 and across[0] == 320.0
    climb = np.abs(np.diff(across)) / landform.VERTEX_M
    assert climb.max() < 0.5, "the steepest side %.2f" % climb.max()
    assert np.abs(np.diff(across, 2)).max() / landform.VERTEX_M < 0.2, "no edge"


def test_the_bank_holds_the_water_in():
    """One vertex out of the water the ground stands at least the river's depth over the bed."""
    h, wet = _plateau(60.0)
    assert h[233, 300] >= 20.0 + RULES["river_depth_m"] * 0.9
    assert wet[230, 300] == 1.0 and wet[260, 300] == 0.0


def test_a_valley_is_wide_below_and_narrow_above_and_starts_in_a_notch():
    low, high = landform.valley_spreads(np.full(300, 10.0), RULES), landform.valley_spreads(np.full(300, 900.0), RULES)
    assert low[-1] > 1050.0 and abs(high[-1] - 420.0) < 1e-6
    assert low[0] < 0.3 * low[-1]


def test_no_river_hangs_over_its_own_valley_or_a_deeper_one_beside_it():
    h = np.full((300, 300), 400.0, np.float32)
    steep = (np.stack([np.arange(20.0, 280.0), np.full(260, 150.0)], 1), np.linspace(390.0, 20.0, 260), np.full(260, 2.0))
    beside = (np.stack([np.arange(20.0, 280.0), np.full(260, 180.0)], 1), np.linspace(395.0, 380.0, 260), np.full(260, 1.0))
    for _ in range(3):
        landform.graded([steep, beside], RULES, h)
        for pts, bed, widths in (steep, beside):
            landform.valley(h, np.zeros_like(h), pts, bed, widths, RULES)
    assert beside[1][-1] < 200.0
    for pts, bed, _w in (steep, beside):
        at = pts.astype(int)
        assert (bed - h[at[:, 1], at[:, 0]]).max() < 3.0   # 1.4 m is one step of the steep one
        assert (np.diff(bed) <= 0.0).all()


def test_ground_below_the_river_is_left_alone():
    h = np.full((60, 60), 5.0, np.float32)
    landform.valley(h, np.zeros_like(h), np.array([[30.0, 30.0], [31.0, 30.0]]), np.array([20.0, 20.0]), np.array([2.0, 2.0]), RULES)
    assert np.allclose(h, 5.0)


def test_water_runs_downhill_and_the_same_way_every_time():
    rng = np.random.default_rng(3)
    h = landform.fill_pits(rng.random((40, 50)) * 30.0, np.pad(np.zeros((38, 48), bool), 1, constant_values=True))
    a = landform.receivers(h, 40.0, 5)
    assert np.array_equal(a, landform.receivers(h, 40.0, 5))
    assert not np.array_equal(a, landform.receivers(h, 40.0, 6)), "each round draws its own ways"
    moved = a != np.arange(h.size)
    assert np.all(h.ravel()[a[moved]] < h.ravel()[moved])


def test_drainage_area_counts_every_cell_once():
    h = np.array([[3.0, 2.0, 1.0, 0.0]])
    area, order = landform.drainage_area(h, np.array([1, 2, 3, 3]))
    assert list(area) == [1, 2, 3, 4] and list(order) == [3, 2, 1, 0]


def test_stream_power_one_implicit_step():
    """Hand-worked: dx 100, k 10, m 0.5, heights [300, 200, 100, 0], the outlet held,
    drained area [1, 2, 3, 4]: F = k sqrt(A) / dx, worked from the outlet."""
    h = np.array([[300.0, 200.0, 100.0, 0.0]])
    z = landform.stream_power(h, np.array([1, 2, 3, 3]), np.array([3, 2, 1, 0]), np.array([1.0, 2.0, 3.0, 4.0]), 10.0, 100.0, 0.5)
    assert np.allclose(z[0], [289.616, 185.781, 85.237, 0.0], atol=1e-3)


def test_a_slide_moves_earth_and_loses_none():
    z = np.zeros((7, 7))
    z[3, 3] = 200.0
    out = landform.slide(z, 100.0, 0.5)
    assert abs(out.sum() - z.sum()) < 1e-9 and out[3, 3] == 200.0 - 0.5 * 150.0
    assert out[3, 2] == out[2, 3] == out[3, 4] > 0.0


def test_erosion_leaves_low_ground_the_sea_and_a_river_alone():
    yy, xx = np.mgrid[0:200, 0:200].astype(np.float32)
    h = 1000.0 - 4.5 * xx + 20.0 * np.sin(yy / 9.0)
    land = np.ones_like(h, bool)
    land[:, 195:] = False
    wet = np.zeros_like(h)
    wet[90:96] = 1.0
    out = landform.erode(h.copy(), land, wet, RULES)
    assert np.array_equal(out[~land], h[~land]) and np.array_equal(out[90:96], h[90:96])
    low = h < RULES["erosion_from_m"]
    assert np.array_equal(out[low], h[low])
    assert np.abs(out - h).max() > 5.0, "the hills are carved"
    assert np.array_equal(out, landform.erode(h.copy(), land, wet, RULES))


def test_dry_land_stands_over_the_water_and_leaves_the_bed():
    rules = {"sea_y_m": 5.0, "bank_over_sea_m": 1.5, "river_bank_over_m": 1.0, "river_bank_rise": 0.07}
    for half in (12.0, 90.0):
        height = np.full((40, 40), 2.0, np.float32)
        height[:, 30:] = -8.0
        inland = np.zeros(height.shape, bool)
        inland[:, :28] = True
        line = np.stack([np.arange(0.0, 28.0), np.full(28, 20.0), np.linspace(9.0, 5.2, 28), np.full(28, half)], 1)
        landform.dry_land(height, inland, inland, line, rules)
        edge = half / 20.0
        for y in range(40):
            off = (abs(y - 20) - edge) * 20.0
            if off <= -20.0:
                assert (height[y, 2:26] == 2.0).all()    # the bed
            elif off < 0.0:
                assert (height[y, 2:26] < line[2:26, 2]).all()   # under the water to its edge
            elif off > 15.0:
                assert (height[y, 2:26] > 5.99).all() and (off > 40.0 or (height[y, 2:26] > line[2:26, 2] + 0.9).all())
        assert (height[:, 28:30] == 2.0).all() and (height[:, 30:] == -8.0).all()


def test_a_rivers_banks_run_on_through_the_shores_fringe():
    """The bed of a mouth and the land beside it stand metres apart in one square, which draws the edge in steps."""
    rules = {"sea_y_m": 5.0, "bank_over_sea_m": 1.5, "river_bank_over_m": 1.0, "river_bank_rise": 0.07}
    height = np.full((40, 40), 2.0, np.float32)
    land, inland = np.zeros(height.shape, bool), np.zeros(height.shape, bool)
    land[:, :28], inland[:, :22] = True, True
    line = np.stack([np.arange(0.0, 28.0), np.full(28, 20.0), np.full(28, 5.3), np.full(28, 50.0)], 1)
    landform.dry_land(height, land, inland, line, rules)
    assert (height[18, 23:27] > 3.5).all() and (height[18, 23:27] < 5.3).all()   # 10 m inside the edge: under the water, off the bed
    assert (height[17, 23:27] > 5.3).all()
    assert (height[10, 23:27] == 2.0).all() and (height[:, 28:] == 2.0).all()   # the strand and the sea are not its own

