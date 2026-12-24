extends SessionTest
## The council's suggestions through a played reign: the real GameRoot, from the
## title, its events heard and answered by their buttons. What the court shows is
## what the kernel holds for the month.

const MONTHS := 3


func after_each() -> void:
	session.run(&"restart")


## The month's suggestions as the kernel made them, as the orders they carry.
func __made() -> Array:
	return __orders(session.kernel.current_report.suggestions)


func __orders(suggestions: Array) -> Array:
	return suggestions.map(func(s: Dictionary) -> Dictionary: return (s["request"] as ActionRequest).to_dict())


## The suggestions standing in the court's column.
func __shown(root: GameRoot) -> Array:
	var court := root.current_screen as CourtScreen
	var standing := court.suggestions_box.get_children().filter(func(b: Node) -> bool: return not b.is_queued_for_deletion())
	assert_eq(standing, court.suggestion_buttons(), "only this month's stand in the column")
	return __orders(standing.map(func(b: Node) -> Dictionary: return b.get_meta("suggestion")))


## Presses the talk's own buttons until the court is back: a page's or an event's
## first option, then "wave them on".
func __through_the_talk(root: GameRoot) -> void:
	for i in 80:
		var stage := root.current_screen as ConversationScene
		if stage == null:
			return
		if stage.continue_button().visible:
			stage.continue_button().pressed.emit()
		else:
			(stage.reply_buttons()[0] as Button).pressed.emit()
		await wait_process_frames(2)
	fail_test("the talk never ended")


## Hears the event that waits, as the player does: its presenter's miniature.
func __hear_the_matter(root: GameRoot) -> void:
	var presenter := ConversationBeats.event_presenter(session.kernel.state, session.kernel.data)
	((root.current_screen as CourtScreen).council_handle() as WaxSeal).councillor_chosen.emit(presenter)
	await wait_process_frames(2)
	assert_true(root.current_screen is ConversationScene, "the talk opens")
	await __through_the_talk(root)


## Days on the play clock until the month closes.
func __play_out_the_month(root: GameRoot) -> void:
	var month := session.kernel.state.tick
	for day in 60:
		if session.kernel.state.tick != month:
			break
		root.reports.reset()   # a letter opened over the map holds the clock
		session.clock.set_speed(1)
		root._process(8.0)
	assert_eq(session.kernel.state.tick, month + 1, "the month closed")
	session.clock.set_speed(0)
	await wait_process_frames(2)


func test_the_court_shows_each_months_suggestions_after_talks_and_settlements() -> void:
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	root.set_process(false)   # the days run when the test says
	await wait_process_frames(2)
	root.begin_new_reign()
	await wait_process_frames(3)
	await __through_the_talk(root)
	var events := 0
	for month in range(1, MONTHS + 1):
		assert_eq(session.kernel.state.tick, month)
		assert_gt(__made().size(), 0, "month %d: the council has something to suggest" % month)
		assert_eq(__shown(root), __made(), "month %d, as it opens" % month)
		if not session.kernel.state.pending_event.is_empty():
			events += 1
			await __hear_the_matter(root)
			assert_eq(__shown(root), __made(), "month %d, after a talk" % month)
		if month < MONTHS:
			await __play_out_the_month(root)
	assert_gt(events, 0, "a talk was held")


func test_a_suggestion_taken_stays_taken_until_the_month_closes() -> void:
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	root.set_process(false)
	await wait_process_frames(2)
	root.begin_new_reign()
	await wait_process_frames(3)
	await __through_the_talk(root)
	var court := root.current_screen as CourtScreen
	(court.suggestion_buttons()[0] as Button).pressed.emit()
	await wait_process_frames(2)
	assert_true((court.suggestion_buttons()[0] as Button).disabled, "taken")
	await __hear_the_matter(root)
	court = root.current_screen as CourtScreen
	assert_true((court.suggestion_buttons()[0] as Button).disabled, "still taken after a talk")
	assert_false((court.suggestion_buttons()[1] as Button).disabled, "the other still stands")
	await __play_out_the_month(root)
	for b: Button in court.suggestion_buttons():
		assert_false(b.disabled, "a new month's are all open")
