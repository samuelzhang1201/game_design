extends SessionTest
## Where a minister's explanation of an order stands (OrderLessons, Session.take_lessons): in the
## talk, after the order given there; for one given elsewhere, when the king next faces them.


func before_each() -> void:
	session.run(&"start_campaign", [42])
	session.fixture(func(s: GameState) -> void: s.metrics["treasury"] = 60000.0)


func __relief() -> void:
	assert_true((session.run(&"try_execute", [ActionRequest.make("ROYAL_RELIEF")]) as OrderOutcome).ok)


func __talk(beats: Array[ConversationBeats.Beat]) -> ConversationScene:
	var c: ConversationScene = load("res://scenes/screens/conversation.tscn").instantiate()
	add_child_autofree(c)
	c.start(beats, TickReport.new())
	return c


func test_a_reply_in_the_talk_is_followed_by_the_explanation() -> void:
	var chaplain: String = session.kernel.state.council["chaplain"]
	var sug := {"seat": "chaplain", "request": ActionRequest.make("ROYAL_RELIEF"), "pitch_key": "royal_relief", "tradeoff": ""}
	var c := __talk([ConversationBeats.OfMinister.of(chaplain, "They are hungry.", [sug])])
	await wait_process_frames(2)
	c.reply_buttons()[0].pressed.emit()
	await wait_until(func() -> bool: return "who gave it" in c.said_text(), 2.0)
	assert_string_contains(c.said_text(), "treasury down 3,000")
	await wait_process_frames(3)
	assert_gt((c.get_node("%TalkSheet") as Control).custom_minimum_size.y, c.sheet_height, "the sheet grows for it")


func test_an_order_given_elsewhere_is_explained_by_its_minister_once() -> void:
	var chaplain: String = session.kernel.state.council["chaplain"]
	var marshal: String = session.kernel.state.council["marshal"]
	__relief()
	var c := __talk([ConversationBeats.OfMinister.of(marshal, "Majesty."), ConversationBeats.OfMinister.of(chaplain, "Majesty."),
		ConversationBeats.OfMinister.of(chaplain, "Majesty.")])
	await wait_process_frames(2)
	assert_false("who gave it" in c.said_text(), "the Marshal says nothing of it")
	c.continue_button().pressed.emit()
	await wait_process_frames(2)
	assert_string_contains(c.said_text(), "who gave it")
	c.continue_button().pressed.emit()
	await wait_process_frames(2)
	assert_eq(c.said_text().count("who gave it"), 1)


func test_the_courts_record_has_it_after_an_order_of_its_column() -> void:
	var court: CourtScreen = load("res://scenes/screens/court.tscn").instantiate()
	add_child_autofree(court)
	var report := TickReport.new()
	report.suggestions = [{"seat": "chaplain", "request": ActionRequest.make("ROYAL_RELIEF"), "pitch_key": "royal_relief",
		"tradeoff": "", "source": "standing"}]
	court.enter_court(report)
	court.suggestion_buttons()[0].pressed.emit()
	await wait_process_frames(2)
	assert_true(court.log_box.get_children().any(func(l: Node) -> bool: return "who gave it" in (l as Label).text))


## A reign that ends takes what was not said with it.
func test_a_new_reign_begins_with_nothing_to_explain() -> void:
	__relief()
	session.run(&"start_campaign", [43])
	assert_eq(session.take_lessons(func(_id: String) -> bool: return true), [])
