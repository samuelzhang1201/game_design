extends GutTest
## MilitaryCohort: the typed cohort reads and writes the same saved
## record, copies apart, and is written only by its owners.

const SourceCode := preload("res://tests/source_code.gd")
const Corpus := preload("res://tests/state_corpus.gd")

## The files that may write a cohort or the cohort table. Everyone else reads.
const OWNERS: Array[String] = [
	"res://scripts/kernel/military_cohort.gd",
	"res://scripts/kernel/game_state.gd",            # load, copy
	"res://scripts/kernel/military_roster.gd",       # enlist, transition, activate
	"res://scripts/kernel/military_reorganization.gd",
	"res://scripts/kernel/military_bootstrap.gd",
	"res://scripts/kernel/prisoner_disposition.gd",  # a release's promise
	"res://scripts/kernel/town_militia.gd",          # a stood-down militia's cohorts go
]
const FIELDS := "id|unit_code|source_province|source_population_field|identity|family_name|stage|initial|fit|wounded|captured_current|dead|released|person_id|civilian_promises|extra"


func _record() -> Dictionary:
	return {"id": "c1", "unit_code": "u", "source_province": "p", "source_population_field": "rural_population",
		"identity": "noble", "family_name": "Hale", "stage": "active", "initial": 5, "fit": 2, "wounded": 1,
		"captured_current": 1, "dead": 1, "released": 0}


func test_a_record_reads_back_as_saved() -> void:
	var plain := _record()
	assert_eq(MilitaryCohort.from_dict(plain).to_dict(), plain, "no optional key is added")
	var named := _record()
	named["person_id"] = "ser"
	named["civilian_promises"] = [{"count": 1, "until_day": 0, "reason": "oath"}]
	named["historical_identity"] = "unrecorded"
	assert_eq(MilitaryCohort.from_dict(named).to_dict(), named, "optional and other keys are kept")
	var blank := _record()
	blank["person_id"] = ""
	assert_eq(MilitaryCohort.from_dict(blank).to_dict(), blank, "a saved empty person keeps its key")
	assert_true(MilitaryCohort.from_dict(named).has_person())


func test_every_corpus_cohort_reads_back_as_saved() -> void:
	for name: String in Corpus.NAMES:
		var s := Corpus.build(name)
		var saved: Dictionary = s.to_dict()["military_cohorts"]
		assert_gt(saved.size(), 0, name)
		for id: String in saved:
			assert_eq(MilitaryCohort.from_dict(saved[id]).to_dict(), saved[id], "%s: %s" % [name, id])


func test_naming_and_promising_change_what_is_saved() -> void:
	var c := MilitaryCohort.from_dict(_record())
	c.person_id = "ser"
	assert_eq(c.to_dict().get("person_id"), "ser")
	c.person_id = ""
	assert_false(c.to_dict().has("person_id"), "an unnamed cohort saves no person")
	c.add_promise({"count": 1, "until_day": 9, "reason": "oath"})
	assert_eq(c.to_dict()["civilian_promises"].size(), 1)
	c.clear_promises()
	assert_false(c.to_dict().has("civilian_promises"))


func test_a_clone_and_a_state_copy_share_nothing() -> void:
	var named := _record()
	named["civilian_promises"] = [{"count": 1, "until_day": 0, "reason": "oath"}]
	named["historical_identity"] = {"rule": "unrecorded"}
	var c := MilitaryCohort.from_dict(named)
	var twin := c.clone()
	assert_eq(twin.to_dict(), c.to_dict())
	twin.fit += 1
	twin.civilian_promises[0]["count"] = 7
	twin.extra["historical_identity"]["rule"] = "changed"
	assert_eq(c.to_dict(), named, "the original is untouched")
	var s := Corpus.build("opening")
	var copy := s.copy()
	var id: String = s.military_cohorts.keys()[0]
	assert_false(is_same(copy.military_cohorts[id], s.military_cohorts[id]), "a state copy clones its cohorts")
	copy.military_cohorts[id].fit += 1
	assert_ne(copy.military_cohorts[id].fit, s.military_cohorts[id].fit)


## The map views key their caches on the table's hash, which sees a cohort
## replaced but not one edited in place: nothing edits a stored cohort.
func test_no_one_edits_a_stored_cohort_in_place() -> void:
	var in_place := RegEx.create_from_string(
		"military_cohorts(\\[[^\\]]+\\]|\\.[a-z_]+)\\.((" + FIELDS + ")\\s*(\\+|-)?=[^=]|(set_count|add_promise|clear_promises)\\()")
	var found: Array[String] = []
	for path: String in _scripts("res://scripts"):
		var lines := SourceCode.of(path).split("\n")
		for i: int in lines.size():
			if in_place.search(lines[i]) != null:
				found.append("%s:%d" % [path, i + 1])
	assert_eq(found, [] as Array[String], "a stored cohort is replaced by an edited clone")


func test_only_the_owners_write_cohorts() -> void:
	var writes := RegEx.create_from_string(
		"\\b([a-z_]+)\\.(" + FIELDS + ")\\s*(\\+|-)?=[^=]|\\b([a-z_]+)\\.(set_count|add_promise|clear_promises)\\(|\\b([a-z_]+)\\.extra\\[")
	var table := RegEx.create_from_string("military_cohorts(\\[[^\\]]+\\])?\\s*=[^=]|military_cohorts(\\[[^\\]]+\\])?\\.(erase|clear|merge|assign)\\(|StateTx\\.(put|drop|clear)\\([a-z_.]*military_cohorts")
	var typed := RegEx.create_from_string("(?:var|for)\\s+([a-z_]+)\\s*:\\s*MilitaryCohort\\b|var\\s+([a-z_]+)\\s*:=\\s*MilitaryCohort\\.")
	var found: Array[String] = []
	for path: String in _scripts("res://scripts"):
		if path in OWNERS:
			continue
		var text := SourceCode.of(path)
		var names := {}
		for m: RegExMatch in typed.search_all(text):
			names[m.get_string(1) if m.get_string(1) != "" else m.get_string(2)] = true
		var lines := text.split("\n")
		for i: int in lines.size():
			var line := lines[i]
			if table.search(line) != null:
				found.append("%s:%d" % [path, i + 1])
				continue
			var m := writes.search(line)
			if m == null:
				continue
			var receiver := ""
			for g: int in [1, 4, 6]:
				if m.get_string(g) != "":
					receiver = m.get_string(g)
			if names.has(receiver) or line.contains("military_cohorts["):
				found.append("%s:%d" % [path, i + 1])
	assert_eq(found, [] as Array[String], "cohorts are written only through their owners")


func _scripts(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f: String in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d: String in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(d)))
	return out
