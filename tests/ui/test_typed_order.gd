extends SessionTest
## Session.submit_free_text: what a screen gets for a typed order (Session.OrderReply).


## A model that answers at once with what it is told to.
class Model:
	extends Node

	signal completed(ok: bool, raw: String)

	var answers := true
	var raw := ""


	func request_completion(_system: String, _user: String, _model: String, _json: bool) -> void:
		completed.emit(answers, raw)


var model: Model


func before_each() -> void:
	session.run(&"start_campaign", [42])
	model = Model.new()
	add_child_autofree(model)
	session.use_client_for_tests(model)


func _say(text: String) -> Session.OrderReply:
	var got: Array[Session.OrderReply] = []
	session.submit_free_text(text, func(reply: Session.OrderReply) -> void: got.append(reply))
	assert_eq(got.size(), 1, "one answer")
	return got[0]


func test_the_one_who_answers_is_named_and_a_refused_order_says_why() -> void:
	model.raw = JSON.stringify({"narrative": "It shall be so.",
		"impacts": {"actions": [{"action_code": "LAW_SET", "params": {"law": "nope", "value": "1"}}]}})
	var reply := _say("Hold the bridge.")
	assert_true(reply.is_ok(), str(reply.error))
	assert_eq(reply.said.text, "It shall be so.")
	var names := session.kernel.state.characters.values().map(func(c: Character) -> String: return c.display_name)
	assert_true(reply.said.speaker in names, reply.said.speaker)
	assert_eq(reply.done.executed.size(), 0)
	assert_eq(reply.done.rejected.size(), 1)
	assert_eq(reply.done.rejected[0].error, Msg.make("order.refused.law_unknown", {"law_id": "nope"}))


func test_no_answer_from_the_model_is_a_refusal() -> void:
	model.answers = false
	var reply := _say("Hold the bridge.")
	assert_false(reply.is_ok())
	assert_null(reply.done)
	assert_null(reply.said)


func test_the_council_hears_so_many_orders_a_month() -> void:
	model.raw = JSON.stringify({"narrative": "Aye.", "impacts": {}})
	for i in int(session.kernel.data.bal("prompt_calls_per_tick")):
		assert_true(_say("Hold the bridge.").is_ok())
	assert_eq(_say("Hold the bridge.").error, Msg.make("ui.court.prompt_cap"))
