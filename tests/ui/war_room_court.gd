extends SessionTest
## The court a war-room screen test opens the room from, and the input the
## room's tests share (tests/ui/test_war_room_*.gd).
const ClearPiece := preload("res://tests/war_room/clear_piece.gd")

## The court on a fresh reign, as Start Game begins it but without the
## opening narration's screen, which no test here needs.
func _court() -> GameRoot:
	session.run(&"start_campaign", [44])   # the seed Start Game begins
	session.run(&"next_tick")
	# the opening event waits on the table and holds the clock:
	# answer it, so these tests measure the room's own hold
	if not session.kernel.state.pending_event.is_empty():
		session.run(&"apply_event_choice", [String(session.kernel.state.pending_event["choices"][0]["choice_id"])])
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	return r


## Run the roll-up's seconds at once, as the clock would over time.
func _roll(view: WarRoomView) -> void:
	view._process(10.0)


func _real_press(view: WarRoomView, at: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = at
	view._gui_input(e)


## A land piece of the sheet a click on its own drawn point takes up, with
## that point as `press` and the pack point it stands on as `drawn`
## (tests/war_room/clear_piece.gd: the camp's spread moves pieces off their
## kernel points, whatever army_slot_spacing_m is).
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


func _room_with_a_draft() -> GameRoot:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(2)
	var code := String(_land_piece(r.war_room_screen())["code"])
	session.run(&"plant_draft", [code, WarDraft.march(session.kernel.data, ArmyRoute.position_of(session.kernel.data, session.kernel.state,
		Units.row(session.kernel.data, code, session.kernel.state)) + Vector2(10, 0))])
	return r


func _prompt(r: GameRoot) -> WarLeavePrompt:
	return r.war_room_screen().get_node("%LeavePrompt") as WarLeavePrompt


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


func _open_room() -> WarRoomScreen:
	var r: GameRoot = await _court()
	r.bottom_bar().button("WAR ROOM").pressed.emit()
	await wait_process_frames(3)
	return r.war_room_screen()
