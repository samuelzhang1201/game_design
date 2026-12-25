class_name BattleDeployment
extends RefCounted
## How the two sides of a field battle draw up: the cells of the day, the walk to them, the
## stand-off, the day the lines close, and a pursuit once a side leaves. A storm of a town forms
## no line (SiegeStorm).


## The stand-off rules a FIELD battle begun under it: one with the `standoff` flag, or not yet
## fought (a battle already fighting with no flag is a save from before it).
static func standoff_on(repo: DataRepository, battle: Battle) -> bool:
	return int(repo.bal("battle_standoff_days")) > 0 and battle.town == "" \
		and (battle.ground.standoff or battle.rounds == 0)


## "" when `code` may fight; else why it holds, a message (a battle reason): still forming (no
## formed day), or standing off until `battle_standoff_days` after the day it was formed. Once the
## lines have closed (`joined_day`) nobody stands off. Test it with Msg.is_blank.
static func standing_off(repo: DataRepository, state: GameState, battle: Battle, code: String) -> Variant:
	if not standoff_on(repo, battle): return ""
	if not formed(battle, code): return Msg.make("battle.reason.forming")
	if battle.ground.joined_day >= 0: return ""
	var from := int(battle.ground.formed_day[code]) + int(repo.bal("battle_standoff_days"))
	if state.absolute_day() >= from: return ""
	return Msg.make("battle.reason.standing_off", {"formed": int(battle.ground.formed_day[code]), "from": from})


## Whether `code` stands in its cell: it has reached it, or could not move toward it for a day.
static func formed(battle: Battle, code: String) -> bool:
	return battle.ground.formed_day.has(code)


## The way from the defenders to the attackers, as the lines were laid.
static func axis_of(battle: Battle) -> Vector2:
	return WarFront.facing_vector(int(maxi(battle.ground.deployment_axis_deg, 0)))


## The open ground between the two fronts today: the stand-off's until the lines close.
static func gap_m(repo: DataRepository, battle: Battle) -> int:
	return int(repo.bal("battle_standoff_gap_m" if standoff_on(repo, battle) and not battle.ground.joined_day >= 0 else "battle_line_gap_m"))


## The centre of `code`'s cell today; where it stands for a unit with none.
static func cell_place(repo: DataRepository, state: GameState, battle: Battle, code: String) -> Vector2i:
	return __cell_at(repo, state, battle, code, gap_m(repo, battle))


static func __cell_at(repo: DataRepository, state: GameState, battle: Battle, code: String, gap: int) -> Vector2i:
	var cell := BattleLines.cell_of(battle, code)
	if cell.is_empty():
		return Units.at_m(repo, state, code)
	return BattleCells.centre(repo, battle.at(), axis_of(battle),
		BattleRules.side_of(battle, code), int(cell["line"]), int(cell["file"]), gap)


## From where `code` stands to its cell on the stand-off's lines, whole metres; ZERO with no cell.
## The view draws the battlefield between those LINES, wherever the fight has taken the units since.
static func line_offset_m(repo: DataRepository, state: GameState, battle: Battle, code: String) -> Vector2i:
	return __cell_at(repo, state, battle, code, int(repo.bal("battle_standoff_gap_m"))) - Units.at_m(repo, state, code)


## Which way `code` faces, whole degrees: a unit in its line faces the foe's; any other as its own
## record says, else toward the middle of its foes.
static func facing(repo: DataRepository, state: GameState, battle: Battle, code: String) -> int:
	var side := BattleRules.side_of(battle, code)
	if not BattleLines.cell_of(battle, code).is_empty() and not BattleEngagement.leaving(state, battle, code):
		return WarFront.facing_deg(-axis_of(battle) if side == "att" else axis_of(battle))
	var entry := Units.record(state, code)
	if entry != null and entry.facing_deg >= 0:
		return entry.facing_deg
	var foes: Array = battle.side("def" if side == "att" else "att").units
	var sum := Vector2i.ZERO
	for foe: String in foes:
		sum += Units.at_m(repo, state, foe)
	if foes.is_empty():
		return 0
	@warning_ignore("integer_division")
	return WarFront.facing_deg(Vector2(sum / foes.size() - Units.at_m(repo, state, code)))


## Chooses the ground of a new field battle, its place and the way its lines face, from where its units
## stand, and gives both sides their cells. A battle with a stand-off has it chosen again when all who
## meet there that day are in it (BattleContacts.detect); from then on it is chosen for good.
static func choose_ground(repo: DataRepository, state: GameState, battle: Battle) -> void:
	battle.ground.cells = {}
	battle.ground.cells_version = 1
	if battle.town != "":
		return
	var ground := BattleCells.ground(repo, __middle(repo, state, battle.att.units), __middle(repo, state, battle.def.units),
		int(repo.bal("battle_standoff_gap_m")))
	battle.spot = Battle.Spot.new(ground["place"])
	battle.ground.deployment_axis_deg = int(ground["axis_deg"])
	lay_out(repo, state, battle)


static func __middle(repo: DataRepository, state: GameState, codes: Array) -> Vector2i:
	var sum := Vector2i.ZERO
	for code: String in codes:
		sum += Units.at_m(repo, state, code)
	@warning_ignore("integer_division")
	return sum / maxi(1, codes.size())


## Gives the empty cells of a field battle to the units that may hold one: standing, not in chase
## of a foe who leaves. Until the lines close, those still on their way sort themselves out along
## them (BattleLines.in_order). A unit given another cell forms anew.
static func lay_out(repo: DataRepository, state: GameState, battle: Battle) -> void:
	if battle.town != "":
		return
	var before: Dictionary = (battle.ground.cells as Dictionary).duplicate(true)
	fill(repo, state, battle)
	if not battle.ground.joined_day >= 0:
		var along := BattleCells.across(axis_of(battle))
		for side: String in BattleSystem.SIDES:
			var across := {}
			for code: String in battle.side(side).units:
				across[code] = Vector2(Units.at_m(repo, state, code) - battle.at()).dot(along)
			BattleLines.in_order(battle, side, across)
	for code: String in battle.ground.cells:
		if before.get(code, {}) != battle.ground.cells[code]:
			battle.ground.formed_day.erase(code)


## The day's cells, no unit's formed day touched. A unit held back in reserve comes last.
static func fill(repo: DataRepository, state: GameState, battle: Battle) -> void:
	var place := battle.at()
	var axis := axis_of(battle)
	var gap := int(repo.bal("battle_standoff_gap_m"))
	var files := BattleCells.open_files(repo, place, axis, gap)
	var held: Dictionary = battle.ground.reserves
	for side: String in BattleSystem.SIDES:
		var front := BattleCells.centre(repo, place, axis, side, BattleCells.FRONT, BattleCells.FILES[0], gap)
		var ranked: Array = []
		for code: String in battle.side(side).units:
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


## One deployment day, once per absolute day (`battle.ground.deployed_day`): the cells are filled, the
## lines close if somebody may attack, every holder steps toward its cell by at most
## `battle_deploy_step_m`, and the units in chase step after the foes who leave. While a whole side
## leaves there is no line to step to, and the day counts only when a pursuer stepped.
static func deploy_day(repo: DataRepository, state: GameState, battle: Battle) -> void:
	var today := state.absolute_day()
	if int(battle.ground.deployed_day) == today or not battle.ground.cells_version > 0 \
			or battle.pending_round != null \
			or (battle.att.units as Array).is_empty() or (battle.def.units as Array).is_empty() \
			or battle.town != "":   # a storm draws up no lines
		return
	if standoff_on(repo, battle):
		battle.ground.standoff = true
	lay_out(repo, state, battle)
	var formed_day: Dictionary = battle.ground.formed_day
	if BattleSystem.SIDES.any(func(side: String) -> bool: return BattleEngagement.side_leaves(state, battle, side)):
		for side: String in BattleSystem.SIDES:
			for code: String in battle.side(side).units:
				formed_day.get_or_add(code, today)
		if pursue(repo, state, battle):
			battle.ground.deployed_day = today
		return
	battle.ground.deployed_day = today
	__close_lines(repo, state, battle)
	for side: String in BattleSystem.SIDES:
		for code: String in __sorted(battle.side(side).units):
			if not BattleLines.cell_of(battle, code).is_empty():
				__step(repo, state, battle, code)
	__close_lines(repo, state, battle)   # those who formed on this step, where no stand-off holds them
	pursue(repo, state, battle)


static func __close_lines(repo: DataRepository, state: GameState, battle: Battle) -> void:
	if closes_today(repo, state, battle):
		battle.ground.joined_day = state.absolute_day()


## Whether the lines, still apart, close as things stand now. The day's round is fought in the same
## step, so what draws the map asks this while the day runs (BattleTacticUse.riding_out).
static func closes_today(repo: DataRepository, state: GameState, battle: Battle) -> bool:
	return not battle.ground.joined_day >= 0 and not battle.ground.cells.is_empty() and __may_join(repo, state, battle)


## The day the two lines stand drawn up: when the last unit of both fronts reached its cell, or
## `battle_form_wait_days` after both fronts had one that did, whichever comes first. -1 while a front
## has none; a day still to come while the lines wait for somebody.
static func __drawn_up_day(repo: DataRepository, battle: Battle) -> int:
	var both := -1
	var last := -1
	var whole := true
	for side: String in BattleSystem.SIDES:
		var days: Array[int] = []
		for file: int in BattleCells.FILES:
			var code := BattleLines.holder(battle, side, BattleCells.FRONT, file)
			if code == "":
				continue
			if formed(battle, code):
				days.append(int(battle.ground.formed_day[code]))
			else:
				whole = false
		if days.is_empty():
			return -1
		both = maxi(both, days.min())
		last = maxi(last, days.max())
	var longest := both + int(repo.bal("battle_form_wait_days"))
	return mini(last, longest) if whole else longest


## Whether the two lines of a stand-off stand drawn up today: the day of the parley and of the tactics.
static func drawn_up(repo: DataRepository, state: GameState, battle: Battle) -> bool:
	var day := __drawn_up_day(repo, battle)
	return day >= 0 and state.absolute_day() >= day


## The lines close once both have stood drawn up for `battle_standoff_days`, on the day both fronts
## hold a unit clear of its stand-off and one of the units clear of it attacks. With no stand-off
## nobody waits for the rest of a front.
static func __may_join(repo: DataRepository, state: GameState, battle: Battle) -> bool:
	if standoff_on(repo, battle):
		var drawn := __drawn_up_day(repo, battle)
		if drawn < 0 or state.absolute_day() < drawn + int(repo.bal("battle_standoff_days")):
			return false
	var attacks := false
	for side: String in BattleSystem.SIDES:
		var front := false
		for code: String in battle.ground.cells:
			if not code in battle.side(side).units or not formed(battle, code) \
					or not Msg.is_blank(standing_off(repo, state, battle, code)):
				continue
			front = front or int(battle.ground.cells[code]["line"]) == BattleCells.FRONT
			attacks = attacks or BattleRounds.unit_action(repo, state, battle, code).kind == "attack"
		if not front:
			return false
	return attacks


## A holder's step toward its cell. It has formed when it arrives, or when nothing let it move.
## A unit on a town's seat keeps it.
static func __step(repo: DataRepository, state: GameState, battle: Battle, code: String) -> void:
	var from := Units.at_m(repo, state, code)
	var to := cell_place(repo, state, battle, code) if ArmyGround.seated_in(repo, state, code) == "" else from
	var at := BattleCells.step(repo, from, to, int(repo.bal("battle_deploy_step_m")), foes_of(repo, state, battle, code))
	__stand(state, code, at)
	if at == to or at == from:
		(battle.ground.formed_day as Dictionary).get_or_add(code, state.absolute_day())


static func __stand(state: GameState, code: String, at: Vector2i) -> void:
	var entry := Regiment.edit_of(state, code)
	if entry == null:
		return
	entry.x_m = at.x
	entry.y_m = at.y


## Where the foes of `code` that stand their ground are: the blocks that stop it.
static func foes_of(repo: DataRepository, state: GameState, battle: Battle, code: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for foe: String in battle.side("def" if BattleRules.side_of(battle, code) == "att" else "att").units:
		if BattleEngagement.stands(repo, state, battle, foe):
			out.append(Units.at_m(repo, state, foe))
	return out


## The day's pursuit: every unit in chase that has reached nobody steps toward the nearest foe it
## may lawfully follow, at most `battle_deploy_step_m` and within its task's bounds; a shooter
## until it is in bow range. True when somebody stepped: the pursuit is closing (BattleSystem.fight).
static func pursue(repo: DataRepository, state: GameState, battle: Battle) -> bool:
	var budget := int(repo.bal("battle_deploy_step_m"))
	var stepped := false
	for side: String in BattleSystem.SIDES:
		for code: String in __sorted(battle.side(side).units):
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
