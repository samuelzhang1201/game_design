extends GutTest
## The houses' feudal aid (ECONOMY_SYSTEM.md §6.2): AID_ASK, HouseContract.ask_aid.

const SuiteData := preload("res://tests/suite_data.gd")

var data: DataRepository
var s: GameState
var sys: ActionSystem

func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 44)
	HouseContract.ensure(data, s)
	sys = ActionSystem.new(data)
	s.tick = int(data.bal("aid_knight_from_tick"))

func _tax(family: String) -> int:
	return RealmEconomy.tax_of_house(data, s, family)

func _rich_houses() -> void:
	for family: String in HouseContract.houses(data, s):
		HouseBook.edit_of(s, family).purse = 100 * (_tax(family) + 1) * Calendar.TICKS_PER_YEAR

func _ask(occasion: String) -> ActionRequest:
	return ActionRequest.make("AID_ASK", {"occasion": occasion})

func _refused(occasion: String) -> String:
	return String(sys.validate(_ask(occasion), s).get("key", ""))

func _memory(family: String) -> int:
	return s.houses[family].memory

func test_a_knighting_aid_takes_a_tenth_of_each_houses_year_and_costs_no_memory() -> void:
	_rich_houses()
	var treasury := int(s.metrics["treasury"])
	var owed := 0
	var purses := {}
	var memories := {}
	for family: String in HouseContract.houses(data, s):
		purses[family] = HouseContract.purse_of(s, family)
		memories[family] = _memory(family)
		owed += _tax(family) * Calendar.TICKS_PER_YEAR * int(data.bal("aid_permille")) / 1000
	assert_gt(owed, 0)
	var req := _ask("knight")
	assert_true(Msg.is_ok(sys.validate(req, s)))
	sys.execute(req, s)
	assert_eq(int(s.metrics["treasury"]), treasury + owed - 2, "the aid, less the letter under the great seal")
	for family: String in HouseContract.houses(data, s):
		assert_eq(HouseContract.purse_of(s, family), int(purses[family]) - _tax(family) * Calendar.TICKS_PER_YEAR * int(data.bal("aid_permille")) / 1000)
		assert_eq(_memory(family), int(memories[family]), "a custom aid costs no memory")

func test_the_aids_ledger_line_carries_the_gold_raised() -> void:
	_rich_houses()
	var treasury := float(s.metrics["treasury"])
	var out := sys.execute(_ask("other"), s)
	var lines := out.under("treasury").filter(
		func(e: Change.OfMetric) -> bool: return Msg.key_of(e.reason) == "outcome.aid.asked")
	assert_eq(lines.size(), 1)
	var raised := int((lines[0].reason as Dictionary)["params"]["gold"])
	assert_gt(raised, 0)
	assert_almost_eq(lines[0].delta, float(raised), 0.001)
	assert_almost_eq(float(s.metrics["treasury"]), treasury + raised - 2.0, 0.001, "less the letter under the great seal")

func test_the_knighting_aid_is_once_a_reign() -> void:
	_rich_houses()
	sys.execute(_ask("knight"), s)
	assert_eq(s.aids_asked, ["knight"])
	assert_eq(_refused("knight"), "order.refused.aid_asked")

func test_an_aid_outside_custom_costs_every_house_fifteen() -> void:
	_rich_houses()
	var before := {}
	for family: String in HouseContract.houses(data, s):
		before[family] = _memory(family)
	sys.execute(_ask("other"), s)
	for family: String in HouseContract.houses(data, s):
		assert_eq(_memory(family), int(before[family]) - 15)
	assert_eq(s.aids_asked, [], "it is none of custom's")
	assert_eq(s.aids_outside, [s.tick])

func test_an_aid_outside_custom_may_be_asked_once_a_year() -> void:
	_rich_houses()
	sys.execute(_ask("other"), s)
	assert_eq(_refused("other"), "order.refused.aid_too_soon")
	assert_eq(_refused("knight"), "", "custom's own is another matter")
	s.tick += 11
	assert_eq(_refused("other"), "order.refused.aid_too_soon")
	s.tick += 1
	assert_eq(_refused("other"), "")

func test_each_within_three_years_of_the_last_costs_twice_as_much() -> void:
	assert_eq(HouseContract.aid_price(data, s), -15)
	s.aids_outside.assign([s.tick - 36])
	assert_eq(HouseContract.aid_price(data, s), -30, "three years to the month")
	s.aids_outside.assign([s.tick - 37])
	assert_eq(HouseContract.aid_price(data, s), -15, "forgotten")
	s.aids_outside.assign([s.tick - 60, s.tick - 30])
	assert_eq(HouseContract.aid_price(data, s), -60, "an unbroken row")
	s.aids_outside.assign([s.tick - 48, s.tick - 36, s.tick - 24, s.tick - 12])
	assert_eq(HouseContract.aid_price(data, s), -100, "no house can think worse than that")

func test_the_second_aid_costs_the_houses_thirty_and_the_page_says_so() -> void:
	_rich_houses()
	sys.execute(_ask("other"), s)
	s.tick += 12
	var family: String = HouseContract.houses(data, s)[0]
	var before := _memory(family)
	var page := RealmCards.card(data, s, data.resolve_realm("player_realm"))
	var offer: OrderOffer = page.actions.filter(func(o: OrderOffer) -> bool: return o.request.params.get("occasion", "") == "other")[0]
	assert_eq(offer.label["params"]["points_signed"], -30)
	sys.execute(_ask("other"), s)
	assert_eq(_memory(family), before - 30)

func test_a_house_pays_only_what_its_purse_holds() -> void:
	_rich_houses()
	var family: String = HouseContract.houses(data, s)[0]
	HouseBook.edit_of(s, family).purse = 7
	var treasury := int(s.metrics["treasury"])
	var gold := HouseContract.ask_aid(data, s, "other")
	assert_eq(HouseContract.purse_of(s, family), 0)
	assert_eq(int(s.metrics["treasury"]), treasury + gold)
	var lines := s.houses[family].log.filter(func(e: Change.Entry) -> bool: return e.kind == HouseBook.AID)
	assert_eq(lines[0].delta, -7.0)

## What leaves a purse is what reaches the treasury: the ledger holds the chest
## to its range, and the houses keep what does not fit.
func test_an_aid_takes_from_the_purses_only_what_the_treasury_receives() -> void:
	_rich_houses()
	var most := WorldField.schema_for(data, "metrics.treasury").highest
	s.metrics["treasury"] = most - 10.0
	var before := 0
	for family: String in HouseContract.houses(data, s):
		before += HouseContract.purse_of(s, family)
	assert_eq(HouseContract.ask_aid(data, s, "other"), 10)
	var after := 0
	var told := 0
	for family: String in HouseContract.houses(data, s):
		after += HouseContract.purse_of(s, family)
		for e in s.houses[family].log:
			told += int(e.delta) if e.kind == HouseBook.AID else 0
	assert_eq(before - after, 10, "no gold vanishes on the way")
	assert_eq(told, -10, "and the houses' logs say what they gave")
	assert_eq(float(s.metrics["treasury"]), most)

## A ledger that refuses the line moves no gold at all.
func test_an_aid_the_ledger_refuses_costs_the_houses_nothing() -> void:
	_rich_houses()
	var family: String = HouseContract.houses(data, s)[0]
	var purse := HouseContract.purse_of(s, family)
	data.derived_cache.bucket(&"world_field")["metrics.treasury"] = null
	assert_eq(HouseContract.ask_aid(data, s, "knight"), 0)
	data.derived_cache.bucket(&"world_field").erase("metrics.treasury")
	assert_eq(HouseContract.purse_of(s, family), purse)

func test_the_knighting_is_refused_before_act_two() -> void:
	s.tick = int(data.bal("aid_knight_from_tick")) - 1
	assert_eq(_refused("knight"), "order.refused.aid_not_yet")

func test_ransom_and_marriage_are_not_yet() -> void:
	assert_eq(_refused("ransom"), "order.refused.aid_not_yet")
	assert_eq(_refused("marriage"), "order.refused.aid_not_yet")
	assert_eq(_refused("tea"), "order.refused.bad_occasion")

func test_the_asked_aids_survive_a_save() -> void:
	_rich_houses()
	sys.execute(_ask("knight"), s)
	sys.execute(_ask("other"), s)
	var back := GameState.from_dict(s.to_dict())
	assert_eq(back.aids_asked, ["knight"])
	assert_eq(back.aids_outside, [s.tick])

func test_every_occasion_has_its_words() -> void:
	for occasion: String in HouseContract.AID_OCCASIONS:
		var key := String(HouseContract.aid_occasion_word(occasion)["key"])
		assert_ne(tr(key), key, "%s has words" % key)
