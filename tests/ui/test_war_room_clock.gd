extends "res://tests/ui/war_room_court.gd"
## The clock in the WAR ROOM: held while the room stands, let go when it is left.

## The clock is stopped while the WAR ROOM is open, until the orders are given and the room is left.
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
			r.tools.open_missive_over_war_room(id)
			r.missive_screen().show_requested.emit(MissiveLog.find(session.kernel.state, id)["subject"]),
		"an event's switch": func(r: GameRoot) -> void: r._switch_to(GameShell.State.COURT),
		"Quit's door": func(r: GameRoot) -> void: r.tools.leave_war_room(func() -> void: pass),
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
	r.tools.open_missive_over_war_room(id)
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
