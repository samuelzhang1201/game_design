extends GutTest
## The horse's ride on their tactic as the map draws it (Map3DBattleRides): out of the cell, a blow where
## the tactic says, and home within the day; nobody ridden through; still on the day they regroup.

const SuiteData := preload("res://tests/suite_data.gd")
const Drawn := preload("res://tests/fixtures/battle_drawn_up.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const FLAGS := "res://assets/3D/units/realm_flags.tres"
const SEED := 9471
const FRAMES := 120  ## a day of the clock, as this suite steps it

var __share := 0.0


func after_each() -> void:
	DevMode.on = false


## A battle on the morning its lines close, the crown's last unit horse with `tactic`, and the layer that
## draws it; each unit came a thousand strong, and the foe's first has `foes` men left.
func _field(tactic: String, att := ["cavalry"], def := ["infantry"], foes := 1000) -> Dictionary:
	var f := Drawn.field(SuiteData.with_standoff(SuiteData.repo()), SEED, att, def, 1000)
	f.horse = f.att[-1]
	f.battle.conduct.tactics = {f.horse: tactic}
	while not BattleDeployment.closes_today(f.repo, f.state, f.battle):
		_settle(f)
	if foes < 1000:
		assert_true(Personnel.move(f.repo, f.state, f.def[0], "fit", "dead", ArmySystem.fit_count(f.repo, f.state, f.def[0]) - foes).is_ok())
	var ctx := Map3DContext.new(f.repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.game.state_fn = func() -> GameState: return f.state
	ctx.game.clock_fn = func() -> int: return 1
	ctx.game.day_fn = func() -> float: return __share
	ctx.game.dev = true
	ctx.cam.view_size = Vector2(1920, 1080)
	ctx.cam.camera = Camera3D.new()
	add_child_autofree(ctx.cam.camera)
	f.layer = Map3DLayerUnits.new()
	f.layer.realm_flags = load(FLAGS)
	add_child_autofree(f.layer)
	f.layer.bind(ctx, ctx.cam, ctx.game)
	f.layer.shown = true
	__share = 0.0
	f.layer.refresh()
	for code: String in f.att + f.def:  # they have walked into their blocks
		var piece: Map3DPiece = f.layer._build.pieces[code]
		for group in piece.battle.groups:
			group.figure.figure.walk = null
			group.figure.figure.at = null
	f.layer.refresh()
	return f


func _settle(f: Dictionary) -> void:
	BattleDay.settle_day(f.repo, f.state)
	f.state.day += 1


## Where each man of `code` is drawn, across his own unit's front (+ its right) and ahead of its place.
func _men(f: Dictionary, code: String) -> Array[Vector2]:
	var horse: Map3DPiece = f.layer._build.pieces[f.horse]
	var face := MapCoords.facing_vector(horse.battle.lay_deg)
	var out: Array[Vector2] = []
	for group in (f.layer._build.pieces[code] as Map3DPiece).battle.groups:
		var off := group.figure.figure.at.xz - horse.battle.centre
		out.append(Vector2(off.dot(Vector2(-face.y, face.x)), off.dot(face)))
	return out


## Runs the day from its morning and calls `each` after every frame.
func _day(f: Dictionary, each: Callable) -> void:
	var day_s: float = f.repo.bal("time_day_seconds")
	for i in FRAMES:
		__share = float(i + 1) / FRAMES * 0.999
		f.layer.step(day_s / FRAMES)
		each.call()


func _nearest(a: Array[Vector2], b: Array[Vector2]) -> float:
	var least := INF
	for p in a:
		for q in b:
			least = minf(least, p.distance_to(q))
	return least


func test_each_tactic_rides_its_own_way_and_is_home_before_the_day_ends() -> void:
	for tactic: String in ["raid_rear", "strike_flank", "charge"]:
		var f := _field(tactic)
		var frozen := SaveLoad.state_hash(f.state)
		var home := _men(f, f.horse)
		var foes := _men(f, f.def[0])
		var seen := {"far": -INF, "left": INF, "right": -INF, "near": INF, "jump": 0.0, "was": home, "duels": 0}
		_day(f, func() -> void:
			var men := _men(f, f.horse)
			for i in men.size():
				seen.far = maxf(seen.far, men[i].y)
				seen.jump = maxf(seen.jump, men[i].distance_to(seen.was[i]))
				if f.layer._duels.paired_slots(f.horse).has(i):
					seen.left = minf(seen.left, men[i].x)
					seen.right = maxf(seen.right, men[i].x)
			seen.was = men
			seen.near = minf(seen.near, _nearest(men, _men(f, f.def[0])))
			seen.duels = maxi(seen.duels, f.layer._duels.pair_keys().size()))
		var rear: float = foes.map(func(p: Vector2) -> float: return p.y).max()
		var across: Array = foes.map(func(p: Vector2) -> float: return p.x)
		if tactic == "strike_flank":
			assert_true(seen.left < across.min() and seen.right > across.max(), "a column strikes at either flank")
		else:
			assert_gt(seen.far, rear, tactic + ": they come out behind him")
		assert_gt(seen.duels, 1, tactic + ": they strike")
		assert_gt(seen.near, 17.0, tactic + ": nobody is ridden through")
		assert_lt(seen.jump, 30.0, tactic + ": they ride all the way, never set down elsewhere")
		assert_eq(_men(f, f.horse), home, tactic + ": each is back in his place")
		assert_eq(SaveLoad.state_hash(f.state), frozen, tactic + ": the ride is the map's alone")


## A foe down to a few files: no way is missing, and each strikes only where a man is left before him.
func test_every_ride_is_laid_out_against_a_front_of_any_width() -> void:
	var field := Map3DBattleRide.Field.new()
	for slot in 10:
		@warning_ignore("integer_division")
		var rank := slot / 4
		field.home[slot] = Vector2(Map3DBlock.file_of(slot, 4) - 1.5, -rank) * 30.0
		field.rank[slot] = rank
	field.from = field.home
	field.room = Vector2(30, 30)
	field.sides = [1, -1]
	field.lane = 155.0
	field.reach = Vector2(5, 20)
	field.length = 40.0
	field.width = 15.0
	for files: int in [1, 2, 3]:
		field.front.assign(range(files).map(func(slot: int) -> Vector2: return Vector2((Map3DBlock.file_of(slot, 4) - 1.5) * 30.0, 60.0)))
		field.men = field.front
		for tactic: String in ["raid_rear", "strike_flank", "charge"]:
			var ways := Map3DBattleRide.ways(tactic, field)
			var told := "%s against %d" % [tactic, files]
			assert_eq(ways.size(), 10, told)
			assert_true(ways.values().all(func(way: Map3DBattleRide.Way) -> bool: return way.out[-1].is_finite()), told)
			assert_true(ways.values().any(func(way: Map3DBattleRide.Way) -> bool: return way.strikes), told + ": they strike")


func test_a_charge_at_a_thinned_block_rides_nobody_through() -> void:
	for left: int in [1, 2, 3]:
		DevMode.on = true  # his men to a head, not in steps
		var f := _field("charge", ["cavalry"], ["infantry"], left * 100)
		var foe: Map3DPiece = f.layer._build.pieces[f.def[0]]
		assert_eq(foe.battle.groups.size(), left)
		var seen := {"near": INF, "far": -INF}
		_day(f, func() -> void:
			var men := _men(f, f.horse)
			seen.far = maxf(seen.far, men.map(func(p: Vector2) -> float: return p.y).max())
			seen.near = minf(seen.near, _nearest(men, _men(f, f.def[0]))))
		assert_gt(seen.near, 17.0, "%d left" % left)
		assert_gt(seen.far, 60.0, "%d left: they come out behind him" % left)


func test_horse_that_charged_stand_in_their_cell_the_day_they_regroup() -> void:
	var f := _field("charge")
	var rode: Array[bool] = []
	for day in 3:
		var out := [false]
		_day(f, func() -> void: out[0] = out[0] or (f.layer._build.pieces[f.horse] as Map3DPiece).battle.ride != null)
		rode.append(out[0])
		_settle(f)
		if f.state.battles.is_empty():
			break
		__share = 0.0
		f.layer.refresh()
	assert_eq(rode.slice(0, 2), [true, false])


func test_a_stopped_clock_stops_them_where_they_are() -> void:
	var f := _field("raid_rear")
	for i in 30:
		__share = i / 100.0
		f.layer.step(0.08)
	var at := _men(f, f.horse)
	for i in 30:
		f.layer.step(0.08)
	assert_eq(_men(f, f.horse), at)
	assert_not_null((f.layer._build.pieces[f.horse] as Map3DPiece).battle.ride)


func test_the_ring_keeps_the_blocks_place_while_they_ride() -> void:
	var f := _field("raid_rear")
	f.layer.set_selected([f.horse])
	var horse: Map3DPiece = f.layer._build.pieces[f.horse]
	var ring := horse.build.node.get_node(Map3DUnitGlow.NAME) as Node3D
	var lay := ring.global_position
	var rode := [false]
	_day(f, func() -> void:
		rode[0] = rode[0] or horse.battle.ride != null
		assert_true(ring.visible)
		assert_lt(ring.global_position.distance_to(lay), 0.5, "it stays where the block stands"))
	assert_true(rode[0], "they rode out")


func test_a_raid_strikes_the_unit_behind_and_one_that_is_struck_stays() -> void:
	var battle := Battle.from_dict({"att": ["a", "b"], "def": ["x", "y"], "tactics": {"a": "raid_rear", "x": "strike_flank"},
		"cells": {"a": {"line": 0, "file": 0}, "x": {"line": 0, "file": 0}, "y": {"line": 1, "file": 0}}})
	assert_eq(Map3DBattleRides.drawn_out(battle, {"a": "x"}), {"a": ["x", "y"]})
	battle.ground.cells.erase("y")
	assert_eq(Map3DBattleRides.drawn_out(battle, {"a": "x"}), {"a": ["x", "x"]}, "nobody behind: his own back")
	assert_eq(Map3DBattleRides.drawn_out(battle, {"a": "x", "x": "a"}), {"a": ["x", "x"]}, "he meets them where he stands")
