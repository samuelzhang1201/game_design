extends GutTest
## An agreement binds and protects only its own parties, wherever they later
## fight. Battle 1 (f1 attacks p1) agreed a ceasefire; battle 2 (p2 attacks f2) none.
const SuiteData := preload("res://tests/suite_data.gd")
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")

func _fixture(merge := true) -> Dictionary:
	var repo := SuiteData.open_country(SuiteData.repo())
	var state := SuiteData.campaign(repo, 9447)
	state.town_seat.clear()
	var mine := state.regiments.keys()
	mine.sort()
	var foes := state.foes.keys()
	foes.sort()
	var p1 := String(mine[0])
	var p2 := String(mine[1])
	var p3 := String(mine[2])
	var f1 := String(foes[0])
	var f2 := String(foes[1])
	var at := {p1: Vector2i(0, 0), f1: Vector2i(80, 0), p2: Vector2i(0, 80), f2: Vector2i(80, 80), p3: Vector2i(40000, 40000)}
	for code: String in at:
		var e := Regiment.edit_of(state, code)
		e.x_m = at[code].x
		e.y_m = at[code].y
		# Isolate agreement/power-share arithmetic from ranged fire.
		for arm: String in repo.arms:
			Unit.edit_of(state, code).set_men(arm, 0)
		Unit.edit_of(state, code).infantry = 40
		Personnel.replace(repo, state, code, 40)
	var term := {"policy": "protect", "scope": "battle", "until_day": 0, "end_condition": "battle_end", "conditions": {}}
	var b1 := Battle.from_dict({"id": 1, "att": [f1], "def": [p1], "rounds": 1, "start_day": 5, "town": "",
		"place_x_m": 0, "place_y_m": 0, "actions": {},
		"parley": {"battle_id": 1, "agreed": {"ceasefire": term}, "parties": {"att": [f1], "def": [p1]}}})
	var b2 := Battle.from_dict({"id": 2, "att": [p2], "def": [f2], "rounds": 3, "start_day": 3, "town": "",
		"place_x_m": 80, "place_y_m": 0, "actions": {}, "parley": {"battle_id": 2, "agreed": {}, "parties": {"att": [p2], "def": [f2]}}})
	state.battles.assign([b1, b2])
	state.tick = 1
	state.day = 7
	for b: Battle in state.battles:
		BattleFormation.ensure(b)
		BattleReport.enroll(state, b, String(b.att.units[0]), "att")
		BattleReport.enroll(state, b, String(b.def.units[0]), "def")
		BattleDeployment.lay_out(repo, state, b)
	if merge:
		BattleMerge.day(repo, state)
	return {"repo": repo, "state": state, "p1": p1, "p2": p2, "p3": p3, "f1": f1, "f2": f2}

func _legal(f: Dictionary, unit: String, target := "") -> Array[String]:
	var b := BattleSystem.battle_of(f.state, unit)
	return BattleRules.legal_actions(f.repo, f.state, b.id, BattleRules.side_of(b, unit), unit, target)

func test_ceasefire_binds_only_its_parties_after_the_merge() -> void:
	var f := _fixture()
	assert_eq(f.state.battles.size(), 1)
	assert_false("attack" in _legal(f, f.p1, f.f1), "p1 toward f1 is protected")
	assert_true("attack" in _legal(f, f.p1, f.f2), "f2 never agreed with p1")
	assert_true("attack" in _legal(f, f.p2, f.f2), "battle 2 agreed nothing")
	assert_true("attack" in _legal(f, f.p2, f.f1), "p2 was never a party of the ceasefire")
	assert_false("attack" in _legal(f, f.f1, f.p1), "the other party is bound too")

func test_no_target_cannot_confirm_the_object_so_the_agreement_applies() -> void:
	var f := _fixture()
	assert_false("attack" in _legal(f, f.p1), "possibly breaching action held")
	assert_true("attack" in _legal(f, f.p2), "p2 is no party of any agreement")

func test_protection_survives_the_other_battle_being_the_survivor() -> void:
	var f := _fixture(false)
	f.state.battles[1].town = "T"   # survivor = 2, battle 1 is absorbed
	BattleMerge.day(f.repo, f.state)
	assert_eq(f.state.battles.size(), 1)
	assert_eq(f.state.battles[0].id, 2)
	assert_false("attack" in _legal(f, f.p1, f.f1), "still binds p1 toward f1 under the new record")
	assert_true("attack" in _legal(f, f.p2, f.f1))

func test_freeze_records_parties_and_join_appends() -> void:
	var f := _fixture(false)
	var b := Battle.from_dict({"id": 3, "att": [f.f1], "def": [f.p1], "place_x_m": 0, "place_y_m": 0, "town": ""})
	f.state.battles.assign([b])
	BattleRules.freeze(f.repo, f.state, b)
	assert_eq(b.talk.parley.parties.to_dict(), {"att": [f.f1], "def": [f.p1]})
	var e := Regiment.edit_of(f.state, f.p3)
	e.x_m = 0
	e.y_m = 100
	assert_true(BattleContacts.join(f.repo, f.state, 3, f.p3, "def"))
	assert_eq(b.talk.parley.parties.def, [f.p1, f.p3])

func test_old_parley_without_parties_defaults_to_current_members_and_roundtrips() -> void:
	var f := _fixture(false)
	f.state.battles[0].talk.parley.parties = null
	assert_false("attack" in _legal(f, f.p1, f.f1), "old save: members default to parties")
	var copy: Dictionary = JSON.parse_string(JSON.stringify(f.state.battles[1].talk.parley.to_dict()))
	assert_eq(copy.parties.att, [f.p2])


func _withdrawal_fixture(survivor: int) -> Dictionary:
	var f := _fixture(false)
	var b: Battle = f.state.battles[0]
	b.talk.parley.agreed.clear()
	b.talk.parley.agreed["safe_withdrawal"] = ParleyTerms.Term.from_dict({"policy": "protect", "until_day": f.state.absolute_day()})
	if survivor == 2:
		f.state.battles[1].town = "T"
	BattleMerge.day(f.repo, f.state)
	b = f.state.battles[0]
	b.town = ""
	b.att.order = Battle.Order.new("hold")
	b.def.order = Battle.Order.new("hold")
	f.repo.balance["battle_strength_factor_min_permille"] = 1000
	f.repo.balance["battle_strength_factor_max_permille"] = 1000
	f.repo.army_matchups.clear()
	for code: String in b.att.units + b.def.units:
		Regiment.edit_of(f.state, code).tie.battle_retreat = true
	return f

## `side_unit`'s side runs and the other gives chase, free to by law.
func _chased(f: Dictionary, side_unit: String) -> void:
	var b: Battle = f.state.battles[0]
	var runs := BattleRules.side_of(b, side_unit)
	var chases := "def" if runs == "att" else "att"
	b.side(chases).order = Battle.Order.new("attack")
	for code: String in b.side(chases).units:
		Regiment.edit_of(f.state, code).tie.unset("battle_retreat")
		f.state.law_in_force["unit:" + code] = LawsHeld.new({"battle_tactics": LawVersion.new("unrestricted", 100)})
	for code: String in b.side(runs).units:
		Regiment.edit_of(f.state, code).tie.battle_retreat = true


## Those who strike `unit` as it leaves, sorted.
func _strikers(f: Dictionary, unit: String) -> Array:
	var out: Array = []
	for pair: LinePair in BattleEngagement.pairs(f.repo, f.state, f.state.battles[0]):
		assert_eq(pair.kind, "pursuit")
		for side: String in BattleSystem.SIDES:
			if pair.main(side) == unit:
				out.append_array(pair.fighters("def" if side == "att" else "att"))
	out.sort()
	return out


func test_merged_withdrawal_bars_only_the_bound_pursuer() -> void:
	for survivor: int in [1, 2]:
		var f := _withdrawal_fixture(survivor)
		_chased(f, f.p1)
		assert_eq(_strikers(f, f.p1), [], "f2 has a nearer foe")
		assert_eq(_strikers(f, f.p2), [f.f1, f.f2], "p2 never signed")
		Regiment.edit_of(f.state, f.p2).x_m = 40000
		assert_eq(_strikers(f, f.p1), [f.f2], "the original agreement bars only f1")
		var twin := f.duplicate()
		twin.state = preload("res://tests/fixtures/battle_scenario.gd").roundtrip(f.state)
		assert_eq(_strikers(twin, f.p1), [f.f2], "source parties survive JSON")
		f.state.day += 1
		assert_eq(_strikers(f, f.p1), [f.f1, f.f2], "expiry lets both follow")

func test_absorbed_withdrawal_protects_both_original_parties_without_spreading() -> void:
	for survivor: int in [1, 2]:
		var f := _withdrawal_fixture(survivor)
		var b: Battle = f.state.battles[0]
		# Without the unrelated opponent, the unrelated ally still withdraws beside p1.
		b.side(BattleRules.side_of(b, f.f2)).units.erase(f.f2)
		_chased(f, f.p1)
		assert_eq(_strikers(f, f.p1), [], "only the original bound opponent remains")
		assert_eq(_strikers(f, f.p2), [f.f1], "same-side ally cannot inherit protection")
		b.side(BattleRules.side_of(b, f.p2)).units.erase(f.p2)
		_chased(f, f.f1)
		assert_eq(_strikers(f, f.f1), [], "the agreement protects its other original party too")

func test_scoped_withdrawal_losses_freeze_and_replay_without_another_rng_draw() -> void:
	var f := _withdrawal_fixture(2)
	var b: Battle = f.state.battles[0]
	for code: String in b.att.units + b.def.units:
		var e := Regiment.edit_of(f.state, code)
		e.morale = 100
		e.supplies = 100000
	_chased(f, f.p1)
	f.repo.battle_outcomes.clear()
	f.repo.battle_outcomes.append(SuiteData.filled(RoundTier.new(), {"tier": "fixture", "eff_min": 0, "eff_max": 1000,
		"attacker_loss_permille": 100, "defender_loss_permille": 100,
		"wounded_share_permille": 500, "attacker_morale": 0, "defender_morale": 0, "rout": "none"}))
	var cohort := String(f.state.military_rosters[f.p2].cohort_ids.back())
	var origin := String(f.state.military_cohorts[cohort].source_population_field)
	f.state.military_cohorts[cohort].source_population_field = "invalid"
	var events: Array = []
	assert_true(BattleSystem.fight(f.repo, f.state, b, events).has("error"))
	assert_false(b.pending_round.tier.unit_loss_permille.has(f.p1), "nobody may follow p1 but f2, who has a nearer foe")
	assert_eq(int(b.pending_round.tier.unit_loss_permille[f.p2]), 150, "base 100 * pursuit 1500 / 1000")
	var pending: Dictionary = b.pending_round.to_dict()
	var rng: Dictionary = f.state.rng.to_dict()
	assert_true(BattleSystem.fight(f.repo, f.state, b, events).has("error"))
	assert_eq(b.pending_round.to_dict(), pending)
	assert_eq(f.state.rng.to_dict(), rng)
	var twin := preload("res://tests/fixtures/battle_scenario.gd").roundtrip(f.state)
	f.state.military_cohorts[cohort].source_population_field = origin
	twin.military_cohorts[cohort].source_population_field = origin
	assert_false(BattleSystem.fight(f.repo, f.state, b, events).has("error"))
	assert_false(BattleSystem.fight(f.repo, twin, twin.battles[0], events).has("error"))
	assert_eq(MilitaryRoster.fit(f.state, f.p1), 40)
	assert_eq(MilitaryRoster.fit(f.state, f.p2), 34, "40 - floor(40 *150/1000)")
	assert_eq(SaveLoad.state_hash(twin), SaveLoad.state_hash(f.state))
	var after := SaveLoad.state_hash(f.state)
	BattleSystem.fight(f.repo, f.state, b, events)
	assert_eq(SaveLoad.state_hash(f.state), after, "same-day replay is inert")

func _surrender_fixture(survivor: int) -> Dictionary:
	var f := _fixture(false)
	f.state.battles[0].talk.parley.agreed.clear()
	f.state.battles[0].talk.parley.agreed["surrender"] = ParleyTerms.Term.from_dict({"policy": "accept", "until_day": f.state.absolute_day()})
	if survivor == 2:
		f.state.battles[1].town = "T"
	BattleMerge.day(f.repo, f.state)
	var b: Battle = f.state.battles[0]
	b.town = ""
	f.state.king_state.x_m = 100000000
	f.state.king_state.y_m = 100000000
	for code: String in b.att.units + b.def.units:
		_quarter(f, code, "give")
	return f

func _quarter(f: Dictionary, unit: String, value: String) -> void:
	var law := LawVersion.new(value, 100)
	if f.state.foes.has(unit):
		Regiment.edit_of(f.state, unit).received_laws = {"quarter": law}
	else:
		f.state.law_in_force["unit:" + unit] = LawsHeld.new({"quarter": law})

func _offer(f: Dictionary, unit: String, id: String) -> BattleOrders.Issued:
	var b := BattleSystem.battle_of(f.state, unit)
	return BattleOrders.issue(f.repo, f.state, BattleOrder.Request.new(id, b.id, BattleRules.side_of(b, unit), "surrender",
		f.state.absolute_day(), {"regiment": unit}))

func test_surrender_obligation_survives_either_survivor_and_both_directions() -> void:
	for survivor: int in [1, 2]:
		for reverse: bool in [false, true]:
			var f := _surrender_fixture(survivor)
			var b: Battle = f.state.battles[0]
			var unit := String(f.f1 if reverse else f.p1)
			var receiver := String(f.p1 if reverse else f.f1)
			b.side(BattleRules.side_of(b, f.p2)).units.erase(f.p2)
			b.side(BattleRules.side_of(b, f.f2)).units.erase(f.f2)
			_quarter(f, receiver, "refuse")
			assert_true(_offer(f, unit, "bound").is_ok())
			var result := BattleOrders.deliver(f.repo, f.state, "bound")
			assert_eq(result.status, "delivered", "original parties remain bound in either survivor orientation")
			assert_eq(MilitaryRoster.living(f.state, unit), 0)

func test_surrender_obligation_does_not_spread_to_allies_or_new_opponents() -> void:
	for survivor: int in [1, 2]:
		for unrelated_receiver: bool in [false, true]:
			var f := _surrender_fixture(survivor)
			var b: Battle = f.state.battles[0]
			if unrelated_receiver:
				b.side(BattleRules.side_of(b, f.p2)).units.erase(f.p2)
				_quarter(f, f.f2, "refuse")
			else:
				_quarter(f, f.f1, "refuse")
			assert_true(_offer(f, f.p1, "unbound").is_ok())
			var before := SaveLoad.state_hash(f.state)
			assert_eq(BattleOrders.deliver(f.repo, f.state, "unbound").status, "refused")
			assert_eq(MilitaryRoster.living(f.state, f.p1), 40, "whole-side surrender cannot partially capture")
			assert_eq(f.state.prisoner_batches.size(), 0)
			assert_eq(BattleOrders.kind(b, BattleRules.side_of(b, f.p1)), "hold")
			assert_ne(SaveLoad.state_hash(f.state), before, "only the refusal receipt is recorded")

func test_surrender_expiry_and_live_quarter_are_checked_on_delivery() -> void:
	for survivor: int in [1, 2]:
		var f := _surrender_fixture(survivor)
		var b: Battle = f.state.battles[0]
		b.side(BattleRules.side_of(b, f.p2)).units.erase(f.p2)
		b.side(BattleRules.side_of(b, f.f2)).units.erase(f.f2)
		assert_true(_offer(f, f.p1, "expires").is_ok())
		f.state.day += 1
		_quarter(f, f.f1, "refuse")
		assert_eq(BattleOrders.deliver(f.repo, f.state, "expires").status, "refused")
		assert_true(_offer(f, f.p1, "law-gives").is_ok())
		_quarter(f, f.f1, "give")
		assert_eq(BattleOrders.deliver(f.repo, f.state, "law-gives").status, "delivered")

func test_absorbed_surrender_saves_atomic_failure_and_replays_once() -> void:
	var f := _surrender_fixture(2)
	var b: Battle = f.state.battles[0]
	b.side(BattleRules.side_of(b, f.p2)).units.erase(f.p2)
	_quarter(f, f.f1, "refuse")
	var cohort := String(f.state.military_rosters[f.p1].cohort_ids.back())
	assert_true(MilitaryRoster.transition(f.repo, f.state, "wound", [
		MenMove.OfCohort.new(cohort, "fit", "wounded", 7)], "Wounded before surrender.").is_ok())
	assert_true(_offer(f, f.p1, "saved").is_ok())
	var twin := preload("res://tests/fixtures/battle_scenario.gd").roundtrip(f.state)
	var original := String(f.state.military_cohorts[cohort].source_population_field)
	f.state.military_cohorts[cohort].source_population_field = "invalid"
	var rosters: Dictionary = StateRecord.save_table(f.state.military_rosters)
	var cohorts: Dictionary = StateRecord.save_table(f.state.military_cohorts)
	assert_eq(BattleOrders.deliver(f.repo, f.state, "saved").status, "invalid")
	assert_eq(StateRecord.save_table(f.state.military_rosters), rosters)
	assert_eq(StateRecord.save_table(f.state.military_cohorts), cohorts)
	assert_eq(f.state.prisoner_batches.size(), 0)
	assert_true(f.p1 in b.side(BattleRules.side_of(b, f.p1)).units)
	f.state.military_cohorts[cohort].source_population_field = original
	assert_true(_offer(f, f.p1, "retry").is_ok())
	var result := BattleOrders.deliver(f.repo, f.state, "retry")
	assert_eq(result.status, "delivered")
	assert_eq(MilitaryRoster.living(f.state, f.p1), 0)
	assert_eq(int(f.state.military_cohorts[cohort].captured_current), 40)
	assert_eq(BattleOrders.deliver(f.repo, twin, "saved").status, "delivered", "saved source agreement still accepts")
	var saved := preload("res://tests/fixtures/battle_scenario.gd").roundtrip(f.state)
	var after := SaveLoad.state_hash(saved)
	assert_eq(BattleOrders.deliver(f.repo, saved, "retry").to_dict(), result.to_dict())
	assert_eq(SaveLoad.state_hash(saved), after, "terminal receipt replays without capturing twice")
