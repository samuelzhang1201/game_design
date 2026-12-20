extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")


func test_shift_toggle_keeps_unit_ids_and_one_order_request() -> void:
	var repo := SuiteData.repo()
	var st := SuiteData.campaign(repo, 7)
	var ctx := Map3DContext.new(repo, {})
	ctx.game.state_fn = func() -> GameState: return st
	var selection := Map3DSelection.new()
	selection.bind(ctx, ctx.cam, ctx.game, null, null, Map3DAim.new(), null, null, null)
	var code := String(MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), st)[0]["regiment_code"])
	watch_signals(selection)
	selection.toggle_pick({"kind": "army", "code": code})
	assert_eq(selection.armies, [code])
	selection.toggle_pick({"kind": "army", "code": code})
	assert_eq(selection.armies, [])
	selection.click({"kind": "army", "code": code}, Vector2(100, 100))
	assert_eq(selection.armies, [code])
	assert_signal_emitted_with_parameters(selection, "army_menu_requested", [code, Vector2(100, 100)])
	assert_signal_emit_count(selection, "army_menu_requested", 1)
