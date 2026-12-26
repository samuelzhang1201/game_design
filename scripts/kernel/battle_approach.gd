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
	return __faces_from(repo, state, own, foe, Units.at_m(repo, state, own), way_of(state, own),
		Units.at_m(repo, state, foe), way_of(state, foe))


## `faces` for `own` at `at` going `way` (ZERO: it stands), and `foe` at `there` going `his_way`.
static func __faces_from(repo: DataRepository, state: GameState, own: String, foe: String, at: Vector2i,
		way: Vector2, there: Vector2i, his_way: Vector2) -> bool:
	if not MapCoords.within_m(at, there, sight_m(repo)) \
			or not (comes_on(repo, way, at, there) or comes_on(repo, his_way, there, at)) \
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
## While the day runs it is the road it set out on (DayColumn): one sent another way walks it from tomorrow.
static func way_of(state: GameState, code: String) -> Vector2:
	var entry := Units.record(state, code)
	if entry != null and state.day_resolution != null and state.day_resolution.march_entries.has(code):
		entry = state.day_resolution.march_entries[code]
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


## How much of the day goes by, 0 to 1, before `own` draws up against, or runs into, one of the `foes`:
## the same tactical steps as the day itself takes.
static func share_before_foes(repo: DataRepository, state: GameState, own: MarchDay, foes: Array[MarchDay]) -> float:
	if foes.is_empty() or Battle.of(state, own.code) != null or not Units.can_fight(repo, state, own.code):
		return 1.0
	var steps := int(repo.bal("battle_substeps"))
	var contact := contact_m(repo)
	for step: int in range(1, steps):
		var share := float(step) / steps
		var before := float(step - 1) / steps
		var at := own.at(share)
		for foe: MarchDay in foes:
			var there := foe.at(share)
			if MapCoords.within_m(Vector2i(at.round()), Vector2i(there.round()), contact) \
					or __faces_from(repo, state, own.code, foe.code, Vector2i(at.round()), at - own.at(before),
						Vector2i(there.round()), there - foe.at(before)):
				return share
	return 1.0
