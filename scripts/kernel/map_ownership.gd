class_name MapOwnership
extends RefCounted
## Who holds which province. The map pack ships the *starting* ownership; conquest moves it. The
## province is the unit territory changes hands in. What the borders look like as a result:
## RealmBorders.
##
## GameState.province_owner holds only the provinces that have MOVED; an
## absent province still belongs to whoever the pack says. That keeps saves
## small, and means a pack swap re-reads starting ownership rather than inheriting
## the last map's.
##
## Kernel-pure: no Nodes, no RNG, no wall clock.

## The kingdom holding `province_code` right now: the campaign's override if
## there is one, else the pack's own kingdom_code, else "".
static func owner_of(data: DataRepository, state: GameState,
		province_code: String) -> String:
	return holder_in(data, state.province_owner if state != null else {}, province_code)


## The kingdom holding `province_code` when the provinces in `province_owner` (province -> kingdom)
## have moved.
static func holder_in(data: DataRepository, province_owner: Dictionary, province_code: String) -> String:
	if province_owner.has(province_code):
		return String(province_owner[province_code])
	return data.provinces[province_code].kingdom_code if data.provinces.has(province_code) else ""


## Every province a kingdom holds, in pack order so the result is stable.
static func provinces_of(data: DataRepository, state: GameState,
		kingdom_code: String) -> Array[String]:
	var out: Array[String] = []
	for code: String in data.provinces:
		if owner_of(data, state, code) == kingdom_code:
			out.append(code)
	return out


## The kingdoms that hold a province while those in `province_owner` have moved, in the pack's order.
static func holders_in(data: DataRepository, province_owner: Dictionary) -> Array[String]:
	var holding := {}
	for code: String in data.provinces:
		holding[holder_in(data, province_owner, code)] = true
	var out: Array[String] = []
	out.assign(data.kingdoms.keys().filter(func(k: String) -> bool: return holding.has(k)))
	return out


## The realms there are now, in the pack's order: each that holds a province or has a regiment in the
## field against the crown. A list of realms that a player or the model meets is made from this and
## not from the pack's kingdoms, one of which has neither until something gives it land: the rebels'.
static func realms_in_play(data: DataRepository, state: GameState) -> Array[String]:
	var there := {}
	for k in holders_in(data, state.province_owner):
		there[k] = true
	for code in state.foes:
		if state.army_roster.has(code):
			there[state.army_roster[code].kingdom_code] = true
	var out: Array[String] = []
	out.assign(data.kingdoms.keys().filter(func(k: String) -> bool: return there.has(k)))
	return out


## Move one province to a new kingdom. Carries a reason, like every other
## state change in the kernel — a border that moved without one is a border
## nobody can explain later. Returns false when nothing changed.
static func set_owner(data: DataRepository, state: GameState,
		province_code: String, kingdom_code: String, reason: Variant) -> bool:
	if not data.provinces.has(province_code):
		return false
	if not data.kingdoms.has(kingdom_code):
		return false
	var before := owner_of(data, state, province_code)
	if before == kingdom_code:
		return false
	state.province_owner[province_code] = kingdom_code
	ChangeLog.add(state.territory_log, Change.Entry.of(state.tick, province_code, "", reason).between(before, kingdom_code))
	return true


## The provinces of a kingdom's largest piece of land: those it holds that touch one another
## (MapManors.province_neighbours), the piece with the most ground. In the pack's order.
static func largest_piece(data: DataRepository, state: GameState, kingdom_code: String) -> Array[String]:
	var touching := MapManors.province_neighbours(data)
	var held := provinces_of(data, state, kingdom_code)
	var best: Array[String] = []
	var seen := {}
	for first in held:
		if seen.has(first):
			continue
		var piece: Array[String] = [first]
		seen[first] = true
		var walked := 0
		while walked < piece.size():
			for other: String in touching.get(piece[walked], []):
				if other in held and not seen.has(other):
					seen[other] = true
					piece.append(other)
			walked += 1
		if ground_of(data, piece) > ground_of(data, best):
			best = piece
	return best


## The ground of `provinces`, in square pixels of the pack.
static func ground_of(data: DataRepository, provinces: Array[String]) -> float:
	var sum := 0.0
	for code in provinces:
		var area := absf(float(data.provinces[code].area))
		sum += area if area > 0.0 else 1.0
	return sum


## Where a kingdom's name belongs: the area-weighted centre of its largest piece
## of land, so the label recentres when territory changes hands and never stands on
## the ground between two pieces. Falls back to the pack's own kingdom centre for one without land.
static func label_anchor(data: DataRepository, state: GameState,
		kingdom_code: String) -> Vector2:
	var piece := largest_piece(data, state, kingdom_code)
	if piece.is_empty():
		return data.kingdoms[kingdom_code].at if data.kingdoms.has(kingdom_code) else Vector2.ZERO
	var sum := Vector2.ZERO
	for code in piece:
		var one: Array[String] = [code]
		sum += data.provinces[code].at * ground_of(data, one)
	return sum / ground_of(data, piece)


## The kingdom holding `town` now: its occupier (GameState.occupations), else
## its province's owner; "" for no such town.
static func town_holder(repo: DataRepository, state: GameState, town: String) -> String:
	if state != null and state.occupations.has(town):
		return state.occupations[town].occupier
	return owner_of(repo, state, repo.burgs[town].province_code) if repo.burgs.has(town) else ""


## Whether the player's realm holds the province NOW.
static func province_is_players(repo: DataRepository, state: GameState,
		province_code: String) -> bool:
	return owner_of(repo, state, province_code) == repo.resolve_realm("player_realm")
