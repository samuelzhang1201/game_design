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
