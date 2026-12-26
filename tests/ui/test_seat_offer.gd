extends SessionTest
## An empty chair as the player fills it (CouncilSeats): the Steward asks for the Queen, a click
## on the talk sheet seats her, and the next month she is heard from the chair.

const SEAT := "chancellor"
const QUEEN := "char_queen"

var root: GameRoot


## A month's end in the second year with the Chancellor gone, and no other matter at the court.
func before_each() -> void:
	super()
	session.run(&"start_campaign", [42])
	session.fixture(func(s: GameState) -> void:
		s.tick = 14
		s.council_phase_kept = CouncilPhase.GUIDED   # the council proposes orders for ever
		s.metrics["treasury"] = 60000.0
		s.metrics["grain"] = 60000.0
		EventEffects.apply("leave_court:%s:gone" % s.council[SEAT], s, session.kernel.data))
	__close_the_month()
	root = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	await __to_the_court()


func __close_the_month() -> void:
	session.run(&"next_tick")
	session.fixture(func(s: GameState) -> void:
		s.debate = null
		s.pending_event = null)


func __to_the_court() -> void:
	root._switch_to(GameShell.State.COURT)
	(root.current_screen as CourtScreen).enter_court(null)
	await wait_process_frames(2)


## A click on `id`'s miniature; whether they stand on the stage with a matter of their own.
func __hear(id: String) -> bool:
	root.audience_with(id)
	return await wait_until(func() -> bool:
		var stage := root.current_screen as ConversationScene
		var beat := stage.current_beat() as ConversationBeats.OfMinister if stage != null else null
		return beat != null and beat.portrait_id == id, 5.0)


func test_a_click_seats_the_queen_and_she_is_heard_from_the_chair() -> void:
	assert_true(await __hear(String(session.kernel.state.council["steward"])), "the Steward speaks")
	var stage := root.current_screen as ConversationScene
	var offers: Array = stage.reply_buttons().filter(func(b: Node) -> bool:
		var sug: Dictionary = b.get_parent().get_meta("offer", {})
		return not sug.is_empty() and (sug["request"] as ActionRequest).params.get("candidate", "") == QUEEN)
	assert_eq(offers.size(), 1, "and asks for the Queen")
	if offers.is_empty():
		return
	(offers[0] as BaseButton).pressed.emit()
	await wait_process_frames(3)
	assert_eq(String(session.kernel.state.council.get(SEAT, "")), QUEEN)
	for sug: Dictionary in session.kernel.current_report.suggestions:
		if (sug["request"] as ActionRequest).action_code == CouncilSeats.RECRUIT:
			assert_false(SuggestionGenerator.holds(session.kernel.data, session.kernel.state, sug), "nobody else is offered the chair")
	session.fixture(func(s: GameState) -> void: s.metrics["unrest"] = 90.0)
	__close_the_month()
	await __to_the_court()
	assert_true(await __hear(QUEEN), "the Queen speaks of the unrest")
