class_name BattleLines
extends RefCounted
## Who holds which cell of a battle: a front of up to three files opposite the foe's, and a second
## line that shoots or waits to relieve it. Saved as `battle.ground.cells`: code -> {line, file}. A unit of
## the battle with no cell waits off the field. Where a cell lies is BattleCells.


## Whether a unit's place is the second line: bows, crossbows and guns, by share of its people.
static func is_shooter(repo: DataRepository, state: GameState, code: String) -> bool:
	return BattleRanged.share(repo, state, code) >= int(repo.bal("battle_context_arm_threshold_permille"))


## Gives `side`'s empty cells to its units. `able` are those that may hold one, nearest the front
## first; a holder not among them loses its cell, every other holder keeps his. `files` are the front
## files the ground leaves open; the second line always has all three. Foot and horse take the front
## and relieve it, from the second line before off the field; shooters only when there is no other.
static func fill(battle: Battle, side: String, files: Array[int], able: Array[String],
		shooters: Array[String]) -> void:
	var cells: Dictionary = battle.ground.cells
	var foes := battle.side("def" if side == "att" else "att").units
	for code: String in cells.keys():
		if not code in able and not code in foes:
			cells.erase(code)
	var foot: Array[String] = able.filter(func(code: String) -> bool: return not code in shooters)
	for file: int in files:
		if holder(battle, side, BattleCells.FRONT, file) == "":
			var next := __relief(battle, foot if not foot.is_empty() else able, file)
			if next != "":
				cells[next] = {"line": BattleCells.FRONT, "file": file}
	for file: int in BattleCells.FILES:
		if holder(battle, side, BattleCells.SECOND, file) == "":
			var next := __unplaced(battle, able)
			if next != "":
				cells[next] = {"line": BattleCells.SECOND, "file": file}


## The units of `side` still on their way to a line take the files that line gave them in the order in
## which they come, so nobody crosses a friend: `across` tells how far each stands along the front, the
## way the files run. Two at the same place keep their files, and so does a unit that stands in its cell.
static func in_order(battle: Battle, side: String, across: Dictionary) -> void:
	for line: int in [BattleCells.FRONT, BattleCells.SECOND]:
		var coming: Array = []
		var files: Array[int] = []
		for code: String in battle.side(side).units:
			var cell := cell_of(battle, code)
			if not cell.is_empty() and int(cell["line"]) == line and not battle.ground.formed_day.has(code):
				coming.append([across[code], int(cell["file"]), code])
				files.append(int(cell["file"]))
		coming.sort()
		files.sort()
		for i: int in coming.size():
			battle.ground.cells[coming[i][2]] = {"line": line, "file": files[i]}


## The unit that steps up into the front of `file`: the second line's nearest by file (ties: the
## lower file), else the first with no cell; "" when there is none.
static func __relief(battle: Battle, units: Array[String], file: int) -> String:
	var best := ""
	var best_key: Array = []
	for code: String in units:
		var cell := cell_of(battle, code)
		if cell.is_empty() or int(cell["line"]) != BattleCells.SECOND:
			continue
		var key := [absi(int(cell["file"]) - file), int(cell["file"])]
		if best == "" or key < best_key:
			best = code
			best_key = key
	return best if best != "" else __unplaced(battle, units)


static func __unplaced(battle: Battle, units: Array[String]) -> String:
	for code: String in units:
		if cell_of(battle, code).is_empty():
			return code
	return ""


## The cell `code` holds, `{line, file}`; {} when it waits off the field.
static func cell_of(battle: Battle, code: String) -> Dictionary:
	return battle.ground.cells.get(code, {}) if battle != null else {}


## The unit of `side` holding a cell, "" when it is empty.
static func holder(battle: Battle, side: String, line: int, file: int) -> String:
	for code: String in battle.side(side).units:
		var cell := cell_of(battle, code)
		if not cell.is_empty() and int(cell["line"]) == line and int(cell["file"]) == file:
			return code
	return ""


## The foe face to face with a front unit; "" for one in the second line or with nobody opposite.
static func opposite(battle: Battle, code: String) -> String:
	var cell := cell_of(battle, code)
	if cell.is_empty() or int(cell["line"]) != BattleCells.FRONT:
		return ""
	var other := "def" if code in battle.att.units else "att"
	return holder(battle, other, BattleCells.FRONT, int(cell["file"]))


## Whether a front unit can be struck on the flank: it stands at an end of its line or beside an
## empty cell.
static func open_side(battle: Battle, code: String) -> bool:
	var cell := cell_of(battle, code)
	if cell.is_empty() or int(cell["line"]) != BattleCells.FRONT:
		return false
	var side := "att" if code in battle.att.units else "def"
	return [-1, 1].any(func(beside: int) -> bool:
		return holder(battle, side, BattleCells.FRONT, int(cell["file"]) + beside) == "")


static func release(battle: Battle, code: String) -> void:
	battle.ground.cells.erase(code)
