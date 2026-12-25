extends SessionTest

var _kept: Dictionary = {}


func before_each() -> void:
	session.run(&"start_campaign", [42])
	_kept = {}
	for key in ["missive_seal_s", "missive_fly_s"]:
		_kept[key] = session.kernel.data.balance[key]
	session.kernel.data.balance["missive_seal_s"] = 0.05
	session.kernel.data.balance["missive_fly_s"] = 0.05


## The flight timings are put back for every later file.
func after_each() -> void:
	for key: String in _kept:
		session.kernel.data.balance[key] = _kept[key]
	session.clock.set_speed(0)


func _root() -> GameRoot:
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	return r


## Every envelope has landed and freed itself (a flight is a tween of
## missive_seal_s + missive_fly_s, real time, so frames are not the measure).
func _flown(r: GameRoot) -> bool:
	return r.get_children().all(func(c: Node) -> bool: return not c is EnvelopeFlight)


func _spy_letter() -> int:
	return session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, Missive.new("spy", "credible", 3,
		MapTarget.point(Vector2(500, 300)), "Spy report — X",
		[Missive.Span.new("people", "People", 2800, 3200)])))


func test_an_envelope_lands_on_the_tab() -> void:
	var r: GameRoot = await _root()
	var tab := r.bottom_bar().button("MISSIVE")
	var f := EnvelopeFlight.fly(r, Rect2(400, 300, 300, 200), tab.get_global_rect(), true, session.kernel.data)
	# a flag, not watch_signals: at the test's 0.05 s timings one slow frame
	# lets the flight land AND free itself before the awaiter resumes, and a
	# freed object cannot be asked what it emitted
	var landed := [false]
	f.landed.connect(func() -> void: landed[0] = true)
	await wait_until(func() -> bool: return landed[0], 2.0)
	assert_true(landed[0], "the envelope lands on the tab")


func test_a_spy_report_stops_the_clock_and_opens_the_dialog() -> void:
	var r: GameRoot = await _root()
	session.clock.set_speed(1)
	var id := _spy_letter()
	r.reports.on_new_missives([id])
	assert_eq(session.clock.speed, 0, "the clock stopped")
	assert_true(r.report_popup().visible)
	assert_true(MissiveLog.find(session.kernel.state, id).seen,
		"a report opened in its dialog is seen (2026-10-10)")
	var before := MissiveLog.unseen(session.kernel.state)
	var receipt: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, Missive.new("receipt", "truth", 3,
		MapTarget.point(Vector2(500, 300)), "Receipt", [])))
	assert_gt(receipt, id)
	r.report_popup().seal_button().pressed.emit()
	await wait_until(func() -> bool: return _flown(r), 2.0)
	assert_false(r.report_popup().visible)
	assert_eq(session.clock.speed, 0, "nothing restarts the clock")
	# Seal ends with the tab's count redrawn — the unseen
	# receipt alone, never the report just read.
	assert_eq(r.bottom_bar().badge("MISSIVE"), before + 1)
	assert_eq(r.bottom_bar().button("MISSIVE").text, "MISSIVE (%d)" % (before + 1),
		"the tab's label carries the count")


## The dialog is "centred over the map
## panel", not the window — with the fixed left column always on, the map
## panel's own centre sits well right of the window's, so a window-centred
## dialog does not sit over it. Checked on the court screen; conversation_scene
## exposes the same map_panel(), and GameRoot reads neither by name.
func test_the_report_dialog_centres_on_the_map_panel_not_the_window() -> void:
	var r: GameRoot = await _root()
	var id := _spy_letter()
	r.reports.on_new_missives([id])
	await wait_process_frames(1)
	assert_true(r.report_popup().visible)
	var map_rect: Rect2 = r.current_screen.map_panel().get_global_rect()
	var win_rect: Rect2 = r.report_popup().find_child("Window", true, false).get_global_rect()
	assert_almost_eq(win_rect.get_center().x, map_rect.get_center().x, 1.0,
		"the dialog centres on the map panel's x, not the window's")
	assert_almost_eq(win_rect.get_center().y, map_rect.get_center().y, 1.0,
		"the dialog centres on the map panel's y, not the window's")


func test_two_spy_reports_in_one_frame_open_in_turn() -> void:
	var r: GameRoot = await _root()
	var a := _spy_letter()
	var b := _spy_letter()
	r.reports.on_new_missives([a, b])
	assert_eq(r.reports.pending, [b])
	r.report_popup().seal_button().pressed.emit()
	await wait_until(func() -> bool: return r.report_popup().visible, 2.0)
	assert_true(r.report_popup().visible, "the second opens after the first is sealed")
	assert_eq(r.reports.pending, [])


func test_a_receipt_flies_without_stopping_the_clock() -> void:
	var r: GameRoot = await _root()
	session.clock.set_speed(1)
	var id: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, Missive.new("receipt", "credible", 3,
		MapTarget.regiment("x").placed(Vector2(500, 300)), "Receipt — X", [])))
	r.reports.on_new_missives([id])
	assert_eq(session.clock.speed, 1)
	assert_false(r.report_popup().visible)
	session.clock.set_speed(0)


func _menu_btn(r: GameRoot, node_name: String) -> Button:
	return r.pause_menu().find_child(node_name, true, false)


## A spy report open (and a second waiting) when the player
## restarts from the pause menu must not crash, and must leave nothing
## behind to reopen or misfire once session.kernel.state is gone. The
## restart hotkey (R) routes
## through restart_reign() like the pause menu's own button.
func test_a_restart_mid_report_clears_the_queue_without_crashing() -> void:
	var r: GameRoot = await _root()
	var a := _spy_letter()
	var b := _spy_letter()
	r.reports.on_new_missives([a, b])
	assert_true(r.report_popup().visible)
	assert_eq(r.reports.pending, [b])
	session.menu_requested.emit()
	_menu_btn(r, "Restart").pressed.emit()
	await wait_process_frames(2)
	assert_null(session.kernel.state, "the realm is gone")
	assert_false(r.report_popup().visible, "the stale dialog is hidden by the reset")
	assert_eq(r.reports.pending, [], "the queue is cleared")
	# Sealing the now-stale, already-hidden dialog must be harmless.
	r.report_popup().seal_button().pressed.emit()
	await wait_until(func() -> bool: return _flown(r), 2.0)
	assert_false(r.report_popup().visible)
	assert_eq(r.reports.pending, [])
	# The hotkey, on a fresh reign.
	session.run(&"start_campaign", [42])
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	r.reports.on_new_missives([_spy_letter(), _spy_letter()])
	assert_true(r.report_popup().visible)
	assert_eq(r.reports.pending.size(), 1)
	var key := InputEventKey.new()
	key.keycode = KEY_R
	key.pressed = true
	r._unhandled_input(key)
	await wait_process_frames(2)
	assert_null(session.kernel.state, "the restart hotkey still restarts")
	assert_false(r.report_popup().visible, "and clears the report dialog too")
	assert_eq(r.reports.pending, [])


## The same through Load Game — the loaded (earlier-saved)
## state never had the letters queued after the save, so their ids are
## genuinely stale, not just discarded.
func test_a_load_mid_report_discards_a_stale_id_without_crashing() -> void:
	var r: GameRoot = await _root()
	session.run(&"save_campaign", [session.save_path, session.clock.resume_speed])
	var a := _spy_letter()
	var b := _spy_letter()
	r.reports.on_new_missives([a, b])
	assert_true(r.report_popup().visible)
	assert_eq(r.reports.pending, [b])
	session.menu_requested.emit()
	_menu_btn(r, "LoadGame").pressed.emit()
	await wait_process_frames(2)
	assert_null(MissiveLog.find(session.kernel.state, b), "the loaded realm never had this letter")
	assert_false(r.report_popup().visible)
	assert_eq(r.reports.pending, [])
	r.report_popup().seal_button().pressed.emit()
	await wait_until(func() -> bool: return _flown(r), 2.0)
	assert_false(r.report_popup().visible)
	assert_eq(r.reports.pending, [])


## on_new_missives can open a report and, in the very same
## stepped day, a pending event can still switch to CONVERSATION — an
## actively-open report must survive that (nothing is left in
## ShellReports.pending to reopen it if it were hidden), staying stacked above
## the new screen; only a switch to MENU forces it shut (a reset already ran,
## or the campaign is being left outright).
func test_the_popup_survives_a_switch_to_conversation_but_not_to_menu() -> void:
	var r: GameRoot = await _root()
	var id := _spy_letter()
	r.reports.on_new_missives([id])
	assert_true(r.report_popup().visible)
	r._switch_to(GameShell.State.CONVERSATION)
	assert_true(r.report_popup().visible, "an open report survives a switch to CONVERSATION")
	assert_true(r.report_popup().get_index() > r.current_screen.get_index(),
		"the popup stays stacked above the new screen")
	r._switch_to(GameShell.State.MENU)
	assert_false(r.report_popup().visible, "MENU always closes it")


## Play pressed while a sealed report flies to the tab
## and another waits must bank no time — the next report stops the clock
## again, and no burst of days follows its Seal. The loop is driven through
## GameRoot._process itself, the way a frame runs it. A spy's report that
## stops the clock mid-step leaves no time banked either.
func test_no_days_bank_behind_a_waiting_report() -> void:
	var r: GameRoot = await _root()
	var a := _spy_letter()
	var b := _spy_letter()
	session.clock.set_speed(1)
	r.play_clock().set_banked(3.0)
	r.reports.on_new_missives([a, b])
	assert_eq(session.clock.speed, 0)
	assert_eq(r.play_clock().banked(), 0.0, "a report puts the day back to its dawn")
	var day0 := session.kernel.state.absolute_day()
	r.report_popup().seal_button().pressed.emit()   # a flies; b waits
	assert_false(r.report_popup().visible)
	session.clock.set_speed(1)                          # play, mid-flight
	r._process(session.kernel.data.bal("time_day_seconds") * 20.0)   # a long frame
	assert_eq(session.kernel.state.absolute_day(), day0, "no day runs past a waiting report")
	assert_eq(r.play_clock().banked(), 0.0, "and no time banks behind it")
	await wait_until(func() -> bool: return r.report_popup().visible, 2.0)
	assert_true(r.report_popup().visible, "b opens")
	assert_eq(session.clock.speed, 0, "and stops the clock again")
	r.report_popup().seal_button().pressed.emit()
	await wait_until(func() -> bool: return _flown(r), 2.0)
	session.clock.set_speed(1)
	r._process(0.0)
	assert_eq(session.kernel.state.absolute_day(), day0, "no burst of days after the Seal")


## The news bar says when the steward's report is in.
func test_the_news_bar_says_the_stewards_report_is_in() -> void:
	var r: GameRoot = await _root()
	var id: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, MissiveWriter.monthly(session.kernel.data, st, 3)))
	watch_signals(session)
	r.reports.on_new_missives([id])
	var title: Dictionary = MissiveLog.find(session.kernel.state, id).title
	var said: Dictionary = get_signal_parameters(session, "news_published")[0]
	assert_eq(Words.text(session.kernel.data, session.kernel.state, said),
		"The steward's report for %s is in." % Words.text(session.kernel.data, session.kernel.state, title).get_slice(" — ", 1))


func test_the_news_bar_says_that_the_enemy_is_in_the_realm() -> void:
	var r: GameRoot = await _root()
	session.clock.set_speed(2)
	var id: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st,
		MissiveWriter.border_crossed(session.kernel.data, st, "foray", Vector2i(1000000, 1000000))))
	watch_signals(session)
	r.reports.on_new_missives([id])
	assert_eq(get_signal_parameters(session, "news_published")[0], MissiveLog.find(session.kernel.state, id).title)
	assert_eq(session.clock.speed, 2, "and the clock runs on")


## A battle's result as the king holds it, and its letter of `kind`; the letter's id.
func _battle_letter(kind: String, battle_id: int, outcome := {"why": "rout_defender", "winner": "att"}) -> int:
	return session.fixture(func(st: GameState) -> Variant:
		var details := {"battle_id": battle_id, "place": "The ford", "start_day": 0, "end_day": 1, "duration_days": 2,
			"personnel": {"own": {"participants": 600, "fit": 430, "wounded": 70, "dead": 40, "captured": 60, "released": 0, "fled": 0},
				"enemy": {"dead": {"lo": 20, "hi": 40}, "wounded": {"lo": 0, "hi": 0}, "captured": 5, "brought": 750, "fled": 500}},
			"participants": [{"side": "att", "code": "x", "label": "First Foot", "commander": "A", "joined_day": 0}],
			"outcome": outcome}
		var told := KingReport.from_dict({"battle_id": battle_id, "day": 1, "details": details})
		BattleEvents.receive_report(st, told)
		var letter := Missive.new(kind, "truth", 1, MapTarget.point(Vector2(500, 300)), "The ford", [])
		letter.battle = Missive.Fought.of_report(told)
		return MissiveLog.add(session.kernel.data, st, letter))


func test_the_end_of_an_attended_battle_opens_its_one_result() -> void:
	var r: GameRoot = await _root()
	session.clock.set_speed(1)
	var id := _battle_letter("battle", 7)
	r.reports.on_new_missives([id])
	var panel := r.battles.report_panel
	assert_true(panel.visible)
	assert_false(r.report_popup().visible, "one window, not two")
	assert_eq(session.clock.speed, 0, "the clock stopped")
	session.clock.set_speed(1)
	assert_eq(session.clock.speed, 0, "and is held while the result stands")
	assert_eq(panel.get_node("%Verdict").text, "We hold the field.")
	assert_eq(panel.get_node("%OwnDead").text, "40")
	assert_eq(panel.get_node("%FoeDead").text, "≈ 20–40")
	assert_eq(panel.get_node("%FoeFled").text, "≈ 500")
	assert_eq(panel.get_node("%FoeCaptured").text, "5")
	var esc := InputEventAction.new()
	esc.action = "ui_cancel"
	esc.pressed = true
	get_viewport().push_input(esc)
	await wait_until(func() -> bool: return _flown(r), 2.0)
	assert_false(panel.visible, "Esc closes the result")
	assert_false(r._pause_menu.visible, "and not over to the pause menu")
	assert_eq(session.clock.speed, 0, "nothing restarts the clock")
	assert_false(session.clock.is_holding("battle_result"))


## The parley window has said what was agreed; a result of a field nobody fought on would say nothing.
func test_a_field_left_on_the_envoys_terms_opens_no_result() -> void:
	var r: GameRoot = await _root()
	r.reports.on_new_missives([_battle_letter("battle", 7, {"why": "truce", "winner": ""})])
	assert_true(r.battles.report_panel == null or not r.battles.report_panel.visible)
	assert_true(r.reports.none_waiting(), "the days go on")


func test_two_battles_and_a_spy_open_one_after_the_other() -> void:
	var r: GameRoot = await _root()
	var ids: Array = [_battle_letter("battle", 7), _spy_letter(), _battle_letter("battle", 8)]
	r.reports.on_new_missives(ids)
	assert_eq(r.reports.pending, [ids[1], ids[2]])
	r.battles.report_panel.get_node("%Close").pressed.emit()
	await wait_until(func() -> bool: return r.report_popup().visible, 2.0)
	assert_false(r.battles.report_panel.visible)
	r.report_popup().seal_button().pressed.emit()
	await wait_until(func() -> bool: return r.battles.report_panel.visible, 2.0)
	assert_true(r.battles.report_panel.visible)
	assert_false(r.reports.none_waiting(), "time waits for the last of them")


## A distant battle's end comes by courier: its letter flies in like any other, and opens the result.
func test_a_distant_battles_result_opens_from_its_letter() -> void:
	var r: GameRoot = await _root()
	session.clock.set_speed(1)
	var id := _battle_letter("king_report", 9)
	r.reports.on_new_missives([id])
	assert_eq(session.clock.speed, 1, "no interruption")
	assert_true(r.battles.report_panel == null or not r.battles.report_panel.visible)
	session.clock.set_speed(0)
	await wait_until(func() -> bool: return _flown(r), 2.0)
	r.missive_screen().result_requested.emit(9)
	assert_true(r.battles.report_panel.visible)
	assert_false(session.clock.is_holding("battle_result"), "a window the player opened holds nothing")
	_battle_letter("king_report", 10)
	r.battles.report_panel.get_node("%Account").button_pressed = true
	r.battles.refresh_panel()
	assert_eq(r.battles.report_panel.battle_id(), 9, "a refresh keeps the battle it was opened for")
	assert_true(r.battles.report_panel.get_node("%Scroll").visible, "and the account unfolded")
	r.battles.report_panel.get_node("%Close").pressed.emit()
	assert_true(_flown(r), "its letter lies on the desk already")
	r.battles.open_reports()
	assert_eq(r.battles.report_panel.get_node("%Report").selected, 1, "the menu of them all opens on the last")
