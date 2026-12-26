class_name BattleCells
extends RefCounted
## The ground of a battle in equal cells. Every unit holds one cell of `battle_cell_m`, whatever
## its arm or headcount. A side has a front line and a second line of three files each; the files
## run on one scale for both sides, so the same file of the two fronts stands face to face.
## Pure geometry: who holds which cell is BattleLines.

const FRONT := 0
const SECOND := 1
## The files of a line, in the order they are filled: the middle, then its two sides.
const FILES: Array[int] = [0, -1, 1]
## How far the lines may turn from the straight way between the two sides to find open ground.
const TURNS_DEG: Array[int] = [0, 30, -30, 60, -60, 90, -90]


static func cell_m(repo: DataRepository) -> int:
	return int(repo.bal("battle_cell_m"))


## From one cell's centre to its neighbour's, across the line or back from it: a cell and the lane
## between two blocks.
static func pitch_m(repo: DataRepository) -> int:
	return cell_m(repo) + int(repo.bal("battle_line_gap_m"))


## The way the files run, for both sides: from file -1 to file 1.
static func across(axis: Vector2) -> Vector2:
	return Vector2(-axis.y, axis.x)


## The centre of a cell, whole metres. `axis` runs from the defender to the attacker, `gap_m` is the
## open ground between the two fronts, and `place` the middle of it.
static func centre(repo: DataRepository, place: Vector2i, axis: Vector2, side: String, line: int,
		file: int, gap_m: int) -> Vector2i:
	var back := axis if side == "att" else -axis
	var depth := float(gap_m + cell_m(repo)) / 2.0 + float(line * pitch_m(repo))
	var aside := across(axis) * float(file * pitch_m(repo))
	return Vector2i((Vector2(place) + back * depth + aside).round())


## The files both fronts can stand in and close along, in filling order. Never empty: with no open
## file the middle one is given, and the units stand as near to it as the ground lets them.
static func open_files(repo: DataRepository, place: Vector2i, axis: Vector2, gap_m: int) -> Array[int]:
	var open := __open(repo, place, axis, gap_m)
	if open.is_empty():
		open.append(FILES[0])
	return open


static func __open(repo: DataRepository, place: Vector2i, axis: Vector2, gap_m: int) -> Array[int]:
	var out: Array[int] = []
	var grid := MarchPath.of_pack(repo)
	for file: int in FILES:
		if grid == null or grid.clear(centre(repo, place, axis, "att", FRONT, file, gap_m),
				centre(repo, place, axis, "def", FRONT, file, gap_m)):
			out.append(file)
	return out


## Where two sides that meet draw up: `{place, axis_deg, files}`. The middle between them, straight
## across the way from one to the other, unless another place or a turned line has more open files.
static func ground(repo: DataRepository, att_at: Vector2i, def_at: Vector2i, gap_m: int) -> Dictionary:
	var straight := MapCoords.facing_deg(Vector2(att_at - def_at)) if att_at != def_at else 0
	var middle := Vector2i((Vector2(att_at + def_at) / 2.0).round())
	var best := {}
	var most := -1
	for place: Vector2i in [middle, def_at, att_at]:
		for turn: int in TURNS_DEG:
			var deg := posmod(straight + turn, 360)
			var open := __open(repo, place, MapCoords.facing_vector(deg), gap_m)
			if open.size() > most:
				most = open.size()
				best = {"place": place, "axis_deg": deg, "files": open}
			if most == FILES.size():
				return best
	if most == 0:
		(best["files"] as Array).append(FILES[0])
	return best


## Whether two blocks with these centres stand in contact.
static func touch(repo: DataRepository, a: Vector2i, b: Vector2i) -> bool:
	return MapCoords.within_m(a, b, cell_m(repo) + int(repo.bal("battle_group_contact_m")))


## Where a block at `from` stands after a straight step of at most `budget` metres toward `to`.
## Friends pass through one another; a foe's block (`foes`: their centres) stops it one cell from
## that centre. It stays where it is when closed ground lies on the way.
static func step(repo: DataRepository, from: Vector2i, to: Vector2i, budget: int,
		foes: Array[Vector2i]) -> Vector2i:
	var way := Vector2(to - from)
	var length := way.length()
	if length == 0.0 or budget <= 0:
		return from
	var direction := way / length
	var reach := length
	var block := float(cell_m(repo))
	for foe: Vector2i in foes:
		reach = minf(reach, __free_way(Vector2(foe - from), direction, block))
	var at := to
	if reach < length or length > float(budget):
		# Whole metres are cut, never rounded up: the step keeps inside its budget and off the foe.
		var metres := floori(minf(reach, float(budget)))
		at = from + Vector2i(direction * float(metres))
		while metres > 0 and foes.any(func(foe: Vector2i) -> bool: return __presses(from, at, foe, cell_m(repo))):
			metres -= 1
			at = from + Vector2i(direction * float(metres))
	var grid := MarchPath.of_pack(repo)
	if grid != null and not grid.clear(from, at, [grid.cell_of(from)]):
		return from
	return at


## How far along `direction` a block goes before its centre is `block` from a foe's at `foe` (from
## where it starts); INF when it never is. One already nearer than that may only draw off.
static func __free_way(foe: Vector2, direction: Vector2, block: float) -> float:
	var ahead := foe.dot(direction)
	if ahead <= 0.0:
		return INF
	var off_sq := foe.length_squared() - ahead * ahead
	if off_sq >= block * block:
		return INF
	return maxf(0.0, ahead - sqrt(block * block - off_sq))


## Whether a step from `from` ends inside a foe's cell, nearer to its centre than it began.
static func __presses(from: Vector2i, at: Vector2i, foe: Vector2i, block: int) -> bool:
	var after := (foe - at).length_squared()
	return after < block * block and after < (foe - from).length_squared()
