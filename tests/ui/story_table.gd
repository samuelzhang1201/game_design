extends SessionTest
## What the tests of the main story's events share: a real GameRoot, and a player's own clicks on it.

const SuiteData := preload("res://tests/suite_data.gd")

var root: GameRoot
## GUT's own window is a CanvasLayer over the game: it would take the clicks, so it steps aside.
var _gut_layer: CanvasLayer


func before_each() -> void:
	_gut_layer = get_tree().root.find_child("GutLayer", true, false) as CanvasLayer
	if _gut_layer != null:
		_gut_layer.visible = false


func after_each() -> void:
	if _gut_layer != null:
		_gut_layer.visible = true
	session.pump_on_send = true
	session.clock.set_speed(0)
	session.run(&"restart")


func _open_game() -> void:
	root = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	session.pump_on_send = false   # the queue's own timing: a command is answered on a later frame


## A real left click in the middle of `control`.
func _click(control: Control) -> void:
	var at := control.get_global_transform_with_canvas() * (control.size * 0.5)
	assert_true(root.get_viewport_rect().has_point(at), "%s is on the screen, at %s" % [control.name, at])
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		e.global_position = at
		root.get_viewport().push_input(e, true)
		await get_tree().process_frame   # GUT's own wait is told in the log and polled at 60 a second


func _press(code: Key) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.pressed = pressed
		root.get_viewport().push_input(e)


## The talk, null on the court.
func _stage() -> ConversationScene:
	return root.current_screen as ConversationScene


## The event on the talk sheet, "" for none.
func _on_sheet() -> String:
	var matter: ConversationBeats.OfEvent = _stage().current_beat() as ConversationBeats.OfEvent if _stage() != null else null
	return matter.event.event_id if matter != null else ""


## The first answer on the sheet, clicked once it has surfaced.
func _answer() -> void:
	var first := _stage().reply_buttons()[0] as Button
	await wait_until(func() -> bool: return ConversationScene.surfaced(first), 5.0)
	await _click(first)
	await wait_process_frames(2)
