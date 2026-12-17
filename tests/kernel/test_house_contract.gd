extends GutTest
## HouseContract (ECONOMY_SYSTEM.md §4): the record of each house of the
## realm, its seed and its regard of the crown.

const SuiteData := preload("res://tests/suite_data.gd")

var data: DataRepository
var s: GameState

func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 44)

func test_every_house_of_the_realm_but_the_crowns_has_a_purse() -> void:
	assert_eq(s.houses.size(), 16)
	assert_false(s.houses.has(MapManors.crown(s)))
	assert_eq(int(s.houses["Harrow"]["purse"]), 1507)
	assert_eq(int(s.houses["Ashvale"]["purse"]), 2274)
	assert_eq(int(s.houses["Harrow"]["unpaid"]), 0)

func test_regard_is_opinion_plus_memory_clamped() -> void:
	var was := MapManors.house_opinion(data, s, "Harrow")
	HouseContract.remember(data, s, "Harrow", -15, Msg.make("house.reason.pressed", {"gold": 40}))
	assert_eq(HouseContract.regard(data, s, "Harrow"), was - 15)
	assert_eq((s.houses["Harrow"]["log"] as Array).back()["delta"], -15)
	s.houses["Harrow"]["memory"] = -100
	assert_eq(HouseContract.regard(data, s, "Harrow"), maxi(was - 100, -100))

func test_an_old_save_is_seeded_on_load() -> void:
	var d := s.to_dict()
	d.erase("houses")
	var old := GameState.from_dict(d)
	assert_eq(old.houses, {})
	HouseContract.ensure(data, old)
	assert_eq(old.houses, s.houses)

func test_a_save_keeps_the_houses() -> void:
	HouseContract.remember(data, s, "Harrow", -5, Msg.make("house.reason.undefended"))
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(back.houses, s.houses)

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
	assert_eq((s.houses["Harrow"]["log"] as Array).size(), keep)

func test_the_months_arithmetic() -> void:
	assert_eq(HouseContract.month(data, 1504, 1507, 10),
		{"tax": 1504, "dues": 300, "withheld": 0, "paid": 300, "household": 602, "change": 602})
	assert_eq(HouseContract.month(data, 1504, 1507, -25),
		{"tax": 1504, "dues": 300, "withheld": 45, "paid": 255, "household": 624, "change": 625})
	assert_eq(HouseContract.month(data, 1504, 1507, -100)["withheld"], 180, "never past 600 permille")
	assert_eq(HouseContract.month(data, 1504, 12000, 10)["household"], 840, "a hoard is spent down")
	assert_eq(HouseContract.month(data, 0, 10, 0)["change"], 0)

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
	var purse := int(s.houses["Harrow"]["purse"])
	var tick := TickEngine.new(data)
	tick._settle_economy(s, TickReport.new())
	assert_gt(int(m["withheld"]), 0)
	assert_eq(int(s.houses["Harrow"]["purse"]), purse + int(m["change"]))
	assert_eq(int(s.houses["Harrow"]["unpaid"]), int(m["withheld"]))
	assert_eq((s.houses["Harrow"]["log"] as Array).back()["kind"], "dues")
	assert_eq(int(s.houses["Harrow"]["memory"]), -59, "a month fades one point")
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
	var before := int(s.houses["Harrow"]["purse"])
	HouseContract.pay_in(data, s, "Harrow", 40)
	assert_eq(int(s.houses["Harrow"]["purse"]), before + 40)
	assert_eq(HouseContract.pay_out(data, s, "Harrow", 15), 15)
	assert_eq(HouseContract.pay_out(data, s, "Harrow", before + 1000), before + 25, "takes at most what it holds")
	assert_eq(int(s.houses["Harrow"]["purse"]), 0)

func test_pay_in_seeds_a_house_with_no_record_and_the_crown_gets_lord_gold() -> void:
	s.houses.erase("Harrow")
	HouseContract.pay_in(data, s, "Harrow", 5)
	assert_eq(int(s.houses["Harrow"]["purse"]), 1507 + 5)
	var lord := float(s.metrics["lord_gold"])
	HouseContract.pay_in(data, s, MapManors.crown(s), 7)
	assert_eq(float(s.metrics["lord_gold"]), lord + 7.0)
	var houses_before := s.houses.duplicate(true)
	HouseContract.pay_in(data, s, "Nowhere", 9)
	assert_eq(HouseContract.pay_out(data, s, "Nowhere", 9), 0)
	assert_eq(s.houses, houses_before, "a house outside the realm has no purse")
