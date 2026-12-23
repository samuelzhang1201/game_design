extends GutTest
## Gifts and tribute (ECONOMY_SYSTEM.md §7, §8): REALM_GIFT and TRIBUTE_SET,
## and the tribute ForeignCourts.settle_month pays after the men's pay.

const SuiteData := preload("res://tests/suite_data.gd")

var data: DataRepository
var s: GameState
var sys: ActionSystem

func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 44)
	ForeignCourts.ensure(data, s)
	sys = ActionSystem.new(data)

func _realm_treasury(kingdom: String) -> float:
	return float(WorldLedger.value_of(data, s, "economy.kingdoms.%s.treasury" % kingdom))

func _gift(kingdom: String, gold: int) -> void:
	var req := ActionRequest.make("REALM_GIFT", {"kingdom": kingdom, "gold": gold})
	assert_true(Msg.is_ok(sys.validate(req, s)), "the gift is allowed")
	sys.execute(req, s)

func test_a_gift_of_one_months_income_is_worth_ten() -> void:
	var gold := ForeignCourts.month_income(data, s, "corwyn")
	assert_gt(gold, 0)
	s.metrics["treasury"] = float(gold * 3)
	var was := ForeignCourts.standing(s, "corwyn")
	var theirs := _realm_treasury("corwyn")
	assert_eq(ForeignCourts.gift_worth(data, s, "corwyn", gold), 10)
	_gift("corwyn", gold)
	assert_eq(ForeignCourts.standing(s, "corwyn"), was + 10)
	assert_eq(int(s.metrics["treasury"]), gold * 2)
	assert_almost_eq(_realm_treasury("corwyn"), theirs + gold, 0.001)

func test_a_gift_is_worth_no_more_than_twenty() -> void:
	var gold := ForeignCourts.month_income(data, s, "corwyn")
	assert_eq(ForeignCourts.gift_worth(data, s, "corwyn", gold * 5), 20)

func test_a_second_gift_in_the_year_is_worth_less() -> void:
	var gold := ForeignCourts.month_income(data, s, "corwyn")
	s.metrics["treasury"] = float(gold * 3)
	_gift("corwyn", gold)
	var was := ForeignCourts.standing(s, "corwyn")
	_gift("corwyn", gold)
	assert_eq(ForeignCourts.standing(s, "corwyn"), was + 7, "floor(10 x 750 / 1000)")
	s.tick += Calendar.TICKS_PER_YEAR
	assert_eq(ForeignCourts.gift_worth(data, s, "corwyn", gold), 10, "a year on, the gifts are forgotten")

func _tribute(kingdom: String, gold: int, months: int) -> void:
	var req := ActionRequest.make("TRIBUTE_SET", {"kingdom": kingdom, "gold": gold, "months": months})
	assert_true(Msg.is_ok(sys.validate(req, s)), "the tribute is allowed")
	sys.execute(req, s)

func _no_route_drift() -> void:
	s.closed_routes = data.kingdoms.keys()

func test_tribute_paid_raises_standing_three_and_costs_legitimacy() -> void:
	_no_route_drift()
	s.metrics["treasury"] = 1000.0
	_tribute("corwyn", 100, 3)
	var treasury := int(s.metrics["treasury"])
	var legit := float(s.metrics["legitimacy"])
	var was := ForeignCourts.standing(s, "corwyn")
	ForeignCourts.settle_month(data, s)
	assert_eq(ForeignCourts.standing(s, "corwyn"), was + 3)
	assert_almost_eq(float(s.metrics["legitimacy"]), legit - 1.0, 0.001)
	assert_eq(int(s.metrics["treasury"]), treasury - 100)
	var t: Dictionary = s.realms["corwyn"]["tribute"]
	assert_eq(int(t["months_left"]), 2)
	assert_eq(ForeignCourts.tribute_row(s, "corwyn"), {"paid": 1, "last_tick": s.tick})

func test_tribute_ends_after_its_term() -> void:
	s.metrics["treasury"] = 1000.0
	_tribute("corwyn", 100, 3)
	for i in 3:
		ForeignCourts.settle_month(data, s)
	assert_eq(s.realms["corwyn"]["tribute"], {})

func test_a_short_month_pays_what_it_can_and_breaks_the_row() -> void:
	_no_route_drift()
	s.metrics["treasury"] = 1000.0
	_tribute("corwyn", 100, 3)
	ForeignCourts.settle_month(data, s)
	s.metrics["treasury"] = 40.0
	var theirs := _realm_treasury("corwyn")
	var was := ForeignCourts.standing(s, "corwyn")
	ForeignCourts.settle_month(data, s)
	assert_eq(int(s.metrics["treasury"]), 0)
	assert_eq(int(ForeignCourts.tribute_row(s, "corwyn")["paid"]), 0)
	assert_eq(int(s.realms["corwyn"]["tribute"]["months_left"]), 1)
	assert_eq(ForeignCourts.standing(s, "corwyn"), was)
	var refill := int((float(int(data.bal("foreign_treasury_months")) * ForeignCourts.month_income(data, s, "corwyn"))
		- (theirs + 40.0)) * data.bal("foreign_treasury_refill_permille") / 1000.0)
	assert_almost_eq(_realm_treasury("corwyn"), theirs + 40.0 + refill, 0.001, "the 40 paid reach their treasury")

func test_tribute_zero_ends_it() -> void:
	_tribute("corwyn", 100, 3)
	_tribute("corwyn", 0, 0)
	assert_eq(s.realms["corwyn"]["tribute"], {})

func test_the_orders_are_refused_as_they_should_be() -> void:
	s.metrics["treasury"] = 500.0
	var own := data.resolve_realm("player_realm")
	var cases := [
		["REALM_GIFT", {"kingdom": "nowhere", "gold": 10}, "order.refused.no_such_realm"],
		["REALM_GIFT", {"kingdom": own, "gold": 10}, "order.refused.no_such_realm"],
		["REALM_GIFT", {"kingdom": "corwyn", "gold": 0}, "order.refused.bad_gold"],
		["REALM_GIFT", {"kingdom": "corwyn", "gold": 501}, "order.refused.bad_gold"],
		["REALM_GIFT", {"kingdom": "corwyn", "gold": "ten"}, "order.refused.bad_gold"],
		["TRIBUTE_SET", {"kingdom": "nowhere", "gold": 10, "months": 3}, "order.refused.no_such_realm"],
		["TRIBUTE_SET", {"kingdom": "corwyn", "gold": -1, "months": 3}, "order.refused.bad_tribute"],
		["TRIBUTE_SET", {"kingdom": "corwyn", "gold": 10, "months": 0}, "order.refused.bad_tribute"],
		["TRIBUTE_SET", {"kingdom": "corwyn", "gold": 0, "months": 0}, "order.refused.no_tribute"],
	]
	for c: Array in cases:
		assert_eq(Msg.key_of(sys.validate(ActionRequest.make(c[0], c[1]), s)), c[2], str(c[1]))
	assert_true(Msg.is_ok(sys.validate(ActionRequest.make("REALM_GIFT", {"kingdom": "corwyn", "gold": 500}), s)))


func test_ending_a_tribute_pleases_the_militarists() -> void:
	var ending := OpinionDrift.signature_for(data, "TRIBUTE_SET", {"kingdom": "corwyn", "gold": 0})
	assert_eq(float(ending["militarism"]), 30.0)
	assert_eq(float(ending["expansionism"]), 10.0)
	var paying := OpinionDrift.signature_for(data, "TRIBUTE_SET", {"kingdom": "corwyn", "gold": 100, "months": 3})
	assert_eq(float(paying["militarism"]), -30.0)
	var typed := OpinionDrift.signature_for(data, "TRIBUTE_SET", {"kingdom": "corwyn", "gold": 0.0})
	assert_eq(float(typed["militarism"]), 30.0, "a typed order's 0.0 ends it too")

## A whole month on a kernel: a tribute larger than the chest takes only what
## the men's pay leaves.
func test_tribute_is_paid_after_the_mens_pay() -> void:
	var repo := SuiteData.loaded()
	var k := Kernel.new(repo)
	_run(k, &"adopt_state", [SuiteData.campaign(repo, 44)])
	_run(k, &"fixture", [func(st: GameState) -> void:
		ForeignCourts.set_tribute(repo, st, "corwyn", 100000000, 3)])
	for d in Calendar.DAYS_PER_TICK:
		var out: Dictionary = _run(k, &"advance_day")
		assert_eq(out["status"], "complete", "the day %d plays through" % d)
	var wages := 0
	for id: String in k.state.military_events:
		if id.begins_with("military_wages:"):
			wages += int(k.state.military_events[id]["result"]["crown"])
	assert_gt(wages, 0, "the crown paid its men this month")
	for code: String in k.state.regiments:
		assert_eq(int((k.state.regiments[code] as Dictionary).get("owed", 0)), 0, "%s is paid" % code)
	var t: Dictionary = k.state.realms["corwyn"]["tribute"]
	assert_eq(int(t["months_left"]), 2)
	assert_eq(int(ForeignCourts.tribute_row(k.state, "corwyn")["paid"]), 0, "the tribute month is short")

func _run(k: Kernel, kind: StringName, args: Array = []) -> Variant:
	var id := k.post(kind, args)
	k.step()
	for out: Dictionary in k.drain_outbox():
		if int(out["id"]) == id:
			return out["reply"]
	return null

## --- the reserve stays home (ECONOMY_SYSTEM.md §7 War; PROLOGUE_ACTS.md §4.1) ---

func _host_row(code: String) -> Dictionary:
	for row: Dictionary in data.raid_hosts:
		if String(row["host_code"]) == code:
			return row
	return {}

## Steps the hosts' minds on the host's appear_day.
func _on_crossing_day(code: String) -> void:
	var day := int(_host_row(code)["appear_day"])
	s.tick = (day - 1) / Calendar.DAYS_PER_TICK + 1
	s.day = day - (s.tick - 1) * Calendar.DAYS_PER_TICK
	assert_eq(s.absolute_day(), day)
	EnemyAi.step_day(data, s)

## A run of n full months of tribute, the last in the month before the
## reserve's crossing.
func _paid_in_row(n: int) -> void:
	ForeignCourts.set_tribute(data, s, "corwyn", 100, 6)
	var day := int(_host_row("raid_reserve")["appear_day"])
	s.realms["corwyn"]["tribute_row"] = {"paid": n, "last_tick": (day - 1) / Calendar.DAYS_PER_TICK}

func _flags() -> Array:
	return s.event_state["flags"]

func test_three_months_of_tribute_before_the_crossing_keep_the_reserve_home() -> void:
	_paid_in_row(3)
	assert_eq(ForeignCourts.keeps_home(data, s, "raid_reserve"), "tribute")
	assert_eq(ForeignCourts.keeps_home(data, s, "raid_main"), "", "the main host always comes")
	_on_crossing_day("raid_reserve")
	assert_eq(String(s.ai_hosts["raid_reserve"]["mode"]), EnemyAi.MODE_ASSEMBLE)
	assert_ne(String(s.ai_hosts["raid_main"]["mode"]), EnemyAi.MODE_ASSEMBLE, "raid_main advances")
	_paid_in_row(0)
	s.day += 1
	EnemyAi.step_day(data, s)
	assert_eq(String(s.ai_hosts["raid_reserve"]["mode"]), EnemyAi.MODE_ASSEMBLE,
		"a host kept home on its day stays home for good")
	for code: String in EnemyAi.regiments_of(s, "raid_reserve"):
		assert_eq(String(s.foes[code]["order"]), ArmySystem.ORDER_STANDBY, "%s never sets out" % code)

func test_two_months_are_not_enough() -> void:
	_paid_in_row(2)
	assert_eq(ForeignCourts.keeps_home(data, s, "raid_reserve"), "")
	_on_crossing_day("raid_reserve")
	assert_ne(String(s.ai_hosts["raid_reserve"]["mode"]), EnemyAi.MODE_ASSEMBLE)

func test_the_closed_road_keeps_the_reserve_home_and_tribute_says_so() -> void:
	assert_eq(Msg.key_of(ForeignCourts.tribute_buys(data, s, "corwyn")), "realm.tribute.keeps_reserve")
	_flags().append("c0_smuggling_cut")
	assert_eq(ForeignCourts.keeps_home(data, s, "raid_reserve"), "road_closed")
	assert_eq(Msg.key_of(ForeignCourts.tribute_buys(data, s, "corwyn")), "realm.tribute.road_already_closed")
	_on_crossing_day("raid_reserve")
	assert_eq(String(s.ai_hosts["raid_reserve"]["mode"]), EnemyAi.MODE_ASSEMBLE)
	var other := ""
	for k: String in s.realms:
		if k != "corwyn":
			other = k
	assert_eq(ForeignCourts.tribute_buys(data, s, other), Msg.ok(), "no host of it to keep home")

func test_the_reserve_is_promised_away_before_it_has_come_to_its_camp() -> void:
	var pack := SuiteData.loaded()
	var early := SuiteData.campaign(pack, 44)
	assert_false(early.ai_hosts.has("raid_reserve"), "still in its quarters")
	assert_eq(Msg.key_of(ForeignCourts.tribute_buys(pack, early, "corwyn")), "realm.tribute.keeps_reserve")

func test_the_tribute_order_says_what_it_buys() -> void:
	_flags().append("c0_smuggling_cut")
	var out: Dictionary = sys.execute(ActionRequest.make("TRIBUTE_SET",
		{"kingdom": "corwyn", "gold": 100, "months": 3}), s)
	var keys: Array = []
	for e: Dictionary in out.get("effects", []):
		keys.append(Msg.key_of(e["reason"]))
	assert_has(keys, "realm.tribute.road_already_closed")

func test_a_pack_without_the_column_loads() -> void:
	assert_eq(String(_host_row("raid_reserve")["stays_if_flag"]), "c0_smuggling_cut")
	assert_eq(String(_host_row("raid_main")["stays_if_flag"]), "")
	_host_row("raid_reserve").erase("stays_if_flag")
	_flags().append("c0_smuggling_cut")
	assert_eq(ForeignCourts.keeps_home(data, s, "raid_reserve"), "", "a row without the column always comes")

## Sets the clock to the last day of the month before the host's crossing.
func _month_before_crossing(code: String, months_back: int) -> void:
	var day := int(_host_row(code)["appear_day"])
	s.tick = (day - 1) / Calendar.DAYS_PER_TICK + 1 - months_back
	s.day = Calendar.DAYS_PER_TICK

func test_a_three_month_tribute_that_ends_before_the_crossing_keeps_the_reserve_home() -> void:
	_no_route_drift()
	s.metrics["treasury"] = 1000.0
	_tribute("corwyn", 100, 3)
	for back in [3, 2, 1]:
		_month_before_crossing("raid_reserve", back)
		ForeignCourts.settle_month(data, s)
	assert_eq(s.realms["corwyn"]["tribute"], {}, "the term is over")
	assert_eq(int(ForeignCourts.tribute_row(s, "corwyn")["paid"]), 3, "the row outlives the term")
	_on_crossing_day("raid_reserve")
	assert_eq(String(s.ai_hosts["raid_reserve"]["mode"]), EnemyAi.MODE_ASSEMBLE)
	assert_eq(String(s.ai_hosts["raid_reserve"]["kept_home"]), "tribute")

func test_a_month_without_tribute_breaks_the_row() -> void:
	_no_route_drift()
	s.metrics["treasury"] = 1000.0
	_tribute("corwyn", 100, 3)
	for back in [4, 3, 2]:
		_month_before_crossing("raid_reserve", back)
		ForeignCourts.settle_month(data, s)
	_month_before_crossing("raid_reserve", 1)
	ForeignCourts.settle_month(data, s)
	assert_eq(int(ForeignCourts.tribute_row(s, "corwyn")["paid"]), 0)
	assert_eq(ForeignCourts.keeps_home(data, s, "raid_reserve"), "")

func test_a_row_that_ended_months_before_the_crossing_does_not_count() -> void:
	s.realms["corwyn"]["tribute_row"] = {"paid": 5, "last_tick": 2}
	assert_eq(ForeignCourts.keeps_home(data, s, "raid_reserve"), "", "a streak from long ago")

func test_changing_the_amount_keeps_the_row() -> void:
	_no_route_drift()
	s.metrics["treasury"] = 1000.0
	_tribute("corwyn", 100, 3)
	ForeignCourts.settle_month(data, s)
	_tribute("corwyn", 150, 3)
	assert_eq(int(ForeignCourts.tribute_row(s, "corwyn")["paid"]), 1)
	_tribute("corwyn", 0, 0)
	assert_eq(int(ForeignCourts.tribute_row(s, "corwyn")["paid"]), 1, "ending it keeps the row until the next month")

func test_too_few_months_left_before_the_crossing_buys_nothing() -> void:
	_month_before_crossing("raid_reserve", 2)
	assert_eq(Msg.key_of(ForeignCourts.tribute_buys(data, s, "corwyn")), "realm.tribute.too_late")
	_month_before_crossing("raid_reserve", 3)
	assert_eq(Msg.key_of(ForeignCourts.tribute_buys(data, s, "corwyn")), "realm.tribute.keeps_reserve")

func test_a_row_already_running_counts_toward_the_months_left() -> void:
	_month_before_crossing("raid_reserve", 2)
	s.realms["corwyn"]["tribute_row"] = {"paid": 1, "last_tick": s.tick - 1}
	assert_eq(Msg.key_of(ForeignCourts.tribute_buys(data, s, "corwyn")), "realm.tribute.keeps_reserve")

func test_a_reserve_kept_home_or_past_its_day_is_promised_nothing() -> void:
	s.ai_hosts["raid_reserve"]["kept_home"] = "tribute"
	assert_eq(ForeignCourts.tribute_buys(data, s, "corwyn"), Msg.ok(), "kept home already")
	s.ai_hosts["raid_reserve"].erase("kept_home")
	_month_before_crossing("raid_reserve", -1)
	assert_gt(s.absolute_day(), int(_host_row("raid_reserve")["appear_day"]))
	assert_eq(ForeignCourts.tribute_buys(data, s, "corwyn"), Msg.ok(), "its day has passed")

func test_the_months_tribute_is_a_line_of_the_months_report() -> void:
	_no_route_drift()
	s.metrics["treasury"] = 1000.0
	ForeignCourts.set_tribute(data, s, "corwyn", 100, 3)
	var lines := ForeignCourts.settle_month(data, s)
	assert_eq(lines.size(), 1)
	assert_eq(String(lines[0]["metric"]), "treasury")
	assert_almost_eq(float(lines[0]["delta"]), -100.0, 0.001)
	assert_eq(Msg.key_of(lines[0]["reason"]), "realm.reason.tribute")
	ForeignCourts.set_tribute(data, s, "corwyn", 100, 3)
	s.tick = 0
	var r := TickEngine.new(data).advance(s)
	var keys: Array = r.metric_deltas.map(func(d: Dictionary) -> String: return Msg.key_of(d["reason"]))
	assert_has(keys, "realm.reason.tribute", "the tick engine reports it")
