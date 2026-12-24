class_name BattleRanged
extends RefCounted
## Who shoots in a battle. In a formed field battle bows loose from the second line over their own
## front, and guns fire flat through the lanes between two front blocks. Outside a line a shooter
## strikes at `battle_ranged_reach_m` (BattleEngagement.reach_m).

static func share(repo: DataRepository, state: GameState, code: String) -> int:
	var row := Units.row(repo, code, state)
	if row == null:
		return 0
	var total := 0
	var ranged := 0
	for arm: String in repo.world_table("military", "unit_types"):
		var definition: Dictionary = repo.world_table("military", "unit_types")[arm]
		var people := row.men(arm) * int(definition["crew"])
		total += people
		if definition["type"] in ["ranged", "machinery"]:
			ranged += people
	@warning_ignore("integer_division")
	return ranged * 1000 / total if total > 0 else 0


## Whether a unit's shots fly flat, so its friends block them: any machinery crew (the cannon)
## does; bows and crossbows (`ranged`) loose arcing volleys over their own lines.
## ponytail: by arm type; a trebuchet arm (machinery that arcs) needs a per-arm flag when it lands.
static func flat(repo: DataRepository, state: GameState, code: String) -> bool:
	var row := Units.row(repo, code, state)
	if row == null:
		return false
	for arm: String in repo.world_table("military", "unit_types"):
		if repo.world_table("military", "unit_types")[arm]["type"] == "machinery" and row.men(arm) > 0:
			return true
	return false


## Those of `ready` that can shoot from the second line at the foe's front today.
static func shooting(repo: DataRepository, state: GameState, battle: Battle, ready: Array[String]) -> Array[String]:
	return ready.filter(func(code: String) -> bool:
		var cell := BattleLines.cell_of(battle, code)
		return int(cell["line"]) == BattleCells.SECOND and BattleLines.is_shooter(repo, state, code) \
			and not battle.ground.reserves.has(code) \
			and (not flat(repo, state, code) or __lane_open(battle, BattleRules.side_of(battle, code), code)))


## Whether a flat shot has a way to the foe: no friend with a cell in the gun's file or beside it is
## still walking to it.
static func __lane_open(battle: Battle, side: String, gun: String) -> bool:
	var file := int(BattleLines.cell_of(battle, gun)["file"])
	return not (battle.side(side).units as Array).any(func(code: String) -> bool:
		var cell := BattleLines.cell_of(battle, code)
		return not cell.is_empty() and absi(int(cell["file"]) - file) <= 1 and not BattleDeployment.formed(battle, code))


## Whether `code`, a shooter, has a foe upon it who attacks hand to hand: it defends itself then,
## whatever its order.
static func defends(repo: DataRepository, state: GameState, battle: Battle, code: String) -> bool:
	if not BattleLines.is_shooter(repo, state, code):
		return false
	var foes: Array = []
	if battle.town != "":
		foes = battle.side("def" if BattleRules.side_of(battle, code) == "att" else "att").units.filter(func(foe: String) -> bool:
			return BattleCells.touch(repo, Units.at_m(repo, state, code), Units.at_m(repo, state, foe)))
	elif battle.ground.joined_day >= 0:
		foes = [BattleLines.opposite(battle, code)]
	return foes.any(func(foe: String) -> bool:
		return foe != "" and BattleEngagement.stands(repo, state, battle, foe) and not BattleLines.is_shooter(repo, state, foe) \
			and BattleRounds.unit_action(repo, state, battle, foe)["kind"] == "attack")


## Whether `code` looses its shots today: a shooter in a fight that nobody has at close quarters.
static func fires(repo: DataRepository, state: GameState, battle: Battle, code: String) -> bool:
	return BattleLines.is_shooter(repo, state, code) and not defends(repo, state, battle, code) \
		and not BattleEngagement.leaving(state, battle, code) \
		and not BattleEngagement.pair_of(BattleEngagement.pairs(repo, state, battle), code).is_empty()
