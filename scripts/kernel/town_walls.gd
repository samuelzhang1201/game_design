class_name TownWalls
extends RefCounted
## What a town is defended by, and the walls the crown pays for (GAME_RULES.md, "Sieges and raids").
##
## works_of() is the one way to ask for a town's works: the pack says what each begins with
## (Burg.works, Burg.has_walls, which nothing else asks), GameState.town_walls what the crown has
## added. A wall in building is no wall yet.
##
## Only an open town the player's realm holds can be walled (`TOWN_WALL`), one wall for good: it
## stays with the town, whoever takes it. A day under siege, or on which the realm does not hold the
## town, brings the work no further.


## The town's best works: "citadel", "walls", or "town" for neither. `state` null: as the pack begins.
static func works_of(repo: DataRepository, state: GameState, town: String) -> String:
	var burg: Burg = repo.burgs.get(town)
	if burg == null:
		return "town"
	var works := burg.works()
	return "walls" if works == "town" and __stands(state, town) else works


## Whether walls or a citadel stand round it.
static func is_fortified(repo: DataRepository, state: GameState, town: String) -> bool:
	return works_of(repo, state, town) != "town"


## Whether it has a town wall, with or without a citadel (a citadel alone has none).
static func has_walls(repo: DataRepository, state: GameState, town: String) -> bool:
	return repo.burgs.has(town) and (repo.burgs[town].has_walls() or __stands(state, town))


## The wall the crown is building round it, null for none. Read only.
static func in_building(state: GameState, town: String) -> TownWall:
	var wall: TownWall = state.town_walls.get(town) if state != null else null
	return wall if wall != null and not wall.stands() else null


## The marks of its card (resource_icons.csv): the pack's, and the wall the crown has built.
static func features_of(repo: DataRepository, state: GameState, town: String) -> Array[String]:
	var out: Array[String] = repo.burgs[town].features.duplicate()
	if not "walls" in out and has_walls(repo, state, town):
		out.append("walls")
	return out


## The towns where a wall the crown paid for stands, in code order: what a drawing of the towns turns with.
static func standing(state: GameState) -> Array[String]:
	var out: Array[String] = []
	out.assign(state.town_walls.keys().filter(func(town: String) -> bool: return __stands(state, town)))
	out.sort()
	return out


## Why `town` cannot be walled today, or Msg.ok(); its price is the order's to ask.
static func refusal(repo: DataRepository, state: GameState, town: String) -> Dictionary:
	if not __is_ours(repo, state, town):
		return Msg.make("order.refused.not_realm_town")
	if in_building(state, town) != null:
		return Msg.make("order.refused.wall_in_building", {"town": town, "days": in_building(state, town).days_left()})
	if is_fortified(repo, state, town):
		return Msg.make("order.refused.town_walled", {"town": town})
	if Siege.at_town(state, town) != null:
		return Msg.make("order.refused.wall_besieged", {"town": town})
	return Msg.ok()


## The town that can be walled today and lies nearest to one of the raider realm's, "" for none.
static func most_exposed(repo: DataRepository, state: GameState) -> String:
	var raider := repo.resolve_realm("raider_realm")
	var theirs := repo.burgs.keys().filter(func(town: String) -> bool: return MapOwnership.town_holder(repo, state, town) == raider)
	var nearest := ""
	var least := INF
	var towns := repo.burgs.keys()
	towns.sort()
	for town: String in towns:
		if not Msg.is_ok(refusal(repo, state, town)):
			continue
		for other: String in theirs:
			var far := repo.burgs[town].at.distance_squared_to(repo.burgs[other].at)
			if far < least:
				least = far
				nearest = town
	return nearest


## Begins a wall round `town`, which refusal() lets be walled: town_wall_days of work.
static func begin(repo: DataRepository, state: GameState, town: String) -> void:
	state.town_walls[town] = TownWall.new(state.absolute_day(), int(repo.bal("town_wall_days")))


## One day's work on every wall in building. Returns the towns whose wall stands with it, in code order.
static func work_day(repo: DataRepository, state: GameState) -> Array[String]:
	var towns: Array[String] = []
	towns.assign(state.town_walls.keys().filter(func(town: String) -> bool:
		return in_building(state, town) != null and __is_ours(repo, state, town) and Siege.at_town(state, town) == null))
	towns.sort()
	return towns.filter(func(town: String) -> bool: return TownWall.edit_of(state, town).work(state.absolute_day()))


static func __stands(state: GameState, town: String) -> bool:
	return state != null and state.town_walls.has(town) and state.town_walls[town].stands()


static func __is_ours(repo: DataRepository, state: GameState, town: String) -> bool:
	return repo.burgs.has(town) and MapOwnership.town_holder(repo, state, town) == repo.resolve_realm("player_realm")
