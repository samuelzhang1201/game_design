extends GutTest
## ArmyPay (ECONOMY_SYSTEM.md §5.5, §8): pay counted by the day and by who
## pays it, the crown's arrears, the houses' purses.

const SuiteData := preload("res://tests/suite_data.gd")

var data: DataRepository
var s: GameState
var crown_reg: String
var harrow_reg: String
var crown_home: String
var harrow_home: String

func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 44)
	HouseLevies.ensure(data, s)
	s.military_rosters.clear()
	s.military_cohorts.clear()
	s.military_events.clear()
	s.tick = 2
	s.day = 1
	data.world_table("military", "unit_types")["infantry"]["crew"] = "1"
	for province: String in MapManors.controlled_provinces(data, s):
		crown_reg = _raised_in(province)
		if crown_reg != "":
			crown_home = province
			break
	for province: String in HouseContract.provinces_of(data, s, "Harrow"):
		harrow_reg = _raised_in(province)
		if harrow_reg != "":
			harrow_home = province
			break
	assert_ne(crown_reg, "")
	assert_ne(harrow_reg, "")
	assert_eq(HouseLevies.house_of(data, s, crown_reg), MapManors.crown(s))
	assert_eq(HouseLevies.house_of(data, s, harrow_reg), "Harrow")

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

## `n` commoners and `nobles` nobles under `code`'s banner, in `arm`.
func _men(code: String, n: int, nobles := 0, arm := "infantry") -> void:
	var row: Dictionary = s.army_roster[code]
	for a: String in data.world_table("military", "unit_types"):
		row[a] = "0"
	data.world_table("military", "unit_types")[arm]["crew"] = "1"
	row[arm] = str(n + nobles)
	s.world["economy.provinces.%s.rural_population" % crown_home] = 100000
	var result := MilitaryRoster.mobilize(data, s, "raise:" + code, [{"id": "c_" + code, "unit_code": code,
		"source_province": crown_home, "source_population_field": "rural_population", "identity": "commoner",
		"family_name": "", "stage": "active", "count": n}] + ([{"id": "n_" + code, "unit_code": code,
		"source_province": crown_home, "source_population_field": "rural_population", "identity": "noble",
		"family_name": "", "stage": "active", "count": nobles}] if nobles > 0 else []), "Pay test enlistment")
	assert_false(result.has("error"), str(result))
	assert_eq(ArmySystem.living_count(data, s, code), n + nobles)

## Stand `code` in the first manor cell of `province`.
func _place(code: String, province: String) -> void:
	var cells: Array = MapManors.manors_of_province(data, province, s)
	var m := ArmyRoute.pack_to_metres(data, MapTerrain.cell_center(data, data.cells[int(cells[0])]))
	s.regiments[code]["x_m"] = m.x
	s.regiments[code]["y_m"] = m.y
	assert_eq(LedgerLinks.province_now(data, s, Units.row(data, code, s)), province)

func _days(n: int) -> void:
	for i in n:
		ArmyPay.step_day(data, s)

func _month(days := 30) -> Dictionary:
	_days(days)
	var out := ArmyPay.settle_month(data, s)
	s.tick += 1
	return out

func _serve(code: String, free_days: int) -> void:
	s.regiments[code]["service"] = {"from_day": s.absolute_day()}
	s.regiments[code]["free_days"] = free_days

func test_the_crowns_men_cost_the_home_rate_at_home_and_the_field_rate_abroad() -> void:
	_men(crown_reg, 1000)
	s.metrics["treasury"] = 1000.0
	_place(crown_reg, crown_home)
	assert_eq(int(_month()["crown"]), 25)
	_place(crown_reg, harrow_home)
	assert_eq(int(_month()["crown"]), 125)
	assert_eq(int(_month(15)["crown"]), 62, "half a month is half the pay, floored once")
	assert_eq(int(s.metrics["treasury"]), 1000 - 25 - 125 - 62)

func test_a_house_pays_its_men_at_home_from_its_purse() -> void:
	_men(harrow_reg, 1000)
	_place(harrow_reg, harrow_home)
	s.metrics["treasury"] = 1000.0
	s.houses["Harrow"]["purse"] = 500
	var out := _month()
	assert_eq(int(out["houses"]["Harrow"]), 25)
	assert_eq(int(s.houses["Harrow"]["purse"]), 475)
	assert_eq(int(out["crown"]), 0)
	assert_eq(int(s.metrics["treasury"]), 1000)

func test_a_summoned_regiment_is_its_houses_for_the_free_days_then_the_crowns() -> void:
	_men(harrow_reg, 1000)
	_place(harrow_reg, harrow_home)
	_serve(harrow_reg, 40)
	s.metrics["treasury"] = 1000.0
	s.houses["Harrow"]["purse"] = 500
	var out := _month()
	assert_eq(int(out["houses"]["Harrow"]), 125, "summoned, the house pays the field rate")
	assert_eq(int(out["crown"]), 0)
	s.regiments[harrow_reg]["free_days"] = 0
	out = _month()
	assert_eq(int(out["crown"]), 125, "past the free days the crown pays")
	assert_false(out["houses"].has("Harrow"))
	assert_eq(int(s.houses["Harrow"]["purse"]), 375)
	assert_eq(int(s.metrics["treasury"]), 875)

func test_a_short_treasury_pays_the_crowns_own_first_and_the_rest_is_owed() -> void:
	_men(crown_reg, 900, 100)  # 112.5 + 62.5 = 175 gold a month in the field
	_place(crown_reg, harrow_home)
	_men(harrow_reg, 1000)
	_serve(harrow_reg, 0)
	assert_eq(ArmyPay.month_bill(data, s), 300)
	s.metrics["treasury"] = 100.0
	var out := _month()
	assert_eq(int(out["crown"]), 100)
	assert_eq(int(out["owed"]), 200)
	assert_eq(int(s.metrics["treasury"]), 0)
	assert_eq(int(s.regiments[crown_reg]["owed"]), 75, "the crown's own are paid first")
	assert_eq(int(s.regiments[harrow_reg]["owed"]), 125)
	assert_eq(int(s.regiments[crown_reg]["owed_months"]), 1)
	assert_eq(int(s.regiments[harrow_reg]["owed_months"]), 1)
	_month()
	assert_eq(int(s.regiments[crown_reg]["owed"]), 250)
	assert_eq(int(s.regiments[harrow_reg]["owed_months"]), 2)
	s.metrics["treasury"] = 10000.0
	out = _month()
	assert_eq(int(out["crown"]), 250 + 250 + 175 + 125, "arrears and the month, in full")
	assert_eq(int(out["owed"]), 0)
	assert_eq(int(s.regiments[crown_reg]["owed_months"]), 0)
	assert_eq(int(s.regiments[harrow_reg]["owed_months"]), 0)

func test_a_house_pays_what_its_purse_holds_and_owes_nothing() -> void:
	_men(harrow_reg, 1000)
	_place(harrow_reg, harrow_home)
	s.houses["Harrow"]["purse"] = 10
	var out := _month()
	assert_eq(int(out["houses"]["Harrow"]), 10)
	assert_eq(int(s.houses["Harrow"]["purse"]), 0)
	assert_eq(int(out["owed"]), 0)
	assert_eq(int(s.regiments[harrow_reg].get("owed", 0)), 0)

func test_the_month_is_settled_once_and_survives_a_save() -> void:
	_men(crown_reg, 1000)
	_place(crown_reg, harrow_home)
	s.metrics["treasury"] = 1000.0
	_days(30)
	var first := ArmyPay.settle_month(data, s)
	assert_eq(int(s.metrics["treasury"]), 875)
	var found := false
	for line: Dictionary in s.world_log:
		if String(line.get("source", "")) == "military_wages:2":
			found = true
			assert_false(Msg.is_blank(line.get("reason", "")))
	assert_true(found, "the wage debit is a reasoned WorldLedger line")
	var before := SaveLoad.state_hash(s)
	s = GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(ArmyPay.settle_month(data, s), first)
	assert_eq(SaveLoad.state_hash(s), before)

func test_a_regiment_with_no_men_counts_no_days() -> void:
	_men(crown_reg, 1000)
	_days(3)
	for code: String in s.regiments:
		if code != crown_reg:
			assert_false(s.regiments[code].has("pay_days"), code)
	assert_eq(int(s.regiments[crown_reg]["pay_days"]["crown_home"]) + int(s.regiments[crown_reg]["pay_days"]["crown_field"]), 3)

func test_a_crown_fleet_at_sea_costs_the_field_rate() -> void:
	var fleet := ""
	for code: String in s.regiments:
		if String(Units.row(data, code, s).get("is_naval", "0")) == "1":
			fleet = code
			break
	assert_ne(fleet, "")
	_men(fleet, 1000, 0, "fleet")
	for i: Variant in data.cells:
		var cell: Dictionary = data.cells[i]
		if MapTerrain.is_sea(cell):
			var m := ArmyRoute.pack_to_metres(data, MapTerrain.cell_center(data, cell))
			s.regiments[fleet]["x_m"] = m.x
			s.regiments[fleet]["y_m"] = m.y
			break
	assert_eq(LedgerLinks.province_now(data, s, Units.row(data, fleet, s)), "", "the fleet is at sea")
	s.metrics["treasury"] = 1000.0
	assert_eq(int(_month()["crown"]), 125)

func test_one_payer_is_floored_once_a_month() -> void:
	var second := ""
	var codes: Array = s.regiments.keys()
	codes.sort()
	for code: String in codes:
		var r := Units.row(data, code, s)
		if code != crown_reg and HouseLevies.house_of(data, s, code) == MapManors.crown(s) \
				and String(r.get("is_naval", "0")) == "0" and String(r.get("parent_code", "")) != "":
			second = code
			break
	assert_ne(second, "")
	_men(crown_reg, 100)
	_men(second, 100)
	_place(crown_reg, harrow_home)
	_place(second, harrow_home)
	s.metrics["treasury"] = 1000.0
	var out := _month()
	assert_eq(int(out["crown"]), 25, "12.5 and 12.5 gold are 25 together, floored once")
	s.metrics["treasury"] = 10.0
	out = _month()
	assert_eq(int(out["crown"]), 10)
	assert_eq(int(s.regiments[crown_reg].get("owed", 0)) + int(s.regiments[second].get("owed", 0)), 15,
		"what was paid and what is owed add up to the month's one charge")

func test_house_days_are_charged_to_the_house_that_kept_the_regiment() -> void:
	_men(harrow_reg, 1000)
	_place(harrow_reg, crown_home)
	s.houses["Harrow"]["purse"] = 500
	s.metrics["treasury"] = 1000.0
	s.tick = 1
	s.day = Calendar.DAYS_PER_TICK
	_days(Calendar.DAYS_PER_TICK - 1)
	var raised := String(Units.row(data, harrow_reg, s).get("province_code", ""))
	for cell: int in MapManors.manors_of_province(data, raised, s):
		MapManors.set_owner(data, s, cell, MapManors.crown(s), "a test conquest")
	TickEngine.new(data).advance(s)
	assert_eq(HouseLevies.house_of(data, s, harrow_reg), MapManors.crown(s), "the regiment passed at the month's end")
	var paid: Dictionary = s.military_events["military_wages:1"]["result"]
	assert_eq(int(paid["houses"].get("Harrow", 0)), 125, "the month's house days are Harrow's")
