extends "res://tests/ui/war_room_court.gd"
## Leaving the WAR ROOM with drafts on the table: every door asks first.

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
		"Quit to Desktop": func(r: GameRoot) -> void: r.tools.leave_war_room(func() -> void: pass),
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
	r._switch_to(GameShell.State.COURT)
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
	r.tools.open_missive_over_war_room(id)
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
	r.tools.on_missive_show({"kind": "ledger", "code": "supply_line"})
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
	r._switch_to(GameShell.State.COURT)   # an event takes the screen
	await wait_seconds(3.0)
	assert_false(scroll.sealing())
	assert_true(WarDrafts.any(session.kernel.state), "kept, not sent behind the player's back")
