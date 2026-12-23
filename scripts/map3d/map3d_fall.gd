class_name Map3DFall
extends RefCounted
## A lost figure falls AT THE FRONT. A block thins from its back (Map3DBlock); the view shows the
## fall on the front man of the lost figure's file and walks the men behind him up a rank, straight
## ahead, so the falls equal the figures lost and nobody walks through another. The fallen lie where
## they fell, beside their file, so a man who takes a fallen man's place does not stand in him. View-only, never saved.


## A man fallen (Map3DDuelFalls keeps them).
class Body:
	var child: Map3DPiece  ## the figure
	var t := 0.0  ## seconds since his death began; before it, under 0
	var clip := ""  ## the clip he falls by
	var clip_s := 0.0  ## how long it is
	var blend_s := 0.0
	var fight := -1  ## the battle he fell in, until it is over; -1 none
	var over_t := 0.0  ## his clock when it was over
	var spot := Vector3.ZERO  ## where he stood
	var yaw := 0.0  ## the way he stood
	var fan := 0.0  ## how far he turns as he falls (turn_of)
	var aside := Vector3.ZERO  ## how far he comes to lie from there: beside his file, on the slope he stood on
	var down := false  ## his clip has begun
	var still := false  ## he lies, no longer animated

	func _init(p_child: Map3DPiece, p_clip_s: float) -> void:
		child = p_child
		clip_s = p_clip_s


## Thins `standing` (slot -> figure) to `left` slots, `files` the file of each slot: the front men of the files
## that lose a figure are taken out as the bodies, and each man behind them takes the slot ahead of
## him (`step_up`; the body's `walkers`, so they wait until he lies).
static func step_up(standing: Dictionary, left: int, files: PackedInt32Array) -> Array[Map3DPiece]:
	var bodies: Array[Map3DPiece] = []
	for file: int in Array(files).max() + 1:
		var slots: Array = standing.keys().filter(func(slot: int) -> bool: return files[slot] == file)
		slots.sort()
		var lost := slots.filter(func(slot: int) -> bool: return slot >= left).size()
		if lost == 0:
			continue
		var men := slots.map(func(slot: int) -> Map3DPiece: return standing[slot])
		for slot: int in slots:
			standing.erase(slot)
		var walkers: Array[Map3DPiece] = []
		for i in range(lost, men.size()):
			standing[slots[i - lost]] = men[i]
			(men[i] as Map3DPiece).figure.step_up = true
			walkers.append(men[i])
		(men[0] as Map3DPiece).figure.walkers = walkers  # one body holds them back, however many fell
		(men[0] as Map3DPiece).figure.fell_ahead = true
		for i in lost:
			bodies.append(men[i])
	return bodies


## A fallen body's opacity: whole for `hold_s`, then gone linearly over `fade_s`.
static func alpha(elapsed: float, hold_s: float, fade_s: float) -> float:
	return Map3DCourierRide.alpha(elapsed - hold_s, fade_s)


## The men of a battle piece's groups.
static func men_of(piece: Map3DPiece) -> int:
	return piece.battle.groups.reduce(func(n: int, group: Map3DPiece.Group) -> int: return n + group.count, 0) \
		if piece.battle != null else 0


static func _men(rows: Array) -> int:
	return rows.reduce(func(n: int, row: Dictionary) -> int: return n + int(row["count"]), 0)


## How far a man turns as he falls where `lying` others lie already: by turns to one side and the other
## of the way he faced, `fan` radians further each time, so the fallen of one place do not lie as one.
static func turn_of(lying: int, fan: float) -> float:
	return fan * ceili(lying / 2.0) * (1.0 if lying % 2 == 1 else -1.0)


## A body's clock runs on by `delta`. Until he lies he holds back the men stepping up: each one's walk
## keeps its start.
static func age(body: Body, delta: float) -> void:
	body.t += delta
	if body.t >= body.clip_s:
		return
	for walker in body.child.figure.walkers:
		if walker.figure.step_up and walker.figure.walk != null:
			walker.figure.walk.t0 += delta


## Whether a new sample only LOST people: the unit stands as it did (the key's mode), fewer of them.
static func is_loss(piece: Map3DPiece, sampled: Dictionary) -> bool:
	var was: Array = piece.battle.sample_key if piece.battle != null else []
	var now: Array = sampled.get("key", [])
	if was.is_empty() or now.is_empty() or was[0] != now[0]:
		return false
	return _men(sampled.get("rows", [])) < men_of(piece)
