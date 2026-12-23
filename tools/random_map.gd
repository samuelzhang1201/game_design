extends RefCounted
## The 3D map's part of the screen walk (tools/random_screens.gd --map 1): what a player does with
## the pointer over the map, at random. It zooms, pans and turns, clicks units, towns, manors, the
## king and open ground, draws a selection box, chooses from the menus that open and lets the clock
## run. After each step it checks that nothing on the map still stands for a thing the reign no
## longer has, and that an order became what its menu said.
##
## The map loads headless, its terrain's heights and its picks included; nothing is drawn.

## Rows of the settings a click over the map must not land on: the ways out of the game, and DEV MODE,
## which draws every army there is.
const NEVER := ["Quit", "QuittoDesktop"]
const DEV_ROW := "DevMode"
const ZOOM_STEPS := 6  ## the most notches one wheel step turns
const MARCHES := 0.12  ## of the steps, that give a whole march order, pointer first
const HOME_DISTANCE := 60000.0  ## the camera where the nodes are counted, metres
const RUN_FRAMES := 240  ## the most frames the clock runs in one step

var __rng: RandomNumberGenerator
var __session: Session
var __root: GameRoot
var __note: Callable  ## (text): a step, in words
var __fault: Callable  ## (what)
var __news: Array[String] = []  ## what the news bar was told since the last order
var __riding := {}  ## a spy's courier id -> [the day he was sent, the days the menu promised]


func _init(root: GameRoot, session: Session, rng: RandomNumberGenerator, note: Callable, fault: Callable) -> void:
	__root = root
	__session = session
	__rng = rng
	__note = note
	__fault = fault
	session.news_published.connect(func(said: Dictionary) -> void:
		__news.append(Words.text(session.kernel.data, session.kernel.state, said)))


## The map a player can point at now, null when none stands open.
func view() -> Map3DView:
	var screen := __root.reign_screen()
	var v := screen.map3d_view() if screen != null else null
	return v if v != null and v.is_loaded() and v.is_visible_in_tree() else null


## One thing done with the map; false when no map is open.
func step() -> bool:
	var menu := __open_menu()
	if menu != null:
		await __choose(menu)
		return true
	var v := view()
	if v == null:
		return false
	if __rng.randf() < MARCHES:
		await __march(v)
		return true
	var at := __aim(v)
	var roll := __rng.randf()
	if roll < 0.12:
		var notches := __rng.randi_range(1, ZOOM_STEPS)
		var button := MOUSE_BUTTON_WHEEL_UP if __rng.randf() < 0.6 else MOUSE_BUTTON_WHEEL_DOWN
		__note.call("wheel %s %d at %s" % ["in" if button == MOUSE_BUTTON_WHEEL_UP else "out", notches, at])
		for i in notches:
			__press(at, button)
	elif roll < 0.20:
		var to := __anywhere(v)
		var button := MOUSE_BUTTON_RIGHT if __rng.randf() < 0.7 else MOUSE_BUTTON_MIDDLE
		__note.call("drag %d from %s to %s" % [button, at, to])
		__drag(at, to, button)
	elif roll < 0.26:
		var to := __anywhere(v)
		__note.call("box from %s to %s" % [at, to])
		__drag(at, to, MOUSE_BUTTON_LEFT, __rng.randf() < 0.3)
	elif roll < 0.40:
		var speed := __rng.randi_range(1, 3)
		var frames := __rng.randi_range(10, RUN_FRAMES)
		__note.call("the clock runs at %d for %d frames" % [speed, frames])
		__session.clock.set_speed(speed)
		await __frames(frames)
		if __rng.randf() < 0.8:
			__session.clock.set_speed(0)
	elif roll < 0.44:
		__note.call("look at a unit")
		var codes := __session.kernel.state.regiments.keys()
		var code := String(codes[__rng.randi() % codes.size()])
		var row := Units.row(__session.kernel.data, code, __session.kernel.state)
		v.look_at_pack(ArmyRoute.position_of(__session.kernel.data, __session.kernel.state, row), __rng.randf_range(300.0, 6000.0))
	elif roll < 0.70:
		__note.call("click %s %s" % [v.pick_at(at - v.get_global_rect().position), at])
		__press(at, MOUSE_BUTTON_LEFT, __rng.randf() < 0.15)
	else:
		__note.call("right click %s %s" % [v.pick_at(at - v.get_global_rect().position), at])
		__press(at, MOUSE_BUTTON_RIGHT)
	await __frames(3)
	return true


## The camera back over the capital, so that what is drawn there can be counted against last time.
func home() -> void:
	var v := view()
	if v != null:
		v.look_at_home(HOME_DISTANCE)
		await __frames(90)


## A march as a player gives it: the clock stopped, a click on a regiment, March…, one to three clicks on
## the ground with Add waypoint between them, Confirm.
func __march(v: Map3DView) -> void:
	__session.clock.set_speed(0)
	var state := __session.kernel.state
	var codes := state.regiments.keys().filter(func(c: String) -> bool:
		return Msg.is_ok(ArmyOrderChecks.refusal(__session, false, "ARMY_MARCH", c)))
	if codes.is_empty():
		return
	var code := String(codes[__rng.randi() % codes.size()])
	var stands := ArmyRoute.position_of(__session.kernel.data, state, Units.row(__session.kernel.data, code, state))
	var on: Variant = null
	for metres: float in [3000.0, 8000.0, 20000.0]:
		v.look_at_pack(stands, metres)
		await __frames(5)
		var spot: Variant = v.screen_pos_of_px(stands)
		if spot != null and String(v.pick_at(spot).get("code", "")) == code and String(v.pick_at(spot).get("kind", "")) == "army":
			on = spot
			break
	if on == null:
		return
	__note.call("a march: click %s" % code)
	__press(v.get_global_rect().position + (on as Vector2), MOUSE_BUTTON_LEFT)
	await __frames(4)
	v.look_at_pack(stands, __rng.randf_range(8000.0, 60000.0))
	var menu := __open_menu() as ArmyOrderMenu
	if menu == null or menu.item_count == 0 or menu.is_item_disabled(0):
		return
	var id := menu.get_item_id(0)
	menu.hide()
	menu.id_pressed.emit(id)
	for leg in __rng.randi_range(1, 3):
		await __frames(4)
		__note.call("a march: click the ground")
		__press(__anywhere(v), MOUSE_BUTTON_LEFT)
		await __frames(4)
		var panel := __panel()
		if panel == null:
			return
		if __rng.randf() < 0.3 and not panel.shown_rows().is_empty():
			var rows := panel.shown_rows()
			panel.pick(int(rows[__rng.randi() % rows.size()]["days"]))
		if leg == 0 and __rng.randf() < 0.4 and not panel.add_button().disabled:
			panel.add_button().pressed.emit()
			continue
		if __rng.randf() < 0.9:
			await confirm()
		return


## The march's confirm standing open, null for none.
func __panel() -> MarchConfirmPanel:
	if __root.reign_screen() == null:
		return null
	for n: Node in __root.reign_screen().find_children("*", "Control", true, false):
		if n is MarchConfirmPanel and (n as Control).is_visible_in_tree():
			return n
	return null


## What on the map stands for a thing that is gone.
func check() -> void:
	var state := __session.kernel.state
	var v := view()
	if state == null or v == null:
		return
	var picked: Map3DSelection = v._selection
	for code: String in picked.armies + [picked.army]:
		if code != "" and not __stands(state, code):
			__fault.call("the selection holds a unit that is gone (%s)" % __kind(code))
	if v.aim.code != "" and not __stands(state, v.aim.code):
		__fault.call("an order is aimed for a unit that is gone")
	if v.aim.aiming and __session.clock.speed > 0:
		await __frames(2)
		if v.aim.aiming and __session.clock.speed > 0:
			__fault.call("an order is aimed while the clock runs")
	var menu := __open_menu() as ArmyOrderMenu
	if menu != null and not __stands(state, menu._code):
		__fault.call("a menu stands open for a unit that is gone")
	var card := __root.reign_screen().detail_panel()
	var shown: Dictionary = card._army_entry.get("obj", {})
	if card.is_visible_in_tree() and String(shown.get("kind", "")) == "army" and not __stands(state, String(shown["code"])):
		__fault.call("a card shows a unit that is gone")
	__check_spies(state)


## The days a menu promised for a spy against the day he arrived.
func __check_spies(state: GameState) -> void:
	var here := {}
	for c: Dictionary in state.couriers:
		here[int(c["id"])] = true
	for id: int in __riding.keys():
		var sent: Array = __riding[id]
		if not here.has(id):
			var took: int = state.absolute_day() - int(sent[0])
			if took >= 0:
				print("SPY promised %d days, back within %d" % [sent[1], took])
			__riding.erase(id)


func __stands(state: GameState, code: String) -> bool:
	return code.begins_with(Sighting.GHOST_CODE) or not Units.row(__session.kernel.data, code, state).is_empty()


func __kind(code: String) -> String:
	return "ghost" if code.begins_with(Sighting.GHOST_CODE) else "regiment"


## Chooses an enabled row of `menu`, or clicks away, and compares the order with the row.
func __choose(menu: PopupMenu) -> void:
	var rows: Array[int] = []
	for i in menu.item_count:
		if not menu.is_item_disabled(i) and not menu.is_item_separator(i):
			rows.append(i)
	if rows.is_empty() or __rng.randf() < 0.1:
		__note.call("click away from %s" % menu.name)
		menu.hide()
		await __frames(3)
		return
	if __rng.randf() < 0.15:   # the player waits with the menu open
		__note.call("the clock runs under %s" % menu.name)
		__session.clock.set_speed(2)
		await __frames(__rng.randi_range(30, RUN_FRAMES))
		__session.clock.set_speed(0)
		if not menu.visible:
			return
		await check()
		rows = rows.filter(func(i: int) -> bool: return i < menu.item_count and not menu.is_item_disabled(i))
		if rows.is_empty():
			return
	var row := rows[__rng.randi() % rows.size()]
	var label := menu.get_item_text(row)
	__note.call("%s: %s" % [menu.name, label])
	var state := __session.kernel.state
	var gold := __gold(state)
	var last := state.next_courier_id
	var stopped := __session.clock.speed == 0
	__news.clear()
	var id := menu.get_item_id(row)
	menu.hide()
	menu.id_pressed.emit(id)
	await __frames(4)
	__ordered("%s '%s'" % [menu.name, label], state, gold, last, stopped)


## Prints what became of an order: the news it made, the gold it took, the couriers it sent.
func __ordered(what: String, state: GameState, gold: float, last: int, stopped: bool) -> void:
	if __session.kernel.state != state or not stopped:
		return
	var sent: Array = []
	for c: Dictionary in state.couriers:
		if int(c["id"]) > last:
			sent.append("%s %s" % [c["kind"], CourierSystem.days_left(__session.kernel.data, state, c)])
			if String(c["kind"]) == CourierSystem.SPY:
				__riding[int(c["id"])] = [state.absolute_day(), CourierSystem.days_left(__session.kernel.data, state, c)]
	print("ORDER %s | gold %+.1f | couriers %s | %s" % [what, __gold(state) - gold, sent, " / ".join(__news)])


## Presses a button of the march's confirm and compares the march with the panel.
func confirm() -> bool:
	var panel := __panel()
	if panel == null or panel.confirm_button().disabled:
		return false
	var state := __session.kernel.state
	var aim := view().aim if view() != null else null
	if aim == null:
		return false
	var code := aim.code
	var dest := aim.dest
	var points := aim.waypoints.duplicate()
	var carry := panel.chosen_carry()
	var gold := __gold(state)
	var last := state.next_courier_id
	__note.call("Confirm the march of %s" % code)
	__news.clear()
	panel.confirm_button().pressed.emit()
	await __frames(6)
	__ordered("Confirm %s carry %d hint '%s'" % [code, carry, panel.confirm_button().tooltip_text], state, gold, last, true)
	if __session.kernel.state != state or aim.code == code:
		return true   # refused, and said so: the route stays up
	var order := CourierSystem.march_order(CourierSystem.pending_for(state, code))
	if String(order.get("action_code", "")) != "ARMY_MARCH":
		print("NOTE no riding march for ", code)
		return true
	var got := ArmyRoute.metres_to_pack(__session.kernel.data, Vector2i(int(order["dest_x_m"]), int(order["dest_y_m"])))
	if got.distance_to(dest) > 0.5:
		__fault.call("a march goes elsewhere than its confirm showed: %s, not %s" % [got, dest])
	if CourierSystem.waypoints_px(__session.kernel.data, order).size() != points.size():
		__fault.call("a march lost waypoints its confirm showed")
	return true


func __gold(state: GameState) -> float:
	return float(state.metrics.get("treasury", 0))


## The order menu standing open over the map, null for none.
func __open_menu() -> PopupMenu:
	var screen := __root.reign_screen()
	if screen == null:
		return null
	for n: Node in screen.find_children("*", "PopupMenu", true, false):
		if (n as PopupMenu).visible and (n is ArmyOrderMenu or n is SpyOrderMenu or n is KingOrderMenu):
			return n
	return null


## A point of the window over something the map shows (a unit, the king, a town), or anywhere.
func __aim(v: Map3DView) -> Vector2:
	var origin := v.get_global_rect().position
	var spots: Array[Vector2] = []
	var roll := __rng.randf()
	if roll < 0.3:
		for code: String in __session.kernel.state.regiments:
			var row := Units.row(__session.kernel.data, code, __session.kernel.state)
			var on_screen: Variant = v.screen_pos_of_px(ArmyRoute.position_of(__session.kernel.data, __session.kernel.state, row)) if not row.is_empty() else null
			if on_screen != null:
				spots.append(on_screen)
	elif roll < 0.4:
		for rect: Variant in (v._hud.armies().unit_rects() as Dictionary).values():
			if rect is Rect2:
				spots.append((rect as Rect2).get_center())
		for m: ArmyMark in v._hud.armies().markers():
			spots.append(m.rect.get_center())
	elif roll < 0.5:
		spots.append(v._king.screen_rect().get_center())
	elif roll < 0.58:
		for b: ManorBadge in v._hud.badges().badges():
			spots.append(b.rect.get_center())
	elif roll < 0.68:
		for e: ArmyMark in v._hud.armies().route_ends():
			spots.append(e.pos)
	elif roll < 0.75:
		for box: Map3DCourierBox in v._couriers.screen_rects().values():
			spots.append(box.rect.get_center())
	var on := Rect2(Vector2.ZERO, v.size)
	spots = spots.filter(func(p: Vector2) -> bool: return on.has_point(p))
	return origin + spots[__rng.randi() % spots.size()] if not spots.is_empty() else __anywhere(v)


func __anywhere(v: Map3DView) -> Vector2:
	var r := v.get_global_rect()
	return r.position + Vector2(__rng.randf(), __rng.randf()) * r.size


## A press and its release at `at`, through the window, so a panel over the map takes it as it would the player's.
func __press(at: Vector2, button: MouseButton, shift := false) -> void:
	__move(at, 0)
	var under := __root.get_viewport().gui_get_hovered_control()
	if under != null and String(under.name) in NEVER + [DEV_ROW]:
		return   # a panel stands over the map, and this row of it is not walked
	for down: bool in [true, false]:
		__button(at, button, down, shift)


func __drag(from: Vector2, to: Vector2, button: MouseButton, shift := false) -> void:
	__move(from, 0)
	__button(from, button, true, shift)
	for i in 4:
		__move(from.lerp(to, (i + 1) / 4.0), 1 << (button - 1), (to - from) / 4.0)
	__button(to, button, false, shift)


func __button(at: Vector2, button: MouseButton, down: bool, shift: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = down
	e.shift_pressed = shift
	e.position = at
	e.global_position = at
	__root.get_viewport().push_input(e, true)


func __move(at: Vector2, mask: int, by := Vector2.ZERO) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	e.relative = by
	e.button_mask = mask
	__root.get_viewport().push_input(e, true)


func __frames(n: int) -> void:
	for i in n:
		await __root.get_tree().process_frame
