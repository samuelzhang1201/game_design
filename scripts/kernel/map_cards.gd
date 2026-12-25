class_name MapCards
extends RefCounted
## The map's info cards: a town's, a province's and a manor's fields, stats,
## rates and the orders they offer, each a code or a message the panel words.
## Read only.

## The tag a good is shown under: the first of its tags that has a glyph row
## (tag_<name> in resource_icons.csv), else "".
static func good_tag(repo: DataRepository, good_code: String) -> String:
	var g: Dictionary = repo.world_row("economy", "goods", good_code)
	for t: String in String(g.get("tags", "")).split("|", false):
		if repo.resource_icons.has("tag_" + t):
			return "tag_" + t
	return ""

## Goods produced by these burgs, summed by good, largest first.
static func production_of(repo: DataRepository, burg_codes: Array) -> Array[FactCard.Good]:
	var units: Dictionary = {}
	var wanted: Dictionary = {}
	for b in burg_codes:
		wanted[String(b)] = true
	for row: Dictionary in repo.world_table("economy", "production").values():
		if not wanted.has(String(row["burg_code"])):
			continue
		var g := String(row["good_code"])
		units[g] = float(units.get(g, 0.0)) + float(row.get("units", 0))
	var out: Array[FactCard.Good] = []
	for g: String in units:
		var made := FactCard.Good.new()
		made.good = g
		made.label = MapEconomy.good_label(repo, g)
		made.units = float(units[g])
		made.tag = good_tag(repo, g)
		out.append(made)
	out.sort_custom(__most_first)
	return out

static func __most_first(a: FactCard.Good, b: FactCard.Good) -> bool:
	return a.units > b.units or (a.units == b.units and a.good < b.good)

## A field whose value is a list joins its items with this; the card writes
## each on its own line (data/screens/ui/fact_card_sections.csv `list`).
const LIST_SEP := ", "

## A town's card; null for a town the pack does not know.
static func burg_card(repo: DataRepository, state: GameState, code: String) -> FactCard.Land:
	var b: Dictionary = repo.burgs.get(code, {})
	if b.is_empty():
		return null
	var province := String(b["province_code"])
	var owner := MapOwnership.owner_of(repo, state, province)
	var econ: Dictionary = repo.world_row("economy", "burgs", code)
	var culture: Dictionary = repo.world_row("society", "cultures", String(b.get("culture_code", "")))
	var label := String(b["label"])
	var about := MapTarget.burg(code).on_map(repo)
	var card := FactCard.Land.new("burg", code, label, owner, label)
	card.subtitle = Msg.make("map.within", {"inner": MapObjects.province_title(repo.provinces.get(province, {})),
		"outer": MapObjects.realm_title(repo.kingdoms.get(owner, {}))})
	card.house = MapObjects.house_name_of(repo, province)
	card.center = Vector2(float(b["x"]), float(b["y"]))
	card.ask = Msg.make("card.ask.what_known", {"name": label})
	card.known = Intel.level(repo, state, about)
	if String(b.get("is_port", "0")) == "1":
		card.features.append("port")
	for f: String in String(b.get("features", "")).split("|", false):
		card.features.append(f)
	card.say("group", __town_word("map.town_group.", String(b.get("group", ""))))
	card.say("type", __town_word("map.town_type.", String(b.get("type", ""))))
	card.say("culture", String(culture.get("label", b.get("culture_code", ""))))
	var people := int(float(b.get("population", 0)))
	if card.is_full():
		card.say("population", MapRegiments.grouped(people))
		card.production = production_of(repo, [code])
		card.wealth = float(econ.get("product", 0.0))
		card.treasury = float(econ.get("treasury", 0.0))
	else:
		# The population is said ONCE, by the estimate (which carries its
		# source), not also as a plain fact.
		card.estimates = __estimates(repo, state, about, [
			["town_people", Msg.make("card.field.people"), people],
			["wealth", Msg.make("card.field.wealth"), Intel.wealth_tier(repo, state, province)],
			["stance", Msg.make("card.field.stance"), Intel.stance_of(repo, state, owner)]], owner)
	if state != null and TownStores.is_realm_town(repo, state, code):
		__say_stores(card, repo, state)
	# the house that holds the manor the town stands on, as that manor's card says
	var cell := int(MapEconomy.burg_cells(repo).get(code, -1))
	var holder := MapManors.owner_of(repo, state, cell) if MapManors.is_manor(repo, cell) \
		else MapManors.province_house(repo, state, province)
	card.say("held_by", _holder(state, holder), house_page(repo, state, holder))
	if card.is_full():
		var controller := MapManors.controller_of(repo, state, province)
		card.say("controlled_by", _holder(state, controller), house_page(repo, state, controller))
	card.actions.append(MapObjects.spy_send_action(repo, state, card.center))
	return card

## What the realm's town holds in its stores, what it buys at, the lines it
## feeds and how long the stores last them.
static func __say_stores(card: FactCard.Land, repo: DataRepository, state: GameState) -> void:
	var stock := TownStores.stock_of(state, card.code)
	var lines := state.supply_lines.keys().filter(func(k: String) -> bool:
		return state.supply_lines[k].town == card.code)
	@warning_ignore("integer_division")
	var markup := int(repo.bal("supply_buy_markup_permille")) / 10
	# the whole, then only the purses that hold any (a "crown 0" says nothing)
	var owners: Array = []
	var parts: Array = []
	for p in TownStock.POOLS:
		if stock.held(p) > 0:
			owners.append(Msg.make("card.store." + p))
			parts.append(Msg.make("card.store.part", {"whose": Msg.make("card.store." + p), "amount": MapRegiments.grouped(stock.held(p))}))
	var whole := MapRegiments.grouped(stock.total())
	card.say("in_store", Msg.make("card.store.whole", {"amount": whole}) if owners.is_empty() \
		else (Msg.make("card.store.whole_one", {"amount": whole, "whose": owners[0]}) if owners.size() == 1
			else Msg.make("card.store.whole_parts", {"amount": whole, "items": parts})))
	card.say("buys_at", Msg.make("card.store.buys_at", {"pct": markup}))
	if not lines.is_empty():
		card.say("supply_lines", Msg.make("card.store.lines", {"count": lines.size()}))
	var draw := 0
	for month: SupplyRoad.Month in SupplyRoad.months(repo, state):
		if month.road.town == card.code:
			draw += month.need
	if draw > 0:
		card.say("stores_last", Msg.make("card.store.last", {"days": TownStores.days_of_stock(state, card.code, draw)}))

## The player's own province in full; foreign land only by what is commonly
## known (name, kingdom, house, seat). null for a province the pack does not know.
static func province_card(repo: DataRepository, state: GameState, code: String) -> FactCard.Land:
	var prov: Dictionary = repo.provinces.get(code, {})
	if prov.is_empty():
		return null
	var owner := MapOwnership.owner_of(repo, state, code)
	var label := String(prov["label"])
	var about := MapTarget.province(code).on_map(repo)
	var card := FactCard.Land.new("province", code, MapObjects.province_title(prov), owner, label)
	card.subtitle = MapObjects.realm_title(repo.kingdoms.get(owner, {}))
	card.house = MapObjects.house_name_of(repo, code)
	card.center = Vector2(float(prov.get("center_x", 0.0)), float(prov.get("center_y", 0.0)))
	card.ask = Msg.make("card.ask.what_known", {"name": label})
	card.known = Intel.level(repo, state, about)
	card.actions.append(MapObjects.spy_send_action(repo, state, card.center))
	card.say("held_by", MapObjects.house_of(repo, code), house_page(repo, state, MapManors.province_house(repo, state, code)))
	card.say("seat", MapObjects.label_in(repo.burgs, String(prov.get("capital_burg", ""))))
	card.say("weather", Weather.describe(repo, state, code))
	var urban: Variant = WorldLedger.value_of(repo, state, "economy.provinces.%s.urban_population" % code)
	var rural: Variant = WorldLedger.value_of(repo, state, "economy.provinces.%s.rural_population" % code)
	if not card.is_full():
		var true_people := (int(urban) + int(rural)) if (urban != null and rural != null) \
			else int(float(prov.get("population", 0)))
		card.estimates = __estimates(repo, state, about, [
			["people", Msg.make("card.field.people"), true_people],
			["wealth", Msg.make("card.field.wealth"), Intel.wealth_tier(repo, state, code)],
			["stance", Msg.make("card.field.stance"), Intel.stance_of(repo, state, owner)]], owner)
		return card
	var towns: Array = []
	for b: Dictionary in repo.burgs.values():
		if String(b["province_code"]) == code:
			towns.append(b)
	towns.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(float(a["population"])) > int(float(b["population"])))
	var names: Array[String] = []
	var codes: Array = []
	for t: Dictionary in towns:
		codes.append(String(t["burg_code"]))
	for i in mini(towns.size(), int(repo.bal("province_card_max_towns"))):
		names.append(String(towns[i]["label"]))
	# Who holds the province's manors (MANOR_SYSTEM.md §4) — the crown's
	# own land is known in this detail; abroad it is not.
	card.say("manors", holdings_text(repo, state, code))
	var controller := MapManors.controller_of(repo, state, code)
	card.say("controlled_by", _holder(state, controller), house_page(repo, state, controller))
	card.say("stance", Intel.stance_word(Intel.stance_of(repo, state, owner)), RealmCards.page_of(repo, state, owner))
	if urban != null and rural != null:
		card.say("population", Msg.make("card.population_towns", {"people": MapRegiments.grouped(int(urban) + int(rural)), "in_towns": MapRegiments.grouped(int(urban))}))
	else:
		card.say("population", String(prov.get("population", "—")))
	var scale := float(repo.map_info.get("distance_scale", "1"))
	card.say("area", "%s %s²" % [MapRegiments.grouped(roundi(float(prov.get("area", 0)) * scale * scale)),
		String(repo.map_info.get("distance_unit", "px"))])
	var biome: Dictionary = repo.biomes.get(int(float(prov.get("biome_id", "0"))), {})
	if not biome.is_empty():
		card.say("terrain", DataRepository.authored(biome, "label"))
	card.say("towns", "%d%s" % [towns.size(), (": " + ", ".join(names)) if not names.is_empty() else ""])
	var regs: Array[String] = []
	var army := ArmySystem.roster(repo, state)
	var army_codes := army.keys()
	army_codes.sort()
	for c: String in army_codes:
		if army[c].province_code == code:
			regs.append(army[c].label)
	if not regs.is_empty():
		card.say("regiments", LIST_SEP.join(regs))
	if state != null:
		__say_troubles(card, repo, state)
	for c in codes:
		var e: Dictionary = repo.world_row("economy", "burgs", String(c))
		card.wealth += float(e.get("product", 0.0))
		card.treasury += float(e.get("treasury", 0.0))
	card.production = production_of(repo, codes)
	return card

## The hazards in play in the province that the crown knows, and the last
## time the province changed hands.
static func __say_troubles(card: FactCard.Land, repo: DataRepository, state: GameState) -> void:
	for id: String in Hazards.active_ids(state):
		if Hazards.known(repo, state, id) and Hazards.touches_province(repo, state, id, card.code):
			var h := state.hazards[id]
			var left := h.months_left(state)
			var kind: Dictionary = Hazards.kind_of(repo, h.kind)
			card.say("hazard", Msg.make("card.hazard", {"hazard": h.label,
				"hazard_kind": DataRepository.authored(kind, "label") if not kind.is_empty() else h.kind,
				"left": Msg.make("card.lasting") if left < 0 else Msg.make("card.months_left", {"n": left})}))
	var moved := ChangeLog.last(state.territory_log, card.code)
	if moved != null:
		card.say("changed_hands", Msg.make("card.changed_hands_province",
			{"kingdom_from": moved.from, "kingdom_to": moved.to, "tick": moved.tick, "reason": moved.reason}))

## The manor card (MANOR_SYSTEM.md §3): its facts, the same as icons with the
## whole in the tooltip (what the card shows), its slots, what it makes a
## month, and the orders the crown could give for it, each with ActionSystem's
## own reason when it cannot, so the column's buttons say why they are dim.
## Full inside the crown's realm, basic abroad. null for a cell that is no manor.
static func manor_card(repo: DataRepository, state: GameState, cell: int) -> FactCard.Manor:
	if not MapManors.is_manor(repo, cell):
		return null
	var province := MapManors.province_of(repo, cell, state)
	var prov: Dictionary = repo.provinces.get(province, {})
	var owner := MapOwnership.owner_of(repo, state, province)
	var kingdom: Dictionary = repo.kingdoms.get(owner, {})
	var label := MapManors.label_of(repo, cell)
	var house := MapManors.owner_of(repo, state, cell)
	var crowns := MapManors.is_crowns(repo, state, cell)
	var burg := MapManors.burg_of(repo, cell)
	var about := MapTarget.manor(cell).on_map(repo)
	var card := FactCard.Manor.new("manor", MapManors.code_of(repo, cell), label, owner, label)
	card.subtitle = MapObjects.province_title(prov)
	if not kingdom.is_empty():
		card.subtitle = Msg.make("map.within", {"inner": card.subtitle, "outer": String(kingdom.get("label", ""))})
	card.cell = cell
	card.house = house
	card.center = MapTerrain.cell_center(repo, repo.cells.get(cell, {"vertex_ids": PackedInt32Array()}))
	card.ask = Msg.make("card.ask.what_known", {"name": label})
	card.known = Intel.level(repo, state, about)
	card.estate = estate_key(repo, state, cell)
	card.say("held_by", Msg.make("card.the_crown_cap") if crowns else (Msg.make("card.house", {"house": house}) if house != "" else Msg.make("card.no_one")))
	card.say("province", String(prov.get("label", province)))
	if burg != "":
		card.say("seat", MapObjects.label_in(repo.burgs, burg))
	var wx := Weather.of(repo, state, province, state.absolute_day()) if state != null else Weather.CLEAR
	card.stats.append(FactCard.Stat.new("weather_" + wx, Weather.label_of(repo, wx), Msg.make("card.tip.weather", {"what": Weather.describe_kind(repo, wx)})))
	var held := FactCard.Stat.new("manor_owner", Msg.make("card.the_crown_cap") if crowns else (house if house != "" else Msg.make("card.no_one")),
		Msg.make("card.tip.held_by", {"who": _holder(state, house)}))
	held.leads_to = house_page(repo, state, house)
	card.stats.append(held)
	card.stats.append(FactCard.Stat.new("manor_province", String(prov.get("label", province)), Msg.make("card.tip.province", {"what": card.subtitle})))
	if burg != "":
		card.stats.append(FactCard.Stat.new("manor_seat", MapObjects.label_in(repo.burgs, burg), Msg.make("card.tip.seat", {"town": burg})))
	# One economy on the card: people, tax and yield are all
	# ManorEconomy's whole-number month, the same figures the tick settles
	# and the ECONOMY column sums.
	var line := ManorEconomy.line_of(repo, state, cell, state.tick)
	if not card.is_full():
		__fill_foreign_manor(card, repo, state, line, about)
		return card
	__fill_ground(card, repo, state, line)
	__fill_work(card, repo, state, line)
	__fill_slots(card, repo, state, province)
	card.say("value", Msg.make("card.gold", {"gold": roundi(MapManors.base_value_of(repo, state, cell))}))
	if crowns:
		card.say("sells_for", Msg.make("card.gold", {"gold": roundi(MapManors.sell_price_of(repo, state, cell))}))
	else:
		card.say("asking_price", Msg.make("card.gold", {"gold": roundi(MapManors.price_of(repo, state, cell))}))
	__fill_stats(card, repo, state, line)
	card.stats.append(__price_stat(repo, state, cell, crowns))
	# What it makes a month, good by good: the same line
	# the month's settlement reads.
	card.rates = production_rates(repo, line)
	if state != null:
		var moved := ChangeLog.last(state.manor_log, str(cell), MapManors.OWNER)
		if moved != null:
			card.say("changed_hands", Msg.make("card.changed_hands_crown", {"tick": moved.tick, "reason": moved.reason}) if moved.to == MapManors.crown(state) \
				else Msg.make("card.changed_hands_house", {"family": moved.to, "tick": moved.tick, "reason": moved.reason}))
	if burg != "":
		var e: Dictionary = repo.world_row("economy", "burgs", burg)
		card.production = production_of(repo, [burg])
		card.wealth = float(e.get("product", 0.0))
		card.treasury = float(e.get("treasury", 0.0))
	card.actions = manor_actions(repo, state, cell)
	card.actions.append(MapObjects.spy_send_action(repo, state, card.center))
	return card

## The card of a manor the crown does not see in full: its price, what is
## known of it, and the orders it carries. A general manor — the crown's own
## house holds it, or another house's, either within a province the crown
## does not itself control — offers manor_actions unconditionally, as a
## crown-controlled manor's card does, each action's own error saying when the
## purse, the border or (BUILD/FOCUS) the missing control refuses it. Truly
## foreign land (known "basic") only carries the one BUY order, and only when
## it touches the realm's border at all, so a distant foreign manor does not
## carry a button that can never fire.
static func __fill_foreign_manor(card: FactCard.Manor, repo: DataRepository, state: GameState, line: Dictionary, about: MapTarget) -> void:
	var crowns := MapManors.is_crowns(repo, state, card.cell)
	if state != null and (card.known == "general" or (not crowns \
			and MapManors.purchase_of(repo, state, card.cell).kind == "foreign")):
		card.actions = manor_actions(repo, state, card.cell)
	card.stats.append(__price_stat(repo, state, card.cell, crowns))
	var output_total := 0
	for g: String in (line["units"] as Dictionary):
		output_total += int((line["units"] as Dictionary)[g])
	# the chief good's units, named, as a spy's report measures them
	var made := SpySystem.chief_output(repo, state, card.cell, int(line["people"]), output_total)
	var province := MapManors.province_of(repo, card.cell, state)
	card.estimates = __estimates(repo, state, about, [
		["people", Msg.make("card.field.people"), int(line["people"])],
		["tax", Msg.make("card.field.tax"), int(line["tax"])],
		["output", made["label"], int(made["units"])],
		["wealth", Msg.make("card.field.wealth"), Intel.wealth_tier(repo, state, province)],
		["stance", Msg.make("card.field.stance"), Intel.stance_of(repo, state, card.kingdom_code)]], card.kingdom_code)
	card.actions.append(MapObjects.spy_send_action(repo, state, card.center))

## The manor's ground, its people and its tax.
static func __fill_ground(card: FactCard.Manor, repo: DataRepository, _state: GameState, line: Dictionary) -> void:
	var ground: Variant = __ground_of(repo, card.cell)
	if not Msg.is_blank(ground):
		card.say("terrain", __terrain_of(repo, card.cell, ground))
	card.say("land", "%d%%" % roundi(MapManors.land_value_of(repo, card.cell) * 100.0))
	card.say("area", "%d %s²" % [__area_of(repo, card.cell), String(repo.map_info.get("distance_unit", "px"))])
	var people := int(line["people"])
	var town := MapManors.burg_of(repo, card.cell)
	card.say("people", Msg.make("card.people_town", {"people": people, "town": town}) if town != "" else str(people))
	card.say("tax", Msg.make("card.gold_month", {"gold": int(line["tax"])}))

static func __ground_of(repo: DataRepository, cell: int) -> Variant:
	var row: Dictionary = repo.cells.get(cell, {})
	var biome: Dictionary = repo.biomes.get(int(row.get("biome_id", -1)), {})
	return DataRepository.authored(biome, "label")

## The ground's name, or its name on the coast where a neighbour is sea.
static func __terrain_of(repo: DataRepository, cell: int, ground: Variant) -> Variant:
	var row: Dictionary = repo.cells.get(cell, {})
	for n: int in (row.get("neighbor_ids", PackedInt32Array()) as PackedInt32Array):
		if MapTerrain.is_sea(repo.cells.get(n, {})):
			return Msg.make("card.terrain_coast", {"terrain": ground})
	return ground

static func __area_of(repo: DataRepository, cell: int) -> int:
	var scale := float(repo.map_info.get("distance_scale", "1"))
	return roundi(MapManors.area_of(repo, cell) * scale * scale)

## The chief good (what the manor works at, what it ships of that good in a
## month, how far a switch has settled in), its estate and its defence.
static func __fill_work(card: FactCard.Manor, repo: DataRepository, state: GameState, line: Dictionary) -> void:
	var focus_code := ManorFocus.focus_of(repo, state, card.cell)
	var focus: Dictionary = repo.manor_focus.get(focus_code, {})
	if not focus.is_empty():
		var good := String(focus.get("good_code", ""))
		var ramp := ManorFocus.focus_ramp(repo, state, card.cell)
		var settling: Variant = Msg.make("card.settling", {"pct": roundi(ramp * 100.0)}) if ramp < 1.0 else ""
		card.say("chief_good", Msg.make("card.chief_good", {"focus": focus_code,
			"units": int((line["units"] as Dictionary).get(good, 0)),
			"good": good, "settling": settling}))
	else:
		card.say("chief_good", Msg.make("card.chief_good_none"))
	var est := __estate_of(repo, state, card.cell, int(line["people"]))
	if not est.is_empty():
		# Its name says its size ("3 of 3" says nothing);
		# the fact keeps the industry and the rank for tools and tooltips.
		var named: Variant = DataRepository.authored(est, "label")
		var industry := String(est["focus_code"])
		card.say("estate", Msg.make("card.estate", {"focus": industry, "size": __estate_size(repo, est)}) if Msg.is_blank(named) \
			else Msg.make("card.estate_named", {"estate_lower": named, "focus": industry, "size": __estate_size(repo, est)}))
	card.say("defence", str(roundi(ManorFocus.defence_of(repo, state, card.cell))))

## The estate row a manor outside a town shows, {} for none.
static func __estate_of(repo: DataRepository, state: GameState, cell: int, people: int) -> Dictionary:
	if MapManors.burg_of(repo, cell) != "" or repo.manor_estates.is_empty():
		return {}
	return MapObjects.estate_tier(repo, ManorFocus.focus_of(repo, state, cell), float(people))

static func __estate_size(repo: DataRepository, est: Dictionary) -> Dictionary:
	return Msg.make("card.estate_size", {"tier": int(float(est["tier"])),
		"of": MapObjects.estate_rows(repo, String(est["focus_code"])).size()})

## The manor's slots, and the same as facts: a building that stands idle (its
## inputs went unpaid) says why; a work in progress says the days left and
## whether the province's artisans, under the master of works, hurry it along.
static func __fill_slots(card: FactCard.Manor, repo: DataRepository, state: GameState, province: String) -> void:
	var names: Array = []   # a message each
	for b: String in ManorBuildings.buildings_of(state, card.cell):
		var slot := FactCard.Slot.new()
		slot.building = b
		if ManorBuildings.is_idle(state, card.cell, b):
			slot.idle = IndustrySystem.idle_text(repo, state, card.cell, b)
			names.append(Msg.make("card.building_idle", {"building": b, "why": slot.idle}))
		else:
			names.append(Msg.make("card.building", {"building": b}))
		card.slots.append(slot)
	var artisan_pct := roundi(float(ManorBuildings.work_speed_permille(repo, state, province) - 1000) / 10.0)
	for w in ManorBuildings.works_of(state, card.cell):
		var slot := FactCard.Slot.new()
		slot.building = w.building
		slot.days_left = ManorBuildings.work_days_left(repo, state, card.cell, w.building)
		slot.artisan_pct = artisan_pct
		names.append(Msg.make("card.work", {"building": w.building, "days": slot.days_left,
			"artisans": Msg.make("card.artisans", {"province": province, "pct": artisan_pct}) if artisan_pct > 0 else ""}))
		card.slots.append(slot)
	for offer in __pull_down_offers(repo, state, card.cell):
		card.slot(String(offer.request.params["building"])).pull_down = offer
	card.slot_count = ManorBuildings.slots_of(repo, card.cell)
	card.say("buildings", Msg.make("card.list", {"items": names}) if not names.is_empty() else Msg.make("card.none"))
	card.say("slots", Msg.make("card.slots_taken", {"used": ManorBuildings.slots_used(state, card.cell), "of": card.slot_count}))

## The full manor's facts as icons, a short value beside each.
static func __fill_stats(card: FactCard.Manor, repo: DataRepository, state: GameState, line: Dictionary) -> void:
	var cell := card.cell
	var ground: Variant = __ground_of(repo, cell)
	if not Msg.is_blank(ground):
		card.stats.append(FactCard.Stat.new("manor_terrain", ground, Msg.make("card.tip.terrain", {"what": card.fact("terrain").text})))
	var land_pct := roundi(MapManors.land_value_of(repo, cell) * 100.0)
	card.stats.append(FactCard.Stat.new("manor_land", "%d%%" % land_pct, Msg.make("card.tip.land", {"pct": land_pct})))
	var area := __area_of(repo, cell)
	var unit := String(repo.map_info.get("distance_unit", "px"))
	card.stats.append(FactCard.Stat.new("manor_area", "%d %s²" % [area, unit], Msg.make("card.tip.area", {"area": area, "unit": unit})))
	var people := int(line["people"])
	card.stats.append(FactCard.Stat.new("manor_people", _short_num(float(people)),
		Msg.make("card.tip.people_town" if MapManors.burg_of(repo, cell) != "" else "card.tip.people", {"people": people})))
	var tariff := int(line["tariff"])
	card.stats.append(FactCard.Stat.month("manor_tax", int(line["tax"]), Msg.make("card.tip.tax", {"gold": int(line["tax"]),
		"tariff": Msg.make("card.tip.tariff", {"gold": tariff}) if tariff > 0 else ""})))
	card.stats.append(FactCard.Stat.month("manor_strategic", int(line["strategic"]), Msg.make("card.tip.strategic", {"gold": int(line["strategic"])})))
	card.stats.append(FactCard.Stat.month("manor_civil", int(line["civil"]), Msg.make("card.tip.civil", {"gold": int(line["civil"])})))
	var focus := ManorFocus.focus_of(repo, state, cell)
	card.stats.append(FactCard.Stat.new("manor_focus", Msg.make("card.focus", {"focus": focus}) if repo.manor_focus.has(focus) else Msg.make("card.focus_none"),
		Msg.make("card.tip.chief_good", {"what": card.fact("chief_good").text})))
	var est := __estate_of(repo, state, cell, people)
	if not est.is_empty():
		var short: Variant = DataRepository.authored(est, "label")
		card.stats.append(FactCard.Stat.new("manor_estate", __estate_size(repo, est) if Msg.is_blank(short) else short,
			Msg.make("card.tip.estate", {"what": card.fact("estate").text})))
	card.stats.append(FactCard.Stat.new("manor_defence", str(roundi(ManorFocus.defence_of(repo, state, cell))), Msg.make("card.tip.defence")))
	card.stats.append(FactCard.Stat.new("manor_slots", "%d/%d" % [ManorBuildings.slots_used(state, cell), card.slot_count],
		Msg.make("card.tip.slots", {"slots": card.fact("slots").text, "buildings": card.fact("buildings").text})))
	card.stats.append(FactCard.Stat.new("manor_value", _short_num(MapManors.base_value_of(repo, state, cell)),
		Msg.make("card.tip.value", {"what": card.fact("value").text})))

## A town's kind from its pack code (map.town_group.<code>, map.town_type.<code>),
## a message; "" for a town the pack gives none.
static func __town_word(prefix: String, code: String) -> Variant:
	return Msg.make(prefix + code.to_lower()) if code != "" else ""

## The manor's price stat: what the crown could sell it
## for, or what its house is asking. Used by both the full card and the
## fogged one — the price is not one of the fogged figures (people/tax/
## wealth/treasury), and the BUY/SELL button's own label already states it
## exactly regardless of `known`, so the stat beside it always agrees.
static func __price_stat(repo: DataRepository, state: GameState, cell: int, crowns: bool) -> FactCard.Stat:
	if crowns:
		var sell := roundi(MapManors.sell_price_of(repo, state, cell))
		return FactCard.Stat.new("manor_price", _short_num(sell), Msg.make("card.tip.sells_for", {"gold": sell}))
	var ask := roundi(MapManors.price_of(repo, state, cell))
	return FactCard.Stat.new("manor_price", _short_num(ask), Msg.make("card.tip.asking", {"gold": ask}))

## What a card the crown does not see in full shows: each of `facts`
## ([code, label, true value]) through Intel, tagged with where it came from.
## Its stance leads to the page of the realm that holds the land.
static func __estimates(repo: DataRepository, state: GameState, about: MapTarget, facts: Array, realm: String) -> Array[FactCard.Estimate]:
	var out: Array[FactCard.Estimate] = []
	for f: Array in facts:
		var got := Intel.fact(repo, state, about, String(f[0]), f[2])
		var known := FactCard.Estimate.new(String(f[0]), got["text"])
		known.label = f[1]
		known.column = String(got["column"])
		# a report's tag: where it came from and when; the crown's own records
		# (the "truth" column) and common knowledge ("") carry none
		if not known.column in ["", "truth"]:
			known.tag = Msg.make("intel.tag", {"source": got["source"], "date": Calendar.date_of_day(int(got["day"]))})
		if known.code == "stance":
			known.leads_to = RealmCards.page_of(repo, state, realm)
		out.append(known)
	return out

## 1234 -> "1,234", 45678 -> "45.7k", 1234567 -> "1.2M": a value that fits
## beside an icon; the tooltip carries the exact figure.
static func _short_num(v: float) -> String:
	if absf(v) >= 1000000.0:
		return "%.1fM" % (v / 1000000.0)
	if absf(v) >= 10000.0:
		return "%.1fk" % (v / 1000.0)
	# Grouped by thousands like every other whole figure.
	var n := roundi(v)
	var digits := str(absi(n))
	if digits.length() > 3:
		digits = digits.substr(0, digits.length() - 3) + "," + digits.substr(digits.length() - 3)
	return ("-" if n < 0 else "") + digits

## A manor's estate as "<focus>_<tier>": the manor_estates.csv row its
## industry and people choose, "" when there are no rows. The card carries it;
## CardArt (scripts/ui/) finds the painting (library B-).
static func estate_key(repo: DataRepository, state: GameState, cell: int) -> String:
	var row := MapObjects.estate_tier(repo, ManorFocus.focus_of(repo, state, cell),
		float(MapManors.people_of(repo, state, cell)))
	if row.is_empty():
		return ""
	return "%s_%s" % [row["focus_code"], row["tier"]]

## A manor's output a month, good by good, from its ManorEconomy line: most
## units first, ties by code — every good its chief work, its buildings and its
## town make.
static func production_rates(repo: DataRepository, line: Dictionary) -> Array[FactCard.Output]:
	var out: Array[FactCard.Output] = []
	var units: Dictionary = line.get("units", {})
	for good: String in units:
		var n := int(units[good])
		if n <= 0:
			continue
		var ge := repo.goods_economy_of(good)
		var made := FactCard.Output.new()
		made.good = good
		made.label = MapEconomy.good_label(repo, good)
		made.units = float(n)
		made.tag = good_tag(repo, good)
		made.gold = n * int(ge["price_gold"])
		made.pool = String(ge["pool"])
		out.append(made)
	out.sort_custom(__most_first)
	return out

## One DEMOLISH order per building standing or begun on a crown manor,
## checked: the slot row's cross buttons.
static func __pull_down_offers(repo: DataRepository, state: GameState, cell: int) -> Array[OrderOffer]:
	if state == null or not MapManors.is_crowns(repo, state, cell):
		return []
	var code := MapManors.code_of(repo, cell)
	var specs: Array[OrderOffer] = []
	var all: Array = ManorBuildings.buildings_of(state, cell)
	for w in ManorBuildings.works_of(state, cell):
		all.append(w.building)
	for b: String in all:
		var row: Dictionary = repo.manor_buildings.get(b, {})
		var refund := roundf(float(row.get("civil_cost", 0)) * repo.bal("manor_demolish_refund"))
		specs.append(OrderOffer.make("MANOR_DEMOLISH", {"manor": code, "building": b},
			Msg.make("card.order.demolish", {"building": b, "civil": int(refund)})))
	OrderOffer.check_all(specs, repo, state)
	return specs

## The orders the crown could give for a manor, each checked. Buy or seize what another house holds; sell or
## build on the crown's own. Seizing appears only while manor_seize_enabled.
static func manor_actions(repo: DataRepository, state: GameState, cell: int) -> Array[OrderOffer]:
	if state == null:
		return []
	var code := MapManors.code_of(repo, cell)
	var specs: Array[OrderOffer] = []
	if MapManors.is_crowns(repo, state, cell):
		specs.append(OrderOffer.make("MANOR_SELL", {"manor": code},
			Msg.make("card.order.sell", {"gold": roundi(MapManors.sell_price_of(repo, state, cell))})))
		# The chief goods the land allows, less the one it works,
		# ahead of the buildings: the choice the economy turns on.
		var working := ManorFocus.focus_of(repo, state, cell)
		for f: String in ManorFocus.focuses_for(repo, cell):
			if f == working:
				continue
			var row_f: Dictionary = repo.manor_focus[f]
			specs.append(OrderOffer.make("MANOR_FOCUS", {"manor": code, "focus": f},
				Msg.make("card.order.work", {"focus_upper": f, "gold": int(float(row_f["switch_cost_gold"]))})))
		# Tier by tier, and only what the manor's ground takes:
		# a quay is not offered inland. What still needs another building is
		# offered with the reason as its error.
		var codes: Array = repo.manor_buildings.keys()
		codes.sort_custom(func(a: String, b2: String) -> bool:
			var ta := int(float((repo.manor_buildings[a] as Dictionary).get("tier", 1)))
			var tb := int(float((repo.manor_buildings[b2] as Dictionary).get("tier", 1)))
			return a < b2 if ta == tb else ta < tb)
		for b: String in codes:
			if ManorBuildings.has_building(state, cell, b) or ManorBuildings.is_building(state, cell, b):
				continue
			if not ManorBuildings.building_land_ok(repo, state, cell, b):
				continue
			var row: Dictionary = repo.manor_buildings[b]
			# A building is paid for in CIVIL GOODS, not gold, so the
			# button says so; gold only hurries it (HURRY below).
			specs.append(OrderOffer.make("MANOR_BUILD", {"manor": code, "building": b},
				Msg.make("card.order.build", {"building_upper": b,
					"civil": int(float(row.get("civil_cost", 0))), "days": int(float(row.get("build_days", 0)))})))
		# One HURRY per work in progress: gold off the days still to run.
		var per_click := int(repo.bal("manor_rush_days_per_click"))
		var rush_gold := per_click * int(repo.bal("build_rush_gold_per_day"))
		for w in ManorBuildings.works_of(state, cell):
			var b_w := w.building
			var row_w: Dictionary = repo.manor_buildings.get(b_w, {})
			specs.append(OrderOffer.make("MANOR_RUSH",
				{"manor": code, "building": b_w, "days": per_click},
				Msg.make("card.order.hurry", {"building_upper": b_w, "gold": rush_gold})))
	else:
		# The button says which purse pays: your own for
		# the realm, the crown's treasury across the border.
		var how := MapManors.purchase_of(repo, state, cell)
		var key := "card.order.buy_treasury" if how.kind == "foreign" else "card.order.buy_purse"
		var price := roundi(MapManors.price_of(repo, state, cell))
		var buy := OrderOffer.make("MANOR_BUY", {"manor": code}, Msg.make(key, {"gold": price}))
		buy.short = Msg.make("card.order.buy_short", {"gold": price})
		specs.append(buy)
		if repo.bal("manor_seize_enabled") > 0.0:
			specs.append(OrderOffer.make("MANOR_SEIZE", {"manor": code},
				Msg.make("card.order.seize")))
	OrderOffer.check_all(specs, repo, state)
	return specs

## "12 — the crown 7, House Weighhouse 5": a province's manors by holder.
static func holdings_text(repo: DataRepository, state: GameState, province_code: String) -> Dictionary:
	var counts := MapManors.holdings_of_province(repo, state, province_code)
	var total := 0
	var parts: Array = []
	var houses: Array = counts.keys()
	houses.sort_custom(func(a: String, b: String) -> bool: return int(counts[a]) > int(counts[b]))
	for h: String in houses:
		total += int(counts[h])
		parts.append(Msg.make("card.holding", {"who": _holder(state, h), "count": int(counts[h])}))
	if total == 0:
		return Msg.make("card.none")
	if parts.size() == 1:   # "12 — the crown 12" would say the number twice
		return Msg.make("card.holdings_one", {"count": total, "who": _holder(state, String(houses[0]))})
	return Msg.make("card.holdings", {"count": total, "items": parts})


## A holder as words: the crown, a house, or no one.
static func _holder(state: GameState, h: String) -> Dictionary:
	if h == "":
		return Msg.make("card.no_one")
	return Msg.make("card.the_crown") if h == MapManors.crown(state) else Msg.make("card.house", {"house": h})


## A house's page (docs/design/ECONOMY_SYSTEM.md §9): who speaks for it, its
## regard of the crown and what makes it up, its purse as far as it is known
## (HouseContract.purse_known), its dues a month and what it owes, both exact;
## its men, exact (__say_men); what the crown owes it on its loans and,
## while one stands, the oldest one's term; then the newest entries of its log
## (__told), each a row named by its reason; its orders press, forgive, summon,
## send home, borrow and, while a loan stands, repay the oldest, each validated;
## for each of its people whom the king knows to stand in a faction, a row that says
## so and leads to the faction's page, and the order to buy them
## away where he can deal with it.
## null for a family with no record. With no report of the purse, no figure of
## it or of its change is on the card.
static func house_card(repo: DataRepository, state: GameState, family: String) -> FactCard:
	if not __has_record(repo, state, family):
		return null
	var book := HouseBook.of(state, family)
	var voice := MapManors.house_voice(repo, state, family)
	var month := RealmEconomy.purses(repo, state).houses[family]
	var known := HouseContract.purse_known(state, family)
	var title := Msg.make("card.house", {"house": family})
	var card := FactCard.new("house", family, title, repo.resolve_realm("player_realm"), family)
	card.house = family
	card.ask = Msg.make("card.ask.what_known", {"name": title})
	card.say("voice", Msg.person(voice) if voice != "" else Msg.make("card.no_voice"))
	card.say("regard", signed(HouseContract.regard(repo, state, family)))
	card.say("opinion", signed(MapManors.house_opinion(repo, state, family)))
	card.say("memory", signed(book.memory))
	card.say("purse", Msg.make(String(PURSE_BANDS[HouseContract.purse_band(repo, state, family)])) if known == null \
		else Msg.make("card.purse.report", {"figure": known.fact.told(),
			"change_signed": month.change, "date": Calendar.date_of_day(known.letter.day),
			"column": known.letter.column}))
	card.say("dues_month", Msg.make("card.gold", {"gold": MapRegiments.grouped(month.dues)}))
	card.say("owes_you", Msg.make("card.gold", {"gold": MapRegiments.grouped(book.unpaid)}))
	card.say("you_owe", Msg.make("card.gold", {"gold": MapRegiments.grouped(CrownLoans.owed_to(state, family))}))
	var loan := RealmCards.oldest_loan(state, family)
	if loan != null:
		card.say("due", Msg.make("card.loan_due", {"date": Calendar.date(loan.due_tick)}))
	for who: String in __people_of(state, family):
		for faction: String in FactionSystem.known_of(repo, state, who):
			card.say("party", Msg.make("card.house.party", {"character": who,
				"faction": DataRepository.authored(repo.factions[faction], "label")}), MapTarget.faction(faction))
	__say_men(card, repo, state, family)
	for entry in __told(repo, book.log):
		card.tell(Msg.make("house.reason.unknown") if entry.kind == HouseBook.PLOT else entry.reason,
			Msg.make(String(LOG_WORDS.get(entry.kind, "card.log.regard")), {
				"change_signed": int(entry.delta), "season": Calendar.season_name(entry.tick),
				"month": Calendar.MONTH_ORDINALS[Calendar.month_ordinal_in_season(entry.tick) - 1], "year": Calendar.year_of(entry.tick)}))
	card.actions = [
		OrderOffer.make("DUES_PRESS", {"house": family}, Msg.make("card.order.dues_press")),
		OrderOffer.make("DUES_FORGIVE", {"house": family}, Msg.make("card.order.dues_forgive")),
		OrderOffer.make("HOUSE_SUMMON", {"house": family}, Msg.make("card.order.summon")),
		OrderOffer.make("HOUSE_SEND_HOME", {"house": family}, Msg.make("card.order.send_home")),
		RealmCards.borrow_action(repo, state, family)]
	if loan != null:
		card.actions.append(RealmCards.repay_action(loan))
	for stands: Array in FactionOrders.of_house(repo, state, family):
		card.actions.append(FactionOrders.split_offer(repo, state, stands[0], stands[1]))
	OrderOffer.check_all(card.actions, repo, state)
	return card


static func __people_of(state: GameState, family: String) -> Array:
	var ids: Array = state.characters.keys().filter(func(who: String) -> bool:
		return (state.characters[who] as Character).family_name == family)
	ids.sort()
	return ids


## The kinds of log entry a month's settlement writes by itself, month after month.
const MONTHLY_KINDS := [HouseBook.PAY, HouseBook.DUES]


## The entries of a house's log its page lists: the newest house_card_max_log,
## newest first, a kind that comes every month (MONTHLY_KINDS) only by its
## newest, so routine never pushes out what the king did.
static func __told(repo: DataRepository, log: Array[Change.Entry]) -> Array[Change.Entry]:
	var out: Array[Change.Entry] = []
	var monthly := {}
	var most := int(repo.bal("house_card_max_log"))
	for i in range(log.size() - 1, -1, -1):
		if out.size() >= most:
			break
		var kind := log[i].kind
		if monthly.has(kind):
			continue
		if kind in MONTHLY_KINDS:
			monthly[kind] = true
		out.append(log[i])
	return out


## The words of a log entry's change, by its kind (HouseContract.log_line).
const LOG_WORDS := {HouseBook.MEMORY: "card.log.regard", HouseBook.DUES: "card.log.dues", HouseBook.PAY: "card.log.pay",
	HouseBook.LOAN: "card.log.loan", HouseBook.AID: "card.log.aid", HouseBook.PLOT: "card.log.plot_unknown",
	HouseBook.PLOT_FOUND: "card.log.plot"}


## A house's men on its page: its living land regiments and their men
## (HouseLevies.regiments_of), how many of them serve the king (summoned
## included), and the fewest free days any of them has left this year.
static func __say_men(card: FactCard, repo: DataRepository, state: GameState, family: String) -> void:
	var own := HouseLevies.regiments_of(repo, state, family)
	var men := 0
	var free := -1
	for code: String in own:
		men += ArmySystem.living_count(repo, state, code)
		var service := state.regiments[code].house_service
		var left := service.free_days if service.free_days >= 0 else int(repo.bal("house_free_days"))
		free = left if free < 0 else mini(free, left)
	card.say("men", Msg.make("card.men", {"men": MapRegiments.grouped(men), "n": own.size()}))
	card.say("serving", Msg.make("card.serving", {"n": HouseLevies.serving(repo, state, family).size()}))
	card.say("free_days", Msg.make("card.free_days", {"n": free}) if free >= 0 else Msg.make("card.none"))


## The words for a purse nobody has reported (HouseContract.purse_band).
const PURSE_BANDS := {"poor": "card.purse.poor", "sound": "card.purse.sound", "rich": "card.purse.rich"}


## Whether a family has a page: a house of the realm with a record.
static func __has_record(repo: DataRepository, state: GameState, family: String) -> bool:
	return state != null and state.houses.has(family) and family in HouseContract.houses(repo, state)


## The page of a family, for the value that names it; null for one without a page.
static func house_page(repo: DataRepository, state: GameState, family: String) -> MapTarget:
	return MapTarget.house(family) if __has_record(repo, state, family) else null


## "+10", "−6", or a plain "0".
static func signed(n: int) -> Variant:
	return Msg.make("card.signed", {"figure_signed": n}) if n != 0 else "0"
