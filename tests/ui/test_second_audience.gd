extends SessionTest
## An audience asked for by a click on a councillor's miniature by the seal: the one
## clicked says their words at the first click, on the court or on a stage already open,
## wherever the player stands. Driven through real mouse presses, with the queue's own
## timing (a command is answered on a later frame, as in the game).


## GUT's own window is a CanvasLayer over the game: it would take the clicks, so it
## steps aside while these tests click.
var _gut_layer: CanvasLayer


func before_each() -> void:
	_gut_layer = get_tree().root.find_child("GutLayer", true, false) as CanvasLayer
	if _gut_layer != null:
		_gut_layer.visible = false


func after_each() -> void:
	if _gut_layer != null:
		_gut_layer.visible = true
	session.pump_on_send = true
	if session.kernel.state != null:
		session.clock.set_speed(0)


## The court in a month two ministers have a matter, nothing waiting on the table.
func _court() -> GameRoot:
	session.run(&"start_campaign", [42])
	for i in 24:
		session.run(&"next_tick")
		if session.kernel.state.pending_event != null:
			session.run(&"apply_event_choice", [session.kernel.state.pending_event.choices[0].choice_id])
		if session.kernel.state.pending_event == null and _waiting().size() >= 2:
			break
	assert_gte(_waiting().size(), 2, "a month with two matters")
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	(r.current_screen as CourtScreen).enter_court(null)
	await wait_process_frames(2)
	session.pump_on_send = false
	return r


func _waiting() -> Array[String]:
	return ConversationBeats.waiting(session.kernel.current_report, session.kernel.state, session.kernel.data)


## A real left click on `id`'s miniature by the seal of the screen that shows.
func _click_councillor(r: GameRoot, id: String) -> void:
	var seal := r.reign_screen().council_handle() as WaxSeal
	assert_true(seal.is_visible_in_tree(), "the seal is there to be clicked")
	var at: Vector2 = seal.get_global_transform_with_canvas() * seal.mini_centres()[seal.council_ids().find(id)]
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		e.global_position = at
		r.get_viewport().push_input(e, true)   # `at` is on the canvas, whatever the window's size
		await wait_process_frames(1)
	await wait_process_frames(3)


## The sheet holds `id`'s matter: their name, their words and every offer of theirs.
func _assert_heard(r: GameRoot, id: String) -> void:
	var stage := r.current_screen as ConversationScene
	assert_not_null(stage, "the talk is open")
	if stage == null:
		return
	var beat := stage.current_beat() as ConversationBeats.OfMinister
	assert_not_null(beat, "a minister's matter is on the sheet")
	if beat == null:
		return
	assert_eq(beat.portrait_id, id)
	assert_eq(stage.sheet_name(), Words.person_name(session.kernel.data, session.kernel.state, id))
	assert_ne(stage.speech_text().strip_edges(), "", "their words are on the sheet")
	var offers := 0
	for button: Button in stage.reply_buttons():
		if not button.is_queued_for_deletion() and button.get_parent().get_parent().is_visible_in_tree():
			offers += 1
	assert_eq(offers, beat.suggestions.size(), "with what they offer")


func test_a_second_minister_is_heard_at_the_first_click() -> void:
	var r: GameRoot = await _court()
	var first := _waiting()[0]
	var second := _waiting()[1]
	await _click_councillor(r, first)
	_assert_heard(r, first)
	await _click_councillor(r, second)
	_assert_heard(r, second)
	await _click_councillor(r, first)
	_assert_heard(r, first)


func test_a_minister_in_another_room_is_heard_at_the_first_click() -> void:
	var r: GameRoot = await _court()
	session.run(&"move_to", ["royal_apartments"])
	await wait_process_frames(2)
	var first := _waiting()[0]
	await _click_councillor(r, first)
	await wait_process_frames(3)
	_assert_heard(r, first)


## The one picked out to talk to does not hide the next matter of a council.
func test_the_next_matter_of_a_council_is_not_hidden_by_who_was_picked_out() -> void:
	var r: GameRoot = await _court()
	var first := _waiting()[0]
	var second := _waiting()[1]
	r._switch_to(GameShell.State.CONVERSATION)
	var stage := r.current_screen as ConversationScene
	var beats: Array[ConversationBeats.Beat] = [
		ConversationBeats.OfMinister.of(first, "The granaries are low."),
		ConversationBeats.OfMinister.of(second, "The walls are old.")]
	stage.start(beats, session.kernel.current_report)
	await wait_process_frames(2)
	await _click_councillor(r, first)
	_assert_heard(r, first)
	stage.continue_button().pressed.emit()
	await wait_process_frames(3)
	_assert_heard(r, second)


## A matter that falls while the talk is open is its presenter's: their click brings it up,
## the scene and its choices, whoever was being heard.
func test_an_event_that_falls_during_a_talk_is_heard_from_its_presenter() -> void:
	var r: GameRoot = await _court()
	await _click_councillor(r, _waiting()[0])
	session.pump_on_send = true
	session.fixture(func(st: GameState) -> Variant: return session.kernel.engine.events._fire("ev_01", st))
	session.pump_on_send = false
	await wait_process_frames(2)
	var presenter := ConversationBeats.event_presenter(session.kernel.state, session.kernel.data)
	await _click_councillor(r, presenter)
	var stage := r.current_screen as ConversationScene
	assert_true(stage.current_beat() is ConversationBeats.OfEvent, "the event is on the sheet")
	assert_ne(stage.speech_text().strip_edges(), "", "with its scene")
	assert_gt(stage.reply_buttons().size(), 1, "and its choices")
