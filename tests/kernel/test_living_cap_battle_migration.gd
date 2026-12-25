extends "res://tests/kernel/military_reorganization_fixture.gd"

## The rows of a hundred an older save keeps of a unit in battle.
func _legacy_rows(at: Vector2i) -> Array:
	return [{"count": 50, "role": "front", "x_m": at.x, "y_m": at.y, "slot": 11},
		{"count": 1, "role": "reserve", "x_m": at.x, "y_m": at.y + 40, "slot": 12}]


## A battle of an older save with `unit` alone on the attacking side.
func _old_battle(unit: String, more := {}) -> Battle:
	var at := Units.at_m(repo, state, original)
	var row := {"id": 7, "place_x_m": at.x, "place_y_m": at.y, "town": "", "att": [unit], "def": [], "rounds": 0,
		"actions": {}, "groups": {unit: _legacy_rows(at)}, "group_facing": {unit: 37}, "group_anchor_m": {unit: [at.x, at.y]}}
	row.merge(more, true)
	return Battle.from_dict(row)


func _all_fit() -> void:
	state.military_cohorts.common.fit = 1000
	state.military_cohorts.common.wounded = 0


func test_a_split_unit_keeps_the_cell_its_children_wait() -> void:
	_all_fit()
	state.battles = [_old_battle(original, {"pending_round": {}, "rounds": 3,
		"unit_formations": {original: {"current": "line"}}, "reports": [{"unit": original, "loss": 9}]})]
	state.battle_aliases = {"6": 7}
	StateRecord.load_table({original: {"current_id": "charge", "orders": {"charge": {"status": "received", "request": {"task": "charge"}}}}}, state.unit_tasks)
	Regiment.edit_of(state, original).tie.charge = Regiment.Charge.new()
	Regiment.edit_of(state, original).extra["group_next_slot"] = 90
	state.king_state.follow_code = original
	var tasks := StateRecord.save_table(state.unit_tasks)
	assert_eq(_reconcile().status, Progress.COMPLETE)
	var children := _children()
	assert_eq(children.size(), 2)
	if children.size() != 2: return
	var battle: Battle = state.battles[0]
	assert_eq(battle.att.units, children)
	assert_eq(battle.att.brought, children)
	assert_eq(battle.rounds, 3)
	assert_eq(battle.extra["reports"], [{"unit": original, "loss": 9}])
	assert_eq(state.battle_aliases, {"6": 7})
	assert_eq(StateRecord.save_table(state.unit_tasks), tasks)
	assert_eq(state.king_state.follow_code, original)
	for code: String in children:
		assert_false(state.regiments[code].tie.charge != null)
		assert_false(state.regiments[code].extra.has("group_next_slot"))
	for key: String in BattleCellsMigration.OLD_KEYS:
		assert_false(battle.to_dict().has(key), key)
	assert_eq(BattleLines.cell_of(battle, original), {"line": BattleCells.FRONT, "file": 0})
	var hash_before := SaveLoad.state_hash(state)
	assert_eq(_reconcile().status, Progress.COMPLETE)
	assert_eq(SaveLoad.state_hash(state), hash_before)


func test_a_battle_laid_out_in_cells_keeps_them_when_its_unit_splits() -> void:
	_all_fit()
	state.battles = [Battle.from_dict({"id": 7, "place_x_m": 0, "place_y_m": 0, "town": "", "att": [original], "def": [], "rounds": 2,
		"actions": {}, "cells_version": 1, "cells": {original: {"line": BattleCells.FRONT, "file": 0}},
		"brought": {"att": [original], "def": []}, "formed_day": {original: 1}})]
	assert_eq(_reconcile().status, Progress.COMPLETE)
	var children := _children()
	assert_eq(children.size(), 2)
	if children.size() != 2: return
	var battle: Battle = state.battles[0]
	assert_eq(battle.ground.cells, {original: {"line": BattleCells.FRONT, "file": 0}}, "the child waits for a cell")
	assert_eq(battle.att.brought, children, "both count in what the side brought")
	assert_eq(BattleTaskSystem.combat_action(repo, state, battle, children[1]).kind, "hold")


func test_a_wounded_only_child_takes_no_cell() -> void:
	state.battles.assign([_old_battle(original)])
	assert_eq(_reconcile().status, Progress.COMPLETE)
	var children := _children()
	assert_eq(children.size(), 2)
	if children.size() != 2: return
	assert_true(BattleLines.cell_of(state.battles[0], children[1]).is_empty())

func test_paid_assembling_reservations_partition_without_receipt_or_gear_replay() -> void:
	state.military_cohorts.common.wounded = 899
	state.military_cohorts.common.initial -= 101
	_add("paid", 101, 0)
	state.military_cohorts.paid.stage = "assembling"
	var project := RecruitmentProject.new()
	project.request = RecruitmentProject.Request.of({"request_id": "paid", "mode": "reinforce", "unit_code": original, "arm": "cavalry",
		"total": 101, "noble_permille": 0, "source_province": state.military_cohorts.paid.source_province,
		"source_population_field": "rural_population", "assembly_town": state.army_roster[original].camp_town,
		"commander_id": state.military_rosters[original].commander_id})
	project.quote.unit_code = original
	project.quote.arm = "cavalry"
	project.quote.equipment = 5
	project.quote.gold = 99
	project.cohort_ids = ["paid"]
	var paid := [project.request.to_dict(), project.quote.to_dict()]
	state.recruitment_projects["paid"] = project
	assert_eq(_reconcile().status, Progress.COMPLETE)
	var children := _children()
	if children.size() != 2: return
	var totals := [0, 0]
	for i: int in children.size():
		for id: String in state.military_rosters[children[i]].cohort_ids:
			var cohort: MilitaryCohort = state.military_cohorts[id]
			totals[i] += int(cohort.fit) + int(cohort.wounded)
	assert_eq(totals, [501, 500])
	project = state.recruitment_projects["paid"]
	assert_eq(project.unit_codes, children)
	assert_eq([project.request.to_dict(), project.quote.to_dict()], paid)
	var gear := 0
	for pieces: int in project.equipment_by_unit.values(): gear += pieces
	assert_eq(gear, 5)
	var before := state.to_dict()
	assert_eq(_reconcile().status, Progress.COMPLETE)
	assert_eq(state.to_dict(), before)

func test_new_child_without_a_task_holds_under_an_attacking_side() -> void:
	_all_fit()
	state.battles.assign([_old_battle(original, {"actions": {"att": {"kind": "attack"}}})])
	assert_eq(_reconcile().status, Progress.COMPLETE)
	var children := _children()
	if children.size() != 2: return
	assert_null(BattleTaskSystem.current(state, children[1]))
	assert_eq(BattleTaskSystem.combat_action(repo, state, state.battles[0], children[1]).kind, "hold", "New detachment receives no inherited side attack")
	assert_eq(BattleTaskSystem.combat_action(repo, state, state.battles[0], original).kind, "attack")
	var events := StateRecord.save_table(state.military_events)
	var child: String = children[1]
	StateRecord.load_table({child: {"current_id": "received-advance", "orders": {"received-advance": {
		"status": "received", "request": {"id": "received-advance", "battle_id": 7, "task": "advance"}}}}}, state.unit_tasks)
	assert_eq(BattleTaskSystem.combat_action(repo, state, state.battles[0], child).kind, "attack", "A genuine received task overrides migration hold")
	state.battles[0].att.order.kind = "retreat"
	assert_eq(BattleTaskSystem.combat_action(repo, state, state.battles[0], child).kind, "retreat", "Rout and actual withdrawal still take precedence")
	assert_eq(StateRecord.save_table(state.military_events), events)


func test_unrelated_idle_units_migrate_while_a_frozen_round_waits() -> void:
	var frozen_unit: Dictionary = state.army_roster[original].duplicate(true)
	frozen_unit.regiment_code = "frozen"
	state.army_roster.frozen = frozen_unit
	state.military_rosters.frozen = UnitRoster.from_dict({"commander_id": "", "cohort_ids": ["frozen"]})
	state.regiments.frozen = state.regiments[original].clone() as Regiment
	var source := state.military_cohorts.common.clone()
	source.id = "frozen"
	source.unit_code = "frozen"
	source.fit = 1001
	source.wounded = 0
	source.captured_current = 0
	source.dead = 0
	source.released = 0
	source.initial = 1001
	state.military_cohorts.frozen = source
	var round_input := {"att": ["frozen"], "roll": 99, "costs": [{"code": "frozen", "supplies": 17, "reason": ""}]}
	state.battles.assign([_old_battle("frozen", {"pending_round": round_input.duplicate(true)})])
	assert_eq(_reconcile().status, Progress.RUNNING)
	assert_eq(_children().size(), 2)
	assert_eq(state.battles[0].pending_round.att, ["frozen"] as Array[String])
	assert_eq(state.battles[0].pending_round.roll, 99)
	assert_eq(state.battles[0].pending_round.extra, {})
	assert_eq(Roster.living(state, "frozen"), 1001)
	assert_eq(int(state.military_migration.get("living_cap_version", 0)), 0)
	var before := SaveLoad.state_hash(state)
	assert_eq(_reconcile().status, Progress.RUNNING)
	assert_eq(SaveLoad.state_hash(state), before)
	state.battles[0].pending_round = null
	assert_eq(_reconcile().status, Progress.COMPLETE)
	assert_eq(state.military_migration.living_cap_version, 2)
	assert_eq(state.battles[0].att.units, ["frozen", "frozen:living:v2:1"])

func test_migration_hold_follows_saved_battle_alias_without_a_task() -> void:
	_all_fit()
	state.battles.assign([_old_battle(original, {"actions": {"att": {"kind": "attack"}}})])
	assert_eq(_reconcile().status, Progress.COMPLETE)
	var children := _children()
	if children.size() != 2: return
	# A merged survivor retains unit state and aliases, not arbitrary source battle fields.
	state.battles.assign([Battle.from_dict({"id": 1, "att": state.battles[0].att.units, "def": [], "actions": {"att": {"kind": "attack"}}})])
	state.battle_aliases["7"] = 1
	assert_null(BattleTaskSystem.current(state, children[1]))
	assert_eq(BattleTaskSystem.combat_action(repo, state, state.battles[0], children[1]).kind, "hold")

func test_no_task_child_uses_defensive_strength_under_attacking_side() -> void:
	_all_fit()
	state.battles.assign([_old_battle(original, {"actions": {"att": {"kind": "attack"}}})])
	assert_eq(_reconcile().status, Progress.COMPLETE)
	var children := _children()
	if children.size() != 2: return
	var child: String = children[1]
	var strength := BattleRounds.unit_strength(repo, state, child, Callable(), true)
	assert_false(strength.has("error"), str(strength))
	assert_true(strength.factors.any(func(f: Dictionary) -> bool: return f.source == "stance:defence"))
	assert_true(strength.factors.any(func(f: Dictionary) -> bool: return f.source == "camp:defence"))
	var defence := BattleRounds.unit_strength(repo, state, child, Callable(), false)
	assert_eq(strength, defence, "A held child's strength cannot inherit its side's attack flag")
	assert_eq(BattleRounds.side_power(repo, state, [child], Callable(), true), defence.power)
	assert_null(BattleTaskSystem.current(state, child), "No synthetic task is needed for defence")
