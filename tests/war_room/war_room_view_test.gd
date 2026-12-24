extends GutTest
## A room's view laid with a sheet, and the input the view's tests share
## (tests/war_room/test_war_room_*.gd).
const SuiteData := preload("res://tests/suite_data.gd")
const ClearPiece := preload("res://tests/war_room/clear_piece.gd")

var repo: DataRepository
var state: GameState
var view: WarRoomView


func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 42)
	WarSheets.forget()
	view = load("res://scenes/war_room/war_room.tscn").instantiate()
	view.set_anchors_preset(Control.PRESET_TOP_LEFT)  # a sized view, not one stretched to its parent
	view.size = Vector2(1000, 600)
	add_child_autofree(view)
	view.bind(repo, func() -> GameState: return state, func() -> bool: return true)
	view.set_active(true)


## The sheet with the most towns inside it (the sheets are small: index 0 may
## hold none).
func _town_sheet() -> int:
	var best := 0
	var most := -1
	for s: Dictionary in WarSheets.series(repo):
		var n := 0
		for code: String in repo.burgs:
			var b: Dictionary = repo.burgs[code]
			if (s["rect"] as Rect2).grow(-(s["rect"] as Rect2).size.x * 0.15).has_point(Vector2(float(b["x"]), float(b["y"]))):
				n += 1
		if n > most:
			most = n
			best = int(s["index"])
	return best


func _click(at: Vector2) -> void:
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		view._gui_input(e)


func _press(at: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = at
	view._gui_input(e)


func _move(at: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	view._gui_input(e)


func _release(at: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = false
	e.position = at
	view._gui_input(e)


## A land piece of the laid sheet a click on its own drawn point takes up,
## with that point as `press` (tests/war_room/clear_piece.gd: the camp's
## spread moves pieces off their kernel points and may stand one's figures
## over another's base, whatever army_slot_spacing_m is).
func _first_land_piece() -> Dictionary:
	return ClearPiece.find(view, repo, state)


func _shift(e: InputEventWithModifiers) -> InputEventWithModifiers:
	e.shift_pressed = true
	return e


func _land_pieces() -> Array:
	return WarRoom.on_sheet(repo, state, view.sheet_index()).filter(func(q: Dictionary) -> bool: return not bool(q["naval"]))


## `n` land regiments stood out in the field side by side (no town's
## garrison), their sheet laid.
func _lay_with(n: int) -> bool:
	ArmySystem.ensure(repo, state)
	var codes: Array = []
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		if String(r.get("is_naval", "0")) != "1" and ArmyRoute.base_pace_km(repo, r) > 0:
			codes.append(String(r["regiment_code"]))
	if codes.size() < n:
		return false
	var base := ArmyRoute.position_of(repo, state, Units.row(repo, codes[0], state))
	var k := WarSheets.px_per_unit(repo)   # pack px a km
	for i in n:
		var m := ArmyRoute.pack_to_metres(repo, base + Vector2(7.0 * (i + 1), 4.0) * k)
		Regiment.edit_of(state, codes[i]).x_m = m.x
		Regiment.edit_of(state, codes[i]).y_m = m.y
	view.lay_sheet(WarSheets.sheet_of(repo, base + Vector2(7.0, 4.0) * k))
	return true


## A spot of open table well away from `away` (screen px): no piece, pennant,
## edge arrow or chart under it.
func _open_spot(away: Array) -> Vector2:
	var cam := view.get_node("%Camera") as Camera3D
	for y in range(int(view.size.y * 0.3), int(view.size.y * 0.8), 15):
		for x in range(int(view.size.x * 0.2), int(view.size.x * 0.8), 15):
			var q := Vector2(x, y)
			if view.pack_at(q).x < 0.0 or view.piece_under(q) != "" or away.any(func(w: Vector2) -> bool: return w.distance_to(q) < 70.0):
				continue
			if WarRoomWall.pick_arrow(view.get_node("%EdgeArrows"), cam, q, view.window_scale(), repo.bal("war_pick_px")) >= 0:
				continue
			if WarRoomWall.pick_chart(view.get_node("%IndexChart"), cam, repo, q * view.window_scale()) >= 0:
				continue
			return q
	return Vector2(-1, -1)


## A box round every land piece of the laid sheet, from a corner on open
## table: [want (codes), start, end] (screen px), [] when none fits.
func _box_corners() -> Array:
	var want: Array = []
	var box := Rect2()
	for q: Dictionary in _land_pieces():
		var at: Variant = view.screen_pos_of_px(q["at"])
		if at == null:
			continue
		box = Rect2(at, Vector2.ZERO) if want.is_empty() else box.expand(at)
		want.append(String(q["code"]))
	for g: float in [20.0, 35.0, 50.0, 70.0]:
		var bx := box.grow(g)
		var corners := [bx.position, Vector2(bx.end.x, bx.position.y), bx.end, Vector2(bx.position.x, bx.end.y)]
		for i in 4:
			var c: Vector2 = corners[i]
			if view.pack_at(c).x >= 0.0 and view.piece_under(c) == "" and view.plan_input().hint_at(c) == "":
				want.sort()
				return [want, c, corners[(i + 2) % 4]]
	return []


## A real left drag `from` -> `to` (Shift when asked), in eight steps.
func _drag(from: Vector2, to: Vector2, shift := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = from
	e.pressed = true
	e.shift_pressed = shift
	view._gui_input(e)
	for i in range(1, 9):
		var m := InputEventMouseMotion.new()
		m.position = from.lerp(to, float(i) / 8.0)
		m.relative = (to - from) / 8.0
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		m.shift_pressed = shift
		view._gui_input(m)
	var r := e.duplicate() as InputEventMouseButton
	r.pressed = false
	r.position = to
	view._gui_input(r)


func _key(code: Key, down: bool) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	return e


func _board_click(at: Vector2, jitter: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = at
	view._gui_input(press)
	if jitter != Vector2.ZERO:
		var m := InputEventMouseMotion.new()
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		m.position = at + jitter
		m.relative = jitter
		view._gui_input(m)
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	release.position = at + jitter
	view._gui_input(release)


func _hover(at: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	view._gui_input(e)


func _open_ground() -> Vector2:
	var r: Rect2 = WarSheets.series(repo)[0]["cell"]
	var at: Vector2 = view.screen_pos_of_px(r.get_center())
	if view.piece_under(at) != "":
		at += Vector2(40, 40)
	return at


func _first_land_piece_anywhere() -> Dictionary:
	for p: Dictionary in WarRoom.pieces(repo, state):
		if not bool(p["naval"]):
			return p
	return {}
