extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## Supply lines: the road, eligibility, interception (spec 2026-10-07-army-supply-lines §3.2, §3.5).

var repo: DataRepository
var s: GameState

func before_each() -> void:
	repo = SuiteData.repo()
	s = SuiteData.campaign(repo, 42)


func after_each() -> void:
	MarchPath.forget()

func _land() -> String:
	var codes: Array = s.regiments.keys()
	codes.sort()
	for c in codes:
		if String(Units.row(repo, String(c)).get("is_naval", "0")) != "1":
			return String(c)
	return ""

func test_the_road_runs_from_the_town_to_the_column() -> void:
	var code := _land()
	var town: String = TownStores.realm_towns(repo, s)[0]
	var route := SupplyLines.road_px(repo, s, code, town)
	assert_true(route.size() >= 2)
	var b: Dictionary = repo.burgs[town]
	assert_almost_eq(route[0].distance_to(Vector2(float(b["x"]), float(b["y"]))), 0.0, 1.0)
	assert_almost_eq(route[route.size() - 1].distance_to(
		ArmyRoute.position_of(repo, s, Units.row(repo, code))), 0.0, 1.0)

func test_wagon_days_round_up_and_are_at_least_one() -> void:
	var per := int(repo.bal("supply_wagon_km_per_day"))
	assert_eq(SupplyLines.wagon_days(repo, 0), 1)
	assert_eq(SupplyLines.wagon_days(repo, per), 1)
	assert_eq(SupplyLines.wagon_days(repo, per + 1), 2)

func test_a_town_within_reach_is_eligible_and_a_far_one_says_why() -> void:
	var code := _land()
	var e := SupplyLines.eligibility(repo, s, code)
	assert_false(e.is_empty())
	var max_days := int(repo.bal("supply_point_max_days"))
	var some_ok := false
	for town: String in e:
		var km := SupplyLines.road_km(repo, SupplyLines.road_px(repo, s, code, town))
		var ok := SupplyLines.wagon_days(repo, km) <= max_days
		assert_eq(Msg.is_ok(e[town]), ok, town)
		some_ok = some_ok or ok
	assert_true(some_ok, "the town it stands in is always within reach")

func test_no_hostile_regiment_no_cut() -> void:
	var code := _land()
	var town: String = TownStores.realm_towns(repo, s)[0]
	assert_eq(SupplyLines.cut_point(repo, s, SupplyLines.road_px(repo, s, code, town)), {})

func test_a_hostile_regiment_on_the_road_cuts_it() -> void:
	var code := _land()
	var town: String = TownStores.realm_towns(repo, s)[0]
	var route := SupplyLines.road_px(repo, s, code, town)
	# make a foreign kingdom an Enemy and stand one of its regiments on the road's midpoint
	var realm := repo.resolve_realm("player_realm")
	var foe := ""
	var army := ArmySystem.roster(repo, s)
	var codes := army.keys()
	codes.sort()
	for c: String in codes:
		if String(army[c]["kingdom_code"]) != realm and String(army[c].get("is_naval", "0")) != "1":
			foe = c
			break
	var foe_reg: Dictionary = army[foe]
	@warning_ignore("integer_division")
	var mid := route[route.size() / 2]
	foe_reg["x"] = mid.x
	foe_reg["y"] = mid.y
	repo.world_table("political", "diplomacy")["%s>%s" % [realm, String(foe_reg["kingdom_code"])]] = {"stance": "Enemy"}
	s.realms[String(foe_reg["kingdom_code"])]["band"] = "Enemy"
	var cut := SupplyLines.cut_point(repo, s, route)
	assert_false(cut.is_empty())
	assert_eq(String(cut["by"]), String(foe_reg["kingdom_code"]))

func test_the_lines_survive_the_save() -> void:
	s.supply_lines["x"] = {"town": "t", "rate": 1000, "state": SupplyLines.FLOWING}
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(String(SupplyLines.line(back, "x")["state"]), SupplyLines.FLOWING)

func test_day_fee_milli_is_the_months_draw_over_the_road_a_day() -> void:
	var code := _land()
	var town: String = TownStores.realm_towns(repo, s)[0]
	var km := SupplyLines.road_km(repo, SupplyLines.road_px(repo, s, code, town))
	var use := ArmyStores.supply_use(repo, Units.row(repo, code), s)
	var milli := int(repo.bal("supply_cart_milligold_per_unit_km"))
	@warning_ignore("integer_division")
	var want := use * 1200 / 1000 * km * milli / Calendar.DAYS_PER_TICK
	assert_eq(SupplyLines.day_fee_milli(repo, s, code, town, 1200), want)
	assert_eq(SupplyLines.day_fee_milli(repo, s, code, town, 1200, km), want, "a given length is the road's")
	assert_eq(SupplyLines.day_fee_milli(repo, s, code, town, 1200, 0), 0, "no road, no fee")

## Final review 4: under a gold a day the three rates still read apart, in
## tenths of a gold, on a road of 100 km or more.
func test_the_three_rates_read_three_fees_on_a_long_road() -> void:
	var codes: Array = s.regiments.keys()
	codes.sort()
	for c in codes:
		var reg := Units.row(repo, String(c))
		if String(reg.get("is_naval", "0")) == "1":
			continue
		for town: String in TownStores.realm_towns(repo, s):
			var km := SupplyLines.road_km(repo, SupplyLines.road_px(repo, s, String(c), town))
			if km < 100:
				continue
			var words: Array = []
			for rate: int in SupplyLines.RATES:
				words.append(SupplyLines.gold_words(SupplyLines.day_fee_milli(repo, s, String(c), town, rate, km)))
			assert_ne(words[0], words[1], str(words))
			assert_ne(words[1], words[2], str(words))
			assert_ne(String(words[1]), "0.0", "not nothing")
			return
	fail_test("no road of 100 km from a realm town")

func test_gold_words_read_tenths() -> void:
	assert_eq(SupplyLines.gold_words(0), "0.0")
	assert_eq(SupplyLines.gold_words(361), "0.4")
	assert_eq(SupplyLines.gold_words(12345), "12.3")


# --- the supply town chosen on the march's confirm (spec 2026-10-08-war-room-draw-orders ruling 13)

func test_the_road_between_a_town_and_any_point() -> void:
	var code := _land()
	var town: String = TownStores.realm_towns(repo, s)[0]
	var here := ArmyRoute.position_of(repo, s, Units.row(repo, code))
	assert_eq(SupplyLines.road_between_px(repo, town, here), SupplyLines.road_px(repo, s, code, town),
		"to where the column stands it is the line's own road")
	var b: Dictionary = repo.burgs[town]
	var far := here + Vector2(30, 10)
	var route := SupplyLines.road_between_px(repo, town, far)
	assert_almost_eq(route[0].distance_to(Vector2(float(b["x"]), float(b["y"]))), 0.0, 1.0)
	assert_almost_eq(route[route.size() - 1].distance_to(far), 0.0, 0.001, "it ends ON the point")


func test_a_march_supply_town_must_reach_the_column_now_and_the_end() -> void:
	var code := _land()
	var here := ArmyRoute.position_of(repo, s, Units.row(repo, code))
	var now := SupplyLines.eligibility(repo, s, code)
	assert_eq(SupplyLines.march_eligibility(repo, s, code, here), SupplyLines.mark_ahead(repo, s, code, now.duplicate()),
		"a march that ends where it stands: the same towns, less those ahead")
	repo.balance["supply_point_max_days"] = 1000
	repo.balance["supply_ahead_km"] = 1000000   # the reach alone (no town ahead: ruling 20 is tested below)
	var lax := SupplyLines.march_eligibility(repo, s, code, here + Vector2(400, 0))
	for town: String in lax:
		assert_eq(lax[town], Msg.ok(), "within a thousand wagon days every town reaches")
	repo.balance["supply_point_max_days"] = int(SupplyLines.wagon_days(repo, 0))   # one day: only a very near town
	var end := here + Vector2(5000, 0)
	var strict := SupplyLines.march_eligibility(repo, s, code, end)
	for town: String in strict:
		if Msg.is_ok(SupplyLines.eligibility(repo, s, code)[town]):
			assert_eq(Msg.key_of(strict[town]), "order.refused.supply_too_far_end", "a town reaching the column now but not the end says so")


# --- never a town ahead of the column (spec 2026-10-08-war-room-draw-orders ruling 20)

## supply_ahead_km set so the tolerance is exactly 5 pack px.
func _tol5() -> void:
	repo.balance["supply_ahead_km"] = 5.0 * float(ArmyRoute.metres_per_pack_px(repo)) / 1000.0


func test_a_town_nearer_the_rear_or_within_the_tolerance_is_not_ahead() -> void:
	_tol5()
	var rear := Vector2(0, 0)
	var at := Vector2(100, 0)   # the column, 100 px from the capital
	assert_false(SupplyLines.is_ahead(repo, rear, at, Vector2(40, 0)), "60 px nearer the capital")
	assert_false(SupplyLines.is_ahead(repo, rear, at, Vector2(0, 100)), "equidistant from the capital")
	assert_false(SupplyLines.is_ahead(repo, rear, at, Vector2(104, 0)), "4 px farther, inside the 5 px tolerance")
	assert_false(SupplyLines.is_ahead(repo, rear, at, Vector2(105, 0)), "exactly the tolerance farther")


func test_a_town_farther_from_the_rear_than_the_tolerance_is_ahead() -> void:
	_tol5()
	var rear := Vector2(0, 0)
	var at := Vector2(100, 0)
	assert_true(SupplyLines.is_ahead(repo, rear, at, Vector2(106, 0)), "6 px farther")
	assert_true(SupplyLines.is_ahead(repo, rear, at, Vector2(0, 150)), "50 px farther, to the side")
	assert_true(SupplyLines.is_ahead(repo, rear, at, Vector2(-120, 0)), "the far side of the capital is still farther")


func test_a_retreat_is_supplied_from_the_home_side() -> void:
	_tol5()
	var rear := Vector2(0, 0)
	var at := Vector2(300, 0)   # far from home, marching HOME toward (50, 0)
	assert_false(SupplyLines.is_ahead(repo, rear, at, Vector2(120, 0)), "a town toward home, in the direction of travel: allowed")
	assert_true(SupplyLines.is_ahead(repo, rear, at, Vector2(380, 0)), "a town outward, behind the retreating column: the frontier")


func test_the_rear_order_puts_the_nearest_allowed_town_first_ties_toward_the_capital() -> void:
	var why := {"a": "", "b": "", "c": "ahead of the column", "d": "", "e": ""}
	var km := {"a": 30, "b": 12, "c": 2, "d": 12, "e": 40}
	var to_capital := {"a": 5.0, "b": 90.0, "c": 1.0, "d": 20.0, "e": 0.0}
	assert_eq(SupplyLines.rear_sorted(why, km, to_capital), ["d", "b", "a", "e", "c"],
		"12 km twice: d is nearer the capital; the forbidden town last")


func test_a_town_farther_from_the_capital_than_the_column_is_greyed_with_why() -> void:
	var code := _land()
	var here := ArmyRoute.position_of(repo, s, Units.row(repo, code))
	repo.balance["supply_point_max_days"] = 1000
	_tol5()
	var rear := CourierSystem.origin(repo, s)
	var now := SupplyLines.eligibility(repo, s, code)
	var tol := 5.0
	var checked := 0
	for town: String in now:
		if not Msg.is_ok(now[town]):
			continue
		var b: Dictionary = repo.burgs[town]
		var t := Vector2(float(b["x"]), float(b["y"]))
		var want := t.distance_to(rear) > here.distance_to(rear) + tol
		# whichever way the column marches: toward the town, away from it, or nowhere
		for dest: Vector2 in [t, here - (t - here), here]:
			var e := SupplyLines.march_eligibility(repo, s, code, dest)
			if Msg.key_of(e[town]) == "order.refused.supply_too_far_end":
				continue
			assert_eq(not Msg.is_ok(e[town]), want, town + " ahead only by distance from the capital")
			if want:
				assert_eq(e[town], Msg.make("order.refused.supply_ahead", {"town": town}))
		checked += 1
	assert_gt(checked, 0)


# --- the wagons go round ground a column cannot climb (
# 补给线没有遵守坡度绕道; spec 2026-10-10-march-slope-detour)

## An open grid over the whole pack with a scarp across the middle of the
## leg `a` -> `b` (whole metres): 13 cells square to it, the ends' own cells
## left open, so the straight leg is blocked and the way round is open.
func _scarp_across(a: Vector2i, b: Vector2i, wall := 180) -> MarchPath:
	var px := int(repo.bal("army_march_grid_px"))
	var cols := int(ceil(float(repo.map_info["width"]) / float(px)))
	var rows := int(ceil(float(repo.map_info["height"]) / float(px)))
	var cell_m := px * ArmyRoute.metres_per_pack_px(repo)
	var bytes := PackedByteArray()
	bytes.resize(cols * rows)
	bytes.fill(30)
	var mid := (Vector2(a) + Vector2(b)) * 0.5
	var across := (Vector2(b) - Vector2(a)).normalized().orthogonal()
	var ends := [Vector2i(a) / cell_m, Vector2i(b) / cell_m]
	for i in range(-6 * 4, 6 * 4 + 1):
		var c := Vector2i((mid + across * float(i) * float(cell_m) * 0.25) / float(cell_m))
		if not ends.has(c):
			bytes[c.y * cols + c.x] = wall
	var g := MarchPath.build(repo, cols, rows, cell_m, bytes, true)
	MarchPath.use(repo, g, true)
	return g


## The courier's grid with no ground steeper than the limit anywhere.
func _flat_grid() -> MarchPath:
	return _scarp_across(Vector2i(0, 0), Vector2i(0, 0), 30)


func test_the_off_road_leg_to_the_column_goes_round_a_scarp() -> void:
	var code := _land()
	var town: String = TownStores.realm_towns(repo, s)[0]
	var far := ArmyRoute.position_of(repo, s, Units.row(repo, code)) + Vector2(30, 10)
	_flat_grid()
	var before := SupplyLines.road_between_px(repo, town, far)
	var last := ArmyRoute.pack_to_metres(repo, before[before.size() - 2])
	var end := ArmyRoute.pack_to_metres(repo, far)
	var g := _scarp_across(last, end)
	assert_false(g.clear(last, end, [g.cell_of(last), g.cell_of(end)]), "the straight leg meets the scarp")
	var route := SupplyLines.road_between_px(repo, town, far)
	assert_almost_eq(route[route.size() - 1].distance_to(far), 0.0, 0.001, "it still ends ON the point")
	assert_gt(route.size(), before.size(), "the leg is gone round")
	var ends := [g.cell_of(ArmyRoute.pack_to_metres(repo, route[0])), g.cell_of(end)]
	for i in range(1, route.size()):
		var p := ArmyRoute.pack_to_metres(repo, route[i - 1])
		var q := ArmyRoute.pack_to_metres(repo, route[i])
		assert_true(g.clear(p, q, ends + [g.cell_of(p), g.cell_of(q)]), "leg %d crosses no scarp" % i)


## Water is no barrier to a wagon: the same strip as water
## leaves the road as long as it was on flat ground.
func test_water_across_the_leg_does_not_turn_the_wagons() -> void:
	var code := _land()
	var town: String = TownStores.realm_towns(repo, s)[0]
	var far := ArmyRoute.position_of(repo, s, Units.row(repo, code)) + Vector2(30, 10)
	_flat_grid()
	var before := SupplyLines.road_between_px(repo, town, far)
	var last := ArmyRoute.pack_to_metres(repo, before[before.size() - 2])
	_scarp_across(last, ArmyRoute.pack_to_metres(repo, far), MarchPath.WATER)
	var route := SupplyLines.road_between_px(repo, town, far)
	assert_almost_eq(_px_length(route), _px_length(before), 0.01)


func _px_length(route: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, route.size()):
		total += route[i - 1].distance_to(route[i])
	return total

## --- A house's men at home eat its stock (ECONOMY_SYSTEM.md §5.2) ---

## A Harrow regiment camped by its town with nothing in hand, every other
## regiment topped up first, so only it draws on the next day_step.
func _harrow_at_home() -> String:
	HouseLevies.ensure(repo, s)
	var code := String(HouseLevies.regiments_of(repo, s, "Harrow")[0])
	assert_ne(SupplyLines.home_town(repo, s, code), "")
	SupplyLines.day_step(repo, s)
	s.regiments[code]["supplies"] = 0
	return code

func _set_stock(town: String, pool: String, units: int) -> void:
	var st := TownStores.stock_of(s, town)
	st[pool] = units
	s.town_stock[town] = st

func test_a_house_regiment_at_home_eats_its_houses_stock_first_and_free() -> void:
	var code := _harrow_at_home()
	var town := SupplyLines.home_town(repo, s, code)
	_set_stock(town, "house", 100000)
	var before := TownStores.stock_of(s, town)
	var gold := float(s.metrics["treasury"])
	SupplyLines.day_step(repo, s)
	var after := TownStores.stock_of(s, town)
	var got := int(s.regiments[code]["supplies"])
	assert_gt(got, 0)
	assert_eq(int(before["house"]) - int(after["house"]), got)
	assert_eq([after["crown"], after["lord"]], [before["crown"], before["lord"]])
	assert_eq(float(s.metrics["treasury"]), gold, "the treasury pays nothing")

func test_with_its_houses_stock_empty_it_draws_as_a_summoned_one_does() -> void:
	var code := _harrow_at_home()
	_set_stock(SupplyLines.home_town(repo, s, code), "house", 0)
	var twin := s.copy()
	twin.regiments[code]["service"] = {"from_day": twin.absolute_day()}
	SupplyLines.day_step(repo, s)
	SupplyLines.day_step(repo, twin)
	assert_gt(int(s.regiments[code]["supplies"]), 0)
	assert_eq(int(s.regiments[code]["supplies"]), int(twin.regiments[code]["supplies"]))
	assert_eq(s.town_stock, twin.town_stock)
	assert_eq(float(s.metrics["treasury"]), float(twin.metrics["treasury"]))

func test_a_summoned_house_regiment_buys_the_houses_stock_as_today() -> void:
	var code := _harrow_at_home()
	s.regiments[code]["service"] = {"from_day": s.absolute_day()}
	var town := SupplyLines.home_town(repo, s, code)
	_set_stock(town, "crown", 0)
	_set_stock(town, "lord", 0)
	_set_stock(town, "house", 100000)
	var gold := float(s.metrics["treasury"])
	SupplyLines.day_step(repo, s)
	assert_gt(int(s.regiments[code]["supplies"]), 0)
	assert_lt(int(TownStores.stock_of(s, town)["house"]), 100000)
	assert_lt(float(s.metrics["treasury"]), gold, "the crown buys it")

## A house regiment whose march home was cut short is the house's where it
## stands (HouseLevies.step_day). In a town outside its house's provinces the
## stock there is not its house's: it draws as every regiment does.
func test_a_house_regiment_in_another_houses_town_draws_as_today() -> void:
	var code := _harrow_at_home()
	var other := ""
	for t: String in TownStores.realm_towns(repo, s):
		var holder := MapManors.controller_of(repo, s, String(repo.burgs[t]["province_code"]))
		if holder != "Harrow" and holder != MapManors.crown(s):
			other = t
			break
	assert_ne(other, "")
	var at := ArmyRoute.pack_to_metres(repo, SupplyLines.burg_px(repo, other))
	ArmyRoute.set_march_m(repo, s, code, at)
	s.regiments[code]["x_m"] = at.x
	s.regiments[code]["y_m"] = at.y
	ArmyRoute.set_garrison(repo, s, code)
	assert_eq(SupplyLines.home_town(repo, s, code), other)
	s.regiments[code]["supplies"] = 0
	_set_stock(other, "crown", 0)
	_set_stock(other, "lord", 0)
	_set_stock(other, "house", 100000)
	var twin := s.copy()
	twin.regiments[code]["service"] = {"from_day": twin.absolute_day()}
	SupplyLines.day_step(repo, s)
	SupplyLines.day_step(repo, twin)
	assert_gt(int(s.regiments[code]["supplies"]), 0)
	assert_eq(s.town_stock, twin.town_stock)
	assert_eq(float(s.metrics["treasury"]), float(twin.metrics["treasury"]))
