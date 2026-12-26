extends SessionTest
## Every order a minister may propose can be given without him and without typing
## (COUNCIL_SYSTEM.md, "Every order has a place of its own"), and the four that had only his
## button: the drill in a regiment's menu, the public works on a province's card, the whisperers
## on the Spymaster's page, and an empty chair of the council.

const FakeMap := preload("res://tests/ui/fake_order_map.gd")
const SuiteData := preload("res://tests/suite_data.gd")

const QUILL := "char_spymaster"
const QUEEN := "char_queen"
const PARTY := "half_brother"

var __news: Array[Dictionary] = []


func before_each() -> void:
	session.run(&"start_campaign", [42])
	session.fixture(func(s: GameState) -> void:
		s.tick = 14
		for purse: String in ["treasury", "grain", "strategic", "lord_civil"]:
			s.metrics[purse] = 60000.0
		EventEffects.apply("leave_court:%s:gone" % s.council["chancellor"], s, session.kernel.data))
	session.clock.set_speed(0)
	__news.clear()
	if not session.news_published.is_connected(__heard):
		session.news_published.connect(__heard)


func after_each() -> void:
	TranslationServer.set_locale("en")


func __heard(said: Dictionary) -> void:
	__news.append(said)


func __data() -> DataRepository:
	return session.kernel.data


func __state() -> GameState:
	return session.kernel.state



func __home() -> String:
	return MapManors.controlled_provinces(__data(), __state())[0]


# --- The whole list ----------------------------------------------------------------

## The places outside the council that offer `req`: each is asked, none is taken on trust.
func __place_of(req: ActionRequest) -> String:
	var data := __data()
	var state := __state()
	var same := func(offer: OrderOffer) -> bool:
		return offer.request.action_code == req.action_code and offer.request.params == req.params
	match req.action_code:
		CourierOrder.Decree.ACTION:
			var law := LawSystem.def(data, String(req.params["law"]))
			return "LAWS" if law.tab in LawsScreen.PAGES and String(req.params["value"]) in law.values() else ""
		"GOODS_BUY", "GOODS_SELL", "GOODS_GIVE":
			for order in Ledger.actions_for(data, "type:civil_goods", state):
				var asks := order.params_on("type:civil_goods")
				if order.action_code == req.action_code and ["pool", "from", "to"].all(func(p: String) -> bool:
						return req.params.get(p) == asks.get(p)):
					return "LEDGER"
		FactionOrders.NEGOTIATE, FactionOrders.SPLIT:
			if FactionCards.card(data, state, String(req.params["faction"])).actions.any(same):
				return "the faction's page"
		"ROYAL_RELIEF":
			if RealmCards.card(data, state, data.resolve_realm("player_realm")).actions.any(same):
				return "the realm's page"
		"TOWN_WALL":
			if MapCards.burg_card(data, state, String(req.params["town"])).actions.any(same):
				return "the town's card"
		RealmOrders.WORKS:
			if MapCards.province_card(data, state, String(req.params.get("province", __home()))).actions.any(same):
				return "the province's card"
		RealmOrders.DRILL:
			return "the army's menu" if same.call(RealmOrders.drill(data)) else ""
		RealmOrders.WHISPERS:
			return "the Spymaster's page" if same.call(RealmOrders.whispers()) else ""
		CouncilSeats.RECRUIT:
			if CouncilSeats.offers(data, state, String(req.params["seat"])).any(same):
				return "the empty chair"
	return ""


func test_whatever_a_minister_may_propose_has_another_place() -> void:
	session.fixture(func(s: GameState) -> void:
		FactionSystem.found(__data(), s, PARTY, "petition", 75, ["char_lady_corina", "char_lord_edgar"])
		s.factions[PARTY].told = "petition"
		s.factions[PARTY].heard["petition"] = 13)
	var data := __data()
	var generator := SuggestionGenerator.new(data, ActionSystem.new(data))
	var metrics := {}
	for row in data.concerns:
		metrics[row.metric] = true
	for metric: String in ["treasury_months", ConcernScanner.EMPTY_SEATS, "faction"]:
		metrics[metric] = true
	var proposed: Array = generator._standing_menu(__state())
	# a law is proposed only where it would change something: once from each end of its values
	for last: bool in [false, true]:
		session.fixture(func(s: GameState) -> void:
			for law: String in data.laws:
				var values := data.laws[law].values()
				LawDecrees.impose(data, s, law, values[-1 if last else 0]))
		for metric: String in metrics:
			proposed.append_array(generator._candidates_for({"metric": metric, "seat": "chancellor", "faction": PARTY,
				"value": 0.0, "line": 5000.0}, __state()))
		proposed.append_array(generator._standing_menu(__state()))
	session.fixture(func(s: GameState) -> void: s.metrics["grain"] = 0.0)   # then the king's own goods are sold
	proposed.append_array(generator._candidates_for({"metric": "treasury", "value": 0.0, "line": 1.0}, __state()))
	var codes := {}
	var homeless := {}
	for sug: Dictionary in proposed:
		var req: ActionRequest = sug["request"]
		codes[req.action_code] = true
		if __place_of(req) == "":
			homeless[SuggestionGenerator.order_key(req)] = true
	assert_eq(homeless.keys(), [], "orders only a minister's button gives")
	for code: String in [RealmOrders.DRILL, RealmOrders.WORKS, RealmOrders.WHISPERS, CouncilSeats.RECRUIT, "GOODS_BUY",
			"GOODS_SELL", "GOODS_GIVE", CourierOrder.Decree.ACTION]:
		assert_true(codes.has(code), "premise: %s is among what they may propose" % code)
	assert_true(codes.has(FactionOrders.NEGOTIATE) or codes.has(FactionOrders.SPLIT), "premise: a bargain is among them")


# --- The drill, in a regiment's menu -------------------------------------------------

func __army_menu() -> ArmyOrderMenu:
	var menu := ArmyOrderMenu.new()
	add_child_autofree(menu)
	var map := FakeMap.new()
	add_child_autofree(map)
	menu.follow(map)
	return menu


func __crowns_regiment() -> String:
	for unit: Unit in Units.regiments_of(__data(), __data().resolve_realm("player_realm"), __state()):
		if not unit.is_naval:
			return unit.regiment_code
	return ""


func test_the_army_is_drilled_from_a_regiments_menu() -> void:
	var menu := __army_menu()
	menu.open_for(__crowns_regiment(), Vector2.ZERO)
	var at := menu.get_item_index(ArmyOrderMenu.DRILL)
	assert_eq(menu.get_item_text(at), "Drill the whole army · 40 gold, 20 strategic goods")
	assert_false(menu.is_item_disabled(at))
	assert_eq(menu.get_item_tooltip(at), "Every regiment drills, not this one alone. The army's quality rises by 8 and unrest by 2.")
	var before: Dictionary = __state().metrics.duplicate()
	menu.id_pressed.emit(ArmyOrderMenu.DRILL)
	await wait_process_frames(2)
	assert_eq(__state().metrics["treasury"], before["treasury"] - 40.0, "it takes the gold it names")
	assert_eq(__state().metrics["strategic"], before["strategic"] - 20.0)
	assert_eq(__state().metrics["army_quality"], before["army_quality"] + 8.0)
	assert_eq(__state().metrics["unrest"], before["unrest"] + 2.0)
	assert_eq(__news.size(), 1, "and the news bar says so")
	menu.open_for(__crowns_regiment(), Vector2.ZERO)
	at = menu.get_item_index(ArmyOrderMenu.DRILL)
	assert_true(menu.is_item_disabled(at), "it rests before it can be given again")
	assert_string_contains(menu.get_item_tooltip(at), "Too soon")


func test_the_war_room_and_a_foe_offer_no_drill() -> void:
	var menu := __army_menu()
	menu.drafting = true
	menu.open_for(__crowns_regiment(), Vector2.ZERO)
	assert_eq(menu.get_item_index(ArmyOrderMenu.DRILL), -1, "the war room pencils marches")
	menu.drafting = false
	menu.clear()
	for code: String in __state().foes:
		menu.open_for(code, Vector2.ZERO)
	assert_eq(menu.get_item_index(ArmyOrderMenu.DRILL), -1)


# --- The public works, on a province's card -------------------------------------------

func __works(panel: MapDetailPanel, project: String) -> Button:
	return panel.actions_box().get_node_or_null("BUILD_ECONOMIC_" + project)


func test_a_granary_is_built_from_the_provinces_card() -> void:
	var panel := MapDetailPanel.create()
	add_child_autofree(panel)
	panel.show_province(__home())
	var granary := __works(panel, "granary")
	assert_string_contains(granary.text.to_upper(), "GRANARY — 60 GOLD")
	assert_string_contains(granary.tooltip_text, "The crown's stores gain 60 civil goods")
	assert_false(granary.disabled)
	var before: Dictionary = __state().metrics.duplicate()
	granary.pressed.emit()
	await wait_process_frames(2)
	assert_eq(__state().metrics["treasury"], before["treasury"] - 60.0)
	assert_eq(__state().metrics["grain"], before["grain"] + 60.0)
	assert_eq(__news.size(), 1)
	assert_true(__works(panel, "granary").disabled, "the card is drawn again")
	assert_string_contains(__works(panel, "granary").tooltip_text, "Too soon")


func test_a_road_is_built_from_the_card_of_its_province() -> void:
	session.fixture(func(s: GameState) -> void: s.metrics["lord_gold"] = 60000.0)
	var province := ProvinceRoads.sites(__data(), __state())[0]
	var price := ProvinceRoads.price_of(__data(), __state(), province)
	var gain := ProvinceRoads.gain_of(__data(), __state(), province)
	var says := func() -> String: return Words.text(__data(), __state(), MapCards.province_card(__data(), __state(), province).fact("road").text)
	assert_eq(says.call(), "None. It would bring %d gold a month" % gain)
	var panel := MapDetailPanel.create()
	add_child_autofree(panel)
	panel.show_province(province)
	var road := __works(panel, "road")
	assert_eq(road.text.to_upper(), "ROAD — %s GOLD" % Msg.grouped(price))
	assert_string_contains(road.tooltip_text, "bring you %d gold more a month" % gain)
	road.pressed.emit()
	await wait_process_frames(2)
	assert_eq(__state().metrics["lord_gold"], 60000.0 - price)
	assert_null(__works(panel, "road"), "a province has its road once")
	assert_string_contains(says.call(), "%d gold a month, since Spring" % gain)


func test_no_works_are_offered_abroad() -> void:
	var player := __data().resolve_realm("player_realm")
	for code: String in __data().provinces:
		if MapOwnership.owner_of(__data(), __state(), code) != player:
			assert_false(MapCards.province_card(__data(), __state(), code).actions.any(func(o: OrderOffer) -> bool:
				return o.request.action_code == RealmOrders.WORKS), code)
			return


# --- The whisperers, on the Spymaster's page --------------------------------------------

func __page_of(who: String) -> CharacterDossier:
	var page: CharacterDossier = load("res://scenes/panels/character_dossier.tscn").instantiate()
	add_child_autofree(page)
	page.show_character(who)
	return page


func test_the_spymaster_sends_out_his_whisperers_from_his_page() -> void:
	var page := __page_of(QUILL)
	var button: Button = page.get_node("%WhispersButton")
	var note: Label = page.get_node("%WhispersNote")
	assert_true(button.is_visible_in_tree())
	assert_string_contains(button.text.to_upper(), "SEND OUT THE WHISPERERS")
	assert_string_contains(note.text, "It costs 15 gold. The crown's legitimacy rises by 1")
	var before: Dictionary = __state().metrics.duplicate()
	button.pressed.emit()
	await wait_process_frames(2)
	assert_eq(__state().metrics["treasury"], before["treasury"] - 15.0)
	assert_eq(__state().metrics["legitimacy"], before["legitimacy"] + 1.0)
	assert_true(TriggerDsl.evaluate("action_since=%s:6" % RealmOrders.WHISPERS, __state(), __data()),
		"what C0-32 asks of the king")
	assert_true(button.disabled)
	assert_string_contains(note.text, "Too soon")
	page.show_character(QUEEN)
	assert_false(button.is_visible_in_tree(), "nobody else has whisperers")


func test_the_talks_card_holds_the_whisperers_too() -> void:
	var stage: ConversationScene = load("res://scenes/screens/conversation.tscn").instantiate()
	add_child_autofree(stage)
	stage.dossier.show_speaker(QUILL, QUILL)
	assert_true((stage.get_node("%WhispersButton") as Button).visible)


# --- An empty chair ----------------------------------------------------------------

func __seal() -> WaxSeal:
	var seal: WaxSeal = load("res://scenes/war_table/council_seal.tscn").instantiate()
	add_child_autofree(seal)
	return seal


func test_somebody_is_asked_to_the_empty_chair_by_the_seal() -> void:
	session.fixture(func(s: GameState) -> void: (s.characters["char_guildmaster_tessa"] as Character).opinion = -20)
	var seal := __seal()
	assert_eq(seal.chairs(), ["chancellor"] as Array[String])
	var at: Vector2 = seal.mini_centres()[seal.council_ids().size()]
	assert_eq(seal.chair_at(at), "chancellor")
	assert_eq(seal.councillor_at(at), "")
	assert_eq(seal._get_tooltip(at), "The chancellor's chair is empty\nAsk somebody to take it")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = at
	seal._gui_input(click)
	seal.pressed.emit()
	var menu: SeatMenu = seal.get_node("%SeatMenu")
	assert_true(menu.visible)
	assert_eq(range(menu.item_count).map(menu.get_item_text),
		["Ask Queen Victoria · 340 gold", "Ask Lady Corina Ashvale · 290 gold", "Ask Guildmaster Tessa Marden · 240 gold"])
	assert_true(menu.is_item_disabled(2), "one who thinks ill of the king")
	assert_string_contains(menu.get_item_tooltip(2), "Tessa")
	assert_false(__state().heard_all, "a click on the chair does not enter the council")
	var gold: float = __state().metrics["treasury"]
	menu.id_pressed.emit(0)
	await wait_process_frames(2)
	assert_eq(String(__state().council["chancellor"]), QUEEN)
	assert_eq(__state().metrics["treasury"], gold - 340.0, "it takes the gold it names")
	seal.refresh()
	assert_eq(seal.chairs(), [] as Array[String])
	assert_true(QUEEN in seal.council_ids())


func test_a_chair_nobody_can_be_asked_to_yet_is_not_shown() -> void:
	session.fixture(func(s: GameState) -> void: s.tick = 13)
	assert_eq(__seal().chairs(), [] as Array[String], "the New Year's Council finds it empty first")


# --- In Chinese --------------------------------------------------------------------

func test_the_places_speak_chinese() -> void:
	TranslationServer.set_locale("zh")
	var menu := __army_menu()
	menu.open_for(__crowns_regiment(), Vector2.ZERO)
	assert_eq(menu.get_item_text(menu.get_item_index(ArmyOrderMenu.DRILL)), "操练全军 · 40金，20 战略物资")
	var seal := __seal()
	assert_string_contains(seal._get_tooltip(seal.mini_centres()[seal.council_ids().size()]), "空着")
