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
	assert_eq(repo.summons_answers.size(), 5)
	assert_eq(repo.summons_answers[0], {"min_score": 20, "answer": "all", "delay_days": 0, "men_permille": 1000})
	assert_eq(repo.summons_answers[4], {"min_score": -100, "answer": "refuse", "delay_days": 0, "men_permille": 0})
	assert_eq(repo.bal("house_free_days"), 40.0)
	assert_eq(repo.bal("summons_shield_permille"), 1500.0)
	assert_eq(repo.bal("recruit_house_min_regard"), 0.0)
	assert_eq(int(repo.noble_quality["commoner"]["wage_per_1000_per_month"]), 125)
	assert_eq(int(repo.noble_quality["noble"]["wage_per_1000_per_month"]), 625)
