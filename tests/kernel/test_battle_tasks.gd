extends GutTest

const SuiteData := preload("res://tests/suite_data.gd")

func _fixture() -> Dictionary:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 944)
	var codes := state.regiments.keys()
	codes.sort()
	var enemy := String(state.foes.keys()[0])
	var battle := Battle.from_dict({"id": 944, "att": [codes[0], codes[1]], "def": [enemy], "rounds": 0,
		"place_x_m": 0, "place_y_m": 0})
	state.battles.assign([battle])
	return {"repo": repo, "state": state, "a": String(codes[0]), "b": String(codes[1]),
		"enemy": enemy, "battle": battle}

func _order(f: Dictionary, id: String, kind := "flank", unit := "") -> Dictionary:
	return {"id": id, "unit": f.a if unit == "" else unit, "battle_id": 944,
		"task": kind, "formation": "", "target_unit": f.enemy, "source": "player", "issuer": ""}

func test_pending_warrants_replace_only_on_delivery_and_ignore_late_orders() -> void:
	var f := _fixture()
	var first := BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "first")).task
	var second := BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "second", "defend")).task
	assert_eq(first.sequence, 1)
	assert_eq(second.sequence, 2)
	assert_null(BattleTaskSystem.current(f.state, f.a))
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "second").status, "received")
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "first").status, "superseded")
	assert_eq(BattleTaskSystem.current(f.state, f.a).request.task, "defend")
	assert_eq(BattleTaskSystem.current(f.state, f.a).sequence, 2)
	assert_false(not f.battle.conduct.unit_formations.is_empty(), "no task reforms a unit")

func test_json_retry_preserves_original_request_receipt_and_sequence() -> void:
	var f := _fixture()
	var order := _order(f, "same")
	var pending := BattleTaskSystem.issue_task(f.repo, f.state, order).task
	assert_eq(BattleTaskSystem.issue_task(f.repo, f.state, order).task, pending)
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	var received := BattleTaskSystem.deliver_task(f.repo, restored, "same")
	assert_eq(received.status, "received")
	var before: Dictionary = restored.to_dict()
	assert_eq(BattleTaskSystem.deliver_task(f.repo, restored, "same"), received)
	assert_eq(BattleTaskSystem.issue_task(f.repo, restored, order).task, received)
	assert_eq(restored.to_dict(), before)
	order.task = "defend"
	assert_false(BattleTaskSystem.issue_task(f.repo, restored, order).is_ok())
	assert_eq(restored.to_dict(), before)
	var other := _order(f, "same", "defend", f.b)
	assert_false(BattleTaskSystem.issue_task(f.repo, restored, other).is_ok())
	var legacy: Dictionary = f.state.to_dict()
	legacy.erase("unit_tasks")
	assert_eq(GameState.from_dict(legacy).get("unit_tasks"), {})

func test_general_can_assign_b_but_cannot_replace_player_task_a() -> void:
	var f := _fixture()
	var person := String(f.state.military_rosters[f.a].commander_id)
	f.battle.att.commander = person
	Regiment.edit_of(f.state, f.a).morale = 1
	BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "royal"))
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "royal").status, "received", "risk does not veto receipt")
	var general := _order(f, "general-a", "defend")
	general.source = "general"
	general.issuer = person
	assert_false(BattleTaskSystem.issue_task(f.repo, f.state, general).is_ok())
	general.unit = f.b
	general.id = "general-b"
	assert_true(BattleTaskSystem.issue_task(f.repo, f.state, general).is_ok())
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "general-b").status, "received")
	assert_eq(BattleTaskSystem.current(f.state, f.a).request.task, "flank")
	assert_eq(BattleTaskSystem.current(f.state, f.b).request.task, "defend")

func test_law_membership_and_authority_are_rechecked_at_delivery() -> void:
	var f := _fixture()
	f.battle.talk.parley = ParleyTerms.from_dict({"agreed": {"ceasefire": {"policy": "protect"}}})
	assert_false(BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "blocked")).is_ok())
	f.battle.talk.parley = null
	BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "later-law"))
	f.battle.talk.parley = ParleyTerms.from_dict({"agreed": {"ceasefire": {"policy": "protect"}}})
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "later-law").status, "invalid")
	assert_null(BattleTaskSystem.current(f.state, f.a))
	f.battle.talk.parley = null
	BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "left"))
	f.battle.att.units.erase(f.a)
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "left").status, "invalid")
	f.battle.att.units.append(f.a)
	var person := String(f.state.military_rosters[f.a].commander_id)
	f.battle.att.commander = person
	var order := _order(f, "general", "defend", f.b)
	order.source = "general"
	order.issuer = person
	BattleTaskSystem.issue_task(f.repo, f.state, order)
	f.battle.att.commander = ""
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "general").status, "invalid")

func test_new_royal_delivery_invalidates_pending_general_without_affecting_current() -> void:
	var f := _fixture()
	var person := String(f.state.military_rosters[f.a].commander_id)
	f.battle.att.commander = person
	var general := _order(f, "general", "defend")
	general.source = "general"
	general.issuer = person
	BattleTaskSystem.issue_task(f.repo, f.state, general)
	BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "royal"))
	BattleTaskSystem.deliver_task(f.repo, f.state, "royal")
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "general").status, "superseded")
	assert_eq(BattleTaskSystem.current(f.state, f.a).request.id, "royal")

func _ready_for_wedge(f: Dictionary) -> void:
	Regiment.edit_of(f.state, f.a).morale = 100
	Regiment.edit_of(f.state, f.a).training = 100
	for arm: String in f.repo.arms:
		Unit.edit_of(f.state, f.a).set_men(arm, 0)
	Unit.edit_of(f.state, f.a).infantry = 600

func test_seven_tasks_are_received_and_any_formation_is_refused() -> void:
	var f := _fixture()
	_ready_for_wedge(f)
	var kinds: Array = f.repo.get("battle_behaviors").keys()
	kinds.sort()
	assert_eq(kinds, ["advance", "charge", "defend", "flank", "guard_flank", "pursue", "retreat"])
	for kind: String in kinds:
		for formation: String in f.repo.battle_formations:
			var order := _order(f, kind + ":" + formation, kind)
			order.formation = formation
			var refused := BattleTaskSystem.issue_task(f.repo, f.state, order)
			assert_eq(refused.error, Msg.make(BattleFormation.RETIRED), "formations are retired (R-H)")
		assert_true(BattleTaskSystem.issue_task(f.repo, f.state, _order(f, kind, kind)).is_ok())
		assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, kind).status, "received")
		assert_eq(BattleTaskSystem.current(f.state, f.a).request.task, kind)
	assert_false(not f.battle.conduct.unit_formations.is_empty(), "no task reforms a unit")

func test_replacement_is_single_and_every_transition_has_causality() -> void:
	var f := _fixture()
	BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "one"))
	BattleTaskSystem.deliver_task(f.repo, f.state, "one")
	BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "two", "advance"))
	var replacement := BattleTaskSystem.deliver_task(f.repo, f.state, "two")
	assert_eq(replacement.status, "received")
	var ledger: UnitTasks = f.state.unit_tasks[f.a]
	assert_eq(ledger.current_id, "two")
	assert_eq(ledger.orders.one.status, "replaced")
	assert_eq(ledger.orders.two.status, "received")
	for task: UnitTask in ledger.orders.values():
		for entry in task.history:
			assert_false(Msg.is_blank(entry.reason))
			assert_eq(entry.day, f.state.absolute_day())
			assert_eq(entry.source, "player")

func test_unit_law_does_not_inherit_another_units_stricter_policy() -> void:
	var f := _fixture()
	f.state.law_in_force["unit:" + f.b] = LawsHeld.new({"battle_tactics": LawVersion.new("restrained", 100)})
	assert_true(BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "free-a", "charge")).is_ok())
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "free-a").status, "received")
	assert_false(BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "restricted-b", "charge", f.b)).is_ok())
	assert_false("charge" in BattleRules.legal_actions(f.repo, f.state, 944, "att"), "army-wide warrant retains its stricter intersection")
	assert_eq(BattleRules.legal_actions(f.repo, f.state, 944, "att", f.enemy), [])

func test_invalid_input_and_removed_targets_do_not_mutate_current_task() -> void:
	var f := _fixture()
	BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "keep", "defend"))
	BattleTaskSystem.deliver_task(f.repo, f.state, "keep")
	var saved: Dictionary = f.state.to_dict()
	for patch: Dictionary in [{"id": ""}, {"unit": f.enemy}, {"battle_id": 944.5},
			{"task": "unknown"}, {"formation": "circle"}, {"target_unit": f.a},
			{"source": "commander"}, {"source": "general", "issuer": "unknown"},
			{"sequence": 500}, {"issuer": []}, {3: "bad-key"}]:
		var invalid := _order(f, "bad")
		invalid.merge(patch, true)
		assert_false(BattleTaskSystem.issue_task(f.repo, f.state, invalid).is_ok())
		assert_eq(f.state.to_dict(), saved, "refusal is atomic")
	assert_null(BattleTaskSystem.deliver_task(f.repo, f.state, "missing"))
	var sent := _order(f, "lost-target")
	BattleTaskSystem.issue_task(f.repo, f.state, sent)
	sent.task = "retreat"
	Regiment.edit_of(f.state, f.enemy).tie.captured = true
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "lost-target").status, "invalid")
	assert_eq(BattleTaskSystem.current(f.state, f.a).request.id, "keep")
	var ledger: UnitTasks = f.state.unit_tasks[f.a]
	assert_eq(ledger.orders["lost-target"].request.task, "flank", "issued request is frozen")
	assert_eq(ledger.received_sequence, 1)

func test_general_dispatched_after_royal_order_cannot_replace_it_on_arrival() -> void:
	var f := _fixture()
	var person := String(f.state.military_rosters[f.a].commander_id)
	f.battle.att.commander = person
	BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "royal"))
	var general := _order(f, "general", "defend")
	general.source = "general"
	general.issuer = person
	assert_eq(BattleTaskSystem.issue_task(f.repo, f.state, general).task.sequence, 2)
	BattleTaskSystem.deliver_task(f.repo, f.state, "royal")
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "general").status, "invalid")
	assert_eq(BattleTaskSystem.current(f.state, f.a).request.id, "royal")

func test_stale_battle_membership_does_not_keep_missing_target_or_general_alive() -> void:
	var f := _fixture()
	BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "missing-target"))
	f.state.foes.erase(f.enemy)
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "missing-target").status, "invalid")
	assert_null(BattleTaskSystem.current(f.state, f.a))
	f = _fixture()
	var general := _order(f, "missing-general", "defend", f.b)
	general.source = "general"
	general.issuer = String(f.state.military_rosters[f.a].commander_id)
	f.battle.att.commander = general.issuer
	BattleTaskSystem.issue_task(f.repo, f.state, general)
	f.state.regiments.erase(f.a)
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "missing-general").status, "invalid")
	assert_null(BattleTaskSystem.current(f.state, f.b))

func test_generals_later_deployment_cannot_supersede_the_only_royal_warrant() -> void:
	var f := _fixture()
	BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "royal-first"))
	var general := _order(f, "general-second", "defend")
	general.source = "general"
	general.issuer = String(f.state.military_rosters[f.a].commander_id)
	f.battle.att.commander = general.issuer
	BattleTaskSystem.issue_task(f.repo, f.state, general)
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "general-second").status, "received")
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "royal-first").status, "received")
	assert_eq(BattleTaskSystem.current(f.state, f.a).request.id, "royal-first")
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	assert_eq(BattleTaskSystem.current(restored, f.a).to_dict(), BattleTaskSystem.current(f.state, f.a).to_dict())

func test_general_cannot_authorize_pursuit_without_a_players_contact_plan() -> void:
	var f := _fixture()
	var order := _order(f, "general-pursuit", "pursue")
	order.source = "general"
	order.issuer = String(f.state.military_rosters[f.a].commander_id)
	f.battle.att.commander = order.issuer
	assert_false(BattleTaskSystem.issue_task(f.repo, f.state, order).is_ok())
	order.source = "player"
	order.issuer = ""
	order.id = "royal-pursuit"
	assert_true(BattleTaskSystem.issue_task(f.repo, f.state, order).is_ok())
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "royal-pursuit").status, "received")

func test_task_formation_uses_the_existing_local_and_courier_delivery_adapter() -> void:
	for local: bool in [false, true]:
		var f := _fixture()
		BattleTaskSystem.issue_task(f.repo, f.state, _order(f, "transport"))
		var courier := Courier.new(1, "", f.a)
		var order := CourierOrder.UnitWarrant.new("transport")
		assert_eq(CourierArrivals.deliver_one(f.repo, f.state, courier, order, local).type, "delivered")
		assert_false(not f.battle.conduct.unit_formations.is_empty(), "a delivered task reforms no unit")
