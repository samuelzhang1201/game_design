class_name Map3DQuays
extends RefCounted
## The towns' stone quays as the bake found them (bake/quays.csv), and their masonry: a wall along
## the water in level courses, its foot battered, a coping of large blocks, mooring posts, fenders
## and a paved walk behind. Pure and static, so a worker can build it.

const COLUMNS := ["burg_code", "top_m", "points"]
## The wall: how far its foot goes under the water, how high the weed stands on it, how far the
## foot stands out, the coping's height, depth and nose, the walk's width behind it.
const FOOT_M := 10.0
const TIDE_M := 2.0
const BATTER_M := 0.9
const COPING_M := 0.55
const COPING_DEEP_M := 1.7
const NOSE_M := 0.22
const WALK_M := 14.0
const BLOCK_M := 2.4  ## a coping block's length
const POST_M := 12.0  ## from one mooring post to the next
const FENDER_M := 6.0
const WEED := Color(0.42, 0.5, 0.34)
const TIMBER := Color(0.3, 0.23, 0.17)
const PAVED := Color(0.86, 0.84, 0.8)


class Quay:
	var top := 0.0
	var line := PackedVector2Array()  ## world XZ, the water on the right of the way
	var water := PackedFloat32Array()  ## the water's height at each point


## The bake's quays by settlement; {} without the file. `place`: a settlement's point (code ->
## world XZ, INF for one not on the map).
static func load_csv(path: String, place: Callable) -> Dictionary[String, Array]:
	var out: Dictionary[String, Array] = {}
	if not FileAccess.file_exists(path):
		return out
	for row in DataCsv.parse_csv(path, COLUMNS):
		var code := String(row["burg_code"])
		var at: Vector2 = place.call(code)
		if not at.is_finite():
			continue
		var quay := Quay.new()
		quay.top = float(row["top_m"])
		for pair in String(row["points"]).split("|", false):
			var xz := pair.split(" ", false)
			quay.line.append(at + Vector2(float(xz[0]), float(xz[1])))
			quay.water.append(float(xz[2]))
		if quay.line.size() < 2:
			continue
		if not out.has(code):
			out[code] = []
		out[code].append(quay)
	return out


## One surface's arrays for all `quays` of a town, in metres from `origin`; `dressed` with the
## coping's joints, the posts and the fenders, which only show from near.
static func arrays(quays: Array, origin: Vector3, dressed: bool) -> Array:
	var s := Map3DWallMasonry.Surface.new()
	s.origin = origin
	for quay: Quay in quays:
		__wall(s, quay, dressed)
	return s.arrays()


static func __wall(s: Map3DWallMasonry.Surface, quay: Quay, dressed: bool) -> void:
	var outs := __outs(quay.line)
	var shades: Array[Color] = [WEED, WEED, Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE, PAVED, Color.WHITE]
	for i in quay.line.size() - 1:
		var a := quay.line[i]
		var b := quay.line[i + 1]
		var along := (b - a).normalized()
		var o := Vector3(-along.y, 0.0, along.x)
		var from := __profile(quay.top, quay.water[i])
		var to := __profile(quay.top, quay.water[i + 1])
		for k in shades.size():
			var c: Array[Vector3] = [__at(a, outs[i], from[k]), __at(b, outs[i + 1], to[k]), __at(b, outs[i + 1], to[k + 1]), __at(a, outs[i], from[k + 1])]
			var normal := (o * (from[k + 1].y - from[k].y) + Vector3.UP * (from[k].x - from[k + 1].x)).normalized()
			s.face(c, normal, quay.water[i], quay.top, shades[k], quay.water[i + 1])
		if dressed:
			__dress(s, quay, i, along, o)
	for end in 2:  # a walk's two ends, closed down to the foot
		var i := (quay.line.size() - 1) * end
		var along := (quay.line[1] - quay.line[0]) if end == 0 else (quay.line[i] - quay.line[i - 1])
		var side := Vector3(along.x, 0.0, along.y).normalized() * (1.0 if end == 1 else -1.0)
		var line := __profile(quay.top, quay.water[i])
		s.face([__at(quay.line[i], outs[i], line[0]), __at(quay.line[i], outs[i], Vector2(0.0, quay.top)), __at(quay.line[i], outs[i], line[8]),
			__at(quay.line[i], outs[i], Vector2(-WALK_M, line[0].y))] as Array[Vector3], side, quay.water[i], quay.top)


## The wall in cross-section over water at `water`, from its foot over the coping and the walk to
## the land behind: (out from the line, height).
static func __profile(top: float, water: float) -> Array[Vector2]:
	var lip := top - COPING_M
	return [Vector2(BATTER_M, water - FOOT_M), Vector2(BATTER_M * 0.45, water), Vector2(BATTER_M * 0.3, water + TIDE_M), Vector2(0.0, lip),
		Vector2(NOSE_M, lip), Vector2(NOSE_M, top), Vector2(-COPING_DEEP_M, top), Vector2(-COPING_DEEP_M, top - 0.08),
		Vector2(-WALK_M, top - 0.08), Vector2(-WALK_M, top - 9.0)]


static func __at(p: Vector2, out: Vector2, e: Vector2) -> Vector3:
	return Vector3(p.x + out.x * e.x, e.y, p.y + out.y * e.x)


## At each point of the line the way out over the water, so long that both stretches keep their
## breadth round the bend.
static func __outs(line: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in line.size():
		var before := (line[i] - line[maxi(i - 1, 0)]).normalized()
		var after := (line[mini(i + 1, line.size() - 1)] - line[i]).normalized()
		if i == 0:
			before = after
		if i == line.size() - 1:
			after = before
		var middle := (before + after).normalized()
		out.append(Vector2(-middle.y, middle.x) / maxf(middle.dot(before), 0.5))
	return out


static func __dress(s: Map3DWallMasonry.Surface, quay: Quay, i: int, along: Vector2, o: Vector3) -> void:
	var a := quay.line[i]
	var b := quay.line[i + 1]
	var water := (quay.water[i] + quay.water[i + 1]) * 0.5
	var long := a.distance_to(b)
	var side := Vector3(along.x, 0.0, along.y)
	var spot := func(u: float, y: float, d: float) -> Vector3: return Vector3(a.x, y, a.y) + side * u + o * d
	var blocks := maxi(roundi(long / BLOCK_M), 1)
	for k in range(1, blocks):  # the joints of the coping
		var u := long * k / blocks
		s.box(spot.call(u, quay.top + 0.005, (NOSE_M - COPING_DEEP_M) * 0.5), side * 0.035, o * (NOSE_M + COPING_DEEP_M) * 0.5, Vector3.UP * 0.01, water, quay.top, Color(0.35, 0.33, 0.3))
		s.box(spot.call(u, quay.top - COPING_M * 0.5, NOSE_M), side * 0.035, Vector3.UP * COPING_M * 0.5, o * 0.012, water, quay.top, Color(0.35, 0.33, 0.3))
	var fenders := floori(long / FENDER_M)
	for k in fenders:
		var u := long * (k + 0.5) / fenders
		s.box(spot.call(u, lerpf(quay.water[i], quay.water[i + 1], u / long) + 1.35, 0.25), side * 0.24, Vector3.UP * 2.3, o * 0.34, water - 9.0, quay.top, TIMBER)
	var posts := floori(long / POST_M)
	for k in posts:
		var u := long * (k + 0.5) / posts
		var foot: Vector3 = spot.call(u, quay.top - 0.3, -COPING_DEEP_M - 0.6)
		s.pole(foot, foot + Vector3.UP * 1.5, 0.32, TIMBER)
		s.pole(foot + Vector3.UP * 1.5, foot + Vector3.UP * 1.9, 0.42, TIMBER)
