extends GutTest
## Which news of the army writes a letter of its own, which is gathered, and what a letter offers.

const SuiteData := preload("res://tests/suite_data.gd")

var repo: DataRepository
var s: GameState
var codes: Array
var towns: Array


func before_each() -> void:
	repo = SuiteData.repo()
	s = SuiteData.campaign(repo, 42)
	s.missives.clear()
	codes = s.regiments.keys().filter(func(c: String) -> bool: return String(Units.row(repo, c, s).get("is_naval", "0")) != "1")
	codes = codes.filter(func(c: String) -> bool: return HouseLevies.is_kings(repo, s, c))
	codes.sort()
	towns = TownStores.realm_towns(repo, s)


func _event(type: String, regiment := 0, town := 0) -> Dictionary:
	return {"type": type, "regiment": codes[regiment], "town": towns[town], "days": 3, "depot": towns[0],
		"by": repo.kingdoms.keys()[0], "province": repo.provinces.keys()[0], "kingdom": repo.kingdoms.keys()[0]}


func _titles() -> Array:
	return s.missives.map(func(m: Dictionary) -> String: return Words.text(repo, s, m["title"]))


func _label(regiment: int) -> String:
	return String(Units.row(repo, codes[regiment], s)["label"])


func _town(i: int) -> String:
	return String(repo.burgs[towns[i]]["label"])


func _province() -> String:
	return String(repo.provinces.values()[0]["label"])


func _wait(days: int) -> void:
	var before := s.absolute_day() - 1 + days
	@warning_ignore("integer_division")  # whole months
	s.tick = before / Calendar.DAYS_PER_TICK + 1
	s.day = before % Calendar.DAYS_PER_TICK + 1


func test_a_week_of_news_is_one_letter_that_grows() -> void:
	ArmyLetters.file(repo, s, [_event("town_low", 0, 0)])
	var id := int(s.missives[0]["id"])
	MissiveLog.mark_read(s, id)
	_wait(int(repo.bal("army_letter_days")) - 1)
	ArmyLetters.file(repo, s, [_event("low", 1, 0)])
	assert_eq(_titles(), ["Supplies: %s and %s" % [_town(0), _label(1)]])
	var letter := MissiveLog.find(s, id)
	assert_eq((letter["facts"] as Array).size(), 2)
	assert_false(bool(letter["read"]), "what was added has not been read")
	assert_string_starts_with(Words.text(repo, s, letter["facts"][1]["label"]),
		Words.text(repo, s, Calendar.date_of_day(s.absolute_day())))
	_wait(1)
	ArmyLetters.file(repo, s, [_event("low", 2, 0)])
	assert_eq(s.missives.size(), 2, "the week is over")


func test_hunger_and_a_cut_road_each_write_at_once() -> void:
	ArmyLetters.file(repo, s, [_event("low", 0), _event("empty", 1), _event("empty", 2), _event("cut", 3)])
	assert_eq(_titles(), ["Out of supplies: %s and %s" % [_label(1), _label(2)], "Supply road cut: %s" % _label(3),
		"Supplies: %s" % _label(0)])
	ArmyLetters.file(repo, s, [_event("low", 4)])
	assert_eq(s.missives.size(), 3)
	assert_eq(_titles()[2], "Supplies: %s and %s" % [_label(0), _label(4)], "only the gathered letter grows")


func test_deserters_and_plunder_gather_apart_from_supplies() -> void:
	ArmyLetters.file(repo, s, [_event("low", 0), _event("deserting", 1), _event("forage_unlawful", 2)])
	assert_eq(_titles(), ["Desertion: %s" % _label(1), "Plunder: %s" % _label(2), "Supplies: %s" % _label(0)])
	_wait(1)
	ArmyLetters.file(repo, s, [_event("deserting", 3), _event("stripped_bare", 2)])
	assert_eq(_titles(), ["Desertion: %s and %s" % [_label(1), _label(3)],
		"Plunder: %s and %s" % [_label(2), _province()], "Supplies: %s" % _label(0)])
	assert_eq(s.missives.map(func(m: Dictionary) -> int: return m["facts"].size()), [2, 2, 1])
	assert_eq(String(s.missives[0]["column"]), "credible", "the Marshal's word, not a count")
	assert_eq(MissiveLog.actions_of(repo, s, s.missives[0]), [], "a supply order is no answer to deserters")


func test_mass_desertion_and_havoc_write_at_once() -> void:
	ArmyLetters.file(repo, s, [_event("deserting", 0), _event("forage_havoc", 1)])
	_wait(1)
	ArmyLetters.file(repo, s, [_event("deserting_big", 0)])
	assert_eq(_titles(), ["Havoc: %s" % _province(), "Desertion: %s" % _label(0), "Mass desertion: %s" % _label(0)])
	var target := MissiveLog.subject_of(s.missives[0])
	assert_eq([target.kind, target.code], [MapTarget.Kind.PROVINCE, repo.provinces.keys()[0]])


## The same trouble of the same regiment again: its letter grows, and the next one waits for the week.
func test_no_title_stands_twice_in_a_week() -> void:
	ArmyLetters.file(repo, s, [_event("empty", 0), _event("forage_havoc")])
	MissiveLog.mark_read(s, int(s.missives[0]["id"]))
	_wait(int(repo.bal("army_letter_days")) - 1)
	ArmyLetters.file(repo, s, [_event("empty", 0), _event("forage_havoc")])
	assert_eq(_titles(), ["Out of supplies: %s" % _label(0), "Havoc: %s" % _province()])
	assert_eq((s.missives[0]["facts"] as Array).size(), 2)
	assert_false(bool(s.missives[0]["read"]), "what was added has not been read")
	ArmyLetters.file(repo, s, [_event("empty", 1)])
	assert_eq(s.missives.size(), 3, "another regiment's hunger is a letter of its own")
	_wait(1)
	ArmyLetters.file(repo, s, [_event("empty", 0)])
	assert_eq(s.missives.size(), 4, "the week is over")


## What a title keeps is codes, so that a saved letter follows the language and the data.
func test_a_title_keeps_no_finished_name() -> void:
	ArmyLetters.file(repo, s, [_event("deserting", 0), _event("town_low", 0, 1)])
	assert_eq(s.missives[0]["title"]["params"]["who"], Msg.make("words.regiment", {"regiment": codes[0]}))
	assert_eq(s.missives[1]["title"]["params"]["who"], Msg.make("words.town", {"town": towns[1]}))


func test_a_long_title_counts_the_rest() -> void:
	ArmyLetters.file(repo, s, range(5).map(func(i: int) -> Dictionary: return _event("empty", i)))
	assert_eq(_titles(), ["Out of supplies: %s, %s and 3 more" % [_label(0), _label(1)]])


## Its stores fill at the month's end and are empty again days later.
func test_an_empty_town_is_told_of_once_a_season() -> void:
	ArmyLetters.file(repo, s, [_event("town_dry")])
	_wait(30)
	ArmyLetters.file(repo, s, [_event("town_dry")])
	assert_eq(s.missives.size(), 1)
	_wait(int(repo.bal("supply_told_days")) - 30)
	ArmyLetters.file(repo, s, [_event("town_dry")])
	assert_eq(s.missives.size(), 2)


func test_a_letter_about_a_town_leads_to_the_town() -> void:
	ArmyLetters.file(repo, s, [_event("low", 0, 1), _event("town_low", 1, 2)])
	var target := MissiveLog.subject_of(s.missives[0])
	assert_eq(target.kind, MapTarget.Kind.BURG)
	assert_eq(target.code, towns[2])


## The order is worked out when the letter is read: gone once it has been given.
func test_a_hungry_regiment_in_the_field_is_offered_a_town_that_feeds_it() -> void:
	var code := String(codes[0])
	var at := ArmyRoute.position_of(repo, s, Units.row(repo, code, s))
	ArmyLetters.file(repo, s, [_event("empty")])
	if SupplyLines.home_town(repo, s, code) != "":
		assert_eq(MissiveLog.actions_of(repo, s, s.missives[0]), [], "its town feeds it")
	for d: Vector2 in [Vector2(40, 0), Vector2(-40, 0), Vector2(0, 40), Vector2(0, -40)]:
		if MapEconomy.is_dry(repo, at + d):
			ArmyRoute.set_march(repo, s, code, at + d)
			var m := ArmyRoute.pack_to_metres(repo, at + d)
			for k: String in ["x_m", "dest_x_m"]: s.regiments[code][k] = m.x
			for k: String in ["y_m", "dest_y_m"]: s.regiments[code][k] = m.y
			break
	assert_eq(SupplyLines.home_town(repo, s, code), "")
	var offered := MissiveLog.actions_of(repo, s, s.missives[0])
	assert_eq(offered.size(), 1)
	assert_true(Msg.is_ok(offered[0]["error"]), Words.text(repo, s, offered[0]["error"]))
	assert_string_starts_with(Words.text(repo, s, offered[0]["label"]), "Supply %s from " % _label(0))
	var params: Dictionary = offered[0]["params"]
	ActionSystem.new(repo).execute(ActionRequest.make("SUPPLY_POINT_SET", params), s)
	assert_eq(MissiveLog.actions_of(repo, s, s.missives[0]), [], "the order is on its way")
	s.supply_lines[code] = SupplyLines.new_record(params["town"], 1000, 0)
	s.supply_lines[code]["state"] = SupplyLines.FLOWING
	offered = MissiveLog.actions_of(repo, s, s.missives[0])
	assert_eq(int(offered[0]["params"]["rate"]), 1200, "more from the town that feeds it")
