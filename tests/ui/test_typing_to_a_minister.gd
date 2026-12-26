extends SessionTest
## A player can type to the council at any time: also where the kernel holds no month's report, in a
## reign whose first month has not closed and in one just loaded.


## A model that answers at once, and keeps the prompt it was given.
class Model:
	extends Node

	signal completed(ok: bool, raw: String)

	var asked: Array[String] = []


	func request_completion(system: String, _user: String, _model: String, _json: bool) -> void:
		asked.append(system)
		completed.emit(true, JSON.stringify({"narrative": "The gate is shut, my liege.", "impacts": {}}))


var model: Model


## Every reign makes its voice anew, so the model is given once the reign stands.
func _listen() -> void:
	model = Model.new()
	add_child_autofree(model)
	session.use_client_for_tests(model)


func test_words_typed_before_the_first_month_closes_are_answered() -> void:
	session.run(&"start_campaign", [42])
	assert_null(session.kernel.current_report, "no month has closed")
	_listen()
	var answers: Array = []
	for text: String in ["Shut the gate.", "And bar it."]:
		session.submit_free_text(text, func(reply: Variant) -> void: answers.append(reply))
	assert_eq(answers.size(), 2, "each is answered, and the first leaves the voice free for the second")
	assert_string_contains("".join(model.asked), "Current tick: %d." % session.kernel.state.tick)


func test_the_text_box_opens_again_in_a_loaded_reign() -> void:
	session.run(&"start_campaign", [42])
	session.run(&"next_tick")
	clear_event()
	assert_true(session.run(&"save_campaign", [session.save_path, 1]))
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	await root.load_saved_reign()
	await wait_process_frames(2)
	assert_not_null(session.kernel.current_report, "the month's report survives a save")
	_listen()
	var court := root.current_screen as CourtScreen
	court.free_text.text_submitted.emit("Shut the gate.")
	assert_true(court.free_text.editable, "at the court")
	root.audience_with(String(session.kernel.state.council["marshal"]))
	await wait_process_frames(2)
	var stage := root.current_screen as ConversationScene
	stage.text_box().text_submitted.emit("And bar it.")
	assert_true(stage.text_box().editable, "in an audience")
	assert_eq(model.asked.size(), 2)
