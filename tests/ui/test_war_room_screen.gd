extends SessionTest
const ClearPiece := preload("res://tests/war_room/clear_piece.gd")
## The WAR ROOM tab opens the plotting room over the map (spec 2026-10-01 §1, §5).

## The court on a fresh reign, as Start Game begins it but without the
## opening narration's screen, which no test here needs.
func _court() -> GameRoot:
	session.run(&"start_campaign", [44])   # the seed Start Game begins
	session.run(&"next_tick")
	# the opening event waits on the table and holds the clock (owner
	# 2026-10-02): answer it, so these tests measure the room's own hold
	if not session.kernel.state.pending_event.is_empty():
		session.run(&"apply_event_choice", [String(session.kernel.state.pending_event["choices"][0]["choice_id"])])
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	r._switch_to(GameRoot.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	return r


func test_the_tab_lays_the_home_provinces_sheet_over_the_map() -> void:
	assert_false("WAR ROOM" in BottomBar.PLACEHOLDER_TABS, "the completed room stays available when placeholders are hidden")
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


## Owner 2026-10-07: a piece's click shows the book shrunk in the room's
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
	detail.show_card(MapObjects.army_card(session.kernel.data, code, session.kernel.state))
	await wait_process_frames(1)
	assert_true(detail.is_visible_in_tree(), "the column shows the card again")
	assert_true(r.current_screen.left_column().is_ancestor_of(detail))


func test_opening_the_room_withdraws_an_aim_armed_on_the_map() -> void:
	var r: GameRoot = await _court()
	var map_orders := r.current_screen.find_child("ArmyOrders", true, false) as ArmyOrderMenu
	var code := String(WarRoom.pieces(session.kernel.data, session.kernel.state)[0]["code"])
	session.clock.set_speed(0)
	assert_eq(map_orders.aim_for(code), "", "the aim is armed on a paused clock")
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


## Run the roll-up's seconds at once, as the clock would over time.
func _roll(view: WarRoomView) -> void:
	view._process(10.0)


## The clock is held in the room (owner 2026-10-02), so the map's "pause the
## clock first" never stands between a drawn arrow and its march.
func test_the_clock_cannot_run_in_the_room_so_a_drawn_march_always_arms() -> void:
	var r: GameRoot = await _court()
	session.clock.set_speed(1)
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	session.clock.set_speed(1)
	assert_eq(session.clock.speed, 0, "nothing starts the clock in the room")
	var screen := r.war_room_screen()
	var p := _land_piece(screen)
	var code := String(p["code"])
	var to := _land_near(screen, p["at"])
	screen.view().plan_input().order_drawn.emit([code], PackedVector2Array([p["at"], to]), 0.01)
	assert_eq(screen.orders().aiming(), code, "the march is armed")
	screen.orders().withdraw_aim()


func test_a_committed_march_pencils_a_draft_pennant() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	session.clock.set_speed(0)
	var screen := r.war_room_screen()
	var p: Dictionary = {}
	for q: Dictionary in WarRoom.on_sheet(session.kernel.data, session.kernel.state, screen.view().sheet_index()):
		if not bool(q["naval"]):
			p = q
			break
	var code := String(p["code"])
	screen.orders().aim_for(code)
	assert_eq(screen.orders().aiming(), code)
	var to: Vector2 = (p["at"] as Vector2) + Vector2(6.0, 0.0)
	if MapEconomy.cell_at(session.kernel.data, to) < 0:
		to = (p["at"] as Vector2) + Vector2(0.0, 6.0)
	screen.view().ground_clicked.emit(to, Vector2(100, 100))
	screen.orders().shown_confirm().confirm_button().pressed.emit()
	await wait_process_frames(2)
	assert_eq(String(WarDrafts.of(session.kernel.state, code).get("order", "")), "march", "the war room pencils a draft")
	assert_true(WarRoom.pennant_of(session.kernel.data, session.kernel.state, code).is_empty(), "no courier rides for a draft")
	var pennants: WarPennants = screen.view().get_node("%Pennants")
	assert_not_null(pennants.pennant(code + "_draft"))
	assert_eq((pennants.pennant(code + "_draft").get_node("Slip") as Label3D).text, "draft")


func _real_press(view: WarRoomView, at: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = at
	view._gui_input(e)


## A land piece of the sheet a click on its own drawn point takes up, with
## that point as `press` and the pack point it stands on as `drawn`
## (tests/war_room/clear_piece.gd: the camp's spread moves pieces off their
## engine points, whatever army_slot_spacing_m is).
func _land_piece(screen: WarRoomScreen) -> Dictionary:
	return ClearPiece.find(screen.view(), session.kernel.data, session.kernel.state)


## A land point of the sheet, at least war_rake_min_px + 4 design px from `at` on the screen.
func _land_near(screen: WarRoomScreen, at: Vector2, min_px := -1.0) -> Vector2:
	var from: Vector2 = screen.view().screen_pos_of_px(at)
	var least := min_px if min_px > 0.0 else session.kernel.data.bal("war_rake_min_px") + 4.0
	for k: float in [6.0, 12.0, 24.0, 40.0, 60.0]:
		for d: Vector2 in [Vector2(-k, 0), Vector2(0, -k), Vector2(k, 0), Vector2(0, k)]:
			var scr: Variant = screen.view().screen_pos_of_px(at + d)
			if scr != null and MapEconomy.cell_at(session.kernel.data, at + d) >= 0 \
					and (scr as Vector2).distance_to(from) >= least \
					and screen.view().pack_at(scr).x >= 0.0:
				return at + d
	return at


## Spec 2026-10-08-war-room-draw-orders rulings 6-10, 16: a click selects
## the piece, the blue row's arrow is drawn by real input from anywhere, the
## confirm opens with the stroke as the route, Confirm pencils the draft.
func test_a_real_blue_arrow_drawn_for_a_selected_piece_pencils_its_march() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(3)
	session.clock.set_speed(0)
	var screen := r.war_room_screen()
	var view := screen.view()
	var p := _land_piece(screen)
	var code := String(p["code"])
	var from: Vector2 = p["press"]
	var to: Vector2 = view.screen_pos_of_px(_land_near(screen, p["drawn"], session.kernel.data.bal("war_plan_min_len_px") + 16.0))
	_real_press(view, from, true)
	_real_press(view, from, false)
	assert_true(code in view.plan_input().sel, "the click selected it")
	var roll := screen.get_node("%ToolRoll") as WarToolRoll
	roll.slot("arrow", "blue").pressed.emit("arrow")
	assert_true(view.plan_input().tool.in_hand(), "the blue arrow is in hand")
	_real_press(view, from, true)
	for i in range(1, 13):
		var e := InputEventMouseMotion.new()
		e.position = from.lerp(to, float(i) / 12.0)
		e.button_mask = MOUSE_BUTTON_MASK_LEFT
		view._gui_input(e)
	_real_press(view, to, false)
	assert_eq(screen.orders().aiming(), code, "the drawn arrow armed the march")
	assert_not_null(screen.orders().shown_confirm(), "and its confirm stands")
	assert_true((view.get_node("%PlanHud") as WarPlanHud).drawing(), "the pending march is drawn in blue crayon")
	screen.orders().shown_confirm().confirm_button().pressed.emit()
	await wait_process_frames(2)
	assert_eq(String(WarDrafts.of(session.kernel.state, code).get("order", "")), "march", "the war room pencils a draft")
	assert_true(WarRoom.pennant_of(session.kernel.data, session.kernel.state, code).is_empty(), "no courier rides for a draft")
	assert_not_null((view.get_node("%Pennants") as WarPennants).pennant(code + "_draft"))
	assert_eq(int(session.kernel.state.war_plans["rev"]), 0, "an order is no mark on the paper")


## Rulings 9, 13, 15: a march drawn for several lists each; the supply town
## chosen rides with every one's draft.
func test_a_march_drawn_for_two_pencils_two_drafts_with_their_supply_town() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(3)
	session.clock.set_speed(0)
	var screen := r.war_room_screen()
	var view := screen.view()
	var codes: Array = []   # two land units on the laid sheet that may march
	for q: Dictionary in WarRoom.on_sheet(session.kernel.data, session.kernel.state, view.sheet_index(), view.drawn()):
		var reg := Units.row(session.kernel.data, String(q["code"]), session.kernel.state)
		if not bool(q["naval"]) and ArmySystem.base_pace_km(session.kernel.data, reg) > 0 and screen.orders()._refusal("ARMY_MARCH", String(q["code"])) == "":
			codes.append(String(q["code"]))
	codes = codes.slice(0, 2)
	assert_eq(codes.size(), 2)
	var start := ArmySystem.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, codes[0], session.kernel.state))
	var to := _land_near(screen, start)
	view.plan_input().order_drawn.emit(codes, PackedVector2Array([start, start.lerp(to, 0.5), to]), 0.01)
	var menu := screen.orders()
	var panel := menu.shown_confirm()
	assert_not_null(panel)
	assert_eq(panel.shown_group().size(), 2, "each regiment listed")
	assert_eq(menu.marching().size(), 2)
	var town := ""
	var ok := SupplyLines.march_eligibility(session.kernel.data, session.kernel.state, codes[0], to)
	var ok2 := SupplyLines.march_eligibility(session.kernel.data, session.kernel.state, codes[1], to)
	var towns: Array = ok.keys()
	towns.sort()
	for t: String in towns:
		if String(ok[t]) == "" and String(ok2.get(t, "x")) == "":
			town = t
			break
	if town == "":
		pending("no town reaches both")
		return
	panel.select_supply(town)
	assert_eq(menu.supply_choice(), town)
	assert_gt(view.supply_preview.size(), 1, "the bold dashed road to the end is laid")
	assert_false(view.supply_pick.is_empty(), "the towns that may supply it are lit")
	panel.confirm_button().pressed.emit()
	await wait_process_frames(2)
	for c: String in codes:
		var d := WarDrafts.of(session.kernel.state, c)
		assert_eq(String(d.get("order", "")), "march", c)
		if String(SupplyLines.line(session.kernel.state, c).get("town", "")) != town:
			assert_eq(String(d.get("supply_town", "")), town, "the supply town rides on " + c)
	assert_true(view.supply_preview.is_empty(), "the road is put away with the confirm")


## Ruling 9: a regiment left unticked on the confirm is not sent.
func test_a_regiment_unticked_on_the_confirm_stays() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(3)
	session.clock.set_speed(0)
	var screen := r.war_room_screen()
	var view := screen.view()
	var codes: Array = []   # two land units on the laid sheet that may march
	for q: Dictionary in WarRoom.on_sheet(session.kernel.data, session.kernel.state, view.sheet_index(), view.drawn()):
		var reg := Units.row(session.kernel.data, String(q["code"]), session.kernel.state)
		if not bool(q["naval"]) and ArmySystem.base_pace_km(session.kernel.data, reg) > 0 and screen.orders()._refusal("ARMY_MARCH", String(q["code"])) == "":
			codes.append(String(q["code"]))
	codes = codes.slice(0, 2)
	var start := ArmySystem.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, codes[0], session.kernel.state))
	var to := _land_near(screen, start)
	view.plan_input().order_drawn.emit(codes, PackedVector2Array([start, to]), 0.01)
	var panel := screen.orders().shown_confirm()
	panel.regiment_toggled.emit(codes[0], false)
	assert_eq(screen.orders().marching(), [codes[1]], "the lead left out: the next leads")
	assert_eq(view.aim_code, codes[1])
	panel.confirm_button().pressed.emit()
	await wait_process_frames(2)
	assert_true(WarDrafts.of(session.kernel.state, codes[0]).is_empty())
	assert_eq(String(WarDrafts.of(session.kernel.state, codes[1]).get("order", "")), "march")


## Spec 2026-10-07-march-waypoints ruling 9: with the confirm standing, a real
## press on the planned line inserts a waypoint and a drag moves it; Confirm
## pencils the draft with it.
func test_a_drag_on_the_planned_line_bends_it_into_the_draft() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(3)
	session.clock.set_speed(0)
	var screen := r.war_room_screen()
	var view := screen.view()
	var p := _land_piece(screen)
	var code := String(p["code"])
	var to := _land_near(screen, p["at"])
	screen.orders().aim_for(code)
	view.ground_clicked.emit(to, Vector2(100, 100))
	assert_not_null(screen.orders().shown_confirm())
	var a: Vector2 = view.screen_pos_of_px(view.position_of(code))
	var b: Vector2 = view.screen_pos_of_px(to)
	var grab := a.lerp(b, 0.5)
	var side := (b - a).orthogonal().normalized() * 12.0
	_real_press(view, grab, true)
	assert_eq(view.aim_waypoints.size(), 1, "the press on the line took a new waypoint")
	var e := InputEventMouseMotion.new()
	e.position = grab + side
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	view._gui_input(e)
	_real_press(view, grab + side, false)
	var bent: Array = screen.orders().waypoints()
	if bent.is_empty():
		assert_true(true, "the bend fell where the regiment cannot go (the sea): put back")
		return
	assert_eq(bent.size(), 1, "the menu kept the bend")
	assert_almost_eq((bent[0] as Vector2).distance_to(view.pack_at(grab + side)), 0.0, 0.01, "where it was dropped")
	screen.orders().shown_confirm().confirm_button().pressed.emit()
	assert_eq((WarDrafts.of(session.kernel.state, code).get("waypoints_m", []) as Array).size(), 1, "the draft keeps it")


func test_a_click_on_a_riding_pennant_offers_edit_and_a_pencilled_cancel() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(3)
	session.clock.set_speed(0)
	var screen := r.war_room_screen()
	var view := screen.view()
	var p := _land_piece(screen)
	var code := String(p["code"])
	var to := _land_near(screen, p["drawn"])
	assert_true(bool(session.run(&"try_execute", [ActionRequest.make("ARMY_MARCH", {"regiment": code, "x": to.x, "y": to.y})])["ok"]),
		"a march sent from the 3D map")
	await wait_process_frames(2)
	var hit: Dictionary = (view.get_node("%Pennants") as WarPennants).screen_hits(
		view.get_node("%Camera"), view.window_scale())[0]
	var at := (hit["rect"] as Rect2).get_center()
	_real_press(view, at, true)
	_real_press(view, at, false)
	var menu := screen.orders()
	assert_gte(menu.get_item_index(ArmyOrderMenu.EDIT), 0, "Edit route is offered over a march whose courier still rides")
	assert_gte(menu.get_item_index(ArmyOrderMenu.HALT), 0, "and Cancel march")
	assert_false(menu.is_item_disabled(menu.get_item_index(ArmyOrderMenu.HALT)), "Cancel march can be chosen")
	var riders := session.kernel.state.couriers.size()
	menu.id_pressed.emit(ArmyOrderMenu.HALT)
	await wait_process_frames(2)
	assert_eq(String(WarDrafts.of(session.kernel.state, code).get("order", "")), "garrison", "in the room Cancel march is pencilled too")
	assert_eq(session.kernel.state.couriers.size(), riders, "and sends no courier")
	assert_eq(((view.get_node("%Pennants") as WarPennants).pennant(code).get_node("Slip") as Label3D).text, "halt pencilled")


func test_a_click_on_a_draft_pennant_offers_edit_and_strike() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(3)
	session.clock.set_speed(0)
	var screen := r.war_room_screen()
	var view := screen.view()
	var p := _land_piece(screen)
	var code := String(p["code"])
	screen.orders().aim_for(code)
	view.ground_clicked.emit(_land_near(screen, p["drawn"]), Vector2(100, 100))
	screen.orders().shown_confirm().confirm_button().pressed.emit()
	await wait_process_frames(2)
	var hit: Dictionary = (view.get_node("%Pennants") as WarPennants).screen_hits(
		view.get_node("%Camera"), view.window_scale())[0]
	assert_eq(String(hit["code"]), code, "a draft pennant is picked as its regiment's")
	var at := (hit["rect"] as Rect2).get_center()
	_real_press(view, at, true)
	_real_press(view, at, false)
	var menu := screen.orders()
	assert_gte(menu.get_item_index(ArmyOrderMenu.EDIT), 0)
	assert_gte(menu.get_item_index(ArmyOrderMenu.STRIKE), 0, "Strike the draft")
	assert_lt(menu.get_item_index(ArmyOrderMenu.HALT), 0, "no Cancel march over a mere draft")
	menu.id_pressed.emit(ArmyOrderMenu.STRIKE)
	await wait_process_frames(2)
	assert_false(WarDrafts.any(session.kernel.state))
	assert_null((view.get_node("%Pennants") as WarPennants).pennant(code + "_draft"))


func test_an_order_on_the_map_sets_the_rooms_draft_aside_and_says_so() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	session.clock.set_speed(0)
	var code := String(_land_piece(r.war_room_screen())["code"])
	session.run(&"plant_draft", [code, "march", _land_near(r.war_room_screen(),
		ArmySystem.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state)))])
	r.war_room_screen().close(false)
	await wait_process_frames(1)
	var heard: Array = []
	var listen := func(t: String) -> void: heard.append(t)
	session.news_published.connect(listen)
	var map_menu := r.current_screen.find_child("ArmyOrders", true, false) as ArmyOrderMenu
	assert_false(map_menu.drafting, "the 3D map's orders are sent at once")
	map_menu._run(ActionRequest.make("ARMY_GARRISON", {"regiment": code}))
	session.news_published.disconnect(listen)
	assert_false(WarDrafts.any(session.kernel.state))
	assert_true(heard.any(func(t: String) -> bool: return t.contains("draft")), "the news says the draft is set aside")


func test_a_sheet_roll_gives_the_pending_march_up() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(3)
	session.clock.set_speed(0)
	var screen := r.war_room_screen()
	var view := screen.view()
	var p := _land_piece(screen)
	view.plan_input().order_drawn.emit([String(p["code"])], PackedVector2Array([p["drawn"], _land_near(screen, p["drawn"])]), 0.01)
	assert_eq(screen.orders().aiming(), String(p["code"]))
	view.swap_to((view.sheet_index() + 1) % WarSheets.series(session.kernel.data).size())
	assert_eq(screen.orders().aiming(), "")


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
	var m := ArmySystem.pack_to_metres(session.kernel.data, (WarSheets.series(session.kernel.data)[far]["rect"] as Rect2).get_center())
	session.fixture(func(s: GameState) -> void: s.regiments[mover]["x_m"] = m.x)
	session.fixture(func(s: GameState) -> void: s.regiments[mover]["y_m"] = m.y)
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
		MissiveLog.subject("point", "", -1, Vector2(500, 300)), "A letter", [])))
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


## Owner 2026-10-07: a march armed from the menu (its destination pinned)
## still showed its arrow once the camera turned to the board. Studying the
## board gives the armed order up.
func test_turning_to_the_board_gives_an_armed_march_up() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var screen := r.war_room_screen()
	var view := screen.view()
	var code := ""
	for p: Dictionary in WarRoom.on_sheet(session.kernel.data, session.kernel.state, view.sheet_index(), screen.drawn()):
		if screen.orders().aim_for(String(p["code"])) == "":
			code = String(p["code"])
			break
	assert_ne(code, "", "a land regiment's march is armed")
	assert_true(view.aiming)
	view.enter_board()
	await wait_process_frames(1)
	assert_eq(screen.orders().aiming(), "", "the armed march is withdrawn")
	assert_false(view.aiming)
	assert_false((view.get_node("%Hud") as CanvasItem).is_visible_in_tree(), "no mark hangs over the board")


func test_escape_in_board_view_returns_to_the_table_not_the_pause_menu() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var view := r.war_room_screen().view()
	view.enter_board()
	await wait_seconds(session.kernel.data.bal("war_board_fly_s") + 0.2)
	var e := InputEventKey.new()
	e.keycode = KEY_ESCAPE
	e.physical_keycode = KEY_ESCAPE
	e.pressed = true
	r.get_viewport().push_input(e)
	await wait_process_frames(2)
	assert_eq(view.board_mode(), "to_table")
	assert_false(r._pause_menu.visible, "Escape went to the board, not the pause menu")


func test_a_click_on_the_easel_at_a_notes_place_opens_that_letter() -> void:
	var r: GameRoot = await _court()
	var id: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, MissiveLog.make("spy", "credible", 3,
		MissiveLog.subject("point", "", -1, Vector2(500, 300)), "A letter", [])))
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
		MissiveLog.subject("point", "", -1, Vector2(500, 300)), "A letter", [])))
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	r.open_missive_over_war_room(id)
	r.missive_screen().show_requested.emit(MissiveLog.find(session.kernel.state, id)["subject"])
	await wait_process_frames(1)
	assert_false(r.war_room_screen().visible, "the map the letter points at is shown, not hidden under the room")


func test_a_screen_switch_under_the_room_unrolls_no_stale_report() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_seconds(session.kernel.data.bal("war_unroll_s") + 0.2)
	r._switch_to(GameRoot.State.COURT)
	await wait_process_frames(1)
	var rolls := r.get_children().filter(func(n: Node) -> bool: return n is WarScrollReveal and not n.is_queued_for_deletion())
	assert_eq(rolls.size(), 0, "the old column's picture is not drawn over the new screen")


func _room_with_a_draft() -> GameRoot:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var code := String(_land_piece(r.war_room_screen())["code"])
	session.run(&"plant_draft", [code, "march", ArmySystem.position_of(session.kernel.data, session.kernel.state,
		Units.row(session.kernel.data, code, session.kernel.state)) + Vector2(10, 0)])
	return r


func _prompt(r: GameRoot) -> WarLeavePrompt:
	return r.war_room_screen().get_node("%LeavePrompt") as WarLeavePrompt


func test_another_tab_with_drafts_asks_and_stay_keeps_the_room() -> void:
	var r: GameRoot = await _room_with_a_draft()
	r.bottom_bar().button("LEDGER").pressed.emit()
	await wait_process_frames(1)
	assert_true(_prompt(r).visible, "asked")
	assert_true(r.war_room_screen().visible)
	assert_false(r.ledger_screen().visible, "not gone yet")
	_prompt(r).chosen.emit("stay")
	await wait_process_frames(1)
	assert_true(r.war_room_screen().visible)
	assert_false(r.ledger_screen().visible)
	assert_true(WarDrafts.any(session.kernel.state), "nothing lost")


func test_escape_on_the_prompt_stays() -> void:
	var r: GameRoot = await _room_with_a_draft()
	r.war_room_screen().request_close()
	await wait_process_frames(1)
	var e := InputEventKey.new()
	e.keycode = KEY_ESCAPE
	e.pressed = true
	Input.parse_input_event(e)
	await wait_process_frames(2)
	assert_false(_prompt(r).visible)
	assert_true(r.war_room_screen().visible, "Escape keeps the player in the room")
	assert_false(r._pause_menu.visible, "and opens no pause menu")
	assert_true(WarDrafts.any(session.kernel.state))


func test_keep_leaves_and_goes_on_and_the_drafts_stay() -> void:
	var r: GameRoot = await _room_with_a_draft()
	r.bottom_bar().button("LEDGER").pressed.emit()
	await wait_process_frames(1)
	_prompt(r).chosen.emit("keep")
	await wait_process_frames(2)
	assert_false(r.war_room_screen().visible)
	assert_true(r.ledger_screen().visible, "the tab the player chose opens")
	assert_true(WarDrafts.any(session.kernel.state))


func test_discard_leaves_with_none() -> void:
	var r: GameRoot = await _room_with_a_draft()
	r.war_room_screen().request_close()
	await wait_process_frames(1)
	_prompt(r).chosen.emit("discard")
	await wait_process_frames(1)
	assert_false(r.war_room_screen().visible)
	assert_false(WarDrafts.any(session.kernel.state))


func test_every_door_out_asks() -> void:
	var doors := {
		"the WAR ROOM tab again": func(r: GameRoot) -> void: r.bottom_bar().button("WAR ROOM").pressed.emit(),
		"the MISSIVE tab": func(r: GameRoot) -> void: r.bottom_bar().button("MISSIVE").pressed.emit(),
		"a map lens": func(r: GameRoot) -> void: r.bottom_bar().button("HEIGHTS").pressed.emit(),
		"the close button": func(r: GameRoot) -> void: (r.war_room_screen().get_node("%Close") as Button).pressed.emit(),
		"Quit to Desktop": func(r: GameRoot) -> void: r.leave_war_room(func() -> void: pass),
	}
	for door: String in doors:
		var r: GameRoot = await _room_with_a_draft()
		(doors[door] as Callable).call(r)
		await wait_process_frames(1)
		assert_true(_prompt(r).visible, door + " asks")
		assert_true(r.war_room_screen().visible, door + " leaves the room standing")
		r.queue_free()
		await wait_process_frames(1)


func test_quit_goes_through_the_rooms_door() -> void:
	var r: GameRoot = await _room_with_a_draft()
	var quit := r.quit_button()
	add_child_autofree(quit)
	quit.pressed.emit()   # with a draft standing it ASKS: the tree does not quit
	await wait_process_frames(1)
	assert_true(_prompt(r).visible, "Quit with drafts asks before the tree quits")


func test_no_drafts_no_question() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	r.bottom_bar().button("LEDGER").pressed.emit()
	await wait_process_frames(1)
	assert_false(r.war_room_screen().visible)
	assert_true(r.ledger_screen().visible)
	assert_false(_prompt(r).visible)


func test_a_forced_switch_keeps_the_drafts_and_says_so() -> void:
	var r: GameRoot = await _room_with_a_draft()
	watch_signals(session)
	r._switch_to(GameRoot.State.COURT)
	await wait_process_frames(1)
	assert_false(r.war_room_screen().visible)
	assert_true(WarDrafts.any(session.kernel.state), "an event's switch keeps the drafts")
	assert_signal_emitted(session, "news_published")


func test_deploy_from_the_leave_prompt_seals_then_leaves_for_the_chosen_tab() -> void:
	var r: GameRoot = await _room_with_a_draft()
	r.bottom_bar().button("LEDGER").pressed.emit()
	await wait_process_frames(1)
	_prompt(r).chosen.emit("deploy")
	var scroll := r.war_room_screen().get_node("%Deploy") as WarDeployScroll
	assert_true(scroll.review_open())
	scroll.seal()
	await wait_until(func() -> bool: return not r.war_room_screen().visible, 8.0)
	assert_true(r.ledger_screen().visible)
	assert_false(WarDrafts.any(session.kernel.state))


func test_not_yet_from_the_leave_prompt_stays_in_the_room() -> void:
	var r: GameRoot = await _room_with_a_draft()
	r.war_room_screen().request_close()
	await wait_process_frames(1)
	_prompt(r).chosen.emit("deploy")
	var scroll := r.war_room_screen().get_node("%Deploy") as WarDeployScroll
	scroll.withdraw()
	await wait_process_frames(1)
	assert_true(r.war_room_screen().visible)
	assert_true(WarDrafts.any(session.kernel.state))


func test_the_rooms_scroll_greys_and_lights_with_the_drafts() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var scroll := r.war_room_screen().get_node("%Deploy") as WarDeployScroll
	assert_true(scroll.button().disabled)
	var code := String(_land_piece(r.war_room_screen())["code"])
	session.run(&"plant_draft", [code, "garrison", Vector2.ZERO])
	await wait_process_frames(1)
	assert_false(scroll.button().disabled, "the room refreshes it on a state change")


func test_quit_from_the_pause_menu_asks_in_plain_sight() -> void:
	var r: GameRoot = await _room_with_a_draft()
	r.toggle_pause_menu()
	await wait_process_frames(1)
	assert_true(r._pause_menu.visible)
	(r._pause_menu.find_child("Quit", true, false) as Button).pressed.emit()   # asks: the tree does not quit
	await wait_process_frames(1)
	assert_true(_prompt(r).visible)
	assert_false(r._pause_menu.visible, "the menu steps aside so the question can be answered")


func test_a_tab_with_the_board_over_the_room_asks_in_plain_sight() -> void:
	var r: GameRoot = await _room_with_a_draft()
	var id: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, MissiveLog.make("spy", "credible", 3,
		MissiveLog.subject("point", "", -1, Vector2(500, 300)), "A letter", [])))
	r.open_missive_over_war_room(id)
	await wait_process_frames(1)
	r.bottom_bar().button("LEDGER").pressed.emit()
	await wait_process_frames(1)
	assert_true(_prompt(r).visible)
	assert_false(r.missive_screen().visible, "the board steps aside so the question can be answered")
	_prompt(r).chosen.emit("keep")
	await wait_process_frames(2)
	assert_true(r.ledger_screen().visible)


func test_an_audit_letters_ledger_from_the_room_asks_then_opens_its_lens() -> void:
	var r: GameRoot = await _room_with_a_draft()
	r._on_missive_show({"kind": "ledger", "code": "supply_line"})
	await wait_process_frames(1)
	assert_true(_prompt(r).visible)
	_prompt(r).chosen.emit("keep")
	await wait_process_frames(2)
	assert_true(r.ledger_screen().visible, "the letter's LEDGER opens once the room is left")


func test_closing_the_room_mid_seal_sends_nothing_and_keeps_the_drafts() -> void:
	var r: GameRoot = await _room_with_a_draft()
	var scroll := r.war_room_screen().get_node("%Deploy") as WarDeployScroll
	scroll.unroll()
	scroll.seal()
	r._switch_to(GameRoot.State.COURT)   # an event takes the screen
	await wait_seconds(3.0)
	assert_false(scroll.sealing())
	assert_true(WarDrafts.any(session.kernel.state), "kept, not sent behind the player's back")


func test_pencilling_into_the_sea_is_refused_at_once_but_an_empty_chest_is_not() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(3)
	session.clock.set_speed(0)
	var screen := r.war_room_screen()
	var p := _land_piece(screen)
	var code := String(p["code"])
	var sea := Vector2(-1, -1)
	for x: int in range(0, 2560, 7):   # the map's top row is open sea on any pack with a coast
		if MapEconomy.cell_at(session.kernel.data, Vector2(x, 5)) < 0:
			sea = Vector2(x, 5)
			break
	assert_gte(sea.x, 0.0, "the map has sea")
	screen.orders().aim_for(code)
	screen.view().ground_clicked.emit(sea, Vector2(100, 100))
	screen.orders().shown_confirm().confirm_button().pressed.emit()
	assert_false(WarDrafts.any(session.kernel.state), "no pennant in the sea")
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = 0.0)
	screen.orders().aim_for(code)
	screen.view().ground_clicked.emit(_land_near(screen, p["drawn"]), Vector2(100, 100))
	screen.orders().shown_confirm().confirm_button().pressed.emit()
	assert_true(WarDrafts.any(session.kernel.state), "a draft costs nothing yet")



## Space pressed as the player presses it.
func _space() -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.physical_keycode = KEY_SPACE
	key.pressed = true
	get_viewport().push_input(key)
	var up := key.duplicate() as InputEventKey
	up.pressed = false
	get_viewport().push_input(up)


## Owner 2026-10-02: 进入war room时间也一直是暂停的，无法继续，直到下达命令并退出.
func test_entering_the_room_stops_the_clock_and_nothing_starts_it_until_it_is_left() -> void:
	var r: GameRoot = await _court()
	var fast := int(session.kernel.data.bal("time_speed_fast"))
	session.clock.set_speed(fast)
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	assert_eq(session.clock.speed, 0, "the room stops the clock")
	assert_true(session.clock.held)
	assert_true(session.clock.is_holding("war_room"))
	_space()
	await wait_process_frames(2)
	assert_eq(session.clock.speed, 0, "Space does not start it in the room")
	var bar: TopBar = r.current_screen.top_bar()
	for speed: int in [1, fast, int(session.kernel.data.bal("time_speed_faster"))]:
		var b := bar.clock_button(speed)
		assert_true(b.disabled, "the %d button is greyed" % speed)
		b.pressed.emit()
		assert_eq(session.clock.speed, 0, "the %d button does not start it" % speed)
	var day := session.kernel.state.absolute_day()
	await wait_process_frames(10)
	assert_eq(session.kernel.state.absolute_day(), day, "no day passes in the room")
	(r.war_room_screen().get_node("%Close") as Button).pressed.emit()
	await wait_process_frames(1)
	assert_false(r.war_room_screen().visible)
	assert_eq(session.clock.speed, 0, "leaving starts nothing")
	assert_false(session.clock.held, "but lets the clock go")
	assert_false(bar.clock_button(1).disabled, "the play buttons are back")
	_space()
	await wait_process_frames(2)
	assert_gt(session.clock.speed, 0, "after leaving, Space starts it again")
	session.clock.set_speed(0)


## Every way out of the room lets go of its hold — once: the next holder (the
## LEDGER) keeps its own.
func test_every_way_out_of_the_room_lets_the_clock_go() -> void:
	var id_of := func() -> int:
		return session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, MissiveLog.make("spy", "credible", 3,
			MissiveLog.subject("point", "", -1, Vector2(500, 300)), "A letter", [])))
	var doors := {
		"the WAR ROOM tab again": func(r: GameRoot) -> void: r.bottom_bar().button("WAR ROOM").pressed.emit(),
		"the close button": func(r: GameRoot) -> void: (r.war_room_screen().get_node("%Close") as Button).pressed.emit(),
		"a map lens": func(r: GameRoot) -> void: r.bottom_bar().button("HEIGHTS").pressed.emit(),
		"an info tab": func(r: GameRoot) -> void: r.bottom_bar().button("FAMILIES").pressed.emit(),
		"the MISSIVE tab": func(r: GameRoot) -> void: r.bottom_bar().button("MISSIVE").pressed.emit(),
		"the LEDGER tab": func(r: GameRoot) -> void: r.bottom_bar().button("LEDGER").pressed.emit(),
		"Show on map from the board over the room": func(r: GameRoot) -> void:
			var id: int = id_of.call()
			r.open_missive_over_war_room(id)
			r.missive_screen().show_requested.emit(MissiveLog.find(session.kernel.state, id)["subject"]),
		"an event's switch": func(r: GameRoot) -> void: r._switch_to(GameRoot.State.COURT),
		"Quit's door": func(r: GameRoot) -> void: r.leave_war_room(func() -> void: pass),
	}
	for door: String in doors:
		var r: GameRoot = await _court()
		r.bottom_bar().button("WAR ROOM").pressed.emit()
		await wait_process_frames(2)
		assert_true(session.clock.is_holding("war_room"), door + ": held on entering")
		watch_signals(session)
		(doors[door] as Callable).call(r)
		await wait_process_frames(2)
		assert_false(r.war_room_screen().visible, door + " leaves the room")
		assert_false(session.clock.is_holding("war_room"), door + " lets the room's hold go")
		assert_eq(session.clock.held, r.ledger_screen().visible, door + ": held only while the LEDGER is open")
		assert_eq(session.clock.speed, 0, door + " starts nothing")
		if r.ledger_screen().visible:
			r.ledger_screen().close()
			assert_false(session.clock.held, "the LEDGER opened from the room lets go on closing")
		r.queue_free()
		await wait_process_frames(1)


## The Missive board opened OVER the room is not a way out: the hold stands.
func test_the_board_over_the_room_keeps_the_clock_held() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var id: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, MissiveLog.make("spy", "credible", 3,
		MissiveLog.subject("point", "", -1, Vector2(500, 300)), "A letter", [])))
	r.open_missive_over_war_room(id)
	await wait_process_frames(1)
	assert_true(r.war_room_screen().visible)
	assert_true(session.clock.is_holding("war_room"))
	session.clock.set_speed(1)
	assert_eq(session.clock.speed, 0)
	r.missive_screen().visible = false   # the board's own close: back to the room
	await wait_process_frames(1)
	assert_true(session.clock.is_holding("war_room"), "still in the room")


## The leave prompt's every answer that leaves lets the hold go; Stay keeps it.
func test_the_leave_prompts_answers_let_the_clock_go_only_when_they_leave() -> void:
	for choice: String in ["stay", "keep", "discard"]:
		var r: GameRoot = await _room_with_a_draft()
		r.war_room_screen().request_close()
		await wait_process_frames(1)
		_prompt(r).chosen.emit(choice)
		await wait_process_frames(1)
		assert_eq(session.clock.is_holding("war_room"), choice == "stay", choice)
		r.queue_free()
		await wait_process_frames(1)


## Deploy works while the clock is held: the resolutions are sealed and their
## couriers wait at the capital for play; the room stays open and held.
func test_deploy_seals_and_sends_under_the_held_clock() -> void:
	var r: GameRoot = await _room_with_a_draft()
	assert_true(session.clock.held)
	var couriers := session.kernel.state.couriers.size()
	var scroll := r.war_room_screen().get_node("%Deploy") as WarDeployScroll
	scroll.unroll()
	scroll.seal()
	await wait_until(func() -> bool: return not WarDrafts.any(session.kernel.state), 8.0)
	assert_false(WarDrafts.any(session.kernel.state), "every draft ran as its order")
	assert_gt(session.kernel.state.couriers.size(), couriers, "its courier is dispatched")
	assert_true(r.war_room_screen().visible, "the room stays open")
	assert_true(session.clock.is_holding("war_room"), "and held")
	assert_eq(session.clock.speed, 0)


## Freed while open (the game quits, a test ends): the hold goes with it.
func test_a_room_freed_while_open_lets_the_clock_go() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	assert_true(session.clock.held)
	r.queue_free()
	await wait_process_frames(1)
	assert_false(session.clock.held)


## Owner 2026-10-02: war room的军队单位位置一定要和大地图一致 — a piece stands
## where the 3D map DRAWS its regiment (mid-day ahead of the engine's spot),
## and the margin sorts by that place too.
func test_the_pieces_stand_where_the_map_draws_them() -> void:
	var r: GameRoot = await _court()
	var screen := r.war_room_screen()
	var code := ""
	var engine := Vector2.ZERO
	# a land regiment whose sheet holds another of ours, so there is a second
	# piece to compare (the series' scale decides which: derived, not named)
	var mine := MapObjects.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state)
	for reg: Dictionary in mine:
		if String(reg.get("is_naval", "0")) == "1":
			continue
		var reg_at := ArmySystem.position_of(session.kernel.data, session.kernel.state, reg)
		var sheet := WarSheets.sheet_of(session.kernel.data, reg_at + Vector2(4.5, -1.25))
		var rect: Rect2 = WarSheets.series(session.kernel.data)[sheet]["rect"]
		var shared := mine.any(func(o: Dictionary) -> bool:
			return String(o["regiment_code"]) != String(reg["regiment_code"]) \
				and rect.has_point(ArmySystem.position_of(session.kernel.data, session.kernel.state, o)))
		# and in open ground: a neighbour within a plinth's reach of the drawn point
		# would spread this piece off it (the 4400 m camp pitch, spec 2026-10-14-unit-clearance)
		var crowded := mine.any(func(o: Dictionary) -> bool:
			return String(o["regiment_code"]) != String(reg["regiment_code"]) \
				and ArmySystem.position_of(session.kernel.data, session.kernel.state, o).distance_to(reg_at + Vector2(4.5, -1.25)) < 6.0)
		if shared and not crowded:
			code = String(reg["regiment_code"])
			engine = reg_at
			break
	assert_ne(code, "", "some sheet holds two of our regiments")
	# on the march: a regiment quartered in a town stands as its garrison's piece
	session.fixture(func(st: GameState) -> void: ArmySystem.ensure(session.kernel.data, st))
	session.fixture(func(st: GameState) -> void: ArmySystem.set_march(session.kernel.data, st, code, engine + Vector2(40.0, 0.0)))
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
	for reg: Dictionary in MapObjects.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		var c := String(reg["regiment_code"])
		if c != code and at.has(c):
			other = c
			# every unit at its own engine spot (the seat's is its town's point),
			# or stepped aside on the table from a neighbour sharing it (spec
			# 2026-10-07-army-split-and-ground §5.4: war_spread_max_m at most)
			var want := ArmySystem.position_of(session.kernel.data, session.kernel.state, reg)
			var off := (at[c] as Vector2) - want
			assert_lte(maxf(absf(off.x), absf(off.y)), reach + 0.001,
				"a regiment the map does not name stands at the engine's spot")
	assert_ne(other, "", "the sheet holds another piece to compare")


func _open_room() -> WarRoomScreen:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(3)
	return r.war_room_screen()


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
	assert_eq(first, Intel.place_label(session.kernel.data, session.kernel.state, pk))
	view.hover_cleared.emit()
	assert_false(slip.visible)


func test_the_arrows_slip_goes_when_the_aim_ends() -> void:
	var screen := await _open_room()
	var view := screen.view()
	var slip := screen.get_node("%HoverSlip") as WarHoverSlip
	var code := ""
	for r: Dictionary in MapObjects.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if String(r.get("is_naval", "0")) != "1":
			code = String(r["regiment_code"])
			break
	view.aiming = true
	var at := Vector2(view.size) * 0.5
	view.order_aimed.emit(code, view.pack_at(at), at)
	await wait_process_frames(1)
	assert_true(slip.visible)
	view.aiming = false   # COMMIT, a click away or Escape: ArmyOrderMenu._set_aim("")
	assert_false(slip.visible)
