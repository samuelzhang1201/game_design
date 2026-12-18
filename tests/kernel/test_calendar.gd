extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## A tick is a month of 30 days, twelve a year, three a season.

func test_first_day_of_campaign() -> void:
	assert_eq(Calendar.DAYS_PER_TICK, 30)
	assert_eq(Calendar.TICKS_PER_YEAR, 12)
	assert_eq(Calendar.absolute_day(1, 1), 1)
	assert_eq(Words.text(null, null, Calendar.date(1, 1)), "Spring 1, Year 1")

func test_season_blocks_are_three_ticks() -> void:
	assert_eq(Calendar.season_name(3), "Spring")   # days 61..90
	assert_eq(Calendar.season_name(4), "Summer")   # day 91
	assert_eq(Calendar.season_name(7), "Autumn")
	assert_eq(Calendar.season_name(10), "Winter")

func test_year_boundary() -> void:
	assert_eq(Words.text(null, null, Calendar.date(12, 30)), "Winter 90, Year 1")
	assert_eq(Words.text(null, null, Calendar.date(13, 1)), "Spring 1, Year 2")

func test_day_within_tick_advances() -> void:
	# tick 2 covers days 31..60 of spring
	assert_eq(Calendar.day_of_season(2, 1), 31)
	assert_eq(Calendar.day_of_season(2, 30), 60)

## The steward's report is titled by its month: the season plus the month's
## place in it, Roman numerals (letter.title.monthly).
func test_a_months_place_in_its_season() -> void:
	assert_eq([1, 2, 3, 4, 13].map(func(t: int) -> int: return Calendar.month_ordinal_in_season(t)), [1, 2, 3, 1, 1])


func test_date_of_day_names_an_absolute_day() -> void:
	assert_eq(Words.text(null, null, Calendar.date_of_day(1)), "Spring 1, Year 1")
	assert_eq(Calendar.date_of_day(31), Calendar.date(2, 1))
	assert_eq(Words.text(null, null, Calendar.date_of_day(361)), "Spring 1, Year 2")
