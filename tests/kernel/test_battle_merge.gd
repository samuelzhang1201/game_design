extends GutTest
## Two battles merge when blocks of two foes touch across them. Hand-computed with battle_cell_m 3000
## and battle_group_contact_m 100 (data/battle/balance.csv): centres 3100 m apart are in contact.
const SuiteData := preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const BattleScenario := preload("res://tests/fixtures/battle_scenario.gd")


## Battle 1: foe f1 attacks crown p1; battle 2: crown p2 attacks foe f2, each pair face to face in its
## own cells: p1 (0,0), f1 (0,3100), f2 `f2_at`, p2 3100 m east of him unless `p2_at` says otherwise.
func _fixture(f2_at := Vector2i(3000, 0), p2_at := Vector2i.MAX) -> Dictionary:
	var repo := SuiteData.open_country(SuiteData.repo())
	var state := SuiteData.campaign(repo, 9447)
	state.town_seat.clear()  # These field fixtures place mobile columns away from their town seats.
	var mine := state.regiments.keys()
	mine.sort()
	var foes := state.foes.keys()
	foes.sort()
	assert_gte(foes.size(), 2, "fixture needs two foes")
	var p1 := String(mine[0])
	var p2 := String(mine[1])
	var f1 := String(foes[0])
	var f2 := String(foes[1])
	var at := {p1: Vector2i(0, 0), f1: Vector2i(0, 3100), f2: f2_at,
		p2: p2_at if p2_at != Vector2i.MAX else f2_at + Vector2i(3100, 0)}
	for code: String in at:
		_ready_unit(repo, state, code, at[code])
	var b1 := Battle.from_dict({"id": 1, "att": [f1], "def": [p1], "rounds": 1, "start_day": 5, "town": "",
		"place_x_m": 0, "place_y_m": 0, "actions": {}, "parley": {"battle_id": 1, "agreed": {}}})
	var b2 := Battle.from_dict({"id": 2, "att": [p2], "def": [f2], "rounds": 3, "start_day": 3, "town": "",
		"place_x_m": 80, "place_y_m": 0, "actions": {}, "parley": {"battle_id": 2, "agreed": {"marker": {"policy": "kept"}}}})
	state.battles.assign([b1, b2])
	state.tick = 1
	state.day = 7
	for b: Battle in state.battles:
		BattleFormation.ensure(b)
		for side: String in BattleSystem.SIDES:
			BattleReport.enroll(state, b, String(b.side(side).units[0]), side)
			BattleBreak.bring(b, side, String(b.side(side).units[0]))
		BattleDeployment.choose_ground(repo, state, b)
	return {"repo": repo, "state": state, "p1": p1, "p2": p2, "f1": f1, "f2": f2, "b1": b1, "b2": b2, "mine": mine}


func _ready_unit(repo: DataRepository, state: GameState, code: String, at: Vector2i) -> void:
	var drawn := Regiment.edit_of(state, code)
	drawn.x_m = at.x
	drawn.y_m = at.y
	drawn.supplies = 100000
	drawn.morale = 100
	drawn.order = ArmySystem.ORDER_GARRISON
	for arm: String in repo.arms:
		Unit.edit_of(state, code).set_men(arm, 0)
	Unit.edit_of(state, code).infantry = 40
	Personnel.replace(repo, state, code, 40)


func _people(state: GameState) -> String:
	return JSON.stringify(StateRecord.save_table(state.military_cohorts)).sha256_text()


func test_contact_inside_reach_merges_by_allegiance() -> void:
	var f := _fixture()
	var events := BattleMerge.day(f.repo, f.state)
	assert_eq(f.state.battles.size(), 1)
	var s: Battle = f.state.battles[0]
	assert_eq(s.id, 1)
	assert_eq(s.def.units, [f.p1, f.p2])
	assert_eq(s.att.units, [f.f1, f.f2])
	assert_eq(f.state.battle_aliases, {"2": 1})
	assert_eq(s.start_day, 3)
	assert_eq(s.sources["2"].talk.parley.agreed.keys(), ["marker"])
	assert_eq(s.sources["2"].talk.parley.agreed["marker"].policy, "kept")
	assert_eq(events.size(), 1)
	assert_eq(events[0].kind, "merge")
	assert_eq(int(events[0].battle_id), 1)
	assert_eq(int(events[0].absorbed), 2)
	assert_false(Msg.is_blank(events[0].reason))
	assert_true(events[0] in s.book.report_events)


func test_reach_is_inclusive_and_only_whole_metres() -> void:
	var f := _fixture(Vector2i(3100, 0))
	BattleMerge.day(f.repo, f.state)
	assert_eq(f.state.battles.size(), 1, "a cell and 100 m is inclusive contact")
	var g := _fixture(Vector2i(3101, 0))
	var before := SaveLoad.state_hash(g.state)
	assert_eq(BattleMerge.day(g.repo, g.state), [], "3101 m is outside contact")
	assert_eq(g.state.battles.size(), 2)
	assert_eq(SaveLoad.state_hash(g.state), before, "a merge that is not made writes nothing")


func test_same_allegiance_close_together_never_merges() -> void:
	var f := _fixture(Vector2i(50000, 50000), Vector2i(10, 0))
	BattleMerge.day(f.repo, f.state)
	assert_eq(f.state.battles.size(), 2)


func test_alias_resolves_and_chains() -> void:
	var f := _fixture()
	BattleMerge.day(f.repo, f.state)
	assert_eq(BattleSystem.battle_by_id(f.state, 2), f.state.battles[0])
	assert_eq(BattleSystem.canonical(f.state, 2), 1)
	assert_eq(BattleSystem.canonical(f.state, 1), 1)
	f.state.battle_aliases["7"] = 2
	assert_eq(BattleSystem.canonical(f.state, 7), 1)
	assert_null(BattleSystem.battle_by_id(f.state, 99))


func test_records_migrate_without_loss_or_doubling() -> void:
	var f := _fixture()
	var n1: int = f.b1.book.personnel_entries.size()
	var n2: int = f.b2.book.personnel_entries.size()
	StateRecord.load_table({"6": {"token": "a", "event_id": ""}}, f.b1.happenings.event_checks)
	StateRecord.load_table({"6": {"token": "b", "event_id": ""}, "5": {"token": "c", "event_id": ""}},
		f.b2.happenings.event_checks)
	f.b2.happenings.event_reinforcements_consumed.assign([f.p2])
	f.b1.happenings.event_reinforcements_consumed.assign([f.p2])
	f.b2.flight.withdrawal_costs = [{"code": f.f2, "morale": -1}]
	f.b2.ground.reserves = {f.f2: {"since_day": 3, "reason": "r"}}
	f.b2.flight.broken = {f.f2: 36}
	BattleMerge.day(f.repo, f.state)
	var s: Battle = f.state.battles[0]
	assert_eq(s.book.personnel_entries.size(), n1 + n2)
	assert_eq(s.book.unit_entries.size(), 4)
	assert_eq(s.book.unit_entries[f.p2].side, "def", "the absorbed crown unit sits on the crown side")
	assert_eq(s.book.unit_entries[f.f2].side, "att")
	for id: String in s.book.personnel_entries:
		assert_eq(s.book.personnel_entries[id].side, BattleRules.side_of(s, String(s.book.personnel_entries[id].unit_code)))
	assert_eq(s.happenings.event_checks["6"].token, "a", "the survivor's mark for a day stands")
	assert_eq(s.happenings.event_checks["5"].token, "c")
	assert_eq(s.happenings.event_reinforcements_consumed, [f.p2])
	assert_eq(s.flight.withdrawal_costs.size(), 1)
	assert_true(s.ground.reserves.has(f.f2))
	assert_eq([s.att.brought, s.def.brought], [[f.f1, f.f2], [f.p1, f.p2]], "each side answers for all that were brought to it")
	assert_eq(s.flight.broken, {f.f2: 36})
	assert_eq(s.rounds, 3)


func test_a_merge_never_fights_a_unit_twice_a_day() -> void:
	var f := _fixture()
	f.b2.att.order = Battle.Order.new("attack")
	f.b2.def.order = Battle.Order.new("hold")
	BattleDeployment.deploy_day(f.repo, f.state, f.b2)
	assert_eq(BattleSystem.step_battle(f.repo, f.state, 2).status, "complete")
	assert_eq(f.b2.rounds, 4, "battle 2 has fought today")
	assert_eq(BattleMerge.day(f.repo, f.state).size(), 1)
	var s: Battle = f.state.battles[0]
	s.att.order = Battle.Order.new("attack")
	s.def.order = Battle.Order.new("attack")
	var people := _people(f.state)
	for id: int in [1, 2]:
		assert_eq(BattleSystem.step_battle(f.repo, f.state, id).events, [])
	assert_eq(s.rounds, 4, "no second round")
	assert_eq(_people(f.state), people, "nor a second loss")


## The crown's four of battle 1 and four of battle 2 make eight: six take the cells, two wait off the
## field with none, and one of them comes in when a unit breaks.
func test_merged_side_of_eight_waits_and_comes_in() -> void:
	var f := _fixture()
	for i: int in 6:
		var code := String(f.mine[2 + i])
		var battle: Battle = f.b1 if i < 3 else f.b2
		_ready_unit(f.repo, f.state, code, Vector2i(0, -3100 * (i + 1)) if i < 3 else Vector2i(6100, 3100 * (i - 2)))
		assert_true(BattleContacts.join(f.repo, f.state, battle.id, code, "def" if i < 3 else "att"))
	assert_eq(BattleMerge.day(f.repo, f.state).size(), 1)
	var s: Battle = f.state.battles[0]
	assert_eq(s.def.units.size(), 8)
	var waiting: Array = s.def.units.filter(func(code: String) -> bool: return BattleLines.cell_of(s, code).is_empty())
	assert_eq(waiting.size(), 2)
	f.state.day += 1
	var stood := Units.at_m(f.repo, f.state, waiting[0])
	BattleDeployment.deploy_day(f.repo, f.state, s)
	assert_eq(Units.at_m(f.repo, f.state, waiting[0]), stood, "a unit that waits does not walk")
	Regiment.edit_of(f.state, f.p1).morale = 0
	assert_eq(BattleBreak.settle(f.repo, f.state, s), [f.p1] as Array[String])
	f.state.day += 1
	BattleDeployment.deploy_day(f.repo, f.state, s)
	var still: Array = waiting.filter(func(code: String) -> bool: return BattleLines.cell_of(s, code).is_empty())
	assert_eq(still.size(), 1, "one has come in")
	assert_eq(BattleLines.cell_of(s, f.p1), {})
	assert_ne(BattleLines.holder(s, "def", BattleCells.FRONT, 0), "", "the broken unit's place is relieved")


func test_merge_keeps_the_survivors_cells() -> void:
	var f := _fixture()
	var held: Dictionary = f.b1.ground.cells.duplicate(true)
	assert_eq(held.size(), 2)
	var ground := [f.b1.spot.place_x_m, f.b1.spot.place_y_m, f.b1.ground.deployment_axis_deg]
	BattleMerge.day(f.repo, f.state)
	var s: Battle = f.state.battles[0]
	for code: String in held:
		assert_eq(s.ground.cells[code], held[code])
	assert_eq([s.spot.place_x_m, s.spot.place_y_m, s.ground.deployment_axis_deg], ground, "the line stands where it stood")
	for code: String in [f.p2, f.f2]:
		assert_eq(s.ground.cells[code], {"line": BattleCells.FRONT, "file": -1}, "the absorbed take the next file")


func test_the_lines_of_a_merged_battle_are_closed_if_either_were() -> void:
	var f := _fixture()
	f.b2.ground.joined_day = 36
	BattleMerge.day(f.repo, f.state)
	assert_eq(int(f.state.battles[0].ground.joined_day), 36)


func test_a_decided_battle_does_not_merge() -> void:
	for which: String in ["b1", "b2"]:
		var f := _fixture()
		f[which].flight.routed_side = "att"
		var before := SaveLoad.state_hash(f.state)
		assert_eq(BattleMerge.day(f.repo, f.state), [])
		assert_eq(f.state.battles.size(), 2)
		assert_eq(SaveLoad.state_hash(f.state), before)


func test_a_second_pass_changes_nothing() -> void:
	var f := _fixture()
	BattleMerge.day(f.repo, f.state)
	var before := JSON.stringify(f.state.to_dict())
	assert_eq(BattleMerge.day(f.repo, f.state), [])
	assert_eq(JSON.stringify(f.state.to_dict()), before)


func test_json_roundtrip_keeps_aliases_and_sources() -> void:
	var f := _fixture()
	BattleMerge.day(f.repo, f.state)
	var loaded := BattleScenario.roundtrip(f.state)
	assert_eq(loaded.battle_aliases, {"2": 1})
	assert_eq(loaded.battles[0].sources["2"].talk.parley.agreed.keys(), ["marker"])
	assert_eq(loaded.battles[0].sources["2"].talk.parley.agreed["marker"].policy, "kept")
	assert_eq(BattleSystem.battle_by_id(loaded, 2).id, 1)
	var d: Dictionary = f.state.to_dict()
	d.erase("battle_aliases")
	assert_eq(GameState.from_dict(JSON.parse_string(JSON.stringify(d))).battle_aliases, {})


func test_town_battle_survives_a_field_battle() -> void:
	var f := _fixture()
	f.b2["town"] = String(f.repo.burgs.keys()[0])
	BattleMerge.day(f.repo, f.state)
	assert_eq(f.state.battles.size(), 1)
	assert_eq(f.state.battles[0].id, 2)
	assert_eq(f.state.battles[0].town, f.b2.town)
	assert_eq(f.state.battle_aliases, {"1": 2})
	assert_eq(f.state.battles[0].start_day, 3)


func test_two_town_battles_never_merge() -> void:
	var f := _fixture()
	f.b1["town"] = "a"
	f.b2["town"] = "b"
	BattleMerge.day(f.repo, f.state)
	assert_eq(f.state.battles.size(), 2)


func test_a_pending_round_blocks_the_merge() -> void:
	var f := _fixture()
	f.b2.pending_round = PendingRound.from_dict({"round": 4})
	BattleMerge.day(f.repo, f.state)
	assert_eq(f.state.battles.size(), 2)


func test_prepare_day_runs_the_merge() -> void:
	var f := _fixture()
	var events := BattleContacts.prepare_day(f.repo, f.state)
	assert_eq(f.state.battles.size(), 1)
	assert_true(events.any(func(e: Dictionary) -> bool: return e.kind == "merge"))


func test_merge_keeps_an_absorbed_units_place_pursuit_and_charge() -> void:
	var f := _fixture()
	Regiment.edit_of(f.state, f.p2).tie.charge = Regiment.Charge.new(39)
	assert_true(BattleTaskSystem.issue_task(f.repo, f.state, {"id": "merged-pursuit", "unit": f.p2,
		"battle_id": 2, "task": "pursue", "target_unit": f.f2, "max_route_m": 1000}).is_ok())
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, "merged-pursuit").status, "received")
	BattleTaskSystem.credit_pursuit(f.repo, f.state, f.p2, 77)
	var at := Units.at_m(f.repo, f.state, f.p2)
	BattleMerge.day(f.repo, f.state)
	assert_eq(f.state.battles.size(), 1)
	assert_eq(Units.at_m(f.repo, f.state, f.p2), at, "the merge moves nobody")
	assert_eq(BattleTaskSystem.current(f.state, f.p2).pursuit.route_m, 77)
	assert_eq(f.state.regiments[f.p2].tie.charge.ready_day, 39)


func test_a_unit_that_broke_in_one_battle_and_stands_in_the_other_fights_on() -> void:
	var f := _fixture()
	f.b1.flight.broken = {f.p2: 6, f.f1: 6}
	BattleMerge.day(f.repo, f.state)
	assert_eq(f.state.battles.size(), 1)
	assert_eq(f.state.battles[0].flight.broken, {f.f1: 6})
