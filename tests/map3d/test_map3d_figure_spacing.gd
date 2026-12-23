extends GutTest

const SuiteData = preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
## A unit's figures have the same room each on the march, standing and in a battle.


## The nearest-neighbour distance among `points`, world metres.
func _pitch(points: Array) -> float:
	var best := INF
	for i in points.size():
		for j in range(i + 1, points.size()):
			best = minf(best, (points[i] as Vector2).distance_to(points[j]))
	return best


## The widest distance among `points`, world metres.
func _span(points: Array) -> float:
	var best := 0.0
	for i in points.size():
		for j in range(i + 1, points.size()):
			best = maxf(best, (points[i] as Vector2).distance_to(points[j]))
	return best


func test_entering_a_battle_keeps_the_figures_spacing() -> void:
	var repo := SuiteData.open_country(SuiteData.repo())
	repo.balance["map3d_piece_figures"] = 100.0
	repo.balance["map3d_piece_size"] = 1.0
	var state := preload("res://tests/fixtures/battle_scenario.gd").contact(repo, 10)
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.game.state_fn = func() -> GameState: return state
	ctx.cam.view_size = Vector2(2560, 1600)
	ctx.cam.camera = Camera3D.new()
	add_child_autofree(ctx.cam.camera)
	var foe := String(state.foes.keys()[0])
	var here := ctx.to_world(ArmyRoute.position_of(repo, state, Units.row(repo, foe, state)))
	ctx.cam.camera.position = Vector3(here.x, 500, here.y + 500)
	ctx.cam.camera.look_at(Vector3(here.x, 0, here.y))
	var layer := Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
	layer.shown = true
	layer.refresh()
	var xz := func(node: Node3D) -> Vector2: return Vector2(node.global_position.x, node.global_position.z)
	var before := {}
	for code: String in [foe, String(Play.land_regiments(repo, 400)[0])]:
		var block: Map3DPiece = layer.built_piece(code)
		assert_false(block.in_battle())
		var figs: Array = (block.build.figs as Array).map(xz)
		before[code] = [block.build.pitch.x * block.build.node.scale.x, _span(figs)]
		assert_between(_pitch(figs), float(before[code][0]) - 0.5, float(before[code][0]) * 1.5, code + " stands loose")
	assert_false(BattleContacts.discover_contacts(repo, state).is_empty(), "real contact starts the encounter")
	layer.refresh()
	layer.step(0.1)  # the walk-in begins: it lasts its farthest walker's paced length (Map3DBattleWalk.walk_in_s)
	var walk_s := 0.0
	for code: String in before:
		for group: Map3DPiece.Group in layer.built_piece(code).battle.groups:
			walk_s = maxf(walk_s, group.figure.figure.walk.s)
	layer.step(walk_s + 0.1)
	for code: String in before:
		var piece: Map3DPiece = layer.built_piece(code)
		assert_true(piece.in_battle())
		var stood: Array = piece.battle.groups.map(func(group: Map3DPiece.Group) -> Vector2: return xz.call(group.figure.build.node))
		gut.p("%s: room %.2f, crowd %.2f m, battle %.2f / %.2f m" % [code, before[code][0], before[code][1], _pitch(stood), _span(stood)])
		assert_almost_eq(_pitch(stood), piece.battle.shape.pitch.x, 0.5, code + " stands a file's room apart")
		assert_almost_eq(_pitch(stood), float(before[code][0]), float(before[code][0]) * 0.05, code + " keeps its figures' room into the battle")
		assert_lt(_span(stood), float(before[code][1]) * 1.5, code + " spreads no wider in the battle")
