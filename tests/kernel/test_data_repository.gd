extends GutTest

func test_loads_real_data_dir() -> void:
	var repo := DataRepository.load_all("res://data")
	assert_not_null(repo)
	assert_eq(repo.bal("start_treasury"), 500.0)
	assert_true(repo.traits.has("venal"))
	assert_true(repo.seats.has("chancellor"))
	assert_true(repo.actions.has("COUNCIL_CONSULT"))

func test_malformed_row_fails_loud_with_location() -> void:
	var rows := DataCsv.parse_csv("res://tests/fixtures/bad_balance.csv", ["key", "value"])
	assert_eq(rows, [])
	assert_string_contains(DataRepository.last_error, "bad_balance.csv")
	assert_string_contains(DataRepository.last_error, "row 3")

## Regression: founding_council.csv is a live-data file (not a genuinely-absent
## optional one), so a truncated row must fail load_all loudly instead of
## silently loading a partial/malformed founding council. Fixture dir has a
## valid balance/traits/seats/court_additions set and a founding_council.csv
## whose only data row is missing the "seat" column.
func test_founding_council_truncated_row_fails_loud() -> void:
	var repo := DataRepository.load_all("res://tests/fixtures/bad_founding")
	assert_null(repo)
	assert_string_contains(DataRepository.last_error, "founding_council.csv")
	assert_string_contains(DataRepository.last_error, "row 2")

func test_house_service_data() -> void:
	var repo := DataRepository.load_all("res://data")
	var answers: Array = repo.summons_answers.map(func(a: SummonsAnswer) -> Dictionary:
		return {"min_score": a.min_score, "answer": a.answer, "delay_days": a.delay_days, "men_permille": a.men_permille})
	assert_eq(answers, [
		{"min_score": 20, "answer": "all", "delay_days": 0, "men_permille": 1000},
		{"min_score": 0, "answer": "all_late", "delay_days": 15, "men_permille": 1000},
		{"min_score": -25, "answer": "half", "delay_days": 0, "men_permille": 500},
		{"min_score": -60, "answer": "money", "delay_days": 0, "men_permille": 0},
		{"min_score": -100, "answer": "refuse", "delay_days": 0, "men_permille": 0}])
	var values := {"house_free_days": 40, "army_pay_home_permille": 200, "house_memory_kept_late": -3,
		"house_memory_unpaid": -8, "house_memory_sent_early": 5, "summons_enemy_realm": 20,
		"summons_enemy_house": 20, "summons_owed": -20, "summons_cooldown_days": 90,
		"summons_shield_permille": 1500, "summons_counter_days": 30, "summons_counter_gold_max": 20,
		"summons_counter_manor_max": 30, "house_engage_odds_permille": 600, "army_morale_unpaid_mark": -15,
		"army_unpaid_desert_months": 2, "army_unpaid_leave_months": 3, "steward_treasury_warn_months": 3,
		"house_sell_keep_regard": 50, "house_sell_keep_dues_months": 12, "recruit_house_min_regard": 0}
	for key: String in values:
		assert_eq(repo.bal(key), float(values[key]), key)
	assert_eq(int(repo.noble_quality["commoner"]["wage_per_1000_per_month"]), 125)
	assert_eq(int(repo.noble_quality["noble"]["wage_per_1000_per_month"]), 625)
