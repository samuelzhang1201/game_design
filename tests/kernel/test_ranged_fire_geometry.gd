extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const Geometry := preload("res://scripts/kernel/battle_group_geometry.gd")

func _fixture(gap := 300, people := 100, formation := "line") -> Dictionary:
	var repo := SuiteData.open_country(SuiteData.repo())
	# Small synthetic pieces isolate the existing metre-scale fire/cone fixtures.
	for row: Dictionary in repo.unit_footprints.values():
		row.radius_m = 10
		row.pitch_m = 50
	var state := SuiteData.campaign(repo, 9463)
	var codes := state.regiments.keys()
	codes.sort()
	var a := String(codes[0])
	var friend := String(codes[1])
	var enemy := String(state.foes.keys()[0])
	for code: String in [a, friend, enemy]:
		state.army_roster[code].is_royal = "0"
		for arm: String in repo.world_table("military", "unit_types"):
			state.army_roster[code][arm] = "0"
		state.army_roster[code]["archers" if code == a else "infantry"] = str(people)
		Personnel.replace(repo, state, code, people)
		var e := Units.record(state, code)
		e["x_m"] = 20000 if code == friend else 1000 + (gap if code == enemy else 0)
		e["y_m"] = 1000
		e["supplies"] = 100000
		e["morale"] = 100
		e.erase("camp_town")
		e["order"] = ArmySystem.ORDER_STANDBY
	var battle := {"id": 9463, "att": [a], "def": [enemy], "rounds": 0,
		"town": "", "place_x_m": 1050, "place_y_m": 1000,
		"actions": {"att": {"kind": "attack"}, "def": {"kind": "hold"}}}
	state.battles = [battle]
	BattleFormation.ensure(battle)
	BattleRules.freeze(repo, state, battle)
	battle.formations.att.current = formation
	battle.formations.def.current = "line"
	BattleGroups.refresh(repo, state, battle)
	return {"repo": repo, "state": state, "a": a, "friend": friend, "enemy": enemy, "battle": battle}

func _power(f: Dictionary) -> int:
	return int(BattleRounds.unit_strength(f.repo, f.state, f.a, Callable(), true, [f.enemy]).power)

func test_out_of_range_has_no_ranged_power() -> void:
	var f := _fixture(5000)
	assert_eq(_power(f), 0, "An attack warrant cannot shoot across five kilometres")

func test_remote_melee_has_no_incoming_loss_or_morale_exposure() -> void:
	var f := _fixture(5000)
	f.state.army_roster[f.a].archers = "0"
	f.state.army_roster[f.a].infantry = "100"
	assert_eq(BattleRanged.incoming_permille(f.repo, f.state, f.battle, "def", f.enemy), 0,
		"Unreachable non-ranged people cannot inflict remote casualties or morale damage")

func test_installed_heterogeneous_edge_reach_and_target_loss_boundaries() -> void:
	var f := _fixture(2259)
	f.repo.unit_footprints = SuiteData.repo().unit_footprints.duplicate(true)
	# Archer932 + infantry927 + ranged400 =2259; melee edge ends at1959.
	assert_eq(_shots(f).firing, 100)
	assert_eq(BattleRanged.incoming_permille(f.repo, f.state, f.battle, "def", f.enemy), 1000)
	f.battle.groups[f.enemy][0].x_m += 1
	f.state.foes[f.enemy].x_m += 1
	assert_eq(_shots(f).firing, 0)
	assert_eq(BattleRanged.incoming_permille(f.repo, f.state, f.battle, "def", f.enemy), 0)
	f.battle.groups[f.enemy][0].x_m = 2959
	f.state.foes[f.enemy].x_m = 2959
	assert_eq(_shots(f).melee, 100)

func _shots(f: Dictionary, target := "") -> Dictionary:
	return BattleRanged.counts(f.repo, f.state, f.battle, f.a, target)

func _fixed_losses(f: Dictionary) -> void:
	for tier: Dictionary in f.repo.battle_outcomes:
		tier.attacker_loss_permille = 100
		tier.defender_loss_permille = 100
		tier.attacker_morale = 0
		tier.defender_morale = 0
		tier.wounded_share_permille = 0
		tier.rout = "none"

func test_inclusive_reach_and_forward_cone_edges() -> void:
	var f := _fixture()
	var origin := Vector2i(1000, 1000)
	var face := Vector2i(1000, 0)
	var friends: Array[Vector2i] = []
	assert_true(BattleRanged.clear_shot(f.repo, origin, origin + Vector2i(400, 0), face, friends))
	assert_false(BattleRanged.clear_shot(f.repo, origin, origin + Vector2i(401, 0), face, friends))
	# 200^2 + 200^2 = 80000 < 400^2; lateral / forward = 1 exactly.
	assert_true(BattleRanged.clear_shot(f.repo, origin, origin + Vector2i(200, 200), face, friends))
	assert_false(BattleRanged.clear_shot(f.repo, origin, origin + Vector2i(199, 200), face, friends))
	assert_false(BattleRanged.clear_shot(f.repo, origin, origin + Vector2i(-200, 0), face, friends))
	assert_false(BattleRanged.clear_shot(f.repo, origin, origin + Vector2i(100, 0), face, friends), "Close contact uses defence")

func test_friendly_disc_tangent_blocks_but_outside_or_behind_does_not() -> void:
	var f := _fixture()
	var face := Vector2i.RIGHT
	var friends: Array[Vector2i] = [Vector2i(150, 20)]
	# Cross product = 20*300; squared equals 20^2 * 300^2 at tangency.
	assert_false(BattleRanged.clear_shot(f.repo, Vector2i.ZERO, Vector2i(300, 0), face, friends))
	friends[0].y = 21
	assert_true(BattleRanged.clear_shot(f.repo, Vector2i.ZERO, Vector2i(300, 0), face, friends))
	friends[0] = Vector2i(-150, 0)
	assert_true(BattleRanged.clear_shot(f.repo, Vector2i.ZERO, Vector2i(300, 0), face, friends))
	friends[0] = Vector2i(450, 0)
	assert_true(BattleRanged.clear_shot(f.repo, Vector2i.ZERO, Vector2i(300, 0), face, friends))
	friends[0] = Vector2i(20, 20)
	assert_false(BattleRanged.clear_shot(f.repo, Vector2i.ZERO, Vector2i(180, 240), Vector2i(3, 4), friends), "Diagonal segment uses the same integer cross-product rule")

func test_own_front_rank_obstructs_rear_without_reserve_output() -> void:
	var f := _fixture(300, 200, "double_rank")
	assert_eq(_shots(f).firing, 200, "arrows arc over their own front rank")
	_guns(f)
	assert_eq(_shots(f), {"firing": 100, "melee": 0, "fit": 200})
	assert_eq(BattleRanged.active_permille(_shots(f)), 500)
	var strength := BattleRounds.unit_strength(f.repo, f.state, f.a, Callable(), true, [f.enemy])
	var factor := {}
	for row: Dictionary in strength.factors:
		if row.source == "contact:ranged": factor = row
	assert_eq(factor.get("permille"), 500)
	assert_eq(factor.get("reason"), Msg.make("battle.reason.ranged_contact", {"firing": 100, "melee": 0, "fit": 200, "share": 1000}))

## The shooter as a cannon crew: flat fire that friends block (arrows arc over them).
func _guns(f: Dictionary) -> void:
	f.state.army_roster[f.a].archers = "0"
	f.state.army_roster[f.a].artillery = "1"

func _block(f: Dictionary) -> void:
	f.battle.att.append(f.friend)
	f.state.regiments[f.friend].x_m = 1150
	f.state.army_roster[f.friend].infantry = "0"
	f.state.army_roster[f.friend].archers = "50"
	BattleGroups.refresh(f.repo, f.state, f.battle)
	f.battle.group_facing[f.friend] = 180

func test_friendly_unit_blocks_actual_power_and_casualties() -> void:
	var clear := _fixture(300, 50)
	_fixed_losses(clear)
	assert_eq(_shots(clear).firing, 50)
	assert_gt(_power(clear), 0)
	assert_eq(BattleSystem.step_battle(clear.repo, clear.state, 9463).status, "complete")
	# 100 tier * 800 ranged / 1000 = 80 per mille; 50 * 80 / 1000 = 4.
	assert_eq(Personnel.count(clear.state, clear.enemy, "dead"), 4)
	var blocked := _fixture(300, 50)
	_fixed_losses(blocked)
	_block(blocked)
	assert_eq(_shots(blocked).firing, 50, "arrows arc over the friend")
	_guns(blocked)
	assert_eq(_shots(blocked).firing, 0, "a cannon's flat shot is blocked")
	assert_eq(_power(blocked), 0)
	assert_eq(BattleSystem.step_battle(blocked.repo, blocked.state, 9463).status, "complete")
	assert_eq(Personnel.count(blocked.state, blocked.enemy, "dead"), 0)

func test_partial_fire_reduces_actual_losses_once() -> void:
	var f := _fixture(300, 200, "double_rank")
	_guns(f)
	_fixed_losses(f)
	assert_eq(BattleSystem.step_battle(f.repo, f.state, 9463).status, "complete")
	# 100 tier * 800 ranged * 500 firing / 1000^2 = 40; 200 people -> 8 dead.
	assert_eq(Personnel.count(f.state, f.enemy, "dead"), 8)
	var hash_after := SaveLoad.state_hash(f.state)
	BattleSystem.step_battle(f.repo, f.state, 9463)
	assert_eq(SaveLoad.state_hash(f.state), hash_after)

func test_out_of_range_cannot_inflict_actual_damage() -> void:
	var f := _fixture(5000)
	_fixed_losses(f)
	assert_eq(BattleSystem.step_battle(f.repo, f.state, 9463).status, "complete")
	assert_eq(Personnel.count(f.state, f.enemy, "dead"), 0)

func test_local_sight_and_designated_target_do_not_read_hidden_enemy() -> void:
	var f := _fixture()
	f.repo.balance.player_sight_km = 0
	assert_eq(_shots(f).firing, 0)
	f.repo.balance.player_sight_km = 12
	assert_eq(_shots(f, f.friend).firing, 0, "A friend is no enemy target")
	assert_gt(_shots(f).firing, 0)
	f.state.foes[f.enemy].captured = true
	assert_eq(_shots(f).firing, 0)

func test_close_enemy_defends_and_withdrawal_cannot_fire() -> void:
	var f := _fixture(100, 50)
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.a).kind, "hold")
	assert_eq(_shots(f), {"firing": 0, "melee": 50, "fit": 50})
	assert_gt(_power(f), 0, "Legal melee defence survives suppression of shooting")
	f.battle.actions.att.kind = "retreat"
	assert_eq(_shots(f).firing, 0)
	assert_eq(_shots(f).melee, 0)

func test_ceasefire_and_protected_withdrawal_forbid_fire() -> void:
	var f := _fixture()
	f.battle.parley = {"agreed": {"ceasefire": {"policy": "protect"}}}
	assert_eq(_shots(f).firing, 0)
	f.battle.parley = {"agreed": {"safe_withdrawal": {"policy": "protect"}}}
	f.battle.actions.def.kind = "retreat"
	assert_eq(_shots(f).firing, 0)

func test_failed_round_and_json_freeze_fire_eligibility_and_casualties() -> void:
	var f := _fixture(300, 50)
	_fixed_losses(f)
	var cohort := ""
	for id: String in f.state.military_rosters[f.enemy].cohort_ids:
		if int(f.state.military_cohorts[id].fit) > 0: cohort = id
	var origin := String(f.state.military_cohorts[cohort].source_population_field)
	f.state.military_cohorts[cohort].source_population_field = "invalid"
	assert_eq(BattleSystem.step_battle(f.repo, f.state, 9463).status, "error")
	assert_eq(int(f.battle.pending_round.tier.unit_loss_permille[f.enemy]), 80)
	var frozen := SaveLoad.state_hash(f.state)
	BattleContacts.prepare_day(f.repo, f.state)
	assert_eq(SaveLoad.state_hash(f.state), frozen)
	assert_eq(BattleSystem.step_battle(f.repo, f.state, 9463).status, "error")
	assert_eq(SaveLoad.state_hash(f.state), frozen)
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	f.state.military_cohorts[cohort].source_population_field = origin
	restored.military_cohorts[cohort].source_population_field = origin
	assert_eq(BattleSystem.step_battle(f.repo, f.state, 9463).status, "complete")
	assert_eq(BattleSystem.step_battle(f.repo, restored, 9463).status, "complete")
	assert_eq(Personnel.count(f.state, f.enemy, "dead"), 4)
	assert_eq(SaveLoad.state_hash(f.state), SaveLoad.state_hash(restored))

func test_each_target_requires_its_own_fire_geometry() -> void:
	var f := _fixture(300, 50)
	_fixed_losses(f)
	var distant := String(f.state.foes.keys()[1])
	f.state.foes[distant].x_m = 6000
	f.state.foes[distant].y_m = 1000
	Personnel.replace(f.repo, f.state, distant, 50)
	f.battle.def.append(distant)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	f.battle.group_facing[f.a] = 0
	assert_eq(BattleSystem.step_battle(f.repo, f.state, 9463).status, "complete")
	assert_eq(Personnel.count(f.state, f.enemy, "dead"), 4)
	assert_eq(Personnel.count(f.state, distant, "dead"), 0, "An in-range enemy does not expose its remote ally")

func test_historical_pending_round_finishes_once_before_geometry_admission() -> void:
	var f := _fixture(300, 50)
	_fixed_losses(f)
	var cohort := ""
	for id: String in f.state.military_rosters[f.enemy].cohort_ids:
		if int(f.state.military_cohorts[id].fit) > 0: cohort = id
	var origin := String(f.state.military_cohorts[cohort].source_population_field)
	f.state.military_cohorts[cohort].source_population_field = "invalid"
	assert_eq(BattleSystem.step_battle(f.repo, f.state, 9463).status, "error")
	f.battle.erase("geometry_version")
	f.repo.unit_footprints = SuiteData.repo().unit_footprints.duplicate(true)
	var frozen := SaveLoad.state_hash(f.state)
	assert_eq(MilitaryReorganization.reconcile(f.repo, f.state).status, "deferred")
	assert_eq(SaveLoad.state_hash(f.state), frozen)
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(f.state.to_dict())))
	for state: GameState in [f.state, restored]:
		state.military_cohorts[cohort].source_population_field = origin
		assert_eq(BattleSystem.step_battle(f.repo, state, 9463).status, "complete")
		assert_eq(Personnel.count(state, f.enemy, "dead"), 4, "Historical frozen ranged loss stays frozen")
		assert_eq(MilitaryReorganization.reconcile(f.repo, state).status, "complete")
		assert_eq(int(state.battles[0].geometry_version), 1)
		assert_true(BattleGroups.placement(f.repo, state, state.battles[0]).ok)
		var settled := SaveLoad.state_hash(state)
		assert_eq(BattleSystem.step_battle(f.repo, state, 9463).status, "complete")
		assert_eq(SaveLoad.state_hash(state), settled, "Same-day replay cannot repeat the historical loss or costs")
	assert_eq(SaveLoad.state_hash(f.state), SaveLoad.state_hash(restored))

func test_designated_target_does_not_authorize_shooting_someone_else() -> void:
	var f := _fixture(300, 50)
	var distant := String(f.state.foes.keys()[1])
	f.state.foes[distant].x_m = 6000
	f.state.foes[distant].y_m = 1000
	f.battle.def.append(distant)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	var request := {"id": "ranged-designated", "unit": f.a, "battle_id": 9463,
		"task": "advance", "target_unit": distant, "source": "player"}
	assert_eq(BattleTaskSystem.issue_task(f.repo, f.state, request).status, "pending")
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "ranged-designated").status, "received")
	assert_eq(_shots(f).firing, 0)

func test_uncommitted_reserve_cannot_fire() -> void:
	var f := _fixture(300, 50)
	f.battle.reserves = {f.a: true}
	assert_eq(_shots(f).firing, 0)
	assert_eq(BattleRanged.incoming_permille(f.repo, f.state, f.battle, "def", f.enemy), 0)

func test_disc_extending_inside_either_endpoint_blocks() -> void:
	var f := _fixture()
	var friends: Array[Vector2i] = [Vector2i(-10, 0)]
	assert_false(BattleRanged.clear_shot(f.repo, Vector2i.ZERO, Vector2i(300, 0), Vector2i.RIGHT, friends))
	friends[0] = Vector2i(310, 0)
	assert_false(BattleRanged.clear_shot(f.repo, Vector2i.ZERO, Vector2i(300, 0), Vector2i.RIGHT, friends))
	friends[0] = Vector2i(-20, 0)
	assert_true(BattleRanged.clear_shot(f.repo, Vector2i.ZERO, Vector2i(300, 0), Vector2i.RIGHT, friends), "Touching only the excluded endpoint does not block")

func test_close_contact_uses_defensive_strength_and_actual_melee_losses() -> void:
	var f := _fixture(100, 50)
	_fixed_losses(f)
	f.battle.actions.def.kind = "attack"
	var strength := BattleRounds.unit_strength(f.repo, f.state, f.a, Callable(), true, [f.enemy])
	assert_true(strength.factors.any(func(row: Dictionary) -> bool: return row.source == "stance:defence"))
	assert_eq(BattleSystem.step_battle(f.repo, f.state, 9463).status, "complete")
	assert_eq(Personnel.count(f.state, f.enemy, "dead"), 5, "50 fit * 100 melee / 1000")

func test_blocked_fire_cannot_rout_an_enemy_through_morale_damage() -> void:
	var f := _fixture(300, 50)
	_guns(f)
	_fixed_losses(f)
	_block(f)
	for tier: Dictionary in f.repo.battle_outcomes:
		tier.defender_morale = -10
	assert_eq(BattleSystem.step_battle(f.repo, f.state, 9463).status, "complete")
	assert_eq(int(f.state.foes[f.enemy].morale), 100)

func test_designated_remote_target_does_not_forbid_local_self_defence() -> void:
	var f := _fixture(100, 50)
	var distant := String(f.state.foes.keys()[1])
	f.state.foes[distant].x_m = 6000
	f.state.foes[distant].y_m = 1000
	f.battle.def.append(distant)
	BattleGroups.refresh(f.repo, f.state, f.battle)
	var request := {"id": "ranged-intercepted", "unit": f.a, "battle_id": 9463,
		"task": "advance", "target_unit": distant, "source": "player"}
	assert_eq(BattleTaskSystem.issue_task(f.repo, f.state, request).status, "pending")
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "ranged-intercepted").status, "received")
	f.battle.actions.def.kind = "attack"
	assert_eq(_shots(f).melee, 50)
	assert_eq(_shots(f).firing, 0)

func test_production_daily_deployment_retains_an_actual_firing_line() -> void:
	var f := _fixture(300, 50)
	_fixed_losses(f)
	BattleContacts.prepare_day(f.repo, f.state)
	assert_eq(_shots(f).firing, 50, "Daily deployment must not force every archer into melee")
	assert_eq(BattleSystem.step_battle(f.repo, f.state, 9463).status, "complete")
	assert_eq(Personnel.count(f.state, f.enemy, "dead"), 4)

func test_diagonal_opposing_firing_lines_remain_in_reach_after_rounding() -> void:
	var f := _fixture(300, 50)
	_fixed_losses(f)
	f.state.army_roster[f.enemy].infantry = "0"
	f.state.army_roster[f.enemy].archers = "50"
	BattleGroups.translate(f.repo, f.state, f.battle, f.enemy,
		Vector2i(1394, 1070) - Units.at_m(f.repo, f.state, f.enemy))
	f.battle.place_x_m = 1197
	f.battle.place_y_m = 1035
	f.battle.actions.def.kind = "attack"
	BattleContacts.prepare_day(f.repo, f.state)
	assert_eq(_shots(f).firing, 50, "Rounded diagonal firing lines must stay within inclusive reach")
	assert_eq(BattleRanged.counts(f.repo, f.state, f.battle, f.enemy).firing, 50)
	assert_eq(BattleSystem.step_battle(f.repo, f.state, 9463).status, "complete")
	assert_eq(Personnel.count(f.state, f.a, "dead"), 4)
	assert_eq(Personnel.count(f.state, f.enemy, "dead"), 4)

func test_mixed_equipment_scales_only_its_ranged_personnel_share() -> void:
	var f := _fixture(300, 200, "double_rank")
	f.state.army_roster[f.a].archers = "100"
	f.state.army_roster[f.a].infantry = "100"
	assert_eq(BattleRanged.share(f.repo, f.state, f.a), 500)
	# Both ranks' arrows arc over the front: the whole ranged half fires, 500 * 1000 / 1000 = 500.
	# Remote melee contributes zero.
	assert_eq(BattleRanged.incoming_permille(f.repo, f.state, f.battle, "def", f.enemy), 500)
	f.battle.group_facing[f.a] = 180
	assert_eq(_shots(f).firing, 0)
	assert_eq(BattleRanged.incoming_permille(f.repo, f.state, f.battle, "def", f.enemy), 0)
	var strength := BattleRounds.unit_strength(f.repo, f.state, f.a, Callable(), true, [f.enemy])
	assert_true(strength.factors.any(func(row: Dictionary) -> bool:
		return row.source == "contact:ranged" and row.permille == 250))

func test_remote_advance_does_not_make_two_contacting_holders_hurt_each_other() -> void:
	var f := _fixture(120, 100)
	f.state.town_seat.clear()
	f.state.army_roster[f.a].archers = "0"
	f.state.army_roster[f.a].infantry = "100"
	f.battle.att.append(f.friend)
	f.battle.actions = {"att": {"kind": "hold"}, "def": {"kind": "hold"}}
	assert_true(BattleGroups.refresh(f.repo, f.state, f.battle))
	var order := {"id": "remote-advance", "unit": f.friend, "battle_id": 9463,
		"task": "advance", "target_unit": f.enemy}
	assert_eq(BattleTaskSystem.issue_task(f.repo, f.state, order).status, "pending")
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, order.id).status, "received")
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.a).kind, "hold")
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.enemy).kind, "hold")
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.friend).kind, "attack")
	assert_eq(BattleRanged.incoming_permille(f.repo, f.state, f.battle, "att", f.a), 0)
	assert_eq(BattleRanged.incoming_permille(f.repo, f.state, f.battle, "def", f.enemy), 0)
	_fixed_losses(f)
	for row: Dictionary in f.repo.battle_outcomes:
		row.attacker_morale = -10
		row.defender_morale = -10
	assert_eq(BattleSystem.step_battle(f.repo, f.state, 9463).status, "complete")
	for code: String in [f.a, f.enemy, f.friend]:
		assert_eq(ArmySystem.fit_count(f.repo, f.state, code), 100, "No reachable attacking pair: " + code)
		assert_eq(Personnel.count(f.state, code, "dead"), 0)
		assert_eq(Personnel.count(f.state, code, "wounded"), 0)
		assert_eq(int(Units.record(f.state, code).morale), 100)
	var twin := GameState.from_dict(f.state.to_dict())
	var held := SaveLoad.state_hash(twin)
	assert_eq(BattleSystem.step_battle(f.repo, twin, 9463).status, "complete")
	assert_eq(SaveLoad.state_hash(twin), held, "JSON retry of the remote-only round is inert")

func _enemy_archers(f: Dictionary) -> void:
	f.state.army_roster[f.enemy].infantry = "0"
	f.state.army_roster[f.enemy].archers = str(ArmySystem.fit_count(f.repo, f.state, f.enemy))

func test_holding_archers_return_fire_on_an_attacking_foe() -> void:
	var f := _fixture(300, 100)
	_enemy_archers(f)
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.enemy).kind, "hold")
	assert_eq(BattleRanged.counts(f.repo, f.state, f.battle, f.enemy).firing, 100, "returns fire on the attacker")
	f.battle.actions.att.kind = "hold"
	assert_eq(BattleRanged.counts(f.repo, f.state, f.battle, f.enemy).firing, 0, "two holders never shoot each other")
	f.battle.actions.att.kind = "attack"
	f.battle.reserves = {f.enemy: true}
	assert_eq(BattleRanged.counts(f.repo, f.state, f.battle, f.enemy).firing, 0, "an uncommitted reserve stays silent")
	f.battle.erase("reserves")
	f.battle.actions.def.kind = "retreat"
	assert_eq(BattleRanged.counts(f.repo, f.state, f.battle, f.enemy).firing, 0, "a retreat does not return fire")

func test_return_fire_casualties_hand_computed() -> void:
	var f := _fixture(300, 50)
	_enemy_archers(f)
	_fixed_losses(f)
	assert_eq(BattleSystem.step_battle(f.repo, f.state, 9463).status, "complete")
	# Both: 100 tier * 800 ranged context * 1000 firing / 1000^2 = 80 permille of 50 = 4 dead.
	assert_eq(Personnel.count(f.state, f.enemy, "dead"), 4)
	assert_eq(Personnel.count(f.state, f.a, "dead"), 4, "the holder's return fire hurts the attacker")

func test_standoff_keeps_the_staggered_nearest_row_pair_in_reach() -> void:
	var f := _fixture()
	f.battle.group_facing[f.a] = 0
	f.battle.groups[f.a] = [{"slot": 0, "role": "front", "count": 100, "x_m": 1000, "y_m": 1000}]
	var at := Vector2i(1000, 1000)
	# reach 400 + radii 10 + 10 = 420; the old half-difference is (400 - 100) / 2 - sqrt2 = 148.586.
	for row: Array in [[0, 148.586], [400, 6.648], [420, 0.0]]:
		f.battle.groups[f.enemy] = [{"slot": 0, "role": "front", "count": 100, "x_m": 1120, "y_m": 1000 + int(row[0])}]
		# Lateral 400: sqrt(420^2 - 400^2) = 128.062, minus forward 120 and sqrt2 = 6.648.
		assert_almost_eq(BattleDeployment.standoff_back(f.repo, f.state, f.battle, f.a, at, at), float(row[1]), 0.001,
			"lateral stagger %d" % row[0])

func test_staged_lines_with_staggered_rows_still_fire_after_deployment() -> void:
	var f := _fixture(300, 50)
	f.repo.unit_footprints = SuiteData.repo().unit_footprints.duplicate(true)
	f.battle.group_facing[f.a] = 0
	# Real bodies (archers 932, infantry 927): 2 front rows against 3, staggered by 977 m as staged.
	f.battle.groups[f.a] = [{"slot": 0, "role": "front", "count": 25, "x_m": 1000, "y_m": 1977},
		{"slot": 1, "role": "front", "count": 25, "x_m": 1000, "y_m": 23}]
	f.battle.groups[f.enemy] = [{"slot": 0, "role": "front", "count": 25, "x_m": 2964, "y_m": 1000},
		{"slot": 1, "role": "front", "count": 25, "x_m": 2964, "y_m": 2954}]
	# reach 400 + 932 + 927 = 2259; sqrt(2259^2 - 977^2) = 2036.800, minus forward 1964 and sqrt2 = 71.385, not 148.6.
	var back := BattleDeployment.standoff_back(f.repo, f.state, f.battle, f.a, Vector2i(1000, 1000), Vector2i(1000, 1000))
	assert_almost_eq(back, 71.385, 0.001)
	# Moved back 71 m the diagonal surface gap is sqrt(2035^2 + 977^2) - 1859 = 398.4 <= 400; 149 m would be 470.
	assert_true(BattleRanged.clear_shot(f.repo, Vector2i(929, 1977), Vector2i(2964, 1000), Vector2i(1000, 0), [], 932, 927))
	assert_false(BattleRanged.clear_shot(f.repo, Vector2i(851, 1977), Vector2i(2964, 1000), Vector2i(1000, 0), [], 932, 927))

func test_standoff_steps_in_when_the_staggered_lines_are_out_of_reach() -> void:
	var f := _fixture(300, 50)
	f.repo.unit_footprints = SuiteData.repo().unit_footprints.duplicate(true)
	f.battle.group_facing[f.a] = 0
	# The staged stand-off (2026-12-03: 双方都是远程士兵…应该是隔了一段距离): surfaces
	# battle_standoff_gap_m 400 apart, 2 front rows against 3 staggered 977 m across.
	f.battle.groups[f.a] = [{"slot": 0, "role": "front", "count": 25, "x_m": 1000, "y_m": 1977},
		{"slot": 1, "role": "front", "count": 25, "x_m": 1000, "y_m": 23}]
	f.battle.groups[f.enemy] = [{"slot": 0, "role": "front", "count": 25, "x_m": 3259, "y_m": 1000},
		{"slot": 1, "role": "front", "count": 25, "x_m": 3259, "y_m": 2954}]
	# Nearest pair: sqrt(2259^2 + 977^2) - 1859 = 602 m beyond the bodies, out of reach 400.
	assert_false(BattleRanged.clear_shot(f.repo, Vector2i(1000, 1977), Vector2i(3259, 1000), Vector2i(1000, 0), [], 932, 927))
	# reach 400 + 932 + 927 = 2259; sqrt(2259^2 - 977^2) = 2036.800, minus forward 2259 and sqrt2 = -223.614: a step IN.
	var back := BattleDeployment.standoff_back(f.repo, f.state, f.battle, f.a, Vector2i(1000, 1000), Vector2i(1000, 1000))
	assert_almost_eq(back, -223.614, 0.001)
	# Stepped in 224 m: the diagonal surface gap is sqrt(2035^2 + 977^2) - 1859 = 398.4 <= 400, so it fires;
	# the straight-ahead surfaces stand 2035 - 1859 = 176 m apart, beyond contact 100.
	assert_true(BattleRanged.clear_shot(f.repo, Vector2i(1224, 1977), Vector2i(3259, 1000), Vector2i(1000, 0), [], 932, 927))
	assert_gt(2035 - 1859, int(f.repo.bal("battle_group_contact_m")))


## One field battle of `wide` units a side (600 people = six rows each, radius 20 m, 2 km
## abreast), the two lines `gap` metres apart.
func _wide_field(wide: int, gap: int) -> Dictionary:
	var repo := SuiteData.open_country(SuiteData.repo())
	for row: Dictionary in repo.unit_footprints.values():
		row.radius_m = 20
		row.pitch_m = 80
	var state := SuiteData.campaign(repo, 9445)
	state.town_seat.clear()
	var land := func(code: String) -> bool: return not ArmyRoute.is_naval(repo, state, code)
	var mine := state.regiments.keys().filter(land)
	mine.sort()
	var foes := state.foes.keys().filter(land)
	foes.sort()
	var battle := {"id": 1, "att": [], "def": [], "rounds": 1, "town": "", "place_x_m": 0, "place_y_m": 0, "actions": {}}
	for i: int in wide:
		for pair: Array in [[String(mine[i]), state.regiments, 0, "def"], [String(foes[i]), state.foes, gap, "att"]]:
			pair[1][pair[0]]["x_m"] = i * 2000
			pair[1][pair[0]]["y_m"] = pair[2]
			Personnel.replace(repo, state, pair[0], 600)
			battle[pair[3]].append(pair[0])
	state.battles = [battle]
	BattleFormation.ensure(battle)
	assert_true(BattleGroups.refresh(repo, state, battle), "the field draws up")
	return {"repo": repo, "state": state, "battle": battle}


## BattleRanged.touching and BattleRetreat.separated as first written: every row of the
## unit against every row of every enemy through BattleGroups.in_reach.
func _touching_reference(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> bool:
	var side := BattleRules.side_of(battle, code)
	var reach := int(repo.bal("battle_group_contact_m"))
	for row: Dictionary in battle.get("groups", {}).get(code, []):
		for foe: String in battle["def" if side == "att" else "att"]:
			for other: Dictionary in battle.get("groups", {}).get(foe, []):
				if int(row["count"]) > 0 and int(other["count"]) > 0 \
						and BattleGroups.in_reach(repo, state, code, row, foe, other, reach):
					return true
	return false


func _separated_reference(repo: DataRepository, state: GameState, battle: Dictionary, code: String, enemies: Array) -> bool:
	var reach := int(repo.bal("battle_contact_km") * 1000)
	for enemy: String in enemies:
		if Units.within(Units.at_m(repo, state, code), Units.at_m(repo, state, enemy), reach):
			return false
		for row: Dictionary in battle.get("groups", {}).get(code, []):
			for other: Dictionary in battle.get("groups", {}).get(enemy, []):
				if BattleGroups.in_reach(repo, state, code, row, enemy, other, reach): return false
	return true


## Hand-computed: radius 20 m each, reach 100 m. Bounds 101 m apart on an axis are apart;
## 100 m apart (centres 140 m: 20 + 20 + 100) may still touch, as the reach is inclusive.
func test_apart_is_a_gap_past_the_reach_on_an_axis() -> void:
	var a := [{"x_m": 0, "y_m": 0}, {"x_m": -80, "y_m": 0}]
	assert_true(Geometry.apart(a, 20, [{"x_m": 141, "y_m": 0}], 20, 100))
	assert_false(Geometry.apart(a, 20, [{"x_m": 140, "y_m": 0}], 20, 100))
	assert_true(Geometry.apart(a, 20, [{"x_m": 0, "y_m": -141}], 20, 100))
	assert_false(Geometry.apart(a, 20, [{"x_m": -30, "y_m": 140}], 20, 100))
	assert_true(Geometry.apart(a, 20, [{"x_m": -221, "y_m": 0}], 20, 100), "west of the western row")
	assert_false(Geometry.apart(a, 20, [], 20, 100), "no rows: never told apart")
	assert_false(Geometry.apart(a, 20, [{"x_m": 900.5, "y_m": 0}], 20, 100), "a bad row: never told apart")


func test_touching_and_separated_answer_as_every_row_pair_does() -> void:
	for gap: int in [60, 139, 140, 141, 400, 4000, 5039, 5041, 9000]:
		var f := _wide_field(3, gap)
		var battle: Dictionary = f.battle
		for side: String in ["att", "def"]:
			var enemies: Array = battle["def" if side == "att" else "att"]
			for code: String in battle[side]:
				assert_eq(BattleRanged.touching(f.repo, battle, code, f.state), _touching_reference(f.repo, f.state, battle, code),
					"touching, lines %d m apart, %s" % [gap, code])
				assert_eq(BattleRetreat.separated(f.repo, f.state, code, enemies), _separated_reference(f.repo, f.state, battle, code, enemies),
					"separated, lines %d m apart, %s" % [gap, code])


## Asked of every unit every round: in a wide field most enemy units stand far along the
## line, and must not be paired row by row with it.
func test_touching_in_a_wide_field_costs_a_fraction_of_every_row_pair() -> void:
	var f := _wide_field(8, 400)
	var battle: Dictionary = f.battle
	var t0 := Time.get_ticks_usec()
	for code: String in battle.def:
		_touching_reference(f.repo, f.state, battle, code)
	var every := Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	for code: String in battle.def:
		BattleRanged.touching(f.repo, battle, code, f.state)
	var now := Time.get_ticks_usec() - t0
	assert_lt(now * 3, every, "8 units asked %d us, every row pair %d us" % [now, every])
