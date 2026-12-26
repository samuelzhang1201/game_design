extends "res://tests/ui/story_table.gd"
## An event of the main story opens the talk by itself and holds the clock until it is answered
## (ShellDay.bring_story, GAME_RULES.md "Time"). tests/simulation/test_story_opens_itself.gd plays
## the whole chapter so; tests/kernel/test_event_system.gd holds what the kernel does with an
## ambient event in the story's way.

const STORY := "c0_08"
const BEHIND := "c0_09"
const AMBIENT := "ev_01"


## The court on the last day of a month with nothing on the table, `due` to come as it closes, the
## clock running at 4x by a click on its button.
func __month_end(due := STORY) -> void:
	session.run(&"start_campaign", [42])
	session.run(&"next_tick")
	session.fixture(func(s: GameState) -> void:
		s.pending_event = null
		s.day = Calendar.DAYS_PER_TICK
		EventState.edit_of(s).scheduled.assign([EventState.Beat.new(due, 1)] if due != "" else []))
	await _open_game()
	root._switch_to(GameShell.State.COURT)
	(root.current_screen as CourtScreen).enter_court(null)
	await wait_process_frames(2)
	session.kernel.data.balance["time_day_seconds"] = 0.2
	session.kernel.data.balance["event_base_chance"] = 0.0
	session.kernel.data.balance["event_pity_ticks"] = 1000.0


func after_each() -> void:
	super()
	session.use_data(SuiteData.loaded())
	session.kernel.data.balance["map3d_default"] = 0.0


func __run() -> void:
	await _click(root.reign_screen().top_bar().clock_button(4))   # the month may close within the click


func __wait_for(event_id: String) -> bool:
	return await wait_until(func() -> bool: return _on_sheet() == event_id, 10.0)


func __month_closed() -> bool:
	return await wait_until(func() -> bool: return session.kernel.state.pending_event != null, 10.0)


func test_it_opens_by_itself_and_the_clock_stands_until_the_answer() -> void:
	await __month_end()
	await __run()
	assert_true(await __wait_for(STORY), "nobody clicked")
	assert_gt(_stage().reply_buttons().size(), 1)
	var day := session.kernel.state.absolute_day()
	assert_eq(day, 31, "no day ran past the month's end")
	assert_eq(session.clock.speed, 0)
	_press(KEY_SPACE)
	await _click(root.reign_screen().top_bar().clock_button(4))
	await wait_process_frames(20)
	assert_eq([session.clock.speed, session.kernel.state.absolute_day()], [0, day], "nothing starts it")
	await _answer()
	assert_null(session.kernel.state.pending_event)
	assert_eq(session.clock.speed, 4, "it goes on as it was")
	assert_true(await wait_until(func() -> bool: return session.kernel.state.absolute_day() > day, 10.0))


## In the game a day's end is spread over frames: the story waits for the last of them, which brings
## the day's letters.
func test_it_opens_only_once_the_day_has_ended() -> void:
	await __month_end()
	session.kernel.data.balance["frame_share_ms"] = 6.0
	session.frame_share.steps_a_frame = 1
	await __run()
	var settled := 0
	for i in 5000:
		await wait_process_frames(1)
		if _stage() != null:
			break
		settled += int(session.clock.settling)
	assert_gt(settled, 5, "the day took several frames")
	assert_false(session.clock.settling)
	assert_true(await __wait_for(STORY))
	await _answer()
	assert_eq(session.clock.speed, 4)


func test_the_first_one_opens_behind_the_narration_and_a_stopped_clock_stays_stopped() -> void:
	await _open_game()
	await root.begin_new_reign()
	while _stage() != null and _stage().current_beat() is OpeningNarration.Page:
		assert_ne(_on_sheet(), "c0_01")
		await _answer()
	assert_true(await wait_until(func() -> bool:
		if root.cards.stands():
			_press(KEY_SPACE)
		return _on_sheet() == "c0_01", 10.0))
	await _answer()
	assert_eq(session.clock.speed, 0, "nobody had started it")
	assert_false(session.clock.held, "the player may")


func test_a_save_made_while_one_waits_opens_to_it_again() -> void:
	await __month_end()
	await __run()
	assert_true(await __wait_for(STORY))
	assert_true(await session.ask(&"save_campaign", [session.save_path, 4]))
	root.restart_reign()
	await wait_process_frames(5)
	assert_eq(root.state, GameShell.State.MENU)
	assert_false(session.clock.held)
	await root.load_saved_reign()
	assert_true(await __wait_for(STORY))
	await _answer()
	assert_null(session.kernel.state.pending_event)
	assert_eq(session.clock.speed, 0, "a loaded reign stands until the player starts it")


func test_it_waits_for_what_covers_the_screen() -> void:
	await __month_end()
	await __run()
	root._on_bottom_tab("MISSIVE")
	assert_true(await __month_closed())
	await wait_process_frames(10)
	assert_eq(root.state, GameShell.State.COURT, "not over the letters")
	assert_true(session.clock.is_holding(ShellDay.STORY), "and the clock stands")
	root._on_bottom_tab("LEDGER")
	await wait_process_frames(10)
	assert_eq(root.state, GameShell.State.COURT, "nor over the LEDGER")
	root._on_bottom_tab("LEDGER")
	root.toggle_pause_menu()
	await wait_process_frames(10)
	assert_eq(root.state, GameShell.State.COURT, "nor under the menu")
	root.toggle_pause_menu()
	assert_true(await __wait_for(STORY), "as soon as they are shut")


func test_it_waits_for_a_report_and_leaves_the_clock_as_the_report_did() -> void:
	await __month_end()
	session.fixture(func(s: GameState) -> void:
		s.pending_event = session.kernel.engine.events._fire(STORY, s)
		MissiveLog.add(session.kernel.data, s, Missive.new("spy", "credible", 1, MapTarget.point(Vector2(500, 300)),
			"Spy report", [Missive.Span.new("people", "People", 2800, 3200)])))
	root.reports.on_new_missives([session.kernel.state.next_missive_id])
	await wait_process_frames(10)
	assert_true(root.report_popup().visible)
	assert_eq(root.state, GameShell.State.COURT)
	await _click(root.report_popup().find_child("Seal", true, false) as Button)
	assert_true(await __wait_for(STORY))


func test_it_waits_for_an_order_being_written() -> void:
	await __month_end()
	await __run()
	var court := root.current_screen as CourtScreen
	court.ask_about("Raise the levies")
	assert_true(court.is_occupied())
	assert_true(await __month_closed())
	await wait_process_frames(10)
	assert_eq(root.state, GameShell.State.COURT)
	assert_eq(court.free_text.text, "Raise the levies")
	court.free_text.text_submitted.emit(court.free_text.text)
	assert_true(await wait_until(func() -> bool: return court.free_text.editable, 5.0))
	await wait_process_frames(10)
	assert_eq(root.current_screen, court, "the reply stands to be read")
	assert_true(session.clock.held)
	session.kernel.data.balance["ui_answer_read_s"] = 0.0
	assert_true(await __wait_for(STORY))


func test_it_waits_for_words_being_written_on_the_talk_sheet() -> void:
	await __month_end()
	root.audience_with(String(session.kernel.state.council["marshal"]))
	assert_true(await wait_until(func() -> bool: return _stage() != null and _stage().current_beat() is ConversationBeats.OfMinister, 5.0))
	_stage().ask_about("Where is the enemy?")
	session.clock.set_speed(4)
	assert_true(await __month_closed())
	await wait_process_frames(10)
	assert_true(_stage().current_beat() is ConversationBeats.OfMinister)
	assert_eq(_stage().text_box().text, "Where is the enemy?")
	_stage().text_box().clear()
	assert_true(await __wait_for(STORY))


## What came of an answer given as the month closes is read before the next month's event.
func test_an_outcome_just_told_is_read_first() -> void:
	await __month_end()
	session.fixture(func(s: GameState) -> void: session.kernel.engine.events._fire(AMBIENT, s))
	root.audience_with(ConversationBeats.event_presenter(session.kernel.state, session.kernel.data))
	assert_true(await __wait_for(AMBIENT))
	session.clock.set_speed(0)
	await _answer()
	session.clock.set_speed(4)
	assert_true(await __month_closed())
	await wait_process_frames(10)
	assert_eq(_on_sheet(), AMBIENT)
	session.kernel.data.balance["ui_answer_read_s"] = 0.0
	assert_true(await __wait_for(STORY), "and then it opens, though nobody waved on")


func test_an_ambient_one_waits_for_its_click_and_the_clock_runs_on() -> void:
	await __month_end(AMBIENT)
	await __run()
	assert_true(await __month_closed())
	var day := session.kernel.state.absolute_day()
	assert_true(await wait_until(func() -> bool: return session.kernel.state.absolute_day() > day + 2, 10.0))
	assert_eq(root.state, GameShell.State.COURT)
	assert_eq(session.clock.speed, 4)
	var who := ConversationBeats.event_presenter(session.kernel.state, session.kernel.data)
	assert_true(who in (root.reign_screen().council_handle() as WaxSeal).waiting_ids())


func test_the_next_of_the_same_council_opens_behind_the_answer() -> void:
	await __month_end("c0_06")
	await __run()
	assert_true(await __wait_for("c0_06"))
	var stage := _stage()
	await _answer()
	assert_eq(PendingEvent.id_of(session.kernel.state.pending_event), "c0_06m")
	await wait_process_frames(20)
	assert_eq([_stage(), _on_sheet()], [stage, "c0_06"], "what came of the answer is read first")
	assert_eq(session.clock.speed, 0, "the clock stands between the two")
	await _click(stage.continue_button())
	await wait_process_frames(2)
	assert_true(stage.current_beat() is ConversationBeats.OfDebate, "the quarrel over the answer comes before the next matter")
	await wait_process_frames(20)
	assert_true(stage.current_beat() is ConversationBeats.OfDebate, "and is heard out")
	assert_eq(session.clock.speed, 0)
	await _click(stage.continue_button())
	assert_true(await __wait_for("c0_06m"))
	assert_eq(_stage(), stage)
	await wait_process_frames(1)
	await _answer()
	assert_eq(session.clock.speed, 4, "as before the first")


func test_it_is_taken_up_in_an_open_talk() -> void:
	await __month_end()
	session.kernel.data.balance["time_day_seconds"] = 1000.0
	var who := String(session.kernel.state.council["marshal"])
	root.audience_with(who)
	assert_true(await wait_until(func() -> bool: return _stage() != null and _stage().current_beat() is ConversationBeats.OfMinister, 5.0))
	var stage := _stage()
	session.kernel.data.balance["time_day_seconds"] = 0.2
	await __run()
	assert_true(await __wait_for(STORY))
	assert_eq(_stage(), stage)
	await _answer()
	assert_null(session.kernel.state.pending_event)
	assert_eq(stage._beats.filter(func(b: ConversationBeats.Beat) -> bool: return b is ConversationBeats.OfEvent).size(), 1)


func test_a_debate_on_the_sheet_is_heard_out_first() -> void:
	await __month_end()
	await session.ask(&"try_execute", [ActionRequest.make("LEVY_RAISE")])
	var debate := CouncilDebates.standing(session.kernel.state)
	assert_not_null(debate)
	root.audience_with(debate.favours)
	assert_true(await wait_until(func() -> bool: return _stage() != null and _stage().current_beat() is ConversationBeats.OfDebate, 5.0))
	session.clock.set_speed(4)
	assert_true(await __month_closed())
	await wait_process_frames(10)
	assert_true(_stage().current_beat() is ConversationBeats.OfDebate)
	await _click(_stage().continue_button())   # leave it for now
	assert_true(await __wait_for(STORY))


## The ambient event open on the sheet, unanswered as the month closes, makes room.
func test_it_takes_the_place_of_an_ambient_one_left_open_on_the_sheet() -> void:
	await __month_end(STORY)
	session.fixture(func(s: GameState) -> void: session.kernel.engine.events._fire(AMBIENT, s))
	root.audience_with(ConversationBeats.event_presenter(session.kernel.state, session.kernel.data))
	assert_true(await __wait_for(AMBIENT))
	session.clock.set_speed(4)
	assert_true(await __wait_for(STORY))
	await _answer()
	assert_true(session.kernel.state.event_state.scheduled.any(func(b: EventState.Beat) -> bool: return b.event_id == AMBIENT))


func test_one_that_nobody_can_bring_still_opens() -> void:
	await __month_end()
	session.fixture(func(s: GameState) -> void: s.council.clear())
	session.fixture(func(s: GameState) -> void: s.pending_event = session.kernel.engine.events._fire(STORY, s))
	assert_eq(ConversationBeats.event_presenter(session.kernel.state, session.kernel.data), "")
	assert_true(await __wait_for(STORY))
	await _answer()
	assert_null(session.kernel.state.pending_event)
