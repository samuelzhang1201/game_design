extends GutTest
## What the random pool pays, asks for and reads, against the realm it plays in
## (game_story/RANDOM_EVENTS.md, "Amounts"): its gold and goods in the crown's months, the
## two thresholds, and the events that follow a raised tariff and a real loan.

const SuiteData := preload("res://tests/suite_data.gd")

## An amount is worth reading and never cripples: between these shares of a month.
const LEAST := 0.03
const MOST := 1.0

var data: DataRepository
var s: GameState
var es: EventSystem


func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 44)
	ForeignCourts.ensure(data, s)
	es = EventSystem.new(data)
	s.event_state["scheduled"] = []


func _choice(event_id: String, choice_id: String) -> Dictionary:
	for c: Dictionary in data.event_choices:
		if String(c["event_id"]) == event_id and String(c["choice_id"]) == choice_id:
			return c
	return {}


## The amounts of a choice's ops of one pool: "gold" or "grain".
func _amounts(choice: Dictionary, pool: String) -> Array:
	var out: Array = []
	for raw: String in String(choice["effects"]).split(";", false):
		var p := raw.strip_edges().split(":")
		if p[0] == "gold" and pool == "gold":
			out.append(float(p[1]))
		elif pool == "grain" and p.size() > 2 and p[1] in ["grain", "metrics.grain"]:
			out.append(float(p[2]))
	return out


## Opens the event and answers it.
func _answer(event_id: String, choice_id: String) -> Dictionary:
	s.event_state["scheduled"] = [{"event_id": event_id, "due_tick": s.tick}]
	es.roll(s)
	assert_eq(String(s.pending_event.get("event_id", "")), event_id)
	return es.apply_choice(choice_id, s)


func _offered(event_id: String) -> Array:
	s.event_state["scheduled"] = [{"event_id": event_id, "due_tick": s.tick}]
	es.roll(s)
	return (s.pending_event["choices"] as Array).map(func(c: Dictionary) -> String: return c["choice_id"])


## A guilds' loan on a town's revenue: `gold` borrowed. Returns the record.
func _loan(gold: int, lender := CrownLoans.GUILDS) -> Dictionary:
	return CrownLoans.borrow(data, s, lender, gold, _security())


func _security() -> Dictionary:
	for e: Dictionary in CrownLoans.securities(data, s, CrownLoans.GUILDS):
		return e["security"]
	return {}


## The crown's month: the dues of the houses and the trade tolls.
func test_the_pools_gold_and_goods_are_shares_of_the_crowns_month() -> void:
	var gold := float(RealmEconomy.purses(data, s)["realm_share"]["tax"])
	for toll: Dictionary in MarketSystem.settle_month(data, s):
		gold += float(toll["delta"])
	var goods := float(RealmEconomy.purses(data, s)["realm_share"]["civil"])
	gut.p("a month: %d gold, %d goods" % [gold, goods])
	for c: Dictionary in data.event_choices:
		var name := "%s/%s" % [c["event_id"], c["choice_id"]]
		for x: float in _amounts(c, "gold"):
			assert_between(absf(x) / gold, LEAST, MOST, "%s: %d gold" % [name, x])
		for x: float in _amounts(c, "grain"):
			assert_between(absf(x) / goods, LEAST, MOST, "%s: %d goods" % [name, x])


func test_grain_bought_abroad_costs_what_the_factor_asks() -> void:
	var buy := _choice("ev_06", "buy")
	var price: float = _amounts(buy, "grain")[0] * (1.0 + data.bal("goods_trade_spread"))
	assert_almost_eq(-float(_amounts(buy, "gold")[0]), price, price * 0.01)


## A short chest and a short granary are one thing to the whole game: under the
## line the Bond of the Louthton draws (chapter_branches.csv).
func test_a_short_pool_is_one_under_the_bonds_line() -> void:
	for pair: Array in [["ev_06", "grain"], ["ev_18", "treasury"]]:
		var trigger := String(data.events_by_id[pair[0]]["trigger"])
		for rule: Dictionary in data.chapter_branches["c0_br_ending"]:
			for clause: String in String(rule["requires"]).split("&"):
				if clause.begins_with(pair[1] + ">"):
					assert_string_contains(trigger, "%s<%s" % [pair[1], clause.get_slice(">", 1)])


func test_the_bread_riots_never_take_more_than_the_granary_holds() -> void:
	s.metrics["grain"] = 100.0
	_answer("ev_24", "grain")
	assert_eq(float(s.metrics["grain"]), 0.0)


func test_saying_nothing_of_the_cloak_calls_in_no_loan() -> void:
	_answer("ev_02", "ignore")
	assert_eq(s.event_state["scheduled"], [])


func test_the_salt_road_follows_a_raised_tariff_and_not_a_cut() -> void:
	var trigger := String(data.events_by_id["ev_07"]["trigger"])
	var now := int(LawSystem.decreed(data, s, "tariff_rate"))
	assert_false(TriggerDsl.evaluate(trigger, s, data), "nothing decreed")
	LawSystem.decree(data, s, "tariff_rate", str(now - 1))
	assert_false(TriggerDsl.evaluate(trigger, s, data), "a cut")
	LawSystem.decree(data, s, "tariff_rate", str(now))
	assert_true(TriggerDsl.evaluate(trigger, s, data), "raised")
	s.tick += 13
	assert_false(TriggerDsl.evaluate(trigger, s, data), "over a year ago")


func test_the_loan_called_in_is_the_largest_not_in_default() -> void:
	assert_eq(CrownLoans.to_call(s), {})
	assert_false(TriggerDsl.evaluate("in_debt", s, data))
	var small := _loan(300)
	var large := _loan(500)
	assert_eq(CrownLoans.to_call(s), large)
	large["defaulted"] = true
	large["left"] = 5000
	assert_eq(CrownLoans.to_call(s), small)
	small["defaulted"] = true
	small["left"] = 1
	assert_eq(CrownLoans.to_call(s), {}, "a loan in default is already being paid down")
	assert_false(TriggerDsl.evaluate("in_debt", s, data))


func test_paying_in_full_pays_the_loan_the_crown_has() -> void:
	var loan := _loan(1000)
	s.metrics["treasury"] = 5000.0
	var opinion := (s.characters[ActionSystem.GUILDMASTER] as Character).opinion
	var out := _answer("ev_18", "pay")
	assert_eq(int(s.metrics["treasury"]), 5000 - int(loan["repay"]))
	assert_eq(s.loans, [])
	assert_gt((s.characters[ActionSystem.GUILDMASTER] as Character).opinion, opinion, "a loan repaid is remembered")
	assert_true((out["effects"] as Array).any(func(e: Dictionary) -> bool:
		return e["kind"] == "metric" and e["metric"] == "treasury" and int(e["delta"]) == -int(loan["repay"])))


func test_paying_is_offered_only_to_a_chest_that_holds_the_sum() -> void:
	var loan := _loan(1000)
	s.metrics["treasury"] = float(loan["repay"]) - 1.0
	assert_eq(_offered("ev_18"), ["renegotiate", "default"])
	s.pending_event = {}
	s.metrics["treasury"] = float(loan["repay"])
	assert_eq(_offered("ev_18"), ["pay", "renegotiate", "default"])


func test_new_terms_are_a_new_year_and_the_lenders_gift_once_more() -> void:
	var loan := _loan(1000)
	s.tick += 5
	s.metrics["treasury"] = 100.0
	var owed := int(loan["repay"])
	var gift := CrownLoans.gift_permille(data, CrownLoans.lender_regard(data, s, CrownLoans.GUILDS))
	loan["warned"] = 2
	_answer("ev_18", "renegotiate")
	assert_eq(int(s.metrics["treasury"]), 100, "no gold passes")
	@warning_ignore("integer_division")  # floored once, as the loan's own
	assert_eq(int(loan["repay"]), owed * (1000 + gift) / 1000)
	assert_eq(int(loan["due_tick"]), s.tick + int(data.bal("loan_term_months")))
	assert_eq(int(loan["warned"]), 0, "the lender writes again before the new term")
	assert_eq(s.loans.size(), 1)


func test_a_lender_who_would_not_lend_gives_no_new_terms() -> void:
	_loan(1000)
	s.metrics["treasury"] = 0.0
	(s.characters[ActionSystem.GUILDMASTER] as Character).opinion = int(data.bal("loan_min_regard")) - 1
	assert_eq(_offered("ev_18"), ["default"])


func test_defaulting_keeps_the_gold_and_the_town_pays() -> void:
	var loan := _loan(1000)
	s.metrics["treasury"] = 5000.0
	var legitimacy := float(s.metrics["legitimacy"])
	_answer("ev_18", "default")
	assert_eq(int(s.metrics["treasury"]), 5000, "the gold stays")
	assert_true(bool(loan["defaulted"]))
	assert_eq(int(loan["left"]), int(loan["repay"]))
	assert_lt(float(s.metrics["legitimacy"]), legitimacy)
	assert_eq(String((s.missives[-1]["title"] as Dictionary)["key"]), "letter.title.loan_defaulted")
	CrownLoans.settle_month(data, s, 100000)
	assert_lt(int(s.metrics["treasury"]), 5000, "the town's month goes to the lender")


## The answer may come weeks after the question: a loan repaid meanwhile is
## not paid twice, and a chest emptied meanwhile pays what it holds.
func test_an_answer_given_late_finds_the_loan_as_it_is() -> void:
	var loan := _loan(1000)
	s.metrics["treasury"] = 5000.0
	_offered("ev_18")
	CrownLoans.repay(data, s, int(loan["id"]))
	es.apply_choice("pay", s)
	assert_eq(int(s.metrics["treasury"]), 5000)
	loan = _loan(1000)
	_offered("ev_18")
	s.metrics["treasury"] = 200.0
	es.apply_choice("pay", s)
	assert_eq(int(s.metrics["treasury"]), 0)
	assert_eq(int(loan["left"]), int(loan["repay"]) - 200)
