extends GutTest
const CrownSiege := preload("res://tests/crown_siege.gd")
## The page of the king's own siege (SiegePage): whose it is, what the men's work buys, and the orders
## it offers with their price.

var siege: CrownSiege


func before_each() -> void:
	siege = CrownSiege.new("walls")
	siege.besiege([siege.near])
	siege.besiege([siege.far])
	siege.until_open()


func _page(code: String) -> SiegePage:
	return SiegePage.of(siege.repo, siege.state, code)


func _buys(tactic: String, men: int) -> Dictionary:
	return SiegePage.buys(siege.repo, siege.state, siege.town, tactic, men)


func test_a_unit_before_the_town_has_the_page_and_no_other() -> void:
	var page := _page(siege.near)
	assert_eq(page.town, siege.town)
	assert_eq(page.men, SiegeTactics.pool(siege.repo, siege.state, Siege.of_town(siege.state, siege.town)))
	assert_eq(page.works.map(func(work: SiegePage.Work) -> String: return work.tactic), ["blockade", "bombard", "ladders", "engines"])
	assert_eq(page.works[0].men, page.men, "undivided, all of them blockade")
	var other: String = siege.state.regiments.keys().filter(func(code: String) -> bool: return not code in [siege.near, siege.far])[0]
	assert_null(_page(other))


func test_the_folio_says_that_the_unit_besieges_the_town() -> void:
	var told: Array = WarFolio.brief(siege.repo, siege.state, siege.near)["rows"].map(func(row: Dictionary) -> Variant: return row.values())
	assert_true(told.any(func(row: Array) -> bool: return Msg.make("army.folio.besieging", {"town": siege.town}) in row), str(told))


## Before he orders a storm the king sees the odds, as far as he knows the garrison, and how many
## days the ladders still need.
func test_the_page_says_the_odds_and_the_ladders_days() -> void:
	var rec := Siege.edit_of(siege.state, Siege.of_town(siege.state, siege.town))
	rec.alloc = {"ladders": 100}
	rec.set_ladders(TownMilitia.works_rule(siege.repo, siege.state, siege.town).ladder_man_days - 250)
	var stands := _page(siege.near).stands
	var keys := stands.map(Msg.key_of)
	assert_has(keys, "letter.siege.odds")
	assert_has(keys, "letter.siege.ladders_days")
	assert_eq(stands[keys.find("letter.siege.ladders_days")]["params"]["days"], 3)


func test_each_figure_says_what_it_buys() -> void:
	var rec := siege.record()
	assert_eq(_buys("ladders", 0), Msg.make("siege.buys.nothing"))
	assert_eq(_buys("ladders", 100), Msg.make("siege.buys.ladders", {"days": 15}), "1,500 days' work for walls")
	assert_eq(_buys("engines", 100), Msg.make("siege.buys.engine", {"days": 3, "gold": 50}))
	assert_eq(_buys("blockade", 200)["params"]["closed"], 1)
	assert_eq(_buys("blockade", 199)["params"]["closed"], 0)
	assert_eq(_buys("blockade", 100000)["params"]["closed"], 1, "one unit closes one way")
	Siege.edit_of(siege.state, Siege.of_town(siege.state, siege.town)).set_ladders(1500)
	assert_eq(_buys("ladders", 0), Msg.make("siege.buys.ladders_ready"))
	assert_eq(rec.town, siege.town)


func test_the_quotes_are_the_orders_with_their_price() -> void:
	var plan := SiegePage.plan_quote(siege.repo, siege.state, siege.town, {"ladders": 100})
	assert_eq(plan.reason, Msg.ok())
	assert_eq([plan.filing_gold, plan.courier_gold, plan.local], [int(OrderCost.gold_of(siege.repo, "SIEGE_PLAN")), 0, true])
	assert_eq(siege.give(plan.requests[0]), Msg.ok())
	assert_eq(_page(siege.near).works[2].men, 100)
	assert_eq(SiegePage.storm_quote(siege.repo, siege.state, siege.town).reason,
		Msg.make("order.refused.siege_no_way_in", {"town": siege.town}))


func test_an_order_on_the_road_is_told() -> void:
	siege.repo.balance["king_command_radius_m"] = 1.0
	siege.give(SiegePage.plan_quote(siege.repo, siege.state, siege.town, {"ladders": 100}).requests[0])
	assert_eq(_page(siege.near).riding, [Msg.make("siege.page.riding_plan")] as Array[Dictionary])


func test_lifting_the_siege_calls_every_task_off() -> void:
	var quote := SiegePage.lift_quote(siege.repo, siege.state, siege.town)
	assert_eq(quote.requests.size(), 2, "one order besieged with each regiment")
	assert_eq(quote.reason, Msg.ok())
	for request in quote.requests:
		assert_eq(siege.give(request), Msg.ok())
	siege.day()
	assert_null(siege.record())
	assert_eq(SiegePage.lift_quote(siege.repo, siege.state, siege.town).reason, Msg.make("order.refused.siege_none", {"town": siege.town}))
