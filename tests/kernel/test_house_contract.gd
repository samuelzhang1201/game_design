extends GutTest
## HouseContract (ECONOMY_SYSTEM.md §4): the record of each house of the
## realm, its seed and its regard of the crown.

const SuiteData := preload("res://tests/suite_data.gd")
const RunDir := preload("res://tests/run_dir.gd")

var data: DataRepository
var s: GameState

func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 44)

func test_every_house_of_the_realm_but_the_crowns_has_a_purse() -> void:
	assert_eq(s.houses.size(), 16)
	assert_false(s.houses.has(MapManors.crown(s)))
	assert_eq(s.houses["Harrow"].purse, 1507)
	assert_eq(s.houses["Ashvale"].purse, 2274)
	assert_eq(s.houses["Harrow"].unpaid, 0)

func test_regard_is_opinion_plus_memory_clamped() -> void:
	var was := MapManors.house_opinion(data, s, "Harrow")
	HouseContract.remember(data, s, "Harrow", -15, Msg.make("house.reason.pressed", {"gold": 40}))
	assert_eq(HouseContract.regard(data, s, "Harrow"), was - 15)
	assert_eq(s.houses["Harrow"].log[-1].delta, -15.0)
	HouseBook.edit_of(s, "Harrow").memory = -100
	assert_eq(HouseContract.regard(data, s, "Harrow"), maxi(was - 100, -100))

func test_an_old_save_is_seeded_on_load() -> void:
	var d := s.to_dict()
	d.erase("houses")
	var old := GameState.from_dict(d)
	assert_eq(old.houses, {})
	HouseContract.ensure(data, old)
	assert_eq(StateRecord.save_table(old.houses), StateRecord.save_table(s.houses))

func test_a_save_without_houses_is_seeded_by_the_load_command() -> void:
	var path := RunDir.dir("house_contract").path_join("old.json")
	var d := s.to_dict()
	d.erase("houses")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(d, "", true, true))
	f.close()
	var kernel := Kernel.new(data)
	kernel.post(&"load_campaign", [path])
	kernel.step()
	assert_eq(StateRecord.save_table(kernel.state.houses), StateRecord.save_table(s.houses))
	assert_eq(kernel.state.houses.size(), 16)
	DirAccess.remove_absolute(path)

func test_a_save_keeps_the_houses() -> void:
	HouseContract.remember(data, s, "Harrow", -5, Msg.make("house.reason.undefended"))
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(StateRecord.save_table(back.houses), StateRecord.save_table(s.houses))

func test_a_renamed_royal_house_owes_nothing() -> void:
	var was := MapManors.crown(s)
	s.player_setup["house_was"] = was
	(s.characters["you"] as Character).family_name = "Newname"
	MapManors.invalidate()
	var all := HouseContract.houses(data, s)
	assert_false(was in all)
	assert_false("Newname" in all)

func test_the_log_keeps_the_newest() -> void:
	var keep := int(data.bal("house_log_keep"))
	for i in keep + 5:
		HouseContract.remember(data, s, "Harrow", 1, Msg.make("house.reason.undefended"))
	assert_eq(s.houses["Harrow"].log.size(), keep)

func test_the_months_arithmetic() -> void:
	assert_eq(HouseContract.month(data, 1504, 1507, 10),
		{"tax": 1504, "dues": 300, "withheld": 0, "for_party": false, "paid": 300, "household": 602, "change": 602})
	assert_eq(HouseContract.month(data, 1504, 1507, -25),
		{"tax": 1504, "dues": 300, "withheld": 45, "for_party": false, "paid": 255, "household": 624, "change": 625})
	assert_eq(HouseContract.month(data, 1504, 1507, -100)["withheld"], 180, "never past 600 permille")
	assert_eq(HouseContract.month(data, 1504, 12000, 10)["household"], 959, "a hoard is spent down")
	assert_eq(HouseContract.month(data, 0, 10, 0)["change"], -1, "with no tax the whole purse is a hoard")

func test_the_month_is_conserved_to_the_coin() -> void:
	HouseContract.remember(data, s, "Harrow", -60, Msg.make("house.reason.undefended"))
	var p := RealmEconomy.purses(data, s)
	var by: Dictionary = RealmEconomy.realm(data, s)["by_house"]
	var paid := 0
	for h: String in p["houses"]:
		var m: Dictionary = p["houses"][h]
		assert_eq(int(by.get(h, 0)), int(m["paid"]) + int(m["household"]) + int(m["change"]), h)
		paid += int(m["paid"])
	assert_eq(paid, int(p["realm_share"]["tax"]))
	assert_eq(int(by[MapManors.crown(s)]), int(p["lord"]["tax"]))

func test_settling_moves_the_purses_and_writes_the_debt_down() -> void:
	HouseContract.remember(data, s, "Harrow", -60, Msg.make("house.reason.undefended"))
	var m: Dictionary = RealmEconomy.purses(data, s)["houses"]["Harrow"]
	var purse := s.houses["Harrow"].purse
	var tick := TickEngine.new(data)
	tick._settle_economy(s, TickReport.new())
	assert_gt(int(m["withheld"]), 0)
	assert_eq(s.houses["Harrow"].purse, purse + int(m["change"]))
	assert_eq(s.houses["Harrow"].unpaid, int(m["withheld"]))
	assert_eq(s.houses["Harrow"].log[-1].kind, "dues")
	assert_eq(s.houses["Harrow"].memory, -59, "a month fades one point")
	assert_true("Harrow" in tick.began_withholding)

func test_a_read_never_seeds_a_house() -> void:
	s.houses.erase("Harrow")
	var m: Dictionary = RealmEconomy.purses(data, s)["houses"]["Harrow"]
	assert_false(s.houses.has("Harrow"))
	assert_eq(m, HouseContract.month(data, int(m["tax"]), 0, HouseContract.regard(data, s, "Harrow")))

func test_land_an_enemy_holds_pays_nobody() -> void:
	var cell := int(MapManors.manors_of_house(data, s, "Harrow", data.resolve_realm("player_realm"))[0])
	var tax := int(RealmEconomy.line_of(data, s, cell)["tax"])
	var before: Dictionary = RealmEconomy.realm(data, s)["by_house"].duplicate()
	var enemy := MapObjects.house_name_of(data, String(data.provinces.keys().filter(func(c: String) -> bool:
		return MapOwnership.owner_of(data, s, c) == data.resolve_realm("raider_realm"))[0]))
	MapManors.set_owner(data, s, cell, enemy, Msg.make("manor.reason.taken_in_siege", {"by": "x", "town": "y"}))
	var p := RealmEconomy.purses(data, s)
	assert_eq(int(p["houses"]["Harrow"]["tax"]), int(before["Harrow"]) - tax)
	assert_false((p["houses"] as Dictionary).has(enemy))


func test_pay_in_and_pay_out_move_a_realm_purse_in_whole_gold() -> void:
	var before := s.houses["Harrow"].purse
	HouseContract.pay_in(data, s, "Harrow", 40)
	assert_eq(s.houses["Harrow"].purse, before + 40)
	assert_eq(HouseContract.pay_out(data, s, "Harrow", 15), 15)
	assert_eq(HouseContract.pay_out(data, s, "Harrow", before + 1000), before + 25, "takes at most what it holds")
	assert_eq(s.houses["Harrow"].purse, 0)

func test_pay_in_seeds_a_house_with_no_record_and_the_crown_gets_lord_gold() -> void:
	s.houses.erase("Harrow")
	HouseContract.pay_in(data, s, "Harrow", 5)
	assert_eq(s.houses["Harrow"].purse, 1507 + 5)
	var lord := float(s.metrics["lord_gold"])
	HouseContract.pay_in(data, s, MapManors.crown(s), 7)
	assert_eq(float(s.metrics["lord_gold"]), lord + 7.0)
	var houses_before := StateRecord.save_table(s.houses)
	HouseContract.pay_in(data, s, "Nowhere", 9)
	assert_eq(HouseContract.pay_out(data, s, "Nowhere", 9), 0)
	assert_eq(StateRecord.save_table(s.houses), houses_before, "a house outside the realm has no purse")

func test_an_older_save_keeps_which_plots_were_found_out() -> void:
	var d := s.to_dict()
	var row: Dictionary = GameState.decode_values(d["houses"])["Harrow"]
	row["log"] = [{"tick": 1, "kind": "plot", "delta": 5, "reason": Msg.make("house.reason.undefended"), "found": true},
		{"tick": 2, "kind": "plot", "delta": 6, "reason": Msg.make("house.reason.undefended"), "found": false}]
	d["houses"] = GameState.encode_values({"Harrow": row})
	var log := GameState.from_dict(d).houses["Harrow"].log
	assert_eq(log.map(func(line: Change.Entry) -> String: return line.kind), [HouseBook.PLOT_FOUND, HouseBook.PLOT])
	assert_eq([log[0].delta, log[1].delta], [5.0, 6.0])

## Every province that carries Harrow's name is the raider's now.
func _harrow_loses_its_land() -> void:
	for province: String in data.provinces:
		if MapManors.province_house(data, s, province) == "Harrow":
			s.province_owner[province] = data.resolve_realm("raider_realm")
	assert_false("Harrow" in HouseContract.houses(data, s))

## Its purse outlives its land, both ways: paid in, it can be paid out of.
func test_a_house_that_lost_its_land_keeps_its_purse() -> void:
	_harrow_loses_its_land()
	HouseContract.pay_in(data, s, "Harrow", 40)
	assert_eq(HouseContract.purse_of(s, "Harrow"), 1547)
	assert_eq(HouseContract.pay_out(data, s, "Harrow", 47), 47)
	assert_eq(HouseContract.purse_of(s, "Harrow"), 1500)
	assert_eq(HouseContract.pay_out(data, s, "Harrow", 9000), 1500, "never below 0")

func test_find_ignores_case_and_a_leading_house() -> void:
	assert_eq(HouseContract.find(data, s, "house harrow"), "Harrow")
	assert_eq(HouseContract.find(data, s, " HARROW "), "Harrow")
	assert_eq(HouseContract.find(data, s, "Nobody"), "")
	assert_eq(HouseContract.find(data, s, MapManors.crown(s)), "")

func test_press_takes_what_the_purse_holds() -> void:
	var sys := ActionSystem.new(data)
	HouseBook.edit_of(s, "Harrow").unpaid = 90
	HouseBook.edit_of(s, "Harrow").purse = 60
	var gold: float = s.metrics["treasury"]
	var req := ActionRequest.make("DUES_PRESS", {"house": "house harrow"})
	assert_eq(sys.validate(req, s), Msg.ok())
	sys.execute(req, s)
	assert_eq([s.houses["Harrow"].purse, s.houses["Harrow"].unpaid, s.houses["Harrow"].memory], [0, 30, -10])
	assert_eq(s.metrics["treasury"], gold + 60.0 - 2.0)

func test_forgive_strikes_the_debt_out() -> void:
	var sys := ActionSystem.new(data)
	HouseBook.edit_of(s, "Harrow").unpaid = 90
	var dues := int(RealmEconomy.purses(data, s)["houses"]["Harrow"]["dues"])
	sys.execute(ActionRequest.make("DUES_FORGIVE", {"house": "Harrow"}), s)
	assert_eq([s.houses["Harrow"].unpaid, s.houses["Harrow"].memory], [0, 8 * 90 / dues])

func test_forgiveness_is_worth_what_was_owed() -> void:
	var dues := int(RealmEconomy.purses(data, s)["houses"]["Harrow"]["dues"])
	for c: Array in [[dues, 8], [dues / 2, 4], [dues / 9, 0], [dues * 5, 16]]:
		HouseBook.edit_of(s, "Harrow").unpaid = c[0]
		HouseBook.edit_of(s, "Harrow").memory = 0
		HouseContract.forgive(data, s, "Harrow")
		assert_eq(s.houses["Harrow"].memory, c[1], "forgiving %d of %d a month" % [c[0], dues])

func test_what_cannot_be_pressed() -> void:
	var sys := ActionSystem.new(data)
	for c: Array in [["Nobody", 90, 50, "order.refused.no_such_house"], [MapManors.crown(s), 90, 50, "order.refused.no_such_house"],
			["Harrow", 0, 50, "order.refused.nothing_owed"], ["Harrow", 90, 0, "order.refused.house_purse_empty"]]:
		HouseBook.edit_of(s, "Harrow").unpaid = c[1]
		HouseBook.edit_of(s, "Harrow").purse = c[2]
		assert_eq(Msg.key_of(sys.validate(ActionRequest.make("DUES_PRESS", {"house": c[0]}), s)), c[3])

func test_forgive_is_refused_only_for_no_house_or_no_debt() -> void:
	var sys := ActionSystem.new(data)
	HouseBook.edit_of(s, "Harrow").unpaid = 90
	HouseBook.edit_of(s, "Harrow").purse = 0
	assert_eq(sys.validate(ActionRequest.make("DUES_FORGIVE", {"house": "Harrow"}), s), Msg.ok())
	assert_eq(Msg.key_of(sys.validate(ActionRequest.make("DUES_FORGIVE", {"house": "Nobody"}), s)), "order.refused.no_such_house")
	HouseBook.edit_of(s, "Harrow").unpaid = 0
	assert_eq(Msg.key_of(sys.validate(ActionRequest.make("DUES_FORGIVE", {"house": "Harrow"}), s)), "order.refused.nothing_owed")


## A province Harrow controls where no crown regiment stands.
func _harrow_province() -> String:
	var held: Dictionary = {}
	for entry: Dictionary in LedgerLinks.regiment_provinces(data, s).values():
		held[String(entry["province"])] = true
	for code: String in data.provinces.keys():
		if not held.has(code) and MapObjects.province_is_players(data, s, code) and MapManors.controller_of(data, s, code) == "Harrow":
			return code
	return ""

## Puts one foe column in the middle of `province`.
func _foe_in(province: String) -> String:
	var prov: Dictionary = data.provinces[province]
	var m := ArmyRoute.pack_to_metres(data, Vector2(float(prov["center_x"]), float(prov["center_y"])))
	var host: Dictionary = data.raid_hosts[0]
	host["appear_day"] = s.absolute_day() - 10
	EnemyAi.spawn(data, s, host)
	var code := String(s.foes.keys()[0])
	for c: String in s.foes:
		Regiment.edit_of(s, c).x_m = m.x
		Regiment.edit_of(s, c).y_m = m.y
	return code

## Puts one regiment of the king in the middle of `province`; its code.
func _crown_regiment_in(province: String) -> String:
	var prov: Dictionary = data.provinces[province]
	var m := ArmyRoute.pack_to_metres(data, Vector2(float(prov["center_x"]), float(prov["center_y"])))
	var code := String(s.regiments.keys()[0])
	Regiment.edit_of(s, code).x_m = m.x
	Regiment.edit_of(s, code).y_m = m.y
	return code

func test_thirty_days_undefended_cost_five() -> void:
	var province := _harrow_province()
	assert_ne(province, "")
	_foe_in(province)
	for i in 29:
		HouseContract.step_day(data, s)
	assert_eq(s.houses["Harrow"].memory, 0)
	assert_eq(s.houses["Harrow"].enemy_days, 29)
	HouseContract.step_day(data, s)
	assert_eq(s.houses["Harrow"].memory, -5)
	assert_eq(s.houses["Harrow"].enemy_days, 0)
	assert_eq(Msg.key_of(s.houses["Harrow"].log[-1].reason), "house.reason.undefended")

func test_the_day_itself_counts_the_enemy() -> void:
	_foe_in(_harrow_province())
	assert_eq(String(TickEngine.new(data).resolve_day(s).status), "complete")
	assert_eq(s.houses["Harrow"].enemy_days, 1)

func test_a_kings_regiment_there_starts_the_count_again() -> void:
	var province := _harrow_province()
	_foe_in(province)
	for i in 20:
		HouseContract.step_day(data, s)
	assert_eq(s.houses["Harrow"].enemy_days, 20)
	_crown_regiment_in(province)
	HouseContract.step_day(data, s)
	assert_eq(s.houses["Harrow"].enemy_days, 0)

func test_a_regiment_without_living_men_defends_nothing() -> void:
	var province := _harrow_province()
	_foe_in(province)
	var code := _crown_regiment_in(province)
	for id: String in UnitRoster.cohort_ids_of(s, code):
		var cohort: MilitaryCohort = s.military_cohorts[id]
		cohort.fit = 0
		cohort.wounded = 0
	HouseContract.step_day(data, s)
	assert_eq(String(LedgerLinks.regiment_provinces(data, s)[code]["province"]), province, "the roster keeps it there")
	assert_eq(s.houses["Harrow"].enemy_days, 1)

func test_a_captured_regiment_defends_nothing() -> void:
	var province := _harrow_province()
	_foe_in(province)
	Regiment.edit_of(s, _crown_regiment_in(province)).tie.captured = true
	HouseContract.step_day(data, s)
	assert_eq(s.houses["Harrow"].enemy_days, 1)

func test_a_towns_own_militia_is_not_the_kings_regiment() -> void:
	var province := _harrow_province()
	_foe_in(province)
	Regiment.edit_of(s, _crown_regiment_in(province)).militia_town = String(data.provinces[province]["capital_burg"])
	HouseContract.step_day(data, s)
	assert_eq(s.houses["Harrow"].enemy_days, 1)

## Every manor of `province` passes to the raider's house, as a capture passes them.
func _raider_takes(province: String) -> String:
	var raider := data.resolve_realm("raider_realm")
	var house := ""
	for code: String in data.provinces:
		if house == "" and MapOwnership.owner_of(data, s, code) == raider:
			house = MapObjects.house_name_of(data, code)
	for id: int in MapManors.manors_of_province(data, province, s):
		MapManors.set_owner(data, s, id, house, Msg.make("manor.reason.taken_in_siege", {"by": "x", "town": "y"}))
	return house

func test_a_province_the_enemy_takes_still_counts_for_its_own_house() -> void:
	var province := _harrow_province()
	_foe_in(province)
	for i in 29:
		HouseContract.step_day(data, s)
	assert_eq(s.houses["Harrow"].enemy_days, 29)
	var taker := _raider_takes(province)
	assert_eq(MapManors.controller_of(data, s, province), taker)
	assert_false(taker in HouseContract.houses(data, s))
	HouseContract.step_day(data, s)
	assert_eq(s.houses["Harrow"].memory, -5)
	assert_eq(s.houses["Harrow"].enemy_days, 0)
	assert_eq(Msg.key_of(s.houses["Harrow"].log[-1].reason), "house.reason.undefended")
	assert_false(s.houses.has(taker), "the taker owes the crown nothing")

func test_the_crowns_own_province_taken_counts_for_no_house() -> void:
	var province := ""
	for code: String in data.provinces:
		if province == "" and MapObjects.province_is_players(data, s, code) \
				and MapManors.province_house(data, s, code) == MapManors.crown(s):
			province = code
	assert_ne(province, "")
	_foe_in(province)
	for code: String in s.regiments:
		Regiment.edit_of(s, code).tie.captured = true
	_raider_takes(province)
	var before := StateRecord.save_table(s.houses)
	HouseContract.step_day(data, s)
	assert_eq(StateRecord.save_table(s.houses), before)

func test_a_quiet_realm_has_no_count() -> void:
	HouseBook.edit_of(s, "Harrow").enemy_days = 7
	HouseContract.step_day(data, s)
	assert_eq(s.houses["Harrow"].enemy_days, 0)

func _dues_letters() -> Array:
	return s.missives.filter(func(m: Missive) -> bool: return m.kind == "dues")

func test_the_first_withholding_sends_one_letter() -> void:
	for family: String in s.houses:
		HouseContract.remember(data, s, family, 100, Msg.make("house.reason.forgiven", {"gold": 0}))
	for family: String in ["Harrow", "Haldock"]:
		HouseBook.edit_of(s, family).memory = -60
	var tick := TickEngine.new(data)
	tick._settle_month(s)
	assert_eq(tick.began_withholding.size(), 2)
	assert_true("Harrow" in tick.began_withholding and "Haldock" in tick.began_withholding)
	var letters := _dues_letters()
	assert_eq(letters.size(), 1)
	assert_eq(letters[0].column, "truth")
	var keys: Array = letters[0].facts.map(func(f: Missive.Fact) -> String: return f.key)
	for family: String in ["Harrow", "Haldock"]:
		for fact: String in ["withheld@", "regard@", "purse@"]:
			assert_true((fact + family) in keys, fact + family)
	assert_eq(keys.size(), 6, "only the two houses of the test")
	tick._settle_month(s)
	assert_eq(_dues_letters().size(), 1, "already withholding: no second letter")

func test_a_purse_is_a_word_until_reported() -> void:
	assert_null(HouseContract.purse_known(s, "Harrow"))
	assert_eq(HouseContract.purse_band(data, s, "Harrow"), "poor")
	HouseContract.remember(data, s, "Harrow", -60, Msg.make("house.reason.undefended"))
	TickEngine.new(data)._settle_month(s)
	var letter: Missive = _dues_letters()[0]
	var known := HouseContract.purse_known(s, "Harrow")
	assert_eq(known.fact.key, "purse@Harrow")
	assert_eq((known.fact as Missive.Exact).exact, s.houses["Harrow"].purse)
	assert_same(known.letter, letter)
	assert_eq(known.letter.column, "truth")


func _loaded() -> GameState:
	return GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))

func test_the_same_member_speaks_for_a_house_before_and_after_a_load() -> void:
	var back := _loaded()
	for family: String in s.houses:
		assert_eq(MapManors.house_voice(data, back, family), MapManors.house_voice(data, s, family), family)
		assert_eq(MapManors.house_opinion(data, back, family), MapManors.house_opinion(data, s, family), family)
	assert_eq(MapManors.house_voice(data, s, "O-kala"), "char_princess")
	assert_eq(MapManors.house_opinion(data, s, "O-kala"), -5)

func test_a_family_with_two_councillors_has_the_first_seat_speak_both_ways() -> void:
	var seats: Array = data.seats.keys()
	var a := Character.new()
	a.id = "zz_a"
	a.family_name = "Harrow"
	var b := Character.new()
	b.id = "aa_b"
	b.family_name = "Harrow"
	s.characters["zz_a"] = a
	s.characters["aa_b"] = b
	s.council[seats[1]] = "aa_b"
	s.council[seats[0]] = "zz_a"
	assert_eq(MapManors.house_voice(data, s, "Harrow"), "zz_a", "the first seat of the table")
	assert_eq(MapManors.house_voice(data, _loaded(), "Harrow"), "zz_a")


func test_a_councillor_appointed_later_speaks_for_his_house_at_once() -> void:
	var silent := ""
	for family: String in HouseContract.houses(data, s):
		if MapManors.house_voice(data, s, family) == "":
			silent = family
			break
	assert_ne(silent, "", "a house with nobody at court")
	assert_eq(int(RealmEconomy.purses(data, s)["houses"][silent]["withheld"]), 0)
	var c := Character.new()
	c.id = "zz_new"
	c.family_name = silent
	c.opinion = -100
	s.characters["zz_new"] = c
	s.council[data.seats.keys()[0]] = "zz_new"
	assert_eq(HouseContract.regard(data, s, silent), -100)
	var m: Dictionary = RealmEconomy.purses(data, s)["houses"][silent]
	assert_gt(int(m["withheld"]), 0)
	assert_eq(int(m["withheld"]), HouseContract.month(data, int(m["tax"]), HouseContract.purse_of(s, silent), -100)["withheld"])
	s.characters["zz_new"].opinion = 0
	assert_eq(int(RealmEconomy.purses(data, s)["houses"][silent]["withheld"]), 0, "and his opinion now")

func test_the_houses_regards_are_each_houses_own() -> void:
	HouseContract.remember(data, s, "Harrow", -15, Msg.make("house.reason.undefended"))
	var families := HouseContract.houses(data, s)
	var all := HouseContract.regards(data, s, families)
	assert_eq(all.keys(), families)
	for family: String in families:
		assert_eq(all[family], clampi(MapManors.house_opinion(data, s, family) + s.houses[family].memory, -100, 100), family)


func test_the_dues_letter_stands_on_land_the_house_controls() -> void:
	var other := ""
	for family: String in HouseContract.houses(data, s):
		var home := ""
		for code: String in data.provinces.keys():
			if MapObjects.house_name_of(data, code) == family and MapObjects.province_is_players(data, s, code):
				home = code
		var held := HouseContract.provinces_of(data, s, family)
		if home == "" or not home in held or held.size() < 2:
			continue
		other = "Ashvale" if family != "Ashvale" else "Harrow"
		for id: int in MapManors.manors_of_province(data, home, s):
			MapManors.set_owner(data, s, id, other, Msg.make("manor.reason.taken_in_siege", {"by": "x", "town": "y"}))
		held = HouseContract.provinces_of(data, s, family)
		if held.is_empty() or home in held:
			continue
		var by_name := data.provinces.keys().filter(func(c: String) -> bool: return MapObjects.house_name_of(data, c) == family)
		if String(by_name[0]) == String(held[0]):
			continue   # the name alone would find the same province
		HouseContract.log_line(data, s, family, HouseBook.DUES, 3, Msg.make("house.reason.withheld", {"gold": 3, "regard_signed": -5}))
		var letter := MissiveWriter.dues_withheld(data, s, [family])
		assert_eq(letter.subject.code, held[0])
		assert_ne(letter.subject.code, home)
		return
	fail_test("no house with a lost home province and another province")

func test_only_the_house_with_a_foe_in_its_province_counts() -> void:
	_foe_in(_harrow_province())
	HouseContract.step_day(data, s)
	for family: String in s.houses:
		assert_eq(s.houses[family].enemy_days, 1 if family == "Harrow" else 0, family)

func test_a_foe_without_men_does_not_count() -> void:
	_foe_in(_harrow_province())
	for code: String in s.foes:
		for id: String in UnitRoster.cohort_ids_of(s, code):
			var cohort: MilitaryCohort = s.military_cohorts[id]
			cohort.fit = 0
			cohort.wounded = 0
	HouseContract.step_day(data, s)
	assert_eq(s.houses["Harrow"].enemy_days, 0)

## The province outside the realm is Harrow's by its manors, so only the realm
## keeps the foe in it from counting.
func test_a_foe_outside_the_realm_does_not_count() -> void:
	_foe_in(_harrow_province())
	var held: Dictionary = {}
	for entry: Dictionary in LedgerLinks.regiment_provinces(data, s).values():
		held[String(entry["province"])] = true
	var outside := ""
	for code: String in data.provinces.keys():
		if not held.has(code) and not MapObjects.province_is_players(data, s, code) \
				and not MapManors.manors_of_province(data, code, s).is_empty():
			outside = code
			break
	for id: int in MapManors.manors_of_province(data, outside, s):
		MapManors.set_owner(data, s, id, "Harrow", Msg.make("manor.reason.taken_in_siege", {"by": "x", "town": "y"}))
	assert_eq(MapManors.controller_of(data, s, outside), "Harrow")
	var prov: Dictionary = data.provinces[outside]
	var m := ArmyRoute.pack_to_metres(data, Vector2(float(prov["center_x"]), float(prov["center_y"])))
	for code: String in s.foes:
		Regiment.edit_of(s, code).x_m = m.x
		Regiment.edit_of(s, code).y_m = m.y
		assert_eq(LedgerLinks.province_now(data, s, Unit.from_row({"regiment_code": code})), outside)
	HouseContract.step_day(data, s)
	for family: String in s.houses:
		assert_eq(s.houses[family].enemy_days, 0, family)

func test_the_newest_letter_states_the_purse_even_when_it_stands_first() -> void:
	var old := Missive.new("dues", "truth", 10, MapTarget.point(Vector2.ZERO), Msg.make("letter.title.dues"),
		[Missive.Exact.new("purse@Harrow", "x", 111)])
	var fresh := Missive.new("dues", "truth", 40, MapTarget.point(Vector2.ZERO), Msg.make("letter.title.dues"),
		[Missive.Exact.new("purse@Harrow", "x", 222)])
	old.id = 3
	fresh.id = 9
	s.missives = [fresh, old]
	assert_eq((HouseContract.purse_known(s, "Harrow").fact as Missive.Exact).exact, 222)
	s.missives = [old, fresh]
	assert_eq((HouseContract.purse_known(s, "Harrow").fact as Missive.Exact).exact, 222)
