class_name Map3DTownWall
extends RefCounted
## A walled settlement's works, planned from the rows the bake laid (bake_houses.fortify): the
## curtain wall along its `wall` and `wall_gate` rows, from each gate to the next and to the water's
## edge, in straight sides that turn at their corners; a gatehouse on each gate row, a tower on
## each `wall_tower` row. Pure and static: Map3DLayerWalls plans a settlement on the main thread,
## where the ground is read, and Map3DWallMasonry builds it on a worker.

const CURTAIN := "wall"
const GATE := "wall_gate"
const TOWER := "wall_tower"

## Metres between two readings of the ground.
const STEP_M := 4.0
## The ground round a tower or gatehouse is read this far from its middle.
const POST_REACH_M := 9.0
## The wall runs this far into a gatehouse, up to its towers.
const INTO_GATE_M := 5.0
## Two steps farther apart than this share of a step have open water between them.
const GAP_SHARE := 0.5
## Two sides whose ways out agree this well (their dot) are one straight side.
const STRAIGHT := 0.999


## One stretch from gate to gate: its cuts, each a point on the ground, its side's own way out of
## the town, the way its section leans there to meet the next side's at the corner (mitred: one
## metre out is one metre off the wall), and how far along the wall it stands. A cut stands twice
## where two steps meet, once for each side. `corners`: how far along it turns, its two ends too.
class Run:
	var at := PackedVector3Array()
	var out := PackedVector2Array()
	var lean := PackedVector2Array()
	var corners := PackedFloat32Array()
	var along := PackedFloat32Array()
	var closed := false


	func length() -> float: return along[along.size() - 1] if not along.is_empty() else 0.0


	## The ground point, the lean and the way out `u` metres along; where two steps meet, the way
	## out is the first one's.
	func point(u: float) -> Array:
		var i := clampi(along.bsearch(u) - 1, 0, along.size() - 2)
		var f := clampf((u - along[i]) / maxf(along[i + 1] - along[i], 0.001), 0.0, 1.0)
		return [at[i].lerp(at[i + 1], f), lean[i].lerp(lean[i + 1], f), out[i]]


## A tower or a gatehouse: its middle on the ground, its way out of the town, and the highest
## ground at its foot.
class Post:
	var gate := false
	var at := Vector3.ZERO
	var out := Vector2.DOWN
	var high := 0.0
	var ways: Array[Vector2] = []  ## where the wall leaves it, on either hand


## Everything a settlement's masonry is made of.
class Works:
	var origin := Vector3.ZERO
	var runs: Array[Run] = []
	var posts: Array[Post] = []


	func length() -> float: return runs.reduce(func(sum: float, run: Run) -> float: return sum + run.length(), 0.0)


## The stages a wall goes up in: a third of its length, two thirds, all of it, and with the last its
## gates and towers.
const STAGES := 4


## The stage a wall of `days` of work has reached after `done` of them: STAGES once it stands.
static func stage_of(done: int, days: int) -> int:
	@warning_ignore("integer_division")  # whole stages
	return clampi(done * STAGES / maxi(days, 1), 0, STAGES)


## `whole` as far as it stands at `stage`: the curtain from its first gate on.
static func in_building(whole: Works, stage: int) -> Works:
	if stage >= STAGES:
		return whole
	var out := Works.new()
	out.origin = whole.origin
	var left := whole.length() * stage / (STAGES - 1)
	for run in whole.runs:
		if left < STEP_M:
			break
		out.runs.append(run if left >= run.length() else __first(run, left))
		left -= run.length()
	return out


## The first `u` metres of `run`.
static func __first(run: Run, u: float) -> Run:
	var end := run.point(u)
	var cuts := run.along.bsearch(u)
	var out := Run.new()
	out.at = run.at.slice(0, cuts)
	out.lean = run.lean.slice(0, cuts)
	out.out = run.out.slice(0, cuts)
	out.along = run.along.slice(0, cuts)
	out.at.append(end[0])
	out.lean.append(end[1])
	out.out.append(end[2])
	out.along.append(u)
	for corner in run.corners:
		if corner < u:
			out.corners.append(corner)
	out.corners.append(u)
	return out


## One settlement's works, from the same rows as runs().
static func works(rows: Array, module_m: float, height_at: Callable) -> Works:
	var out := Works.new()
	out.runs = runs_of(rows, module_m, height_at)
	if not out.runs.is_empty():
		out.origin = out.runs[0].at[0]
	for h: Map3DHouse in rows:
		if h.type != GATE and h.type != TOWER:
			continue
		var post := Post.new()
		var at := h.at
		var yaw := deg_to_rad(h.yaw_deg)
		post.gate = h.type == GATE
		post.out = Vector2(sin(yaw), cos(yaw))
		post.at = Vector3(at.x, float(height_at.call(at)), at.y)
		post.high = post.at.y
		for k in 4:
			post.high = maxf(post.high, float(height_at.call(at + post.out.rotated(k * PI / 2.0) * POST_REACH_M)))
		post.ways = __ways(rows, at)
		out.posts.append(post)
	return out


## The way from a tower at `at` along the wall on either hand: to the steps next to it.
static func __ways(rows: Array, at: Vector2) -> Array[Vector2]:
	var steps: Array[Vector2] = []
	for h: Map3DHouse in rows:
		if (h.type == CURTAIN or h.type == GATE) and h.at.distance_to(at) > 1.0:
			steps.append(h.at)
	steps.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.distance_squared_to(at) < b.distance_squared_to(at))
	var out: Array[Vector2] = []
	for p: Vector2 in steps.slice(0, 2):
		out.append((p - at).normalized())
	return out


## The runs of one settlement's `rows` (Map3DHouses.load_csv's, by rank), `module_m` long each,
## on the ground `height_at` (world XZ -> metres).
static func runs_of(rows: Array, module_m: float, height_at: Callable) -> Array[Run]:
	var ring: Array[Map3DHouse] = []
	for h: Map3DHouse in rows:
		if h.type == CURTAIN or h.type == GATE:
			ring.append(h)
	var runs: Array[Run] = []
	var n := ring.size()
	if n < 3:
		return runs
	# where the line stops after a step: at a gate, or at the water, which the bake lays none across
	var stops := func(i: int) -> bool:
		return ring[i].type == GATE or ring[(i + 1) % n].type == GATE \
			or __gap(ring[i], ring[(i + 1) % n], module_m) > module_m * GAP_SHARE
	var first := range(n).find_custom(stops)
	var line := PackedVector2Array()
	if first < 0:
		for i in n + 1:
			line.append(__joint(ring[posmod(i - 1, n)], ring[i % n], module_m * 0.5))
		runs.append(__run(line, ring[0], true, height_at))
		return runs
	for k in range(1, n + 1):
		var i := (first + k) % n
		var h := ring[i]
		if h.type == GATE:
			continue
		if line.is_empty():
			line.append(__start(ring[posmod(i - 1, n)], h, ring[(i + 1) % n], module_m))
		var after := ring[(i + 1) % n]
		if not stops.call(i):
			line.append(__joint(h, after, module_m * 0.5))
			continue
		line.append(__start(after, h, ring[posmod(i - 1, n)], module_m))
		runs.append(__run(line, h, false, height_at))
		line = PackedVector2Array()
	return runs


## Where two neighbouring modules meet: midway between their nearest ends.
static func __joint(a: Map3DHouse, b: Map3DHouse, half: float) -> Vector2:
	return (__end_toward(a, b.at, half) + __end_toward(b, a.at, half)) * 0.5


static func __end_toward(h: Map3DHouse, to: Vector2, half: float) -> Vector2:
	var yaw := deg_to_rad(h.yaw_deg)
	var dir := Vector2(cos(yaw), -sin(yaw))
	var at := h.at
	return at + dir * half * h.stretch * (1.0 if dir.dot(to - at) >= 0.0 else -1.0)


## The open ground between two neighbouring steps' near ends.
static func __gap(a: Map3DHouse, b: Map3DHouse, module_m: float) -> float:
	return __end_toward(a, b.at, module_m * 0.5).distance_to(__end_toward(b, a.at, module_m * 0.5))


## Where a run that ends with step `h` ends: some way into the gate `beyond` it, or, at the water,
## at the step's own end, the one away from its other neighbour `back`.
static func __start(beyond: Map3DHouse, h: Map3DHouse, back: Map3DHouse, module_m: float) -> Vector2:
	var half := module_m * 0.5
	if beyond.type == GATE and __gap(beyond, h, module_m) <= module_m * GAP_SHARE:
		var joint := __joint(beyond, h, half)
		return joint + (joint - h.at).normalized() * INTO_GATE_M
	var at := h.at
	return at * 2.0 - __end_toward(h, back.at, half)


## The line through `pts`, cut every STEP_M; `facing` a module of it, whose front says which side
## is out.
static func __run(pts: PackedVector2Array, facing: Map3DHouse, closed: bool, height_at: Callable) -> Run:
	var sides := pts.size() - 1
	var yaw := deg_to_rad(facing.yaw_deg)
	var front := Vector2(sin(yaw), cos(yaw))
	var nearest := 0
	for s in sides:
		if __middle(pts, s).distance_squared_to(facing.at) < __middle(pts, nearest).distance_squared_to(facing.at):
			nearest = s
	var hand := 1.0 if (pts[nearest + 1] - pts[nearest]).orthogonal().dot(front) >= 0.0 else -1.0
	var outs := PackedVector2Array()
	var cuts := PackedInt32Array()
	var heights := PackedFloat32Array()
	for s in sides:
		outs.append((pts[s + 1] - pts[s]).orthogonal().normalized() * hand)
		cuts.append(maxi(roundi(pts[s].distance_to(pts[s + 1]) / STEP_M), 1))
		for c in cuts[s]:
			heights.append(float(height_at.call(pts[s].lerp(pts[s + 1], float(c) / cuts[s]))))
	heights.append(float(height_at.call(pts[sides])))
	var end := heights.size() - 1
	var run := Run.new()
	run.closed = closed
	var gone := 0.0
	var h := 0
	for s in sides:
		var before := outs[s - 1] if s > 0 else (outs[sides - 1] if closed else outs[s])
		var after := outs[s + 1] if s < sides - 1 else (outs[0] if closed else outs[s])
		var long := pts[s].distance_to(pts[s + 1])
		if s == 0 or before.dot(outs[s]) < STRAIGHT:
			run.corners.append(gone)
		for c in cuts[s] + 1:
			var f := float(c) / cuts[s]
			var i := h + c
			var low := heights[i - 1] if i > 0 else heights[end - 1 if closed else 0]
			var high := heights[i + 1] if i < end else heights[1 if closed else end]
			var p := pts[s].lerp(pts[s + 1], f)
			run.at.append(Vector3(p.x, (low + 2.0 * heights[i] + high) * 0.25, p.y))
			run.out.append(outs[s])
			run.lean.append(__mitre(before, outs[s]).lerp(__mitre(outs[s], after), f))
			run.along.append(gone + long * f)
		h += cuts[s]
		gone += long
	run.corners.append(gone)
	return run


static func __middle(pts: PackedVector2Array, s: int) -> Vector2: return (pts[s] + pts[s + 1]) * 0.5


## Where two sides' faces, one metre out, meet.
static func __mitre(a: Vector2, b: Vector2) -> Vector2: return (a + b) / maxf(1.0 + a.dot(b), 0.4)
