class_name MapObjects
extends RefCounted
## The world map's interactive objects (spec 2026-09-08): what lies under a
## point, which town pins show at a given zoom, and the text on each info
## card. Pure functions over a DataRepository and the pack's index bitmaps —
## no Nodes, no RNG, no game state — so GUT can pin every rule headless.
## Coordinates are native map px; the view converts screen radii by its scale.

## min_burg_pop sentinel: only capitals get pins.
const CAPITALS_ONLY := -1

## LOD rule from balance.csv. view_scale = screen px per native map px.
static func min_burg_pop_for_scale(repo: DataRepository, view_scale: float) -> int:
	if view_scale >= repo.bal("map_lod_village_scale"):
		return 0
	if view_scale >= repo.bal("map_lod_town_scale"):
		return int(repo.bal("map_lod_town_pop"))
	return CAPITALS_ONLY

## Every land card — manor, province or burg — offers a spy to that point
## (fix round 1: its "error" is ActionSystem's own
## validation, exactly like the card's other actions, so a spy the treasury
## cannot afford shows disabled too — the kernel still decides, this only
## reads its answer).
static func _spy_send_action(repo: DataRepository, state: GameState, centre: Vector2) -> Dictionary:
	var spec := {"action_code": "SPY_SEND", "label": Msg.make("card.action.send_spy"),
		"params": {"x": centre.x, "y": centre.y}, "error": Msg.ok()}
	if state != null:
		spec["error"] = ActionSystem.new(repo).validate(
			ActionRequest.make("SPY_SEND", spec["params"] as Dictionary), state)
	return spec

static func burg_visible(b: Dictionary, min_pop: int) -> bool:
	if String(b.get("is_capital", "0")) == "1":
		return true
	if min_pop < 0:
		return false
	return int(float(b.get("population", "0"))) >= min_pop


## The estate a manor wears in the MANORS view (ONE
## drawing per manor, its house and its INDUSTRY's workplace together —
## the scattered houses-and-fields marks it replaced were vetoed).
## The rows of data/economy/manor_estates.csv for the manor's focus (the
## first industry's rows when its focus has none), and among them the
## last whose min_people the manor's ledger people reach: {} for no rows.
static func estate_tier(repo: DataRepository, focus_code: String, people: float) -> Dictionary:
	var rows := estate_rows(repo, focus_code)
	var out: Dictionary = {}
	for row: Dictionary in rows:
		if people >= float(row["min_people"]):
			out = row
	return out

## An industry's rows ascending by min_people; the first industry's when
## the code has none. Cached per repo.
static var _estate_rows_cache: Dictionary = {}


## Drop the per-repo estate rows (DataRepository.forget_derived).
static func forget() -> void:
	_estate_rows_cache.clear()

static func estate_rows(repo: DataRepository, focus_code: String) -> Array:
	var rkey := repo.get_instance_id()
	if not _estate_rows_cache.has(rkey):
		var by_focus: Dictionary = {}
		var order: Array = []
		for row: Dictionary in repo.manor_estates:
			var code := String(row["focus_code"])
			if not by_focus.has(code):
				by_focus[code] = []
				order.append(code)
			(by_focus[code] as Array).append(row)
		for code: String in by_focus:
			(by_focus[code] as Array).sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return float(a["min_people"]) < float(b["min_people"]))
		_estate_rows_cache[rkey] = {"by": by_focus, "first": String(order[0]) if not order.is_empty() else ""}
	var cache: Dictionary = _estate_rows_cache[rkey]
	var by: Dictionary = cache["by"]
	if by.has(focus_code):
		return by[focus_code]
	return by.get(String(cache["first"]), [])

## Tooltip text: the object's name ("" for land/water, which have no pin); a
## data label, or a message (a sighted host's name) the reader words.
static func label_of(repo: DataRepository, obj: Dictionary, state: GameState = null) -> Variant:
	match String(obj.get("kind", "")):
		"burg":
			return String(repo.burgs.get(obj["code"], {}).get("label", ""))
		"marker":
			return String(repo.markers.get(obj["code"], {}).get("label", ""))
		"route":
			return String(repo.routes.get(obj["code"], {}).get("label", ""))
		"river":
			return String(repo.rivers.get(obj["code"], {}).get("label", ""))
		"army":
			var code := String(obj["code"])
			if code.begins_with(Sighting.GHOST_CODE) and state != null:
				var g: Dictionary = state.sightings.get(code.trim_prefix(Sighting.GHOST_CODE), {})
				return "" if g.is_empty() else Sighting.label_of(repo, state, g)
			return String(Units.row(repo, code, state).get("label", ""))
		"manor":
			return MapManors.label_of(repo, int(obj.get("cell", -1)))
		"landmark":
			# its name; the hover adds its lines in words (landmark_lines are messages)
			return String(Elevation.landmark_at(repo, int(obj.get("cell", -1))).get("name", ""))
	return ""

## A kingdom's card text: {title, lines, ask} ({} for anything else) —
## the country card under the cursor (CountryPanel). The other kinds' cards
## are burg_card / province_card / manor_card / army_card.
static func describe(repo: DataRepository, obj: Dictionary,
		state: GameState = null) -> Dictionary:
	if String(obj.get("kind", "")) != "kingdom":
		return {}
	return _describe_kingdom(repo,
		_kingdom_by_state(repo, int(obj.get("state_id", -1))), state)

static func _kingdom_by_state(repo: DataRepository, sid: int) -> Dictionary:
	for row: Dictionary in repo.kingdoms.values():
		if int(row["state_id"]) == sid:
			return row
	return {}

static func _label(table: Dictionary, code: String) -> String:
	return String(table.get(code, {}).get("label", code))

## "where — holder", collapsed: no "Wickhampia — Wickhampia" when the
## holder's house wears the province's own name, no leading " — " when
## there is no province to name (an off-pack cell) but a holder still
## reads, and just the province when there is no holder at all.
static func landmark_where_line(where: String, holder: String) -> String:
	if holder == "":
		return where
	if where == "" or where == holder:
		return holder
	return "%s — %s" % [where, holder]

## A landmark's facts, one per line (spec 2026-09-19-map3d-heights §4):
## height · tier · biome; province — holder; the garrison's supply; the
## edge over the land round it and what it is worth in a fight.
static func landmark_lines(repo: DataRepository, state: GameState, cell: int) -> Array:
	var c: Dictionary = repo.cells[cell]
	var tier := Elevation.tier_of(repo, float(c["height"]))
	var biome := String((repo.biomes.get(int(c["biome_id"]), {}) as Dictionary).get("label", ""))
	var province := MapManors.province_of(repo, cell, state)
	var where := _label(repo.provinces, province) if province != "" else ""
	var holder := MapManors.owner_of(repo, state, cell)
	var mult := float(int(tier["supply_permille"])) / 1000.0
	var edge := Elevation.local_edge_m(repo, cell)
	@warning_ignore("integer_division")  # whole percent from per-mille
	var pct := (ArmySystem.height_factor(repo, absi(edge)) - 1000) / 10
	var out: Array = []   # a String or a message each; the panel words them
	out.append("%d m · %s · %s" % [Elevation.metres_of_cell(repo, cell), String(tier["tier"]).capitalize(), biome])
	out.append(landmark_where_line(where, holder))
	out.append(Msg.make("card.landmark.garrison", {"times": "%.1f" % mult, "tier": String(tier["tier"])}))
	if edge >= 0:
		out.append(Msg.make("card.landmark.above", {"metres": edge, "pct": pct}))
	else:
		out.append(Msg.make("card.landmark.below", {"metres": -edge, "pct": pct}))
	return out

## The kingdom overview lines (the pre-2026-09-08 card, unchanged in content):
## each a String or a message (Msg) the screen words.
static func kingdom_lines(repo: DataRepository, row: Dictionary,
		state: GameState = null) -> Array:
	var code := String(row["kingdom_code"])
	# Counted from who holds what NOW, not from the pack's starting map, so a
	# conquered province leaves one card and appears on the other's.
	var held := MapOwnership.provinces_of(repo, state, code)
	var province_count := held.size()
	var held_set: Dictionary = {}
	for pc in held:
		held_set[pc] = true
	var town_count := 0
	for b: Dictionary in repo.burgs.values():
		if held_set.has(String(b["province_code"])):
			town_count += 1
	var neighbors: Array[String] = []
	for n: String in String(row.get("neighbor_codes", "")).split("|", false):
		neighbors.append(_label(repo.kingdoms, n))
	var court: Array[String] = []
	for role: Dictionary in repo.roles:
		if String(role.get("kingdom", "")) == code:
			court.append(String(role["display_name"]))
	# A foreign kingdom's population is a word, not a figure (spec
	# §1) — but its provinces and towns stay exact: the map draws
	# every border and every town for all to see, so counting them leaks
	# nothing a spyglass would not (a deliberate deviation from the spec's
	# blanket "magnitude words" rule, per the task-5 controller ruling).
	var foreign := code != repo.resolve_realm("player_realm") and not Intel.dev_all
	var pop_text: Variant = Intel.magnitude(repo, int(float(row.get("population", 0)))) if foreign \
		else Intel.num(int(float(row.get("population", 0))))
	var lines: Array = [
		Msg.make("card.kingdom.capital", {"town": String(row.get("capital_burg", ""))}),
		Msg.make("card.kingdom.provinces", {"count": province_count}),
		Msg.make("card.kingdom.towns", {"count": town_count}),
		Msg.make("card.kingdom.population", {"people": pop_text}),
		Msg.make("card.kingdom.neighbors", {"items": neighbors}) if not neighbors.is_empty() else Msg.make("card.kingdom.no_neighbors"),
	]
	if foreign:
		lines.append(Msg.make("card.kingdom.stance", {"what": Intel.stance_word(Intel.stance_of(repo, code))}))
		if state != null:
			lines.append(Msg.make("card.kingdom.wealth", {"what": Intel.wealth_word(repo, Intel.kingdom_wealth_tier(repo, state, code))}))
	# the grievance the crown's foraging has stored there (spec 2026-10-10 §4)
	if state != null and int(state.grievance.get(code, 0)) > 0:
		lines.append(Msg.make("conduct.grievance_line", {"grievance": int(state.grievance[code])}))
	if not court.is_empty():
		lines.append(Msg.make("card.kingdom.court", {"items": court}))
	return lines

static func _describe_kingdom(repo: DataRepository, row: Dictionary,
		state: GameState = null) -> Dictionary:
	if row.is_empty():
		return {}
	var label := String(row["label"])
	return {"title": label, "lines": kingdom_lines(repo, row, state),
		"ask": Msg.make("card.ask.what_known", {"name": label})}

static func house_of(repo: DataRepository, province_code: String) -> String:
	return "House " + house_name_of(repo, province_code)

## The same house as a bare family name — what Character.family_name and
## GameState.manor_owner carry (MapManors).
static func house_name_of(repo: DataRepository, province_code: String) -> String:
	var bound := String(repo.house_bindings.get(province_code, ""))
	if bound != "":
		return bound
	var prov: Dictionary = repo.provinces.get(province_code, {})
	var cap: Dictionary = repo.burgs.get(String(prov.get("capital_burg", "")), {})
	return String(cap.get("label", prov.get("label", province_code)))

## Whether the player's realm holds the province NOW.
static func province_is_players(repo: DataRepository, state: GameState,
		province_code: String) -> bool:
	return MapOwnership.owner_of(repo, state, province_code) == repo.resolve_realm("player_realm")

## --- Info cards (user request 2026-09-09, after Azgaar's burg editor) ------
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
		out.append({"good": g, "label": _label(repo.world_table("economy", "goods"), g),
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
		["group", String(b.get("group", "")).replace("_", " ").capitalize()],
		["type", String(b.get("type", ""))],
		["culture", String(culture.get("label", b.get("culture_code", "")))],
		["population", grouped(int(float(b.get("population", 0))))],
	]
	var features: Array = []
	if String(b.get("is_port", "0")) == "1":
		features.append("port")
	for f: String in String(b.get("features", "")).split("|", false):
		features.append(f)
	var label := String(b["label"])
	var center := Vector2(float(b["x"]), float(b["y"]))
	var subj := MissiveLog.subject("burg", code, -1, center)
	var known := Intel.level(repo, state, subj)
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
		# source), not also as a plain field (final review M5).
		for i in range(fields.size() - 1, -1, -1):
			if String(fields[i][0]) == "population":
				fields.remove_at(i)
		var facts: Array = [
			["town_people", "People", true_pop],
			["wealth", "Wealth", Intel.wealth_tier(repo, state, String(b["province_code"]))],
			["stance", "Stance", Intel.stance_of(repo, owner)]]
		card["intel"] = _intel_rows(repo, state, subj, facts)
	if state != null and TownStores.is_realm_town(repo, state, code):
		var held := TownStores.stock_of(state, code)
		var lines := state.supply_lines.keys().filter(func(k: String) -> bool:
			return String((state.supply_lines[k] as Dictionary)["town"]) == code)
		@warning_ignore("integer_division")
		var markup := int(repo.bal("supply_buy_markup_permille")) / 10
		# the whole, then only the purses that hold any (a "crown 0" said nothing)
		var owners: Array = []
		var parts: Array = []
		for p: String in ["crown", "lord", "house"]:
			if int(held[p]) > 0:
				owners.append(Msg.make("card.store." + p))
				parts.append(Msg.make("card.store.part", {"whose": Msg.make("card.store." + p), "amount": grouped(int(held[p]))}))
		var whole := grouped(int(held["crown"]) + int(held["lord"]) + int(held["house"]))
		var stored: Dictionary = Msg.make("card.store.whole", {"amount": whole}) if owners.is_empty() \
			else (Msg.make("card.store.whole_one", {"amount": whole, "whose": owners[0]}) if owners.size() == 1
				else Msg.make("card.store.whole_parts", {"amount": whole, "items": parts}))
		fields.append(["in_store", stored])
		fields.append(["buys_at", Msg.make("card.store.buys_at", {"pct": markup})])
		if not lines.is_empty():
			fields.append(["supply_lines", Msg.make("card.store.lines", {"count": lines.size()})])
		var draw := 0
		for row: Dictionary in SupplySystem.plan(repo, state):
			if String(row["town"]) == code:
				draw += int(row["need"])
		if draw > 0:
			var days := TownStores.days_of_stock(state, code, draw)
			fields.append(["stores_last", Msg.make("card.store.last", {"days": days})])
	if not card.has("actions"):
		card["actions"] = []
	(card["actions"] as Array).append(_spy_send_action(repo, state, center))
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
	var subj := MissiveLog.subject("province", code, -1, center)
	var known := Intel.level(repo, state, subj)
	var card := {
		"kind": "province", "code": code, "title": title,
		"subtitle": String(kingdom.get("full_name", kingdom.get("label", ""))),
		"kingdom_code": owner, "initial": label.substr(0, 1),
		"fields": [["held_by", house_of(repo, code)],
			["seat", _label(repo.burgs, String(prov.get("capital_burg", "")))],
			["weather", Weather.describe(repo, state, code)]],
		"features": [], "production": [], "wealth": 0.0, "treasury": 0.0,
		"actions": [_spy_send_action(repo, state, center)],
		"center": center,
		"ask": Msg.make("card.ask.what_known", {"name": label}),
		"known": known,
	}
	var urban: Variant = WorldLedger.value_of(repo, state, "economy.provinces.%s.urban_population" % code)
	var rural: Variant = WorldLedger.value_of(repo, state, "economy.provinces.%s.rural_population" % code)
	if card["known"] != "full":
		var true_people := (int(urban) + int(rural)) if (urban != null and rural != null) \
			else int(float(prov.get("population", 0)))
		var facts: Array = [
			["people", "People", true_people],
			["wealth", "Wealth", Intel.wealth_tier(repo, state, code)],
			["stance", "Stance", Intel.stance_of(repo, owner)]]
		card["intel"] = _intel_rows(repo, state, subj, facts)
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
	fields.append(["controlled_by", Msg.make("card.the_crown") if controller == MapManors.crown(state)
		else (Msg.make("card.house", {"house": controller}) if controller != "" else Msg.make("card.no_one"))])
	if urban != null and rural != null:
		fields.append(["population", Msg.make("card.population_towns", {"people": grouped(int(urban) + int(rural)), "in_towns": grouped(int(urban))})])
	else:
		fields.append(["population", String(prov.get("population", "—"))])
	var scale := float(repo.map_info.get("distance_scale", "1"))
	fields.append(["area", "%s %s²" % [grouped(roundi(float(prov.get("area", 0)) * scale * scale)),
		String(repo.map_info.get("distance_unit", "px"))]])
	var biome: Dictionary = repo.biomes.get(int(float(prov.get("biome_id", "0"))), {})
	if not biome.is_empty():
		fields.append(["terrain", String(biome["label"])])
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
	if state != null:   # the hazards in play there that the crown knows (spec 2026-10-07-war-room-p2 ruling 7)
		for id: String in Hazards.active_ids(state):
			if Hazards.known(repo, state, id) and Hazards.touches_province(repo, state, id, code):
				var h: Dictionary = state.hazards[id]
				var left := Hazards.months_left(state, id)
				# the hazard's own label nests as it stands (a message once step 21e moves it)
				fields.append(["hazard", Msg.make("card.hazard", {"hazard": h["label"],
					"hazard_kind": String(Hazards.kind_of(repo, String(h["kind"])).get("label", h["kind"])),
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
	var subj := MissiveLog.subject("manor", manor_code, cell, center)
	var known := Intel.level(repo, state, subj)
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
		fields.append(["seat", _label(repo.burgs, burg)])
	# The card's face: the estate's painting over the card,
	# and the manor's facts as icons — a short value beside each, the whole
	# of it in its tooltip. `fields` stays for tools and tests.
	var stats: Array = []
	card["stats"] = stats
	card["rates"] = []
	card["estate"] = estate_key(repo, state, cell)
	var wx := Weather.of(repo, state, province, state.absolute_day()) if state != null else Weather.CLEAR
	stats.append(_stat("weather_" + wx, Weather.label_of(repo, wx), Msg.make("card.tip.weather", {"what": Weather.describe_kind(repo, wx)})))
	stats.append(_stat("manor_owner", Msg.make("card.the_crown_cap") if crowns else (house if house != "" else Msg.make("card.no_one")),
		Msg.make("card.tip.held_by", {"who": Msg.make("card.the_crown") if crowns else (Msg.make("card.house", {"house": house}) if house != "" else Msg.make("card.no_one"))})))
	stats.append(_stat("manor_province", String(prov.get("label", province)), Msg.make("card.tip.province", {"what": subtitle})))
	if burg != "":
		stats.append(_stat("manor_seat", _label(repo.burgs, burg),
			Msg.make("card.tip.seat", {"town": burg})))
	# One economy on the card: people, tax and yield are all
	# ManorEconomy's whole-number month, the same figures the tick settles
	# and the ECONOMY column sums.
	var line := ManorEconomy.line_of(repo, state, cell, state.tick)
	if card["known"] != "full":
		# The orders stand as they always did for realm land:
		# a general manor — the crown's own house holds it, or another
		# house's, either within a province the crown does not itself
		# control — offers manor_actions unconditionally, exactly as a
		# crown-controlled manor's card always has, each action's own error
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
		# the chief good's units, named, as a spy's report measures them (N1)
		var made := SpySystem.chief_output(repo, state, cell, int(line["people"]), output_total)
		var facts: Array = [
			["people", "People", int(line["people"])],
			["tax", "Tax", int(line["tax"])],
			["output", String(made["label"]), int(made["units"])],
			["wealth", "Wealth", Intel.wealth_tier(repo, state, province)],
			["stance", "Stance", Intel.stance_of(repo, owner)]]
		card["intel"] = _intel_rows(repo, state, subj, facts)
		(card["actions"] as Array).append(_spy_send_action(repo, state, center))
		return card
	var cell_row: Dictionary = repo.cells.get(cell, {})
	var biome: Dictionary = repo.biomes.get(int(cell_row.get("biome_id", -1)), {})
	var terrain := String(biome.get("label", ""))
	for n: int in (cell_row.get("neighbor_ids", PackedInt32Array()) as PackedInt32Array):
		if MapTerrain.is_sea(repo.cells.get(n, {})):
			terrain += " · coast"
			break
	if terrain != "":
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
	var focus_code := MapManors.focus_of(repo, state, cell)
	var focus: Dictionary = repo.manor_focus.get(focus_code, {})
	if not focus.is_empty():
		var good := String(focus.get("good_code", ""))
		var ramp := MapManors.focus_ramp(repo, state, cell)
		var settling: Variant = Msg.make("card.settling", {"pct": roundi(ramp * 100.0)}) if ramp < 1.0 else ""
		fields.append(["chief_good", Msg.make("card.chief_good", {"focus_label": String(focus.get("label", focus_code)),
			"units": int((line["units"] as Dictionary).get(good, 0)),
			"good_label": String(repo.world_row("economy", "goods", good).get("label", good)).to_lower(), "settling": settling})])
	else:
		fields.append(["chief_good", Msg.make("card.chief_good_none")])
	var tier := MapManors.burg_of(repo, cell) == ""
	if tier and not repo.manor_estates.is_empty():
		var est := estate_tier(repo, MapManors.focus_of(repo, state, cell), float(people))
		if not est.is_empty():
			var industry := String((repo.manor_focus.get(String(est["focus_code"]), {}) as Dictionary).get("label", est["focus_code"])).to_lower()
			# Its name says its size ("3 of 3" said nothing);
			# the field keeps the industry and the rank for tools and tooltips.
			var est_label := String(est.get("label", ""))
			var size := Msg.make("card.estate_size", {"tier": int(float(est["tier"])), "of": estate_rows(repo, String(est["focus_code"])).size()})
			fields.append(["estate", Msg.make("card.estate", {"industry": industry, "size": size}) if est_label == "" \
				else Msg.make("card.estate_named", {"estate_lower": est_label, "industry": industry, "size": size})])
			card["estate_size"] = size
			card["estate_label"] = est_label
	fields.append(["defence", str(roundi(MapManors.defence_of(repo, state, cell)))])
	var built: Array = MapManors.buildings_of(state, cell)
	card["buildings"] = built
	# An idle building (M5: its inputs went unpaid) says so and why: the slot
	# row reads `idle`, the field names it.
	var idle: Dictionary = {}
	var names: Array = []   # a building's label, or a message
	for b: String in built:
		var b_label := String((repo.manor_buildings.get(b, {}) as Dictionary).get("label", b))
		if MapManors.is_idle(state, cell, b):
			idle[b] = IndustrySystem.idle_text(repo, state, cell, b)
			names.append(Msg.make("card.building_idle", {"name": b_label, "why": idle[b]}))
		else:
			names.append(b_label)
	card["idle"] = idle
	# Works in progress: the slot row draws them dim with the
	# days left; the field names them too. Its artisans (M5, the province's
	# townsfolk under the master of works) may be speeding it along, and the
	# row says so.
	var works: Array = []
	var artisan_pct := roundi(float(MapManors.work_speed_permille(repo, state, province) - 1000) / 10.0)
	var province_label := String(prov.get("label", province))
	for w: Dictionary in MapManors.works_of(state, cell):
		var b := String(w["building"])
		var left := MapManors.work_days_left(repo, state, cell, b)
		var name := String((repo.manor_buildings.get(b, {}) as Dictionary).get("label", b))
		works.append({"building": b, "label": name, "days_left": left,
			"progress": MapManors.work_progress(state, cell, b), "artisan_pct": artisan_pct})
		names.append(Msg.make("card.work", {"name": name, "days": left,
			"artisans": Msg.make("card.artisans", {"province": province, "pct": artisan_pct}) if artisan_pct > 0 else ""}))
	card["works"] = works
	card["slots"] = MapManors.slots_of(repo, cell)
	fields.append(["buildings", Msg.make("card.list", {"items": names}) if not names.is_empty() else Msg.make("card.none")])
	fields.append(["slots", Msg.make("card.slots_taken", {"used": MapManors.slots_used(state, cell), "of": MapManors.slots_of(repo, cell)})])
	fields.append(["value", Msg.make("card.gold", {"gold": roundi(MapManors.base_value_of(repo, state, cell))})])
	if crowns:
		fields.append(["sells_for", Msg.make("card.gold", {"gold": roundi(MapManors.sell_price_of(repo, state, cell))})])
	else:
		fields.append(["asking_price", Msg.make("card.gold", {"gold": roundi(MapManors.price_of(repo, state, cell))})])
	var land_pct := roundi(MapManors.land_value_of(repo, cell) * 100.0)
	var area := roundi(MapManors.area_of(repo, cell) * scale * scale)
	var unit := String(repo.map_info.get("distance_unit", "px"))
	if terrain != "":
		stats.append(_stat("manor_terrain", terrain.split(" · ")[0], Msg.make("card.tip.terrain", {"what": terrain})))
	stats.append(_stat("manor_land", "%d%%" % land_pct,
		Msg.make("card.tip.land", {"pct": land_pct})))
	stats.append(_stat("manor_area", "%d %s²" % [area, unit], Msg.make("card.tip.area", {"area": area, "unit": unit})))
	stats.append(_stat("manor_people", _short_num(float(people)),
		Msg.make("card.tip.people_town", {"people": people}) if town != "" \
			else Msg.make("card.tip.people", {"people": people})))
	var tariff := int(line["tariff"])
	stats.append(_stat("manor_tax", "%d/mo" % int(line["tax"]), Msg.make("card.tip.tax", {"gold": int(line["tax"]),
		"tariff": Msg.make("card.tip.tariff", {"gold": tariff}) if tariff > 0 else ""})))
	stats.append(_stat("manor_strategic", "%d/mo" % int(line["strategic"]),
		Msg.make("card.tip.strategic", {"gold": int(line["strategic"])})))
	stats.append(_stat("manor_civil", "%d/mo" % int(line["civil"]),
		Msg.make("card.tip.civil", {"gold": int(line["civil"])})))
	var focus_now: Dictionary = repo.manor_focus.get(MapManors.focus_of(repo, state, cell), {})
	stats.append(_stat("manor_focus", String(focus_now.get("label", "none")),
		Msg.make("card.tip.chief_good", {"what": _field_value(fields, "chief_good")})))
	var estate_value: Variant = _field_value(fields, "estate")
	if not Msg.is_blank(estate_value):
		var est_short: Variant = String(card.get("estate_label", ""))
		if est_short == "":
			est_short = card.get("estate_size", "")
		stats.append(_stat("manor_estate", est_short, Msg.make("card.tip.estate", {"what": estate_value})))
	stats.append(_stat("manor_defence", str(roundi(MapManors.defence_of(repo, state, cell))),
		Msg.make("card.tip.defence")))
	stats.append(_stat("manor_slots", "%d/%d" % [MapManors.slots_used(state, cell), MapManors.slots_of(repo, cell)],
		Msg.make("card.tip.slots", {"slots": _field_value(fields, "slots"), "buildings": _field_value(fields, "buildings")})))
	stats.append(_stat("manor_value", _short_num(MapManors.base_value_of(repo, state, cell)),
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
	(card["actions"] as Array).append(_spy_send_action(repo, state, center))
	card["slot_actions"] = slot_actions(repo, state, cell)
	return card

## One fact of a manor card: an icon key (data/screens/ui/resource_icons.csv), a short
## value for beside it, and the whole of it for the tooltip.
## A card's fact; `tone` "warn" asks the card for its warning ink (CardWarn).
## `label` names the row where the icon table's label does not fit this card.
static func _stat(key: String, text: Variant, tooltip: Variant, tone := "", label := "") -> Dictionary:
	var st := {"key": key, "text": text, "tooltip": tooltip}
	if tone != "":
		st["tone"] = tone
	if label != "":
		st["label"] = Msg.make("card.field." + label)
	return st

## The manor's price stat: what the crown could sell it
## for, or what its house is asking. Used by both the full card and the
## fogged one — the price is not one of the fogged figures (people/tax/
## wealth/treasury), and the BUY/SELL button's own label already states it
## exactly regardless of `known`, so the stat beside it always agrees.
static func _manor_price_stat(repo: DataRepository, state: GameState, cell: int, crowns: bool) -> Dictionary:
	if crowns:
		var sell := roundi(MapManors.sell_price_of(repo, state, cell))
		return _stat("manor_price", _short_num(sell), Msg.make("card.tip.sells_for", {"gold": sell}))
	var ask := roundi(MapManors.price_of(repo, state, cell))
	return _stat("manor_price", _short_num(ask), Msg.make("card.tip.asking", {"gold": ask}))

## The rows a fogged card shows (spec 2026-09-28): each fact through Intel,
## tagged with where it came from.
static func _intel_rows(repo: DataRepository, state: GameState, subj: Dictionary, facts: Array) -> Array:
	var rows: Array = []
	for f: Array in facts:  # [key, label, true value]
		var got := Intel.fact(repo, state, subj, String(f[0]), f[2])
		# a report's tag: where it came from and when; the crown's own records
		# (the "truth" column) and common knowledge ("") carry none
		var tag: Variant = ""
		if not String(got["column"]) in ["", "truth"]:
			tag = Msg.make("intel.tag", {"source": got["source"], "date": CourierCard.date_of(int(got["day"]))})
		rows.append({"label": String(f[1]), "text": got["text"], "tag": tag,
			"column": String(got["column"])})
	return rows

## The value of a named row in a card's fields (a String or a message), or "".
static func _field_value(fields: Array, name: String) -> Variant:
	for f: Array in fields:
		if String(f[0]) == name:
			return f[1]
	return ""

## 1234 -> "1234", 45678 -> "45.7k", 1234567 -> "1.2M": a value that fits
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
	var row := estate_tier(repo, MapManors.focus_of(repo, state, cell),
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
			"label": String(repo.world_row("economy", "goods", good).get("label", good)),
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
	var all: Array = MapManors.buildings_of(state, cell)
	for w: Dictionary in MapManors.works_of(state, cell):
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
		var working := MapManors.focus_of(repo, state, cell)
		for f: String in MapManors.focuses_for(repo, cell):
			if f == working:
				continue
			var row_f: Dictionary = repo.manor_focus[f]
			specs.append({"action_code": "MANOR_FOCUS", "params": {"manor": code, "focus": f},
				"label": Msg.make("card.order.work", {"what": String(row_f["label"]).to_upper(), "gold": int(float(row_f["switch_cost_gold"]))})})
		# Tier by tier, and only what the manor's ground takes:
		# a quay is not offered inland. What still needs another building is
		# offered with the reason as its error.
		var codes: Array = repo.manor_buildings.keys()
		codes.sort_custom(func(a: String, b2: String) -> bool:
			var ta := int(float((repo.manor_buildings[a] as Dictionary).get("tier", 1)))
			var tb := int(float((repo.manor_buildings[b2] as Dictionary).get("tier", 1)))
			return a < b2 if ta == tb else ta < tb)
		for b: String in codes:
			if MapManors.has_building(state, cell, b) or MapManors.is_building(state, cell, b):
				continue
			if not MapManors.building_land_ok(repo, state, cell, b):
				continue
			var row: Dictionary = repo.manor_buildings[b]
			# A building is paid for in CIVIL GOODS, not gold (spec §5), so
			# the button says so; gold only hurries it (HURRY below).
			specs.append({"action_code": "MANOR_BUILD", "params": {"manor": code, "building": b},
				"label": Msg.make("card.order.build", {"what": String(row["label"]).to_upper(),
					"civil": int(float(row.get("civil_cost", 0))), "days": int(float(row.get("build_days", 0)))})})
		# One HURRY per work in progress: gold off the days still to run.
		var per_click := int(repo.bal("manor_rush_days_per_click"))
		var rush_gold := per_click * int(repo.bal("build_rush_gold_per_day"))
		for w: Dictionary in MapManors.works_of(state, cell):
			var b_w := String(w["building"])
			var row_w: Dictionary = repo.manor_buildings.get(b_w, {})
			specs.append({"action_code": "MANOR_RUSH",
				"params": {"manor": code, "building": b_w, "days": per_click},
				"label": Msg.make("card.order.hurry", {"what": String(row_w.get("label", b_w)).to_upper(), "gold": rush_gold})})
	else:
		# The button says which purse pays: your own for
		# the realm, the crown's treasury across the border.
		var how := MapManors.purchase_kind(repo, state, cell)
		var key := "card.order.buy_treasury" if String(how["kind"]) == "foreign" else "card.order.buy_purse"
		specs.append({"action_code": "MANOR_BUY", "params": {"manor": code},
			"label": Msg.make(key, {"gold": roundi(MapManors.price_of(repo, state, cell))})})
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
	if parts.size() == 1:   # "12 — the crown 12" said the number twice
		return Msg.make("card.holdings_one", {"count": total, "who": _holder(state, String(houses[0]))})
	return Msg.make("card.holdings", {"count": total, "items": parts})


## A manor's holder as words: the crown, or a house.
static func _holder(state: GameState, h: String) -> Dictionary:
	return Msg.make("card.the_crown") if h == MapManors.crown(state) else Msg.make("card.house", {"house": h})

## --- Regiments (user request 2026-09-10) -------------------------------
## The military layer draws the realm's own regiments where the pack puts
## them. The counts per arm live in data/maps/<id>/military/regiments.csv;
## these read them so the map and the MILITARY panel agree on every number.

## Every unit of a kingdom (ArmySystem.roster), in code order.
static func regiments_of(repo: DataRepository, kingdom_code: String, state: GameState = null) -> Array:
	var out: Array = []
	var all := ArmySystem.roster(repo, state)
	var codes := all.keys()
	codes.sort()
	for c: String in codes:
		if String(all[c]["kingdom_code"]) == kingdom_code:
			out.append(all[c])
	return out

## Compatibility name: a regiment's size is persons, never equipment elements.
static func regiment_size(repo: DataRepository, regiment: Dictionary) -> float:
	return float(regiment_personnel(repo, regiment))


static func regiment_equipment_count(repo: DataRepository, regiment: Dictionary) -> int:
	var total := 0
	for arm: String in repo.world_table("military", "unit_types"):
		total += int(float(regiment.get(arm, 0)))
	return total


static func regiment_personnel(repo: DataRepository, regiment: Dictionary) -> int:
	return MilitaryRoster.personnel_capacity(repo, regiment)


## The arm a regiment is mostly made of — what its map marker wears. Ties go
## to the earlier arm in unit_types, so the choice is data-ordered.
static func regiment_arm(repo: DataRepository, regiment: Dictionary) -> String:
	var assigned := String(regiment.get("organization_arm", ""))
	if repo.world_table("military", "unit_types").has(assigned):
		return assigned
	var best := ""
	var most := -1.0
	for unit: String in repo.world_table("military", "unit_types"):
		var n := float(regiment.get(unit, 0))
		if n > most:
			most = n
			best = unit
	return best

## The painted piece a regiment is drawn with, whose painting heads its card
## (data/screens/map3d/army_art.csv): the fleet for a naval regiment, the
## royal piece for the crown's household (the roster's `is_royal`), else its
## chief arm.
static func army_piece(repo: DataRepository, regiment: Dictionary) -> String:
	if String(regiment.get("is_naval", "0")) == "1":
		return "fleet"
	if String(regiment.get("is_royal", "0")) == "1":
		return "royal"
	return regiment_arm(repo, regiment)

## A whole number with its thousands grouped: 1240 → "1,240", -5000 → "-5,000".
static func grouped(n: int) -> String:
	var digits := str(absi(n))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.substr(digits.length() - 3) + out
		digits = digits.substr(0, digits.length() - 3)
	return ("-" if n < 0 else "") + digits + out

## A regiment's fact card ("军队的 card info 还是 2D 彩绘风格"):
## its piece's painting over the card, and its facts as icons — each arm it
## musters, the whole host under arms, and where it is quartered, and, for
## the player's own regiment with a state, its terrain, morale, wounded,
## supplies, training and strength (ArmySystem).
static func army_card(repo: DataRepository, code: String, state: GameState = null) -> Dictionary:
	# a ghost's piece (spec 2026-10-10-player-sight-and-ghosts): what the crown knows
	if code.begins_with(Sighting.GHOST_CODE):
		return Sighting.ghost_card(repo, state, code.trim_prefix(Sighting.GHOST_CODE))
	var r: Dictionary = Units.row(repo, code, state)
	if r.is_empty():
		return {}
	var label := String(r["label"])
	var kingdom := String(r["kingdom_code"])
	var naval := String(r.get("is_naval", "0")) == "1"
	var province := ArmySystem.province_of(repo, state, r)
	var total := ArmySystem.headcount(repo, r)
	var piece := army_piece(repo, r)
	var stats: Array = []
	# Only a regiment Intel.level calls "full" — the player's own for now,
	# and (once dev mode is wired to Intel.dev_all, task 7) any regiment
	# under dev mode — gets its arms told apart at a glance; everything else
	# reads the honest headcount word instead, everywhere the total would
	# otherwise show, not just the per-arm muster below.
	var reg_known := Intel.level(repo, state, {"kind": "regiment", "code": code})
	var pending_report := BattlePresentation.awaits_report(repo, state, code)
	if pending_report: reg_known = "general"
	var total_text: Variant = Msg.make("card.army.awaiting_report") if pending_report else str(total) if reg_known == "full" else Intel.magnitude(repo, total)
	if reg_known == "full":
		# one row an arm, when there is more than one (one arm is the title's
		# and the painting's, and its men the Under arms row: critic 2026-11-27)
		var arms := 0
		for unit: String in repo.world_table("military", "unit_types"):
			if int(float(r.get(unit, 0))) > 0:
				arms += 1
		for unit: String in repo.world_table("military", "unit_types"):
			var n := int(float(r.get(unit, 0)))
			if n <= 0 or arms < 2:
				continue
			var unit_label := String((repo.resource_icons.get(unit, {}) as Dictionary).get("label", unit.capitalize()))
			stats.append(_stat(unit, grouped(n), Msg.make("card.tip.named", {"name": unit_label, "value": grouped(n)})))
	else:
		stats.append(_stat("army_total", total_text, Msg.make("card.tip.headcount", {"value": total_text}), "", "headcount"))
	# Only a viewer who knows the regiment "full" reads its state (a foe's
	# state exists, and is the fog's to keep: the exact men, the morale, the
	# stores and the rest stay behind the words).
	var st := Units.record_or_start(repo, state, code) if state != null and reg_known == "full" else {}
	# the dead and the deserted are no longer under arms (the pack's headcount
	# is immutable; ArmySystem.fit_heads' own count of them)
	var under := ArmySystem.living_count(repo, state, code)
	if st.is_empty():
		stats.append(_stat("army", total_text, Msg.make("card.tip.under_arms", {"value": total_text}), "", "under_arms"))
	else:
		var wounded := ArmySystem.wounded_count(repo, state, code)
		stats.append(_stat("army", grouped(under) if wounded == 0 else Msg.make("card.army.wounded_short", {"men": grouped(under), "wounded": grouped(wounded)}),
			Msg.make("card.tip.under_arms_wounded", {"men": grouped(under), "wounded": grouped(wounded)}), "", "under_arms"))
	var fields: Array = [["under_arms", str(under) if reg_known == "full" and not st.is_empty() else total_text]]
	if province != "":
		var where := _label(repo.provinces, province)
		stats.append(_stat("manor_province", where, Msg.make("card.tip.quartered_in", {"province": province}), "", "quartered_in"))
		fields.append(["quartered_in", where])
	# the crown's own regiment's standing order for a fight ("Stance" is the
	# realms' diplomatic word, so this is the BATTLE stance)
	var stance: Variant = BattleSystem.stance_words(repo, state, code) if reg_known == "full" else ""
	if not Msg.is_blank(stance):
		fields.append(["battle_stance", stance])
	# a foe: when the crown saw it, or what last told of it (Sighting)
	var sighted: Variant = Sighting.card_line(repo, state, code)
	if not Msg.is_blank(sighted):
		fields.append(["sighted", sighted])
	if not st.is_empty():
		# The ground, the height and the supply tier are the ground the
		# regiment is on NOW, not the one the pack quartered it on: a column
		# three days down the road fights on what it has reached.
		var ground: Variant = ArmySystem.terrain_label(repo, r, state)
		stats.append(_stat("army_terrain", ground, Msg.make("card.tip.quartered_on", {"ground_lower": ground})))
		var metres := ArmySystem.elevation_of(repo, r, state)
		var tier := ArmySystem.height_tier(repo, r, state)
		var mult := float(int(tier["supply_permille"])) / 1000.0
		@warning_ignore("integer_division")  # whole percent from per-mille
		# the metres alone; the supply multiplier is the tooltip's (AR-4: no ×1.0 on the card)
		stats.append(_stat("army_height", "%s m" % grouped(metres),
			Msg.make("card.tip.height", {
				"metres": metres, "tier": String(tier["tier"]), "times": "%.1f" % mult,
				"pct": int(repo.bal("army_height_bonus_permille_per_100m")) / 10,
				"cap": int(repo.bal("army_height_bonus_cap_permille")) / 10})))
		var use := ArmySystem.supply_use(repo, r, state)
		if state != null and state.regiments.has(code) and not naval:
			var line := SupplySystem.line_of(repo, state, code)
			var from := String(line["town"]) if repo.burgs.has(String(line["town"])) else ""
			var refill: Variant = SupplyLines.refill_words(repo, state, code)
			var ln := SupplyLines.line(state, code)
			var text: Variant = Msg.make("card.supply.own")
			var tone := ""   # "warn": the card writes it in CardWarn (a broken or cut line)
			var tip: Variant = Msg.make("card.supply.none_tip") if Msg.is_blank(refill) \
				else Msg.make("card.supply.none_tip_refill", {"refill": refill})
			match String(line["state"]):
				SupplyLines.ORDERED:
					text = Msg.make("card.supply.ordered")
					tip = Msg.make("card.supply.ordered_tip", {"town": from})
				SupplyLines.RIDING:
					var days := maxi(int(ln["ready_day"]) - state.absolute_day(), 0)
					text = Msg.make("card.supply.riding", {"n": days})
					tip = Msg.make("card.supply.riding_tip", {"town": from, "n": days})
				SupplyLines.FLOWING:
					var fee := SupplyLines.gold_words(SupplyLines.day_fee_milli(repo, state, code, String(line["town"]),
						int(line["rate"]), int(line["length_km"])))
					@warning_ignore("integer_division")
					var lost := int(line["loss_permille"]) / 10
					text = Msg.make("card.supply.from", {"town": from})   # the rate and the fee are the tooltip's (AR-4: no 1.0× on the card)
					tip = Msg.make("card.supply.flowing_tip", {
						"town": from, "times": "%.1f" % (float(int(line["rate"])) / 1000.0), "fee": fee, "km": int(line["length_km"]), "lost": lost})
				SupplyLines.FRONT:
					# broken: its town now lies ahead of the column (ruling 20 kept daily)
					var broken := SupplyLines.words(repo, "front_card", {}, "label")
					text = broken if broken != "" else Msg.make("card.supply.broken")
					tip = SupplyLines.front_words(repo, state, code)
					tone = "warn"
				SupplyLines.CUT:
					text = Msg.make("card.supply.cut")
					tone = "warn"
					tip = Msg.make("card.supply.cut_tip", {"town": from, "kingdom": String(ln["cut_by"])})
			stats.append(_stat("army_supply_line", text, tip, tone))
		if naval:
			stats.append(_stat("army_morale", "%d of 100" % int(st["morale"]), Msg.make("card.tip.morale", {"morale": int(st["morale"])})))
		else:
			# the stores' band (data/army/army_morale_bands.csv) is what morale is heading by
			var band := ArmySystem.morale_band(repo, ArmySystem.supply_score(repo, int(st["supplies"]), use))
			stats.append(_stat("army_morale", "%d of 100" % int(st["morale"]),
				Msg.make("army.card.morale_tip", {"morale": int(st["morale"]), "band": band})))
		var back := ArmySystem.wound_recovery(repo, ArmySystem.wounded_count(repo, state, code))
		if ArmySystem.wounded_count(repo, state, code) > 0:   # nothing to say while all are fit
			stats.append(_stat("army_wounded", Msg.make("card.army.a_month", {"count": grouped(back)}),
				Msg.make("card.tip.wound_return", {"count": back})))
		var in_hand := mini(ArmySystem.days_in_hand(int(st["supplies"]), use), 999)
		var carry := ArmySystem.carry_of(repo, st)
		var held := grouped(int(st["supplies"]))
		var living: Variant = ""
		for row: Dictionary in WarFolio.conduct_rows(repo, state, code):
			fields.append([row["label"], row["text"]])
			if Msg.is_message(row["text"]) and Msg.is_ok(living):
				living = row["text"]
		# how long they last, in days; the store itself is the tooltip's (AR-4: no "(≈ 20 days)")
		var supplies_tip := {"held": held, "in_hand": in_hand, "carry": carry, "low": int(repo.bal("army_supply_low_days"))}
		if String(st.get("forage", "")) != "" and not Msg.is_ok(living):
			supplies_tip["living"] = living
		stats.append(_stat("army_supply", Msg.make("card.army.in_hand", {"n": in_hand}),
			Msg.make("army.card.supplies_tip_living" if supplies_tip.has("living") else "army.card.supplies_tip", supplies_tip)))
		var drill := ArmySystem.training_grade(repo, int(st["training"]))
		stats.append(_stat("army_training", drill, Msg.make("card.tip.training", {"what": drill})))
		var might := ArmySystem.strength_grade(repo, state, code)
		stats.append(_stat("army_strength", might, Msg.make("card.tip.strength", {"what": might})))
		var km := ArmySystem.speed_km_per_day(repo, state, code)
		var marching := ArmySystem.order_of(repo, state, code) == ArmySystem.ORDER_MARCH
		var riding := CourierSystem.pending_for(state, code)
		if String(CourierSystem.march_order(riding).get("action_code", "")) == "ARMY_MARCH":
			marching = true   # its march order is on the road: the arrival counts the courier too
		if marching:
			var days := CourierSystem.days_to_arrival(repo, state, code)
			stats.append(_stat("army_march", Msg.make("card.army.days_out", {"n": days}),
				Msg.make("card.tip.arrives", {"n": days, "km": "%.1f" % km, "ground": ArmySystem.ground_word(repo, state, r)})))
		else:
			stats.append(_stat("army_march", Msg.make("card.army.km_day", {"km": roundi(km)}),
				Msg.make("card.tip.march", {"km": "%.1f" % km, "ground": ArmySystem.ground_word(repo, state, r)})))
		# the base pace above is weather-free; the weather is its own line
		# (spec 2026-09-27-courier-core §1)
		var wx := Weather.at(repo, state, ArmySystem.position_of(repo, state, r), state.absolute_day())
		# the word alone; its tooltip says what it does to the roads (no ×0.85 on the card)
		stats.append(_stat("army_weather", Weather.label_of(repo, wx),
			Msg.make("card.tip.weather_here", {"what": Weather.describe_kind(repo, wx)})))
	return {
		"kind": "army", "code": code, "title": label,
		"subtitle": Msg.make("card.army.fleet_of" if naval else "card.army.regiment_of", {"kingdom": kingdom}),
		"kingdom_code": kingdom, "initial": label.substr(0, 1), "piece": piece,
		"stats": stats, "rates": [], "fields": fields, "features": [], "production": [],
		"actions": [], "known": "army", "center": ArmySystem.position_of(repo, state, r),
		"ask": Msg.make("card.ask.army_state", {"name": label}),
		# its army, a selection group (spec 2026-11-27-army-groups): {} for none
		"group": ArmyGroups.summary(repo, state, ArmyGroups.group_of(state, code)) if state != null else {},
	}
