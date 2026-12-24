extends GutTest
## ArmyPay (ECONOMY_SYSTEM.md §5.5, §8): pay counted by the day and by who
## pays it, the crown's arrears, the houses' purses.

const SuiteData := preload("res://tests/suite_data.gd")
const TimeBudget := preload("res://tests/time_budget.gd")
## A day's pay, a month's bill, its settlement and the regiments' owners
## together, in TimeBudget references, past which they trip: who controls a
## province is counted once a change of land, not once a regiment (which took
## more than one and a half).
const PAY_TRIPWIRE_REFS := 1.0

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
	Regiment.edit_of(s, code).x_m = m.x
	Regiment.edit_of(s, code).y_m = m.y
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
	Regiment.edit_of(s, code).service_part().service = {"from_day": s.absolute_day()}
	Regiment.edit_of(s, code).service_part().free_days = free_days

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

## Its regiments keep the house they had when an enemy takes its land, and the
## house goes on paying them from what its purse holds (ECONOMY_SYSTEM.md §4.1).
func test_a_house_that_lost_its_land_pays_its_men_while_its_purse_holds() -> void:
	_men(harrow_reg, 1000)
	_place(harrow_reg, crown_home)
	for province: String in data.provinces:
		if MapManors.province_house(data, s, province) == "Harrow":
			s.province_owner[province] = data.resolve_realm("raider_realm")
	assert_false("Harrow" in HouseContract.houses(data, s))
	s.houses["Harrow"]["purse"] = 200
	assert_eq(int(_month()["houses"]["Harrow"]), 125)
	assert_eq(int(_month()["houses"]["Harrow"]), 75, "as far as it goes")
	assert_eq(HouseContract.purse_of(s, "Harrow"), 0)

func test_a_summoned_regiment_is_its_houses_for_the_free_days_then_the_crowns() -> void:
	_men(harrow_reg, 1000)
	_place(harrow_reg, harrow_home)
	_serve(harrow_reg, 40)
	s.metrics["treasury"] = 1000.0
	s.houses["Harrow"]["purse"] = 500
	var out := _month()
	assert_eq(int(out["houses"]["Harrow"]), 125, "summoned, the house pays the field rate")
	assert_eq(int(out["crown"]), 0)
	Regiment.edit_of(s, harrow_reg).service_part().free_days = 0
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
	assert_eq(s.regiments[crown_reg].service_read().owed, 75, "the crown's own are paid first")
	assert_eq(s.regiments[harrow_reg].service_read().owed, 125)
	assert_eq(s.regiments[crown_reg].service_read().owed_months, 1)
	assert_eq(s.regiments[harrow_reg].service_read().owed_months, 1)
	_month()
	assert_eq(s.regiments[crown_reg].service_read().owed, 250)
	assert_eq(s.regiments[harrow_reg].service_read().owed_months, 2)
	s.metrics["treasury"] = 10000.0
	out = _month()
	assert_eq(int(out["crown"]), 250 + 250 + 175 + 125, "arrears and the month, in full")
	assert_eq(int(out["owed"]), 0)
	assert_eq(s.regiments[crown_reg].service_read().owed_months, 0)
	assert_eq(s.regiments[harrow_reg].service_read().owed_months, 0)

func test_a_house_pays_what_its_purse_holds_and_owes_nothing() -> void:
	_men(harrow_reg, 1000)
	_place(harrow_reg, harrow_home)
	s.houses["Harrow"]["purse"] = 10
	var out := _month()
	assert_eq(int(out["houses"]["Harrow"]), 10)
	assert_eq(int(s.houses["Harrow"]["purse"]), 0)
	assert_eq(int(out["owed"]), 0)
	assert_eq(s.regiments[harrow_reg].service_read().owed, 0)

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
			assert_false((s.regiments[code].house_service != null and s.regiments[code].house_service.holds("pay_days")), code)
	assert_eq(int(s.regiments[crown_reg].service_read().pay_days["crown_home"]) + int(s.regiments[crown_reg].service_read().pay_days["crown_field"]), 3)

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
			Regiment.edit_of(s, fleet).x_m = m.x
			Regiment.edit_of(s, fleet).y_m = m.y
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
	assert_eq(s.regiments[crown_reg].service_read().owed + s.regiments[second].service_read().owed, 15,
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

## --- When the pay runs out (ECONOMY_SYSTEM.md §8 steps 2 and 4) ---------------

func _letters(kind: String) -> Array:
	return s.missives.filter(func(m: Dictionary) -> bool: return String(m["kind"]) == kind)

## The facts of a letter by key.
func _facts(letter: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for f: Dictionary in letter["facts"]:
		out[String(f["key"])] = f
	return out

## The month's end as the kernel runs it: the regiments' month, then the houses'.
func _settle() -> void:
	_days(30)
	ArmySystem.settle_month(data, s)
	HouseLevies.settle_month(data, s)
	s.tick += 1

## How many of Harrow's log lines of this tick carry `reason`.
func _memory_lines(reason: String) -> int:
	return (s.houses["Harrow"]["log"] as Array).filter(func(e: Dictionary) -> bool:
		return int(e["tick"]) == s.tick and Msg.key_of(e["reason"]) == reason).size()

func test_a_month_unpaid_lowers_the_morale_mark_by_fifteen() -> void:
	_men(crown_reg, 1000)
	var mark := ArmySystem.month_mark(data, s, crown_reg)
	assert_gte(mark, 15, "the mark has room to fall")
	Regiment.edit_of(s, crown_reg).service_part().owed = 10
	Regiment.edit_of(s, crown_reg).service_part().owed_months = 1
	assert_eq(ArmySystem.month_mark(data, s, crown_reg), mark - 15)

func test_the_marshal_writes_when_pay_is_missed_naming_the_day_the_houses_go_home() -> void:
	_men(crown_reg, 1000)
	_place(crown_reg, harrow_home)
	_men(harrow_reg, 1000)
	_serve(harrow_reg, 0)
	s.metrics["treasury"] = 0.0
	var first_tick := s.tick
	_days(30)
	ArmySystem.settle_month(data, s)
	ArmySystem.settle_month(data, s)
	var letters := _letters("pay_missed")
	assert_eq(letters.size(), 1, "one letter a month")
	var facts := _facts(letters[0])
	assert_eq(int(facts["owed"]["exact"]), 250)
	assert_eq(int(facts["regiments"]["exact"]), 2)
	var home_day: Dictionary = Calendar.date(first_tick + 2)
	assert_eq(facts["home_day"]["text"], home_day, "the end of the third month unpaid")
	s.tick += 1
	_days(30)
	ArmySystem.settle_month(data, s)
	letters = _letters("pay_missed")
	assert_eq(letters.size(), 2)
	assert_eq(_facts(letters[1])["home_day"]["text"], home_day, "the same day, a month nearer")
	assert_false(s.regiments[harrow_reg].service_read().going_home, "two months: still serving")

func test_three_months_unpaid_send_the_houses_regiments_home() -> void:
	_men(crown_reg, 1000)
	_men(harrow_reg, 1000)
	_serve(harrow_reg, 0)
	s.metrics["treasury"] = 0.0
	HouseContract.ensure(data, s)
	_settle()
	_settle()
	assert_true(_letters("left_unpaid").is_empty())
	_days(30)
	ArmySystem.settle_month(data, s)
	var memory := int(s.houses["Harrow"]["memory"])
	HouseLevies.settle_month(data, s)
	assert_eq(s.regiments[harrow_reg].service_read().owed_months, 3)
	assert_true(s.regiments[harrow_reg].service_read().going_home, "Harrow takes its men home")
	assert_eq(int(s.houses["Harrow"]["memory"]), memory - 8, "the month's unpaid line, once, and no +5")
	assert_eq(_memory_lines("house.reason.unpaid"), 1)
	assert_eq(_memory_lines("house.reason.sent_early"), 0)
	var letters := _letters("left_unpaid")
	assert_eq(letters.size(), 1)
	var facts := _facts(letters[0])
	assert_eq(int(facts["regiments@Harrow"]["exact"]), 1)
	assert_eq(int(facts["owed@Harrow"]["exact"]), s.regiments[harrow_reg].service_read().owed)
	assert_false(s.regiments[crown_reg].service_read().going_home, "the crown's own stay")
	s.tick += 1
	_settle()
	assert_eq(_letters("left_unpaid").size(), 1, "a house leaves once")
	assert_true(s.regiments.has(harrow_reg) and s.regiments.has(crown_reg), "the campaign goes on")

func test_a_regiment_in_a_battle_leaves_when_the_battle_ends() -> void:
	_men(harrow_reg, 1000)
	_serve(harrow_reg, 0)
	Regiment.edit_of(s, harrow_reg).service_part().owed = 300
	Regiment.edit_of(s, harrow_reg).service_part().owed_months = 2
	s.metrics["treasury"] = 0.0
	s.battles.append({"id": 900, "att": [harrow_reg], "def": []})
	_days(30)
	ArmySystem.settle_month(data, s)
	assert_eq(s.regiments[harrow_reg].service_read().owed_months, 3)
	assert_false(s.regiments[harrow_reg].service_read().going_home, "it fights on")
	ArmyPay.unpaid_leave(data, s)
	assert_true(_letters("left_unpaid").is_empty())
	s.battles.clear()
	ArmyPay.unpaid_leave(data, s)
	assert_true(s.regiments[harrow_reg].service_read().going_home, "the battle over, it goes")
	ArmyPay.unpaid_leave(data, s)
	assert_eq(_letters("left_unpaid").size(), 1)

## The purse a house pays its men from is explained on its page: the pay is a
## line of its log, named by its reason.
func test_a_houses_pay_to_its_men_is_a_line_of_its_log() -> void:
	_men(harrow_reg, 1000)
	_place(harrow_reg, harrow_home)
	s.houses["Harrow"]["purse"] = 500
	_month()
	var line: Dictionary = (s.houses["Harrow"]["log"] as Array).back()
	assert_eq([String(line["kind"]), int(line["delta"]), int(line["tick"])], ["pay", -25, 2])
	assert_eq(line["reason"], Msg.make("house.reason.paid_men", {"gold": 25}))
	s.houses["Harrow"]["purse"] = 0
	var before := (s.houses["Harrow"]["log"] as Array).size()
	_month()
	assert_eq((s.houses["Harrow"]["log"] as Array).size(), before, "nothing paid, no line")

func test_the_pay_of_the_realms_regiments_stays_inside_its_budget() -> void:
	var live := SuiteData.campaign(data, 44)   # every regiment of the pack, its men in it
	HouseLevies.ensure(data, live)
	assert_gt(live.regiments.size(), 40)
	var ms := INF
	for i in 4:   # the first warms the caches
		var t0 := Time.get_ticks_usec()
		ArmyPay.step_day(data, live)
		ArmyPay.month_bill(data, live)
		ArmyPay.settle_month(data, live)
		HouseLevies.settle_owners(data, live)
		ms = minf(ms, float(Time.get_ticks_usec() - t0) / 1000.0)
	var ref := TimeBudget.reference_ms()
	gut.p("pay: %.2f ms = %.2f references of %.2f ms" % [ms, ms / ref, ref])
	assert_lt(ms / ref, PAY_TRIPWIRE_REFS, "%.2f ms, %.2f references" % [ms, ms / ref])
