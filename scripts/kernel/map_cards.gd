class_name MapCards
extends RefCounted
## The map's info cards: a town's, a province's and a manor's fields, stats,
## rates and the orders they offer, each a code or a message the panel words.
## Read only.

## --- Info cards (after Azgaar's burg editor) ------
## A card is structured, not lines: {title, subtitle, kingdom_code, initial,
## fields: [[label, value], ...], features: [feature keys], production:
## [{label, units, tag}], wealth, treasury, center: Vector2, known}. The
## detail column renders it with heraldry, a field grid, glyph rows, and a
## map preview around `center`.

## The tag a good is shown under: the first of its tags that has a glyph row
## (tag_<name> in resource_icons.csv), else "".
static func good_tag(repo: DataRepository, good_code: String) -> String:
	var g: Dictionary = repo.world_row("economy", "goods", good_code)
	for t: String in String(g.get("tags", "")).split("|", false):
		if repo.resource_icons.has("tag_" + t):
			return "tag_" + t
	return ""

## Goods produced by these burgs, summed by good, largest first.
static func production_of(repo: DataRepository, burg_codes: Array) -> Array:
	var units: Dictionary = {}
	var wanted: Dictionary = {}
	for b in burg_codes:
		wanted[String(b)] = true
	for row: Dictionary in repo.world_table("economy", "production").values():
		if not wanted.has(String(row["burg_code"])):
			continue
		var g := String(row["good_code"])
		units[g] = float(units.get(g, 0.0)) + float(row.get("units", 0))
	var out: Array = []
	for g: String in units:
		out.append({"good": g, "label": MapEconomy.good_label(repo, g),
			"units": float(units[g]), "tag": good_tag(repo, g)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["units"]) > float(b["units"]) \
			or (float(a["units"]) == float(b["units"]) and String(a["good"]) < String(b["good"])))
	return out

## A field whose value is a list joins its items with this; the card writes
## each on its own line (data/screens/ui/fact_card_sections.csv `list`).
const LIST_SEP := ", "

static func burg_card(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	var b: Dictionary = repo.burgs.get(code, {})
	if b.is_empty():
		return {}
	var prov: Dictionary = repo.provinces.get(String(b["province_code"]), {})
	var owner := MapOwnership.owner_of(repo, state, String(b["province_code"]))
	var kingdom: Dictionary = repo.kingdoms.get(owner, {})
	var econ: Dictionary = repo.world_row("economy", "burgs", code)
	var culture: Dictionary = repo.world_row("society", "cultures", String(b.get("culture_code", "")))
	var fields: Array = [
		["group", __town_word("map.town_group.", String(b.get("group", "")))],
		["type", __town_word("map.town_type.", String(b.get("type", "")))],
		["culture", String(culture.get("label", b.get("culture_code", "")))],
		["population", MapRegiments.grouped(int(float(b.get("population", 0))))],
	]
	var features: Array = []
	if String(b.get("is_port", "0")) == "1":
		features.append("port")
	for f: String in String(b.get("features", "")).split("|", false):
		features.append(f)
	var label := String(b["label"])
	var center := Vector2(float(b["x"]), float(b["y"]))
	var about := MapTarget.burg(code).on_map(repo)
	var known := Intel.level(repo, state, about)
	var card := {
		"kind": "burg", "code": code, "title": label,
		"subtitle": "%s, %s" % [String(prov.get("full_name", prov.get("label", ""))),
			String(kingdom.get("full_name", kingdom.get("label", "")))],
		"kingdom_code": owner, "initial": label.substr(0, 1),
		"fields": fields, "features": features,
		"production": production_of(repo, [code]),
		"wealth": float(econ.get("product", 0.0)), "treasury": float(econ.get("treasury", 0.0)),
		"center": center,
		"ask": Msg.make("card.ask.what_known", {"name": label}), "known": known,
	}
	if known != "full":
		card["production"] = []
		card["wealth"] = 0.0
		card["treasury"] = 0.0
		var true_pop := int(float(b.get("population", 0)))
		# The population is said ONCE, by the intel row (which carries its
		# source), not also as a plain field.
		for i in range(fields.size() - 1, -1, -1):
			if String(fields[i][0]) == "population":
				fields.remove_at(i)
		var facts: Array = [
			["town_people", Msg.make("card.field.people"), true_pop],
			["wealth", Msg.make("card.field.wealth"), Intel.wealth_tier(repo, state, String(b["province_code"]))],
			["stance", Msg.make("card.field.stance"), Intel.stance_of(repo, state, owner)]]
		card["intel"] = _intel_rows(repo, state, about, facts)
		card["realm_links"] = RealmCards.links(repo, state, owner)
	if state != null and TownStores.is_realm_town(repo, state, code):
		var held := TownStores.stock_of(state, code)
		var lines := state.supply_lines.keys().filter(func(k: String) -> bool:
			return String((state.supply_lines[k] as Dictionary)["town"]) == code)
		@warning_ignore("integer_division")
		var markup := int(repo.bal("supply_buy_markup_permille")) / 10
		# the whole, then only the purses that hold any (a "crown 0" says nothing)
		var owners: Array = []
		var parts: Array = []
		for p: String in ["crown", "lord", "house"]:
			if int(held[p]) > 0:
				owners.append(Msg.make("card.store." + p))
				parts.append(Msg.make("card.store.part", {"whose": Msg.make("card.store." + p), "amount": MapRegiments.grouped(int(held[p]))}))
		var whole := MapRegiments.grouped(int(held["crown"]) + int(held["lord"]) + int(held["house"]))
		var stored: Dictionary = Msg.make("card.store.whole", {"amount": whole}) if owners.is_empty() \
			else (Msg.make("card.store.whole_one", {"amount": whole, "whose": owners[0]}) if owners.size() == 1
				else Msg.make("card.store.whole_parts", {"amount": whole, "items": parts}))
		fields.append(["in_store", stored])
		fields.append(["buys_at", Msg.make("card.store.buys_at", {"pct": markup})])
		if not lines.is_empty():
			fields.append(["supply_lines", Msg.make("card.store.lines", {"count": lines.size()})])
		var draw := 0
		for month: SupplyRoad.Month in SupplyRoad.months(repo, state):
			if month.road.town == code:
				draw += month.need
		if draw > 0:
			var days := TownStores.days_of_stock(state, code, draw)
			fields.append(["stores_last", Msg.make("card.store.last", {"days": days})])
	# the house that holds the manor the town stands on, as that manor's card says
	var cell := int(MapEconomy.burg_cells(repo).get(code, -1))
	var holder := MapManors.owner_of(repo, state, cell) if MapManors.is_manor(repo, cell) \
		else MapManors.province_house(repo, state, String(b["province_code"]))
	fields.append(["held_by", _holder(state, holder)])
	var houses := {"held_by": holder}
	if known == "full":
		houses["controlled_by"] = MapManors.controller_of(repo, state, String(b["province_code"]))
		fields.append(["controlled_by", _holder(state, houses["controlled_by"])])
	card["links"] = house_links(repo, state, houses)
	if not card.has("actions"):
		card["actions"] = []
	(card["actions"] as Array).append(MapObjects.spy_send_action(repo, state, center))
	return card

## The player's own province in full; foreign land only by what is commonly
## known (name, kingdom, house, seat).
static func province_card(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	var prov: Dictionary = repo.provinces.get(code, {})
	if prov.is_empty():
		return {}
	var owner := MapOwnership.owner_of(repo, state, code)
	var kingdom: Dictionary = repo.kingdoms.get(owner, {})
	var label := String(prov["label"])
	var title := String(prov.get("full_name", ""))
	if title == "":
		title = label
	var center := Vector2(float(prov.get("center_x", 0.0)), float(prov.get("center_y", 0.0)))
	var about := MapTarget.province(code).on_map(repo)
	var known := Intel.level(repo, state, about)
	var card := {
		"kind": "province", "code": code, "title": title,
		"subtitle": String(kingdom.get("full_name", kingdom.get("label", ""))),
		"kingdom_code": owner, "initial": label.substr(0, 1),
		"fields": [["held_by", MapObjects.house_of(repo, code)],
			["seat", MapObjects.label_in(repo.burgs, String(prov.get("capital_burg", "")))],
			["weather", Weather.describe(repo, state, code)]],
		"features": [], "production": [], "wealth": 0.0, "treasury": 0.0,
		"actions": [MapObjects.spy_send_action(repo, state, center)],
		"center": center,
		"ask": Msg.make("card.ask.what_known", {"name": label}),
		"known": known,
	}
	var urban: Variant = WorldLedger.value_of(repo, state, "economy.provinces.%s.urban_population" % code)
	var rural: Variant = WorldLedger.value_of(repo, state, "economy.provinces.%s.rural_population" % code)
	card["links"] = house_links(repo, state, {"held_by": MapManors.province_house(repo, state, code)})
	if card["known"] != "full":
		var true_people := (int(urban) + int(rural)) if (urban != null and rural != null) \
			else int(float(prov.get("population", 0)))
		var facts: Array = [
			["people", Msg.make("card.field.people"), true_people],
			["wealth", Msg.make("card.field.wealth"), Intel.wealth_tier(repo, state, code)],
			["stance", Msg.make("card.field.stance"), Intel.stance_of(repo, state, owner)]]
		card["intel"] = _intel_rows(repo, state, about, facts)
		card["realm_links"] = RealmCards.links(repo, state, owner)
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
	var fields: Array = card["fields"]
	# Who holds the province's manors (MANOR_SYSTEM.md §4) — the crown's
	# own land is known in this detail; abroad it is not.
	fields.append(["manors", holdings_text(repo, state, code)])
	var controller := MapManors.controller_of(repo, state, code)
	fields.append(["controlled_by", _holder(state, controller)])
	(card["links"] as Dictionary).merge(house_links(repo, state, {"controlled_by": controller}))
	fields.append(["stance", Intel.stance_word(Intel.stance_of(repo, state, owner))])
	card["realm_links"] = RealmCards.links(repo, state, owner)
	if urban != null and rural != null:
		fields.append(["population", Msg.make("card.population_towns", {"people": MapRegiments.grouped(int(urban) + int(rural)), "in_towns": MapRegiments.grouped(int(urban))})])
	else:
		fields.append(["population", String(prov.get("population", "—"))])
	var scale := float(repo.map_info.get("distance_scale", "1"))
	fields.append(["area", "%s %s²" % [MapRegiments.grouped(roundi(float(prov.get("area", 0)) * scale * scale)),
		String(repo.map_info.get("distance_unit", "px"))]])
	var biome: Dictionary = repo.biomes.get(int(float(prov.get("biome_id", "0"))), {})
	if not biome.is_empty():
		fields.append(["terrain", DataRepository.authored(biome, "label")])
	fields.append(["towns", "%d%s" % [towns.size(), (": " + ", ".join(names)) if not names.is_empty() else ""]])
	var regs: Array[String] = []
	var army := ArmySystem.roster(repo, state)
	var army_codes := army.keys()
	army_codes.sort()
	for c: String in army_codes:
		if String(army[c].get("province_code", "")) == code:
			regs.append(String(army[c]["label"]))
	if not regs.is_empty():
		fields.append(["regiments", LIST_SEP.join(regs)])
	if state != null:   # the hazards in play there that the crown knows
		for id: String in Hazards.active_ids(state):
			if Hazards.known(repo, state, id) and Hazards.touches_province(repo, state, id, code):
				var h: Dictionary = state.hazards[id]
				var left := Hazards.months_left(state, id)
				var kind: Dictionary = Hazards.kind_of(repo, String(h["kind"]))
				fields.append(["hazard", Msg.make("card.hazard", {"hazard": h["label"],
					"hazard_kind": DataRepository.authored(kind, "label") if not kind.is_empty() else String(h["kind"]),
					"left": Msg.make("card.lasting") if left < 0 else Msg.make("card.months_left", {"n": left})})])
	if state != null:
		for i in range(state.territory_log.size() - 1, -1, -1):
			var t: Dictionary = state.territory_log[i]
			if String(t["province"]) == code:
				fields.append(["changed_hands", Msg.make("card.changed_hands_province", {"kingdom_from": String(t["from"]), "kingdom_to": String(t["to"]),
					"tick": int(t["tick"]), "reason": t["reason"]})])
				break
	var wealth := 0.0
	var treasury := 0.0
	for c in codes:
		var e: Dictionary = repo.world_row("economy", "burgs", String(c))
		wealth += float(e.get("product", 0.0))
		treasury += float(e.get("treasury", 0.0))
	card["production"] = production_of(repo, codes)
	card["wealth"] = wealth
	card["treasury"] = treasury
	return card

## The manor card (MANOR_SYSTEM.md §3): the same shape as province_card,
## plus `cell`, `buildings` and `actions` — the orders the crown could give
## for this manor, each with ActionSystem's own reason when it cannot, so
## the column's buttons say why they are dim. Full inside the crown's
## realm, basic abroad.
static func manor_card(repo: DataRepository, state: GameState, cell: int) -> Dictionary:
	if not MapManors.is_manor(repo, cell):
		return {}
	var province := MapManors.province_of(repo, cell, state)
	var prov: Dictionary = repo.provinces.get(province, {})
	var owner := MapOwnership.owner_of(repo, state, province)
	var kingdom: Dictionary = repo.kingdoms.get(owner, {})
	var label := MapManors.label_of(repo, cell)
	var house := MapManors.owner_of(repo, state, cell)
	var crowns := MapManors.is_crowns(repo, state, cell)
	var subtitle := String(prov.get("full_name", prov.get("label", "")))
	if not kingdom.is_empty():
		# A comma, which reads at a line's end or not (a dot left hanging
		# there, or starting the next line).
		subtitle += ", " + String(kingdom.get("label", ""))
	var manor_code := MapManors.code_of(repo, cell)
	var center := MapTerrain.cell_center(repo, repo.cells.get(cell, {"vertex_ids": PackedInt32Array()}))
	var about := MapTarget.manor(cell).on_map(repo)
	var known := Intel.level(repo, state, about)
	var card := {
		"kind": "manor", "code": manor_code, "cell": cell, "title": label,
		"subtitle": subtitle, "kingdom_code": owner, "initial": label.substr(0, 1),
		"fields": [["held_by", Msg.make("card.the_crown_cap") if crowns else (Msg.make("card.house", {"house": house}) if house != "" else Msg.make("card.no_one"))],
			["province", String(prov.get("label", province))]],
		"features": [], "production": [], "wealth": 0.0, "treasury": 0.0,
		"buildings": [], "idle": {}, "works": [], "slots": 0, "slot_actions": [], "actions": [],
		"center": center,
		"ask": Msg.make("card.ask.what_known", {"name": label}),
		"known": known,
	}
	var fields: Array = card["fields"]
	var burg := MapManors.burg_of(repo, cell)
	if burg != "":
		fields.append(["seat", MapObjects.label_in(repo.burgs, burg)])
	# The card's face: the estate's painting over the card,
	# and the manor's facts as icons — a short value beside each, the whole
	# of it in its tooltip. `fields` stays for tools and tests.
	var stats: Array = []
	card["stats"] = stats
	card["links"] = house_links(repo, state, {"manor_owner": house})
	card["rates"] = []
	card["estate"] = estate_key(repo, state, cell)
	var wx := Weather.of(repo, state, province, state.absolute_day()) if state != null else Weather.CLEAR
	stats.append(stat_row("weather_" + wx, Weather.label_of(repo, wx), Msg.make("card.tip.weather", {"what": Weather.describe_kind(repo, wx)})))
	stats.append(stat_row("manor_owner", Msg.make("card.the_crown_cap") if crowns else (house if house != "" else Msg.make("card.no_one")),
		Msg.make("card.tip.held_by", {"who": _holder(state, house)})))
	stats.append(stat_row("manor_province", String(prov.get("label", province)), Msg.make("card.tip.province", {"what": subtitle})))
	if burg != "":
		stats.append(stat_row("manor_seat", MapObjects.label_in(repo.burgs, burg),
			Msg.make("card.tip.seat", {"town": burg})))
	# One economy on the card: people, tax and yield are all
	# ManorEconomy's whole-number month, the same figures the tick settles
	# and the ECONOMY column sums.
	var line := ManorEconomy.line_of(repo, state, cell, state.tick)
	if card["known"] != "full":
		# Realm land carries its orders:
		# a general manor — the crown's own house holds it, or another
		# house's, either within a province the crown does not itself
		# control — offers manor_actions unconditionally, as a
		# crown-controlled manor's card does, each action's own error
		# saying when the purse, the border or (BUILD/FOCUS) the missing
		# control refuses it. Truly foreign land (known "basic") only
		# carries the one BUY order, and only when it touches the realm's
		# border at all, so a distant foreign manor does not carry a button
		# that can never fire.
		if state != null and (known == "general" or (not crowns \
				and String(MapManors.purchase_kind(repo, state, cell)["kind"]) == "foreign")):
			card["actions"] = manor_actions(repo, state, cell)
		stats.append(_manor_price_stat(repo, state, cell, crowns))
		var output_total := 0
		for g: String in (line["units"] as Dictionary):
			output_total += int((line["units"] as Dictionary)[g])
		# the chief good's units, named, as a spy's report measures them
		var made := SpySystem.chief_output(repo, state, cell, int(line["people"]), output_total)
		var facts: Array = [
			["people", Msg.make("card.field.people"), int(line["people"])],
			["tax", Msg.make("card.field.tax"), int(line["tax"])],
			["output", made["label"], int(made["units"])],
			["wealth", Msg.make("card.field.wealth"), Intel.wealth_tier(repo, state, province)],
			["stance", Msg.make("card.field.stance"), Intel.stance_of(repo, state, owner)]]
		card["intel"] = _intel_rows(repo, state, about, facts)
		card["realm_links"] = RealmCards.links(repo, state, owner)
		(card["actions"] as Array).append(MapObjects.spy_send_action(repo, state, center))
		return card
	var cell_row: Dictionary = repo.cells.get(cell, {})
	var biome: Dictionary = repo.biomes.get(int(cell_row.get("biome_id", -1)), {})
	var ground: Variant = DataRepository.authored(biome, "label")
	var terrain: Variant = ground
	for n: int in (cell_row.get("neighbor_ids", PackedInt32Array()) as PackedInt32Array):
		if MapTerrain.is_sea(repo.cells.get(n, {})):
			terrain = Msg.make("card.terrain_coast", {"terrain": ground})
			break
	if not Msg.is_blank(ground):
		fields.append(["terrain", terrain])
	fields.append(["land", "%d%%" % roundi(MapManors.land_value_of(repo, cell) * 100.0)])
	var scale := float(repo.map_info.get("distance_scale", "1"))
	fields.append(["area", "%d %s²" % [roundi(MapManors.area_of(repo, cell) * scale * scale),
		String(repo.map_info.get("distance_unit", "px"))]])
	var people := int(line["people"])
	var town := MapManors.burg_of(repo, cell)
	if town != "":
		fields.append(["people", Msg.make("card.people_town", {"people": people, "town": town})])
	else:
		fields.append(["people", str(people)])
	fields.append(["tax", Msg.make("card.gold_month", {"gold": int(line["tax"])})])
	# The chief good: what the manor works at, what it
	# ships of that good in a month, and how far a switch has settled in.
	var focus_code := ManorFocus.focus_of(repo, state, cell)
	var focus: Dictionary = repo.manor_focus.get(focus_code, {})
	if not focus.is_empty():
		var good := String(focus.get("good_code", ""))
		var ramp := ManorFocus.focus_ramp(repo, state, cell)
		var settling: Variant = Msg.make("card.settling", {"pct": roundi(ramp * 100.0)}) if ramp < 1.0 else ""
		fields.append(["chief_good", Msg.make("card.chief_good", {"focus": focus_code,
			"units": int((line["units"] as Dictionary).get(good, 0)),
			"good": good, "settling": settling})])
	else:
		fields.append(["chief_good", Msg.make("card.chief_good_none")])
	var tier := MapManors.burg_of(repo, cell) == ""
	if tier and not repo.manor_estates.is_empty():
		var est := MapObjects.estate_tier(repo, ManorFocus.focus_of(repo, state, cell), float(people))
		if not est.is_empty():
			# Its name says its size ("3 of 3" says nothing);
			# the field keeps the industry and the rank for tools and tooltips.
			var est_label: Variant = DataRepository.authored(est, "label")
			var size := Msg.make("card.estate_size", {"tier": int(float(est["tier"])), "of": MapObjects.estate_rows(repo, String(est["focus_code"])).size()})
			var industry := String(est["focus_code"])
			fields.append(["estate", Msg.make("card.estate", {"focus": industry, "size": size}) if Msg.is_blank(est_label) \
				else Msg.make("card.estate_named", {"estate_lower": est_label, "focus": industry, "size": size})])
			card["estate_size"] = size
			card["estate_label"] = est_label
	fields.append(["defence", str(roundi(ManorFocus.defence_of(repo, state, cell)))])
	var built: Array = ManorBuildings.buildings_of(state, cell)
	card["buildings"] = built
	# An idle building (its inputs went unpaid) says so and why: the slot row
	# reads `idle`, the field names it.
	var idle: Dictionary = {}
	var names: Array = []   # a message each
	for b: String in built:
		if ManorBuildings.is_idle(state, cell, b):
			idle[b] = IndustrySystem.idle_text(repo, state, cell, b)
			names.append(Msg.make("card.building_idle", {"building": b, "why": idle[b]}))
		else:
			names.append(Msg.make("card.building", {"building": b}))
	card["idle"] = idle
	# Works in progress: the slot row draws them dim with the days left; the
	# field names them too. Its artisans (the province's townsfolk under the
	# master of works) may be speeding it along, and the row says so.
	var works: Array = []
	var artisan_pct := roundi(float(ManorBuildings.work_speed_permille(repo, state, province) - 1000) / 10.0)
	var province_label := String(prov.get("label", province))
	for w: Dictionary in ManorBuildings.works_of(state, cell):
		var b := String(w["building"])
		var left := ManorBuildings.work_days_left(repo, state, cell, b)
		works.append({"building": b, "days_left": left,
			"progress": ManorBuildings.work_progress(state, cell, b), "artisan_pct": artisan_pct})
		names.append(Msg.make("card.work", {"building": b, "days": left,
			"artisans": Msg.make("card.artisans", {"province": province, "pct": artisan_pct}) if artisan_pct > 0 else ""}))
	card["works"] = works
	card["slots"] = ManorBuildings.slots_of(repo, cell)
	fields.append(["buildings", Msg.make("card.list", {"items": names}) if not names.is_empty() else Msg.make("card.none")])
	fields.append(["slots", Msg.make("card.slots_taken", {"used": ManorBuildings.slots_used(state, cell), "of": ManorBuildings.slots_of(repo, cell)})])
	fields.append(["value", Msg.make("card.gold", {"gold": roundi(MapManors.base_value_of(repo, state, cell))})])
	if crowns:
		fields.append(["sells_for", Msg.make("card.gold", {"gold": roundi(MapManors.sell_price_of(repo, state, cell))})])
	else:
		fields.append(["asking_price", Msg.make("card.gold", {"gold": roundi(MapManors.price_of(repo, state, cell))})])
	var land_pct := roundi(MapManors.land_value_of(repo, cell) * 100.0)
	var area := roundi(MapManors.area_of(repo, cell) * scale * scale)
	var unit := String(repo.map_info.get("distance_unit", "px"))
	if not Msg.is_blank(ground):
		stats.append(stat_row("manor_terrain", ground, Msg.make("card.tip.terrain", {"what": terrain})))
	stats.append(stat_row("manor_land", "%d%%" % land_pct,
		Msg.make("card.tip.land", {"pct": land_pct})))
	stats.append(stat_row("manor_area", "%d %s²" % [area, unit], Msg.make("card.tip.area", {"area": area, "unit": unit})))
	stats.append(stat_row("manor_people", _short_num(float(people)),
		Msg.make("card.tip.people_town", {"people": people}) if town != "" \
			else Msg.make("card.tip.people", {"people": people})))
	var tariff := int(line["tariff"])
	stats.append(month_row("manor_tax", int(line["tax"]), Msg.make("card.tip.tax", {"gold": int(line["tax"]),
		"tariff": Msg.make("card.tip.tariff", {"gold": tariff}) if tariff > 0 else ""})))
	stats.append(month_row("manor_strategic", int(line["strategic"]),
		Msg.make("card.tip.strategic", {"gold": int(line["strategic"])})))
	stats.append(month_row("manor_civil", int(line["civil"]),
		Msg.make("card.tip.civil", {"gold": int(line["civil"])})))
	var focus_now: Dictionary = repo.manor_focus.get(ManorFocus.focus_of(repo, state, cell), {})
	stats.append(stat_row("manor_focus", Msg.make("card.focus", {"focus": ManorFocus.focus_of(repo, state, cell)}) if not focus_now.is_empty() else Msg.make("card.focus_none"),
		Msg.make("card.tip.chief_good", {"what": _field_value(fields, "chief_good")})))
	var estate_value: Variant = _field_value(fields, "estate")
	if not Msg.is_blank(estate_value):
		var est_short: Variant = card.get("estate_label", "")
		if Msg.is_blank(est_short):
			est_short = card.get("estate_size", "")
		stats.append(stat_row("manor_estate", est_short, Msg.make("card.tip.estate", {"what": estate_value})))
	stats.append(stat_row("manor_defence", str(roundi(ManorFocus.defence_of(repo, state, cell))),
		Msg.make("card.tip.defence")))
	stats.append(stat_row("manor_slots", "%d/%d" % [ManorBuildings.slots_used(state, cell), ManorBuildings.slots_of(repo, cell)],
		Msg.make("card.tip.slots", {"slots": _field_value(fields, "slots"), "buildings": _field_value(fields, "buildings")})))
	stats.append(stat_row("manor_value", _short_num(MapManors.base_value_of(repo, state, cell)),
		Msg.make("card.tip.value", {"what": _field_value(fields, "value")})))
	stats.append(_manor_price_stat(repo, state, cell, crowns))
	# What it makes a month, good by good: the same line
	# the month's settlement reads.
	card["rates"] = production_rates(repo, line)
	if state != null:
		for i in range(state.manor_log.size() - 1, -1, -1):
			var t: Dictionary = state.manor_log[i]
			if int(t.get("cell", -1)) == cell and t.has("to"):
				fields.append(["changed_hands", Msg.make("card.changed_hands_crown", {"tick": int(t["tick"]), "reason": t["reason"]}) if String(t["to"]) == MapManors.crown(state) \
					else Msg.make("card.changed_hands_house", {"family": String(t["to"]), "tick": int(t["tick"]), "reason": t["reason"]})])
				break
	if burg != "":
		card["production"] = production_of(repo, [burg])
		var e: Dictionary = repo.world_row("economy", "burgs", burg)
		card["wealth"] = float(e.get("product", 0.0))
		card["treasury"] = float(e.get("treasury", 0.0))
	card["actions"] = manor_actions(repo, state, cell)
	(card["actions"] as Array).append(MapObjects.spy_send_action(repo, state, center))
	card["slot_actions"] = slot_actions(repo, state, cell)
	return card

## One fact of a manor card: an icon key (data/screens/ui/resource_icons.csv), a short
## value for beside it, and the whole of it for the tooltip.
## A card's fact; `tone` "warn" asks the card for its warning ink (CardWarn).
## `label` names the row where the icon table's label does not fit this card.
static func stat_row(key: String, text: Variant, tooltip: Variant, tone := "", label := "") -> Dictionary:
	var st := {"key": key, "text": text, "tooltip": tooltip}
	if tone != "":
		st["tone"] = tone
	if label != "":
		st["label"] = Msg.make("card.field." + label)
	return st

## A stat that counts whole units a month ("217/mo"); `bare` is its figure
## alone, for a section whose heading already says it is a month's.
static func month_row(key: String, amount: int, tooltip: Variant) -> Dictionary:
	var st := stat_row(key, Msg.make("card.per_month", {"count": amount}), tooltip)
	st["bare"] = str(amount)
	return st

## A town's kind from its pack code (map.town_group.<code>, map.town_type.<code>),
## a message; "" for a town the pack gives none.
static func __town_word(prefix: String, code: String) -> Variant:
	return Msg.make(prefix + code.to_lower()) if code != "" else ""

## The manor's price stat: what the crown could sell it
## for, or what its house is asking. Used by both the full card and the
## fogged one — the price is not one of the fogged figures (people/tax/
## wealth/treasury), and the BUY/SELL button's own label already states it
## exactly regardless of `known`, so the stat beside it always agrees.
static func _manor_price_stat(repo: DataRepository, state: GameState, cell: int, crowns: bool) -> Dictionary:
	if crowns:
		var sell := roundi(MapManors.sell_price_of(repo, state, cell))
		return stat_row("manor_price", _short_num(sell), Msg.make("card.tip.sells_for", {"gold": sell}))
	var ask := roundi(MapManors.price_of(repo, state, cell))
	return stat_row("manor_price", _short_num(ask), Msg.make("card.tip.asking", {"gold": ask}))

## The rows a fogged card shows: each fact through Intel,
## named by its key and tagged with where it came from.
static func _intel_rows(repo: DataRepository, state: GameState, about: MapTarget, facts: Array) -> Array:
	var rows: Array = []
	for f: Array in facts:  # [key, label, true value]
		var got := Intel.fact(repo, state, about, String(f[0]), f[2])
		# a report's tag: where it came from and when; the crown's own records
		# (the "truth" column) and common knowledge ("") carry none
		var tag: Variant = ""
		if not String(got["column"]) in ["", "truth"]:
			tag = Msg.make("intel.tag", {"source": got["source"], "date": Calendar.date_of_day(int(got["day"]))})
		rows.append({"key": String(f[0]), "label": f[1], "text": got["text"], "tag": tag,
			"column": String(got["column"])})
	return rows

## The value of a named row in a card's fields (a String or a message), or "".
static func _field_value(fields: Array, name: String) -> Variant:
	for f: Array in fields:
		if String(f[0]) == name:
			return f[1]
	return ""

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

## A manor's output a month, good by good, from its ManorEconomy line:
## [{good, label, units, gold, pool, tag}], most units first, ties
## by code — every good its chief work, its buildings and its town make.
static func production_rates(repo: DataRepository, line: Dictionary) -> Array:
	var out: Array = []
	var units: Dictionary = line.get("units", {})
	for good: String in units:
		var n := int(units[good])
		if n <= 0:
			continue
		var ge := repo.goods_economy_of(good)
		out.append({"good": good, "units": n,
			"label": MapEconomy.good_label(repo, good),
			"gold": n * int(ge["price_gold"]), "pool": String(ge["pool"]),
			"tag": good_tag(repo, good)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["good"]) < String(b["good"]) if int(a["units"]) == int(b["units"]) \
			else int(a["units"]) > int(b["units"]))
	return out

## One DEMOLISH order per building standing or begun on a crown manor,
## validated — the slot row's cross buttons. [{action_code, params,
## building, label, refund, error}].
static func slot_actions(repo: DataRepository, state: GameState, cell: int) -> Array:
	if state == null or not MapManors.is_crowns(repo, state, cell):
		return []
	var code := MapManors.code_of(repo, cell)
	var specs: Array = []
	var all: Array = ManorBuildings.buildings_of(state, cell)
	for w: Dictionary in ManorBuildings.works_of(state, cell):
		all.append(String(w["building"]))
	var actions := ActionSystem.new(repo)
	for b: String in all:
		var row: Dictionary = repo.manor_buildings.get(b, {})
		var refund := roundf(float(row.get("civil_cost", 0)) * repo.bal("manor_demolish_refund"))
		var spec := {"action_code": "MANOR_DEMOLISH", "params": {"manor": code, "building": b},
			"building": b, "refund": refund,
			"label": Msg.make("card.order.demolish", {"building": b, "civil": int(refund)})}
		spec["error"] = actions.validate(ActionRequest.make("MANOR_DEMOLISH", spec["params"]), state)
		specs.append(spec)
	return specs

## The orders the crown could give for a manor, each validated: [{action_code,
## label, params, error}]. Buy or seize what another house holds; sell or
## build on the crown's own. Seizing appears only while manor_seize_enabled.
static func manor_actions(repo: DataRepository, state: GameState, cell: int) -> Array:
	if state == null:
		return []
	var code := MapManors.code_of(repo, cell)
	var specs: Array = []
	if MapManors.is_crowns(repo, state, cell):
		specs.append({"action_code": "MANOR_SELL", "params": {"manor": code},
			"label": Msg.make("card.order.sell", {"gold": roundi(MapManors.sell_price_of(repo, state, cell))})})
		# The chief goods the land allows, less the one it works,
		# ahead of the buildings: the choice the economy turns on.
		var working := ManorFocus.focus_of(repo, state, cell)
		for f: String in ManorFocus.focuses_for(repo, cell):
			if f == working:
				continue
			var row_f: Dictionary = repo.manor_focus[f]
			specs.append({"action_code": "MANOR_FOCUS", "params": {"manor": code, "focus": f},
				"label": Msg.make("card.order.work", {"focus_upper": f, "gold": int(float(row_f["switch_cost_gold"]))})})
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
			specs.append({"action_code": "MANOR_BUILD", "params": {"manor": code, "building": b},
				"label": Msg.make("card.order.build", {"building_upper": b,
					"civil": int(float(row.get("civil_cost", 0))), "days": int(float(row.get("build_days", 0)))})})
		# One HURRY per work in progress: gold off the days still to run.
		var per_click := int(repo.bal("manor_rush_days_per_click"))
		var rush_gold := per_click * int(repo.bal("build_rush_gold_per_day"))
		for w: Dictionary in ManorBuildings.works_of(state, cell):
			var b_w := String(w["building"])
			var row_w: Dictionary = repo.manor_buildings.get(b_w, {})
			specs.append({"action_code": "MANOR_RUSH",
				"params": {"manor": code, "building": b_w, "days": per_click},
				"label": Msg.make("card.order.hurry", {"building_upper": b_w, "gold": rush_gold})})
	else:
		# The button says which purse pays: your own for
		# the realm, the crown's treasury across the border.
		var how := MapManors.purchase_kind(repo, state, cell)
		var key := "card.order.buy_treasury" if String(how["kind"]) == "foreign" else "card.order.buy_purse"
		specs.append({"action_code": "MANOR_BUY", "params": {"manor": code},
			"label": Msg.make(key, {"gold": roundi(MapManors.price_of(repo, state, cell))}),
			"short": Msg.make("card.order.buy_short", {"gold": roundi(MapManors.price_of(repo, state, cell))})})
		if repo.bal("manor_seize_enabled") > 0.0:
			specs.append({"action_code": "MANOR_SEIZE", "params": {"manor": code},
				"label": Msg.make("card.order.seize")})
	var actions := ActionSystem.new(repo)
	for spec: Dictionary in specs:
		spec["error"] = actions.validate(ActionRequest.make(String(spec["action_code"]), spec["params"]), state)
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
## its men, exact (__men_fields); what the crown owes it on its loans and,
## while one stands, the oldest one's term; then the newest entries of its log
## (__told), each a row named by its reason; its orders press, forgive, summon,
## send home, borrow and, while a loan stands, repay the oldest, each validated;
## for each of its people whom the king knows to stand in a faction, a row that says
## so and leads to the faction's page (`faction_links`), and the order to buy them
## away where he can deal with it.
## {} for a family with no record. With no report of the purse, no figure of
## it or of its change is on the card.
static func house_card(repo: DataRepository, state: GameState, family: String) -> Dictionary:
	if not __has_record(repo, state, family):
		return {}
	var h: Dictionary = state.houses[family]
	var voice := MapManors.house_voice(repo, state, family)
	var month: Dictionary = RealmEconomy.purses(repo, state)["houses"][family]
	var known := HouseContract.purse_known(repo, state, family)
	var purse := Msg.make(String(PURSE_BANDS[known["band"]])) if known.has("band") \
		else Msg.make("card.purse.report", {"figure": Intel.text_of(known["fact"]),
			"change_signed": int(month["change"]), "date": Calendar.date_of_day(int(known["day"])),
			"column": String(known["column"])})
	var fields: Array = [
		["voice", state.characters[voice].display_name if voice != "" else Msg.make("card.no_voice")],
		["regard", signed(HouseContract.regard(repo, state, family))],
		["opinion", signed(MapManors.house_opinion(repo, state, family))],
		["memory", signed(int(h["memory"]))],
		["purse", purse],
		["dues_month", Msg.make("card.gold", {"gold": MapRegiments.grouped(int(month["dues"]))})],
		["owes_you", Msg.make("card.gold", {"gold": MapRegiments.grouped(int(h["unpaid"]))})],
		["you_owe", Msg.make("card.gold", {"gold": MapRegiments.grouped(CrownLoans.owed_to(state, family))})],
	]
	var loan: Dictionary = RealmCards.oldest_loan(state, family)
	if not loan.is_empty():
		fields.append(["due", Msg.make("card.loan_due", {"date": Calendar.date(int(loan["due_tick"]))})])
	var pages: Array = []   # the faction each `party` row leads to, in the rows' order
	for who: String in __people_of(state, family):
		for faction: String in FactionSystem.known_of(repo, state, who):
			pages.append(faction)
			fields.append(["party", Msg.make("card.house.party", {"character": who,
				"faction": DataRepository.authored(repo.factions[faction], "label")})])
	fields.append_array(__men_fields(repo, state, family))
	for e: Dictionary in __told(repo, h["log"]):
		var tick := int(e["tick"])
		var reason: Variant = e["reason"]
		var words := String(LOG_WORDS.get(String(e["kind"]), "card.log.regard"))
		if String(e["kind"]) == "plot" and not bool(e.get("found", false)):
			reason = Msg.make("house.reason.unknown")
			words = "card.log.plot_unknown"
		fields.append([reason, Msg.make(words, {
			"change_signed": int(e["delta"]), "season": Calendar.season_name(tick),
			"month": Calendar.MONTH_ORDINALS[Calendar.month_ordinal_in_season(tick) - 1], "year": Calendar.year_of(tick)})])
	var actions: Array = [
		{"action_code": "DUES_PRESS", "params": {"house": family}, "label": Msg.make("card.order.dues_press")},
		{"action_code": "DUES_FORGIVE", "params": {"house": family}, "label": Msg.make("card.order.dues_forgive")},
		{"action_code": "HOUSE_SUMMON", "params": {"house": family}, "label": Msg.make("card.order.summon")},
		{"action_code": "HOUSE_SEND_HOME", "params": {"house": family}, "label": Msg.make("card.order.send_home")},
		RealmCards.borrow_action(repo, state, family)]
	if not loan.is_empty():
		actions.append(RealmCards.repay_action(loan))
	for stands: Array in FactionOrders.of_house(repo, state, family):
		actions.append(FactionOrders.split_offer(repo, state, stands[0], stands[1]))
	var system := ActionSystem.new(repo)
	for a: Dictionary in actions:
		a["error"] = system.validate(ActionRequest.make(String(a["action_code"]), a["params"]), state)
	var title := Msg.make("card.house", {"house": family})
	return {"kind": "house", "code": family, "title": title, "subtitle": "",
		"kingdom_code": repo.resolve_realm("player_realm"), "initial": family.substr(0, 1),
		"fields": fields, "faction_links": pages, "actions": actions, "known": "full",
		"ask": Msg.make("card.ask.what_known", {"name": title})}


## The ids of a family's people, sorted.
static func __people_of(state: GameState, family: String) -> Array:
	var ids: Array = state.characters.keys().filter(func(who: String) -> bool:
		return (state.characters[who] as Character).family_name == family)
	ids.sort()
	return ids


## The kinds of log entry a month's settlement writes by itself, month after month.
const MONTHLY_KINDS := ["pay", "dues"]


## The entries of a house's log its page lists: the newest house_card_max_log,
## newest first, a kind that comes every month (MONTHLY_KINDS) only by its
## newest, so routine never pushes out what the king did.
static func __told(repo: DataRepository, log: Array) -> Array:
	var out: Array = []
	var monthly := {}
	var most := int(repo.bal("house_card_max_log"))
	for i in range(log.size() - 1, -1, -1):
		if out.size() >= most:
			break
		var kind := String(log[i]["kind"])
		if monthly.has(kind):
			continue
		if kind in MONTHLY_KINDS:
			monthly[kind] = true
		out.append(log[i])
	return out


## The words of a log entry's change, by its kind (HouseContract.log_line).
const LOG_WORDS := {"memory": "card.log.regard", "dues": "card.log.dues", "pay": "card.log.pay",
	"loan": "card.log.loan", "aid": "card.log.aid", "plot": "card.log.plot"}


## A house's men on its page: its living land regiments and their men
## (HouseLevies.regiments_of), how many of them serve the king (summoned
## included), and the fewest free days any of them has left this year.
static func __men_fields(repo: DataRepository, state: GameState, family: String) -> Array:
	var own := HouseLevies.regiments_of(repo, state, family)
	var men := 0
	var free := -1
	for code: String in own:
		men += ArmySystem.living_count(repo, state, code)
		var left := int((state.regiments[code] as Dictionary).get("free_days", int(repo.bal("house_free_days"))))
		free = left if free < 0 else mini(free, left)
	return [
		["men", Msg.make("card.men", {"men": MapRegiments.grouped(men), "n": own.size()})],
		["serving", Msg.make("card.serving", {"n": HouseLevies.serving(repo, state, family).size()})],
		["free_days", Msg.make("card.free_days", {"n": free}) if free >= 0 else Msg.make("card.none")]]


## The words for a purse nobody has reported (HouseContract.purse_known's bands).
const PURSE_BANDS := {"poor": "card.purse.poor", "sound": "card.purse.sound", "rich": "card.purse.rich"}


## Whether a family has a page: a house of the realm with a record.
static func __has_record(repo: DataRepository, state: GameState, family: String) -> bool:
	return state != null and state.houses.has(family) and family in HouseContract.houses(repo, state)


## A card's `links`: of {field or stat code: family}, those whose family has a page.
static func house_links(repo: DataRepository, state: GameState, families: Dictionary) -> Dictionary:
	var out := {}
	for code: String in families:
		if __has_record(repo, state, families[code]):
			out[code] = families[code]
	return out


## "+10", "−6", or a plain "0".
static func signed(n: int) -> Variant:
	return Msg.make("card.signed", {"figure_signed": n}) if n != 0 else "0"
