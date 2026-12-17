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
