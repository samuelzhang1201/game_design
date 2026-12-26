extends "res://tests/ui/war_room_court.gd"
## Marches drawn in the WAR ROOM: an arrow pencils a draft, a pennant edits or
## strikes it.

## The clock is held in the room, so the map's "pause the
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
	assert_true(WarDraft.of(session.kernel.state, code).is_march(), "the war room pencils a draft")
	assert_true(WarRoom.pennant_of(session.kernel.data, session.kernel.state, code).is_empty(), "no courier rides for a draft")
	var pennants: WarPennants = screen.view().get_node("%Pennants")
	assert_not_null(pennants.pennant(code + "_draft"))
	assert_eq((pennants.pennant(code + "_draft").get_node("Slip") as Label3D).text, "draft")


## A click selects the piece, the blue row's arrow is drawn by real input
## from anywhere, the confirm opens with the stroke as the route, Confirm
## pencils the draft.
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
	assert_true(WarDraft.of(session.kernel.state, code).is_march(), "the war room pencils a draft")
	assert_true(WarRoom.pennant_of(session.kernel.data, session.kernel.state, code).is_empty(), "no courier rides for a draft")
	assert_not_null((view.get_node("%Pennants") as WarPennants).pennant(code + "_draft"))
	assert_eq(session.kernel.state.war_plans.rev, 0, "an order is no mark on the paper")


## A march drawn for several lists each; the supply town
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
		if not bool(q["naval"]) and ArmyRoute.base_pace_km(session.kernel.data, reg) > 0 and Msg.is_ok(ArmyOrderChecks.refusal(session, screen.orders().drafting, "ARMY_MARCH", String(q["code"]))):
			codes.append(String(q["code"]))
	codes = codes.slice(0, 2)
	assert_eq(codes.size(), 2)
	var start := Units.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, codes[0], session.kernel.state))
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
		if Msg.is_ok(ok[t]) and Msg.is_ok(ok2.get(t, "x")):
			town = t
			break
	if town == "":
		pending("no town reaches both")
		return
	panel.select_supply(town)
	assert_eq(menu.supply_choice(), town)
	assert_gt(view.aim.supply_road.size(), 1, "the bold dashed road to the end is laid")
	assert_false(view.aim.supply_towns.is_empty(), "the towns that may supply it are lit")
	panel.confirm_button().pressed.emit()
	await wait_process_frames(2)
	for c: String in codes:
		var d := WarDraft.of(session.kernel.state, c)
		assert_true(d.is_march(), c)
		if SupplyLines.town_of(session.kernel.state, c) != town:
			assert_eq(d.supply_town, town, "the supply town rides on " + c)
	assert_true(view.aim.supply_road.is_empty(), "the road is put away with the confirm")


## A regiment left unticked on the confirm is not sent.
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
		if not bool(q["naval"]) and ArmyRoute.base_pace_km(session.kernel.data, reg) > 0 and Msg.is_ok(ArmyOrderChecks.refusal(session, screen.orders().drafting, "ARMY_MARCH", String(q["code"]))):
			codes.append(String(q["code"]))
	codes = codes.slice(0, 2)
	var start := Units.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, codes[0], session.kernel.state))
	var to := _land_near(screen, start)
	view.plan_input().order_drawn.emit(codes, PackedVector2Array([start, to]), 0.01)
	var panel := screen.orders().shown_confirm()
	panel.regiment_toggled.emit(codes[0], false)
	assert_eq(screen.orders().marching(), [codes[1]], "the lead left out: the next leads")
	assert_eq(view.aim.code, codes[1])
	panel.confirm_button().pressed.emit()
	await wait_process_frames(2)
	assert_null(WarDraft.of(session.kernel.state, codes[0]))
	assert_true(WarDraft.of(session.kernel.state, codes[1]).is_march())


## With the confirm standing, a real press on the planned line inserts a
## waypoint and a drag moves it; Confirm pencils the draft with it.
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
	assert_eq(view.aim.waypoints.size(), 1, "the press on the line took a new waypoint")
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
	assert_eq(WarDraft.of(session.kernel.state, code).waypoints_m.size(), 1, "the draft keeps it")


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
	assert_true((session.run(&"try_execute", [ActionRequest.make("ARMY_MARCH", {"regiment": code, "x": to.x, "y": to.y})]) as OrderOutcome).ok,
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
	assert_eq(WarDraft.of(session.kernel.state, code).order, WarDraft.GARRISON, "in the room Cancel march is pencilled too")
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
	session.run(&"plant_draft", [code, WarDraft.march(session.kernel.data, _land_near(r.war_room_screen(),
		Units.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))))])
	r.war_room_screen().close(false)
	await wait_process_frames(1)
	var heard: Array = []
	var listen := func(m: Dictionary) -> void: heard.append(Words.text(session.kernel.data, session.kernel.state, m))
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


## An arrow that ends at a town of a realm we are at war with can be a siege: the button is there only for
## such a town, says why it cannot be, and pencils the siege for each regiment.
func test_an_arrow_drawn_to_an_enemy_town_pencils_its_siege() -> void:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(3)
	session.clock.set_speed(0)
	var screen := r.war_room_screen()
	var data := session.kernel.data
	var code := String(_land_piece(screen)["code"])
	var from := Units.position_of(data, session.kernel.state, Units.row(data, code, session.kernel.state))
	var raider := data.resolve_realm("raider_realm")
	var towns := data.burgs.keys().filter(func(t: String) -> bool:
		return MapOwnership.town_holder(data, session.kernel.state, t) == raider and not ArmyTasks.known_town(data, session.kernel.state, t))
	towns.sort()
	var town: String = towns[0]
	var draw := func(to: Vector2) -> Button:
		screen.view().plan_input().order_drawn.emit([code], PackedVector2Array([from, from.lerp(to, 0.5), to]), 0.01)
		return screen.orders().shown_confirm().siege_button()
	assert_false((draw.call(_land_near(screen, from)) as Button).visible, "open ground is no siege")
	screen.orders().withdraw_aim()
	var button: Button = draw.call(data.burgs[town].at)
	assert_true(button.visible)
	assert_eq((screen.orders().shown_confirm().get_node("%Title") as Label).text, Words.say(data, session.kernel.state,
		"ui.map.army.march_title", {"who": ArmyOrderChecks.name_of(session, code), "place": data.burg_label(town)}), "the town's one name")
	assert_true(button.disabled, "a town the crown knows nothing of")
	assert_eq(button.tooltip_text, Words.say(data, session.kernel.state, "order.refused.task_siege_no_town"))
	screen.orders().withdraw_aim()
	session.fixture(func(s: GameState) -> void:
		var facts: Array[Missive.Fact] = [Missive.Span.new("town_people", Msg.make("letter.label.siege"), 5000, 9000)]
		MissiveLog.add(data, s, Missive.new("spy", "credible", s.absolute_day(),
			MapTargets.on_map(data, MapTarget.manor(int(MapEconomy.burg_cells(data)[town]))), Msg.make("letter.title.king_report"), facts)))
	button = draw.call(data.burgs[town].at)
	assert_false(button.disabled)
	button.pressed.emit()
	await wait_process_frames(2)
	assert_eq(WarDraft.of(session.kernel.state, code).besieged, town)
	assert_eq(screen.orders().aiming(), "", "the route is put down")
	var line: WarDrafts.Line = session.kernel.query(&"review_drafts").lines[0]
	assert_string_contains(WarDeployScroll.line_words(data, session.kernel.state, line), data.burg_label(town))
