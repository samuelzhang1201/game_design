extends GutTest
## A shooter on the attack in one battle who has a foe of another within its bows' range joins the
## two battles, when the terms and laws of both let it strike him. Hand-computed: from centre to
## centre a bow reaches 3400 m (battle_cell_m 3000, battle_ranged_reach_m 400), a touch 3100 m.
const SuiteData := preload("res://tests/suite_data.gd")
const Rows := preload("res://tests/view_rows.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const BattleScenario := preload("res://tests/fixtures/battle_scenario.gd")


## Battle 1: foe f1 attacks the crown's archers p1, who shoot back; battle 2: crown p2 attacks foe f2.
## All in one row, f1 - p1 - f2 - p2, each pair in its own cells and `gap` between p1 and f2.
func _fixture(gap := 3300) -> Dictionary:
	var repo := SuiteData.open_country(SuiteData.repo())
	var state := SuiteData.campaign(repo, 9447)
	var mine := state.regiments.keys()
	mine.sort()
	var foes := state.foes.keys()
	foes.sort()
	var p1 := String(mine[0])
	var p2 := String(mine[1])
	var f1 := String(foes[0])
	var f2 := String(foes[1])
	var positions := {p1: Vector2i(4000, 1000), f1: Vector2i(900, 1000),
		f2: Vector2i(4000 + gap, 1000), p2: Vector2i(7100 + gap, 1000)}
	for code: String in positions:
		for arm: String in repo.arms:
			Unit.edit_of(state, code).set_men(arm, 0)
		Unit.edit_of(state, code).set_men("archers" if code == p1 else "infantry", 40)
		Personnel.replace(repo, state, code, 40)
		var stored := Regiment.edit_of(state, code)
		stored.x_m = positions[code].x
		stored.y_m = positions[code].y
		stored.supplies = 100000
		stored.morale = 100
		stored.order = ArmySystem.ORDER_STANDBY
		stored.unset("camp_town")
	var a := Battle.from_dict({"id": 1, "att": [f1], "def": [p1], "rounds": 1, "start_day": 0,
		"town": "", "place_x_m": 1000, "place_y_m": 1000,
		"actions": {"def": {"kind": "attack"}, "att": {"kind": "hold"}}})
	var b := Battle.from_dict({"id": 2, "att": [p2], "def": [f2], "rounds": 3, "start_day": 0,
		"town": "", "place_x_m": 1300, "place_y_m": 1000, "actions": {}})
	state.battles.assign([a, b])
	for battle: Battle in state.battles:
		BattleFormation.ensure(battle)
		BattleRules.freeze(repo, state, battle)
		BattleDeployment.choose_ground(repo, state, battle)
		battle.ground.deployed_day = state.absolute_day()
	return {"repo": repo, "state": state, "a": a, "b": b, "p1": p1, "p2": p2, "f1": f1, "f2": f2}


func test_prepare_day_merges_real_cross_battle_fire_without_moving_units() -> void:
	var f := _fixture()
	var positions := {}
	for code: String in [f.p1, f.p2, f.f1, f.f2]:
		positions[code] = Units.at_m(f.repo, f.state, code)
	var events := BattleContacts.prepare_day(f.repo, f.state)
	assert_eq(f.state.battles.size(), 1)
	assert_true(events.any(func(e: Dictionary) -> bool: return e.kind == "merge"))
	assert_eq(f.state.battle_aliases, {"2": 1})
	for code: String in positions:
		assert_eq(Units.at_m(f.repo, f.state, code), positions[code])


func test_units_out_of_range_and_non_ranged_units_do_not_merge() -> void:
	var near := _fixture(3400)
	assert_eq(BattleMerge.day(near.repo, near.state).size(), 1, "the reach is inclusive")
	var far := _fixture(3401)
	assert_eq(BattleMerge.day(far.repo, far.state), [])
	var melee := _fixture()
	Unit.edit_of(melee.state, melee.p1).archers = 0
	Unit.edit_of(melee.state, melee.p1).infantry = 40
	assert_eq(BattleMerge.day(melee.repo, melee.state), [])


func test_retreating_shooter_does_not_merge() -> void:
	var f := _fixture()
	f.a.def.order.kind = "retreat"
	assert_eq(BattleMerge.day(f.repo, f.state), [])


func test_json_and_retry_preserve_once_only_daily_receipt() -> void:
	var f := _fixture()
	f.b["last_resolved_day"] = f.state.absolute_day()
	BattleMerge.day(f.repo, f.state)
	assert_eq(f.state.battles.size(), 1)
	var loaded := BattleScenario.roundtrip(f.state)
	var before := JSON.stringify(loaded.to_dict())
	assert_eq(BattleMerge.day(f.repo, loaded), [])
	assert_eq(JSON.stringify(loaded.to_dict()).sha256_text(), before.sha256_text())
	var personnel := JSON.stringify(StateRecord.save_table(loaded.military_cohorts)).sha256_text()
	var supplies := int(loaded.regiments[f.p1].supplies)
	BattleSystem.step_battle(f.repo, loaded, 2)
	assert_eq(loaded.battles[0].rounds, 3)
	assert_eq(JSON.stringify(StateRecord.save_table(loaded.military_cohorts)).sha256_text(), personnel)
	assert_eq(int(loaded.regiments[f.p1].supplies), supplies)


func test_incompatible_enemy_relations_do_not_merge() -> void:
	var f := _fixture()
	# A host with crown allegiance cannot be folded into the raider side.
	Unit.edit_of(f.state, f.f2).kingdom_code = f.repo.resolve_realm("player_realm")
	assert_eq(BattleMerge.day(f.repo, f.state), [])


func test_source_terms_protect_actual_cross_battle_target() -> void:
	for source: String in ["a", "b"]:
		var f := _fixture()
		f[source].talk.parley.parties = Rows.fill(ParleyTerms.Parties.new(), {"att": [f.p1], "def": [f.f2]})
		f[source].talk.parley.agreed.clear()
		f[source].talk.parley.agreed["ceasefire"] = ParleyTerms.Term.from_dict({"policy": "protect"})
		assert_eq(BattleMerge.day(f.repo, f.state), [], "Protection follows parties in either source")


func test_a_refused_merge_writes_nothing() -> void:
	var f := _fixture(3401)
	var before := JSON.stringify(f.state.to_dict())
	assert_false(BattleMerge.mergeable(f.repo, f.state, f.a, f.b))
	assert_eq(JSON.stringify(f.state.to_dict()), before)


func test_received_designated_task_cannot_authorize_other_field() -> void:
	var f := _fixture()
	var request := {"id": "merge-designated", "unit": f.p1, "battle_id": 1,
		"task": "advance", "target_unit": f.f1, "source": "player"}
	assert_true(BattleTaskSystem.issue_task(f.repo, f.state, request).is_ok())
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "merge-designated").status, "received")
	assert_eq(BattleMerge.day(f.repo, f.state), [])


func test_protected_withdrawal_reserve_and_captured_cannot_trigger_fire() -> void:
	var f := _fixture()
	f.b.talk.parley.parties = Rows.fill(ParleyTerms.Parties.new(), {"att": [f.p1], "def": [f.f2]})
	f.b.talk.parley.agreed.clear()
	f.b.talk.parley.agreed["safe_withdrawal"] = ParleyTerms.Term.from_dict({"policy": "protect"})
	f.b.def.order = Battle.Order.new("retreat")
	assert_eq(BattleMerge.day(f.repo, f.state), [])
	var reserve := _fixture()
	reserve.a.ground.reserves = {reserve.p1: true}
	assert_eq(BattleMerge.day(reserve.repo, reserve.state), [])
	var captured := _fixture()
	Regiment.edit_of(captured.state, captured.f2).tie.captured = true
	assert_eq(BattleMerge.day(captured.repo, captured.state), [])


func test_json_before_merge_and_reversed_battle_order_choose_same_survivor() -> void:
	var f := _fixture()
	var loaded := BattleScenario.roundtrip(f.state)
	loaded.battles.reverse()
	assert_eq(BattleMerge.day(f.repo, f.state), BattleMerge.day(f.repo, loaded))
	assert_eq(loaded.battle_aliases, f.state.battle_aliases)
	assert_eq(StateRecord.save_list(loaded.battles), StateRecord.save_list(f.state.battles))


func test_actual_merged_round_settles_once_through_either_alias() -> void:
	var f := _fixture()
	for tier: Dictionary in f.repo.battle_outcomes:
		tier.attacker_loss_permille = 100
		tier.defender_loss_permille = 100
		tier.attacker_morale = 0
		tier.defender_morale = 0
		tier.wounded_share_permille = 0
		tier.rout = "none"
	var request := {"id": "merge-advance", "unit": f.p1, "battle_id": 1,
		"task": "advance", "target_unit": "", "source": "player"}
	assert_true(BattleTaskSystem.issue_task(f.repo, f.state, request).is_ok())
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "merge-advance").status, "received")
	var tasks: Dictionary = StateRecord.save_table(f.state.unit_tasks)
	var gold := int(f.state.metrics.treasury)
	var supplies := int(f.state.regiments[f.p1].supplies)
	assert_eq(BattleMerge.day(f.repo, f.state).size(), 1)
	assert_eq(StateRecord.save_table(f.state.unit_tasks), tasks)
	assert_eq(int(f.state.metrics.treasury), gold)
	assert_eq(int(f.state.regiments[f.p1].supplies), supplies)
	# The absorbed walk to their new cells first; the merged lines then fight as one.
	for i: int in 4:
		if Personnel.count(f.state, f.f2, "dead") > 0:
			break
		f.state.day += 1
		BattleContacts.prepare_day(f.repo, f.state)
		assert_eq(BattleSystem.step_battle(f.repo, f.state, 2).status, "complete")
	assert_gt(Personnel.count(f.state, f.f2, "dead"), 0, "the merged battle's round reaches actual personnel settlement")
	var after := JSON.stringify(f.state.to_dict()).sha256_text()
	BattleSystem.step_battle(f.repo, f.state, 1)
	assert_eq(JSON.stringify(f.state.to_dict()).sha256_text(), after)


func test_target_source_restrained_agreement_bars_cross_field_pursuit() -> void:
	var f := _fixture()
	f.b.talk.parley.parties = Rows.fill(ParleyTerms.Parties.new(), {"att": [f.p1], "def": [f.f2]})
	f.b.talk.parley.agreed.clear()
	f.b.talk.parley.agreed["tactics"] = ParleyTerms.Term.from_dict({"policy": "restrained"})
	f.b.def.order = Battle.Order.new("retreat")
	assert_eq(BattleMerge.day(f.repo, f.state), [])


func test_target_source_protects_routed_unit_with_hold_side_order() -> void:
	var f := _fixture()
	f.b.talk.parley.parties = Rows.fill(ParleyTerms.Parties.new(), {"att": [f.p1], "def": [f.f2]})
	f.b.talk.parley.agreed.clear()
	f.b.talk.parley.agreed["safe_withdrawal"] = ParleyTerms.Term.from_dict({"policy": "protect"})
	f.b.def.order = Battle.Order.new("hold")
	f.b.flight.routed_side = "def"
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.b, f.f2).kind, "retreat")
	assert_eq(BattleMerge.day(f.repo, f.state), [], "Protected actual retreat cannot trigger cross-field fire")
