extends GutTest
## A duellist moves over the ground only on its feet (issue #704): every step a pair
## takes, in to its spacing and on to each blow's reach, is walked by its MARCH at
## the rate of the ground it covers. Driven as the map drives it (Map3DLayerUnits.step):
## each piece's walks on their clock and placed (Map3DBattleGroups.place), then the duels,
## on the installed infantry figure (its clips, its blows' reach, its stride).

const SuiteData := preload("res://tests/suite_data.gd")
const DT := 1.0 / 60.0
const SECONDS := 20.0
## A frame's move under this many figure heights is no step: less than one frame of a
## MARCH at the slowest rate it is shown at (Map3DSituations.figure).
const STILL_H := 0.001

var repo: DataRepository
var state: GameState
var ctx: Map3DContext


func before_each() -> void:
	repo = SuiteData.repo()
	state = GameState.new()
	ctx = Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.game.state_fn = func() -> GameState: return state


## One infantry figure of unit `code` on its saved point (`y_m` saved metres up the field).
func _piece(code: String, y_m: int, facing_deg: int) -> Dictionary:
	var piece := Map3DBattleGroups.build(repo, {"regiment_code": code, "figure": "infantry"},
		{"rows": [{"slot": 0, "count": 100, "role": "front", "x_m": 0, "y_m": y_m}], "facing_deg": facing_deg})
	add_child_autofree(piece["node"])
	return piece


func _place(_code: String, piece: Dictionary) -> void:
	Map3DBattleGroups.place(ctx, ctx.cam, piece, Vector2.ZERO, 1.6, false)


static func _drawn(child: Dictionary) -> Vector2:
	var at := (child["node"] as Node3D).global_position
	return Vector2(at.x, at.z)


## Two infantry figures fight for SECONDS, the scrum on or off: every frame a figure's
## drawn place moved, it plays its MARCH at a rate.
func _fight(scrum: bool) -> void:
	repo.balance["map3d_melee_scrum"] = 1.0 if scrum else 0.0
	var a := _piece("A", 0, 90)
	_place("A", a)
	var child_a: Dictionary = a["groups"][0]["piece"]
	var h := float(child_a["height_m"]) * (child_a["node"] as Node3D).global_basis.get_scale().y
	var unit := ctx.to_world(ArmyRoute.metres_to_pack(repo, Vector2i(1, 0))).distance_to(
		ctx.to_world(ArmyRoute.metres_to_pack(repo, Vector2i.ZERO)))
	var b := _piece("B", roundi(2.0 * h / unit), 270)  # two heights off, facing A
	_place("B", b)
	state.battles = [{"id": 1, "rounds": 1, "att": ["A"], "def": ["B"]}]
	var pieces := {"A": a, "B": b}
	var tune := Map3DDuelDriver.tune_of(repo)
	var driver := Map3DDuelDriver.new()
	var figures: Array = [child_a, b["groups"][0]["piece"]]
	var was: Array = figures.map(func(child: Dictionary) -> Vector2: return _drawn(child))
	var slid: Array = []
	var steps := 0
	var blows := 0
	var strikes: Dictionary = {}
	for frame in int(SECONDS / DT):
		for code: String in pieces:
			if Map3DBattleGroups.tick(pieces[code], DT):
				_place(code, pieces[code])
		for code: String in driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune):
			_place(code, pieces[code])
		for hit: Dictionary in driver.take_impacts():
			blows += 1
			strikes[String((hit["striker"]["anim"] as AnimationPlayer).current_animation)] = true
		for i in figures.size():
			var child: Dictionary = figures[i]
			var anim: AnimationPlayer = child["anims"][0]
			var now := _drawn(child)
			var moved := now.distance_to(was[i]) / h
			was[i] = now
			if moved < STILL_H:
				continue
			if anim.current_animation == Map3DAnimator.clip_named(anim, "MARCH") and absf(anim.speed_scale) > 0.0:
				steps += 1
			else:
				slid.append("frame %d %s: %.4f h on %s at %.2f" % [frame, "AB"[i], moved, anim.current_animation, anim.speed_scale])
	assert_gt(blows, 5, "they fight (scrum %s): %d blows" % [scrum, blows])
	assert_gt(strikes.size(), 1, "with more than one blow: %s" % [strikes.keys()])
	assert_gt(steps, 0, "and step")
	assert_eq(slid.size(), 0, "no frame moves a figure off its feet (scrum %s): %d, first %s" % [scrum, slid.size(), slid.slice(0, 6)])


func test_the_front_line_duel_walks_every_step() -> void:
	_fight(false)


func test_the_mixed_fight_walks_every_step() -> void:
	_fight(true)
