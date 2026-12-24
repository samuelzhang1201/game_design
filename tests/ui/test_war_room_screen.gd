extends "res://tests/ui/war_room_court.gd"
const SuiteData := preload("res://tests/suite_data.gd")
## The WAR ROOM tab opens the plotting room over the map:
## its sheets, its pieces, the margin, the board on the easel.

func test_the_tab_lays_the_home_provinces_sheet_over_the_map() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_seconds(session.kernel.data.bal("war_unroll_s") + 0.1)   # the room comes down over that time
	var screen := r.war_room_screen()
	assert_true(screen.visible)
	var map: Control = r.current_screen.map_panel()
	var column: Control = r.current_screen.left_column()
	var wide := Rect2(column.global_position, Vector2(map.global_position.x + map.size.x - column.global_position.x, map.size.y))
	assert_eq(screen.size, wide.size, "the room runs from the column's left edge to the map's right edge")
	assert_eq(screen.position, Vector2(column.global_position.x, map.global_position.y))
	var home := MapManors.home_province(session.kernel.data, session.kernel.state)
	var row: Dictionary = session.kernel.data.provinces[home]
	var at := Vector2(float(row["center_x"]), float(row["center_y"]))
	assert_eq(screen.view().sheet_index(), WarSheets.sheet_of(session.kernel.data, at))


## The left column slides away when its card closes; the room opened meanwhile stands where it always does.
func test_the_room_stands_in_its_place_while_a_card_slides_away() -> void:
	session.kernel.data.balance["ui_column_slide_seconds"] = 2.0   # long enough to open the room in the middle
	var r: GameRoot = await _court()
	for stage: GameShell.State in [GameShell.State.COURT, GameShell.State.CONVERSATION]:
		r._switch_to(stage)
		await wait_process_frames(3)
		var column := r.reign_screen().left_column()
		var place := r.tools.war_room_rect()
		column.visible = true
		ScreenLayout.slide_column(column, false)
		await wait_seconds(0.8)
		assert_lt(column.global_position.x, place.position.x, "the column is on its way out")
		r.bottom_bar().button("WAR ROOM").pressed.emit()
		await wait_process_frames(2)
		assert_eq(r.war_room_screen().get_global_rect(), place, "on %s" % GameShell.State.keys()[stage])
		r.war_room_screen().close()


func test_the_tab_again_closes_it_and_another_tab_closes_it_too() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	assert_false(r.war_room_screen().visible)
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	r.bottom_bar().button("LEDGER").pressed.emit()
	await wait_process_frames(2)
	assert_false(r.war_room_screen().visible)
	assert_true(r.ledger_screen().visible)


## a piece's click shows the book shrunk in the room's
## upper-left and NO card beside it (the hover slip has said it); the column's
## card stays where it is, and the margin slip steps right of the book.
func test_a_picked_piece_opens_its_folio_docked_and_no_card() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var screen := r.war_room_screen()
	var detail: MapDetailPanel = r.current_screen.detail_panel()
	var home := detail.get_parent()
	var code := String(WarRoom.pieces(session.kernel.data, session.kernel.state)[0]["code"])
	screen.view().piece_selected.emit(code)
	await wait_process_frames(2)
	var folio := screen.get_node("%Folio") as WarFolioPanel
	assert_true(folio.visible)
	assert_false(folio.is_full(), "docked, not held up")
	assert_eq(detail.get_parent(), home, "the column's card is not borrowed")
	assert_false(detail.has_content(), "and no card is shown")
	var slip := screen.get_node("%Slip") as Control
	assert_gte(slip.get_global_rect().position.x, folio.get_global_rect().position.x + folio.book_rect().end.x,
		"the margin slip stands clear of the book")
	var another := ""
	for p: Dictionary in WarRoom.pieces(session.kernel.data, session.kernel.state):
		if String(p["code"]) != code:
			another = String(p["code"])
			break
	if another != "":
		screen.view().piece_selected.emit(another)
		await wait_process_frames(1)
		assert_eq(folio.code(), another, "another piece swaps the book")
	screen.view().clear_selection()
	assert_false(folio.visible, "letting the piece go closes its book")
	await wait_process_frames(1)
	assert_almost_eq(slip.offset_left, 16.0, 0.01, "and the slip has its corner back")


func test_after_the_room_the_courts_own_card_still_lands_in_the_column() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var screen := r.war_room_screen()
	var code := String(WarRoom.pieces(session.kernel.data, session.kernel.state)[0]["code"])
	screen.view().piece_selected.emit(code)
	await wait_process_frames(1)
	screen.close()
	var detail: MapDetailPanel = r.current_screen.detail_panel()
	detail.show_card(MapRegiments.army_card(session.kernel.data, code, session.kernel.state))
	await wait_process_frames(1)
	assert_true(detail.is_visible_in_tree(), "the column shows the card again")
	assert_true(r.current_screen.left_column().is_ancestor_of(detail))


func test_opening_the_room_withdraws_an_aim_armed_on_the_map() -> void:
	var r: GameRoot = await _court()
	# the first piece may be a house's: summoned, it takes the king's orders
	session.fixture(func(s: GameState) -> void: SuiteData.summoned(session.kernel.data, s))
	var map_orders := r.current_screen.find_child("ArmyOrders", true, false) as ArmyOrderMenu
	var code := String(WarRoom.pieces(session.kernel.data, session.kernel.state)[0]["code"])
	session.clock.set_speed(0)
	assert_eq(map_orders.aim_for(code), Msg.ok(), "the aim is armed on a paused clock")
	assert_eq(map_orders.aiming(), code)
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	assert_eq(map_orders.aiming(), "")


func test_closing_the_room_lets_its_selection_go() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var view := r.war_room_screen().view()
	var code := String(WarRoom.pieces(session.kernel.data, session.kernel.state)[0]["code"])
	view._selected = code
	r.war_room_screen().close()
	assert_eq(view.selected_army(), "")


func test_an_out_of_range_sheet_is_ignored() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var screen := r.war_room_screen()
	var was := screen.view().sheet_index()
	screen.lay_sheet(-1)
	screen.lay_sheet(9999)
	assert_eq(screen.view().sheet_index(), was)


func test_a_regiment_on_another_sheet_is_listed_and_its_row_lays_that_sheet() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var screen := r.war_room_screen()
	var off := WarRoom.off_sheet(session.kernel.data, session.kernel.state, screen.view().sheet_index())
	if off.is_empty():
		pass_test("every regiment stands on the home sheet in this pack")
		return
	var rows := screen.get_node("%Margin").get_children().filter(func(n: Node) -> bool: return n is Button)
	assert_eq(rows.size(), off.size())
	(rows[0] as Button).pressed.emit()
	_roll(screen.view())
	await wait_process_frames(2)
	assert_eq(screen.view().sheet_index(), int(off[0]["sheet"]))


func test_the_margin_slip_is_a_scrolling_slip_of_at_most_war_margin_rows() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(3)
	var screen := r.war_room_screen()
	var scroll := screen.get_node("%MarginScroll") as ScrollContainer
	var rows := screen.get_node("%Margin").get_children().filter(func(n: Node) -> bool: return n is Button)
	var row_h := (rows[0] as Control).get_combined_minimum_size().y if not rows.is_empty() else 0.0
	assert_almost_eq(scroll.custom_minimum_size.y, row_h * minf(float(rows.size()), session.kernel.data.bal("war_margin_rows")), 0.5)
	# the slip, headed by the sheet's title, hangs off the screen's top-left, never from the bottom
	var slip := screen.get_node("%Slip") as Control
	assert_lt(slip.position.y, screen.size.y * 0.25)
	assert_lt(slip.position.x, screen.size.x * 0.2)


func test_a_new_graphics_tier_reaches_the_room_and_the_folio() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var screen := r.war_room_screen()
	var want := {0: Viewport.MSAA_DISABLED, 2: Viewport.MSAA_2X, 4: Viewport.MSAA_4X, 8: Viewport.MSAA_8X}
	for tier: String in ["low", "ultra"]:
		screen.set_tier(tier)
		var msaa: int = want[int(Map3DQuality.num(Map3DQuality.row(session.kernel.data, tier), "msaa", 0.0))]
		assert_eq((screen.view().get_node("%Viewport") as SubViewport).msaa_3d, msaa, tier + ": the room")
		assert_eq((screen.get_node("%Folio").get_node("%FigViewport") as SubViewport).msaa_3d, msaa, tier + ": the figure")


func test_the_margin_keeps_its_buttons_while_the_list_stands_and_refills_on_reopen() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var screen := r.war_room_screen()
	var box := screen.get_node("%Margin")
	var first := box.get_children()
	screen._fill_margin()
	assert_eq(box.get_children(), first, "an unchanged list keeps the very same buttons")
	# shut, a regiment walks onto another sheet, and the room opens again
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(1)
	var sheet := screen.view().sheet_index()
	var mover := ""
	for p: Dictionary in WarRoom.on_sheet(session.kernel.data, session.kernel.state, sheet):
		if not bool(p["naval"]):
			mover = String(p["code"])
			break
	assert_ne(mover, "")
	var far := -1
	for i in WarSheets.series(session.kernel.data).size():
		var rect: Rect2 = WarSheets.series(session.kernel.data)[i]["rect"]
		if WarSheets.sheet_of(session.kernel.data, rect.get_center()) == i and i != sheet:
			far = i
			break
	session.fixture(func(st: GameState) -> void: ArmySystem.ensure(session.kernel.data, st))
	var m := ArmyRoute.pack_to_metres(session.kernel.data, (WarSheets.series(session.kernel.data)[far]["rect"] as Rect2).get_center())
	session.fixture(func(s: GameState) -> void: Regiment.edit_of(s, mover).x_m = m.x)
	session.fixture(func(s: GameState) -> void: Regiment.edit_of(s, mover).y_m = m.y)
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var texts: Array = box.get_children().filter(func(n: Node) -> bool: return n is Button) \
		.map(func(b: Button) -> String: return b.text)
	var label := String(Units.row(session.kernel.data, mover, session.kernel.state).get("label", mover))
	assert_true(texts.any(func(t: String) -> bool: return t.begins_with(label)), "%s is in the margin now" % label)


func test_closing_the_room_hands_the_column_its_place_back() -> void:
	var r: GameRoot = await _court()
	session.realm_card_requested.emit()   # the column is hidden until something is chosen
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	r.war_room_screen().close()
	await wait_process_frames(1)
	assert_false(r.war_room_screen().visible)
	assert_true(r.current_screen.left_column().is_visible_in_tree())


func test_the_easel_shows_the_missive_board_and_a_note_opens_the_full_board_over_the_room() -> void:
	var r: GameRoot = await _court()
	var id: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, MissiveLog.make("spy", "credible", 3,
		MapTarget.point(Vector2(500, 300)), "A letter", [])))
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var screen := r.war_room_screen()
	var board := screen.board_screen()
	assert_not_null(board)
	assert_true(board.board_only())
	assert_not_null(board.find_child("Note%d" % id, true, false), "the easel carries the real letters")
	board.note_chosen.emit(id)
	await wait_process_frames(1)
	assert_true(r.missive_screen().visible, "the full board opens")
	assert_eq(r.missive_screen().selected(), id, "on that letter")
	assert_true(screen.visible, "over the room, which stays open")


## A letter that comes while the room is shut stands on the easel when it opens again.
func test_the_easel_shows_the_letters_that_came_while_the_room_was_shut() -> void:
	var r: GameRoot = await _court()
	var screen := r.war_room_screen()
	r.tools.toggle_war_room()
	await wait_process_frames(2)
	r.tools.toggle_war_room()
	await wait_process_frames(2)
	assert_false(screen.visible, "the room is shut")
	var id: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, MissiveLog.make("spy", "credible", 3,
		MapTarget.point(Vector2(500, 300)), "A letter", [])))
	await wait_process_frames(2)
	r.tools.toggle_war_room()
	await wait_process_frames(2)
	assert_not_null(screen.board_screen().find_child("Note%d" % id, true, false), "the new letter is on the board")


## A march armed from the menu (its destination pinned) must not show its arrow
## once the camera turns to the board: studying the board gives the armed order up.
func test_turning_to_the_board_gives_an_armed_march_up() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var screen := r.war_room_screen()
	var view := screen.view()
	var code := ""
	for p: Dictionary in WarRoom.on_sheet(session.kernel.data, session.kernel.state, view.sheet_index(), screen.drawn()):
		if Msg.is_ok(screen.orders().aim_for(String(p["code"]))):
			code = String(p["code"])
			break
	assert_ne(code, "", "a land regiment's march is armed")
	assert_true(view.aim.aiming)
	view.board.enter()
	await wait_process_frames(1)
	assert_eq(screen.orders().aiming(), "", "the armed march is withdrawn")
	assert_false(view.aim.aiming)
	assert_false((view.get_node("%Hud") as CanvasItem).is_visible_in_tree(), "no mark hangs over the board")


func test_escape_in_board_view_returns_to_the_table_not_the_pause_menu() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var view := r.war_room_screen().view()
	view.board.enter()
	await wait_seconds(session.kernel.data.bal("war_board_fly_s") + 0.2)
	var e := InputEventKey.new()
	e.keycode = KEY_ESCAPE
	e.physical_keycode = KEY_ESCAPE
	e.pressed = true
	r.get_viewport().push_input(e)
	await wait_process_frames(2)
	assert_eq(view.board.mode, "to_table")
	assert_false(r._pause_menu.visible, "Escape went to the board, not the pause menu")


func test_a_click_on_the_easel_at_a_notes_place_opens_that_letter() -> void:
	var r: GameRoot = await _court()
	var id: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, MissiveLog.make("spy", "credible", 3,
		MapTarget.point(Vector2(500, 300)), "A letter", [])))
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var screen := r.war_room_screen()
	screen.refresh_board()
	await wait_process_frames(2)
	var note := screen.board_screen().find_child("Note%d" % id, true, false) as Button
	var layout := Vector2(screen.board_screen().get_viewport().size_2d_override)
	if layout == Vector2.ZERO:
		layout = Vector2(screen.board_screen().get_viewport().size)
	var uv := note.get_global_rect().get_center() / layout
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		screen._push_board_click(uv, e)
	await wait_process_frames(1)
	assert_true(r.missive_screen().visible, "a real click through the panel")
	assert_eq(r.missive_screen().selected(), id)


func test_show_on_map_from_the_board_over_the_room_leaves_the_room() -> void:
	var r: GameRoot = await _court()
	var id: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, MissiveLog.make("spy", "credible", 3,
		MapTarget.point(Vector2(500, 300)), "A letter", [])))
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	r.tools.open_missive_over_war_room(id)
	r.missive_screen().show_requested.emit(MissiveLog.subject_of(MissiveLog.find(session.kernel.state, id)))
	await wait_process_frames(1)
	assert_false(r.war_room_screen().visible, "the map the letter points at is shown, not hidden under the room")


func test_a_screen_switch_under_the_room_unrolls_no_stale_report() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_seconds(session.kernel.data.bal("war_unroll_s") + 0.2)
	r._switch_to(GameShell.State.COURT)
	await wait_process_frames(1)
	var rolls := r.get_children().filter(func(n: Node) -> bool: return n is WarScrollReveal and not n.is_queued_for_deletion())
	assert_eq(rolls.size(), 0, "the old column's picture is not drawn over the new screen")


## Restart pressed in the room as it comes down: it closes with no reign behind it, and nothing
## of it is drawn over the title.
func test_a_restart_from_the_room_leaves_nothing_of_it() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var view := r.war_room_screen().view()
	r.restart_reign()
	await wait_process_frames(1)
	assert_null(session.kernel.state)
	assert_false(r.war_room_screen().visible)
	assert_eq(view._pointer.orders(), [], "no reign, no march to draw")
	assert_false(r.get_children().any(func(n: Node) -> bool: return n is WarScrollReveal), "no scroll is drawn over the title")


## A piece stands
## where the 3D map DRAWS its regiment (mid-day ahead of the kernel's spot),
## and the margin sorts by that place too.
func test_the_pieces_stand_where_the_map_draws_them() -> void:
	var r: GameRoot = await _court()
	var screen := r.war_room_screen()
	var code := ""
	var engine := Vector2.ZERO
	# a land regiment whose sheet holds another of ours, so there is a second
	# piece to compare (the series' scale decides which: derived, not named)
	var mine := MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state)
	for reg: Dictionary in mine:
		if String(reg.get("is_naval", "0")) == "1":
			continue
		var reg_at := ArmyRoute.position_of(session.kernel.data, session.kernel.state, reg)
		var sheet := WarSheets.sheet_of(session.kernel.data, reg_at + Vector2(4.5, -1.25))
		var rect: Rect2 = WarSheets.series(session.kernel.data)[sheet]["rect"]
		var shared := mine.any(func(o: Dictionary) -> bool:
			return String(o["regiment_code"]) != String(reg["regiment_code"]) \
				and rect.has_point(ArmyRoute.position_of(session.kernel.data, session.kernel.state, o)))
		# and in open ground: a neighbour within a plinth's reach of the drawn point
		# would spread this piece off it (the 4400 m camp pitch)
		var crowded := mine.any(func(o: Dictionary) -> bool:
			return String(o["regiment_code"]) != String(reg["regiment_code"]) \
				and ArmyRoute.position_of(session.kernel.data, session.kernel.state, o).distance_to(reg_at + Vector2(4.5, -1.25)) < 6.0)
		if shared and not crowded:
			code = String(reg["regiment_code"])
			engine = reg_at
			break
	assert_ne(code, "", "some sheet holds two of our regiments")
	# on the march: a regiment quartered in a town stands as its garrison's piece
	session.fixture(func(st: GameState) -> void: ArmySystem.ensure(session.kernel.data, st))
	session.fixture(func(st: GameState) -> void: ArmyRoute.set_march(session.kernel.data, st, code, engine + Vector2(40.0, 0.0)))
	var drawn := engine + Vector2(4.5, -1.25)   # mid-day: part of a day's march ahead
	screen.drawn_source = func() -> Dictionary: return {code: drawn}
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	screen.view().lay_sheet(WarSheets.sheet_of(session.kernel.data, drawn))
	await wait_process_frames(3)
	var at: Dictionary = screen.view().piece_pack_positions()
	assert_true(at.has(code))
	assert_almost_eq((at[code] as Vector2).distance_to(drawn), 0.0, 0.001, "the piece stands on the map's spot")
	assert_almost_eq(screen.view().position_of(code).distance_to(drawn), 0.0, 0.001, "and the rake measures from it")
	var other := ""
	var reach := session.kernel.data.bal("war_spread_max_m") * screen.view().sheet_rect().size.x / session.kernel.data.bal("war_table_w_m")
	for reg: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		var c := String(reg["regiment_code"])
		if c != code and at.has(c):
			other = c
			# every unit at its own kernel spot (the seat's is its town's point),
			# or stepped aside on the table from a neighbour sharing it
			# (war_spread_max_m at most)
			var want := ArmyRoute.position_of(session.kernel.data, session.kernel.state, reg)
			var off := (at[c] as Vector2) - want
			assert_lte(maxf(absf(off.x), absf(off.y)), reach + 0.001,
				"a regiment the map does not name stands at the engine's spot")
	assert_ne(other, "", "the sheet holds another piece to compare")


func test_a_rest_on_the_table_shows_the_slip_and_a_move_hides_it() -> void:
	var screen := await _open_room()
	var view := screen.view()
	var slip := screen.get_node("%HoverSlip") as WarHoverSlip
	var at := Vector2(view.size) * 0.5
	var pk: Vector2 = view.pack_at(at)
	view.ground_hovered.emit(pk, at)
	await wait_process_frames(1)
	assert_true(slip.visible)
	var first := ((slip.get_node("%Lines") as Node).get_child(0) as Label).text
	assert_eq(first, Words.text(session.kernel.data, session.kernel.state, Intel.place_label(session.kernel.data, session.kernel.state, pk)))
	view.hover_cleared.emit()
	assert_false(slip.visible)


func test_the_arrows_slip_goes_when_the_aim_ends() -> void:
	var screen := await _open_room()
	var view := screen.view()
	var slip := screen.get_node("%HoverSlip") as WarHoverSlip
	var code := ""
	for r: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if String(r.get("is_naval", "0")) != "1":
			code = String(r["regiment_code"])
			break
	view.aim.aiming = true
	var at := Vector2(view.size) * 0.5
	view.order_aimed.emit(code, view.pack_at(at), at)
	await wait_process_frames(1)
	assert_true(slip.visible)
	view.aim.aiming = false   # COMMIT, a click away or Escape: ArmyOrderMenu._set_aim("")
	assert_false(slip.visible)
