extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")

const RunDir := preload("res://tests/run_dir.gd")
var data: DataRepository

func before_each() -> void:
	data = SuiteData.repo()

## A played state hashes the same after a save and a load — including a
## pending action_request in recent_outcomes whose params carry an
## int (a LAW_SET's {"value": 7}): without
## to_dict()'s normalisation, JSON's int->float round trip would make the loaded
## state's canonical JSON diverge from the in-memory state's.
func test_save_load_round_trip_hash_equal() -> void:
	var engine := TickEngine.new(data)
	var s := SuiteData.campaign(data, 42)
	engine.advance(s)
	engine.actions.execute(ActionRequest.make("LAW_SET", {"law": "church_policy", "value": "tithe"}), s)
	engine.actions.execute(ActionRequest.make("LAW_SET", {"law": "tax_rate", "value": 7}), s)
	assert_true(__turn_a_manor(s), "a manor set to other work")
	var path := RunDir.dir("save_load").path_join("test_save.json")
	assert_true(SaveLoad.save_game(s, path))
	var loaded := SaveLoad.load_game(path)
	assert_not_null(loaded)
	assert_eq(SaveLoad.state_hash(loaded), SaveLoad.state_hash(s))

func __turn_a_manor(s: GameState) -> bool:
	for cell: int in data.cells:
		for focus: String in data.manor_focus:
			if ManorFocus.set_focus(data, s, cell, focus, Msg.legacy("turned")):
				return true
	return false

## Saves are versioned (GameState.SAVE_VERSION): the current version round
## trips, a save from a NEWER build is refused (null) rather than half-loaded,
## and a pre-versioning save (no field) still loads as version 1.
func test_save_version_written_and_newer_save_refused() -> void:
	var s := SuiteData.campaign(data, 42)
	var d := s.to_dict()
	assert_eq(int(d["version"]), GameState.SAVE_VERSION)
	var unversioned := d.duplicate(true)
	unversioned.erase("version")
	assert_not_null(GameState.from_dict(unversioned),
		"a pre-versioning save must still load")
	var newer := d.duplicate(true)
	newer["version"] = GameState.SAVE_VERSION + 1
	assert_null(GameState.from_dict(newer),
		"a save from a newer build must be refused, not half-loaded")


## A save before version 12 holds its army group, development and record lines
## as English sentences: they load as Msg.legacy, shown as written (I18N.md §7);
## a message already there is kept.
func test_an_older_save_s_step_19a_sentences_load_as_legacy() -> void:
	var d := SuiteData.campaign(data, 42).to_dict()
	d["version"] = 11
	var kept := Msg.make("development.reason.untended")
	d["army_group_log"] = [{"tick": 1, "day": 1, "group": "1", "change": "formed", "codes": "", "reason": "formed by the crown"}]
	d["development_log"] = [{"axis": "renaissance", "realm": "x", "delta": 1, "reason": "a school", "from_tier": 0, "to_tier": 0, "tick": 1},
		{"axis": "chivalry", "realm": "x", "delta": -1, "reason": kept, "from_tier": 0, "to_tier": 0, "tick": 1}]
	d["records"] = {"char_x": ["Caught skimming the war workshops, spring of year 1 (5 gold)"]}
	var s := GameState.from_dict(d)
	assert_eq(s.army_group_log[0].reason, Msg.legacy("formed by the crown"))
	assert_eq(s.development_log[0].reason, Msg.legacy("a school"))
	assert_eq(s.development_log[1].reason, kept)
	assert_eq(s.records["char_x"][0], Msg.legacy("Caught skimming the war workshops, spring of year 1 (5 gold)"))
	assert_eq(Words.text(data, s, s.records["char_x"][0]), "Caught skimming the war workshops, spring of year 1 (5 gold)")


## A save before version 13 said by a flag of the story who was held: each becomes the mark on the
## person, and the preacher, who was in a cell, is not found about the court.
func test_an_older_save_s_prisoners_are_marked() -> void:
	var s := SuiteData.campaign(data, 42)
	EventEffects.apply("leave_court:char_chancellor:the knife", s, data)
	EventState.edit_of(s).flags.append_array(["c0_cassian_held", "chancellor_held", "aymer_held", "c0_charter"])
	var d := s.to_dict()
	d["version"] = 12
	var read := GameState.from_dict(d)
	assert_eq(read.event_state.flags, ["c0_charter"])
	for who: String in GameState.HELD_BY_FLAG.values():
		assert_eq((read.characters[who] as Character).is_held(), who != "char_duke_tomas", who)
	for who: String in ["char_prophet_cassian", "char_chancellor", "char_aymer"]:
		assert_eq(FactionSystem.at_court(read, who), who == "char_aymer", who)
	assert_eq(SaveLoad.state_hash(GameState.from_dict(read.to_dict())), SaveLoad.state_hash(read))


## A record line is a message with whole-number params (the year, the gold):
## after a save and a load, through JSON that hands every number back as a
## float, the state hashes the same (invariant 7).
func test_a_record_message_round_trips_bit_exact() -> void:
	var d := SuiteData.campaign(data, 42).to_dict()
	d["records"] = {"char_x": [Msg.make("record.caught_skimming", {"flow": "workshop", "season": "spring", "year": 1, "gold": 5})]}
	var s := GameState.from_dict(d)
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(SaveLoad.state_hash(back), SaveLoad.state_hash(s))
	assert_eq(back.records["char_x"][0], s.records["char_x"][0])


func test_roster_and_seats_round_trip() -> void:
	var repo := SuiteData.repo()
	var s := SuiteData.campaign(repo, 11)
	var path := RunDir.dir("save_load").path_join("test_roster_round_trip.json")
	assert_true(SaveLoad.save_game(s, path))
	var back := SaveLoad.load_game(path)
	assert_not_null(back)
	assert_eq(SaveLoad.state_hash(back), SaveLoad.state_hash(s))
	assert_eq(StateRecord.save_table(back.army_roster), StateRecord.save_table(s.army_roster))
	assert_eq(back.town_seat, s.town_seat)


func test_a_save_from_before_the_split_is_refused() -> void:
	var repo := SuiteData.repo()
	var d := SuiteData.campaign(repo, 11).to_dict()
	d["version"] = GameState.MIN_SAVE_VERSION - 1
	var path := RunDir.dir("save_load").path_join("test_old_save.json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()
	assert_null(SaveLoad.load_game(path))
	assert_eq(SaveLoad.last_error, "outdated")
