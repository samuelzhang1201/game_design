class_name BattleStrength
extends RefCounted

const CATEGORIES: Array[String] = ["training", "morale", "discipline", "supply", "formation_terrain", "contact", "action"]

## Add deviations within a category before one clamp and one whole-power truncation.
static func combine(base: int, factors: Array[Dictionary]) -> Dictionary:
	if base < 0:
		return {"error": Msg.diag("battle_strength.battle_strength_base_cannot_negative")}
	var seen: Dictionary = {}
	var groups: Dictionary = {}
	var ordered: Array[Dictionary] = factors.duplicate(true)
	for factor: Dictionary in ordered:
		var source := String(factor.get("source", ""))
		var category := String(factor.get("category", ""))
		if source.strip_edges().is_empty() or seen.has(source):
			return {"error": Msg.diag("battle_strength.battle_strength_source_empty_repeated", {"detail": source})}
		if not CATEGORIES.has(category) or Msg.is_blank(factor.get("reason", "")):
			return {"error": Msg.diag("battle_strength.battle_strength_needs_known_category", {"detail": source})}
		for key: String in ["permille", "min_permille", "max_permille"]:
			if not factor.get(key) is int:
				return {"error": Msg.diag("battle_strength.battle_strength_needs_integer", {"detail": key + ": " + source})}
		var lower := int(factor["min_permille"])
		var upper := int(factor["max_permille"])
		if lower < 0 or upper < lower:
			return {"error": Msg.diag("battle_strength.battle_strength_bounds_invalid", {"detail": source})}
		if not groups.has(category):
			groups[category] = {"permille": 1000, "min_permille": lower, "max_permille": upper}
		var group: Dictionary = groups[category]
		if int(group["min_permille"]) != lower or int(group["max_permille"]) != upper:
			return {"error": Msg.diag("battle_strength.battle_strength_category_bounds_disagree", {"detail": category})}
		group["permille"] += int(factor["permille"]) - 1000
		seen[source] = true
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var left := CATEGORIES.find(String(a["category"]))
		var right := CATEGORIES.find(String(b["category"]))
		return String(a["source"]) < String(b["source"]) if left == right else left < right)
	var power := base
	var steps: Array[Dictionary] = []
	for category: String in CATEGORIES:
		if not groups.has(category):
			continue
		var group: Dictionary = groups[category]
		var permille := clampi(int(group["permille"]), int(group["min_permille"]), int(group["max_permille"]))
		var before := power
		@warning_ignore("integer_division")
		power = power * permille / 1000
		steps.append({"category": category, "permille": permille, "before": before, "power": power})
	return {"base": base, "power": power, "factors": ordered, "steps": steps}

## Battle-only equipment pipeline: old ArmyPower.power already applies several of these factors.
## CF06 candidate outgoing power passes the source's union of eligible melee (`melee`, M) and
## direct-fire (`firing`, J) personnel: every arm uses E = M (ranged/machinery E = M + J) in
## m0 = trunc(N * E * H * 1000 / (C * F)), one per-arm rounding chain, H = F - guards. With
## E = F this is the original full-personnel chain; `melee` < 0 keeps that original path.
static func unit(repo: DataRepository, state: GameState, code: String,
		attacking: bool, extra_factors: Array[Dictionary] = [], melee := -1, firing := 0) -> Dictionary:
	var reg := Units.row(repo, code, state)
	var entry := Units.record_or_start(repo, state, code)
	if reg.is_empty() or entry.is_empty():
		return {"error": Msg.diag("battle_strength.unknown_battle_unit", {"detail": code})}
	var capacity := ArmySystem.personnel_capacity(repo, reg)
	var all_fit := ArmySystem.fit_count(repo, state, code)
	var guards := PrisonerBurden.guard_count(repo, state, code)
	var candidate := melee >= 0
	if candidate and (guards < 0 or guards > all_fit): return {"error": Msg.diag("battle_strength.guards_exceed_fit_personnel", {"detail": code})}
	if candidate and (firing < 0 or melee + firing > all_fit):
		return {"error": Msg.diag("battle_strength.eligible_melee_fire_exceed_fit", {"detail": code})}
	var fit := all_fit - guards
	if candidate and capacity < 0: return {"error": Msg.diag("battle_strength.invalid_equipment_crew_row", {"detail": code})}
	var quality := MilitaryQuality.profile(repo, state, code)
	var development := DevelopmentSystem.arm_permille(repo, state, ArmySystem.realm_of(repo, code, state))
	var equipment := 0
	var terrain_weight := 0
	var terrain := ArmyTerrain.terrain_of(repo, reg, state)
	var works := ArmyTerrain.works_of(repo, reg, state)
	var stance := "attack" if attacking else "defend"
	var storm_town := _storming_town(state, code) if attacking else ""
	var storm_works := _works_of_town(repo, storm_town)
	var storm_weight := 0
	var storm_arms: Array[String] = []
	var siege := {} if attacking else _besieged_works(repo, state, code)
	var walls_weight := 0
	if capacity > 0:
		for arm: String in repo.world_table("military", "unit_types"):
			var count := int(float(reg.get(arm, 0)))
			if count <= 0:
				continue
			var dev := maxi(0, int(development.get(arm, 1000)))
			var power := 0
			if candidate:
				var ranged: bool = String(repo.world_table("military", "unit_types")[arm]["type"]) in ["ranged", "machinery"]
				var eligible := melee + firing if ranged else melee
				if eligible <= 0 or all_fit <= 0: continue
				power = arm_power(count, eligible, fit, all_fit, capacity, ArmyPower.arm_base(repo, code, arm, state.tick), dev)[2]
			else:
				@warning_ignore("integer_division")
				var milli := count * fit * 1000 / capacity
				@warning_ignore("integer_division")
				milli = milli * ArmyPower.arm_base(repo, code, arm, state.tick) / 1000
				@warning_ignore("integer_division")
				power = (milli * dev + 999999) / 1000000
			equipment += power
			terrain_weight += power * ArmyTerrain.terrain_factor(repo, terrain, arm, stance, works)
			if storm_town != "":
				var attack := int((repo.army_town_defence.get("%s|%s" % [storm_works, arm], {}) as Dictionary).get("attack", 1000))
				storm_weight += power * attack
				storm_arms.append("%s %d" % [arm, attack])
			if not siege.is_empty():
				var defend := int((repo.army_town_defence.get("%s|%s" % [siege["works"], arm], {}) as Dictionary).get("defend", 1000))
				walls_weight += power * SiegeTactics.works_permille(defend, int(siege["integrity"]), works != "")
	@warning_ignore("integer_division")
	var base := equipment * int(quality["power_permille"]) / 1000
	@warning_ignore("integer_division")
	var terrain_permille := terrain_weight / equipment if equipment > 0 else 1000
	var support := KingSystem.morale_support(repo, state, code) if not ArmySystem.is_foe(state, code) else 0
	var morale := clampi(int(entry["morale"]) + support, 0, 100)
	var factors: Array[Dictionary] = [
		{"category": "training", "source": "unit:training", "permille": int(repo.bal("army_training_base_permille"))
			+ int(entry["training"]) * int(repo.bal("army_training_step_permille")), "reason": Msg.make("battle.reason.training")},
		{"category": "morale", "source": "unit:morale", "permille": int(repo.bal("army_morale_base_permille"))
			+ morale * int(repo.bal("army_morale_step_permille")), "reason": Msg.make("battle.reason.morale")},
		{"category": "discipline", "source": "unit:discipline", "permille": int(quality["discipline_permille"]),
			"reason": Msg.make("battle.reason.discipline")},
		{"category": "supply", "source": "unit:supply", "permille": ArmyStores.supply_score(repo,
			int(entry["supplies"]), ArmyStores.supply_use(repo, reg, state)), "reason": Msg.make("battle.reason.food")},
		{"category": "formation_terrain", "source": "unit:terrain", "permille": terrain_permille,
			"reason": Msg.make("battle.reason.terrain")}]
	if storm_town != "":
		@warning_ignore("integer_division")
		factors.append({"category": "formation_terrain", "source": "town:storming",
			"permille": storm_weight / equipment if equipment > 0 else 1000,
			"reason": Msg.make("battle.reason.storming", {"works": storm_works,
				"town": storm_town, "items": Array(storm_arms)})})
	if not siege.is_empty():
		@warning_ignore("integer_division")
		factors.append({"category": "formation_terrain", "source": "town:works",
			"permille": walls_weight / equipment if equipment > 0 else 1000,
			"reason": Msg.make("battle.reason.works", {"works": siege["works"], "place": siege["label"], "integrity": int(siege["integrity"])})})
	factors.append_array(extra_factors.duplicate(true))
	for factor: Dictionary in factors:
		factor["min_permille"] = int(repo.bal("battle_strength_factor_min_permille"))
		factor["max_permille"] = int(repo.bal("battle_strength_factor_max_permille"))
	return combine(base, factors)


## The town `code` storms: the battle's town when it stands on the attacking side, "" else
## (spec 2026-11-18-player-siege-design §4.4; a defender attacking out of its town storms nothing).
static func _storming_town(state: GameState, code: String) -> String:
	var battle := BattleSystem.battle_of(state, code)
	return String(battle.get("town", "")) if code in (battle.get("att", []) as Array) else ""


## The besieged works defender `code` fights from (spec 2026-11-18-player-siege-design §4.4,
## "siege works"): {works, integrity (0 with a breach), label} when it stands on the defending
## side of a battle at a walled town with a siege record and the record's town lists it among
## its defenders (SiegeSystem.defenders_of); {} else (an open town keeps its `town` row).
static func _besieged_works(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	var battle := BattleSystem.battle_of(state, code)
	var town := String(battle.get("town", ""))
	if town == "" or not code in (battle.get("def", []) as Array):
		return {}
	var id := SiegeRecord.of_town(state, town)
	var works := _works_of_town(repo, town)
	if id == "" or works == "town" or not code in SiegeSystem.defenders_of(repo, state, town):
		return {}
	var rec: Dictionary = state.sieges[id]
	return {"works": works, "integrity": 0 if int(rec.get("breach", 0)) == 1 else int(rec.get("integrity", 0)),
		"label": String((repo.burgs[town] as Dictionary).get("label", town))}


## A town's best works, "citadel" over "walls" over "town" (as ArmyTerrain.works_of for a seat).
static func _works_of_town(repo: DataRepository, town: String) -> String:
	if town == "":
		return ""
	var feats := String((repo.burgs[town] as Dictionary).get("features", "")).split("|")
	return "citadel" if "citadel" in feats else ("walls" if "walls" in feats else "town")


## One arm's candidate rounding chain, [m0, m1, p]: m0 = trunc(N*E*H*1000/(C*F)),
## m1 = trunc(m0*base/1000), p = ceil(m1*max(0,dev)/1000000). Exactly one rounding each.
static func arm_power(n: int, e: int, h: int, fit: int, capacity: int, base: int, dev: int) -> Array:
	if fit <= 0 or capacity <= 0: return [0, 0, 0]
	@warning_ignore("integer_division")
	var m0 := n * e * h * 1000 / (capacity * fit)
	@warning_ignore("integer_division")
	var m1 := m0 * base / 1000
	@warning_ignore("integer_division")
	return [m0, m1, (m1 * maxi(0, dev) + 999999) / 1000000]

