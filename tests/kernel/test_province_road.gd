extends SessionTest
const SuiteData := preload("res://tests/suite_data.gd")
## A province's road (ProvinceRoads): the crown's manors there pay more, the king pays for it from his
## own purse, and has his gold back in about a year.

var data: DataRepository
var state: GameState
var home := ""


func before_each() -> void:
	data = SuiteData.repo()
	state = SuiteData.campaign(data, 42)
	state.metrics["lord_gold"] = 60000.0
	home = ProvinceRoads.sites(data, state)[0]


func __order(province: String) -> ActionRequest:
	return ActionRequest.make(RealmOrders.WORKS, {"project": ProvinceRoads.PROJECT, "province": province})


func __why(province: String) -> String:
	return Msg.key_of(ActionSystem.new(data).validate(__order(province), state))


func __tax(of: GameState, province := home) -> int:
	return RealmEconomy.province(data, of, province).tax


## Only the crown's manors pay more, by the sum named beforehand, and the manors make up the province.
func test_the_crowns_manors_bring_what_was_said() -> void:
	var gain := ProvinceRoads.gain_of(data, state, home)
	var before := {}
	for cell: int in MapManors.manors_of_province(data, home, state):
		before[cell] = int(ManorEconomy.line_of(data, state, cell, state.tick)["tax"])
	var province := __tax(state)
	ProvinceRoads.build(state, home)
	var more := 0
	for cell: int in before:
		var line := ManorEconomy.line_of(data, state, cell, state.tick)
		var by: int = int(line["tax"]) - int(before[cell])
		assert_eq(by, int(line["road"]))
		assert_true(by == 0 or MapManors.is_crowns(data, state, cell), "manor %d is not the crown's" % cell)
		more += by
	assert_gt(gain, 0)
	assert_eq(more, gain)
	assert_eq(__tax(state), province + gain, "the province is the sum of its manors")
	assert_eq(ProvinceRoads.gain_of(data, state, home), gain, "asked again, it is the same")


func test_only_that_province_is_worked_out_again() -> void:
	RealmEconomy.realm(data, state)
	var done := RealmEconomy.compute_count
	ProvinceRoads.build(state, home)
	assert_false(RealmEconomy.is_warm(data, state))
	RealmEconomy.realm(data, state)
	assert_eq(RealmEconomy.compute_count - done, 1)


func test_the_king_pays_from_his_own_purse() -> void:
	var price := ProvinceRoads.price_of(data, state, home)
	var before := state.metrics.duplicate()
	assert_eq(price, ProvinceRoads.gain_of(data, state, home) * int(data.bal("road_payback_months")))
	assert_eq(__why(home), "")
	var out := ActionSystem.new(data).execute(__order(home), state)
	assert_true(out.ok)
	assert_eq(state.metrics["lord_gold"], before["lord_gold"] - price)
	assert_eq(state.metrics["treasury"], before["treasury"], "nothing from the treasury")
	assert_eq(state.province_road, {home: state.tick} as Dictionary[String, int])


func test_what_refuses_a_road() -> void:
	assert_eq(__why("nowhere"), "order.refused.road_where")
	assert_eq(__why(""), "order.refused.road_where")
	var foreign := ""
	var bare := ""
	for code: String in data.provinces:
		if MapOwnership.owner_of(data, state, code) != data.resolve_realm("player_realm"):
			foreign = code
		elif ProvinceRoads.gain_of(data, state, code) == 0:
			bare = code
	assert_eq(__why(foreign), "order.refused.road_where")
	assert_eq(__why(bare), "order.refused.road_no_manors")
	assert_eq(__why(data.provinces[home].label.to_upper()), "", "a typed order may name it")
	state.metrics["treasury"] = 0.0
	assert_eq(__why(home), "", "the treasury has no part in it")
	state.metrics["lord_gold"] = ProvinceRoads.price_of(data, state, home) - 1.0
	assert_eq(__why(home), "order.refused.road_purse_short")
	ProvinceRoads.build(state, home)
	assert_eq(__why(home), "order.refused.road_stands")
	assert_false(home in ProvinceRoads.sites(data, state))


## Two reigns of the same seed, one with a road built on its first day: the gold is back in about a year.
func test_a_road_is_paid_back_in_about_a_year() -> void:
	var with_road := state.copy()
	assert_true(ActionSystem.new(data).execute(__order(home), with_road).ok)
	assert_lt(with_road.metrics["lord_gold"], state.metrics["lord_gold"])
	var months := 0
	while with_road.metrics["lord_gold"] < state.metrics["lord_gold"] and months < 24:
		months += 1
		TickEngine.new(data).advance(state)
		TickEngine.new(data).advance(with_road)
	gut.p("the road in %s cost %d and was paid back in %d months" % [home, ProvinceRoads.price_of(data, with_road, home), months])
	assert_between(months, 10, 14)


## What the king owns there now is what the road helps: the gain falls as he sells.
func test_a_manor_sold_brings_him_nothing_from_the_road() -> void:
	ProvinceRoads.build(state, home)
	var gain := ProvinceRoads.gain_of(data, state, home)
	for cell: int in MapManors.manors_of_province(data, home, state):
		if int(ManorEconomy.line_of(data, state, cell, state.tick)["road"]) > 0:
			state.manor_owner[str(cell)] = "Somebody"
			assert_eq(int(ManorEconomy.line_of(data, state, cell, state.tick)["road"]), 0)
			break
	assert_lt(ProvinceRoads.gain_of(data, state, home), gain)


func test_the_steward_proposes_the_best_road_the_king_can_pay() -> void:
	var generator := SuggestionGenerator.new(data, ActionSystem.new(data))
	var roads := func() -> Array:
		return generator._standing_menu(state).filter(func(sug: Dictionary) -> bool: return sug["pitch_key"] == "build_road")
	assert_eq(roads.call()[0]["request"].params["province"], home)
	var said := Words.text(data, state, roads.call()[0]["tradeoff"])
	assert_string_contains(said, data.provinces[home].label)
	assert_string_contains(said, Msg.grouped(ProvinceRoads.price_of(data, state, home)))
	state.metrics["lord_gold"] = 0.0
	assert_eq(roads.call(), [], "none that he cannot pay")


func test_the_typed_order_is_told_where_a_road_can_be_built() -> void:
	assert_string_contains(PromptBuilder.action_catalog(state, data), "  %s: %s" % [home, data.provinces[home].label])


func test_a_save_keeps_the_roads() -> void:
	ProvinceRoads.build(state, home)
	var saved := state.to_dict()
	assert_eq(GameState.from_dict(saved).province_road, state.province_road)
	assert_eq(GameState.from_dict(JSON.parse_string(JSON.stringify(saved))).province_road, state.province_road)
	saved.erase("province_road")
	saved["metrics"]["road_income_bonus"] = 4.0
	var old := GameState.from_dict(saved)
	assert_eq(old.province_road.size(), 0, "a save from before the roads")
	assert_false(old.metrics.has("road_income_bonus"))
