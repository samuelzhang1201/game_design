extends GutTest
## Map3DHudStrength: the one bar over each unit in a battle.

const SuiteData = preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")

var repo: DataRepository
var state: GameState
var ctx: Map3DContext
var hud: Map3DHudStrength
var layer: Map3DLayerUnits
var own := ""
var foe := ""


func before_each() -> void:
	repo = SuiteData.open_country(SuiteData.repo())
	state = Scenario.contact(repo, 10)
	foe = String(state.foes.keys()[0])
	for code: String in state.regiments:
		if Units.within(Units.at_m(repo, state, code), Units.at_m(repo, state, foe), 2000):
			own = code


## The two units in a battle, the king by, each drawn, and the bars' layer before them.
func _stand(ours: int, theirs: int) -> void:
	Personnel.replace(repo, state, own, ours)
	Personnel.replace(repo, state, foe, theirs)
	BattleContacts.discover_contacts(repo, state)
	state.king_state["x_m"] = Units.at_m(repo, state, own).x
	state.king_state["y_m"] = Units.at_m(repo, state, own).y
	ctx = Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.game.state_fn = func() -> GameState: return state
	ctx.cam.view_size = Vector2(1280, 720)
	ctx.cam.distance = 600.0
	ctx.cam.camera = Camera3D.new()
	add_child_autofree(ctx.cam.camera)
	layer = Map3DLayerUnits.new()
	add_child_autofree(layer)
	layer.shown = true
	layer.bind(ctx, ctx.cam, ctx.game)
	layer.refresh()
	var at := layer.built_piece(own).build.node.global_position
	ctx.cam.camera.position = at + Vector3(0, 400, 400)
	ctx.cam.camera.look_at(at)
	hud = Map3DHudStrength.new()
	add_child_autofree(hud)
	hud.bind(ctx, Map3DHudSources.new(Map3DDisplayMode.new(), layer, null, null, null, ctx.game, ctx.cam))


func _bar(code: String) -> Map3DHudStrength.Bar:
	for bar in hud.bars():
		if bar.code == code:
			return bar
	return null


func test_a_full_and_a_weak_unit_differ_at_a_glance() -> void:
	_stand(300, 1000)
	var weak := _bar(own)
	var strong := _bar(foe)
	assert_eq(hud.bars().size(), 2, "one bar a unit")
	assert_eq(weak.full_px, strong.full_px, "one measure for every bar")
	assert_almost_eq(weak.men, 0.3, 1e-4)
	assert_almost_eq(strong.men, 1.0, 1e-4)
	hud.max_px = hud.min_px
	assert_gt((_bar(foe).men - _bar(own).men) * hud.min_px, 20.0, "even at its smallest, more than twenty px apart")
	assert_eq(layer.built_piece(own).build.figures, 12, "while both blocks came full")
	assert_eq(layer.built_piece(foe).build.figures, 12)


func test_a_bar_shortens_and_its_mark_stays() -> void:
	_stand(800, 1000)
	Personnel.move(repo, state, own, "fit", "dead", 200)
	Personnel.move(repo, state, foe, "fit", "dead", 260)
	layer.refresh()
	var ours := _bar(own)
	assert_almost_eq(ours.men, 0.6, 1e-4)
	assert_almost_eq(ours.brought, 0.8, 1e-4, "the mark at what it brought")
	assert_eq(ours.steps, 0, "his own men are counted")
	var theirs := _bar(foe)
	assert_eq([theirs.men, theirs.brought, theirs.steps], [0.75, 1.0, 4], "a foe in quarters")
	assert_eq(layer.built_piece(foe).build.figures, 9, "and as many men gone from his block")
	assert_false(theirs.shaken)
	assert_ne(ours.hue, theirs.hue)


func test_a_bar_stands_over_its_block_and_goes_with_the_battle() -> void:
	_stand(1000, 1000)
	var bar := _bar(own)
	var box: Rect2 = layer.screen_rects()[own]
	assert_between(bar.at.x + bar.full_px / 2.0, box.position.x, box.end.x)
	var highest := INF
	for group in layer.built_piece(own).battle.groups:
		var man := group.figure.build
		var head := ctx.cam.camera.unproject_position(man.node.global_position + Vector3.UP * man.head_m * man.node.global_basis.get_scale().y)
		assert_lt(bar.at.y + hud.height_px / 2.0, head.y / ctx.cam.viewport_px_scale(), "clear of every man's head")
		highest = minf(highest, head.y / ctx.cam.viewport_px_scale())
	assert_almost_eq(bar.at.y, highest - hud.above_px, 0.5, "and close over the highest of them")
	hud.src.mode.symbols = true
	assert_eq(hud.bars().size(), 0, "none where units are symbols")
	hud.src.mode.symbols = false
	state.battles = []
	layer.refresh()
	assert_eq(hud.bars().size(), 0, "none outside a battle")


func test_a_unit_on_its_way_out_has_no_bar() -> void:
	_stand(1000, 1000)
	var battle := BattleSystem.battle_of(state, own)
	assert_not_null(_bar(own), "in the line")
	Regiment.edit_of(state, own).tie_part().battle_retreat = true
	(battle["cells"] as Dictionary).erase(own)
	Regiment.edit_of(state, own).y_m = Units.at_m(repo, state, own).y + 9000
	layer.refresh()
	assert_false(BattleSystem.battle_of(state, own).is_empty(), "the battle lists it")
	assert_null(_bar(own), "a unit on its road")
	assert_not_null(_bar(foe), "the foe who holds the field keeps his")


func test_a_unit_close_to_breaking_and_one_without_word_are_told_apart() -> void:
	_stand(1000, 1000)
	assert_false(_bar(own).shaken)
	Regiment.edit_of(state, own).morale = 25
	assert_true(_bar(own).shaken)
	state.king_state["x_m"] = int(state.king_state["x_m"]) + 100 * int(repo.bal("king_command_radius_m"))
	state.battles[0]["rounds"] = 1
	state.battles[0]["last_resolved_day"] = state.absolute_day()
	assert_true(_bar(own).stale, "the king rode off, and it has fought since")
	assert_eq(_bar(own).shaken, false, "and no one has told him of its heart")
