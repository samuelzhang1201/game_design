class_name Map3DMarchMen
extends RefCounted
## The men of a unit on the march, each on his own feet. The piece goes along its road; each man walks
## to his own place in it, only ever the way he faces, and his legs go as fast as the ground he covers
## this frame, so no foot slides: not at the start, in a bend, at a day's turn or at the halt. In a bend
## the piece wheels no faster than they can walk with it (`wheel`); for a new way far off the old one,
## and at the halt, its places turn at once and each man takes the one nearest to him (`turn_places`).
## Halted, he walks what is left to his place and turns to face with the rest; once all have, the piece
## is one standing crowd again (`Map3DPiece.Lag.men` is empty). A piece off the screen has no men on
## their feet: they are in their places. On a stopped clock everybody stays where he is, and on a faster
## one all of it goes as much faster. View-only; real seconds, no RNG.

const TREAD := 0.4  ## the least MARCH rate of a man who turns on the spot: his feet step round
const STILL := 0.01  ## a place that moves slower than this share of the arm's own walk stands
const NEAR_S := 0.03  ## a man this many seconds' walk from a place that stands is in it
const TURNS := 0.5  ## radians a second from which a man's feet step round
const LONGEST_S := 0.05  ## a longer frame is walked in steps of this
const FAR_OFF := PI / 4.0  ## a new way this far off the old one is not wheeled into


## The men of `code`'s standing piece get on their feet where they stand: called before it moves.
static func set_off(repo: DataRepository, piece: Map3DPiece, code: String) -> void:
	var trail := piece.lag
	if not trail.men.is_empty() or piece.rally != null or not trail.running or piece.seat.key.is_empty() \
			or piece.build.figs.is_empty() or piece.build.clip_s <= 0.0 or piece.build.stride_m <= 0.0:
		return
	trail.places = __places(piece)
	trail.centre = piece.seat.key[0]
	trail.scale = piece.build.node.transform.basis.get_scale().x
	for i in piece.build.figs.size():
		trail.men.append(Map3DPiece.Walker.new(trail.places[__slot(piece, i)], float(piece.seat.key[1]),
			Map3DMarchLag.tau(code, i, repo.bal("map3d_march_lag_min_s"), repo.bal("map3d_march_lag_max_s"))))


## The yaw of `piece`'s places after this frame (`delta` seconds at `clock` times the pace), from `yaw`
## toward `want`; `speed` is what it marches at, world metres a second, 0 when it has halted.
static func turn_places(repo: DataRepository, piece: Map3DPiece, yaw: float, want: float, speed: float, delta: float, clock: int) -> float:
	if clock <= 0:
		return yaw
	if speed > 0.0 and absf(angle_difference(yaw, want)) <= FAR_OFF:
		return rotate_toward(yaw, want, wheel(repo, piece, speed) * delta)
	piece.lag.retaken = true
	return want


## One frame of `code`'s men: `walks` whether their piece is on its road now, at `clock` times the pace.
static func step(repo: DataRepository, piece: Map3DPiece, code: String, delta: float, clock: int, walks: bool, height_at: Callable) -> void:
	var trail := piece.lag
	if trail.men.is_empty():
		return
	var k := piece.build.node.transform.basis.get_scale().x
	var centre: Vector2 = piece.seat.key[0]
	if not trail.running or not is_equal_approx(trail.scale, k) \
			or centre.distance_to(trail.centre) > 4.0 * piece.build.extent.length() * k:
		__dismiss(piece)  # off the screen, drawn at another size, set down elsewhere: they stand there at once
		return
	if clock <= 0 or delta <= 0.0:
		return
	var places := __places(piece)
	var game_s := delta * clock
	var own := own_pace(piece, k)
	var yaw := float(piece.seat.key[1])
	var went := (centre - trail.centre) / game_s
	if trail.retaken:
		__retake(piece, places)
	var home := not walks
	for i in trail.men.size():
		var man := trail.men[i]
		var slot := __slot(piece, i)
		follow(repo, man, places[slot], went if trail.retaken else (places[slot] - trail.places[slot]) / game_s, yaw, own, walks, game_s)
		home = home and man.there
		var stature := float(piece.build.statures[i]) if i < piece.build.statures.size() else 1.0
		__pace(piece, i, code, man, k * stature, clock, delta)
	trail.places = places
	trail.centre = centre
	trail.retaken = false
	if home:
		__dismiss(piece)
		return
	lay(repo, piece, height_at)


## The men's places in the world are kept when their piece is seated anew: each is put back where he
## stands, on the ground under him.
static func lay(repo: DataRepository, piece: Map3DPiece, height_at: Callable) -> void:
	if piece.lag.men.is_empty():
		return
	var node := piece.build.node
	var back := node.transform.affine_inverse()
	for i in piece.lag.men.size():
		var man := piece.lag.men[i]
		var fig: Node3D = piece.build.figs[i]
		fig.position = back * Vector3(man.xz.x, node.position.y, man.xz.y)
		fig.rotation.y = man.yaw - float(piece.seat.key[1])
	Map3DUnitRig.plant(repo, height_at, piece)


## `man` one frame nearer his place `to`, which moves at `v` (world metres a second) in a unit that is
## `marching` or has halted; `own` is his walk's own pace. He makes up what he is off his place in his
## own time (`tau`), turning into the way he has to go and covering ground only as far as he faces it.
## On a place that stands he turns to `yaw`; `there` once he faces so. `moved` is the ground covered.
static func follow(repo: DataRepository, man: Map3DPiece.Walker, to: Vector2, v: Vector2, yaw: float, own: float,
		marching: bool, delta: float) -> void:
	var steps := maxi(1, ceili(delta / LONGEST_S))
	var dt := delta / steps
	var turn := deg_to_rad(repo.bal("map3d_rally_turn_deg_per_s")) * dt
	var speeds_up := 1.0 - exp(-dt / repo.bal("map3d_march_start_s"))
	var stands := v.length() < STILL * own
	var was := man.yaw
	man.moved = 0.0
	man.there = false
	for s in steps:
		var gap := to - v * (dt * (steps - s)) - man.xz  # as the step begins
		var want := v + gap / man.tau
		if stands:
			if gap.length() <= NEAR_S * own:
				man.speed = 0.0
				man.there = marching or absf(angle_difference(man.yaw, yaw)) < 0.001
				if not marching:
					man.yaw = rotate_toward(man.yaw, yaw, turn)
				continue
			want = gap.normalized() * clampf(want.length(), own * TREAD, gap.length() / dt)
		want = want.limit_length(maxf(v.length() * repo.bal("map3d_march_catch"), own))
		man.yaw = rotate_toward(man.yaw, Map3DUnits.facing_yaw(want), turn)
		var ahead := Vector2(-sin(man.yaw), -cos(man.yaw))
		var goes := maxf(0.0, want.dot(ahead))
		man.speed = minf(goes, lerpf(man.speed, goes, speeds_up))
		man.xz += ahead * man.speed * dt
		man.moved += man.speed * dt
	man.turns = absf(angle_difference(was, man.yaw)) > TURNS * delta


## How fast the walk of `piece`'s arm goes at its clip's own speed, world metres a second at scale `k`.
static func own_pace(piece: Map3DPiece, k: float) -> float:
	return piece.build.stride_m * k / piece.build.clip_s


## The radians a second `piece` may wheel as it goes `speed` world metres a second: the man farthest from
## its middle goes at most `map3d_march_wheel_share` of that on top.
static func wheel(repo: DataRepository, piece: Map3DPiece, speed: float) -> float:
	var reach := piece.build.extent.length() * piece.build.node.transform.basis.get_scale().x
	return repo.bal("map3d_march_wheel_share") * speed / maxf(reach, 0.001)


## The place of man `i` in the crowd (`Lag.slot_of`; his own until the places were taken anew).
static func __slot(piece: Map3DPiece, i: int) -> int:
	return piece.lag.slot_of[i] if not piece.lag.slot_of.is_empty() else i


## The places have turned: the men take them anew, the nearest man and place first.
static func __retake(piece: Map3DPiece, places: PackedVector2Array) -> void:
	var pairs: Array[Vector3] = []  # how far, man, place
	for i in piece.lag.men.size():
		for slot in places.size():
			pairs.append(Vector3(piece.lag.men[i].xz.distance_to(places[slot]), i, slot))
	pairs.sort()
	var slot_of := PackedInt32Array()
	slot_of.resize(places.size())
	slot_of.fill(-1)
	for pair in pairs:
		if slot_of[int(pair.y)] < 0 and not slot_of.has(int(pair.z)):
			slot_of[int(pair.y)] = int(pair.z)
	piece.lag.slot_of = slot_of


## Everybody in his place, facing with the piece; the players go at the march's pace again, for a halt
## held to its next footfall (Map3DUnitSettle) counts on it.
static func __dismiss(piece: Map3DPiece) -> void:
	if piece.lag.men.is_empty():
		return
	for i in piece.lag.men.size():
		var fig: Node3D = piece.build.figs[i]
		var slot: Vector3 = piece.build.slots[__slot(piece, i)]
		fig.position = Vector3(slot.x, fig.position.y, slot.z)
		fig.rotation.y = 0.0
		var anim: AnimationPlayer = piece.build.anims[i]
		if not anim.has_meta("duel"):
			anim.speed_scale = 0.0  # his feet have stopped, until the piece's own pace is set again
	piece.lag.men.clear()
	piece.lag.retaken = false
	Map3DUnitRig.drop_pace(piece)


## The legs of man `i`, drawn at `size` times his model, go as fast as he does; one who only turns treads
## the ground.
static func __pace(piece: Map3DPiece, i: int, code: String, man: Map3DPiece.Walker, size: float, clock: int, delta: float) -> void:
	var anim: AnimationPlayer = piece.build.anims[i]
	if anim.has_meta("duel"):
		return
	var build := piece.build
	var speed := man.moved / delta / size  # model metres a second
	if build.phase_map.is_empty():
		anim.speed_scale = maxf(speed * build.clip_s / build.stride_m, TREAD * clock if man.turns else 0.0)
	else:
		anim.speed_scale = Map3DUnitRig.mapped_rate(anim, build.phase_map, build.clip_s, speed, delta, Map3DMarchLag.phase(code, i))


## Where each man's place in the piece is, world XZ.
static func __places(piece: Map3DPiece) -> PackedVector2Array:
	var out := PackedVector2Array()
	for slot: Vector3 in piece.build.slots:
		var at := piece.build.node.transform * slot
		out.append(Vector2(at.x, at.z))
	return out
