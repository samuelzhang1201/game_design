extends GutTest
const Fixture := preload("res://tests/map3d/piece_fixture.gd")
const SuiteData := preload("res://tests/suite_data.gd")
## A group's figures do not march in lock-step: each
## starts its clip at a hashed phase and makes up what it is off its place in a hashed
## time of its own (Map3DMarchMen). No timers: everything is hashed from regiment id +
## figure index, reproducible, and inside the balance ranges.

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.repo()


func _anim() -> AnimationPlayer:
	var anim := AnimationPlayer.new()
	var lib := AnimationLibrary.new()
	for name in ["MARCH", "STANDBY"]:
		var a := Animation.new()
		a.length = 2.0
		a.loop_mode = Animation.LOOP_LINEAR
		lib.add_animation(name, a)
	anim.add_animation_library("", lib)
	add_child_autofree(anim)
	return anim


func test_phase_hashed_in_range_and_stable() -> void:
	var seen := {}
	for i in 9:
		var p := Map3DMarchLag.phase("reg_a", i)
		assert_eq(p, Map3DMarchLag.phase("reg_a", i), "stable")
		assert_true(p >= 0.0 and p < 1.0, "in [0,1)")
		seen[p] = true
	assert_gte(seen.size(), 6, "the figures do not share one phase")


## Distinct is not enough: String.hash gives figure 0..8 of a real regiment code
## consecutive hashes, phases 0.1736..0.1744 — one phase in all but name. Nine
## figures' shares must SPREAD over the unit range.
func test_hashed_shares_spread_over_the_range() -> void:
	for code: String in ["kelvarn_10th_rothbridbu_regiment_foot", "reg_a"]:
		var phases: Array = range(9).map(func(i: int) -> float: return Map3DMarchLag.phase(code, i))
		assert_gte(phases.max() - phases.min(), 0.5, code + ": phases spread")
		var statures: Array = range(9).map(func(i: int) -> float: return Map3DMarchLag.stature(code, i, 0.06))
		assert_gte(statures.max() - statures.min(), 0.06, code + ": statures spread")


func test_play_march_starts_now_at_its_phase() -> void:
	var anims: Array = [_anim(), _anim(), _anim()]
	Map3DAnimator.act(anims, "MARCH", 0.0, "reg_a")
	for i in 3:
		var anim: AnimationPlayer = anims[i]
		assert_eq(anim.current_animation, "MARCH", "no waiting on a timer")
		assert_almost_eq(anim.current_animation_position, Map3DMarchLag.phase("reg_a", i) * 2.0, 0.001)


## An exact-pace arm marches out of step WITHOUT a slipping foot:
## each figure has its own stature 1 +/- spread,
## hashed, and plays the piece's rate over it — a taller man's longer stride
## at a slower cadence covers the same ground.
func test_stature_hashed_in_range_and_stable() -> void:
	var seen := {}
	for i in 9:
		var s := Map3DMarchLag.stature("reg_a", i, 0.06)
		assert_eq(s, Map3DMarchLag.stature("reg_a", i, 0.06), "stable")
		assert_true(s >= 0.94 and s <= 1.06, "within the spread")
		seen[s] = true
	assert_gte(seen.size(), 6, "the figures are not one height")
	assert_eq(Map3DMarchLag.stature("reg_a", 3, 0.0), 1.0, "no spread, one height")


## By hand: the piece's true rate 5.0; figures of statures 0.9 / 1.0 / 1.25
## play 5.556 / 5.0 / 4.0 — rate x stature is 5.0 for each, so every foot keeps
## the ground.
func test_an_exact_figure_plays_the_rate_over_its_stature() -> void:
	var node := Node3D.new()
	node.scale = Vector3.ONE * 10.0
	var anims: Array = []
	for i in 3:
		var a := AnimationPlayer.new()
		node.add_child(a)
		anims.append(a)
	var piece := Fixture.piece(node, anims)
	piece.build.clip_s = 2.0
	piece.build.stride_m = 4.0
	piece.build.statures = [0.9, 1.0, 1.25]
	Map3DUnitRig.keep_pace(repo, piece, Map3DDayMarch.new(Vector2.ZERO, Vector2(800.0, 0.0)), 0.1, 1, "R1")
	assert_almost_eq((anims[0] as AnimationPlayer).speed_scale, 5.0 / 0.9, 0.0001)
	assert_almost_eq((anims[1] as AnimationPlayer).speed_scale, 5.0, 0.0001)
	assert_almost_eq((anims[2] as AnimationPlayer).speed_scale, 4.0, 0.0001)
	node.free()


## The infantry's piece stands its figures at their statures, and keeps them.
func test_an_exact_regiment_stands_its_figures_at_their_statures() -> void:
	var reg: Unit = null
	var all := ArmySystem.roster(repo, null)
	for c: String in all:
		if Units.piece_of(repo, all[c]) == "infantry":
			reg = all[c]
			break
	assert_not_null(reg, "the suite has an infantry regiment")
	var built := Map3DFormation.of_regiment(repo, reg,
		3, 1.0)
	var spread := repo.bal("map3d_march_stature_spread")
	var figs: Array = built.build.figs
	for i in figs.size():
		var s := Map3DMarchLag.stature(reg.regiment_code, i, spread)
		assert_almost_eq((figs[i] as Node3D).scale.x, s, 0.0001)
		assert_almost_eq(float(built.build.statures[i]), s, 0.0001)
	built.build.node.free()


func test_tau_in_the_balance_range() -> void:
	var a := repo.bal("map3d_march_lag_min_s")
	var b := repo.bal("map3d_march_lag_max_s")
	for i in 9:
		assert_between(Map3DMarchLag.tau("reg_a", i, a, b), a, b)


func test_blended_play_still_seeks_march_phase() -> void:
	var anims: Array = [_anim(), _anim()]
	Map3DAnimator.act(anims, "MARCH", 0.2, "reg_a")
	for i in 2:
		var anim: AnimationPlayer = anims[i]
		assert_almost_eq(anim.current_animation_position, Map3DMarchLag.phase("reg_a", i) * 2.0, 0.001)


## Battle bodies are lone figures, index 0 under their own code: a looped strike
## must still start each at its own hashed share of the clip, not every one at
## frame 0.
func test_lone_bodies_start_a_loop_at_their_own_phase() -> void:
	var seen := {}
	for slot in 6:
		var anim := _anim()
		var code := "reg_a:%d" % slot
		Map3DAnimator.act([anim], "STANDBY", 0.0, code)
		var want := Map3DMarchLag.unit("%s|STANDBY|0" % code) * 2.0
		assert_almost_eq(anim.current_animation_position, want, 0.001)
		seen[snappedf(want, 0.01)] = true
	assert_gte(seen.size(), 5, "the bodies do not share one start")


## At rest every figure plays 1 +/- map3d_unit_rest_desync_pace, hashed; a
## duelling figure keeps 1 for its pair's timing.
func test_standing_figures_play_their_own_rate() -> void:
	var spread := repo.bal("map3d_unit_rest_desync_pace")
	assert_gt(spread, 0.0)
	var node := Node3D.new()
	add_child_autofree(node)
	var anims: Array = []
	for i in 8:
		var a := AnimationPlayer.new()
		node.add_child(a)
		anims.append(a)
	(anims[7] as AnimationPlayer).set_meta("duel", {})
	var piece := Fixture.piece(node, anims)
	piece.build.clip_s = 2.0
	piece.build.stride_m = 4.0
	Map3DUnitRig.keep_pace(repo, piece, Map3DDayMarch.new(), 0.5, 1, "R1")
	var rates := {}
	for i in 7:
		var r := (anims[i] as AnimationPlayer).speed_scale
		assert_almost_eq(r, Map3DMarchLag.rest_rate("R1", i, spread), 0.00001)
		assert_between(r, 1.0 - spread, 1.0 + spread)
		rates[r] = true
	assert_gte(rates.size(), 5, "the figures do not share one rate")
	assert_eq((anims[7] as AnimationPlayer).speed_scale, 1.0, "a duellist keeps 1")
	assert_eq(Map3DMarchLag.rest_rate("R1", 3, 0.0), 1.0, "no spread, rate 1")
