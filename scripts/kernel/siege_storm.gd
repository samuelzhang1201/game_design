class_name SiegeStorm
extends RefCounted
## How a town is stormed: which of a host's columns go in, which defenders meet them, and how
## the stormers reach them; when a town can be stormed at all, and when a host wants to.
## SiegeSystem owes the storm and says what it wins.

const BEARINGS: Array[int] = [0, 30, -30, 60, -60, 90, -90, 120, -120, 150, -150, 180]


## Whether the town of `rec` can be stormed: an open town at any time, walls and a citadel by a
## breach or by ladders.
static func possible(repo: DataRepository, state: GameState, rec: Siege) -> bool:
	return rec.breach or SiegeTactics.ladders_ready(repo, state, rec)


## Whether the leading host of record `id` storms its town tomorrow. The town can be stormed, and
## either it starves, or the host has waited its doctrine's storm_rest_days since it sat down or last
## stormed and its odds are at least the doctrine's storm_odds_permille.
static func wanted(repo: DataRepository, state: GameState, id: String) -> bool:
	var rec: Siege = state.sieges[id]
	if not possible(repo, state, rec):
		return false
	if SiegeSystem.starving(repo, state, rec.town):
		return true
	var doctrine := HostMind.doctrine_of(repo, state, SiegeGround.lead_of(repo, state, rec.town))
	return rec.quiet_days >= doctrine.storm_rest_days and odds(repo, state, id) >= doctrine.storm_odds_permille


## The besiegers' odds, per mille, if record `id`'s town were stormed now: those who would go in, up
## to battle_max_units, against all its defenders behind the works as they stand.
static func odds(repo: DataRepository, state: GameState, id: String) -> int:
	var def := 0
	for code: String in ArmyGround.defenders_of(repo, state, state.sieges[id].town):
		def += __power(repo, state, id, code, false)
	return BattleRounds.odds_permille(__storm_power(repo, state, id), def)


## The same odds as the crown's commander before the town reckons them: each defender counts for the
## men he is seen to have (Sight.about), not for those he has. -1 when nobody defends it.
static func known_odds(repo: DataRepository, state: GameState, id: String) -> int:
	var def := 0
	for code: String in ArmyGround.defenders_of(repo, state, state.sieges[id].town):
		var men := Sight.men_of(repo, state, code)
		if men > 0:
			var seen := Sight.about(repo, men, int(repo.bal("player_sight_estimate_quality")), 0)
			@warning_ignore("integer_division")  # whole power
			def += __power(repo, state, id, code, false) * seen / men
	return BattleRounds.odds_permille(__storm_power(repo, state, id), def) if def > 0 else -1


static func __storm_power(repo: DataRepository, state: GameState, id: String) -> int:
	var power := 0
	for code: String in __stormers(repo, state, id).slice(0, int(repo.bal("battle_max_units"))):
		power += __power(repo, state, id, code, true)
	return power


static func __power(repo: DataRepository, state: GameState, id: String, code: String, storms: bool) -> int:
	return int(BattleStrength.unit(repo, state, code, storms, [], -1, 0, state.sieges[id].town).get("power", 0))


## The day's storms: every record whose assault flag is up, a host's or the crown's, sends its
## columns in, then the stormers of every battle at a town come up to the defenders.
static func day(repo: DataRepository, state: GameState, events: Array) -> void:
	var ids: Array = state.sieges.keys()
	ids.sort()
	for id: String in ids:
		if state.sieges[id].assault:
			__send(repo, state, id, events)


## The record's free stationed columns go in together, nearest to the town first, each against
## the defender nearest to it, seat or camp, whom fewer than battle_storm_columns already strike
## (`__spread`): a camp in the way is stormed before the town behind it. All of them fight
## one battle, up to battle_max_units a side; a defender nobody goes for is not in it, and a column
## over the number waits its turn. Whoever fled a battle neither storms nor is stormed until its
## days are out (BattleBreak.let_go), and a column too worn to stand goes in only when no other can.
static func __send(repo: DataRepository, state: GameState, id: String, events: Array) -> void:
	var town: String = state.sieges[id].town
	var guards: Array = ArmyGround.defenders_of(repo, state, town).filter(__free.bind(repo, state))
	for column: String in __stormers(repo, state, id):
		var battle := BattleContacts.battle_at(state, town)
		if battle != null and not BattleContacts.has_room(repo, state, battle, "att"):
			break
		var full: bool = battle != null and not BattleContacts.has_room(repo, state, battle, "def")
		for guard: String in __spread(repo, state, battle, __by_distance(repo, state, guards, Units.at_m(repo, state, column))):
			var held := Battle.of(state, guard)
			var inside: bool = held != null and held == battle
			if not inside and (full or held != null):
				continue
			if __go_in(repo, state, battle, town, column, guard, events):
				break


## The columns of record `id` that would go in, nearest to the town first: the free stationed ones
## that fight nowhere, the worn only when there is no other.
static func __stormers(repo: DataRepository, state: GameState, id: String) -> Array:
	var columns := __by_distance(repo, state, SiegeGround.stationed(repo, state, id).filter(__free.bind(repo, state)).filter(
		func(c: String) -> bool: return Battle.of(state, c) == null), MapManors.town_point_m(repo, state.sieges[id].town))
	var fresh := columns.filter(func(c: String) -> bool: return not BattleBreak.worn(repo, state, c))
	return columns if fresh.is_empty() else fresh


static func __free(code: String, repo: DataRepository, state: GameState) -> bool:
	return Units.can_fight(repo, state, code) and state.absolute_day() > Units.record(state, code).tie.let_go_until


## `guards` with those whom battle_storm_columns attackers of `battle` can strike moved to the end.
static func __spread(repo: DataRepository, state: GameState, battle: Battle, guards: Array) -> Array:
	var most := int(repo.bal("battle_storm_columns"))
	var taken := guards.filter(func(guard: String) -> bool:
		return (battle.att.units if battle != null else []).filter(func(code: String) -> bool:
			return BattleEngagement.reaches(repo, state, code, guard)).size() >= most)
	return guards.filter(func(guard: String) -> bool: return not guard in taken) + taken


## `column` marches from its camp to the ground beside `guard`, front to him, and the two enter
## the battle there (it is opened where `battle` is null). Whether it went in; one with no open
## ground beside him keeps its camp.
static func __go_in(repo: DataRepository, state: GameState, battle: Battle, town: String, column: String,
		guard: String, events: Array) -> bool:
	var entry := Units.record(state, column)
	var from := Units.at_m(repo, state, column)
	var before := entry.facing_deg if entry.facing_deg >= 0 else -1
	var spot := __beside(repo, state, column, guard)
	if spot.is_empty():
		return false
	if battle != null and Battle.of(state, guard) == null \
			and not BattleContacts.join_event(repo, state, battle, guard, events):
		return false
	__place(state, column, spot["at"], int(spot["facing_deg"]))
	if __open_battle(repo, state, town, column, guard, events) if battle == null \
			else BattleContacts.join_event(repo, state, battle, column, events):
		return true
	__place(state, column, from, before)
	return false


static func __open_battle(repo: DataRepository, state: GameState, town: String, column: String, guard: String, events: Array) -> bool:
	if Units.is_foe(state, column):
		return BattleContacts.start_battle(repo, state, guard, column, town, events)
	return BattleContacts.start_battle(repo, state, column, guard, town, events, true)


## Stand unit `code` at `at`, facing `face` degrees (below 0: nowhere yet).
static func __place(state: GameState, code: String, at: Vector2i, face: int) -> void:
	var entry := Regiment.edit_of(state, code)
	entry.x_m = at.x
	entry.y_m = at.y
	entry.facing_deg = face
	if face < 0:
		entry.unset("facing_deg")


## The attackers of `battle`, fought at a town, come up to its defenders: a unit that attacks
## on its side's order and has no foe within its reach marches from its camp to the ground beside
## the nearest one, the same day. One that finds no open ground there stays where it is.
static func close_in(repo: DataRepository, state: GameState, battle: Battle) -> void:
	if battle.town == "" or battle.pending_round != null:
		return
	for code: String in __by_distance(repo, state, battle.att.units, MapManors.town_point_m(repo, battle.town)):
		var action := BattleRounds.unit_action(repo, state, battle, code)
		if action.kind == "attack" and action.task_id == "" and not battle.ground.reserves.has(code) \
				and BattleEngagement.stands(repo, state, battle, code):
			__come_up(repo, state, battle, code)


static func __come_up(repo: DataRepository, state: GameState, battle: Battle, code: String) -> void:
	var foes := __by_distance(repo, state, (battle.def.units as Array).filter(
		func(foe: String) -> bool: return BattleEngagement.stands(repo, state, battle, foe)), Units.at_m(repo, state, code))
	if foes.any(func(foe: String) -> bool: return BattleEngagement.reaches(repo, state, code, foe)):
		return
	for foe: String in foes:
		var spot := __beside(repo, state, code, foe)
		if not spot.is_empty():
			__place(state, code, spot["at"], int(spot["facing_deg"]))
			return


## Whether `code` is in the battle at `town` and stands at its walls: its block touches the town's
## reach, or the block on its seat.
static func at_walls(repo: DataRepository, state: GameState, town: String, code: String) -> bool:
	var battle := BattleContacts.battle_at(state, town)
	if battle == null or Battle.side_of(battle, code) == "":
		return false
	var at := Units.at_m(repo, state, code)
	var point := MapManors.town_point_m(repo, town)
	@warning_ignore("integer_division")
	var reach := int(CampSlots.town_reach_m(repo, town)) + BattleCells.cell_m(repo) / 2
	return MapCoords.within_m(at, point, reach) or BattleCells.touch(repo, at, point)


## Where `code` strikes `foe` from, front to him: `{at, facing_deg}`. Of the open places round him,
## half its reach from his block so that rounding never takes the pair out of it, the one that
## fewest other blocks of a battle stand on, and of those the nearest to `code`. {} when none is open.
static func __beside(repo: DataRepository, state: GameState, code: String, foe: String) -> Dictionary:
	var from := Units.at_m(repo, state, code)
	var at := Units.at_m(repo, state, foe)
	var cell := BattleCells.cell_m(repo)
	@warning_ignore("integer_division")
	var gap := cell + (BattleEngagement.reach_m(repo, state, code) - cell) / 2
	var grid := MarchPath.of_pack(repo)
	var bearing := Vector2(from - at).normalized() if from != at else Vector2.RIGHT
	var others: Array[Vector2i] = []
	for battle: Battle in state.battles:
		for other: String in battle.att.units + battle.def.units:
			if other != code and other != foe:
				others.append(Units.at_m(repo, state, other))
	var ranked: Array = []
	for turn: int in BEARINGS:
		var away := bearing.rotated(deg_to_rad(turn))
		var spot := at + Vector2i((away * gap).round())
		if grid == null or (grid.clear(spot, spot) and grid.joins(from, spot)):
			var crowd := others.filter(func(other: Vector2i) -> bool: return MapCoords.dist2(spot, other) < cell * cell).size()
			ranked.append([crowd, MapCoords.dist2(spot, from), spot.x, spot.y, MapCoords.facing_deg(-away)])
	ranked.sort()
	return {} if ranked.is_empty() else {"at": Vector2i(int(ranked[0][2]), int(ranked[0][3])), "facing_deg": int(ranked[0][4])}


## `codes` by distance from `point`, ties in code order.
static func __by_distance(repo: DataRepository, state: GameState, codes: Array, point: Vector2i) -> Array:
	var ranked: Array = codes.map(func(code: String) -> Array:
		return [MapCoords.dist2(Units.at_m(repo, state, code), point), code])
	ranked.sort()
	return ranked.map(func(r: Array) -> String: return r[1])
