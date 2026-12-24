extends SessionTest
## The chapter's cards in the game (ChapterCard, ShellCards): each comes at its place in a
## played reign, once, also after a save is loaded there. tests/kernel/test_chapter_cards.gd
## holds the rules of when a card is due.

const PICTURE := "events/illustrations/c0_01.png"
const ENDING := "c0_15"

var root: GameRoot


func before_each() -> void:
	__pictures(PICTURE)
	root = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)


func after_all() -> void:
	__pictures("")


func __pictures(file: String) -> void:
	for row: Dictionary in session.kernel.data.chapter_cards:
		row["picture"] = file


func __title() -> String:
	return (root.cards.card().get_node("%Title") as Label).text


func __line() -> String:
	return (root.cards.card().get_node("%Line") as Label).text


func __go_on() -> void:
	(root.cards.card().get_node("%Continue") as Button).pressed.emit()


func __key(code: Key) -> InputEventKey:
	var key := InputEventKey.new()
	key.keycode = code
	key.pressed = true
	return key


## Take the Throne, and every page of the opening narration.
func __through_the_opening() -> void:
	await root.begin_new_reign()
	assert_false(root.cards.stands(), "the narration comes first")
	(root.current_screen as ConversationScene).finished.emit()


## The first act's ending on the table, answered in the talk with whoever brings it.
func __answer_the_ending() -> void:
	session.fixture(func(s: GameState) -> void:
		s.tick = 12
		s.pending_event = null
		s.event_state["scheduled"] = [{"event_id": ENDING, "due_tick": 12}]
		EventSystem.new(session.kernel.data).roll(s))
	assert_eq(PendingEvent.id_of(session.kernel.state.pending_event), ENDING)
	var stage := __talk()
	assert_false(root.cards.stands(), "not before the answer")
	await session.ask(&"apply_event_choice", ["on"])
	assert_false(root.cards.stands(), "nor while the talk stands")
	stage.finished.emit()


func __talk() -> ConversationScene:
	root.audience_with(ConversationBeats.event_presenter(session.kernel.state, session.kernel.data))
	return root.current_screen as ConversationScene


func test_the_title_card_comes_after_the_narration_and_once() -> void:
	await __through_the_opening()
	assert_true(root.cards.stands())
	assert_eq([__title(), __line()], ["Prologue", "The Bond of the Louthton"])
	__go_on()
	assert_false(root.cards.stands())
	root._on_conversation_finished()
	assert_false(root.cards.stands(), "the next talk does not bring it back")


func test_act_one_closes_with_its_card_after_the_ending_is_answered() -> void:
	await __through_the_opening()
	__go_on()
	await __answer_the_ending()
	assert_true(root.cards.stands())
	assert_eq([__title(), __line()], ["Act I · The Bond of the Louthton", "The stores are full, and the valley is quiet."])
	__go_on()
	root._on_conversation_finished()
	assert_false(root.cards.stands())


func test_a_save_made_under_a_card_brings_it_back_and_one_made_after_does_not() -> void:
	await __through_the_opening()
	__go_on()
	await __answer_the_ending()
	assert_true(session.run(&"save_campaign", [session.save_path, session.clock.resume_speed]))
	root.restart_reign()
	assert_false(root.cards.stands(), "not over the title")
	await root.load_saved_reign()
	assert_true(root.cards.stands())
	assert_eq(__title(), "Act I · The Bond of the Louthton")
	__go_on()
	assert_true(session.run(&"save_campaign", [session.save_path, session.clock.resume_speed]))
	await root.load_saved_reign()
	assert_false(root.cards.stands())


func test_no_day_runs_behind_a_card_and_no_key_reaches_under_it() -> void:
	await __through_the_opening()
	session.clock.set_speed(1)
	assert_false(root.day.time_may_run())
	root.cards.card()._input(__key(KEY_R))
	assert_true(root.cards.stands(), "R does not restart the reign under it")
	assert_true(get_viewport().is_input_handled())
	root.toggle_pause_menu()
	root.cards.card()._input(__key(KEY_SPACE))
	assert_true(root.cards.stands(), "the keys are the pause menu's while it is open")
	assert_gt(root.pause_menu().get_index(), root.cards.card().get_index(), "which opens over the card")
	root.toggle_pause_menu()
	root.cards.card()._input(__key(KEY_SPACE))
	assert_false(root.cards.stands(), "Space goes on")
	assert_true(root.day.time_may_run())


func test_a_card_without_a_picture_is_not_shown() -> void:
	__pictures("")
	await __through_the_opening()
	assert_false(root.cards.stands())


func test_a_card_that_stands_follows_the_language() -> void:
	await __through_the_opening()
	TranslationServer.set_locale("zh")
	var said := __title()
	TranslationServer.set_locale("en")
	assert_eq(said, "序章")
	assert_eq(__title(), "Prologue")
