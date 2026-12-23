"""Plain-assert tests of bake_world.py's pure functions (no pytest here):
    python3 tools/map3d/test_bake_world.py
"""
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(__file__))
import bake_streets  # noqa: E402
import bake_world as bw  # noqa: E402


def test_load_rules_reads_the_table():
    rules = bw.load_rules(os.path.join(bw.ROOT, "data", "screens", "map3d", "map3d_bake.csv"))
    assert rules["sea_y_m"] == 5.0 and rules["coast_supersample"] == 4.0
    assert rules["river_over_sea_m"] == 0.3
    assert rules["far_color_sand"].startswith("#")   # a colour stays text


def test_coverage_of_a_square():
    # A 4x4 pack-px square, k = 1: vertex (1,1) is inside, (6,6) outside,
    # (4,2) on the edge.
    sq = [[(0.0, 0.0), (4.0, 0.0), (4.0, 4.0), (0.0, 4.0)]]
    cov = bw.coverage(sq, [], 8, 8, 1.0, ss=4)
    assert cov[1, 1] > 0.99 and cov[6, 6] < 0.01
    assert 0.3 < cov[2, 4] < 0.7, cov[2, 4]


def test_a_lake_cuts_the_land():
    land = [[(0.0, 0.0), (8.0, 0.0), (8.0, 8.0), (0.0, 8.0)]]
    lake = [[(3.0, 3.0), (5.0, 3.0), (5.0, 5.0), (3.0, 5.0)]]
    cov = bw.coverage(land, lake, 10, 10, 1.0, ss=4)
    assert cov[4, 4] < 0.3 and cov[1, 1] > 0.99


def test_shore_heights_cross_the_water_plane_at_half_coverage():
    # High coast: the fringe crosses the plane at cov 0.5 as gently landward as
    # seaward, then climbs to the land's own height.
    h = np.array([[100.0, 100.0, 100.0, -50.0, -50.0]], dtype=np.float32)
    cov = np.array([[1.0, 0.75, 0.5, 0.25, 0.0]], dtype=np.float32)
    out = bw.shore_heights(h, cov, 5.0, 4.0)
    assert out[0, 0] == 100.0                 # inland keeps its ground
    assert abs(out[0, 1] - 18.625) < 1e-4     # 5 + 0.5 * 0.875 * 4 + 0.125 * (100 - 5)
    assert abs(out[0, 2] - 5.0) < 1e-4        # on the plane
    assert abs(out[0, 3] - 3.0) < 1e-4        # 5 - 0.5 * 4: seaward only to shore_m under
    assert out[0, 4] == -50.0                 # open sea keeps its depth
    # Low coast: land held shore_m over the plane, sea shore_m under it.
    low = bw.shore_heights(np.zeros((1, 4), np.float32),
                           np.array([[1.0, 0.75, 0.25, 0.0]], np.float32), 5.0, 4.0)
    assert np.allclose(low, [[9.0, 7.25, 3.0, 0.0]])  # 9, 5 + 0.4375 * 4 + 0.125 * 4, 5 - 0.5 * 4, 0


def test_sample_bilinear():
    a = np.array([[0.0, 10.0], [20.0, 30.0]], dtype=np.float32)
    got = bw.sample_bilinear(a, np.array([0.5, 1.0]), np.array([0.5, 0.0]))
    assert abs(got[0] - 15.0) < 1e-5 and abs(got[1] - 10.0) < 1e-5


def test_blend_byte():
    w1 = np.array([1.0, 1.0, 1.0, 1.0])
    w2 = np.array([0.0, 1.0, 0.25, 0.5])
    b = bw.blend_byte(w1, w2, np.zeros(4))
    assert b[0] == 0 and b[1] == 128
    assert 0 < b[2] < b[3] < b[1]


def test_sharpen_weights():
    # One vertex: cliff 0.5, scree 0.3, soil 0.2 (already normalised), powers 2.
    tw = np.zeros((1, 1, bw.NT), dtype=np.float32)
    tw[0, 0, bw.CLIFF], tw[0, 0, bw.ROCKY], tw[0, 0, bw.SOIL] = 0.5, 0.3, 0.2
    out = bw.sharpen_weights(tw, {"sharp_cliff": 2.0, "sharp_rocky_trail": 2.0})
    assert abs(out[0, 0, bw.CLIFF] - 0.25) < 1e-6    # 0.5^2
    assert abs(out[0, 0, bw.ROCKY] - 0.3025) < 1e-6  # (0.3 + 0.25)^2: the cliff's loss is scree
    assert abs(out[0, 0, bw.SOIL] - 0.04) < 1e-6     # 0.2^2
    assert out[0, 0, bw.ROCKY] > out[0, 0, bw.SOIL]  # soil never overtakes the rim


def test_resample_line_keeps_both_ends():
    pts = bw.resample_line([(0.0, 0.0), (2.5, 0.0)], 1.0)
    assert np.allclose(pts, [[0, 0], [1, 0], [2, 0], [2.5, 0]]), pts


def test_river_bed_always_falls():
    bed = bw.river_bed(np.array([100.0, 90.0, 95.0, 80.0]), 2.0, 0.5, -10.0)
    assert np.allclose(bed, [98.0, 88.0, 87.5, 78.0]), bed


def test_river_bed_stops_at_its_floor():
    bed = bw.river_bed(np.array([1.0, -20.0, -30.0]), 2.0, 0.5, -10.0)
    assert np.allclose(bed, [-1.0, -10.0, -10.0]), bed


def test_town_hold_is_zero_by_a_town_and_one_at_twice_the_reach():
    pts = np.array([[0.0, 0.0], [15.0, 0.0], [30.0, 0.0]])
    h = bw.town_hold(pts, np.array([[0.0, 0.0]]), 10.0)
    assert np.allclose(h, [0.0, 0.5, 1.0]), h
    assert np.allclose(bw.town_hold(pts, np.zeros((0, 2)), 10.0), 1.0)


def test_estuary_opens_toward_the_sea_only():
    e = bw.estuary(6, 4, True, 1.0, 2.0)
    # the last 4 steps: s = 0.25, 0.5, 0.75, 1 -> 1 + s^2
    assert np.allclose(e, [1.0, 1.0, 1.0625, 1.25, 1.5625, 2.0]), e
    assert np.allclose(bw.estuary(6, 4, False, 1.0, 2.0), 1.0)


def test_river_widths_grow_from_source_to_mouth():
    w = bw.river_widths(5, 100.0, 1.4, 6.0)
    assert w[0] == 6.0 and abs(w[-1] - 100.0) < 1e-6
    assert all(w[i] <= w[i + 1] for i in range(4))


def test_river_span_trims_to_land_and_runs_into_the_sea():
    # coverage along a course: starts at sea, crosses land, ends through the
    # fringe into open sea. The span begins on the first land sample and ends
    # on the first open-sea sample after the last land one (the mouth).
    cov = np.array([0.0, 0.2, 0.6, 1.0, 1.0, 0.7, 0.3, 0.0, 0.0, 0.0])
    assert bw.river_span(cov) == (2, 8)
    assert bw.river_span(np.array([1.0, 1.0, 1.0])) == (0, 3)     # an inland course
    assert bw.river_span(np.array([0.0, 0.1])) is None            # never on land


def test_river_bed_restarts_after_a_lake():
    # A course rising from a lake shore (7 m), then a lake mid-way: the bed
    # restarts at each inland stretch instead of staying at the lake's depth.
    ground = np.array([7.0, 100.0, 90.0, 0.0, 0.0, 80.0, 70.0])
    inland = np.array([False, True, True, False, False, True, True])
    bed = bw.river_bed(ground, 2.0, 0.5, -10.0, restart=inland)
    assert np.allclose(bed, [5.0, 98.0, 88.0, -2.0, -2.0, 78.0, 68.0]), bed
    # a high far shore after the lake is not held at the lake's depth...
    bed = bw.river_bed(np.array([100.0, 0.0, 108.0, 80.0]), 2.0, 0.5, -10.0,
                       restart=np.array([True, False, False, True]))
    assert np.allclose(bed, [98.0, -2.0, 106.0, 78.0]), bed
    # ...but the last stretch, the mouth, keeps falling into the sea
    bed = bw.river_bed(np.array([100.0, 90.0, 0.0, 50.0]), 2.0, 0.5, -10.0,
                       restart=np.array([True, True, False, False]))
    assert np.allclose(bed, [98.0, 88.0, -2.0, -2.5]), bed


def test_river_fade_holds_the_ridges_down_along_a_course():
    # 0 on the course, rising to 1 at `reach` vertices away (smoothstep)
    fade = bw.river_fade([np.array([[2.0, 5.0], [8.0, 5.0]])], 11, 11, 4)
    assert fade[5, 5] == 0.0 and fade[0, 0] == 1.0
    assert 0.0 < fade[3, 5] < fade[2, 5] < 1.0          # 2 then 3 vertices off
    assert fade[1, 5] == 1.0                             # 4 off: full ridges


def test_join_point_finds_the_nearest_point_on_another_course():
    others = [np.array([[0.0, 10.0], [10.0, 10.0]]),       # a segment 3 below the end
              np.array([[20.0, 0.0], [20.0, 20.0]])]       # a segment 15 away
    got = bw.join_point((4.0, 7.0), others, 5.0)
    assert np.allclose(got, [4.0, 10.0]), got                 # the foot of the perpendicular
    got = bw.join_point((12.0, 13.0), others, 5.0)
    assert np.allclose(got, [10.0, 10.0]), got                # past the segment's end: its end
    assert bw.join_point((4.0, 7.0), others, 2.9) is None      # out of reach


def test_river_mouth_only_widens_into_the_sea():
    m = bw.river_mouth(10, 4, True)
    assert np.allclose(m, [0, 0, 0, 0, 0, 0, 0, 0.25, 0.5, 0.75]), m
    assert not bw.river_mouth(10, 4, False).any()              # an inland end: 0 everywhere


def test_water_line_never_rises_over_the_joined_stretch():
    w = bw.join_water(np.array([10.0, 9.0, 8.0, 8.5, 9.5]), 3)
    assert np.allclose(w, [10.0, 9.0, 8.0, 8.0, 8.0]), w


# --- the patchwork ------------------------------------------------

def test_hash01_is_fixed_and_in_range():
    a = bw.hash01(np.arange(1000), 7)
    assert np.array_equal(a, bw.hash01(np.arange(1000), 7))
    assert a.min() >= 0.0 and a.max() < 1.0
    assert not np.array_equal(a, bw.hash01(np.arange(1000), 8)), "the salt changes the draw"
    assert 0.4 < a.mean() < 0.6


def test_field_cells_are_strips_with_hedged_edges():
    ys, xs = np.mgrid[0:200, 0:200].astype(np.float64)
    fid, edge = bw.field_cells(xs, ys, 20.0, 2.2, np.zeros(xs.shape))
    n = len(np.unique(fid))
    # 200x200 over cells ~20 across: about 100 fields
    assert 50 < n < 160, n
    # a field is longer (along x, angle 0) than wide
    one = fid == fid[100, 100]
    yy, xx = np.nonzero(one)
    assert (xx.max() - xx.min()) > (yy.max() - yy.min()), "stretched along its strip"
    # the edge distance is 0 on a border and grows inside
    assert edge.min() < 0.5 and edge.max() > 3.0
    border = fid[:, 1:] != fid[:, :-1]
    assert edge[:, 1:][border].mean() < 1.5


def test_pick_crop_follows_the_shares():
    crops = [(35.0, 3, None), (30.0, 1, None), (20.0, 5, None), (15.0, 1, None)]
    idx = bw.pick_crop(np.linspace(0, 0.999, 1000), crops)
    counts = np.bincount(idx, minlength=4)
    assert np.allclose(counts, [350, 300, 200, 150], atol=2), counts


def test_the_fields_table_loads_with_its_textures():
    f = bw.load_fields(os.path.join(bw.ROOT, "data", "screens", "map3d", "map3d_fields.csv"), bw.TEXTURE_KEYS)
    assert "*" in f and "grain" in f, sorted(f)
    for focus, e in f.items():
        assert e["reach"] > e["croft"] > 0, focus
        assert 0 < e["arable"] < 1, focus
        assert e["zones"]["arable"], "%s has no rotation" % focus
        assert len(e["zones"]["arable"]) <= 3, "great_field() seats at most three great fields"
        if any(r[3] > 0 for r in e["zones"]["arable"]):
            assert e["zones"]["bare"], "%s ploughs furlongs but has no bare row" % focus
        for zone, rows in e["zones"].items():
            for share, tex, tint, bare in rows:
                assert share > 0 and 0 <= tex < bw.NT and 0 <= bare < 1
                assert np.all(tint <= 1.0), "a tint can only darken the colour map"


def test_the_arable_wears_the_crop_layer():
    """The crops read only on the pale crop ground (a tint can only darken:
    on the grass layer no crop could be gold)."""
    f = bw.load_fields(os.path.join(bw.ROOT, "data", "screens", "map3d", "map3d_fields.csv"), bw.TEXTURE_KEYS)
    for focus, e in f.items():
        for share, tex, tint, bare in e["zones"]["arable"]:
            assert tex == bw.CROP, focus


def test_furlongs_are_whole_blocks_with_edges():
    xs, ys = np.mgrid[0:80, 0:80].astype(np.float64)
    fid, sx, sy, edge = bw.jitter_cells(xs, ys, 16.0)
    assert 15 < len(np.unique(fid)) < 45, "about one furlong per 16 x 16"
    assert edge.min() >= 0.0 and edge.max() < 16.0
    # a furlong's seed is its own: every point of one id shares one seed
    for i in np.unique(fid)[:10]:
        sel = fid == i
        assert np.ptp(sx[sel]) == 0 and np.ptp(sy[sel]) == 0


def test_the_field_map_packs_colour_and_direction():
    ftint = np.ones((4, 6, 3), dtype=np.float16)
    ftint[0:2, 0:2] = 0.5          # one field texel, a half-dark crop
    fangle = np.zeros((4, 6), dtype=np.float16)
    fangle[:, 3:] = 0.75           # the second estate's direction
    m = bw.field_map(ftint, fangle, 2)
    assert m.shape == (2, 3, 4) and m.dtype == np.uint8
    assert tuple(m[0, 0, :3]) == (128, 128, 128)
    assert tuple(m[1, 2, :3]) == (255, 255, 255), "no field: the colour untouched"
    assert m[0, 0, 3] == 0 and m[0, 2, 3] == 191, "the direction sampled, not averaged"


def test_hedge_lines_stand_where_two_ranks_meet():
    # Two furlongs of one open field side by side, a croft close inside the
    # first: the line between the furlongs is no hedge (one rank), the open
    # field's outside and the croft's edge are, each crossing zero there.
    r = np.zeros((40, 60), np.uint8)
    r[5:35, 5:55] = bw.HEDGE_ARABLE
    r[10:20, 10:20] = bw.HEDGE_CROFT
    m = bw.hedge_map(r, 1.0)
    sd = (m[..., :3].astype(np.float64) - bw.EDGE_MAP_ZERO) / bw.EDGE_MAP_PER_M
    near = bw.hedge_distance(m)
    assert near[20, 30] > 40.0, near[20, 30]                      # mid field: far from any hedge
    assert sd[4, 30, 0] < 0.0 < sd[5, 30, 0]                       # the in-field's outside
    assert abs(sd[4, 30, 0] + sd[5, 30, 0]) < 1.0                  # midway between the vertices
    assert sd[15, 9, 1] < 0.0 < sd[15, 10, 1], sd[15, 9:11, 1]     # the croft's edge, croft side positive
    assert near[15, 9] <= 10.0 and near[15, 10] <= 10.0
    assert m[15, 15, 3] == 3 * bw.HEDGE_RANK_BYTE and m[25, 25, 3] == bw.HEDGE_RANK_BYTE


def test_no_hedge_midway_between_two_hedge_lines():
    # An open-field band between a croft and the pasture: each channel keeps
    # its sign across the band, so no line crosses its middle.
    r = np.zeros((20, 80), np.uint8)
    r[:, 10:70] = bw.HEDGE_ARABLE
    r[:, 10:20] = bw.HEDGE_CROFT
    sd = (bw.hedge_map(r, 1.0)[..., :3].astype(np.float64) - bw.EDGE_MAP_ZERO) / bw.EDGE_MAP_PER_M
    row = sd[10]
    for c in range(3):
        crossings = np.nonzero(np.sign(row[1:, c]) != np.sign(row[:-1, c]))[0]
        assert all(x in (9, 19, 69) for x in crossings), (c, crossings)


def test_a_meadow_is_open_to_the_open_field_and_the_in_field_is_one_whole():
    # A meadow beside the open field: no hedge between them; a notch in the
    # in-field's edge is closed over, a stray meadow island is no in-field.
    r = np.zeros((60, 80), np.uint8)
    r[10:50, 10:40] = bw.HEDGE_ARABLE
    r[10:50, 40:60] = bw.HEDGE_MEADOW
    r[28:32, 10:14] = bw.HEDGE_NONE          # a notch 4 vertices deep
    r[2:5, 70:73] = bw.HEDGE_MEADOW          # a stray meadow, 9 vertices
    m = bw.hedge_map(r, 1.0, close_v=3.0, min_v=20.0)
    near = bw.hedge_distance(m)
    assert near[30, 40] > 30.0, near[30, 40]   # open field | meadow: no hedge
    assert near[30, 12] > 20.0, near[30, 12]   # the notch is closed over
    assert near[3, 71] > 20.0, near[3, 71]     # the stray meadow has no ring
    assert near[9, 30] < 15.0 and near[30, 59] < 15.0   # the in-field's own edge is hedged


def test_a_close_is_decided_whole_at_its_middle():
    ys, xs = np.mgrid[0:200, 0:200].astype(np.float64)
    fid, _, cx, cy = bw.field_cells(xs, ys, 20.0, 1.3, np.full(xs.shape, 0.4), centres=True)
    for k in np.unique(fid)[:40]:
        one = fid == k
        assert np.ptp(cx[one]) < 1e-6 and np.ptp(cy[one]) < 1e-6   # one middle per close
        assert abs(cx[one][0] - xs[one].mean()) < 20.0 and abs(cy[one][0] - ys[one].mean()) < 20.0


def test_a_grass_field_answers_its_ground_and_never_lightens():
    rules = {"grass_hollow": 0.12, "grass_hollow_green": 0.08, "grass_knoll": 0.1,
             "grass_wear": 0.12, "grass_cloud": 0.1}
    tt = np.array([[0.8, 0.9, 0.6]] * 5, np.float32)
    z = np.zeros(5)
    one = lambda i: np.eye(5)[i]
    out = bw.grass_interior(tt, one(0), one(1), one(2), one(3), rules)
    assert (out <= tt + 1e-7).all()                                  # never lighter
    assert np.allclose(out[4], tt[4])                                # no term: unchanged
    # a hollow: 0.88 everywhere, red and blue 0.92 more -> greener
    assert np.allclose(out[0], [0.8 * 0.88 * 0.92, 0.9 * 0.88, 0.6 * 0.88 * 0.92], atol=1e-6)
    # a knoll: blue x0.9, green x0.97 -> warmer
    assert np.allclose(out[1], [0.8, 0.9 * 0.97, 0.6 * 0.9], atol=1e-6)
    # wear: red x0.976, green x0.928, blue x0.88 -> browner
    assert np.allclose(out[2], [0.8 * 0.976, 0.9 * 0.928, 0.6 * 0.88], atol=1e-6)
    # a cloud darkens evenly
    assert np.allclose(out[3], tt[3] * 0.9, atol=1e-6)
    assert np.allclose(bw.grass_interior(tt, z, z, z, z, rules), tt)
    # the broad noise: 0.5 neutral, 0 lusher (red x0.888, blue x0.86), 1 drier (green x0.965, blue x0.86)
    rules["grass_broad"] = 0.14
    b = bw.grass_interior(tt[:3], z[:3], z[:3], z[:3], z[:3], rules, np.array([0.5, 0.0, 1.0]))
    assert np.allclose(b[0], tt[0])
    assert np.allclose(b[1], [0.8 * 0.888, 0.9, 0.6 * 0.86], atol=1e-6)
    assert np.allclose(b[2], [0.8, 0.9 * 0.965, 0.6 * 0.86], atol=1e-6)
    assert (b <= tt[:3] + 1e-7).all()


def test_the_field_marks_carry_each_fields_direction_and_id():
    edge_in = np.full((10, 10), -1.0, np.float32)
    edge_in[2:8, 2:5] = 10.0
    edge_in[2:8, 5:8] = 10.0
    ids = np.zeros((10, 10), np.uint8)
    ids[:, :5], ids[:, 5:] = 7, 9
    m = bw.field_marks(edge_in, ids, np.full((10, 10), 40, np.uint8))
    assert m.shape == (10, 10, 2) and m.dtype == np.uint8
    assert m[4, 3, 1] == 7 and m[4, 6, 1] == 9 and m[4, 3, 0] == 40
    assert (m[0, 0] == 0).all()   # outside: neither
    assert bw.edge_map(edge_in).shape == (10, 10)


def test_settlements_near_each_other_share_a_group():
    at = [(0, 0), (1000, 0), (150, 0), (5000, 0), (290, 0), (1000, 90)]
    assert bw.near_groups(at, [80, 50, 80, 80, 80, 50]) == [[0, 2, 4], [1, 5], [3]]
    assert bw.near_groups(at, [1] * 6) == [[i] for i in range(6)]
    assert bw.near_groups([], []) == []


if __name__ == "__main__":
    for name, fn in sorted(globals().items()):
        if name.startswith("test_") and callable(fn):
            fn()
            print("ok", name)


def _terrace_rules(**over):
    r = {"terrace_strength": 1.0, "terrace_seed": 1, "terrace_from_m": 100.0,
         "terrace_fade_m": 1.0, "terrace_step_m": 200.0, "terrace_step_jitter": 0.0,
         "terrace_step_wave_m": 20000.0, "terrace_face": 0.2, "terrace_warp_m": 0.0,
         "terrace_warp_wave_m": 2000.0, "terrace_mask_wave_m": 20000.0,
         "terrace_mask_lo": -1.0, "terrace_mask_hi": -0.5, "terrace_min_steps": 0,
         "terrace_top_reach_m": 200.0, "terrace_river_fade_m": 200.0,
         "terrace_level_jitter": 0.0, "terrace_level_wave_m": 20000.0,
         "terrace_max_steps": 10}
    r.update(over)
    return r


def _slope(vw=200, vh=4):
    """A ramp from 0 to 800 m across, land everywhere."""
    h = np.tile(np.linspace(0.0, 800.0, vw, dtype=np.float32), (vh, 1))
    return h, np.ones((vh, vw), np.float32), np.ones((vh, vw), bool), np.ones((vh, vw), np.float32)


def test_terrace_off_changes_nothing():
    h, ramp, land, coast = _slope()
    out = bw.terrace(h.copy(), ramp, land, coast, _terrace_rules(terrace_strength=0.0), 200, 4)
    assert np.array_equal(out, h)


def test_terrace_makes_flat_plateaus_and_steep_faces():
    h, ramp, land, coast = _slope()
    out = bw.terrace(h.copy(), ramp, land, coast, _terrace_rules(), 200, 4)
    row = out[0]
    d = np.diff(row[row > 150.0])
    # most of the stepped ramp is flat (plateaus), a few samples carry the rise
    assert (np.abs(d) < 1e-3).mean() > 0.6
    assert d.max() > 4.0 * (800.0 / 199.0)
    # below terrace_from_m nothing moves
    assert np.allclose(out[0][h[0] < 100.0], h[0][h[0] < 100.0])


def test_terrace_leaves_the_fringe_alone():
    h, ramp, land, coast = _slope()
    ramp[:] = 0.5  # the shore fringe keeps its ramp through the water plane
    out = bw.terrace(h.copy(), ramp, land, coast, _terrace_rules(), 200, 4)
    assert np.array_equal(out, h)


def test_split_variants_moves_weight_only_within_a_class():
    """split_variants: the grass's weight goes to its
    meadows below variant_upland_lo_m and to the upland turfs above
    variant_upland_hi_m, the crops' to the two crops; each class keeps its
    total, so the colour map is unchanged, and every other layer is untouched."""
    rules = bw.load_rules()
    h, w = 40, 60
    tw = np.zeros((h, w, bw.NT), np.float32)
    tw[..., bw.GRASS] = 0.7
    tw[..., bw.CROP] = 0.2
    tw[..., bw.CLIFF] = 0.1
    height = np.zeros((h, w), np.float32)
    height[:, w // 2:] = rules["variant_upland_hi_m"] + 50.0
    bw.split_variants(tw, height, rules)
    meadows = tw[..., [bw.GRASS, bw.GRASS_B, bw.GRASS_C]].sum(axis=2)
    turfs = tw[..., [bw.UPTURF_A, bw.UPTURF_B]].sum(axis=2)
    assert np.allclose(meadows + turfs, 0.7, atol=1e-5)
    assert np.allclose(turfs[:, : w // 2], 0.0) and np.allclose(meadows[:, w // 2:], 0.0, atol=1e-6)
    assert np.allclose(tw[..., bw.CROP] + tw[..., bw.CROP_B], 0.2, atol=1e-5)
    assert np.allclose(tw[..., bw.CLIFF], 0.1)
    # each picture leads somewhere: the noise makes patches, not an even wash
    lead = np.argmax(tw[:, : w // 2, [bw.GRASS, bw.GRASS_B, bw.GRASS_C]], axis=2)
    assert len(np.unique(lead)) >= 2


def test_a_split_class_still_wins_its_vertex():
    """The control map ranks a variant set's leading picture at its whole
    class's weight (lead_variants): grass at 0.6 split over five pictures
    still beats dirt at 0.3, and the true weights are left as they were."""
    s = np.zeros((1, 1, bw.NT), np.float32)
    for t in (bw.GRASS, bw.GRASS_B, bw.GRASS_C, bw.UPTURF_A, bw.UPTURF_B):
        s[0, 0, t] = 0.12
    s[0, 0, bw.GRASS] = 0.2
    s[0, 0, bw.GRASS_B] = 0.04
    s[0, 0, bw.DIRT] = 0.3
    ranked = bw.lead_variants(s)
    assert np.isclose(ranked[0, 0, bw.GRASS], 0.6)
    assert np.argmax(ranked[0, 0]) == bw.GRASS
    assert np.isclose(ranked[0, 0, bw.DIRT], 0.3)
    assert np.isclose(s[0, 0, bw.GRASS], 0.2)


def test_a_valley_starts_in_a_notch():
    """river_fade: the first head_v
    vertices of a course hold only head_share of the reach, so 20 vertices
    beside the source is already full (reach 40 x 0.25 = 10) while beside the
    body 20 vertices is still mid-fade."""
    course = [(10.0, 50.0), (190.0, 50.0)]
    f = bw.river_fade([course], 200, 100, 40, head_v=60, head_share=0.25)
    assert f[50, 30] == 0.0 and f[50, 150] == 0.0
    assert f[70, 30] == 1.0, "beside the head the notch is narrow"
    assert 0.0 < f[70, 150] < 1.0, "beside the body the valley is wide"
    plain = bw.river_fade([course], 200, 100, 40)
    assert 0.0 < plain[70, 30] < 1.0


BAKED = os.path.join(bw.ROOT, "assets", "3D", "terrain", "beria", "bake")


def test_no_river_of_the_baked_map_hangs_over_its_bed():
    with open(os.path.join(BAKED, "world.json")) as f:
        world = json.load(f)
    with open(os.path.join(BAKED, "rivers.json")) as f:
        line = bake_streets.river_line(json.load(f)["rivers"], world["pack_origin"])
    vw, vh = world["vertices"]
    height = np.fromfile(os.path.join(BAKED, "height_war.r16"), np.float16).reshape(vh, vw)
    x, y = (np.clip(np.rint(line[:, c]).astype(int), 0, n - 1) for c, n in ((0, vw), (1, vh)))
    # a lake or the sea on its way is as deep as it is
    over = np.where(line[:, 2] > world["sea_y"] + 1.0, line[:, 2] - height[y, x], 0.0)
    worst = int(over.argmax())
    assert over[worst] < 12.0, "water %.0f m over its bed at vertex %d, %d" % (over[worst], x[worst], y[worst])
