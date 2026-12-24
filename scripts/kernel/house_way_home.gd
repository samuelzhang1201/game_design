class_name HouseWayHome
extends RefCounted
## The way home of a house's regiment that an enemy shuts (docs/design/ECONOMY_SYSTEM.md §5.2).
## Stopped by an enemy on its march home, outside its house's land, it is cut off (`cut_off` on its
## record in GameState.regiments, until it is home or no longer on its own, HouseLevies.on_its_own) and the king gets a
## letter that day. From then on it goes round the enemies it meets (MarchClearance.clearance). Only
## one that stands at its home town keeps it out: it goes to the nearest town the realm holds and waits
## there, or where it stands if there is none, and sets out again when he is gone.
##
## An enemy standing there counts whether the crown sees him or not: the men ask the country people.

## No place to go: it waits where it stands.
const STAY := Vector2i(-1, -1)


## The day's end: finds the regiments cut off today and tells the king, a letter a house.
## After HouseLevies ended the service of those stopped on their march home.
static func step_day(repo: DataRepository, state: GameState) -> void:
	var blockers := {}
	var told := {}
	var codes: Array = state.regiments.keys()
	codes.sort()
	for code: String in codes:
		var entry: Dictionary = state.regiments[code]
		if entry.has("cut_off") and not HouseLevies.on_its_own(state, code):
			entry.erase("cut_off")   # the king leads it now: it halts before an enemy again
		var foe := String(entry.get("halted_by", ""))
		if foe == "" or entry.has("cut_off") or not HouseLevies.on_its_own(state, code) or bool(entry.get("captured", false)) \
				or MarchRoute.from_pairs([entry.get("halt_aim_m", [-1, -1])])[0] != home_m(repo, state, code):
			continue
		var family := HouseLevies.house_of(repo, state, code)
		if family == MapManors.crown(state) or HouseLevies.engaged(repo, state, code):
			continue
		if blockers.is_empty():
			blockers = MarchClearance.clearance_blockers(repo, state)
		if not MarchClearance.enemies(blockers, code, foe) or LedgerLinks.province_now(repo, state,
				{"regiment_code": code}) in HouseContract.provinces_of(repo, state, family):
			continue
		entry["cut_off"] = state.absolute_day()
		var line := {"regiment": code, "foe": foe}
		if __shut(repo, state, code, home_m(repo, state, code), blockers):
			line["town"] = __refuge(repo, state, code, blockers)
		(told.get_or_add(family, []) as Array).append(line)
	for family: String in told:
		MissiveLog.add(repo, state, MissiveWriter.cut_off(repo, state, family, told[family]))


## Where a cut-off regiment goes today, whole metres: home unless an enemy stands there, else the
## nearest town the realm holds; STAY to wait where it is.
static func goal_m(repo: DataRepository, state: GameState, code: String, blockers: Dictionary) -> Vector2i:
	var home := home_m(repo, state, code)
	if not __shut(repo, state, code, home, blockers):
		return home
	var town := __refuge(repo, state, code, blockers)
	var standing := String((state.regiments[code] as Dictionary).get("order", "")) != ArmySystem.ORDER_MARCH
	if town == "" or (standing and __stands_at(repo, state, code, town)):
		return STAY
	return ArmyGround.town_point_m(repo, town)


## Its home town's point, whole metres; STAY for a regiment with no known home town.
static func home_m(repo: DataRepository, state: GameState, code: String) -> Vector2i:
	var town := HouseLevies.home_town(repo, state, code)
	return ArmyGround.town_point_m(repo, town) if repo.burgs.has(town) else STAY


## The nearest town the realm holds, one it took abroad too, that is not besieged and where no enemy
## stands; "" for none.
static func __refuge(repo: DataRepository, state: GameState, code: String, blockers: Dictionary) -> String:
	var here := Units.at_m(repo, state, code)
	var realm := repo.resolve_realm("player_realm")
	var near: Array = []
	for town: String in repo.burgs:
		near.append([MarchClearance.dist2(here, ArmyGround.town_point_m(repo, town)), town])
	near.sort()
	for pair: Array in near:
		var town := String(pair[1])
		if ArmyGround.holds(repo, state, realm, town) and not SiegeSystem.besieged(repo, state, town) \
				and not __shut(repo, state, code, ArmyGround.town_point_m(repo, town), blockers):
			return town
	return ""


static func __stands_at(repo: DataRepository, state: GameState, code: String, town: String) -> bool:
	return ArmyGround.camped_by(repo, state, code) == town \
		or ArmyTerrain.town_of(repo, Units.row(repo, code, state), state) == town


## Whether an enemy standing still, alone or in a clump of units, holds the ground at `to`: the march
## there would end before him, as MarchClearance.clearance rules.
static func __shut(repo: DataRepository, state: GameState, code: String, to: Vector2i, blockers: Dictionary) -> bool:
	if not (blockers.get("r", {}) as Dictionary).has(code):
		return false
	var radius := int(blockers["r"][code])
	var limit := 3 * (radius + int(blockers["maxr"])) + 8
	var enemies: Array = []   # indices into the two below
	var centres: Array = []
	var reaches: Array = []
	for other: String in blockers["codes"]:
		var at: Vector2i = blockers["pos"][other]
		if other == code or bool(blockers["moving"][other]) or MarchClearance.dist2(at, to) > 4 * limit * limit:
			continue
		if MarchClearance.enemies(blockers, code, other):
			enemies.append(centres.size())
		centres.append(at)
		reaches.append(radius + int(blockers["r"][other]))
	for i: int in enemies:
		var round_him := MarchClearance.clump(i, centres, reaches, limit)
		if MarchClearance.in_hull(MarchClearance.hull_of(round_him.map(func(k: int) -> Vector2i: return centres[k]),
				round_him.map(func(k: int) -> int: return reaches[k])), to):
			return true
	return false
