extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
const Play := preload("res://tests/invasion_play.gd")

func _fixture() -> Dictionary:
	var repo := SuiteData.no_clearance(SuiteData.open_country(SuiteData.repo()))
	# These exact loss fixtures use legal, fully engaged line fronts (20 m discs, 80 m pitch).
	for row: Dictionary in repo.unit_footprints.values():
		row.radius_m = 20
		row.pitch_m = 80
	var state := Scenario.contact(repo, 10)
	BattleContacts.detect_contacts(repo, state)
	var battle: Dictionary = state.battles[0]
	# Retreat arithmetic uses a melee attacker; ranged geometry is tested separately.
	for attacker: String in battle.att:
		var people := ArmySystem.fit_count(repo, state, attacker)
		for arm: String in repo.world_table("military", "unit_types"):
			state.army_roster[attacker][arm] = "0"
		state.army_roster[attacker]["infantry"] = str(people)
	var unit := String(battle.def[0])
	var codes := Play.land_regiments(repo, 400)
	codes.erase(unit)
	var other := String(codes[0])
	var at := Units.at_m(repo, state, unit)
	Play.place(repo, state, other, at + Vector2i(0, 1000), ArmySystem.ORDER_STANDBY)
	battle.def.append(other)
	battle.actions = {"att": {"kind": "hold"}, "def": {"kind": "hold"}}
	for code: String in battle.att + battle.def:
		var entry := Units.record(state, code)
		entry.morale = 100
		entry.supplies = 10000
	var attacker := String(battle.att[0])
	# All incoming attackers fit opposite the holding ally; its hand-made 100‰
	# outcome therefore remains fully exposed, while the other unit can withdraw.
	var fit := mini(ArmySystem.fit_count(repo, state, attacker), ArmySystem.fit_count(repo, state, other))
	var resized := preload("res://tests/kernel/personnel_helpers.gd").replace(repo, state, attacker, fit)
	assert_false(resized.has("error"))
	for arm: String in repo.world_table("military", "unit_types"):
		state.army_roster[other][arm] = "0"
	state.army_roster[other].is_royal = "0"
	state.army_roster[other].infantry = str(ArmySystem.fit_count(repo, state, other))
	# Face the compact fronts across the legal homeward route, so withdrawal
	# travels away from both opponents and allies rather than through a friend.
	var probe := GameState.from_dict(state.to_dict())
	assert_true(BattleRetreat.fall_back(repo, probe, unit, probe.battles[0]))
	var destination := Units.record(probe, unit)
	var away := Vector2(Vector2i(int(destination.dest_x_m), int(destination.dest_y_m)) - at).normalized()
	var across := Vector2(-away.y, away.x)
	var face := WarFront.facing_deg(away)
	var base := at
	var n := BattleGroups.counts(ArmySystem.fit_count(repo, state, attacker), 100).size()
	var m := BattleGroups.counts(ArmySystem.fit_count(repo, state, other), 100).size()
	# The holder's front rows align with the attacker's last m rows; the withdrawing
	# line is 60 m to its side, so both friends are reachable without overlapping.
	Play.place(repo, state, attacker, base - Vector2i((away * 120).round()), ArmySystem.ORDER_STANDBY)
	Play.place(repo, state, unit, base, ArmySystem.ORDER_STANDBY)
	Play.place(repo, state, other, base - Vector2i((away * 60).round()) + Vector2i((across * (n - m) * 40).round()), ArmySystem.ORDER_STANDBY)
	state.foes[attacker].facing_deg = face
	state.regiments[unit].facing_deg = posmod(face + 180, 360)
	state.regiments[other].facing_deg = posmod(face + 180, 360)
	battle.erase("groups")
	battle.erase("deployment_axis_deg")
	var placed := {}
	for code: String in battle.att + battle.def:
		placed[code] = Units.at_m(repo, state, code)
	assert_true(BattleGroups.refresh(repo, state, battle))
	# Units deploy as one block; these loss fixtures deliberately bypass that
	# deployment and keep hand-laid single-rank fronts at the placed anchors, 80 m
	# apart across each facing, as saved rows the kernel then reads.
	for code: String in battle.att + battle.def:
		var rows: Array = battle.groups[code]
		var spot: Vector2i = placed[code]
		var entry := Units.record(state, code)
		entry.x_m = spot.x
		entry.y_m = spot.y
		battle.group_anchor_m[code] = [spot.x, spot.y]
		var anchor := Vector2(spot)
		var facing := WarFront.facing_vector(int(battle.group_facing[code]))
		for i: int in rows.size():
			var point := Vector2i((anchor + Vector2(-facing.y, facing.x) * 80.0 * (i - (rows.size() - 1) / 2.0)).round())
			rows[i].x_m = point.x
			rows[i].y_m = point.y
			rows[i].role = "front"
	return {"repo": repo, "state": state, "battle": battle, "unit": unit, "other": other, "at": base}

func _issue(f: Dictionary, id: String, task := "retreat") -> void:
	assert_eq(BattleTaskSystem.issue_task(f.repo, f.state, {"id": id, "unit": f.unit,
		"battle_id": int(f.battle.id), "task": task}).get("status"), "pending")

func _receive(f: Dictionary, id: String) -> void:
	assert_eq(BattleTaskSystem.deliver_task(f.repo, f.state, id).get("status"), "received")

func _fight(f: Dictionary) -> Dictionary:
	var events: Array = []
	return BattleSystem.fight(f.repo, f.state, f.battle, events)

func test_receipt_starts_only_recipient_real_route_and_preserves_packing() -> void:
	var f := _fixture()
	var entry: Dictionary = f.state.regiments[f.unit]
	entry.camp_state = {"phase": CampSystem.CAMPED, "site": {"x_m": f.at.x, "y_m": f.at.y}}
	_issue(f, "withdraw")
	_fight(f)
	assert_false(bool(entry.get("battle_retreat", false)), "pending is inert")
	f.state.day += 1
	_receive(f, "withdraw")
	_fight(f)
	assert_true(bool(entry.get("battle_retreat", false)))
	assert_eq(String(entry.order), ArmySystem.ORDER_MARCH)
	assert_false(bool(f.state.regiments[f.other].get("battle_retreat", false)))
	assert_eq(BattleOrders.kind(f.battle, "def"), "hold")
	assert_true(f.unit in f.battle.def, "receipt cannot remove physical contact")
	assert_eq(Units.at_m(f.repo, f.state, f.unit), f.at)
	ArmyMarch.march_day(f.repo, f.state)
	assert_eq(Units.at_m(f.repo, f.state, f.unit), f.at)
	f.state.day += 1
	ArmyMarch.march_day(f.repo, f.state)
	assert_eq(Units.at_m(f.repo, f.state, f.unit), f.at, "a complete packing day")
	f.state.day += 1
	ArmyMarch.march_day(f.repo, f.state)
	assert_ne(Units.at_m(f.repo, f.state, f.unit), f.at)
	_fight(f)
	assert_false(f.unit in f.battle.def, "real separation removes only this unit")
	assert_true(f.other in f.battle.def)

func test_cancel_and_replacement_do_not_reverse_physical_withdrawal_or_repeat_losses() -> void:
	var f := _fixture()
	# the second day is quiet too: the battle is kept so the withdrawal is read inside it
	f.repo.balance["battle_quiet_end_days"] = 99
	_issue(f, "withdraw")
	_receive(f, "withdraw")
	_fight(f)
	assert_true(bool(f.state.regiments[f.unit].get("battle_retreat", false)))
	var entry: Dictionary = f.state.regiments[f.unit]
	var food := int(entry.supplies)
	var morale := int(entry.morale)
	var destination := Vector2i(int(entry.dest_x_m), int(entry.dest_y_m))
	_issue(f, "cancel", "cancel")
	_receive(f, "cancel")
	assert_true(BattleTaskSystem.current(f.state, f.unit).is_empty())
	_issue(f, "attack", "advance")
	_receive(f, "attack")
	f.state.day += 1
	_fight(f)
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.unit).kind, "retreat")
	assert_eq(int(entry.supplies), food)
	assert_eq(int(entry.morale), morale)
	assert_eq(Vector2i(int(entry.dest_x_m), int(entry.dest_y_m)), destination)
	assert_eq((f.battle.get("withdrawal_costs", []) as Array).size(), 1)

func test_unreachable_retreat_stays_exposed_without_cost_and_retries_after_json() -> void:
	var f := _fixture()
	_issue(f, "withdraw")
	_receive(f, "withdraw")
	var towns: Dictionary = f.repo.burgs
	f.repo.burgs = {}
	var before: Dictionary = f.state.regiments[f.unit].duplicate(true)
	_fight(f)
	assert_false(bool(f.state.regiments[f.unit].get("battle_retreat", false)))
	assert_true(f.unit in f.battle.def)
	assert_eq(int(f.state.regiments[f.unit].supplies), int(before.supplies))
	assert_eq(int(f.state.regiments[f.unit].morale), int(before.morale))
	assert_string_contains(Words.text(f.repo, f.state, f.state.regiments[f.unit].get("withdrawal_reason", "")), "No reachable")
	var twin := Scenario.roundtrip(f.state)
	f.repo.burgs = towns
	f.state.day += 1
	twin.day += 1
	var events: Array = []
	_fight(f)
	BattleSystem.fight(f.repo, twin, twin.battles[0], events)
	assert_true(bool(f.state.regiments[f.unit].get("battle_retreat", false)))
	assert_eq(SaveLoad.state_hash(twin), SaveLoad.state_hash(f.state))

func test_protected_unit_withdrawal_does_not_protect_fighting_allies() -> void:
	var f := _fixture()
	_issue(f, "withdraw")
	_receive(f, "withdraw")
	f.battle.actions.att.kind = "attack"
	f.battle.parley = {"agreed": {"safe_withdrawal": {"policy": "protect"}}}
	for context: String in ["ranged", "shock"]:
		f.repo.balance["battle_context_" + context + "_permille"] = 1000
	var withdrawing := MilitaryRoster.fit(f.state, f.unit)
	var holding := MilitaryRoster.fit(f.state, f.other)
	_fight(f)
	assert_eq(MilitaryRoster.fit(f.state, f.unit), withdrawing, "agreement protects actual withdrawal")
	@warning_ignore("integer_division")
	var lost := holding * 100 / 1000
	assert_eq(MilitaryRoster.fit(f.state, f.other), holding - lost, "100 per mille applies only to the holding ally")

func test_failed_round_and_json_retry_preserve_single_withdrawal_cost() -> void:
	var f := _fixture()
	_issue(f, "withdraw")
	_receive(f, "withdraw")
	f.battle.actions.att.kind = "attack"
	var cohort := String(f.state.military_rosters[f.other].cohort_ids[0])
	var origin := String(f.state.military_cohorts[cohort].source_population_field)
	f.state.military_cohorts[cohort].source_population_field = "invalid"
	assert_true(_fight(f).has("error"))
	assert_true(bool(f.state.regiments[f.unit].get("battle_retreat", false)))
	var entry: Dictionary = f.state.regiments[f.unit].duplicate(true)
	var pending: Dictionary = f.battle.pending_round.duplicate(true)
	var rng: Dictionary = f.state.rng.to_dict()
	assert_true(_fight(f).has("error"))
	assert_eq(f.state.regiments[f.unit], entry)
	assert_eq(f.battle.pending_round, pending)
	assert_eq(f.state.rng.to_dict(), rng)
	var twin := Scenario.roundtrip(f.state)
	f.state.military_cohorts[cohort].source_population_field = origin
	twin.military_cohorts[cohort].source_population_field = origin
	var events: Array = []
	_fight(f)
	BattleSystem.fight(f.repo, twin, twin.battles[0], events)
	assert_eq(SaveLoad.state_hash(twin), SaveLoad.state_hash(f.state))
	assert_eq((f.battle.get("withdrawal_costs", []) as Array).size(), 1)
	var final_hash := SaveLoad.state_hash(f.state)
	_fight(f)
	assert_eq(SaveLoad.state_hash(f.state), final_hash)

func test_frozen_round_waits_to_start_newly_received_retreat() -> void:
	var f := _fixture()
	_issue(f, "withdraw")
	f.battle.pending_round = {"unit_actions": {f.unit: {"kind": "hold", "task_id": "", "reason": "Frozen hold"}}}
	_receive(f, "withdraw")
	BattleRetreat.exits(f.repo, f.state, f.battle, "none", 500)
	assert_false(bool(f.state.regiments[f.unit].get("battle_retreat", false)))
	f.battle.pending_round = {"roll": 17}
	BattleRetreat.exits(f.repo, f.state, f.battle, "none", 500)
	assert_false(bool(f.state.regiments[f.unit].get("battle_retreat", false)), "legacy rounds also keep their actions")
	f.battle.erase("pending_round")
	BattleRetreat.exits(f.repo, f.state, f.battle, "none", 500)
	assert_true(bool(f.state.regiments[f.unit].get("battle_retreat", false)))

func test_cancellation_before_execution_and_live_incapacity_prevent_start() -> void:
	var f := _fixture()
	_issue(f, "withdraw")
	_receive(f, "withdraw")
	_issue(f, "cancel", "cancel")
	_receive(f, "cancel")
	_fight(f)
	assert_false(bool(f.state.regiments[f.unit].get("battle_retreat", false)))
	f.state.day += 1
	_issue(f, "again")
	_receive(f, "again")
	f.state.regiments[f.unit].captured = true
	_fight(f)
	assert_false(bool(f.state.regiments[f.unit].get("battle_retreat", false)))
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.unit).kind, "hold")

func test_retreating_recipient_does_not_cancel_allied_attack_or_pay_attack_supplies() -> void:
	var f := _fixture()
	_issue(f, "withdraw")
	_receive(f, "withdraw")
	assert_eq(BattleTaskSystem.issue_task(f.repo, f.state, {"id": "ally", "unit": f.other,
		"battle_id": int(f.battle.id), "task": "advance"}).get("status"), "pending")
	_receive(f, "ally")
	_fight(f)
	assert_eq(BattleRounds.unit_action(f.repo, f.state, f.battle, f.other).kind, "attack")
	assert_eq(int(f.battle.rounds), 1)
	var costs: Array = f.state.military_events.values().filter(func(e: Dictionary) -> bool:
		return e.get("request", {}).get("kind") == "battle_round")
	assert_eq(costs.size(), 1, "one atomic round writer")
	@warning_ignore("integer_division")
	var abandoned := 10000 * int(f.repo.bal("battle_retreat_supply_loss_permille")) / 1000
	assert_eq(int(f.state.regiments[f.unit].supplies), 10000 - abandoned, "only existing withdrawal supply loss")

func test_live_withdrawal_moves_groups_but_preview_does_not() -> void:
	for variant: int in range(4):
		var saved_walk := variant % 2 == 1
		var f := _fixture()
		if variant >= 2:
			f.unit = String(f.battle.att[0])
			f.at = Units.at_m(f.repo, f.state, f.unit)
		SuiteData.flat_ground(f.repo)
		# it withdraws AWAY from the side it faces (a 3-4-5 step), never into its groups
		var foe := String(f.battle.def[0]) if variant >= 2 else String(f.battle.att[0])
		var off: Vector2i = f.at - Units.at_m(f.repo, f.state, foe)
		var sx := -1 if off.x < 0 else 1
		var sy := -1 if off.y < 0 else 1
		var dx := 30 * sx
		var dy := 40 * sy
		var entry := Units.record(f.state, f.unit)
		entry["battle_retreat"] = true
		entry["camp_state"] = {"phase": CampSystem.NONE}
		entry.erase("departure")
		entry["order"] = ArmySystem.ORDER_MARCH
		entry["dest_x_m"] = f.at.x + 10 * dx
		entry["dest_y_m"] = f.at.y + 10 * dy
		entry.erase("route_m")
		BattleGroups.refresh(f.repo, f.state, f.battle)
		var rows: Array = f.battle.groups[f.unit].duplicate(true)
		var snapshot: Array = f.battle.group_anchor_m[f.unit].duplicate()
		ArmyMarch.march_ahead(f.repo, f.state, f.unit, entry.duplicate(true),
			MarchClearance.clearance_blockers(f.repo, f.state))
		assert_eq(f.battle.groups[f.unit], rows, "preview cannot move rows")
		assert_eq(f.battle.group_anchor_m[f.unit], snapshot)
		f.battle.erase("group_anchor_m")   # legacy saved rows before their first live withdrawal
		if saved_walk:
			f.state.day_resolution = DayResolution.begin(f.state.day, false, f.state.absolute_day(), 1)
			f.state.day_resolution["march_entries"] = {f.unit: entry.duplicate(true)}
			var entries: Dictionary = f.state.day_resolution.march_entries
			ArmyMarch.march_day_saved(f.repo, f.state, 1, 0, entries, {f.unit: 50})
			var after: Array = f.battle.groups[f.unit].duplicate(true)
			var twin := Scenario.roundtrip(f.state)
			var replay: Dictionary = twin.day_resolution.march_entries
			ArmyMarch.march_day_saved(f.repo, twin, 1, 0, replay, {f.unit: 50})
			assert_eq(SaveLoad.state_hash(twin), SaveLoad.state_hash(f.state), "JSON retains the consumed substep")
			ArmyMarch.march_day_saved(f.repo, f.state, 1, 0, entries, {f.unit: 50})
			assert_eq(f.battle.groups[f.unit], after, "completed saved step cannot apply a second delta")
		else:
			ArmyMarch.march_day(f.repo, f.state, 1, 0, true, [f.unit], {f.unit: 50})
		assert_eq(Units.at_m(f.repo, f.state, f.unit), f.at + Vector2i(dx, dy))
		for i: int in rows.size():
			assert_eq(int(f.battle.groups[f.unit][i].x_m), int(rows[i].x_m) + dx)
			assert_eq(int(f.battle.groups[f.unit][i].y_m), int(rows[i].y_m) + dy)
		BattleGroups.refresh(f.repo, f.state, f.battle)
		assert_eq(f.battle.group_anchor_m[f.unit], [f.at.x + dx, f.at.y + dy])


## BattleRetreat.fall_back's choice in its plain form: EVERY town the kingdom holds beyond the
## battle's reach tested for a way through, the nearest of those kept (ties: the town code).
func _fall_back_reference(repo: DataRepository, state: GameState, code: String, place: Vector2i) -> Variant:
	var kingdom := String(Units.row(repo, code, state).get("kingdom_code", ""))
	var reach := int(round(repo.bal("battle_contact_km") * 1000.0))
	var here := Units.at_m(repo, state, code)
	var grid := MarchPath.of_pack(repo)
	var best := ""
	var best_d := -1
	var best_m: Variant = null
	for town: String in repo.burgs:
		var bu: Dictionary = repo.burgs[town]
		if MapOwnership.owner_of(repo, state, String(bu.get("province_code", ""))) != kingdom:
			continue
		var m := ArmyRoute.pack_to_metres(repo, Vector2(float(bu["x"]), float(bu["y"])))
		if Units.within(place, m, reach):
			continue
		if grid != null and not grid.clear(here, m, [grid.cell_of(here), grid.cell_of(m)]):
			var start := grid.nearest_open(grid.cell_of(here))
			var goal := grid.nearest_open(grid.cell_of(m))
			if start.x < 0 or goal.x < 0 or grid._cells(start, goal).is_empty():
				continue
		var d := (m.x - here.x) * (m.x - here.x) + (m.y - here.y) * (m.y - here.y)
		if best_d < 0 or d < best_d or (d == best_d and town < best):
			best = town
			best_d = d
			best_m = m
	return best_m


## A column falling back takes the nearest town of its own it can reach: found by trying the
## towns nearest first, never by searching a way to every town of the kingdom. Counted by the
## ways the grid has had to find (MarchPath keeps each in `_found`), not by the clock.
func test_fall_back_takes_the_nearest_reachable_town_without_searching_them_all() -> void:
	var repo := SuiteData.repo()   # the pack's own ground: straight lines are often closed
	var state := SuiteData.campaign(repo, 1)
	var grid := MarchPath.of_pack(repo)
	var units: Array = Play.land_regiments(repo, 0).slice(0, 6)
	var foes: Array = state.foes.keys()
	foes.sort()
	units.append_array(foes.slice(0, 6))
	var searched := 0   # ways found for the fall-backs themselves
	var every := 0      # and the further ones a search of every town needs
	var chosen := 0
	for code: String in units:
		var here := Units.at_m(repo, state, code)
		var place := here + Vector2i(500, 0)
		var probe := GameState.from_dict(state.to_dict())
		var before := grid._found.size()
		var went := BattleRetreat.fall_back(repo, probe, code, {"place_x_m": place.x, "place_y_m": place.y})
		searched += grid._found.size() - before
		before = grid._found.size()
		var want: Variant = _fall_back_reference(repo, state, code, place)
		every += grid._found.size() - before
		assert_eq(went, want != null, "%s: a destination found or not" % code)
		if want != null:
			chosen += 1
			var entry := Units.record(probe, code)
			assert_eq(Vector2i(int(entry.dest_x_m), int(entry.dest_y_m)), want, "%s falls back on the same town" % code)
	assert_gt(chosen, 6, "the fixture's units have towns to fall back on")
	assert_gt(every, 40, "the fixture's straight lines are closed often enough to price the search")
	assert_lt(searched * 4, searched + every, "ways searched: %d for 12 fall-backs, %d more to search every town" % [searched, every])
