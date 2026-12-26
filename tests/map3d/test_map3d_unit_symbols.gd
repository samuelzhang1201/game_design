extends SessionTest
const SuiteData := preload("res://tests/suite_data.gd")
const RunDir := preload("res://tests/run_dir.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const Play := preload("res://tests/invasion_play.gd")
const Rows := preload("res://tests/view_rows.gd")
var _fixture := RunDir.dir("unit_symbols").path_join("world.tscn")

class CountedSight extends Map3DGameView:
	var calls := 0
	var ghost_calls := 0
	func ghosts() -> Array:
		ghost_calls += 1
		return super.ghosts()
	func regiments() -> Array:
		calls += 1
		return super.regiments()


## The regiments as drawn, counting how often the HUD asks where they stand.
@warning_ignore("missing_tool")
class CountedPositionsUnits extends Map3DLayerUnits:
	var position_calls := 0
	func drawn_positions() -> Dictionary:
		position_calls += 1
		return {}


class CountedLegend extends Map3DMilitaryLegend:
	var mode_calls := 0
	func apply_mode(on: bool, military: bool) -> void:
		mode_calls += 1
		super.apply_mode(on, military)


func _view() -> Map3DView:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var own := MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), state)
	var keep: Array = own.filter(func(r: Unit) -> bool: return not r.is_naval).slice(0, 2)
	var fleet: Unit = own.filter(func(r: Unit) -> bool: return r.is_naval)[0]
	for code: String in state.army_roster.keys():
		if state.army_roster[code].kingdom_code == repo.resolve_realm("player_realm"): state.army_roster.erase(code)
	for i: int in keep.size():
		var row: Unit = keep[i]
		var code := row.regiment_code
		state.army_roster[code] = row
		assert_true(Personnel.replace(repo, state, code, 1000 if i == 0 else 1).is_ok())
	var root := Node3D.new()
	root.set_meta("map3d_world", {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0], "pack_px": [2560, 929], "sea_y": 5.0})
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, _fixture)
	root.free()
	var view := Map3DView.create(repo, _fixture).feed(func() -> GameState: return state)
	view.set_meta("fleet_fixture", fleet)
	view.size = Vector2(1280, 720)
	add_child_autofree(view)
	view.activate()
	var per_unit := Map3DGeometry.distance_for_bar(repo, view._ctx.meta, 1.0, view._ctx.cam.view_size.y)
	repo.balance["map3d_unit_symbol_enter_scale"] = 1999.99 / per_unit
	repo.balance["map3d_unit_symbol_leave_scale"] = 1600.01 / per_unit
	var target := ArmyRoute.position_of(repo, state, keep[0])
	view.look_at_pack(target, 1500)
	return view


func test_symbol_mode_uses_one_hysteresis_band() -> void:
	var rules: GDScript = load("res://scripts/map3d/map3d_units.gd")
	assert_true(rules.has_method("symbol_mode"), "the view needs a single pure mode decision")
	if not rules.has_method("symbol_mode"):
		return
	assert_false(rules.call("symbol_mode", false, 1999.0, 2000.0, 1600.0))
	assert_true(rules.call("symbol_mode", false, 2000.0, 2000.0, 1600.0))
	assert_true(rules.call("symbol_mode", true, 1790.0, 2000.0, 1600.0))
	assert_false(rules.call("symbol_mode", true, 1600.0, 2000.0, 1600.0))
	for previous: bool in [false, true]:
		for distance: float in [1790.0, 1810.0, 1790.0, 1810.0]:
			assert_eq(rules.call("symbol_mode", previous, distance, 2000.0, 1600.0), previous)


func test_invalid_symbol_thresholds_are_explicitly_refused() -> void:
	var rules: GDScript = load("res://scripts/map3d/map3d_units.gd")
	if not rules.has_method("symbol_mode"):
		pending("mode implementation absent")
		return
	for thresholds: Vector2 in [Vector2(1600, 2000), Vector2(2000, 0), Vector2(INF, 1600), Vector2(2000, NAN)]:
		assert_false(rules.call("symbol_mode", true, 1800.0, thresholds.x, thresholds.y))
	assert_false(rules.call("symbol_mode", true, NAN, 2000.0, 1600.0))


func test_one_mode_swaps_models_legend_and_unit_rectangles_without_state_changes() -> void:
	assert_true(ResourceLoader.exists("res://assets/2D/ui/military/unit_symbols.tres"), "shared symbol resource must be authored")
	if not ResourceLoader.exists("res://assets/2D/ui/military/unit_symbols.tres"):
		return
	var view := _view()
	var st := view._ctx.game.state()
	var before := SaveLoad.state_hash(st)
	var geometry := StateRecord.save_list(st.battles)
	assert_false(view._mode.symbols)
	assert_eq(view._units.drawn_count(), 2)
	var layer := view._world.get_node("Units") as Map3DLayerUnits
	var figures := 0
	for piece: Map3DPiece in layer._build.pieces.values():
		figures += int(piece.build.figures)
	assert_eq(figures, 24, "twelve figures a unit")
	var legend := view.get_node("Hud/LegendScroll/MilitaryLegend") as Control
	assert_same((view.get_node("Hud/Armies") as Map3DHudArmies).symbols, legend.get("symbols"), "one Resource supplies map and legend")
	assert_false(legend.visible)
	view.look_at_pack(view._ctx.to_pack(view.context().cam.target), 2000)
	assert_true(view._mode.symbols)
	assert_eq(view._units.drawn_count(), 0)
	assert_true(legend.visible, "legend changes in the same update")
	assert_eq(view._hud.armies().markers().size(), 2)
	assert_eq(view._hud.armies().unit_rects().size(), 2)
	view._selection.select_box(Rect2(Vector2(-10000,-10000), Vector2(20000,20000)))
	assert_eq(view.selected_armies().size(), 2, "one selection per actual unit, not per soldier")
	for marker: Map3DSymbolMarker in view._hud.armies().markers():
		assert_false("text" in marker, "no private strength metadata")
		assert_eq(Map3DPicker.army_pick(marker)["code"], marker.code)
		assert_eq(str(view.pick_at((marker["rect"] as Rect2).get_center())), str(MapTarget.regiment(marker["code"])))
	view.set_military(false)
	assert_eq(view._hud.armies().markers(), [])
	assert_eq(view._hud.armies().unit_rects(), {})
	assert_false(legend.visible)
	view.set_military(true)
	assert_true(legend.visible)
	view.look_at_pack(view._ctx.to_pack(view.context().cam.target), 1600)
	assert_false(view._mode.symbols)
	assert_false(legend.visible)
	assert_eq(view._units.drawn_count(), 2)
	assert_eq(SaveLoad.state_hash(st), before)
	assert_eq(StateRecord.save_list(st.battles), geometry)


func test_wounded_only_unit_remains_one_symbol_and_never_reads_strength() -> void:
	var view := _view()
	var st := view._ctx.game.state()
	var code := String(MapRegiments.regiments_of(view._repo, view._repo.resolve_realm("player_realm"), st)[0]["regiment_code"])
	assert_true(Personnel.move(view._repo, st, code, "fit", "wounded", 1000).is_ok())
	view.look_at_pack(view._ctx.to_pack(view.context().cam.target), 2000)
	var markers := view._hud.armies().markers()
	assert_eq(markers.filter(func(m: ArmyMark) -> bool: return m.code == code).size(), 1)
	for marker: ArmyMark in markers:
		assert_false("text" in marker)
		assert_false("size" in marker)
		assert_false("reg" in marker, "do not pass live personnel into draw/pick metadata")


func _symbols() -> Map3DUnitSymbols:
	return load("res://assets/2D/ui/military/unit_symbols.tres")


## A symbol's grouping point: `realm` "" is the player's.
func _point(code: String, pos: Vector2, realm := "", more: Dictionary = {}) -> Map3DSymbolPoint:
	var repo := SuiteData.repo()
	realm = realm if realm != "" else repo.resolve_realm("player_realm")
	return _symbols().point_of(repo, Unit.from_row({"regiment_code": code, "organization_arm": "infantry", "kingdom_code": realm}.merged(more, true)),
		pos, _symbols().hue_of(repo, realm))


func _codes(stacks: Array[Map3DSymbolStack]) -> Array:
	return stacks.map(func(s: Map3DSymbolStack) -> Array: return Array(s.codes()))


const REACH := Vector2(50, 40)


func test_a_stack_holds_one_side_and_stands_on_its_leads_ground() -> void:
	var at := Vector2(100, 100)
	var near := at + Vector2(20, 0)
	var foe := SuiteData.repo().resolve_realm("raider_realm")
	var points: Array[Map3DSymbolPoint] = [_point("c", near), _point("b", at), _point("foe", at, foe), _point("other", at, "elsewhere"),
		_symbols().ghost_of("ghost:x", at), _point("far", at + Vector2(51, 0)),
		_point("a_fleet", near, "", {"is_naval": "1"})]
	var stacks := Map3DUnitStacks.group(points, {}, REACH, REACH * 1.35)
	assert_eq(_codes(stacks), [["b", "c", "a_fleet"], ["far"], ["foe"], ["ghost:x"], ["other"]],
		"own, each hostile realm and the last-known units stay apart, and a fleet never leads land units")
	assert_eq(stacks[0].lead.pos, at, "on a unit's own ground, not between two")
	points.append(_point("z", near, "", {"is_royal": "1"}))
	assert_eq(Map3DUnitStacks.group(points, {}, REACH, REACH)[0].lead.code, "z", "the household leads")


func test_a_small_pan_or_zoom_neither_makes_nor_breaks_a_stack() -> void:
	var before: Dictionary = {}
	for gap: Array in [[52.0, 2], [49.0, 1], [52.0, 1], [49.0, 1], [66.0, 1], [68.0, 2], [66.0, 2], [51.0, 2]]:
		var stacks := Map3DUnitStacks.group([_point("a", Vector2.ZERO), _point("b", Vector2(gap[0], 0))], before, REACH, REACH * 1.35)
		assert_eq(stacks.size(), gap[1], "%s px apart" % gap[0])
		for s in stacks:
			for code in s.codes(): before[code] = s.lead.code


func test_the_top_card_and_the_count_of_cards() -> void:
	var symbols := _symbols()
	var horse := {"organization_arm": "cavalry"}
	var members: Array[Map3DSymbolPoint] = [_point("a", Vector2.ZERO), _point("b", Vector2.ZERO, "", horse), _point("c", Vector2.ZERO, "", horse)]
	assert_eq(Map3DUnitStacks.top(members).code, "b", "the arm most of them belong to")
	members.push_front(_point("r", Vector2.ZERO, "", {"is_royal": "1"}))
	assert_eq(Map3DUnitStacks.top(members).code, "r")
	for n: int in [1, 2, 3, 4, 9]:
		var many := Map3DSymbolStack.new(_point("u0", Vector2.ZERO))
		for i: int in range(1, n): many.members.append(_point("u%d" % i, Vector2.ZERO))
		var marker := symbols.marker(many, Vector2.ZERO)
		assert_eq(marker["cards"], mini(n, 4))
		assert_eq((marker["codes"] as Array).size(), n)
		for secret: String in ["reg", "size", "text", "men"]: assert_false(secret in marker, "a stack counts units, never men")


func test_fanned_cards_stand_clear_of_each_other_and_of_their_place() -> void:
	var cell := _symbols().marker_size + Vector2(8, 8)
	for n: int in [2, 6, 7, 18, 19, 40]:
		var places := Map3DUnitStacks.fan(n, cell)
		assert_eq(places.size(), n)
		var boxes: Array = Array(places).map(func(p: Vector2) -> Rect2: return Rect2(p - cell * 0.5, cell).grow(-0.01))
		for i: int in n:
			assert_false((boxes[i] as Rect2).has_point(Vector2.ZERO))
			for k: int in i: assert_false((boxes[i] as Rect2).intersects(boxes[k]), "%d cards: %d on %d" % [n, i, k])


func test_only_another_side_moves_a_stack_and_only_a_little() -> void:
	var repo := SuiteData.repo()
	var symbols := _symbols()
	var at := Vector2(300, 300)
	var stacks := Map3DUnitStacks.group([_point("a", at), _point("foe", at, "elsewhere"), _symbols().ghost_of("ghost:x", at)],
		{}, symbols.cell(repo), symbols.cell(repo))
	var markers := symbols.layout(repo, stacks)
	assert_eq(markers.map(func(m: Map3DSymbolMarker) -> String: return m.frame), ["own", "hostile", "ghost"])
	assert_eq((markers[0]["symbol_rect"] as Rect2).get_center(), at, "the crown's own never moves")
	for i: int in 3:
		assert_eq(markers[i]["anchor"], at)
		var moved := (markers[i]["symbol_rect"] as Rect2).get_center() - at
		assert_lte(maxf(absf(moved.x), absf(moved.y)), repo.bal("map3d_unit_stack_nudge_px"))
		for k: int in i: assert_false((markers[i]["rect"] as Rect2).intersects(markers[k]["rect"]))
	var dry := func(pos: Vector2) -> bool: return pos.x < at.x
	for m: Map3DSymbolMarker in symbols.layout(repo, stacks, dry).slice(1):
		assert_lt((m["symbol_rect"] as Rect2).get_center().x, at.x, "a stack steps aside onto land, not onto water")


func test_a_frame_wears_its_realms_hue_at_one_lightness() -> void:
	var repo := SuiteData.repo()
	var own := _point("a", Vector2.ZERO)
	var foe := _point("b", Vector2.ZERO, repo.resolve_realm("raider_realm"))
	for p: Map3DSymbolPoint in [own, foe]:
		assert_almost_eq(Map3DUnitDress.luminance(p.ink), repo.bal("map3d_unit_symbol_lum"), 0.005)
	assert_gt(absf(own.ink.h - foe.ink.h), 0.05)
	assert_almost_eq(own.ink.h, Map3DUnitDress.tint_of(repo, repo.resolve_realm("player_realm")).h, 0.01, "the tunics' family")


func test_every_arm_has_its_own_glyph_and_label() -> void:
	var symbols := _symbols()
	var repo := SuiteData.repo()
	for key: String in repo.arms.keys() + ["royal", "unknown"]:
		assert_true(symbols.glyphs.has(key), key)
		assert_false(Map3DMilitaryLegend.label_of(key).contains("."), key + "'s label is a line of the table")
		assert_has(Array(symbols.legend_keys), key)
	assert_eq(symbols.arm_of(repo, Unit.from_row({"organization_arm": "unknown_future_arm"})), "unknown")


## The player's two land units put on one spot, seen from symbol range: the view and the spot's design px.
func _stacked_view() -> Map3DView:
	var view := _view()
	var st := view._ctx.game.state()
	var codes := _own_codes(view)
	var home := ArmyRoute.pack_to_metres(view._repo, ArmyRoute.position_of(view._repo, st, Units.row(view._repo, codes[0], st)))
	for code: String in codes: Play.place(view._repo, st, code, home, ArmySystem.ORDER_STANDBY)
	view.look_at_pack(ArmyRoute.metres_to_pack(view._repo, home), 2000)
	return view


func _own_codes(view: Map3DView) -> Array:
	return MapRegiments.regiments_of(view._repo, view._repo.resolve_realm("player_realm"), view._ctx.game.state()) \
		.map(func(r: Unit) -> String: return r.regiment_code)


func test_a_click_opens_a_stack_and_a_card_selects_its_unit() -> void:
	var view := _stacked_view()
	var codes := _own_codes(view)
	assert_eq(view._hud.armies().markers().size(), 1)
	var at := (view._hud.armies().markers()[0] as ArmyMark).rect.get_center()
	assert_eq(str(view.pick_at(at).kind), str(MapTarget.Kind.STACK))
	assert_eq(view._hud.armies().unit_rects().size(), 2, "each unit of a stack is under its symbol")
	view._selection.select_at(at)
	assert_eq(view.selected_armies(), [], "opening a stack chooses nothing")
	var cards := view._hud.armies().markers()
	assert_eq(cards.size(), 2)
	view._selection.select_at((cards[0]["rect"] as Rect2).get_center())
	assert_has(view.selected_armies(), cards[0]["code"])
	assert_eq(view._hud.armies().markers().size(), 2, "still open after a card is chosen")
	view.select_armies([cards[0]["code"]])
	view._selection.toggle_at((cards[1]["rect"] as Rect2).get_center())
	assert_eq(view.selected_armies().size(), 2, "Shift adds")
	view._selection.select_at(Vector2(60, 400))
	assert_eq(view._hud.armies().markers().size(), 1, "a click elsewhere closes it")
	view._selection.toggle_at(at)
	assert_eq(view._hud.armies().markers().size(), 2)
	view.look_at_pack(view._ctx.to_pack(view.context().cam.target), 2100)
	assert_eq(view._hud.armies().markers().size(), 1, "a change of zoom closes it")
	assert_true(view._selection.right_click((view._hud.armies().markers()[0] as ArmyMark).rect.get_center()))
	assert_eq(view._hud.armies().markers().size(), 2, "a right click opens it too")
	Play.place(view._repo, view._ctx.game.state(), codes[1], ArmyRoute.pack_to_metres(view._repo, view._ctx.to_pack(view.context().cam.target)) + Vector2i(900000, 0), ArmySystem.ORDER_STANDBY)
	for m: Map3DSymbolMarker in view._hud.armies().markers(): assert_eq(m.codes.size(), 1, "a unit that marched out leaves no fan behind")


func test_a_drag_box_over_a_stack_takes_every_unit_in_it() -> void:
	var view := _stacked_view()
	view._selection.select_box((view._hud.armies().markers()[0] as ArmyMark).rect)
	assert_eq(view.selected_armies().size(), 2)
	var hud := view.get_node("Hud/Armies") as Map3DHudArmies
	hud._sync_symbol_nodes(view._hud.armies().markers())
	assert_true((hud._symbol_nodes.values()[0] as Node2D).get_meta("look")[3], "a stack holding a selected unit shows it")


func test_an_aimed_order_goes_to_the_ground_under_a_stack() -> void:
	var view := _stacked_view()
	watch_signals(view)
	view.aim.aiming = true
	view._selection.select_at((view._hud.armies().markers()[0] as ArmyMark).rect.get_center())
	assert_signal_emitted(view, "ground_clicked")
	assert_eq(view._hud.armies().markers().size(), 1, "the stack stays shut")


func test_the_legend_is_folded_until_its_tab_is_pressed() -> void:
	var view := _view()
	var tab := view.get_node("Hud/LegendTab") as Button
	var scroll := view.get_node("Hud/LegendScroll") as Control
	assert_false(tab.visible)
	view.look_at_pack(view._ctx.to_pack(view.context().cam.target), 2000)
	assert_true(tab.visible)
	assert_ne(tab.text, "")
	assert_false(scroll.visible)
	tab.button_pressed = true
	assert_true(scroll.visible)
	view.look_at_pack(view._ctx.to_pack(view.context().cam.target), 1500)
	assert_false(scroll.visible)
	assert_false(tab.visible)


func test_legend_stays_in_the_map_below_council_controls_at_both_windows() -> void:
	var view := _view()
	var scroll := view.get_node("Hud/LegendScroll") as Control
	for window: Vector2 in [Vector2(1920, 1080), Vector2(2560, 1600)]:
		view.size = window / (window.x / 1280) - Vector2(280, 140)
		view.look_at_pack(view._ctx.to_pack(view.context().cam.target), 2000)
		await wait_process_frames(2)
		var rect := Rect2(scroll.position, scroll.size)
		assert_true(Rect2(Vector2.ZERO, view.size).encloses(rect))
		assert_gte(rect.position.y, 80.0, "below council portrait/control row")


func test_hidden_mutation_keeps_one_stale_unknown_symbol_and_no_unseen_symbol() -> void:
	var view := _view()
	var ctx := view._ctx
	var repo := ctx.repo
	var st := ctx.game.state()
	repo.balance["player_sight_km"] = 12.0
	var at := ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, st, MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), st)[0]))
	var foes := st.foes.keys()
	foes.sort()
	for code: String in foes: Play.place(repo, st, code, at + Vector2i(0, 5000000), ArmySystem.ORDER_STANDBY)
	Play.place(repo, st, foes[0], at + Vector2i(100, 0), ArmySystem.ORDER_STANDBY)
	view.look_at_pack(ArmyRoute.metres_to_pack(repo, at), 2000)
	assert_has(view._hud.armies().markers().map(func(m: ArmyMark) -> String: return m.code), foes[0])
	Sighting.update(repo, st)
	Play.place(repo, st, foes[0], at + Vector2i(0, 5000000), ArmySystem.ORDER_STANDBY)
	var markers := view._hud.armies().markers()
	var looks := func(list: Array) -> Array: return list.map(func(m: Map3DSymbolMarker) -> Array:
		return [m.code, m.codes, m.arm, m.frame, m.royal, m.ink, m.cards, m.rect])
	var codes: Array = markers.map(func(m: ArmyMark) -> String: return m.code)
	assert_has(codes, Sighting.GHOST_CODE + String(foes[0]))
	assert_does_not_have(codes, foes[0])
	assert_does_not_have(codes, foes[1])
	var before := SaveLoad.state_hash(st)
	view._hud.armies().markers()
	assert_eq(SaveLoad.state_hash(st), before, "drawing never publishes sightings")
	Unit.edit_of(st, foes[0]).organization_arm = "cavalry"
	Unit.edit_of(st, foes[0]).is_royal = true
	assert_eq(looks.call(view._hud.armies().markers()), looks.call(markers), "stale symbols never sample hidden live arm or royal metadata")


func test_fleet_counter_and_symbol_are_mutually_exclusive() -> void:
	var view := _view()
	var st := view._ctx.game.state()
	var reg: Unit = view.get_meta("fleet_fixture")
	var code := reg.regiment_code
	st.army_roster[code] = reg
	view.look_at_pack(ArmyRoute.position_of(view._repo, st, reg), 1500)
	var near := view._hud.armies().markers().filter(func(m: ArmyMark) -> bool: return m.code == code)
	assert_eq(near.size(), 1)
	assert_true("text" in near[0], "near retains the fleet counter")
	view.look_at_pack(ArmyRoute.position_of(view._repo, st, reg), 2000)
	var far := view._hud.armies().markers().filter(func(m: ArmyMark) -> bool: return m.code == code)
	assert_eq(far.size(), 1)
	assert_eq(far[0]["arm"], "fleet")
	assert_false("text" in far[0])


func test_camera_jitter_and_json_reload_preserve_the_campaign_and_its_battles() -> void:
	var view := _view()
	var st := view._ctx.game.state()
	var before := SaveLoad.state_hash(st)
	var battles := StateRecord.save_list(st.battles)
	var target := view._ctx.to_pack(view.context().cam.target)
	for sample: Array in [[2000.0, true], [1790.0, true], [1810.0, true], [1600.0, false], [1790.0, false], [1810.0, false]]:
		view.look_at_pack(target, sample[0])
		assert_eq(view._mode.symbols, sample[1])
		assert_eq(SaveLoad.state_hash(st), before)
		assert_eq(StateRecord.save_list(st.battles), battles)
	var reloaded := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())))
	view._ctx.game.state_fn = func() -> GameState: return reloaded
	view.look_at_pack(target, 2000)
	assert_eq(SaveLoad.state_hash(reloaded), before)
	assert_eq(view._units.drawn_count(), 0)
	view.look_at_pack(target, 1600)
	assert_eq(view._units.drawn_count(), 2)
	assert_eq(SaveLoad.state_hash(reloaded), before)


## The camera moves no figure: a pan neither places a battle's men again nor leaves their boxes behind.
func test_a_pan_places_no_figure_and_their_boxes_follow() -> void:
	var view := _view()
	var target := view._ctx.to_pack(view.context().cam.target)
	var repo := view._ctx.repo
	var st := view._ctx.game.state()
	var units := view._units
	var code := String(units.shown_positions().keys()[0])
	var at := ArmyRoute.pack_to_metres(repo, target)
	Regiment.edit_of(st, code).x_m = at.x
	Regiment.edit_of(st, code).y_m = at.y
	st.battles = [Battle.from_dict({"place_x_m": at.x, "place_y_m": at.y, "town": "", "att": [], "def": [code], "deployment_axis_deg": 0,
		"cells": {code: {"line": BattleCells.FRONT, "file": 0}}, "cells_version": 1})]
	units.refresh()
	var piece := units.built_piece(code)
	assert_true(piece.in_battle())
	var was: Rect2 = view._hud.armies().unit_rects()[code]
	var root: Node3D = piece.build.node
	root.position.x += 1.0  # placed again, it would stand back on its point
	var stood := root.position
	view.look_at_pack(target + Vector2(1, 0), 1600)
	assert_eq(root.position, stood, "a pan places nothing")
	assert_ne(view._hud.armies().unit_rects()[code], was, "the pick box is where he is seen now")
	assert_eq((piece.battle.figure_rects as Array).size(), (piece.battle.groups as Array).size())


func test_camera_only_model_refresh_does_not_rescan_admission_per_unit() -> void:
	var repo := SuiteData.repo()
	var st := SuiteData.campaign(repo, 7)
	var ctx := Map3DContext.new(repo, {})
	var sight := CountedSight.new(repo)
	sight.state_fn = func() -> GameState: return st
	ctx.game = sight
	var units := Map3DLayerUnits.new()
	autofree(units)
	units.bind(ctx, ctx.cam, sight)
	var key := Map3DUnitBuild.roster_key(units.ctx, sight)
	for i: int in 10:
		ctx.cam.distance = 100 + i
		assert_eq(Map3DUnitBuild.roster_key(units.ctx, sight), key, "camera moves do not change roster inputs")
	assert_lt(sight.calls, 3, "render refresh must not multiply the public sight scan by the unit count")


func test_symbol_admission_cache_is_independent_of_camera_and_refreshes_same_day() -> void:
	var repo := SuiteData.repo()
	var st := SuiteData.campaign(repo, 7)
	var ctx := Map3DContext.new(repo, {})
	var sight := CountedSight.new(repo)
	sight.state_fn = func() -> GameState: return st
	var hud := Map3DHudArmies.new()
	autofree(hud)
	hud.ctx = ctx
	hud.src = Map3DHudSources.new(Map3DDisplayMode.new(), null, null, null, null, sight, ctx.cam)
	assert_true(hud.has_method("_symbol_observations"))
	if not hud.has_method("_symbol_observations"): return
	var expected := sight.regiments()
	sight.calls = 0
	var initial: Dictionary = hud.call("_symbol_observations")
	assert_eq(initial["regiments"], expected)
	for i: int in 10:
		ctx.cam.distance = 100 + i
		assert_eq(hud.call("_symbol_observations"), initial)
	assert_eq(sight.calls, 1, "panning must not repeat admission")
	assert_eq(sight.ghost_calls, 1, "panning must not repeat last-known sight queries")
	var code: String = st.regiments.keys()[0]
	Regiment.edit_of(st, code).x_m = st.regiments[code].x_m + 1
	hud.call("_symbol_observations")
	assert_eq(sight.calls, 2, "a same-day move invalidates admission")
	st.day += 1
	hud.call("_symbol_observations")
	assert_eq(sight.ghost_calls, 3, "a new day invalidates last-known age")
	sight.dev = true
	hud.call("_symbol_observations")
	assert_eq(sight.calls, 4, "DEV mode invalidates public admission")
	repo.balance["map3d_declutter_step_px"] = repo.bal("map3d_declutter_step_px") + 1.0
	hud.call("_symbol_observations")
	assert_eq(sight.calls, 4, "a layout-only setting does not invalidate public admission")
	repo.balance["ghost_keep_days"] = repo.bal("ghost_keep_days") + 1.0
	hud.call("_symbol_observations")
	assert_eq(sight.calls, 5, "last-known expiry is an admission input")


## The clips are looked up a piece a frame while only the symbols show, not when the figures come.
func test_new_pieces_are_made_ready_while_they_are_hidden() -> void:
	var units := _view()._world.get_node("Units") as Map3DLayerUnits
	assert_gt(units._build._cold.size(), 0)
	units.set_shown(false)
	for i in units._build.pieces.size():
		var before := units._build._cold.size()
		units.step(0.0)
		assert_eq(units._build._cold.size(), maxi(before - 1, 0), "one a frame")
	assert_eq(units._build._cold.size(), 0)


## With the symbols showing and the camera at rest within map3d_unit_ready_ahead, the pieces get their
## places, so that the zoom in finds them; farther out nothing is made.
func test_a_camera_at_rest_near_enough_has_the_figures_made_ready() -> void:
	var view := _view()
	var units := view._world.get_node("Units") as Map3DLayerUnits
	var target := view._ctx.to_pack(view.context().cam.target)
	var today := view._ctx.game.state()
	# the open ground is found in the background, at any step; then one piece a step goes to its stand
	view._ctx.clear_ground.find(view._ctx, units.qual.road_step())
	view._ctx.clear_ground.finish()
	for i in units._build.pieces.size() + 1:
		units.step(0.0)
	for far: bool in [true, false]:
		view.look_at_pack(target, 9000.0 if far else 2400.0)
		assert_false(units.shown)
		today.day += 1
		for piece: Map3DPiece in units._build.pieces.values():
			piece.seat.key = []
		units.step(0.0)
		for code: String in units._build.live:
			assert_eq(units._build.pieces[code].seat.key.is_empty(), far, code)
			assert_eq(units._walk._days[code].day == today.absolute_day(), not far, code)


func test_offscreen_near_piece_stops_animation_and_returns_with_same_identity() -> void:
	var view := _view()
	var units := view._world.get_node("Units") as Map3DLayerUnits
	var code: String = units._build.pieces.keys()[0]
	var piece: Map3DPiece = units._build.pieces[code]
	var node: Node3D = piece.build.node
	var target := view._ctx.to_pack(view.context().cam.target)
	var before := SaveLoad.state_hash(view._ctx.game.state())
	view.look_at_pack(target + Vector2(100, 0), 100)
	assert_true(node.visible, "clip culling preserves scouting fans, sound and render culling")
	for anim: AnimationPlayer in piece.build.anims: assert_false(Map3DAnimator.runs(anim))
	view.look_at_pack(target, 1500)
	assert_same(units._build.pieces[code].build.node, node)
	assert_true(node.visible)
	for anim: AnimationPlayer in piece.build.anims: assert_true(Map3DAnimator.runs(anim))
	assert_eq(SaveLoad.state_hash(view._ctx.game.state()), before)


func test_symbol_ink_is_retained_while_projection_moves() -> void:
	var view := _view()
	view.look_at_pack(view._ctx.to_pack(view.context().cam.target), 2000)
	var hud := view.get_node("Hud/Armies") as Map3DHudArmies
	assert_true(hud.has_method("_sync_symbol_nodes"))
	if not hud.has_method("_sync_symbol_nodes"): return
	hud.call("_sync_symbol_nodes", view._hud.armies().markers())
	var nodes: Dictionary = hud.get("_symbol_nodes")
	var code: String = nodes.keys()[0]
	var ink: Node2D = nodes[code]
	var before := ink.position
	view.look_at_pack(view._ctx.to_pack(view.context().cam.target) + Vector2(0.1, 0), 2000)
	hud.call("_sync_symbol_nodes", view._hud.armies().markers())
	assert_same((hud.get("_symbol_nodes") as Dictionary)[code], ink)
	assert_ne(ink.position, before, "pan moves the retained ink without rebuilding it")
	view.set_military(false)
	assert_true((hud.get("_symbol_nodes") as Dictionary).is_empty(), "mode commit clears retained ink immediately")
	hud.call("_sync_symbol_nodes", view._hud.armies().markers())
	assert_true((hud.get("_symbol_nodes") as Dictionary).is_empty())
	assert_true(ink.is_queued_for_deletion(), "military off removes retained commands")


## A symbol stands on its unit's ground as the camera sees it now, and goes with the unit when it moves on the same day.
func test_a_symbol_stands_on_its_units_ground_after_a_pan_and_after_a_move() -> void:
	var view := _view()
	var ctx := view._ctx
	var st := ctx.game.state()
	var stands := func(what: String) -> void:
		for m: Map3DSymbolMarker in view._hud.armies().markers():
			var spots := m.codes.map(func(code: String) -> Vector2:
				return ctx.cam.project(ctx.ground_of_pack(ArmyRoute.position_of(ctx.repo, st, Units.row(ctx.repo, code, st)))))
			assert_true(spots.any(func(at: Vector2) -> bool: return at.is_equal_approx(m.anchor)), what)
	var target := ctx.to_pack(ctx.cam.target)
	view.look_at_pack(target, 2000)
	assert_gt(view._hud.armies().markers().size(), 0)
	stands.call("where the view opens")
	view.look_at_pack(target + Vector2(1, 0), 2000)
	stands.call("after a pan")
	view.look_at_pack(target, 2300)
	stands.call("after a zoom")
	var code: String = _own_codes(view)[0]
	Play.place(ctx.repo, st, code, ArmyRoute.pack_to_metres(ctx.repo, target) + Vector2i(150, 0), ArmySystem.ORDER_STANDBY)
	stands.call("after a move on the same day")


func test_standing_units_do_not_build_march_route_origins() -> void:
	var view := _view()
	var st := view.context().game.state()
	for code: String in st.regiments: Regiment.edit_of(st, code).order = ArmySystem.ORDER_STANDBY
	for code: String in st.foes: Regiment.edit_of(st, code).order = ArmySystem.ORDER_STANDBY
	var counted := CountedPositionsUnits.new()
	autofree(counted)
	var hud := view.get_node("Hud/Armies") as Map3DHudArmies
	var real := hud.src
	hud.src = Map3DHudSources.new(real.mode, counted, real.selection, real.couriers, real.aim, real.game, real.cam)
	hud._draw_routes(real.game.regiments())
	assert_eq(counted.position_calls, 0, "route-origin projection is unnecessary when every admitted unit stands")
	hud.src = real


func test_route_draw_reuses_the_admitted_units_from_symbol_layout() -> void:
	var view := _view()
	var st := view.context().game.state()
	for code: String in st.regiments: Regiment.edit_of(st, code).order = ArmySystem.ORDER_STANDBY
	for code: String in st.foes: Regiment.edit_of(st, code).order = ArmySystem.ORDER_STANDBY
	var counted := CountedSight.new(view.context().repo)
	counted.state_fn = func() -> GameState: return st
	var admitted := counted.regiments()
	counted.calls = 0
	var hud := view.get_node("Hud/Armies") as Map3DHudArmies
	var original := hud.src
	hud.src = Map3DHudSources.new(original.mode, original.units, original.selection, original.couriers, original.aim, counted, original.cam)
	hud.call("_draw_routes", admitted)
	assert_eq(counted.calls, 0, "route paint must not repeat admission already obtained for symbol layout")
	hud.src = original


func test_camera_pan_does_not_reapply_an_unchanged_legend_mode() -> void:
	var view := _view()
	var scroll := view.get_node("Hud/LegendScroll") as ScrollContainer
	var old := scroll.get_node("MilitaryLegend") as Map3DMilitaryLegend
	var legend := CountedLegend.new()
	for field: String in ["symbols", "row_size", "icon_size", "text_offset", "panel", "text_ink"]: legend.set(field, old.get(field))
	scroll.remove_child(old)
	old.queue_free()
	legend.name = "MilitaryLegend"
	scroll.add_child(legend)
	var target := view.context().to_pack(view.context().cam.target)
	view.look_at_pack(target, 2000)
	var calls := legend.mode_calls
	assert_true(legend.visible)
	view.look_at_pack(target + Vector2(1, 0), 2000)
	assert_eq(legend.mode_calls, calls, "camera-only movement retains static legend commands")
	view.set_military(false)
	assert_false(legend.visible)
	assert_gt(legend.mode_calls, calls, "military off commits immediately")


func after_all() -> void:
	Map3DWorldCache.clear()


func test_default_symbol_entry_follows_the_scale_bar_at_each_window_size() -> void:
	var view := _view()
	var defaults := SuiteData.repo()
	view._repo.balance["map3d_unit_symbol_enter_scale"] = defaults.bal("map3d_unit_symbol_enter_scale")
	view._repo.balance["map3d_unit_symbol_leave_scale"] = defaults.bal("map3d_unit_symbol_leave_scale")
	for height: float in [720.0, 1600.0]:
		view._ctx.cam.view_size.y = height
		for span: float in [15.0, 19.9, 20.0, 25.0, 19.9]:
			view._mode.symbols = false
			view._ctx.cam.distance = Map3DGeometry.distance_for_bar(view._repo, view._ctx.meta, span, height)
			view._sync_unit_mode()
			assert_eq(view._mode.symbols, span >= 20.0, "entry follows the visible 20 km rung")


## A battle at the first unit's place with every unit of the fixture in it, as the snapshot tells it.
func _fight(view: Map3DView, id := 5) -> BattleMapView.Site:
	var state: GameState = view._units.game.state()
	var codes := _own_codes(view)
	var at := ArmyRoute.position_of(view._repo, state, MapRegiments.regiments_of(view._repo, view._repo.resolve_realm("player_realm"), state)
		.filter(func(r: Unit) -> bool: return r.regiment_code == String(codes[0]))[0])
	return Rows.fill(BattleMapView.Site.new(), {"id": id, "place": "The ford", "at_pack": at, "units": codes})


## A snapshot that holds these battles' sites and nothing else.
static func _sites(sites: Array) -> BattleMapView:
	return Rows.fill(BattleMapView.new(), {"fields": sites})


## Far out one mark stands for a battle, clear of its units' symbols; near there is none. A click on
## it turns the camera to the battle and leaves the selection.
func test_a_battle_has_one_mark_far_out_and_a_click_turns_to_it() -> void:
	var view := _view()
	var fight := _fight(view)
	view.apply_battle_snapshot(_sites([fight]))
	assert_eq(view._hud.battles().marks(), [], "near, the figures show the fight")
	view.look_at_pack(fight.at_pack, 3000)
	await wait_process_frames(2)
	var marks := view._hud.battles().marks()
	assert_eq(marks.size(), 1)
	for symbol: Map3DSymbolMarker in view._hud.armies().markers():
		assert_false(symbol.rect.intersects(marks[0].rect), "the mark covers no symbol")
	var picked := view.pick_at(marks[0].at)
	assert_eq(str(picked), str(MapTarget.battle(5)))
	view._selection.click(picked, marks[0].at)
	assert_lt(view._ctx.cam.distance, 3000.0, "the camera came to the field")


## Two battles whose marks would meet: both are read, one above the other.
func test_the_marks_of_two_near_battles_do_not_cover_each_other() -> void:
	var view := _view()
	var fight := _fight(view)
	view.apply_battle_snapshot(_sites([fight, _fight(view, 6)]))
	view.look_at_pack(fight.at_pack, 3000)
	await wait_process_frames(2)
	var marks := view._hud.battles().marks()
	assert_eq(marks.size(), 2)
	assert_false(marks[0].rect.grow(-0.5).intersects(marks[1].rect.grow(-0.5)))


## Every unit of the battle stands inside the view the camera is turned to, and its yaw is the player's.
func test_the_camera_frames_every_unit_of_a_battle() -> void:
	var view := _view()
	view.apply_battle_snapshot(_sites([_fight(view)]))
	var yaw := view._ctx.cam.yaw
	view.look_at_battle(5)
	await wait_process_frames(2)
	assert_eq(view._ctx.cam.yaw, yaw)
	var drawn := view._units.drawn_positions()
	for code: String in _own_codes(view):
		var spot: Vector2 = drawn[code]
		var at: Vector2 = view._ctx.cam.project(Vector3(spot.x, view._ctx.height_at(spot), spot.y))
		assert_true(Rect2(Vector2.ZERO, view.size).has_point(at), code + " stands in the view")
	view.look_at_battle(99)
	assert_eq(view._ctx.cam.yaw, yaw, "a battle the crown does not know moves nothing")
