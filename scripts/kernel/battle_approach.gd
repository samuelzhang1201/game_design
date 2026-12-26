class_name BattleApproach
extends RefCounted
## How near two foes come before they face each other. Where one of them comes on toward the other
## over open ground, they draw up as soon as they see each other (`battle_sight_km`): both halt, and
## the stand-off's lines are laid between them. All others meet at `battle_contact_km`: a garrison,
## which waits at its town; whoever is on his way out or home, and whoever rides after him; two who
## both stand where they are; and foes with closed ground between them.


## How far apart two foes may draw up, whole metres. With no stand-off there is nothing to draw up for.
static func sight_m(repo: DataRepository) -> int:
	if int(repo.bal("battle_standoff_days")) <= 0:
		return contact_m(repo)
	return maxi(contact_m(repo), roundi(repo.bal("battle_sight_km") * 1000.0))


static func contact_m(repo: DataRepository) -> int:
	return roundi(repo.bal("battle_contact_km") * 1000.0)


## Whether the crown's `own` and the foe `foe`, farther apart than contact, draw up against each other
## where they stand.
static func faces(repo: DataRepository, state: GameState, own: String, foe: String) -> bool:
	return faces_from(repo, state, own, foe, Units.at_m(repo, state, own), way_of(state, own))


## `faces` for `own` standing at `at` and going `way` (ZERO: it stands), as a forecast of its march asks.
static func faces_from(repo: DataRepository, state: GameState, own: String, foe: String, at: Vector2i, way: Vector2) -> bool:
	var there := Units.at_m(repo, state, foe)
	if not MapCoords.within_m(at, there, sight_m(repo)) \
			or not (comes_on(repo, way, at, there) or comes_on(repo, way_of(state, foe), there, at)) \
			or not draws_up(state, own) or not draws_up(state, foe) \
			or ArmyGround.garrison_town(repo, state, own) != "":
		return false
	var grid := MarchPath.of_pack(repo)
	return grid == null or grid.clear(at, there, [grid.cell_of(at), grid.cell_of(there)])


## Whether a march going `way` from `at` leads toward `there`: within `battle_sight_ahead_deg` of the
## straight way to him.
static func comes_on(repo: DataRepository, way: Vector2, at: Vector2i, there: Vector2i) -> bool:
	return way != Vector2.ZERO and at != there \
		and absf(way.angle_to(Vector2(there - at))) <= deg_to_rad(repo.bal("battle_sight_ahead_deg"))


## The way `code` goes today, along the next stretch of its road; ZERO for one that stands or packs.
static func way_of(state: GameState, code: String) -> Vector2:
	var entry := Units.record(state, code)
	if entry == null or entry.order != ArmySystem.ORDER_MARCH \
			or not CampSystem.can_march_entry(entry, state.absolute_day()):
		return Vector2.ZERO
	for point: Vector2i in ArmyRoute.path_of(entry):
		if point != entry.at():
			return Vector2(point - entry.at())
	return Vector2.ZERO


## Whether `code` would go to a line of battle in the open: it is not on its way out of a battle or
## home, keeps no town, and fights for none.
static func draws_up(state: GameState, code: String) -> bool:
	var entry := Units.record(state, code)
	if entry == null or entry.tie.battle_retreat or entry.tie.disengaging != 0 or entry.garrison_of != "":
		return false
	if entry.host != "" and state.ai_hosts.has(entry.host):
		var mode := HostMind.of(state, entry.host).mode
		if mode in HostMind.HOMEWARD or mode == HostMind.MODE_HOLD:
			return false
	var battle := Battle.of(state, code)
	return battle == null or battle.town == ""


## The field battle in sight of `own` or `foe` that they join instead of opening one beside it: the
## earliest with a unit of either side's line that near; null for none.
static func battle_in_sight(repo: DataRepository, state: GameState, own: String, foe: String) -> Battle:
	var reach := sight_m(repo)
	var here: Array[Vector2i] = [Units.at_m(repo, state, own), Units.at_m(repo, state, foe)]
	var out: Battle = null
	for battle: Battle in state.battles:
		if battle.town != "" or (out != null and battle.id > out.id):
			continue
		if (battle.att.units + battle.def.units).any(func(code: String) -> bool:
				return draws_up(state, code) and here.any(func(at: Vector2i) -> bool:
					return MapCoords.within_m(at, Units.at_m(repo, state, code), reach))):
			out = battle
	return out


## How much of the day goes by, 0 to 1, before the regiment `code`, which walks `day_m` metres a day and
## goes the way `walked` from `from`, draws up against, or runs into, one of the foes it sees (`seen`,
## where they stand today): the same tactical steps as the day itself takes.
static func share_before_foes(repo: DataRepository, state: GameState, code: String, from: Vector2i,
		walked: MarchWalk, day_m: int, seen: Array) -> float:
	if seen.is_empty() or Battle.of(state, code) != null or not Units.can_fight(repo, state, code):
		return 1.0
	var road := PackedVector2Array([Vector2(from)] + (walked.passed + [walked.at]).map(func(point: Vector2i) -> Vector2: return Vector2(point)))
	var steps := int(repo.bal("battle_substeps"))
	var length := maxf(MarchRoute.length_from(from, walked.passed + [walked.at]), 1.0)
	var contact := contact_m(repo)
	var before := Vector2(from)
	for step: int in range(1, steps):
		var share := float(step) / steps
		var at := MarchRoute.along(road, minf(day_m * share / length, 1.0))
		var stands := Vector2i(at.round())
		for foe: String in seen:
			if MapCoords.within_m(stands, Units.at_m(repo, state, foe), contact) \
					or faces_from(repo, state, code, foe, stands, at - before):
				return share
		before = at
	return 1.0
