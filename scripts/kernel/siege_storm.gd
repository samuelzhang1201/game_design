class_name SiegeStorm
extends RefCounted
## How a town is stormed: which of a host's columns go in, which defenders meet them, and how
## the stormers reach them. SiegeSystem says when a storm is owed and what it wins.

const BEARINGS: Array[int] = [0, 30, -30, 60, -60, 90, -90, 120, -120, 150, -150, 180]


## The day's storms: every record whose assault flag is up and that a host besieges sends its
## columns in, then the stormers of every battle at a town come up to the defenders.
static func day(repo: DataRepository, state: GameState, events: Array) -> void:
	var ids: Array = state.sieges.keys()
	ids.sort()
	for id: String in ids:
		var rec: Siege = state.sieges[id]
		if rec.assault and not rec.hosts.is_empty():
			__send(repo, state, id, events)


## The record's free stationed columns go in together, nearest to the town first, each against
## the defender nearest to it, seat or camp, whom fewer than battle_storm_columns already strike
## (`__spread`): a camp in the way is stormed before the town behind it. All of them fight
## one battle, up to battle_max_units a side; a defender nobody goes for is not in it, and a column
## over the number waits its turn. Whoever fled a battle neither storms nor is stormed until its
## days are out (BattleBreak.let_go), and a column too worn to stand goes in only when no other can.
static func __send(repo: DataRepository, state: GameState, id: String, events: Array) -> void:
	var town: String = state.sieges[id].town
	var point := ArmyGround.town_point_m(repo, town)
	var free := func(c: String) -> bool: return Units.can_fight(repo, state, c) \
		and state.absolute_day() > Units.record(state, c).tie_read().let_go_until
	var columns := __by_distance(repo, state, SiegeSystem.stationed(repo, state, id).filter(free).filter(
		func(c: String) -> bool: return BattleSystem.battle_of(state, c).is_empty()), point)
	var fresh := columns.filter(func(c: String) -> bool: return not BattleBreak.worn(repo, state, c))
	if not fresh.is_empty():
		columns = fresh
	var guards: Array = SiegeSystem.defenders_of(repo, state, town).filter(free)
	for column: String in columns:
		var battle := BattleContacts.battle_at(state, town)
		if not battle.is_empty() and not BattleContacts.has_room(repo, state, battle, "att"):
			break
		var full: bool = not battle.is_empty() and not BattleContacts.has_room(repo, state, battle, "def")
		for guard: String in __spread(repo, state, battle, __by_distance(repo, state, guards, Units.at_m(repo, state, column))):
			var held := BattleSystem.battle_of(state, guard)
			var inside: bool = not held.is_empty() and held == battle
			if not inside and (full or not held.is_empty()):
				continue
			if __go_in(repo, state, battle, town, column, guard, events):
				break


## `guards` with those whom battle_storm_columns attackers of `battle` can strike moved to the end.
static func __spread(repo: DataRepository, state: GameState, battle: Dictionary, guards: Array) -> Array:
	var most := int(repo.bal("battle_storm_columns"))
	var taken := guards.filter(func(guard: String) -> bool:
		return (battle.get("att", []) as Array).filter(func(code: String) -> bool:
			return BattleEngagement.reaches(repo, state, code, guard)).size() >= most)
	return guards.filter(func(guard: String) -> bool: return not guard in taken) + taken


## `column` marches from its camp to the ground beside `guard`, front to him, and the two enter
## the battle there (it is opened where `battle` is empty). Whether it went in; one with no open
## ground beside him keeps its camp.
static func __go_in(repo: DataRepository, state: GameState, battle: Dictionary, town: String, column: String,
		guard: String, events: Array) -> bool:
	var entry := Units.record(state, column)
	var from := Units.at_m(repo, state, column)
	var before := entry.facing_deg if entry.holds("facing_deg") else -1
	var spot := __beside(repo, state, column, guard)
	if spot.is_empty():
		return false
	if not battle.is_empty() and BattleSystem.battle_of(state, guard).is_empty() \
			and not BattleContacts.join_event(repo, state, battle, guard, events):
		return false
	__place(state, column, spot["at"], int(spot["facing_deg"]))
	if BattleContacts.start_battle(repo, state, guard, column, town, events) if battle.is_empty() \
			else BattleContacts.join_event(repo, state, battle, column, events):
		return true
	__place(state, column, from, before)
	return false


## Stand unit `code` at `at`, facing `face` degrees (below 0: nowhere yet).
static func __place(state: GameState, code: String, at: Vector2i, face: int) -> void:
	var entry := Regiment.edit_of(state, code)
	entry.x_m = at.x
	entry.y_m = at.y
	entry.set_facing_deg(face)
	if face < 0:
		entry.clear("facing_deg")


## The attackers of `battle`, fought at a town, come up to its defenders: a unit that attacks
## on its side's order and has no foe within its reach marches from its camp to the ground beside
## the nearest one, the same day. One that finds no open ground there stays where it is.
static func close_in(repo: DataRepository, state: GameState, battle: Dictionary) -> void:
	if String(battle.get("town", "")) == "" or not (battle.get("pending_round", {}) as Dictionary).is_empty():
		return
	for code: String in __by_distance(repo, state, battle["att"], ArmyGround.town_point_m(repo, String(battle["town"]))):
		var action := BattleRounds.unit_action(repo, state, battle, code)
		if action["kind"] == "attack" and action["task_id"] == "" and not battle.get("reserves", {}).has(code) \
				and BattleEngagement.stands(repo, state, battle, code):
			__come_up(repo, state, battle, code)


static func __come_up(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> void:
	var foes := __by_distance(repo, state, (battle["def"] as Array).filter(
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
	if battle.is_empty() or BattleRules.side_of(battle, code) == "":
		return false
	var at := Units.at_m(repo, state, code)
	var point := ArmyGround.town_point_m(repo, town)
	@warning_ignore("integer_division")
	var reach := int(ArmyGround.town_reach_m(repo, town)) + BattleCells.cell_m(repo) / 2
	return Units.within(at, point, reach) or BattleCells.touch(repo, at, point)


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
	for battle: Dictionary in state.battles:
		for other: String in battle["att"] + battle["def"]:
			if other != code and other != foe:
				others.append(Units.at_m(repo, state, other))
	var ranked: Array = []
	for turn: int in BEARINGS:
		var away := bearing.rotated(deg_to_rad(turn))
		var spot := at + Vector2i((away * gap).round())
		if grid == null or (grid.clear(spot, spot) and grid.joins(from, spot)):
			var crowd := others.filter(func(other: Vector2i) -> bool: return MarchClearance.dist2(spot, other) < cell * cell).size()
			ranked.append([crowd, MarchClearance.dist2(spot, from), spot.x, spot.y, WarFront.facing_deg(-away)])
	ranked.sort()
	return {} if ranked.is_empty() else {"at": Vector2i(int(ranked[0][2]), int(ranked[0][3])), "facing_deg": int(ranked[0][4])}


## `codes` by distance from `point`, ties in code order.
static func __by_distance(repo: DataRepository, state: GameState, codes: Array, point: Vector2i) -> Array:
	var ranked: Array = codes.map(func(code: String) -> Array:
		return [MarchClearance.dist2(Units.at_m(repo, state, code), point), code])
	ranked.sort()
	return ranked.map(func(r: Array) -> String: return r[1])
