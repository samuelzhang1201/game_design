"""The woods' bake (tools/map3d/bake_trees.py) over the BUILT pack: no clump
in the water, on a road, in a settlement or up a cliff. Those are skipped where the
pack has no build."""
import csv
import json
import os

import numpy as np
import pytest

import bake_trees
import data_index
import taken_ground
from packs import default_pack, map3d_dir

BAKE = os.path.join(map3d_dir(default_pack()), "bake")


def _load():
    if not os.path.exists(os.path.join(BAKE, "trees.bin")):
        pytest.skip("no built pack (tools/map3d/build_pack.sh, then bake_trees.py)")
    rows = np.fromfile(os.path.join(BAKE, "trees.bin"), dtype=np.float32).reshape(-1, 6)
    world = json.load(open(os.path.join(BAKE, "world.json")))
    return rows, world


def test_a_gardens_trees_stand_in_its_back_corners_inside_its_walls():
    types = {"garden": {"width_m": 18.0, "depth_m": 14.0, "footprint_m": 18.0}}
    rules = {"garden_trees": 2, "garden_tree_in_m": 2.5}
    rows = [{"type": "garden", "x_m": "100.0", "z_m": "200.0", "yaw_deg": "0.0"}, {"type": "smithy", "x_m": "0", "z_m": "0", "yaw_deg": "0"}]
    assert bake_trees.garden_spots(rows, types, rules).tolist() == [[93.5, 195.5], [106.5, 195.5]], "behind its middle, a yaw of 0 facing +z"
    turned = bake_trees.garden_spots([dict(rows[0], yaw_deg="90.0")], types, dict(rules, garden_trees=4))
    assert len(turned) == 4 and np.allclose(sorted(turned.tolist()), [[95.5, 193.5], [95.5, 206.5], [104.5, 193.5], [104.5, 206.5]])
    assert bake_trees.garden_spots(rows[1:], types, rules).shape == (0, 2)


def test_every_clump_stands_on_land():
    rows, world = _load()
    rules, _ = bake_trees.load_rules()
    low = rows[:, 1] < world["sea_y"] + rules["min_above_sea_m"] - 0.5
    assert not low.any(), "%d clumps at or under the water line, first at %s" % (low.sum(), rows[low][:1])


def test_no_clump_stands_on_a_road_a_river_or_among_the_houses():
    rows, world = _load()
    rules, _ = bake_trees.load_rules()
    ground = taken_ground.TakenGround()
    rivers = json.load(open(os.path.join(BAKE, "rivers.json")))["rivers"]
    taken_ground.add_ways(ground, taken_ground.drawn_routes(
        os.path.join(bake_trees.ROOT, "data", "maps", default_pack(), "geography", "routes.csv"),
        world["pack_origin"], world["m_per_px"], data_index.balance()), rivers)
    types = bake_trees.house_types()
    with open(os.path.join(BAKE, "houses.csv")) as f:
        houses = list(csv.DictReader(f))
    for r in houses:
        taken_ground.add_building(ground, r, types)
    # a walled garden's own trees stand inside it: they are not strays among the houses (one at the
    # water's line is left out, as any tree there is)
    plot = bake_trees.garden_spots(houses, types, rules)
    own = np.zeros(len(rows), bool)
    for x, z in plot:
        own |= (np.abs(rows[:, 0] - x) < 0.05) & (np.abs(rows[:, 2] - z) < 0.05)
    assert 0.9 * len(plot) <= own.sum() <= len(plot), "the gardens have their trees"
    by = {s["kind"]: s["habit"] for s in bake_trees.load_species()}
    habit = np.array([by[int(k)] for k in rows[:, 5]])
    # a garden's tree, behind its wall, may stand as near a road as a hedge's tree does
    hedged = np.isin(habit, (bake_trees.HABITS["hedge"], bake_trees.HABITS["hedgerow"])) | own
    bank = habit == bake_trees.HABITS["bank"]
    assert (habit[own] == bake_trees.HABITS["garden"]).all() and (habit == bake_trees.HABITS["garden"]).sum() == own.sum(), \
        "a garden's trees are of the garden's habit, and nothing else is"
    for kind, wood, hedge in ((taken_ground.ROAD, "road_clear_m", "hedge_road_clear_m"),
                              (taken_ground.BUILDING, "house_clear_m", "hedge_house_clear_m"),
                              (taken_ground.RIVER, "river_clear_m", None)):
        d = ground.distances(kind, rows[:, [0, 2]], rules[wood])
        bad = ~hedged & ~(bank & (kind == taken_ground.RIVER)) & (d < rules[wood] - 0.05)
        if hedge:
            bad |= hedged & (d < rules[hedge] - 0.05)
        if kind == taken_ground.BUILDING:
            bad &= ~own
        assert not bad.any(), "%d clumps on a %s" % (bad.sum(), kind)
    assert (ground.distances(taken_ground.RIVER, rows[:, [0, 2]], 1.0) > 0.0).all(), "none in the water"


def test_a_clump_draws_from_its_own_place():
    """A clump lost in one place changes nothing about the others: neither
    what they draw, nor the slow noise their species comes from."""
    rng = np.random.default_rng(8)
    x, z = rng.uniform(0, 9000, 500), rng.uniform(0, 9000, 500)
    whole, less = bake_trees.own(3, x, z), bake_trees.own(3, x[1:], z[1:])
    assert np.array_equal(whole[1:], less)
    assert np.array_equal(bake_trees.noise_at(3, x, z, 700.0)[1:], bake_trees.noise_at(3, x[1:], z[1:], 700.0))
    assert 0.4 < whole.mean() < 0.6 and len(np.unique(whole)) == 500


def test_kinds_are_known():
    # the kind column is a species of data/screens/map3d/map3d_tree_species.csv
    rows, _ = _load()
    assert set(np.unique(rows[:, 5]).astype(int)) <= {s["kind"] for s in bake_trees.load_species()}


def test_bankside_rows_stand_off_the_water_on_both_banks():
    # a straight river along x at z = 500 m, 40 m wide, every offer kept
    rules = {"riparian_spacing_m": 20.0, "riparian_gap_m": 18.0, "riparian_band_m": 14.0,
             "riparian_chance": 1.0}
    ok = np.ones((60, 60), bool)
    run = np.ones((60, 60), np.float32)
    course = ([(100.0, 500.0), (1000.0, 500.0)], np.array([40.0, 40.0]))
    xz = bake_trees.riparian([course], ok, run, 1, rules, 20.0)
    off = np.abs(xz[:, 1] - 500.0)
    assert len(xz) == 2 * 45, len(xz)                            # 900 m / 20 m, each bank
    assert off.min() >= 20.0 + 18.0 - 1e-6 and off.max() <= 20.0 + 18.0 + 14.0 + 1e-6
    assert (xz[:, 1] > 500.0).sum() == (xz[:, 1] < 500.0).sum()  # both banks alike


def test_bankside_rows_skip_forbidden_ground():
    rules = {"riparian_spacing_m": 20.0, "riparian_gap_m": 18.0, "riparian_band_m": 14.0,
             "riparian_chance": 1.0}
    ok = np.zeros((60, 60), bool)
    run = np.ones((60, 60), np.float32)
    course = ([(100.0, 500.0), (1000.0, 500.0)], np.array([40.0, 40.0]))
    assert len(bake_trees.riparian([course], ok, run, 1, rules, 20.0)) == 0


def test_the_poisson_set_keeps_its_spacing_and_is_the_same_every_run():
    # Not too dense: a blue-noise set, no two clumps nearer than r
    a = bake_trees.poisson_disk(600.0, 400.0, 25.0, np.random.default_rng(5), 4)
    b = bake_trees.poisson_disk(600.0, 400.0, 25.0, np.random.default_rng(5), 4)
    assert np.array_equal(a, b), "seeded: the same call plants the same set"
    d = np.hypot(a[:, None, 0] - a[None, :, 0], a[:, None, 1] - a[None, :, 1])
    np.fill_diagonal(d, np.inf)
    assert d.min() >= 25.0 - 1e-3, d.min()
    assert (a[:, 0] >= 0).all() and (a[:, 0] < 600).all() and (a[:, 1] >= 0).all() and (a[:, 1] < 400).all()
    # near the densest packing (~0.7 / r^2): 240 000 m^2 / 625 m^2 * 0.5 at the least
    assert len(a) > 0.5 * 600 * 400 / 625, len(a)
    assert not np.array_equal(a, bake_trees.poisson_disk(600.0, 400.0, 25.0, np.random.default_rng(6), 4))


def _species_rows():
    return bake_trees.load_species()


def test_species_follow_the_ground():
    # Not one species everywhere: the species by the ground under a clump
    sp = _species_rows()
    names = {s["kind"]: s["name"] for s in sp}
    rules, _ = bake_trees.load_rules()
    n = 400
    rng = np.random.default_rng(3)
    x, z = rng.random(n) * 20000.0, rng.random(n) * 20000.0
    wood = np.zeros(n, np.int32)

    def pick(biome, h, habit=wood):
        shares = np.zeros((n, 16), np.float32)
        shares[:, biome - 1] = 1.0
        k = bake_trees.pick_species(sp, habit, shares, np.full(n, h), x, z, rules, 11)
        return [names[int(i)] for i in k]

    taiga_high = pick(9, 0.8)
    assert taiga_high.count("spruce") > n * 0.6, "spruce holds the taiga toward the tree line"
    lowland = pick(6, 0.1)
    mix = {s: lowland.count(s) for s in set(lowland)}
    assert len([s for s in ("oak", "beech", "lime", "hornbeam") if mix.get(s, 0) > n * 0.03]) >= 3, mix
    assert not ({"spruce", "pine"} & set(lowland)), "no conifers in the deciduous lowland"
    wet = pick(12, 0.05)
    assert wet.count("birch") > n * 0.5, "birch carr in the wetland"
    bank = pick(6, 0.1, np.full(n, bake_trees.HABITS["bank"]))
    assert set(bank) <= {"bankside", "willow"} and "bankside" in bank
    hedge = pick(6, 0.1, np.full(n, bake_trees.HABITS["hedge"]))
    assert set(hedge) <= {"hedge_hornbeam", "hedge_oak", "poplar", "hedge_bush"}
    # the same call is the same pick
    assert pick(6, 0.1) == lowland


def test_waiting_species_are_never_planted():
    rows, _ = _load()
    enabled = {s["kind"] for s in bake_trees.load_species() if s["enabled"]}
    assert set(np.unique(rows[:, 5]).astype(int)) <= enabled


def test_lone_clumps_gather_into_patches():
    """lone_chance: lone clumps on open land keep to
    parkland patches of a slow noise, lone_gain times as dense there, the
    land between them left open; lone_gain 0 is an even scatter."""
    rules = {"lone_chance": 0.04, "lone_gain": 2.5, "lone_wave_m": 700.0,
             "lone_cut": 0.55, "lone_soft": 0.15}
    open_land = np.ones((120, 160), np.float32)
    c = bake_trees.lone_chance(rules, open_land, 160, 120, 20.0)
    assert c.max() <= 0.04 * 2.5 + 1e-6
    assert (c == 0).mean() > 0.3, "open pasture between the patches"
    assert (c > 0.09).any(), "dense parkland in the patches"
    even = bake_trees.lone_chance(dict(rules, lone_gain=0.0), open_land, 160, 120, 20.0)
    assert np.allclose(even, 0.04)


def test_a_hedge_row_runs_evenly_along_its_line():
    """hedge_line_points: one clump
    every `spacing` metres ON a straight hedge line (the zero of a signed
    distance), turned along it."""
    vm, sp = 20.0, 10.0
    sd = np.zeros((30, 40, 1), np.float32)
    sd[..., 0] = (np.arange(30)[:, None] - 14.5) * vm   # a line along x at row 14.5
    x, z, yaw = bake_trees.hedge_line_points(sd, vm, sp, 1)
    assert len(x) > 0.9 * (39 * vm / sp), len(x)
    assert np.allclose(z, 14.5 * vm, atol=0.5)
    gaps = np.diff(np.sort(x))
    assert np.allclose(gaps, sp, atol=0.5), gaps.min()
    assert np.allclose(np.abs(np.cos(yaw)), 1.0, atol=1e-3)   # local x along the line


def test_a_line_a_lower_level_draws_is_kept_once():
    vm, sp = 20.0, 10.0
    one = (np.arange(30)[:, None] - 14.5) * vm * np.ones((1, 40))
    sd = np.stack([one, one], axis=-1).astype(np.float32)   # both levels end on the same line
    x, _, _ = bake_trees.hedge_line_points(sd, vm, sp, 1)
    single, _, _ = bake_trees.hedge_line_points(sd[..., :1], vm, sp, 1)
    assert len(x) == len(single)


def test_a_lane_is_hedged_on_both_verges():
    x, z, yaw = bake_trees.lane_points([[(0.0, 0.0), (200.0, 0.0)]], 10.0, 24.0, 1)
    assert set(np.round(z).astype(int)) == {-24, 24}
    assert np.allclose(np.abs(np.cos(yaw)), 1.0, atol=1e-6)
