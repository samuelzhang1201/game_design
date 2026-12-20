extends GutTest
## Loans at the month (ECONOMY_SYSTEM.md §6.1, §8 step 5): CrownLoans.settle_month,
## the lender's letters, default and its security, and the church.

const SuiteData := preload("res://tests/suite_data.gd")

var data: DataRepository
var s: GameState
var sys: ActionSystem

func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 44)
	ForeignCourts.ensure(data, s)
	sys = ActionSystem.new(data)

func _tax(family: String) -> int:
	return int((RealmEconomy.realm(data, s)["by_house"] as Dictionary).get(family, 0))

func _rich_harrow() -> void:
	var opinion := HouseContract.regard(data, s, "Harrow", -int(s.houses["Harrow"]["memory"]))
	s.houses["Harrow"]["memory"] = 100 - opinion
	s.houses["Harrow"]["purse"] = int(data.bal("house_hoard_months")) * _tax("Harrow") + 5000

## The crown's cheapest manor outside a town that is worth at least `gold`,
## outside the provinces named for `away_from` when one is given.
func _manor_worth(gold: int, away_from := "") -> int:
	var towns := MapEconomy.manors(data)
	var best := -1
	for cell: int in data.manors:
		if towns.has(cell) or not MapManors.is_crowns(data, s, cell):
			continue
		if away_from != "" and MapManors.province_house(data, s, MapManors.province_of(data, cell, s)) == away_from:
			continue
		var worth := CrownLoans.security_worth(data, s, {"kind": "manor", "cell": cell})
		if worth >= gold and (best < 0 or worth < CrownLoans.security_worth(data, s, {"kind": "manor", "cell": best})):
			best = cell
	assert_gt(best, -1, "the crown holds a manor worth %d" % gold)
	return best

## A town of a crown-controlled province with a tariff.
func _town() -> String:
	var codes: Array = MapEconomy.burg_cells(data).keys()
	codes.sort()
	for burg: String in codes:
		if CrownLoans.security_worth(data, s, {"kind": "tariff", "burg": burg}) > 0:
			return burg
	assert_true(false, "a crown town pays a tariff")
	return ""

## Harrow lends 400 against a manor at regard 100: 440 owed, due now.
func _harrow_loan_due() -> Dictionary:
	_rich_harrow()
	var loan := CrownLoans.borrow(data, s, "Harrow", 400, {"manor": _manor_worth(400)})
	assert_eq(int(loan["repay"]), 440)
	loan["due_tick"] = s.tick
	return loan

## Harrow lends 400 against a manor outside its own land, due now, and then
## its provinces pass to the raider: it is no house of the realm any more.
func _harrow_loan_due_and_landless() -> Dictionary:
	_rich_harrow()
	var loan := CrownLoans.borrow(data, s, "Harrow", 400, {"manor": _manor_worth(400, "Harrow")})
	loan["due_tick"] = s.tick
	var raider := data.resolve_realm("raider_realm")
	for province: String in data.provinces:
		if MapManors.province_house(data, s, province) == "Harrow":
			MapOwnership.set_owner(data, s, province, raider, "a test conquest")
	assert_false("Harrow" in HouseContract.houses(data, s), "Harrow holds no province of the realm")
	return loan

func _letters(title: String) -> Array:
	return s.missives.filter(func(m: Dictionary) -> bool:
		return String(m["kind"]) == "loan" and String((m["title"] as Dictionary)["key"]) == title)

func _purse() -> int:
	return int(s.houses["Harrow"]["purse"])

func _last_log(family: String, kind: String) -> Dictionary:
	var out := {}
	for e: Dictionary in s.houses[family]["log"]:
		if String(e["kind"]) == kind:
			out = e
	return out

@warning_ignore("integer_division")
func _half(n: int) -> int:
	return n / 2

func test_the_lender_writes_two_months_and_one_month_before() -> void:
	var loan := _harrow_loan_due()
	loan["due_tick"] = s.tick + 2
	s.metrics["treasury"] = 10000.0
	CrownLoans.settle_month(data, s, 1000)
	var due := _letters("letter.title.loan_due")
	assert_eq(due.size(), 1)
	var actions: Array = due[0]["actions"]
	assert_eq(String(actions[0]["action_code"]), "LOAN_REPAY")
	assert_eq(int(actions[0]["params"]["loan"]), int(loan["id"]))
	CrownLoans.settle_month(data, s, 1000)
	assert_eq(_letters("letter.title.loan_due").size(), 1, "one letter a month")
	s.tick += 1
	CrownLoans.settle_month(data, s, 1000)
	assert_eq(_letters("letter.title.loan_due").size(), 2)
	s.tick += 1
	CrownLoans.settle_month(data, s, 1000)
	assert_eq(_letters("letter.title.loan_due").size(), 2, "no third")

func test_a_loan_due_and_paid_is_closed_and_remembered() -> void:
	_harrow_loan_due()
	s.metrics["treasury"] = 1000.0
	var purse := _purse()
	var memory := int(s.houses["Harrow"]["memory"])
	CrownLoans.settle_month(data, s, 1000)
	assert_eq(int(s.metrics["treasury"]), 560)
	assert_eq(_purse(), purse + 440)
	assert_eq(int(s.houses["Harrow"]["memory"]), mini(memory + 10, 100))
	assert_eq(int(_last_log("Harrow", "loan")["delta"]), 440, "the purse's line")
	assert_eq(s.loans, [])
	assert_true(_letters("letter.title.loan_defaulted").is_empty())

func test_a_house_that_lost_its_land_is_still_repaid() -> void:
	_harrow_loan_due_and_landless()
	s.metrics["treasury"] = 1000.0
	var purse := _purse()
	var memory := int(s.houses["Harrow"]["memory"])
	CrownLoans.settle_month(data, s, 1000)
	assert_eq(int(s.metrics["treasury"]), 560)
	assert_eq(_purse(), purse + 440, "the gold reaches the house")
	assert_eq(int(_last_log("Harrow", "loan")["delta"]), 440)
	assert_eq(int(s.houses["Harrow"]["memory"]), mini(memory + 10, 100), "it remembers")
	assert_eq(s.loans, [])
	var named := CrownLoans.default_security(data, s, "guilds", 1)
	assert_eq(Msg.key_of(CrownLoans.refusal(data, s, "Harrow", 1, named)), "order.refused.no_such_lender",
		"a house without land lends nothing new")
	assert_eq(CrownLoans.can_lend(data, s, "Harrow"), 0)

func test_a_house_that_lost_its_land_takes_the_manor_on_default() -> void:
	var loan := _harrow_loan_due_and_landless()
	var cell := int(loan["security"]["cell"])
	s.metrics["treasury"] = 100.0
	var purse := _purse()
	var memory := int(s.houses["Harrow"]["memory"])
	CrownLoans.settle_month(data, s, 1000)
	assert_eq(int(s.metrics["treasury"]), 0, "the treasury's gold goes to the house")
	assert_eq(_purse(), purse + 100)
	assert_eq(MapManors.owner_of(data, s, cell), "Harrow", "the manor passes")
	assert_eq(int(s.houses["Harrow"]["memory"]), memory - 25)

func test_a_loan_due_unpaid_takes_the_manor() -> void:
	var loan := _harrow_loan_due()
	var cell := int(loan["security"]["cell"])
	s.metrics["treasury"] = 100.0
	var purse := _purse()
	var memory := int(s.houses["Harrow"]["memory"])
	var legit := float(s.metrics["legitimacy"])
	CrownLoans.settle_month(data, s, 1000)
	assert_eq(int(s.metrics["treasury"]), 0)
	assert_eq(_purse(), purse + 100)
	assert_eq(int(_last_log("Harrow", "loan")["delta"]), 100)
	assert_eq(MapManors.owner_of(data, s, cell), "Harrow")
	assert_eq(String((s.manor_log.back() as Dictionary)["reason"]["key"]), "manor.reason.loan_default")
	assert_eq(int(s.houses["Harrow"]["memory"]), memory - 25)
	assert_almost_eq(float(s.metrics["legitimacy"]), legit + data.bal("loan_default_legitimacy"), 0.001)
	assert_eq(s.loans, [])
	var letters := _letters("letter.title.loan_defaulted")
	assert_eq(letters.size(), 1)
	assert_true(letters[0]["facts"].all(func(f: Dictionary) -> bool: return f["key"] != "left"),
		"a manor's default strikes the rest out")

## The crown's town whose tariff is worth the most.
func _richest_town() -> String:
	var codes: Array = MapEconomy.burg_cells(data).keys()
	codes.sort()
	var best := ""
	for burg: String in codes:
		if best == "" or CrownLoans.security_worth(data, s, {"kind": "tariff", "burg": burg}) \
				> CrownLoans.security_worth(data, s, {"kind": "tariff", "burg": best}):
			best = burg
	return best

## A guilds' loan against a town's tariff, short by half at its term.
func _tariff_default() -> Dictionary:
	var town := _richest_town()
	var gold := mini(CrownLoans.security_worth(data, s, {"kind": "tariff", "burg": town}), int(data.bal("guild_loan_stock")))
	var loan := CrownLoans.borrow(data, s, "guilds", gold, {"tariff": town})
	var short := _half(int(loan["repay"]))
	assert_gt(short, 0)
	loan["due_tick"] = s.tick
	s.metrics["treasury"] = float(int(loan["repay"]) - short)
	CrownLoans.settle_month(data, s, 1000)
	assert_eq(int(s.metrics["treasury"]), 0)
	assert_true(bool(loan["defaulted"]))
	assert_eq(int(loan["left"]), short)
	return loan

func test_a_tariff_in_default_is_paid_until_cleared() -> void:
	var loan := _tariff_default()
	var town := String(loan["security"]["burg"])
	var stock := int(data.bal("guild_loan_stock"))
	assert_eq(CrownLoans.can_lend(data, s, "guilds"), stock - int(loan["left"]), "the stock counts what is left")
	var letter: Dictionary = _letters("letter.title.loan_defaulted")[0]
	assert_eq(letter["facts"].filter(func(f: Dictionary) -> bool: return f["key"] == "left")[0]["exact"],
		int(loan["left"]), "a tariff's letter says what is left")
	var months := 0
	while not s.loans.is_empty():
		months += 1
		assert_lt(months, 400, "the tariff clears the debt")
		s.tick += 1
		s.metrics["treasury"] = 100000.0
		var left := int(loan["left"])
		var revenue := CrownLoans.revenue_of(data, s, town)
		assert_gt(revenue, 0)
		CrownLoans.settle_month(data, s, 100000)
		assert_eq(int(s.metrics["treasury"]), 100000 - mini(left, revenue))
		if not s.loans.is_empty():
			assert_eq(int(loan["left"]), left - revenue)
	assert_eq(CrownLoans.can_lend(data, s, "guilds"), stock)

func test_a_defaulted_tariff_loan_may_be_cleared_early() -> void:
	var loan := _tariff_default()
	var left := int(loan["left"])
	var req := ActionRequest.make("LOAN_REPAY", {"loan": int(loan["id"])})
	s.metrics["treasury"] = float(left - 1)
	assert_eq(String(sys.validate(req, s)["key"]), "order.refused.loan_short")
	s.metrics["treasury"] = float(left + 1000)
	assert_true(Msg.is_ok(sys.validate(req, s)))
	sys.execute(req, s)
	assert_eq(int(s.metrics["treasury"]), 1000)
	assert_eq(s.loans, [])

## A month on the kernel's engine: the loan's line comes before the salaries.
func test_loans_are_paid_before_the_ministers() -> void:
	var engine := TickEngine.new(data)
	s.tick = 0
	var loan := _harrow_loan_due()
	var crown_tax := int(RealmEconomy.purses(data, s)["realm_share"]["tax"])
	s.metrics["treasury"] = float(440 - crown_tax)
	var r := engine.advance(s)
	assert_eq(s.loans, [], "repaid whole")
	assert_eq(int(_last_log("Harrow", "loan")["delta"]), 440, "the lender has the whole sum")
	var keys: Array = r.metric_deltas.map(func(d: Dictionary) -> String:
		return String((d["reason"] as Dictionary).get("key", "")) if d["reason"] is Dictionary else "")
	var paid := keys.find("loan.reason.repaid")
	var salaries := keys.find("world.month.salaries")
	assert_gt(paid, -1, "the loan's line is in the month's report")
	assert_gt(salaries, paid, "the loan comes first")
	assert_true(_letters("letter.title.loan_defaulted").is_empty(), "not short: %s" % str(loan))

func test_a_security_lost_before_the_term_defaults_to_nothing() -> void:
	var loan := _harrow_loan_due()
	var cell := int(loan["security"]["cell"])
	var other := ""
	for family: String in HouseContract.houses(data, s):
		if family != "Harrow":
			other = family
			break
	assert_true(MapManors.set_owner(data, s, cell, other, Msg.make("manor.reason.sold", {"family": other, "gold": 1})))
	s.metrics["treasury"] = 0.0
	var memory := int(s.houses["Harrow"]["memory"])
	CrownLoans.settle_month(data, s, 1000)
	assert_eq(MapManors.owner_of(data, s, cell), other, "no manor passes")
	assert_eq(s.loans, [])
	assert_eq(int(s.houses["Harrow"]["memory"]), memory - 25)

func test_a_loan_from_a_realm_at_war_is_still_repaid() -> void:
	var town := _town()
	var path := "economy.kingdoms.corwyn.treasury"
	var gold := mini(CrownLoans.security_worth(data, s, {"kind": "tariff", "burg": town}),
		int(WorldLedger.value_of(data, s, path)))
	assert_gt(gold, 0)
	var loan := CrownLoans.borrow(data, s, "corwyn", gold, {"tariff": town})
	loan["due_tick"] = s.tick
	s.realms["corwyn"]["standing"] = -100
	s.realms["corwyn"]["host_day"] = s.absolute_day()
	assert_true(ForeignCourts.locked(data, s, "corwyn"))
	s.metrics["treasury"] = float(int(loan["repay"]) + 10)
	var theirs := float(WorldLedger.value_of(data, s, path))
	CrownLoans.settle_month(data, s, 1000)
	assert_eq(s.loans, [])
	assert_eq(int(s.metrics["treasury"]), 10)
	assert_almost_eq(float(WorldLedger.value_of(data, s, path)), theirs + int(loan["repay"]), 0.001)
	assert_eq(ForeignCourts.standing(s, "corwyn"), -100, "locked: the +10 does not apply")

func test_the_church_frowns_while_the_crown_owes_three_months() -> void:
	var loan := _harrow_loan_due()
	loan["due_tick"] = s.tick + 6
	var chaplain: Character = s.characters[s.council["chaplain"]]
	var was := chaplain.opinion
	CrownLoans.settle_month(data, s, 146)
	assert_eq(chaplain.opinion, was + int(data.bal("loan_church_opinion")), "440 > 3 x 146")
	assert_lt(int(data.bal("loan_church_opinion")), 0)
	was = chaplain.opinion
	CrownLoans.settle_month(data, s, 146)
	assert_eq(chaplain.opinion, was + int(data.bal("loan_church_opinion")), "each month")
	was = chaplain.opinion
	CrownLoans.settle_month(data, s, 147)
	assert_eq(chaplain.opinion, was, "440 is not more than 3 x 147")
	assert_eq(CrownLoans.owed_total(s), 440)

func test_a_lender_is_named_ignoring_case() -> void:
	assert_eq(CrownLoans.find_lender(data, s, "Guilds"), "guilds")
	assert_eq(CrownLoans.find_lender(data, s, " CORWYN "), "corwyn")

func test_a_house_purse_logs_what_it_lends() -> void:
	_rich_harrow()
	CrownLoans.borrow(data, s, "Harrow", 400, {"manor": _manor_worth(400)})
	var line := _last_log("Harrow", "loan")
	assert_eq(int(line["delta"]), -400)
	assert_eq(String(line["reason"]["key"]), "loan.reason.lent")
	assert_eq(MapCards.LOG_WORDS["loan"], "card.log.loan")

func test_a_float_past_an_int_is_no_whole_count() -> void:
	assert_false(ArmySplit.is_whole_count(1.0e19))
	assert_true(ArmySplit.is_whole_count(9.0e18))
	assert_eq(String(sys.validate(ActionRequest.make("LOAN_REPAY", {"loan": 1.0e30}), s)["key"]),
		"order.refused.no_such_loan")
