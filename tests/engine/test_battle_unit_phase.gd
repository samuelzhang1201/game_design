extends GutTest
## A unit's battle phase for the view (spec 2026-12-03-battle-standoff-and-lanes-design.md §2):
## battle_standoff_days 2 (SuiteData.with_standoff), today = absolute day D.
const SuiteData := preload("res://tests/suite_data.gd")


func _phase(battle: Dictionary, code := "u1") -> String:
	var repo := SuiteData.with_standoff(SuiteData.repo())
	var state := GameState.new()
	state.tick = 3
	state.day = 10
	battle.merge({"id": 1, "att": ["u1", "u3"], "def": ["f1"], "town": "", "rounds": 0}, false)
	return BattlePresentation.unit_phase(repo, state, battle, code)


func _today() -> int:
	return Calendar.absolute_day(3, 10)


func test_a_unit_walking_to_its_line_is_forming() -> void:
	assert_eq(_phase({"standoff": true}), "forming")


func test_a_formed_unit_stands_off_for_its_days_then_fights_once_a_round_takes_it() -> void:
	var d := _today()
	# formed yesterday: clear from day D+1
	assert_eq(_phase({"standoff": true, "formed_day": {"u1": d - 1}}), "standoff")
	# formed 2 days ago: clear today, but no round fought yet
	assert_eq(_phase({"standoff": true, "formed_day": {"u1": d - 2}}), "standoff")
	var round := {"kind": "round", "battle_id": 1, "att": ["u1"], "def": ["f1"]}
	assert_eq(_phase({"standoff": true, "formed_day": {"u1": d - 2}, "rounds": 1, "report_events": [round]}), "fight")
	assert_eq(_phase({"standoff": true, "formed_day": {"u1": d - 2, "f1": d - 2}, "rounds": 1, "report_events": [round]}, "f1"), "fight")


func test_a_reinforcement_clear_of_its_stand_off_waits_for_a_round_that_takes_it() -> void:
	var d := _today()
	var events := [{"kind": "start", "battle_id": 1}, {"kind": "round", "battle_id": 1, "att": ["u1"], "def": ["f1"]}]
	var battle := {"standoff": true, "formed_day": {"u1": d - 9, "u3": d - 2}, "rounds": 1, "report_events": events}
	assert_eq(_phase(battle, "u3"), "standoff", "the rounds so far were fought without it")
	events.append({"kind": "round", "battle_id": 1, "att": ["u1", "u3"], "def": ["f1"]})
	assert_eq(_phase(battle, "u3"), "fight")
	# still inside its own stand-off: never fighting, whatever the battle has done
	battle["formed_day"]["u3"] = d - 1
	assert_eq(_phase(battle, "u3"), "standoff")


func test_an_old_save_or_a_town_battle_fights_once_a_round_is_fought() -> void:
	# fought with no stand-off flag (an older save) and no round in its journal: fighting
	assert_eq(_phase({"rounds": 2}), "fight")
	# a town battle has no stand-off: its first round makes it a fight
	assert_eq(_phase({"town": "b1"}), "standoff")
	assert_eq(_phase({"town": "b1", "rounds": 1}), "fight")


func test_no_battle_is_no_fight() -> void:
	assert_ne(BattlePresentation.unit_phase(SuiteData.repo(), GameState.new(), {}, "u1"), "fight")
