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
	data.arms["infantry"].crew = 1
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
	assert_eq(HouseMen.house_of(data, s, crown_reg), MapManors.crown(s))
	assert_eq(HouseMen.house_of(data, s, harrow_reg), "Harrow")

## A land regiment of a parent regiment raised in `province`, not royal.
func _raised_in(province: String) -> String:
	var codes: Array = s.regiments.keys()
	codes.sort()
	for code: String in codes:
		var r := Units.row(data, code, s)
		if r.province_code == province and not r.is_royal \
				and not r.is_naval and r.parent_code != "" \
				and Regiment.militia_town_of(s, code) == "":
			return code
	return ""

## `n` commoners and `nobles` nobles under `code`'s banner, in `arm`.
func _men(code: String, n: int, nobles := 0, arm := "infantry") -> void:
	var row := Unit.edit_of(s, code)
	for a: String in data.arms:
		row.set_men(a, 0)
	data.arms[arm].crew = 1
	row.set_men(arm, n + nobles)
	s.world["economy.provinces.%s.rural_population" % crown_home] = 100000
	var recruits: Array[MilitaryCohort] = [MilitaryCohort.of("c_" + code, code, crown_home, "rural_population", "commoner", n)]
	if nobles > 0:
		recruits.append(MilitaryCohort.of("n_" + code, code, crown_home, "rural_population", "noble", nobles))
	var result := MilitaryRoster.mobilize(data, s, "raise:" + code, recruits, "Pay test enlistment")
	assert_true(result.is_ok(), str(result.error))
	assert_eq(ArmySystem.living_count(data, s, code), n + nobles)

## Stand `code` in the first manor cell of `province`.
func _place(code: String, province: String) -> void:
	var cells: Array = MapManors.manors_of_province(data, province, s)
	var m := MapCoords.pack_to_metres(data, MapTerrain.cell_center(data, data.cells[int(cells[0])]))
	Regiment.edit_of(s, code).x_m = m.x
	Regiment.edit_of(s, code).y_m = m.y
	assert_eq(Units.province_now(data, s, Units.row(data, code, s)), province)

func _days(n: int) -> void:
	for i in n:
		ArmyPay.step_day(data, s)

func _month(days := 30) -> ArmyPay.Paid:
	_days(days)
	var out := ArmyPay.settle_month(data, s)
	s.tick += 1
	return out

func _serve(code: String, free_days: int) -> void:
	Regiment.edit_of(s, code).house_service.service = Regiment.Service.new(s.absolute_day())
	Regiment.edit_of(s, code).house_service.free_days = free_days

func test_the_crowns_men_cost_the_home_rate_at_home_and_the_field_rate_abroad() -> void:
	_men(crown_reg, 1000)
	s.metrics["treasury"] = 1000.0
	_place(crown_reg, crown_home)
	assert_eq(_month().crown, 25)
	_place(crown_reg, harrow_home)
	assert_eq(_month().crown, 125)
	assert_eq(_month(15).crown, 62, "half a month is half the pay, floored once")
	assert_eq(int(s.metrics["treasury"]), 1000 - 25 - 125 - 62)

func test_a_house_pays_its_men_at_home_from_its_purse() -> void:
	_men(harrow_reg, 1000)
	_place(harrow_reg, harrow_home)
	s.metrics["treasury"] = 1000.0
	HouseBook.edit_of(s, "Harrow").purse = 500
	var out := _month()
	assert_eq(out.houses["Harrow"], 25)
	assert_eq(s.houses["Harrow"].purse, 475)
	assert_eq(out.crown, 0)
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
	HouseBook.edit_of(s, "Harrow").purse = 200
	assert_eq(_month().houses["Harrow"], 125)
	assert_eq(_month().houses["Harrow"], 75, "as far as it goes")
	assert_eq(HouseContract.purse_of(s, "Harrow"), 0)

func test_a_summoned_regiment_is_its_houses_for_the_free_days_then_the_crowns() -> void:
	_men(harrow_reg, 1000)
	_place(harrow_reg, harrow_home)
	_serve(harrow_reg, 40)
	s.metrics["treasury"] = 1000.0
	HouseBook.edit_of(s, "Harrow").purse = 500
	var out := _month()
	assert_eq(out.houses["Harrow"], 125, "summoned, the house pays the field rate")
	assert_eq(out.crown, 0)
	Regiment.edit_of(s, harrow_reg).house_service.free_days = 0
	out = _month()
	assert_eq(out.crown, 125, "past the free days the crown pays")
	assert_false(out.houses.has("Harrow"))
	assert_eq(s.houses["Harrow"].purse, 375)
	assert_eq(int(s.metrics["treasury"]), 875)

func test_a_short_treasury_pays_the_crowns_own_first_and_the_rest_is_owed() -> void:
	_men(crown_reg, 900, 100)  # 112.5 + 62.5 = 175 gold a month in the field
	_place(crown_reg, harrow_home)
	_men(harrow_reg, 1000)
	_serve(harrow_reg, 0)
	assert_eq(ArmyPay.month_bill(data, s), 300)
	s.metrics["treasury"] = 100.0
	var out := _month()
	assert_eq(out.crown, 100)
	assert_eq(out.owed, 200)
	assert_eq(int(s.metrics["treasury"]), 0)
	assert_eq(s.regiments[crown_reg].house_service.owed, 75, "the crown's own are paid first")
	assert_eq(s.regiments[harrow_reg].house_service.owed, 125)
	assert_eq(s.regiments[crown_reg].house_service.owed_months, 1)
	assert_eq(s.regiments[harrow_reg].house_service.owed_months, 1)
	_month()
	assert_eq(s.regiments[crown_reg].house_service.owed, 250)
	assert_eq(s.regiments[harrow_reg].house_service.owed_months, 2)
	s.metrics["treasury"] = 10000.0
	out = _month()
	assert_eq(out.crown, 250 + 250 + 175 + 125, "arrears and the month, in full")
	assert_eq(out.owed, 0)
	assert_eq(s.regiments[crown_reg].house_service.owed_months, 0)
	assert_eq(s.regiments[harrow_reg].house_service.owed_months, 0)

func test_a_house_pays_what_its_purse_holds_and_owes_nothing() -> void:
	_men(harrow_reg, 1000)
	_place(harrow_reg, harrow_home)
	HouseBook.edit_of(s, "Harrow").purse = 10
	var out := _month()
	assert_eq(out.houses["Harrow"], 10)
	assert_eq(s.houses["Harrow"].purse, 0)
	assert_eq(out.owed, 0)
	assert_eq(s.regiments[harrow_reg].house_service.owed, 0)

func test_the_month_is_settled_once_and_survives_a_save() -> void:
	_men(crown_reg, 1000)
	_place(crown_reg, harrow_home)
	s.metrics["treasury"] = 1000.0
	_days(30)
	assert_eq(ArmyPay.settle_month(data, s).crown, 125)
	assert_eq(int(s.metrics["treasury"]), 875)
	var found := false
	for line in s.world_log:
		if line.source == "military_wages:2":
			found = true
			assert_false(Msg.is_blank(line.reason))
	assert_true(found, "the wage debit is a reasoned WorldLedger line")
	var before := SaveLoad.state_hash(s)
	s = GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	var again := ArmyPay.settle_month(data, s)
	assert_true(again.is_ok())
	assert_eq([again.crown, again.houses.size()], [0, 0], "nobody is paid twice")
	assert_eq(SaveLoad.state_hash(s), before)

func test_a_regiment_with_no_men_counts_no_days() -> void:
	_men(crown_reg, 1000)
	_days(3)
	for code: String in s.regiments:
		if code != crown_reg:
			assert_false(s.regiments[code].house_service.pay_days != null, code)
	assert_eq(int(s.regiments[crown_reg].house_service.pay_days.crown_home) + int(s.regiments[crown_reg].house_service.pay_days.crown_field), 3)

func test_a_crown_fleet_at_sea_costs_the_field_rate() -> void:
	var fleet := ""
	for code: String in s.regiments:
		if Units.is_naval(data, code, s):
			fleet = code
			break
	assert_ne(fleet, "")
	_men(fleet, 1000, 0, "fleet")
	for i: Variant in data.cells:
		var cell: Dictionary = data.cells[i]
		if MapTerrain.is_sea(cell):
			var m := MapCoords.pack_to_metres(data, MapTerrain.cell_center(data, cell))
			Regiment.edit_of(s, fleet).x_m = m.x
			Regiment.edit_of(s, fleet).y_m = m.y
			break
	assert_eq(Units.province_now(data, s, Units.row(data, fleet, s)), "", "the fleet is at sea")
	s.metrics["treasury"] = 1000.0
	assert_eq(_month().crown, 125)

func test_one_payer_is_floored_once_a_month() -> void:
	var second := ""
	var codes: Array = s.regiments.keys()
	codes.sort()
	for code: String in codes:
		var r := Units.row(data, code, s)
		if code != crown_reg and HouseMen.house_of(data, s, code) == MapManors.crown(s) \
				and not r.is_naval and r.parent_code != "":
			second = code
			break
	assert_ne(second, "")
	_men(crown_reg, 100)
	_men(second, 100)
	_place(crown_reg, harrow_home)
	_place(second, harrow_home)
	s.metrics["treasury"] = 1000.0
	var out := _month()
	assert_eq(out.crown, 25, "12.5 and 12.5 gold are 25 together, floored once")
	s.metrics["treasury"] = 10.0
	out = _month()
	assert_eq(out.crown, 10)
	assert_eq(s.regiments[crown_reg].house_service.owed + s.regiments[second].house_service.owed, 15,
		"what was paid and what is owed add up to the month's one charge")

func test_house_days_are_charged_to_the_house_that_kept_the_regiment() -> void:
	_men(harrow_reg, 1000)
	_place(harrow_reg, crown_home)
	HouseBook.edit_of(s, "Harrow").purse = 500
	s.metrics["treasury"] = 1000.0
	s.tick = 1
	s.day = Calendar.DAYS_PER_TICK
	_days(Calendar.DAYS_PER_TICK - 1)
	var raised := Units.province_of(data, harrow_reg, s)
	for cell: int in MapManors.manors_of_province(data, raised, s):
		MapManors.set_owner(data, s, cell, MapManors.crown(s), "a test conquest")
	TickEngine.new(data).advance(s)
	assert_eq(HouseMen.house_of(data, s, harrow_reg), MapManors.crown(s), "the regiment passed at the month's end")
	assert_true(s.military_events.has("military_wages:1"))
	var pay := s.houses["Harrow"].log.filter(func(line: Change.Entry) -> bool: return line.kind == HouseBook.PAY)
	assert_eq(pay.size(), 1)
	assert_eq(pay[0].delta, -125.0, "the month's house days are Harrow's")

## --- When the pay runs out (ECONOMY_SYSTEM.md §8 steps 2 and 4) ---------------

func _letters(kind: String) -> Array:
	return s.missives.filter(func(m: Missive) -> bool: return m.kind == kind)

## The facts of a letter by key.
func _facts(letter: Missive) -> Dictionary:
	var out: Dictionary = {}
	for f: Missive.Fact in letter.facts:
		out[f.key] = f
	return out

## The month's end as the kernel runs it: the regiments' month, then the houses'.
func _settle() -> void:
	_days(30)
	ArmyPay.settle_month(data, s)
	ArmyPay.settle_arrears(data, s)
	ArmySystem.settle_month(data, s)
	HouseLevies.settle_month(data, s)
	s.tick += 1

## How many of Harrow's log lines of this tick carry `reason`.
func _memory_lines(reason: String) -> int:
	return s.houses["Harrow"].log.filter(func(e: Change.Entry) -> bool:
		return e.tick == s.tick and Msg.key_of(e.reason) == reason).size()

func test_a_month_unpaid_lowers_the_morale_mark_by_fifteen() -> void:
	_men(crown_reg, 1000)
	var mark := ArmySystem.month_mark(data, s, crown_reg)
	assert_gte(mark, 15, "the mark has room to fall")
	Regiment.edit_of(s, crown_reg).house_service.owed = 10
	Regiment.edit_of(s, crown_reg).house_service.owed_months = 1
	assert_eq(ArmySystem.month_mark(data, s, crown_reg), mark - 15)

func test_the_marshal_writes_when_pay_is_missed_naming_the_day_the_houses_go_home() -> void:
	_men(crown_reg, 1000)
	_place(crown_reg, harrow_home)
	_men(harrow_reg, 1000)
	_serve(harrow_reg, 0)
	s.metrics["treasury"] = 0.0
	var first_tick := s.tick
	_days(30)
	ArmyPay.settle_month(data, s)
	ArmyPay.settle_arrears(data, s)
	ArmySystem.settle_month(data, s)
	ArmyPay.settle_month(data, s)
	ArmyPay.settle_arrears(data, s)
	ArmySystem.settle_month(data, s)
	var letters := _letters("pay_missed")
	assert_eq(letters.size(), 1, "one letter a month")
	var facts := _facts(letters[0])
	assert_eq((facts["owed"] as Missive.Exact).exact, 250)
	assert_eq((facts["regiments"] as Missive.Exact).exact, 2)
	var home_day: Dictionary = Calendar.date(first_tick + 2)
	assert_eq(facts["home_day"].told(), home_day, "the end of the third month unpaid")
	s.tick += 1
	_days(30)
	ArmyPay.settle_month(data, s)
	ArmyPay.settle_arrears(data, s)
	ArmySystem.settle_month(data, s)
	letters = _letters("pay_missed")
	assert_eq(letters.size(), 2)
	assert_eq(_facts(letters[1])["home_day"].told(), home_day, "the same day, a month nearer")
	assert_false(s.regiments[harrow_reg].house_service.going_home, "two months: still serving")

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
	ArmyPay.settle_month(data, s)
	ArmyPay.settle_arrears(data, s)
	ArmySystem.settle_month(data, s)
	var memory := s.houses["Harrow"].memory
	HouseLevies.settle_month(data, s)
	assert_eq(s.regiments[harrow_reg].house_service.owed_months, 3)
	assert_true(s.regiments[harrow_reg].house_service.going_home, "Harrow takes its men home")
	assert_eq(s.houses["Harrow"].memory, memory - 8, "the month's unpaid line, once, and no +5")
	assert_eq(_memory_lines("house.reason.unpaid"), 1)
	assert_eq(_memory_lines("house.reason.sent_early"), 0)
	var letters := _letters("left_unpaid")
	assert_eq(letters.size(), 1)
	var facts := _facts(letters[0])
	assert_eq((facts["regiments@Harrow"] as Missive.Exact).exact, 1)
	assert_eq((facts["owed@Harrow"] as Missive.Exact).exact, s.regiments[harrow_reg].house_service.owed)
	assert_false(s.regiments[crown_reg].house_service.going_home, "the crown's own stay")
	s.tick += 1
	_settle()
	assert_eq(_letters("left_unpaid").size(), 1, "a house leaves once")
	assert_true(s.regiments.has(harrow_reg) and s.regiments.has(crown_reg), "the campaign goes on")

func test_a_regiment_in_a_battle_leaves_when_the_battle_ends() -> void:
	_men(harrow_reg, 1000)
	_serve(harrow_reg, 0)
	Regiment.edit_of(s, harrow_reg).house_service.owed = 300
	Regiment.edit_of(s, harrow_reg).house_service.owed_months = 2
	s.metrics["treasury"] = 0.0
	s.battles.append(Battle.from_dict({"id": 900, "att": [harrow_reg], "def": []}))
	_days(30)
	ArmyPay.settle_month(data, s)
	ArmyPay.settle_arrears(data, s)
	ArmySystem.settle_month(data, s)
	assert_eq(s.regiments[harrow_reg].house_service.owed_months, 3)
	assert_false(s.regiments[harrow_reg].house_service.going_home, "it fights on")
	ArmyPay.unpaid_leave(data, s)
	assert_true(_letters("left_unpaid").is_empty())
	s.battles.clear()
	ArmyPay.unpaid_leave(data, s)
	assert_true(s.regiments[harrow_reg].house_service.going_home, "the battle over, it goes")
	ArmyPay.unpaid_leave(data, s)
	assert_eq(_letters("left_unpaid").size(), 1)

## The purse a house pays its men from is explained on its page: the pay is a
## line of its log, named by its reason.
func test_a_houses_pay_to_its_men_is_a_line_of_its_log() -> void:
	_men(harrow_reg, 1000)
	_place(harrow_reg, harrow_home)
	HouseBook.edit_of(s, "Harrow").purse = 500
	_month()
	var line := s.houses["Harrow"].log[-1]
	assert_eq([line.kind, int(line.delta), line.tick], [HouseBook.PAY, -25, 2])
	assert_eq(line.reason, Msg.make("house.reason.paid_men", {"gold": 25}))
	HouseBook.edit_of(s, "Harrow").purse = 0
	var before := s.houses["Harrow"].log.size()
	_month()
	assert_eq(s.houses["Harrow"].log.size(), before, "nothing paid, no line")

## A day's pay, a month's bill, its settlement and the regiments' owners ask who controls a province for
## every regiment, and a count walks the province's manors: it is counted once a change of land.
func test_the_pay_counts_who_controls_a_province_once() -> void:
	var counted := SuiteData.counting(data)
	var live := SuiteData.campaign(data, 44)   # every regiment of the pack, its men in it
	HouseLevies.ensure(counted, live)
	assert_gt(live.regiments.size(), 40)
	__pay_round(counted, live)
	var kept: Dictionary = StateCache.of(live, &"map_manors")["controller"]
	var controllers: Dictionary = kept["of"]
	assert_gt(controllers.size(), 0)
	controllers.make_read_only()   # a province counted again would be written here
	counted.asked = 0
	__pay_round(counted, live)
	assert_true(is_same(kept["of"], controllers), "the counts of the first round are used")
	gut.p("%d regiments: a round reads %d balance values" % [live.regiments.size(), counted.asked])
	assert_lt(counted.asked, live.regiments.size(), "a round reads no value for each regiment")


func __pay_round(repo: DataRepository, live: GameState) -> void:
	ArmyPay.step_day(repo, live)
	ArmyPay.month_bill(repo, live)
	ArmyPay.settle_month(repo, live)
	HouseLevies.settle_owners(repo, live)


## The campaign as it opens, its regiments with their men and commanders, one of the crown's own standing
## on another house's land; the others at home, its enemies out of the way.
func _whole_campaign() -> Dictionary[String, Regiment]:
	s = SuiteData.campaign(data, 44)
	HouseLevies.ensure(data, s)
	HouseContract.ensure(data, s)
	var foes := s.foes.duplicate()
	s.foes.clear()
	_place(crown_reg, harrow_home)
	return foes


func _a_month_owed() -> Missive:
	s.metrics["treasury"] = 0.0
	_days(30)
	ArmyPay.settle_month(data, s)
	ArmyPay.settle_arrears(data, s)
	return _letters("pay_missed")[-1]


func _offer(letter: Missive, action: String) -> OrderOffer:
	for offer in MissiveBoard.orders_of(data, s, letter):
		if offer.request.action_code == action:
			return offer
	return null


func test_the_letter_on_missed_pay_names_the_men_kept_in_the_field_for_nothing() -> void:
	_whole_campaign()
	var each := ArmyPay.month_of_each(data, s)[crown_reg]
	assert_between(each.here, each.at_home * 5, each.at_home * 5 + 4, "five times the pay, each floored")
	var facts := _facts(_a_month_owed())
	assert_eq(facts["idle@" + crown_reg].told(),
		Msg.make("letter.pay.idle_one", {"here": Msg.num(each.here), "home": Msg.num(each.at_home)}))
	assert_eq(facts["idle"].told()["params"]["n"], IdleRegiments.of(data, s).size())


func test_a_king_with_an_empty_chest_sends_the_crowns_men_home() -> void:
	_whole_campaign()
	var letter := _a_month_owed()
	s.metrics["treasury"] = -65.0
	var offer := _offer(letter, "CROWN_SEND_HOME")
	assert_eq(offer.error, Msg.ok(), "it costs no gold")
	var marshal: Character = s.characters[s.council["marshal"]]
	var regard := marshal.opinion
	assert_true(ActionSystem.new(data).execute(offer.request, s).ok)
	assert_eq(float(s.metrics["treasury"]), -65.0)
	assert_lt(marshal.opinion, regard, "the marshal likes it no better than a house's men sent home")
	var regiment := Regiment.of(s, crown_reg)
	assert_eq(regiment.order, ArmySystem.ORDER_MARCH)
	var to := MapTarget.point(MapCoords.metres_to_pack(data, Vector2i(regiment.dest_x_m, regiment.dest_y_m)))
	assert_eq(MapManors.controller_of(data, s, MapManors.province_at(data, to, s)), MapManors.crown(s))
	assert_null(_offer(letter, "CROWN_SEND_HOME"), "all of them are on the road")
	assert_eq(ActionSystem.new(data).validate(ActionRequest.make("CROWN_SEND_HOME", {}), s)["key"], "order.refused.none_idle")


func test_a_houses_men_past_their_free_days_go_home_by_its_order() -> void:
	_whole_campaign()
	_place(harrow_reg, harrow_home)
	_serve(harrow_reg, 0)
	var letter := _a_month_owed()
	var offer := _offer(letter, "HOUSE_SEND_HOME")
	assert_eq([offer.request.params["house"], offer.request.params["regiments"], offer.error], ["Harrow", [harrow_reg], Msg.ok()])
	assert_eq(_facts(letter)["idle@" + harrow_reg].told()["params"]["home"], Msg.num(0), "its house pays it there")


func test_men_at_home_or_near_an_enemy_are_not_idle() -> void:
	var foes := _whole_campaign()
	var idle := func() -> bool: return IdleRegiments.of(data, s).any(func(one: ArmyPay.Upkeep) -> bool: return one.code == crown_reg)
	assert_true(idle.call())
	var foe: String = foes.keys().filter(func(code: String) -> bool: return foes[code] != null)[0]
	s.foes[foe] = foes[foe]
	assert_gt(ArmySystem.living_count(data, s, foe), 0)
	var at := Regiment.of(s, crown_reg).at()
	Regiment.edit_of(s, foe).y_m = at.y
	Regiment.edit_of(s, foe).x_m = at.x + 50000
	assert_false(idle.call(), "an enemy 50 km away")
	Regiment.edit_of(s, foe).x_m = at.x + 70000
	assert_true(idle.call(), "70 km away")
	_place(crown_reg, crown_home)
	assert_false(idle.call(), "at home")
