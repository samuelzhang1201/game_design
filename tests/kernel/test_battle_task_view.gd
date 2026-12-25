extends GutTest
## BattlePresentation.task_view / task_quote: the WAR ROOM task block's facts.
const SuiteData := preload("res://tests/suite_data.gd")

func _fixture() -> Dictionary:
	var repo := SuiteData.repo()
	var state := SuiteData.summoned(repo, SuiteData.campaign(repo, 944))
	var codes := state.regiments.keys()
	codes.sort()
	var enemy := String(state.foes.keys()[0])
	var at := ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, state, Units.row(repo, String(codes[0]), state)))
	state.battles = [Battle.from_dict({"id": 944, "att": [codes[0], codes[1]], "def": [enemy], "rounds": 0,
		"town": "", "place_x_m": at.x, "place_y_m": at.y})]
	state.king_state.x_m = 100000000
	state.king_state.y_m = 100000000
	state.metrics.treasury = 100
	repo.courier_kinds.ordinary.gold = 2
	return {"repo": repo, "state": state, "a": String(codes[0]), "b": String(codes[1]),
		"spare": String(codes[2]), "enemy": enemy}

func _send(f: Dictionary, quote: TaskView.Quote) -> OrderOutcome:
	return ActionSystem.new(f.repo).execute(quote.request, f.state)

func _words(f: Dictionary, message: Variant) -> String:
	return Words.text(f.repo, f.state, message)

func test_view_is_empty_off_the_field_and_for_a_foe() -> void:
	var f := _fixture()
	assert_null(BattlePresentation.task_view(f.repo, f.state, f.spare))
	assert_null(BattlePresentation.task_view(f.repo, f.state, f.enemy))
	assert_null(BattlePresentation.task_quote(f.repo, f.state, f.spare, "defend").request)

func test_view_lists_tasks_and_opponents() -> void:
	var f := _fixture()
	var view := BattlePresentation.task_view(f.repo, f.state, f.a)
	assert_eq(view.battle_id, 944)
	assert_eq(view.tasks.size(), f.repo.battle_behaviors.size())
	assert_eq([view.tasks[0].id, _words(f, view.tasks[0].label)], ["charge", "Frontal charge"])
	assert_eq(view.targets.size(), 1)
	assert_eq(view.targets[0].id, f.enemy)
	assert_null(view.current)
	assert_eq(view.pending.size(), 0)

func test_remote_quote_is_what_executing_it_spends_and_status_turns_received() -> void:
	var f := _fixture()
	var quote := BattlePresentation.task_quote(f.repo, f.state, f.a, "flank", f.enemy)
	assert_eq(quote.reason, Msg.ok())
	assert_eq([quote.filing_gold, quote.courier_gold, quote.local], [1, 2, false])
	assert_true(_send(f, quote).ok)
	assert_eq(int(f.state.metrics.treasury), 100 - 1 - 2, "the quote is the real spend")
	var view := BattlePresentation.task_view(f.repo, f.state, f.a)
	assert_eq(view.pending.size(), 1)
	assert_eq([_words(f, view.pending[0].task), _words(f, view.pending[0].target), view.pending[0].status],
		["Flank attack", Units.label_of(f.repo, f.enemy, f.state), "pending"])
	# a second task the same day joins the waiting courier: filing only, a fresh request id
	var again := BattlePresentation.task_quote(f.repo, f.state, f.a, "defend")
	assert_ne(again.request.params.request_id, quote.request.params.request_id)
	assert_eq([again.filing_gold, again.courier_gold], [1, 0])
	assert_true(_send(f, again).ok)
	assert_eq(int(f.state.metrics.treasury), 96)
	assert_eq(CourierSystem.deliver(f.repo, f.state, f.state.couriers[0]).type, "delivered")
	view = BattlePresentation.task_view(f.repo, f.state, f.a)
	assert_eq([_words(f, view.current.task), view.current.status], ["Steady defence", "received"])
	assert_eq(view.pending.size(), 0)

func test_local_quote_costs_filing_only_and_cancel_quotes_its_own_action() -> void:
	var f := _fixture()
	var at := ArmyRoute.pack_to_metres(f.repo, ArmyRoute.position_of(f.repo, f.state, Units.row(f.repo, f.a, f.state)))
	f.state.king_state.x_m = at.x
	f.state.king_state.y_m = at.y
	var quote := BattlePresentation.task_quote(f.repo, f.state, f.a, "defend")
	assert_eq([quote.filing_gold, quote.courier_gold, quote.local], [1, 0, true])
	assert_true(_send(f, quote).ok)
	assert_eq(Words.text(f.repo, f.state, BattlePresentation.task_view(f.repo, f.state, f.a).current.task), "Steady defence")
	var cancel := BattlePresentation.task_quote(f.repo, f.state, f.a, "cancel")
	assert_eq(cancel.request.action_code, "BATTLE_TASK_CANCEL")
	assert_false(cancel.request.params.has("task"))
	assert_eq(cancel.reason, Msg.ok())
	assert_true(_send(f, cancel).ok)
	assert_null(BattlePresentation.task_view(f.repo, f.state, f.a).current)
	assert_eq(int(f.state.metrics.treasury), 98)

func test_quote_reason_is_action_system_validate_for_every_formation() -> void:
	var f := _fixture()
	var actions := ActionSystem.new(f.repo)
	for shape: String in f.repo.battle_formations:
		var quote := BattlePresentation.task_quote(f.repo, f.state, f.a, "defend", "", shape)
		assert_eq(quote.request.params.formation, shape)
		assert_eq(quote.reason, actions.validate(ActionRequest.make("BATTLE_TASK", quote.request.params), f.state))
	f.state.metrics.treasury = 2
	assert_eq(BattlePresentation.task_quote(f.repo, f.state, f.a, "defend").reason,
		Msg.make("order.refused.task_no_fee"))

func test_lapsed_task_shows_its_reason() -> void:
	var f := _fixture()
	assert_true(_send(f, BattlePresentation.task_quote(f.repo, f.state, f.a, "flank", f.enemy)).ok)
	f.state.battles[0].talk.parley = ParleyTerms.from_dict({"agreed": {"ceasefire": {"policy": "protect"}}})
	assert_eq(CourierSystem.deliver(f.repo, f.state, f.state.couriers[0]).type, "lapsed")
	var view := BattlePresentation.task_view(f.repo, f.state, f.a)
	assert_eq(view.refused.status, "invalid")
	assert_eq(_words(f, view.refused.reason), _words(f, Msg.make("order.refused.unit_task_forbidden")), "a ceasefire forbids the task at delivery")
