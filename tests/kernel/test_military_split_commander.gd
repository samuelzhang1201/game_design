extends "res://tests/kernel/military_reorganization_fixture.gd"
## a split-off leaf takes a free, qualified officer of its realm, who is one of
## the leaf's own fit people named (spec 2026-11-27-commander-figure-design, "Split-off units").
const Commanders := preload("res://scripts/kernel/military_commanders.gd")

var officer: String
var spare: String  ## a free officer of the realm, qualified for cavalry
var leaf: String

func before_each() -> void:
	super()
	officer = state.military_rosters[original].commander_id
	leaf = original + ":living:v2:1"
	var realm := String(state.army_roster[original].kingdom_code)
	spare = Commanders.pick(repo, state, realm, "cavalry", {officer: true})
	# the fixture's 1,000 wounded become 996 fit commoners and 4 fit anonymous nobles: 1,001 living
	state.military_cohorts.erase("common")
	state.military_rosters[original].cohort_ids.erase("common")
	_add("common", 996, 0)
	_add("gentry", 4, 0)
	state.military_cohorts.gentry.identity = "noble"
	state.military_cohorts.gentry.family_name = state.military_cohorts.officer.family_name
	_pool([officer, spare])

func _pool(ids: Array) -> void:
	var all := SuiteData.repo().commanders
	repo.commanders = {}
	for id: String in ids:
		repo.commanders[id] = all[id].duplicate(true)

func _initial() -> int:
	var total := 0
	for cohort: MilitaryCohort in state.military_cohorts.values():
		total += int(cohort.initial)
	return total

func test_leaf_names_one_of_its_own_nobles_and_adds_no_head() -> void:
	assert_ne(spare, "", "the realm has a second cavalry officer")
	assert_eq(_reconcile().status, "complete")
	assert_eq(_children(), [original, leaf])
	# 1,001 living halve to 501 and 500. Leaf zero keeps the officer and 500 commoners; the leaf
	# takes the other 496 commoners and the 4 nobles, and one of those 4 is the new officer.
	assert_eq(state.military_rosters[original].commander_id, officer)
	assert_eq(state.military_rosters[leaf].commander_id, spare)
	var id := "living:v2:commander:" + leaf
	assert_eq(state.military_rosters[leaf].commander_cohort_id, id)
	assert_eq(state.military_rosters[leaf].vacancy_reason, "")
	var named: MilitaryCohort = state.military_cohorts[id]
	assert_eq(named.person_id, spare)
	assert_eq(named.unit_code, leaf)
	assert_eq(named.identity, "noble")
	assert_eq(named.family_name, (state.characters[spare] as Character).family_name)
	assert_eq([int(named.initial), int(named.fit), int(named.wounded)], [1, 1, 0])
	assert_eq(named.source_province, state.military_cohorts.gentry.source_province)
	assert_eq(int(state.military_cohorts["gentry:living:v2:1"].fit), 3)
	assert_eq(int(state.military_cohorts["gentry:living:v2:1"].initial), 3)
	assert_eq(int(state.military_cohorts["common:living:v2:1"].fit), 496)
	assert_eq(Roster.living(state, original), 501)
	assert_eq(Roster.living(state, leaf), 500)
	assert_eq(_initial(), 1001)
	assert_true(Commanders.eligible_for_unit(repo, state, leaf, spare))
	var log: Array = state.military_rosters[leaf].appointments
	assert_eq(log.size(), 1)
	assert_eq(log[0].to, spare)
	assert_false(Msg.is_blank(log[0].reason))

func test_leaf_without_a_noble_names_a_commoners_place() -> void:
	state.military_cohorts.erase("gentry")
	state.military_rosters[original].cohort_ids.erase("gentry")
	state.military_cohorts.common.fit = 1000
	state.military_cohorts.common.initial = 1000
	assert_eq(_reconcile().status, "complete")
	assert_eq(state.military_rosters[leaf].commander_id, spare)
	# 500 commoners reached the leaf; one place is now the named noble: 499 + 1, still 500
	assert_eq(int(state.military_cohorts["common:living:v2:1"].fit), 499)
	assert_eq(int(state.military_cohorts["common:living:v2:1"].initial), 499)
	assert_eq(state.military_cohorts["living:v2:commander:" + leaf].identity, "noble")
	assert_eq(Roster.living(state, leaf), 500)
	assert_eq(_initial(), 1001)

func test_no_free_officer_leaves_the_leaf_vacant() -> void:
	_pool([officer])
	assert_eq(_reconcile().status, "complete")
	assert_eq(state.military_rosters[leaf].commander_id, "")
	assert_eq(state.military_rosters[leaf].vacancy_reason, Msg.make("army.personnel.awaiting_noble"))
	assert_false(state.military_cohorts.has("living:v2:commander:" + leaf))
	assert_eq(int(state.military_cohorts["gentry:living:v2:1"].fit), 4)
	assert_eq(_initial(), 1001)

func test_an_officer_of_another_arm_or_already_serving_is_not_taken() -> void:
	repo.commanders[spare].unit_kinds = "infantry"
	assert_eq(_reconcile().status, "complete")
	assert_eq(state.military_rosters[leaf].commander_id, "", "not qualified for cavalry")
	assert_eq(state.military_rosters[original].commander_id, officer, "the serving officer stays where he is")

func test_save_and_replay_leave_the_appointment_as_it_is() -> void:
	var twin := GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_eq(_reconcile().status, "complete")
	var hash_before := SaveLoad.state_hash(state)
	assert_eq(MilitaryReorganization.reconcile(repo, twin).status, "complete")
	assert_eq(SaveLoad.state_hash(twin), hash_before, "identical inputs, identical state")
	state = GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))
	assert_eq(_reconcile().status, "complete")
	assert_eq(SaveLoad.state_hash(state), hash_before)
	assert_eq(state.military_rosters[leaf].commander_id, spare)
