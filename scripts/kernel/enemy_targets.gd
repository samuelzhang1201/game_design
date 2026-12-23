class_name EnemyTargets
extends RefCounted
## What a raider host could take and how much it wants it: the score, what the
## host sees, the candidates within its supply reach, a target's point and its
## defenders, and the pick of the best. Read only.

## "repo instance id|map id" -> {burg code -> its manor cell}, built once per
## repository and map.
static var _town_cells: Dictionary = {}

## Drop the per-repo town cells (DataRepository.forget_derived).
static func forget() -> void:
	_town_cells.clear()


## --- the score ---------------------------------------------------------

## A target's worth to a host, in whole gold:
## value x greed_permille / 1000 - distance_days x dist_cost
## - defence x caution_permille / 1000 - overlap.
static func score(value: int, distance_days: int, defence: int, overlap: int, doctrine: Dictionary) -> int:
	@warning_ignore("integer_division")  # whole gold, per-mille doctrine
	return value * int(doctrine.get("greed_permille", 0)) / 1000 \
		- distance_days * int(doctrine.get("dist_cost", 0)) \
		- defence * int(doctrine.get("caution_permille", 0)) / 1000 - overlap


## The overlap a target already another host's costs: `permille`
## (ai_target_overlap_permille) of its score before it; never negative, so a
## losing target is never made better by sharing.
static func overlap_of(score_base: int, permille: int) -> int:
	@warning_ignore("integer_division")  # whole gold
	return maxi(0, score_base) * permille / 1000


## A target's value to a doctrine: a manor's value, a town's plus the
## doctrine's town_bonus.
static func target_value(base_value: int, kind: String, doctrine: Dictionary) -> int:
	return base_value + (int(doctrine.get("town_bonus", 0)) if kind == EnemyAi.KIND_TOWN else 0)


## The best of `cands` (candidates() rows, each with its distance_days) under
## `doctrine`: the highest score, ties to the earlier id (string order, then
## kind); a candidate whose "kind|id" is in `taken` pays the overlap. The row
## comes back with its "score"; {} when there is none or the best is not above 0.
static func rank(cands: Array, doctrine: Dictionary, taken: Dictionary, overlap_permille: int) -> Dictionary:
	var best: Dictionary = {}
	var best_score := 0
	for c: Dictionary in cands:
		var sc := _final(c, int(c["distance_days"]), doctrine, taken, overlap_permille)
		if best.is_empty() or _better(sc, c, best_score, best):
			best = c
			best_score = sc
	if best.is_empty() or best_score <= 0:
		return {}
	var out := best.duplicate()
	out["score"] = best_score
	return out


## The targets the OTHER hosts hold ("kind|id" -> true): each one in a
## EnemyAi.TARGETING mode with a target, but a reserve (it follows, it does not take).
static func taken_by_others(repo: DataRepository, state: GameState, host_code: String) -> Dictionary:
	var out: Dictionary = {}
	for h: String in EnemyAi.host_codes(state):
		if h == host_code or EnemyAi.role_of(repo, state, h) == EnemyAi.ROLE_RESERVE:
			continue
		var m: Dictionary = state.ai_hosts[h]
		if String(m["mode"]) in EnemyAi.TARGETING and String(m["target_id"]) != "":
			out["%s|%s" % [m["target_kind"], m["target_id"]]] = true
	return out


## --- what a host sees and could take ------------------------------------------------

## The player's land regiments with fit men that this host sees: within
## ai_sight_km of any of its live regiments, in code order (the fog is
## symmetric).
static func seen_by(repo: DataRepository, state: GameState, host_code: String) -> Array:
	var eyes: Array = []
	for c: String in EnemyAi.live_regiments(repo, state, host_code):
		eyes.append(EnemyAi.place_m(repo, state, c))
	var sight := int(round(repo.bal("ai_sight_km") * 1000.0))
	var out: Array = []
	var codes: Array = state.regiments.keys()
	codes.sort()
	for c: Variant in codes:
		var code := String(c)
		var reg := Units.row(repo, code, state)
		if reg.is_empty() or String(reg.get("is_naval", "0")) == "1":
			continue
		if ArmySystem.fit_count(repo, state, code) <= 0:
			continue
		var at := EnemyAi.place_m(repo, state, code)
		for e: Vector2i in eyes:
			if EnemyAi.within_m(e, at, sight):
				out.append(code)
				break
	return out


## The targets a host could choose: every manor of a province the player's realm
## holds whose point lies within ai_target_reach_km of the host (its anchor, the
## slowest live column), as {kind, id, cell, value, distance_days, defence}, in id
## order. A manor with a town is the TOWN (kind "town", id the burg code, its
## value plus the doctrine's town_bonus); any other is kind "manor", id its cell
## id. Only the kinds the doctrine's target_kinds lists are candidates. value =
## MapManors.value_of_line, whole; distance_days = ArmyRoute.march_days_between
## for the anchor; defence = the summed ArmyPower.power in the defend stance (the
## town's works, data/army/army_town_defence.csv, in it) of the player's regiments
## the host SEES (seen_by) that stand at the target. A target more march days away
## than the host's supply_reach_days is none, and so is a manor a raid has
## stripped bare (RaidSystem.stripped). [] for a host with no live column.
static func candidates(repo: DataRepository, state: GameState, host_code: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var anchor := anchor_of(repo, state, host_code)
	var horizon := supply_reach_days(repo, state, host_code)
	for c: Dictionary in gather(repo, state, host_code):
		c["distance_days"] = _days(repo, state, anchor, c, horizon + 1)
		if int(c["distance_days"]) <= horizon:
			out.append(c)
	return out


## The most march days a host can go for a target: its hungriest live column's
## days in hand (ArmyStores.days_in_hand where it stands) less
## ai_retreat_supply_days — further, it would turn home hungry on the road
## (should_retreat) before it arrived — less ai_supply_margin_days (the whole-
## unit meals can run a unit ahead of the even share). No live column: -1.
static func supply_reach_days(repo: DataRepository, state: GameState, host_code: String) -> int:
	var least := least_days(repo, state, host_code)
	return -1 if least < 0 else least - int(repo.bal("ai_retreat_supply_days")) \
		- int(repo.bal("ai_supply_margin_days"))


## The hungriest live column's whole days in hand; -1 with none.
static func least_days(repo: DataRepository, state: GameState, host_code: String, after_meal := false) -> int:
	var least := -1
	for c: String in EnemyAi.live_regiments(repo, state, host_code):
		var use := ArmyStores.supply_use(repo, Units.row(repo, c, state), state)
		var supplies := int(state.foes[c]["supplies"])
		if after_meal:
			supplies = maxi(0, supplies - ArmyStores.day_bite(use, state.day))
		var days := ArmyStores.days_in_hand(supplies, use)
		least = days if least < 0 else mini(least, days)
	return least


## The live column a host's distances are measured for: the slowest that can
## move (least ArmyRoute.day_step_m above 0, ties to the earlier code); "" for
## none.
static func anchor_of(repo: DataRepository, state: GameState, host_code: String) -> String:
	var best := ""
	var best_step := 0
	for c: String in EnemyAi.live_regiments(repo, state, host_code):
		var step := ArmyRoute.day_step_m(repo, state, c)
		if step > 0 and (best == "" or step < best_step):
			best = c
			best_step = step
	return best


## A target's point in whole metres: a town's burg, a manor's cell centre.
static func target_point_m(repo: DataRepository, kind: String, id: String) -> Vector2i:
	if kind == EnemyAi.KIND_TOWN:
		var b: Dictionary = repo.burgs.get(id, {})
		return ArmyRoute.pack_to_metres(repo, Vector2(float(b.get("x", 0)), float(b.get("y", 0))))
	var cell := int(id)
	if not repo.cells.has(cell):
		return Vector2i.ZERO
	return ArmyRoute.pack_to_metres(repo, MapTerrain.cell_center(repo, repo.cells[cell]))


## A target's manor cell: a manor's own, a town's the manor that carries its
## burg (political/manors.csv burg_code); -1 for none.
static func target_cell(repo: DataRepository, _state: GameState, kind: String, id: String) -> int:
	if kind != EnemyAi.KIND_TOWN:
		return int(id) if repo.manors.has(int(id)) else -1
	var key := "%d|%s" % [repo.get_instance_id(), repo.map_id]
	if not _town_cells.has(key):
		var map: Dictionary = {}
		var ids: Array = repo.manors.keys()
		ids.sort()
		for cell: int in ids:
			var b := MapManors.burg_of(repo, cell)
			if b != "" and not map.has(b):
				map[b] = cell
		_town_cells[key] = map
	return int((_town_cells[key] as Dictionary).get(id, -1))


## True while the player's realm holds the target: a town's holder
## (SiegeSystem.holder_of: its occupier while occupied, else its province's
## owner), a manor's province as it stands now (MapManors.province_of) — and no
## one OCCUPIES that manor (SiegeSystem.occupier_of: a town taken by a siege
## and its manors around it are no target while the occupier holds them).
static func target_held(repo: DataRepository, state: GameState, kind: String, id: String) -> bool:
	var player := repo.resolve_realm("player_realm")
	if kind == EnemyAi.KIND_TOWN:
		return repo.burgs.has(id) and SiegeSystem.holder_of(repo, state, id) == player
	var cell := int(id)
	if not repo.manors.has(cell):
		return false
	return MapOwnership.owner_of(repo, state, MapManors.province_of(repo, cell, state)) == player \
		and SiegeSystem.occupier_of(state, cell) == ""


## Of `codes` (player regiments), those standing at the target: within
## battle_contact_km of its point, or — a town — in its reach (ArmyTerrain.town_of).
static func defenders_of(repo: DataRepository, state: GameState, kind: String, id: String, codes: Array) -> Array:
	var at := target_point_m(repo, kind, id)
	var reach := int(round(repo.bal("battle_contact_km") * 1000.0))
	var out: Array = []
	for c: Variant in codes:
		var code := String(c)
		if EnemyAi.within_m(EnemyAi.place_m(repo, state, code), at, reach) \
				or (kind == EnemyAi.KIND_TOWN and ArmyTerrain.town_of(repo, Units.row(repo, code, state), state) == id):
			out.append(code)
	return out


## The candidates without their distances (distance_days -1), in id order.
static func gather(repo: DataRepository, state: GameState, host_code: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var anchor := anchor_of(repo, state, host_code)
	if anchor == "":
		return out
	var from := EnemyAi.place_m(repo, state, anchor)
	var reach := int(round(repo.bal("ai_target_reach_km") * 1000.0))
	var doctrine := EnemyAi.doctrine_of(repo, state, host_code)
	var kinds: Array = doctrine.get("target_kinds", [])
	var seen := seen_by(repo, state, host_code)
	var player := repo.resolve_realm("player_realm")
	for prov: String in MapOwnership.provinces_of(repo, state, player):
		var lines: Dictionary = {}   # the province's months, read when a manor of it is a candidate
		for cell: int in MapManors.manors_of_province(repo, prov, state):
			var town := MapManors.burg_of(repo, cell)
			var kind := EnemyAi.KIND_TOWN if town != "" else EnemyAi.KIND_MANOR
			if not kind in kinds:
				continue
			var id := town if town != "" else str(cell)
			var at := target_point_m(repo, kind, id)
			if not EnemyAi.within_m(from, at, reach) or not target_held(repo, state, kind, id) \
					or RaidSystem.stripped(repo, state, cell):
				continue
			if lines.is_empty():
				lines = RealmEconomy.lines_of_province(repo, state, prov)
			var base := int(round(MapManors.value_of_line(repo, state, cell, lines[cell])))
			var defence := 0
			var seen_here := defenders_of(repo, state, kind, id, seen)
			for p: String in seen_here:
				defence += ArmyPower.power(repo, state, p, "defend")
			if kind == EnemyAi.KIND_TOWN and seen_here.is_empty():
				# no garrison in sight: the militia it would raise
				defence = TownMilitia.defend_power(repo, state, id)
			out.append({"kind": kind, "id": id, "cell": cell, "value": target_value(base, kind, doctrine),
				"distance_days": -1, "defence": defence})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _key(a) < _key(b))
	return out


## Whole days for the anchor to march to a candidate's point, walked at most
## `max_days` (the supply reach + 1: further is no candidate, however far).
static func _days(repo: DataRepository, state: GameState, anchor: String, c: Dictionary, max_days: int = -1) -> int:
	if anchor == "":
		return 0
	var to := target_point_m(repo, String(c["kind"]), String(c["id"]))
	return ArmyRoute.march_days_between(repo, state, anchor,
		ArmyRoute.position_of(repo, state, Units.row(repo, anchor, state)), ArmyRoute.metres_to_pack(repo, to),
		-1, [], -1, max_days)


## A candidate's score with the overlap when another host holds it.
static func _final(c: Dictionary, days: int, doctrine: Dictionary, taken: Dictionary, permille: int) -> int:
	var base := score(int(c["value"]), days, int(c["defence"]), 0, doctrine)
	if not taken.has("%s|%s" % [c["kind"], c["id"]]):
		return base
	return score(int(c["value"]), days, int(c["defence"]), overlap_of(base, permille), doctrine)


static func _key(c: Dictionary) -> String:
	return "%s|%s" % [c["id"], c["kind"]]


static func _better(sc: int, c: Dictionary, best_score: int, best: Dictionary) -> bool:
	return sc > best_score or (sc == best_score and _key(c) < _key(best))


## rank over the host's candidates, the march days walked only where they can
## matter: the candidates in order of their score at no distance (an upper
## bound, as distance only costs and the overlap only grows with the score),
## stopping at the first that cannot reach the best found. The same pick as
## rank(candidates(...)), for a fraction of the walks.
static func choose_target(repo: DataRepository, state: GameState, host_code: String) -> Dictionary:
	var cands := gather(repo, state, host_code)
	var doctrine := EnemyAi.doctrine_of(repo, state, host_code)
	var taken := taken_by_others(repo, state, host_code)
	var permille := int(repo.bal("ai_target_overlap_permille"))
	var anchor := anchor_of(repo, state, host_code)
	var horizon := supply_reach_days(repo, state, host_code)
	var bound: Dictionary = {}
	for c: Dictionary in cands:
		bound[_key(c)] = _final(c, 0, doctrine, taken, permille)
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _better(int(bound[_key(a)]), a, int(bound[_key(b)]), b))
	var best: Dictionary = {}
	var best_score := 0
	for c: Dictionary in cands:
		if not best.is_empty() and int(bound[_key(c)]) < best_score:
			break
		c["distance_days"] = _days(repo, state, anchor, c, horizon + 1)
		if int(c["distance_days"]) > horizon:
			continue                     # beyond its supplies: no candidate
		var sc := _final(c, int(c["distance_days"]), doctrine, taken, permille)
		if best.is_empty() or _better(sc, c, best_score, best):
			best = c
			best_score = sc
	if best.is_empty() or best_score <= 0:
		return {}
	return best
