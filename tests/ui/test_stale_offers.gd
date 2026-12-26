extends SessionTest
## An offer the crown can no longer give is not made: the month's suggestions
## are checked against the state as they are shown (SuggestionGenerator.holds).
## Here the hungry gap's answer opens the stores, which the Chaplain was about
## to ask for.

const OPEN_STORES := {"law": "grain_ration", "value": "release"}

var root: GameRoot


## A month in which the Chaplain asks for the stores to be opened.
func before_each() -> void:
	super()
	session.run(&"start_campaign", [42])
	session.fixture(func(s: GameState) -> void: s.metrics["peasant_contentment"] = 20.0)
	session.run(&"next_tick")
	if session.kernel.state.pending_event != null:
		session.run(&"apply_event_choice", [session.kernel.state.pending_event.choices[0].choice_id])
	session.fixture(func(s: GameState) -> void:
		s.debate = null
		s.pending_event = null)
	assert_true(_asks_for_the_stores(session.kernel.current_report.suggestions), "the month's offers have it")
	root = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	root._switch_to(GameShell.State.COURT)
	(root.current_screen as CourtScreen).enter_court(null)
	await wait_process_frames(2)


func _asks_for_the_stores(suggestions: Array) -> bool:
	return suggestions.any(func(s: Dictionary) -> bool: return (s["request"] as ActionRequest).params == OPEN_STORES)


func _chaplain() -> String:
	return String(session.kernel.state.council["chaplain"])


func _stage() -> ConversationScene:
	return root.current_screen as ConversationScene


## The matter of `id` that stands on the sheet, null while none does.
func _matter_of(id: String) -> ConversationBeats.OfMinister:
	var beat := _stage().current_beat() as ConversationBeats.OfMinister if _stage() != null else null
	return beat if beat != null and beat.portrait_id == id else null


## A click on `id`'s miniature, and the walk to them.
func _hear(id: String) -> void:
	root.audience_with(id)
	await wait_until(func() -> bool: return _matter_of(id) != null, 5.0)


## The hungry gap comes before the crown.
func _the_event_comes() -> void:
	session.fixture(func(s: GameState) -> void: session.kernel.engine.events._fire("c0_07", s))


## The hungry gap, brought by the Steward: it opens by itself.
func _hear_the_event() -> void:
	_the_event_comes()
	await wait_until(func() -> bool: return _stage() != null and not _stage().reply_buttons().is_empty(), 5.0)


func _open_the_stores() -> void:
	var lend: Array = _stage().reply_buttons().filter(func(b: Node) -> bool: return b.get_parent().get_meta("choice", "") == "lend")
	assert_eq(lend.size(), 1, "the event offers the loan of seed")
	(lend[0] as BaseButton).pressed.emit()
	await wait_process_frames(3)
	assert_eq(LawSystem.decreed(session.kernel.data, session.kernel.state, "grain_ration"), "release")
	# the quarrel the answer opens is not what is tried here
	session.fixture(func(s: GameState) -> void: s.debate = null)


## What the Chaplain says now and offers: nothing that opens the stores, and a
## reply for each offer that stands.
func _assert_the_chaplain_does_not_ask() -> void:
	var beat := _matter_of(_chaplain())
	if beat == null:
		return   # they did not call
	assert_false(_asks_for_the_stores(beat.suggestions), "the stores are open already")
	assert_eq(_stage().reply_buttons().size(), beat.suggestions.size(), "a reply for each offer")


func test_an_audience_after_the_answer_makes_no_offer_already_made_good() -> void:
	await _hear_the_event()
	await _open_the_stores()
	for i in 10:
		if _stage() == null:
			break
		_stage().continue_button().pressed.emit()
		await wait_process_frames(2)
	await _hear(_chaplain())
	assert_not_null(_matter_of(_chaplain()), "they are heard")
	_assert_the_chaplain_does_not_ask()


## A presenter's audience lines up the event and then a matter, built before the
## king has answered.
func test_a_matter_that_waits_behind_the_answer_drops_the_offer() -> void:
	await _hear(_chaplain())
	var stage := _stage()
	_the_event_comes()
	var beats: Array[ConversationBeats.Beat] = [ConversationBeats.OfEvent.of(session.kernel.state.pending_event), stage.current_beat()]
	stage.start(beats, session.kernel.current_report)
	await wait_process_frames(3)
	await _open_the_stores()
	stage.continue_button().pressed.emit()
	await wait_process_frames(3)
	assert_not_null(_matter_of(_chaplain()), "their matter is next")
	_assert_the_chaplain_does_not_ask()


## The stores opened from the laws while the offer is on the sheet: the click is
## answered, and the offer goes.
func test_a_refused_offer_leaves_the_sheet() -> void:
	await _hear(_chaplain())
	var asked: Array = _stage().reply_buttons()
	session.run(&"try_execute", [ActionRequest.make("LAW_SET", OPEN_STORES)])
	assert_eq(LawSystem.decreed(session.kernel.data, session.kernel.state, "grain_ration"), "release")
	var offers := _matter_of(_chaplain()).suggestions
	var i := offers.map(func(s: Dictionary) -> Dictionary: return (s["request"] as ActionRequest).params).find(OPEN_STORES)
	assert_gte(i, 0, "the offer is on the sheet")
	(asked[i] as BaseButton).pressed.emit()
	await wait_process_frames(5)
	assert_eq(_stage().reply_buttons().size(), asked.size() - 1, "and goes when it is refused")


func test_the_court_and_the_council_drop_it_too() -> void:
	await _hear_the_event()
	await _open_the_stores()
	root._switch_to(GameShell.State.COURT)
	var court := root.current_screen as CourtScreen
	court.enter_court(session.kernel.current_report)
	await wait_process_frames(2)
	var shown: Array = court.suggestion_buttons().map(func(b: Node) -> Dictionary: return (b as OfferButton).offer)
	assert_false(_asks_for_the_stores(shown), "not at the court either")
	for beat in ConversationBeats.build(session.kernel.current_report, session.kernel.state, session.kernel.data):
		if beat is ConversationBeats.OfMinister:
			assert_false(_asks_for_the_stores(beat.suggestions), "nor from a minister")
