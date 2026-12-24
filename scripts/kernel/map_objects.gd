class_name MapObjects
extends RefCounted
## The world map's interactive objects: which town pins show at a given
## zoom, the estate a manor wears, and the landmark and
## kingdom lines of the info cards. Pure functions over a DataRepository and
## the GameState they read — no Nodes, no RNG — so GUT can pin every rule
## headless. Coordinates are native map px; the view converts screen radii by its scale.

## min_burg_pop_for_scale's sentinel: only capitals get pins.
const CAPITALS_ONLY := -1

## LOD rule from balance.csv. view_scale = screen px per native map px.
static func min_burg_pop_for_scale(repo: DataRepository, view_scale: float) -> int:
	if view_scale >= repo.bal("map_lod_village_scale"):
		return 0
	if view_scale >= repo.bal("map_lod_town_scale"):
		return int(repo.bal("map_lod_town_pop"))
	return CAPITALS_ONLY

## Every land card — manor, province or burg — offers a spy to that point
## (its `error` is ActionSystem's own
## validation, exactly like the card's other actions, so a spy the treasury
## cannot afford shows disabled too — the kernel still decides, this only
## reads its answer).
static func spy_send_action(repo: DataRepository, state: GameState, centre: Vector2) -> OrderOffer:
	var offer := OrderOffer.make("SPY_SEND", {"x": centre.x, "y": centre.y}, Msg.make("card.action.send_spy"))
	if state != null:
		offer.check(ActionSystem.new(repo), state)
	return offer

static func burg_visible(b: Dictionary, min_pop: int) -> bool:
	if String(b.get("is_capital", "0")) == "1":
		return true
	if min_pop < 0:
		return false
	return int(float(b.get("population", "0"))) >= min_pop


## The estate a manor wears in the MANORS view (ONE
## drawing per manor, its house and its INDUSTRY's workplace together).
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

## A kingdom's card, the country under the cursor (CountryPanel); null for a code the pack lacks.
static func kingdom_card(repo: DataRepository, code: String, state: GameState = null) -> LineCard:
	var row: Dictionary = repo.kingdoms.get(code, {})
	return LineCard.new(String(row["label"]), kingdom_lines(repo, row, state)) if not row.is_empty() else null

static func label_in(table: Dictionary, code: String) -> String:
	return String(table.get(code, {}).get("label", code))

## A province with what it is ("Stotreso County"), a message that holds its name.
static func province_title(prov: Dictionary) -> Variant:
	return __title(prov, "map.province_form.")

## A realm with what it is ("Kingdom of Corwyn"), a message that holds its name.
static func realm_title(kingdom: Dictionary) -> Variant:
	return __title(kingdom, "map.realm_form.")

## The line under `prefix` for a pack row's form. The form is the first word its
## `full_name` has beside its `label`; a row without one is its label alone.
static func __title(row: Dictionary, prefix: String) -> Variant:
	var label := String(row.get("label", ""))
	var form := String(row.get("full_name", "")).replace(label, "").strip_edges().get_slice(" ", 0)
	return label if label == "" or form == "" else Msg.make(prefix + form.to_lower(), {"name": label})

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

## A landmark's facts, one per line:
## height · tier · biome; province — holder; the garrison's supply; the
## edge over the land round it and what it is worth in a fight.
static func landmark_lines(repo: DataRepository, state: GameState, cell: int) -> Array:
	var c: Dictionary = repo.cells[cell]
	var tier := Elevation.tier_of(repo, float(c["height"]))
	var ground: Dictionary = repo.biomes.get(int(c["biome_id"]), {})
	var biome: Variant = DataRepository.authored(ground, "label")
	var province := MapManors.province_of(repo, cell, state)
	var where := label_in(repo.provinces, province) if province != "" else ""
	var holder := MapManors.owner_of(repo, state, cell)
	var mult := float(int(tier["supply_permille"])) / 1000.0
	var edge := Elevation.local_edge_m(repo, cell)
	@warning_ignore("integer_division")  # whole percent from per-mille
	var pct := (ArmyTerrain.height_factor(repo, absi(edge)) - 1000) / 10
	var out: Array = []   # a String or a message each; the panel words them
	out.append(Msg.make("card.landmark.ground", {"metres": Elevation.metres_of_cell(repo, cell),
		"terrain": ArmyTerrain.word(String(tier["tier"])), "biome": biome}))
	out.append(landmark_where_line(where, holder))
	out.append(Msg.make("card.landmark.garrison", {"times": "%.1f" % mult, "tier_lower": ArmyTerrain.word(String(tier["tier"]))}))
	if edge >= 0:
		out.append(Msg.make("card.landmark.above", {"metres": edge, "pct": pct}))
	else:
		out.append(Msg.make("card.landmark.below", {"metres": -edge, "pct": pct}))
	return out

## The king's card: how he travels, whom he rides with, the days of road left.
static func king_lines(repo: DataRepository, state: GameState) -> Array:
	var king := state.king_state
	var lines: Array = [Msg.make("card.king.travel." + String(king.get("travel_state", "stationary")))]
	var follow := String(king.get("follow_code", ""))
	if follow != "":
		lines.append(Msg.make("card.king.with", {"who": MapTarget.regiment(follow).label(repo, state)}))
	var route: Array = king.get("route", [])
	if not route.is_empty():
		lines.append(Msg.make("card.king.on_road", {"n": route.size()}))
	return lines

## The kingdom overview lines:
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
		neighbors.append(label_in(repo.kingdoms, n))
	var court: Array[String] = []
	for role: Dictionary in repo.roles:
		if String(role.get("kingdom", "")) == code:
			court.append(String(role["display_name"]))
	# A foreign kingdom's population is a word, not a figure — but its
	# provinces and towns stay exact: the map draws every border and every
	# town for all to see, so counting them leaks nothing a spyglass would
	# not (an exception to the "magnitude words" rule).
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
		lines.append(Msg.make("card.kingdom.stance", {"what": Intel.stance_word(Intel.stance_of(repo, state, code))}))
		if state != null:
			lines.append(Msg.make("card.kingdom.wealth", {"what": Intel.wealth_word(repo, Intel.kingdom_wealth_tier(repo, state, code))}))
	# the grievance the crown's foraging has stored there
	if state != null and int(state.grievance.get(code, 0)) > 0:
		lines.append(Msg.make("conduct.grievance_line", {"grievance": int(state.grievance[code])}))
	if not court.is_empty():
		lines.append(Msg.make("card.kingdom.court", {"items": court}))
	return lines

static func house_of(repo: DataRepository, province_code: String) -> Dictionary:
	return Msg.make("card.house", {"house": house_name_of(repo, province_code)})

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
