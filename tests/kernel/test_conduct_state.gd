extends GutTest
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const SuiteData := preload("res://tests/suite_data.gd")
## The saved state of foraging and desertion: three maps on GameState.

var repo: DataRepository
var s: GameState

func before_each() -> void:
	repo = SuiteData.repo()
	s = SuiteData.campaign(repo, 42)

func test_new_maps_round_trip() -> void:
	var prov: String = String(repo.provinces.keys()[0])
	var realm := repo.resolve_realm("player_realm")
	var code: String = String(s.regiments.keys()[0])
	s.forage_stripped[prov] = 250
	s.grievance[realm] = 7
	s.conduct_marks["mark_a"] = 11
	Regiment.edit_of(s, code).provisions_part().forage = "law"
	Regiment.edit_of(s, code).provisions_part().forage_days = 4
	assert_false(Personnel.move(repo, s, code, "fit", "released", 12).has("error"))
	Regiment.edit_of(s, code).desertion_part().desert_rem = 3
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(back.forage_stripped, {prov: 250})
	assert_eq(back.grievance, {realm: 7})
	assert_eq(back.conduct_marks, {"mark_a": 11})
	assert_eq(back.regiments[code].provisions_read().forage, "law")
	assert_eq(back.regiments[code].provisions_read().forage_days, 4)
	assert_eq(Personnel.count(back, code, "released"), 12)
	assert_eq(back.regiments[code].desertion_read().desert_rem, 3)
	assert_eq(typeof(back.forage_stripped[prov]), TYPE_INT)

func test_old_save_loads_empty() -> void:
	var d := s.to_dict()
	d.erase("forage_stripped")
	d.erase("grievance")
	d.erase("conduct_marks")
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(d)))
	assert_true(back.forage_stripped.is_empty())
	assert_true(back.grievance.is_empty())
	assert_true(back.conduct_marks.is_empty())
	assert_eq(back.regiments.keys(), s.regiments.keys())
