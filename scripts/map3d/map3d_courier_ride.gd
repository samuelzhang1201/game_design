class_name Map3DCourierRide
extends RefCounted
## The pure maths of a courier's drawn ride, read by Map3DLayerCouriers: how
## far along his road the day's share puts him, and his FADE the moment he
## delivers — as the day ends,
## since he rides evenly to its end. Pure but for `apply`,
## `ghost` and `fade_ghosts`, which only set his meshes' transparency, pause
## his clip and free a faded piece. Never the session.


## A figure that fades out of the map when it is done: a courier, a man leaving a battlefield.
class Fading:
	var node: Node3D
	var anim: AnimationPlayer  ## null for a model with no clips
	var alpha := 1.0  ## how far it is still seen (apply)

	func _init(p_node: Node3D, p_anim: AnimationPlayer = null) -> void:
		node = p_node
		anim = p_anim


## 1 before he delivered (`elapsed` < 0), falling to 0 over `fade_s` real seconds.
static func alpha(elapsed: float, fade_s: float) -> float:
	if elapsed < 0.0:
		return 1.0
	return clampf(1.0 - elapsed / fade_s, 0.0, 1.0) if fade_s > 0.0 else 0.0


## His meshes see-through by 1 - `a`, set only when it changed.
static func apply(piece: Fading, a: float) -> void:
	if is_equal_approx(piece.alpha, a):
		return
	piece.alpha = a
	fade(piece.node, a)


## Every mesh under `node` see-through by 1 - `a`, set only where it differs.
static func fade(node: Node3D, a: float) -> void:
	for m: MeshInstance3D in Map3DUnits.meshes(node):
		if not is_equal_approx(m.transparency, 1.0 - a):
			m.transparency = 1.0 - a


## Whether courier `id`, gone from the state, fades where he delivered — his
## last ride (`ride`) ended on the column and his `piece` is drawn — noting it
## in `ghosts` (id -> real seconds fading, from `faded`): the kernel lets him go
## as the day ends, his piece stays to fade out there.
static func ghost(ghosts: Dictionary, id: int, ride: Dictionary, piece: Fading, faded: float) -> bool:
	if ghosts.has(id):
		return true
	if not bool(ride.get("ends", false)) or not piece.node.visible:
		return false
	ghosts[id] = faded
	if piece.anim != null:
		piece.anim.pause()  # he has arrived: no gallop in place
	return true


## Every ghost a `delta` further faded, freed (from `pieces` too) once gone.
static func fade_ghosts(ghosts: Dictionary, pieces: Dictionary, delta: float, fade_s: float) -> void:
	for id in ghosts.keys():
		ghosts[id] = float(ghosts[id]) + delta
		var a := alpha(float(ghosts[id]), fade_s)
		if pieces.has(id) and a > 0.0:
			apply(pieces[id], a)
			continue
		if pieces.has(id):
			(pieces[id] as Fading).node.queue_free()
			pieces.erase(id)
		ghosts.erase(id)


## `dist` along the points of `queue` from `now`, dropping each point reached.
static func walk_along(now: Vector2, queue: Array, dist: float) -> Vector2:
	var at := now
	var left := dist
	while not queue.is_empty():
		var to: Vector2 = queue[0]
		var d := at.distance_to(to)
		if d > left:
			return at + (to - at) / d * left
		left -= d
		at = to
		queue.pop_front()
	return at


static func length_along(now: Vector2, points: Array) -> float:
	var total := 0.0
	var at := now
	for p: Vector2 in points:
		total += at.distance_to(p)
		at = p
	return total
