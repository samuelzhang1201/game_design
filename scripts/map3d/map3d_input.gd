class_name Map3DInput
extends RefCounted
## The 3D map's pointer and keys. A left drag on open map draws the selection
## box (Shift + left drag adds to the selection), a right drag pans, a middle
## drag turns, the wheel and a trackpad pinch zoom about the pointer, a
## two-finger drag pans, WASD / arrows pan. A left click selects, a Shift +
## left click toggles a unit; a right click opens the order menu or the spy
## offer. A press on the compass eases north.
## handle() returns true when the view takes the event (it then calls accept_event()).

## A press and release further apart than this is a drag.
const CLICK_SLOP := 10.0

## The control the events land on (its size sets the key pan's speed), and
## the order being aimed (a press then draws no box).
var area: Control
var aim: Map3DAim
var rig: Map3DCameraRig
var repo: DataRepository
var selection: Map3DSelection
var picker: Map3DPicker
var hud: Map3DHud
var duel_show: Map3DDuelShow  ## the champions' duel (the units layer's): while it plays, a left click is its
var rite_show: Map3DRiteShow  ## the king's rite, likewise
var _press_pos := Vector2.ZERO
var _dragging := false
var _press_on_hud := false
## A left press is down that may draw the box (not while an order aims).
var _boxing := false
var _rpress_pos := Vector2.ZERO
## Whether the right button has panned the view since it went down (a drag, not a click).
var _rdragged := false
## A planned march's line, bent by a left drag while its confirm stands.
var route := Map3DRouteEdit.new()


func bind(p_area: Control, p_aim: Map3DAim, p_rig: Map3DCameraRig, p_repo: DataRepository,
		p_selection: Map3DSelection, p_picker: Map3DPicker, p_hud: Map3DHud, p_units: Map3DLayerUnits,
		p_game: Map3DGameView) -> void:
	area = p_area
	aim = p_aim
	rig = p_rig
	repo = p_repo
	selection = p_selection
	picker = p_picker
	hud = p_hud
	duel_show = p_units.duel_show if p_units != null else null
	rite_show = p_units.rite_show if p_units != null else null
	route.bind(p_aim, p_units, p_rig, p_game)


## Takes one event; true when the view takes it. Its camera moves are told to
## the listeners once a frame (Map3DCameraRig.hold_moved, flushed by the rig's
## step) — a trackpad sends several gestures a frame; a click
## is picked against what they placed, so they hear first.
func handle(event: InputEvent) -> bool:
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index not in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN,
			MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
		rig.flush()
	rig.hold_moved = true
	var took := _take(event)
	rig.hold_moved = false
	return took


func _take(event: InputEvent) -> bool:
	if event is InputEventMagnifyGesture:
		var mg := event as InputEventMagnifyGesture
		var gain := repo.bal("map3d_pinch_zoom_gain")
		rig.zoom_at(mg.position, rig.cam.distance / maxf(1.0 + (mg.factor - 1.0) * gain, 0.01))
		return true
	if event is InputEventPanGesture:
		rig.pan_by(-(event as InputEventPanGesture).delta * repo.bal("map3d_pan_gesture_px"))
		return true
	if event is InputEventMouseButton:
		return _button(event as InputEventMouseButton)
	if event is InputEventMouseMotion:
		return _motion(event as InputEventMouseMotion)
	return false


func _button(mb: InputEventMouseButton) -> bool:
	if mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var steps := -1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1
		rig.zoom_at(mb.position, rig.cam.distance * pow(repo.bal("map3d_zoom_factor"), steps))
		return true
	if mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed and (duel_show != null and duel_show.take_click(mb) or rite_show != null and rite_show.take_click(mb)):
			_press_on_hud = true  # a click that ends a show before a battle is the show's, its release too
			return true
		if mb.pressed and hud.compass_rect().has_point(mb.position):
			rig.start_north()
			_press_on_hud = true
			# in step with an ordinary press: a stale press point would let a
			# press-and-move on the compass pan from an old spot
			_press_pos = mb.position
			_dragging = false
			return true
		if not mb.pressed and _press_on_hud:
			_press_on_hud = false
			return true
		if mb.pressed and route.press(mb.position):
			return true   # a press on the planned route takes a waypoint, no pan
		if not mb.pressed and route.bending():
			route.release()
			return true
		if mb.pressed:
			_press_pos = mb.position
			_dragging = false
			# an aimed order's click is its destination: no box while it aims
			_boxing = not aim.aiming
			return true
		selection.box_rect = Rect2()
		if _dragging and _boxing:
			selection.select_box(Rect2(_press_pos, Vector2.ZERO).expand(mb.position), mb.shift_pressed)
		elif not _dragging:
			if mb.shift_pressed and not aim.aiming:
				selection.toggle_at(mb.position)
			else:
				selection.select_at(mb.position)
		_boxing = false
		_dragging = false
		return true
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		if mb.pressed:
			_rpress_pos = mb.position
			_rdragged = false
		elif not _rdragged:
			# A right CLICK, never a turn: the order menu of the regiment under
			# it, or an offer to send a spy
			# there when the ground was hit instead; only a click on the sky
			# still falls through untouched.
			if selection.right_click(mb.position):
				return true
	return false


func _motion(mm: InputEventMouseMotion) -> bool:
	if mm.button_mask == 0:
		picker.request(mm.position)
	else:
		picker.clear_hover()
	if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
		if _press_on_hud:
			return true
		if route.bending():
			route.drag(mm.position)
			return true
		if not _dragging and _press_pos.distance_to(mm.position) > CLICK_SLOP:
			_dragging = true
		if _dragging and _boxing:
			selection.box_add = mm.shift_pressed
			selection.box_rect = Rect2(_press_pos, Vector2.ZERO).expand(mm.position)
		return true
	if mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		if not _rdragged and _rpress_pos.distance_to(mm.position) > CLICK_SLOP:
			_rdragged = true
			rig.pan_by(mm.position - _rpress_pos)   # the ground catches up with the pointer
		elif _rdragged:
			rig.pan_by(mm.relative)
		return true
	if mm.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
		rig.turn_by(mm.relative.x)
		return true
	return false


## WASD / arrows move the VIEW, so the ground moves the other way from a
## drag; true when it moved (the hover re-picks under a still pointer).
func key_pan(delta: float) -> bool:
	if rig == null:
		return false
	var dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dir.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dir.y += 1.0
	if dir == Vector2.ZERO:
		return false
	rig.pan_by(-dir.normalized() * area.size.y * repo.bal("map3d_key_pan_screens_per_s") * delta)
	return true
