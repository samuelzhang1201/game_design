class_name HouseContract
extends RefCounted
## The houses of the player's realm and what each owes the crown
## (docs/design/ECONOMY_SYSTEM.md §4): GameState.houses, family ->
## {purse, unpaid, memory, enemy_days, log}. The crown's own house keeps no
## record. A log entry is {tick, kind: "memory"|"dues", delta, reason: Msg}.

## The families of the provinces the player's realm holds now, sorted, without
## the crown's house.
static func houses(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	for province: String in __provinces(repo, state):
		var family := MapManors.province_house(repo, state, province)
		if family != "" and family != MapManors.crown(state) and not family in out:
			out.append(family)
	out.sort()
	return out

## Seeds each house that has no record with the gold its towns hold; leaves
## the others alone.
static func ensure(repo: DataRepository, state: GameState) -> void:
	var scale := repo.bal("pack_treasury_scale") * repo.bal("start_lord_gold_scale")
	for family: String in houses(repo, state):
		if state.houses.has(family):
			continue
		var held: Array = []
		for province: String in __provinces(repo, state):
			if MapManors.province_house(repo, state, province) == family:
				held.append(province)
		state.houses[family] = {"purse": int(roundf(WorldLedger.town_treasury(repo, state, held) * scale)),
			"unpaid": 0, "memory": 0, "enemy_days": 0, "log": []}

## How the house feels about the crown, -100..100: its voice's opinion plus
## what it remembers.
static func regard(repo: DataRepository, state: GameState, family: String) -> int:
	var memory := int(state.houses.get(family, {}).get("memory", 0))
	return clampi(MapManors.house_opinion(repo, state, family) + memory, -100, 100)

## Moves a house's memory by delta, within ±100, and logs it with its reason.
static func remember(repo: DataRepository, state: GameState, family: String, delta: int,
		reason: Dictionary) -> void:
	var h: Dictionary = state.houses[family]
	h["memory"] = clampi(int(h["memory"]) + delta, -100, 100)
	var log: Array = h["log"]
	log.append({"tick": state.tick, "kind": "memory", "delta": delta, "reason": reason})
	var keep := maxi(int(repo.bal("house_log_keep")), 1)
	if log.size() > keep:
		h["log"] = log.slice(log.size() - keep)

static func __provinces(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	for code: String in repo.provinces:
		if MapObjects.province_is_players(repo, state, code):
			out.append(code)
	return out
