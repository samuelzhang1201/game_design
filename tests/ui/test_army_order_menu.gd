extends SessionTest
const SuiteData := preload("res://tests/suite_data.gd")
## The regiment's right-click orders: the menu's rows are
## data, MARCH is AIMED — the menu only arms the map and the next click on
## the ground is the destination — and every order goes through
## the kernel's try_execute, so it is validated and charged like any other.

## A stand-in for the map (tests/ui/fake_order_map.gd): a Map3DOrderView with
## no 3D world, so a test needs no 3D view at all.
class FakeMap extends "res://tests/ui/fake_order_map.gd":
	pass



## The click's screen point rides with the ground click.
class ClickMap extends "res://tests/ui/fake_order_map.gd":
	pass



var _menu: ArmyOrderMenu
var _map: FakeMap


func before_each() -> void:
	session.run(&"start_campaign", [42])
	session.fixture(func(s: GameState) -> void: SuiteData.summoned(session.kernel.data, s))
	session.clock.set_speed(0)
	_menu = ArmyOrderMenu.new()
	add_child_autofree(_menu)
	_map = FakeMap.new()
	add_child_autofree(_map)
	_menu.follow(_map)


var _max_days_kept := -1.0


func _set_max_days(days: float) -> void:
	if _max_days_kept < 0.0:
		_max_days_kept = session.kernel.data.bal("supply_point_max_days")
	session.kernel.data.balance["supply_point_max_days"] = days


func after_each() -> void:
	if _max_days_kept >= 0.0:
		session.kernel.data.balance["supply_point_max_days"] = _max_days_kept
		_max_days_kept = -1.0


func _marcher() -> String:
	for r: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if ArmyRoute.base_pace_km(session.kernel.data, r) > 0 and String(r.get("is_naval", "0")) != "1":
			return String(r["regiment_code"])
	return ""


func _land_near(from: Vector2) -> Vector2:
	for i in range(2, 60):
		var probe := from + Vector2(float(i), 0.0)
		if MapEconomy.cell_at(session.kernel.data, probe) >= 0:
			return probe
	return Vector2.ZERO


func test_a_regiment_on_the_shore_may_be_given_a_march() -> void:
	var code := "kelvarn_1st_heavy_walbover_heavy"
	var data := session.kernel.data
	var here := ArmyRoute.position_of(data, session.kernel.state, Units.row(data, code, session.kernel.state))
	var wet := Vector2(-1, -1)
	for i in range(1, 40):
		if wet.x < 0.0 and not MapEconomy.is_dry(data, here + Vector2(0, i)):
			wet = here + Vector2(0, i)
	assert_gt(wet.x, 0.0, "premise: the sea lies south of Walbover")
	var shore := ArmyRoute.pack_to_metres(data, ArmyRoute.march_end(data, {}, wet))
	session.fixture(func(s: GameState) -> void: ArmyGround.put(s.regiments[code], shore))
	session.clock.set_speed(0)
	assert_eq(ArmyOrderChecks.refusal(session, false, "ARMY_MARCH", code), Msg.ok(), "it may march from the shore")


## Days run until every courier has delivered (or the fuse has taken him).
func _deliver_all() -> void:
	session.clock.set_speed(0)
	for i in int(session.kernel.data.bal("courier_max_days")) + 1:
		if session.kernel.state.couriers.is_empty():
			return
		session.run(&"advance_day")


## The ids of the rows after the march rows (separators left out).
func _supply_ids(menu: ArmyOrderMenu) -> Array:
	var out: Array = []
	for i in range(session.kernel.data.army_orders.size(), menu.item_count):
		if not menu.is_item_separator(i):
			out.append(menu.get_item_id(i))
	return out


## What a land regiment of the realm with no supply point is offered: Add
## alone — the load is asked on the march's confirm.
func _land_supply_ids() -> Array:
	return [ArmyOrderMenu.SUPPLY_ADD]


## The regiment's
## menu has no Garrison row — a march garrisons on arrival.
func test_the_menu_offers_exactly_the_rows_in_the_table() -> void:
	_map.army_menu_requested.emit(_marcher(), Vector2(10.0, 10.0))
	for i in session.kernel.data.army_orders.size():
		assert_eq(_menu.get_item_text(i), String(session.kernel.data.army_orders[i]["label"]))
	assert_eq(_supply_ids(_menu), _land_supply_ids(), "the supply rows follow the march rows, and only they")
	for row: Dictionary in session.kernel.data.army_orders:
		assert_ne(String(row["action_code"]), "ARMY_GARRISON", "no Garrison row")


## A land unit of the realm camped by a town but not seated in it, "" for none.
func _camper() -> String:
	for r: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		var c := String(r["regiment_code"])
		if ArmyGround.camped_by(session.kernel.data, session.kernel.state, c) != "" and ArmyGround.seated_in(session.kernel.data, session.kernel.state, c) == "":
			return c
	return ""


func _ids(menu: ArmyOrderMenu) -> Array:
	var out: Array = []
	for i in menu.item_count:
		out.append(menu.get_item_id(i))
	return out


## The map offers movement and logistics; automatic behaviour has no button.
func test_camped_and_seated_units_offer_only_march_and_supply() -> void:
	var camper := _camper()
	assert_ne(camper, "")
	var town := ArmyGround.camped_by(session.kernel.data, session.kernel.state, camper)
	var seated := ArmyGround.seat_of(session.kernel.data, session.kernel.state, town)
	var before := session.kernel.state.to_dict()
	for code: String in [camper, seated]:
		_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
		assert_eq(_ids(_menu).filter(func(id: int) -> bool: return id >= 0),
			[0, ArmyOrderMenu.SUPPLY_ADD], "only March and supply, plus a separator")
	assert_eq(session.kernel.state.to_dict(), before, "opening the menu gives no order")


func test_removed_behaviour_menu_ids_cannot_send_orders() -> void:
	_map.army_menu_requested.emit(_camper(), Vector2(10.0, 10.0))
	var before := session.kernel.state.to_dict()
	for id: int in [1, 2, 3, 500]:
		_menu.id_pressed.emit(id)
	assert_eq(session.kernel.state.to_dict(), before, "old stance and seat buttons have no effect")


func test_choosing_march_only_AIMS_it_and_gives_the_map_the_word() -> void:
	var code := _marcher()
	_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	_menu.id_pressed.emit(0)   # ARMY_MARCH is the first row
	assert_eq(_menu.aiming(), code, "the order waits for a destination")
	assert_true(_map.aim.aiming, "and the map knows not to pick with the next click")
	assert_eq(ArmyRoute.order_of(session.kernel.data, session.kernel.state, code), ArmySystem.ORDER_STANDBY,
		"nothing is ordered until it is aimed")


func test_a_row_chosen_the_way_PopupMenu_chooses_it_still_takes() -> void:
	# PopupMenu.activate_item HIDES the menu and only then emits id_pressed.
	# A menu that forgot its regiment on popup_hide would silently drop every
	# order a player clicks while the tests above — emitting id_pressed on a
	# menu still open — stayed green. Choose both rows in the real order.
	var code := _marcher()
	_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	_menu.hide()
	_menu.id_pressed.emit(0)   # ARMY_MARCH
	assert_eq(_menu.aiming(), code, "MARCH chosen from a closing menu still aims")
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	session.fixture(func(st: GameState) -> void: ArmyRoute.set_march(session.kernel.data, st, code, here + Vector2(30.0, 0.0)))
	_map.route_clicked.emit(code, Vector2(10.0, 10.0))
	_menu.hide()
	_menu.id_pressed.emit(ArmyOrderMenu.HALT)
	assert_eq(session.kernel.state.couriers.size(), 1, "a courier rides with the halt")
	_deliver_all()
	assert_eq(ArmyRoute.order_of(session.kernel.data, session.kernel.state, code), ArmySystem.ORDER_GARRISON,
		"Cancel march chosen from a closing menu still halts it, once the courier delivers")


func test_an_order_on_a_stopped_clock_does_not_start_it() -> void:
	# The pieces do not move until the player starts the clock.
	var code := _marcher()
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	var there := _land_near(here)
	if there == Vector2.ZERO:
		return
	session.clock.set_speed(0)
	_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	_menu.id_pressed.emit(0)
	_map.ground_clicked.emit(there, Vector2(-1, -1))
	watch_signals(session)
	_menu.shown_confirm().select_supply("")   # no supply point: the march's courier alone
	_commit()
	assert_eq(session.kernel.state.couriers.size(), 1, "the order is given: a courier waits to ride")
	assert_eq(ArmyRoute.order_of(session.kernel.data, session.kernel.state, code), ArmySystem.ORDER_STANDBY, "the column waits for him")
	assert_eq(session.clock.speed, 0, "but time stays stopped")
	assert_signal_emitted_with_parameters(session, "news_published",
		[Msg.make("ui.map.army.courier_will_ride", {"regiment": code})])


## Confirm pressed on the march's confirm panel, as a click on it presses it.
func _commit(menu: ArmyOrderMenu = null) -> void:
	var m := menu if menu != null else _menu
	assert_not_null(m.shown_confirm(), "the confirm panel stands")
	if m.shown_confirm() != null:
		m.shown_confirm().confirm_button().pressed.emit()


func test_the_next_click_on_the_ground_sends_it_on_commit() -> void:
	var code := _marcher()
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	var there := _land_near(here)
	if there == Vector2.ZERO:
		return
	_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	_menu.id_pressed.emit(0)
	_map.ground_clicked.emit(there, Vector2(-1, -1))
	_menu.shown_confirm().select_supply("")   # no supply point: the march's courier alone
	_commit()
	assert_eq(_menu.aiming(), "", "the aim is spent")
	assert_false(_map.aim.aiming)
	assert_eq(session.kernel.state.couriers.size(), 1)
	_deliver_all()
	assert_eq(session.kernel.state.couriers, [], "delivered")
	var dest := ArmyRoute.destination_of(session.kernel.data, session.kernel.state, code)
	assert_almost_eq(dest.x, there.x, 0.002)
	assert_almost_eq(dest.y, there.y, 0.002)


func test_a_click_on_the_ground_with_nothing_aimed_orders_nothing() -> void:
	var code := _marcher()
	_map.ground_clicked.emit(Vector2(500.0, 300.0), Vector2(-1, -1))
	assert_eq(ArmyRoute.order_of(session.kernel.data, session.kernel.state, code), ArmySystem.ORDER_STANDBY)


func test_an_order_the_engine_would_refuse_is_greyed_out_with_its_reason() -> void:
	# An empty chest cannot pay the column's provisions, and ActionSystem
	# refuses on that before anything else — so the row must be offered dead,
	# with the refusal as its tooltip, rather than live and then failing.
	var code := _marcher()
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = 0.0)
	_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	for i in session.kernel.data.army_orders.size():
		assert_true(_menu.is_item_disabled(i), _menu.get_item_text(i) + " cannot be paid for")
		assert_string_contains(_menu.get_item_tooltip(i), "afford")


func test_a_row_that_can_be_paid_for_is_live_and_says_what_it_does() -> void:
	_map.army_menu_requested.emit(_marcher(), Vector2(10.0, 10.0))
	for i in session.kernel.data.army_orders.size():
		assert_false(_menu.is_item_disabled(i), _menu.get_item_text(i))
		assert_eq(_menu.get_item_tooltip(i), String(session.kernel.data.army_orders[i]["hint"]))


func test_the_order_is_charged_like_every_other() -> void:
	var code := _marcher()
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	var there := _land_near(here)
	if there == Vector2.ZERO:
		return
	var before: float = session.kernel.state.metrics["treasury"]
	_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	_menu.id_pressed.emit(0)
	_map.ground_clicked.emit(there, Vector2(-1, -1))
	_commit()
	assert_lt(session.kernel.state.metrics["treasury"], before,
		"every order carries a cost (architecture invariant 8)")



## Once the route is clicked, a commit/cancel choice appears.
func test_the_destination_click_only_ASKS() -> void:
	var code := _marcher()
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	var there := _land_near(here)
	if there == Vector2.ZERO:
		return
	_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	_menu.id_pressed.emit(0)
	_map.ground_clicked.emit(there, Vector2(-1, -1))
	assert_eq(ArmyRoute.order_of(session.kernel.data, session.kernel.state, code), ArmySystem.ORDER_STANDBY,
		"nothing is sent before COMMIT")
	assert_eq(_menu.pending(), there)
	assert_eq(_map.aim.dest, there, "the route is drawn to where it was clicked")
	var panel := _menu.shown_confirm()
	assert_not_null(panel, "the confirm panel asks")
	assert_eq(panel.confirm_button().text, Words.say(session.kernel.data, session.kernel.state, "order.route.commit.label"))
	assert_eq(panel.add_button().text, Words.say(session.kernel.data, session.kernel.state, "order.route.add_waypoint.label"))
	assert_eq(panel.cancel_button().text, Words.say(session.kernel.data, session.kernel.state, "order.route.cancel.label"))
	assert_eq(panel.shown_rows().size(), session.kernel.data.army_carry_loads.size(), "a row for every load")


func test_cancel_gives_the_march_up() -> void:
	var code := _marcher()
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	var there := _land_near(here)
	if there == Vector2.ZERO:
		return
	_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	_menu.id_pressed.emit(0)
	_map.ground_clicked.emit(there, Vector2(-1, -1))
	_menu.shown_confirm().cancel_button().pressed.emit()
	assert_null(_menu.shown_confirm(), "the panel goes")
	assert_eq(_menu.aiming(), "")
	assert_eq(_map.aim.dest, Vector2(-1, -1))
	assert_eq(ArmyRoute.order_of(session.kernel.data, session.kernel.state, code), ArmySystem.ORDER_STANDBY)


## the confirm stands while the map is clicked (the route is bent there);
## Escape gives it up.
func test_a_click_away_from_the_confirm_leaves_it_and_escape_gives_it_up() -> void:
	var code := _marcher()
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	var there := _land_near(here)
	if there == Vector2.ZERO:
		return
	_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	_menu.id_pressed.emit(0)
	_map.ground_clicked.emit(there, Vector2(-1, -1))
	_map.ground_clicked.emit(there + Vector2(3, 3), Vector2(-1, -1))
	await wait_process_frames(2)
	assert_eq(_menu.aiming(), code, "a click away keeps the route")
	assert_eq(_menu.pending(), there, "and its end")
	assert_not_null(_menu.shown_confirm())
	_menu._unhandled_input(_escape())
	assert_eq(_menu.aiming(), "")
	assert_null(_menu.shown_confirm())
	assert_eq(ArmyRoute.order_of(session.kernel.data, session.kernel.state, code), ArmySystem.ORDER_STANDBY)


## A route is chosen only on a paused clock, never while time runs.
func test_march_is_greyed_out_while_time_runs() -> void:
	var march := session.kernel.data.army_orders.find_custom(func(row: Dictionary) -> bool:
		return String(row["action_code"]) == "ARMY_MARCH")
	assert_gt(march, -1, "the menu has a MARCH row")
	session.clock.set_speed(1)
	_map.army_menu_requested.emit(_marcher(), Vector2(10.0, 10.0))
	assert_true(_menu.is_item_disabled(march), "MARCH")
	assert_eq(_menu.get_item_tooltip(march), Words.say(session.kernel.data, session.kernel.state, "order.route.paused_only.hint"))
	# a halt is the route menu's Cancel march, greyed too (test_the_route_menu_is_paused_only)
	session.clock.set_speed(0)


func test_starting_the_clock_withdraws_an_aim() -> void:
	var code := _marcher()
	_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	_menu.id_pressed.emit(0)
	assert_eq(_menu.aiming(), code)
	session.clock.set_speed(1)
	await wait_process_frames(2)
	assert_eq(_menu.aiming(), "")
	assert_false(_map.aim.aiming)
	session.clock.set_speed(0)


## After a route is committed, a click on its end edits or cancels it.
func test_the_end_ring_edits_or_halts_the_march() -> void:
	var code := _marcher()
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	session.fixture(func(st: GameState) -> void: ArmyRoute.set_march(session.kernel.data, st, code, here + Vector2(30.0, 0.0)))
	_map.route_clicked.emit(code, Vector2(10.0, 10.0))
	assert_eq(_menu.item_count, 2)
	assert_eq(_menu.get_item_text(0), Words.say(session.kernel.data, session.kernel.state, "order.route.edit.label"))
	_menu.hide()
	_menu.id_pressed.emit(ArmyOrderMenu.EDIT)
	assert_eq(_menu.aiming(), code, "Edit takes the march up")
	assert_almost_eq(_menu.pending().distance_to(here + Vector2(30.0, 0.0)), 0.0, 0.002,
		"its end loaded for the confirm (spec 2026-10-07-march-waypoints ruling 10)")
	assert_not_null(_menu.shown_confirm())
	_menu.shown_confirm().cancel_button().pressed.emit()
	_map.route_clicked.emit(code, Vector2(10.0, 10.0))
	assert_eq(_menu.get_item_text(_menu.get_item_index(ArmyOrderMenu.HALT)),
		Words.say(session.kernel.data, session.kernel.state, "order.route.halt.label"), "and Cancel march halts it (see above)")


## The row confirms the order; it does not say "send courier".
func test_the_commit_row_confirms_the_order_and_names_the_fee() -> void:
	assert_false(String(TranslationServer.translate("order.route.commit.label")).to_lower().contains("courier"))
	assert_string_contains(String(TranslationServer.translate("order.route.commit.hint")), "{fee}")


func test_the_route_menu_is_paused_only() -> void:
	var code := _marcher()
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	session.fixture(func(st: GameState) -> void: ArmyRoute.set_march(session.kernel.data, st, code, here + Vector2(30.0, 0.0)))
	session.clock.set_speed(1)
	_map.route_clicked.emit(code, Vector2(10.0, 10.0))
	assert_true(_menu.is_item_disabled(0))
	assert_true(_menu.is_item_disabled(1))
	session.clock.set_speed(0)


func _fleet() -> String:
	for r: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if not CourierSystem.carries_orders(r):
			return String(r["regiment_code"])
	return ""


## A fleet takes no courier yet, so its COMMIT and its
## Cancel march promise none and name no fee; a land regiment's still do.
func test_a_fleets_route_menus_promise_no_courier() -> void:
	var fleet := _fleet()
	assert_ne(fleet, "", "the realm has a fleet")
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, fleet, session.kernel.state))
	_map.army_menu_requested.emit(fleet, Vector2(10.0, 10.0))
	_menu.hide()
	_menu.id_pressed.emit(0)
	_map.ground_clicked.emit(here + Vector2(20.0, 0.0), Vector2(-1, -1))
	var commit := _menu.shown_confirm().confirm_button()
	assert_eq(commit.text, Words.say(session.kernel.data, session.kernel.state, "order.route.commit_fleet.label"))
	assert_false(commit.tooltip_text.to_lower().contains("courier"), "no courier for a fleet")
	assert_false(commit.tooltip_text.contains("Fee"), "and no fee")
	assert_eq(_menu.shown_confirm().shown_rows(), [], "a fleet carries no train: no loads")
	_menu.shown_confirm().cancel_button().pressed.emit()
	session.fixture(func(st: GameState) -> void: ArmyRoute.set_march(session.kernel.data, st, fleet, here + Vector2(30.0, 0.0)))
	_map.route_clicked.emit(fleet, Vector2(10.0, 10.0))
	var halt := _menu.get_item_index(ArmyOrderMenu.HALT)
	assert_eq(_menu.get_item_tooltip(halt), Words.say(session.kernel.data, session.kernel.state, "order.route.halt_fleet.hint"))
	# a land regiment's rows still send a courier
	var code := _marcher()
	var there := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	session.fixture(func(st: GameState) -> void: ArmyRoute.set_march(session.kernel.data, st, code, there + Vector2(30.0, 0.0)))
	_map.route_clicked.emit(code, Vector2(10.0, 10.0))
	assert_string_contains(_menu.get_item_tooltip(_menu.get_item_index(ArmyOrderMenu.HALT)), "courier")


## The confirm opens at the CLICK, not wherever the OS cursor is
## (which would put a pushed click's in the window's corner).
func test_the_confirm_opens_where_the_ground_was_clicked() -> void:
	var map := ClickMap.new()
	add_child_autofree(map)
	var menu := ArmyOrderMenu.new()
	add_child_autofree(menu)
	menu.follow(map)
	var code := _marcher()
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	var there := _land_near(here)
	if there == Vector2.ZERO:
		return
	map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	menu.hide()
	menu.id_pressed.emit(0)
	map.ground_clicked.emit(there, Vector2(120.0, 70.0))
	assert_not_null(menu.shown_confirm(), "the confirm asked")
	assert_eq(menu.shown_confirm().global_position, Vector2(134.0, 84.0), "beside the click, not the OS cursor")


func test_aim_for_arms_a_march_on_a_paused_clock() -> void:
	var code := _marcher()
	assert_eq(_menu.aim_for(code), Msg.ok())
	assert_eq(_menu.aiming(), code)
	assert_true(_map.aim.aiming)


func test_aim_for_refuses_while_time_runs_and_arms_nothing() -> void:
	session.clock.set_speed(1)
	var why := _menu.aim_for(_marcher())
	session.clock.set_speed(0)
	assert_eq(why, Msg.make("order.route.paused_only.hint"))
	assert_eq(_menu.aiming(), "")


func test_aim_for_then_ground_then_commit_runs_the_march() -> void:
	var code := _marcher()
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	var to := _land_near(here + Vector2(8.0, 0.0))
	assert_eq(_menu.aim_for(code), Msg.ok())
	_map.ground_clicked.emit(to, Vector2(-1, -1))
	assert_eq(_menu.pending(), to)
	_commit()
	assert_eq(_menu.aiming(), "")
	assert_false(CourierSystem.pending_for(session.kernel.state, code).is_empty(), "a courier rides with the order")


## A map that is hidden never takes Escape (the closed WAR ROOM's view).
class SelMap extends "res://tests/ui/fake_order_map.gd":
	func _init() -> void:
		picked = "x"


func _escape() -> InputEventKey:
	var e := InputEventKey.new()
	e.pressed = true
	e.keycode = KEY_ESCAPE
	return e


func test_escape_lets_a_shown_maps_selection_go_but_a_hidden_map_keeps_it() -> void:
	var m := SelMap.new()
	add_child_autofree(m)
	var menu := ArmyOrderMenu.new()
	add_child_autofree(menu)
	menu.follow(m)
	m.visible = false
	menu._unhandled_input(_escape())
	assert_eq(m.picked, "x", "a hidden map is left alone")
	m.visible = true
	menu._unhandled_input(_escape())
	assert_eq(m.picked, "", "a shown map lets go")


## Every unit holds its own ground:
## a unit standing with others round its town opens its OWN orders, never a
## list of the town's units to choose from.
func test_a_unit_round_a_town_opens_its_own_orders_not_a_list() -> void:
	assert_false((ArmyOrderMenu as Script).get_script_constant_map().has("GARRISON_ROW"),
		"no garrison list rows")
	var camper := _camper()
	var town := ArmyGround.camped_by(session.kernel.data, session.kernel.state, camper)
	var seated := ArmyGround.seat_of(session.kernel.data, session.kernel.state, town)
	assert_ne(seated, "", "the town's seat is held")
	var labels: Array = []
	for r: Dictionary in MapRegiments.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if ArmyGround.camped_by(session.kernel.data, session.kernel.state, String(r["regiment_code"])) == town:
			labels.append(String(r["label"]))
	assert_gt(labels.size(), 1, "more than one unit stands round the town")
	var map := ClickMap.new()
	add_child_autofree(map)
	var menu := ArmyOrderMenu.new()
	add_child_autofree(menu)
	menu.follow(map)
	map.army_menu_requested.emit(seated, Vector2(40, 40))
	assert_true(menu.visible, "its orders are open")
	for i in session.kernel.data.army_orders.size():
		assert_eq(menu.get_item_text(i), String(session.kernel.data.army_orders[i]["label"]), "the order rows first")
	for i in menu.item_count:
		for label: String in labels:
			assert_false(menu.get_item_text(i).begins_with(label), "no row names a unit: %s" % label)
	assert_eq(_supply_ids(menu), _land_supply_ids(), "the unit's own order rows, then its supply rows")


## Add waypoint keeps the point and aims on; the
## next click is the end; Confirm sends the route, the courier carrying it.
func test_add_waypoint_aims_on_and_confirm_sends_the_route() -> void:
	var code := _marcher()
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	var wp := _land_near(here)
	var to := _land_near(here + Vector2(6.0, 0.0))
	if wp == Vector2.ZERO or to == Vector2.ZERO:
		return
	_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	_menu.hide()
	_menu.id_pressed.emit(0)
	_map.ground_clicked.emit(wp, Vector2(-1, -1))
	_menu.shown_confirm().add_button().pressed.emit()
	assert_null(_menu.shown_confirm(), "the panel steps aside for the next click")
	assert_eq(_menu.waypoints(), [wp])
	assert_eq(_map.aim.waypoints, PackedVector2Array([wp]), "the map draws through it")
	assert_eq(_map.aim.dest, Vector2(-1, -1), "and aims on from it")
	_map.ground_clicked.emit(to, Vector2(-1, -1))
	assert_eq(_menu.pending(), to)
	_commit()
	var order: Dictionary = CourierSystem.march_order(CourierSystem.pending_for(session.kernel.state, code))
	assert_eq((order["waypoints_m"] as Array).size(), 1, "the courier carries the route")
	assert_eq(_map.aim.waypoints, PackedVector2Array(), "the plan is spent")


## The load is chosen on the confirm; a new one
## runs before the march — on the same courier.
func test_a_load_chosen_on_the_confirm_rides_before_the_march() -> void:
	var code := _marcher()
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	var to := _land_near(here)
	if to == Vector2.ZERO:
		return
	var own := ArmyStores.carry_of(session.kernel.data, session.kernel.state.regiments[code])
	var other := 30 if own != 30 else 10
	_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	_menu.hide()
	_menu.id_pressed.emit(0)
	_map.ground_clicked.emit(to, Vector2(-1, -1))
	var panel := _menu.shown_confirm()
	var pressed: Array = panel.shown_rows().filter(func(r: Dictionary) -> bool: return bool(r["pressed"]))
	assert_eq(pressed.size(), 1, "one load pressed")
	assert_eq(int(pressed[0]["days"]), own, "the load it carries now")
	panel.pick(other)
	assert_eq(panel.chosen_carry(), other)
	panel.select_supply("")   # no supply point: the load and the march alone
	_commit()
	assert_eq(session.kernel.state.couriers.size(), 1, "one courier carries both")
	var kinds: Array = CourierSystem.orders_of(session.kernel.state.couriers[0]).map(
		func(o: Dictionary) -> String: return String(o["action_code"]))
	assert_eq(kinds, ["SUPPLY_CARRY_SET", "ARMY_MARCH"])


## A bend the regiment could not walk (a waypoint in the sea) is put back.
func test_a_bend_into_the_sea_is_put_back() -> void:
	var code := _marcher()
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	var to := _land_near(here)
	if to == Vector2.ZERO:
		return
	_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	_menu.hide()
	_menu.id_pressed.emit(0)
	_map.ground_clicked.emit(to, Vector2(-1, -1))
	var land := (here + to) * 0.5
	if MapEconomy.cell_at(session.kernel.data, land) >= 0:
		_map.aim.waypoints = PackedVector2Array([land])
		_map.route_bent.emit(_map.aim.waypoints)
		assert_eq(_menu.waypoints(), [land], "a bend on land is kept")
	_map.aim.waypoints = PackedVector2Array([Vector2(-50, -50)])
	_map.route_bent.emit(_map.aim.waypoints)
	assert_eq(_map.aim.waypoints, PackedVector2Array(_menu.waypoints()), "off the map: put back")


## the confirm asks where to supply the march from; the towns are lit on the
## map, a click on a lit one chooses it, and Confirm sends the supply point,
## then the march — ONE courier to the regiment carrying both.
func test_a_supply_town_chosen_on_the_confirm_rides_before_the_march() -> void:
	var code := _marcher()
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	var to := _land_near(here)
	if to == Vector2.ZERO:
		return
	_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	_menu.hide()
	_menu.id_pressed.emit(0)
	_map.ground_clicked.emit(to, Vector2(-1, -1))
	assert_not_null(_menu.shown_confirm())
	var ok := SupplyLines.march_eligibility(session.kernel.data, session.kernel.state, code, to)
	var order := SupplyLines.rear_order(session.kernel.data, session.kernel.state, code, ok)
	assert_eq(_menu.supply_choice(), String(order[0]) if Msg.is_ok(ok[order[0]]) else "",
		"no line yet: the nearest town on our side pressed (ruling 20)")
	_menu.shown_confirm().select_supply("")
	var town := ""
	for t: String in order:
		if Msg.is_ok(ok[t]):
			town = t
			break
	assert_ne(town, "")
	var b: Dictionary = session.kernel.data.burgs[town]
	_map.ground_clicked.emit(Vector2(float(b["x"]), float(b["y"])), Vector2(-1, -1))   # a click on the lit town
	assert_eq(_menu.supply_choice(), town, "the click chose it")
	assert_eq(_menu.pending(), to, "and the march's end stayed")
	_commit()
	assert_eq(session.kernel.state.couriers.size(), 1, "one courier for the target")
	var c: Dictionary = session.kernel.state.couriers[0]
	var kinds: Array = CourierSystem.orders_of(c).map(func(o: Dictionary) -> String: return String(o["action_code"]))
	assert_eq(kinds, ["SUPPLY_POINT_SET", "ARMY_MARCH"], "the supply point runs first")
	assert_eq(String(c["target"]), code, "he rides for the regiment, not the town")
	assert_eq(String(CourierSystem.first_order(c).get("to_town", "")), "")


## A town AHEAD of the column is greyed with its reason; the town
## pressed is the nearest allowed one on our side, listed first after the
## current point.
func test_a_town_ahead_is_greyed_and_the_nearest_rear_town_is_pressed() -> void:
	# the wagons go round slopes, so their roads are long: allow days enough
	# for a town ahead of this column to be in reach
	_set_max_days(20.0)
	var code := _marcher()
	var here := ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))
	var now := SupplyLines.eligibility(session.kernel.data, session.kernel.state, code)
	var towns: Array = now.keys()
	towns.sort()
	var ahead := ""   # a town the column can be sent to, farther from the capital than the column
	var rear := CourierSystem.origin(session.kernel.data, session.kernel.state)
	var tol := session.kernel.data.bal("supply_ahead_km") * 1000.0 / float(ArmyRoute.metres_per_pack_px(session.kernel.data))
	for t: String in towns:
		var burg: Dictionary = session.kernel.data.burgs[t]
		var at := Vector2(float(burg["x"]), float(burg["y"]))
		if Msg.is_ok(now[t]) and at.distance_to(rear) > here.distance_to(rear) + tol * 2.0 and Msg.is_ok(session.kernel.engine.actions.validate_place(
				ActionRequest.make("ARMY_MARCH", {"regiment": code, "x": at.x, "y": at.y}), session.kernel.state)):
			ahead = t
			break
	if ahead == "":
		pending("no town to march on")
		return
	var b: Dictionary = session.kernel.data.burgs[ahead]
	var to := Vector2(float(b["x"]), float(b["y"]))
	assert_eq(_menu.aim_for(code), Msg.ok())
	_map.ground_clicked.emit(to, Vector2(-1, -1))   # the march ends ON the town, which lies on the frontier side of the column
	var panel := _menu.shown_confirm()
	assert_not_null(panel)
	var rows := panel.shown_supply()
	var row: Dictionary = rows.filter(func(r: Dictionary) -> bool: return String(r["town"]) == ahead)[0]
	assert_true(bool(row["disabled"]), "the town ahead cannot be chosen")
	assert_string_contains(String(row["why"]), "frontier side of the column")
	assert_ne(_menu.supply_choice(), ahead)
	var ok := SupplyLines.march_eligibility(session.kernel.data, session.kernel.state, code, to)
	var first := ""
	for t: String in SupplyLines.rear_order(session.kernel.data, session.kernel.state, code, ok):
		if Msg.is_ok(ok[t]):
			first = t
			break
	assert_eq(_menu.supply_choice(), first, "the nearest town on our side pressed")
	if first != "":
		assert_eq(String(rows[1]["town"]), first, "and listed first after the current point")
		assert_true(bool(rows[1]["selected"]))
		assert_gt(_map.aim.supply_road.size(), 1, "its road to the end is drawn")
	for r: Dictionary in rows.slice(1):
		var t := String(r["town"])
		if not bool(r["disabled"]):
			var tb: Dictionary = session.kernel.data.burgs[t]
			assert_false(SupplyLines.is_ahead(session.kernel.data, rear, here, Vector2(float(tb["x"]), float(tb["y"]))), t + " is not ahead")
	panel.select_supply("")
	_map.route_bent.emit(PackedVector2Array())   # a re-open keeps the player's own choice
	assert_eq(_menu.supply_choice(), "", "the player's none is kept")


## The Commit's hint names what the treasury then loses: the march, its courier, and the supply
## point and the load when the panel changes them.
func test_the_commit_names_all_the_gold_the_march_takes() -> void:
	var code := _marcher()
	var to := _land_near(ArmyRoute.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state)))
	_map.army_menu_requested.emit(code, Vector2(10.0, 10.0))
	_menu.hide()
	_menu.id_pressed.emit(0)
	_map.ground_clicked.emit(to, Vector2(-1, -1))
	var panel := _menu.shown_confirm()
	assert_ne(_menu.supply_choice(), "", "a town is pressed to begin with")
	var with_town := panel.confirm_button().tooltip_text
	panel.select_supply("")
	assert_ne(panel.confirm_button().tooltip_text, with_town, "no supply point: one order less to pay")
	var other: Array = panel.shown_rows().filter(func(r: Dictionary) -> bool: return not bool(r["pressed"]))
	panel.pick(int(other[0]["days"]))
	assert_eq(panel.confirm_button().tooltip_text, with_town, "another load: one order more")
	var before := int(session.kernel.state.metrics["treasury"])
	_commit()
	assert_string_contains(with_town, "%d gold" % (before - int(session.kernel.state.metrics["treasury"])))


## A destination clicked on ground the kernel refuses: the confirm says why where it would be pressed.
func test_a_march_no_unit_could_make_is_not_offered() -> void:
	var fleet := _fleet()
	var reg := Units.row(session.kernel.data, fleet, session.kernel.state)
	var inland: Vector2 = ArmyRoute.position_of(session.kernel.data, session.kernel.state,
		Units.row(session.kernel.data, _marcher(), session.kernel.state))
	assert_eq(String(reg["is_naval"]), "1")
	_map.army_menu_requested.emit(fleet, Vector2(10.0, 10.0))
	assert_false(_menu.is_item_disabled(0), "the ground is not chosen yet: " + _menu.get_item_tooltip(0))
	_menu.hide()
	_menu.id_pressed.emit(0)
	_map.ground_clicked.emit(inland, Vector2(-1, -1))
	var confirm := _menu.shown_confirm().confirm_button()
	assert_true(confirm.disabled)
	assert_eq(confirm.tooltip_text, Words.text(session.kernel.data, session.kernel.state,
		Msg.make("order.refused.fleet_inland", {"regiment": fleet})))


## On the campaign map the confirm keeps off the open left column: with the route over the middle of
## the map it goes to the free side.
func test_the_confirm_keeps_off_the_open_column() -> void:
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	var court := r.current_screen as CourtScreen
	court.enter_court(null)
	court.set_military_view(true)
	await wait_seconds(1.0)   # the column slides in
	var orders := court.find_child("ArmyOrders", true, false) as ArmyOrderMenu
	var column := court.left_column().get_global_rect()
	assert_gte(column.position.x, 0.0, "the column is out")
	var map := court.map_panel().get_global_rect()
	var p := orders.confirm_panel()
	p.show()
	var box := p.get_combined_minimum_size()
	var from := map.position.x + box.x + 60.0
	var route := Rect2(from, map.position.y, map.end.x - box.x - 60.0 - from, map.size.y)
	var blocked: Array[Rect2] = []
	if orders.blocked_rects.is_valid():
		blocked.assign(orders.blocked_rects.call())
	p.place_near(route.get_center(), route, map, blocked)
	var at := Rect2(p.global_position, box)
	assert_gt(route.size.x, 0.0, "both sides of the route have room")
	assert_false(at.intersects(column), "%s over the column %s" % [at, column])
	assert_false(at.intersects(route), "%s over the route %s" % [at, route])
