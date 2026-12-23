class_name Map3DQuays
extends RefCounted
## The towns' stone quays as the bake found them (bake/quays.csv), and their masonry: a wall along
## the water in level courses, its foot battered, a coping of large blocks, mooring posts, fenders
## and a paved walk behind. Pure and static, so a worker can build it.

const COLUMNS := ["burg_code", "top_m", "points", "gaps"]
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
## Where a pier meets the quay, steps go down from the walk to the pier's deck.
const TREAD_M := 0.6
const RISE_M := 0.34
const TIMBER := Color(0.3, 0.23, 0.17)


class Quay:
	var top := 0.0
	var line := PackedVector2Array()  ## world XZ, the water on the right of the way
	var water := PackedFloat32Array()  ## the water's height at each point
	var gaps: Array[Gap] = []


## A stretch of a quay's line where its edge is kept free: a pier meets it there, or a flight of
## steps has its place.
class Gap:
	var pier := false
	var from := 0.0  ## metres along the line
	var to := 0.0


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
		for part in String(row["gaps"]).split("|", false):
			var words := part.split(" ", false)
			var gap := Gap.new()
			gap.pier = words[0] == "pier"
			gap.from = float(words[1]) - float(words[2]) * 0.5
			gap.to = float(words[1]) + float(words[2]) * 0.5
			quay.gaps.append(gap)
		if not out.has(code):
			out[code] = []
		out[code].append(quay)
	return out


## Spots down the middle of a quay's walk, no more than `step` metres apart, world XZ.
static func walk(quay: Quay, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var outs := __outs(quay.line)
	for i in quay.line.size() - 1:
		var a := quay.line[i] - outs[i] * WALK_M * 0.5
		var b := quay.line[i + 1] - outs[i + 1] * WALK_M * 0.5
		var n := maxi(ceili(a.distance_to(b) / step), 1)
		for k in n + 1:
			out.append(a.lerp(b, float(k) / n))
	return out


## One surface's arrays for all `quays` of a town, in metres from `origin`; `dressed` with the
## coping's joints, the posts and the fenders, which only show from near. `deck_m`: a pier's deck
## over the water.
static func arrays(quays: Array, origin: Vector3, deck_m: float, dressed: bool) -> Array:
	var s := Map3DWallMasonry.Surface.new()
	s.origin = origin
	for quay: Quay in quays:
		__wall(s, __cut(quay), deck_m, dressed)
	return s.arrays()


static func __wall(s: Map3DWallMasonry.Surface, quay: Quay, deck_m: float, dressed: bool) -> void:
	var outs := __outs(quay.line)
	var last := quay.line.size() - 1
	var far := 0.0
	var was_pier := false
	for i in last:
		var a := quay.line[i]
		var b := quay.line[i + 1]
		var long := a.distance_to(b)
		var along := (b - a) / long
		var gap := __gap_at(quay, far + long * 0.5)
		far += long
		var pier := gap != null and gap.pier
		var from := __landing(quay.top, quay.water[i], deck_m) if pier else __profile(quay.top, quay.water[i])
		var to := __landing(quay.top, quay.water[i + 1], deck_m) if pier else __profile(quay.top, quay.water[i + 1])
		var o := Vector3(-along.y, 0.0, along.x)
		for k in from.size() - 1:
			var c: Array[Vector3] = [__at(a, outs[i], from[k]), __at(b, outs[i + 1], to[k]), __at(b, outs[i + 1], to[k + 1]), __at(a, outs[i], from[k + 1])]
			var normal := (o * (from[k + 1].y - from[k].y) + Vector3.UP * (from[k].x - from[k + 1].x)).normalized()
			s.face(c, normal, quay.water[i], quay.top, WEED if k < 2 else Color.WHITE, quay.water[i + 1])
		if dressed and gap == null:
			__dress(s, quay, i, along, o)
		if pier != was_pier:
			__cheek(s, a, outs[i], quay, i, deck_m, along if pier else -along)
		was_pier = pier
	for end in 2:  # a walk's two ends, closed down to the foot
		var i := last * end
		var along := (quay.line[1] - quay.line[0]) if end == 0 else (quay.line[i] - quay.line[i - 1])
		var side := Vector3(along.x, 0.0, along.y).normalized() * (1.0 if end == 1 else -1.0)
		var line := __profile(quay.top, quay.water[i])
		s.face([__at(quay.line[i], outs[i], line[0]), __at(quay.line[i], outs[i], Vector2(0.0, quay.top)), __at(quay.line[i], outs[i], line[8]),
			__at(quay.line[i], outs[i], Vector2(-WALK_M, line[0].y))] as Array[Vector3], side, quay.water[i], quay.top)


## `quay` with a point of its line at each end of every gap.
static func __cut(quay: Quay) -> Quay:
	if quay.gaps.is_empty():
		return quay
	var out := Quay.new()
	out.top = quay.top
	out.gaps = quay.gaps
	var far := 0.0
	for i in quay.line.size() - 1:
		var long := quay.line[i].distance_to(quay.line[i + 1])
		var cuts: Array[float] = [0.0]
		for gap in quay.gaps:
			for u: float in [gap.from - far, gap.to - far]:
				if u > 0.05 and u < long - 0.05:
					cuts.append(u)
		cuts.sort()
		for u in cuts:
			out.line.append(quay.line[i].lerp(quay.line[i + 1], u / long))
			out.water.append(lerpf(quay.water[i], quay.water[i + 1], u / long))
		far += long
	out.line.append(quay.line[-1])
	out.water.append(quay.water[-1])
	return out


static func __gap_at(quay: Quay, far: float) -> Gap:
	for gap in quay.gaps:
		if far > gap.from and far < gap.to:
			return gap
	return null


## The cross-section where a pier meets the quay: the face up to the pier's deck, then steps in to
## the walk.
static func __landing(top: float, water: float, deck_m: float) -> Array[Vector2]:
	var deck := minf(water + deck_m, top - RISE_M)
	var steps := maxi(roundi((top - 0.08 - deck) / RISE_M), 1)
	var out: Array[Vector2] = [Vector2(BATTER_M, water - FOOT_M), Vector2(BATTER_M * 0.45, water), Vector2(0.0, deck)]
	for k in steps:
		out.append(Vector2(-TREAD_M * (k + 1), out[-1].y))
		out.append(Vector2(-TREAD_M * (k + 1), lerpf(deck, top - 0.08, float(k + 1) / steps)))
	out.append(Vector2(-WALK_M, top - 0.08))
	out.append(Vector2(-WALK_M, top - 9.0))
	return out


## The side wall of a landing at a point of the line, `into` the landing.
static func __cheek(s: Map3DWallMasonry.Surface, p: Vector2, out: Vector2, quay: Quay, i: int, deck_m: float, into: Vector2) -> void:
	var water := quay.water[i]
	var steps := __landing(quay.top, water, deck_m)
	var normal := Vector3(into.x, 0.0, into.y)
	for k in range(2, steps.size() - 3, 2):  # above each tread
		var a := steps[k]
		var b := steps[k + 1]
		s.face([__at(p, out, a), __at(p, out, b), __at(p, out, Vector2(b.x, quay.top)), __at(p, out, Vector2(a.x, quay.top))] as Array[Vector3], normal, water, quay.top)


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
