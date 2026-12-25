extends SessionTest
const People := preload("res://tests/fixtures/military_people.gd")
const SuiteData := preload("res://tests/suite_data.gd")
## MapObjects: what lies under a map point (pin > line > land > water), the
## zoom-based LOD rule for town pins, and the text each info card shows.
## Kernel-pure: a hand-built repository and 4x4 bitmaps for the unit cases,
## the real Beria pack for the integration cases.

var real: DataRepository

func before_all() -> void:
	real = SuiteData.repo()
	assert_not_null(real, DataRepository.last_error)

## A 4x4 world: state 6 / province 72 / biome 6 on the left half, water right.
## Capital "cap" at (0.5, 0.5), village "vil" at (1.5, 2.5) with 300 people,
## road "rd" from cap to vil, trail "tr" starting ON the road at (1, 1.5),
## marker "inn" exactly on the village.
func _tiny() -> DataRepository:
	var repo := DataRepository.new()
	repo.balance = {"map_lod_town_scale": 0.5, "map_lod_village_scale": 1.0,
		"map_lod_town_pop": 5000.0}
	repo.map_info = {"distance_unit": "km", "distance_scale": "2", "width": "4", "height": "4"}
	repo.kingdoms = {"k": {"kingdom_code": "k", "state_id": "6", "label": "Kingdom", "capital_burg": "cap",
		"neighbor_codes": "", "population": "9000", "center_x": "0", "center_y": "0"}}
	repo.provinces = {"p": {"province_code": "p", "label": "Province", "kingdom_code": "k",
		"capital_burg": "cap", "province_id": "72"}}
	repo.burgs = {
		"cap": {"burg_code": "cap", "label": "Capital", "province_code": "p", "kingdom_code": "k",
			"population": "8000", "is_capital": "1", "is_port": "1", "x": "0.5", "y": "0.5",
			"type": "Naval", "features": "walls|citadel"},
		"vil": {"burg_code": "vil", "label": "Village", "province_code": "p", "kingdom_code": "k",
			"population": "300", "is_capital": "0", "is_port": "0", "x": "1.5", "y": "2.5",
			"type": "Generic", "features": ""},
	}
	var road := {"route_code": "rd", "label": "Old Road", "group": "roads", "from_burg": "cap",
		"to_burg": "vil", "length": "2.2", "points": "0.5 0.5|1.5 2.5"}
	road["polyline"] = MapGeometry.parse_points(String(road["points"]))
	road["bbox"] = MapGeometry.bounds(road["polyline"])
	var trail := {"route_code": "tr", "label": "Trail to Village", "group": "trails", "from_burg": "",
		"to_burg": "", "length": "2", "points": "1 1.5|3 1.5"}
	trail["polyline"] = MapGeometry.parse_points(String(trail["points"]))
	trail["bbox"] = MapGeometry.bounds(trail["polyline"])
	repo.routes = {"rd": road, "tr": trail}
	var river := {"river_code": "rv", "label": "Silver", "type": "River", "length": "3",
		"kingdom_codes": "k", "points": "0 3.5|3 3.5"}
	river["polyline"] = MapGeometry.parse_points(String(river["points"]))
	river["bbox"] = MapGeometry.bounds(river["polyline"])
	repo.rivers = {"rv": river}
	repo.markers = {"inn": {"marker_code": "inn", "label": "The Inn", "type": "inns",
		"x": "1.5", "y": "2.5", "legend": "A warm hearth."}}
	repo.biomes = {6: {"biome_id": "6", "label": "Forest", "color": "", "habitability": "50"}}
	repo.realm_bindings = {"player_realm": "k"}
	return repo

func test_lod_rule_from_balance() -> void:
	var repo := _tiny()
	assert_eq(MapObjects.min_burg_pop_for_scale(repo, 0.3), MapObjects.CAPITALS_ONLY)
	assert_eq(MapObjects.min_burg_pop_for_scale(repo, 0.5), 5000)
	assert_eq(MapObjects.min_burg_pop_for_scale(repo, 1.0), 0)

func test_burg_visible_respects_capitals_and_population() -> void:
	var repo := _tiny()
	assert_true(MapObjects.burg_visible(repo.burgs["cap"], MapObjects.CAPITALS_ONLY))
	assert_false(MapObjects.burg_visible(repo.burgs["vil"], MapObjects.CAPITALS_ONLY))
	assert_false(MapObjects.burg_visible(repo.burgs["vil"], 5000))
	assert_true(MapObjects.burg_visible(repo.burgs["vil"], 0))

func test_label_of_each_kind() -> void:
	var repo := _tiny()
	assert_eq(MapTarget.burg("vil").label(repo), "Village")
	assert_eq(MapTarget.point(Vector2.ONE).label(repo), "", "a bare point has no name")

# --- the province panel ----------------------------

func _player_realm() -> String:
	return session.kernel.data.resolve_realm("player_realm")

func _own_province() -> String:
	return MapOwnership.provinces_of(session.kernel.data, session.kernel.state, _player_realm())[0]

func _foreign_province() -> String:
	for code: String in session.kernel.data.provinces:
		if String(session.kernel.data.provinces[code]["kingdom_code"]) != _player_realm():
			return code
	return ""

func test_house_of_uses_the_binding_then_the_capital_town() -> void:
	session.run(&"start_campaign", [42])
	assert_false(session.kernel.data.house_bindings.is_empty(), "the pack binds houses to land")
	var bound: String = session.kernel.data.house_bindings.keys()[0]
	assert_eq(Words.text(session.kernel.data, null, MapObjects.house_of(session.kernel.data, bound)),
		"House " + String(session.kernel.data.house_bindings[bound]))
	var unbound := _foreign_province()
	var cap: Dictionary = session.kernel.data.burgs[String(session.kernel.data.provinces[unbound]["capital_burg"])]
	assert_eq(Words.text(session.kernel.data, null, MapObjects.house_of(session.kernel.data, unbound)), "House " + String(cap["label"]),
		"an unbound province is held by the house of its seat")

# --- info cards after Azgaar's burg editor --------

func test_burg_card_carries_the_towns_facts_and_goods() -> void:
	session.run(&"start_campaign", [42])
	var realm: Dictionary = session.kernel.data.kingdoms[_player_realm()]
	var code := String(realm["capital_burg"])
	var card := MapCards.burg_card(session.kernel.data, session.kernel.state, code)
	assert_eq(card.kind, "burg")
	assert_eq(card.title, String(session.kernel.data.burgs[code]["label"]))
	assert_string_contains(Words.text(session.kernel.data, session.kernel.state, card.subtitle), String(realm["label"]))
	for want: String in ["group", "type", "culture", "population"]:
		assert_not_null(card.fact(want), want)
	assert_true(card.features.size() > 0, "a capital has walls or a citadel")
	for f in card.features:
		assert_true(session.kernel.data.resource_icons.has(f), "%s has a glyph" % f)
	assert_true(card.production.size() > 0, "the capital makes something")
	assert_gt(card.treasury, 0.0)
	assert_eq(card.center, Vector2(float(session.kernel.data.burgs[code]["x"]), float(session.kernel.data.burgs[code]["y"])))

## A town card offers a spy too, aimed at the town's own
## point — burg_card's SPY_SEND wiring.
func test_burg_card_offers_a_spy_at_its_point() -> void:
	session.run(&"start_campaign", [42])
	var realm: Dictionary = session.kernel.data.kingdoms[_player_realm()]
	var code := String(realm["capital_burg"])
	var card := MapCards.burg_card(session.kernel.data, session.kernel.state, code)
	var spy: OrderOffer = null
	for a in card.actions:
		if a.request.action_code == "SPY_SEND":
			spy = a
	assert_not_null(spy, "the town card offers SPY_SEND")
	var p := spy.request.params
	assert_eq(Vector2(float(p["x"]), float(p["y"])), card.center, "aimed at the town's own point")

func test_province_card_is_full_at_home_and_basic_abroad() -> void:
	session.run(&"start_campaign", [42])
	var mine := MapCards.province_card(session.kernel.data, session.kernel.state, _own_province())
	assert_eq(mine.known, "full")
	for want: String in ["held_by", "seat", "population", "area", "terrain", "towns"]:
		assert_not_null(mine.fact(want), want)
	assert_true(mine.production.size() > 0, "the province's towns make goods")
	var theirs := MapCards.province_card(session.kernel.data, session.kernel.state, _foreign_province())
	assert_eq(theirs.known, "basic")
	assert_eq(theirs.facts.size(), 3, "house, seat and weather, nothing more")
	assert_true(theirs.production.is_empty())

func test_goods_are_shown_under_a_tag_with_a_glyph() -> void:
	session.run(&"start_campaign", [42])
	var goods := session.kernel.data.world_table("economy", "goods")
	assert_eq(MapCards.good_tag(session.kernel.data, "grain"), "tag_food")
	var tagged := 0
	for g: String in goods:
		if MapCards.good_tag(session.kernel.data, g) != "":
			tagged += 1
	assert_gt(float(tagged), goods.size() / 2.0, "most goods fall under a tagged glyph")

## A regiment's card: the painting of its piece, its arms
## as icons with their counts, the host under arms, where it is quartered.
func test_a_regiment_card_paints_its_piece_and_lists_its_arms() -> void:
	var mine := session.kernel.data.resolve_realm("player_realm")
	var checked := 0
	for r: Unit in MapRegiments.regiments_of(session.kernel.data, mine, session.kernel.state):
		var code := r.regiment_code
		var card := MapRegiments.army_card(session.kernel.data, code, session.kernel.state)
		assert_eq(card.kind, "army")
		assert_eq(card.title, r.label)
		var piece := MapRegiments.army_piece(session.kernel.data, r)
		if r.is_naval:
			assert_eq(piece, "fleet")
		elif r.is_royal:
			assert_eq(piece, "royal")
		else:
			assert_eq(piece, MapRegiments.regiment_arm(session.kernel.data, r))
		assert_true(session.kernel.data.army_art.has(piece), "%s has art" % piece)
		assert_eq(card.piece, piece, "the card names its piece; CardArt finds the painting")
		var keys: Dictionary = {}
		for st in card.stats:
			keys[st.code] = Words.text(session.kernel.data, session.kernel.state, st.text)
		var arms := 0
		for unit: String in session.kernel.data.world_table("military", "unit_types"):
			if r.men(unit) > 0:
				arms += 1
		for unit: String in session.kernel.data.world_table("military", "unit_types"):
			var n := r.men(unit)
			assert_eq(keys.has(unit), n > 0 and arms > 1, "%s: %s shown only when mustered beside another arm" % [code, unit])
			if keys.has(unit):
				assert_eq(keys[unit], MapRegiments.grouped(n))
		var hurt := ArmySystem.wounded_count(session.kernel.data, session.kernel.state, code)
		var men := MapRegiments.grouped(ArmySystem.living_count(session.kernel.data, session.kernel.state, code))
		assert_eq(keys["army"], men if hurt == 0 else "%s (%s wounded)" % [men, MapRegiments.grouped(hurt)], "the host under arms")
		checked += 1
	assert_gt(checked, 0)
	assert_null(MapRegiments.army_card(session.kernel.data, "no_such_regiment"))
	var arms := session.kernel.data.world_table("military", "unit_types")
	for piece: String in session.kernel.data.army_art:
		if not (arms.has(piece) or piece in ["fleet", "royal"]):
			continue  # a figure only (the militia's): MapRegiments.army_piece never returns it, so no card shows it
		assert_true(GameArt.table(GameArt.ARMY_PAINTINGS).of(piece) is Texture2D, "%s's card painting is installed" % piece)

## The regiment card names its BATTLE stance (battle_stances.csv label; not
## "Stance", the diplomatic word) for the crown's own regiments, a landed
## stance for tomorrow beside it; a foe's card never shows one.
func test_a_regiment_card_names_its_battle_stance() -> void:
	var s := SuiteData.campaign(session.kernel.data, 7)
	var mine := session.kernel.data.resolve_realm("player_realm")
	var code := MapRegiments.regiments_of(session.kernel.data, mine)[0].regiment_code
	Regiment.edit_of(s, code).stance = "hold"
	var stance := func() -> String:
		return Words.text(session.kernel.data, s, MapRegiments.army_card(session.kernel.data, code, s).fact("battle_stance").text)
	assert_eq(stance.call(), String(session.kernel.data.battle_stances["hold"]["label"]))
	Regiment.edit_of(s, code).stance_next = "steady"
	assert_eq(stance.call(), "%s, %s from tomorrow" % [
		String(session.kernel.data.battle_stances["hold"]["label"]), String(session.kernel.data.battle_stances["steady"]["label"])])
	var foe: String = (s.foes.keys() as Array)[0]
	var was := Intel.dev_all
	Intel.dev_all = true
	var foe_card := MapRegiments.army_card(session.kernel.data, foe, s)
	Intel.dev_all = was
	assert_null(foe_card.fact("battle_stance"), "never a foe's, even in dev mode")


## The card of a player's regiment reads its state: the
## ground, morale, the wounded beside the headcount, the month's recovery
## and supply use, and the training and strength only as words.
func test_a_regiment_card_shows_its_state() -> void:
	var s := SuiteData.campaign(session.kernel.data, 7)
	var mine := session.kernel.data.resolve_realm("player_realm")
	var r: Unit = MapRegiments.regiments_of(session.kernel.data, mine, session.kernel.state)[0]
	var code := r.regiment_code
	var heads := int(MapRegiments.regiment_size(session.kernel.data, r))
	assert_true(People.move(session.kernel.data, s, code, "fit", "wounded", 120, "card_wounded").is_ok())
	var card := MapRegiments.army_card(session.kernel.data, code, s)
	var order: Array = []
	var text: Dictionary = {}
	for st in card.stats:
		order.append(st.code)
		text[st.code] = Words.text(session.kernel.data, s, st.text)
		assert_ne(Words.text(session.kernel.data, s, st.tooltip), "", "%s explains itself" % st.code)
	for key in ["army_terrain", "army_height", "army_morale", "army_wounded", "army_supply", "army_training", "army_strength"]:
		assert_true(text.has(key), key)
	assert_true(text.has("army_height"))
	assert_true(order.find("army_terrain") < order.find("army_strength"), "the state reads in order")
	assert_eq(text["army"], "%s (120 wounded)" % MapRegiments.grouped(heads))
	assert_eq(text["army_morale"], "%d of 100" % int(s.regiments[code].morale))
	assert_eq(text["army_wounded"], "%d a month" % ArmySystem.wound_recovery(session.kernel.data, 120))
	var use := ArmyStores.supply_use(session.kernel.data, r, s)
	var held := ArmyStores.days_in_hand(int(s.regiments[code].supplies), use)
	var in_hand := mini(held, 999)
	assert_eq(text["army_supply"], "%d day%s in hand" % [in_hand, "" if in_hand == 1 else "s"],
		"the days the stores last, in words (AR-4: no multiplier, no ≈)")
	assert_eq(text["army_height"], "%s m" % MapRegiments.grouped(ArmyTerrain.elevation_of(session.kernel.data, r, s)), "the metres alone")
	assert_string_contains(Words.text(session.kernel.data, s, card.stat("army_supply").tooltip), "it carries %d days" % ArmyStores.carry_of(session.kernel.data, s.regiments[code]))
	assert_eq(text["army_training"], Words.text(session.kernel.data, s, ArmySystem.training_grade(session.kernel.data, int(s.regiments[code].training))))
	assert_true(text["army_strength"] in ["Strong", "Average", "Weak"])
	assert_eq(text["army_terrain"], Words.text(session.kernel.data, s, ArmyTerrain.terrain_label(session.kernel.data, r)))
	# No number leaks for the hidden values.
	assert_false(text["army_training"].is_valid_int())

func test_grouped_puts_commas_between_thousands() -> void:
	assert_eq(MapRegiments.grouped(0), "0")
	assert_eq(MapRegiments.grouped(999), "999")
	assert_eq(MapRegiments.grouped(1240), "1,240")
	assert_eq(MapRegiments.grouped(1000000), "1,000,000")
	assert_eq(MapRegiments.grouped(-5000), "-5,000")

## --- Manors (MANOR_SYSTEM.md §3, §6) ----------------------------------------

func _campaign() -> GameState:
	return SuiteData.campaign(real, 42)

func _manor_where(state: GameState, crowns: bool, in_realm: bool = true) -> int:
	var realm := real.resolve_realm("player_realm")
	for province: String in real.provinces:
		if (MapOwnership.owner_of(real, state, province) == realm) != in_realm:
			continue
		for cell: int in MapManors.manors_of_province(real, province):
			if MapManors.is_crowns(real, state, cell) == crowns:
				return cell
	return -1

## A card's facts in words, by code.
func _fields(state: GameState, card: FactCard) -> Dictionary:
	var out := {}
	for f in card.facts:
		out[f.code] = Words.text(real, state, f.text)
	return out

func test_the_manor_card_offers_the_orders_the_crown_can_give() -> void:
	var state := _campaign()
	state.metrics["treasury"] = 100000.0
	var own := _manor_where(state, true)
	var card := MapCards.manor_card(real, state, own)
	assert_eq(card.kind, "manor")
	assert_eq(card.cell, own)
	assert_eq(card.known, "full")
	var fields := _fields(state, card)
	assert_eq(fields["held_by"], "The crown")
	for key in ["province", "land", "area", "people", "tax", "chief_good", "defence", "buildings", "slots", "value", "sells_for"]:
		assert_true(fields.has(key), key + " is on the card")
	# One economy on the card: every figure is ManorEconomy's
	# integer month, and the month is the unit of time.
	var line := ManorEconomy.line_of(real, state, own, state.tick)
	assert_string_contains(fields["people"], str(int(line["people"])))
	assert_eq(fields["tax"], "%d gold a month" % int(line["tax"]))
	assert_string_contains(fields["chief_good"], " a month", "the focus and its yield")
	var good := String(ManorEconomy.focus_units(real, state, own, int(line["people"]), state.tick)["good"])
	if good != "":
		assert_string_contains(fields["chief_good"],
			"%d " % int((line["units"] as Dictionary).get(good, 0)))
	var codes: Array = []
	for a in card.actions:
		codes.append(a.request.action_code)
		# The demesne has no house to sell back to; every other order stands —
		# except a building whose prerequisites are not up yet, which says so.
		if a.request.action_code == "MANOR_BUILD" and not ManorBuildings.building_prereqs(real,
				String(a.request.params["building"])).is_empty():
			assert_eq(Msg.key_of(a.error), "order.refused.building_needs_first", Words.text(real, state, a.label))
		elif a.request.action_code == "SPY_SEND":
			# no spy rides to the crown's controlled lands.
			assert_eq(a.error, Msg.make("order.refused.spy_own_lands"))
		elif a.request.action_code != "MANOR_SELL":
			assert_eq(a.error, Msg.ok(), "%s can be given: %s" % [Words.text(real, state, a.label), a.error])
	assert_has(codes, "MANOR_SELL")
	assert_has(codes, "MANOR_BUILD")
	assert_does_not_have(codes, "MANOR_BUY")
	var takes := 0
	for b: String in real.manor_buildings:
		if ManorBuildings.building_land_ok(real, state, own, b):
			takes += 1
	assert_eq(codes.count("MANOR_BUILD"), takes, "one BUILD per building the manor's ground takes")
	assert_lt(takes, real.manor_buildings.size(), "and not every building: the land decides")
	assert_eq(card.slot_count, ManorBuildings.slots_of(real, own))
	assert_true(card.slots.is_empty(), "nothing to pull down yet")
	for a in card.actions:
		if a.request.action_code == "MANOR_BUILD":
			assert_true(Words.text(real, state, a.label).ends_with("d"), "a building says how long it takes: " + Words.text(real, state, a.label))
	# A work begun: the card carries it with its days, and a
	# cross to stop it.
	assert_true(ManorBuildings.start_work(real, state, own, "mill", "test"))
	var begun := MapCards.manor_card(real, state, own)
	assert_eq(begun.slots.size(), 1)
	assert_true(begun.slot("mill").is_work())
	assert_eq(begun.slot("mill").days_left, int(float(real.manor_buildings["mill"]["build_days"])))
	assert_eq(begun.slot("mill").pull_down.request.action_code, "MANOR_DEMOLISH")
	assert_true(begun.slot("mill").pull_down.allowed())
	var begun_fields := _fields(state, begun)
	assert_string_contains(begun_fields["buildings"], "days to go")
	assert_string_contains(begun_fields["slots"], "1 of")
	assert_eq(codes.count("MANOR_FOCUS"), ManorFocus.focuses_for(real, own).size() - 1,
		"one WORK per chief good the land allows, less the one it works")
	# Another house's manor in the realm: buy, no seize while the flag is off.
	# Fog: a manor of the realm
	# the crown does not itself control reads "general", not "full" — its
	# BUY order still stands (the button's own label and error carry the
	# real price; that mechanism is not fogged), but the detailed fields (Asking price among them) are the
	# full branch's alone, so the card falls back to the intel rows instead.
	var theirs := _manor_where(state, false)
	var other := MapCards.manor_card(real, state, theirs)
	assert_eq(other.known, "general")
	var other_codes: Array = []
	for a in other.actions:
		other_codes.append(a.request.action_code)
	# Every land card offers a spy too, after its own orders.
	assert_eq(other_codes, ["MANOR_BUY", "SPY_SEND"])
	assert_true(Words.text(real, state, other.actions[0].label).begins_with("BUY — "))
	var of := _fields(state, other)
	assert_true(of["held_by"].begins_with("House "))
	assert_false(of.has("asking_price"), "the exact price is a full-card field; general land is fogged")
	assert_false(other.estimates.is_empty(), "the fogged card carries what is known instead")
	# Poor: the button stays but carries its reason.
	state.metrics["treasury"] = 0.0
	var poor := MapCards.manor_card(real, state, theirs)
	assert_eq(Msg.key_of(poor.actions[0].error), "order.refused.no_gold")
	# A spy the treasury cannot afford is disabled too:
	# SPY_SEND's "error" is ActionSystem's own answer,
	# exactly like every other card action, not a fixed "".
	assert_eq(poor.actions[1].request.action_code, "SPY_SEND")
	assert_eq(Msg.key_of(poor.actions[1].error), "order.refused.no_gold")
	# Abroad: basic, no orders.
	var abroad := _manor_where(state, false, false)
	var far := MapCards.manor_card(real, state, abroad)
	assert_eq(far.known, "basic")
	# No BUY out of the border's reach, but a spy still may be sent anywhere.
	var far_codes: Array = []
	for a in far.actions:
		far_codes.append(a.request.action_code)
	assert_eq(far_codes, ["SPY_SEND"])

## The card's BUILD button spends CIVIL GOODS, and a
## work in progress gets a HURRY button that buys days with gold.
func test_the_manor_card_prices_a_build_in_civil_goods_and_offers_to_hurry_it() -> void:
	var state := _campaign()
	state.metrics["treasury"] = 100000.0
	state.metrics["grain"] = 100000.0
	var own := _manor_where(state, true)
	var card := MapCards.manor_card(real, state, own)
	var build: OrderOffer = null
	for a in card.actions:
		if a.request.action_code == "MANOR_BUILD" and String(a.request.params["building"]) == "mill":
			build = a
	assert_not_null(build, "a mill is offered")
	assert_string_contains(Words.text(real, state, build.label), "%d civil" % int(float(real.manor_buildings["mill"]["civil_cost"])),
		"the BUILD button prices the work in civil goods")
	assert_does_not_have(card.actions.map(func(a: OrderOffer) -> String: return a.request.action_code),
		"MANOR_RUSH", "nothing to hurry before a work is begun")
	assert_true(ManorBuildings.start_work(real, state, own, "mill", "test"))
	var hurry: OrderOffer = null
	for a: OrderOffer in MapCards.manor_actions(real, state, own):
		if a.request.action_code == "MANOR_RUSH":
			hurry = a
	assert_not_null(hurry, "a work in progress can be hurried")
	var per_click := int(real.bal("manor_rush_days_per_click"))
	assert_eq(String(hurry.request.params["building"]), "mill")
	assert_eq(int(hurry.request.params["days"]), per_click, "one press buys manor_rush_days_per_click days")
	assert_eq(Words.text(real, state, hurry.label), "HURRY MILL — %dg" % (per_click * int(real.bal("build_rush_gold_per_day"))))
	assert_eq(hurry.error, Msg.ok(), "the order can be given: " + str(hurry.error))
	# The order it carries is the one that runs.
	var before := ManorBuildings.work_days_left(real, state, own, "mill")
	var outcome := ActionSystem.new(real).execute(hurry.request, state)
	assert_true(outcome.ok, "the order the button carries runs")
	assert_eq(ManorBuildings.work_days_left(real, state, own, "mill"), before - per_click, "the days came off")

func test_the_province_card_counts_its_manors_by_house() -> void:
	var state := _campaign()
	var realm := real.resolve_realm("player_realm")
	var province: String = MapOwnership.provinces_of(real, state, realm)[0]
	assert_true(Words.text(real, state, MapCards.province_card(real, state, province).fact("manors").text).begins_with(str(MapManors.manors_of_province(real, province).size())))


func test_the_province_card_lists_only_active_known_hazards() -> void:
	var state := _campaign()
	var repo := real
	# a province of the crown's whose card is the full one (the manors test's own pick)
	var prov: String = MapOwnership.provinces_of(repo, state, repo.resolve_realm("player_realm"))[0]
	var cell := int(MapManors.manors_of_province(repo, prov)[0])
	state.tick = 5   # an ended hazard's end must not read as -1, "never ends"
	Hazards.add(state, "on", "Flood", "Live Flood", [cell], state.tick, state.tick + 2, "test")
	Hazards.add(state, "off", "Flood", "Old Flood", [cell], state.tick - 3, state.tick - 1, "test")
	var lines: Array = MapCards.province_card(repo, state, prov).facts.filter(
		func(f: FactCard.Fact) -> bool: return f.code == "hazard").map(
		func(f: FactCard.Fact) -> String: return Words.text(repo, state, f.text))
	assert_true(lines.any(func(t: String) -> bool: return t.begins_with("Live Flood") and t.contains("2 months left")))
	assert_false(lines.any(func(t: String) -> bool: return t.contains("Old Flood")))


## The crown's piece is the roster's household: exactly
## the unit whose `is_royal` is "1" stands as the royal piece.
func test_the_crown_is_the_household() -> void:
	var data := SuiteData.repo()
	var s := SuiteData.campaign(data, 1)
	var crowned: Array = []
	for r: Unit in MapRegiments.regiments_of(data, data.resolve_realm("player_realm"), s):
		if MapRegiments.army_piece(data, r) == "royal":
			crowned.append(r.regiment_code)
	assert_eq(crowned.size(), 1)
	assert_true(Units.is_royal(data, String(crowned[0]), s))
