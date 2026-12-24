extends GutTest
## The king's two orders against a faction (COUNCIL_SYSTEM.md, "Factions"): what he may concede
## (FACTION_NEGOTIATE) and whom he may buy (FACTION_SPLIT), what each moves and what it costs.

const SuiteData := preload("res://tests/suite_data.gd")

const DUKE := "char_duke_tomas"
const CORINA := "char_lady_corina"
const EDGAR := "char_lord_edgar"
const QUEEN := "char_queen"
const PARTY := "half_brother"

var data: DataRepository
var s: GameState
var sys: ActionSystem


func before_all() -> void:
	data = SuiteData.repo()
	sys = ActionSystem.new(data)


## Month 17: the petition has been heard and refused, and Lady Corina and Lord Edgar stand
## with the Duke, he within reach of the king's gold and she not.
func before_each() -> void:
	s = SuiteData.campaign(data, 7)
	s.tick = 17
	s.metrics["treasury"] = 20000.0
	LawSystem.impose(data, s, "tax_rate", "5")
	LawSystem.impose(data, s, "church_policy", "none")
	FactionSystem.found(data, s, PARTY, "petition", 75, [CORINA, EDGAR])
	__party().heard["petition"] = 16
	__party().members[EDGAR].commitment = 45


func __party() -> Faction:
	return s.factions[PARTY]


func __goes(who: String) -> int:
	return __party().members[who].commitment


func __negotiate(terms: String) -> ActionRequest:
	return ActionRequest.make("FACTION_NEGOTIATE", {"faction": PARTY, "terms": terms})


func __split(who: String) -> ActionRequest:
	return ActionRequest.make("FACTION_SPLIT", {"faction": PARTY, "character": who})


func __why(req: ActionRequest) -> String:
	return Msg.key_of(sys.validate(req, s))


## The order's effects in the ledger's words.
func __ledger(outcome: OrderOutcome) -> String:
	return Words.text(data, s, OrderPipeline.describe_effects(outcome.effects, data))


func test_nothing_is_open_before_the_demand_is_heard() -> void:
	__party().heard.clear()
	assert_eq(__why(__negotiate("all")), "order.refused.no_such_faction", "nor may a refusal tell him that there is one")
	assert_eq(__why(__split(EDGAR)), "order.refused.no_such_faction")
	__party().told = "grumbling"
	assert_eq(__why(__negotiate("all")), "order.refused.faction_unheard")
	assert_eq(__why(__split(EDGAR)), "order.refused.faction_unheard")
	assert_eq(FactionOrders.offers(data, s, PARTY), [])


func test_nothing_is_open_where_no_faction_stands() -> void:
	FactionSystem.end(data, s, PARTY, "over")
	assert_eq(__why(__negotiate("all")), "order.refused.no_such_faction")
	assert_eq(__why(__split(EDGAR)), "order.refused.no_such_faction")
	assert_eq(__why(ActionRequest.make("FACTION_SPLIT", {"character": EDGAR})), "order.refused.no_such_faction")


func test_a_faction_is_known_by_its_name_too() -> void:
	assert_eq(__why(ActionRequest.make("FACTION_SPLIT", {"faction": "the duke's party", "character": EDGAR})), "")


func test_the_demand_is_the_first_one_not_met() -> void:
	assert_eq([FactionOrders.demand(data, s, PARTY).law, FactionOrders.demand(data, s, PARTY).value], ["tax_rate", "3"])
	LawSystem.impose(data, s, "tax_rate", "2")
	assert_eq([FactionOrders.demand(data, s, PARTY).law, FactionOrders.demand(data, s, PARTY).value], ["church_policy", "endow"])
	LawSystem.impose(data, s, "church_policy", "endow")
	assert_null(FactionOrders.demand(data, s, PARTY))
	assert_eq(__why(__negotiate("all")), "order.refused.faction_asks_nothing")


func test_half_of_a_demand_is_half_of_the_way() -> void:
	assert_eq(FactionOrders.demand(data, s, PARTY).half, "4")
	LawSystem.impose(data, s, "tax_rate", "8")
	assert_eq(FactionOrders.demand(data, s, PARTY).half, "6", "never more than half: from 8 toward 3")
	LawSystem.impose(data, s, "tax_rate", "4")
	assert_eq(FactionOrders.demand(data, s, PARTY).half, "", "one step has no half")
	assert_eq(__why(__negotiate("part")), "order.refused.faction_no_half")
	LawSystem.impose(data, s, "tax_rate", "3")
	assert_eq(FactionOrders.demand(data, s, PARTY).half, "", "nor has a yes or a no")
	assert_eq(__why(__negotiate("some")), "order.refused.faction_bad_terms")


func test_giving_all_cools_everybody() -> void:
	var before := int(s.characters[CORINA].opinion)
	var duke := int(s.characters[DUKE].opinion)
	var stood := float(s.metrics["legitimacy"])
	var out := sys.execute(__negotiate("all"), s)
	assert_eq(LawSystem.decreed(data, s, "tax_rate"), "3")
	assert_gt(s.couriers.size(), 0, "it rides out like any decree")
	assert_eq([__goes(DUKE), __goes(CORINA), __goes(EDGAR)], [45, 45, 15])
	assert_gt(int(s.characters[CORINA].opinion), before)
	assert_eq(int(s.characters[DUKE].opinion), duke, "he did not want the tax, he wants the crown")
	assert_lt(float(s.metrics["legitimacy"]), stood)
	assert_string_contains(__ledger(out), "Lady Corina")


func test_giving_half_parts_the_moderate_from_the_determined() -> void:
	sys.execute(__negotiate("part"), s)
	assert_eq(LawSystem.decreed(data, s, "tax_rate"), "4")
	assert_eq([__goes(DUKE), __goes(CORINA), __goes(EDGAR)], [80, 80, 30])


## What the council thinks of a law is the same however the law came about.
func test_the_council_judges_the_law_and_the_bargain() -> void:
	var out := sys.execute(__negotiate("all"), s)
	var labels: Array = out.drift.map(func(d: Change.OfOpinion) -> String: return Msg.key_of(d.reason["params"]["label"]))
	assert_has(labels, "data.action.faction_negotiate.label")
	assert_has(labels, "data.action.law_set.label")


func test_a_concession_the_chancery_cannot_send_is_refused() -> void:
	s.metrics["treasury"] = 3.0
	assert_eq(__why(__negotiate("all")), "order.refused.law_no_gold")
	s.metrics["treasury"] = 20000.0
	s.law_cooldown["tax_rate"] = 19
	assert_eq(__why(__negotiate("all")), "order.refused.law_cooldown")


func test_a_member_who_is_bought_leaves_and_his_house_has_the_gold() -> void:
	HouseContract.ensure(data, s)
	var price := FactionOrders.price_of(data, s, PARTY, EDGAR)
	var purse := int(s.houses["Harrow"]["purse"])
	var chest := float(s.metrics["treasury"])
	var tie := float(RelationshipGraph.edge(s, DUKE, EDGAR).get("sentiment", 0.0))
	var his := int(s.characters[EDGAR].opinion)
	var duke := int(s.characters[DUKE].opinion)
	var out := sys.execute(__split(EDGAR), s)
	assert_false(__party().members.has(EDGAR))
	assert_has(__party().left, EDGAR, "they will not have him back")
	assert_eq(int(s.houses["Harrow"]["purse"]), purse + price)
	assert_eq(float(s.metrics["treasury"]), chest - price - 30, "the price and the go-between")
	assert_gt(int(s.characters[EDGAR].opinion), his)
	assert_lt(int(s.characters[DUKE].opinion), duke)
	assert_lt(float(RelationshipGraph.edge(s, DUKE, EDGAR)["sentiment"]), tie)
	assert_eq(__party().history.back()["kind"], "leave")
	assert_string_contains(__ledger(out), "Edgar")


func test_the_price_follows_what_he_brings() -> void:
	var price := FactionOrders.price_of(data, s, PARTY, EDGAR)
	__party().members[EDGAR].commitment = 30
	assert_lt(FactionOrders.price_of(data, s, PARTY, EDGAR), price, "a waverer is cheaper")
	FactionSystem.join(s, PARTY, "char_marshal", 30, "with his brother")
	var beside := FactionOrders.price_of(data, s, PARTY, EDGAR)
	FactionSystem.leave(data, s, PARTY, "char_marshal", "gone")
	assert_lt(beside, FactionOrders.price_of(data, s, PARTY, EDGAR), "his house's men stay while his brother does")


func test_one_who_is_too_far_in_is_not_for_sale() -> void:
	assert_eq(__why(__split(CORINA)), "order.refused.faction_not_for_sale")
	__party().members[CORINA].commitment = 59
	assert_eq(__why(__split(CORINA)), "")


func test_the_leader_is_never_for_sale() -> void:
	__party().members[DUKE].commitment = 10
	assert_eq(__why(__split(DUKE)), "order.refused.faction_leader")


## The refusal must not tell the king of a member he does not see.
func test_a_hidden_member_is_refused_like_a_stranger() -> void:
	FactionSystem.found(data, s, PARTY, "petition", 40, [])
	__party().members[QUEEN] = Faction.Member.new()
	__party().members[QUEEN].hidden = true
	var hers := sys.validate(__split(QUEEN), s)
	var his := sys.validate(__split("char_bard_corvin"), s)
	assert_eq(Msg.key_of(hers), "order.refused.faction_not_member")
	assert_eq(hers["key"], his["key"])
	assert_eq(hers["params"].keys(), his["params"].keys())
	assert_eq(FactionOrders.offers(data, s, PARTY).filter(func(o: OrderOffer) -> bool: return o.request.params.get("character", "") == QUEEN), [])
	__party().members[QUEEN].commitment = 90
	assert_false(__ledger(sys.execute(__negotiate("all"), s)).contains("Victoria"), "nor may the ledger")


func test_a_price_the_treasury_cannot_pay_is_refused() -> void:
	s.metrics["treasury"] = float(FactionOrders.price_of(data, s, PARTY, EDGAR) + 29)
	assert_eq(__why(__split(EDGAR)), "order.refused.no_gold")
	s.metrics["treasury"] += 1.0
	assert_eq(__why(__split(EDGAR)), "")


func test_the_offers_are_the_orders_the_king_can_see() -> void:
	var asked := FactionOrders.offers(data, s, PARTY).map(func(o: OrderOffer) -> String:
		return String(o.request.params.get("terms", o.request.params.get("character", ""))))
	assert_eq(asked, ["all", "part", CORINA, EDGAR])
	LawSystem.impose(data, s, "tax_rate", "4")
	assert_eq(FactionOrders.offers(data, s, PARTY).size(), 3, "no half to offer")


## The letter was written before Lady Corina signed; its orders are today's.
func test_the_letter_offers_what_can_be_done_now() -> void:
	FactionSystem.leave(data, s, PARTY, CORINA, "not yet")
	var letter := MissiveWriter.faction_stage(data, s, PARTY)
	FactionSystem.join(s, PARTY, CORINA, 50, "she signed")
	var orders := MissiveLog.actions_of(data, s, letter)
	assert_eq(orders.size(), 4)
	assert_true(orders.all(func(o: OrderOffer) -> bool: return o.allowed()))
	FactionSystem.end(data, s, PARTY, "over")
	assert_eq(MissiveLog.actions_of(data, s, letter), [])


## By orders alone, month by month: the king gives half, then all, and buys both.
func test_the_dukes_party_can_be_brought_down_to_the_duke() -> void:
	var months := 0
	while __party().member_ids() != [DUKE] and months < 12:
		for who: String in [EDGAR, CORINA]:
			if __why(__split(who)) == "":
				sys.execute(__split(who), s)
		if __party().members.has(CORINA) and __why(__negotiate("all")) == "":
			sys.execute(__negotiate("all"), s)
		s.tick += 1
		FactionSystem.settle_month(data, s)
		months += 1
	assert_eq(__party().member_ids(), [DUKE] as Array[String])
	assert_true(FactionSystem.stands(s, PARTY), "how it ends is the story's")
