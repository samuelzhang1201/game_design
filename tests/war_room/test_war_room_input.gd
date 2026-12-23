extends "res://tests/war_room/war_room_view_test.gd"
## Input on the room's view: picking and boxing pieces, panning, the arrows, the pennants, the easel's board.

func test_a_click_on_a_piece_selects_its_regiments_and_arms_nothing() -> void:
	view.lay_sheet(int(WarRoom.pieces(repo, state)[0]["sheet"]))
	await wait_process_frames(2)
	var p := _first_land_piece()
	var at: Vector2 = p["press"]
	watch_signals(view)
	_press(at)
	_move(at + Vector2(2, 0))   # under war_rake_min_px
	_release(at + Vector2(2, 0))
	assert_signal_emitted_with_parameters(view, "piece_selected", [String(p["code"])])
	assert_eq(view.plan_input().sel_side, "blue")
	assert_eq(view.plan_input().sel, [String(p["code"])], "one unit a piece")
	assert_false(view.aim.aiming, "a click arms no march")


func test_a_drag_from_a_piece_pans_and_orders_nothing() -> void:
	view.lay_sheet(int(WarRoom.pieces(repo, state)[0]["sheet"]))
	await wait_process_frames(2)
	var p := _first_land_piece()
	var at: Vector2 = p["press"]
	var target := view.camera_rig().target
	watch_signals(view)
	_press(at)
	var m := InputEventMouseMotion.new()
	m.position = at + Vector2(60, 0)
	m.relative = Vector2(60, 0)
	m.button_mask = MOUSE_BUTTON_MASK_LEFT
	view._gui_input(m)
	_release(at + Vector2(60, 0))
	assert_ne(view.camera_rig().target, target, "the drag panned the room")
	assert_signal_not_emitted(view, "ground_clicked")
	assert_signal_not_emitted(view, "piece_selected")


func test_shift_click_adds_a_piece_and_takes_it_out_and_a_click_away_lets_all_go() -> void:
	if not _lay_with(2):
		pending("no sheet holds two land pieces")
		return
	await wait_process_frames(2)
	var two := _land_pieces()
	var a: Vector2 = view.screen_pos_of_px(two[0]["at"])
	var b: Vector2 = view.screen_pos_of_px(two[1]["at"])
	_press(a)
	_release(a)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = b
	e.pressed = true
	view._gui_input(_shift(e))
	var r := e.duplicate() as InputEventMouseButton
	r.pressed = false
	view._gui_input(r)
	var both: Array = [String(two[0]["code"]), String(two[1]["code"])]
	assert_eq(view.plan_input().sel.size(), both.size(), "Shift adds")
	view._gui_input(_shift(e.duplicate() as InputEventMouseButton))
	view._gui_input(r)
	assert_eq(view.plan_input().sel, [String(two[0]["code"])], "Shift again takes it out")
	var open := _open_spot([a, b])
	assert_ne(open, Vector2(-1, -1), "an open spot of table")
	_press(open)
	_release(open)
	assert_eq(view.plan_input().sel, [], "a click on open table lets the selection go")
	assert_eq(view.selected_army(), "")


func test_shift_drag_boxes_every_land_piece_inside() -> void:
	if not _lay_with(2):
		pending("no sheet holds two land pieces")
		return
	await wait_process_frames(2)
	var want: Array = []
	var box := Rect2()
	for q: Dictionary in _land_pieces():
		var at: Variant = view.screen_pos_of_px(q["at"])
		if at == null:
			continue
		box = Rect2(at, Vector2.ZERO) if want.is_empty() else box.expand(at)
		want.append(String(q["code"]))
	var start := Vector2(-1, -1)
	var end := Vector2(-1, -1)
	for g: float in [20.0, 35.0, 50.0, 70.0]:
		var bx := box.grow(g)
		var corners := [bx.position, Vector2(bx.end.x, bx.position.y), bx.end, Vector2(bx.position.x, bx.end.y)]
		for i in 4:
			var c: Vector2 = corners[i]
			if start.x < 0.0 and view.pack_at(c).x >= 0.0 and view.piece_under(c) == "" and view.plan_input().hint_at(c) == "":
				start = c
				end = corners[(i + 2) % 4]
	assert_true(start.x >= 0.0, "the box starts on open table")
	box = Rect2(start, Vector2.ZERO).expand(end)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = start
	e.pressed = true
	view._gui_input(_shift(e))
	var m := InputEventMouseMotion.new()
	m.position = end
	m.button_mask = MOUSE_BUTTON_MASK_LEFT
	view._gui_input(_shift(m))
	assert_true(view.plan_input().marquee().has_area(), "the chalk marquee follows the drag")
	var r := e.duplicate() as InputEventMouseButton
	r.pressed = false
	r.position = end
	view._gui_input(r)
	want.sort()
	var got: Array = view.plan_input().sel.duplicate()
	got.sort()
	assert_eq(got, want)
	assert_eq(view.plan_input().sel_side, "blue")
	assert_false(view.plan_input().marquee().has_area())
	var lit: Array = (view.get_node("%Pieces") as WarPieces).glowing()
	lit.sort()
	assert_eq(lit, want, "each selected piece glows on the table")
	assert_eq((view.get_node("%Hud") as WarHud).marks()["rings"], [], "and no ring is drawn round it on the HUD")


## with the blue row lit (its crayon: nothing in hand) a
## PLAIN drag from open table draws the chalk box and selects our pieces in
## it; the table does not pan.
func test_a_plain_drag_with_the_blue_row_lit_boxes_our_pieces() -> void:
	if not _lay_with(2):
		pending("no sheet holds two land pieces")
		return
	await wait_process_frames(2)
	var c := _box_corners()
	assert_false(c.is_empty(), "the box starts on open table")
	view.plan_input().pick_stick("blue")
	assert_eq([view.plan_input().tool.side, view.plan_input().tool.kind], ["blue", ""], "the crayon: ours lit, nothing in hand")
	var target := view.camera_rig().target
	_drag(c[1], c[2])
	var got: Array = view.plan_input().sel.duplicate()
	got.sort()
	assert_eq(got, c[0])
	assert_eq(view.plan_input().sel_side, "blue")
	assert_eq(view.camera_rig().target, target, "a box never pans")


## The red row lit: the same drag takes only the supposed pieces, never ours.
func test_a_plain_drag_with_the_red_row_lit_boxes_only_supposed_pieces() -> void:
	if not _lay_with(2):
		pending("no sheet holds two land pieces")
		return
	await wait_process_frames(2)
	var c := _box_corners()
	assert_false(c.is_empty())
	var mid := view.pack_at((c[1] as Vector2).lerp(c[2], 0.5))
	var id := WarPlans.place(repo, state, "cavalry", 2000, WarPlans.UNKNOWN, mid, 0)
	view.refresh_plans()
	await wait_process_frames(2)
	view.plan_input().pick_stick("red")
	_drag(c[1], c[2])
	assert_eq([view.plan_input().sel_side, view.plan_input().sel], ["red", [id]], "theirs only")


## No row lit (the hand, as the room opens): a plain drag on open table pans
## and selects nothing; the HAND slot puts the row out again.
func test_with_no_row_lit_a_plain_drag_pans() -> void:
	view.lay_sheet(int(WarRoom.pieces(repo, state)[0]["sheet"]))
	await wait_process_frames(2)
	var at := _open_spot([])
	assert_true(at.x >= 0.0)
	view.plan_input().pick_stick("blue")
	view.plan_input().pick_stick("hand")
	assert_eq(view.plan_input().tool.side, "", "the hand lights no row")
	var target := view.camera_rig().target
	_drag(at, at + Vector2(90, 40))
	assert_ne(view.camera_rig().target, target, "the drag panned the room")
	assert_true(view.plan_input().sel.is_empty())


## Space held: a plain drag pans whatever is in hand — a row lit, or a stick
## that would draw — and boxes or draws nothing.
func test_space_and_a_drag_pans_whatever_is_in_hand() -> void:
	view.lay_sheet(int(WarRoom.pieces(repo, state)[0]["sheet"]))
	await wait_process_frames(2)
	var at := _open_spot([])
	assert_true(at.x >= 0.0)
	Input.parse_input_event(_key(KEY_SPACE, true))
	await wait_process_frames(1)
	assert_true(WarRoomGestures.space_held())
	for pick: Array in [["blue", ""], ["red", "front"]]:
		view.plan_input().pick_stick(String(pick[0]))
		if String(pick[1]) != "":
			view.plan_input().pick_kind(String(pick[1]), String(pick[0]))
		var target := view.camera_rig().target
		_drag(at, at + Vector2(90, 40))
		assert_ne(view.camera_rig().target, target, "Space and a drag panned (%s)" % [pick])
		assert_true(view.plan_input().sel.is_empty(), "no box (%s)" % [pick])
		assert_true((state.war_plans[WarPlans.STROKES] as Dictionary).is_empty(), "no stroke (%s)" % [pick])
		at = _open_spot([])
	Input.parse_input_event(_key(KEY_SPACE, false))
	await wait_process_frames(1)


## A drag that starts on one of our pieces keeps its meaning with a row lit:
## it pans, and the selection stays as it was.
func test_a_drag_from_our_piece_with_a_row_lit_still_pans() -> void:
	view.lay_sheet(int(WarRoom.pieces(repo, state)[0]["sheet"]))
	await wait_process_frames(2)
	var p := _first_land_piece()
	view.plan_input().pick_stick("blue")
	var target := view.camera_rig().target
	_drag(p["press"], (p["press"] as Vector2) + Vector2(80, 0))
	assert_ne(view.camera_rig().target, target, "the drag panned the room")
	assert_true(view.plan_input().sel.is_empty(), "nothing boxed")


## Shift-click toggles one of our units in and out; a Shift-drag ADDS what it
## boxes to the selection (never toggling it out).
func test_shift_click_toggles_and_a_shift_box_adds() -> void:
	if not _lay_with(2):
		pending("no sheet holds two land pieces")
		return
	await wait_process_frames(2)
	var p := _first_land_piece()
	var code := String(p["code"])
	var click := func(shift: bool) -> void:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = p["press"]
		e.pressed = true
		e.shift_pressed = shift
		view._gui_input(e)
		var r := e.duplicate() as InputEventMouseButton
		r.pressed = false
		view._gui_input(r)
	click.call(false)
	assert_eq(view.plan_input().sel, [code])
	click.call(true)
	assert_true(view.plan_input().sel.is_empty(), "Shift-click took it out")
	click.call(true)
	assert_eq(view.plan_input().sel, [code], "Shift-click put it back")
	var c := _box_corners()
	assert_false(c.is_empty())
	_drag(c[1], c[2], true)
	var got: Array = view.plan_input().sel.duplicate()
	got.sort()
	assert_eq(got, c[0], "the Shift-box added the rest, kept the first")
	_drag(c[1], c[2], true)
	got = view.plan_input().sel.duplicate()
	got.sort()
	assert_eq(got, c[0], "a second Shift-box takes nothing out")


func test_the_blue_arrow_waits_for_a_selection_then_draws_its_march() -> void:
	view.lay_sheet(int(WarRoom.pieces(repo, state)[0]["sheet"]))
	await wait_process_frames(2)
	var input := view.plan_input()
	watch_signals(input)
	input.pick_kind("arrow", "blue")
	assert_signal_emitted(input, "refused")
	assert_false(input.tool.in_hand(), "no selection: the arrow cannot be taken")
	assert_ne(input.why_of("blue", "arrow"), Msg.ok())
	var p := _first_land_piece()
	var at: Vector2 = p["press"]
	_press(at)
	_release(at)
	assert_eq(input.why_of("blue", "arrow"), Msg.ok())
	input.pick_kind("arrow", "blue")
	assert_true(input.tool.in_hand())
	var from := at + Vector2(-40, 30)   # the arrow's start is free
	_press(from)
	for i in 10:
		_move(from + Vector2(12 * i, -6 * i))
	_release(from + Vector2(120, -60))
	assert_signal_emitted(input, "order_drawn")
	var args: Array = get_signal_parameters(input, "order_drawn")
	assert_eq(args[0], [String(p["code"])], "one unit a piece")
	assert_gt((args[1] as PackedVector2Array).size(), 2, "the stroke's own samples, for the fit")
	assert_eq(int(state.war_plans["rev"]), 0, "an order is no stroke on the paper")


func test_a_right_click_on_our_piece_opens_no_menu() -> void:
	view.lay_sheet(int(WarRoom.pieces(repo, state)[0]["sheet"]))
	await wait_process_frames(2)
	var at: Vector2 = _first_land_piece()["press"]
	watch_signals(view)
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_RIGHT
		e.pressed = pressed
		e.position = at
		view._gui_input(e)
	assert_signal_not_emitted(view, "ground_menu_requested")
	assert_signal_not_emitted(view, "plan_menu_requested")
	assert_signal_not_emitted(view, "army_menu_requested", "the room opens no order menu of its own")


func test_a_pennant_stands_where_the_order_goes_and_its_click_asks_the_route() -> void:
	view.lay_sheet(int(WarRoom.pieces(repo, state)[0]["sheet"]))
	await wait_process_frames(2)
	var p := _first_land_piece()
	var code := String(p["code"])
	var to: Vector2 = (p["at"] as Vector2) + Vector2(6.0, 0.0)
	var dest := ArmyRoute.pack_to_metres(repo, to)
	CourierSystem.dispatch(repo, state, CourierSystem.ORDINARY, code,
		{"action_code": "ARMY_MARCH", "dest_x_m": dest.x, "dest_y_m": dest.y})
	view.refresh()
	var pennants: WarPennants = view.get_node("%Pennants")
	var node := pennants.pennant(code)
	assert_not_null(node)
	assert_string_starts_with((node.get_node("Slip") as Label3D).text, "courier riding · ")
	var art := node.get_node("Art") as Node3D
	assert_not_null(art, "the pennant is the room art's model, not a drawn pole and quad")
	var tall := 0.0
	for m: MeshInstance3D in Map3DUnits.meshes(art):
		tall = maxf(tall, ((m.transform * m.get_aabb()).end.y) * art.scale.y)
	assert_almost_eq(tall, repo.bal("war_piece_figure_mm") / 1000.0 * repo.bal("war_pennant_h_ratio"), 0.0005,
		"scaled to the pole height the war_* keys give")
	watch_signals(view)
	var hit: Dictionary = pennants.screen_hits(view.get_node("%Camera"), view.window_scale())[0]
	var at := (hit["rect"] as Rect2).get_center()
	_press(at)
	_release(at)
	assert_signal_emitted_with_parameters(view, "route_clicked", [code, at])
	var arrows: Array = view._pointer.orders()
	assert_eq(arrows.size(), 1, "the march is its blue crayon arrow from the piece to its pennant, never a dashed line")
	assert_eq(String(arrows[0]["kind"]), WarOrderArrows.SEALED)
	assert_false(((view.get_node("%PlanHud") as WarPlanHud).orders_ink()["crayon"] as Array).is_empty(), "drawn in crayon")
	CourierSystem.dispatch(repo, state, CourierSystem.ORDINARY, code, {"action_code": "ARMY_GARRISON"})
	view.refresh()
	assert_string_starts_with((pennants.pennant(code).get_node("Slip") as Label3D).text, "countermand riding · ")
	state.couriers.clear()
	ArmyRoute.set_march(repo, state, code, to)
	view.refresh()
	assert_eq((pennants.pennant(code).get_node("Slip") as Label3D).text, "order received")
	ArmyRoute.set_garrison(repo, state, code)
	view.refresh()
	assert_null(pennants.pennant(code), "struck when the column stands down")


func test_the_hud_draws_rings_hints_a_marquee_and_the_live_layer_the_supply_road() -> void:
	var hud: WarHud = view.get_node("%Hud")
	var pal: Dictionary = repo.war_palette
	hud.draw_state([], Rect2(), [], pal["plan_red"], pal["chalk"])
	hud.set_supply([], pal["supply_route"])
	assert_false(hud.drawing())
	hud.draw_state([{"at": Vector2(40, 40), "r": 30.0, "colour": pal["plan_blue"]}], Rect2(), [], pal["plan_red"],
		pal["chalk"])
	assert_true(hud.drawing(), "a selection ring")
	hud.draw_state([], Rect2(), [Vector2(80, 80)], pal["plan_red"], pal["chalk"])
	assert_true(hud.drawing(), "an intel hint")
	hud.draw_state([], Rect2(), [], pal["plan_red"], pal["chalk"])
	hud.set_supply([{"at": Vector2(5, 5), "lit": true}], pal["supply_route"])
	assert_true(hud.drawing(), "a lit town")
	var live := view.get_node("%PlanHud") as WarPlanHud
	live.show_road([PackedVector2Array([Vector2(5, 5), Vector2(300, 40)])], pal["supply_route"], 6.0, 16.0)
	assert_true(live.drawing(), "the bold dashed road, under the march's crayon")


func test_a_sheet_roll_hides_the_pennants() -> void:
	view.lay_sheet(int(WarRoom.pieces(repo, state)[0]["sheet"]))
	await wait_process_frames(2)
	view.swap_to((view.sheet_index() + 1) % WarSheets.series(repo).size())
	view._process(0.01)
	assert_false((view.get_node("%Pennants") as Node3D).visible, "pennants are put away while the sheet rolls")
	assert_eq(view._pointer.orders(), [], "and so are their arrows")
	view._process(repo.bal("war_sheet_swap_s"))
	assert_true((view.get_node("%Pennants") as Node3D).visible)


func test_wasd_pans_but_not_while_a_text_box_has_focus() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	var box := LineEdit.new()
	add_child_autofree(box)
	var before := view.camera_rig().target
	Input.parse_input_event(_key(KEY_A, true))
	await wait_process_frames(1)   # the input buffer is flushed on the frame
	assert_true(view.key_pan(0.1), "A pans the room")
	box.grab_focus()
	var moved := view.camera_rig().target
	assert_false(view.key_pan(0.1), "the talk box keeps its keys")
	await wait_process_frames(1)
	Input.parse_input_event(_key(KEY_A, false))
	await wait_process_frames(1)
	assert_ne(moved, before)
	assert_eq(view.camera_rig().target, moved, "nor does the room's own frame pan it")


func test_the_easels_board_faces_the_table() -> void:
	var panel := (view.get_node("%BoardPanel") as Node3D).global_transform
	assert_gt(panel.basis.z.normalized().dot((Vector3.ZERO - panel.origin) * Vector3(1, 0, 1)), 0.0)


func test_entering_the_board_flies_the_camera_square_in_front_of_it_and_back() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	var cam := view.get_node("%Camera") as Camera3D
	var before := cam.transform
	view.board.enter()
	assert_eq(view.board.mode, "to_board")
	await wait_seconds(repo.bal("war_board_fly_s") + 0.2)
	assert_eq(view.board.mode, "board")
	var panel := (view.get_node("%BoardPanel") as Node3D).global_transform
	assert_almost_eq((-cam.global_transform.basis.z).dot(-panel.basis.z.normalized()), 1.0, 0.001, "square to the panel")
	view.board.leave()
	await wait_seconds(repo.bal("war_board_fly_s") + 0.2)
	assert_eq(view.board.mode, "table")
	assert_almost_eq(cam.transform.origin.distance_to(before.origin), 0.0, 0.001, "back where it left")


## a march's arrow pinned on the table still hung over the
## board after the camera turned to it. The HUD's marks are the table's.
func test_the_huds_marks_are_put_away_while_the_board_holds_the_camera() -> void:
	var p: Dictionary = WarRoom.pieces(repo, state)[0]
	view.lay_sheet(int(p["sheet"]))
	await wait_process_frames(2)
	var code := String(p["code"])
	view.aim.aiming = true
	view.aim.code = code
	view.aim.dest = (WarSheets.series(repo)[int(p["sheet"])]["rect"] as Rect2).get_center()
	view.select(code)
	var hud := view.get_node("%Hud") as WarHud
	# a selected piece glows on the table itself (no HUD ring): a lit town is the HUD's mark here
	hud.set_supply([{"at": Vector2(5, 5), "lit": true}], repo.war_palette["supply_route"])
	assert_true(hud.drawing(), "the HUD's marks are drawn over the table")
	assert_true(hud.is_visible_in_tree())
	view.board.enter()
	assert_false(hud.is_visible_in_tree(), "flying to the board, the marks go")
	await wait_seconds(repo.bal("war_board_fly_s") + 0.2)
	assert_false(hud.is_visible_in_tree(), "and stay away while the board is studied")
	view.board.leave()
	await wait_process_frames(2)
	assert_false(hud.is_visible_in_tree(), "not back until the camera is")
	await wait_seconds(repo.bal("war_board_fly_s") + 0.2)
	assert_true(hud.is_visible_in_tree(), "back over the table, the marks return")


func test_in_board_view_a_left_click_on_the_panel_is_the_boards_not_the_rooms() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	view.board.enter()
	await wait_seconds(repo.bal("war_board_fly_s") + 0.2)
	watch_signals(view)
	var at := view.size * 0.5   # the panel's centre is under the view's centre
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = at
		view._gui_input(e)
	assert_signal_emitted(view, "board_clicked")
	assert_signal_not_emitted(view, "piece_selected")
	assert_signal_not_emitted(view, "selection_cleared")


func test_a_board_click_with_a_little_jitter_is_still_a_click() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	view.board.enter()
	await wait_seconds(repo.bal("war_board_fly_s") + 0.2)
	watch_signals(view)
	_board_click(view.size * 0.5, Vector2(1, 0))
	assert_signal_emit_count(view, "board_clicked", 2, "the press and the release both reach the board")
	var release: Array = get_signal_parameters(view, "board_clicked", 1)
	assert_gte((release[0] as Vector2).x, 0.0, "released on the board")


func test_a_board_drag_still_releases_the_button_but_off_the_board() -> void:
	view.lay_sheet(0)
	await wait_process_frames(2)
	view.board.enter()
	await wait_seconds(repo.bal("war_board_fly_s") + 0.2)
	watch_signals(view)
	_board_click(view.size * 0.5, Vector2(60, 0))
	assert_signal_emit_count(view, "board_clicked", 2, "the button is never left held in the board")
	var release: Array = get_signal_parameters(view, "board_clicked", 1)
	assert_lt((release[0] as Vector2).x, 0.0, "a pan's release lands off the board, so no note fires")
