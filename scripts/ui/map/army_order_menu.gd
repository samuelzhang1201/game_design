class_name ArmyOrderMenu
extends PopupMenu
## A regiment's movement and supply orders. Automatic behaviour has no menu
## button; the kernel derives it from conditions and delivered royal orders.
## The movement rows live in data/army/army_orders.csv, in display order.
##
## MARCH is AIMED, not issued by the menu: choosing it arms the map, the next
## left click on the ground is the destination, and the CONFIRM PANEL
## (MarchConfirmPanel) opens there, the route drawn to it — the load to carry
## with each load's days, Confirm, Add waypoint, Cancel. Only Confirm sends the
## order. Add waypoint keeps the point and aims on from it; while the panel
## stands the route can be bent on the map (its `route_bent`), each waypoint
## checked as the end is. That is why its label ends in an ellipsis. Escape,
## Cancel or a right click give it up. A committed march's end ring opens the
## ROUTE menu: Edit route… loads its waypoints and end into the panel, Cancel
## march halts it (an ARMY_GARRISON). The confirm also asks where to SUPPLY the
## march from: the towns that reach the column now and the march's end are lit
## on the map (Map3DAim.supply_towns), the chosen one's road to the end drawn
## (Map3DAim.supply_road); Confirm sends the supply point, the load and the march,
## one courier a regiment carrying them all. In the WAR ROOM there is no regiment menu: a blue
## arrow drawn for the selected regiments hands their routes in (`plan_group`)
## and the confirm lists each.
##
## Routes are planned only on a PAUSED clock: while time runs MARCH, Edit
## and Cancel march are greyed out with order.route.paused_only's reason,
## and an aim or a waiting confirm is withdrawn the moment the clock
## starts.
##
## Every order goes through the kernel's try_execute, exactly as the manor card's
## buttons do — so ActionSystem validates it, OrderCosts charges it and the
## opinion signature applies. A map order is not a back door into the state.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

## The regiment waiting for a destination click, "" when none is. The map
## reads this to stop a left click also opening the card of whatever it
## landed on.
signal aiming_changed(regiment_code: String)
## A draft is about to be planted for these regiments (the room's undo).
signal drafts_planting(codes: Array)
## ... and it is planted (the undo step keeps what was left).
signal drafts_planted(codes: Array)

## The route menu's ids, after the order rows'; CANCEL is the supply
## rates' Cancel row.
const BATTLE := 500
## The orders that name an enemy (ArmyFoeOrders): FOE_BASE + the row's place in `_foe_rows`.
const FOE_BASE := 510
## The drill of the whole army (RealmOrders.drill).
const DRILL := 600
const CANCEL := 101
const EDIT := 200
const HALT := 201
const STRIKE := 202
## The supply rows: Add / Change
## supply point…, Withdraw supply point, and the confirm's rates (RATE_BASE +
## the index in SupplyLines.RATES). The load is asked on the march's confirm.
const SUPPLY_ADD := 400
const SUPPLY_WITHDRAW := 401
const RATE_BASE := 420

## The march's confirm, authored.
const CONFIRM_SCENE := preload("res://scenes/panels/march_confirm_panel.tscn")

## The WAR ROOM's menu:
## every order given here is a DRAFT — COMMIT pencils a march, Cancel march
## pencils a halt, no courier and no fee until the council's resolutions are
## sealed (the kernel's deploy_drafts) — and the route menu opens over a draft too,
## offering Edit route… and Strike the draft. The 3D map's menu leaves it off.
var drafting := false

var _map: Map3DOrderView = null
## The map's aim (Map3DOrderView.aim) once following one; until then a private one.
var _aim := Map3DAim.new()
var _code := ""
## The units this menu's orders go to: the map's selection when `_code` is
## in it, else [_code].
var _codes: Array = []
## The open menu's orders that name an enemy, ArmyFoeOrders' rows.
var _foe_rows: Array = []
var _aiming := ""
## The aimed march's destination (pack px) while the confirm is asked;
## Vector2(-1, -1) when none waits.
var _pending := Vector2(-1, -1)
## The pending route's waypoints, pack px in order (the map's `aim_waypoints`).
var _waypoints: Array = []
## The confirm panel (made on first use, beside this menu) and where the route
## menu was opened, for an Edit route… that opens the panel there.
var _panel: MarchConfirmPanel = null
var _route_at := Vector2.ZERO
## Set by a screen that has furniture over its map (the war room's slips and
## book, a reign screen's columns): returns the global rects the confirm keeps off.
var blocked_rects: Callable = Callable()
## The regiment whose supply point is being picked, "" when none; and the
## town clicked, whose rate the confirm asks.
var _supply_for := ""
var _supply_town := ""
## A march drawn for several regiments (the WAR ROOM, plan_group): every one
## in the selection's order, each one's waypoints (the lead's are _waypoints),
## why each is left out (a message; Msg.ok() it marches) and the ones the player unticked.
var _group: Array = []
var _group_wps: Dictionary = {}
var _group_why: Dictionary = {}
var _edited: Dictionary[String, WarDraft] = {}   # a front's post, whose hold is kept through Edit route…
var _group_off: Dictionary = {}
## The supply town chosen on the confirm ("" no new point) and every realm
## town's answer for this march (town -> "" or why not).
var _supply_choice := ""
var _supply_set := false   # the player chose the supply town (the list or a lit town): kept on a re-open
var _supply_ok: Dictionary = {}


func _enter_tree() -> void:
	session = Session.of(self)


func _ready() -> void:
	# _code is NOT cleared on popup_hide: PopupMenu.activate_item hides the
	# menu BEFORE it emits id_pressed, so clearing it there threw every chosen
	# order away. open_for sets it anew.
	id_pressed.connect(_on_chosen)
	window_input.connect(__right_click_past)


## A right click past the open menu is the map's: the menu goes and the map gets the press, so the
## unit just clicked, whose menu this is, can be sent at the foe clicked next.
func __right_click_past(event: InputEvent) -> void:
	var press := event as InputEventMouseButton
	if press == null or not press.pressed or press.button_index != MOUSE_BUTTON_RIGHT \
			or Rect2(Vector2.ZERO, size).has_point(press.position):
		return
	var passed := press.duplicate() as InputEventMouseButton
	passed.position += Vector2(position)
	passed.global_position = passed.position
	hide()
	get_parent().get_viewport().push_input(passed, true)


## Follow a map — the 3D map or the WAR ROOM (which draws its orders and
## never asks for this menu over a regiment).
func follow(map: Map3DOrderView) -> void:
	_map = map
	_aim = map.aim
	map.army_menu_requested.connect(open_for)
	map.ground_clicked.connect(_on_ground)
	map.route_clicked.connect(_open_route)
	map.route_bent.connect(_on_route_bent)
	popup_hide.connect(func() -> void: _after_hide.call_deferred())


## Open over the regiment `code`. Each row is offered only when the kernel
## would actually take it: the menu never shows an order that ActionSystem
## is about to refuse.
func open_for(code: String, at: Vector2) -> void:
	if session.kernel.state == null:
		return
	# an enemy unit the crown sees, or a ghost of one, takes no order: its
	# card is the click's answer, or the selected units' attack on it
	if __open_attack(code, at):
		return
	if code.begins_with(Sighting.GHOST_CODE) or (Units.is_foe(session.kernel.state, code) and not DevMode.on):
		return
	_end_supply_pick()
	_set_aim("")
	_code = code
	# the war room's drafts are one piece's each
	_codes = [code] if drafting else _selected_with(code)
	clear()
	for i in session.kernel.data.army_orders.size():
		var row := session.kernel.data.army_orders[i]
		# the war room drafts only marches
		if drafting and row.action_code != "ARMY_MARCH":
			continue
		add_item(Words.text(session.kernel.data, session.kernel.state, row.named()), i)
		var why := _refusal_any(row.action_code, {})
		set_item_disabled(i, not Msg.is_ok(why))
		set_item_tooltip(i, Words.text(session.kernel.data, session.kernel.state, row.explained() if Msg.is_ok(why) else why))
	_add_supply_rows(code)
	if Battle.of(session.kernel.state, code) != null and not drafting:
		add_item(Words.say(session.kernel.data, session.kernel.state, "ui.map.army.battlefield_orders"), BATTLE)
	if not drafting:
		__add_foe_rows(ArmyFoeOrders.in_battle(session, _codes))
		__add_drill_row(code)
	if item_count == 0:
		return
	_pop(at)


## With units selected, a click on a foe the crown sees offers their attack on him; false for
## any other unit, or with none of the player's selected.
func __open_attack(foe: String, at: Vector2) -> bool:
	var state := session.kernel.state
	if drafting or _map == null or not state.foes.has(foe) or not foe in Sight.seen_foes(session.kernel.data, state):
		return false
	var mine := _map.selected_armies().filter(func(c: String) -> bool: return state.regiments.has(c))
	if mine.is_empty():
		return false
	_end_supply_pick()
	_set_aim("")
	_codes = mine
	_code = String(mine[0])
	clear()
	__add_foe_rows([ArmyFoeOrders.attack(session, mine, foe)])
	_pop(at)
	return true


func __add_foe_rows(rows: Array) -> void:
	_foe_rows = rows
	for i in rows.size():
		var row: Dictionary = rows[i]
		add_item(String(row["label"]), FOE_BASE + i)
		var at := get_item_index(FOE_BASE + i)
		set_item_disabled(at, bool(row["off"]))
		set_item_tooltip(at, String(row["tip"]))


func _supply_row(key: String, id: int, why: Dictionary) -> void:
	add_item(Words.say(session.kernel.data, session.kernel.state, "order.supply.%s.label" % key), id)
	var i := get_item_index(id)
	set_item_disabled(i, not Msg.is_ok(why))
	set_item_tooltip(i, Words.text(session.kernel.data, session.kernel.state, Msg.make("order.supply.%s.hint" % key) if Msg.is_ok(why) else why))


## The drill of the whole army, below the orders to the regiment itself: in the menu of a regiment
## of the realm. The clock may run: no courier carries it.
func __add_drill_row(code: String) -> void:
	var data := session.kernel.data
	var state := session.kernel.state
	var reg := Units.row(data, code, state)
	if reg == null or reg.is_naval or reg.kingdom_code != data.resolve_realm("player_realm"):
		return
	var offer := RealmOrders.drill(data)
	ActionSystem.check_offers([offer], data, state)
	add_separator()
	add_item(Words.text(data, state, offer.label), DRILL)
	var at := get_item_index(DRILL)
	set_item_disabled(at, not offer.allowed())
	set_item_tooltip(at, Words.text(data, state, RealmOrders.drill_hint(data) if offer.allowed() else offer.error))


func __drill() -> void:
	var request := RealmOrders.drill(session.kernel.data).request
	var outcome: OrderOutcome = await session.ask(&"try_execute", [request])
	session.publish_news(CourtWords.done(session.kernel.data, session.kernel.state, request.action_code) if outcome.ok else outcome.error)


## The regiment's supply rows: offered only for a land regiment of the realm.
func _add_supply_rows(code: String) -> void:
	var reg := Units.row(session.kernel.data, code, session.kernel.state)
	# supply orders are the map's: the war room's orders are drafts
	if drafting or reg == null or reg.is_naval \
			or reg.kingdom_code != session.kernel.data.resolve_realm("player_realm"):
		return
	add_separator()
	var has_line := SupplyLines.line(session.kernel.state, code) != null
	# all three supply orders are given on a paused clock, as a march is
	var paused := ArmyOrderChecks.paused_reason(session)
	_supply_row("change" if has_line else "add", SUPPLY_ADD, paused)
	if has_line:
		_supply_row("withdraw", SUPPLY_WITHDRAW, paused if not Msg.is_ok(paused) else ArmyOrderChecks.refusal(session, drafting, "SUPPLY_POINT_CLEAR", code))


## A committed march's end ring (or the war room's pennant, which also stands
## over a march whose courier still rides) was clicked: Edit route… or Cancel
## march.
func _open_route(code: String, at: Vector2) -> void:
	if session.kernel.state == null:
		return
	var draft := drafting and WarDraft.of(session.kernel.state, code) != null
	if not draft and ArmyRoute.order_of(session.kernel.data, session.kernel.state, code) != ArmySystem.ORDER_MARCH \
			and WarRoom.pennant_of(session.kernel.data, session.kernel.state, code).is_empty():
		return
	_end_supply_pick()
	_set_aim("")
	_code = code
	_codes = [code]
	_route_at = at
	clear()
	_add_row("edit", EDIT, ArmyOrderChecks.paused_reason(session))
	if draft:
		_add_row("strike", STRIKE, Msg.ok())
	else:
		_add_row("halt_draft" if drafting else ArmyOrderChecks.row_key(session, "halt", code), HALT,
			ArmyOrderChecks.paused_reason(session) if not Msg.is_ok(ArmyOrderChecks.paused_reason(session)) else ArmyOrderChecks.refusal(session, drafting, "ARMY_GARRISON", code))
	_pop(at)


## The destination was clicked (or a route loaded for editing): the confirm
## panel opens beside `at` (the map's px) with the route's figures.
func _open_confirm(at: Vector2) -> void:
	var p := confirm_panel()
	var carry := ArmyStores.carry_of(session.kernel.data, Units.record_or_start(session.kernel.data, session.kernel.state, _aiming))
	if drafting:
		var d := WarDraft.of(session.kernel.state, _aiming)
		if d != null and d.carry_days >= 0:
			carry = d.carry_days
	p.set_meta("carry", carry)
	_lay_places()
	var plan := _plan()
	p.show_plan(plan["title"], plan["sub"], plan["rows"], carry if not (plan["rows"] as Array).is_empty() else -1,
		{}, _add_waypoint_row(), ArmyOrderChecks.route_row(session, "cancel"))
	p.set_add_shown(not drafting)   # the room draws its route
	p.show_group(_group_rows())
	_open_supply()
	_price()
	var origin := _map.get_global_rect().position if _map != null else Vector2.ZERO
	var map_rect := _map.get_global_rect() if _map != null else Rect2()
	if _map != null:
		_map.confirm_opened()   # the WAR ROOM's slip at the tip goes: the confirm speaks now
	var blocked: Array[Rect2] = []
	if blocked_rects.is_valid():
		blocked.assign(blocked_rects.call())
	p.place_near(origin + at, _route_rect(origin), map_rect, blocked)


## The confirm's Commit row, its hint naming the gold the march takes as the panel stands: the
## units ticked, the load pressed, the supply town chosen. Greyed, with the reason, when the kernel
## would take the march of none of them.
func _price() -> void:
	if _panel == null or _aiming == "" or _pending.x < 0.0:
		return
	_panel.show_siege(ArmyOrderChecks.siege_row(session, _marching(), __town_at_end()) if drafting else {})
	if drafting:
		_panel.show_commit(ArmyOrderChecks.route_row(session, "commit_draft"))
		return
	var plan := ArmyOrderChecks.march_sends(session, _lead_first(), _pending, _aim.places, _pairs(), _panel.chosen_carry(), _supply_choice)
	var row := ArmyOrderChecks.route_row(session, ArmyOrderChecks.row_key(session, "commit", _aiming),
		ArmyOrderChecks.gold_of_sends(session, plan["sends"]))
	if (plan["sends"] as Array).is_empty():
		row["why"] = Words.text(session.kernel.data, session.kernel.state, plan["refused"][0][1])
	_panel.show_commit(row)


## Where the marching units will stand at the march's end, side by side (ArmyAbreast): the ones that
## can take the order, laid out again whenever the end, the way or the units change. The map draws them.
func _lay_places() -> void:
	var from := {}
	for c: String in _marching():
		if Msg.is_ok(ArmyOrderChecks.refusal(session, drafting, "ARMY_MARCH", c)):
			from[c] = _pos_of(c)
	_aim.places = ArmyAbreast.places(session.kernel.data, session.kernel.state, from, _waypoints, _pending)


## Where the pending march takes the unit: its own place in the line, else the point itself.
func _place_of(code: String) -> Vector2:
	return _aim.places.get(code, _pending)


## The marching units, the one aimed first.
func _lead_first() -> Array:
	return [_aiming] + _marching().filter(func(c: String) -> bool: return c != _aiming)


## The pending waypoints as an order's `waypoints`.
func _pairs() -> Array:
	return _waypoints.map(func(w: Vector2) -> Array: return [w.x, w.y])


## The planned route's box on screen (global px): the piece, its waypoints and
## the end, as the map projects them — the panel keeps off it. Rect2() when
## the map cannot project.
func _route_rect(origin: Vector2) -> Rect2:
	if _map == null:
		return Rect2()
	var pts: Array = [_pos_of(_aiming)]
	pts.append_array(_waypoints)
	pts.append(_pending)
	var box := Rect2()
	var any := false
	for p: Vector2 in pts:
		var at: Variant = _map.screen_pos_of_px(p)
		if at == null:
			continue
		var g := origin + (at as Vector2)
		box = Rect2(g, Vector2.ZERO) if not any else box.expand(g)
		any = true
	return box


## The panel, made on first use beside this menu (a child of its screen).
func confirm_panel() -> MarchConfirmPanel:
	if _panel == null:
		_panel = CONFIRM_SCENE.instantiate() as MarchConfirmPanel
		var host := get_parent() if get_parent() != null else self
		host.add_child(_panel)
		_panel.confirmed.connect(func(_carry: int) -> void: _commit())
		_panel.siege_chosen.connect(__besiege)
		_panel.waypoint_added.connect(_add_waypoint)
		_panel.cancelled.connect(func() -> void: _withdraw(Msg.make("ui.map.army.march_given_up")))
		_panel.carry_changed.connect(func(_d: int) -> void:
			_panel.show_group(_group_rows())
			_price())
		_panel.regiment_toggled.connect(_on_regiment_toggled)
		_panel.supply_chosen.connect(_choose_supply)
	return _panel


## The pending route's title, sub line and load rows (MarchLoad) — a fleet,
## which carries no train, has no rows and says its days in the sub line.
func _plan() -> Dictionary:
	var code := _aiming
	var reg := Units.row(session.kernel.data, code, session.kernel.state)
	var naval := reg.is_naval
	var rows: Array[MarchLoad] = []
	if not naval:
		rows = MarchLoad.of(session.kernel.data, session.kernel.state, code, _place_of(code), _waypoints)
	var many := _marching()
	if many.size() > 1:
		var per := {}
		for c: String in many:
			per[c] = MarchLoad.of(session.kernel.data, session.kernel.state, c, _place_of(c), _wps_of(c))
		rows = MarchLoad.together(per)
	var from := Units.position_of(session.kernel.data, session.kernel.state, reg)
	var metres := 0.0
	var curve := ArmyRoute.curve_px(session.kernel.data, from, _waypoints, _pending, naval)
	for i in range(1, curve.size()):
		metres += curve[i - 1].distance_to(curve[i]) * float(MapCoords.metres_per_pack_px(session.kernel.data))
	var unit := String(session.kernel.data.map_info.get("distance_unit", "km"))
	var dist := metres / (1609.0 if unit == "mi" else 1000.0)
	var sub := "%s %s" % [UiPalette.format_int(int(round(dist))), unit]
	if not _waypoints.is_empty():
		sub += Words.say(session.kernel.data, session.kernel.state, "ui.map.army.sub_waypoints", {"n": _waypoints.size()})
	if naval:
		var days := MarchForecast.arrival_days(session.kernel.data, session.kernel.state, code, _pending, Vector2(-1, -1), -1, _waypoints)
		sub += Words.say(session.kernel.data, session.kernel.state, "ui.map.army.sub_arrives", {"n": days})
	var who := ArmyOrderChecks.name_of(session, code) if many.size() <= 1 else Words.say(session.kernel.data, session.kernel.state, "ui.map.army.units", {"n": many.size()})
	# a march that ends in a town is named by the town, as the button that besieges it is
	var place: Variant = MapManors.field_label(session.kernel.data, session.kernel.state, __town_at_end(), MapCoords.pack_to_metres(session.kernel.data, _pending))
	return {"title": Words.say(session.kernel.data, session.kernel.state, "ui.map.army.march_title", {"who": who, "place": place}),
		"sub": sub, "rows": rows}


func _add_waypoint_row() -> Dictionary:
	var row := ArmyOrderChecks.route_row(session, "add_waypoint")
	row["why"] = Words.text(session.kernel.data, session.kernel.state, _waypoints_full())
	return row


## Why the route takes no further waypoint, Msg.ok() when it does.
func _waypoints_full() -> Dictionary:
	var most := int(session.kernel.data.bal("army_march_waypoints_max"))
	return Msg.make("order.route.waypoints_full.hint", {"max": most}) if _waypoints.size() >= most else Msg.ok()


## The route rows a fleet reads in its own words (order.route.<key>_fleet.*).
const FLEET_ROWS := ["commit", "halt"]


func _add_row(key: String, id: int, why: Dictionary) -> void:
	add_item(Words.say(session.kernel.data, session.kernel.state, "order.route.%s.label" % key), id)
	var i := get_item_index(id)
	set_item_disabled(i, not Msg.is_ok(why))
	set_item_tooltip(i, Words.text(session.kernel.data, session.kernel.state, Msg.make("order.route.%s.hint" % key) if Msg.is_ok(why) else why))


## `at` in the map's own px.
func _pop(at: Vector2) -> void:
	var origin := Vector2.ZERO
	if _map != null:
		origin = _map.get_global_rect().position
	popup_on_parent(Rect2i(Vector2i((origin + at).round()), Vector2i(1, 1)))


func _on_chosen(id: int) -> void:
	if id == BATTLE:
		session.battle_view_requested.emit(_code)
		return
	if id == DRILL:
		__drill()
		return
	if id >= FOE_BASE and id < FOE_BASE + _foe_rows.size():
		for request: ActionRequest in _foe_rows[id - FOE_BASE]["requests"]:
			_run(request)
		return
	if id >= RATE_BASE and id < RATE_BASE + SupplyLines.RATES.size():
		_send_supply(int(SupplyLines.RATES[id - RATE_BASE]))
		return
	if id == SUPPLY_ADD:
		if _code != "" and Msg.is_ok(ArmyOrderChecks.paused_reason(session)):
			_start_supply_pick(_code)
		return
	if id == SUPPLY_WITHDRAW:
		if _code != "" and Msg.is_ok(ArmyOrderChecks.paused_reason(session)):
			_run_each("SUPPLY_POINT_CLEAR", {})
		return
	match id:
		CANCEL:
			if _supply_for != "":
				_end_supply_pick()
				session.publish_news(Msg.make("ui.map.army.no_supply_point"))
				return
			_withdraw(Msg.make("ui.map.army.march_given_up"))
			return
		EDIT:
			if _code != "" and Msg.is_ok(ArmyOrderChecks.paused_reason(session)):
				_edit_route(_code)
			return
		HALT:
			if _code != "" and drafting:
				drafts_planting.emit([_code])
				session.send(&"plant_draft", [_code, WarDraft.halt()])
				drafts_planted.emit([_code])
				session.publish_news(Msg.make("ui.map.army.halt_pencilled", {"regiment": _code}))
			elif _code != "":
				_run(ActionRequest.make("ARMY_GARRISON", {"regiment": _code}))
			return
		STRIKE:
			if _code != "":
				session.send(&"strike_draft", [_code])
				session.publish_news(Msg.make("ui.map.army.draft_struck", {"regiment": _code}))
			return
	if _code == "" or id < 0 or id >= session.kernel.data.army_orders.size():
		return
	if session.kernel.data.army_orders[id].action_code == "ARMY_MARCH":
		_set_aim(_code)
		session.publish_news(Msg.make("ui.map.army.awaits_orders", {"regiment": _code}))
		return


## The aimed march's destination: held, drawn to, and asked about — the
## order goes in only on Confirm. The panel opens at `screen_px`, the click's
## own point in the map's px: the OS cursor (get_local_mouse_position) is not
## the click's when the click was pushed rather than made — the snapshot
## harness's, which put the menu wherever the real cursor was.
## While the panel stands a click on the ground only picks a supply town.
func _on_ground(pack_px: Vector2, screen_px := Vector2(-1, -1)) -> void:
	if _supply_for != "" and _supply_town == "":
		var pick_at := screen_px
		if pick_at.x < 0.0:
			pick_at = _map.get_local_mouse_position() if _map != null else Vector2.ZERO
		_on_supply_ground(pack_px, pick_at)
		return
	if _aiming != "" and _pending.x >= 0.0 and not _supply_ok.is_empty():
		_on_supply_click(pack_px)   # the confirm stands: a lit town is chosen to supply the march
		return
	if _aiming == "" or _pending.x >= 0.0:
		return
	_pending = _march_end(_aiming, pack_px)
	_aim.dest = _pending
	var at := screen_px
	if at.x < 0.0:
		at = _map.get_local_mouse_position() if _map != null else Vector2.ZERO
	_open_confirm(at)


## Confirm: the load (when it changes) and the march with its waypoints — in
## the WAR ROOM one draft holding both. A refusal is said and the
## route stays up to be mended.
func _commit() -> void:
	if _aiming == "" or _pending.x < 0.0:
		return
	var code := _aiming
	var to := _pending
	var pairs := _pairs()
	var params := {"regiment": code, "x": to.x, "y": to.y}
	if not pairs.is_empty():
		params["waypoints"] = pairs
	var march := ActionRequest.make("ARMY_MARCH", params)
	var carry := _panel.chosen_carry() if _panel != null else -1
	var town := _supply_choice
	if drafting:
		# a draft costs nothing yet, but no seal could ever send one into the sea
		var why := session.kernel.engine.actions.validate_place(march, session.kernel.state)
		if Words.refuses(why):
			session.publish_news(why)
			return
		var many := _marching()
		var drafts: Dictionary[String, WarDraft] = {}
		for c: String in many:
			drafts[c] = WarDraft.march(session.kernel.data, _place_of(c), _wps_of(c).duplicate())
			if _edited.has(c):
				drafts[c].keep_post_of(_edited[c])
		__pencil(drafts, carry, town)
		session.publish_news(Msg.make("ui.map.army.march_pencilled", {"regiment": code}) if many.size() <= 1 \
			else Msg.make("ui.map.army.marches_pencilled", {"n": many.size()}))
		return
	# each unit its own place, supply point, load and march, judged alone
	var plan := ArmyOrderChecks.march_sends(session, _lead_first(), to, _aim.places, pairs, carry, town)
	var sends: Array = plan["sends"]
	var refused: Array = (plan["refused"] as Array).map(func(r: Array) -> Dictionary:
		return r[1] if r[0] == code else Msg.make("ui.map.army.refused_one", {"regiment": String(r[0]), "why": r[1]}))
	if sends.is_empty():
		session.publish_news(refused[0])   # the route stays up to be mended
		return
	_set_aim("")
	for why: Dictionary in refused:
		session.publish_news(why)
	for reqs: Array in sends:
		var ok := true
		for req: ActionRequest in reqs.slice(0, reqs.size() - 1):
			var sent: OrderOutcome = await session.ask(&"try_execute", [req])   # the first sends the courier, the rest ride with him; the march's news follows
			if not sent.ok:
				session.publish_news(sent.error)
				ok = false
				break
		if ok:
			_run(reqs.back())


## The aim is over and `drafts` stand on the table, each with the load and the supply town chosen
## where they are new to its regiment.
func __pencil(drafts: Dictionary[String, WarDraft], carry: int, town: String) -> void:
	_set_aim("")
	drafts_planting.emit(drafts.keys())
	for c in drafts:
		var mine := ArmyStores.carry_of(session.kernel.data, Units.record_or_start(session.kernel.data, session.kernel.state, c))
		if carry >= 0 and carry != mine:
			drafts[c].carry(carry)
		if town != "" and town != SupplyLines.town_of(session.kernel.state, c):
			drafts[c].supply_from(town, ArmyOrderChecks.rate_of(session, c))
		session.send(&"plant_draft", [c, drafts[c]])
	_edited.clear()
	drafts_planted.emit(drafts.keys())


## The town the pending march could end in, "" for open ground.
func __town_at_end() -> String:
	return ArmyTerrain.town_at(session.kernel.data, _pending) if _pending.x >= 0.0 else ""


## Besiege: a draft for each marching unit to besiege the town at the march's end.
func __besiege() -> void:
	var town := __town_at_end()
	var many := _marching()
	if not drafting or town == "" or many.is_empty():
		return
	var drafts: Dictionary[String, WarDraft] = {}
	for c: String in many:
		drafts[c] = WarDraft.siege(session.kernel.data, town)
	__pencil(drafts, _panel.chosen_carry(), _supply_choice)
	session.publish_news(Msg.make("ui.map.army.siege_pencilled", {"town": town}))


## Add waypoint: the destination becomes the route's next waypoint and the
## aim goes on from it.
func _add_waypoint() -> void:
	if _aiming == "" or _pending.x < 0.0:
		return
	if not Msg.is_ok(_waypoints_full()):
		session.publish_news(_waypoints_full())
		return
	_waypoints.append(_pending)
	_pending = Vector2(-1, -1)
	_aim.dest = Vector2(-1, -1)
	_aim.places = {}
	_aim.waypoints = PackedVector2Array(_waypoints)
	if _panel != null:
		_panel.hide()
	session.publish_news(Msg.make("ui.map.army.click_next", {"regiment": _aiming}))


## The map bent the pending route (a waypoint dragged or inserted): taken when
## every point is one the regiment could be sent to, else put back and why said.
func _on_route_bent(route: PackedVector2Array) -> void:
	if _aiming == "" or _pending.x < 0.0:
		return
	var pairs: Array = []
	for w: Vector2 in route:
		pairs.append([w.x, w.y])
	var why := session.kernel.engine.actions.validate_place(ActionRequest.make("ARMY_MARCH",
		{"regiment": _aiming, "x": _pending.x, "y": _pending.y, "waypoints": pairs}), session.kernel.state)
	if Words.refuses(why):
		session.publish_news(why)
		_aim.waypoints = PackedVector2Array(_waypoints)
		return
	_waypoints = Array(route)
	if _group.size() > 1:
		# the others join the bent path where they stand nearest (WarOrderSketch)
		var path := PackedVector2Array(_waypoints)
		path.append(_pending)
		for c: String in _group:
			if c != _aiming:
				_group_wps[c] = WarOrderSketch.route_for(session.kernel.data, _pos_of(c), path)
		_push_group()
	_lay_places()
	if _panel != null and _panel.visible:
		var plan := _plan()
		_panel.refresh(plan["title"], plan["sub"], plan["rows"], _add_waypoint_row())
		_panel.show_group(_group_rows())
		_open_supply()   # the end moved: the wagons' reach to it is read again
		_price()


## An aim or a waiting confirm given up.
func _withdraw(news: Dictionary) -> void:
	if _aiming == "":
		return
	_set_aim("")
	session.publish_news(news)


## Edit route…: the march's waypoints still ahead and its end loaded as the
## pending route, the panel opened where the route menu stood — a
## draft's own, else the newest march courier's, else the column's.
func _edit_route(code: String) -> void:
	var dest := ArmyRoute.destination_of(session.kernel.data, session.kernel.state, code)
	var wps: Array = Array(ArmyRoute.waypoints_of(session.kernel.data, session.kernel.state, code))
	var draft: WarDraft = WarDraft.of(session.kernel.state, code) if drafting else null
	var riding := CourierSystem.riding_march(session.kernel.state, code)
	_edited.clear()
	if draft != null and draft.is_march():
		dest = draft.dest_px(session.kernel.data)
		wps = Array(draft.waypoints_px(session.kernel.data))
		if draft.hold != null:
			_edited[code] = draft
	elif riding != null:
		dest = riding.dest_px(session.kernel.data)
		wps = riding.waypoints_px(session.kernel.data)
	_set_aim(code)
	_waypoints = wps
	_pending = dest
	_aim.waypoints = PackedVector2Array(_waypoints)
	_aim.dest = dest
	_open_confirm(_route_at)


## The supply rates closed with no row chosen (a click away): give the pick
## up. Deferred, because PopupMenu hides BEFORE it emits id_pressed. The
## march's confirm is the panel, which a click away leaves standing.
func _after_hide() -> void:
	if _supply_town != "" and not visible:   # the rates, closed with no row chosen
		_end_supply_pick()
		session.publish_news(Msg.make("ui.map.army.no_supply_point"))


## The clock started: no route is planned while time runs.
func _process(_delta: float) -> void:
	if _supply_for != "" and session.clock.speed > 0:
		if visible:
			hide()
		_end_supply_pick()
		session.publish_news(Msg.make("ui.map.army.supply_withdrawn_time"))
	if _aiming != "" and session.clock.speed > 0:
		if visible:
			hide()
		_withdraw(Msg.make("ui.map.army.march_withdrawn_time"))


## The units this menu's orders go to: the map's selection when the unit the
## menu opened over is in it,
## else that unit alone.
func _selected_with(code: String) -> Array:
	if _map != null:
		var sel: Array = _map.selected_armies()
		if sel.has(code):
			return sel.duplicate()
	return [code]


## Test seam: the units the open menu orders.
func selected_codes() -> Array:
	return _codes


## Msg.ok() when any of the units would take the order (with the row's `params`),
## else the first refusal.
func _refusal_any(action_code: String, params: Dictionary = {}) -> Dictionary:
	var first := Msg.ok()
	for c: String in _codes:
		var why := ArmyOrderChecks.refusal(session, drafting, action_code, c, params)
		if Msg.is_ok(why):
			return why
		if Msg.is_ok(first):
			first = why
	return first


## Run an order for every unit in the menu's charge, each judged alone: its
## own action, courier and charge, and a refusal said aloud while the rest ride.
func _run_each(action_code: String, extra: Dictionary) -> void:
	for c: String in _codes:
		var params := extra.duplicate()
		params["regiment"] = c
		_run(ActionRequest.make(action_code, params))


## Run an order and say what came of it in the news bar — a refusal has to be
## visible, or a greyed-out rule looks like a dead button.
func _run(req: ActionRequest) -> void:
	var outcome: OrderOutcome = await session.ask(&"try_execute", [req])
	if not outcome.ok:
		session.publish_news(outcome.error)
		return
	# A draft the order set aside is said even on a stopped clock.
	for reason: Variant in outcome.reasons_under("war_draft"):
		session.publish_news(reason)
	# An order on a stopped clock waits for play — and since
	# it rides by courier, who waits in the capital with it.
	if session.clock.speed <= 0 and (req.action_code in ["ARMY_MARCH", "ARMY_GARRISON", "ARMY_STANCE", "ARMY_SEAT"] \
			or req.action_code.begins_with("SUPPLY_")):
		var code := String(req.params["regiment"])
		if CourierSystem.carries_orders(Units.row(session.kernel.data, code, session.kernel.state)):
			session.publish_news(Msg.make("ui.map.army.courier_will_ride", {"regiment": code}))
			return
		if req.action_code == "ARMY_MARCH":
			session.publish_news(Msg.make("ui.map.army.will_set_out", {"regiment": code}))
			return
	var told := outcome.reasons_under("army")
	if not told.is_empty():
		session.publish_news(told[0])


func _set_aim(code: String) -> void:
	_pending = Vector2(-1, -1)
	_waypoints = []
	_group = []
	_group_wps = {}
	_group_why = {}
	_group_off = {}
	_supply_set = false
	if not _supply_ok.is_empty() or _supply_choice != "":
		_supply_ok = {}
		_supply_choice = ""
		_aim.supply_towns = {}
		_aim.supply_road = PackedVector2Array()
	if _panel != null:
		_panel.hide()
	_aim.waypoints = PackedVector2Array()
	_aim.group = {}
	_aim.places = {}
	_aim.dest = Vector2(-1, -1)
	if _aiming == code:
		return
	_aiming = code
	_aim.aiming = code != ""
	_aim.code = code
	aiming_changed.emit(code)


## Escape gives an aimed order up — the player changed their mind and should
## not have to click the map to get out of it.
func _unhandled_input(event: InputEvent) -> void:
	# A map that is hidden (the WAR ROOM closed, the LEDGER over the map) never
	# takes Escape: only a map on screen lets its selection go.
	var map_shown := _map == null or _map.is_visible_in_tree()
	# a supply pick comes first: the selected regiment (a left click selects it
	# before its menu opens) must not swallow the Escape that gives the pick up
	if _supply_for != "" and event is InputEventKey and (event as InputEventKey).pressed \
			and (event as InputEventKey).keycode == KEY_ESCAPE:
		_end_supply_pick()
		session.publish_news(Msg.make("ui.map.army.supply_withdrawn"))
		get_viewport().set_input_as_handled()
		return
	if _aiming == "" and _map != null and map_shown and _map.selected_army() != "" and event is InputEventKey \
			and (event as InputEventKey).pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
		_map.clear_selection()   # Escape lets the selected regiment go
		get_viewport().set_input_as_handled()
		return
	if _aiming != "" and event is InputEventKey and (event as InputEventKey).pressed \
			and (event as InputEventKey).keycode == KEY_ESCAPE:
		_withdraw(Msg.make("ui.map.army.order_withdrawn"))
		get_viewport().set_input_as_handled()


## A right click on the ground while aiming (SpyOrderMenu hands it
## here): the aim is given up, as Escape gives it up.
func withdraw_aim() -> void:
	if visible:
		hide()
	if _supply_for != "":
		_end_supply_pick()
		session.publish_news(Msg.make("ui.map.army.supply_withdrawn"))
	_withdraw(Msg.make("ui.map.army.order_withdrawn"))


## Arm a MARCH for `code` without the menu — the WAR ROOM's rake: the same
## questions MARCH… asks before it is offered. Msg.ok() when armed, else why not
## (nothing is armed).
func aim_for(code: String) -> Dictionary:
	if session.kernel.state == null:
		return Msg.make("ui.map.no_reign")
	var why := ArmyOrderChecks.refusal(session, drafting, "ARMY_MARCH", code)
	if not Msg.is_ok(why):
		return why
	_code = code
	_codes = [code]
	_set_aim(code)
	return why


## The supply point pick: the map lights
## the towns the regiment may draw from, the next click names one, its rate is asked.
func _start_supply_pick(code: String) -> void:
	_set_aim("")
	_supply_for = code
	_supply_town = ""
	var pick := SupplyLines.eligibility(session.kernel.data, session.kernel.state, code)
	SupplyLines.mark_ahead(session.kernel.data, session.kernel.state, code, pick)   # never a town on the frontier side
	_aim.supply_towns = pick
	_aim.supply_road = PackedVector2Array()
	_aim.aiming = true   # the next left click only says where it landed
	session.publish_news(Msg.make("ui.map.army.click_town_to_supply", {"regiment": code}))


func _end_supply_pick() -> void:
	if _supply_for == "":
		return
	_supply_for = ""
	_supply_town = ""
	_aim.supply_towns = {}
	_aim.supply_road = PackedVector2Array()
	_aim.aiming = _aiming != ""


## A click while picking: the realm town under it (ArmyTerrain.town_at), lit
## or greyed. A lit one asks its rate; a greyed one says why in the news bar.
func _on_supply_ground(pack_px: Vector2, at: Vector2) -> void:
	var town := ArmyTerrain.town_at(session.kernel.data, pack_px)
	var pick: Dictionary = _aim.supply_towns
	if town == "" or not pick.has(town):
		session.publish_news(Msg.make("ui.map.army.click_lit_town"))
		return
	if not Msg.is_ok(pick[town]):
		session.publish_news(pick[town])
		return
	_supply_town = town
	var route := SupplyLines.road_px(session.kernel.data, session.kernel.state, _supply_for, town)
	_aim.supply_town = town
	_aim.supply_road = route
	_open_rates(town, route, at)


## The rates of the chosen town, each row its gold a day and, on hover, what the
## road costs and how long the stores last.
func _open_rates(town: String, route: PackedVector2Array, at: Vector2) -> void:
	clear()
	var km := SupplyLines.road_km(session.kernel.data, route)
	var reg := Units.row(session.kernel.data, _supply_for, session.kernel.state)
	var use := ArmyStores.supply_use(session.kernel.data, reg, session.kernel.state)
	# the road's length and its robbers (marks and hazards), read once on the pick
	var robbed := RoadLoss.of(session.kernel.data, session.kernel.state, _supply_for, route)
	@warning_ignore("integer_division")
	var loss_pct := robbed.whole(session.kernel.data, km) / 10
	for i in SupplyLines.RATES.size():
		var rate := int(SupplyLines.RATES[i])
		var fee := SupplyLines.gold_words(SupplyLines.day_fee_milli(session.kernel.data, session.kernel.state, _supply_for, town, rate, km))
		@warning_ignore("integer_division")  # the month's whole units
		var stock_days := TownStores.days_of_stock(session.kernel.state, town, use * rate / 1000)
		add_item(Words.say(session.kernel.data, session.kernel.state, "order.supply.confirm.label", {"times": "%.1f" % (float(rate) / 1000.0), "fee": fee}), RATE_BASE + i)
		set_item_tooltip(get_item_index(RATE_BASE + i), Words.say(session.kernel.data, session.kernel.state, "order.supply.confirm.hint", {
			"town": town, "km": km, "loss": loss_pct,
			"wagon_days": SupplyLines.wagon_days(session.kernel.data, km), "stock_days": stock_days,
			"courier_days": CourierSystem.eta_days_to(session.kernel.data, session.kernel.state, CourierKind.ORDINARY,
				session.kernel.data.burgs[town].at)}))
	_add_row("cancel", CANCEL, Msg.ok())
	_pop(at)


func _send_supply(rate: int) -> void:
	if _supply_for == "" or _supply_town == "":
		return
	var town := _supply_town
	_end_supply_pick()
	_run_each("SUPPLY_POINT_SET", {"town": town, "rate": rate})


## A blue arrow drawn in the WAR ROOM for the selected regiments: `routes`
## code -> its waypoints (pack px, the drawn path joined where it stands
## nearest), `dest` the arrow's tip. Each is asked what MARCH… asks; a
## waypoint it cannot be sent to is dropped (the news says so), a refused end
## leaves it out with its reason. The confirm opens beside `at` (the view's
## px) with every one's figures, the first that may march leading. "" when it
## opened, else why not.
func plan_group(codes: Array, routes: Dictionary, dest: Vector2, at: Vector2) -> Dictionary:
	if session.kernel.state == null:
		return Msg.make("ui.map.no_reign")
	if not codes.is_empty():
		dest = _march_end(String(codes[0]), dest)
	_end_supply_pick()
	_edited.clear()   # a new arrow drawn for the selection drops a front's hold
	var why := {}
	var wps := {}
	var ok: Array = []
	var first := Msg.ok()
	for c: Variant in codes:
		var code := String(c)
		var w := ArmyOrderChecks.refusal(session, drafting, "ARMY_MARCH", code)
		var route: Array = (routes.get(code, []) as Array).duplicate()
		if Msg.is_ok(w):
			var fit := ArmyOrderChecks.fit_route(session, code, dest, route)
			route = fit["wps"]
			w = fit["why"]
		why[code] = w
		wps[code] = route
		if Msg.is_ok(w):
			ok.append(code)
		elif Msg.is_ok(first):
			first = w
	if ok.is_empty():
		return first
	var lead := String(ok[0])
	_code = lead
	_set_aim(lead)
	_group = codes.map(func(c: Variant) -> String: return String(c))
	_group_wps = wps
	_group_why = why
	_waypoints = Array(wps[lead])
	_pending = dest
	_aim.waypoints = PackedVector2Array(_waypoints)
	_aim.dest = dest
	_push_group()
	_open_confirm(at)
	return Msg.ok()


## Where the kernel would end that regiment's march: the shore, for a point on the water beside it.
func _march_end(code: String, at: Vector2) -> Vector2:
	return ArmyRoute.march_end(session.kernel.data, Units.row(session.kernel.data, code, session.kernel.state), at)


## Where a regiment stands as the map shows it.
func _pos_of(code: String) -> Vector2:
	var believed: Variant = _map.believed_position(code) if _map != null else null
	if believed != null:
		return believed   # the WAR ROOM's believed place
	return Units.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, code, session.kernel.state))


## The units the pending march sends: a drawn group's ticked, unrefused ones;
## else the map's selection holding the one aimed (one order rides to each);
## else the one aimed.
func _marching() -> Array:
	if _group.is_empty():
		if _aiming != "" and _codes.has(_aiming):
			return _codes.duplicate()
		return [_aiming] if _aiming != "" else []
	return _group.filter(func(c: String) -> bool: return Msg.is_ok(_group_why.get(c, "")) and not _group_off.has(c))


## A marching unit's waypoints: the lead's (and, on the map, every selected
## unit's: one route for all) are the pending ones, a drawn group's its own.
func _wps_of(code: String) -> Array:
	return _waypoints if code == _aiming or _group.is_empty() else Array(_group_wps.get(code, []))


## The other marching regiments' routes onto the map (it draws them).
func _push_group() -> void:
	var g: Dictionary[String, PackedVector2Array] = {}
	for c: String in _marching():
		if c != _aiming:
			g[c] = PackedVector2Array(_wps_of(c))
	_aim.group = g


## The confirm's regiment rows: each one's arrival and supplies at the load
## pressed, or why it is left out.
func _group_rows() -> Array:
	if _group.size() <= 1 or _panel == null:
		return []
	var carry := _panel.chosen_carry()
	var out: Array = []
	for c: String in _group:
		var row := {"code": c, "label": ArmyOrderChecks.name_of(session, c), "why": Words.text(session.kernel.data, session.kernel.state, _group_why.get(c, "")), "on": not _group_off.has(c)}
		if row["why"] == "":
			for carried: MarchLoad in MarchLoad.of(session.kernel.data, session.kernel.state, c, _place_of(c), _wps_of(c)):
				if carried.days == carry:
					row["line"] = Words.say(session.kernel.data, session.kernel.state, "ui.map.supply_line", {"n": carried.arrive, "units": UiPalette.format_int(carried.units)})
					row["short"] = Words.say(session.kernel.data, session.kernel.state, "ui.map.runs_short", {"n": carried.short}) if carried.short > 0 else ""
		out.append(row)
	return out


func _on_regiment_toggled(code: String, on: bool) -> void:
	if on:
		_group_off.erase(code)
	else:
		_group_off[code] = true
	if _marching().is_empty():
		_group_off.erase(code)   # one at least marches: the last tick stays
		_panel.show_group(_group_rows())
		return
	if not code in _marching() and code == _aiming:
		# the lead left out: the next one leads, its route the bent one's
		var next := String(_marching()[0])
		_group_wps[_aiming] = _waypoints
		_aiming = next
		_waypoints = Array(_group_wps.get(next, []))
		_aim.code = next
		_aim.waypoints = PackedVector2Array(_waypoints)
	_push_group()
	_lay_places()
	var plan := _plan()
	_panel.refresh(plan["title"], plan["sub"], plan["rows"], _add_waypoint_row())
	_panel.show_group(_group_rows())
	_open_supply()
	_price()


## The supply point a march's confirm asks for: the towns that
## reach every marching regiment now and the march's end, none AHEAD of any
## of them, lit on the map; the current town (or none) first, then
## the rest nearest the lead's column first (SupplyLines.rear_order). Pressed:
## the player's own choice, else a draft's town, else the current town when it
## may still serve, else the nearest town allowed — never one ahead.
func _open_supply() -> void:
	if _panel == null:
		return
	var many := _marching()
	_supply_ok = {}
	var land := not many.is_empty() and many.all(func(c: String) -> bool:
		var reg := Units.row(session.kernel.data, c, session.kernel.state)
		return not reg.is_naval and reg.kingdom_code == session.kernel.data.resolve_realm("player_realm"))
	if not land:
		_panel.show_supply([], "", "")
		_aim.supply_towns = {}
		_aim.supply_road = PackedVector2Array()
		return
	for c: String in many:
		var e := SupplyLines.march_eligibility(session.kernel.data, session.kernel.state, c, _pending)
		for t: String in e:
			if not _supply_ok.has(t) or (Msg.is_ok(_supply_ok[t]) and not Msg.is_ok(e[t])):
				_supply_ok[t] = e[t]
	var lead := String(many[0])
	var now := SupplyLines.town_of(session.kernel.state, lead)
	var first := {"town": "", "label": Words.say(session.kernel.data, session.kernel.state, "order.supply.march_none.label"), "why": ""}
	var keep := true   # the current town may go on serving: not ahead of any column
	if now != "":
		first["label"] = Words.say(session.kernel.data, session.kernel.state, "order.supply.march_keep.label", {"town": now})
		for c: String in many:
			var ahead := SupplyLines.mark_ahead(session.kernel.data, session.kernel.state, c, {now: Msg.ok()})
			if not Msg.is_ok(ahead[now]):
				first["why"] = Words.text(session.kernel.data, session.kernel.state, ahead[now])
				keep = false
				break
	var towns: Array = _rear_order(lead).filter(func(t: String) -> bool: return t != now)
	var options: Array = [first]
	for t: String in towns:
		options.append({"town": t, "label": session.kernel.data.burgs[t].label, "why": Words.text(session.kernel.data, session.kernel.state, _supply_ok[t])})
	if not _supply_set:
		var draft: WarDraft = WarDraft.of(session.kernel.state, lead) if drafting else null
		_supply_choice = draft.supply_town if draft != null else ""
		if _supply_choice == "" and not (now != "" and keep):
			for t: String in towns:   # the nearest town on our side
				if Msg.is_ok(_supply_ok[t]):
					_supply_choice = t
					break
	if _supply_choice != "" and not Msg.is_ok(_supply_ok.get(_supply_choice, "x")):
		_supply_choice = ""
	_panel.show_supply(options, _supply_choice, _supply_words(_supply_choice))
	_aim.supply_towns = _supply_ok
	_aim.supply_town = _supply_choice
	_aim.supply_road = SupplyLines.road_between_px(session.kernel.data, _supply_choice, _pending) if _supply_choice != "" else PackedVector2Array()


var _rear_cache: Dictionary = {}


## The towns in the list's order for the lead's column where it stands
## (SupplyLines.rear_order; the roads measured once a place).
func _rear_order(lead: String) -> Array:
	var at := Units.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, lead, session.kernel.state))
	var key := [lead, at, _supply_ok.hash()]
	if not _rear_cache.has(key):
		if _rear_cache.size() > 32:
			_rear_cache.clear()
		_rear_cache[key] = SupplyLines.rear_order(session.kernel.data, session.kernel.state, lead, _supply_ok)
	return _rear_cache[key]


func _choose_supply(town: String) -> void:
	_supply_choice = town
	_supply_set = true
	_aim.supply_town = town
	_aim.supply_road = SupplyLines.road_between_px(session.kernel.data, town, _pending) if town != "" else PackedVector2Array()
	if _panel != null:
		_panel.set_supply_figures(_supply_words(town))
		_price()


## A click on the map while the confirm stands: the realm town there is chosen
## when it may supply the march, else the news says why.
func _on_supply_click(pack_px: Vector2) -> void:
	var town := ArmyTerrain.town_at(session.kernel.data, pack_px)
	if town == "" or not _supply_ok.has(town):
		return
	if not Msg.is_ok(_supply_ok[town]):
		session.publish_news(_supply_ok[town])
		return
	if _panel != null:
		_panel.select_supply(town)


## The figures of supplying the march from `town`: the road from it to the
## march's end, wagon days, the share lost on it, the gold a day.
func _supply_words(town: String) -> String:
	if town == "" or not session.kernel.data.burgs.has(town):
		return ""
	var route := SupplyLines.road_between_px(session.kernel.data, town, _pending)
	var km := SupplyLines.road_km(session.kernel.data, route)
	var many := _marching()
	var robbed := RoadLoss.new() if many.is_empty() \
		else RoadLoss.of(session.kernel.data, session.kernel.state, String(many[0]), route)
	@warning_ignore("integer_division")
	var loss := robbed.whole(session.kernel.data, km) / 10
	var fee := 0
	for c: String in many:
		fee += SupplyLines.day_fee_milli(session.kernel.data, session.kernel.state, c, town, ArmyOrderChecks.rate_of(session, c), km)
	var wd := SupplyLines.wagon_days(session.kernel.data, km)
	return Words.say(session.kernel.data, session.kernel.state, "order.supply.march_figures.label", {
		"km": km, "wagon_days": Words.say(session.kernel.data, session.kernel.state, "ui.map.days", {"n": wd}), "loss": loss, "fee": SupplyLines.gold_words(fee)})


## Test seam: the supply town chosen on the confirm, "" none.
func supply_choice() -> String:
	return _supply_choice


## Test seam: the regiments the pending march sends.
func marching() -> Array:
	return _marching()


## Test seam: the regiment whose supply point is being picked, "" when none.
func supply_picking() -> String:
	return _supply_for


## Test seam: the town clicked while its rate is asked, "" when none.
func supply_town() -> String:
	return _supply_town


## Test seam: the regiment an order is being aimed for, "" when none is.
func aiming() -> String:
	return _aiming


## Test seam: the destination waiting for Confirm, Vector2(-1, -1) when none.
func pending() -> Vector2:
	return _pending


## Test seam: the pending route's waypoints, pack px.
func waypoints() -> Array:
	return _waypoints


## The confirm panel when it is up, else null (tests and the snapshot tool).
func shown_confirm() -> MarchConfirmPanel:
	return _panel if _panel != null and _panel.visible else null
