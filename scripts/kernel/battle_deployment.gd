class_name BattleDeployment
extends RefCounted
## How the two sides of a field battle draw up: the cells of the day, the walk to them, the
## stand-off, the day the lines close, and a pursuit once a side leaves. A storm of a town forms
## no line (SiegeStorm).


## The stand-off rules a FIELD battle begun under it: one with the `standoff` flag, or not yet
## fought (a battle already fighting with no flag is a save from before it).
static func standoff_on(repo: DataRepository, battle: Dictionary) -> bool:
	return int(repo.bal("battle_standoff_days")) > 0 and String(battle.get("town", "")) == "" \
		and (battle.has("standoff") or int(battle.get("rounds", 0)) == 0)


## "" when `code` may fight; else why it holds, a message (a battle reason): still forming (no
## formed day), or standing off until `battle_standoff_days` after the day it was formed. Once the
## lines have closed (`joined_day`) nobody stands off. Test it with Msg.is_blank.
static func standing_off(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> Variant:
	if not standoff_on(repo, battle): return ""
	if not formed(battle, code): return Msg.make("battle.reason.forming")
	if battle.has("joined_day"): return ""
	var from := int(battle["formed_day"][code]) + int(repo.bal("battle_standoff_days"))
	if state.absolute_day() >= from: return ""
	return Msg.make("battle.reason.standing_off", {"formed": int(battle["formed_day"][code]), "from": from})


## Whether `code` stands in its cell: it has reached it, or could not move toward it for a day.
static func formed(battle: Dictionary, code: String) -> bool:
	return battle.get("formed_day", {}).has(code)


## The way from the defenders to the attackers, as the lines were laid.
static func axis_of(battle: Dictionary) -> Vector2:
	return WarFront.facing_vector(int(battle.get("deployment_axis_deg", 0)))


## The open ground between the two fronts today: the stand-off's until the lines close.
static func gap_m(repo: DataRepository, battle: Dictionary) -> int:
	return int(repo.bal("battle_standoff_gap_m" if standoff_on(repo, battle) and not battle.has("joined_day") else "battle_line_gap_m"))


## The centre of `code`'s cell today; where it stands for a unit with none.
static func cell_place(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> Vector2i:
	return __cell_at(repo, state, battle, code, gap_m(repo, battle))


static func __cell_at(repo: DataRepository, state: GameState, battle: Dictionary, code: String, gap: int) -> Vector2i:
	var cell := BattleLines.cell_of(battle, code)
	if cell.is_empty():
		return Units.at_m(repo, state, code)
	return BattleCells.centre(repo, Vector2i(int(battle["place_x_m"]), int(battle["place_y_m"])), axis_of(battle),
		BattleRules.side_of(battle, code), int(cell["line"]), int(cell["file"]), gap)


## From where `code` stands to its cell on the stand-off's lines, whole metres; ZERO with no cell.
## The view draws the battlefield between those LINES, wherever the fight has taken the units since.
static func line_offset_m(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> Vector2i:
	return __cell_at(repo, state, battle, code, int(repo.bal("battle_standoff_gap_m"))) - Units.at_m(repo, state, code)


## Which way `code` faces, whole degrees: a unit in its line faces the foe's; any other as its own
## record says, else toward the middle of its foes.
static func facing(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> int:
	var side := BattleRules.side_of(battle, code)
	if not BattleLines.cell_of(battle, code).is_empty() and not BattleEngagement.leaving(state, battle, code):
		return WarFront.facing_deg(-axis_of(battle) if side == "att" else axis_of(battle))
	var entry := Units.record(state, code)
	if entry.has("facing_deg"):
		return int(entry["facing_deg"])
	var foes: Array = battle.get("def" if side == "att" else "att", [])
	var sum := Vector2i.ZERO
	for foe: String in foes:
		sum += Units.at_m(repo, state, foe)
	if foes.is_empty():
		return 0
	@warning_ignore("integer_division")
	return WarFront.facing_deg(Vector2(sum / foes.size() - Units.at_m(repo, state, code)))


## Chooses the ground of a new field battle (its place and the way its lines face, for good) and
## gives both sides their cells.
static func choose_ground(repo: DataRepository, state: GameState, battle: Dictionary) -> void:
	battle["cells"] = {}
	battle["cells_version"] = 1
	if String(battle.get("town", "")) != "":
		return
	var ground := BattleCells.ground(repo, __middle(repo, state, battle["att"]), __middle(repo, state, battle["def"]),
		int(repo.bal("battle_standoff_gap_m")))
	battle["place_x_m"] = (ground["place"] as Vector2i).x
	battle["place_y_m"] = (ground["place"] as Vector2i).y
	battle["deployment_axis_deg"] = int(ground["axis_deg"])
	lay_out(repo, state, battle)


static func __middle(repo: DataRepository, state: GameState, codes: Array) -> Vector2i:
	var sum := Vector2i.ZERO
	for code: String in codes:
		sum += Units.at_m(repo, state, code)
	@warning_ignore("integer_division")
	return sum / maxi(1, codes.size())


## Gives the empty cells of a field battle to the units that may hold one: standing, not in chase
## of a foe who leaves. A unit given another cell forms anew.
static func lay_out(repo: DataRepository, state: GameState, battle: Dictionary) -> void:
	if String(battle.get("town", "")) != "":
		return
	var before: Dictionary = (battle.get("cells", {}) as Dictionary).duplicate(true)
	fill(repo, state, battle)
	for code: String in battle["cells"]:
		if before.get(code, {}) != battle["cells"][code]:
			battle.get("formed_day", {}).erase(code)


## The day's cells, no unit's formed day touched. A unit held back in reserve comes last.
static func fill(repo: DataRepository, state: GameState, battle: Dictionary) -> void:
	var place := Vector2i(int(battle["place_x_m"]), int(battle["place_y_m"]))
	var axis := axis_of(battle)
	var gap := int(repo.bal("battle_standoff_gap_m"))
	var files := BattleCells.open_files(repo, place, axis, gap)
	var held: Dictionary = battle.get("reserves", {})
	for side: String in BattleSystem.SIDES:
		var front := BattleCells.centre(repo, place, axis, side, BattleCells.FRONT, BattleCells.FILES[0], gap)
		var ranked: Array = []
		for code: String in battle[side]:
			if BattleEngagement.stands(repo, state, battle, code) and not BattleEngagement.chases(repo, state, battle, code):
				ranked.append([1 if held.has(code) else 0, front.distance_squared_to(Units.at_m(repo, state, code)), code])
		ranked.sort()
		var able: Array[String] = []
		var shooters: Array[String] = []
		for row: Array in ranked:
			able.append(row[2])
			if BattleLines.is_shooter(repo, state, row[2]):
				shooters.append(row[2])
		BattleLines.fill(battle, side, files, able, shooters)


## One deployment day, once per absolute day (`battle.deployed_day`): the cells are filled, the
## lines close if somebody may attack, every holder steps toward its cell by at most
## `battle_deploy_step_m`, and the units in chase step after the foes who leave. While a whole side
## leaves there is no line to step to, and the day counts only when a pursuer stepped.
static func deploy_day(repo: DataRepository, state: GameState, battle: Dictionary) -> void:
	var today := state.absolute_day()
	if int(battle.get("deployed_day", -1)) == today or not battle.has("cells_version") \
			or not (battle.get("pending_round", {}) as Dictionary).is_empty() \
			or (battle["att"] as Array).is_empty() or (battle["def"] as Array).is_empty() \
			or String(battle.get("town", "")) != "":   # a storm draws up no lines
		return
	if standoff_on(repo, battle):
		battle["standoff"] = true
	lay_out(repo, state, battle)
	var formed_day: Dictionary = battle.get_or_add("formed_day", {})
	if BattleSystem.SIDES.any(func(side: String) -> bool: return BattleEngagement.side_leaves(state, battle, side)):
		for side: String in BattleSystem.SIDES:
			for code: String in battle[side]:
				formed_day.get_or_add(code, today)
		if pursue(repo, state, battle):
			battle["deployed_day"] = today
		return
	battle["deployed_day"] = today
	__close_lines(repo, state, battle)
	for side: String in BattleSystem.SIDES:
		for code: String in __sorted(battle[side]):
			if not BattleLines.cell_of(battle, code).is_empty():
				__step(repo, state, battle, code)
	__close_lines(repo, state, battle)   # those who formed on this step, where no stand-off holds them
	pursue(repo, state, battle)


## Stands every unit that holds a cell of `battle` in its place, formed today, the two lines
## `gap` whole metres apart edge to edge of their front cells: the lines as drawn up, with no
## day run to bring them there (a staged field: StagedField). The battle's own gap (`gap_m`)
## is what a later day's step goes by.
static func stand_formed(repo: DataRepository, state: GameState, battle: Dictionary, gap: int) -> void:
	if standoff_on(repo, battle):
		battle["standoff"] = true
	var formed_day: Dictionary = battle.get_or_add("formed_day", {})
	for code: String in battle.get("cells", {}):
		__stand(state, code, __cell_at(repo, state, battle, code, gap))
		formed_day[code] = state.absolute_day()


static func __close_lines(repo: DataRepository, state: GameState, battle: Dictionary) -> void:
	if closes_today(repo, state, battle):
		battle["joined_day"] = state.absolute_day()


## Whether the lines, still apart, close as things stand now. The day's round is fought in the same
## step, so what draws the map asks this while the day runs (BattleTacticUse.riding_out).
static func closes_today(repo: DataRepository, state: GameState, battle: Dictionary) -> bool:
	return not battle.has("joined_day") and battle.has("cells") and __may_join(repo, state, battle)


## The lines close on the day both fronts hold a unit clear of its stand-off and one of the units
## clear of it attacks.
static func __may_join(repo: DataRepository, state: GameState, battle: Dictionary) -> bool:
	var attacks := false
	for side: String in BattleSystem.SIDES:
		var front := false
		for code: String in battle["cells"]:
			if not code in battle[side] or not formed(battle, code) \
					or not Msg.is_blank(standing_off(repo, state, battle, code)):
				continue
			front = front or int(battle["cells"][code]["line"]) == BattleCells.FRONT
			attacks = attacks or BattleRounds.unit_action(repo, state, battle, code)["kind"] == "attack"
		if not front:
			return false
	return attacks


## A holder's step toward its cell. It has formed when it arrives, or when nothing let it move.
## A unit on a town's seat keeps it.
static func __step(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> void:
	var from := Units.at_m(repo, state, code)
	var to := cell_place(repo, state, battle, code) if ArmyGround.seated_in(repo, state, code) == "" else from
	var at := BattleCells.step(repo, from, to, int(repo.bal("battle_deploy_step_m")), foes_of(repo, state, battle, code))
	__stand(state, code, at)
	if at == to or at == from:
		(battle["formed_day"] as Dictionary).get_or_add(code, state.absolute_day())


static func __stand(state: GameState, code: String, at: Vector2i) -> void:
	var entry := Units.record(state, code)
	entry["x_m"] = at.x
	entry["y_m"] = at.y


## Where the foes of `code` that stand their ground are: the blocks that stop it.
static func foes_of(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for foe: String in battle["def" if BattleRules.side_of(battle, code) == "att" else "att"]:
		if BattleEngagement.stands(repo, state, battle, foe):
			out.append(Units.at_m(repo, state, foe))
	return out


## The day's pursuit: every unit in chase that has reached nobody steps toward the nearest foe it
## may lawfully follow, at most `battle_deploy_step_m` and within its task's bounds; a shooter
## until it is in bow range. True when somebody stepped: the pursuit is closing (BattleSystem.fight).
static func pursue(repo: DataRepository, state: GameState, battle: Dictionary) -> bool:
	var budget := int(repo.bal("battle_deploy_step_m"))
	var stepped := false
	for side: String in BattleSystem.SIDES:
		for code: String in __sorted(battle[side]):
			if not BattleEngagement.chases(repo, state, battle, code):
				continue
			var quarry := BattleEngagement.quarry(repo, state, battle, code)
			if quarry == "" or BattleEngagement.reaches(repo, state, code, quarry):
				continue
			var from := Units.at_m(repo, state, code)
			var way := Vector2(Units.at_m(repo, state, quarry) - from)
			var near := from + Vector2i(way * (1.0 - float(BattleEngagement.reach_m(repo, state, code) - 2) / way.length()))
			var walked := BattleTaskSystem.pursuit_walk(repo, state, code, Units.record(state, code), from, [near],
				mini(budget, ceili(Vector2(near - from).length())))
			var at := BattleCells.step(repo, from, walked.at, budget, foes_of(repo, state, battle, code))
			__stand(state, code, at)
			stepped = stepped or at != from
			BattleTaskSystem.credit_pursuit(repo, state, code, ceili(Vector2(at - from).length()), walked.stopped_by)
	return stepped


static func __sorted(codes: Array) -> Array:
	var out := codes.duplicate()
	out.sort()
	return out
