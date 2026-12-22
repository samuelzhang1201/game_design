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
		var rec: Dictionary = state.sieges[id]
		if int(rec["assault"]) == 1 and not (rec["hosts"] as Array).is_empty():
			__send(repo, state, id, events)


## The record's free stationed columns go in together, nearest to the town first, each against
## the defender nearest to it, seat or camp: a camp in the way is stormed before the town behind
## it. All of them fight one battle, up to battle_max_units a side; a defender nobody goes for
## is not in it, and a column over the number waits its turn.
static func __send(repo: DataRepository, state: GameState, id: String, events: Array) -> void:
	var town := String(state.sieges[id]["town"])
	var point := ArmyGround.town_point_m(repo, town)
	var columns := __by_distance(repo, state, SiegeSystem.stationed(repo, state, id).filter(
		func(c: String) -> bool: return Units.can_fight(repo, state, c) and BattleSystem.battle_of(state, c).is_empty()), point)
	var guards: Array = SiegeSystem.defenders_of(repo, state, town).filter(
		func(c: String) -> bool: return Units.can_fight(repo, state, c))
	for column: String in columns:
		var battle := BattleContacts.battle_at(state, town)
		var full: bool = not battle.is_empty() and (battle["def"] as Array).size() >= int(repo.bal("battle_max_units"))
		for guard: String in __by_distance(repo, state, guards, Units.at_m(repo, state, column)):
			var held := BattleSystem.battle_of(state, guard)
			var inside: bool = not held.is_empty() and held == battle
			if not inside and (full or not held.is_empty()):
				continue
			if __go_in(repo, state, battle, town, column, guard, events):
				break


## `column` marches from its camp to the nearest ground beside `guard` where its rows have room,
## front to him, and the two enter the battle there (it is opened where `battle` is empty).
## Whether it went in; one that finds no room keeps its camp.
static func __go_in(repo: DataRepository, state: GameState, battle: Dictionary, town: String, column: String,
		guard: String, events: Array) -> bool:
	var entry := Units.record(state, column)
	var post := Units.record(state, guard)
	var from := Units.at_m(repo, state, column)
	var before := entry.get("facing_deg", -1) as int
	var guard_face := int(post.get("facing_deg", WarFront.facing_deg(Vector2(from - Units.at_m(repo, state, guard)))))
	var foes := __rows_of(repo, state, battle, guard, guard_face)
	var apart := int(BattleGroups.piece(repo, state, column)["radius_m"]) + int(BattleGroups.piece(repo, state, guard)["radius_m"])
	for step: Array in __beside(repo, state, column, from, guard, foes):
		var face := int(step[3])
		var rows := __laid(repo, state, column, Vector2i.ZERO, face)
		var anchor := Vector2i(int(step[1]), int(step[2])) - rows[0]
		var points: Array[Vector2i] = []
		for row: Vector2i in rows:
			points.append(anchor + row)
		if points.any(func(p: Vector2i) -> bool: return foes.any(func(f: Vector2i) -> bool:
				return MarchClearance.dist2(p, f) < apart * apart)) or not BattleGroups.room(repo, state, column, points, from):
			continue
		post["facing_deg"] = guard_face
		if not battle.is_empty() and BattleSystem.battle_of(state, guard).is_empty() \
				and not BattleContacts.join_event(repo, state, battle, guard, events):
			return false
		__place(entry, anchor, face)
		if BattleContacts.start_battle(repo, state, guard, column, town, events) if battle.is_empty() \
				else BattleContacts.join_event(repo, state, battle, column, events):
			return true
		__place(entry, from, before)
	return false


## Stand a unit's `entry` at `at`, facing `face` degrees (below 0: nowhere yet).
static func __place(entry: Dictionary, at: Vector2i, face: int) -> void:
	entry["x_m"] = at.x
	entry["y_m"] = at.y
	entry["facing_deg"] = face
	if face < 0:
		entry.erase("facing_deg")


## The attackers of `battle`, fought at a town, come up to its defenders: a unit that attacks
## on its side's order and has no foe within its reach marches from its camp to the nearest
## ground beside one, the same day. One that finds no room there stays where it is.
static func close_in(repo: DataRepository, state: GameState, battle: Dictionary) -> void:
	if String(battle.get("town", "")) == "" or not (battle.get("pending_round", {}) as Dictionary).is_empty():
		return
	for code: String in __by_distance(repo, state, battle["att"], ArmyGround.town_point_m(repo, String(battle["town"]))):
		var action := BattleRounds.unit_action(repo, state, battle, code)
		if action["kind"] == "attack" and action["task_id"] == "" and not battle.get("reserves", {}).has(code) \
				and Units.can_fight(repo, state, code):
			__come_up(repo, state, battle, code)


## Whether `code` is in the battle at `town` with a row that touches the town's reach.
static func at_walls(repo: DataRepository, state: GameState, town: String, code: String) -> bool:
	var rows: Array = BattleContacts.battle_at(state, town).get("groups", {}).get(code, [])
	if rows.is_empty():
		return false
	var point := ArmyGround.town_point_m(repo, town)
	var reach := int(ArmyGround.town_reach_m(repo, town)) + int(BattleGroups.piece(repo, state, code)["radius_m"])
	return rows.any(func(row: Dictionary) -> bool:
		return Units.within(Vector2i(int(row["x_m"]), int(row["y_m"])), point, reach))


static func __come_up(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> void:
	var rows: Array = battle["groups"].get(code, [])
	var from := Units.at_m(repo, state, code)
	var foes := __by_distance(repo, state, (battle["def"] as Array).filter(
		func(c: String) -> bool: return Units.can_fight(repo, state, c)), from)
	var reach := __reach(repo, state, code)
	for foe: String in foes:
		for row: Dictionary in rows:
			if (battle["groups"][foe] as Array).any(func(other: Dictionary) -> bool:
					return BattleGroups.in_reach(repo, state, code, row, foe, other, reach)):
				return
	var points := __rows_of(repo, state, battle, code)
	if points.is_empty():
		return
	for foe: String in foes:
		for step: Array in __beside(repo, state, code, points[0], foe, __rows_of(repo, state, battle, foe)):
			if BattleGroups.transfer(repo, state, battle, code, Vector2i(int(step[1]), int(step[2])) - points[0]):
				return


## The places beside the rows `foes` of unit `foe` from which a row of `code` reaches it, nearest
## to `from` first: [squared distance, x, y, the facing toward the foe]. Half its reach away, so
## that rounding to whole metres never takes the pair out of it.
static func __beside(repo: DataRepository, state: GameState, code: String, from: Vector2i, foe: String,
		foes: Array[Vector2i]) -> Array:
	@warning_ignore("integer_division")
	var gap := int(BattleGroups.piece(repo, state, code)["radius_m"]) + int(BattleGroups.piece(repo, state, foe)["radius_m"]) \
		+ __reach(repo, state, code) / 2
	var out: Array = []
	for at: Vector2i in foes:
		var bearing := Vector2(from - at).normalized() if from != at else Vector2.RIGHT
		for turn: int in BEARINGS:
			var away := bearing.rotated(deg_to_rad(turn))
			var spot := at + Vector2i((away * gap).round())
			out.append([MarchClearance.dist2(spot, from), spot.x, spot.y, WarFront.facing_deg(-away)])
	out.sort()
	return out


## How far `code` strikes, row to row: its bows' range, or contact.
static func __reach(repo: DataRepository, state: GameState, code: String) -> int:
	var ranged := BattleRanged.share(repo, state, code) >= int(repo.bal("battle_context_arm_threshold_permille"))
	return int(repo.bal("battle_ranged_reach_m" if ranged else "battle_group_contact_m"))


## Where the rows of `code` stand in `battle`; one not in it yet, as it will lay them where it is,
## facing `face`. The first is the middle of the front (BattleFormation.slots), the one it leads with.
static func __rows_of(repo: DataRepository, state: GameState, battle: Dictionary, code: String, face := 0) -> Array[Vector2i]:
	if not battle.get("groups", {}).has(code):
		return __laid(repo, state, code, Units.at_m(repo, state, code), face)
	var out: Array[Vector2i] = []
	for row: Dictionary in battle["groups"][code]:
		out.append(Vector2i(int(row["x_m"]), int(row["y_m"])))
	return out


static func __laid(repo: DataRepository, state: GameState, code: String, at: Vector2i, face: int) -> Array[Vector2i]:
	var size := int(repo.bal("battle_group_size"))
	return BattleGroups.layout(repo, BattleGroups.counts(ArmySystem.fit_count(repo, state, code), size).size(),
		at, face, int(BattleGroups.piece(repo, state, code)["pitch_m"]))


## `codes` by distance from `point`, ties in code order.
static func __by_distance(repo: DataRepository, state: GameState, codes: Array, point: Vector2i) -> Array:
	var ranked: Array = codes.map(func(code: String) -> Array:
		return [MarchClearance.dist2(Units.at_m(repo, state, code), point), code])
	ranked.sort()
	return ranked.map(func(r: Array) -> String: return r[1])
