extends GutTest
## Loans (ECONOMY_SYSTEM.md §6.1): CrownLoans, LOAN_BORROW and LOAN_REPAY.

const SuiteData := preload("res://tests/suite_data.gd")
const TimeBudget := preload("res://tests/time_budget.gd")
## A page's borrow order, in TimeBudget references, past which it trips: it
## reads the towns of the crown's provinces, not every town of the pack (which
## took ten).
const BORROW_TRIPWIRE_REFS := 2.0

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

## Harrow's regard without its memory: its voice's opinion.
func _opinion() -> int:
	return HouseContract.regard(data, s, "Harrow", -int(s.houses["Harrow"]["memory"]))

func _rich_harrow() -> void:
	s.houses["Harrow"]["memory"] = 100 - _opinion()
	s.houses["Harrow"]["purse"] = int(data.bal("house_lend_months")) * _tax("Harrow") + 5000
	assert_eq(HouseContract.regard(data, s, "Harrow"), 100)

## The crown's cheapest manor outside a town that is worth at least `gold`.
func _manor_worth(gold: int) -> int:
	var towns := MapEconomy.manors(data)
	var best := -1
	for cell: int in data.manors:
		if towns.has(cell) or not MapManors.is_crowns(data, s, cell):
			continue
		var worth := CrownLoans.security_worth(data, s, CrownLoan.Security.of_manor(cell))
		if worth >= gold and (best < 0 or worth < CrownLoans.security_worth(data, s, CrownLoan.Security.of_manor(best))):
			best = cell
	assert_gt(best, -1, "the crown holds a manor worth %d" % gold)
	return best

## A town of a crown-controlled province with a tariff.
func _town() -> String:
	var codes: Array = MapEconomy.burg_cells(data).keys()
	codes.sort()
	for burg: String in codes:
		if CrownLoans.security_worth(data, s, CrownLoan.Security.of_tariff(burg)) > 0:
			return burg
	assert_true(false, "a crown town pays a tariff")
	return ""

func _ok(req: ActionRequest) -> void:
	var why := sys.validate(req, s)
	assert_true(Msg.is_ok(why), "allowed: %s" % str(why))
	sys.execute(req, s)

func _refused(req: ActionRequest) -> String:
	return String(sys.validate(req, s).get("key", ""))

func test_the_gift_runs_from_100_at_regard_100_to_300_at_minus_25() -> void:
	assert_eq(CrownLoans.gift_permille(data, 100), 100)
	assert_eq(CrownLoans.gift_permille(data, -25), 300)
	assert_eq(CrownLoans.gift_permille(data, 37), 200, "100 + 63 x 200 / 125")
	assert_eq(CrownLoans.gift_permille(data, -26), -1)

func test_a_house_lends_only_above_its_lend_months_of_income() -> void:
	var kept := int(data.bal("house_lend_months")) * _tax("Harrow")
	s.houses["Harrow"]["purse"] = kept + 500
	assert_eq(CrownLoans.can_lend(data, s, "Harrow"), 500)
	s.houses["Harrow"]["purse"] = kept - 1
	assert_eq(CrownLoans.can_lend(data, s, "Harrow"), 0)

func test_borrowing_from_a_house_moves_the_gold_and_makes_the_loan() -> void:
	_rich_harrow()
	var cell := _manor_worth(400)
	var treasury := int(s.metrics["treasury"])
	var purse := int(s.houses["Harrow"]["purse"])
	_ok(ActionRequest.make("LOAN_BORROW", {"lender": "Harrow", "gold": 400, "security": {"manor": cell}}))
	assert_eq(int(s.metrics["treasury"]), treasury + 400 - 2, "the gold, less the letter under the great seal")
	assert_eq(int(s.houses["Harrow"]["purse"]), purse - 400)
	assert_eq(s.loans.size(), 1)
	var loan := s.loans[0]
	assert_eq(loan.repay, 440)
	assert_eq(loan.due_tick, s.tick + 12)
	assert_eq(loan.to, "Harrow")
	assert_eq(loan.security.words(), {"manor": cell})
	assert_eq(CrownLoans.owed_to(s, "Harrow"), 440)
	assert_true(CrownLoans.pledged(s, CrownLoan.Security.of_manor(cell)))

func test_a_house_at_minus_26_will_not_lend() -> void:
	_rich_harrow()
	s.houses["Harrow"]["memory"] = -26 - _opinion()
	assert_eq(HouseContract.regard(data, s, "Harrow"), -26)
	var req := ActionRequest.make("LOAN_BORROW", {"lender": "Harrow", "gold": 100, "security": {"manor": _manor_worth(100)}})
	assert_eq(_refused(req), "order.refused.will_not_lend")

func test_a_security_worth_less_than_the_sum_is_refused() -> void:
	_rich_harrow()
	var cell := _manor_worth(100)
	var worth := CrownLoans.security_worth(data, s, CrownLoan.Security.of_manor(cell))
	s.houses["Harrow"]["purse"] = int(s.houses["Harrow"]["purse"]) + worth
	var why := CrownLoans.refusal(data, s, "Harrow", worth + 1, {"manor": cell})
	assert_eq(String(why["key"]), "order.refused.security_short")
	assert_eq(int(why["params"]["gold"]), worth)

func test_a_pledged_security_is_refused() -> void:
	_rich_harrow()
	var cell := _manor_worth(200)
	_ok(ActionRequest.make("LOAN_BORROW", {"lender": "Harrow", "gold": 100, "security": {"manor": cell}}))
	assert_eq(_refused(ActionRequest.make("LOAN_BORROW", {"lender": "Harrow", "gold": 50, "security": {"manor": cell}})),
		"order.refused.security_pledged")

func test_a_manor_that_is_not_the_crowns_is_no_security() -> void:
	_rich_harrow()
	var cell := -1
	for c: int in data.manors:
		if not MapManors.is_crowns(data, s, c):
			cell = c
			break
	assert_eq(String(CrownLoans.refusal(data, s, "Harrow", 10, {"manor": cell})["key"]), "order.refused.bad_security")
	assert_eq(String(CrownLoans.refusal(data, s, "Harrow", 10, {"tariff": "nowhere"})["key"]), "order.refused.bad_security")

func test_the_guilds_lend_from_their_stock() -> void:
	var stock := int(data.bal("guild_loan_stock"))
	var town := _town()
	var cell := _manor_worth(1)
	assert_eq(CrownLoans.can_lend(data, s, "guilds"), stock)
	var first := mini(CrownLoans.security_worth(data, s, CrownLoan.Security.of_tariff(town)), stock - 1)
	_ok(ActionRequest.make("LOAN_BORROW", {"lender": "guilds", "gold": first, "security": {"tariff": town}}))
	assert_eq(CrownLoans.can_lend(data, s, "guilds"), stock - first)
	var why := CrownLoans.refusal(data, s, "guilds", stock - first + 1, {"manor": cell})
	assert_eq(String(why["key"]), "order.refused.lender_short")
	assert_eq(int(why["params"]["gold"]), stock - first)
	s.loans[0].sum = stock
	assert_eq(String(CrownLoans.refusal(data, s, "guilds", 0, {})["key"]), "order.refused.lender_empty", "nothing left to lend")
	assert_eq(Msg.key_of(RealmCards.borrow_action(data, s, "guilds").label), "card.order.loan_borrow_none")

func test_a_realm_lends_from_its_treasury() -> void:
	var path := "economy.kingdoms.corwyn.treasury"
	var theirs := float(WorldLedger.value_of(data, s, path))
	assert_eq(CrownLoans.can_lend(data, s, "corwyn"), maxi(int(theirs), 0))
	var town := _town()
	var gold := mini(CrownLoans.security_worth(data, s, CrownLoan.Security.of_tariff(town)), int(theirs))
	assert_gt(gold, 0)
	var treasury := int(s.metrics["treasury"])
	_ok(ActionRequest.make("LOAN_BORROW", {"lender": "corwyn", "gold": gold, "security": {"tariff": town}}))
	assert_almost_eq(float(WorldLedger.value_of(data, s, path)), theirs - gold, 0.001)
	assert_eq(int(s.metrics["treasury"]), treasury + gold - 2)
	assert_eq(CrownLoans.lender_kind(data, s, "corwyn"), "realm")
	assert_eq(String(CrownLoans.refusal(data, s, "corwyn", 1, {"manor": _manor_worth(1)})["key"]),
		"order.refused.bad_security", "a foreign lender takes a tariff only")

func test_the_guilds_take_no_manor() -> void:
	assert_eq(_refused(ActionRequest.make("LOAN_BORROW", {"lender": "guilds", "gold": 1,
		"security": {"manor": _manor_worth(1)}})), "order.refused.bad_security")

func test_repaying_early_pays_the_whole_sum_and_is_remembered() -> void:
	_rich_harrow()
	_ok(ActionRequest.make("LOAN_BORROW", {"lender": "Harrow", "gold": 400, "security": {"manor": _manor_worth(400)}}))
	var id := s.loans[0].id
	var treasury := int(s.metrics["treasury"])
	var purse := int(s.houses["Harrow"]["purse"])
	var memory := int(s.houses["Harrow"]["memory"])
	_ok(ActionRequest.make("LOAN_REPAY", {"loan": id}))
	assert_eq(int(s.metrics["treasury"]), treasury - 440)
	assert_eq(int(s.houses["Harrow"]["purse"]), purse + 440)
	assert_eq(int(s.houses["Harrow"]["memory"]), mini(memory + 10, 100))
	assert_eq((s.houses["Harrow"]["log"] as Array).back()["reason"]["key"], "loan.reason.repaid")
	assert_eq(s.loans, [])

func test_repay_is_refused_when_the_treasury_cannot_pay_it_all() -> void:
	_rich_harrow()
	_ok(ActionRequest.make("LOAN_BORROW", {"lender": "Harrow", "gold": 400, "security": {"manor": _manor_worth(400)}}))
	s.metrics["treasury"] = 439.0
	var why := sys.validate(ActionRequest.make("LOAN_REPAY", {"loan": s.loans[0].id}), s)
	assert_eq(String(why["key"]), "order.refused.loan_short")
	assert_eq(_refused(ActionRequest.make("LOAN_REPAY", {"loan": 999})), "order.refused.no_such_loan")

func test_a_gold_or_months_that_is_not_whole_is_refused() -> void:
	_rich_harrow()
	s.metrics["treasury"] = 10000.0
	assert_eq(_refused(ActionRequest.make("LOAN_BORROW", {"lender": "Harrow", "gold": 10.5,
		"security": {"manor": _manor_worth(100)}})), "order.refused.bad_gold_amount")
	assert_eq(_refused(ActionRequest.make("REALM_GIFT", {"kingdom": "corwyn", "gold": 10.5})), "order.refused.bad_gold")
	assert_eq(_refused(ActionRequest.make("TRIBUTE_SET", {"kingdom": "corwyn", "gold": 10.5, "months": 3})),
		"order.refused.bad_tribute")
	assert_eq(_refused(ActionRequest.make("TRIBUTE_SET", {"kingdom": "corwyn", "gold": 10, "months": 10.5})),
		"order.refused.bad_tribute")

func test_loans_read_back_bit_exact() -> void:
	_rich_harrow()
	_ok(ActionRequest.make("LOAN_BORROW", {"lender": "Harrow", "gold": 400, "security": {"manor": _manor_worth(400)}}))
	_ok(ActionRequest.make("LOAN_BORROW", {"lender": "guilds", "gold": 10, "security": {"tariff": _town()}}))
	var d := s.to_dict()
	var back := GameState.from_dict(d)
	assert_eq(StateRecord.save_list(back.loans), StateRecord.save_list(s.loans))
	assert_eq(back.loan_next_id, s.loan_next_id)
	assert_eq(JSON.stringify(back.to_dict()), JSON.stringify(d))

func test_an_old_save_has_no_loans() -> void:
	var d := s.to_dict()
	d.erase("loans")
	d.erase("loan_next_id")
	var old := GameState.from_dict(d)
	assert_eq(old.loans, [])
	assert_eq(old.loan_next_id, 0)

## An older save names the lender `lender` and marks a default with a flag: the loan is the same
## one, and what is left of it is still owed.
func test_an_older_saves_loans_are_owed_as_before() -> void:
	var d := s.to_dict()
	var old := {"id": "i4", "lender": "guilds", "sum": "i500", "repay": "i600", "from_tick": "i1", "due_tick": "i13",
		"security": {"kind": "tariff", "burg": _town()}, "warned": "i1", "defaulted": false, "left": "i0"}
	d["loans"] = [old, old.merged({"id": "i5", "defaulted": true, "left": "i70"}, true)]
	var loans := GameState.from_dict(d).loans
	assert_eq(loans.map(func(loan: CrownLoan) -> Array: return [loan.to, loan.from_tick, loan.due_tick, loan.status, loan.owed()]),
		[["guilds", 1, 13, "open", 600], ["guilds", 1, 13, "broken", 70]])
	assert_eq(loans[1].extra, {}, "nothing of the old row is left over")


## The security a page offers (CrownLoans.default_security): for a house the
## crown's least valuable manor outside a town worth the sum; for the guilds
## and a realm a tariff only; {} when nothing is worth it; a pledged one is
## passed over.
func test_the_default_security_follows_the_lender() -> void:
	var manor := _manor_worth(100)
	assert_eq(CrownLoans.default_security(data, s, "Harrow", 100), {"manor": manor})
	var town := CrownLoans.default_security(data, s, CrownLoans.GUILDS, 1)
	assert_true(town.has("tariff"), "the guilds take a tariff: %s" % str(town))
	var realm := String(s.realms.keys()[0])
	assert_eq(CrownLoans.default_security(data, s, realm, 1), town, "a realm likewise")
	assert_eq(CrownLoans.default_security(data, s, CrownLoans.GUILDS, 1000000000), {})
	var held := CrownLoan.new()
	held.security = CrownLoan.Security.of_manor(manor)
	s.loans.append(held)
	assert_ne(CrownLoans.default_security(data, s, "Harrow", 100), {"manor": manor}, "one security backs one loan")

## The securities a page offers follow the land as it stands: a town whose
## province the crown gains or loses is offered or not at the next read.
func test_the_securities_follow_the_crowns_land() -> void:
	var burg := _town()
	var province := MapManors.province_of(data, int(MapEconomy.burg_cells(data)[burg]), s)
	var offers := func() -> bool:
		return CrownLoans.securities(data, s, CrownLoans.GUILDS).any(
			func(e: CrownLoans.Pledge) -> bool: return e.security.words() == {"tariff": burg})
	assert_true(offers.call())
	for cell: int in MapManors.manors_of_province(data, province, s):
		MapManors.set_owner(data, s, cell, "Harrow", "a test sale")
	assert_false(offers.call(), "Harrow controls it now")
	for cell: int in MapManors.manors_of_province(data, province, s):
		MapManors.set_owner(data, s, cell, MapManors.crown(s), "a test sale")
	assert_true(offers.call(), "the crown's again")

## The crown's control stops at its realm: a town of a foreign province it
## only occupies backs no loan.
func test_an_occupied_foreign_town_backs_no_loan() -> void:
	var towns := MapEconomy.burg_cells(data)
	var foreign := ""
	for burg: String in towns:
		var code := MapManors.province_of(data, int(towns[burg]), s)
		if code != "" and MapOwnership.owner_of(data, s, code) != data.resolve_realm("player_realm"):
			foreign = burg
			break
	assert_ne(foreign, "")
	var province := MapManors.province_of(data, int(towns[foreign]), s)
	for cell: int in MapManors.manors_of_province(data, province, s):
		MapManors.set_owner(data, s, cell, MapManors.crown(s), "a test occupation")
	assert_eq(MapManors.controller_of(data, s, province), MapManors.crown(s))
	assert_eq(CrownLoans.security_worth(data, s, CrownLoan.Security.of_tariff(foreign)), 0)

func test_a_pages_borrow_order_stays_inside_its_budget() -> void:
	RealmCards.borrow_action(data, s, CrownLoans.GUILDS)   # warm the realm's month
	var ms := INF
	for i in 3:
		var t0 := Time.get_ticks_usec()
		RealmCards.borrow_action(data, s, CrownLoans.GUILDS)
		ms = minf(ms, float(Time.get_ticks_usec() - t0) / 1000.0)
	var ref := TimeBudget.reference_ms()
	gut.p("borrow order: %.2f ms = %.2f references of %.2f ms" % [ms, ms / ref, ref])
	assert_lt(ms / ref, BORROW_TRIPWIRE_REFS, "%.2f ms, %.2f references" % [ms, ms / ref])
