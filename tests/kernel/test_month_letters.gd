extends GutTest
## MonthLetters: the letters of the month's close say what happened and whether anything needs
## the king, in a good month and in a bad one, in both languages.

const SuiteData := preload("res://tests/suite_data.gd")
const HOUSE := "O-kala"

var data: DataRepository
var s: GameState


func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 44)


func after_each() -> void:
	TranslationServer.set_locale("en")


func _said(letter: Missive, key: String) -> String:
	var fact := letter.fact(key)
	return "" if fact == null else Words.fact_line(data, s, fact)


## The letter's lines in both languages, each whole: worded, no key and no empty slot showing.
func _whole(letter: Missive) -> void:
	for locale: String in ["en", "zh"]:
		TranslationServer.set_locale(locale)
		for fact in letter.facts:
			var line := Words.fact_line(data, s, fact)
			assert_ne(line, "")
			assert_false(line.contains("letter.") or line.contains("{") or line.contains("}"), "%s: %s" % [locale, line])
	TranslationServer.set_locale("en")


func _keys(letter: Missive) -> Array:
	return letter.facts.map(func(f: Missive.Fact) -> String: return f.key)


# --- the withheld dues

func _withholds(family: String, memory := -60) -> Missive:
	for other: String in s.houses:
		HouseContract.remember(data, s, other, 100, Msg.make("house.reason.forgiven", {"gold": 0}))
	HouseBook.edit_of(s, family).memory = memory
	TickEngine.new(data)._settle_month(s)
	return s.missives.filter(func(m: Missive) -> bool: return m.kind == "dues")[0]


func test_the_dues_letter_says_what_was_kept_whose_house_it_is_and_the_two_answers() -> void:
	var letter := _withholds(HOUSE)
	var book := HouseBook.of(s, HOUSE)
	var first := _said(letter, "withheld@" + HOUSE)
	assert_string_contains(first, "House O-kala has kept back %s of the " % Msg.num(book.unpaid))
	assert_eq(letter.facts[0].key, "withheld@" + HOUSE)
	assert_string_contains(first, "your daughter, Princess Nora O-kala")
	assert_string_contains(_said(letter, "choice@" + HOUSE), "falls by %d" % absi(int(data.bal("house_memory_press"))))
	assert_null(letter.fact("talk@" + HOUSE), "nobody of the house sits at the council")
	TranslationServer.set_locale("zh")
	assert_string_contains(_said(letter, "withheld@" + HOUSE), "扣下了")
	assert_string_contains(_said(letter, "withheld@" + HOUSE), "您女儿")
	_whole(letter)


func test_the_dues_letters_figures_are_what_the_orders_bring() -> void:
	var letter := _withholds(HOUSE)
	var press := (letter.fact("choice@" + HOUSE) as Missive.Said).text["params"]["press"]["params"] as Dictionary
	var worth := HouseContract.forgive_worth(data, s, HOUSE)
	assert_eq(MissiveBoard.orders_of(data, s, letter).map(func(o: OrderOffer) -> String: return o.request.action_code),
		["DUES_PRESS", "DUES_FORGIVE"])
	for offer in MissiveBoard.orders_of(data, s, letter):
		assert_true(offer.allowed(), Words.text(data, s, offer.error))
	var forgiving := s.copy()
	var before := HouseBook.of(forgiving, HOUSE).memory
	HouseContract.forgive(data, forgiving, HOUSE)
	assert_eq(HouseBook.of(forgiving, HOUSE).memory - before, worth)
	assert_eq(Msg.num(HouseContract.press(data, s, HOUSE)), String(press["gold"]))
	for offer in MissiveBoard.orders_of(data, s, letter):
		assert_false(offer.allowed(), "nothing is owed any more")


## A letter opened later: what an order takes is what is owed on the day it is given.
func test_an_old_letters_order_takes_what_is_owed_that_day() -> void:
	var letter := _withholds(HOUSE)
	HouseBook.edit_of(s, HOUSE).unpaid = 40
	HouseBook.edit_of(s, HOUSE).purse = 500
	s.metrics["treasury"] = 1000.0
	var press := MissiveBoard.orders_of(data, s, letter)[0]
	ActionSystem.new(data).execute(press.request, s)
	assert_eq([HouseBook.of(s, HOUSE).unpaid, HouseBook.of(s, HOUSE).purse], [0, 460])
	for offer in MissiveBoard.orders_of(data, s, letter):
		assert_eq(Msg.key_of(offer.error), "order.refused.nothing_owed", "and then the letter says why not")


func test_a_house_with_an_empty_purse_offers_nothing_to_press_for() -> void:
	_withholds(HOUSE)
	HouseBook.edit_of(s, HOUSE).purse = 0
	var letter := MonthLetters.dues_withheld(data, s, [HOUSE])
	assert_string_contains(_said(letter, "choice@" + HOUSE), "Its purse is empty")
	assert_false(MissiveBoard.orders_of(data, s, letter)[0].allowed())
	_whole(letter)


func test_a_sum_too_small_to_win_the_house_says_so() -> void:
	_withholds(HOUSE)
	HouseBook.edit_of(s, HOUSE).unpaid = 1
	assert_eq(HouseContract.forgive_worth(data, s, HOUSE), 0)
	var letter := MonthLetters.dues_withheld(data, s, [HOUSE])
	assert_string_contains(_said(letter, "choice@" + HOUSE), "wins you nothing")
	_whole(letter)


func test_a_house_with_a_councillor_can_be_heard_first_and_one_not_of_the_family_is_not_said_to_be() -> void:
	_withholds(HOUSE)
	var seated := ""
	for family: String in s.houses:
		if MapManors.house_voice(data, s, family) in s.council.values():
			seated = family
	assert_ne(seated, "")
	var letter := MonthLetters.dues_withheld(data, s, [seated, "Harrow"])
	assert_string_contains(_said(letter, "talk@" + seated), "sits at your council")
	assert_false(_said(letter, "withheld@Harrow").contains("It is the house"))
	_whole(letter)


func test_dues_kept_for_a_faction_say_so() -> void:
	_withholds(HOUSE)
	HouseContract.log_line(data, s, HOUSE, HouseBook.DUES, 7, Msg.make("house.reason.withheld_for_party", {"gold": 7}))
	var letter := MonthLetters.dues_withheld(data, s, [HOUSE])
	assert_string_contains(_said(letter, "withheld@" + HOUSE), "with the lords who stand against the crown")
	_whole(letter)


## The words of KIN are for the king's own family in the roles, and all of them have some.
func test_every_house_of_the_kings_family_has_its_words() -> void:
	for role in data.roles:
		if role.category == MonthLetters.KINSFOLK:
			assert_true(MonthLetters.KIN.has(role.id), role.id)


# --- the Steward's report

func _steward(concerns: Array) -> Missive:
	var letter := MonthLetters.steward(data, s, 1)
	MonthLetters.steward_judges(s, letter, concerns)
	return letter


func test_a_good_month_of_the_stewards_says_so_in_one_sentence() -> void:
	s.metrics["treasury"] = 200000.0
	s.metrics["grain"] = 300000.0
	var concerns := ConcernScanner.scan(s, data, 5000, 5000)
	var letter := _steward(concerns)
	assert_eq(_keys(letter).slice(0, 2), ["well", "tax_total"])
	assert_string_contains(_said(letter, "well"), "Nothing here needs you this month")
	assert_string_contains(_said(letter, "well"), "200,000 gold")
	TranslationServer.set_locale("zh")
	assert_string_contains(_said(letter, "well"), "本月没有要您操心的事")
	_whole(letter)


func test_a_bad_month_of_the_stewards_opens_with_what_needs_the_king() -> void:
	s.tick = 2   # past the opening tick, when the grain's lines begin to count
	s.metrics["treasury"] = 10.0
	s.metrics["grain"] = 10.0
	var concerns := ConcernScanner.scan(s, data, 0, 0)
	var letter := _steward(concerns)
	assert_eq(_keys(letter).slice(0, 3), ["needs_0", "needs_1", "tax_total"])
	assert_string_contains(_said(letter, "needs_0"), "This needs your hand, my lord:")
	assert_string_contains(_said(letter, "needs_1"), "And this:")
	var both := _said(letter, "needs_0") + _said(letter, "needs_1")
	assert_string_contains(both, "the treasury is empty by")
	assert_string_contains(both, "the crown's stores hold 10 grain")
	TranslationServer.set_locale("zh")
	assert_string_contains(_said(letter, "needs_0"), "要您拿主意")
	_whole(letter)


## Every matter the Steward's rows of concerns.csv can tell has its words here, in both languages.
func test_every_concern_of_the_stewards_has_its_sentence() -> void:
	var told := ["treasury_months"]
	for row: ConcernRule in data.concerns:
		if row.seat == "steward" and not row.told in told:
			told.append(row.told)
	told.sort()
	var worded: Array = MonthLetters.STEWARD_MATTERS.keys()
	worded.sort()
	assert_eq(worded, told)
	for matter: String in told:
		var concern := {"told": matter, "value": 1200, "line": 3400}
		if matter == "treasury_months":
			concern["day"] = Calendar.date(4)
		_whole(_steward([concern]))


func test_the_filed_report_names_the_councils_own_matters() -> void:
	var engine := TickEngine.new(data)
	engine.advance(s)
	s.metrics["treasury"] = 10.0
	var report := engine.advance(s)
	var letter: Missive = s.missives.filter(func(m: Missive) -> bool: return m.kind == "monthly")[0]
	var his := report.concerns.filter(func(c: Dictionary) -> bool: return MonthLetters.STEWARD_MATTERS.has(c["told"]))
	assert_gt(his.size(), 0)
	assert_eq(_keys(letter).filter(func(k: String) -> bool: return k.begins_with("needs_")).size(), his.size())
	assert_null(letter.fact("well"))
	var marshals: Missive = s.missives.filter(func(m: Missive) -> bool: return m.kind == "supply_month")[0]
	assert_eq(letter.day, marshals.day, "dated in the month it tells of")


func test_the_dues_still_owed_stand_among_the_figures() -> void:
	assert_null(MonthLetters.steward(data, s, 1).fact("dues_owed"))
	HouseBook.edit_of(s, HOUSE).unpaid = 12
	HouseBook.edit_of(s, "Harrow").unpaid = 5
	assert_eq((MonthLetters.steward(data, s, 1).fact("dues_owed") as Missive.Exact).exact, 17)


# --- the Marshal's report

func _row(code: String, days: int) -> Dictionary:
	return {"code": code, "town": "", "rate": 0, "days": days, "carry": 20, "km": 0, "claimed": 0, "fee": 0,
		"buy": 0, "bought": {}}


## The realm's land regiments that stand in a town of ours.
func _regiments() -> Array:
	var codes: Array = s.regiments.keys()
	codes.sort()
	return codes.filter(func(code: String) -> bool:
		return not Units.is_naval(data, code) and SupplyLines.home_town(data, s, code) != "")


func test_a_good_month_of_the_marshals_says_so_and_lists_no_empty_figures() -> void:
	var town := SupplyLines.home_town(data, s, _regiments()[0])
	var codes := _regiments().filter(func(code: String) -> bool: return SupplyLines.home_town(data, s, code) == town)
	assert_gt(codes.size(), 1)
	var letter := MonthLetters.marshal(data, s, 1, [_row(codes[0], 20), _row(codes[1], 18)])
	assert_eq(_keys(letter), ["well", "fed@" + town], "no empty sum, and one line for the town's regiments")
	assert_string_contains(_said(letter, "well"), "none has under 18 days")
	assert_string_contains(_said(letter, "fed@" + town), "feeds 2 regiments, none with under 18 days in hand")
	TranslationServer.set_locale("zh")
	assert_string_contains(_said(letter, "well"), "18 天")
	_whole(letter)


func test_a_bad_month_of_the_marshals_names_the_regiments_in_trouble_first() -> void:
	var codes := _regiments()
	var town: String = TownStores.realm_towns(data, s)[0]
	s.supply_lines[codes[1]] = SupplyLines.new_record(town, 1000, 1)
	SupplyLine.edit_of(s, codes[1]).state = SupplyLines.CUT
	s.supply_lines[codes[3]] = SupplyLines.new_record(town, 1000, 1)
	SupplyLine.edit_of(s, codes[3]).state = SupplyLines.FRONT
	var letter := MonthLetters.marshal(data, s, 1, [_row(codes[0], 20), _row(codes[1], 15), _row(codes[3], 15), _row(codes[2], 2)])
	assert_eq(_keys(letter), ["needs_0", "needs_1", "needs_2",
		"days@" + codes[2], "days@" + codes[1], "days@" + codes[3],
		"fed@" + SupplyLines.home_town(data, s, codes[0])])
	assert_string_contains(_said(letter, "needs_0"), "under %d days of supplies are left with %s" % [
		int(data.bal("army_supply_low_days")), Words.say(data, s, "words.regiment", {"regiment": codes[2]})])
	assert_string_contains(_said(letter, "needs_1"), "is cut")
	assert_string_contains(_said(letter, "needs_2"), "lies ahead of them")
	TranslationServer.set_locale("zh")
	assert_string_contains(_said(letter, "needs_0"), "要您拿主意")
	_whole(letter)


func test_a_regiment_with_nothing_left_is_told_of_before_one_that_runs_low() -> void:
	var codes := _regiments()
	Regiment.edit_of(s, codes[1]).supplies = 0
	var letter := MonthLetters.marshal(data, s, 1, [_row(codes[0], 2), _row(codes[1], 0)])
	assert_string_contains(_said(letter, "needs_0"), "nothing left to eat")
	assert_string_contains(_said(letter, "needs_1"), "under 5 days")
	assert_eq(_keys(letter).slice(2, 4), ["days@" + codes[1], "days@" + codes[0]])
	_whole(letter)


func test_a_regiment_no_town_feeds_needs_the_king_unless_it_marches() -> void:
	var code: String = _regiments()[0]
	Regiment.edit_of(s, code).camp_town = ""
	assert_eq(SupplyLines.home_town(data, s, code), "", "it stands in no town")
	var letter := MonthLetters.marshal(data, s, 1, [_row(code, 12)])
	assert_string_contains(_said(letter, "needs_0"), "runs out in 12 days")
	_whole(letter)
	Regiment.edit_of(s, code).order = ArmySystem.ORDER_MARCH
	assert_not_null(MonthLetters.marshal(data, s, 1, [_row(code, 12)]).fact("well"))


func test_with_nobody_to_feed_the_marshal_says_so() -> void:
	var code: String = _regiments()[0]
	var letter := MonthLetters.marshal(data, s, 1, [_row(code, ArmyStores.NO_ONE_EATS)])
	assert_string_contains(_said(letter, "well"), "no regiment to feed")
	assert_string_contains(_said(letter, "days@" + code), "no one left to feed")
	_whole(letter)
