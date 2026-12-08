extends GutTest
## GameState.copy() and StateTx (#490, M1 + M7 step 1).

const Corpus := preload("res://tests/state_corpus.gd")
const SuiteData := preload("res://tests/suite_data.gd")


## Every field of a state as bytes (Character through its save form), so an
## int that became a float, or a key order that changed, shows.
func _fields(s: GameState) -> Dictionary:
	var out := {}
	for p: Dictionary in s.get_property_list():
		if not (p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var name: String = p["name"]
		if name in ["characters", "rng", "contact_refused", "hazards_rev", "loaded_save_version", "cache"]:   # cache: unsaved, each its own
			continue
		if name == "military_cohorts":   # typed records: compared by what they hold
			out[name] = var_to_bytes(GameState.cohorts_to_dict(s.military_cohorts))
			continue
		if name == "military_rosters":
			out[name] = var_to_bytes(GameState.rosters_to_dict(s.military_rosters))
			continue
		out[name] = var_to_bytes(s.get(name))
	var people := {}
	for id: Variant in s.characters:
		people[id] = var_to_bytes((s.characters[id] as Character).to_dict())
	out["characters"] = people
	out["rng"] = s.rng.to_dict()
	return out


func test_a_copy_saves_exactly_as_its_original() -> void:
	for name: String in Corpus.NAMES:
		var s := Corpus.build(name)
		assert_eq(SaveLoad.state_hash(s.copy()), SaveLoad.state_hash(s), name)


## The save round trip the copy replaces also normalised what it read back
## (GameState.whole, decode_values). On the corpus the copy holds exactly what
## the round trip held, field by field.
func test_a_copy_holds_what_the_old_save_round_trip_held() -> void:
	for name: String in Corpus.NAMES:
		var s := Corpus.build(name)
		var by_copy := _fields(s.copy())
		var by_round_trip := _fields(GameState.from_dict(s.to_dict()))
		for field: String in by_round_trip:
			assert_true(by_copy[field] == by_round_trip[field], "%s: %s" % [name, field])


func test_a_copy_is_independent_of_its_original() -> void:
	var s := Corpus.build("battle")
	var before := SaveLoad.state_hash(s)
	var c := s.copy()
	c.metrics["treasury"] = float(c.metrics.get("treasury", 0.0)) + 1.0
	var code := String(c.regiments.keys()[0])
	c.regiments[code]["morale"] = 1
	(c.characters.values()[0] as Character).change_opinion(5, "test", c.tick)
	c.battles[0]["rounds"] = 99
	c.rng.randf()
	assert_eq(SaveLoad.state_hash(s), before, "the original is untouched")
	assert_ne(SaveLoad.state_hash(c), before)


func test_a_copied_stream_draws_what_the_original_draws() -> void:
	var s := Corpus.build("opening")
	var c := s.copy()
	for i in 5:
		assert_eq(c.rng.randi_range(0, 1 << 30), s.rng.randi_range(0, 1 << 30))


func test_the_caches_that_are_not_saved_start_empty() -> void:
	var s := Corpus.build("opening")
	s.contact_refused["a|b"] = 1
	s.hazards_rev = 7
	var c := s.copy()
	assert_true(c.contact_refused.is_empty())
	assert_eq(c.hazards_rev, 0)


func _military(s: GameState) -> String:
	return JSON.stringify([GameState.cohorts_to_dict(s.military_cohorts),
		GameState.rosters_to_dict(s.military_rosters)]).sha256_text()


## Some writes to both journaled tables and a copied field, as a transaction makes them.
func _write(work: GameState) -> void:
	var ids: Array = work.military_cohorts.keys()
	var c := work.military_cohorts[ids[0]].clone()
	c.fit += 1
	c.initial += 1
	StateTx.put(work.military_cohorts, ids[0], c)
	StateTx.drop(work.military_cohorts, ids[1])
	StateTx.put(work.military_cohorts, "test:new", c.clone())
	var code: String = work.military_rosters.keys()[0]
	work.military_rosters[code].add_cohort("test:new")
	work.military_rosters[code].appoint(1, "", "", "test")
	work.metrics["treasury"] = 0.0


func test_an_uncommitted_transaction_changes_nothing() -> void:
	var s := Corpus.build("opening")
	var before := SaveLoad.state_hash(s)
	var tx := StateTx.begin(s)
	_write(tx.work)
	StateTx.clear(tx.work.military_cohorts)
	tx.rollback()
	assert_eq(SaveLoad.state_hash(s), before)


func test_a_dropped_transaction_rolls_back_when_freed() -> void:
	var s := Corpus.build("opening")
	var before := SaveLoad.state_hash(s)
	var trial := func() -> void:
		var tx := StateTx.begin(s)
		_write(tx.work)   # returns without a commit, like a refusal
	trial.call()
	assert_eq(SaveLoad.state_hash(s), before)


func test_the_typed_tables_are_shared_not_copied() -> void:
	var s := Corpus.build("opening")
	var tx := StateTx.begin(s)
	for table: String in StateTx.JOURNALED:
		assert_true(is_same(tx.work.get(table), s.get(table)), table)
	tx.rollback()


func test_a_commit_keeps_the_journaled_writes_and_the_fields_named() -> void:
	var s := Corpus.build("opening")
	var tx := StateTx.begin(s)
	_write(tx.work)
	var written := _military(tx.work)
	tx.commit(["military_cohorts", "military_rosters"])
	assert_eq(_military(s), written)
	assert_ne(float(s.metrics["treasury"]), 0.0, "metrics was not named")


func test_a_transaction_nests_on_another_s_work() -> void:
	var s := Corpus.build("opening")
	var outer := StateTx.begin(s)
	var inner := StateTx.begin(outer.work)
	inner.work.metrics["treasury"] = 1.0
	inner.commit(["metrics"])
	assert_eq(float(outer.work.metrics["treasury"]), 1.0, "the inner commit reaches the outer work")
	assert_ne(float(s.metrics["treasury"]), 1.0, "and not the live state")
	outer.commit(["metrics"])
	assert_eq(float(s.metrics["treasury"]), 1.0)


func test_an_outer_rollback_undoes_an_inner_commit() -> void:
	var s := Corpus.build("opening")
	var before := _military(s)
	var outer := StateTx.begin(s)
	var inner := StateTx.begin(outer.work)
	_write(inner.work)
	inner.commit(["military_cohorts", "military_rosters"])
	outer.rollback()
	assert_eq(_military(s), before)


func test_an_inner_rollback_keeps_the_outer_writes() -> void:
	var s := Corpus.build("opening")
	var outer := StateTx.begin(s)
	var code: String = s.military_rosters.keys()[0]
	outer.work.military_rosters[code].add_cohort("outer")
	var kept := _military(s)
	var inner := StateTx.begin(outer.work)
	_write(inner.work)
	inner.rollback()
	assert_eq(_military(s), kept)
	outer.commit(["military_rosters"])
	assert_true("outer" in s.military_rosters[code].cohort_ids)


func test_a_rollback_refreshes_the_person_index() -> void:
	var s := Corpus.build("opening")
	var c: MilitaryCohort = s.military_cohorts.values()[0].clone()
	c.id = "test:named"
	c.person_id = "test:person"
	MilitaryIndex.cohorts_of(s, "test:person")   # built
	var tx := StateTx.begin(s)
	StateTx.put(tx.work.military_cohorts, c.id, c)
	MilitaryIndex.added(tx.work, c.id)
	tx.rollback()
	assert_eq(MilitaryIndex.cohorts_of(s, "test:person"), [])


## Writes to a journaled table go through StateTx, so a rollback can undo them.
func test_no_script_writes_a_journaled_table_directly() -> void:
	var offenders: Array = []
	var pattern := RegEx.create_from_string(
		"(military_cohorts|military_rosters)(\\[[^\\]\\n]+\\])\\s*=[^=]|(military_cohorts|military_rosters)\\.(erase|clear|merge|assign)\\(")
	for path: String in _scripts("res://scripts"):
		if path.ends_with("/game_state.gd") or path.ends_with("/state_tx.gd"):
			continue
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i: int in lines.size():
			if pattern.search(lines[i]) != null:
				offenders.append("%s:%d" % [path, i + 1])
	assert_eq(offenders, [], "use StateTx.put / drop / clear")


## A transaction copies through GameState.copy, never through the save format.
func test_no_script_copies_state_through_the_save_format() -> void:
	var offenders: Array = []
	var pattern := RegEx.create_from_string("from_dict\\([^\\n]*to_dict\\(\\)")
	for path: String in _scripts("res://scripts"):
		var text := FileAccess.get_file_as_string(path)
		for m: RegExMatch in pattern.search_all(text):
			offenders.append("%s: %s" % [path, m.get_string()])
	assert_eq(offenders, [], "use StateTx.begin(state) (or state.copy())")


func _scripts(dir: String) -> Array:
	var out: Array = []
	for name: String in DirAccess.get_files_at(dir):
		if name.ends_with(".gd"):
			out.append(dir.path_join(name))
	for sub: String in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(sub)))
	return out
