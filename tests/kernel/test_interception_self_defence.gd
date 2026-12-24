extends GutTest
## A unit sent to a foe's flank and intercepted: it holds and defends itself, keeps its order, and
## goes on with it once nobody bars the way.
const SuiteData := preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const Play := preload("res://tests/invasion_play.gd")
const Drawn := preload("res://tests/fixtures/battle_drawn_up.gd")


## The crown's unit `a` is to flank `target`, the foe beside `interceptor`, who stands face to face
## with it. Nobody loses a man.
func _fixture() -> Dictionary:
	var repo := SuiteData.flat_ground(Play.open_on_invasion(SuiteData.repo()))
	repo.battle_events = {}   # no event interrupts a day
	Drawn.fixed_losses(repo, 0)
	var f := Drawn.draw_up(Drawn.field(repo, 9478, ["infantry"], ["infantry", "infantry", "infantry"]))
	f.battle.def.order.kind = "attack"
	f["a"] = f.att[0]
	f["interceptor"] = f.def[0]
	f["target"] = f.def[1]
	assert_eq(BattleLines.opposite(f.battle, f.a), f.interceptor)
	var raw := {"id": "flank", "unit": f.a, "battle_id": Drawn.ID, "task": "flank", "target_unit": f.target}
	assert_eq(BattleTaskSystem.issue_task(repo, f.state, raw).get("status"), "pending")
	assert_eq(CourierSystem.deliver_one(repo, f.state, {"target": f.a},
		{"action_code": "BATTLE_TASK", "unit_task_id": "flank"}).type, "delivered")
	return f


func _action(f: Dictionary) -> UnitAction:
	return BattleRounds.unit_action(f.repo, f.state, f.battle, f.a)


func test_interceptor_holds_the_flank_then_clearing_resumes_the_original_order() -> void:
	var f := _fixture()
	assert_eq(_action(f).kind, "hold")
	var at := Units.at_m(f.repo, f.state, f.a)
	assert_eq(Play.day(TickEngine.new(f.repo), f.state, true).status, "complete")
	assert_eq(Units.at_m(f.repo, f.state, f.a), at, "it stands its ground")
	assert_eq(BattleSystem.battle_by_id(f.state, Drawn.ID).rounds, 1, "and is fought there")
	var task := BattleTaskSystem.current(f.state, f.a)
	assert_eq(task.request.target_unit, f.target)
	assert_eq(task.status, "received")
	assert_true(task.get("obstruction", {}).get("active", false))
	assert_eq(task.get("obstruction", {}).get("units", []), [f.interceptor])
	assert_string_ends_with(Words.text(f.repo, f.state, task["obstruction"]["reason"]),
		"against " + String(Units.row(f.repo, f.interceptor, f.state)["label"]), "the enemy by name")
	var restored := Drawn.roundtrip(f.state)
	for state: GameState in [f.state, restored]:
		var battle := BattleSystem.battle_by_id(state, Drawn.ID)
		Regiment.edit_of(state, f.interceptor).morale = 0
		assert_eq(BattleBreak.settle(f.repo, state, battle), [f.interceptor] as Array[String], "he breaks and leaves the line")
		assert_eq(Play.day(TickEngine.new(f.repo), state, true).status, "complete")
		battle = BattleSystem.battle_by_id(state, Drawn.ID)
		var pair := BattleEngagement.pair_of(BattleEngagement.pairs(f.repo, state, battle), f.a)
		assert_eq(pair.def, f.target, "never the interceptor")
		var resumed := BattleTaskSystem.current(state, f.a)
		assert_eq(resumed.request.target_unit, f.target)
		assert_false(resumed.get("obstruction", {}).get("active", true))
	assert_eq(SaveLoad.state_hash(f.state), SaveLoad.state_hash(restored))


func test_another_battle_does_not_replace_the_flank_with_the_sides_attack() -> void:
	var f := _fixture()
	f.battle.id = 9479
	f.battle.def.units.assign([f.interceptor])
	var at := Units.at_m(f.repo, f.state, f.a)
	var action := _action(f)
	assert_eq(action.kind, "hold", "an interception battlefield cannot inherit its side attack")
	assert_eq(action.task_id, "flank")
	assert_false(action.has("pursuit_target"))
	Drawn.next_day(f)
	assert_eq(Units.at_m(f.repo, f.state, f.a), at)
	assert_eq(BattleTaskSystem.current(f.state, f.a).request.target_unit, f.target)


func test_search_exhaustion_cancellation_and_withdrawal_never_resume_old_flank() -> void:
	var f := _fixture()
	var at := Units.at_m(f.repo, f.state, f.a)
	f.state.unit_tasks[f.a].orders.flank.status = "search_failed"
	f.state.unit_tasks[f.a].orders.flank.reason = "The finite search found nothing"
	assert_eq(_action(f).kind, "hold")
	Drawn.next_day(f)
	assert_eq(Units.at_m(f.repo, f.state, f.a), at)
	f.state.battles.clear()
	f.state.day += 1
	BattleTaskSystem.track_day(f.repo, f.state)
	assert_ne(f.state.regiments[f.a].order, ArmySystem.ORDER_MARCH)
	assert_eq(BattleTaskSystem.current(f.state, f.a).status, "search_failed")
	f.state.battles.assign([f.battle])
	f.state.unit_tasks[f.a].orders.flank.status = "received"
	Regiment.edit_of(f.state, f.a).tie.battle_retreat = true
	assert_eq(_action(f).kind, "retreat")
	Regiment.edit_of(f.state, f.a).tie.unset("battle_retreat")
	assert_eq(BattleTaskSystem.issue_task(f.repo, f.state, {"id": "cancel", "unit": f.a,
		"battle_id": Drawn.ID, "task": "cancel"}).status, "pending")
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "cancel").status, "received")
	f.state.battles.clear()
	f.state.day += 1
	BattleTaskSystem.track_day(f.repo, f.state)
	assert_eq(BattleTaskSystem.current(f.state, f.a), {})
	assert_ne(f.state.regiments[f.a].order, ArmySystem.ORDER_MARCH)


func test_only_the_foe_opposite_obstructs_and_a_withdrawing_one_grants_no_pursuit() -> void:
	var f := _fixture()
	for file: int in [0, 1]:
		f.battle.ground.cells[f.interceptor].file = file
		f.battle.ground.cells[f.def[2]].file = 1 - file
		if file == 1:
			f.battle.ground.cells.erase(f.def[2])
		var before: Dictionary = f.state.to_dict()
		assert_eq(_action(f).kind, "hold" if file == 0 else "attack", "the interceptor in file %d" % file)
		assert_eq(f.state.to_dict(), before, "contact/action queries never write receipts or RNG")
	f.battle.ground.cells[f.interceptor].file = 0
	Regiment.edit_of(f.state, f.interceptor).tie.battle_retreat = true
	var action := _action(f)
	assert_eq(action.kind, "attack", "original flank may continue when interceptor withdraws")
	assert_false(action.has("pursuit_target"))
	assert_eq(Drawn.pair_of(f, f.interceptor), {}, "nobody strikes him as he goes")


## In a battle on the way to the target, every foe within 5 km bars the way.
func test_on_the_way_a_foe_within_contact_obstructs() -> void:
	for off: int in [5000, 5001]:
		var f := _fixture()
		f.battle.id = 9479
		f.battle.def.units.assign([f.interceptor])
		Drawn.stand(f.state, f.interceptor, Units.at_m(f.repo, f.state, f.a) + Vector2i(-off, 0))
		BattleTaskSystem.note_interception(f.repo, f.state, f.battle, f.a)
		assert_eq(BattleTaskSystem.current(f.state, f.a).get("obstruction", {}).get("active", false), off == 5000, "%d m off" % off)


func test_failed_personnel_round_freezes_self_defence_through_clearance_and_json_retry() -> void:
	var f := _fixture()
	Drawn.fixed_losses(f.repo, 1000)
	var spoilt := Drawn.spoil(f.state, f.interceptor)
	assert_true(BattleSystem.fight(f.repo, f.state, f.battle, []).has("error"))
	var pending: Dictionary = f.battle.pending_round.duplicate(true)
	var task := BattleTaskSystem.current(f.state, f.a)
	var draw: Dictionary = f.state.rng.to_dict()
	assert_eq(pending.unit_actions[f.a].kind, "hold")
	assert_true(task.get("obstruction", {}).get("active", false))
	BattleLines.release(f.battle, f.interceptor)
	assert_true(BattleSystem.fight(f.repo, f.state, f.battle, []).has("error"))
	assert_eq(f.battle.pending_round, pending)
	assert_eq(BattleTaskSystem.current(f.state, f.a), task)
	assert_eq(f.state.rng.to_dict(), draw)
	var restored := Drawn.roundtrip(f.state)
	for state: GameState in [f.state, restored]:
		Drawn.mend(state, spoilt)
		assert_false(BattleSystem.fight(f.repo, state, BattleSystem.battle_by_id(state, Drawn.ID), []).has("error"))
	assert_eq(SaveLoad.state_hash(f.state), SaveLoad.state_hash(restored))
	assert_eq(f.state.rng.to_dict(), draw)


func test_real_field_encounter_pauses_task_and_keeps_known_target_geometry() -> void:
	var f := _fixture()
	var at := Units.at_m(f.repo, f.state, f.a)
	Drawn.stand(f.state, f.target, at + Vector2i(-10000, 0))
	Drawn.stand(f.state, f.def[2], at + Vector2i(-60000, 0))
	f.state.battles.clear()
	BattleTaskSystem.track_day(f.repo, f.state)
	var known: Dictionary = BattleTaskSystem.current(f.state, f.a).flank.known.duplicate(true)
	BattleContacts.detect_contacts(f.repo, f.state)
	var encounter := BattleSystem.battle_of(f.state, f.a)
	assert_false(encounter == null)
	assert_ne(encounter.id, Drawn.ID)
	assert_eq(BattleSystem.battle_of(f.state, f.interceptor), encounter)
	assert_eq(BattleRounds.unit_action(f.repo, f.state, encounter, f.a).kind, "hold")
	assert_eq(Play.day(TickEngine.new(f.repo), f.state, true).status, "complete")
	var task := BattleTaskSystem.current(f.state, f.a)
	assert_true(task.get("obstruction", {}).get("active", false))
	assert_eq(task.request.target_unit, f.target)
	assert_eq(task.flank.known, known, "interception cannot use other columns' knowledge to rewrite the route")
	var replay := Drawn.roundtrip(f.state)
	for state: GameState in [f.state, replay]:
		var before: Dictionary = state.unit_tasks.duplicate(true)
		CourierSystem.deliver_one(f.repo, state, {"target": f.a}, {"action_code": "BATTLE_TASK", "unit_task_id": "flank"})
		assert_eq(state.unit_tasks, before, "redelivery cannot clear the obstruction or replace the target")
		var b := BattleSystem.battle_of(state, f.a)
		b.side(BattleRules.side_of(b, f.interceptor)).order = Battle.Order.new("retreat")
		Drawn.stand(state, f.interceptor, at + Vector2i(0, -20000))
		Regiment.edit_of(state, f.interceptor).tie.battle_retreat = true
		assert_eq(Play.day(TickEngine.new(f.repo), state, true).status, "complete")
		assert_true(BattleSystem.battle_of(state, f.a) == null, "actual separation ends the interception")
		assert_eq(Play.day(TickEngine.new(f.repo), state, true).status, "complete")
		assert_false(BattleTaskSystem.current(state, f.a).get("obstruction", {}).get("active", true))
		assert_eq(BattleTaskSystem.current(state, f.a).request.target_unit, f.target)
	assert_eq(SaveLoad.state_hash(f.state), SaveLoad.state_hash(replay))


func test_delivered_replacement_owns_the_unit_after_interception_clears() -> void:
	var f := _fixture()
	Drawn.fight(f)
	assert_true(BattleTaskSystem.current(f.state, f.a).get("obstruction", {}).get("active", false))
	assert_eq(BattleTaskSystem.issue_task(f.repo, f.state, {"id": "defend", "unit": f.a,
		"battle_id": Drawn.ID, "task": "defend"}).status, "pending")
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "defend").status, "received")
	Regiment.edit_of(f.state, f.interceptor).y_m -= 5000
	f.state.battles.clear()
	f.state.day += 1
	BattleTaskSystem.track_day(f.repo, f.state)
	assert_eq(BattleTaskSystem.current(f.state, f.a).request.id, "defend")
	assert_eq(f.state.unit_tasks[f.a].orders.flank.status, "replaced")
	assert_ne(f.state.regiments[f.a].order, ArmySystem.ORDER_MARCH)
