extends SessionTest

var _finished := false

func _scene_with(beats: Array, report: TickReport) -> ConversationScene:
	var c: ConversationScene = load("res://scenes/screens/conversation.tscn").instantiate()
	add_child_autofree(c)
	_finished = false
	c.finished.connect(func(): _finished = true)
	c.start(beats, report)
	return c

func test_one_portrait_per_beat_and_continue_advances() -> void:
	session.run(&"start_campaign", [42])
	var beats := [
		{"kind": "minister", "portrait_id": "char_marshal", "speaker": "Ser Brandt of Harrow",
			"text": "The levies grow soft.", "suggestions": []},
		{"kind": "summary", "portrait_id": "round_table", "speaker": "council"},
	]
	var c := _scene_with(beats, TickReport.new())
	await wait_process_frames(2)
	assert_eq(String(c.current_beat()["portrait_id"]), "char_marshal")
	# ONE figure: char_marshal has full-body art, so the speaker stands over
	# the sheet as a single FullArt TextureRect, never the pixel chip.
	var figure: Control = c.get_node("%Figure")
	assert_true(figure.visible, "the speaker stands at the sheet")
	assert_not_null(c.get_node("%FigureArt").get_node_or_null("FullArt"))
	assert_eq(figure.find_children("*", "CharacterPortrait", true, false).size(), 0)
	assert_string_contains(c.said_text(), "levies")
	c.continue_button().pressed.emit()
	await wait_process_frames(2)
	assert_eq(String(c.current_beat()["portrait_id"]), "round_table")
	# the council's summary has nobody to stand at the sheet
	assert_false(figure.visible, "no figure for the round table")
	assert_null(c.get_node("%FigureArt").get_node_or_null("FullArt"))
	c.continue_button().pressed.emit()
	await wait_process_frames(2)
	assert_true(_finished)

func test_quick_reply_executes_suggestion_and_speaks_prose() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	if not session.kernel.state.pending_event.is_empty():
		session.run(&"apply_event_choice", [String(session.kernel.state.pending_event["choices"][0]["choice_id"])])
	var sug := {"seat": "marshal", "request": ActionRequest.make("LEVY_RAISE"),
		"pitch_key": "raise_levies", "tradeoff": "Gold and grumbling."}
	var beats := [{"kind": "minister", "portrait_id": "char_marshal",
		"speaker": "Ser Brandt of Harrow", "text": "Fresh levies, my lord?",
		"suggestions": [sug]}]
	var c := _scene_with(beats, report)
	await wait_process_frames(2)
	assert_gt(c.reply_buttons().size(), 0)
	var army0: float = session.kernel.state.metrics["army_quality"]
	c.reply_buttons()[0].pressed.emit()
	await wait_process_frames(2)
	assert_gt(session.kernel.state.metrics["army_quality"], army0)
	# The outcome is said once the face has answered (its cross-fade).
	await wait_until(func() -> bool: return "drill" in c.said_text(), 1.0)
	assert_string_contains(c.said_text(), "drill")  # outcome prose, not numbers

func test_event_beat_gates_continue_until_choice() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	if not session.kernel.state.pending_event.is_empty():
		session.run(&"apply_event_choice", [String(session.kernel.state.pending_event["choices"][0]["choice_id"])])
	session.fixture(func(st: GameState) -> Variant: return session.kernel.engine.events._fire("ev_01", st))
	var beats := [{"kind": "event", "portrait_id": "round_table",
		"speaker": "council", "event": session.kernel.state.pending_event.duplicate(true)}]
	var c := _scene_with(beats, report)
	await wait_process_frames(3)
	assert_false(c.continue_button().visible)
	assert_gt(c.reply_buttons().size(), 1)  # event choices render as replies
	c.reply_buttons()[0].pressed.emit()
	await wait_process_frames(3)
	assert_true(session.kernel.state.pending_event.is_empty())
	c.continue_button().pressed.emit()
	await wait_process_frames(2)
	assert_true(_finished)

## A war beat the answer opened is the same council's next matter: Continue
## shows it, and the council ends only when it too is answered.
func test_a_war_beat_follows_the_answer_in_the_same_council() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	session.fixture(func(st: GameState) -> void:
		st.event_state["scheduled"] = [{"event_id": "war_01", "due_tick": st.tick}]
		st.pending_event = {}
		session.kernel.engine.events._fire("ev_01", st))
	var c := _scene_with([{"kind": "event", "portrait_id": "round_table",
		"speaker": "council", "event": session.kernel.state.pending_event.duplicate(true)}], report)
	await wait_process_frames(3)
	c.reply_buttons()[0].pressed.emit()
	await wait_process_frames(3)
	c.continue_button().pressed.emit()
	await wait_process_frames(3)
	assert_false(_finished, "the council has another matter")
	assert_eq(String(c.current_beat()["event"]["event_id"]), "war_01")
	assert_false(c.continue_button().visible, "and waits for its answer")
	c.reply_buttons()[0].pressed.emit()
	await wait_process_frames(3)
	assert_true(session.kernel.state.pending_event.is_empty())
	c.continue_button().pressed.emit()
	await wait_process_frames(2)
	assert_true(_finished)

## The one who brought the event stays at the sheet while it is read, though the answer
## has opened the next one and somebody else brings that; so does the seat they
## brought it from, though the answer took it away.
func test_the_presenter_stays_until_waved_on() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	session.fixture(func(st: GameState) -> void:
		st.event_state["scheduled"] = [{"event_id": "war_01", "due_tick": st.tick}]
		st.pending_event = {}
		session.kernel.engine.events._fire("c0_06m", st))
	var c := _scene_with([{"kind": "event", "portrait_id": "round_table",
		"speaker": "council", "event": session.kernel.state.pending_event.duplicate(true)}], report)
	await wait_process_frames(3)
	var said := func() -> String: return (c.get_node("%NameSeat") as Label).text
	var steward: Character = session.kernel.state.characters["char_steward"]
	var line: String = said.call()
	assert_eq(line, "%s · Steward" % steward.display_name)
	c.reply_buttons()[1].pressed.emit()   # the first would close the talk on a manor
	session.fixture(func(st: GameState) -> void: EventEffects.apply("leave_court:steward:gone", st, session.kernel.data))
	await wait_process_frames(3)
	var next := ConversationBeats.event_presenter(session.kernel.state, session.kernel.data)
	assert_eq(String(session.kernel.state.pending_event["event_id"]), "war_01", "the next event waits")
	assert_ne(next, "char_steward", "and somebody else brings it")
	c.reword()
	assert_eq(said.call(), line, "her name and seat")
	assert_eq(c.figure_id(), "char_steward")
	c.continue_button().pressed.emit()
	await wait_process_frames(3)
	assert_string_starts_with(said.call(), session.kernel.state.characters[next].display_name, "then the next one's")
	assert_eq(c.figure_id(), next)

## An answer that decrees a law says so under its outcome line: which law, how
## many couriers, and how long the last one rides (the laws tutorial, C0-07).
func test_an_answer_that_decrees_a_law_says_that_it_rides() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	session.fixture(func(st: GameState) -> void:
		st.event_state["scheduled"] = []
		st.pending_event = {}
		session.kernel.engine.events._fire("c0_07", st))
	var c := _scene_with([{"kind": "event", "portrait_id": "round_table",
		"speaker": "council", "event": session.kernel.state.pending_event.duplicate(true)}], report)
	await wait_process_frames(3)
	c.reply_buttons()[0].pressed.emit()
	await wait_until(func() -> bool: return "Grain policy" in c.said_text(), 1.0)
	assert_string_contains(c.said_text(), "Six thousand out of the stores")
	assert_string_contains(c.said_text(), "Grain policy decreed release: %d couriers" % session.kernel.state.couriers.size())

## A long scene is read from its first word; what the answer brought is said
## under it, and the sheet goes there, so the king sees it without scrolling.
func test_the_sheet_goes_to_what_the_answer_brought() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	session.fixture(func(st: GameState) -> void:
		st.event_state["scheduled"] = []
		st.pending_event = {}
		session.kernel.engine.events._fire("c0_07", st))
	var c := _scene_with([{"kind": "event", "portrait_id": "round_table",
		"speaker": "council", "event": session.kernel.state.pending_event.duplicate(true)}], report)
	await wait_process_frames(6)
	var bar := c.speech_scroll().get_v_scroll_bar()
	assert_gt(bar.max_value, bar.page, "the scene is longer than the sheet")
	assert_eq(c.speech_scroll().scroll_vertical, 0, "and is read from its first word")
	c.reply_buttons()[0].pressed.emit()
	await wait_until(func() -> bool: return "Grain policy" in c.said_text(), 1.0)
	await wait_process_frames(6)
	assert_almost_eq(c.speech_scroll().scroll_vertical + bar.page, bar.max_value, 2.0, "the decree's line is in sight")


## An answer to a lender who calls in his loan says what became of it under its
## outcome line: here the sum paid.
func test_an_answer_about_a_loan_says_what_became_of_it() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	session.fixture(func(st: GameState) -> void:
		var repo := session.kernel.data
		st.metrics["treasury"] = 9000.0
		CrownLoans.borrow(repo, st, CrownLoans.GUILDS, 1000,
			CrownLoans.default_security(repo, st, CrownLoans.GUILDS, 1000))
		st.event_state["scheduled"] = []
		st.pending_event = {}
		session.kernel.engine.events._fire("ev_18", st))
	var owed := CrownLoans.owed_total(session.kernel.state)
	var c := _scene_with([{"kind": "event", "portrait_id": "round_table",
		"speaker": "council", "event": session.kernel.state.pending_event.duplicate(true)}], report)
	await wait_process_frames(3)
	c.reply_buttons()[0].pressed.emit()
	await wait_until(func() -> bool: return "repaid" in c.said_text(), 1.0)
	assert_string_contains(c.said_text(), "You pay the debt in full")
	assert_string_contains(c.said_text(), "%d gold repaid to the guilds" % owed)

## A beat's default reply options belong to the minister who raised them —
## selecting people who do NOT include that minister hides the options;
## adding them back restores them.
func test_selection_gates_the_beats_reply_options() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	if not session.kernel.state.pending_event.is_empty():
		session.run(&"apply_event_choice", [String(session.kernel.state.pending_event["choices"][0]["choice_id"])])
	var sug := {"seat": "marshal", "request": ActionRequest.make("LEVY_RAISE"),
		"pitch_key": "raise_levies", "tradeoff": "Gold and grumbling.",
		"source": "concern"}
	var beats := [{"kind": "minister", "portrait_id": "char_marshal",
		"speaker": "Ser Brandt of Harrow", "text": "Fresh levies, my lord?",
		"suggestions": [sug]}]
	var c := _scene_with(beats, report)
	await wait_process_frames(2)
	var box: Control = c.find_child("RepliesBox", true, false)
	assert_true(box.visible, "no selection: the minister's options stand")
	c.find_child("Occupant_char_steward", true, false).pressed.emit()
	await wait_process_frames(1)
	assert_false(box.visible,
		"talking to the steward: the marshal's options step aside")
	c.find_child("Occupant_char_marshal", true, false).pressed.emit()
	await wait_process_frames(1)
	assert_true(box.visible, "the marshal joins the selection: options return")

## A quiet tick opens straight on the summary beat (standing suggestions
## raise no minister beats), and the box must still be there
## to talk to whoever is in the room.
func test_prompt_box_available_on_summary_beat() -> void:
	session.run(&"start_campaign", [42])
	var beats := [{"kind": "summary", "portrait_id": "round_table",
		"speaker": "council"}]
	var c := _scene_with(beats, TickReport.new())
	await wait_process_frames(2)
	assert_true(c.free_text_field().visible,
		"the prompt box stays on the summary beat")

## with a person singled out, the box shows only the conversation between
## them and the player.
func test_transcript_narrows_to_the_selected_person() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	if not session.kernel.state.pending_event.is_empty():
		session.run(&"apply_event_choice", [String(session.kernel.state.pending_event["choices"][0]["choice_id"])])
	var beats := [{"kind": "minister", "portrait_id": "char_chancellor",
		"speaker": "Aldwin Reeve", "text": "The ledgers weigh heavy, my lord.",
		"suggestions": []}]
	var c := _scene_with(beats, report)
	await wait_process_frames(2)
	c._say("You", "how stand the borders?")
	c._say("Ser Brandt of Harrow", "The border holds.")
	assert_string_contains(c.said_text(), "ledgers")
	c.find_child("Occupant_char_marshal", true, false).pressed.emit()
	await wait_process_frames(1)
	assert_string_contains(c.said_text(), "The border holds.")
	assert_string_contains(c.said_text(), "how stand the borders?")
	assert_false("ledgers" in c.said_text(),
		"only the selected person's exchange with you is shown")
	c._say("herald", "It is done, my lord.")
	assert_string_contains(c.said_text(), "It is done, my lord.",
		"the Herald's outcome narration is never swallowed by the filter")
	c.find_child("Occupant_char_marshal", true, false).pressed.emit()
	await wait_process_frames(1)
	assert_string_contains(c.said_text(), "ledgers",
		"deselecting widens the box back to the whole room")

## the SKILLS tab lists the tools this courtier can be called on to use,
## human-readable, kingdom operations in gold and personal tools in teal.
func test_skills_tab_lists_tools_with_kind_colors() -> void:
	session.run(&"start_campaign", [42])
	var beats := [{"kind": "minister", "portrait_id": "char_marshal",
		"speaker": "Ser Brandt of Harrow", "text": "My lord.", "suggestions": []}]
	var c := _scene_with(beats, TickReport.new())
	await wait_process_frames(2)
	var tools: VBoxContainer = c.find_child("ToolsList", true, false)
	assert_gt(tools.get_child_count(), 0, "a minister's dossier lists tools")
	var kingdom_color := Color.TRANSPARENT
	var personal_color := Color.TRANSPARENT
	for row in tools.get_children():
		if row.text == "Train the standing army":
			kingdom_color = row.get_theme_color("font_color")
		if row.text == "Confide in a courtier":
			personal_color = row.get_theme_color("font_color")
		assert_false("_" in row.text, "labels are human-readable, never codes")
	# the card lies on the war table's paper, so both are its inks
	assert_eq(kingdom_color, UiPalette.ink("accent"),
		"the seat's kingdom operation shows in the kingdom color, the paper's rubric")
	assert_eq(personal_color, UiPalette.table_color("tool_personal"),
		"the personal tool shows in the personal color, as written on paper")
	assert_ne(kingdom_color, personal_color, "the two kinds are visually distinct")

## Layout (ScreenLayout): the dossier/dashboard
## column on the left, the map in the middle running to the right edge, and
## nothing on the right until the player enters the council (the handle) or
## clicks a map element (the detail column); the two share the slot.
func test_right_slot_is_empty_until_the_council_or_a_map_click_takes_it() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	var c := _scene_with([{"kind": "summary", "portrait_id": "round_table",
		"speaker": "council"}], report)
	await wait_process_frames(2)
	var left := c.minister_panel().get_global_rect()
	var map_rect := c.map_panel().get_global_rect()
	var top := c.top_bar().get_global_rect().end.y
	assert_gte(left.position.y, top, "the left column starts under the top bar, never over it")
	assert_gte(map_rect.position.y, top, "so does the map")
	assert_lt(map_rect.position.x - left.end.x, 16.0, "the map starts where the left column ends")
	assert_false(c.dialogue_panel().visible, "the council column is hidden by default")
	assert_false(c.detail_panel().visible, "nothing selected: no detail column")
	assert_true(c.council_handle().visible, "the ENTER THE COUNCIL handle shows on the right")
	var wide := map_rect.end.x
	assert_gt(wide, c.size.x - 16.0, "the map runs to the right edge")
	c.council_handle().pressed.emit()
	await wait_process_frames(2)
	assert_true(c.council_open())
	assert_true(c.dialogue_panel().visible, "the handle opens the council column")
	assert_false(c.council_handle().visible, "and the handle steps aside")
	assert_lt(c.map_panel().get_global_rect().end.x, wide, "the map gives it room")
	assert_lt(c.map_panel().get_global_rect().end.x,
		c.dialogue_panel().get_global_rect().position.x + 1.0, "and never runs under it")
	# the fact card belongs to the LEFT column, so a
	# map click never displaces the council on the right.
	var capital: Dictionary = session.kernel.data.burgs[String(
		session.kernel.data.kingdoms[session.kernel.data.resolve_realm("player_realm")]["capital_burg"])]
	# What the map sends for a click on the town (a headless run does not load
	# the 3D world, so the view's signal stands in for the click).
	c.map3d_view().object_selected.emit(MapTarget.burg(String(capital["burg_code"])))
	await wait_process_frames(2)
	assert_true(c.detail_panel().visible, "a map click opens the card")
	assert_true(c.dialogue_panel().visible, "and the council stays where it is")
	assert_lt(c.detail_panel().get_global_rect().end.x,
		c.map_panel().get_global_rect().get_center().x, "the card is in the left column, over the map")
	assert_false(c.dashboard().visible, "which the card takes from the dashboard")
	c.detail_panel().close_button().pressed.emit()
	await wait_until(func() -> bool: return not c.minister_panel().visible, 2.0)   # it slides back off the map
	await wait_process_frames(2)
	assert_false(c.detail_panel().visible, "CLOSE closes the card")
	assert_false(c.dashboard().visible, "and with nothing chosen the left column hides")
	assert_false(c.minister_panel().visible, "leaving the map whole")
	assert_true(c.dialogue_panel().visible, "the council never moved")
	c.find_child("LeaveButton", true, false).pressed.emit()
	await wait_process_frames(2)
	assert_false(c.dialogue_panel().visible, "LEAVE hides the council")
	assert_true(c.council_handle().visible)
	assert_almost_eq(c.map_panel().get_global_rect().end.x, wide, 1.0, "and the map widens again")

## A long event text plus three choices must scroll inside the sheet rather
## than grow it over the map.
func test_long_event_content_scrolls_inside_fixed_box() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	if not session.kernel.state.pending_event.is_empty():
		session.run(&"apply_event_choice", [String(session.kernel.state.pending_event["choices"][0]["choice_id"])])
	session.fixture(func(st: GameState) -> Variant: return session.kernel.engine.events._fire("ev_01", st))
	var beats := [{"kind": "event", "portrait_id": "round_table",
		"speaker": "council", "event": session.kernel.state.pending_event.duplicate(true)}]
	var c := _scene_with(beats, report)
	# A second stage showing only a one-line minister beat: the box height
	# must be content-independent, so both must measure identical.
	var small := _scene_with([{"kind": "minister", "portrait_id": "char_marshal",
		"speaker": "Ser Brandt of Harrow", "text": "Aye.", "suggestions": []}],
		TickReport.new())
	await wait_process_frames(3)
	assert_almost_eq(c.dialogue_panel().size.y, small.dialogue_panel().size.y, 1.0,
		"event content must not grow the box")
	var scroll := c.dialogue_scroll()
	assert_not_null(scroll,
		"dialogue lives in a ScrollContainer: overflow scrolls, never grows")
	assert_almost_eq(c.audience_window().size.y, c.event_sheet_height, 1.0,
		"the event's sheet is its own height, whatever the prose")
	assert_not_null(c.speech_scroll(), "and its prose scrolls on it")
	# (the figure's art is test_one_portrait_per_beat_and_continue_advances')

## The name plate wears the speaker's house arms; a
## person whose family holds no seat shows none.
func test_the_name_plate_wears_the_speakers_house_arms() -> void:
	session.run(&"start_campaign", [42])
	var beats := [{"kind": "minister", "portrait_id": "char_marshal", "speaker": "Ser Brandt of Harrow",
		"text": "The levies grow soft.", "suggestions": []}]
	var c := _scene_with(beats, TickReport.new())
	await wait_process_frames(2)
	var arms: HeraldicShield = c.find_child("PlateArms", true, false)
	var family: String = session.kernel.state.characters["char_marshal"].family_name
	assert_true(arms.visible)
	assert_not_null(arms.texture)
	assert_same(arms.texture, HouseArms.texture_of_house(session.kernel.data, session.kernel.state, family))
	assert_eq(c.find_child("MinisterName", true, false).get_parent(), arms.get_parent(), "beside the name")
	var seatless := ""
	for id: String in session.kernel.state.characters:
		if HouseArms.key_of_house(session.kernel.data, session.kernel.state, session.kernel.state.characters[id].family_name) == "":
			seatless = id
			break
	assert_ne(seatless, "", "some character's family holds no province")
	c.dossier.show_speaker({"portrait_id": seatless, "speaker": "x"})
	assert_false(arms.visible, "no seat, no arms")

## The TopBar metrics strip spans the top of every gameplay screen, the
## conversation stage included, the dossier card shows the speaker's identity,
## and the TopBar reflects an order taken here.
func test_top_bar_and_dossier_reflect_speaker_and_order() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	if not session.kernel.state.pending_event.is_empty():
		session.run(&"apply_event_choice", [String(session.kernel.state.pending_event["choices"][0]["choice_id"])])
	var sug := {"seat": "marshal", "request": ActionRequest.make("LEVY_RAISE"),
		"pitch_key": "raise_levies", "tradeoff": "Gold and grumbling."}
	var beats := [{"kind": "minister", "portrait_id": "char_marshal",
		"speaker": "Ser Brandt of Harrow", "text": "Fresh levies, my lord?",
		"suggestions": [sug]}]
	var c := _scene_with(beats, report)
	await wait_process_frames(2)
	assert_lt(c.top_bar().global_position.y, 5.0, "TopBar hugs the top edge")
	var name_label: Label = c.find_child("MinisterName", true, false)
	assert_eq(name_label.text, session.kernel.state.characters["char_marshal"].display_name,
		"the dossier names the speaking minister")
	var title_label: Label = c.find_child("MinisterTitle", true, false)
	assert_eq(title_label.text, String(session.kernel.data.seats["marshal"]["label"]),
		"the dossier shows the seat title, in its own case under the name (2026-09-28)")
	assert_gt(c.find_child("TraitChips", true, false).get_child_count(), 0,
		"the dossier shows the minister's trait chips")
	c.dossier.select_tab(1)
	await wait_process_frames(1)
	var rows: VBoxContainer = c.find_child("SkillRows", true, false)
	assert_true(rows.visible, "a minister's dossier shows the skill bars on its SKILLS page")
	assert_eq(rows.get_child_count(), CharacterFactory.SKILLS.size(),
		"one colored bar per council skill, mock-style")
	var gold_before := c.top_bar().metric_text("treasury")
	c.reply_buttons()[0].pressed.emit()
	await wait_process_frames(2)
	assert_ne(c.top_bar().metric_text("treasury"), gold_before,
		"the TopBar's Gold value must refresh after the order executes")

## A quick-reply taken earlier in THIS conversation must show up in the
## summary as "resolved this session" (council_summary_now), not be silently
## missed with the idle line - "No orders were given" right after the player
## just gave one.
func test_summary_shows_this_session_resolution_after_quick_reply() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	if not session.kernel.state.pending_event.is_empty():
		session.run(&"apply_event_choice", [String(session.kernel.state.pending_event["choices"][0]["choice_id"])])
	var sug := {"seat": "marshal", "request": ActionRequest.make("LEVY_RAISE"),
		"pitch_key": "raise_levies", "tradeoff": "Gold and grumbling."}
	var beats := [
		{"kind": "minister", "portrait_id": "char_marshal", "speaker": "Ser Brandt of Harrow",
			"text": "Fresh levies, my lord?", "suggestions": [sug]},
		{"kind": "summary", "portrait_id": "round_table", "speaker": "council"},
	]
	var c := _scene_with(beats, report)
	await wait_process_frames(2)
	c.reply_buttons()[0].pressed.emit()
	await wait_process_frames(2)
	c.continue_button().pressed.emit()
	await wait_process_frames(2)
	assert_string_contains(c.said_text(), "Train the standing army")
	assert_false("Nothing was ordered" in c.said_text(),
		"a same-session decision must not be summarized as idle")

## A quick-reply that fulfills an open promise carries a "promise"
## pseudo-effect (ActionSystem.execute) whose reason string ("a promise kept:
## ...") must reach the spoken dialogue.
func test_quick_reply_narrates_kept_promise_effect() -> void:
	session.run(&"start_campaign", [42])
	session.fixture(func(st: GameState) -> void: st.promises.append({"character_id": "char_marshal", "promise_code": "LEVY_RAISE",
		"made_tick": 0, "tick_due": 999, "status": "open"}))
	var sug := {"seat": "marshal", "request": ActionRequest.make("LEVY_RAISE"),
		"pitch_key": "raise_levies", "tradeoff": "Gold and grumbling."}
	var beats := [{"kind": "minister", "portrait_id": "char_marshal",
		"speaker": "Ser Brandt of Harrow", "text": "Fresh levies, my lord?",
		"suggestions": [sug]}]
	var c := _scene_with(beats, TickReport.new())
	await wait_process_frames(2)
	c.reply_buttons()[0].pressed.emit()
	await wait_until(func() -> bool: return "a promise kept" in c.said_text(), 1.0)
	assert_string_contains(c.said_text(), "a promise kept")

## A hovered country borrows the left column and gives it straight back.
func test_hovering_a_country_borrows_the_minister_column() -> void:
	session.run(&"start_campaign", [42])
	var c := _scene_with([{"kind": "summary", "portrait_id": "round_table",
		"speaker": "council"}], TickReport.new())
	await wait_process_frames(1)
	var panel := c.country_panel()
	assert_not_null(panel, "the stage owns a country panel")
	assert_false(panel.visible)
	var mine := session.kernel.data.resolve_realm("player_realm")
	panel.show_country(mine)
	assert_true(panel.visible, "the country card takes the column")
	assert_eq(panel.shown_country(), mine)
	panel.show_country("")
	assert_false(panel.visible, "and hands it back")

## The detail column's Ask pre-fills the talk box, brings the council up so
## it can be sent, and never sends by itself.
func test_map_ask_fills_the_talk_box() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	var c := _scene_with([{"kind": "summary", "portrait_id": "round_table",
		"speaker": "council"}], report)
	await wait_process_frames(2)
	var capital: Dictionary = session.kernel.data.burgs[String(
		session.kernel.data.kingdoms[session.kernel.data.resolve_realm("player_realm")]["capital_burg"])]
	# What the map sends for a click on the town (a headless run does not load
	# the 3D world, so the view's signal stands in for the click).
	c.map3d_view().object_selected.emit(MapTarget.burg(String(capital["burg_code"])))
	await wait_process_frames(1)
	assert_true(c.detail_panel().ask_button().visible, "the stage owns a talk box, so Ask shows")
	c.detail_panel().ask_button().pressed.emit()
	await wait_process_frames(1)
	assert_true(c.council_open(), "Ask brings the council up to send from")
	assert_eq(c.free_text_field().text, "What do we know of %s?" % String(capital["label"]))
	assert_false(c.dialogue_text().contains("What do we know"), "nothing was sent")
## The left column is hidden until something is chosen,
## the Crown opens the realm's card, and a person's card is there only once
## their name on the sheet is clicked, while they hold the stage.
func test_left_column_is_the_dashboard_unless_a_person_is_asked_for() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	var c := _scene_with([
		{"kind": "summary", "portrait_id": "round_table", "speaker": "council"},
		{"kind": "minister", "portrait_id": "char_marshal", "speaker": "Ser Brandt",
			"text": "hm", "suggestions": []},
	], report)
	await wait_process_frames(2)
	assert_false(c.dashboard().visible, "nothing chosen: the column is hidden")
	session.realm_card_requested.emit()
	assert_true(c.dashboard().visible, "the Crown shows the realm")
	assert_false(c.dossier.up)
	c.continue_button().pressed.emit()
	await wait_process_frames(2)
	assert_true(c.dossier.up, "a minister speaking brings their facts")
	assert_true(c.dashboard().visible, "but the left column still holds the realm")
	assert_false(c.person_card_open(), "until the name is clicked")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	c.get_node("%NameLine").gui_input.emit(click)
	await wait_process_frames(2)
	assert_true(c.person_card_open(), "a click on the name opens their card")
	assert_false(c.dashboard().visible, "in the realm's place")
	var head: Control = c.find_child("DossierHead", true, false)
	assert_true(c.left_column().is_ancestor_of(head), "in the LEFT facts column (invariant 10)")
	assert_false(c.dossier.tab_page(0).visible, "its pages rest closed")
	c.get_node("%NameLine").gui_input.emit(click)
	await wait_process_frames(2)
	assert_false(c.person_card_open(), "a second click puts it away")

## The person's record is the left column's card; a page opens under
## its head, and the sheet's words never stand aside for it.
func test_the_person_card_holds_the_pages_and_the_speech_stays() -> void:
	session.run(&"start_campaign", [42])
	var report: TickReport = session.run(&"next_tick")
	var c := _scene_with([{"kind": "minister", "portrait_id": "char_marshal",
		"speaker": "Ser Brandt", "text": "hm", "suggestions": []}], report)
	c.enter_council()
	c.show_person_card(true)
	await wait_process_frames(2)
	var head: Control = c.find_child("DossierHead", true, false)
	var pages: Control = c.find_child("DossierPages", true, false)
	assert_true(head.is_visible_in_tree(), "the card's head is up")
	assert_false(c.audience_window().is_ancestor_of(head), "not on the sheet")
	assert_false(c.dialogue_panel().get_global_rect().intersects(head.get_global_rect()),
		"and not in the council column")
	assert_false(pages.visible, "the pages rest closed")
	c.dossier.select_tab(1)
	await wait_process_frames(2)
	assert_true(pages.visible, "SKILLS opens")
	assert_true(c.speech_scroll().visible, "the speech stays on the sheet")
	assert_true(head.visible, "and so does the head above the page")
	c.dossier.select_tab(1)
	await wait_process_frames(2)
	assert_false(pages.visible, "the same tab closes it")
	# a click on the map takes the column back
	c.detail_panel().show_card({"title": "x", "fields": []})
	await wait_process_frames(2)
	assert_false(c.person_card_open(), "a clicked object's card wins the column")

## The sheet lies along the foot of the map, inside it, and the speaker stands
## over its left end, cut at the waist by its top edge.
func test_the_sheet_lies_along_the_foot_of_the_map() -> void:
	session.run(&"start_campaign", [42])
	var c := _scene_with([{"kind": "minister", "portrait_id": "char_marshal",
		"speaker": "Ser Brandt", "text": "The levies grow soft.", "suggestions": []}],
		TickReport.new())
	await wait_process_frames(3)
	var sheet := c.audience_window().get_global_rect()
	var map := c.map_panel().get_global_rect()
	assert_true(c.audience_window().is_visible_in_tree(), "a person on stage lays the sheet")
	assert_true(map.grow(1.0).encloses(sheet), "on the map, inside it")
	assert_almost_eq(sheet.end.y, map.end.y, 16.0, "along its foot")
	assert_gt(sheet.size.x, map.size.x * 0.9, "the map's width")
	var fig: Rect2 = (c.get_node("%Figure") as Control).get_global_rect()
	assert_lt(fig.position.y, sheet.position.y, "the speaker stands above the sheet")
	assert_gt(fig.end.y, sheet.position.y, "and behind it: the sheet's edge cuts the figure")
	assert_lt(fig.get_center().x, sheet.get_center().x, "at its left")
	assert_string_contains(c.speech_text(), "levies", "their words are on the sheet")
	assert_eq(c.sheet_name(), session.kernel.state.characters["char_marshal"].display_name,
		"the sheet names them")
	c.enter_council()
	await wait_process_frames(3)
	assert_true(c.map_panel().get_global_rect().grow(1.0).encloses(c.audience_window().get_global_rect()),
		"a narrower map keeps the sheet inside it")

## A long name, seat and opinion never widen the sheet past the map, even
## with the council column narrowing it: the opinion goes under the name.
func test_a_long_name_keeps_the_sheet_on_the_map() -> void:
	session.run(&"start_campaign", [42])
	var c := _scene_with([{"kind": "minister", "portrait_id": "char_steward",
		"speaker": "Mirella", "text": "Coin.", "suggestions": []}], TickReport.new())
	c.enter_council()
	await wait_process_frames(3)
	assert_true(c.map_panel().get_global_rect().grow(1.0).encloses(c.audience_window().get_global_rect()),
		"the sheet stays on the map")
	assert_true(c.audience_window().get_global_rect().encloses(
		(c.get_node("%OpinionLine") as Control).get_global_rect()), "and its opinion line on the sheet")

## The window shows this beat's exchange; the record keeps every beat.
func test_the_speech_is_this_beat_and_the_record_is_all() -> void:
	session.run(&"start_campaign", [42])
	var c := _scene_with([
		{"kind": "minister", "portrait_id": "char_marshal", "speaker": "Ser Brandt",
			"text": "The levies grow soft.", "suggestions": []},
		{"kind": "minister", "portrait_id": "char_chancellor", "speaker": "Aldwin Reeve",
			"text": "The ledgers weigh heavy.", "suggestions": []},
	], TickReport.new())
	await wait_process_frames(2)
	c.continue_button().pressed.emit()
	await wait_process_frames(2)
	assert_string_contains(c.speech_text(), "ledgers")
	assert_false("levies" in c.speech_text(), "the last beat's words left the window")
	assert_string_contains(c.dialogue_text(), "levies", "but stay in the record")

## Invariant 4: hover the opinion, on the sheet or on the card, and read why.
func test_opinion_tooltip_gives_the_reasons() -> void:
	session.run(&"start_campaign", [42])
	var m: Character = session.kernel.state.characters["char_marshal"]
	session.fixture(func(_s: GameState) -> void: m.opinion_log.append({"delta": -8, "reason": "revoked the noble tax exemption"}))
	var c := _scene_with([{"kind": "minister", "portrait_id": "char_marshal",
		"speaker": m.display_name, "text": "hm", "suggestions": []}], TickReport.new())
	await wait_process_frames(2)
	for name: String in ["OpinionLine", "OpinionValue"]:
		var value: Label = c.find_child(name, true, false)
		assert_string_contains(value.tooltip_text, "revoked the noble tax exemption", name)
		assert_string_contains(value.tooltip_text, "-8", name)
	var line: Label = c.get_node("%OpinionLine")
	assert_string_contains(line.text, "%+d" % m.opinion, "the sheet's line gives the value")
	assert_string_contains(line.text, Words.say(session.kernel.data, session.kernel.state,
		"ui.talk.opinion_word." + ConversationScene.opinion_band(session.kernel.data, m.opinion)),
		"and its word, so nothing needs a hover to be understood")
	var badges: Control = c.find_child("SkillBadges", true, false)
	assert_eq(badges.get_child_count(), CharacterFactory.SKILLS.size(),
		"the row of skills on the person's card")

## The opinion's word comes from the bands in the UI balance table.
func test_the_opinion_word_follows_the_bands() -> void:
	var data := session.kernel.data
	assert_eq(ConversationScene.opinion_band(data, int(data.bal("ui_opinion_hostile_max"))), "hostile")
	assert_eq(ConversationScene.opinion_band(data, int(data.bal("ui_opinion_cold_max"))), "cold")
	assert_eq(ConversationScene.opinion_band(data, 0), "civil")
	assert_eq(ConversationScene.opinion_band(data, int(data.bal("ui_opinion_warm_min"))), "warm")
	assert_eq(ConversationScene.opinion_band(data, int(data.bal("ui_opinion_devoted_min"))), "devoted")

## An event lies on the same sheet: its title is the sheet's name line, its
## presenter stands at it, its choices are the sheet's options.
func test_an_event_uses_the_same_window() -> void:
	session.run(&"start_campaign", [42])
	session.run(&"next_tick")
	if not session.kernel.state.pending_event.is_empty():
		session.run(&"apply_event_choice", [String(session.kernel.state.pending_event["choices"][0]["choice_id"])])
	session.fixture(func(st: GameState) -> Variant: return session.kernel.engine.events._fire("ev_01", st))
	var c := _scene_with([{"kind": "event", "portrait_id": "round_table",
		"speaker": "council", "event": session.kernel.state.pending_event.duplicate(true)}],
		TickReport.new())
	await wait_process_frames(3)
	assert_eq(c.event_popup(), c.audience_window())
	assert_true(c.audience_window().is_visible_in_tree())
	assert_ne(c.sheet_name(), "", "the event's title heads the sheet")
	var presenter := ConversationBeats.event_presenter(session.kernel.state, session.kernel.data)
	if presenter != "":
		assert_true(c.get_node("%Figure").visible, "its presenter stands at the sheet")
		assert_string_contains((c.get_node("%NameSeat") as Label).text,
			session.kernel.state.characters[presenter].display_name, "and is named under the title")
	assert_gt(c.reply_buttons().size(), 0)
	for b in c.reply_buttons():
		assert_true(c.audience_window().is_ancestor_of(b), "choices are options on the sheet")

## An option says what it trades before it is taken.
func test_an_option_tells_its_tradeoff() -> void:
	session.run(&"start_campaign", [42])
	var sug := {"seat": "marshal", "request": ActionRequest.make("LEVY_RAISE"),
		"pitch_key": "raise_levies", "tradeoff": "Gold and grumbling."}
	var c := _scene_with([{"kind": "minister", "portrait_id": "char_marshal",
		"speaker": "Ser Brandt", "text": "Fresh levies?", "suggestions": [sug]}], TickReport.new())
	await wait_process_frames(2)
	var btn: Button = c.reply_buttons()[0]
	btn.visible = true
	assert_string_contains(c.option_cost(btn), "Gold and grumbling.")
	var cost: Label = btn.get_parent().get_node("Cost")
	assert_true(cost.visible, "written under the option, shown with it")

## An event's choice says what it takes before it is taken, a debt in rubric, and
## says it anew when the treasury has changed under the open sheet.
func test_an_events_choice_tells_its_cost() -> void:
	session.run(&"start_campaign", [42])
	session.fixture(func(st: GameState) -> void:
		st.pending_event = {}
		st.metrics["treasury"] = 6000.0
		session.kernel.engine.events._fire("c0_06", st))
	var event: Dictionary = session.kernel.state.pending_event.duplicate(true)
	var c := _scene_with([{"kind": "event", "portrait_id": "round_table",
		"speaker": "council", "event": event}], TickReport.new())
	await wait_process_frames(2)
	var ids: Array = event["choices"].map(func(ch: Dictionary) -> String: return ch["choice_id"])
	var revoke: Button = c.reply_buttons()[ids.find("revoke")]
	revoke.visible = true
	var line: Label = revoke.get_parent().get_node("Cost")
	assert_true(line.visible)
	assert_eq(line.text, "Costs 4500 gold · Somebody will mind")
	assert_eq(line.theme_type_variation, &"TalkCost")
	session.fixture(func(st: GameState) -> void: st.metrics["treasury"] = 100.0)
	assert_eq(line.text, "Costs 4500 gold · Leaves the treasury 4400 short · Somebody will mind")
	assert_eq(line.theme_type_variation, &"TalkCostRubric")
	revoke.pressed.emit()
	await wait_process_frames(3)
	assert_eq(session.kernel.state.metrics["treasury"], -4400.0, "and that is what it takes")

## An option that spends the proposer's own goodwill writes its cost in
## rubric; one that does not, in plain ink.
func test_a_cost_to_the_speakers_goodwill_is_written_in_rubric() -> void:
	session.run(&"start_campaign", [42])
	var dear := {"seat": "steward", "request": ActionRequest.make("BUILD_ECONOMIC", {"project": "granary"}),
		"pitch_key": "raise_levies", "tradeoff": "The treasury frets."}
	var plain := {"seat": "marshal", "request": ActionRequest.make("LEVY_RAISE"),
		"pitch_key": "raise_levies", "tradeoff": "Gold and grumbling."}
	var c := _scene_with([{"kind": "minister", "portrait_id": "char_steward",
		"speaker": "The Steward", "text": "Coin?", "suggestions": [dear, plain]}], TickReport.new())
	await wait_process_frames(2)
	var costs: Array = []
	for b: Button in c.reply_buttons():
		costs.append(b.get_parent().get_node("Cost").theme_type_variation)
	assert_eq(costs, [&"TalkCostRubric", &"TalkCost"])

## The person at the sheet opens speaking (a schemer turned aside) and answers
## what the player's answer did to their opinion with their face first (TalkPose).
func test_the_speaker_opens_speaking_and_the_face_answers_the_cost() -> void:
	session.run(&"start_campaign", [42])
	var sug := {"seat": "steward", "request": ActionRequest.make("BUILD_ECONOMIC", {"project": "granary"}),
		"pitch_key": "raise_levies", "tradeoff": "The treasury frets."}
	var c := _scene_with([
		{"kind": "minister", "portrait_id": "char_steward", "speaker": "The Steward",
			"text": "Coin?", "suggestions": [sug]},
		{"kind": "minister", "portrait_id": "char_chancellor", "speaker": "The Chancellor",
			"text": "A word.", "suggestions": []}], TickReport.new())
	await wait_process_frames(2)
	assert_eq(c.figure_pose(), "speaking")
	assert_eq(c.figure_drawn_pose(), String(TalkPose.picture(session.kernel.data,
		"char_steward", "speaking")["pose"]), "her own speaking picture, or its fallback")
	var opinion0: int = session.kernel.state.characters["char_steward"].opinion
	c.reply_buttons()[0].pressed.emit()
	await wait_process_frames(3)
	var change: int = session.kernel.state.characters["char_steward"].opinion - opinion0
	assert_ne(change, 0, "the granary moved her")
	assert_eq(c.figure_pose(), TalkPose.banded(session.kernel.data, change))
	assert_not_null(c.get_node("%FigureArt").get_node_or_null("FullArt"))
	c.continue_button().pressed.emit()
	await wait_process_frames(2)
	assert_eq(c.figure_pose(), "scheming", "the chancellor is a schemer")

## With the pose pictures installed, the face changes first: the new pose's
## picture cross-fades in over the old while both move to its place, and the
## outcome's line follows once the fade is done. The pictures are stand-ins
## laid into the art cache under their real paths.
func test_the_face_changes_before_the_outcome_line() -> void:
	session.run(&"start_campaign", [42])
	var img := Image.create(8, 16, false, Image.FORMAT_RGBA8)
	var paths: Array = []
	for pose: String in ["speaking", "pleased", "displeased"]:
		var path := CharacterPortrait.FULL_PNG_DIR + "char_steward__%s.png" % pose
		paths.append(path)
		UiPalette.art_cache[path] = ImageTexture.create_from_image(img)
	var sug := {"seat": "steward", "request": ActionRequest.make("BUILD_ECONOMIC", {"project": "granary"}),
		"pitch_key": "raise_levies", "tradeoff": "The treasury frets."}
	var c := _scene_with([{"kind": "minister", "portrait_id": "char_steward",
		"speaker": "The Steward", "text": "Coin?", "suggestions": [sug]}], TickReport.new())
	await wait_process_frames(2)
	assert_eq(c.figure_drawn_pose(), "speaking", "her speaking picture")
	var said0 := c.said_text()
	c.reply_buttons()[0].pressed.emit()
	await wait_process_frames(2)
	var drawn := c.figure_drawn_pose()
	assert_true(drawn in ["pleased", "displeased"], drawn)
	var art: Control = c.get_node("%FigureArt")
	assert_not_null(art.get_node_or_null("OutgoingPortrait"), "the old pose fades out under the new")
	assert_eq(c.said_text(), said0, "the line waits for the face")
	await wait_seconds(session.kernel.data.bal("ui_talk_pose_fade_s") + 0.1)
	assert_ne(c.said_text(), said0, "then the outcome is said")
	assert_null(art.get_node_or_null("OutgoingPortrait"))
	var full: Control = art.get_node("FullArt")
	assert_eq(Vector2(full.offset_left, full.offset_top), TalkPose.shift(session.kernel.data, drawn))
	for path: String in paths:
		UiPalette.art_cache.erase(path)

## A decree's option quotes what the decree really costs: the order, the
## law's own gold and one fee a courier (LawSystem.preview), not the order
## row's single gold piece.
func test_a_law_option_quotes_the_whole_decree() -> void:
	session.run(&"start_campaign", [42])
	var now := int(LawSystem.decreed(session.kernel.data, session.kernel.state, "justice_severity"))
	var req := ActionRequest.make("LAW_SET", {"law": "justice_severity", "value": str(now + 1)})
	var pv := LawSystem.preview(session.kernel.data, session.kernel.state, "justice_severity", str(now + 1))
	assert_gt(int(pv["fee"]), 0, "couriers ride with a decree")
	var sug := {"seat": "chancellor", "request": req,
		"pitch_key": "harsh_justice", "tradeoff": "Order through fear."}
	var c := _scene_with([{"kind": "minister", "portrait_id": "char_chancellor",
		"speaker": "The Chancellor", "text": "The courts?", "suggestions": [sug]}], TickReport.new())
	await wait_process_frames(2)
	assert_string_contains(c.option_cost(c.reply_buttons()[0]),
		"Costs %d gold" % (int(pv["gold"]) + int(pv["fee"])))

## A narration or council beat has no person, so no record: the sheet names
## the council and nobody stands at it.
func test_no_dossier_without_a_person() -> void:
	session.run(&"start_campaign", [42])
	var c := _scene_with([{"kind": "summary", "portrait_id": "round_table",
		"speaker": "council"}], session.run(&"next_tick"))
	c.enter_council()
	await wait_process_frames(2)
	assert_false(c.find_child("DossierHead", true, false).visible)
	assert_false(c.find_child("TabsRow", true, false).visible)
	assert_false(c.get_node("%Figure").visible)
	c.show_person_card(true)
	assert_false(c.person_card_open(), "no card to open")
	assert_true(c.dialogue_scroll().visible)


## A change of language words the sheet again from its beat: the heading, the options with
## their costs, the authored speech and the talk box's hint. What the model and the
## player wrote stays, and the record keeps what has passed as it was heard.
func test_the_stage_follows_a_change_of_language() -> void:
	session.run(&"start_campaign", [42])
	TranslationServer.set_locale("en")
	var data := session.kernel.data
	var pitch: Variant = TemplateVoicer.line(data, "pitch_raise_levies", [], 0, {"tradeoff": Msg.make("order.tradeoff.raise_levies")})
	var greeting: Variant = TemplateVoicer.line(data, "audience_open", [], 0)
	var sug := {"seat": "marshal", "request": ActionRequest.make("LEVY_RAISE"), "pitch_key": "raise_levies",
		"tradeoff": Msg.make("order.tradeoff.raise_levies"), "source": "concern"}
	var c := _scene_with([
		{"kind": "minister", "portrait_id": "char_steward", "speaker": "The Steward", "text": greeting, "suggestions": []},
		{"kind": "minister", "portrait_id": "char_marshal", "speaker": "Ser Brandt of Harrow", "text": [pitch], "suggestions": [sug]},
	], TickReport.new())
	await wait_process_frames(1)
	c.continue_button().pressed.emit()
	await wait_process_frames(2)
	c._say("You", "How stand the borders?")
	c._say("Ser Brandt of Harrow", "The border holds, as the model wrote it.")
	var heard := Words.text(data, session.kernel.state, greeting)
	var english := Words.text(data, session.kernel.state, pitch)
	assert_string_contains(c.dialogue_text(), heard)
	assert_string_contains(c.speech_text(), english)
	TranslationServer.set_locale("zh")
	await wait_process_frames(2)
	var speech := c.speech_text()
	var record := c.dialogue_text()
	var option := c.reply_buttons()[0] as Button
	var shown := {"option": option.text, "cost": c.option_cost(option), "wave": c.continue_button().text,
		"hint": c.free_text_field().placeholder_text}
	var want := {"option": Words.text(data, session.kernel.state, TemplateVoicer.line(data, "reply_raise_levies", [], 0)),
		"wave": Words.say(data, session.kernel.state, "ui.talk.wave_on"), "hint": Words.say(data, session.kernel.state, "ui.talk.to_everyone")}
	var chinese := Words.text(data, session.kernel.state, pitch)
	var tradeoff := Words.say(data, session.kernel.state, "order.tradeoff.raise_levies")
	TranslationServer.set_locale("en")
	assert_ne(chinese, english)
	assert_string_contains(speech, chinese)
	assert_false(speech.contains(english), "the authored line is not said twice")
	assert_string_contains(speech, "How stand the borders?", "the player's own words stay")
	assert_string_contains(speech, "The border holds, as the model wrote it.", "the model's line stays as written")
	assert_string_contains(record, heard, "the record keeps its lines as heard")
	for part: String in want:
		assert_eq(shown[part], want[part], part)
	assert_string_contains(String(shown["cost"]), tradeoff)


## An event's title, scene and choices, and the opening narration's page, come from the
## chosen language's own story documents while they stand on the sheet.
func test_the_story_on_the_sheet_follows_a_change_of_language() -> void:
	session.run(&"start_campaign", [42])
	TranslationServer.set_locale("en")
	var data := session.kernel.data
	session.fixture(func(s: GameState) -> void:
		s.pending_event = {}
		EventSystem.new(data)._fire("ev_01", s))
	var c := _scene_with([{"kind": "event", "portrait_id": "round_table", "speaker": "council",
		"event": session.kernel.state.pending_event.duplicate(true)}], TickReport.new())
	await wait_process_frames(2)
	assert_string_contains(c.speech_text(), Words.story_scene(data, "ev_01").left(30))
	var english_choice := (c.reply_buttons()[0] as Button).text
	TranslationServer.set_locale("zh")
	await wait_process_frames(2)
	var event := [c.sheet_name(), c.speech_text(), (c.reply_buttons()[0] as Button).text]
	var title := Words.story_title(data, "ev_01")
	var scene := Words.story_scene(data, "ev_01").left(12)
	TranslationServer.set_locale("en")
	c.start(OpeningNarration.beats(data), TickReport.new())
	await wait_process_frames(2)
	c._say("You", "Who speaks?")
	TranslationServer.set_locale("zh")
	await wait_process_frames(2)
	var page := c.speech_text()
	var first := String(OpeningNarration.segments(data)[0]["text"]).left(12)
	TranslationServer.set_locale("en")
	assert_eq(event[0], title)
	assert_string_contains(event[1], scene)
	assert_ne(event[2], english_choice)
	assert_string_contains(page, first)
	assert_string_contains(page, "Who speaks?", "what was said over the page stays")


## A chapter's ending says before its scene what decided it (the bond's lines, Bond.read), and the sheet
## stands at the first of these words, not at the last.
func test_an_event_says_its_note_before_its_scene() -> void:
	session.run(&"start_campaign", [42])
	session.fixture(func(st: GameState) -> void:
		st.event_state["scheduled"] = [{"event_id": "c0_16", "due_tick": st.tick,
			"note": Msg.make("outcome.bond.kept")}]
		st.pending_event = {}
		EventSystem.new(session.kernel.data).roll(st))
	var c := _scene_with([{"kind": "event", "portrait_id": "round_table", "speaker": "council",
		"event": session.kernel.state.pending_event.duplicate(true)}], TickReport.new())
	await wait_process_frames(3)
	var said := c.said_text()
	assert_gt(said.find("The bond is kept"), -1)
	assert_gt(said.find("three riders"), said.find("The bond is kept"))
	assert_eq((c.get_node("%SpeechScroll") as ScrollContainer).scroll_vertical, 0)
