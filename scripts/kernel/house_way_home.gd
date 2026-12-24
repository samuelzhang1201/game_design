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
	var ground: MarchGround = null   # made for the first regiment that asks
	var told := {}
	var codes: Array = state.regiments.keys()
	codes.sort()
	for code: String in codes:
		var entry: Regiment = state.regiments[code]
		if entry.service_read().holds("cut_off") and not HouseLevies.on_its_own(state, code):
			entry = Regiment.edit_of(state, code)
			entry.service_part().clear("cut_off")   # the king leads it now: it halts before an enemy again
		var march := entry.march_read()
		var foe := march.halted_by
		var halt_aim: Array = march.halt_aim_m if march.holds("halt_aim_m") else [-1, -1]
		if foe == "" or entry.service_read().holds("cut_off") or not HouseLevies.on_its_own(state, code) \
				or entry.tie_read().captured \
				or MarchRoute.from_pairs([halt_aim])[0] != home_m(repo, state, code):
			continue
		var family := HouseLevies.house_of(repo, state, code)
		if family == MapManors.crown(state) or HouseLevies.engaged(repo, state, code):
			continue
		if ground == null:
			ground = MarchGround.of(repo, state)
		if not ground.enemies(code, foe) or LedgerLinks.province_now(repo, state,
				{"regiment_code": code}) in HouseContract.provinces_of(repo, state, family):
			continue
		Regiment.edit_of(state, code).service_part().cut_off = state.absolute_day()
		var line := {"regiment": code, "foe": foe}
		if __shut(repo, state, code, home_m(repo, state, code), ground):
			line["town"] = __refuge(repo, state, code, ground)
		(told.get_or_add(family, []) as Array).append(line)
	for family: String in told:
		MissiveLog.add(repo, state, MissiveWriter.cut_off(repo, state, family, told[family]))


## Where a cut-off regiment goes today, whole metres: home unless an enemy stands there, else the
## nearest town the realm holds; STAY to wait where it is.
static func goal_m(repo: DataRepository, state: GameState, code: String, ground: MarchGround) -> Vector2i:
	var home := home_m(repo, state, code)
	if not __shut(repo, state, code, home, ground):
		return home
	var town := __refuge(repo, state, code, ground)
	var standing := (state.regiments[code] as Regiment).order != ArmySystem.ORDER_MARCH
	if town == "" or (standing and __stands_at(repo, state, code, town)):
		return STAY
	return ArmyGround.town_point_m(repo, town)


## Its home town's point, whole metres; STAY for a regiment with no known home town.
static func home_m(repo: DataRepository, state: GameState, code: String) -> Vector2i:
	var town := HouseLevies.home_town(repo, state, code)
	return ArmyGround.town_point_m(repo, town) if repo.burgs.has(town) else STAY


## The nearest town the realm holds, one it took abroad too, that is not besieged and where no enemy
## stands; "" for none.
static func __refuge(repo: DataRepository, state: GameState, code: String, ground: MarchGround) -> String:
	var here := Units.at_m(repo, state, code)
	var realm := repo.resolve_realm("player_realm")
	var near: Array = []
	for town: String in repo.burgs:
		near.append([MarchClearance.dist2(here, ArmyGround.town_point_m(repo, town)), town])
	near.sort()
	for pair: Array in near:
		var town := String(pair[1])
		if ArmyGround.holds(repo, state, realm, town) and not SiegeSystem.besieged(repo, state, town) \
				and not __shut(repo, state, code, ArmyGround.town_point_m(repo, town), ground):
			return town
	return ""


static func __stands_at(repo: DataRepository, state: GameState, code: String, town: String) -> bool:
	return ArmyGround.camped_by(repo, state, code) == town \
		or ArmyTerrain.town_of(repo, Units.row(repo, code, state), state) == town


## Whether an enemy standing still, alone or in a clump of units, holds the ground at `to`: the march
## there would end before him, as MarchClearance.clearance rules.
static func __shut(repo: DataRepository, state: GameState, code: String, to: Vector2i, ground: MarchGround) -> bool:
	var me := ground.unit(code)
	if me == null:
		return false
	var limit := 3 * (me.radius + ground.widest) + 8
	var enemies: Array = []   # indices into the two below
	var centres: Array = []
	var reaches: Array = []
	for other: MarchGround.Unit in ground.units:
		if other == me or other.marching or MarchClearance.dist2(other.at, to) > 4 * limit * limit:
			continue
		if ground.enemies(code, other.code):
			enemies.append(centres.size())
		centres.append(other.at)
		reaches.append(me.radius + other.radius)
	for i: int in enemies:
		var round_him := MarchClearance.clump(i, centres, reaches, limit)
		if MarchClearance.in_hull(MarchClearance.hull_of(round_him.map(func(k: int) -> Vector2i: return centres[k]),
				round_him.map(func(k: int) -> int: return reaches[k])), to):
			return true
	return false
