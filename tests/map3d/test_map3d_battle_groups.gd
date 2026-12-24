extends GutTest
## Map3DBattleGroups: a unit in a battle drawn as a block of twelve figures, four files by three
## ranks (Map3DBlock), laid out round the one point the kernel holds for it.

const SuiteData = preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")


## A field battle of the one unit `code`, standing at `at` (whole metres) in the middle of its front
## and facing `facing` degrees; the men it has now are those it entered with.
func _battle_of(state: GameState, code: String, at: Vector2i, facing := 0) -> Battle:
	Regiment.edit_of(state, code).x_m = at.x
	Regiment.edit_of(state, code).y_m = at.y
	var battle := Battle.from_dict({"id": 1, "town": "", "rounds": 0, "place_x_m": at.x, "place_y_m": at.y, "att": [], "def": [code],
		"deployment_axis_deg": facing, "cells": {code: {"line": BattleCells.FRONT, "file": 0}}, "cells_version": 1})
	BattleReport.enroll(state, battle, code, "def")
	state.king_state["x_m"] = at.x  # the king is by: he sees his losses as they fall
	state.king_state["y_m"] = at.y
	return battle


## Where each figure of a placed piece stands from its unit's point: across the block, and ahead.
static func _spots(piece: Map3DPiece) -> Array:
	var face := WarFront.facing_vector(piece.battle.lay_deg)
	return piece.battle.groups.map(func(group: Map3DPiece.Group) -> Vector2:
		var off := group.figure.figure.at.xz - piece.battle.centre
		return Vector2(off.dot(Vector2(-face.y, face.x)), off.dot(face)))


func test_a_unit_stands_in_four_files_by_three_ranks_and_thins_from_the_back() -> void:
	var repo := SuiteData.open_country(SuiteData.repo())
	repo.balance["map3d_battle_walk_s"] = 0.0  # the places themselves, not the walk to them
	var state := Scenario.contact(repo, 10)
	var foe := String(state.foes.keys()[0])
	Personnel.replace(repo, state, foe, 950)
	assert_false(BattleContacts.discover_contacts(repo, state).is_empty(), "real contact starts the battle")
	var battle := BattleSystem.battle_of(state, foe)
	assert_true((battle.ground.cells as Dictionary).has(foe), "the unit holds a cell")
	assert_false(battle.to_dict().has("groups"), "the kernel keeps no figure")
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.game.state_fn = func() -> GameState: return state
	var reg := Units.row(repo, foe, state)
	var frozen := SaveLoad.state_hash(state)
	var sampled := Map3DBattleGroups.sample(ctx, ctx.game, foe)
	assert_eq(sampled["mode"], "groups")
	var rows: Array = sampled["rows"]
	var at := Units.at_m(repo, state, foe)
	assert_eq(rows.size(), 12)
	var men := 0
	for slot: int in rows.size():
		men += int(rows[slot]["count"])
		assert_between(int(rows[slot]["count"]), 83, 84, "slot %d stands for its twelfth" % slot)
		assert_eq(rows[slot]["role"], "front" if slot < 4 else "reserve")
		assert_eq(Vector2i(int(rows[slot]["x_m"]), int(rows[slot]["y_m"])), at, "the kernel's one point")
	assert_eq(men, 1000, "the figures stand for the men the crown reckons he has")
	var piece := Map3DBattleGroups.build(repo, reg, sampled)
	add_child_autofree(piece.build.node)
	Map3DBattleGroups.place(ctx, ctx.cam, piece, Vector2.ZERO, false)
	assert_eq(piece.build.figures, 12)
	assert_eq(Map3DBattleGroups.evidence(piece).size(), 12, "one model a figure")
	var spots := _spots(piece)
	var pitch := piece.battle.shape.pitch
	for slot in 12:
		var ahead: Vector2 = spots[slot % 4]
		@warning_ignore("integer_division")
		assert_almost_eq(spots[slot], ahead - Vector2(0, slot / 4 * pitch.y), Vector2(0.01, 0.01), "slot %d stands behind its file's front man" % slot)
	var files: Array = spots.slice(0, 4).map(func(spot: Vector2) -> float: return spot.x)
	files.sort()
	for i in 3:
		assert_almost_eq(files[i + 1] - files[i], pitch.x, 0.01, "the files stand a pitch apart")
	assert_eq(SaveLoad.state_hash(state), frozen, "drawing leaves the kernel's state as it was")
	# the dead leave the block from its back; those left keep their places
	assert_false(Personnel.move(repo, state, foe, "fit", "dead", 160).has("error"))
	frozen = SaveLoad.state_hash(state)
	var after := Map3DBattleGroups.sample(ctx, ctx.game, foe)
	assert_eq((after["rows"] as Array).size(), 9, "790 men left: he is reckoned at three quarters")
	Map3DBattleGroups.sync(repo, reg, piece, after)
	assert_eq(piece.build.figures, 9)
	Map3DBattleGroups.place(ctx, ctx.cam, piece, Vector2.ZERO, false)
	assert_eq(_spots(piece), spots.slice(0, 9), "a figure lost moves no place")
	assert_eq(SaveLoad.state_hash(state), frozen, "nor does a loss drawn change it")


## The falls of the men lost are shown only for a sample the view knows as a loss.
func test_men_lost_in_a_battle_are_a_loss_to_the_view() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var code := String(state.regiments.keys()[0])
	Personnel.replace(repo, state, code, 950)
	state.battles.assign([_battle_of(state, code, Vector2i(200, 300))])
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.game.state_fn = func() -> GameState: return state
	var piece := Map3DBattleGroups.build(repo, Units.row(repo, code, state), Map3DBattleGroups.sample(ctx, ctx.game, code))
	autofree(piece.build.node)
	assert_false(Map3DFall.is_loss(piece, Map3DBattleGroups.sample(ctx, ctx.game, code)), "nobody lost")
	Personnel.move(repo, state, code, "fit", "wounded", 20)
	assert_true(Map3DFall.is_loss(piece, Map3DBattleGroups.sample(ctx, ctx.game, code)), "twenty lost, no figure fewer")
	Personnel.move(repo, state, code, "fit", "dead", 140)
	assert_true(Map3DFall.is_loss(piece, Map3DBattleGroups.sample(ctx, ctx.game, code)), "and two figures fewer")


func test_real_encounter_retains_ordinary_figure_size_and_returns_to_it() -> void:
	# Scale continuity uses real installed figures on an explicitly open field.
	var repo := SuiteData.open_country(SuiteData.repo())
	var state := Scenario.contact(repo, 10)
	var foe := String(state.foes.keys()[0])
	Regiment.edit_of(state, foe).order = ArmySystem.ORDER_GARRISON
	var own := ""
	for code: String in state.regiments:
		if Vector2(state.regiments[code].x_m, state.regiments[code].y_m).distance_to(
				Vector2(state.foes[foe].x_m, state.foes[foe].y_m)) < 2000:
			own = code
			break
	assert_ne(own, "")
	if own == "": return
	Regiment.edit_of(state, own).order = ArmySystem.ORDER_MARCH
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.game.state_fn = func() -> GameState: return state
	ctx.cam.view_size = Vector2(2560, 1600)
	ctx.cam.camera = Camera3D.new()
	add_child_autofree(ctx.cam.camera)
	ctx.cam.camera.position = Vector3(0, 500, 500)
	ctx.cam.camera.look_at(Vector3.ZERO)
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
	var scales := {}
	for code: String in [own, foe]:
		var piece := layer._build.piece_of(layer.ctx, layer.ctx.game, code)
		layer._walk.put(code, Vector2.ZERO)
		layer._place(code, piece)
		scales[code] = piece.build.node.scale.x
	var contacts := BattleContacts.discover_contacts(repo, state)
	assert_false(contacts.is_empty(), "real contact starts the encounter")
	assert_false(state.battles.is_empty())
	assert_eq(state.battles[0].att, [own], "marching into the enemy garrison makes the player attack")
	var frozen := SaveLoad.state_hash(state)
	for code: String in [own, foe]:
		var piece := layer._build.piece_of(layer.ctx, layer.ctx.game, code)
		assert_true(piece.in_battle())
		layer._place(code, piece)
		for group: Map3DPiece.Group in piece.battle.groups:
			assert_almost_eq(group.figure.build.node.scale.x, float(scales[code]) / repo.bal("map3d_piece_size"), 0.0001,
				code + " keeps its ordinary miniature size on contact")
	assert_eq(SaveLoad.state_hash(state), frozen, "drawing never changes the saved battle")
	state.battles.clear()
	for code: String in [own, foe]:
		var piece := layer._build.piece_of(layer.ctx, layer.ctx.game, code)
		assert_false(piece.in_battle())
		layer._walk.put(code, Vector2.ZERO)
		layer._place(code, piece)
		assert_almost_eq(piece.build.node.scale.x, float(scales[code]), 0.0001)


func test_every_battle_arm_uses_its_ordinary_reference_scale() -> void:
	var repo := SuiteData.repo()
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.cam.view_size = Vector2(2560, 1600)
	var checked := {}
	for reg: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm")):
		var arm := MapRegiments.army_piece(repo, reg)
		if checked.has(arm) or String(reg.get("is_naval", "0")) == "1": continue
		var ordinary := Map3DFormation.of_regiment(repo, reg, 1, 1.6)
		autofree(ordinary.build.node)
		var piece := Map3DBattleGroups.build(repo, reg, {"rows": [
			{"slot": 0, "count": 1, "role": "front", "x_m": 0, "y_m": 0}], "facing_deg": 90})
		add_child_autofree(piece.build.node)
		var reference := Map3DGeometry.distance_for_bar(repo, ctx.meta, repo.bal("map3d_zoom_start_scale"), ctx.cam.view_size.y)
		var expected := Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), ctx.cam.view_size.y,
			reference, ordinary.build.height_m, ordinary.build.size)
		Map3DBattleGroups.place(ctx, ctx.cam, piece, Vector2.ZERO, false)
		assert_almost_eq(piece.battle.groups[0].figure.build.node.scale.x, expected, 0.0001,
			arm + " battle figure keeps its original size")
		checked[arm] = true
	assert_true(checked.has("infantry"))
	assert_true(checked.has("archers"))
	assert_true(checked.has("cavalry"))


func test_only_a_unit_in_a_battle_has_rows() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var code := String(state.regiments.keys()[0])
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.game.state_fn = func() -> GameState: return state
	state.battles.assign([])
	assert_eq(Map3DBattleGroups.sample(ctx, ctx.game, code)["mode"], "fallback", "in no battle it is an ordinary piece")
	assert_eq(Map3DBattleGroups.sample(ctx, ctx.game, code)["rows"], [])
	Personnel.replace(repo, state, code, 0)
	state.battles.assign([_battle_of(state, code, Vector2i(1, 2))])
	assert_eq(Map3DBattleGroups.sample(ctx, ctx.game, code)["mode"], "groups")
	assert_eq(Map3DBattleGroups.sample(ctx, ctx.game, code)["rows"], [], "no fit man, no figure")
	Personnel.replace(repo, state, code, 1)
	var sampled := Map3DBattleGroups.sample(ctx, ctx.game, code)
	assert_eq((sampled["rows"] as Array).size(), 12, "a unit starts its battle as a full block, whatever its headcount")
	assert_eq([sampled["rows"][0]["x_m"], sampled["rows"][0]["y_m"]], [1, 2], "round the unit's point")
	var reloaded := Scenario.roundtrip(state)
	ctx.game.state_fn = func() -> GameState: return reloaded
	assert_eq(Map3DBattleGroups.sample(ctx, ctx.game, code), sampled, "a save read back draws alike")


func test_hand_computed_world_points_and_facing() -> void:
	var repo := SuiteData.repo()
	repo.map_info["distance_unit"] = "km"
	repo.map_info["distance_scale"] = "0.01"
	repo.balance["map3d_battle_walk_s"] = 0.0   # the points and facing themselves, not the walk to them
	var ctx := Map3DContext.new(repo, {"pack_origin": [-100, 50], "m_per_px": 2.0})
	ctx.height_fn = func(xz: Vector2) -> float: return xz.x * 0.1
	var reg: Dictionary = MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"))[0]
	var sample := {"mode": "groups", "rows": [
		{"slot": 1, "count": 50, "role": "front", "x_m": 200, "y_m": 300},
		{"slot": 5, "count": 1, "role": "reserve", "x_m": 200, "y_m": 300}], "facing_deg": 0}
	var piece: Map3DPiece = Map3DBattleGroups.build(repo, reg, sample)
	var parent := Node3D.new()
	add_child_autofree(parent)
	parent.rotation = Vector3(0.2, 0.3, 0.1)
	parent.scale = Vector3.ONE * 3.0
	parent.add_child(piece.build.node)
	Map3DBattleGroups.stand_on(piece, Vector2(-60, 110))
	for facing: int in [0, 90, 180, 270, 37]:
		piece.battle.facing_deg = facing
		piece.battle.lay_deg = facing
		Map3DBattleGroups.place(ctx, ctx.cam, piece, Vector2(-70, 100), false)
		ctx.cam.distance += 500.0
		ctx.cam.target += Vector2(10, 20)
		var evidence: Array = Map3DBattleGroups.evidence(piece)
		var shape := piece.battle.shape
		var face := WarFront.facing_vector(facing)
		var right := Vector2(-face.y, face.x)
		# slot 1 is the third of the four files: half a pitch right of the block's middle
		var front := Vector2(-60, 110) + right * (shape.side + 0.5 * shape.pitch.x) + face * shape.front
		var xz := func(row: Dictionary) -> Vector2: return Vector2(row["xz_world"][0], row["xz_world"][1])
		assert_almost_eq(xz.call(evidence[0]), front, Vector2(0.001, 0.001), "facing %d" % facing)
		assert_almost_eq(xz.call(evidence[1]), front - face * shape.pitch.y, Vector2(0.001, 0.001), "facing %d: a rank behind" % facing)
		assert_almost_eq(float(evidence[1]["y_world"]) - float(evidence[0]["y_world"]), -face.x * shape.pitch.y * 0.1, 0.001, "each on its own ground")
		var expected := Map3DUnits.facing_yaw(face, 55.0)
		assert_almost_eq(wrapf(float(evidence[0]["yaw_rad"]) - expected, -PI, PI), 0.0, 0.0001)
	piece.battle.facing_deg = 217  # broken, it turns to leave
	Map3DBattleGroups.place(ctx, ctx.cam, piece, Vector2(-70, 100), false)
	var turned: Array = Map3DBattleGroups.evidence(piece)
	assert_almost_eq(wrapf(float(turned[0]["yaw_rad"]) - Map3DUnits.facing_yaw(WarFront.facing_vector(217)), -PI, PI), 0.0, 0.0001)
	assert_almost_eq(Vector2(turned[0]["xz_world"][0], turned[0]["xz_world"][1]).distance_to(piece.battle.centre + \
		Vector2(-WarFront.facing_vector(37).y, WarFront.facing_vector(37).x) * (piece.battle.shape.side + 0.5 * piece.battle.shape.pitch.x) \
		+ WarFront.facing_vector(37) * piece.battle.shape.front), 0.0, 0.001, "and turns about in its rank, its place kept")


func test_a_unit_starts_as_twelve_figures_whatever_its_headcount() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var code := String(state.regiments.keys()[0])
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.game.state_fn = func() -> GameState: return state
	var men := [0, 1, 100, 101, 900, 1000]
	var wants := [0, 12, 12, 12, 12, 12]
	for i: int in men.size():
		Personnel.replace(repo, state, code, men[i])
		state.battles.assign([_battle_of(state, code, Vector2i(200, 300))])
		var sample := Map3DBattleGroups.sample(ctx, ctx.game, code)
		assert_eq(sample["mode"], "groups")
		assert_eq(sample["rows"].size(), wants[i], "%d men" % men[i])
		assert_eq((sample["rows"] as Array).reduce(func(sum: int, row: Dictionary) -> int: return sum + int(row["count"]), 0), men[i],
			"the figures stand for every fit man")
		var piece := Map3DBattleGroups.build(repo, Units.row(repo, code, state), sample)
		autofree(piece.build.node)
		assert_eq(piece.build.figures, wants[i])
	assert_eq(Map3DFormation.counts(10000, 100).size(), 100, "the count is not bound by the most men a unit may hold")
	# a unit past that most is never made, so no block is drawn larger than its cell
	var origin: MilitaryCohort = state.military_cohorts[state.military_rosters[code].cohort_ids[0]]
	var path := MilitaryPopulation.path(origin.source_province, origin.source_population_field)
	state.world[path] = maxi(int(WorldLedger.value_of(repo, state, path)), MilitaryPopulation.occupied(state, origin.source_province, origin.source_population_field) + 20000)
	var before := SaveLoad.state_hash(state)
	var refused := MilitaryRoster.mobilize(repo, state, "oversized-model-input", [{"id": "oversized-model-input", "unit_code": code,
		"source_province": origin.source_province, "source_population_field": origin.source_population_field,
		"identity": "commoner", "stage": "active", "count": 10000}], "Rejected oversized model fixture")
	assert_true(refused.has("error"))
	assert_eq(SaveLoad.state_hash(state), before)


func test_a_unit_moved_or_turned_on_the_same_day_is_drawn_anew() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var code := String(state.regiments.keys()[0])
	var battle := _battle_of(state, code, Vector2i(200, 300), 90)
	state.battles.assign([battle])
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.game.state_fn = func() -> GameState: return state
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
	var key := Map3DUnitBuild.roster_key(layer.ctx, layer.ctx.game)
	var drawn: Array = Map3DBattleGroups.sample(ctx, ctx.game, code)["key"]
	Regiment.edit_of(state, code).x_m += 30
	assert_ne(Map3DUnitBuild.roster_key(layer.ctx, layer.ctx.game), key, "the unit's step is seen without camera motion")
	assert_ne(Map3DBattleGroups.sample(ctx, ctx.game, code)["key"], drawn, "and its figures are placed anew")
	key = Map3DUnitBuild.roster_key(layer.ctx, layer.ctx.game)
	drawn = Map3DBattleGroups.sample(ctx, ctx.game, code)["key"]
	BattleSystem.edit_by_id(state, battle.id).ground.deployment_axis_deg = 37
	assert_ne(Map3DUnitBuild.roster_key(layer.ctx, layer.ctx.game), key, "the way the lines face is seen too")
	assert_ne(Map3DBattleGroups.sample(ctx, ctx.game, code)["key"], drawn)
	assert_eq(Map3DBattleGroups.sample(ctx, ctx.game, code)["facing_deg"], 37)


func test_only_units_in_sight_expose_rows() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var own := String(state.regiments.keys()[0])
	var foe := String(state.foes.keys()[0])
	var battle := _battle_of(state, own, Vector2i(200, 300))
	Regiment.edit_of(state, foe).x_m = -1000000
	Regiment.edit_of(state, foe).y_m = -1000000
	battle.att.assign([foe])
	battle.ground.cells[foe] = {"line": BattleCells.FRONT, "file": 0}
	state.battles.assign([battle])
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.game.state_fn = func() -> GameState: return state
	assert_gt(ArmySystem.fit_count(repo, state, foe), 0, "the hidden foe has men to draw")
	assert_eq(Map3DBattleGroups.sample(ctx, ctx.game, foe)["rows"], [])
	assert_eq(Map3DBattleGroups.sample(ctx, ctx.game, Sighting.GHOST_CODE + foe)["rows"], [])
	assert_eq(Map3DBattleGroups.sample(ctx, ctx.game, "hidden")["rows"], [], "nor has a code nobody bears")
	var before := Map3DBattleGroups.sample(ctx, ctx.game, own)
	assert_gt((before["rows"] as Array).size(), 0)
	Regiment.edit_of(state, foe).x_m += 300
	Regiment.edit_of(state, foe).facing_deg = 90
	assert_eq(Map3DBattleGroups.sample(ctx, ctx.game, own), before, "a hidden foe's step changes nothing of what is seen")
	assert_eq(Map3DBattleGroups.sample(ctx, ctx.game, foe)["rows"], [])


func test_reload_and_casualty_remove_stale_nodes() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var code := String(state.regiments.keys()[0])
	Personnel.replace(repo, state, code, 201)
	state.battles.assign([_battle_of(state, code, Vector2i(200, 300))])
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.game.state_fn = func() -> GameState: return state
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
	var piece := layer._build.piece_of(layer.ctx, layer.ctx.game, code)
	assert_true(piece.in_battle())
	if not piece.in_battle():
		return
	var survivor: Node3D = piece.battle.groups[0].figure.build.node
	var animator: AnimationPlayer = piece.battle.groups[0].figure.build.anims[0]
	var phase := animator.current_animation_position
	var removed: Node3D = piece.battle.groups[11].figure.build.node
	Personnel.move(repo, state, code, "fit", "wounded", 17)  # a twelfth of 201 men
	piece = layer._build.piece_of(layer.ctx, layer.ctx.game, code)
	assert_eq(piece.build.figures, 11)
	assert_eq(piece.battle.groups[0].figure.build.node, survivor, "those left keep their models")
	assert_true(removed.is_queued_for_deletion())
	assert_almost_eq(animator.current_animation_position, phase, 0.0001, "and play on where their clips are")
	state.battles.assign([])
	piece = layer._build.piece_of(layer.ctx, layer.ctx.game, code)
	assert_false(piece.in_battle(), "leaving battle restores the ordinary piece")
	assert_false(layer._walk.has_day(code), "no stale march forecast across mode changes")
	layer._build.drop(code)
	assert_false(layer.has_piece(code))


func test_group_mode_preserves_unit_seams() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var code := String(state.regiments.keys()[0])
	Personnel.replace(repo, state, code, 101)
	state.battles.assign([_battle_of(state, code, Vector2i.ZERO, 90)])
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.game.state_fn = func() -> GameState: return state
	ctx.cam.camera = Camera3D.new()
	add_child_autofree(ctx.cam.camera)
	ctx.cam.camera.position = Vector3(0, 500, 500)
	ctx.cam.camera.look_at(Vector3.ZERO)
	ctx.cam.view_size = Vector2(1920, 1080)
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
	var piece := layer._build.piece_of(layer.ctx, layer.ctx.game, code)
	assert_true(piece.in_battle())
	if not piece.in_battle():
		return
	layer._walk.put(code, Vector2.ZERO)
	layer._place(code, piece)
	assert_true(layer.has_piece(code))
	assert_eq(layer.drawn_count(), 1, "a block of models remains one selectable unit")
	assert_eq(layer.shown_positions()[code], Vector2.ZERO, "WAR ROOM receives the unit anchor")
	assert_eq(piece.build.model, MapRegiments.army_piece(repo, Units.row(repo, code, state)), "sound still looks up the arm")
	assert_eq(piece.build.node.basis.get_scale(), Vector3.ONE)
	assert_gt(piece.seat.camp_scale, 0.0, "camp scale must retain the ordinary model reference scale")
	assert_true(layer.has_method("group_geometry"))
	if layer.has_method("group_geometry"):
		assert_eq(layer.group_geometry()[code].size(), 12)
	assert_eq(layer.screen_rects().keys(), [code])
	var child: Node3D = piece.battle.groups[0].figure.build.node
	var source_xz := Vector2(child.global_position.x, child.global_position.z)
	var source_scale := child.scale.x
	var camp_before: float = piece.seat.camp_scale
	assert_not_null(layer.get("figure_footprint_gap"))
	if layer.get("figure_footprint_gap") == null: return
	layer.set("figure_footprint_gap", 0.8)
	layer._place(code, piece)
	assert_almost_eq(child.scale.x, source_scale, 0.0001, "legacy footprint setting cannot resize battle figures")
	assert_eq(Vector2(child.global_position.x, child.global_position.z), source_xz)
	assert_eq(piece.seat.camp_scale, camp_before)
	var state_hash := SaveLoad.state_hash(state)
	layer._build.live = [code]
	layer._build.roster_was = Map3DUnitBuild.roster_key(layer.ctx, layer.ctx.game)
	layer.shown = true
	layer.step(0.0)
	ctx.cam.camera_moved.emit()
	assert_eq(SaveLoad.state_hash(state), state_hash, "refresh/paused step/camera operations remain read-only")
	for group: Map3DPiece.Group in piece.battle.groups:
		var node: Node3D = group.figure.build.node
		var screen := ctx.cam.camera.unproject_position(node.global_position) / ctx.cam.viewport_px_scale()
		assert_true((layer.screen_rects()[code] as Rect2).grow(0.01).has_point(screen), "rear group is in its unit hit box")


func test_group_signal_uses_built_dimensions_and_camp_keeps_ordinary_scale() -> void:
	var repo := SuiteData.repo()
	var reg: Dictionary = MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"))[0]
	var sampled := {"mode": "groups", "rows": [
		{"slot": 0, "count": 1, "role": "front", "x_m": 200, "y_m": 300}], "facing_deg": 90}
	var piece := Map3DBattleGroups.build(repo, reg, sampled)
	add_child_autofree(piece.build.node)
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.cam.view_size = Vector2(1920, 1080)
	Map3DBattleGroups.place(ctx, ctx.cam, piece, Vector2.ZERO, false)
	var ordinary := Map3DFormation.of_regiment(repo, reg, 1, 1.6)
	autofree(ordinary.build.node)
	var reference := Map3DGeometry.distance_for_bar(repo, ctx.meta, repo.bal("map3d_zoom_start_scale"), ctx.cam.view_size.y)
	var expected := Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), ctx.cam.view_size.y, reference,
		ordinary.build.height_m, ordinary.build.size)
	assert_almost_eq(float(piece.seat.camp_scale), expected, 0.0001)
	var empty := Map3DBattleGroups.build(repo, reg, {"rows": [], "facing_deg": 0})
	add_child_autofree(empty.build.node)
	Map3DBattleGroups.place(ctx, ctx.cam, empty, Vector2.ZERO, false)
	assert_almost_eq(float(empty.seat.camp_scale), expected, 0.0001, "zero fit retains the ordinary camp scale too")
	var child: Map3DPiece = piece.battle.groups[0].figure
	assert_almost_eq(piece.height_m(), float(child.build.height_m) * child.build.node.scale.x, 0.0001)
	var root := Node3D.new()
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	root.add_child(mesh)
	mesh.owner = root
	var scene := PackedScene.new()
	scene.pack(root)
	root.free()
	var signals := Map3DBattleSignals.new()
	signals.apply_snapshot({"battle_signals": [{"key": "flag", "kind": "refusal", "unit_code": "own"}]})
	signals.sync({"own": piece}, {"refusal": scene}, 1.0, 1.5, repo, func(_xz: Vector2) -> float: return 20.0)
	assert_eq(signals.count(), 1)
	var flag: Node3D = piece.build.node.get_child(1)
	assert_almost_eq(flag.scale.y, piece.height_m(), 0.0001, "identity aggregate supplies built-world height")


func test_physical_footprint_measures_nested_model_transforms() -> void:
	var helper: GDScript = load("res://scripts/map3d/map3d_battle_groups.gd")
	assert_true(helper.has_method("model_bounds"))
	if not helper.has_method("model_bounds"):
		return
	var root := Node3D.new()
	autofree(root)
	var figure := Node3D.new()
	figure.position.x = 2.0
	figure.scale = Vector3.ONE * 2.0
	root.add_child(figure)
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1, 2, 3)
	mesh.mesh = box
	figure.add_child(mesh)
	var measured: AABB = helper.model_bounds(root)
	assert_eq(measured.position, Vector3(1, -2, -3))
	assert_eq(measured.size, Vector3(2, 4, 6))


func test_evidence_bounds_enclose_actual_rotated_model() -> void:
	var repo := SuiteData.repo()
	var reg: Dictionary = MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"))[0]
	var piece := Map3DBattleGroups.build(repo, reg, {"rows": [
		{"slot": 0, "count": 1, "role": "front", "x_m": 200, "y_m": 300}], "facing_deg": 37})
	add_child_autofree(piece.build.node)
	var ctx := Map3DContext.new(repo, {"pack_origin": [-100, 50], "m_per_px": 2.0})
	Map3DBattleGroups.place(ctx, ctx.cam, piece, Vector2.ZERO, false)
	var child: Map3DPiece = piece.battle.groups[0].figure
	var node: Node3D = child.build.node
	var bounds := Map3DBattleGroups.model_bounds(node)
	var values: Array = Map3DBattleGroups.evidence(piece)[0]["bounds_world"]
	var drawn := Rect2(values[0], values[1], values[2], values[3]).grow(0.0001)
	for i in 8:
		var world := node.global_transform * bounds.get_endpoint(i)
		assert_true(drawn.has_point(Vector2(world.x, world.z)), "bounds must include rotated rectangle corners")


func test_stale_nodes_cannot_export_hidden_live_groups() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var foe := String(state.foes.keys()[0])
	Personnel.replace(repo, state, foe, 1)
	state.battles.assign([_battle_of(state, foe, Vector2i(-1000000, -1000000), 90)])
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.game.state_fn = func() -> GameState: return state
	ctx.game.dev = true
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
	var piece := layer._build.piece_of(layer.ctx, layer.ctx.game, foe)
	Map3DBattleGroups.place(ctx, ctx.cam, piece, Vector2.ZERO, false)
	assert_true(layer.group_geometry().has(foe))
	ctx.game.dev = false
	assert_eq(layer.group_geometry(), {}, "lost admission is enforced even before next roster refresh")


func test_signal_resizes_when_physical_model_scale_changes() -> void:
	var repo := SuiteData.repo()
	var reg: Dictionary = MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"))[0]
	var piece := Map3DBattleGroups.build(repo, reg, {"rows": [
		{"slot": 0, "count": 1, "role": "front", "x_m": 200, "y_m": 300}], "facing_deg": 90})
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.add_child(piece.build.node)
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.cam.view_size = Vector2(1920, 1080)
	layer.bind(ctx, ctx.cam, ctx.game)
	layer._build.pieces["own"] = piece
	var model := Node3D.new()
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	model.add_child(mesh)
	mesh.owner = model
	var scene := PackedScene.new()
	scene.pack(model)
	model.free()
	layer.battle_refusal_flag = scene
	layer._battle.apply_snapshot({"battle_signals": [{"key": "flag", "kind": "refusal", "unit_code": "own"}]})
	Map3DBattleGroups.place(ctx, ctx.cam, piece, Vector2.ZERO, false)
	layer._sync_battle_signals()
	Map3DBattleGroups.place(ctx, ctx.cam, piece, Vector2.ZERO, false)
	layer._sync_battle_signals()
	var flag: Node3D = layer._battle._nodes["flag"]
	assert_almost_eq(flag.scale.y, piece.height_m(), 0.0001)


func test_ghost_nodes_keep_last_known_geometry_after_hidden_mutation() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var foe := String(state.foes.keys()[0])
	Regiment.edit_of(state, foe).x_m = -1000000
	Regiment.edit_of(state, foe).y_m = -1000000
	Sighting.record(state, foe, Sighting.from_dict({"kind": Sighting.KIND_UNIT, "code": foe, "x_m": 200, "y_m": 300,
		"day": state.absolute_day(), "source": Sighting.SEEN, "men": 1000}))
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.game.state_fn = func() -> GameState: return state
	ctx.cam.view_size = Vector2(1920, 1080)
	ctx.cam.camera = Camera3D.new()
	add_child_autofree(ctx.cam.camera)
	ctx.cam.camera.position = Vector3(0, 500, 500)
	ctx.cam.camera.look_at(Vector3.ZERO)
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
	layer._build._cut(layer.ctx, layer.ctx.game)
	var key := Sighting.GHOST_CODE + foe
	assert_true(layer.has_piece(key))
	var piece := layer.built_piece(key)
	layer._place(key, piece)
	var node: Node3D = piece.build.node
	var before := node.global_transform
	var reference := Map3DGeometry.distance_for_bar(repo, ctx.meta, repo.bal("map3d_zoom_start_scale"), ctx.cam.view_size.y)
	var old_scale := Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), ctx.cam.view_size.y, reference, piece.build.height_m, piece.build.size * repo.bal("map3d_piece_size"))
	assert_almost_eq(node.scale.x, old_scale, 0.001, "a ghost is a piece like any other")
	assert_almost_eq(float(piece.seat.camp_scale), old_scale, 0.001)
	ctx.cam.distance *= 2.0
	ctx.cam.target += Vector2(20, 30)
	layer._place(key, piece)
	assert_eq(node.global_transform, before, "view-only camera changes do not resize or move a ghost")
	var figures: int = piece.build.figures
	state.battles.assign([_battle_of(state, foe, Vector2i(-1030000, -1000000), 180)])
	Personnel.replace(repo, state, foe, 1)
	layer._build._cut(layer.ctx, layer.ctx.game)
	layer._place(key, layer.built_piece(key))
	assert_eq(layer.built_piece(key).build.node, node)
	assert_eq(node.global_transform, before, "hidden live movement/facing/losses cannot move a ghost")
	assert_eq(layer.built_piece(key).build.figures, figures, "ghost keeps its existing last-known presentation")
	assert_false(layer.built_piece(key).in_battle())
	assert_eq(layer.group_geometry(), {})


func test_physical_groups_keep_informed_attack_chains_and_slot_keys() -> void:
	var repo := SuiteData.repo()
	repo.balance["map3d_unit_chain_rest_min_s"] = 0.0
	repo.balance["map3d_unit_chain_rest_max_s"] = 0.0
	var reg: Dictionary = {}
	for row: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm")):
		if MapRegiments.army_piece(repo, row) == "infantry":
			reg = row
			break
	assert_false(reg.is_empty())
	if reg.is_empty():
		return
	var piece := Map3DBattleGroups.build(repo, reg, {"rows": [
		{"slot": 7, "count": 50, "role": "front", "x_m": 200, "y_m": 300},
		{"slot": 9, "count": 1, "role": "reserve", "x_m": 230, "y_m": 340}], "facing_deg": 90})
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.add_child(piece.build.node)
	var lctx := Map3DContext.new(repo, {})
	layer.bind(lctx, lctx.cam, lctx.game)
	layer._build.pieces["unit"] = piece
	layer.play("unit", "ATTACK")
	for group: Map3DPiece.Group in piece.battle.groups:
		var anim: AnimationPlayer = group.figure.build.anims[0]
		assert_true(anim.has_meta("chain"), "informed battle attack retains the arm's authored clip chain")
		if anim.has_meta("chain"):
			assert_eq(Map3DClipChain.playing(anim).code, "unit:" + str(group["slot"]))
	layer.play("unit", "GARRISON")
	# Drain cancelled fixture guards before freeing their animation players.
	await wait_process_frames(2)


func test_nonbattle_fit_count_and_same_day_recovery_rebuild() -> void:
	var repo := SuiteData.repo()
	repo.balance["map3d_piece_figures"] = 100.0
	var state := SuiteData.campaign(repo, 7)
	var reg: Dictionary = MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), state)[0]
	var code := String(reg.regiment_code)
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.game.state_fn = func() -> GameState: return state
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.ctx = ctx
	layer.cam = ctx.cam
	layer.game = ctx.game
	var want := [0, 1, 1, 2, 9, 10]
	var ns := [0, 1, 100, 101, 900, 1000]
	for i: int in ns.size():
		Personnel.replace(repo, state, code, ns[i])
		var piece: Map3DPiece = layer._build.piece_of(layer.ctx, layer.ctx.game, code)
		assert_eq(piece.build.figures if piece != null else 0, int(want[i]), "fit=%d" % ns[i])
	Personnel.replace(repo, state, code, 1000)
	Personnel.move(repo, state, code, "fit", "wounded", 100)
	var key: Array = Map3DUnitBuild.roster_key(layer.ctx, layer.ctx.game).duplicate(true)
	Personnel.move(repo, state, code, "wounded", "fit", 100)
	assert_ne(Map3DUnitBuild.roster_key(layer.ctx, layer.ctx.game), key, "same-day fit changes invalidate ordinary formations")
	assert_eq(int(layer._build.piece_of(layer.ctx, layer.ctx.game, code).build.figures), 10)


func test_zero_fit_has_no_model_hit_box_and_fleet_keeps_counter_path() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var code := String(state.regiments.keys()[0])
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.game.state_fn = func() -> GameState: return state
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
	Personnel.replace(repo, state, code, 0)
	state.battles.assign([_battle_of(state, code, Vector2i.ZERO)])
	var piece := layer._build.piece_of(layer.ctx, layer.ctx.game, code)
	layer._walk.put(code, Vector2.ZERO)
	layer._place(code, piece)
	assert_false(layer.screen_rects().has(code), "a block with no figure has no pick box")
	for reg: Dictionary in ctx.game.regiments():
		if String(reg.get("is_naval", "0")) != "1": continue
		var fleet := String(reg.regiment_code)
		state.battles.assign([_battle_of(state, fleet, Vector2i.ZERO)])
		assert_null(layer._build.piece_of(layer.ctx, layer.ctx.game, fleet), "a fleet has no soldier piece to hide its counter")
		return
	fail_test("fixture needs a fleet")


## A battle under way in a save from before the cells keeps rows of men the map does not read: its units
## are drawn from their points before the battle is laid out anew and after.
func test_an_older_saves_battle_is_drawn_from_its_units_points() -> void:
	var repo := SuiteData.open_country(SuiteData.repo())
	var state := Scenario.contact(repo, 10)
	var foe := String(state.foes.keys()[0])
	Personnel.replace(repo, state, foe, 1000)
	assert_false(BattleContacts.discover_contacts(repo, state).is_empty())
	var battle := BattleSystem.battle_of(state, foe)
	battle.ground = Battle.Ground.new()
	battle.pending_round = {"roll": 7}
	battle.extra.merge({"groups": {foe: [{"slot": 0, "count": 1000, "role": "front", "x_m": 0, "y_m": 0}]},
		"group_facing": {foe: 0}, "group_size_version": 2, "group_size_men": 1000})
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.game.state_fn = func() -> GameState: return state
	var frozen := SaveLoad.state_hash(state)
	var first := func(sampled: Dictionary) -> Vector2i: return Vector2i(int(sampled["rows"][0]["x_m"]), int(sampled["rows"][0]["y_m"]))
	for laid_out: bool in [false, true]:
		if laid_out:
			battle.pending_round = {}
			assert_eq(MilitaryReorganization.reconcile(repo, state).status, "complete")
			battle = BattleSystem.battle_of(state, foe)
			assert_gt(battle.ground.cells_version, 0)
			assert_false(battle.to_dict().has("groups"))
		var sampled := Map3DBattleGroups.sample(ctx, ctx.game, foe)
		assert_eq(sampled["mode"], "groups")
		assert_eq((sampled["rows"] as Array).size(), 12, "a full block, whatever size the save names")
		assert_eq(first.call(sampled), Units.at_m(repo, state, foe), "round the unit's point")
		if not laid_out:
			assert_eq(SaveLoad.state_hash(state), frozen, "drawing an older battle does not lay it out")


func test_every_ordinary_arm_retains_original_readable_scale() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.game.state_fn = func() -> GameState: return state
	ctx.cam.view_size = Vector2(1280, 720)
	ctx.cam.camera = Camera3D.new()
	add_child_autofree(ctx.cam.camera)
	ctx.cam.camera.position = Vector3(0, 100, 100)
	ctx.cam.camera.look_at(Vector3.ZERO)
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
	var checked := {}
	for reg: Dictionary in ctx.game.regiments():
		var arm := MapRegiments.army_piece(repo, reg)
		if checked.has(arm) or String(reg.get("is_naval", "0")) == "1": continue
		var code := String(reg.regiment_code)
		var piece := layer._build.piece_of(layer.ctx, layer.ctx.game, code)
		if piece == null: continue
		layer._walk.put(code, Vector2.ZERO)
		layer._place(code, piece)
		var reference := Map3DGeometry.distance_for_bar(repo, ctx.meta, repo.bal("map3d_zoom_start_scale"), ctx.cam.view_size.y)
		var expected := Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), ctx.cam.view_size.y, reference, piece.build.height_m, piece.build.size * repo.bal("map3d_piece_size"))
		assert_almost_eq(piece.build.node.scale.x, expected, 0.0001, arm + " original scale")
		checked[arm] = true
	assert_true(checked.has("infantry"))
	assert_true(checked.has("archers"))
	assert_true(checked.has("cavalry"))
	var ordinary: Map3DPiece = layer._build.pieces.values()[0]
	var ordinary_code := String(layer._build.pieces.keys()[0])
	var node: Node3D = ordinary.build.node
	var scale_before := node.scale.x
	var camp_before: float = ordinary.seat.camp_scale
	assert_not_null(layer.get("figure_footprint_gap"), "legacy scene property remains compatible")
	if layer.get("figure_footprint_gap") == null: return
	layer.set("figure_footprint_gap", 0.8)
	layer._place(ordinary_code, ordinary)
	assert_almost_eq(node.scale.x, scale_before, 0.0001, "physical battle spacing cannot resize ordinary figures")
	assert_eq(ordinary.seat.camp_scale, camp_before)
	var capped_scale := node.scale.x
	layer.formation_gap = 3.2
	layer._place(ordinary_code, ordinary)
	assert_eq(node.scale.x, capped_scale, "layout spacing cannot shrink the per-figure ceiling")


func test_glow_follows_each_figure() -> void:
	# a selected unit's men are lit where they are drawn, on a walk too, and each has its own pick box
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var reg: Dictionary = MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), state)[0]
	var code := String(reg["regiment_code"])
	state.battles.assign([_battle_of(state, code, Vector2i(200, 300))])
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.game.state_fn = func() -> GameState: return state
	var camera := Camera3D.new()
	add_child_autofree(camera)
	camera.look_at_from_position(Vector3(0, 400, 400), Vector3.ZERO)
	ctx.cam.camera = camera
	var piece := Map3DBattleGroups.build(repo, reg, Map3DBattleGroups.sample(ctx, ctx.game, code))
	add_child_autofree(piece.build.node)
	var fighter: Map3DPiece = piece.battle.groups[-1].figure
	fighter.figure.at = Map3DPiece.Stand.new(Map3DBattleGroups.stand_xz(ctx, piece, piece.battle.groups[-1]) + Vector2(3, 2), 0.0)
	Map3DBattleGroups.place(ctx, ctx.cam, piece, Vector2.ZERO, true)
	for group: Map3DPiece.Group in piece.battle.groups:
		var node: Node3D = group.figure.build.node
		var glow := node.get_node_or_null(Map3DUnitGlow.NAME) as Node3D
		assert_true(glow != null and glow.visible, "slot %d is lit" % int(group["slot"]))
		assert_almost_eq(Vector2(glow.global_position.x, glow.global_position.z).distance_to(
			Vector2(node.global_position.x, node.global_position.z)), 0.0, 1e-3, "under its own soldier as drawn")
	Map3DBattleGroups.boxes(ctx, ctx.cam, piece)
	assert_eq((piece.battle.figure_rects as Array).size(), (piece.battle.groups as Array).size(), "one pick box per drawn soldier")
