extends GutTest
## The front ranks' blows on the map (Map3DDuelDriver): the men of a fight pair where their blows
## reach, take turns in their places, strike and reply meet, a pause freezes them, and a man with
## nobody to fight keeps his piece's own action.

const Fixture := preload("res://tests/map3d/piece_fixture.gd")
const ART := {"duel": "STRIKE:ATTACK;SLASH|BLOCK:BLOCK|HIT:HIT|DEATH:DEATH",
	"contact": "ATTACK:0.4;SLASH:0.35;BLOCK:0.25;HIT:0.1"}
const TUNE_DATA := {"steal": 0.0, "double": 0.0, "hit": 0.0, "rest_min": 0.2, "rest_max": 0.2,
	"chain_lo": 0.1, "chain_hi": 0.2, "open_max": 0.0,
	"hitstop": 0.0, "near_m": 1000.0}
## TUNE_DATA with the game's map3d_animation.csv rows (which clip a step, a halt and a fall play).
var TUNE: Dictionary = TUNE_DATA.merged({"rows": preload("res://tests/suite_data.gd").repo().map3d_animation})
const DT := 0.05


func _anim() -> AnimationPlayer:
	var anim := AnimationPlayer.new()
	var lib := AnimationLibrary.new()
	for spec: Array in [["GARRISON", 1.0, Animation.LOOP_LINEAR], ["MARCH", 1.1, Animation.LOOP_LINEAR], ["ATTACK", 1.0, Animation.LOOP_NONE],
			["SLASH", 1.0, Animation.LOOP_NONE], ["BLOCK", 0.8, Animation.LOOP_NONE], ["HIT", 0.8, Animation.LOOP_NONE]]:
		var clip := Animation.new()
		clip.length = spec[1]
		clip.loop_mode = spec[2]
		lib.add_animation(spec[0], clip)
	anim.add_animation_library("", lib)
	add_child_autofree(anim)
	return anim


func _fig(code: String, slot: int, xz: Vector2) -> Map3DDuellist:
	return Fixture.duellist(code, slot, xz, ART, Fixture.figure(null, [_anim()]))


## The figure piece of a duel record.
func _child(f: Map3DDuellist) -> Map3DPiece:
	return f.child


func _battle(a: Array, b: Array) -> Array[Map3DDuelPairing.Fight]:
	return Fixture.fights(a, b)


func test_two_fronts_pair_in_their_places() -> void:
	var a := [_fig("A", 0, Vector2(0, 10))]
	var b := [_fig("B", 0, Vector2(0, -10))]
	var driver := Map3DDuelDriver.new()
	driver.run([], DT, true, TUNE)
	assert_false(driver.is_duelling(a[0].anim), "no duel while the kernel has them in no fight")
	var stood := Map3DPiece.Stand.new(Vector2(0, 10), 0.5)
	_child(a[0]).figure.at = stood
	for i in 60:
		driver.run(_battle(a, b), DT, true, TUNE)
	assert_true(driver.is_duelling(a[0].anim) and driver.is_duelling(b[0].anim))
	assert_true(is_same(_child(a[0]).figure.at, stood), "nobody steps or turns: the duel moves no figure")
	assert_false(_child(a[0]).figure.walking)


func test_the_strike_and_reply_meet() -> void:
	var a := [_fig("A", 0, Vector2(0, 10))]
	var b := [_fig("B", 0, Vector2(0, -10))]
	var driver := Map3DDuelDriver.new()
	var turn := Map3DDuel.turn("A:0|B:0", 0, 2, 1, 0.0, 0.0, 0.0)
	var strike: String = ["ATTACK", "SLASH"][int(turn["strike"])]
	var share := 0.4 if strike == "ATTACK" else 0.35
	var timing := Map3DDuel.timing(1.0, share, 0.8, 0.25)
	var t := 0.0
	var reply_seen := -1.0
	var strike_seen := -1.0
	while t < 1.0:
		driver.run(_battle(a, b), DT, true, TUNE)
		t += DT
		var sa: AnimationPlayer = a[0].anim
		var sb: AnimationPlayer = b[0].anim
		if strike_seen < 0.0 and sa.current_animation == strike:
			strike_seen = t
			assert_almost_eq(sa.current_animation_position, t - float(timing["strike_at"]), 0.001, "the strike starts on time")
		if reply_seen < 0.0 and sb.current_animation == "BLOCK":
			reply_seen = t
			assert_almost_eq(sb.current_animation_position, t - float(timing["reply_at"]), 0.001, "the block starts on time")
	assert_gt(strike_seen, 0.0, "a strikes first")
	assert_gt(reply_seen, 0.0, "b blocks")
	assert_almost_eq(reply_seen - strike_seen, float(timing["reply_at"]) - float(timing["strike_at"]), DT + 0.0001)


func test_pause_freezes_and_resumes_in_step() -> void:
	var a := [_fig("A", 0, Vector2(0, 10))]
	var b := [_fig("B", 0, Vector2(0, -10))]
	var driver := Map3DDuelDriver.new()
	driver.run(_battle(a, b), DT, true, TUNE)
	driver.run(_battle(a, b), DT, true, TUNE)
	var before := driver.pair_time("A:0|B:0")
	for i in 40:
		driver.run(_battle(a, b), DT, false, TUNE)
	assert_almost_eq(driver.pair_time("A:0|B:0"), before, 0.0001, "a paused duel's clock does not move")
	assert_eq(a[0].anim.speed_scale, 0.0, "nor do its figures")
	assert_eq(b[0].anim.speed_scale, 0.0)
	driver.run(_battle(a, b), DT, true, TUNE)
	assert_almost_eq(driver.pair_time("A:0|B:0"), before + DT, 0.0001)
	assert_eq(a[0].anim.speed_scale, 1.0, "resumed")
	assert_eq(b[0].anim.speed_scale, 1.0)


func test_the_duel_keeps_real_time_whatever_the_clock() -> void:
	var driver := Map3DDuelDriver.new()
	var a := [_fig("A", 0, Vector2(0, 10))]
	var b := [_fig("B", 0, Vector2(0, -10))]
	driver.run(_battle(a, b), DT, true, TUNE)
	assert_almost_eq(driver.pair_time("A:0|B:0"), DT, 0.0001, "run takes real seconds; the clock's speed never reaches it")


func test_an_unpaired_front_figure_keeps_its_own_action() -> void:
	# no one fights air: 3 v 1, the two left over stand ready as their block does
	var a := [_fig("A", 0, Vector2(-10, 10)), _fig("A", 1, Vector2(0, 10)), _fig("A", 2, Vector2(10, 10))]
	var b := [_fig("B", 0, Vector2(0, -10))]
	var driver := Map3DDuelDriver.new()
	driver.run(_battle(a, b), DT, true, TUNE)
	assert_eq(driver.paired_slots("A"), [1], "the nearest pairs")
	assert_false(driver.is_duelling(a[0].anim) or driver.is_duelling(a[2].anim), "the others are not taken from their piece")


func test_a_man_takes_a_fallen_neighbours_foe() -> void:
	var a := [_fig("A", 0, Vector2(0, 10)), _fig("A", 1, Vector2(5, 10))]
	var b := [_fig("B", 0, Vector2(0, -10))]
	var driver := Map3DDuelDriver.new()
	driver.run(_battle(a, b), DT, true, TUNE)
	assert_eq(driver.paired_slots("A"), [0])
	a.remove_at(0)  # its duellist fell
	driver.run(_battle(a, b), DT, true, TUNE)
	assert_eq(driver.paired_slots("A"), [1], "the next nearest pairs with the foe")
	assert_true(driver.is_duelling(a[0].anim) and driver.is_duelling(b[0].anim))


## A pair fights only where a blow lands: `REACH` strikes 1 model metre ahead (a figure of these is
## 2 model metres high and drawn at half that), a foe's rest box is 0.25 drawn metres deep each way.
const REACH := {"duel": "STRIKE:ATTACK;SLASH|BLOCK:BLOCK|HIT:HIT|DEATH:DEATH",
	"contact": "ATTACK:0.4;SLASH:0.35;BLOCK:0.25;HIT:0.1", "reach": "ATTACK:0,1.0;SLASH:0,3.0"}


func _reacher(code: String, xz: Vector2, yaw: float, art := REACH) -> Map3DDuellist:
	var f := _fig(code, 0, xz)
	f.art = art
	f.yaw = yaw
	_child(f).build.height_m = 2.0
	_child(f).build.extent = Vector2(0.5, 0.5)
	return f


func test_only_men_within_a_blows_reach_fight() -> void:
	var a := [_reacher("A", Vector2.ZERO, 0.0)]  # yaw 0 looks down -Z
	for row: Array in [[Vector2(0, -0.6), PI, ["ATTACK"]], [Vector2(0, -1.5), PI, ["SLASH"]], [Vector2(0, -3.0), PI, []],
			[Vector2(0, 1.5), 0.0, []], [Vector2(0.6, -1.5), PI, []]]:
		var b := [_reacher("B", row[0], row[1])]
		assert_eq(Map3DDuel.strikes_from(a[0], b[0]), row[2], "at %s" % row[0])
	var driver := Map3DDuelDriver.new()
	driver.run(_battle(a, [_reacher("B", Vector2(0, -3.0), PI)]), DT, true, TUNE)
	assert_false(driver.is_duelling(a[0].anim), "a foe out of every blow's reach is nobody's pair")


func test_one_whose_blows_fall_short_only_answers() -> void:
	var short := REACH.duplicate()
	short["reach"] = "ATTACK:0,0.2;SLASH:0,0.2"
	var a := [_reacher("A", Vector2.ZERO, 0.0, short)]
	var b := [_reacher("B", Vector2(0, -1.5), PI)]
	var driver := Map3DDuelDriver.new()
	for i in 120:
		driver.run(_battle(a, b), DT, true, TUNE)
		var turn := driver._pairs["A:0|B:0"].current
		assert_eq(turn.striker.key, "B:0", "only the one who reaches strikes")
		assert_eq(turn.strike, "SLASH", "and only with the blow that lands")
	assert_gt(driver._pairs["A:0|B:0"].n, 2, "turn after turn")


## A storm's stormers and an arm with no duel strike with no foe of their own (Fight.loose).
func test_a_loose_figure_strikes_on_its_own_and_is_handed_back() -> void:
	var f := _fig("A", 0, Vector2.ZERO)
	var driver := Map3DDuelDriver.new()
	driver.run(Fixture.fights([], [], [f]), DT, true, TUNE)
	assert_true(driver.is_duelling(f.anim))
	assert_eq(f.anim.current_animation, "ATTACK")
	driver.run(Fixture.fights([], [], [f]), DT, false, TUNE)
	assert_eq(f.anim.speed_scale, 0.0, "a stopped clock stops him")
	driver.run([], DT, true, TUNE)
	assert_false(driver.is_duelling(f.anim), "the kernel has him in no fight: his piece's own action")
	assert_eq(f.anim.current_animation, "GARRISON")


func test_a_rebuilt_figure_is_claimed_again() -> void:
	var a := [_fig("A", 0, Vector2(0, 10))]
	var b := [_fig("B", 0, Vector2(0, -10))]
	var driver := Map3DDuelDriver.new()
	driver.run(_battle(a, b), DT, true, TUNE)
	var rebuilt := [_fig("A", 0, Vector2(0, 10))]  # the same slot, a new node (its piece was built again)
	driver.run(_battle(rebuilt, b), DT, true, TUNE)
	assert_true(driver.is_duelling(rebuilt[0].anim), "the new figure takes over the pair")
	for i in 30:
		driver.run(_battle(rebuilt, b), DT, true, TUNE)
	assert_ne(rebuilt[0].anim.current_animation, "", "and plays its turns")


func test_a_man_with_no_foe_is_handed_back_at_once() -> void:
	var a := [_fig("A", 0, Vector2(0, 10))]
	var b := [_fig("B", 0, Vector2(0, -10))]
	var driver := Map3DDuelDriver.new()
	driver.run(_battle(a, b), DT, true, TUNE)
	driver.run(_battle(a, []), DT, true, TUNE)
	assert_false(driver.is_duelling(a[0].anim))
	assert_eq(a[0].anim.current_animation, "GARRISON", "a piece with no action stands its guard")
	assert_eq(a[0].anim.speed_scale, 1.0)


func test_a_front_does_not_open_in_unison() -> void:
	var a: Array = []
	var b: Array = []
	for i in 8:
		a.append(_fig("A", i, Vector2(i * 5.0, 10)))
		b.append(_fig("B", i, Vector2(i * 5.0, -10)))
	var driver := Map3DDuelDriver.new()
	var first: Dictionary = {}
	var tune := TUNE.duplicate()
	tune["open_max"] = 1.2
	for frame in 60:
		driver.run(_battle(a, b), DT, true, tune)
		for f: Map3DDuellist in a + b:
			var anim: AnimationPlayer = f.anim
			if not first.has(f.key) and anim.current_animation in ["ATTACK", "SLASH"]:
				first[f.key] = frame
	var frames: Dictionary = {}
	for k: String in first:
		frames[first[k]] = true
	assert_gt(frames.size(), 3, "eight pairs open on different frames, not one")


func test_losing_one_figure_keeps_the_other_pairs_running() -> void:
	var a: Array = []
	var b: Array = []
	for i in 5:
		a.append(_fig("A", i, Vector2(i * 5.0, 10)))
		b.append(_fig("B", i, Vector2(i * 5.0, -10)))
	var driver := Map3DDuelDriver.new()
	for frame in 10:
		driver.run(_battle(a, b), DT, true, TUNE)
	var before := driver.pair_time("A:4|B:4")
	a.remove_at(1)
	driver.run(_battle(a, b), DT, true, TUNE)
	assert_almost_eq(driver.pair_time("A:4|B:4"), before + DT, 0.0001, "an untouched pair keeps its exchange")
	assert_true(driver.is_duelling(a[0].anim), "A:0 still duels B:0")
	assert_false(1 in driver.paired_slots("B"), "B:1 lost its partner")
	assert_false(driver.is_duelling(b[1].anim), "and stands ready with its block")


func test_whether_a_figure_duels_is_worked_out_once() -> void:
	var f := _fig("A", 0, Vector2.ZERO)
	assert_true(Map3DDuelDriver.can_duel(f.child, ART, f.anim))
	f.anim.get_animation_library("").remove_animation("BLOCK")
	assert_true(Map3DDuelDriver.can_duel(f.child, ART, f.anim), "cached on the figure, not parsed every frame")
	var other := _fig("A", 1, Vector2.ZERO)
	other.anim.get_animation_library("").remove_animation("BLOCK")
	assert_false(Map3DDuelDriver.can_duel(other.child, ART, other.anim))


func test_a_freed_figure_releases_its_partner() -> void:
	var a := [_fig("A", 0, Vector2(0, 10))]
	var b := [_fig("B", 0, Vector2(0, -10))]
	var driver := Map3DDuelDriver.new()
	driver.run(_battle(a, b), DT, true, TUNE)
	a[0].anim.free()
	driver.run(_battle([], b), DT, true, TUNE)
	assert_false(driver.is_duelling(b[0].anim), "the survivor is handed back")
	assert_eq(b[0].anim.current_animation, "GARRISON")


func test_a_zero_length_turn_still_ends_the_frame() -> void:
	var a := [_fig("A", 0, Vector2(0, 10))]
	var b := [_fig("B", 0, Vector2(0, -10))]
	for f: Map3DDuellist in a + b:
		for clip: String in ["ATTACK", "SLASH", "BLOCK", "HIT"]:
			f.anim.get_animation(clip).length = 0.0
	var tune := TUNE.duplicate()
	tune["rest_min"] = 0.0
	tune["rest_max"] = 0.0
	var driver := Map3DDuelDriver.new()
	driver.run(_battle(a, b), 1.0, true, tune)
	assert_true(driver.is_duelling(a[0].anim), "it returned")


## Stepping up into a fallen man's place.
## The infantry's own numbers: MARCH 1.1 s a loop walks stride 1.4838 model m.
const CLIP_S := 1.1
const STRIDE := 1.4838


func test_the_step_rate_is_its_ground_over_its_stride() -> void:
	# 0.05 m in 0.05 s = 1 world m/s; at scale 0.5 that is 2 model m/s; a loop walks
	# 1.4838 m in 1.1 s = 1.348909 m/s; 2 / 1.348909 = 1.482679.
	var ahead := Vector2(0, -0.05)  # yaw 0 faces -Z
	assert_almost_eq(Map3DDuelPace.step_rate(ahead, 0.0, 0.05, 0.5, CLIP_S, STRIDE), 1.482679, 0.00001)
	assert_almost_eq(Map3DDuelPace.step_rate(-ahead, 0.0, 0.05, 0.5, CLIP_S, STRIDE), -1.482679, 0.00001,
		"backing away plays it backwards")
	assert_almost_eq(Map3DDuelPace.step_rate(Vector2(0.05, 0), PI / 2.0, 0.05, 0.5, CLIP_S, STRIDE), -1.482679, 0.00001,
		"yaw pi/2 faces -X, so a step to +X backs away")
	assert_eq(Map3DDuelPace.step_rate(ahead, 0.0, 0.0, 0.5, CLIP_S, STRIDE), 0.0, "no frame, no rate")


func test_a_step_up_lasts_its_paced_seconds() -> void:
	# at scale 0.5 the walk covers 0.5 * 1.4838 / 1.1 = 0.674454 world m/s: 1 m takes 1.482679 s
	assert_almost_eq(Map3DBattleWalk.paced_s(1.0, 0.5, CLIP_S, STRIDE, 1.6), 1.482679, 0.00001)
	assert_eq(Map3DBattleWalk.paced_s(1.0, 0.5, CLIP_S, 0.0, 1.6), 1.6, "no stride: the battle walk's seconds")
	assert_eq(Map3DBattleWalk.paced_s(0.0, 0.5, CLIP_S, STRIDE, 1.6), 1.6, "standing still it only turns")


func test_a_man_stepping_up_marches_at_his_ground_then_takes_his_blocks_action() -> void:
	var child := Fixture.figure(null, [_anim()])
	child.build.clip_s = CLIP_S
	child.build.stride_m = STRIDE
	var piece := Fixture.battle(null, [child])
	piece.clip.action = "GARRISON"
	var anim: AnimationPlayer = child.build.anims[0]
	anim.play("GARRISON")
	child.figure.step_up = true
	child.figure.walking = true
	for i in 3:  # 1 world m/s ahead at scale 0.5
		child.figure.at = Map3DPiece.Stand.new(Vector2(0, 10 - 0.05 * i), 0.0)
		piece.battle.clock = DT * i
		Map3DBattleGroups.pace_walk(TUNE["rows"], piece, child, 0.5)
	assert_eq(anim.current_animation, "MARCH", "he steps, not glides")
	assert_almost_eq(anim.speed_scale, 1.482679, 0.0001, "his feet keep the ground")
	child.figure.walking = false
	Map3DBattleGroups.pace_walk(TUNE["rows"], piece, child, 0.5)
	assert_eq(anim.current_animation, "GARRISON", "arrived, he stands as his block does")
	assert_eq(anim.speed_scale, 1.0)


func test_a_man_in_a_fallen_mans_place_takes_up_his_fight() -> void:
	# the man behind steps into the fallen duellist's slot (Map3DFall.step_up): the pair's turn
	# plays on him, never on the body
	var a := [_fig("A", 0, Vector2(0, 10))]
	var b := [_fig("B", 0, Vector2(0, -10))]
	var driver := Map3DDuelDriver.new()
	driver.run(_battle(a, b), DT, true, TUNE)
	a[0].anim.set_meta("fallen", true)  # the body
	var next := _fig("A", 0, Vector2(0, 10))
	driver.run(_battle([next], b), DT, true, TUNE)
	var turn := driver._pairs["A:0|B:0"].current
	assert_true(is_same(turn.striker.anim, next.anim) or is_same(turn.target.anim, next.anim))
	assert_true(driver.is_duelling(next.anim))
