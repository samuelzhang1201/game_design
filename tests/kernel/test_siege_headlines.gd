extends GutTest
## The news bar's siege lines (SiegeSystem.headlines): one message for each turn of an enemy's siege, told of
## the raider realm or of the rebels, and the capital's said last, which the bar shows first.

const SuiteData := preload("res://tests/suite_data.gd")

const EVENTS: Array[String] = ["siege_begin", "siege_repulsed", "siege_lifted", "siege_fallen", "siege_liberated"]

var repo: DataRepository
var s: GameState
var capital := ""
var town := ""


func before_each() -> void:
	repo = SuiteData.repo()
	s = SuiteData.campaign(repo, 7)
	capital = repo.capital_of(repo.resolve_realm("player_realm")).code
	town = TownStores.realm_towns(repo, s).filter(func(code: String) -> bool: return code != capital)[0]


func __event(kind: String, at: String, host := "H1") -> Dictionary:
	return {"kind": kind, "host": host, "town": at, "day": 40}


func __words(events: Array) -> Array:
	return Words.each(repo, s, SiegeSystem.headlines(repo, s, events))


func test_one_line_for_each_turn_of_a_siege() -> void:
	var raider := String(repo.realm_vars()["raider_realm"])
	var lines := __words(EVENTS.map(func(kind: String) -> Dictionary: return __event(kind, town)))
	assert_eq(lines.size(), EVENTS.size())
	for line: String in lines:
		assert_string_contains(line, repo.burg_label(town))
		assert_false("{" in line or "news." in line, line)
	assert_string_contains(lines[0], raider)


func test_the_quiet_day_and_the_crowns_own_sieges_make_none() -> void:
	assert_eq(__words([__event("siege_day", town), __event("siege_ours_begin", town), {"kind": "end"},
		{"type": "host_mode", "host": "H1", "mode": "SIEGE"}]), [])


func test_the_capital_is_read_first() -> void:
	var lines := SiegeSystem.headlines(repo, s, [__event("siege_begin", capital), __event("siege_fallen", town)])
	assert_eq(lines.map(func(m: Dictionary) -> String: return m["key"]), ["news.siege.fallen", "news.siege.begin_capital"])


func test_the_rebels_are_called_so() -> void:
	FactionSystem.found(repo, s, "half_brother", "conspiracy", 70, ["char_lady_corina"])
	assert_true(Revolts.open(repo, s, "half_brother"))
	var raider := String(repo.realm_vars()["raider_realm"])
	for at: String in [town, capital]:
		for line: String in __words(EVENTS.map(func(kind: String) -> Dictionary: return __event(kind, at, s.revolt.host))):
			assert_false(raider in line or "news." in line, line)


## From the kernel's day to the bar's lines.
func test_a_days_sieges_reach_the_bar() -> void:
	var out := DayReply.new()
	out.sieges = [__event("siege_begin", capital)]
	assert_eq(DayNews.lines(repo, s, out)[-1]["key"], "news.siege.begin_capital")
