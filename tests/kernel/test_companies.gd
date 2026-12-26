extends GutTest
## Soldiers for hire (Companies, ECONOMY_SYSTEM.md §5.6): the price, the day they come, their pay, the
## warning, and the ways their service ends.

const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
const FOOT := "ravens"
const HORSE := "white_lances"

var data: DataRepository
var s: GameState
var engine: TickEngine
var orders: ActionSystem


func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 44)
	engine = TickEngine.new(data)
	orders = ActionSystem.new(data)
	s.metrics["treasury"] = 10000.0


func __hire(company := FOOT) -> OrderOutcome:
	return orders.execute(ActionRequest.make(Companies.HIRE, {"company": company}), s)


## The hired company stands in the realm today, with no days passed: its regiment's code.
func __come(company := FOOT) -> String:
	__hire(company)
	CompanyService.edit_of(s, company).comes_day = s.absolute_day()
	Companies.step_day(data, s)
	return Companies.unit_of(s, company)


func __why(code: String, params := {}) -> String:
	return String(orders.validate(ActionRequest.make(code, params), s).get("key", ""))


## A whole month of pay is counted and settled, with `treasury` in the chest.
func __month(treasury: float) -> void:
	for i in Calendar.DAYS_PER_TICK:
		ArmyPay.step_day(data, s)
	s.metrics["treasury"] = treasury
	ArmyPay.settle_month(data, s)
	ArmyPay.settle_arrears(data, s)
	Companies.settle_month(data, s)
	s.tick += 1


func __letters() -> Array:
	return s.missives.filter(func(m: Missive) -> bool: return m.kind == "company").map(
		func(m: Missive) -> String: return m.title["key"])


func test_the_order_takes_the_gold_and_the_company_comes_on_its_day() -> void:
	var rule := data.companies[FOOT]
	var gold := float(s.metrics["treasury"])
	assert_true(__hire().ok)
	assert_eq(float(s.metrics["treasury"]), gold - rule.gold)
	assert_lte(rule.days, 10, "within ten days")
	var code := Companies.unit_of(s, FOOT)
	for i in rule.days:
		assert_false(s.army_roster.has(code), "not before its day")
		assert_eq(engine.resolve_day(s).status, "complete")
	assert_eq(engine.resolve_day(s).status, "complete")
	assert_true(s.army_roster.has(code))
	assert_eq(ArmySystem.living_count(data, s, code), rule.men)
	assert_eq(s.regiments[code].camp_town, data.kingdoms[data.resolve_realm("player_realm")].capital_burg)
	assert_eq(s.regiments[code].training, rule.training)
	assert_true(HouseMen.is_kings(data, s, code), "it takes the king's orders")
	assert_has(__letters(), "letter.title.company_came")


func test_it_takes_nobody_from_the_realm() -> void:
	var realm := data.resolve_realm("player_realm")
	var before := {}
	for province: String in data.provinces:
		before[province] = MilitaryPopulation.available(data, s, province)
	var code := __come()
	for id: String in UnitRoster.cohort_ids_of(s, code):
		assert_ne(MapOwnership.owner_of(data, s, s.military_cohorts[id].source_province), realm)
	for province: String in data.provinces:
		if MapOwnership.owner_of(data, s, province) == realm:
			assert_eq(MilitaryPopulation.available(data, s, province), before[province], province)
	assert_eq(MilitaryBootstrap.integrity_error(data, s), "", "a save with it is sound")


func test_its_pay_is_three_times_a_soldiers_wherever_it_stands() -> void:
	var rule := data.companies[FOOT]
	@warning_ignore("integer_division")
	var common := rule.men * data.noble_quality["commoner"].wage_per_1000_per_month / 1000
	assert_eq(Companies.month_gold(data, rule), 3 * common)
	var code := __come()
	assert_eq(ArmyPay.month_of_each(data, s)[code].here, 3 * common, "at the capital, the crown's own land")
	assert_eq(ArmyPay.month_of_each(data, s)[code].at_home, 3 * common, "it has no home")
	for idle in IdleRegiments.of(data, s):
		assert_ne(idle.code, code)


func test_the_offer_says_both_costs() -> void:
	for offer in Companies.offers(data):
		var rule := data.companies[String(offer.request.params["company"])]
		assert_eq(offer.label["params"]["gold"], Msg.grouped(rule.gold))
		assert_eq(offer.label["params"]["month"], Msg.grouped(Companies.month_gold(data, rule)))


func test_one_company_serves_at_a_time() -> void:
	__hire()
	assert_eq(__why(Companies.HIRE, {"company": HORSE}), "order.refused.company_serving")
	assert_eq(__why(Companies.HIRE, {"company": FOOT}), "order.refused.company_yours")


func test_what_refuses_a_hiring() -> void:
	assert_eq(__why(Companies.HIRE, {"company": "nobody"}), "order.refused.no_such_company")
	s.metrics["treasury"] = float(data.companies[FOOT].gold - 1)
	assert_eq(__why(Companies.HIRE, {"company": FOOT}), "order.refused.company_gold")
	assert_eq(__why(Companies.DISMISS), "order.refused.company_none")


func test_a_month_short_of_pay_brings_the_captains_warning_and_the_next_one_the_end() -> void:
	var code := __come()
	__month(0.0)
	assert_eq(s.regiments[code].house_service.owed_months, 1)
	assert_has(__letters(), "letter.title.company_unpaid")
	Companies.step_day(data, s)
	assert_true(s.companies[FOOT].lasts(), "it has the month to be paid in")
	__month(0.0)
	Companies.step_day(data, s)
	assert_false(s.companies[FOOT].lasts())
	assert_eq(s.companies[FOOT].left_why, CompanyService.UNPAID)
	assert_eq(ArmySystem.living_count(data, s, code), 0)
	assert_eq(s.regiments[code].house_service.owed, 0, "nothing is owed to one that has gone")
	assert_has(__letters(), "letter.title.company_left")
	assert_eq(__letters().count("letter.title.company_unpaid"), 1)
	s.metrics["treasury"] = 10000.0
	assert_eq(__why(Companies.HIRE, {"company": FOOT}), "order.refused.company_was_unpaid")
	assert_true(__hire(HORSE).ok, "the other one comes")


func test_the_captain_names_the_day_it_goes() -> void:
	var code := __come()
	for month in 2:
		assert_true(s.companies[FOOT].lasts())
		for i in Calendar.DAYS_PER_TICK:
			ArmyPay.step_day(data, s)
		s.metrics["treasury"] = -1000000.0
		engine.advance(s)
		if month == 0:
			var warning: Missive = s.missives.filter(func(m: Missive) -> bool: return m.title["key"] == "letter.title.company_unpaid")[0]
			assert_eq((warning.facts[0] as Missive.Said).text["params"]["date"], Calendar.date(s.tick), "the end of the month that has begun")
	assert_eq(s.regiments[code].house_service.owed_months, 2)
	Companies.step_day(data, s)
	assert_eq(s.companies[FOOT].left_why, CompanyService.UNPAID, "gone the morning after it")


func test_paid_in_time_it_stays() -> void:
	__come()
	__month(0.0)
	__month(100000.0)
	Companies.step_day(data, s)
	assert_true(s.companies[FOOT].lasts())
	assert_does_not_have(__letters(), "letter.title.company_left")


func test_sent_away_it_is_paid_to_the_day_and_may_come_again() -> void:
	var code := __come()
	for i in 10:
		ArmyPay.step_day(data, s)
	var due := Companies.farewell_gold(data, s)
	@warning_ignore("integer_division")
	assert_eq(due, Companies.month_gold(data, data.companies[FOOT]) / 3, "ten days of thirty")
	assert_eq(Companies.farewell(data, s, code).label["params"]["gold"], Msg.grouped(due))
	var gold := float(s.metrics["treasury"])
	assert_true(orders.execute(ActionRequest.make(Companies.DISMISS, {}), s).ok)
	assert_eq(float(s.metrics["treasury"]), gold - due)
	assert_eq(ArmySystem.living_count(data, s, code), 0)
	assert_eq(ArmyPay.month_of_each(data, s).has(code), false)
	s.day += 1
	assert_true(__hire().ok)
	assert_ne(Companies.unit_of(s, FOOT), code, "a regiment of its own")


func test_it_marches_under_its_own_captain() -> void:
	var code := __come()
	assert_eq(UnitRoster.commander_of(s, code), "", "no noble of the realm leads it")
	var from := Units.at_m(data, s, code)
	var to := MapCoords.metres_to_pack(data, from + Vector2i(-30000, 40000))
	var march := {"regiment": code, "x": to.x, "y": to.y}
	assert_eq(__why("ARMY_MARCH", march), "", "it takes the order")
	if __why("ARMY_MARCH", march) != "":
		return
	orders.execute(ActionRequest.make("ARMY_MARCH", march), s)
	for i in 8:
		assert_eq(engine.resolve_day(s).status, "complete")
	assert_gt(Vector2(from).distance_to(Vector2(Units.at_m(data, s, code))), 10000.0, "and goes")


func test_it_fights_with_no_noble_beside_it() -> void:
	var code := __come()
	var foe: String = s.foes.keys().filter(func(c: String) -> bool: return Units.can_fight(data, s, c)).front()
	var before := ArmySystem.fit_count(data, s, foe)
	var there := Regiment.edit_of(s, foe)
	ArmyGround.put(there, Units.at_m(data, s, code) + Vector2i(-6000, 8000))
	there.order = ArmySystem.ORDER_STANDBY
	there.unset("camp_town")
	assert_eq(__why("ARMY_MARCH", {"regiment": code, "foe": foe}), "", "it is sent against him")
	orders.execute(ActionRequest.make("ARMY_MARCH", {"regiment": code, "foe": foe}), s)
	for i in 8:
		assert_eq(Play.day(engine, s, true).status, "complete")
	assert_lt(ArmySystem.fit_count(data, s, code), data.companies[FOOT].men, "it has men down")
	assert_lt(ArmySystem.fit_count(data, s, foe), before, "the foe too")


func test_a_company_wiped_out_frees_the_place() -> void:
	var code := __come()
	var dead: Array[MenMove.OfUnit] = [MenMove.OfUnit.new(code, "fit", "dead", data.companies[FOOT].men)]
	assert_true(MilitaryRoster.transfer_units(data, s, "test:dead", dead, "test").is_ok())
	Companies.step_day(data, s)
	assert_eq(s.companies[FOOT].left_why, CompanyService.LOST)
	assert_eq(Companies.serving(s), "")


func test_it_takes_no_recruits_and_is_nobodys_levy() -> void:
	var code := __come()
	assert_true(HouseMen.is_pinned(data, s, code), "no rebel can call on it")
	var form := RecruitmentProject.Request.new()
	form.request_id = "test"
	form.mode = form.REINFORCE
	form.unit_code = code
	form.arm = data.companies[FOOT].arm
	form.assembly_town = s.regiments[code].camp_town
	form.source_province = data.province_of_burg(form.assembly_town)
	form.source_population_field = "rural_population"
	form.total = 10
	assert_eq(RecruitmentSystem.quote(data, s, form).error["key"], "order.refused.recruit_company")


func test_a_save_keeps_it() -> void:
	var code := __come()
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(back.companies[FOOT].to_dict(), s.companies[FOOT].to_dict())
	assert_eq(back.army_roster[code].company, FOOT)
	assert_eq(JSON.stringify(back.to_dict()), JSON.stringify(s.to_dict()))
	var old := s.to_dict()
	old.erase("companies")
	assert_true(GameState.from_dict(old).companies.is_empty(), "a save from before there were any")
