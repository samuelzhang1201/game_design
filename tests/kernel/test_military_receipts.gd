extends GutTest
## A mobilization's receipt keeps its request's digest, not the request;
## a replay returns the result all the same, and an older save's receipt is
## converted on load.

const SuiteData := preload("res://tests/suite_data.gd")

var repo: DataRepository
var state: GameState


func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 42)


## One commoner for an existing unit, from where one of its cohorts came.
func _rows(id: String) -> Array:
	var template: MilitaryCohort = state.military_cohorts.values()[0]
	return [{"id": id, "unit_code": String(template["unit_code"]), "count": 1,
		"source_province": String(template["source_province"]),
		"source_population_field": String(template["source_population_field"]),
		"identity": "commoner", "family_name": "", "stage": "active", "person_id": ""}]


func test_the_opening_mobilization_keeps_a_digest_and_its_result() -> void:
	var event: Dictionary = state.military_events[MilitaryBootstrap.INITIAL_EVENT]
	assert_false(event.has("request"), "no copy of every recruit row")
	assert_eq(String(event["request_digest"]).length(), 64, "a sha256")
	assert_false((event["result"]["cohort_ids"] as Array).is_empty())


func test_a_repeated_mobilization_returns_its_result_and_a_different_one_is_refused() -> void:
	var first := MilitaryRoster.mobilize(repo, state, "test:mobilize", _rows("test:one"), "a test levy")
	assert_false(first.has("error"), str(first))
	var cohorts := state.military_cohorts.size()
	assert_eq(MilitaryRoster.mobilize(repo, state, "test:mobilize", _rows("test:one"), "a test levy"), first, "the same request")
	assert_eq(state.military_cohorts.size(), cohorts, "nobody enlisted twice")
	assert_true(MilitaryRoster.mobilize(repo, state, "test:mobilize", _rows("test:two"), "a test levy").has("error"), "another request")


func test_a_version_7_receipt_is_converted_on_load_and_still_replays() -> void:
	var first := MilitaryRoster.mobilize(repo, state, "test:mobilize", _rows("test:one"), "a test levy")
	assert_false(first.has("error"), str(first))
	var saved := state.to_dict()
	var request := {"kind": "mobilize", "recruits": MilitaryRoster.normalize_rows(_rows("test:one"),
		["id", "unit_code", "source_province", "source_population_field", "identity", "family_name", "stage", "person_id"])["rows"],
		"reason": "a test levy"}
	saved["version"] = 7
	saved["military_events"]["test:mobilize"] = {"request": request, "result": first.duplicate(true)}
	var loaded := GameState.from_dict(JSON.parse_string(JSON.stringify(saved)))
	var event: Dictionary = loaded.military_events["test:mobilize"]
	assert_false(event.has("request"), "converted on load")
	assert_eq(String(event["request_digest"]), MilitaryRoster.request_digest(request))
	var cohorts := loaded.military_cohorts.size()
	assert_eq(MilitaryRoster.mobilize(repo, loaded, "test:mobilize", _rows("test:one"), "a test levy"), first, "replays")
	assert_eq(loaded.military_cohorts.size(), cohorts)


func test_other_receipts_keep_their_request() -> void:
	var code := String(state.military_rosters.keys()[0])
	var moved := MilitaryRoster.transfer_units(repo, state, "test:wound", [MenMove.OfUnit.new(code, "fit", "wounded", 1)], "a test wound")
	assert_false(moved.has("error"), str(moved))
	assert_true(state.military_events["test:wound"].has("request"))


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
		state.military_events[id] = {"request": {}, "result": {}}
	MilitaryRoster.forget_spent(state)
	assert_eq(state.military_events.keys(), kept)


## A message reason replays like a sentence: its canonical JSON
## is stable, so after a save and a load the same request still matches its
## receipt (the mobilization's digest, the transfer's request) and another
## reason is a different request.
func test_a_message_reason_replays_after_a_save() -> void:
	var why := Msg.make("army.personnel.desertion", {"regiment": "x"})
	var first := MilitaryRoster.mobilize(repo, state, "test:mobilize", _rows("test:one"), why)
	assert_false(first.has("error"), str(first))
	var code := String(state.military_rosters.keys()[0])
	var orders: Array[MenMove.OfUnit] = [MenMove.OfUnit.new(code, "fit", "wounded", 1)]
	var moved := MilitaryRoster.transfer_units(repo, state, "test:wound", orders, why)
	assert_false(moved.has("error"), str(moved))
	var loaded := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_eq(MilitaryRoster.mobilize(repo, loaded, "test:mobilize", _rows("test:one"), why), first, "the digest still matches")
	assert_eq(MilitaryRoster.transfer_units(repo, loaded, "test:wound", orders, why), moved, "the request still matches")
	assert_true(MilitaryRoster.transfer_units(repo, loaded, "test:wound", orders,
		Msg.make("army.personnel.wound_recovery", {"regiment": "x"})).has("error"), "another reason is another request")
