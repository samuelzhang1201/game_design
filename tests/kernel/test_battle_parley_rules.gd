extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")

func test_the_duel_data_loads() -> void:
	var repo := SuiteData.loaded()
	assert_eq(repo.duel_fates.map(func(r): return r.fate), ["unhorsed", "wounded", "captured", "killed"])
	assert_eq(repo.duel_fates.map(func(r): return r.weight), [400, 350, 150, 100])
	assert_eq(String(repo.commanders["char_duke_tomas"]["story_cast"]), "1")
	assert_eq(String(repo.commanders["char_raider_alaric_blackreed"]["story_cast"]), "0")
	var want := {"parley_min_fit_men": 500, "parley_cooldown_days": 10,
		"duel_odds_base_permille": 500, "duel_odds_per_martial_permille": 25,
		"duel_odds_per_boldness_permille": 2, "duel_odds_per_health_permille": 2,
		"duel_odds_min_permille": 100, "duel_odds_max_permille": 900,
		"duel_odds_word_margin_permille": 100, "duel_call_odds_permille": 450,
		"duel_call_spirit": 100, "duel_accept_odds_permille": 350, "council_bold_min": 60,
		"duel_win_morale": 10, "duel_win_prestige": 8, "duel_refuse_morale": 5,
		"duel_refuse_legitimacy": 1, "duel_refuse_legitimacy_per_tier": 1,
		"duel_refuse_bold_opinion": 3, "duel_sent_to_lose_permille": 300,
		"duel_sent_to_lose_opinion": 10, "duel_chosen_proud_opinion": 3,
		"duel_passed_over_opinion": 2, "map3d_duel_show_s": 15}
	for k: String in want:
		assert_eq(int(repo.bal(k)), want[k], k)
	assert_gt(repo.bal("map3d_parley_camera_m"), 0.0)

const Scenario := preload("res://tests/fixtures/battle_scenario.gd")


func _char(martial: int, bold: int, health: int = 50) -> Character:
	var c := Character.new()
	c.skills["sk_martial"] = martial
	c.attributes["boldness"] = bold
	c.attributes["health"] = health
	return c


## A formed contact battle with a named commander on each side.
func _battle() -> Dictionary:
	var repo := SuiteData.with_standoff(SuiteData.loaded())
	var s := Scenario.contact(repo, 10)
	BattleContacts.detect_contacts(repo, s)
	var b: Battle = s.battles[0]
	var formed := {}
	for side: String in ["att", "def"]:
		for code: String in b.side(side).units:
			formed[code] = s.absolute_day()
	b.ground.formed_day = formed
	return {"repo": repo, "state": s, "battle": b}


func test_odds_follow_skill_boldness_health_and_are_held() -> void:
	var repo := SuiteData.loaded()
	assert_eq(BattleParley.odds_permille(repo, _char(12, 70), _char(8, 50)), 640)
	assert_eq(BattleParley.odds_permille(repo, _char(20, 50), _char(0, 50)), 900)
	assert_eq(BattleParley.odds_permille(repo, _char(0, 50), _char(20, 50)), 100)


func test_champions_are_the_side_commanders_never_the_king() -> void:
	var f := _battle()
	var crown := BattleParley.crown_side(f.state, f.battle)
	var foe := "def" if crown == "att" else "att"
	var mine := BattleParley.champions(f.repo, f.state, f.battle, crown)
	assert_true(mine.has(UnitRoster.commander_of(f.state, f.battle.side(crown).units[0])))
	var royal: String = f.battle.side(foe).units[0]
	var man := UnitRoster.commander_of(f.state, royal)
	assert_true(BattleParley.champions(f.repo, f.state, f.battle, foe).has(man))
	Units.row(f.repo, royal, f.state)["is_royal"] = "1"
	assert_eq(String(Units.row(f.repo, royal, f.state).get("is_royal")), "1")
	assert_false(BattleParley.champions(f.repo, f.state, f.battle, foe).has(man))


func test_no_champion_no_call() -> void:
	var f := _battle()
	var crown := BattleParley.crown_side(f.state, f.battle)
	var foe := "def" if crown == "att" else "att"
	for code: String in f.battle.side(foe).units:
		UnitRoster.edit_of(f.state, code).vacate(Msg.make("test"))
	f.repo.balance["parley_min_fit_men"] = 0
	assert_eq(BattleParley.champions(f.repo, f.state, f.battle, foe), [])
	assert_eq(BattleParley.calls(f.repo, f.state, f.battle, crown), "")
	assert_false(BattleParley.champions(f.repo, f.state, f.battle, crown).is_empty())
	assert_true(BattleParley.due(f.repo, f.state, f.battle))


func test_a_bold_man_calls_a_cautious_one_does_not() -> void:
	var f := _battle()
	var foe_side := "def" if BattleParley.crown_side(f.state, f.battle) == "att" else "att"
	var man := BattleParley.champions(f.repo, f.state, f.battle, foe_side)[0]
	var c: Character = f.state.characters[man]
	c.skills["sk_martial"] = 20
	c.attributes["boldness"] = 90
	c.attributes["temper"] = 90
	assert_eq(BattleParley.calls(f.repo, f.state, f.battle, foe_side), man)
	c.attributes["boldness"] = 10
	c.attributes["temper"] = 10
	assert_eq(BattleParley.calls(f.repo, f.state, f.battle, foe_side), "")


func test_no_enemy_call_in_its_cooldown() -> void:
	var f := _battle()
	var foe_side := "def" if BattleParley.crown_side(f.state, f.battle) == "att" else "att"
	var man := BattleParley.champions(f.repo, f.state, f.battle, foe_side)[0]
	var c: Character = f.state.characters[man]
	c.skills["sk_martial"] = 20
	c.attributes["boldness"] = 90
	c.attributes["temper"] = 90
	var host := "host_test"
	Regiment.edit_of(f.state, f.battle.side(foe_side).units[0]).host = host
	f.state.ai_hosts[host] = HostMind.from_dict({})
	f.state.ai_hosts[host].parley_after_day = f.state.absolute_day() + 5
	assert_eq(BattleParley.calls(f.repo, f.state, f.battle, foe_side), "")
	f.state.ai_hosts[host].parley_after_day = f.state.absolute_day()
	assert_eq(BattleParley.calls(f.repo, f.state, f.battle, foe_side), man)


func test_due_only_once_formed_large_field_and_unfought() -> void:
	var f := _battle()
	assert_true(BattleParley.due(f.repo, f.state, f.battle))
	var b: Battle = f.battle
	b.rounds = 1
	assert_false(BattleParley.due(f.repo, f.state, b))
	b.rounds = 0
	b.town = "x"
	assert_false(BattleParley.due(f.repo, f.state, b))
	b.town = ""
	b.talk.rites = {"token": "held"}
	assert_false(BattleParley.due(f.repo, f.state, b))
	b.talk.rites = {}
	b.flight.routed_side = "att"
	assert_false(BattleParley.due(f.repo, f.state, b))
	b.flight.routed_side = ""
	var formed: Dictionary = b.ground.formed_day
	b.ground.formed_day = {}
	assert_false(BattleParley.due(f.repo, f.state, b))
	b.ground.formed_day = formed
	f.repo.balance["parley_min_fit_men"] = 10000000
	assert_false(BattleParley.due(f.repo, f.state, b))
	f.repo.balance["parley_min_fit_men"] = 500
	f.repo.balance["battle_standoff_days"] = 0
	assert_false(BattleParley.due(f.repo, f.state, b))


func test_present_near_any_own_unit_not_the_battle_place() -> void:
	var f := _battle()
	var crown := BattleParley.crown_side(f.state, f.battle)
	var at := Units.at_m(f.repo, f.state, f.battle.side(crown).units[0])
	var radius := int(f.repo.bal("king_battle_reach_m"))
	f.battle.spot.place_x_m = at.x + 50000
	f.state.king_state["x_m"] = at.x + radius - 100
	f.state.king_state["y_m"] = at.y
	assert_true(KingSystem.attends(f.repo, f.state, f.battle))
	f.state.king_state["x_m"] = at.x + radius + 100
	assert_false(KingSystem.attends(f.repo, f.state, f.battle))
