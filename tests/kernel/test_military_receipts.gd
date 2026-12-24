extends GutTest
## PersonnelReceipt: a change met again is not made again, another one under its id is refused, and
## an older save's receipts still stand for their events.

const SuiteData := preload("res://tests/suite_data.gd")

var repo: DataRepository
var state: GameState


func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 42)


## One commoner for an existing unit, from where one of its cohorts came.
func _recruits(id: String) -> Array[MilitaryCohort]:
	var template: MilitaryCohort = state.military_cohorts.values()[0]
	return [MilitaryCohort.of(id, template.unit_code, template.source_province, template.source_population_field, "commoner", 1)]


func test_a_receipt_keeps_a_digest_the_reason_and_the_men_moved() -> void:
	var opening := state.military_events[MilitaryBootstrap.INITIAL_EVENT]
	assert_eq(opening.request_digest.length(), 64, "a sha256")
	assert_true(opening.moves.is_empty(), "an enlistment moves nobody from one condition to another")
	var code: String = state.military_rosters.keys()[0]
	assert_true(MilitaryRoster.transfer_units(repo, state, "test:wound", [MenMove.OfUnit.new(code, "fit", "wounded", 1)], "a test wound").is_ok())
	var wound := state.military_events["test:wound"]
	assert_eq(wound.reason, "a test wound")
	assert_eq(wound.moves.size(), 1)
	assert_eq([wound.moves[0].from, wound.moves[0].to, wound.moves[0].count], ["fit", "wounded", 1])


func test_a_repeated_mobilization_enlists_nobody_and_a_different_one_is_refused() -> void:
	var first := MilitaryRoster.mobilize(repo, state, "test:mobilize", _recruits("test:one"), "a test levy")
	assert_true(first.is_ok(), str(first.error))
	var cohorts := state.military_cohorts.size()
	assert_true(MilitaryRoster.mobilize(repo, state, "test:mobilize", _recruits("test:one"), "a test levy").is_ok(), "the same request")
	assert_eq(state.military_cohorts.size(), cohorts, "nobody enlisted twice")
	assert_false(MilitaryRoster.mobilize(repo, state, "test:mobilize", _recruits("test:two"), "a test levy").is_ok(), "another request")


## The receipts as versions 7 and 8 saved them: the request whole, or its digest, beside the result.
func test_an_older_saves_receipts_still_stand_for_their_events() -> void:
	var cohort: MilitaryCohort = state.military_cohorts.values().filter(func(c: MilitaryCohort) -> bool: return c.fit > 1)[0]
	var moves: Array[MenMove.OfCohort] = [MenMove.OfCohort.new(cohort.id, "fit", "wounded", 1)]
	var levy := {"kind": "mobilize", "reason": "a test levy", "recruits": [{"id": "test:one", "unit_code": cohort.unit_code,
		"source_province": cohort.source_province, "source_population_field": cohort.source_population_field,
		"identity": "commoner", "family_name": "", "stage": "active", "person_id": "", "count": 1}]}
	var enlisting: Array[MilitaryCohort] = [MilitaryCohort.of("test:one", cohort.unit_code, cohort.source_province,
		cohort.source_population_field, "commoner", 1)]
	var saved := state.to_dict()
	saved["military_events"]["test:levy7"] = {"request": levy, "result": {"status": "mobilized", "cohort_ids": ["test:one"]}}
	saved["military_events"]["test:levy8"] = {"request_digest": PersonnelReceipt.digest_of(levy), "result": {"status": "mobilized"}}
	saved["military_events"]["test:wound"] = {
		"request": {"kind": "transition", "reason": "a test wound", "changes": StateRecord.save_list(moves)},
		"result": {"status": "applied", "population": [], "changes": StateRecord.save_list(moves)}}
	var loaded := GameState.from_dict(JSON.parse_string(JSON.stringify(saved)))
	assert_eq(loaded.military_events["test:wound"].reason, "a test wound")
	assert_eq(loaded.military_events["test:wound"].moves[0].cohort_id, cohort.id)
	var before := SaveLoad.state_hash(loaded)
	assert_true(MilitaryRoster.mobilize(repo, loaded, "test:levy7", enlisting, "a test levy").is_ok())
	assert_true(MilitaryRoster.mobilize(repo, loaded, "test:levy8", enlisting, "a test levy").is_ok())
	assert_true(MilitaryRoster.transition(repo, loaded, "test:wound", moves, "a test wound").is_ok())
	assert_eq(SaveLoad.state_hash(loaded), before, "nothing is done again")
	assert_false(MilitaryRoster.transition(repo, loaded, "test:wound", moves, "another wound").is_ok())


## What nothing can replay any more goes at a month's end; an order's receipt stays.
func test_spent_receipts_are_dropped() -> void:
	state.military_events.clear()
	state.tick = 5
	state.battles.assign([Battle.from_dict({"id": 7})])
	var last_month := Calendar.absolute_day(4, 1)
	var spent := ["desertion:%d:x" % (last_month - 1), "military_wages:3", "forage:3:x", "hazard:3:x:h", "recovery:3:x",
		"battle:6:round:1", "battle:6:round:1:personnel", "family:battle:6:round:1:x"]
	var kept := ["desertion:%d:x" % last_month, "military_wages:4", "forage:4:x", "hazard:4:x:h", "recovery:4:x",
		"battle:7:round:1", "family:battle:7:round:1:x", "family:capture:a", "battle_surrender:6", "recruit:a", "militia:1:broke",
		MilitaryBootstrap.INITIAL_EVENT]
	for id: String in spent + kept:
		PersonnelReceipt.file(state, id, {})
	MilitaryRoster.forget_spent(state)
	assert_eq(state.military_events.keys(), kept)


## A message reason replays like a sentence: its canonical JSON
## is stable, so after a save and a load the same request still matches its
## receipt and another reason is a different request.
func test_a_message_reason_replays_after_a_save() -> void:
	var why := Msg.make("army.personnel.desertion", {"regiment": "x"})
	var first := MilitaryRoster.mobilize(repo, state, "test:mobilize", _recruits("test:one"), why)
	assert_true(first.is_ok(), str(first.error))
	var code := String(state.military_rosters.keys()[0])
	var orders: Array[MenMove.OfUnit] = [MenMove.OfUnit.new(code, "fit", "wounded", 1)]
	var moved := MilitaryRoster.transfer_units(repo, state, "test:wound", orders, why)
	assert_true(moved.is_ok(), str(moved.error))
	var loaded := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	var before := SaveLoad.state_hash(loaded)
	assert_true(MilitaryRoster.mobilize(repo, loaded, "test:mobilize", _recruits("test:one"), why).is_ok())
	assert_true(MilitaryRoster.transfer_units(repo, loaded, "test:wound", orders, why).is_ok())
	assert_eq(SaveLoad.state_hash(loaded), before, "nothing is done again")
	assert_false(MilitaryRoster.transfer_units(repo, loaded, "test:wound", orders,
		Msg.make("army.personnel.wound_recovery", {"regiment": "x"})).is_ok(), "another reason is another request")
