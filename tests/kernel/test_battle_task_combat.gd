extends GutTest
## What a unit's own battle order does to its day of fighting: whom it strikes, at what strength, what it
## pays and what the round keeps.
const SuiteData := preload("res://tests/suite_data.gd")
const Drawn := preload("res://tests/fixtures/battle_drawn_up.gd")

const MEN := 600


## Two foot units of the crown's, `a` in the middle file and `b` beside it, before two foes who hold.
## Nobody attacks without an order of his own. The day is one on which every unit eats.
func _fixture() -> Dictionary:
	var f := Drawn.draw_up(Drawn.field(SuiteData.repo(), 9443, ["infantry", "infantry"], ["infantry", "infantry"], MEN))
	f.battle.att.order.kind = "hold"
	f.state.day = 30
	f["a"] = f.att[0]
	f["b"] = f.att[1]
	f["enemy"] = f.def[0]
	f["other"] = f.def[1]
	return f

func _issue(f: Dictionary, id: String, task: String, unit := "") -> void:
	var result := BattleTaskSystem.issue_task(f.repo, f.state, {"id": id,
		"unit": f.a if unit == "" else unit, "battle_id": Drawn.ID, "task": task})
	assert_true(result.is_ok(), str(result.error))

## Takes `other` off the field: `b`, with nobody opposite it, joins `a`'s fight with `enemy`.
func _one_foe(f: Dictionary) -> void:
	f.battle.def.units.erase(f.other)
	BattleLines.release(f.battle, f.other)

func _receive(f: Dictionary, id: String) -> void:
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, id).status, "received")

func _action_factor(f: Dictionary, code: String) -> Dictionary:
	var strength := BattleRounds.unit_strength(f.repo, f.state, code, Callable(), false)
	for factor: Dictionary in strength.get("factors", []):
		if factor.category == "action": return factor
	return {}

func test_received_task_changes_only_recipient_and_cancellation_waits_for_receipt() -> void:
	var f := _fixture()
	_issue(f, "advance", "advance")
	assert_eq(_action_factor(f, f.a).source, "order:hold")
	_receive(f, "advance")
	assert_eq(_action_factor(f, f.a).source, "order:attack")
	assert_eq(_action_factor(f, f.b).source, "order:hold")
	_issue(f, "defend", "defend")
	assert_eq(_action_factor(f, f.a).source, "order:attack")
	_receive(f, "defend")
	assert_eq(_action_factor(f, f.a).source, "order:hold")
	_issue(f, "again", "flank")
	_receive(f, "again")
	_issue(f, "cancel", "cancel")
	assert_eq(_action_factor(f, f.a).source, "order:attack")
	_receive(f, "cancel")
	assert_eq(_action_factor(f, f.a).source, "order:hold")

func test_live_terms_and_charge_law_block_only_actual_actions() -> void:
	var f := _fixture()
	_issue(f, "charge", "charge")
	_receive(f, "charge")
	assert_eq(_action_factor(f, f.a).source, "order:attack")
	f.battle.talk.parley = ParleyTerms.from_dict({"agreed": {"tactics": {"policy": "restrained"}}})
	assert_eq(_action_factor(f, f.a).source, "order:hold")
	f.battle.talk.parley = null
	_issue(f, "advance", "advance")
	_receive(f, "advance")
	f.battle.talk.parley = ParleyTerms.from_dict({"agreed": {"ceasefire": {"policy": "protect"}}})
	var events: Array = []
	BattleSystem.fight(f.repo, f.state, f.battle, events)
	assert_eq(f.battle.rounds, 0)
	assert_eq(events, [])

func test_mixed_round_uses_unit_power_morale_and_extra_supplies_once_after_json() -> void:
	var f := _fixture()
	_one_foe(f)
	_issue(f, "advance", "advance")
	_receive(f, "advance")
	var before_a := int(f.state.regiments[f.a].supplies)
	var before_b := int(f.state.regiments[f.b].supplies)
	var reg := Units.row(f.repo, f.a, f.state)
	var bite := ArmyStores.day_bite(ArmyStores.supply_use(f.repo, reg, f.state), f.state.day)
	@warning_ignore("integer_division")
	var extra := (bite * int(f.repo.battle_orders.attack.extra_supply_permille) + 999) / 1000
	var expected: int = BattleRounds.unit_strength(f.repo, f.state, f.a, Callable(), true, [f.enemy]).power \
		+ BattleRounds.unit_strength(f.repo, f.state, f.b, Callable(), false, [f.enemy]).power
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	var events: Array = []
	var replay_events: Array = []
	BattleSystem.fight(f.repo, f.state, f.battle, events)
	BattleSystem.fight(f.repo, restored, BattleSystem.battle_by_id(restored, Drawn.ID), replay_events)
	assert_eq(f.battle.rounds, 1)
	assert_eq(events.map(func(e: Dictionary) -> String: return e.kind), ["round", "break"])
	if events.is_empty(): return
	assert_eq(events[0].att_power, expected, "one attacks, the holder beside it defends")
	assert_eq(events[0].costs.size(), 1)
	assert_eq(int(f.state.regiments[f.a].supplies), before_a - extra)
	assert_eq(int(f.state.regiments[f.b].supplies), before_b)
	assert_eq(SaveLoad.state_hash(restored), SaveLoad.state_hash(f.state), "the whole JSON state")
	var saved: Dictionary = f.state.to_dict()
	BattleSystem.fight(f.repo, f.state, f.battle, events)
	assert_eq(f.state.to_dict(), saved)

func test_empty_tasked_unit_falls_back_without_stopping_other_tasked_unit() -> void:
	var f := _fixture()
	_issue(f, "a", "advance")
	_receive(f, "a")
	_issue(f, "b", "advance", f.b)
	_receive(f, "b")
	Regiment.edit_of(f.state, f.a).supplies = 0
	var events: Array = []
	BattleSystem.fight(f.repo, f.state, f.battle, events)
	assert_eq(f.battle.rounds, 1)
	assert_eq(events.size(), 1)
	if events.is_empty(): return
	assert_eq(events[0].costs.map(func(cost: Dictionary) -> String: return cost.code), [f.b])
	assert_eq(events[0].pairs.map(func(pair: Dictionary) -> String: return pair.att), [f.b], "only the fight that somebody can afford")
	assert_eq(_action_factor(f, f.a).source, "order:hold")
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.a).reason, Msg.make("battle.reason.task_holds"))

func test_task_morale_uses_existing_hold_reduction_once() -> void:
	var f := _fixture()
	_one_foe(f)
	_issue(f, "advance", "advance")
	_receive(f, "advance")
	for code: String in [f.a, f.b]:
		Regiment.edit_of(f.state, code).stance = "steady"
	for tier: Dictionary in f.repo.battle_outcomes:
		tier.attacker_morale = -10
		tier.defender_morale = -10
		tier.rout = "none"
	var events: Array = []
	BattleSystem.fight(f.repo, f.state, f.battle, events)
	assert_eq(int(f.state.regiments[f.a].morale), 90, "attack: -10 * 1000 / 1000")
	assert_eq(int(f.state.regiments[f.b].morale), 92, "hold: -10 * 800 / 1000")

func test_failed_personnel_commit_keeps_task_actions_draw_and_costs_through_json() -> void:
	var f := _fixture()
	_issue(f, "advance", "advance")
	_receive(f, "advance")
	for tier: Dictionary in f.repo.battle_outcomes:
		tier.attacker_loss_permille = 100
		tier.defender_loss_permille = 1000
		tier.rout = "none"
	var spoilt := Drawn.spoil(f.state, f.enemy)
	var food := int(f.state.regiments[f.a].supplies)
	var events: Array = []
	assert_true(BattleSystem.fight(f.repo, f.state, f.battle, events).has("error"))
	assert_eq(int(f.state.regiments[f.a].supplies), food)
	var draw: Dictionary = f.state.rng.to_dict()
	var pending: Dictionary = f.battle.pending_round.to_dict()
	assert_true(BattleSystem.fight(f.repo, f.state, f.battle, events).has("error"))
	assert_eq(f.state.rng.to_dict(), draw)
	assert_eq(f.battle.pending_round.to_dict(), pending)
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	Drawn.mend(f.state, spoilt)
	Drawn.mend(restored, spoilt)
	var replay: Array = []
	BattleSystem.fight(f.repo, restored, BattleSystem.battle_by_id(restored, Drawn.ID), replay)
	BattleSystem.fight(f.repo, f.state, f.battle, events)
	assert_eq(SaveLoad.state_hash(restored), SaveLoad.state_hash(f.state), "the whole JSON state")
	assert_eq(f.state.rng.to_dict(), draw)
	assert_eq(int(f.state.regiments[f.a].supplies), food - int(pending.costs[0].supplies))

func test_live_unit_law_and_stale_battle_task_are_isolated() -> void:
	var f := _fixture()
	_issue(f, "a", "charge")
	_receive(f, "a")
	_issue(f, "b", "charge", f.b)
	_receive(f, "b")
	f.state.law_in_force["unit:" + f.a] = LawsHeld.new({"battle_tactics": LawVersion.new("restrained", 100)})
	assert_eq(_action_factor(f, f.a).source, "order:hold")
	assert_eq(_action_factor(f, f.b).source, "order:attack")
	f.battle.id = Drawn.ID + 1
	assert_eq(_action_factor(f, f.b).source, "order:hold")

func test_missing_or_captured_target_suspends_attack_without_mutating_task() -> void:
	var f := _fixture()
	var sent := BattleTaskSystem.issue_task(f.repo, f.state, {"id": "target", "unit": f.a,
		"battle_id": Drawn.ID, "task": "flank", "target_unit": f.enemy})
	assert_true(sent.is_ok(), str(sent.error))
	_receive(f, "target")
	var before: Dictionary = StateRecord.save_table(f.state.unit_tasks)
	Regiment.edit_of(f.state, f.enemy).tie.captured = true
	assert_eq(_action_factor(f, f.a).source, "order:hold")
	Regiment.edit_of(f.state, f.enemy).tie.captured = false
	f.battle.def.units.clear()
	assert_eq(_action_factor(f, f.a).source, "order:hold")
	assert_eq(StateRecord.save_table(f.state.unit_tasks), before)

func test_actual_retreat_cannot_resume_attack_from_a_task() -> void:
	var f := _fixture()
	_issue(f, "a", "advance")
	_receive(f, "a")
	f.battle.att.order.kind = "attack"
	Regiment.edit_of(f.state, f.a).tie.battle_retreat = true
	assert_eq(_action_factor(f, f.a).source, "order:retreat")

func test_received_attack_uses_reserved_recipient_and_hold_excludes_its_attack_cost() -> void:
	var f := _fixture()
	_issue(f, "advance", "advance")
	_receive(f, "advance")
	var expected: int = BattleRounds.unit_strength(f.repo, f.state, f.a, Callable(), true).power
	f.battle.ground.reserves = {f.a: {"reason": "Held until ordered forward"}}
	assert_eq(BattleRounds.side_power(f.repo, f.state, [f.a], Callable(), false), expected)
	f.battle.ground.reserves = {}
	_issue(f, "defend", "defend")
	_receive(f, "defend")
	f.battle.att.order.kind = "attack"
	var events: Array = []
	BattleSystem.fight(f.repo, f.state, f.battle, events)
	events = events.filter(func(event: Dictionary) -> bool: return event.kind == "round")
	assert_eq(events.size(), 1)
	if events.is_empty(): return
	assert_eq(events[0].costs.size(), 1)
	assert_eq(events[0].costs[0].code, f.b)

func test_an_advance_follows_a_side_that_leaves_but_not_one_unit_that_does() -> void:
	var f := _fixture()
	_issue(f, "advance", "advance")
	_receive(f, "advance")
	Regiment.edit_of(f.state, f.enemy).tie.battle_retreat = true
	assert_null(Drawn.pair_of(f, f.enemy), "one foe who draws off is left to go")
	Regiment.edit_of(f.state, f.enemy).tie.unset("battle_retreat")
	f.battle.def.order.kind = "retreat"
	assert_eq(Drawn.context(f, f.enemy).kind, "pursuit")
	assert_null(BattleRounds.unit_action(f.repo, f.state, f.battle, f.a).pursuit)

func test_legacy_pending_round_keeps_side_effects_and_new_plan_freezes_received_action() -> void:
	var f := _fixture()
	_issue(f, "advance", "advance")
	_receive(f, "advance")
	f.battle.pending_round = PendingRound.from_dict({"roll": 53})
	assert_eq(_action_factor(f, f.a).source, "order:hold", "old plans did not execute unit tasks")
	f.battle.pending_round = PendingRound.from_dict({"roll": 53,
		"unit_actions": {f.a: {"kind": "attack", "task_id": "advance", "reason": "Frozen received advance"}}})
	_issue(f, "defend", "defend")
	_receive(f, "defend")
	assert_eq(_action_factor(f, f.a).source, "order:attack", "receipt cannot rewrite a planned round")
	f.battle.pending_round = null
	assert_eq(_action_factor(f, f.a).source, "order:hold", "the next round uses the new receipt")

func test_holding_cavalry_lends_no_shock_to_the_foot_beside_it() -> void:
	var f := _fixture()
	_one_foe(f)
	Drawn.set_arm(f.repo, f.state, f.a, "cavalry", MEN)
	_issue(f, "foot", "advance", f.b)
	_receive(f, "foot")
	assert_eq(Drawn.pair_of(f, f.enemy).att_flank, [f.b])
	assert_eq(Drawn.context(f, f.enemy).kind, "melee", "horse that hold their ground charge nobody")
	_issue(f, "mounted", "advance", f.a)
	_receive(f, "mounted")
	assert_eq(Drawn.context(f, f.enemy).kind, "shock")

func test_successful_task_attack_commits_reserve_after_failed_round_retry() -> void:
	var f := _fixture()
	_issue(f, "advance", "advance")
	_receive(f, "advance")
	f.battle.ground.reserves = {f.a: {"reason": "Awaiting commitment"}}
	for tier: Dictionary in f.repo.battle_outcomes:
		tier.attacker_loss_permille = 10
		tier.defender_loss_permille = 10
		tier.rout = "none"
	var spoilt := Drawn.spoil(f.state, f.enemy)
	var events: Array = []
	assert_true(BattleSystem.fight(f.repo, f.state, f.battle, events).has("error"))
	assert_true(f.battle.ground.reserves.has(f.a), "failed rounds do not commit reserves")
	Drawn.mend(f.state, spoilt)
	BattleSystem.fight(f.repo, f.state, f.battle, events)
	assert_false(f.battle.ground.reserves.has(f.a), "an actual attack commits this reserve")
	_issue(f, "cancel", "cancel")
	_receive(f, "cancel")
	f.battle.att.order.kind = "attack"
	assert_gt(BattleRounds.side_power(f.repo, f.state, [f.a], Callable(), true), 0,
		"cancelling the task cannot return a committed unit to reserve")

func test_pursuit_waits_for_receipt_and_a_withdrawing_enemy() -> void:
	var f := _fixture()
	_issue(f, "pursue", "pursue")
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.a).kind, "hold")
	_receive(f, "pursue")
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.a).kind, "hold")
	Regiment.edit_of(f.state, f.enemy).tie.battle_retreat = true
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.a).kind, "attack")
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.b).kind, "hold")
	assert_eq(Drawn.context(f, f.enemy).kind, "pursuit")
	Regiment.edit_of(f.state, f.a).supplies = 0
	assert_null(Drawn.pair_of(f, f.enemy), "a hungry unit pursues nobody")

func test_pursuit_live_terms_control_and_cancellation_stop_authorization() -> void:
	var f := _fixture()
	_issue(f, "pursue", "pursue")
	_receive(f, "pursue")
	Regiment.edit_of(f.state, f.enemy).tie.battle_retreat = true
	assert_eq(Drawn.context(f, f.enemy).kind, "pursuit")
	f.state.law_in_force["unit:" + f.a] = LawsHeld.new({"battle_tactics": LawVersion.new("restrained", 100)})
	assert_null(Drawn.pair_of(f, f.enemy))
	f.state.law_in_force.erase("unit:" + f.a)
	f.battle.talk.parley = ParleyTerms.from_dict({"agreed": {"safe_withdrawal": {"policy": "protect"}}})
	assert_null(Drawn.pair_of(f, f.enemy), "nobody strikes a protected withdrawal")
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.a).kind, "hold")
	f.battle.talk.parley = null
	_issue(f, "cancel-pursue", "cancel")
	assert_eq(Drawn.context(f, f.enemy).kind, "pursuit")
	_receive(f, "cancel-pursue")
	assert_null(Drawn.pair_of(f, f.enemy))

func test_designated_pursuit_does_not_chase_another_withdrawing_enemy() -> void:
	var f := _fixture()
	var sent := BattleTaskSystem.issue_task(f.repo, f.state, {"id": "target-pursue", "unit": f.a,
		"battle_id": Drawn.ID, "task": "pursue", "target_unit": f.enemy})
	assert_true(sent.is_ok(), str(sent.error))
	_receive(f, "target-pursue")
	Regiment.edit_of(f.state, f.other).tie.battle_retreat = true
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.a).kind, "hold")
	Regiment.edit_of(f.state, f.enemy).tie.battle_retreat = true
	assert_eq(Drawn.context(f, f.enemy).kind, "pursuit")
	assert_null(Drawn.pair_of(f, f.other))
	Regiment.edit_of(f.state, f.enemy).tie.captured = true
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.a).kind, "hold")

func test_pursuit_round_uses_existing_attack_cost_and_json_replay() -> void:
	var f := _fixture()
	_issue(f, "pursue", "pursue")
	_receive(f, "pursue")
	f.battle.def.order.kind = "retreat"
	var reg := Units.row(f.repo, f.a, f.state)
	var bite := ArmyStores.day_bite(ArmyStores.supply_use(f.repo, reg, f.state), f.state.day)
	var food := int(f.state.regiments[f.a].supplies)
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	var events: Array = []
	var replay: Array = []
	BattleSystem.fight(f.repo, f.state, f.battle, events)
	BattleSystem.fight(f.repo, restored, BattleSystem.battle_by_id(restored, Drawn.ID), replay)
	events = events.filter(func(event: Dictionary) -> bool: return event.kind == "round")
	assert_eq(events.size(), 1)
	if events.is_empty(): return
	assert_eq(events[0].contexts.def.kind, "pursuit")
	assert_eq(events[0].costs.size(), 1)
	assert_eq(int(f.state.regiments[f.a].supplies), food - BattleRounds.attack_supply(f.repo, bite))
	assert_eq(SaveLoad.state_hash(restored), SaveLoad.state_hash(f.state))

func test_targeted_pursuit_freezes_its_loss_rate_and_costs_after_failed_commit() -> void:
	var f := _fixture()
	Regiment.edit_of(f.state, f.a).stance = "hold" # Isolate frozen costs from autonomous low-odds retreat.
	var sent := BattleTaskSystem.issue_task(f.repo, f.state, {"id": "pursue-one", "unit": f.a,
		"battle_id": Drawn.ID, "task": "pursue", "target_unit": f.enemy})
	assert_true(sent.is_ok(), str(sent.error))
	_receive(f, "pursue-one")
	f.battle.def.order.kind = "retreat"
	for tier: Dictionary in f.repo.battle_outcomes:
		tier.attacker_loss_permille = 100
		tier.defender_loss_permille = 100
		tier.rout = "none"
	var spoilt := Drawn.spoil(f.state, f.enemy)
	var events: Array = []
	assert_true(BattleSystem.fight(f.repo, f.state, f.battle, events).has("error"))
	var pending: Dictionary = f.battle.pending_round.to_dict()
	assert_eq(int(pending.tier.unit_loss_permille[f.enemy]), 150, "100 * 1500 / 1000: designated pursued enemy")
	assert_false(pending.tier.unit_loss_permille.has(f.other), "nobody strikes the other as he leaves")
	assert_eq(pending.unit_actions[f.a].pursuit_target, f.enemy)
	var food := int(f.state.regiments[f.a].supplies)
	var draw: Dictionary = f.state.rng.to_dict()
	_issue(f, "cancel-frozen-pursuit", "cancel")
	_receive(f, "cancel-frozen-pursuit")
	assert_true(BattleSystem.fight(f.repo, f.state, f.battle, events).has("error"))
	assert_eq(f.battle.pending_round.to_dict(), pending)
	assert_eq(int(f.state.regiments[f.a].supplies), food)
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	Drawn.mend(f.state, spoilt)
	Drawn.mend(restored, spoilt)
	var replay: Array = []
	BattleSystem.fight(f.repo, restored, BattleSystem.battle_by_id(restored, Drawn.ID), replay)
	BattleSystem.fight(f.repo, f.state, f.battle, events)
	assert_eq(SaveLoad.state_hash(restored), SaveLoad.state_hash(f.state))
	assert_eq(f.state.rng.to_dict(), draw)
	assert_eq(int(f.state.regiments[f.a].supplies), food - int(pending.costs[0].supplies))
	assert_null(f.battle.pending_round)
