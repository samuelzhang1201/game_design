extends GutTest
const CrownSiege := preload("res://tests/crown_siege.gd")
const SuiteData := preload("res://tests/suite_data.gd")
## What the king orders before a town he besieges (SiegeOrders): how the men are divided and that it is
## stormed. Each is paid, rides to the siege's commander, says why it is refused, and is asked again when it arrives.

var siege: CrownSiege
var repo: DataRepository
var town := ""


## The two regiments lie before a town of `works`.
func _set_out(works: String) -> void:
	siege = CrownSiege.new(works)
	repo = siege.repo
	town = siege.town
	siege.besiege([siege.near, siege.far])
	siege.until_open()
	for _i: int in 6:
		if SiegeGround.stationed(repo, siege.state, Siege.of_town(siege.state, town)).size() == 2:
			return
		siege.day()


func _plan(alloc: Dictionary) -> ActionRequest:
	return ActionRequest.make("SIEGE_PLAN", {"town": town, "alloc": alloc})


func _storm() -> ActionRequest:
	return ActionRequest.make("SIEGE_ASSAULT", {"town": town})


func _pool() -> int:
	return SiegeTactics.pool(repo, siege.state, Siege.of_town(siege.state, town))


func test_an_order_needs_a_siege_of_ours() -> void:
	siege = CrownSiege.new()
	town = siege.town
	for order: ActionRequest in [_plan({"blockade": 1}), _storm()]:
		assert_eq(siege.give(order), Msg.make("order.refused.siege_none", {"town": town}))
	siege.besiege([siege.near])
	siege.day()
	assert_eq(siege.give(_storm()), Msg.make("order.refused.siege_none", {"town": town}), "on the road they lie before no town")


func test_the_plan_is_refused_with_its_reason() -> void:
	_set_out("walls")
	assert_eq(siege.give(_plan({"blockade": _pool() + 1})), Msg.make("siege.refused.too_many", {"planned": _pool() + 1, "men": _pool()}))
	assert_eq(siege.give(_plan({"mine": 10})), Msg.make("order.refused.not_built", {"action": SiegeTactics.word("mine")}), "no mines yet")
	assert_eq(Msg.key_of(siege.give(_plan({"ladders": -1}))), "siege.refused.not_whole")
	assert_eq(siege.record().alloc, {}, "nothing changed")


func test_the_men_are_divided_and_make_the_ladders() -> void:
	_set_out("walls")
	var before := float(siege.state.metrics["treasury"])
	assert_eq(siege.give(_storm()), Msg.make("order.refused.siege_no_way_in", {"town": town}), "no ladders, no breach")
	assert_eq(siege.give(_plan({"ladders": 200})), Msg.ok())
	assert_almost_eq(float(siege.state.metrics["treasury"]), before - OrderCost.gold_of(repo, "SIEGE_PLAN"), 0.01)
	siege.day()
	assert_eq(siege.record().ladders, 200, "a day's work a man")
	repo.siege_tactics["walls"].ladder_man_days = 400
	siege.day()
	assert_true(SiegeStorm.possible(repo, siege.state, siege.record()))
	assert_eq(siege.give(_storm()), Msg.ok())
	assert_eq(siege.give(_storm()), Msg.make("order.refused.siege_storm_ordered", {"town": town}), "once is enough")


func test_the_kings_storm_is_fought_and_takes_the_town() -> void:
	_set_out("town")
	SuiteData.only_tier(repo, "defender_routed")
	assert_eq(siege.give(_storm()), Msg.ok(), "an open town at any time")
	siege.day()
	assert_true(siege.state.battles.is_empty(), "it goes in on the morrow")
	siege.day()
	var fought := siege.engine.day_battles.filter(func(e: Dictionary) -> bool: return e["kind"] == "start" and e["town"] == town)
	assert_eq(fought.size(), 1, "one battle at the town")
	for _i: int in 6:
		if siege.state.occupations.has(town):
			break
		siege.day()
	assert_eq(MapOwnership.town_holder(repo, siege.state, town), repo.resolve_realm("player_realm"))


func test_a_storm_thrown_back_waits_for_another_order() -> void:
	_set_out("town")
	SuiteData.only_tier(repo, "attacker_routed")
	assert_eq(siege.give(_storm()), Msg.ok())
	var told := 0
	for _i: int in 5:
		siege.day()
		told += siege.engine.day_siege.filter(func(e: Dictionary) -> bool: return e["kind"] == "siege_ours_repulsed").size()
	assert_eq(told, 1, "both were driven from the town, and that is told once")
	assert_not_null(siege.record(), "the siege goes on")
	assert_eq([siege.record().assault_due, siege.record().assault], [false, false], "nobody storms again by himself")


func test_a_courier_carries_it_to_the_commander_there() -> void:
	_set_out("town")
	repo.balance["king_command_radius_m"] = 1.0
	var lead := SiegeOrders.commander(repo, siege.state, town)
	var before := float(siege.state.metrics["treasury"])
	assert_eq(siege.give(_plan({"blockade": 100})), Msg.ok())
	assert_eq(siege.state.couriers.size(), 1)
	assert_eq(siege.state.couriers[0].target, lead)
	assert_almost_eq(float(siege.state.metrics["treasury"]),
		before - OrderCost.gold_of(repo, "SIEGE_PLAN") - CourierSystem.fee_gold(repo, CourierKind.ORDINARY), 0.01)
	assert_eq(siege.record().alloc, {}, "not before he arrives")
	var saved := GameState.from_dict(JSON.parse_string(JSON.stringify(siege.state.to_dict())))
	assert_eq(saved.to_dict(), siege.state.to_dict(), "a save keeps what he carries")
	for _i: int in 6:
		if siege.state.couriers.is_empty():
			break
		siege.day()
	assert_eq(siege.record().alloc.get("blockade"), 100)


func test_an_order_is_asked_again_when_it_arrives() -> void:
	_set_out("walls")
	var lead := SiegeOrders.commander(repo, siege.state, town)
	var rider := Courier.new(900, "", lead)
	assert_eq(CourierArrivals.deliver_one(repo, siege.state, rider, CourierOrder.Assault.new(town)).type, Delivery.LAPSED,
		"the ladders are lost by now")
	var men := _pool()
	assert_eq(CourierArrivals.deliver_one(repo, siege.state, rider, CourierOrder.SiegePlan.new(town, {"ladders": 50, "blockade": men})).type,
		Delivery.DELIVERED)
	assert_eq([siege.record().alloc["blockade"], siege.record().alloc["ladders"]], [men, 0], "cut to the men there are, the blockade last")
	var late := Courier.new(899, "", lead)
	assert_eq(CourierArrivals.deliver_one(repo, siege.state, late, CourierOrder.SiegePlan.new(town, {"ladders": 1})).type, Delivery.STALE)


func test_the_commander_reckons_the_odds_by_the_men_he_sees() -> void:
	_set_out("walls")
	var id := Siege.of_town(siege.state, town)
	var odds := SiegeStorm.odds(repo, siege.state, id)
	assert_between(SiegeStorm.known_odds(repo, siege.state, id), 1, 999)
	SpySystem.fact_of(repo, "foe_troops").round_to = 20000
	assert_lt(SiegeStorm.known_odds(repo, siege.state, id), odds, "he takes the few there for many")
	assert_eq(SiegeStorm.odds(repo, siege.state, id), odds)
	siege.state.foes.clear()
	assert_eq(SiegeStorm.known_odds(repo, siege.state, id), -1, "nobody defends it")
