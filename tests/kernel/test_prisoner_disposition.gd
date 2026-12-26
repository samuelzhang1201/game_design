extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
var repo: DataRepository
var state: GameState
var province: String
var buyer: String
var seller: String
var batch_id: String

func before_each() -> void:
	repo = SuiteData.repo()
	state = GameState.new()
	state.rng = Rng.new(52)
	buyer = repo.resolve_realm("raider_realm")
	seller = repo.resolve_realm("player_realm")
	province = String(repo.provinces.keys()[0])
	repo.balance.recruitment_eligible_permille = 1000
	state.world[WorldField.people_path(province, "rural_population")] = 1000
	state.world[_treasury(buyer)] = 500
	state.metrics.treasury = 0
	_add_unit("source", buyer, 60, "noble")
	_add_unit("holder", seller, 20, "commoner")
	state.battles.assign([Battle.from_dict({"id": 52, "att": ["source"], "def": ["holder"]})])
	BattleReport.enroll(state, state.battles[0], "source", "att")
	var result := PrisonerSystem.capture(repo, state, PrisonerSystem.Capture.new("capture52", 52, {"holder": 1},
		[MenMove.OfCohort.new("source", "fit", "captured_current", 60)], "Surrender accepted"))
	assert_true(result.is_ok(), str(result.error))
	batch_id = String(result.batch_ids[0])
	BattleReport.snapshot(repo, state, 52)

func _treasury(realm: String) -> String:
	return "metrics.treasury" if realm == seller else "economy.kingdoms.%s.treasury" % realm

func _add_unit(code: String, realm: String, count: int, identity: String) -> void:
	state.army_roster[code] = Unit.from_row({"regiment_code": code, "kingdom_code": realm, "is_naval": "0"})
	state.regiments[code] = Regiment.new()
	state.military_rosters[code] = UnitRoster.from_dict({"commander_id": "", "cohort_ids": [code]})
	state.military_cohorts[code] = MilitaryCohort.from_dict({"id": code, "unit_code": code, "source_province": province,
		"source_population_field": "rural_population", "stage": "active", "identity": identity,
		"initial": count, "fit": count, "wounded": 0, "captured_current": 0, "dead": 0, "released": 0})

## Carries the terms out, and what was done.
func _settled(id: String) -> PrisonerProposal.Settlement:
	var done := PrisonerDisposition.settle(repo, state, id)
	assert_true(done.is_ok(), str(done.error))
	return state.prisoner_proposals[id].result

func _proposal(id := "ransom52", count := 10) -> Dictionary:
	return {"id": id, "kind": "ransom", "batches": [{"batch_id": batch_id, "count": count, "wounded_count": 0}],
		"money": 100, "parties": {"proposer": seller, "payer": buyer}, "terms": {}, "reason": "Agreed noble ransom"}

func _accepted(proposal: Dictionary) -> void:
	var result := PrisonerDisposition.propose(repo, state, proposal)
	assert_true(result.is_ok(), str(result.error))
	assert_true(PrisonerDisposition.respond(state, proposal.id, buyer, true).is_ok())

func test_a_purse_below_nothing_is_a_purse_with_nothing_in_it() -> void:
	state.world[_treasury(buyer)] = -0.5
	var result := PrisonerDisposition.propose(repo, state, _proposal())
	assert_true(result.is_ok(), str(result.error))
	assert_eq(state.prisoner_proposals.ransom52.valuation.affordable_gold, 0)


func test_settlement_releases_once_to_civilians() -> void:
	var history := StateRecord.save_table(state.battle_records)
	var people := int(WorldFigures.value_of(repo, state, WorldField.people_path(province, "rural_population")))
	var available := MilitaryPopulation.available(repo, state, province, "rural_population")
	_accepted(_proposal())
	var result := _settled("ransom52")
	assert_eq(result.released, 10)
	assert_eq(int(state.metrics.treasury), 70)
	assert_eq(state.get("unit_prize_gold").get("holder"), 30)
	assert_eq(int(WorldFigures.value_of(repo, state, _treasury(buyer))), 400)
	assert_eq(PrisonerSystem.held_counts(state, "holder").total(), 50)
	assert_eq(state.military_cohorts.source.captured_current, 50)
	assert_eq(state.military_cohorts.source.released, 10)
	assert_eq(MilitaryPopulation.available(repo, state, province, "rural_population"), available + 10)
	assert_eq(int(WorldFigures.value_of(repo, state, WorldField.people_path(province, "rural_population"))), people)
	assert_eq(MilitaryRoster.living(state, "source"), 0)
	assert_eq(MilitaryRoster.living(state, "holder"), 20)
	assert_eq(StateRecord.save_table(state.battle_records), history)
	var before := state.to_dict()
	assert_eq(_settled("ransom52"), result)
	assert_eq(state.to_dict(), before)
	assert_eq(BattleReport.tally(state, state.battles[0]).att.to_dict(), {"participants": 60, "fit": 0, "wounded": 0, "dead": 0, "captured": 60, "released": 0})

func test_proposal_freezes_without_payment_and_needs_actual_acceptance() -> void:
	var proposal := _proposal()
	var result := PrisonerDisposition.propose(repo, state, proposal)
	assert_true(result.is_ok(), str(result.error))
	assert_eq(int(state.metrics.treasury), 0)
	assert_eq(PrisonerSystem.held_counts(state, "holder").total(), 60)
	var before := state.to_dict()
	assert_false(PrisonerDisposition.settle(repo, state, proposal.id).is_ok())
	assert_eq(state.to_dict(), before)
	proposal.money = 1
	assert_false(PrisonerDisposition.propose(repo, state, proposal).is_ok())
	assert_eq(state.to_dict(), before)
	assert_false(PrisonerDisposition.respond(state, proposal.id, "unknown", true).is_ok())
	assert_true(PrisonerDisposition.respond(state, proposal.id, buyer, false).is_ok())
	before = state.to_dict()
	assert_false(PrisonerDisposition.settle(repo, state, proposal.id).is_ok())
	assert_eq(state.to_dict(), before)

func test_unaffordable_stale_and_changed_terms_settle_nothing() -> void:
	for cause: String in ["funds", "holder", "released", "share", "policy"]:
		before_each()
		_accepted(_proposal())
		match cause:
			"funds": state.world[_treasury(buyer)] = 99
			"holder": PrisonerBatch.edit_of(state, batch_id).holder_code = "source"
			"released": PrisonerBatch.edit_of(state, batch_id).disposition = "released"
			"share": state.law_in_force["unit:holder"] = LawsHeld.new({"ransom_captor_share": LawVersion.new("400", 5)})
			"policy": state.law_in_force["unit:holder"] = LawsHeld.new({"ransom": LawVersion.new("execute", 5)})
		var before := state.to_dict()
		assert_false(PrisonerDisposition.settle(repo, state, "ransom52").is_ok(), cause)
		assert_eq(state.to_dict(), before, cause)

func test_exchange_is_bilateral_atomic_and_saved_replay_is_inert() -> void:
	_add_unit("reverse", seller, 10, "commoner")
	_add_unit("enemy_holder", buyer, 20, "commoner")
	var capture := PrisonerSystem.capture(repo, state, PrisonerSystem.Capture.new("reverse", 0, {"enemy_holder": 1},
		[MenMove.OfCohort.new("reverse", "fit", "captured_current", 10)], "Reciprocal prisoners"))
	assert_true(capture.is_ok())
	var reverse := String(capture.batch_ids[0])
	var proposal := _proposal("exchange")
	proposal.kind = "exchange"
	proposal.money = 0
	proposal.parties.payer = ""
	proposal.batches.append({"batch_id": reverse, "count": 10, "wounded_count": 0})
	_accepted(proposal)
	var saved := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	PrisonerBatch.edit_of(state, reverse).holder_code = "holder"
	var before := state.to_dict()
	assert_false(PrisonerDisposition.settle(repo, state, "exchange").is_ok())
	assert_eq(state.to_dict(), before)
	state = saved
	var result := _settled("exchange")
	assert_eq(result.released, 20)
	assert_eq(state.military_cohorts.source.captured_current, 50)
	assert_eq(state.military_cohorts.reverse.captured_current, 0)
	assert_eq(state.military_cohorts.reverse.released, 10)
	assert_eq(int(state.metrics.treasury), 0)
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	before = restored.to_dict()
	assert_true(PrisonerDisposition.settle(repo, restored, "exchange").is_ok())
	assert_eq(restored.to_dict(), before)

func test_release_retains_origin_after_conquest_and_does_not_duplicate_history() -> void:
	var proposal := _proposal("release", 60)
	proposal.kind = "release"
	proposal.money = 0
	proposal.parties.payer = ""
	var history := StateRecord.save_table(state.battle_records)
	assert_true(PrisonerDisposition.propose(repo, state, proposal).is_ok())
	MapOwnership.set_owner(repo, state, province, seller, "Origin conquered")
	var residents := int(WorldFigures.value_of(repo, state, WorldField.people_path(province, "rural_population")))
	var result := _settled("release")
	assert_eq(result.released, 60)
	assert_eq(state.military_cohorts.source.source_province, province)
	assert_eq(int(WorldFigures.value_of(repo, state, WorldField.people_path(province, "rural_population"))), residents)
	assert_eq(PrisonerSystem.held_counts(state, "holder").total(), 0)
	assert_eq(StateRecord.save_table(state.battle_records), history)
	assert_eq(state.prisoner_batches[batch_id].initial_count, 60)
	assert_eq(state.prisoner_batches[batch_id].disposition, "released")

func test_invalid_shapes_never_create_proposals() -> void:
	for field: String in ["money", "count", "duplicate", "names", "wounds", "terms", "buyer"]:
		var proposal := _proposal()
		match field:
			"money": proposal.money = 1.5
			"count": proposal.batches[0].count = 61
			"duplicate": proposal.batches.append(proposal.batches[0].duplicate(true))
			"names": proposal.batches[0].named_ids = ["you"]
			"wounds": proposal.batches[0].wounded_count = 1
			"terms": proposal.terms = {"no_fighting_until_day": -1}
			"buyer": proposal.parties.payer = seller
		var before := state.to_dict()
		assert_false(PrisonerDisposition.propose(repo, state, proposal).is_ok(), field)
		assert_eq(state.to_dict(), before, field)

func test_partial_wounds_and_multi_holder_rounding_preserve_captor_credit() -> void:
	PrisonerBatch.edit_of(state, batch_id).wounded_subset = 7
	state.military_cohorts.source.identity = "noble"
	var proposal := _proposal("wounded", 8)
	proposal.money = 101
	proposal.batches[0].wounded_count = 3
	_accepted(proposal)
	var result := _settled(proposal.id)
	assert_eq(result.released, 8)
	assert_eq(state.prisoner_batches[batch_id].wounded_subset, 4)
	assert_eq(state.prisoner_batches[batch_id].nobles, 52)
	assert_eq(result.payments[0].captor_gold, 30)
	assert_eq(result.payments[0].crown_gold, 71)
	assert_eq(state.military_cohorts.source.wounded, 0)
	var older := state.prisoner_batches[batch_id].to_dict()
	older.erase("captor_code")   # An older save predates explicit captor credit.
	state.prisoner_batches[batch_id] = PrisonerBatch.new()
	state.prisoner_batches[batch_id].read(older)
	_add_unit("next_holder", seller, 20, "commoner")
	assert_true(PrisonerSystem.holder_defeated(repo, state, "holder", ["next_holder"], "transfer").is_ok())
	proposal = _proposal("after_transfer", 1)
	_accepted(proposal)
	_settled(proposal.id)
	var frozen := state.prisoner_proposals[String(proposal.id)].frozen.batches[batch_id]
	assert_eq([frozen.captor_code, frozen.holder_code], ["holder", "next_holder"])

func test_multi_holder_gross_is_apportioned_once_and_receiver_overflow_is_atomic() -> void:
	_add_unit("second_source", buyer, 2, "noble")
	_add_unit("second_holder", seller, 20, "commoner")
	var captured := PrisonerSystem.capture(repo, state, PrisonerSystem.Capture.new("other", 0, {"second_holder": 1},
		[MenMove.OfCohort.new("second_source", "fit", "captured_current", 2)], "Second capture"))
	var proposal := _proposal("multi", 3)
	proposal.money = 101
	proposal.batches.append({"batch_id": captured.batch_ids[0], "count": 2})
	_accepted(proposal)
	state.metrics.treasury = 100000000
	var before := state.to_dict()
	assert_false(PrisonerDisposition.settle(repo, state, proposal.id).is_ok())
	assert_eq(state.to_dict(), before)
	state.metrics.treasury = 0
	var result := _settled(proposal.id)
	assert_eq(result.payments[0].gross, 61)
	assert_eq(result.payments[1].gross, 40)
	assert_eq(state.get("unit_prize_gold"), {"holder": 18, "second_holder": 12})
	assert_eq(int(state.metrics.treasury), 71)

func test_save_fulfills_same_proposal_and_old_saves_default_new_accounts() -> void:
	_accepted(_proposal())
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	_settled("ransom52")
	assert_true(PrisonerDisposition.settle(repo, restored, "ransom52").is_ok())
	assert_eq(restored.to_dict(), state.to_dict())
	var save := state.to_dict()
	save.erase("unit_prize_gold")
	save.erase("prisoner_proposals")
	restored = GameState.from_dict(save)
	assert_eq(restored.get("unit_prize_gold"), {})
	assert_true(restored.prisoner_proposals.is_empty())

func test_ransom_reference_uses_identity_wealth_and_actual_payment_capacity() -> void:
	repo.prisoner_terms["ransom"].base_gold = 2
	repo.prisoner_terms["ransom"].wealth_gold_per_point = 1
	repo.prisoner_terms["ransom"].unnamed_wealth = 50
	var person := Character.new()
	person.id = "named_noble"
	person.category = "noble"
	person.kingdom = buyer
	person.attributes.wealth = 80
	state.characters[person.id] = person
	_add_unit("named_source", buyer, 1, "noble")
	state.military_cohorts.named_source.person_id = person.id
	var captured := PrisonerSystem.capture(repo, state, PrisonerSystem.Capture.new("valued", 0, {"holder": 1},
		[MenMove.OfCohort.new("named_source", "fit", "captured_current", 1)], "Noble capture"))
	var proposal := _proposal("valuation", 3)
	proposal.batches.append({"batch_id": captured.batch_ids[0], "count": 1, "named_ids": [person.id]})
	state.world[_treasury(buyer)] = 100
	var result := PrisonerDisposition.propose(repo, state, proposal)
	assert_true(result.is_ok(), str(result.error))
	var valuation := state.prisoner_proposals["valuation"].valuation
	assert_eq(valuation.asking_gold, 238, "3*(2+50) + 1*(2+80)")
	assert_eq(valuation.affordable_gold, 100)
	assert_eq(int(WorldFigures.value_of(repo, state, _treasury(buyer))), 100)
