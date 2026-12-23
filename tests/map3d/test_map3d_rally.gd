extends GutTest
## A unit's men walk out of their battle into its block (Map3DRally): nobody jumps, nobody slides.

const SuiteData := preload("res://tests/suite_data.gd")


func test_a_man_moves_only_the_way_he_faces_and_ends_in_his_place() -> void:
	var man := Map3DPiece.RallyMan.new()  # facing -y (world -Z), his place behind him
	var to := Vector2(6, 30)
	var frames := 0
	while frames < 400:
		var was: Vector2 = man.xz
		if Map3DRally.walk(man, to, 1.0, 1.0, 0.2):
			break
		frames += 1
		var step: Vector2 = man.xz - was
		assert_lte(step.length(), 1.0001, "never faster than his pace")
		if not man.there:
			assert_almost_eq(absf(step.cross(Vector2(-sin(man.yaw), -cos(man.yaw)))), 0.0, 1e-4, "never sideways")
	assert_lt(frames, 80, "he arrives")
	assert_eq(man.xz, to)
	assert_almost_eq(angle_difference(man.yaw, 1.0), 0.0, 0.001)


## {repo, state, foe, layer}: a foe's regiment and one of the crown's, drawn in their battle.
func _battle() -> Dictionary:
	var repo := SuiteData.open_country(SuiteData.repo())
	var state := preload("res://tests/fixtures/battle_scenario.gd").contact(repo, 10)
	var foe := String(state.foes.keys()[0])
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.game.state_fn = func() -> GameState: return state
	ctx.cam.view_size = Vector2(2560, 1600)
	ctx.cam.camera = Camera3D.new()
	add_child_autofree(ctx.cam.camera)
	var here := ctx.to_world(ArmyRoute.position_of(repo, state, Units.row(repo, foe, state)))
	ctx.cam.camera.position = Vector3(here.x, 500, here.y + 500)
	ctx.cam.camera.look_at(Vector3(here.x, 0, here.y))
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
	layer.shown = true
	assert_false(BattleContacts.discover_contacts(repo, state).is_empty())
	layer.refresh()
	assert_true(layer.built_piece(foe).in_battle())
	layer._build.same_state = true  # in a running game, not the frame a save was loaded
	return {"repo": repo, "state": state, "foe": foe, "layer": layer}


## The whole way through the layer: the battle over, every figure starts where a man stood, and the
## unit is drawn where it fought, though the kernel has already marched it off.
func test_a_battle_over_walks_the_unit_out() -> void:
	var b := _battle()
	var state: GameState = b["state"]
	var foe: String = b["foe"]
	var layer: Map3DLayerUnits = b["layer"]
	var battle: Map3DPiece = layer.built_piece(foe)
	var stood: Array = Map3DRally.starts_of(battle)
	var fought: Vector2 = layer.shown_positions()[foe]
	state.battles.clear()
	state.foes[foe]["x_m"] = int(state.foes[foe]["x_m"]) + 2000
	var kept := SaveLoad.state_hash(state)
	layer.refresh()
	var piece: Map3DPiece = layer.built_piece(foe)
	assert_false(piece.in_battle())
	assert_eq(layer.shown_positions()[foe], fought, "the unit sets off from where it fought")
	for fig: Node3D in piece.build.figs:
		var at := Vector2(fig.global_position.x, fig.global_position.z)
		assert_true(stood.any(func(s: Map3DPiece.Stand) -> bool: return at.distance_to(s.xz) < 0.1), "from where a man stood")
	var frames := 0
	while piece.rally != null and frames < 3000:
		layer.step(0.033)
		frames += 1
	assert_false(piece.rally != null, "every man is in his place (%d frames)" % frames)
	for i in (piece.build.figs as Array).size():
		assert_almost_eq((piece.build.figs[i] as Node3D).rotation.y, 0.0, 0.001)
		assert_false((piece.build.anims[i] as AnimationPlayer).has_meta("duel"), "and plays with his piece again")
	assert_eq(SaveLoad.state_hash(state), kept, "view only")


## A unit out of sight as its battle ends walks off and fades; it never blinks out.
func test_a_unit_gone_out_of_sight_walks_off_the_field() -> void:
	var b := _battle()
	var layer: Map3DLayerUnits = b["layer"]
	var foe: String = b["foe"]
	var piece: Map3DPiece = layer.built_piece(foe)
	var men: Array = piece.battle.groups.map(func(g: Map3DPiece.Group) -> Node3D: return g.figure.build.node)
	var from: Vector3 = men[0].global_position
	var front := WarFront.facing_vector(int(piece.battle.facing_deg))
	layer._build.part(layer.ctx, layer.ctx.game, foe)
	assert_null(layer.built_piece(foe), "the unit itself is drawn no more")
	for i in 60:
		Map3DRally.step_leaving(b["repo"], layer._build.leaving, {}, 0.033, func(_xz: Vector2) -> float: return 0.0)
	await get_tree().process_frame
	assert_true(men.all(func(m: Variant) -> bool: return is_instance_valid(m)), "its men are still on the field")
	var gone: Vector3 = men[0].global_position - from
	assert_lt(Vector2(gone.x, gone.z).normalized().dot(front), -0.7, "away from the foe")
	for i in 200:
		Map3DRally.step_leaving(b["repo"], layer._build.leaving, {}, 0.033, func(_xz: Vector2) -> float: return 0.0)
	await get_tree().process_frame
	assert_false(men.any(func(m: Variant) -> bool: return is_instance_valid(m)), "and then gone")


func test_a_unit_with_no_man_left_falls() -> void:
	var b := _battle()
	var layer: Map3DLayerUnits = b["layer"]
	var men: Array = layer.built_piece(b["foe"]).battle.groups.map(func(g: Map3DPiece.Group) -> Array: return [g.figure.build.node, g.figure.build.anims[0]])
	(b["state"] as GameState).foes.erase(b["foe"])
	layer._build.part(layer.ctx, layer.ctx.game, b["foe"])
	await get_tree().process_frame
	for man: Array in men:
		assert_true(is_instance_valid(man[0]), "the body outlives its piece")
	for i in men.size():  # one after the other
		assert_string_contains(String((men[i][1] as AnimationPlayer).current_animation), "DEATH")
		layer._duels.falls.step(b["repo"].bal("map3d_fall_apart_s") + 0.001, true, Map3DDuelDriver.tune_of(b["repo"]))


func test_the_commander_leaves_with_his_men() -> void:
	var b := _battle()
	var layer: Map3DLayerUnits = b["layer"]
	var led := 0
	for code: String in layer._build.pieces.keys():
		var rider := Map3DCommanderRider.of_piece(layer._build.pieces[code])
		if rider == null or not layer._build.pieces[code].in_battle():
			continue
		rider.stand()
		var men: int = (layer._build.pieces[code].battle.groups as Array).size()
		layer._build.leaving.clear()
		layer._build.part(layer.ctx, layer.ctx.game, code)
		assert_eq(layer._build.leaving.size(), men + 1)
		var man := layer._build.leaving[-1]
		assert_ne(man.clip, "", "he rides")
		assert_gt(man.speed, 0.0)
		assert_eq(man.node.get_parent(), layer as Node)
		led += 1
	assert_gt(led, 0, "the fixture's battle has a led unit")
