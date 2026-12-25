extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Person := preload("res://scripts/kernel/character.gd")
const Prisoners := preload("res://scripts/kernel/prisoner_system.gd")

func test_capture_has_one_holder() -> void:
	assert_eq(Prisoners.allocate({"u_b": 3, "u_c": 2, "u_a": 5}, 7), {"u_a": 4, "u_b": 2, "u_c": 1} as Dictionary[String, int])
	assert_eq(Prisoners.allocate({"u_b": 1, "u_a": 1}, 1), {"u_a": 1, "u_b": 0} as Dictionary[String, int])

func _fixture() -> Dictionary:
	var repo := SuiteData.repo()
	var state := GameState.new()
	state.rng = Rng.new(501)
	var province := String(repo.provinces.keys()[0])
	for code: String in ["source", "u_a", "u_b", "rescue", "other"]:
		var realm := "origin" if code in ["source", "rescue"] else "captor"
		state.army_roster[code] = Unit.from_row({"code": code, "kingdom_code": realm, "is_naval": "0"})
		state.regiments[code] = Regiment.new()
		var id := code + "_cohort"
		state.military_rosters[code] = UnitRoster.from_dict({"cohort_ids": [id], "commander_id": ""})
		state.military_cohorts[id] = MilitaryCohort.from_dict({"id": id, "unit_code": code, "stage": "active", "identity": "commoner",
			"source_province": province, "source_population_field": "rural_population", "initial": 10,
			"fit": 8, "wounded": 2, "captured_current": 0, "dead": 0, "released": 0})
	return {"repo": repo, "state": state}

func _request() -> PrisonerSystem.Capture:
	return Prisoners.Capture.new("capture_one", 1, {"u_a": 1, "u_b": 1},
		[MenMove.OfCohort.new("source_cohort", "fit", "captured_current", 8),
			MenMove.OfCohort.new("source_cohort", "wounded", "captured_current", 2)], "Accepted surrender")

func test_capture_is_atomic_and_replays_before_source_validation() -> void:
	var f := _fixture()
	var s: GameState = f.state
	var request := _request()
	request.moves.append(request.moves[0].clone() as MenMove.OfCohort)
	var before := s.to_dict()
	assert_false(Prisoners.capture(f.repo, s, request).is_ok())
	assert_eq(s.to_dict(), before)
	request = _request()
	var result := Prisoners.capture(f.repo, s, request)
	assert_true(result.is_ok(), str(result.error))
	assert_eq(result.men, 10)
	assert_eq(s.military_cohorts.source_cohort.fit, 0)
	assert_eq(s.military_cohorts.source_cohort.wounded, 0)
	assert_eq(s.military_cohorts.source_cohort.captured_current, 10)
	assert_eq(Prisoners.held_counts(s, "u_a").total() + Prisoners.held_counts(s, "u_b").total(), 10)
	assert_eq(Prisoners.held_counts(s, "u_a").wounded + Prisoners.held_counts(s, "u_b").wounded, 2)
	before = s.to_dict()
	var again := Prisoners.capture(f.repo, s, request)
	assert_eq([again.is_ok(), again.batch_ids, again.men], [true, result.batch_ids, result.men])
	assert_eq(s.to_dict(), before)
	request.reason = "Conflicting retry"
	assert_false(Prisoners.capture(f.repo, s, request).is_ok())
	assert_eq(s.to_dict(), before)

func test_named_captives_reserve_places_and_king_is_rejected() -> void:
	var f := _fixture()
	var s: GameState = f.state
	var person := Person.new()
	person.id = "officer"
	person.category = "noble"
	s.characters.officer = person
	var record := s.military_cohorts.source_cohort.to_dict()
	record.merge({"id": "officer_cohort", "initial": 1, "fit": 1, "wounded": 0,
		"person_id": "officer", "identity": "noble"}, true)
	s.military_cohorts.officer_cohort = MilitaryCohort.from_dict(record)
	s.military_rosters.source.cohort_ids.append("officer_cohort")
	s.military_rosters.source.commander_id = "officer"
	s.military_rosters.source.commander_cohort_id = "officer_cohort"
	var request := _request()
	request.named_holders = {"officer": "u_b"}
	request.moves.append(MenMove.OfCohort.new("officer_cohort", "fit", "captured_current", 1))
	person.category = "player"
	var before := s.to_dict()
	assert_false(Prisoners.capture(f.repo, s, request).is_ok())
	assert_eq(s.to_dict(), before)
	person.category = "noble"
	var result := Prisoners.capture(f.repo, s, request)
	assert_true(result.is_ok(), str(result.error))
	assert_eq(Prisoners.held_counts(s, "u_b").nobles, 1)
	assert_eq(s.military_rosters.source.commander_id, "")
	for batch: PrisonerBatch in s.prisoner_batches.values():
		if "officer" in batch.named_ids:
			assert_eq(batch.holder_code, "u_b")
	s.promises.append(RoyalPromise.new("officer", "LEVY_RAISE", 0, 9))
	var promises := StateRecord.save_list(s.promises)
	var rescue := Prisoners.holder_defeated(f.repo, s, "u_b", ["rescue"])
	assert_true(rescue.is_ok(), str(rescue.error))
	assert_gt(Prisoners.given_up(s, "u_b").count, 0)
	assert_eq(s.military_cohorts.officer_cohort.released, 1)
	assert_eq(s.military_rosters.source.commander_id, "")
	assert_eq(StateRecord.save_list(s.promises), promises)
	before = s.to_dict()
	assert_true(Prisoners.holder_defeated(f.repo, s, "u_b", ["rescue"]).is_ok())
	assert_eq(s.to_dict(), before, "a holder with no prisoners has nothing to give up")

func test_holder_defeat_transfers_or_releases_and_requires_live_controllers() -> void:
	var f := _fixture()
	var s: GameState = f.state
	var request := _request()
	request.receivers = {"u_a": 1}
	assert_true(Prisoners.capture(f.repo, s, request).is_ok())
	var before := s.to_dict()
	assert_false(Prisoners.holder_defeated(f.repo, s, "u_a", ["missing"]).is_ok())
	assert_eq(s.to_dict(), before)
	assert_true(Prisoners.holder_defeated(f.repo, s, "u_a", ["other"], "defeat_one").is_ok())
	assert_eq([Prisoners.given_up(s, "u_a").count, Prisoners.given_up(s, "u_a").to], [10, "other"])
	assert_eq(s.prisoner_events["defeat_one"].handover.transferred, 10)
	assert_eq(Prisoners.held_counts(s, "u_a").total(), 0)
	assert_eq(Prisoners.held_counts(s, "other").total(), 10)
	before = s.to_dict()
	assert_true(Prisoners.holder_defeated(f.repo, s, "u_a", ["other"], "defeat_one").is_ok())
	assert_false(Prisoners.holder_defeated(f.repo, s, "u_a", ["rescue"], "defeat_one").is_ok(), "the id stands for another defeat")
	assert_eq(s.to_dict(), before)
	assert_true(Prisoners.holder_defeated(f.repo, s, "other", ["rescue"], "defeat_two").is_ok())
	assert_eq(s.prisoner_events["defeat_two"].handover.released, 10)
	assert_eq(s.military_cohorts.source_cohort.released, 10)
	assert_eq(s.military_cohorts.source_cohort.captured_current, 0)
	assert_eq(MilitaryRoster.living(s, "source"), 0)
	assert_eq(Prisoners.held_counts(s, "rescue").total(), 0)
	before = s.to_dict()
	assert_true(Prisoners.holder_defeated(f.repo, s, "other", ["rescue"], "defeat_two").is_ok())
	assert_true(Prisoners.holder_defeated(f.repo, s, "other", [], "no_prisoners").is_ok())
	assert_eq(s.to_dict(), before)

func test_receivers_must_be_fit_live_land_units() -> void:
	for invalid: String in ["missing", "dead", "fleet", "removed"]:
		var f := _fixture()
		var s: GameState = f.state
		if invalid == "dead":
			s.military_cohorts.u_a_cohort.fit = 0
		elif invalid == "fleet":
			Unit.edit_of(s, "u_a").is_naval = true
		elif invalid == "removed":
			s.regiments.erase("u_a")
		var request := _request()
		request.receivers = {"missing" if invalid == "missing" else "u_a": 1}
		var before := s.to_dict()
		assert_false(Prisoners.capture(f.repo, s, request).is_ok(), invalid)
		assert_eq(s.to_dict(), before)

func test_save_round_trip_replays_custody_and_defaults_old_keys() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 501)
	var batch := PrisonerBatch.taken("i7", state.military_cohorts.values()[0], "origin", "i5", 3, 1, 0, "taken")
	state.prisoner_batches = {batch.id: batch}
	CustodyEvent.file(state, "i7", {"kind": "capture"}, [batch.id])
	var record := BattleRecord.new()
	record.personnel.att.fit = 3
	state.battle_records["i9"] = record
	var saved: Dictionary = JSON.parse_string(JSON.stringify(state.to_dict()))
	var restored := GameState.from_dict(saved)
	assert_eq(StateRecord.save_table(restored.prisoner_batches), StateRecord.save_table(state.prisoner_batches))
	assert_eq(StateRecord.save_table(restored.prisoner_events), StateRecord.save_table(state.prisoner_events))
	assert_eq(StateRecord.save_table(restored.battle_records), StateRecord.save_table(state.battle_records))
	for key: String in ["prisoner_batches", "prisoner_events", "battle_records"]:
		saved.erase(key)
	restored = GameState.from_dict(saved)
	assert_true(restored.prisoner_batches.is_empty())
	assert_true(restored.prisoner_events.is_empty())
	assert_true(restored.battle_records.is_empty())

func _legacy_capture(f: Dictionary) -> void:
	var request := _request()
	var s: GameState = f.state
	var given_up := request.moves
	assert_true(MilitaryRoster.transition(f.repo, s, "battle_surrender:old_order", given_up, request.reason).is_ok())
	StateRecord.load_table({"old_order": {"status": "delivered", "result": {"capture_handoff": {
		"accepted": true, "captor_unit": "u_a", "battle_id": 1, "personnel": StateRecord.save_list(given_up),
		"reason": request.reason}}}}, s.battle_orders)

func test_legacy_capture_migrates_without_recapturing_and_replays() -> void:
	var f := _fixture()
	_legacy_capture(f)
	var s: GameState = f.state
	var cohort_before := StateRecord.save_table(s.military_cohorts)
	var result := Prisoners.migrate_legacy(f.repo, s)
	assert_true(result.is_ok(), str(result.error))
	var held := Prisoners.held_counts(s, "u_a")
	assert_eq([held.commoners, held.nobles, held.wounded], [10, 0, 2])
	assert_eq(StateRecord.save_table(s.military_cohorts), cohort_before)
	var before := s.to_dict()
	assert_true(Prisoners.migrate_legacy(f.repo, s).is_ok())
	assert_eq(s.to_dict(), before)

func test_legacy_capture_without_unique_receipt_is_atomic_error() -> void:
	for invalid: String in ["missing", "conflicting", "partial", "gone_holder"]:
		var f := _fixture()
		_legacy_capture(f)
		var s: GameState = f.state
		if invalid == "missing":
			s.battle_orders.clear()
		elif invalid == "conflicting":
			s.battle_orders.old_order.result.capture_handoff.reason = "Another receipt"
		elif invalid == "partial":
			s.military_cohorts.source_cohort.captured_current = 8
			s.military_cohorts.source_cohort.released = 2
		else:
			s.regiments.erase("u_a")
		var before := s.to_dict()
		assert_false(Prisoners.migrate_legacy(f.repo, s).is_ok(), invalid)
		assert_eq(s.to_dict(), before)

func test_battle_receivers_need_actual_opposing_presence() -> void:
	var f := _fixture()
	var s: GameState = f.state
	s.battles.assign([Battle.from_dict({"id": 1, "att": ["source"], "def": ["u_a"]})])
	var before := s.to_dict()
	assert_false(Prisoners.capture(f.repo, s, _request()).is_ok())
	assert_eq(s.to_dict(), before)
	var request := _request()
	request.receivers = {"u_a": 1}
	assert_true(Prisoners.capture(f.repo, s, request).is_ok())

func test_invalid_capture_shapes_are_atomic_and_null_preview_is_empty() -> void:
	for value: int in [0, -1]:
		for part: String in ["share", "men"]:
			var f := _fixture()
			var request := _request()
			if part == "share":
				request.receivers["u_a"] = value
			else:
				request.moves[0].count = value
			var before: Dictionary = f.state.to_dict()
			assert_false(Prisoners.capture(f.repo, f.state, request).is_ok(), part)
			assert_eq(f.state.to_dict(), before)
	assert_eq(Prisoners.held_counts(null, "u_a").total(), 0)

func test_no_surviving_controller_explicitly_releases_civilians_once() -> void:
	var f := _fixture()
	var s: GameState = f.state
	var request := _request()
	request.receivers = {"u_a": 1}
	assert_true(Prisoners.capture(f.repo, s, request).is_ok())
	assert_true(Prisoners.holder_defeated(f.repo, s, "u_a", [], "mutual_destruction").is_ok())
	assert_eq([Prisoners.given_up(s, "u_a").count, Prisoners.given_up(s, "u_a").to], [10, ""])
	assert_eq(s.military_cohorts.source_cohort.captured_current, 0)
	assert_eq(s.military_cohorts.source_cohort.released, 10)
	for batch: PrisonerBatch in s.prisoner_batches.values():
		assert_eq([batch.disposition, batch.holder_code, batch.released_count], ["released", "", batch.initial_count])
		assert_eq(batch.reason, Msg.make("army.personnel.prisoners_unguarded", {"regiment": "u_a"}))
		assert_true("No one is left to guard" in Words.text(f.repo, s, batch.reason))
	var before := s.to_dict()
	assert_true(Prisoners.holder_defeated(f.repo, s, "u_a", [], "mutual_destruction").is_ok())
	assert_eq(s.to_dict(), before)

func test_saved_capture_replays_after_sources_and_holders_change() -> void:
	var f := _fixture()
	var s: GameState = f.state
	var request := _request()
	request.receivers = {"u_a": 1}
	var result := Prisoners.capture(f.repo, s, request)
	assert_true(result.is_ok())
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	restored.regiments.erase("u_a")
	var before := restored.to_dict()
	assert_eq(Prisoners.capture(f.repo, restored, request).batch_ids, result.batch_ids)
	assert_eq(restored.to_dict(), before)

func test_the_same_men_named_in_parts_are_the_same_capture() -> void:
	var f := _fixture()
	var request := _request()
	var result := Prisoners.capture(f.repo, f.state, request)
	request.moves = [MenMove.OfCohort.new("source_cohort", "wounded", "captured_current", 2),
		MenMove.OfCohort.new("source_cohort", "fit", "captured_current", 4),
		MenMove.OfCohort.new("source_cohort", "fit", "captured_current", 4)]
	assert_eq(Prisoners.capture(f.repo, f.state, request).batch_ids, result.batch_ids)

func test_unpinned_named_people_use_stable_ids_and_remaining_slots() -> void:
	var f := _fixture()
	var s: GameState = f.state
	var request := _request()
	request.moves.clear()
	for name: String in ["zeta", "alpha"]:
		var person := Person.new()
		person.id = name
		person.category = "noble"
		s.characters[name] = person
		var id := name + "_cohort"
		var record := s.military_cohorts.source_cohort.to_dict()
		record.merge({"id": id, "initial": 1, "fit": 1, "wounded": 0,
			"person_id": name, "identity": "noble"}, true)
		s.military_cohorts[id] = MilitaryCohort.from_dict(record)
		s.military_rosters.source.cohort_ids.append(id)
		request.moves.append(MenMove.OfCohort.new(id, "fit", "captured_current", 1))
	assert_true(Prisoners.capture(f.repo, s, request).is_ok())
	for batch: PrisonerBatch in s.prisoner_batches.values():
		assert_eq(batch.holder_code, "u_a" if "alpha" in batch.named_ids else "u_b")
		assert_eq(batch.nobles, 1)
		assert_eq(batch.initial_count, 1)


## A batch and an event as an older save has them say the same when they are read.
func test_an_older_saves_custody_is_read() -> void:
	var f := _fixture()
	var s: GameState = f.state
	var request := _request()
	request.receivers = {"u_a": 1}
	assert_true(Prisoners.capture(f.repo, s, request).is_ok())
	var batch: PrisonerBatch = s.prisoner_batches.values()[0]
	var row := batch.to_dict()
	row.merge({"round": 2, "civilian": true, "disposition": "released", "holder_code": ""}, true)
	for key: String in ["captor_code", "initial_count", "released_count"]:
		row.erase(key)
	var defeat := {"kind": "holder_defeated", "holder": "u_a", "controllers": ["other"]}
	var saved := s.to_dict()
	saved["prisoner_batches"] = {batch.id: row}
	saved["prisoner_events"] = {
		"capture_one": {"request": request.request().merged({"round": 2}), "result": {"status": "applied", "batch_ids": [batch.id], "personnel": 10}},
		"defeat": {"request": defeat.merged({"after": []}), "result": {"status": "applied", "released": 4, "transferred": 6, "batch_ids": [batch.id]}}}
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(saved)))
	var read := restored.prisoner_batches[batch.id]
	assert_eq([read.captor_code, read.initial_count, read.released_count, read.extra], ["u_a", 10, 10, {}])
	assert_eq(Prisoners.capture(f.repo, restored, request).men, 10, "the same capture again")
	assert_true(CustodyEvent.repeated(restored, "defeat", defeat).is_ok())
	assert_eq([Prisoners.given_up(restored, "u_a").count, Prisoners.given_up(restored, "u_a").to], [10, "other"])
