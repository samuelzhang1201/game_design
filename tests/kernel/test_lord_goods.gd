extends GutTest
## The lord's own goods for the realm (LordGoods, MANOR_SYSTEM.md §5e, #1566): into the treasury, to the
## people, to a town's army stores, all at the factor's price of the day.

const SuiteData := preload("res://tests/suite_data.gd")
const GIFT := 1000

var data: DataRepository
var s: GameState
var sys: ActionSystem


func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 12345)
	sys = ActionSystem.new(data)
	s.metrics["lord_civil"] = 20000.0
	s.metrics["treasury"] = 1000.0


func __give(more: Dictionary) -> OrderOutcome:
	return sys.execute(ActionRequest.make("GOODS_GIVE", {"gold": GIFT}.merged(more)), s)


func __refused(code: String, params: Dictionary) -> String:
	return Msg.key_of(sys.validate(ActionRequest.make(code, params), s))


func test_his_own_goods_sell_into_the_treasury() -> void:
	var grain: float = s.metrics["grain"]
	var paid := LordGoods.worth(data, s, GIFT)
	assert_true(sys.execute(ActionRequest.make("GOODS_SELL", {"pool": "civil", "gold": GIFT, "from": "lord"}), s).ok)
	assert_eq(int(s.metrics["lord_civil"]), 20000 - GIFT)
	assert_eq(float(s.metrics["grain"]), grain, "the crown's grain is not touched")
	assert_eq(int(s.metrics["treasury"]), 1000 + paid - 1)


func test_the_people_thank_him_for_what_it_would_fetch() -> void:
	var before: float = s.metrics["peasant_contentment"]
	var first := LordGoods.thanks(data, s, GIFT)
	assert_gt(first, 0.0)
	assert_true(__give({"to": "people"}).ok)
	assert_almost_eq(float(s.metrics["peasant_contentment"]), before + first, 0.001)
	assert_eq(int(s.metrics["lord_civil"]), 20000 - GIFT)
	assert_lt(LordGoods.thanks(data, s, GIFT), first, "the next gift is worth less")


func test_a_towns_stores_take_what_it_would_fetch() -> void:
	TownStores.reconcile(data, s)
	var town := TownStores.depot(data, s)
	var units := TownStores.stock_of(s, town).crown
	var stores := int(s.metrics["strategic"])
	var worth := LordGoods.worth(data, s, GIFT)
	assert_true(__give({"to": "town", "town": town}).ok)
	assert_eq(TownStores.stock_of(s, town).crown, units + worth * TownStores.units_per_gold(data))
	assert_eq(int(s.metrics["strategic"]), stores + worth)
	TownStores.reconcile(data, s)
	assert_eq(int(s.metrics["strategic"]), stores + worth, "the towns and the purse agree")


## One market for the crown's grain, his own goods and his gifts.
func test_gifts_and_sales_share_the_factors_barns() -> void:
	s.metrics["grain"] = 50000.0
	assert_true(__give({"to": "people"}).ok)
	assert_eq(GoodsFactor.held(s, "civil"), GIFT)
	var room := GoodsFactor.room(data, s, "civil")
	assert_eq(__refused("GOODS_SELL", {"pool": "civil", "gold": room + 1}), "order.refused.goods_factor_full")
	assert_true(sys.execute(ActionRequest.make("GOODS_SELL", {"pool": "civil", "gold": room}), s).ok)
	assert_eq(__refused("GOODS_GIVE", {"gold": 1, "to": "people"}), "order.refused.goods_factor_full")


func test_what_is_refused() -> void:
	assert_eq(__refused("GOODS_GIVE", {"gold": 0, "to": "people"}), "order.refused.bad_gold_amount")
	assert_eq(__refused("GOODS_GIVE", {"gold": 10}), "order.refused.give_to_whom")
	assert_eq(__refused("GOODS_GIVE", {"gold": 10, "to": "town", "town": "nowhere"}), "order.refused.not_realm_town")
	s.metrics["lord_civil"] = 5.0
	assert_eq(__refused("GOODS_GIVE", {"gold": 10, "to": "people"}), "order.refused.lord_goods_low")
	assert_eq(__refused("GOODS_SELL", {"pool": "civil", "gold": 10, "from": "lord"}), "order.refused.lord_goods_low")


## Every line the LEDGER offers says what it comes to, and is an order the kernel takes.
func test_the_ledger_offers_all_three() -> void:
	s.metrics["lord_civil"] = 20000.0
	var town := "town:" + TownStores.depot(data, s)
	for node: String in ["type:civil_goods", town]:
		var rows := Ledger.actions_for(data, node, s).filter(func(row: LedgerOrder) -> bool:
			return row.action_code == "GOODS_GIVE" or row.params.contains("from=lord"))
		assert_gt(rows.size(), 0, node)
		for row: LedgerOrder in rows:
			assert_eq(sys.validate(ActionRequest.make(row.action_code, row.params_on(node)), s), Msg.ok())
			assert_string_contains(Words.text(data, s, Ledger.hint_of(data, s, row, node)), "75 gold for 100")
			assert_true(sys.execute(ActionRequest.make(row.action_code, row.params_on(node)), s.copy()).ok)


## The king is the crown and a lord: a line says whose goods it moves, and to which town.
func test_a_line_names_whose_goods_they_are() -> void:
	var house := "House %s's" % MapManors.crown(s)
	var depot := TownStores.depot(data, s)
	for node: String in ["type:civil_goods", "type:strategic_goods", "town:" + depot]:
		for row: LedgerOrder in Ledger.actions_for(data, node, s):
			if not row.action_code.begins_with("GOODS_"):
				continue
			var text := Words.text(data, s, Ledger.line_of(data, s, row, node))
			var his := row.action_code == "GOODS_GIVE" or row.params.contains("from=lord")
			assert_string_contains(text, house if his else "the crown")
			assert_false(text.contains("{"), text)
			if row.params.contains("to=town"):
				assert_string_contains(text, data.burg_label(depot))


func test_the_council_proposes_them() -> void:
	s.metrics["grain"] = 0.0
	var gen := SuggestionGenerator.new(data, sys)
	var codes := func(metric: String) -> Array:
		return gen._candidates_for({"metric": metric, "value": 0.0, "line": 1.0}, s).map(
			func(sug: Dictionary) -> String: return SuggestionGenerator.order_key(sug["request"]))
	assert_has(codes.call("treasury"), "GOODS_SELL:civil:lord")
	assert_has(codes.call("peasant_contentment"), "GOODS_GIVE:people")
