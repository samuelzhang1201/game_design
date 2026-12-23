extends GutTest
const Fixture := preload("res://tests/map3d/piece_fixture.gd")
## Falls on the map: a lost figure's fall is shown on the front man of its file, the men behind
## him step up once the body lies, the body stays until its battle is over, then fades and is freed.

const SuiteData := preload("res://tests/suite_data.gd")

const ART := {"duel": "STRIKE:ATTACK;SLASH|BLOCK:BLOCK|HIT:HIT|DEATH:DEATH",
	"contact": "ATTACK:0.4;SLASH:0.35;BLOCK:0.25;HIT:0.1"}
const TUNE_DATA := {"steal": 0.0, "double": 0.0, "hit": 0.0, "rest_min": 0.2, "rest_max": 0.2, "open_max": 0.0,
	"chain_lo": 0.1, "chain_hi": 0.2,
	"fall_hold": 2.0, "fall_fade": 1.5, "fall_apart": 0.3, "fall_fan": 0.5, "fall_aside": 0.25,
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


## A bare group figure with no node .
static func _bare() -> Map3DPiece:
	return Fixture.figure(null)


## A duel record's stand-in for a figure or piece that is not read.
static func _none() -> Map3DPiece:
	return Fixture.figure(null)


## What Map3DBattleGroups.sample gives for a unit whose figures stand for these men, facing 0.
func _sampled(counts: Array) -> Dictionary:
	var rows: Array = []
	for slot: int in counts.size():
		rows.append({"slot": slot, "count": counts[slot], "role": "front" if slot % 2 == 0 else "reserve", "x_m": 0, "y_m": 0})
	return {"mode": "groups", "rows": rows, "facing_deg": 0, "key": ["groups", rows.duplicate(true), 0]}


func test_only_a_loss_falls() -> void:
	var piece := _counted([100, 100, 50])
	piece.battle.sample_key = _sampled([100, 100, 50])["key"]
	assert_true(Map3DFall.is_loss(piece, _sampled([100, 100])), "a figure's men lost")
	assert_true(Map3DFall.is_loss(piece, _sampled([100, 100, 40])), "a few men lost")
	assert_false(Map3DFall.is_loss(piece, _sampled([100, 100, 50])), "none lost")
	assert_false(Map3DFall.is_loss(piece, _sampled([100, 100, 90])), "reinforced: no loss")
	assert_false(Map3DFall.is_loss(_counted([]), _sampled([])), "a first sample")


## A duellist whose clips play apart from his figure `child`.
func _duellist(code: String, slot: int, xz: Vector2, clips: Array, child: Map3DPiece, stands_in: Map3DPiece = null) -> Map3DDuellist:
	var f := Fixture.duellist(code, slot, xz, ART, child, stands_in)
	f.anim = add_child_autofree(_anim(clips))
	return f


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


## A man stepping up behind `body`, his walk of `s` seconds begun at 0 on the walks' clock.
static func _steps_up(body: Map3DPiece, s: float) -> Map3DPiece:
	var walker := _none()
	walker.figure.step_up = true
	walker.figure.walk = Map3DPiece.Walk.new(null, Map3DPiece.Stand.new(Vector2(0, 10)), 0.0, s)
	body.figure.walkers = [walker] as Array[Map3DPiece]
	return walker


## The man stepping up sets off as soon as the body lies: its 1 s fall.
func test_a_step_up_waits_while_the_body_falls() -> void:
	var driver := Map3DDuelDriver.new()
	var body := _child(["GARRISON", "DEATH"])
	var walker := _steps_up(body, 3.5)
	driver.fall(body, ART, TUNE)
	for i in 30:
		driver.run([], 0.05, true, TUNE)
	assert_almost_eq(walker.figure.walk.t0, 1.0, 0.051, "his walk's start kept up with the clock while the man fell")


func test_no_death_clip_frees_as_today() -> void:
	var driver := Map3DDuelDriver.new()
	var body := _child(["GARRISON"])
	driver.fall(body, ART, TUNE)
	assert_true(body.build.node.is_queued_for_deletion())


## A duellist that falls as itself must not be released back to its piece's action.
func test_a_fallen_duellist_stays_down() -> void:
	var driver := Map3DDuelDriver.new()
	var body := _child(["GARRISON", "ATTACK", "SLASH", "BLOCK", "HIT", "DEATH"])
	var fig_a := _duellist("A", 1, Vector2(0, 10), ["GARRISON", "ATTACK", "SLASH", "BLOCK", "HIT"], _none(), _acting("ATTACK"))
	var fig_b := Fixture.duellist("B", 0, Vector2(0, -10), ART, body, _acting("ATTACK"))
	driver.run(Fixture.fights([fig_a], [fig_b]), 0.05, true, TUNE)
	driver.fall(body, ART, TUNE)
	driver.run(Fixture.fights([fig_a], []), 0.05, true, TUNE)
	assert_eq((body.build.anims[0] as AnimationPlayer).current_animation, "DEATH", "the body keeps falling")
	assert_eq(driver.paired_slots("A"), [] as Array[int], "its opponent is released")
	assert_false(driver.is_duelling(fig_a.anim), "and handed back")


## A game with one battle of this id.
static func _fighting(id: int) -> GameState:
	var state := GameState.new()
	state.battles = [{"id": id, "att": [], "def": []}]
	return state


func test_a_body_lies_still_until_its_battle_is_over() -> void:
	var driver := Map3DDuelDriver.new()
	var state := _fighting(7)
	var body := _child(["GARRISON", "DEATH"])
	driver.falls.watch(state)
	driver.fall(body, ART, TUNE, 7)
	for i in 20:
		driver.run([], 5.0, true, TUNE)
		driver.falls.watch(state)
	assert_eq(_alpha(body), 1.0, "a hundred seconds on, he lies there whole")
	assert_false((body.build.anims[0] as AnimationPlayer).is_playing(), "and nothing animates him")
	state.battles = []
	driver.falls.watch(state)
	driver.run([], 1.9, true, TUNE)
	assert_eq(_alpha(body), 1.0, "the battle over, he holds")
	driver.run([], 0.85, true, TUNE)
	assert_almost_eq(_alpha(body), 0.5, 0.01, "then fades")
	driver.run([], 1.0, true, TUNE)
	assert_true(body.build.node.is_queued_for_deletion())
	assert_eq(driver.falls.bodies().size(), 0)


func test_a_battle_that_joins_another_keeps_its_dead() -> void:
	var driver := Map3DDuelDriver.new()
	var state := _fighting(3)
	state.battle_aliases = {"7": 3}
	var body := _child(["DEATH"])
	driver.falls.watch(state)
	driver.fall(body, ART, TUNE, 7)
	driver.falls.watch(state)
	driver.run([], 50.0, true, TUNE)
	assert_eq(_alpha(body), 1.0)


func test_another_game_keeps_no_dead() -> void:
	var driver := Map3DDuelDriver.new()
	driver.falls.watch(_fighting(7))
	var body := _child(["DEATH"])
	driver.fall(body, ART, TUNE, 7)
	driver.falls.watch(_fighting(7))
	assert_true(body.build.node.is_queued_for_deletion(), "a loaded save shows nobody who fell before it")


func test_men_lost_at_once_fall_one_after_the_other_and_side_by_side() -> void:
	var driver := Map3DDuelDriver.new()
	var men: Array[Map3DPiece] = [_child(["GARRISON", "DEATH"]), _child(["GARRISON", "DEATH"]), _child(["GARRISON", "DEATH"])]
	for man in men:
		man.build.height_m = 1.0
	driver.falls.watch(_fighting(7))
	driver.lose(men, ART, TUNE, 7)
	var down := func() -> Array: return men.map(func(man: Map3DPiece) -> bool: return man.build.anims[0].current_animation == "DEATH")
	assert_eq(down.call(), [true, false, false])
	driver.run([], 0.35, true, TUNE)
	assert_eq(down.call(), [true, true, false])
	driver.run([], 0.35, true, TUNE)
	assert_eq(down.call(), [true, true, true])
	for i in 30:
		driver.run([], 0.1, true, TUNE)
	var turns := men.map(func(man: Map3DPiece) -> float: return snappedf(man.build.node.rotation.y, 0.001))
	assert_eq(turns, [0.0, 0.5, -0.5], "each lies another way from where the first fell")
	var sides := men.map(func(man: Map3DPiece) -> float: return snappedf(man.build.node.position.x, 0.001))
	assert_eq(sides, [0.25, -0.25, 0.25], "beside the file, clear of the man who steps up")


## A man taken along by his block as it moves (Map3DBattleGroups.stand_on) waits for no body.
func test_a_man_whose_block_moves_waits_for_no_body() -> void:
	var driver := Map3DDuelDriver.new()
	var body := _child(["GARRISON", "DEATH"])
	var walker := _steps_up(body, 2.0)
	driver.fall(body, ART, TUNE)
	Map3DBattleGroups.stand_on(Fixture.battle(null, [walker]), Vector2(50, 0))
	assert_false(walker.figure.step_up)
	driver.run([], 0.5, true, TUNE)
	assert_eq(walker.figure.walk.t0, 0.0)


## The loss in the real sync: the front man of the lost figure's file is the body, the man behind
## him walks up into his place; a loss that costs no figure shows no fall.
func test_sync_shows_one_fall_for_each_figure_lost() -> void:
	var repo: DataRepository = SuiteData.repo()
	var driver := Map3DDuelDriver.new()
	repo.army_art["probe_arm"] = ART
	var men: Array = range(8).map(func(_i: int) -> Map3DPiece: return _child(["GARRISON", "ATTACK", "SLASH", "BLOCK", "HIT", "DEATH"]))
	var piece := Fixture.battle(add_child_autofree(Node3D.new()), men)
	piece.build.model = "probe_arm"
	for group in piece.battle.groups:
		group.count = 100
	piece.battle.sample_key = _sampled([100, 100, 100, 100, 100, 100, 100, 100])["key"]
	var reg: Dictionary = MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"))[0].duplicate()
	reg["regiment_code"] = "A"
	Map3DBattleGroups.sync(repo, reg, piece, _sampled([100, 100, 100, 100, 100, 100, 100, 60]), driver)
	assert_eq(piece.build.figures, 8)
	for man: Map3DPiece in men:
		assert_ne(man.build.anims[0].current_animation, "DEATH", "men lost, but no figure: nobody falls")
	Map3DBattleGroups.sync(repo, reg, piece, _sampled([100, 100, 100, 100, 100, 100, 100]), driver)
	assert_eq((men[3] as Map3DPiece).build.anims[0].current_animation, "DEATH", "the front man of the last file")
	assert_true(is_same(piece.battle.groups[3].figure, men[7]), "the man behind him has his place")
	assert_true((men[7] as Map3DPiece).figure.step_up, "and walks up into it")
	assert_eq(piece.build.figures, 7)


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
