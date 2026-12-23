"""Unit tests for the house placement (lanes, not a jittered grid).

  python3 -m pytest tools/map3d/test_bake_houses.py
"""
import csv
import math
import os
from unittest import mock

import numpy as np
import pytest

import bake_houses
import taken_ground
from bake_houses import place, house_count, house_radius_m, footprint_radius_m

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

VW = VH = 64
K = 2.5           # vertices per pack px, as bake_world.py's k
CENTRE = 32.0     # vertex coords of the toy burg
CENTRE_COL = 32   # the column the toy sea stops at

RULES = {
    # the cluster's radius comes from the
    # group's own fixed house count and that group's per-house density,
    # never from population -- see house_radius_m's own note in
    # bake_houses.py.
    "house_m2_each_capital": 340, "house_m2_each_city": 400, "house_m2_each_town": 480,
    "house_m2_each_fort": 480, "house_m2_each_village": 520,
    "house_built_share": 0.53, "house_barn_ratio": 0.75,
    "house_foot_min": 0.55, "house_max_slope": 0.38,
    "house_max_drop_m": 8.0, "house_landmark_max_drop_m": 10.0,
    "house_shore_min_m": 25, "house_port_shore_min_m": 6,
    "house_landmark_search_m": 300, "house_yaw_jitter_deg": 35, "house_plaza_m": 8, "house_pad_blend_m": 60,
    "house_gap_m": 1.0, "house_height_min": 0.75, "house_height_max": 1.5,
    "house_count_capital": 80, "house_count_city": 60, "house_count_town": 40,
    "house_count_fort": 30, "house_count_village": 20,
    "lane_seeds": 4, "lane_step_m": 20, "lane_wander_deg": 25,
    "lane_branch_chance": 0.15, "lane_max_depth": 3, "lane_half_width_m": 1.75,
    "plot_step_m": 10,
    "house_edge_rings": 8, "house_edge_falloff_gamma": 1.5, "house_edge_scale_min": 0.75,
    "house_frontage_share": 0.45, "house_small_site_grid_ratio": 0.35,
    "house_small_site_foot_min_ratio": 0.7,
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


def _axes(yaw_deg):
    r = math.radians(yaw_deg)
    return (math.sin(r), math.cos(r)), (math.cos(r), -math.sin(r))


# bake_houses.place() rounds x_m/z_m/yaw_deg to 2 decimals before returning
# a row (the CSV's own precision) -- that rounding can, at most, shift a
# stored position by ~0.01 m per axis, which for a pair sitting EXACTLY at
# the SAT boundary can turn a real (pre-rounding) clearance into an
# apparent overlap of a similar, sub-centimetre size once reconstructed
# from the rounded output. Deflating each half-width by this much when
# testing the OUTPUT rows absorbs that storage rounding without hiding a
# real overlap (house_gap_m is 1.0 m, two orders of magnitude bigger).
ROUNDING_SLACK_M = 0.02


def _rects_overlap_independent(ax, az, ahalf, ayaw, bx, bz, bhalf, byaw):
    """A from-scratch separating-axis test (not bake_houses._rects_too_close)
    so the "no overlap" test below does not just re-check the algorithm's
    own bookkeeping against itself."""
    aux, auz = _axes(ayaw)
    bux, buz = _axes(byaw)
    tx, tz = bx - ax, bz - az
    for lx, lz in (aux, auz, bux, buz):
        t = abs(tx * lx + tz * lz)
        ra = ahalf * abs(aux[0] * lx + aux[1] * lz) + ahalf * abs(auz[0] * lx + auz[1] * lz)
        rb = bhalf * abs(bux[0] * lx + bux[1] * lz) + bhalf * abs(buz[0] * lx + buz[1] * lz)
        if t > ra + rb:
            return False
    return True


def test_places_a_landmark_first_at_the_centre():
    foot, land, height = flat_world()
    rows = place(burg(), RULES, TYPES, foot, land, height, K, VW, VH)
    assert rows[0]["rank"] == 0
    assert TYPES[rows[0]["type"]]["role"] == "landmark"
    assert abs(rows[0]["x_m"]) < 1e-6 and abs(rows[0]["z_m"]) < 1e-6


def test_no_house_lands_on_water():
    foot, land, height = flat_world()
    land[:, :CENTRE_COL] = 0.0          # the western half is sea
    rows = place(burg(), RULES, TYPES, foot, land, height, K, VW, VH)
    assert rows, "a half-drowned burg still builds on its dry half"
    for r in rows:
        vx = CENTRE + r["x_m"] / 20.0   # VERTEX_M
        assert vx >= CENTRE_COL - 1e-6, f"{r} stands in the sea"


def test_the_buffer_ring_is_empty():
    foot, land, height = flat_world()
    b = burg()
    rows = place(b, RULES, TYPES, foot, land, height, K, VW, VH)
    r_house = bake_houses.cluster_radius_m(b, RULES, TYPES)
    for r in rows:
        assert np.hypot(r["x_m"], r["z_m"]) <= r_house + 1e-6


def test_steep_ground_is_refused():
    foot, land, height = flat_world()
    height[:] = np.arange(VW, dtype=np.float32) * 40.0   # a 2.0 gradient over 20 m
    rows = place(burg(), RULES, TYPES, foot, land, height, K, VW, VH)
    assert len(rows) == 1, "only the landmark, which is pinned to the burg's own point"


def test_no_house_needs_a_foundation_taller_than_the_limit():
    """No part of a house may be hidden by the ground: the runtime stands a house on
    its highest ground over a foundation down to its lowest, so the bake
    refuses a plot the ground falls across by more than house_max_drop_m.
    A slope gentle enough for house_max_slope still falls ~4 m across a
    house here; with the limit at 2 m some plots fit and none exceed it."""
    foot, land, height = flat_world()
    yy, xx = np.mgrid[0:VH, 0:VW].astype(np.float32)
    height[:] = np.sin(xx * 0.35) * 6.0 + xx * 0.5    # rolling ground: steep and flat bands
    rules = dict(RULES, house_max_drop_m=2.0, house_max_slope=5.0)
    rows = place(burg(), rules, TYPES, foot, land, height, K, VW, VH)
    houses = [r for r in rows if r["rank"] > 0]
    assert houses, "the flat bands still take houses"
    for r in houses:
        vx = CENTRE + r["x_m"] / bake_houses.VERTEX_M
        vy = CENTRE + r["z_m"] / bake_houses.VERTEX_M
        d = bake_houses._footprint_drop(height, vx, vy, bake_houses.half_extents(TYPES[r["type"]]),
                                        r["yaw_deg"], VW, VH)
        assert d <= 2.0 + 1e-6, "%s at (%.0f, %.0f) needs a %.1f m foundation" % (r["type"], r["x_m"], r["z_m"], d)


def test_the_landmark_moves_off_a_cliff_to_the_nearest_level_spot():
    """A settlement's own centre on a cliff edge: its landmark goes to the
    nearest spot whose footprint falls no more than house_landmark_max_drop_m."""
    foot, land, height = flat_world()
    yy, xx = np.mgrid[0:VH, 0:VW].astype(np.float32)
    height[:] = np.where(xx < CENTRE + 1, 0.0, 60.0)    # a 60 m cliff just east of the centre
    rows = place(burg(), RULES, TYPES, foot, land, height, K, VW, VH)
    lm = rows[0]
    assert lm["rank"] == 0
    vx = CENTRE + lm["x_m"] / bake_houses.VERTEX_M
    vy = CENTRE + lm["z_m"] / bake_houses.VERTEX_M
    d = bake_houses._footprint_drop(height, vx, vy, bake_houses.half_extents(TYPES[lm["type"]]),
                                    lm["yaw_deg"], VW, VH)
    assert d <= RULES["house_landmark_max_drop_m"] + 1e-6


def test_the_same_burg_places_the_same_village_twice():
    foot, land, height = flat_world()
    a = place(burg(), RULES, TYPES, foot, land, height, K, VW, VH)
    b = place(burg(), RULES, TYPES, foot, land, height, K, VW, VH)
    assert a == b


def test_two_burgs_do_not_get_the_same_village():
    foot, land, height = flat_world()
    a = place(burg(code="alpha"), RULES, TYPES, foot, land, height, K, VW, VH)
    b = place(burg(code="beta"), RULES, TYPES, foot, land, height, K, VW, VH)
    assert [(r["x_m"], r["z_m"]) for r in a] != [(r["x_m"], r["z_m"]) for r in b]


def test_rank_is_dense_and_grows_outward():
    foot, land, height = flat_world()
    rows = place(burg(), RULES, TYPES, foot, land, height, K, VW, VH)
    assert [r["rank"] for r in rows] == list(range(len(rows)))
    radii = [np.hypot(r["x_m"], r["z_m"]) for r in rows[1:]]
    assert radii == sorted(radii), "a growing settlement grows outward"


def test_far_houses_lean_towards_barns():
    # role is decided from the lane sample (or grid cell) a candidate grows
    # out of, before its actual footprint -- and so before its exact final
    # offset -- is known, so the boundary allows slack: a house a little past
    # the ring need not be a barn. A uniform footprint
    # mask (not flat_world()'s own, which decays to nothing by 400 m) and a
    # count target pushed well past what the cluster can actually hold, so
    # placement is forced to reach all the way out to the barn ring rather
    # than filling up on the near core alone -- with a modest target count
    # and a lot of room, it never gets there.
    #
    # The slack is DERIVED from the geometry, not a
    # picked number -- the frontage offset can push a house-role candidate
    # outward by lane_half_width_m plus the largest half-depth any
    # house-role type in this run's own `types` table can have (here,
    # "longhouse"'s 8 m half), which is exactly the worst case a real
    # candidate can overshoot the ring its role was decided against.
    foot = np.ones((VH, VW), np.float32)
    land = np.ones((VH, VW), np.float32)
    height = np.zeros((VH, VW), np.float32)
    rules = dict(RULES, house_count_town=300)
    b = burg(pop=4000, group="town")
    rows = place(b, rules, TYPES, foot, land, height, K, VW, VH)
    r_house = bake_houses.cluster_radius_m(b, rules, TYPES)
    max_house_half = max(0.5 * t["footprint_m"] for t in TYPES.values() if t["role"] == "house")
    slack = RULES["lane_half_width_m"] + max_house_half
    far = [r for r in rows[1:]
           if math.hypot(r["x_m"], r["z_m"]) > RULES["house_barn_ratio"] * r_house + slack]
    assert far, "expect some houses safely past the barn ring at this size"
    assert all(TYPES[r["type"]]["role"] == "barn" for r in far)


def test_a_village_never_gets_a_palace():
    foot, land, height = flat_world()
    rows = place(burg(group="village", pop=600), RULES, TYPES, foot, land, height, K, VW, VH)
    assert all(r["type"] != "palace" for r in rows)


def test_houses_do_not_overlap():
    """Rectangle-vs-rectangle, not a circle test: two squares can sit
    corner to corner closer than the sum of their half-widths, so this checks
    the true oriented overlap, inflated by house_gap_m, with a from-scratch
    SAT test independent of the module's own _rects_too_close."""
    foot, land, height = flat_world()
    rows = place(burg(), RULES, TYPES, foot, land, height, K, VW, VH)
    gap = RULES["house_gap_m"]
    for i, a in enumerate(rows):
        ah = 0.5 * TYPES[a["type"]]["footprint_m"] + gap * 0.5 - ROUNDING_SLACK_M
        for b in rows[i + 1:]:
            bh = 0.5 * TYPES[b["type"]]["footprint_m"] + gap * 0.5 - ROUNDING_SLACK_M
            assert not _rects_overlap_independent(
                a["x_m"], a["z_m"], ah, a["yaw_deg"], b["x_m"], b["z_m"], bh, b["yaw_deg"]
            ), f"{a} and {b} come closer than house_gap_m allows"


def test_no_house_stands_where_the_shore_window_runs_off_the_array_edge():
    # An all-land world with no water anywhere: the only way a candidate can
    # be near unmodelled ground is the _dry() shore-buffer window running past
    # the array's own edge. The centre sits only 3 vertices from the west
    # edge, well inside the burg's house radius, so candidates west of it
    # must probe a window straddling x < 0. That must fail closed (never on)
    # rather than pass on a window silently clipped to the array.
    foot = np.ones((VH, VW), np.float32)
    land = np.ones((VH, VW), np.float32)
    height = np.zeros((VH, VW), np.float32)
    edge_vx = 3.0
    rows = place(burg(x=edge_vx / K, y=CENTRE / K), RULES, TYPES, foot, land, height, K, VW, VH)
    assert rows, "an all-land world should still build houses"
    shore_rad = math.ceil(RULES["house_shore_min_m"] / 20.0)   # VERTEX_M
    for r in rows:
        vx = edge_vx + r["x_m"] / 20.0
        assert vx - shore_rad >= 0, f"{r} sits where its shore window runs off the array edge"


def test_a_water_centre_relocates_the_landmark_onto_land():
    # A burg's own registered point can sit on the water (a port's quay):
    # a small drowned patch right at the burg's centre, land beyond it but
    # still well inside the burg's own r_house (94.87 m for the default
    # town-sized burg here), so the r_house clamp does not swallow it.
    # The landmark must move onto the nearest dry land it finds, not stay
    # pinned to the water at (0, 0).
    foot, land, height = flat_world()
    yy, xx = np.mgrid[0:VH, 0:VW].astype(np.float32)
    d = np.hypot(xx - CENTRE, yy - CENTRE)
    land[d < 2.0] = 0.0
    rows = place(burg(), RULES, TYPES, foot, land, height, K, VW, VH)
    assert rows, "land is close by; the settlement should still build"
    assert rows[0]["rank"] == 0
    assert TYPES[rows[0]["type"]]["role"] == "landmark"
    assert math.hypot(rows[0]["x_m"], rows[0]["z_m"]) > 1e-6, \
        "the burg's own point is water; the landmark must move off it"
    vx = CENTRE + rows[0]["x_m"] / 20.0   # VERTEX_M
    vy = CENTRE + rows[0]["z_m"] / 20.0
    assert land[int(vy), int(vx)] > 0.5, "relocated onto land"


def test_a_burg_with_no_land_within_the_search_bound_gets_nothing():
    # Nothing but sea within house_landmark_search_m of the burg: no
    # landmark can be planted anywhere near it, so it gets no houses either
    # -- an empty list, never a landmark left standing in the water.
    foot = np.zeros((VH, VW), np.float32)
    land = np.zeros((VH, VW), np.float32)
    height = np.zeros((VH, VW), np.float32)
    rows = place(burg(), RULES, TYPES, foot, land, height, K, VW, VH)
    assert rows == [], "no land anywhere near the burg: no landmark, no houses"


def test_a_small_burg_never_gets_a_landmark_outside_its_own_cluster():
    # house_landmark_search_m (300 m) is an outer bound only: a village's
    # own r_house is far smaller (sqrt(house_count_village *
    # house_m2_each_village / pi), fixed by group, never by this burg's
    # population of 1).
    # Water at the burg's own centre with the only dry ground well past its
    # tiny cluster radius -- the search must be capped at r_house too, so
    # this settlement gets no landmark and no houses, never a landmark
    # standing in the buffer ring beyond its own cluster.
    foot, land, height = flat_world()
    yy, xx = np.mgrid[0:VH, 0:VW].astype(np.float32)
    d = np.hypot(xx - CENTRE, yy - CENTRE)
    land[d < 4.0] = 0.0             # an 80 m drowned disc at the centre
    b = burg(pop=1, group="village")
    r_house = house_radius_m(b, RULES)
    assert r_house < 4.0 * 20.0, "the sea must reach past this tiny cluster's own radius"
    rows = place(b, RULES, TYPES, foot, land, height, K, VW, VH)
    assert rows == [], "the only dry ground lies outside the cluster: no landmark, no houses"


# ---- lanes, not a grid ----

def test_the_cluster_radius_comes_from_the_count_and_the_group_density():
    """A cluster's radius is the radius of a
    circle whose area holds the group's fixed house COUNT at that group's
    own per-house density — never population, never the footprint."""
    for group in ("village", "fort", "town", "city", "capital"):
        b = burg(group=group)
        want = math.sqrt(RULES["house_count_%s" % group]
                         * RULES["house_m2_each_%s" % group] / math.pi)
        assert house_radius_m(b, RULES) == pytest.approx(want)
        # population plays no part: only the GROUP does
        assert house_radius_m(dict(b, population=1), RULES) == \
            house_radius_m(dict(b, population=10 ** 7), RULES)
    # an unknown group falls back to the village count AND the village density
    assert house_radius_m({"group": "nonesuch"}, RULES) == \
        pytest.approx(house_radius_m(burg(group="village"), RULES))


def test_the_density_is_per_group_so_a_capital_packs_tighter_than_a_village():
    """The whole point of the per-group split: one shared
    density could not serve both ends, because a settlement at full fill has
    exactly its density's ground per house BY CONSTRUCTION — the loose value
    a small awkward village site needs to fill at all is the very value that
    would leave a capital sparse."""
    ground = {}
    for group in ("village", "town", "capital"):
        b = burg(group=group)
        ground[group] = (math.pi * house_radius_m(b, RULES) ** 2
                         / RULES["house_count_%s" % group])
        assert ground[group] == pytest.approx(RULES["house_m2_each_%s" % group])
    assert ground["capital"] < ground["village"], \
        "a capital is the group that reaches full fill anywhere: it is packed tight"


def test_footprint_radius_is_the_house_radius_over_the_built_share():
    """The footprint (the built ground the terrain bake stamps)
    is DOWNSTREAM of the house cluster, not the other way around — the
    buffer ring asked for is house_built_share of it, and it never
    moves with population."""
    for group in ("village", "town", "capital"):
        b = burg(group=group)
        assert footprint_radius_m(b, RULES) == pytest.approx(
            house_radius_m(b, RULES) / RULES["house_built_share"])
        assert footprint_radius_m(dict(b, population=1), RULES) == \
            footprint_radius_m(dict(b, population=10 ** 7), RULES)


def test_house_count_tracks_group_not_population():
    small = house_count({"population": 50, "group": "city"}, RULES)
    large = house_count({"population": 5_000_000, "group": "city"}, RULES)
    assert small == large == RULES["house_count_city"]
    assert house_count({"population": 1, "group": "some_unlisted_group"}, RULES) \
        == RULES["house_count_village"]


def test_lanes_exist_as_negative_space():
    # Sampling points along the lane centreline for a building would prove
    # nothing: in so sparse a cluster almost any point reads "free" whether
    # the block-fill lane guard does anything or not.
    #
    # This asserts the actual MECHANISM instead: every accepted block-fill
    # house must clear its nearest lane by at least lane_half_width_m plus
    # its own half-footprint -- precisely what the guard (bake_houses.py,
    # "sits over a lane's own clear strip") exists to enforce.
    #
    # Lane-frontage houses are deliberately excluded by DISABLING that phase
    # entirely (mocking _frontage_candidates to return nothing), rather than
    # trying to tell frontage and block-fill houses apart in a normal run:
    # with frontage active it
    # accidentally supplies the clearance around every lane before
    # block-fill ever gets a candidate close enough to matter, so the guard's
    # own effect is invisible. With frontage disabled, EVERY
    # non-landmark house here is block-fill, and the guard is the only thing
    # keeping any of them off the lanes: without it the minimum margin goes
    # negative (a house sitting on top of a lane).
    foot, land, height = flat_world()
    code = "toy"
    b = burg(code=code, pop=20000, group="city")
    with mock.patch.object(bake_houses, "_frontage_candidates", return_value=[]):
        rows = place(b, RULES, TYPES, foot, land, height, K, VW, VH)
    r_house = bake_houses.cluster_radius_m(b, RULES, TYPES)
    rng = np.random.default_rng(bake_houses._seed(code))
    lanes = bake_houses._grow_lanes(rng, r_house, RULES)
    half_w = RULES["lane_half_width_m"]
    checked = 0
    for r in rows[1:]:
        half = 0.5 * TYPES[r["type"]]["footprint_m"]
        (d,), _ = bake_houses._nearest_lanes(lanes, np.array([(r["x_m"], r["z_m"])]))
        checked += 1
        assert d >= half_w + half - 1e-6, \
            f"{r} sits over a lane's own clear strip (distance {d:.2f}, needs {half_w + half:.2f})"
    assert checked > 0, "expected at least one block-fill house near a lane to test the guard against"


def test_frontage_houses_face_their_lane():
    # Asserting place()'s own yaw expression would only restate the formula
    # under test, broken or not. This asserts
    # the actual GEOMETRIC property instead: a frontage house's forward
    # vector must point back toward the lane point it was plotted from, i.e.
    # dot(forward, lane_point - house_point) > 0. Under this module's own
    # convention (_axes: forward = (sin(yaw), cos(yaw))), turning the house
    # around flips that dot negative.
    #
    # Candidates are matched to accepted rows by exact predicted position
    # (not a nearest-lane distance heuristic, which is unreliable here: a
    # house can legitimately sit closer to a DIFFERENT branch of the lane
    # network than the one it was actually plotted against, once branching
    # is dense).
    foot, land, height = flat_world()
    code = "toy"
    b = burg(code=code, pop=4000, group="town")
    rows = place(b, RULES, TYPES, foot, land, height, K, VW, VH)
    r_house = bake_houses.cluster_radius_m(b, RULES, TYPES)
    rng = np.random.default_rng(bake_houses._seed(code))
    lanes = bake_houses._grow_lanes(rng, r_house, RULES)
    frontage = bake_houses._frontage_candidates(lanes, RULES["plot_step_m"], r_house)
    half_w = RULES["lane_half_width_m"]
    checked = 0
    for r in rows[1:]:
        half = 0.5 * TYPES[r["type"]]["footprint_m"]
        for d0, x, z, bearing, side in frontage:
            offset = half_w + half
            perp = math.radians(bearing + side * 90.0)
            px, pz = x + offset * math.sin(perp), z + offset * math.cos(perp)
            if abs(px - r["x_m"]) < 0.02 and abs(pz - r["z_m"]) < 0.02:
                checked += 1
                yaw_r = math.radians(r["yaw_deg"])
                forward = (math.sin(yaw_r), math.cos(yaw_r))
                toward_lane = (x - r["x_m"], z - r["z_m"])
                dot = forward[0] * toward_lane[0] + forward[1] * toward_lane[1]
                assert dot > 0, \
                    f"{r} turns its back to its lane (bearing {bearing}, side {side}, dot {dot})"
                break
    assert checked > 0, "expected at least one house placed at a lane-frontage plot to test facing"


def test_rectangles_never_overlap_even_at_high_target_counts():
    # Push the count target far above what the toy world can actually fit,
    # so both the frontage pass and the block-fill pass run to exhaustion --
    # the overlap test must still hold under maximum packing pressure.
    foot, land, height = flat_world()
    rules = dict(RULES, house_count_town=400)
    rows = place(burg(pop=4000, group="town"), rules, TYPES, foot, land, height, K, VW, VH)
    assert len(rows) > 10, "a lot of candidates should still get placed"
    gap = rules["house_gap_m"]
    for i, a in enumerate(rows):
        ah = 0.5 * TYPES[a["type"]]["footprint_m"] + gap * 0.5 - ROUNDING_SLACK_M
        for b in rows[i + 1:]:
            bh = 0.5 * TYPES[b["type"]]["footprint_m"] + gap * 0.5 - ROUNDING_SLACK_M
            assert not _rects_overlap_independent(
                a["x_m"], a["z_m"], ah, a["yaw_deg"], b["x_m"], b["z_m"], bh, b["yaw_deg"]
            )


def test_height_scale_varies_and_is_higher_near_the_centre():
    foot, land, height = flat_world()
    rows = place(burg(pop=20000, group="city"), RULES, TYPES, foot, land, height, K, VW, VH)
    non_landmark = [r for r in rows if TYPES[r["type"]]["role"] != "landmark"]
    assert len(non_landmark) >= 6, "need enough houses to compare near vs far"
    by_d = sorted(non_landmark, key=lambda r: math.hypot(r["x_m"], r["z_m"]))
    third = max(len(by_d) // 3, 1)
    near, far = by_d[:third], by_d[-third:]
    near_avg = sum(r["height_scale"] for r in near) / len(near)
    far_avg = sum(r["height_scale"] for r in far) / len(far)
    assert near_avg > far_avg, "the core should read taller than the rim"
    assert len({r["height_scale"] for r in non_landmark}) > 1, \
        "neighbours should not all share exactly the same height"
    for r in rows:
        assert RULES["house_height_min"] <= r["height_scale"] <= RULES["house_height_max"]


def test_edge_density_feathers_not_a_cliff():
    """A greedy nearest-first fill against a flat
    per-group count target would cut a hard CIRCLE where the count runs out --
    full density right up to some radius, then nothing, however far short
    of r_house that radius falls. Divide the settlement's own r_house into
    shells and look at the density (count per unit area) in each: the
    occupied shells must taper down toward the edge, and the cluster's own
    reach must not stop far short of r_house either."""
    foot = np.ones((VH, VW), np.float32)
    land = np.ones((VH, VW), np.float32)
    height = np.zeros((VH, VW), np.float32)
    rules = dict(RULES, house_count_capital=400)
    b = burg(pop=90000, group="capital")
    rows = place(b, rules, TYPES, foot, land, height, K, VW, VH)
    r_house = bake_houses.cluster_radius_m(b, rules, TYPES)
    n_shells = 16
    shell_w = r_house / n_shells
    counts = [0] * n_shells
    for r in rows[1:]:
        d = math.hypot(r["x_m"], r["z_m"])
        i = min(int(d // shell_w), n_shells - 1)
        counts[i] += 1
    areas = [math.pi * ((i + 1) * shell_w) ** 2 - math.pi * (i * shell_w) ** 2 for i in range(n_shells)]
    density = [counts[i] / areas[i] for i in range(n_shells)]
    print("shell counts:", counts)
    print("shell density (per sqm):", [round(v, 6) for v in density])
    last_occupied = max(i for i, c in enumerate(counts) if c > 0)
    # the core starts outside the landmark's open square (house_plaza_m),
    # which is empty by design
    first = int(bake_houses.square_inner_m(b, rules, TYPES) // shell_w) + 1
    core = sum(density[first: first + n_shells // 3]) / (n_shells // 3)
    assert last_occupied >= n_shells - 3, (
        f"the cluster stops at shell {last_occupied}/{n_shells - 1} "
        f"({(last_occupied + 1) * shell_w:.1f} m of {r_house:.1f} m r_house) -- "
        "it should reach near r_house, not cliff off well short of it"
    )
    rim = sum(density[last_occupied - 2: last_occupied + 1]) / 3
    assert rim < 0.6 * core, (
        f"the rim (shells {last_occupied - 2}..{last_occupied}, density {rim:.6f}) "
        f"should be visibly thinner than the core (density {core:.6f}), not full "
        "density right up to the edge"
    )


def test_the_blocks_between_lanes_are_not_empty():
    """Lane frontage alone can supply essentially
    the whole per-group target before block fill ever gets a slot -- the town is then
    a starburst of strings radiating from the centre, with the wedges
    between them bare. house_frontage_share caps what frontage may spend of
    EACH ring's own quota, reserving the rest for block fill.

    This measures the fraction of non-landmark houses that stand well away
    from every lane (more than 5x lane_half_width_m from the nearest one) --
    a starburst puts almost nothing out there, since only frontage-adjacent
    positions get built; a compact, messy town puts a real share of its
    houses deep in the blocks. With no cap (house_frontage_share=1.0)
    8.75% of the houses fall in the blocks, under this test's threshold
    (25%); with 0.45, 48.75%."""
    foot = np.ones((VH, VW), np.float32)
    land = np.ones((VH, VW), np.float32)
    height = np.zeros((VH, VW), np.float32)
    code = "toy"
    b = burg(code=code, pop=90000, group="capital")
    rows = place(b, RULES, TYPES, foot, land, height, K, VW, VH)
    r_house = bake_houses.cluster_radius_m(b, RULES, TYPES)
    rng = np.random.default_rng(bake_houses._seed(code))
    lanes = bake_houses._grow_lanes(rng, r_house, RULES)
    half_w = RULES["lane_half_width_m"]
    non_landmark = rows[1:]
    assert len(non_landmark) > 20, "need a real cluster to measure a block fraction"
    far = 0
    for r in non_landmark:
        (d,), _ = bake_houses._nearest_lanes(lanes, np.array([(r["x_m"], r["z_m"])]))
        if d > 5.0 * half_w:
            far += 1
    frac = far / len(non_landmark)
    print("fraction of houses away from every lane:", round(frac, 4))
    assert frac > 0.25, (
        f"only {frac:.1%} of houses stand away from the lanes -- the blocks "
        "between them are reading empty (a starburst), not compact and messy"
    )


def test_a_village_on_a_narrow_wedge_site_still_gets_more_houses():
    """Cause 1 of 2 of a thin settlement (diagnosed on the real pack,
    burg "savehorough", a port village): a harbour village whose buildable
    land is a narrow wedge -- most of its nominal r_house being open water
    -- can be left with almost nothing built, not from lack of room, but
    because the ordinary plot_step_m infill grid never happens to land a
    candidate in the sliver that IS buildable (measured there: 4 of 96
    candidates passed at the normal 10 m step, 49 of ~1500 at a third of
    it). Reproduces that shape with a toy world (land only in a narrow
    wedge) and confirms the fine-grid last resort (house_small_site_grid_ratio)
    recovers more than the ordinary passes alone do.

    house_count_village is overridden well above its real value here: at a
    24-degree wedge and the real house_shore_min_m (25 m), a candidate's own
    shore-buffer window only clears the water past roughly 118 m out
    (25 / tan(12 deg)) -- and a village's cluster radius does not
    grow with population (RULES's own 57 m never reaches that ring
    at all, landmark included). The override stands in for a populous
    coastal town, the scale this mechanism is written to cover."""
    vw = vh = 64
    centre = 32.0
    yy, xx = np.mgrid[0:vh, 0:vw].astype(np.float32)
    ang = np.degrees(np.arctan2(xx - centre, yy - centre)) % 360.0   # bearing from centre
    wedge = (ang < 12.0) | (ang > 348.0)   # a narrow 24-degree wedge is "good land"
    land = np.where(wedge, 1.0, 0.0).astype(np.float32)
    foot = np.ones((vh, vw), np.float32)
    height = np.zeros((vh, vw), np.float32)
    b = burg(code="narrowsite", pop=12000, group="village", port=1,
             x=centre / K, y=centre / K)
    rules = dict(RULES, house_count_village=200)
    rows = place(b, rules, TYPES, foot, land, height, K, vw, vh)
    assert rows, "the wedge has dry land; the village should still build"
    assert TYPES[rows[0]["type"]]["role"] == "landmark"
    rows_without_fine_grid = place(b, dict(rules, house_small_site_grid_ratio=0.0),
                                    TYPES, foot, land, height, K, vw, vh)
    print("wedge site: with fine-grid fallback", len(rows), "without", len(rows_without_fine_grid))
    assert len(rows) > len(rows_without_fine_grid), \
        "the fine-grid fallback should recover more houses on a narrow site than the ordinary grid alone"
    assert len(rows) >= 4, (
        f"only {len(rows)} row(s) (landmark plus {len(rows) - 1}) on a site with a real, "
        "if narrow, buildable wedge -- a village should read as a handful of "
        "buildings around its chapel, not as one"
    )


def test_a_settlement_with_a_weak_footprint_mask_still_gets_a_handful_of_houses():
    """Cause 2 of 2 of a thin settlement (diagnosed on the real pack,
    burg "chawbigdon", a city): NOT water (land everywhere), NOT slope (flat
    everywhere), but the footprint/built-ground mask itself sat at ~0.48 at
    the settlement's own centre and only fell further outward --
    bake_world.py's own footprint_edge_noise frayed low across that whole
    disc, on land that is otherwise unremarkable. No amount of denser
    sampling helps this (the diagnosis found 100% of even a fine grid
    failing on house_foot_min alone), so this checks the one hard-coded
    last resort (house_small_site_foot_min_ratio) recovers a legible
    cluster where the ordinary threshold leaves only the landmark."""
    vw = vh = 64
    land = np.ones((vh, vw), np.float32)
    height = np.zeros((vh, vw), np.float32)
    foot = np.full((vh, vw), 0.50, np.float32)   # below house_foot_min (0.55) everywhere
    b = burg(code="weakfoot", pop=8000, group="village", port=0)
    rows = place(b, RULES, TYPES, foot, land, height, K, vw, vh)
    rows_without_relax = place(b, dict(RULES, house_small_site_foot_min_ratio=1.0),
                                TYPES, foot, land, height, K, vw, vh)
    print("weak-footprint site: with relaxed foot_min", len(rows), "without", len(rows_without_relax))
    assert len(rows_without_relax) == 1, \
        "sanity check: house_foot_min (0.55) against a flat 0.50 mask should leave only the landmark"
    assert len(rows) >= 4, (
        f"only {len(rows)} row(s) on land that is flat, dry and unremarkable everywhere -- "
        "a settlement should not vanish to its landmark over a fraying footprint mask alone"
    )


def _load_real_rules():
    """The production bake table, not the toy fixture -- the leak below
    only shows up at real house_count_*/footprint_* scale (see the test's
    own docstring)."""
    rules = {}
    with open(os.path.join(ROOT, "data", "screens", "map3d", "map3d_bake.csv")) as f:
        for row in csv.DictReader(f):
            try:
                rules[row["key"]] = float(row["value"])
            except ValueError:
                pass   # a text value (a colour, a path) -- not a bake number
    return rules


def _load_real_house_types():
    types = {}
    with open(os.path.join(ROOT, "data", "screens", "map3d", "map3d_houses.csv")) as f:
        for row in csv.DictReader(f):
            types[row["type"]] = {
                "role": row["role"], "weight": float(row["weight"]),
                "footprint_m": float(row["footprint_m"]), "min_group": row["min_group"],
            }
    return types


def test_the_frontage_share_matches_its_target_on_ample_open_ground():
    """The uncapped top-up (run only once the
    quota-respecting passes above have genuinely exhausted a ring's own
    allowance -- see the "3b. TOP UP" comment in place()) must try
    `_infill_pass(enforce_quota=False)` before
    `_frontage_pass(enforce_quota=False)`. Since frontage places first and
    already holds the near-lane ground, infill's own grid routinely cannot
    spend its full share of a ring -- and in the other order that
    shortfall goes straight back to frontage's own untried candidates
    instead of infill's, which leaks the frontage's share far past
    house_frontage_share.

    This exercises the top-up with the REAL production rules and house
    types (map3d_bake.csv / map3d_houses.csv, not the toy fixture, whose
    target counts are too small relative to its footprint to ever reach
    the uncapped top-up at all -- see test_the_blocks_between_lanes_are_not_empty's
    own toy-fixture capital, which never exercises it either) on a flat,
    entirely buildable canvas: foot=land=1 everywhere, no shore or slope
    refusals anywhere. "Ample ground" is exactly this -- nothing about the
    TERRAIN is short; the current house_m2_each_<group> simply packs each
    group's target count densely enough that the ordinary ring-quota
    passes alone routinely fall a little short even here, which is what
    exercises the fallback on every group without needing to manufacture
    scarcity.
    """
    rules = _load_real_rules()
    types = _load_real_house_types()
    vw = vh = 128
    k = 2.5
    foot = np.ones((vh, vw), np.float32)
    land = np.ones((vh, vw), np.float32)
    height = np.zeros((vh, vw), np.float32)
    cap = rules["house_frontage_share"]
    leak_slack = 0.05
    floor = 0.20
    # house_frontage_share is a CAP on what frontage may
    # take of each ring's own quota, never a promise of what is achieved:
    # the achieved share also depends on how much LANE frontage a cluster
    # grows relative to the count it has to seat. So this asserts two
    # things: never past the cap (the leak), and never collapsed to a sliver that
    # would read as an all-infill town with no street frontage at all.
    cases = (("capital", 180000), ("city", 200000), ("town", 50000), ("village", 8000))
    for group, pop in cases:
        b = {"burg_code": "ample_%s" % group, "population": pop, "group": group,
             "is_port": 0, "x": vw / 2.0 / k, "y": vh / 2.0 / k}
        debug = {}
        rows = place(b, rules, types, foot, land, height, k, vw, vh, debug_counts=debug)
        assert len(rows) - 1 >= house_count(b, rules), (
            f"{group}: ample, fully buildable ground should still seat the full target "
            f"({len(rows) - 1} of {house_count(b, rules)})"
        )
        total = debug["frontage"] + debug["infill"]
        # the split must be measured over essentially the whole cluster: a
        # share of the group's own target, not a flat number, which a small
        # village that seats every house it is asked for could miss
        assert total >= 0.8 * house_count(b, rules), \
            "need a real cluster to measure a frontage/infill split"
        share = debug["frontage"] / total
        print(group, "frontage share", round(share, 4), "cap", cap)
        assert share <= cap + leak_slack, (
            f"{group}: achieved frontage share {share:.1%} strayed past the "
            f"house_frontage_share cap ({cap:.0%}) plus slack on ample, fully "
            "buildable ground -- the uncapped top-up's fallback order is leaking "
            "frontage share again"
        )
        assert share >= floor, (
            f"{group}: achieved frontage share {share:.1%} fell under {floor:.0%} on "
            "ample, fully buildable ground -- frontage has collapsed to almost "
            "nothing, reading as an all-infill town with no street frontage"
        )


if __name__ == "__main__":
    for name, fn in sorted(globals().items()):
        if name.startswith("test_") and callable(fn):
            fn()
            print("ok", name)


def test_the_houses_stand_round_a_moved_landmark():
    """The landmark stands near the middle: when it has to move
    off its burg's own point (water, a slope), the houses are laid round
    where it stands, not round the point it left."""
    foot = np.ones((VH, VW), np.float32)
    land = np.ones((VH, VW), np.float32)
    height = np.zeros((VH, VW), np.float32)
    b = burg(pop=20000, group="city")
    with mock.patch.object(bake_houses, "_find_landmark_spot", return_value=(120.0, -40.0)):
        rows = place(b, RULES, TYPES, foot, land, height, K, VW, VH)
    assert (rows[0]["x_m"], rows[0]["z_m"]) == (120.0, -40.0)
    houses = rows[1:]
    assert len(houses) > 10
    mx = sum(r["x_m"] for r in houses) / len(houses)
    mz = sum(r["z_m"] for r in houses) / len(houses)
    assert math.hypot(mx - 120.0, mz + 40.0) < 20.0, \
        "the houses' centre (%.0f, %.0f) is not round the landmark" % (mx, mz)


def test_no_house_stands_in_the_landmark_square():
    """The landmark keeps an open square of house_plaza_m on every side,
    the houses round it facing in across it."""
    foot = np.ones((VH, VW), np.float32)
    land = np.ones((VH, VW), np.float32)
    height = np.zeros((VH, VW), np.float32)
    b = burg(pop=90000, group="capital")
    rows = place(b, RULES, TYPES, foot, land, height, K, VW, VH)
    lm = rows[0]
    hx, hz = bake_houses.half_extents(TYPES[lm["type"]])
    reach_a, reach_c = hx + RULES["house_plaza_m"], hz + RULES["house_plaza_m"]
    (fx, fz), (rx, rz) = _axes(lm["yaw_deg"])
    facing_in = 0
    for r in rows[1:]:
        dx, dz = r["x_m"] - lm["x_m"], r["z_m"] - lm["z_m"]
        u, v = dx * fx + dz * fz, dx * rx + dz * rz
        assert abs(u) > reach_a or abs(v) > reach_c, "%s stands in the square" % r
        yaw = math.radians(r["yaw_deg"])
        if math.hypot(dx, dz) < max(reach_a, reach_c) + 25.0 \
                and math.sin(yaw) * -dx + math.cos(yaw) * -dz > 0.5 * math.hypot(dx, dz):
            facing_in += 1
    assert facing_in >= 4, "the first row round the square should face the landmark"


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


def test_a_river_through_a_walled_town_takes_a_water_gate():
    """A river through the town: the wall crosses it, once each side, by a
    gate standing on its channel."""
    _, land, _ = flat_world()
    river = [([(-700.0, 0.0), (700.0, 0.0)], 60.0)]   # 60 m wide, running east-west through the centre
    rows = [r for r in _toy_town() if abs(r["z_m"]) > 35.0 or r["rank"] == 0]
    out = bake_houses.fortify(dict(burg(), features="walls"), rows, WALL_RULES, WALL_TYPES, land,
                              K, VW, VH, _ways(rivers=river))
    assert _circuit_closes(out)
    on_river = [r for r in out if r["type"] == "wall_gate" and abs(r["z_m"]) < 30.0]
    assert len(on_river) == 2, "a water gate where the wall crosses the river, each side of the town"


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
SHIP_RULES = dict(WALL_RULES, pier_cliff_min_shore_m=20, pier_cliff_root_m=-25,
                  pier_cliff_capital_first=1, pier_cliff_scale=1.0, pier_cliff_height_scale=1.0,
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


def test_a_cliff_shore_takes_the_cliff_harbour_with_its_rock_to_the_land():
    sea, height = _west_sea(shore_h=40.0)
    rows = _toy_town()
    out = bake_houses.harbour(burg(port=1, group="town"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                              types=SHIP_TYPES)
    assert out[0]["type"] == "pier_cliff", "a 35 m cliff takes the cliff harbour, never the timber pier"
    yaw = math.radians(out[0]["yaw_deg"])
    assert math.cos(yaw) < -0.9, "its quay (+X) runs west, out to the sea; its rock to the land"
    assert all(_hull_on_water(s, sea) for s in out[1:]), "its ship rides on the water"
    # a village may not raise a cliff harbour: its boat rides off the open shore
    out = bake_houses.harbour(burg(port=1, group="village"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                              types=SHIP_TYPES)
    assert [r["type"] for r in out] == ["fishing_boat"]
    assert _hull_on_water(out[0], sea)


def test_a_capital_takes_its_cliff_over_a_nearer_low_shore():
    sea, height = _west_sea()                    # a low shore 160 m west ...
    sea[: CENTRE_COL - 12, :] = 0.0              # ... and a sea 240 m north
    height[: CENTRE_COL - 12, :] = 0.0
    height[CENTRE_COL - 12: CENTRE_COL - 8, CENTRE_COL - 4:] = 40.0   # under a cliff (the north shore only)
    rows = _toy_town()
    town = bake_houses.harbour(burg(port=1, group="town"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                               types=SHIP_TYPES)
    assert town[0]["type"] == "pier", "a town takes its nearer low shore"
    cap = bake_houses.harbour(burg(port=1, group="capital"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                              types=SHIP_TYPES)
    assert cap[0]["type"] == "pier_cliff", "the capital takes its cliff (pier_cliff_capital_first)"
    assert math.sin(math.radians(cap[0]["yaw_deg"])) > 0.9, "out to the north sea (+X onto -z)"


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
    p = bake_houses.harbour(burg(port=1, group="capital"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                            types=SHIP_TYPES)[0]
    assert p["type"] == "pier_cliff" and p["scale"] == 1.0 and p["height_scale"] == 1.0
    d = bake_houses._frame(p)
    for x, z in bake_houses._head_corners("pier_cliff", (p["x_m"], p["z_m"]), d, 1.0):
        vx, vy = int(round(CENTRE + x / bake_houses.VERTEX_M)), int(round(CENTRE + z / bake_houses.VERTEX_M))
        assert height[vy, vx] <= 5.0 + bake_houses._CASTLE[4], "no cliff buries its castle"
    assert p["x_m"] < -160.0 - 50.0, "walked out past its first root, off the 170 m cliff"
    # on a 40 m cliff its castle clears at once: it stands at its first root
    sea, height = _west_sea(shore_h=40.0)
    q = bake_houses.harbour(burg(port=1, group="town"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
                            types=SHIP_TYPES)[0]
    assert -160.0 - 70.0 < q["x_m"] < -160.0, "just off the low cliff, its rock against it"
    assert q["x_m"] > p["x_m"] + 20.0, "further out off the taller cliff"


def test_a_walled_capital_closes_its_wall_with_its_cliff_harbour_below():
    """The capital's wall closes round its
    houses; its cliff harbour stands below on the shore, outside it, and the
    ranks stay dense from the landmark."""
    sea, height = _west_sea(shore_h=40.0)
    rows = _toy_town()
    b = dict(burg(port=1, group="capital"), features="walls")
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
    to sea, no cliff burying its gate, its ship alongside on the water; the
    capital still takes its cliff harbour."""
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
    cap = bake_houses.harbour(burg(port=1, group="capital"), rows, SHIP_RULES, sea, height, K, VW, VH, 5.0,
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
                     house_variant_clear_m=45, house_rim_frac=0.6,
                     house_scale_jitter=0.12, house_height_jitter=0.4)
VARIANT_TYPES = dict(TYPES, cottage_a=dict(TYPES["cottage_a"], stretch=0.16, rim_mul=1.5),
                     workshop={"role": "house", "weight": 0.35, "footprint_m": 9.0, "min_group": "town",
                               "stray_weight": 0.5, "rim_mul": 0.6})


def test_no_identical_neighbours_while_another_choice_is_free():
    foot, land, height = flat_world()
    rows = place(burg(group="village"), VARIANT_RULES, VARIANT_TYPES, foot, land, height, K, VW, VH)
    assert len(rows) > 8
    # 12 (wall, roof) pairs a palette, far more than the houses within 45 m of
    # any one of them, so a free choice always exists: no twin within the radius
    assert bake_houses.identical_neighbours(rows, 45.0) == []
    assert all("wall" in r and "roof" in r for r in rows)


def test_a_settlement_wears_one_palette_and_towns_differ():
    foot, land, height = flat_world()
    seen = set()
    for code in ("alpha", "beta", "gamma", "delta", "eps", "zeta", "eta", "theta"):
        rows = place(burg(code=code, group="village"), VARIANT_RULES, VARIANT_TYPES, foot, land, height, K, VW, VH)
        assert {r["wall"] // 4 for r in rows} == {bake_houses.palette_of(code, "wall", 4)}
        assert {r["roof"] // 3 for r in rows} == {bake_houses.palette_of(code, "roof", 4)}
        seen.add((rows[0]["wall"] // 4, rows[0]["roof"] // 3))
    assert len(seen) >= 3, "eight settlements share more than their palette"


def test_identical_neighbours_is_found_when_they_exist():
    a = {"type": "cottage_a", "x_m": 0.0, "z_m": 0.0, "wall": 1, "roof": 2}
    b = dict(a, x_m=20.0)
    assert bake_houses.identical_neighbours([a, b], 45.0) == [(a, b)]
    assert bake_houses.identical_neighbours([a, dict(b, wall=2)], 45.0) == []
    assert bake_houses.identical_neighbours([a, dict(b, x_m=90.0)], 45.0) == []


def test_assign_variants_is_deterministic():
    foot, land, height = flat_world()
    a = place(burg(), VARIANT_RULES, VARIANT_TYPES, foot, land, height, K, VW, VH)
    b = place(burg(), VARIANT_RULES, VARIANT_TYPES, foot, land, height, K, VW, VH)
    assert a == b


def test_width_stretch_stays_in_the_types_band_and_is_reserved():
    foot, land, height = flat_world()
    rows = place(burg(group="village"), VARIANT_RULES, VARIANT_TYPES, foot, land, height, K, VW, VH)
    st = [r["stretch"] for r in rows if r["type"] == "cottage_a"]
    assert st and all(0.84 <= s <= 1.16 for s in st)
    assert len(set(st)) > 1, "the stretch varies house to house"
    assert all(r["stretch"] == 1.0 for r in rows if r["type"] == "longhouse")


def test_a_village_lets_a_town_type_stray_into_its_core_only():
    rng = np.random.default_rng(1)
    core = [bake_houses._pick(rng, VARIANT_TYPES, "house", "village", 0.2, VARIANT_RULES) for _ in range(400)]
    rim = [bake_houses._pick(rng, VARIANT_TYPES, "house", "village", 0.9, VARIANT_RULES) for _ in range(400)]
    assert "workshop" in core and "workshop" not in rim
    assert rim.count("cottage_a") > core.count("cottage_a")   # rim_mul 1.5


# -- port plains (every cliff-edge port on plain ground) --------
PLAIN_RULES = dict(SHIP_RULES, pier_cliff_landings=0, port_plain_rise_m=3, port_plain_blend_m=120,
                   port_plain_corridor_m=80, port_plain_max_cut_m=350, port_plain_max_grade=0.5,
                   port_plain_keep_river_band=1, port_plain_lofty=1)


def test_a_cliff_port_is_lowered_onto_a_plain_landing_and_takes_one_timber_pier():
    """A port whose only shore is a 35 m cliff: port_plain cuts its built
    ground and a corridor to that shore down to sea + port_plain_rise_m (cut
    only, the sea and a river untouched), and harbour then lays exactly one
    timber pier — never pier_cliff or pier_stair, though the types exist."""
    sea, height = _west_sea(shore_h=40.0)
    wet = np.zeros_like(sea)
    wet[CENTRE_COL + 4, :] = 1.0                  # a river 80 m south of the centre
    before = height.copy()
    b = burg(port=1, group="town")
    res = bake_houses.port_plain(b, height, CENTRE, CENTRE, PLAIN_RULES, STAIR_TYPES, 5.0, sea < 0.5,
                                 land=sea, wet=wet)
    assert res["cut"] == pytest.approx(32.0), "40 m ground cut to 5 + 3 m"
    assert res["blend"] == pytest.approx(120.0), "1.5 x 32 / 0.5 = 96 < port_plain_blend_m"
    assert np.all(height <= before + 1e-6), "a cut only, never a fill"
    assert np.array_equal(height[:, : CENTRE_COL - 8], before[:, : CENTRE_COL - 8]), "the sea is untouched"
    assert np.array_equal(height[CENTRE_COL + 4], before[CENTRE_COL + 4]), "the river is untouched"
    assert height[int(CENTRE), int(CENTRE)] == pytest.approx(8.0), "the built ground stands 3 m over the sea"
    assert (height[:, CENTRE_COL - 8] <= 8.0 + 1e-4).sum() >= 3, "the landing runs down to the shore"
    assert np.array_equal(height[:, -2:], before[:, -2:]), "past the blend the ground is as it was"
    y0, y1, x0, x1 = res["window"]
    assert res["w"].shape == (y1 - y0, x1 - x0) and res["w"].max() == pytest.approx(1.0)
    out = bake_houses.harbour(b, _toy_town(), PLAIN_RULES, sea, height, K, VW, VH, 5.0,
                              water=sea < 0.5, types=STAIR_TYPES)
    piers = [r["type"] for r in out if STAIR_TYPES[r["type"]]["role"] == "pier"]
    assert piers == ["pier"], "exactly one timber pier, no cliff landing"
    assert all(_hull_on_water(s, sea) for s in out[1:])


def test_the_plain_opens_onto_the_sea_as_wide_as_the_town():
    """A cove, not a bowl: the corridor is never narrower than the built
    ground, so the shore is cut to the plain a built radius either side of
    the bearing, not only port_plain_corridor_m wide."""
    sea, height = _west_sea(shore_h=40.0)
    b = burg(port=1, group="town")
    r_built = bake_houses.cluster_radius_m(b, PLAIN_RULES, STAIR_TYPES) / PLAIN_RULES["house_built_share"]
    assert r_built > 0.5 * PLAIN_RULES["port_plain_corridor_m"] + 2 * bake_houses.VERTEX_M
    bake_houses.port_plain(b, height, CENTRE, CENTRE, PLAIN_RULES, STAIR_TYPES, 5.0, sea < 0.5, land=sea)
    off = int(r_built / bake_houses.VERTEX_M) - 2                # (the bearing found may lean 5 deg)
    for row in (int(CENTRE) - off, int(CENTRE) + off):
        assert height[row, CENTRE_COL - 8] == pytest.approx(8.0), "the shore at the cove's sides is cut too"


def test_a_cliff_top_town_with_a_low_shore_in_reach_is_lowered_too():
    """port_plain_lofty 1: a town whose built ground
    stands pier_stair_town_rise_m or more over the sea is lowered though a low
    shore (a 3 m strand under its cliff) is in reach; under that it is left."""
    for top, cut in ((40.0, True), (20.0, False)):
        sea, height = _west_sea(shore_h=top)
        height[:, CENTRE_COL - 8: CENTRE_COL - 6] = 6.0         # a 40 m strand, 1 m over the shore limit
        before = height.copy()
        res = bake_houses.port_plain(burg(port=1), height, CENTRE, CENTRE, PLAIN_RULES, STAIR_TYPES,
                                     5.0, sea < 0.5, land=sea)
        if cut:
            assert res["cut"] == pytest.approx(32.0)
            assert height[int(CENTRE), int(CENTRE)] == pytest.approx(8.0)
        else:
            assert res["cut"] == 0.0 and res["window"] is None
            assert np.array_equal(height, before), "a town under the lofty rise keeps its ground"


def test_a_hill_behind_the_town_comes_down_with_it_never_sliced():
    """The rim's cut is capped at the plain's deepest and the blend grows
    with the cut (1.5 x cut / port_plain_max_grade): a hill behind a 100 m
    town is lowered by at most the town's own cut, its added slope at most
    the max grade, and beyond the blend it is untouched."""
    n, c = 160, 80
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    sea = np.ones((n, n), np.float32)
    sea[:, : c - 20] = 0.0                                      # the shore 400 m west
    b = burg(port=1, group="town")
    r_built = bake_houses.cluster_radius_m(b, PLAIN_RULES, STAIR_TYPES) / PLAIN_RULES["house_built_share"]
    d = np.hypot(xx - c, yy - c) * bake_houses.VERTEX_M
    height = np.where(sea > 0, 100.0, -20.0).astype(np.float32)
    hill = (xx - c) * bake_houses.VERTEX_M - (r_built + 40.0)   # a 1:1 hill east of the town, to 400 m
    height = np.where((sea > 0) & (hill > 0), np.minimum(100.0 + hill, 400.0), height).astype(np.float32)
    before = height.copy()
    res = bake_houses.port_plain(b, height, float(c), float(c), PLAIN_RULES, STAIR_TYPES, 5.0, sea < 0.5,
                                 land=sea)
    assert res["cut"] == pytest.approx(92.0)
    assert res["blend"] == pytest.approx(1.5 * 92.0 / 0.5), "a deep cut takes a wider blend"
    drop = before - height
    assert drop.max() <= 92.0 + 1e-3, "nothing is cut deeper than the plain"
    far = (d > r_built + res["blend"] + bake_houses.VERTEX_M) & (xx > c)
    assert np.array_equal(height[far], before[far]), "the hill beyond the blend is untouched"
    gy, gx = np.gradient(drop, bake_houses.VERTEX_M)
    on = (sea > 0) & (xx > c)
    assert float(np.hypot(gx, gy)[on].max()) <= 0.5 * 1.05, "the rim adds no slope over the max grade"
    ridge = int(c + (r_built + 40.0 + 100.0) / bake_houses.VERTEX_M)
    assert height[c, ridge] > height[c, ridge - 3], "the hill still rises behind the town"


def test_port_plain_leaves_low_ports_and_gives_up_past_its_max_cut():
    sea, height = _west_sea()                      # a low shore, a low town: nothing to cut
    before = height.copy()
    assert bake_houses.port_plain(burg(port=1), height, CENTRE, CENTRE, PLAIN_RULES, STAIR_TYPES,
                                  5.0, sea < 0.5, land=sea)["cut"] == 0.0
    assert np.array_equal(height, before)
    sea, height = _west_sea(shore_h=400.0)         # 392 m to cut > 350
    before = height.copy()
    res = bake_houses.port_plain(burg(port=1), height, CENTRE, CENTRE, PLAIN_RULES, STAIR_TYPES,
                                 5.0, sea < 0.5, land=sea)
    assert res["cut"] is None and res["need"] == pytest.approx(392.0)
    assert np.array_equal(height, before), "a port given up keeps its ground"
    assert bake_houses.port_plain(burg(port=0), height, CENTRE, CENTRE, PLAIN_RULES, STAIR_TYPES,
                                  5.0, sea < 0.5, land=sea)["cut"] == 0.0


def test_a_river_band_stands_untouched_unless_the_switch_eases_it():
    """port_plain_keep_river_band 1: the river's channel and its whole wet
    band keep their ground; 0: the band takes the cut by its dryness, the
    channel (wet 1) still untouched."""
    sea, height = _west_sea(shore_h=40.0)
    wet = np.zeros_like(sea)
    wet[CENTRE_COL + 4, :] = 1.0
    wet[CENTRE_COL + 3, :] = wet[CENTRE_COL + 5, :] = 0.5
    before = height.copy()
    bake_houses.port_plain(burg(port=1), height, CENTRE, CENTRE, PLAIN_RULES, STAIR_TYPES, 5.0, sea < 0.5,
                           land=sea, wet=wet)
    assert np.array_equal(height[wet > 0], before[wet > 0])
    height = before.copy()
    bake_houses.port_plain(burg(port=1), height, CENTRE, CENTRE, dict(PLAIN_RULES, port_plain_keep_river_band=0),
                           STAIR_TYPES, 5.0, sea < 0.5, land=sea, wet=wet)
    assert np.array_equal(height[CENTRE_COL + 4], before[CENTRE_COL + 4])
    assert height[CENTRE_COL + 3, CENTRE_COL] == pytest.approx(40.0 - 0.5 * 32.0)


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


def test_a_port_given_up_by_port_plain_still_gets_its_pier():
    """A 400 m cliff to the west is more than port_plain_max_cut_m: the port
    keeps its ground; a low strand far east still takes the normal pier."""
    sea, height = _west_sea(shore_h=400.0)
    sea[:, -6:] = 0.0
    height[:, -6:] = 0.0
    height[:, -8:-6] = 6.0
    rules = dict(PLAIN_RULES, pier_search_m=300, pier_search_fallback_m=2000, port_plain_max_cut_m=45)
    before = height.copy()
    res = bake_houses.port_plain(burg(port=1), height, CENTRE, CENTRE, rules, STAIR_TYPES, 5.0, sea < 0.5, land=sea)
    assert res["cut"] is None
    assert np.array_equal(height, before)
    out = bake_houses.harbour(burg(port=1), _toy_town(), rules, sea, height, K, VW, VH, 5.0,
                              water=sea < 0.5, types=STAIR_TYPES)
    assert [r["type"] for r in _piers(out)] == ["pier"]
    assert _piers(out)[0]["x_m"] > 0.0, "on the far low east shore"


def test_a_lofty_town_with_a_low_shore_in_reach_is_not_cut_while_port_plain_lofty_is_0():
    sea, height = _west_sea(shore_h=40.0)
    height[:, CENTRE_COL - 8: CENTRE_COL - 6] = 6.0
    before = height.copy()
    res = bake_houses.port_plain(burg(port=1), height, CENTRE, CENTRE, dict(PLAIN_RULES, port_plain_lofty=0),
                                 STAIR_TYPES, 5.0, sea < 0.5, land=sea)
    assert res["cut"] == 0.0 and np.array_equal(height, before)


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


def test_the_houses_give_way_to_a_road_and_line_it():
    foot, land, height = flat_world()
    ground = _ways(roads=[[(-700.0, 0.0), (700.0, 0.0)], [(0.0, 0.0), (300.0, 600.0)]])
    b = burg(group="town")
    rows = place(b, ROAD_RULES, TYPES, foot, land, height, K, VW, VH, ground=ground)
    assert len(rows) == house_count(b, ROAD_RULES) + 1, "the town keeps its number of houses"
    for r in rows:
        assert ground.clear(*_rect(r, TYPES), {taken_ground.ROAD: 0.0}), f"{r['type']} stands on the road"
    front = [r for r in rows[1:] if abs(abs(r["z_m"]) - 9.0 - 2.0) < 9.0]
    assert len(front) >= 6, "the road is a street, houses along it"
    assert {r["z_m"] > 0 for r in front} == {True, False}, "on both sides"


def test_a_landmark_stands_beside_the_crossing_and_faces_the_road():
    foot, land, height = flat_world()
    road = [[(-700.0, 0.0), (700.0, 0.0)]]
    lm = place(burg(), ROAD_RULES, TYPES, foot, land, height, K, VW, VH, ground=_ways(roads=road))[0]
    assert abs(lm["z_m"]) >= 9.0 + 2.0 + 5.0, "its walls clear the road"
    assert math.cos(math.radians(lm["yaw_deg"])) * lm["z_m"] < 0.0, "its front to the road"


def test_a_landmark_moves_up_to_a_road_that_passes_its_town():
    foot, land, height = flat_world()
    back = []
    for weight in (0.0, 2.0):
        rules = dict(ROAD_RULES, house_landmark_street_weight=weight)
        lm = place(burg(), rules, TYPES, foot, land, height, K, VW, VH,
                   ground=_ways(roads=[[(-700.0, 80.0), (700.0, 80.0)]]))[0]
        back.append(80.0 - lm["z_m"])
    assert back[0] == 80.0 and back[1] < 45.0, "beside the road, not off it at the burg's own point: %s" % back


def test_no_house_stands_in_a_river_too_narrow_for_a_vertex():
    foot, land, height = flat_world()
    ground = _ways(rivers=[([(-700.0, 9.0), (700.0, 11.0)], 8.0)])
    rows = place(burg(), ROAD_RULES, TYPES, foot, land, height, K, VW, VH, ground=ground)
    assert len(rows) > 20
    for r in rows:
        assert ground.clear(*_rect(r, TYPES), {taken_ground.RIVER: 1.0}), f"{r['type']} stands in the river"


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


def test_a_site_reads_the_ground_vertex_by_vertex():
    rng = np.random.default_rng(3)
    foot, land, _ = flat_world()
    land[rng.random(land.shape) < 0.02] = 0.0
    height = (rng.random(land.shape) * 14.0).astype(np.float32)
    for cx, cy in ((CENTRE, CENTRE), (2.5, 60.0)):   # one by the map's corner
        site = bake_houses._Site(foot, land, height, cx, cy, 200.0, 25.0, RULES, VW, VH)
        good = site.built_on(0.2)
        want = [[foot[y, x] >= 0.2 and bake_houses._dry(land, x, y, VW, VH, 25.0)
                 and bake_houses._slope(height, x, y, VW, VH) <= RULES["house_max_slope"]
                 for x in range(site.x0, site.x1)] for y in range(site.y0, site.y1)]
        assert good.tolist() == [[bool(v) for v in row] for row in want]
        if cx == CENTRE:
            assert 0.05 < good.mean() < 0.95
