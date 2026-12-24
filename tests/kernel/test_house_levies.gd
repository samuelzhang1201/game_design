extends GutTest
## HouseLevies (ECONOMY_SYSTEM.md §5.1, §5.4): whose a regiment is, and the
## service and free days stored on its record.

const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")

var data: DataRepository
var s: GameState

func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 44)

## A land regiment of a parent regiment raised in `province`, not royal.
func _raised_in(province: String) -> String:
	var codes: Array = s.regiments.keys()
	codes.sort()
	for code: String in codes:
		var r := Units.row(data, code, s)
		if String(r.get("province_code", "")) == province and String(r.get("is_royal", "0")) == "0" \
				and String(r.get("is_naval", "0")) == "0" and String(r.get("parent_code", "")) != "" \
				and TownMilitia.town_of(s, code) == "":
			return code
	return ""

func _first(pred: Callable) -> String:
	var codes: Array = s.regiments.keys()
	codes.sort()
	for code: String in codes:
		if pred.call(Units.row(data, code, s)):
			return code
	return ""

func _harrow_regiment() -> String:
	for province: String in HouseContract.provinces_of(data, s, "Harrow"):
		var code := _raised_in(province)
		if code != "":
			return code
	return ""

func _give_province(province: String, family: String) -> void:
	for cell: int in MapManors.manors_of_province(data, province, s):
		MapManors.set_owner(data, s, cell, family, "a test conquest")

func test_the_royal_household_the_train_and_a_fleet_are_the_crowns() -> void:
	var crown := MapManors.crown(s)
	var royal := _first(func(r: Dictionary) -> bool: return String(r.get("is_royal", "0")) == "1")
	var train := _first(func(r: Dictionary) -> bool:
		return String(r.get("is_royal", "0")) == "0" and String(r.get("parent_code", "")) == "" \
			and String(r.get("is_naval", "0")) == "0")
	var fleet := _first(func(r: Dictionary) -> bool: return String(r.get("is_naval", "0")) == "1")
	for code: String in [royal, train, fleet]:
		assert_ne(code, "")
		assert_eq(HouseLevies.house_of(data, s, code), crown, code)
		assert_eq(String(s.regiments[code].service_read().house), crown, code)
		assert_true(HouseLevies.is_kings(data, s, code), code)

func test_a_militia_unit_is_the_crowns() -> void:
	var code := _harrow_regiment()
	s.regiments["militia:test"] = s.regiments[code].clone() as Regiment
	Regiment.edit_of(s, "militia:test").service_part().unset("house")
	Regiment.edit_of(s, "militia:test").militia_town = "town"
	s.army_roster["militia:test"] = (s.army_roster[code] as Dictionary).duplicate(true)
	assert_eq(HouseLevies.house_of(data, s, "militia:test"), MapManors.crown(s))

func test_a_regiment_raised_in_a_crown_province_is_the_crowns() -> void:
	var code := ""
	for province: String in MapManors.controlled_provinces(data, s):
		code = _raised_in(province)
		if code != "":
			break
	assert_ne(code, "")
	assert_eq(HouseLevies.house_of(data, s, code), MapManors.crown(s))

func test_a_regiment_raised_in_harrows_province_is_harrows() -> void:
	var code := _harrow_regiment()
	assert_ne(code, "")
	assert_eq(HouseLevies.house_of(data, s, code), "Harrow")
	assert_false(HouseLevies.is_kings(data, s, code))
	assert_true(code in HouseLevies.regiments_of(data, s, "Harrow"))
	assert_false(code in HouseLevies.regiments_of(data, s, MapManors.crown(s)))
	assert_eq(int(s.regiments[code].service_read().free_days), int(data.bal("house_free_days")))

func test_regiments_of_is_in_ordered_order() -> void:
	var mine := HouseLevies.regiments_of(data, s, "Harrow")
	assert_false(mine.is_empty())
	assert_eq(mine, ArmySystem.ordered(data, s, mine))

func test_a_serving_regiment_is_the_kings_from_its_day_until_it_goes_home() -> void:
	var code := _harrow_regiment()
	var today := s.absolute_day()
	Regiment.edit_of(s, code).service_part().service = {"from_day": today + 15}
	assert_false(HouseLevies.is_kings(data, s, code), "a late arrival is not his yet")
	Regiment.edit_of(s, code).service_part().service = {"from_day": today}
	assert_true(HouseLevies.is_kings(data, s, code))
	Regiment.edit_of(s, code).service_part().going_home = true
	assert_false(HouseLevies.is_kings(data, s, code))
	assert_eq(HouseLevies.house_of(data, s, code), "Harrow")

func test_the_crown_taking_the_province_takes_its_regiment_at_the_months_end() -> void:
	var code := _harrow_regiment()
	var province := String(Units.row(data, code, s)["province_code"])
	Regiment.edit_of(s, code).service_part().service = {"from_day": 3}
	Regiment.edit_of(s, code).service_part().free_days = 12
	_give_province(province, MapManors.crown(s))
	assert_eq(HouseLevies.house_of(data, s, code), "Harrow", "it moves only at the month's end")
	HouseLevies.settle_owners(data, s)
	assert_eq(HouseLevies.house_of(data, s, code), MapManors.crown(s))
	assert_false((s.regiments[code].house_service != null and s.regiments[code].house_service.holds("service")), "the king's own men serve nobody")
	assert_eq(int(s.regiments[code].service_read().free_days), 12, "its free days stay")

## The forty days are the regiment's for the year, whoever's it is: a province
## that goes to the crown and back gives it no new ones (ECONOMY_SYSTEM.md §5.1).
func test_a_regiment_that_goes_to_the_crown_and_back_keeps_the_free_days_it_had_left() -> void:
	var code := _harrow_regiment()
	var province := String(Units.row(data, code, s)["province_code"])
	s.tick = 2
	s.day = 1
	Regiment.edit_of(s, code).service_part().service = {"from_day": s.absolute_day() - 28}
	Regiment.edit_of(s, code).service_part().free_days = 12
	Regiment.edit_of(s, code).order = ArmySystem.ORDER_MARCH
	_give_province(province, MapManors.crown(s))
	HouseLevies.settle_owners(data, s)
	for i in 5:
		HouseLevies.step_day(data, s)
		_next_day()
	assert_eq(int(s.regiments[code].service_read().free_days), 12, "the crown pays its own men: their days spend none")
	_give_province(province, "Harrow")
	HouseLevies.settle_owners(data, s)
	assert_eq(HouseLevies.house_of(data, s, code), "Harrow")
	assert_eq(s.regiments[code].service_read().service, {"from_day": s.absolute_day()}, "in the field, it serves from that day")
	assert_eq(int(s.regiments[code].service_read().free_days), 12, "with the days it has left this year")

## A regiment the crown let stand at home goes back to its house as one of its
## men at home, not as one still summoned.
func test_a_regiment_the_crown_gives_back_at_home_is_at_home() -> void:
	var code := _harrow_regiment()
	var province := String(Units.row(data, code, s)["province_code"])
	Regiment.edit_of(s, code).service_part().service = {"from_day": 3}
	_at_home(code)
	_give_province(province, MapManors.crown(s))
	HouseLevies.settle_owners(data, s)
	_give_province(province, "Harrow")
	HouseLevies.settle_owners(data, s)
	assert_eq(HouseLevies.house_of(data, s, code), "Harrow")
	assert_false((s.regiments[code].house_service != null and s.regiments[code].house_service.holds("service")))
	assert_false(HouseLevies.is_kings(data, s, code))

func test_an_enemy_controlling_the_province_leaves_the_regiment_harrows() -> void:
	var code := _harrow_regiment()
	var province := String(Units.row(data, code, s)["province_code"])
	var foreign := ""
	for p: String in data.provinces:
		var family := MapManors.province_house(data, s, p)
		if not MapObjects.province_is_players(data, s, p) and family != "" \
				and not family in HouseContract.houses(data, s) and family != MapManors.crown(s):
			foreign = family
			break
	assert_ne(foreign, "")
	_give_province(province, foreign)
	assert_eq(MapManors.controller_of(data, s, province), foreign)
	HouseLevies.settle_owners(data, s)
	assert_eq(HouseLevies.house_of(data, s, code), "Harrow")

func test_a_regiment_the_crown_recruited_stays_the_crowns() -> void:
	var code := _harrow_regiment()
	Regiment.edit_of(s, code).service_part().house = MapManors.crown(s)
	Regiment.edit_of(s, code).service_part().crown_raised = true
	HouseLevies.settle_owners(data, s)
	assert_eq(HouseLevies.house_of(data, s, code), MapManors.crown(s))
	Regiment.edit_of(s, code).service_part().unset("house")
	assert_eq(HouseLevies.house_of(data, s, code), MapManors.crown(s), "read without a stored house")

func test_ensure_restores_houses_and_marks_a_marching_house_regiment_serving() -> void:
	var code := _harrow_regiment()
	var want: Dictionary = {}
	for c: String in s.regiments:
		want[c] = String(s.regiments[c].service_read().house)
		Regiment.edit_of(s, c).service_part().unset("house")
		Regiment.edit_of(s, c).service_part().unset("free_days")
		Regiment.edit_of(s, c).service_part().unset("service")
	Regiment.edit_of(s, code).order = ArmySystem.ORDER_MARCH
	s.day += 7
	HouseLevies.ensure(data, s)
	for c: String in s.regiments:
		assert_eq(String(s.regiments[c].service_read().house), want[c], c)
	assert_eq(s.regiments[code].service_read().service, {"from_day": s.absolute_day()})
	assert_eq(int(s.regiments[code].service_read().free_days), 40)
	assert_true(HouseLevies.is_kings(data, s, code))

func test_ensure_marks_a_house_regiment_away_from_its_provinces_serving() -> void:
	var code := _harrow_regiment()
	var crown_reg := _first(func(r: Dictionary) -> bool: return String(r.get("is_royal", "0")) == "1")
	Regiment.edit_of(s, code).service_part().unset("house")
	Regiment.edit_of(s, code).service_part().unset("service")
	Regiment.edit_of(s, code).x_m = s.regiments[crown_reg].x_m
	Regiment.edit_of(s, code).y_m = s.regiments[crown_reg].y_m
	HouseLevies.ensure(data, s)
	assert_eq(String(s.regiments[code].service_read().house), "Harrow")
	assert_eq(s.regiments[code].service_read().service, {"from_day": s.absolute_day()})

func test_a_save_keeps_house_service_and_free_days() -> void:
	var code := _harrow_regiment()
	Regiment.edit_of(s, code).service_part().service = {"from_day": 9}
	Regiment.edit_of(s, code).service_part().free_days = 31
	Regiment.edit_of(s, code).service_part().going_home = true
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(StateRecord.save_table(back.regiments), StateRecord.save_table(s.regiments))
	assert_eq(typeof(back.regiments[code].service_read().free_days), TYPE_INT)
	assert_eq(typeof(back.regiments[code].service_read().service["from_day"]), TYPE_INT)

func test_a_crown_regiment_passes_to_the_house_that_comes_to_control_its_province() -> void:
	var code := ""
	var province := ""
	for p: String in MapManors.controlled_provinces(data, s):
		code = _raised_in(p)
		if code != "":
			province = p
			break
	assert_eq(HouseLevies.house_of(data, s, code), MapManors.crown(s))
	_give_province(province, "Harrow")
	assert_eq(MapManors.controller_of(data, s, province), "Harrow")
	HouseLevies.settle_owners(data, s)
	assert_eq(HouseLevies.house_of(data, s, code), "Harrow")
	assert_false(HouseLevies.is_kings(data, s, code))

func test_a_pinned_regiment_stays_the_crowns_when_its_province_passes() -> void:
	var royal := _first(func(r: Dictionary) -> bool: return String(r.get("is_royal", "0")) == "1")
	var province := String(Units.row(data, royal, s)["province_code"])
	_give_province(province, "Harrow")
	HouseLevies.settle_owners(data, s)
	assert_eq(HouseLevies.house_of(data, s, royal), MapManors.crown(s))

func test_ensure_counts_a_captured_or_placeless_house_regiment_at_home() -> void:
	var code := _harrow_regiment()
	var crown_reg := _first(func(r: Dictionary) -> bool: return String(r.get("is_royal", "0")) == "1")
	Regiment.edit_of(s, code).service_part().unset("house")
	Regiment.edit_of(s, code).tie_part().captured = true
	Regiment.edit_of(s, code).x_m = s.regiments[crown_reg].x_m
	Regiment.edit_of(s, code).y_m = s.regiments[crown_reg].y_m
	HouseLevies.ensure(data, s)
	assert_false((s.regiments[code].house_service != null and s.regiments[code].house_service.holds("service")), "a captured regiment is at home")
	Regiment.edit_of(s, code).service_part().unset("house")
	Regiment.edit_of(s, code).tie_part().unset("captured")
	Regiment.edit_of(s, code).x_m = -100000000
	Regiment.edit_of(s, code).y_m = -100000000
	assert_eq(String(LedgerLinks.regiment_provinces(data, s)[code]["province"]), "")
	HouseLevies.ensure(data, s)
	assert_false((s.regiments[code].house_service != null and s.regiments[code].house_service.holds("service")), "one in no province is at home")
	Regiment.edit_of(s, code).service_part().unset("house")
	Regiment.edit_of(s, code).order = ArmySystem.ORDER_MARCH
	HouseLevies.ensure(data, s)
	assert_eq(s.regiments[code].service_read().service, {"from_day": s.absolute_day()}, "unless it marches")

## The orders the king gives a regiment, each naming `code` (§5.2): the house
## check runs before each order's own checks, so the rest of its params do not matter.
func _orders_to(code: String) -> Array:
	var out: Array = []
	for action: String in ["ARMY_MARCH", "ARMY_GARRISON", "ARMY_SEAT", "ARMY_STANCE",
			"BATTLE_FORMATION", "SUPPLY_POINT_SET"]:
		out.append(ActionRequest.make(action, {"regiment": code}))
	out.append(ActionRequest.make("BATTLE_ORDER", {"regiment": code, "request_id": "t1", "battle_id": 1, "kind": "hold"}))
	out.append(ActionRequest.make("BATTLE_TASK", {"regiment": code, "request_id": "t2", "battle_id": 1, "task": "hold"}))
	out.append(ActionRequest.make("ARMY_TASK", {"request_id": "t3", "kind": "patrol", "unit_codes": [code],
		"center_x_m": 0, "center_y_m": 0, "radius_m": 1000}))
	return out

func _march(code: String) -> ActionRequest:
	return ActionRequest.make("ARMY_MARCH", {"regiment": code, "x": 10.0, "y": 10.0})

func test_every_order_to_a_house_regiment_at_home_is_refused() -> void:
	var code := _harrow_regiment()
	var actions := ActionSystem.new(data)
	var want := Msg.make("order.refused.house_regiment", {"regiment": code, "house": "Harrow"})
	for req: ActionRequest in _orders_to(code):
		assert_eq(actions.validate(req, s), want, req.action_code)
	assert_eq(actions.validate_place(_march(code), s), want, "a war-room pencil too")

func test_a_summoned_regiment_that_has_come_takes_his_orders() -> void:
	var code := _harrow_regiment()
	Regiment.edit_of(s, code).service_part().service = {"from_day": s.absolute_day()}
	var actions := ActionSystem.new(data)
	for req: ActionRequest in _orders_to(code):
		assert_ne(Msg.key_of(actions.validate(req, s)), "order.refused.house_regiment", req.action_code)
		assert_ne(Msg.key_of(actions.validate(req, s)), "order.refused.house_regiment_late", req.action_code)
	assert_false(Msg.key_of(actions.validate_place(_march(code), s)).begins_with("order.refused.house_regiment"))

func test_a_late_regiment_is_refused_until_its_day() -> void:
	var code := _harrow_regiment()
	var day := s.absolute_day() + 15
	Regiment.edit_of(s, code).service_part().service = {"from_day": day}
	var actions := ActionSystem.new(data)
	var want := Msg.make("order.refused.house_regiment_late",
		{"regiment": code, "house": "Harrow", "day": Calendar.date_of_day(day)})
	for req: ActionRequest in _orders_to(code):
		assert_eq(actions.validate(req, s), want, req.action_code)
	assert_eq(actions.validate_place(_march(code), s), want)

func test_a_regiment_going_home_is_refused() -> void:
	var code := _harrow_regiment()
	Regiment.edit_of(s, code).service_part().service = {"from_day": s.absolute_day()}
	Regiment.edit_of(s, code).service_part().going_home = true
	var actions := ActionSystem.new(data)
	var want := Msg.make("order.refused.going_home", {"regiment": code, "house": "Harrow"})
	for req: ActionRequest in _orders_to(code):
		assert_eq(actions.validate(req, s), want, req.action_code)
	assert_eq(actions.validate_place(_march(code), s), want)

func test_a_foe_keeps_its_own_refusal() -> void:
	var foe := String(EnemyAi.host_units(data, null, data.raid_hosts[0])[0])
	var key := Msg.key_of(ActionSystem.new(data).validate(_march(foe), s))
	assert_false(key.begins_with("order.refused.house_regiment"), key)

func test_a_house_regiment_at_home_stands_in_no_army_group() -> void:
	var code := _harrow_regiment()
	assert_false(ArmyGroups.eligible(data, s, code))
	Regiment.edit_of(s, code).service_part().service = {"from_day": s.absolute_day()}
	assert_true(ArmyGroups.eligible(data, s, code))

## --- service, free days and sending home (§5.4) ---

func _next_day() -> void:
	s.day += 1
	if s.day > Calendar.DAYS_PER_TICK:
		s.day = 1
		s.tick += 1

## Two of Harrow's regiments serving since `since`, with `free` free days left.
func _serving(since: int, free: int) -> Array:
	var two: Array = HouseLevies.regiments_of(data, s, "Harrow").slice(0, 2)
	assert_eq(two.size(), 2)
	for code: String in two:
		Regiment.edit_of(s, code).service_part().service = {"from_day": since}
		Regiment.edit_of(s, code).service_part().free_days = free
	return two

## Stands `code` in its home town, not marching.
func _at_home(code: String) -> void:
	var m := ArmyRoute.pack_to_metres(data, SupplyLines.burg_px(data, HouseLevies.home_town(data, s, code)))
	Regiment.edit_of(s, code).x_m = m.x
	Regiment.edit_of(s, code).y_m = m.y
	Regiment.edit_of(s, code).order = ArmySystem.ORDER_GARRISON

func test_forty_days_served_leave_no_free_days() -> void:
	var code := String(_serving(s.absolute_day(), 40)[0])
	for i in 39:
		HouseLevies.step_day(data, s)
		_next_day()
	assert_eq(int(s.regiments[code].service_read().free_days), 1)
	HouseLevies.step_day(data, s)
	assert_eq(int(s.regiments[code].service_read().free_days), 0)
	HouseLevies.step_day(data, s)
	assert_eq(int(s.regiments[code].service_read().free_days), 0, "never below zero")

func test_the_days_before_a_late_regiment_comes_do_not_count() -> void:
	var code := String(_serving(s.absolute_day() + 15, 40)[0])
	for i in 15:
		HouseLevies.step_day(data, s)
		_next_day()
	assert_eq(int(s.regiments[code].service_read().free_days), 40)
	HouseLevies.step_day(data, s)
	assert_eq(int(s.regiments[code].service_read().free_days), 39)

func test_the_march_home_does_not_count_and_home_ends_the_service() -> void:
	var code := String(_serving(s.absolute_day(), 30)[0])
	Regiment.edit_of(s, code).service_part().going_home = true
	Regiment.edit_of(s, code).order = ArmySystem.ORDER_MARCH
	HouseLevies.step_day(data, s)
	assert_eq(int(s.regiments[code].service_read().free_days), 30)
	assert_true((s.regiments[code].house_service != null and s.regiments[code].house_service.holds("service")), "still on the road")
	_at_home(code)
	HouseLevies.step_day(data, s)
	assert_false((s.regiments[code].house_service != null and s.regiments[code].house_service.holds("service")))
	assert_false((s.regiments[code].house_service != null and s.regiments[code].house_service.holds("going_home")))
	assert_eq(int(s.regiments[code].service_read().free_days), 30, "no spring since it was summoned")

func test_spring_gives_forty_days_at_home_and_to_one_serving_when_it_is_home() -> void:
	var two := _serving(s.absolute_day(), 5)
	var home := String(HouseLevies.regiments_of(data, s, "Harrow")[2])
	Regiment.edit_of(s, home).service_part().free_days = 10
	s.tick = Calendar.TICKS_PER_YEAR + 1
	s.day = 1
	HouseLevies.step_day(data, s)
	assert_eq(int(s.regiments[home].service_read().free_days), 40)
	assert_eq(int(s.regiments[String(two[0])].service_read().free_days), 4, "serving: it spends a day, gets none")
	Regiment.edit_of(s, String(two[0])).service_part().going_home = true
	_at_home(String(two[0]))
	_next_day()
	HouseLevies.step_day(data, s)
	assert_eq(int(s.regiments[String(two[0])].service_read().free_days), 40, "home after the spring")

## Harrow's summons, answered `ago` days ago.
func _summoned(ago: int) -> void:
	HouseContract.ensure(data, s)
	s.houses["Harrow"]["summons"] = {"sent_day": s.absolute_day() - ago - 5, "regiments": [], "answer": "all",
		"answered_day": s.absolute_day() - ago, "shield_gold": 0, "countered": false}

func test_sending_home_on_day_ten_gives_five_once() -> void:
	var two := _serving(s.absolute_day() - 10, 30)
	_summoned(10)
	var memory := int(s.houses["Harrow"]["memory"])
	var sys := ActionSystem.new(data)
	var req := ActionRequest.make("HOUSE_SEND_HOME", {"house": "Harrow", "regiments": two})
	assert_eq(sys.validate(req, s), Msg.ok())
	sys.execute(req, s)
	assert_eq(int(s.houses["Harrow"]["memory"]), memory + 5)
	for code: String in two:
		assert_true(bool(s.regiments[code].service_read().going_home), code)
		assert_eq(String(s.regiments[code].order), ArmySystem.ORDER_MARCH, code)
		assert_false(HouseLevies.is_kings(data, s, code), code)
	assert_eq(Msg.key_of(sys.validate(req, s)), "order.refused.none_serving", "all gone")

func test_sending_home_past_the_free_days_gives_nothing() -> void:
	var two := _serving(s.absolute_day() - 50, 0)
	HouseContract.ensure(data, s)
	var memory := int(s.houses["Harrow"]["memory"])
	assert_eq(HouseLevies.send_home(data, s, "Harrow", two, true), two)
	assert_eq(int(s.houses["Harrow"]["memory"]), memory)

func test_a_regiment_sent_home_carries_no_task_supply_or_carry_order() -> void:
	var two := _serving(s.absolute_day(), 40)
	var code := String(two[0])
	var other := String(two[1])
	var town := HouseLevies.home_town(data, s, code)
	s.supply_lines[code] = SupplyLines.new_record(town, 1000, 1)
	Regiment.edit_of(s, code).carry_days = 5
	s.army_tasks["AT90"] = {"id": "AT90", "kind": "patrol", "unit_codes": [code, other], "revision": 1,
		"revisions": {"1": {"kind": "patrol", "cancel": false, "sequence": 1, "issued_day": 1}},
		"units": {code: {"status": "received", "received_revision": 1, "received_day": 1},
			other: {"status": "received", "received_revision": 1, "received_day": 1}},
		"history": [], "requests": {}}
	s.unit_tasks[code] = {"current_id": "bt1", "issued_sequence": 2, "received_sequence": 1,
		"player_received_sequence": 1, "orders": {
			"bt1": {"request": {"source": "player"}, "sequence": 1, "status": "received", "history": []},
			"bt2": {"request": {"source": "player"}, "sequence": 2, "status": "pending", "history": []}}}
	HouseLevies.send_home(data, s, "Harrow", [code], false)
	assert_false(s.supply_lines.has(code), "supply point")
	assert_eq(int(s.regiments[code].carry_days), int(data.bal("army_carry_default_days")), "carry order")
	assert_eq(ArmyTasks.live_units(s.army_tasks["AT90"]), [other], "area task, the other still on it")
	assert_true(ArmyTasks.acting(s, "AT90", code).is_empty())
	assert_true(BattleTaskSystem.current(s, code).is_empty(), "battle task")
	assert_eq(String(s.unit_tasks[code]["orders"]["bt2"]["status"]), "invalid", "a battle task riding")

func test_an_order_riding_to_a_regiment_gone_home_is_set_aside() -> void:
	var code := String(_serving(s.absolute_day(), 40)[0])
	var sys := ActionSystem.new(data)
	var capital := String(data.kingdoms[data.resolve_realm("player_realm")]["capital_burg"])
	var to := SupplyLines.burg_px(data, capital)
	var req := ActionRequest.make("ARMY_MARCH", {"regiment": code, "x": to.x, "y": to.y})
	assert_eq(sys.validate(req, s), Msg.ok())
	sys.execute(req, s)
	assert_false(s.couriers.is_empty(), "a courier rides with the march")
	HouseLevies.send_home(data, s, "Harrow", [code], false)
	var dest := Vector2i(int(s.regiments[code].dest_x_m), int(s.regiments[code].dest_y_m))
	for i in 60:
		if s.couriers.is_empty():
			break
		CourierSystem.ride_day(data, s)
	assert_eq(Vector2i(int(s.regiments[code].dest_x_m), int(s.regiments[code].dest_y_m)), dest, "still marching home")

func test_a_regiment_in_a_battle_is_refused_and_not_sent() -> void:
	var code := String(_serving(s.absolute_day(), 40)[0])
	s.battles.append({"id": 900, "att": [code], "def": []})
	var req := ActionRequest.make("HOUSE_SEND_HOME", {"house": "Harrow", "regiments": [code]})
	assert_eq(ActionSystem.new(data).validate(req, s),
		Msg.make("order.refused.regiment_engaged", {"regiment": code}))
	assert_eq(HouseLevies.send_home(data, s, "Harrow", [code], true), [])
	assert_false((s.regiments[code].house_service != null and s.regiments[code].house_service.holds("going_home")))

func test_a_month_kept_past_the_free_days_costs_three_once() -> void:
	_serving(s.absolute_day() - 45, 0)
	HouseContract.ensure(data, s)
	var memory := int(s.houses["Harrow"]["memory"])
	HouseLevies.settle_month(data, s)
	assert_eq(int(s.houses["Harrow"]["memory"]), memory - 3)

func test_a_month_owed_pay_costs_eight_once() -> void:
	var two := _serving(s.absolute_day() - 10, 30)
	for code: String in two:
		Regiment.edit_of(s, code).service_part().owed = 4
		Regiment.edit_of(s, code).service_part().owed_months = 1
	HouseContract.ensure(data, s)
	var memory := int(s.houses["Harrow"]["memory"])
	HouseLevies.settle_month(data, s)
	assert_eq(int(s.houses["Harrow"]["memory"]), memory - 8)

## Stands `code` at the realm's capital, away from its home town.
func _away(code: String) -> void:
	var capital := String(data.kingdoms[data.resolve_realm("player_realm")]["capital_burg"])
	assert_ne(capital, HouseLevies.home_town(data, s, code))
	var m := ArmyRoute.pack_to_metres(data, SupplyLines.burg_px(data, capital))
	Regiment.edit_of(s, code).x_m = m.x
	Regiment.edit_of(s, code).y_m = m.y

func test_a_regiment_halted_on_its_way_home_is_the_houses_where_it_stands() -> void:
	var code := String(_serving(s.absolute_day(), 30)[0])
	_away(code)
	HouseLevies.send_home(data, s, "Harrow", [code], false)
	BattleContacts.halt(s, code)   # caught on the road: a battle over, a road blocked
	assert_false(HouseLevies.engaged(data, s, code))
	HouseLevies.step_day(data, s)
	assert_false((s.regiments[code].house_service != null and s.regiments[code].house_service.holds("service")))
	assert_false((s.regiments[code].house_service != null and s.regiments[code].house_service.holds("going_home")))

func test_a_regiment_with_no_known_home_town_is_the_houses_where_it_stands() -> void:
	var code := String(_serving(s.absolute_day(), 30)[0])
	var row := Units.row(data, code, s)
	row.camp_town = "nowhere"
	assert_eq(HouseLevies.home_town(data, s, code), "nowhere")
	HouseLevies.send_home(data, s, "Harrow", [code], false)
	HouseLevies.step_day(data, s)
	assert_false((s.regiments[code].house_service != null and s.regiments[code].house_service.holds("service")))

func test_a_regiment_halted_in_a_battle_on_its_way_home_waits_for_it() -> void:
	var code := String(_serving(s.absolute_day(), 30)[0])
	_away(code)
	HouseLevies.send_home(data, s, "Harrow", [code], false)
	BattleContacts.halt(s, code)
	s.battles.append({"id": 901, "att": [code], "def": []})
	HouseLevies.step_day(data, s)
	assert_true(bool(s.regiments[code].service_read().going_home), "still fighting")

func test_a_regiment_defending_a_besieged_town_is_refused_and_not_sent() -> void:
	var repo := SuiteData.open_country(Play.open_on_invasion(SuiteData.repo()))
	var st := SuiteData.campaign(repo, 7)
	HouseLevies.ensure(repo, st)
	var code := String(HouseLevies.regiments_of(repo, st, "Harrow")[0])
	Regiment.edit_of(st, code).service_part().service = {"from_day": st.absolute_day()}
	var host := Play.host(repo, "main")
	var town := HouseLevies.home_town(repo, st, code)
	var at := Play.town_m(repo, town)
	Play.place(repo, st, code, at, ArmySystem.ORDER_GARRISON)
	for c: String in EnemyAi.regiments_of(st, host):
		Play.place(repo, st, c, at, ArmySystem.ORDER_GARRISON)
	var mind: HostMind = st.ai_hosts[host]
	mind.mode = "SIEGE"
	mind.target_kind = "town"
	mind.target_id = town
	EnemyHostMarch.ensure_deployments(repo, st)
	assert_true(SiegeSystem.besieged(repo, st, town), "besieged")
	assert_eq(ArmyGround.garrison_town(repo, st, code), town)
	var req := ActionRequest.make("HOUSE_SEND_HOME", {"house": "Harrow", "regiments": [code]})
	assert_eq(ActionSystem.new(repo).validate(req, st), Msg.make("order.refused.regiment_engaged", {"regiment": code}))
	assert_eq(HouseLevies.send_home(repo, st, "Harrow", [code], true), [])

## An area task of `code` and `other`, received by both.
func _task_of_two(code: String, other: String) -> void:
	s.army_tasks["AT90"] = {"id": "AT90", "kind": "search", "unit_codes": [code, other], "revision": 1,
		"center_x_m": 0, "center_y_m": 0, "radius_m": 1000, "known_target_id": "", "encounter_policy": "",
		"revisions": {"1": {"kind": "search", "cancel": false, "sequence": 1, "issued_day": 1}},
		"units": {code: {"status": "received", "received_revision": 1, "received_day": 1},
			other: {"status": "received", "received_revision": 1, "received_day": 1}},
		"history": [], "requests": {}, "return_target": {}}

func test_a_task_revision_names_only_the_units_it_still_holds() -> void:
	var two := _serving(s.absolute_day(), 40)
	var code := String(two[0])
	var other := String(two[1])
	_task_of_two(code, other)
	HouseLevies.send_home(data, s, "Harrow", [code], false)
	var sys := ActionSystem.new(data)
	var at: Regiment = s.regiments[other]
	var req := ActionRequest.make("ARMY_TASK", {"request_id": "rv1", "task_id": "AT90", "kind": "search",
		"unit_codes": [other], "center_x_m": int(at.x_m), "center_y_m": int(at.y_m), "radius_m": 5000})
	assert_ne(Msg.key_of(sys.validate(req, s)), "order.refused.task_task_units")
	var all := ActionRequest.make("ARMY_TASK", {"request_id": "rv2", "task_id": "AT90", "kind": "search",
		"unit_codes": [code, other], "center_x_m": int(at.x_m), "center_y_m": int(at.y_m), "radius_m": 5000})
	assert_ne(sys.validate(all, s), Msg.ok(), "the unit sent home is no longer the task's")

func test_a_revision_after_a_new_summons_leaves_the_released_unit_out() -> void:
	var two := _serving(s.absolute_day(), 40)
	var code := String(two[0])
	var other := String(two[1])
	_task_of_two(code, other)
	HouseLevies.send_home(data, s, "Harrow", [code], false)
	Regiment.edit_of(s, code).service_part().unset("going_home")   # summoned again
	var at: Regiment = s.regiments[other]
	var issued := ArmyTasks.issue(data, s, {"id": "AT90", "kind": "search", "unit_codes": [other],
		"center_x_m": int(at.x_m), "center_y_m": int(at.y_m), "radius_m": 5000})
	assert_true(bool(issued["ok"]), str(issued))
	assert_eq(issued["units"], [other])
	var u: Dictionary = s.army_tasks["AT90"]["units"][code]
	assert_eq(String(u["status"]), "cancelled", "not pending again")
	assert_eq(ArmyTasks.live_units(s.army_tasks["AT90"]), [other])

## --- A house's men at home defend its land (§5.2) ---

## Harrow's regiments that hold no seat, in regiments_of's order.
func _harrow_free() -> Array:
	HouseLevies.ensure(data, s)
	return HouseLevies.regiments_of(data, s, "Harrow").filter(func(c: String) -> bool:
		return ArmyGround.seated_in(data, s, c) == "")

## Spawns the first raid host and stands its units at `at`; keeps only the one
## with the fewest men when `weakest`. The foe codes kept, in code order.
func _foes_at(at: Vector2i, weakest: bool) -> Array:
	var host: Dictionary = data.raid_hosts[0]
	host["appear_day"] = s.absolute_day() - 10
	EnemyAi.spawn(data, s, host)
	var codes: Array = s.foes.keys()
	codes.sort()
	if weakest:
		var least := String(codes[0])
		for c: String in codes:
			if ArmySystem.living_count(data, s, c) < ArmySystem.living_count(data, s, least):
				least = c
		for c: String in codes:
			if c != least:
				s.foes.erase(c)
		codes = [least]
	for c: String in codes:
		Regiment.edit_of(s, c).x_m = at.x
		Regiment.edit_of(s, c).y_m = at.y
	return codes

## The odds of `ours` attacking `foes`, as the house weighs them.
func _odds(ours: Array, foes: Array) -> int:
	var stance := func(c: String) -> String: return BattleSystem.stance_of(s, c)
	return BattleRounds.odds_permille(BattleRounds.side_power(data, s, ours, stance, true, foes),
		BattleRounds.side_power(data, s, foes, stance, false, ours))

func _near_penkley() -> Vector2i:
	var free := _harrow_free()
	var at := Play.town_m(data, HouseLevies.home_town(data, s, String(free[0]))) + Vector2i(3000, 0)
	return at

func _dest(code: String) -> Vector2i:
	var e: Regiment = s.regiments[code]
	return Vector2i(int(e.dest_x_m), int(e.dest_y_m))

func _home_m(code: String) -> Vector2i:
	return ArmyRoute.pack_to_metres(data, SupplyLines.burg_px(data, HouseLevies.home_town(data, s, code)))

func test_with_no_foe_the_houses_men_stay_where_they_are() -> void:
	HouseLevies.ensure(data, s)
	var before: Dictionary = {}
	for c: String in s.regiments:
		before[c] = String(s.regiments[c].order)
	HouseLevies.defend_day(data, s)
	for c: String in s.regiments:
		assert_eq(String(s.regiments[c].order), before[c], c)

func test_a_seen_weaker_foe_in_harrows_land_draws_its_free_regiments() -> void:
	var free := _harrow_free()
	var foes := _foes_at(_near_penkley(), true)
	assert_true(foes[0] in Sighting.seen_foes(data, s), "seen")
	assert_true(_odds(free, foes) >= int(data.bal("house_engage_odds_permille")), "weaker")
	HouseLevies.defend_day(data, s)
	var at := Vector2i(int(s.foes[foes[0]].x_m), int(s.foes[foes[0]].y_m))
	for c: String in free:
		assert_eq(String(s.regiments[c].order), ArmySystem.ORDER_MARCH, c)
		assert_eq(_dest(c), at, c)

func test_a_house_marches_on_a_host_besieging_its_town() -> void:
	var free := _harrow_free()
	var foes := _foes_at(_near_penkley(), true)
	var mind: HostMind = s.ai_hosts[String(data.raid_hosts[0]["host_code"])]
	mind.mode = EnemyAi.MODE_SIEGE
	mind.target_kind = EnemyAi.KIND_TOWN
	mind.target_id = HouseLevies.home_town(data, s, String(free[0]))
	HouseLevies.defend_day(data, s)
	for c: String in free:
		assert_eq(_dest(c), Units.at_m(data, s, String(foes[0])), c)

func test_a_seated_regiment_holds_its_town() -> void:
	HouseLevies.ensure(data, s)
	var seated: Array = HouseLevies.regiments_of(data, s, "Harrow").filter(func(c: String) -> bool:
		return ArmyGround.seated_in(data, s, c) != "")
	assert_false(seated.is_empty())
	_foes_at(_near_penkley(), true)
	HouseLevies.defend_day(data, s)
	for c: String in seated:
		assert_ne(String(s.regiments[c].order), ArmySystem.ORDER_MARCH, c)
		assert_ne(ArmyGround.seated_in(data, s, c), "", c)

func test_a_stronger_foe_does_not_draw_them() -> void:
	var free := _harrow_free()
	var foes := _foes_at(_near_penkley(), false)
	assert_true(_odds(free, foes) < int(data.bal("house_engage_odds_permille")), "stronger")
	HouseLevies.defend_day(data, s)
	for c: String in free:
		assert_ne(String(s.regiments[c].order), ArmySystem.ORDER_MARCH, c)

func test_a_foe_in_the_crowns_province_does_not_draw_them() -> void:
	var free := _harrow_free()
	var capital := String(data.kingdoms[data.resolve_realm("player_realm")]["capital_burg"])
	var foes := _foes_at(Play.town_m(data, capital) + Vector2i(3000, 0), true)
	var province := LedgerLinks.province_now(data, s, {"regiment_code": foes[0]})
	assert_true(province in MapManors.controlled_provinces(data, s), province)
	assert_true(foes[0] in Sighting.seen_foes(data, s), "seen")
	HouseLevies.defend_day(data, s)
	for c: String in free:
		assert_ne(String(s.regiments[c].order), ArmySystem.ORDER_MARCH, c)

func test_an_unseen_foe_in_harrows_land_does_not_draw_them() -> void:
	var free := _harrow_free()
	var viewers := Sighting.viewers_m(data, s)
	var far := Vector2i.ZERO
	var far_d := -1
	for province: String in HouseContract.provinces_of(data, s, "Harrow"):
		for cell: int in MapManors.manors_of_province(data, province, s):
			var m := EnemyTargets.target_point_m(data, EnemyAi.KIND_MANOR, str(cell))
			var d := 1 << 62
			for v: Vector2i in viewers:
				d = mini(d, (m - v).length_squared())
			if d > far_d:
				far = m
				far_d = d
	var foes := _foes_at(far, true)
	assert_true(LedgerLinks.province_now(data, s, {"regiment_code": foes[0]}) in HouseContract.provinces_of(data, s, "Harrow"))
	assert_false(foes[0] in Sighting.seen_foes(data, s), "unseen")
	HouseLevies.defend_day(data, s)
	for c: String in free:
		assert_ne(String(s.regiments[c].order), ArmySystem.ORDER_MARCH, c)

func test_after_the_foe_leaves_they_march_home() -> void:
	var free := _harrow_free()
	var foes := _foes_at(_near_penkley(), true)
	HouseLevies.defend_day(data, s)
	var at := Vector2i(int(s.foes[foes[0]].x_m), int(s.foes[foes[0]].y_m))
	for c: String in free:
		Play.place(data, s, c, at, ArmySystem.ORDER_STANDBY)   # they reached him
	s.foes.erase(foes[0])
	HouseLevies.defend_day(data, s)
	for c: String in free:
		assert_eq(String(s.regiments[c].order), ArmySystem.ORDER_MARCH, c)
		assert_eq(_dest(c), _home_m(c), c)

## A house regiment whose march home was cut short is the house's where it
## stands (HouseLevies.step_day); outside its house's provinces it does not
## defend them from there: it marches home first.
func test_a_house_regiment_outside_its_land_marches_home_not_on_the_foe() -> void:
	var free := _harrow_free()
	var code := String(free[0])
	var capital := String(data.kingdoms[data.resolve_realm("player_realm")]["capital_burg"])
	Play.place(data, s, code, Play.town_m(data, capital), ArmySystem.ORDER_STANDBY)
	assert_false(LedgerLinks.province_now(data, s, {"regiment_code": code}) in HouseContract.provinces_of(data, s, "Harrow"))
	var foes := _foes_at(_near_penkley(), true)
	HouseLevies.defend_day(data, s)
	assert_eq(String(s.regiments[code].order), ArmySystem.ORDER_MARCH)
	assert_eq(_dest(code), _home_m(code))
	var at := Vector2i(int(s.foes[foes[0]].x_m), int(s.foes[foes[0]].y_m))
	for c: String in free.slice(1):
		assert_eq(_dest(c), at, c)

func test_a_foe_turning_for_home_is_let_go() -> void:
	var free := _harrow_free()
	var foes := _foes_at(_near_penkley(), true)
	var host := String(s.foes[foes[0]].host)
	s.ai_hosts[host].mode = EnemyAi.MODE_RETREAT
	assert_true(BattleRetreat.homeward(s, foes[0]))
	HouseLevies.defend_day(data, s)
	for c: String in free:
		assert_ne(String(s.regiments[c].order), ArmySystem.ORDER_MARCH, c)

func test_a_number_among_the_unit_codes_is_refused_not_a_crash() -> void:
	var actions := ActionSystem.new(data)
	for bad: Variant in [3, 2.5]:
		var req := ActionRequest.make("ARMY_TASK", {"request_id": "tn", "kind": "patrol", "unit_codes": [bad],
			"center_x_m": 0, "center_y_m": 0, "radius_m": 1000})
		assert_false(Msg.is_ok(actions.validate(req, s)), str(bad))

func test_sending_home_one_at_a_time_gives_five_once() -> void:
	var two := _serving(s.absolute_day() - 10, 30)
	_summoned(10)
	var memory := int(s.houses["Harrow"]["memory"])
	var sys := ActionSystem.new(data)
	for code: String in two:
		var req := ActionRequest.make("HOUSE_SEND_HOME", {"house": "Harrow", "regiments": [code]})
		assert_eq(sys.validate(req, s), Msg.ok(), code)
		sys.execute(req, s)
	assert_eq(int(s.houses["Harrow"]["memory"]), memory + 5)

func test_sending_home_before_they_come_gives_nothing() -> void:
	var two := _serving(s.absolute_day() + 15, 40)
	_summoned(0)
	var memory := int(s.houses["Harrow"]["memory"])
	assert_eq(HouseLevies.send_home(data, s, "Harrow", two, true), two)
	assert_eq(int(s.houses["Harrow"]["memory"]), memory)

## A crown regiment raised in a crown province: [code, province].
func _crown_raised() -> Array:
	for p: String in MapManors.controlled_provinces(data, s):
		var code := _raised_in(p)
		if code != "":
			return [code, p]
	return []

func test_a_crown_column_on_campaign_whose_province_is_sold_keeps_his_orders() -> void:
	var found := _crown_raised()
	assert_false(found.is_empty())
	var code := String(found[0])
	Regiment.edit_of(s, code).order = ArmySystem.ORDER_MARCH
	Regiment.edit_of(s, code).service_part().free_days = 3
	_give_province(String(found[1]), "Harrow")
	HouseLevies.settle_owners(data, s)
	assert_eq(HouseLevies.house_of(data, s, code), "Harrow")
	assert_eq(s.regiments[code].service_read().service, {"from_day": s.absolute_day()}, "it serves from that day")
	assert_eq(int(s.regiments[code].service_read().free_days), 3, "with the free days it has left this year")
	assert_true(HouseLevies.is_kings(data, s, code))
	assert_eq(HouseLevies.order_refusal(data, s, _march(code)), Msg.ok())

func test_a_crown_regiment_standing_outside_its_new_houses_land_serves_too() -> void:
	var found := _crown_raised()
	var code := String(found[0])
	_give_province(String(found[1]), "Harrow")
	var elsewhere := ""
	var provinces: Array = data.provinces.keys()
	provinces.sort()
	for p: String in provinces:
		if MapObjects.province_is_players(data, s, p) and not p in HouseContract.provinces_of(data, s, "Harrow"):
			elsewhere = p
			break
	assert_ne(elsewhere, "")
	var prov: Dictionary = data.provinces[elsewhere]
	var m := ArmyRoute.pack_to_metres(data, Vector2(float(prov["center_x"]), float(prov["center_y"])))
	Regiment.edit_of(s, code).x_m = m.x
	Regiment.edit_of(s, code).y_m = m.y
	Regiment.edit_of(s, code).order = ArmySystem.ORDER_GARRISON
	assert_eq(LedgerLinks.province_now(data, s, {"regiment_code": code}), elsewhere)
	HouseLevies.settle_owners(data, s)
	assert_eq(HouseLevies.house_of(data, s, code), "Harrow")
	assert_true(HouseLevies.is_kings(data, s, code))

func _free_days_letters() -> Array:
	return s.missives.filter(func(m: Dictionary) -> bool: return String(m["kind"]) == "free_days")

func test_the_marshal_writes_once_when_a_houses_free_days_run_low() -> void:
	var warn := int(data.bal("house_free_days_warn"))
	var two := _serving(s.absolute_day() - 10, warn + 3)
	Regiment.edit_of(s, String(two[1])).service_part().free_days = warn + 2
	_summoned(10)
	HouseLevies.step_day(data, s)
	assert_true(_free_days_letters().is_empty(), "the fewest left is one above the warning")
	_next_day()
	HouseLevies.step_day(data, s)
	var letters := _free_days_letters()
	assert_eq(letters.size(), 1, "the fewest left reaches the warning")
	var facts: Dictionary = {}
	for f: Dictionary in letters[0]["facts"]:
		facts[String(f["key"])] = f
	assert_eq(int(facts["free_days@Harrow"]["exact"]), warn)
	assert_eq(int(facts["regiments@Harrow"]["exact"]), 2)
	for i in 3:
		_next_day()
		HouseLevies.step_day(data, s)
	assert_eq(_free_days_letters().size(), 1, "once for the men who came together")
	_serving(s.absolute_day(), warn)
	_summoned(0)
	_next_day()
	HouseLevies.step_day(data, s)
	assert_eq(_free_days_letters().size(), 2, "men summoned anew are warned of again")

## A crown's column that passed to a house in the field serves it with no
## summons on record: its free days run out under a letter all the same.
func test_the_marshal_writes_for_a_crown_column_put_into_a_houses_service() -> void:
	var found := _crown_raised()
	var code := String(found[0])
	var warn := int(data.bal("house_free_days_warn"))
	Regiment.edit_of(s, code).order = ArmySystem.ORDER_MARCH
	Regiment.edit_of(s, code).service_part().free_days = warn + 2
	_give_province(String(found[1]), "Harrow")
	HouseLevies.settle_owners(data, s)
	assert_true((s.houses["Harrow"] as Dictionary).get("summons", {}).is_empty(), "nobody summoned it")
	HouseLevies.step_day(data, s)
	assert_true(_free_days_letters().is_empty(), "one day above the warning")
	for i in 3:
		_next_day()
		HouseLevies.step_day(data, s)
	var letters := _free_days_letters()
	assert_eq(letters.size(), 1, "once")
	assert_eq(int((letters[0]["facts"] as Array)[0]["exact"]), warn)

func test_a_regiment_not_yet_come_raises_no_free_days_letter() -> void:
	_serving(s.absolute_day() + 5, 1)
	_summoned(0)
	HouseLevies.step_day(data, s)
	assert_true(_free_days_letters().is_empty())

## --- summoned, before the king's first order (§5.2) ---

## Harrow's free regiments, summoned and come today, with a weaker foe on its
## land: [the regiments, the foe].
func _summoned_and_raided() -> Array:
	var free := _harrow_free()
	s.houses["Harrow"]["purse"] = 100000
	s.houses["Harrow"]["memory"] = 100
	var foes := _foes_at(_near_penkley(), true)
	HouseSummons.send(data, s, "Harrow", free)
	s.couriers.clear()
	HouseSummons.arrive(data, s, "Harrow")
	for c: String in free:
		assert_true(HouseLevies.is_kings(data, s, c), c + " has come")
	return [free, String(foes[0])]

func test_summoned_men_defend_their_land_until_an_order_reaches_them() -> void:
	var got := _summoned_and_raided()
	var free: Array = got[0]
	var ordered := String(free[0])
	CourierSystem.deliver_local(data, s, ordered, {"action_code": "ARMY_GARRISON", "regiment": ordered})
	HouseLevies.defend_day(data, s)
	assert_eq(String(s.regiments[ordered].order), ArmySystem.ORDER_GARRISON, "the king told it to stand")
	assert_gt(free.size(), 1)
	for c: String in free.slice(1):
		assert_eq(_dest(c), Units.at_m(data, s, got[1]), c + " goes at the riders by itself")

func test_an_area_task_is_an_order_and_a_load_of_food_is_not() -> void:
	var free: Array = _summoned_and_raided()[0]
	_task_of_two(String(free[0]), String(free[1]))
	for code: String in free.slice(0, 2):
		s.army_tasks["AT90"]["units"][code]["received_day"] = s.absolute_day()
	var fed := String(free[2])
	CourierSystem.deliver_local(data, s, fed, {"action_code": "SUPPLY_CARRY_SET", "regiment": fed, "days": 5})
	assert_false(HouseLevies.on_its_own(s, String(free[0])), "on the king's task")
	assert_true(HouseLevies.on_its_own(s, fed), "its bread is no place to stand")

func test_men_summoned_a_second_time_defend_again_until_the_next_order() -> void:
	var free: Array = _summoned_and_raided()[0]
	var code := String(free[0])
	CourierSystem.deliver_local(data, s, code, {"action_code": "ARMY_GARRISON", "regiment": code})
	HouseLevies.send_home(data, s, "Harrow", free, false)
	Regiment.edit_of(s, code).order = ArmySystem.ORDER_GARRISON   # it is home
	HouseLevies.step_day(data, s)
	assert_true(HouseLevies.on_its_own(s, code), "at home")
	HouseSummons.arrive(data, s, "Harrow")
	assert_true((s.regiments[code].house_service != null and s.regiments[code].house_service.holds("service")), "summoned again")
	assert_true(HouseLevies.on_its_own(s, code), "last year's order binds it no more")
