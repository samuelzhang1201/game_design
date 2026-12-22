extends GutTest
## UnitRoster: the typed roster reads and writes the same saved
## record, copies apart, and is written only through its own methods.

const SourceCode := preload("res://tests/source_code.gd")
const Corpus := preload("res://tests/state_corpus.gd")

## The files that may add or drop a roster in the table.
const TABLE_OWNERS: Array[String] = [
	"res://scripts/kernel/game_state.gd",            # load, copy
	"res://scripts/kernel/military_roster.gd",       # enlist
	"res://scripts/kernel/military_reorganization.gd",
	"res://scripts/kernel/military_bootstrap.gd",
	"res://scripts/kernel/town_militia.gd",          # a stood-down militia's roster goes
]
const FIELDS := "commander_id|cohort_ids|commander_cohort_id|living_cap_men|appointments|vacancy_reason|extra"


func _record() -> Dictionary:
	return {"commander_id": "ser", "cohort_ids": ["a", "b"], "commander_cohort_id": "a",
		"living_cap_men": 1000, "appointments": [{"day": 1, "from": "", "to": "ser", "reason": "r"}]}


func test_a_record_reads_back_as_saved() -> void:
	var full := _record()
	assert_eq(UnitRoster.from_dict(full).to_dict(), full)
	var bare := {"commander_id": "", "cohort_ids": []}
	assert_eq(UnitRoster.from_dict(bare).to_dict(), bare, "no optional key is added")
	var other := _record()
	other["vacancy_reason"] = "waiting"
	other["legacy_note"] = {"kept": true}
	assert_eq(UnitRoster.from_dict(other).to_dict(), other, "optional and other keys are kept")


func test_every_corpus_roster_reads_back_as_saved() -> void:
	for name: String in Corpus.NAMES:
		var saved: Dictionary = Corpus.build(name).to_dict()["military_rosters"]
		assert_gt(saved.size(), 0, name)
		for code: String in saved:
			assert_eq(UnitRoster.from_dict(saved[code]).to_dict(), saved[code], "%s: %s" % [name, code])


func test_the_write_methods_save_what_they_did() -> void:
	var r := UnitRoster.new()
	r.add_cohort("a")
	r.set_living_cap(500)
	assert_eq(r.to_dict(), {"commander_id": "", "cohort_ids": ["a"], "living_cap_men": 500})
	r.appoint(3, "ser", "a", "chosen")
	assert_eq(r.to_dict()["appointments"], [{"day": 3, "from": "", "to": "ser", "reason": "chosen"}])
	assert_eq(r.to_dict()["commander_cohort_id"], "a")
	r.vacate("split")
	assert_eq(r.to_dict(), {"commander_id": "", "cohort_ids": [], "commander_cohort_id": "",
		"living_cap_men": 500, "appointments": [], "vacancy_reason": "split"})
	r.clear_vacancy()
	assert_false(r.to_dict().has("vacancy_reason"))
	# a message is kept whole, and a copy does not share it
	r.vacate(Msg.make("army.personnel.awaiting_noble"))
	var copy := UnitRoster.from_dict(r.to_dict())
	assert_eq(copy.vacancy_reason, Msg.make("army.personnel.awaiting_noble"))
	r.vacancy_reason["params"]["x"] = 1
	assert_eq(copy.vacancy_reason, Msg.make("army.personnel.awaiting_noble"), "the copy holds its own message")
	r.clear_vacancy()
	var before := r.revision
	var table := {"u": r}
	var key := UnitRoster.revision_of(table)
	r.remove_cohort("a")
	assert_gt(r.revision, before, "the roster's change key sees every write")
	assert_ne(UnitRoster.revision_of(table), key, "and so does its table's")


func test_a_clone_and_a_state_copy_share_nothing() -> void:
	var r := UnitRoster.from_dict(_record())
	var twin := r.clone()
	twin.add_cohort("c")
	twin.appointments[0]["reason"] = "changed"
	assert_eq(r.to_dict(), _record(), "the original is untouched")
	var s := Corpus.build("opening")
	var copy := s.copy()
	var code: String = s.military_rosters.keys()[0]
	assert_false(is_same(copy.military_rosters[code], s.military_rosters[code]), "a state copy clones its rosters")


func test_unknown_units_read_as_empty() -> void:
	var s := Corpus.build("opening")
	assert_eq(UnitRoster.commander_of(s, "no such unit"), "")
	assert_eq(UnitRoster.cohort_ids_of(s, "no such unit"), [])


func test_rosters_are_written_only_through_their_methods() -> void:
	var field := RegEx.create_from_string("\\b([a-z_]+)\\.(" + FIELDS + ")\\s*(\\+|-)?=[^=]|\\b([a-z_]+)\\.(cohort_ids|appointments|extra)(\\.(append|erase|clear|push_back|remove_at|insert|sort)\\(|\\[[^\\]]+\\]\\s*=[^=])")
	var chained := RegEx.create_from_string("military_rosters(\\[[^\\]]+\\]|\\.[a-z_]+)\\.((" + FIELDS + ")\\s*(\\+|-)?=[^=]|(cohort_ids|appointments)\\.(append|erase|clear)\\()")
	var table := RegEx.create_from_string("military_rosters(\\[[^\\]]+\\])?\\s*=[^=]|military_rosters\\.(erase|clear|merge|assign)\\(|StateTx\\.(put|drop|clear)\\([a-z_.]*military_rosters")
	var typed := RegEx.create_from_string("(?:var|for)\\s+([a-z_]+)\\s*:\\s*UnitRoster\\b|var\\s+([a-z_]+)\\s*:=\\s*(?:UnitRoster\\.|[a-z_.]*military_rosters\\[[^\\]]+\\]\\.clone)")
	var found: Array[String] = []
	for path: String in _scripts("res://scripts"):
		if path == "res://scripts/kernel/unit_roster.gd":
			continue
		var text := SourceCode.of(path)
		var names := {}
		for m: RegExMatch in typed.search_all(text):
			names[m.get_string(1) if m.get_string(1) != "" else m.get_string(2)] = true
		var lines := text.split("\n")
		for i: int in lines.size():
			var line := lines[i]
			var hit := chained.search(line) != null
			if table.search(line) != null and not path in TABLE_OWNERS:
				hit = true
			var m := field.search(line)
			if m != null and names.has(m.get_string(1) if m.get_string(1) != "" else m.get_string(4)):
				hit = true
			if hit:
				found.append("%s:%d" % [path, i + 1])
	assert_eq(found, [] as Array[String], "rosters change only through UnitRoster's methods")


func _scripts(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f: String in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d: String in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(d)))
	return out
