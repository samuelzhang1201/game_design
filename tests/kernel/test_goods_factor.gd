extends GutTest
## The factor's price (GoodsFactor, #1565): it falls with what the crown sells him and rises again as he
## sells it on, and the player reads it before he sells.

const SuiteData := preload("res://tests/suite_data.gd")

var data: DataRepository
var s: GameState
var sys: ActionSystem
var room: int
var a_month: int


func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 12345)
	sys = ActionSystem.new(data)
	room = int(data.bal("goods_factor_room"))
	a_month = int(data.bal("goods_factor_sells_on"))
	s.metrics["grain"] = 100000.0
	s.metrics["treasury"] = 100000.0


func __sell(gold: int, more := {}) -> int:
	var before := int(s.metrics["treasury"])
	var out := sys.execute(ActionRequest.make("GOODS_SELL", {"pool": "civil", "gold": gold}.merged(more)), s)
	assert_true(out.ok, str(out.error))
	return int(s.metrics["treasury"]) - before + int(OrderCost.gold_of(data, "GOODS_SELL"))


func __full(gold: int) -> float:
	return gold * (1.0 - data.bal("goods_trade_spread"))


func test_each_sale_lowers_the_price() -> void:
	var first := __sell(a_month)
	assert_eq(GoodsFactor.held(s, "civil"), a_month)
	var second := __sell(a_month)
	assert_lt(second, first)
	assert_eq(GoodsFactor.held(s, "strategic"), 0, "the other pool's price stands")


func test_a_little_sells_near_the_full_price_and_full_barns_far_under_it() -> void:
	assert_eq(__sell(100), roundi(__full(100) * (1.0 - (1.0 - data.bal("goods_factor_least_permille") / 1000.0) * 50.0 / room)))
	s.factor_stock.clear()
	assert_almost_eq(float(__sell(room)), __full(room) * (1000.0 + data.bal("goods_factor_least_permille")) / 2000.0, 1.0,
		"all at once brings the middle of the first price and the last")


func test_a_sale_brings_the_same_in_one_order_as_in_many() -> void:
	var at_once := GoodsFactor.pays(data, s, "civil", room, 750)
	var in_parts := 0
	for i in 10:
		@warning_ignore("integer_division")
		in_parts += __sell(room / 10)
	assert_almost_eq(in_parts, at_once, 5, "but for the rounding of each")


func test_full_barns_take_no_more() -> void:
	__sell(room)
	assert_eq(Msg.key_of(sys.validate(ActionRequest.make("GOODS_SELL", {"pool": "civil", "gold": 1}), s)),
		"order.refused.goods_factor_full")
	assert_eq(Msg.key_of(GoodsFactor.said(data, s, "civil", 750)), "goods.factor.barns_full")
	GoodsFactor.settle_month(data, s)
	assert_eq(GoodsFactor.room(data, s, "civil"), a_month)


func test_the_price_comes_back_month_by_month() -> void:
	__sell(a_month * 2 + 1)
	var low := GoodsFactor.price_of_hundred(data, s, "civil", 750)
	GoodsFactor.settle_month(data, s)
	assert_gt(GoodsFactor.price_of_hundred(data, s, "civil", 750), low)
	GoodsFactor.settle_month(data, s)
	GoodsFactor.settle_month(data, s)
	assert_eq(GoodsFactor.price_of_hundred(data, s, "civil", 750), 75)
	assert_true(s.factor_stock.is_empty(), "nothing is kept of a pool that is sold on")


## The realm's markets sell through the same factor: no king goes from market to market for a full price.
func test_a_sale_at_a_market_lowers_the_price_everywhere() -> void:
	var market := String(MarketSystem.realm_markets(data, s)[0])
	var before := MarketSystem.sell_price(data, s, market, "civil", 1000)
	__sell(1000, {"market": market})
	assert_lt(MarketSystem.sell_price(data, s, market, "civil", 1000), before)
	assert_lt(GoodsFactor.price_of_hundred(data, s, "civil", 750), 75)


## A building that brings him trade widens the market while it works on the crown's own land: he sells on
## more, holds more in the same measure, and so pays more for the same sale.
func test_a_building_widens_the_market() -> void:
	var cell := int(MapManors.manors_of_house(data, s, MapManors.crown(s))[0])
	var trade := data.manor_buildings["market"].yields.market
	assert_gt(trade, 0)
	__sell(2 * a_month)
	var low := GoodsFactor.price_of_hundred(data, s, "civil", 750)
	assert_eq(GoodsFactor.said_of_buildings(data, s), Msg.make("goods.factor.no_buildings"))
	assert_true(ManorBuildings.build(data, s, cell, "market", "test"))
	assert_eq(GoodsFactor.a_month(data, s), a_month + trade)
	@warning_ignore("integer_division")
	assert_eq(GoodsFactor.barns(data, s), room + trade * room / a_month)
	assert_gt(GoodsFactor.price_of_hundred(data, s, "civil", 750), low)
	assert_string_contains(Words.text(data, s, GoodsFactor.said_of_buildings(data, s)), str(trade))
	GoodsFactor.settle_month(data, s)
	assert_eq(GoodsFactor.held(s, "civil"), a_month - trade)


func test_a_building_that_idles_or_is_not_the_crowns_brings_nothing() -> void:
	var cell := int(MapManors.manors_of_house(data, s, MapManors.crown(s))[0])
	ManorBuildings.build(data, s, cell, "market", "test")
	s.idle_buildings[str(cell)] = ["market"]
	assert_eq(GoodsFactor.brought(data, s), 0, "it idles")
	s.idle_buildings.clear()
	s.manor_owner[str(cell)] = HouseContract.houses(data, s)[0]
	assert_eq(GoodsFactor.brought(data, s), 0, "it is a house's")


## The build menu says what such a building brings.
func test_a_buildings_tooltip_says_how_far_it_widens_the_market() -> void:
	for code: String in data.manor_buildings:
		var trade := data.manor_buildings[code].yields.market
		assert_eq(CardSlots.building_tooltip(data, code).contains("the factor sells on %d more a month" % trade), trade > 0, code)


## Every building that brings him trade is named where the player learns what would.
func test_the_card_names_the_buildings_that_widen_the_market() -> void:
	var text := Words.text(data, s, Msg.make("goods.factor.no_buildings")).to_lower()
	for code: String in data.manor_buildings:
		assert_eq(text.contains(Words.building_name(data, code).to_lower()), data.manor_buildings[code].yields.market > 0, code)


func test_the_price_as_it_stands_survives_a_save() -> void:
	__sell(1234)
	var read := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(read.factor_stock, s.factor_stock)
	var old := s.to_dict()
	old.erase("factor_stock")
	assert_true(GameState.from_dict(old).factor_stock.is_empty(), "an older save opens with the full price")


## What the menu says before the sale is what the sale brings, and why.
func test_the_ledger_says_what_a_sale_brings_and_why() -> void:
	__sell(2000)
	var rows := Ledger.actions_for(data, "type:civil_goods", s).filter(
		func(row: LedgerOrder) -> bool: return row.action_code == "GOODS_SELL")
	assert_gt(rows.size(), 1, "a little and much")
	for row: LedgerOrder in rows:
		var line: Dictionary = Ledger.line_of(data, s, row, "type:civil_goods")
		var hint: Dictionary = Ledger.hint_of(data, s, row, "type:civil_goods")
		assert_eq(Msg.key_of(hint), "goods.factor.barns_fill")
		assert_string_contains(Words.text(data, s, hint), "2,000")
		var trial := s.copy()
		var before := int(trial.metrics["treasury"])
		sys.execute(ActionRequest.make(row.action_code, row.params_on("type:civil_goods")), trial)
		assert_eq(int(line["params"]["gold"]), int(trial.metrics["treasury"]) - before)


func test_the_stores_card_says_the_price() -> void:
	__sell(2000)
	var card := LedgerCards.entry(data, s, "type:civil_goods", Ledger.galaxy(data, s, {}))
	assert_true(Array(Words.each(data, s, card.lines)).any(func(line: String) -> bool: return line.contains("2,000 of what you sold him")), str(card.lines))


## The Steward offers no more than the factor sells on in a month, and says the price.
func test_the_steward_offers_what_the_market_bears() -> void:
	var offers: Array = SuggestionGenerator.new(data, sys)._candidates_for({"metric": "treasury", "value": 0.0, "line": 1.0}, s).filter(
		func(sug: Dictionary) -> bool: return (sug["request"] as ActionRequest).action_code == "GOODS_SELL")
	assert_eq(offers.size(), 1)
	assert_lte(int((offers[0]["request"] as ActionRequest).params["gold"]), a_month)
	assert_string_contains(Words.text(data, s, offers[0]["tradeoff"]), "75 gold for 100")
	__sell(room)
	assert_eq(SuggestionGenerator.new(data, sys)._candidates_for({"metric": "treasury", "value": 0.0, "line": 1.0}, s).filter(
		func(sug: Dictionary) -> bool: return (sug["request"] as ActionRequest).action_code == "GOODS_SELL").size(), 0, "with full barns, nothing")
