extends SessionTest
## A loaded reign has the matters it was saved with: the month's report and who
## has been heard on it are part of the save.


func _root() -> GameRoot:
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	return r


## A month closed with a matter for two ministers, and nothing else at the seal.
func _a_month_with_two_matters() -> Array[String]:
	session.run(&"start_campaign", [42])
	session.fixture(func(s: GameState) -> void:
		s.metrics["church_opinion"] = 30.0
		s.metrics["army_quality"] = 40.0)
	session.run(&"next_tick")
	if session.kernel.state.pending_event != null:
		session.run(&"apply_event_choice", [session.kernel.state.pending_event.choices[0].choice_id])
	session.fixture(func(s: GameState) -> void: s.debate = null)
	var waiting := _waiting()
	assert_gt(waiting.size(), 1, "two ministers have a matter")
	return waiting


func _waiting() -> Array[String]:
	return ConversationBeats.waiting(session.kernel.current_report, session.kernel.state, session.kernel.data)


func _orders() -> Array:
	var report := session.kernel.current_report
	if report == null:
		return []
	return report.suggestions.map(func(s: Dictionary) -> Array:
		return [s["seat"], (s["request"] as ActionRequest).to_dict(), s["pitch_key"]])


## Saves at the court, loads, and returns the seal of the loaded reign.
func _save_and_load() -> WaxSeal:
	assert_true(session.run(&"save_campaign", [session.save_path, 1]))
	session.run(&"restart")
	var r := _root()
	await wait_process_frames(2)
	await r.load_saved_reign()
	await wait_process_frames(2)
	return (r.current_screen as CourtScreen).council_handle() as WaxSeal


func test_a_loaded_reign_has_the_matters_it_was_saved_with() -> void:
	var waiting := _a_month_with_two_matters()
	var orders := _orders()
	assert_false(orders.is_empty(), "the council proposes something")
	var seal := await _save_and_load()
	assert_eq(seal.waiting_ids(), waiting, "both still wait")
	assert_eq(_orders(), orders, "with the same orders")
	var court := get_tree().root.find_children("*", "CourtScreen", true, false)[0] as CourtScreen
	assert_eq(court.suggestion_buttons().size(), orders.size(), "offered at the court as before")


func test_a_minister_heard_before_the_save_does_not_wait_after_it() -> void:
	var waiting := _a_month_with_two_matters()
	var r := _root()
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	(r.current_screen as CourtScreen).enter_court(null)
	await wait_process_frames(2)
	r.audience_with(waiting[0])
	await wait_process_frames(2)
	r.free()
	var seal := await _save_and_load()
	assert_eq(seal.waiting_ids(), waiting.slice(1), "the one heard stays heard")


func test_the_next_month_brings_its_own_matters_unheard() -> void:
	var waiting := _a_month_with_two_matters()
	session.run(&"mark_matters_heard", [waiting, true])
	assert_true(session.kernel.state.heard_all)
	session.run(&"next_tick")
	assert_false(session.kernel.state.heard_all)
	assert_eq(session.kernel.state.heard_ids, [] as Array[String])
