extends GutTest
## MilitaryIndex (person -> cohort ids) and MilitaryCommanders.pick's officer
## order memo (#490, M2): derived, never saved, always the answer a scan gives.

const Corpus := preload("res://tests/state_corpus.gd")
const SuiteData := preload("res://tests/suite_data.gd")


func _scan(state: GameState, person: String) -> Array:
	var out: Array = []
	for id: String in state.military_cohorts:
		if String(state.military_cohorts[id].get("person_id", "")) == person:
			out.append(id)
	out.sort()
	return out


func _sorted(ids: Array) -> Array:
	var out := ids.duplicate()
	out.sort()
	return out


func test_the_index_answers_what_a_scan_answers_on_the_corpus() -> void:
	for name: String in Corpus.NAMES:
		var s := Corpus.build(name)
		var people := 0
		for person: String in s.characters:
			var scan := _scan(s, person)
			if not scan.is_empty():
				people += 1
			assert_eq(_sorted(MilitaryIndex.cohorts_of(s, person)), scan, "%s: %s" % [name, person])
		assert_gt(people, 0, name + ": some people serve")


func test_writes_reported_to_the_index_keep_it_current() -> void:
	var s := Corpus.build("opening")
	var person := String(s.characters.keys()[0])
	MilitaryIndex.cohorts_of(s, person)   # built
	var some_id := String(s.military_cohorts.keys()[0])
	var fresh: Dictionary = s.military_cohorts[some_id].duplicate(true)
	fresh["id"] = "test:new"
	fresh["person_id"] = person
	s.military_cohorts["test:new"] = fresh
	MilitaryIndex.added(s, "test:new")
	assert_true("test:new" in MilitaryIndex.cohorts_of(s, person), "an added cohort is found")
	var moved: Dictionary = s.military_cohorts["test:new"].duplicate(true)
	var other := String(s.characters.keys()[1])
	moved["person_id"] = other
	s.military_cohorts["test:new"] = moved
	MilitaryIndex.added(s, "test:new")
	assert_false("test:new" in MilitaryIndex.cohorts_of(s, person), "a rewritten cohort leaves its old person")
	assert_true("test:new" in MilitaryIndex.cohorts_of(s, other), "and is found under its new one")
	s.military_cohorts.erase("test:new")
	MilitaryIndex.removed(s)
	assert_eq(_sorted(MilitaryIndex.cohorts_of(s, other)), _scan(s, other), "an erased cohort is gone")


func test_a_replaced_or_resized_table_is_read_afresh() -> void:
	var s := Corpus.build("opening")
	var person := ""
	for p: String in s.characters:
		if not _scan(s, p).is_empty():
			person = p
			break
	assert_false(MilitaryIndex.cohorts_of(s, person).is_empty())
	s.military_cohorts = {}
	assert_eq(MilitaryIndex.cohorts_of(s, person), [], "another table")
	s = Corpus.build("opening")
	MilitaryIndex.cohorts_of(s, person)
	for id: String in _scan(s, person):
		s.military_cohorts.erase(id)   # not reported: the size tells
	assert_eq(MilitaryIndex.cohorts_of(s, person), [], "a table of another size")


func test_a_copy_starts_without_the_index() -> void:
	var s := Corpus.build("opening")
	MilitaryIndex.cohorts_of(s, String(s.characters.keys()[0]))
	assert_false(s.military_index.is_empty())
	assert_true(s.copy().military_index.is_empty())


func test_pick_follows_a_replaced_officer_table() -> void:
	var repo := SuiteData.repo()
	var s := SuiteData.campaign(repo, 42)
	var realm := repo.resolve_realm("player_realm")
	var first := ""
	for arm: String in ["infantry", "cavalry", "archers", "militia"]:
		first = MilitaryCommanders.pick(repo, s, realm, arm, {})
		if first != "":
			var without := repo.commanders.duplicate(true)
			without.erase(first)
			repo.commanders = without
			assert_ne(MilitaryCommanders.pick(repo, s, realm, arm, {}), first, arm + ": the officer left the table")
			return
	fail_test("no arm had an officer to pick")


func test_pick_skips_the_taken_in_the_same_order() -> void:
	var repo := SuiteData.repo()
	var s := SuiteData.campaign(repo, 42)
	var realm := repo.resolve_realm("player_realm")
	for arm: String in ["infantry", "cavalry", "archers", "militia"]:
		var first := MilitaryCommanders.pick(repo, s, realm, arm, {})
		if first == "":
			continue
		var second := MilitaryCommanders.pick(repo, s, realm, arm, {first: true})
		assert_ne(second, first, arm)
		repo.commander_order_cache = {}
		assert_eq(MilitaryCommanders.pick(repo, s, realm, arm, {first: true}), second, arm + ": the memo agrees with a fresh sort")
