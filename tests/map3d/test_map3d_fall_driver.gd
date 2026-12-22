extends GutTest
const Fixture := preload("res://tests/map3d/piece_fixture.gd")
## Falls on the map: a lost group's fall is shown on a duellist, the removed
## figure walks up into its place, the body falls, holds and fades; a regroup
## frees as before.

const SuiteData := preload("res://tests/suite_data.gd")

const ART := {"duel": "STRIKE:ATTACK;SLASH|BLOCK:BLOCK|HIT:HIT|DEATH:DEATH",
	"contact": "ATTACK:0.4;SLASH:0.35;BLOCK:0.25;HIT:0.1"}
const TUNE_DATA := {"steal": 0.0, "double": 0.0, "hit": 0.0, "rest_min": 0.2, "rest_max": 0.2, "open_max": 0.0,
	"reach_h": 30.0, "close_h": 0.6, "step_max_h": 1.0, "chain_lo": 0.1, "chain_hi": 0.2,
	"fall_hold": 2.0, "fall_fade": 1.5,
	"hitstop": 0.0, "near_m": 1000.0}
## TUNE_DATA with the game's map3d_animation.csv rows (which clip a step, a halt and a fall play).
var TUNE: Dictionary = TUNE_DATA.merged({"rows": preload("res://tests/suite_data.gd").repo().map3d_animation})


func _anim(clips: Array) -> AnimationPlayer:
	var anim := AnimationPlayer.new()
	var lib := AnimationLibrary.new()
	for name: String in clips:
		var clip := Animation.new()
		clip.length = 1.0
		lib.add_animation(name, clip)
	anim.add_animation_library("", lib)
	return anim


## A group child as Map3DBattleGroups keeps it: a node holding its AnimationPlayer and a mesh.
func _child(clips: Array) -> Map3DPiece:
	var node := Node3D.new()
	var anim := _anim(clips)
	node.add_child(anim)
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	node.add_child(mesh)
	add_child_autofree(node)
	return Fixture.figure(node, [anim])


## How opaque a body is drawn (Map3DCourierRide.fade on its meshes).
static func _alpha(body: Map3DPiece) -> float:
	return 1.0 - Map3DUnits.meshes(body.build.node)[0].transparency


## A bare group figure with no node (a slot in fall_swap's tests).
static func _bare() -> Map3DPiece:
	return Fixture.figure(null)


## A duel record's stand-in for a figure or piece that is not read.
static func _none() -> Map3DPiece:
	return Fixture.figure(null)


func test_a_loss_drops_a_duellist_and_the_tail_steps_up() -> void:
	var figs: Array = [_bare(), _bare(), _bare(), _bare()]
	var c := {0: figs[0], 1: figs[1], 2: figs[2], 5: figs[3]}
	var bodies := Map3DFall.fall_swap(c, [{"removed": 5, "faller": 1}])
	assert_eq(bodies, [figs[1]], "the duellist's figure is the body")
	assert_same(figs[1].figure.walker, figs[3], "knowing who walks up")
	assert_true(figs[3].figure.steps.step_up)
	assert_eq(c, {0: figs[0], 1: figs[3], 2: figs[2]}, "the tail's figure now stands for the duellist's row")


func test_a_figure_with_no_duellist_falls_where_it_stands() -> void:
	var figs: Array = [_bare(), _bare()]
	var c := {0: figs[0], 5: figs[1]}
	assert_eq(Map3DFall.fall_swap(c, [{"removed": 5, "faller": 5}]), [figs[1]])
	assert_eq(c, {0: figs[0]})


func test_only_a_loss_falls() -> void:
	var piece := _counted([100, 100, 50])
	piece.battle.sample_key = ["groups", [], 0, "", 2, 100]
	assert_true(Map3DFall.is_loss(piece, {"key": ["groups", [], 0, "", 2, 100], "rows": [{"count": 100}, {"count": 100}]}))
	assert_false(Map3DFall.is_loss(piece, {"key": ["groups", [], 0, "", 3, 100], "rows": [{"count": 100}]}),
		"a regroup to a new version is no loss")
	assert_false(Map3DFall.is_loss(piece, {"key": ["groups", [], 0, "", 2, 100], "rows": [{"count": 100}, {"count": 100}, {"count": 90}]}),
		"reinforced: no loss")
	assert_false(Map3DFall.is_loss(_counted([]), {"key": ["groups", [], 0, "", 2, 100], "rows": []}), "a first sample")


func test_the_faller_is_a_duellist() -> void:
	var driver := Map3DDuelDriver.new()
	var a := [{"key": "A:1", "code": "A", "slot": 1, "anim": add_child_autofree(_anim(["GARRISON", "ATTACK", "SLASH", "BLOCK", "HIT"])),
		"child": _none(), "xz": Vector2(0, 10), "h": 1.0, "art": ART, "piece": Fixture.battle(null)}]
	var b := [{"key": "B:0", "code": "B", "slot": 0, "anim": add_child_autofree(_anim(["GARRISON", "ATTACK", "SLASH", "BLOCK", "HIT"])),
		"child": _none(), "xz": Vector2(0, -10), "h": 1.0, "art": ART, "piece": Fixture.battle(null)}]
	driver.run([{"id": 1, "rounds": 1, "across": Vector2(1, 0), "a": a, "b": b}], 0.05, true, TUNE)
	assert_eq(driver.plan_falls("A", [5], [0, 1, 2]), [{"removed": 5, "faller": 1}])
	assert_eq(driver.plan_falls("B", [3], [1, 2]), [{"removed": 3, "faller": 3}], "B:0 is not kept: no duellist to fall")


func test_the_body_falls_then_fades_and_is_freed() -> void:
	var driver := Map3DDuelDriver.new()
	var body := _child(["GARRISON", "DEATH"])
	driver.fall(body, ART, TUNE)
	assert_eq((body.build.anims[0] as AnimationPlayer).current_animation, "DEATH")
	for i in 60:  # 3.0 s: the 1 s fall, then the 2 s hold from where it ends
		driver.run([], 0.05, true, TUNE)
	assert_almost_eq(_alpha(body), 1.0, 0.0001, "it falls, then lies whole through its hold")
	for i in 15:  # 0.75 s into the fade
		driver.run([], 0.05, true, TUNE)
	assert_almost_eq(_alpha(body), 0.5, 0.01, "half faded")
	for i in 30:
		driver.run([], 0.05, false, TUNE)
	assert_almost_eq(_alpha(body), 0.5, 0.01, "a paused fall stands still")
	for i in 20:
		driver.run([], 0.05, true, TUNE)
	assert_true(body.build.node.is_queued_for_deletion(), "gone once faded")


func test_the_tail_man_waits_while_the_body_falls_in_his_place() -> void:
	var driver := Map3DDuelDriver.new()
	var clips := ["GARRISON", "ATTACK", "SLASH", "BLOCK", "HIT", "DEATH"]
	var faller := _child(clips)
	var b := [{"key": "B:0", "code": "B", "slot": 0, "anim": add_child_autofree(_anim(clips)),
		"child": _none(), "xz": Vector2(0, -10), "h": 1.0, "art": ART, "piece": Fixture.battle(null)}]
	var fig := func(child: Map3DPiece, piece: Map3DPiece) -> Array:
		return [{"key": "A:1", "code": "A", "slot": 1, "anim": child.build.anims[0], "child": child,
			"xz": Vector2(0, 10), "h": 1.0, "art": ART, "piece": piece}]
	driver.run([{"id": 1, "rounds": 1, "across": Vector2(1, 0), "a": fig.call(faller, Fixture.battle(null)), "b": b}], 0.05, true, TUNE)
	driver.fall(faller, ART, TUNE)  # its row's figure is now the tail man, walking up
	var walker := _child(clips)
	walker.figure.steps.step_up = true
	walker.figure.walk = Map3DPiece.Walk.new(null, Map3DPiece.Stand.new(Vector2(0, 10)), 0.0, 3.5)  # hold + fade: he sets off as it lies
	var piece := Fixture.battle(null)
	piece.battle.clock = 5.0
	var battle := [{"id": 1, "rounds": 1, "across": Vector2(1, 0), "a": fig.call(walker, piece), "b": b}]
	driver.run(battle, 0.05, true, TUNE)
	assert_eq(walker.figure.walk.t0, 5.0, "he holds back while the body falls")
	for i in 21:  # past the 1 s fall: the body lies
		driver.run(battle, 0.05, true, TUNE)
	piece.battle.clock = 9.0
	driver.run(battle, 0.05, true, TUNE)
	assert_eq(walker.figure.walk.t0, 5.0, "he steps up once it lies")


func test_no_death_clip_frees_as_today() -> void:
	var driver := Map3DDuelDriver.new()
	var body := _child(["GARRISON"])
	driver.fall(body, ART, TUNE)
	assert_true(body.build.node.is_queued_for_deletion())


## A duellist that falls as itself must not be released back to its piece's action.
func test_a_fallen_duellist_stays_down() -> void:
	var driver := Map3DDuelDriver.new()
	var body := _child(["GARRISON", "ATTACK", "SLASH", "BLOCK", "HIT", "DEATH"])
	var fig_a := {"key": "A:1", "code": "A", "slot": 1, "anim": add_child_autofree(_anim(["GARRISON", "ATTACK", "SLASH", "BLOCK", "HIT"])),
		"child": _none(), "xz": Vector2(0, 10), "h": 1.0, "art": ART, "piece": _acting("ATTACK")}
	var fig_b := {"key": "B:0", "code": "B", "slot": 0, "anim": body.build.anims[0], "child": body, "xz": Vector2(0, -10),
		"h": 1.0, "art": ART, "piece": _acting("ATTACK")}
	driver.run([{"id": 1, "rounds": 1, "across": Vector2(1, 0), "a": [fig_a], "b": [fig_b]}], 0.05, true, TUNE)
	driver.fall(body, ART, TUNE)
	driver.run([{"id": 1, "rounds": 1, "across": Vector2(1, 0), "a": [fig_a], "b": []}], 0.05, true, TUNE)
	assert_eq((body.build.anims[0] as AnimationPlayer).current_animation, "DEATH", "the body keeps falling")
	assert_eq(driver.paired_slots("A"), [] as Array[int], "its opponent is released")
	fig_a["child"].figure.walking = false  # back on its saved point
	driver.run([{"id": 1, "rounds": 1, "across": Vector2(1, 0), "a": [fig_a], "b": []}], 0.05, true, TUNE)
	assert_false(driver.is_duelling(fig_a["anim"]), "and handed back")


## The figure stepping up from the tail turns into its way, never slides across the block.
func test_the_step_up_walker_turns_into_its_way() -> void:
	var driver := Map3DDuelDriver.new()
	var walker := _none()
	walker.figure.steps.step_up = true
	var a := [{"key": "A:1", "code": "A", "slot": 1, "anim": add_child_autofree(_anim(["GARRISON", "ATTACK", "SLASH", "BLOCK", "HIT"])),
		"child": walker, "xz": Vector2(0, 10), "h": 1.0, "art": ART, "piece": Fixture.battle(null)}]
	var b := [{"key": "B:0", "code": "B", "slot": 0, "anim": add_child_autofree(_anim(["GARRISON", "ATTACK", "SLASH", "BLOCK", "HIT"])),
		"child": _none(), "xz": Vector2(0, -10), "h": 1.0, "art": ART, "piece": Fixture.battle(null)}]
	driver.run([{"id": 1, "rounds": 1, "across": Vector2(1, 0), "a": a, "b": b}], 0.05, true, TUNE)
	assert_false(walker.figure.steps.step_facing, "its long walk up is an ordinary walk")
	assert_true(b[0]["child"].figure.steps.step_facing, "its opponent's short step still faces it")


func test_the_swap_marks_the_walker() -> void:
	var c := {1: _bare(), 5: _bare()}
	Map3DFall.fall_swap(c, [{"removed": 5, "faller": 1}])
	assert_true(c[1].figure.steps.step_up)


func test_a_short_step_up_sets_off_to_arrive_as_the_body_is_gone() -> void:
	var driver := Map3DDuelDriver.new()
	var clips := ["GARRISON", "ATTACK", "SLASH", "BLOCK", "HIT", "DEATH"]
	var faller := _child(clips)
	var b := [{"key": "B:0", "code": "B", "slot": 0, "anim": add_child_autofree(_anim(clips)),
		"child": _none(), "xz": Vector2(0, -10), "h": 1.0, "art": ART, "piece": Fixture.battle(null)}]
	var fig := func(child: Map3DPiece, piece: Map3DPiece) -> Array:
		return [{"key": "A:1", "code": "A", "slot": 1, "anim": child.build.anims[0], "child": child,
			"xz": Vector2(0, 10), "h": 1.0, "art": ART, "piece": piece}]
	driver.run([{"id": 1, "rounds": 1, "across": Vector2(1, 0), "a": fig.call(faller, Fixture.battle(null)), "b": b}], 0.05, true, TUNE)
	driver.fall(faller, ART, TUNE)
	var walker := _child(clips)
	walker.figure.steps.step_up = true
	walker.figure.walk = Map3DPiece.Walk.new(null, Map3DPiece.Stand.new(Vector2(0, 10)), 0.0, 1.5)  # a paced walk of 1.5 s
	var piece := Fixture.battle(null)
	piece.battle.clock = 5.0
	var battle := [{"id": 1, "rounds": 1, "across": Vector2(1, 0), "a": fig.call(walker, piece), "b": b}]
	for i in 40:  # 2.05 s: the 1 s clip + 2 s hold + 1.5 s fade - 1.5 s walk = 3 s not yet reached
		driver.run(battle, 0.05, true, TUNE)
	piece.battle.clock = 7.0
	driver.run(battle, 0.05, true, TUNE)
	assert_eq(walker.figure.walk.t0, 7.0, "he holds back past the fall")
	for i in 20:
		driver.run(battle, 0.05, true, TUNE)
	piece.battle.clock = 9.0
	driver.run(battle, 0.05, true, TUNE)
	assert_eq(walker.figure.walk.t0, 7.0, "and sets off to arrive as it is gone")


## a figure stands for 100 men, so removed groups alone fell once in ~5 days; every
## whole `per` men lost owes a fall.
func test_every_whole_share_of_men_lost_owes_a_fall() -> void:
	var piece := _counted([100, 100, 37])
	# 237 -> 214: 23 lost, per 10 -> 2 falls owed, 3 men carried
	assert_eq(Map3DFall.extra_falls(piece, {"rows": [{"count": 100}, {"count": 100}, {"count": 14}]}, 0, 10, true), 2)
	assert_eq(piece.battle.fall_men, 3)
	piece.battle.groups = _counted([100, 100, 14]).battle.groups
	# 214 -> 197: 17 + 3 carried = 20 -> 2 owed, one of them the removed group
	assert_eq(Map3DFall.extra_falls(piece, {"rows": [{"count": 100}, {"count": 97}]}, 1, 10, true), 1)
	assert_eq(piece.battle.fall_men, 0)
	piece.battle.groups = _counted([100, 97]).battle.groups
	assert_eq(Map3DFall.extra_falls(piece, {"rows": [{"count": 100}, {"count": 90}]}, 0, 10, false), 0,
		"a rider with no DEATH would only blink out")
	assert_eq(piece.battle.fall_men, 7, "the owed fall is spent all the same")


func test_the_rear_figure_walks_up_to_a_falling_duellist() -> void:
	var row := Map3DFall.rear_fall("A", [0, 1, 2, 3], [0, 1, 3], 0)
	assert_eq(row["removed"], 2, "the rearmost out of the duel walks up")
	assert_true(int(row["faller"]) in [0, 1, 3], "a duellist falls")
	assert_eq(Map3DFall.rear_fall("A", [0, 1], [0, 1], 0)["removed"], 1, "all duel: the rearmost walks up")
	assert_eq(Map3DFall.rear_fall("A", [0, 1], [], 0), {"removed": 1, "faller": 0}, "no duellist: the front figure is shot down")
	assert_eq(Map3DFall.rear_fall("A", [1], [1], 0), {}, "the walker is the only duellist")


## No duellist stands (archers against archers, shot down): the loss is shown on a
## figure of the front half shot down where he stands; the rearmost walks up into his row.
func test_with_no_duellist_a_front_figure_is_shot_down() -> void:
	for n: int in 6:
		var row := Map3DFall.rear_fall("A", [0, 1, 2, 3, 4], [], n)
		assert_eq(row["removed"], 4, "the rearmost walks up")
		assert_true(int(row["faller"]) in [0, 1], "a front-half figure falls (of 0..3, the first two)")
	assert_eq(Map3DFall.rear_fall("A", [3], [], 0), {}, "the walker alone: no fall")


## The walker waits while a body shot down falls (no duel pair to hold him): his walk is held at its
## start until the body's clip is done and it has nearly faded, as a duellist's walker waits.
func test_the_walker_waits_for_a_body_shot_down() -> void:
	var driver := Map3DDuelDriver.new()
	var body := _child(["GARRISON", "DEATH"])
	var walker := _none()
	walker.figure.steps.step_up = true
	walker.figure.walk = Map3DPiece.Walk.new(null, Map3DPiece.Stand.new(Vector2(0, 10)), 0.0, 2.0)
	body.figure.walker = walker
	driver.fall(body, ART, TUNE)
	driver.run([], 0.5, true, TUNE)
	assert_almost_eq(walker.figure.walk.t0, 0.5, 1e-4, "held: t0 kept up with the clock")
	driver.run([], 1.0, false, TUNE)
	assert_almost_eq(walker.figure.walk.t0, 0.5, 1e-4, "paused: nothing moves")
	driver.run([], 2.1, true, TUNE)  # body t 2.6 > max(clip 1, 1 + hold 2 + fade 1.5 - walk 2) = 2.5
	var t0 := walker.figure.walk.t0
	driver.run([], 0.5, true, TUNE)
	assert_eq(walker.figure.walk.t0, t0, "the body lies: he walks up")


## The extra fall in the real sync: a duellist's child is the body, the rear figure
## walks up into its row, the rear row gets a new figure; the head count is the rows'.
func test_sync_shows_a_fall_for_men_lost_with_no_group_removed() -> void:
	var repo: DataRepository = SuiteData.repo()
	repo.balance["map3d_fall_men"] = 10.0
	var driver := Map3DDuelDriver.new()
	var clips := ["GARRISON", "ATTACK", "SLASH", "BLOCK", "HIT", "DEATH"]
	var duellist := _child(clips)
	var rear := _child(clips)
	var b := [{"key": "B:0", "code": "B", "slot": 0, "anim": add_child_autofree(_anim(clips)),
		"child": _none(), "xz": Vector2(0, -10), "h": 1.0, "art": ART, "piece": Fixture.battle(null)}]
	var a := [{"key": "A:0", "code": "A", "slot": 0, "anim": duellist.build.anims[0], "child": duellist,
		"xz": Vector2(0, 10), "h": 1.0, "art": ART, "piece": Fixture.battle(null)}]
	driver.run([{"id": 1, "rounds": 1, "across": Vector2(1, 0), "a": a, "b": b}], 0.05, true, TUNE)
	repo.army_art["probe_arm"] = ART
	var piece := Fixture.battle(add_child_autofree(Node3D.new()), [duellist, rear])
	piece.build.model = "probe_arm"
	piece.battle.sample_key = ["groups", [], 0, "", 2, 100]
	piece.battle.groups[0].count = 100
	piece.battle.groups[1].count = 60
	var sampled := {"key": ["groups", [], 0, "", 2, 100], "facing_deg": 0,
		"rows": [{"slot": 0, "count": 100, "role": "front", "x_m": 0, "y_m": 0}, {"slot": 1, "count": 48, "role": "reserve", "x_m": 0, "y_m": 0}]}
	var reg: Dictionary = MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"))[0].duplicate()
	reg["regiment_code"] = "A"
	Map3DBattleGroups.sync(repo, reg, piece, sampled, driver)
	assert_eq((duellist.build.anims[0] as AnimationPlayer).current_animation, "DEATH", "12 lost: the duellist falls")
	assert_true(is_same(piece.battle.groups[0].figure, rear), "the rear figure stands for the duellist's row")
	assert_true(rear.figure.steps.step_up, "and walks up into it")
	assert_false(is_same(piece.battle.groups[1].figure, rear), "the rear row has a figure of its own")
	assert_eq(piece.build.figures, 2)
	assert_eq(piece.battle.fall_men, 2)


## A battle piece of groups of these head counts (its figures bare).
static func _counted(counts: Array) -> Map3DPiece:
	var piece := Fixture.battle(null, counts.map(func(_n: int) -> Map3DPiece: return _bare()))
	for i in counts.size():
		piece.battle.groups[i].count = int(counts[i])
	return piece


## A piece playing `action`.
static func _acting(action: String) -> Map3DPiece:
	var piece := Fixture.battle(null)
	piece.clip.action = action
	return piece
