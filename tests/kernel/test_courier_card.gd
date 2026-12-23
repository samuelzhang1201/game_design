extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The courier's card (invariant 10), and the
## weather now on the province and manor cards.

var repo: DataRepository


## The pack's road graph is cached by map id and every test's repository
## carries the same routes and road speeds, so it is built once per script
## (and forgotten around it, so no other script's graph is read).
func before_all() -> void:
	RoadGraph.forget()


func before_each() -> void:
	repo = SuiteData.repo()
	Weather.forget()


func after_all() -> void:
	RoadGraph.forget()


func _code() -> String:
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm")):
		if String(r.get("is_naval", "0")) != "1":
			return String(r["regiment_code"])
	return ""


func _field(card: Dictionary, label: String) -> String:
	for f: Array in card["fields"]:
		if String(f[0]) == label:
			return Words.text(repo, null, f[1])
	return ""


func test_the_card_says_what_he_carries_and_when() -> void:
	var s := SuiteData.campaign(repo, 7)
	var code := _code()
	var c := CourierSystem.dispatch(repo, s, "ordinary", code, {"action_code": "ARMY_GARRISON"})
	var card: Dictionary = Words.worded(repo, s, CourierCard.card(repo, s, int(c["id"])))
	var label := String(Units.row(repo, code)["label"])
	assert_eq(String(card["title"]), "Courier to " + label)
	assert_eq(String(card["known"]), "courier")
	assert_eq(_field(card, "carrying"), "Orders to stand", "short: the title names the regiment")
	assert_string_contains(String(card["title"]), label)
	assert_string_contains(_field(card, "arrives"), "day")
	assert_ne(_field(card, "weather"), "")
	assert_ne(_field(card, "ground"), "")
	assert_eq(_field(card, "ordered"), Words.text(repo, s, Calendar.date(s.tick, s.day)))


## Every courier's card names whom he rides to and what he bears: a battle
## report to the king, a prisoner letter to a court, a summons to a house.
func test_a_courier_to_no_regiment_is_named_on_his_card() -> void:
	var s := SuiteData.campaign(repo, 7)
	var of := func(c: Dictionary) -> Array:
		s.couriers = [c]
		return [Words.text(repo, s, CourierCard.title(repo, s, int(c["id"]))), Words.text(repo, s, CourierCard.carrying_words(repo, s, c))]
	var foe := String(repo.kingdoms.keys().filter(func(k: String) -> bool: return k != repo.resolve_realm("player_realm"))[0])
	assert_eq(of.call({"id": 1, "kind": CourierSystem.KING_REPORT, "target": "", "orders": [{"action_code": "KING_REPORT"}]}),
		["Courier to the king", "A battle report"])
	assert_eq(of.call({"id": 1, "kind": "ordinary", "target": PrisonerCommunications.TO_REALM + foe,
		"orders": [{"action_code": PrisonerCommunications.ACTION, "phase": "offer"}]}),
		["Courier to %s's court" % MarketSystem.label_of(repo, foe), "A letter about prisoners"])
	assert_eq(of.call({"id": 1, "kind": "ordinary", "target": "", "orders": [{"action_code": HouseSummons.ACTION, "house": "Harrow"}]}),
		["Courier to House Harrow", "The summons"])


## A warrant's courier says what it commands, never "Orders to stand".
func test_a_warrants_courier_says_what_it_commands() -> void:
	var s := SuiteData.campaign(repo, 7)
	s.battle_orders["w1"] = {"request": {"kind": "attack"}}
	s.army_tasks["t1"] = {"kind": "raid", "revisions": {"1": {"kind": "raid", "cancel": false}, "2": {"kind": "raid", "cancel": true}}}
	var said := func(o: Dictionary) -> String:
		return Words.text(repo, s, CourierCard.carrying_words(repo, s, {"target": _code(), "orders": [o]}))
	assert_eq(said.call({"action_code": "BATTLE_ORDER", "battle_order_id": "w1"}), "Battlefield warrant: all-out attack")
	assert_eq(said.call({"action_code": "ARMY_TASK", "army_task_id": "t1", "revision": 1}), "Area task: raid")
	assert_eq(said.call({"action_code": "ARMY_TASK", "army_task_id": "t1", "revision": 2}), "Recall of the area task")


## The card's values stay short in the fixed left column ("Rain (march and
## couriers ×0.85)" would wrap to five lines).
func test_the_weather_reads_short_on_his_card() -> void:
	for key in repo.weather_odds:
		repo.weather_odds[key] = {"clear": 0, "rain": 1, "mud": 0, "snow": 0, "blizzard": 0}
	Weather.forget()
	var s := SuiteData.campaign(repo, 7)
	var c := CourierSystem.dispatch(repo, s, "ordinary", _code(), {"action_code": "ARMY_MARCH",
		"dest_x_m": 0, "dest_y_m": 0})
	var card: Dictionary = Words.worded(repo, s, CourierCard.card(repo, s, int(c["id"])))
	assert_eq(_field(card, "weather"), "Rain ×0.85")
	assert_eq(_field(card, "carrying"), "Orders to march")
	assert_eq(Words.text(repo, null, CourierCard.weather_short(repo, "clear")), "Clear")
	assert_eq(Words.text(repo, null, CourierCard.weather_short(repo, "blizzard")), "Blizzard ×0.40")


func test_a_gone_courier_has_no_card() -> void:
	var s := SuiteData.campaign(repo, 7)
	assert_eq(CourierCard.card(repo, s, 99), {})


func test_province_and_manor_cards_carry_the_weather() -> void:
	var s := SuiteData.campaign(repo, 7)
	var codes := repo.provinces.keys()
	codes.sort()
	var p := String(codes[0])
	var names: Array = []
	for f: Array in MapCards.province_card(repo, s, p)["fields"]:
		names.append(String(f[0]))
	assert_has(names, "weather", "even a foreign province: the sky is no secret")
	var cell := int(MapManors.manors_of_province(repo, p)[0])
	var keys: Array = []
	for st: Dictionary in MapCards.manor_card(repo, s, cell)["stats"]:
		keys.append(String(st["key"]))
	assert_has(keys, "weather_" + Weather.of(repo, s, p, s.absolute_day()))


func test_every_weather_icon_has_a_row() -> void:
	for kind: String in repo.weather_kinds:
		assert_true(repo.resource_icons.has(String(repo.weather_kinds[kind]["icon"])), kind)


func test_the_weather_is_foul_at_or_under_the_line() -> void:
	assert_false(CourierCard.foul_weather(repo, "clear"))
	assert_false(CourierCard.foul_weather(repo, "rain"), "850 is above the line")
	assert_true(CourierCard.foul_weather(repo, "mud"), "700 is at the line")
	assert_true(CourierCard.foul_weather(repo, "blizzard"))
	assert_false(CourierCard.foul_weather(repo, "no_such_weather"))


## Every kind of courier, and the foul-weather and delivered scenes, wears a
## painting (courier_paintings.tres, picked in the inspector).
func test_every_courier_painting_is_installed() -> void:
	var t := GameArt.table(GameArt.COURIER_PAINTINGS)
	for key: String in (repo.courier_art.keys() + ["foul", "delivered"]):
		assert_true(t.of(key) is Texture2D, key)
