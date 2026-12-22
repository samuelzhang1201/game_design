class_name Map3DTownWall
extends RefCounted
## A walled settlement's curtain wall as one mesh: swept along the line the bake laid its
## `wall` and `wall_gate` rows on (bake_houses.fortify), from each gate to the next and
## to the water's edge, bent smoothly and following the ground. Geometry only, pure and static, safe on a worker:
## Map3DLayerWalls plans a wall, draws it and owns its material.
##
## The stone is laid in metres: UV is (along the wall, down its face), so it runs on without a
## joint. UV2.x is the height over the ground, for the stains. COLOR darkens a loop's hole.

const CURTAIN := "wall"
const GATE := "wall_gate"

## Metres between two cuts of the line.
const STEP_M := 4.0
## How far the masonry runs on under the ground.
const FOOT_M := 9.0
## Half the wall's thickness, how much its foot stands out and how high that slopes back.
const HALF_M := 3.4
const BATTER_M := 1.1
const BATTER_TOP_M := 3.4
## The walk behind the battlements, and the course that carries them out over the face.
const WALK_M := 12.4
const COURSE_M := 0.9
const COURSE_OUT_M := 0.45
## The battlements: how thick, the height of a gap's sill and of a merlon, and how wide.
const PARAPET_M := 1.2
const SILL_M := 14.2
const CREST_M := 16.2
const RIDGE_M := 0.35
const MERLON_M := 3.2
const GAP_M := 2.0
## An arrow loop in every second merlon.
const LOOP_W_M := 0.32
const LOOP_H_M := 1.5
const LOOP_SHADE := Color(0.06, 0.055, 0.05)
## The wall runs this far into a gatehouse, up to its towers.
const INTO_GATE_M := 5.0
## Two steps farther apart than this share of a step have open water between them.
const GAP_SHARE := 0.5


## One stretch from gate to gate: its cuts, each a point on the ground, the way out of the town
## there, and how far along the wall it stands.
class Run:
	var at := PackedVector3Array()
	var out := PackedVector2Array()
	var along := PackedFloat32Array()
	var closed := false


	func length() -> float: return along[along.size() - 1] if not along.is_empty() else 0.0


	## The ground point and the way out `u` metres along.
	func point(u: float) -> Array:
		var i := clampi(along.bsearch(u) - 1, 0, along.size() - 2)
		var f := clampf((u - along[i]) / maxf(along[i + 1] - along[i], 0.001), 0.0, 1.0)
		return [at[i].lerp(at[i + 1], f), out[i].lerp(out[i + 1], f).normalized()]


## The runs of one settlement's `rows` (Map3DHouses.load_csv's, by rank), `module_m` long each,
## on the ground `height_at` (world XZ -> metres).
static func plan(rows: Array, module_m: float, height_at: Callable) -> Array[Run]:
	var ring: Array[Dictionary] = []
	for h: Dictionary in rows:
		if h["type"] == CURTAIN or h["type"] == GATE:
			ring.append(h)
	var runs: Array[Run] = []
	var n := ring.size()
	if n < 3:
		return runs
	# where the line stops after a step: at a gate, or at the water, which the bake lays none across
	var stops := func(i: int) -> bool:
		return ring[i]["type"] == GATE or ring[(i + 1) % n]["type"] == GATE \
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
		if h["type"] == GATE:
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


## The mesh's arrays for `runs`, [] when there are none.
static func arrays(runs: Array[Run]) -> Array:
	var b := Build.new()
	for run: Run in runs:
		b.sweep(run)
		b.battlements(run)
		if not run.closed:
			b.end(run, 0.0, -1.0)
			b.end(run, run.length(), 1.0)
	return b.arrays()


## Where two neighbouring modules meet: midway between their nearest ends.
static func __joint(a: Dictionary, b: Dictionary, half: float) -> Vector2:
	return (__end_toward(a, b["at"], half) + __end_toward(b, a["at"], half)) * 0.5


static func __end_toward(h: Dictionary, to: Vector2, half: float) -> Vector2:
	var yaw := deg_to_rad(float(h["yaw_deg"]))
	var dir := Vector2(cos(yaw), -sin(yaw))
	var at: Vector2 = h["at"]
	return at + dir * half * (1.0 if dir.dot(to - at) >= 0.0 else -1.0)


## The open ground between two neighbouring steps' near ends.
static func __gap(a: Dictionary, b: Dictionary, module_m: float) -> float:
	return __end_toward(a, b["at"], module_m * 0.5).distance_to(__end_toward(b, a["at"], module_m * 0.5))


## Where a run that ends with step `h` ends: some way into the gate `beyond` it, or, at the water,
## at the step's own end, the one away from its other neighbour `back`.
static func __start(beyond: Dictionary, h: Dictionary, back: Dictionary, module_m: float) -> Vector2:
	var half := module_m * 0.5
	if beyond["type"] == GATE and __gap(beyond, h, module_m) <= module_m * GAP_SHARE:
		var joint := __joint(beyond, h, half)
		return joint + (joint - (h["at"] as Vector2)).normalized() * INTO_GATE_M
	var at: Vector2 = h["at"]
	return at * 2.0 - __end_toward(h, back["at"], half)


## The line through `pts`, curved and cut every STEP_M; `facing` a module of it, whose front
## says which side is out.
static func __run(pts: PackedVector2Array, facing: Dictionary, closed: bool, height_at: Callable) -> Run:
	var flat := PackedVector2Array()
	var last := pts.size() - 1
	for i in last:
		var before := pts[i - 1] if i > 0 else (pts[last - 1] if closed else pts[0] * 2.0 - pts[1])
		var after := pts[i + 2] if i + 2 <= last else (pts[1] if closed else pts[last] * 2.0 - pts[last - 1])
		var cuts := maxi(roundi(pts[i].distance_to(pts[i + 1]) / STEP_M), 1)
		for s in cuts:
			flat.append(pts[i].cubic_interpolate(pts[i + 1], before, after, float(s) / cuts))
	flat.append(pts[last])
	var run := Run.new()
	run.closed = closed
	var yaw := deg_to_rad(float(facing["yaw_deg"]))
	var front := Vector2(sin(yaw), cos(yaw))
	var nearest := 0
	for i in flat.size() - 1:
		if flat[i].distance_squared_to(facing["at"]) < flat[nearest].distance_squared_to(facing["at"]):
			nearest = i
	var side := 1.0 if (flat[nearest + 1] - flat[nearest]).orthogonal().dot(front) >= 0.0 else -1.0
	var end := flat.size() - 1
	var heights := PackedFloat32Array()
	for p: Vector2 in flat:
		heights.append(float(height_at.call(p)))
	var gone := 0.0
	for i in flat.size():
		var a := flat[i - 1] if i > 0 else (flat[end - 1] if closed else flat[0])
		var c := flat[i + 1] if i < end else (flat[1] if closed else flat[end])
		var y_a := heights[i - 1] if i > 0 else heights[end - 1 if closed else 0]
		var y_c := heights[i + 1] if i < end else heights[1 if closed else end]
		var y := (y_a + 2.0 * heights[i] + y_c) * 0.25
		if i > 0:
			gone += flat[i].distance_to(flat[i - 1])
		run.at.append(Vector3(flat[i].x, y, flat[i].y))
		run.out.append((c - a).orthogonal().normalized() * side)
		run.along.append(gone)
	return run


## The mesh as it is laid, quad by quad.
class Build:
	var __v := PackedVector3Array()
	var __n := PackedVector3Array()
	var __t := PackedFloat32Array()
	var __uv := PackedVector2Array()
	var __up := PackedVector2Array()
	var __c := PackedColorArray()
	var __i := PackedInt32Array()


	## The wall's body, a strip along the run for each face between two corners of its section:
	## (metres out from the middle, metres over the ground).
	func sweep(run: Run) -> void:
		var h := HALF_M
		var over := h + COURSE_OUT_M
		var line := PackedVector2Array([Vector2(h + BATTER_M, -FOOT_M), Vector2(h + BATTER_M, 0.0), Vector2(h, BATTER_TOP_M),
				Vector2(h, WALK_M - COURSE_M), Vector2(over, WALK_M - COURSE_M + 0.35), Vector2(over, SILL_M),
				Vector2(over - PARAPET_M, SILL_M), Vector2(over - PARAPET_M, WALK_M), Vector2(-h, WALK_M),
				Vector2(-h, -FOOT_M)])
		var down := 0.0
		for k in line.size() - 1:
			var a := line[k]
			var b := line[k + 1]
			var face := Vector2(b.y - a.y, a.x - b.x).normalized()
			var from := down
			down -= a.distance_to(b)
			var base := __v.size()
			for i in run.at.size():
				var o := Vector3(run.out[i].x, 0.0, run.out[i].y)
				for p: Vector2 in [a, b]:
					__point(run.at[i] + o * p.x + Vector3.UP * p.y, o * face.x + Vector3.UP * face.y, o,
						Vector2(run.along[i], from if p == a else down), p.y)
			for i in run.at.size() - 1:
				__quad(base + 2 * i, base + 2 * i + 1, base + 2 * i + 3, base + 2 * i + 2)


	## The merlons along the run, as many as fit evenly.
	func battlements(run: Run) -> void:
		var count := maxi(roundi(run.length() / (MERLON_M + GAP_M)), 1)
		var pitch := run.length() / count
		var wide := pitch - GAP_M
		if wide < 0.5:
			return
		for m in count:
			__merlon(run, (m + 0.5) * pitch - wide * 0.5, wide, m % 2 == 0)


	func __merlon(run: Run, from: float, wide: float, loop: bool) -> void:
		var outer := HALF_M + COURSE_OUT_M
		var inner := outer - PARAPET_M
		var ends := [run.point(from), run.point(from + wide)]
		var corner := func(e: int, x: float, y: float) -> Vector3:
			var o: Vector2 = ends[e][1]
			return (ends[e][0] as Vector3) + Vector3(o.x, 0.0, o.y) * x + Vector3.UP * y
		var o2: Vector2 = ((ends[0][1] as Vector2) + (ends[1][1] as Vector2)).normalized()
		var o := Vector3(o2.x, 0.0, o2.y)
		var side := ((ends[1][0] as Vector3) - (ends[0][0] as Vector3)).normalized()
		var mid := (outer + inner) * 0.5
		var top := CREST_M + RIDGE_M
		var u := Vector2(from, 0.0)
		face([corner.call(0, outer, SILL_M), corner.call(1, outer, SILL_M), corner.call(1, outer, CREST_M),
			corner.call(0, outer, CREST_M)], o, side, u, SILL_M)
		face([corner.call(0, inner, SILL_M), corner.call(1, inner, SILL_M), corner.call(1, inner, CREST_M),
			corner.call(0, inner, CREST_M)], -o, side, u, SILL_M)
		face([corner.call(0, outer, CREST_M), corner.call(1, outer, CREST_M), corner.call(1, mid, top),
			corner.call(0, mid, top)], (o * RIDGE_M + Vector3.UP * PARAPET_M * 0.5).normalized(), side, u, CREST_M)
		face([corner.call(0, inner, CREST_M), corner.call(1, inner, CREST_M), corner.call(1, mid, top),
			corner.call(0, mid, top)], (-o * RIDGE_M + Vector3.UP * PARAPET_M * 0.5).normalized(), side, u, CREST_M)
		for e in 2:
			face([corner.call(e, inner, SILL_M), corner.call(e, outer, SILL_M), corner.call(e, outer, CREST_M),
				corner.call(e, inner, CREST_M)], side * (-1.0 if e == 0 else 1.0), o, u, SILL_M)
			face([corner.call(e, inner, CREST_M), corner.call(e, outer, CREST_M), corner.call(e, mid, top)], side * (-1.0 if e == 0 else 1.0), o, u, CREST_M)
		if loop:
			var at := run.point(from + wide * 0.5)
			var foot := (at[0] as Vector3) + o * (outer + 0.03) + Vector3.UP * (SILL_M + 0.1)
			var half := side * LOOP_W_M * 0.5
			face([foot - half, foot + half, foot + half + Vector3.UP * LOOP_H_M, foot - half + Vector3.UP * LOOP_H_M],
				o, side, u, SILL_M, LOOP_SHADE)


	## A run's open end, shut inside the gatehouse.
	func end(run: Run, u: float, way: float) -> void:
		var at := run.point(u)
		var o := Vector3((at[1] as Vector2).x, 0.0, (at[1] as Vector2).y)
		var p: Vector3 = at[0]
		var n := run.at.size()
		var side := (run.at[1] - run.at[0]).normalized() if way < 0.0 else (run.at[n - 1] - run.at[n - 2]).normalized()
		face([p - o * HALF_M - Vector3.UP * FOOT_M, p + o * HALF_M - Vector3.UP * FOOT_M, p + o * HALF_M + Vector3.UP * WALK_M,
			p - o * HALF_M + Vector3.UP * WALK_M], side * way, o, Vector2.ZERO, -FOOT_M)


	## A flat face of three or four corners, the first two its foot, `height` over the ground.
	func face(c: Array, normal: Vector3, along: Vector3, u: Vector2, height: float, shade := Color.WHITE) -> void:
		var base := __v.size()
		for i in c.size():
			var p: Vector3 = c[i]
			var rise := p - (c[0] as Vector3)
			var x := rise.dot(along)
			var y := (rise - along * x).length()
			__point(p, normal, Vector3.ZERO, u + Vector2(x, -height - y), height + y, along, shade)
		__quad(base, base + 1, base + 2, base + 3 if c.size() == 4 else base + 2)


	func arrays() -> Array:
		if __v.is_empty():
			return []
		var out := []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = __v
		out[Mesh.ARRAY_NORMAL] = __n
		out[Mesh.ARRAY_TANGENT] = __t
		out[Mesh.ARRAY_TEX_UV] = __uv
		out[Mesh.ARRAY_TEX_UV2] = __up
		out[Mesh.ARRAY_COLOR] = __c
		out[Mesh.ARRAY_INDEX] = __i
		return out


	## `out` the way out of the town, for a swept point: its tangent runs along the wall.
	func __point(p: Vector3, normal: Vector3, out: Vector3, uv: Vector2, height: float,
			along := Vector3.ZERO, shade := Color.WHITE) -> void:
		var t := along if along != Vector3.ZERO else Vector3(-out.z, 0.0, out.x)
		__v.append(p)
		__n.append(normal)
		__t.append_array([t.x, t.y, t.z, 1.0])
		__uv.append(uv)
		__up.append(Vector2(height, 0.0))
		__c.append(shade)


	## Two triangles, one when `c` is `d`, that face the way their normals do (the engine's
	## front is clockwise).
	func __quad(a: int, b: int, c: int, d: int) -> void:
		var turned := (__v[c] - __v[a]).cross(__v[b] - __v[a]).dot(__n[a]) < 0.0
		__i.append_array([a, c, b] if turned else [a, b, c])
		if c != d:
			__i.append_array([a, d, c] if turned else [a, c, d])
