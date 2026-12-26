extends GutTest
## Every blow lands (Map3DDuelDriver + Map3DImpactBursts): at a
## turn's contact instant the pair freezes, the struck figure stays where it
## stands, one impact is told, and a pooled burst shows. Times are binary-exact
## (1/16 s frames) so the contact lands on a frame: strike ATTACK 1.0 s meets at
## 0.5 s, the reply 0.5 s at its middle (0.25 s in) -> reply_at 0.25, contact_at
## 0.5, end 1.0.

const Fixture := preload("res://tests/map3d/piece_fixture.gd")
static var ART := Fixture.art({"duel": "STRIKE:ATTACK|BLOCK:BLOCK|HIT:HIT|DEATH:DEATH", "contact": "ATTACK:0.5;BLOCK:0.5;HIT:0.5"})
var tune := _tune()
const SuiteData := preload("res://tests/suite_data.gd")
const DT := 0.0625
const KEY := "A:0|B:0"


static func _tune() -> Map3DDuelTune:
	var out := Fixture.duel_tune()
	out.hit = 1.0
	out.rest_min_s = 0.25
	out.rest_max_s = 0.25
	out.hitstop_s = 0.125
	out.impact_at_h = 0.6
	return out


func _anim() -> AnimationPlayer:
	var anim := AnimationPlayer.new()
	var lib := AnimationLibrary.new()
	for spec: Array in [["GARRISON", 1.0, Animation.LOOP_LINEAR], ["ATTACK", 1.0, Animation.LOOP_NONE],
			["BLOCK", 0.5, Animation.LOOP_NONE], ["HIT", 0.5, Animation.LOOP_NONE]]:
		var clip := Animation.new()
		clip.length = spec[1]
		clip.loop_mode = spec[2]
		lib.add_animation(spec[0], clip)
	anim.add_animation_library("", lib)
	add_child_autofree(anim)
	return anim


func _fig(code: String, xz: Vector2) -> Map3DDuellist:
	var f := Fixture.duellist(code, 0, xz, ART, Fixture.figure(null, [_anim()]))
	f.h = 2.0
	return f


func _battle(a: Array, b: Array) -> Array[Map3DDuelPairing.Fight]:
	return Fixture.fights(a, b)


func _speeds(a: Array, b: Array) -> Array:
	return [a[0].anim.speed_scale, b[0].anim.speed_scale]


## Runs until the turn's contact (8 frames: t 0.5); returns that frame's impacts.
func _to_contact(driver: Map3DDuelDriver, a: Array, b: Array, own := _tune()) -> Array[Map3DDuelBout.Blow]:
	for i in 7:
		driver.run(_battle(a, b), DT, true, own)
		assert_eq(driver.take_impacts(), [], "no impact before contact (frame %d)" % i)
	driver.run(_battle(a, b), DT, true, own)
	return driver.take_impacts()


func test_contact_freezes_the_pair() -> void:
	var a := [_fig("A", Vector2(0, 10))]
	var b := [_fig("B", Vector2(0, -10))]
	var driver := Map3DDuelDriver.new()
	_to_contact(driver, a, b)
	assert_eq(_speeds(a, b), [0.0, 0.0], "both freeze at the contact instant")
	assert_almost_eq(driver.pair_time(KEY), 0.5, 0.0001)
	driver.run(_battle(a, b), DT, true, tune)
	assert_eq(_speeds(a, b), [0.0, 0.0], "still held 1/16 s in")
	assert_almost_eq(driver.pair_time(KEY), 0.5, 0.0001, "the turn clock stands with them")
	driver.run(_battle(a, b), DT, true, tune)
	assert_eq(_speeds(a, b), [1.0, 1.0], "the hold is over at hitstop")
	driver.run(_battle(a, b), DT, true, tune)
	assert_almost_eq(driver.pair_time(KEY), 0.5 + DT, 0.0001, "and the turn runs on")


## A man who is hit is held once he has bent under the blow, a parry as it meets.
func test_a_hit_is_held_late_and_a_parry_at_once() -> void:
	for row: Array in [[1.0, [1.0, 1.0]], [0.0, [0.0, 0.0]]]:
		var a := [_fig("A", Vector2(0, 10))]
		var b := [_fig("B", Vector2(0, -10))]
		var own := _tune()
		own.hit = row[0]
		own.hitstop_late_s = 0.125
		var driver := Map3DDuelDriver.new()
		assert_eq(_to_contact(driver, a, b, own).size(), 1, "told as it meets")
		assert_eq(_speeds(a, b), row[1])
		if row[0] == 1.0:
			driver.run(_battle(a, b), DT, true, own)
			assert_eq(_speeds(a, b), [1.0, 1.0], "1/16 s on")
			driver.run(_battle(a, b), DT, true, own)
			assert_eq(_speeds(a, b), [0.0, 0.0], "held 1/8 s after the contact")
			assert_eq(driver.take_impacts(), [], "the blow is not told twice")


## A struck figure answers with its clip and nothing else: hit or blocked, whatever its arm,
## neither figure is drawn off its stand.
func test_a_struck_figure_is_never_moved() -> void:
	for hit: float in [1.0, 0.0]:
		var a := [_fig("A", Vector2(0, 10))]
		var b := [_fig("B", Vector2(0, -10))]
		var own := _tune()
		own.hit = hit
		var driver := Map3DDuelDriver.new()
		var impacts := _to_contact(driver, a, b, own)
		assert_eq(impacts[0].kind, "HIT" if hit > 0.0 else "BLOCK")
		assert_eq(b[0].anim.current_animation, impacts[0].kind, "it answers with its clip")
		var stand: Vector3 = Map3DDuelMelee.drawn(b[0])
		for i in 10:
			driver.run(_battle(a, b), DT, true, own)
			assert_eq(Map3DDuelMelee.drawn(b[0]), stand, "and is not moved (frame %d)" % i)
			assert_false((b[0] as Map3DDuellist).child.figure.walking)


func test_contact_emits_one_impact() -> void:
	var a := [_fig("A", Vector2(0, 10))]
	var b := [_fig("B", Vector2(0, -10))]
	var driver := Map3DDuelDriver.new()
	var impacts := _to_contact(driver, a, b)
	assert_eq(impacts.size(), 1)
	assert_eq(impacts[0].kind, "HIT", "the reply's kind")
	assert_eq(impacts[0].striker.key, "A:0")
	assert_eq(impacts[0].struck.key, "B:0")
	assert_almost_eq((impacts[0]["at"] as Vector3).y, 1.2, 0.0001, "chest high: 0.6 of a figure height")
	assert_almost_eq((impacts[0]["at"] as Vector3).z, 0.0, 0.5, "between the two")
	var more := 0
	for i in 12:  # the rest of the turn (end 1.0 + rest 0.25, held 0.125): no second contact
		driver.run(_battle(a, b), DT, true, tune)
		more += driver.take_impacts().size()
	assert_eq(more, 0, "one impact per turn")
	assert_eq(driver.take_impacts(), [], "taken impacts are drained")


func test_the_strike_is_told_swing_lead_before_its_contact() -> void:
	var a := [_fig("A", Vector2(0, 10))]
	var b := [_fig("B", Vector2(0, -10))]
	var own := _tune()
	own.swing_lead_s = 0.125  # contact_at 0.5 - 0.125 = t 0.375, the 6th frame
	var driver := Map3DDuelDriver.new()
	for i in 5:
		driver.run(_battle(a, b), DT, true, own)
		assert_eq(driver.sound.swings, [], "no swing yet (frame %d)" % i)
	driver.run(_battle(a, b), DT, true, own)
	var swings := driver.sound.swings
	assert_eq(swings.size(), 1)
	assert_eq(swings[0].kind, "SWING")
	assert_eq(swings[0].striker.key, "A:0", "the striker's, not the struck figure's")
	assert_eq(driver.take_impacts(), [], "before the blow meets")
	for i in 12:  # through the contact and the rest of the turn
		driver.run(_battle(a, b), DT, true, own)
	assert_eq(swings.size(), 1, "one swing per turn")


func test_a_far_pair_keeps_only_the_hitstop() -> void:
	for row: Array in [[50.0, 1], [5000.0, 0]]:
		var a := [_fig("A", Vector2(0, 10))]
		var b := [_fig("B", Vector2(0, -10))]
		var driver := Map3DDuelDriver.new()
		driver.bursts = Map3DImpactBursts.new(_parent(), _burst_table(), 12)
		driver.bursts.near_m = 100.0
		driver.bursts.eye = Vector3(0, 0, row[0])
		_to_contact(driver, a, b)
		assert_eq(_speeds(a, b), [0.0, 0.0], "the hit-stop is kept %d m off" % row[0])
		assert_eq(driver.bursts.live_count(), row[1], "the bursts %d m off" % row[0])


## Past `full_m` a burst grows with the distance, so it stays as large on screen.
func test_a_burst_grows_with_the_distance_past_its_full_size() -> void:
	for row: Array in [[50.0, 2.0], [100.0, 2.0], [300.0, 6.0]]:
		var parent := _parent()
		var bursts := Map3DImpactBursts.new(parent, _burst_table(), 1)
		bursts.full_m = 100.0
		bursts.eye = Vector3(0, 0, row[0])
		assert_true(bursts.burst("HIT", Vector3.ZERO, 2.0))
		assert_almost_eq((parent.get_child(0) as Node3D).scale.x, row[1] as float, 0.0001, "%d m off" % row[0])


func test_a_battle_is_watched_from_where_its_blows_show() -> void:
	var repo := SuiteData.repo()
	for camera: String in ["map3d_tactics_camera_m", "map3d_parley_camera_m"]:
		assert_lt(repo.bal(camera), repo.bal("map3d_impact_near_m"), camera)


## The burst stands at the weapon, not midway between the two; never deeper than `impact_off_m` before a man
## who is hit, `parry_off_m` before one who parries.
func test_a_blow_meets_at_the_weapon() -> void:
	var art := Fixture.art({"duel": "STRIKE:ATTACK|BLOCK:BLOCK|HIT:HIT|DEATH:DEATH", "contact": "ATTACK:0.5;BLOCK:0.5;HIT:0.5",
		"reach": "ATTACK:0.5,1.0"})
	for row: Array in [["HIT", 4.0, Vector3(0.5, 0, 3.0)], ["HIT", 1.2, Vector3(0.5, 0, 0.4)], ["BLOCK", 1.2, Vector3(0.5, 0, 0.7)]]:  # how far apart they stand; where it meets
		var turn := Map3DDuelBout.Turn.new()
		turn.kind = row[0]
		turn.strike = "ATTACK"
		turn.striker = _model_sized(art, Vector2(0, row[1]))
		turn.target = _model_sized(ART, Vector2.ZERO)
		var own := _tune()
		own.impact_off_m = 0.4
		own.parry_off_m = 0.7
		var at := Map3DDuelMelee.meeting(turn, own)
		assert_almost_eq(at, row[2] as Vector3, Vector3.ONE * 0.0001, "%s %.1f m apart" % [row[0], row[1]])


## A figure drawn at its model's own size, facing -Z.
func _model_sized(art: FigureArt, xz: Vector2) -> Map3DDuellist:
	var child := Fixture.figure(null, [_anim()])
	child.build.height_m = 2.0
	var f := Fixture.duellist("M", 0, xz, art, child)
	f.h = 2.0
	return f


func _parent() -> Node3D:
	var parent := Node3D.new()
	add_child_autofree(parent)
	return parent


## A burst scene for each kind of reply.
func _burst_table() -> ArtTable:
	var table := ArtTable.new()
	for kind: String in ["BLOCK", "HIT"]:
		var p := GPUParticles3D.new()
		p.one_shot = true
		p.emitting = false
		p.draw_pass_1 = QuadMesh.new()
		var scene := PackedScene.new()
		scene.pack(p)
		p.free()
		table.art[kind] = scene
	return table


func test_bursts_are_capped() -> void:
	var parent := _parent()
	var bursts := Map3DImpactBursts.new(parent, _burst_table(), 12)
	for i in 12:
		assert_true(bursts.burst("HIT" if i % 2 == 0 else "BLOCK", Vector3(i, 0, 0)), "burst %d" % i)
	assert_eq(bursts.live_count(), 12)
	assert_true(bursts.burst("HIT", Vector3.ZERO, 2.0) == false, "still capped")
	(parent.get_child(0) as GPUParticles3D).finished.emit()
	assert_eq(bursts.live_count(), 11, "a burst burns until its one-shot has finished, not while `emitting`")
	assert_true(bursts.burst("HIT", Vector3.ZERO), "the finished one is restarted")
	assert_eq(parent.get_child_count(), 12, "from the pool, not made anew")
	assert_false(bursts.burst("HIT", Vector3.ZERO), "the 13th is refused at max_live")
	assert_false(bursts.burst("SMOKE", Vector3.ZERO), "a kind with no scene shows nothing")


func test_a_battle_ending_mid_impact_restores_the_figures() -> void:
	var a := [_fig("A", Vector2(0, 10))]
	var b := [_fig("B", Vector2(0, -10))]
	var driver := Map3DDuelDriver.new()
	_to_contact(driver, a, b)
	driver.run(_battle(a, b), DT, true, tune)
	assert_eq(_speeds(a, b), [0.0, 0.0], "held")
	driver.run([], DT, true, tune)
	assert_eq(_speeds(a, b), [1.0, 1.0], "no figure stays frozen")
	assert_false(driver.is_duelling(a[0].anim) or driver.is_duelling(b[0].anim), "and both are handed back")


func test_a_pause_inside_the_hitstop_keeps_its_remainder() -> void:
	var a := [_fig("A", Vector2(0, 10))]
	var b := [_fig("B", Vector2(0, -10))]
	var driver := Map3DDuelDriver.new()
	_to_contact(driver, a, b)
	driver.run(_battle(a, b), DT, true, tune)  # 1/16 s of the 1/8 s hold gone
	for i in 20:
		driver.run(_battle(a, b), DT, false, tune)
	assert_eq(_speeds(a, b), [0.0, 0.0], "paused: still")
	driver.run(_battle(a, b), DT / 2.0, true, tune)
	assert_eq(_speeds(a, b), [0.0, 0.0], "1/32 s of the remaining 1/16 s")
	driver.run(_battle(a, b), DT / 2.0, true, tune)
	assert_eq(_speeds(a, b), [1.0, 1.0], "the remainder finished, not a fresh hold")
	assert_almost_eq(driver.pair_time(KEY), 0.5, 0.0001)


func test_the_authored_bursts_are_one_shots() -> void:
	var table := GameArt.table(GameArt.IMPACT_BURSTS)
	assert_not_null(table, "the burst table is authored")
	for kind: String in ["BLOCK", "HIT"]:
		var node := (table.of(kind) as PackedScene).instantiate() as GPUParticles3D
		assert_not_null(node, kind + " is a GPUParticles3D scene")
		assert_true(node.one_shot and not node.emitting, kind + " waits as a one-shot")
		assert_true(node.local_coords, kind + " scales with its node (figure heights)")
		node.free()


func test_a_burst_takes_its_size() -> void:
	for row: Array in [["BLOCK", 1.0], ["HIT", 2.5]]:  # dust faces the camera, and no node's scale reaches it: its quad is sized
		var kind: String = row[0]
		var parent := _parent()
		var bursts := Map3DImpactBursts.new(parent, GameArt.table(GameArt.IMPACT_BURSTS), 4)
		assert_true(bursts.burst(kind, Vector3(1, 2, 3), 2.5))
		var node := parent.get_child(0) as GPUParticles3D
		var scene := autofree((GameArt.table(GameArt.IMPACT_BURSTS).of(kind) as PackedScene).instantiate()) as GPUParticles3D
		var authored := (scene.draw_pass_1 as QuadMesh).size
		assert_eq(node.scale, Vector3.ONE * 2.5, kind + ": its spread and speed")
		assert_eq((node.draw_pass_1 as QuadMesh).size, authored * (row[1] as float), kind + ": sized once, by its node or its quad")
		assert_true(bursts.burst(kind, Vector3.ZERO, 1.0))
		assert_eq(((parent.get_child(1) as GPUParticles3D).draw_pass_1 as QuadMesh).size, authored, "each node its own quad")
		assert_eq(node.global_position, Vector3(1, 2, 3))
		assert_null(node.owner, "a save never writes it")
