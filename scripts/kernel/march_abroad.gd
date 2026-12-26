class_name MarchAbroad
extends RefCounted
## Whether a march leaves the realm: what the council judges a march by (the `abroad` variant of
## ARMY_MARCH, data/realm/action_signatures.csv). The defence of the realm is no choice about war,
## so a march to the realm's own land, or at a host that stands on it, moves nobody.


## Whether any of `places` (pack px: a march's end and its waypoints) is another realm's land.
static func leads(repo: DataRepository, state: GameState, places: Array) -> bool:
	return places.any(func(at: Vector2) -> bool: return __foreign(repo, state, at))


## Nobody's ground, the sea among it, is not foreign, and neither is a province that holds a town
## taken from the realm: whoever goes there goes to win it back.
static func __foreign(repo: DataRepository, state: GameState, at: Vector2) -> bool:
	var province := MapManors.province_at(repo, MapTarget.point(at), state)
	if province == "" or MapOwnership.province_is_players(repo, state, province):
		return false
	var ours := repo.resolve_realm("player_realm")
	for town: String in state.occupations:
		if state.occupations[town].from == ours and repo.province_of_burg(town) == province:
			return false
	return true
