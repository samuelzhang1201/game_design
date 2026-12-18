extends GutTest
## HouseLevies (ECONOMY_SYSTEM.md §5.1, §5.4): whose a regiment is, and the
## service and free days stored on its record.

const SuiteData := preload("res://tests/suite_data.gd")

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
		assert_eq(String(s.regiments[code]["house"]), crown, code)
		assert_true(HouseLevies.is_kings(data, s, code), code)

func test_a_militia_unit_is_the_crowns() -> void:
	var code := _harrow_regiment()
	s.regiments["militia:test"] = (s.regiments[code] as Dictionary).duplicate(true)
	s.regiments["militia:test"].erase("house")
	s.regiments["militia:test"]["militia_town"] = "town"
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
	assert_eq(int(s.regiments[code]["free_days"]), int(data.bal("house_free_days")))

func test_regiments_of_is_in_ordered_order() -> void:
	var mine := HouseLevies.regiments_of(data, s, "Harrow")
	assert_false(mine.is_empty())
	assert_eq(mine, ArmySystem.ordered(data, s, mine))

func test_a_serving_regiment_is_the_kings_from_its_day_until_it_goes_home() -> void:
	var code := _harrow_regiment()
	var today := s.absolute_day()
	s.regiments[code]["service"] = {"from_day": today + 15}
	assert_false(HouseLevies.is_kings(data, s, code), "a late arrival is not his yet")
	s.regiments[code]["service"] = {"from_day": today}
	assert_true(HouseLevies.is_kings(data, s, code))
	s.regiments[code]["going_home"] = true
	assert_false(HouseLevies.is_kings(data, s, code))
	assert_eq(HouseLevies.house_of(data, s, code), "Harrow")

func test_the_crown_taking_the_province_takes_its_regiment_at_the_months_end() -> void:
	var code := _harrow_regiment()
	var province := String(Units.row(data, code, s)["province_code"])
	s.regiments[code]["service"] = {"from_day": 3}
	s.regiments[code]["free_days"] = 12
	_give_province(province, MapManors.crown(s))
	assert_eq(HouseLevies.house_of(data, s, code), "Harrow", "it moves only at the month's end")
	HouseLevies.settle_owners(data, s)
	assert_eq(HouseLevies.house_of(data, s, code), MapManors.crown(s))
	assert_eq(s.regiments[code]["service"], {"from_day": 3}, "its service stays")
	assert_eq(int(s.regiments[code]["free_days"]), 12, "its free days stay")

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
	s.regiments[code]["house"] = MapManors.crown(s)
	s.regiments[code]["crown_raised"] = true
	HouseLevies.settle_owners(data, s)
	assert_eq(HouseLevies.house_of(data, s, code), MapManors.crown(s))
	s.regiments[code].erase("house")
	assert_eq(HouseLevies.house_of(data, s, code), MapManors.crown(s), "read without a stored house")

func test_ensure_restores_houses_and_marks_a_marching_house_regiment_serving() -> void:
	var code := _harrow_regiment()
	var want: Dictionary = {}
	for c: String in s.regiments:
		want[c] = String(s.regiments[c]["house"])
		s.regiments[c].erase("house")
		s.regiments[c].erase("free_days")
		s.regiments[c].erase("service")
	s.regiments[code]["order"] = ArmySystem.ORDER_MARCH
	s.day += 7
	HouseLevies.ensure(data, s)
	for c: String in s.regiments:
		assert_eq(String(s.regiments[c]["house"]), want[c], c)
	assert_eq(s.regiments[code]["service"], {"from_day": s.absolute_day()})
	assert_eq(int(s.regiments[code]["free_days"]), 40)
	assert_true(HouseLevies.is_kings(data, s, code))

func test_ensure_marks_a_house_regiment_away_from_its_provinces_serving() -> void:
	var code := _harrow_regiment()
	var crown_reg := _first(func(r: Dictionary) -> bool: return String(r.get("is_royal", "0")) == "1")
	s.regiments[code].erase("house")
	s.regiments[code].erase("service")
	s.regiments[code]["x_m"] = s.regiments[crown_reg]["x_m"]
	s.regiments[code]["y_m"] = s.regiments[crown_reg]["y_m"]
	HouseLevies.ensure(data, s)
	assert_eq(String(s.regiments[code]["house"]), "Harrow")
	assert_eq(s.regiments[code]["service"], {"from_day": s.absolute_day()})

func test_a_save_keeps_house_service_and_free_days() -> void:
	var code := _harrow_regiment()
	s.regiments[code]["service"] = {"from_day": 9}
	s.regiments[code]["free_days"] = 31
	s.regiments[code]["going_home"] = true
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(back.regiments, s.regiments)
	assert_eq(typeof(back.regiments[code]["free_days"]), TYPE_INT)
	assert_eq(typeof(back.regiments[code]["service"]["from_day"]), TYPE_INT)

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
	s.regiments[code].erase("house")
	s.regiments[code]["captured"] = true
	s.regiments[code]["x_m"] = s.regiments[crown_reg]["x_m"]
	s.regiments[code]["y_m"] = s.regiments[crown_reg]["y_m"]
	HouseLevies.ensure(data, s)
	assert_false(s.regiments[code].has("service"), "a captured regiment is at home")
	s.regiments[code].erase("house")
	s.regiments[code].erase("captured")
	s.regiments[code]["x_m"] = -100000000
	s.regiments[code]["y_m"] = -100000000
	assert_eq(String(LedgerLinks.regiment_provinces(data, s)[code]["province"]), "")
	HouseLevies.ensure(data, s)
	assert_false(s.regiments[code].has("service"), "one in no province is at home")
	s.regiments[code].erase("house")
	s.regiments[code]["order"] = ArmySystem.ORDER_MARCH
	HouseLevies.ensure(data, s)
	assert_eq(s.regiments[code]["service"], {"from_day": s.absolute_day()}, "unless it marches")
