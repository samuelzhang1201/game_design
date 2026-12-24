extends GutTest
## A unit ordered out of a battle: it starts for home from where it stands, stays exposed until it is
## apart from the foe, pays the rear guard's price once, and is then let go for some days.
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
const Drawn := preload("res://tests/fixtures/battle_drawn_up.gd")

const MEN := 600


## Two foot units of the crown's, `unit` in the middle file and `other` beside it, face to face with
## two of the foe's. Both sides hold; a fight costs both blocks 100 per mille.
func _fixture() -> Dictionary:
	var repo := SuiteData.no_clearance(SuiteData.repo())
	Drawn.fixed_losses(repo, 100)
	var f := Drawn.draw_up(Drawn.field(repo, 9445, ["infantry", "infantry"], ["infantry", "infantry"], MEN))
	f.battle.actions = {"att": {"kind": "hold"}, "def": {"kind": "hold"}}
	for code: String in f.att + f.def:
		Regiment.edit_of(f.state, code).supplies = 10000
	f["unit"] = f.att[0]
	f["other"] = f.att[1]
	f["at"] = Units.at_m(repo, f.state, f.unit)
	return f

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
	f.repo.balance["battle_quiet_end_days"] = 99   # the quiet battle is kept for the day the unit is apart
	var entry: Regiment = f.state.regiments[f.unit]
	entry.camp_state = _camp({"phase": CampSystem.CAMPED, "site": {"x_m": f.at.x, "y_m": f.at.y}})
	_issue(f, "withdraw")
	_fight(f)
	entry = f.state.regiments[f.unit]
	assert_false(bool(entry.tie_read().battle_retreat), "pending is inert")
	f.state.day += 1
	_receive(f, "withdraw")
	_fight(f)
	entry = f.state.regiments[f.unit]
	assert_true(bool(entry.tie_read().battle_retreat))
	assert_eq(String(entry.order), ArmySystem.ORDER_MARCH)
	assert_false(bool(f.state.regiments[f.other].tie_read().battle_retreat))
	assert_eq(BattleOrders.kind(f.battle, "att"), "hold")
	assert_true(f.unit in f.battle.att, "receipt cannot remove physical contact")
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
	assert_false(f.unit in f.battle.att, "real separation removes only this unit")
	assert_true(f.other in f.battle.att)

func test_cancel_and_replacement_do_not_reverse_physical_withdrawal_or_repeat_losses() -> void:
	var f := _fixture()
	# the second day is quiet too: the battle is kept so the withdrawal is read inside it
	f.repo.balance["battle_quiet_end_days"] = 99
	_issue(f, "withdraw")
	_receive(f, "withdraw")
	_fight(f)
	assert_true(bool(f.state.regiments[f.unit].tie_read().battle_retreat))
	var entry: Regiment = f.state.regiments[f.unit]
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
	entry = f.state.regiments[f.unit]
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
	var before: Regiment = f.state.regiments[f.unit].clone()
	_fight(f)
	assert_false(bool(f.state.regiments[f.unit].tie_read().battle_retreat))
	assert_true(f.unit in f.battle.att)
	assert_eq(int(f.state.regiments[f.unit].supplies), int(before.supplies))
	assert_eq(int(f.state.regiments[f.unit].morale), int(before.morale))
	assert_string_contains(Words.text(f.repo, f.state, f.state.regiments[f.unit].tie_read().withdrawal_reason), "Nowhere safe")
	var twin := Drawn.roundtrip(f.state)
	f.repo.burgs = towns
	f.state.day += 1
	twin.day += 1
	var events: Array = []
	_fight(f)
	BattleSystem.fight(f.repo, twin, twin.battles[0], events)
	assert_true(bool(f.state.regiments[f.unit].tie_read().battle_retreat))
	assert_eq(SaveLoad.state_hash(twin), SaveLoad.state_hash(f.state))

func test_protected_unit_withdrawal_does_not_protect_fighting_allies() -> void:
	var f := _fixture()
	_issue(f, "withdraw")
	_receive(f, "withdraw")
	f.battle.actions.def.kind = "attack"
	f.battle.parley = {"agreed": {"safe_withdrawal": {"policy": "protect"}}}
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
	f.battle.actions.def.kind = "attack"
	var spoilt := Drawn.spoil(f.state, f.other)
	assert_true(_fight(f).has("error"))
	assert_true(bool(f.state.regiments[f.unit].tie_read().battle_retreat))
	var entry: Regiment = f.state.regiments[f.unit].clone()
	var pending: Dictionary = f.battle.pending_round.duplicate(true)
	var rng: Dictionary = f.state.rng.to_dict()
	assert_true(_fight(f).has("error"))
	assert_eq(f.state.regiments[f.unit].to_dict(), entry.to_dict())
	assert_eq(f.battle.pending_round, pending)
	assert_eq(f.state.rng.to_dict(), rng)
	var twin := Drawn.roundtrip(f.state)
	Drawn.mend(f.state, spoilt)
	Drawn.mend(twin, spoilt)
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
	BattleRetreat.exits(f.repo, f.state, f.battle)
	assert_false(bool(f.state.regiments[f.unit].tie_read().battle_retreat))
	f.battle.pending_round = {"roll": 17}
	BattleRetreat.exits(f.repo, f.state, f.battle)
	assert_false(bool(f.state.regiments[f.unit].tie_read().battle_retreat), "legacy rounds also keep their actions")
	f.battle.erase("pending_round")
	BattleRetreat.exits(f.repo, f.state, f.battle)
	assert_true(bool(f.state.regiments[f.unit].tie_read().battle_retreat))

func test_cancellation_before_execution_and_live_incapacity_prevent_start() -> void:
	var f := _fixture()
	_issue(f, "withdraw")
	_receive(f, "withdraw")
	_issue(f, "cancel", "cancel")
	_receive(f, "cancel")
	_fight(f)
	assert_false(bool(f.state.regiments[f.unit].tie_read().battle_retreat))
	f.state.day += 1
	_issue(f, "again")
	_receive(f, "again")
	Regiment.edit_of(f.state, f.unit).tie_part().captured = true
	_fight(f)
	assert_false(bool(f.state.regiments[f.unit].tie_read().battle_retreat))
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

func test_a_withdrawing_unit_walks_from_its_cell_once_a_substep() -> void:
	for variant: int in range(4):
		var saved_walk := variant % 2 == 1
		var f := _fixture()
		var code: String = f.def[0] if variant >= 2 else f.unit
		var at := Units.at_m(f.repo, f.state, code)
		SuiteData.flat_ground(f.repo)
		var step := Vector2i(-30 if variant >= 2 else 30, 40)   # 50 m, away from the foe
		var entry := Regiment.edit_of(f.state, code)
		entry.tie_part().battle_retreat = true
		entry.camp_state = _camp({"phase": CampSystem.NONE})
		entry.order = ArmySystem.ORDER_MARCH
		entry.dest_x_m = at.x + 10 * step.x
		entry.dest_y_m = at.y + 10 * step.y
		entry.march_part().unset("departure")
		entry.march_part().unset("route_m")
		ArmyMarch.march_ahead(f.repo, f.state, code, entry.clone(),
			MarchGround.of(f.repo, f.state))
		assert_eq(Units.at_m(f.repo, f.state, code), at, "a preview moves nobody")
		if saved_walk:
			f.state.day_resolution = DayResolution.begin(f.state.day, false, f.state.absolute_day(), 1)
			f.state.day_resolution["march_entries"] = {code: entry.to_dict()}
			var entries: Dictionary = f.state.day_resolution.march_entries
			ArmyMarch.march_day_saved(f.repo, f.state, 1, 0, entries, {code: 50})
			var twin := Drawn.roundtrip(f.state)
			var replay: Dictionary = twin.day_resolution.march_entries
			ArmyMarch.march_day_saved(f.repo, twin, 1, 0, replay, {code: 50})
			assert_eq(SaveLoad.state_hash(twin), SaveLoad.state_hash(f.state), "JSON retains the consumed substep")
			ArmyMarch.march_day_saved(f.repo, f.state, 1, 0, entries, {code: 50})
		else:
			ArmyMarch.march_day(f.repo, f.state, 1, 0, true, [code], {code: 50})
		assert_eq(Units.at_m(f.repo, f.state, code), at + step, "a completed substep is not walked twice")
		BattleDeployment.deploy_day(f.repo, f.state, f.battle)
		assert_eq(Units.at_m(f.repo, f.state, code), at + step, "nor does the line call it back")


## Six blocks a side, 3100 m apart: a unit of the front whose way home lies through its own second
## line walks through it, where any other column would stand before the blocks on its road.
func test_a_withdrawing_unit_is_not_held_by_its_own_battle() -> void:
	var repo := SuiteData.flat_ground(SuiteData.repo())
	repo.balance["army_clearance_on"] = 1
	Drawn.fixed_losses(repo, 0)
	var arms: Array = ["infantry", "infantry", "infantry", "infantry", "infantry", "infantry"]
	var f := Drawn.draw_up(Drawn.field(repo, 9446, arms, arms, MEN))
	f.battle.actions = {"att": {"kind": "hold"}, "def": {"kind": "attack"}}
	var state: GameState = f.state
	for side: String in BattleSystem.SIDES:
		var code: String = f[side][0]
		var entry := Regiment.edit_of(state, code)
		var here := Units.at_m(repo, state, code)
		var out := here + Vector2i(20000 if side == "att" else -20000, 0)
		entry.order = ArmySystem.ORDER_MARCH
		entry.dest_x_m = out.x
		entry.dest_y_m = out.y
		var verdict := func() -> MarchClearance.Verdict.Kind:
			return MarchClearance.clearance(repo, state, code, entry, here, [out], 20000.0,
				MarchGround.of(repo, state)).kind
		assert_ne(verdict.call(), MarchClearance.Verdict.Kind.FREE, "%s: the second line stands on its road" % side)
		entry.tie_part().battle_retreat = true
		assert_eq(verdict.call(), MarchClearance.Verdict.Kind.FREE, "%s: nobody of its own battle holds it" % side)
		ArmyMarch.march_day(repo, state, 1, 0, true, [code], {code: 8000})
		var went := Units.at_m(repo, state, code) - here
		assert_eq(Vector2i(absi(went.x), went.y), Vector2i(8000, 0), "%s: straight through, the whole day's march" % side)
		assert_true(BattleRetreat.separated(repo, state, code, f["def" if side == "att" else "att"]))


func test_a_unit_is_apart_from_its_foes_beyond_5000_m() -> void:
	var f := _fixture()
	var here := Units.at_m(f.repo, f.state, f.unit)
	Drawn.stand(f.state, f.def[1], here + Vector2i(-20000, 0))
	for off: Vector2i in [Vector2i(-5000, 0), Vector2i(3000, 4000)]:
		Drawn.stand(f.state, f.def[0], here + off)
		assert_false(BattleRetreat.separated(f.repo, f.state, f.unit, f.def), "5000 m from centre to centre is contact")
		Drawn.stand(f.state, f.def[0], here + off + Vector2i(signi(off.x), 0))
		assert_true(BattleRetreat.separated(f.repo, f.state, f.unit, f.def))
	assert_false(BattleRetreat.separated(f.repo, f.state, f.unit, [f.def[1], f.other]), "the nearest of them decides")


## A unit that fled its battle meets nobody for battle_disengage_days: no fresh contact, and no
## friend's battle beside it takes it in.
func test_a_fled_unit_enters_no_battle_until_its_day() -> void:
	var f := _fixture()
	var state: GameState = f.state
	Regiment.edit_of(state, f.unit).morale = 0
	assert_eq(BattleBreak.settle(f.repo, state, f.battle), [f.unit] as Array[String])
	Drawn.stand(state, f.unit, f.at + Vector2i(0, 30000))
	var left := BattleRetreat.exits(f.repo, state, f.battle)
	assert_eq(left, [{"code": f.unit, "side": "att", "why": "rout", "broke": true}])
	var fled: int = state.absolute_day()
	var until := int(state.regiments[f.unit].tie_read().let_go_until)
	assert_eq(until, fled + 2)
	Regiment.edit_of(state, f.unit).morale = 100
	var stranger := ""
	for code: String in state.foes:
		if not code in f.def and Units.can_fight(f.repo, state, code) and not ArmyRoute.is_naval(f.repo, state, code):
			stranger = code
			break
	assert_ne(stranger, "")
	var quiet := 0
	for i: int in 4:
		if i == 2:
			state.battles.clear()   # the battle it fled, which never takes it back, is over
		# The foe stands by it again each morning, as does its friends' battle on the second day.
		Drawn.stand(state, f.unit, f.at + Vector2i(1000, 0) if i == 1 else f.at + Vector2i(0, 30000))
		Drawn.stand(state, stranger, Units.at_m(f.repo, state, f.unit) + Vector2i(1000, 0))
		BattleContacts.detect_contacts(f.repo, state)
		BattleContacts.prepare_day(f.repo, state)
		if state.absolute_day() <= until:
			assert_true(BattleSystem.battle_of(state, f.unit).is_empty(), "day %d after it fled" % i)
			quiet += 1
		else:
			break
		state.day += 1
	assert_eq(quiet, 3)
	assert_eq(state.absolute_day(), until + 1)
	assert_false(BattleSystem.battle_of(state, f.unit).is_empty(), "then it is fair game again")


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


## A camp as a save holds it.
func _camp(row: Dictionary) -> Regiment.Camp:
	var camp := Regiment.Camp.new()
	camp.read(row)
	return camp
