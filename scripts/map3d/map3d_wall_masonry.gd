class_name Map3DWallMasonry
extends RefCounted
## A settlement's walls, gatehouses and towers as geometry (Map3DTownWall.Works -> the arrays of
## its surfaces: rubble faces, dressed stone at every edge that bears or shows, slate), all of one
## pattern. No node and no
## state outside itself, so it runs on a worker.
##
## A wall on a slope is built as walls are: its foot follows the ground, and its walk and
## battlements are level, stepping down the hill with a flight of stairs at each step. The courses
## lie level everywhere, for the stone is laid by the metre: UV is (along the face, down from the
## world's zero). UV2 is (height over the ground, height over the walk), for the stains. COLOR.rgb
## darkens an opening, 1 - COLOR.a is how brightly it is lit by night.

enum { STONE, SLATE, ASHLAR }

const FOOT_M := 9.0  ## how far masonry runs on under the ground
# The curtain: half its thickness; its foot's slope; the walk, the course under the battlements.
const HALF_M := 3.4
const BATTER_M := 1.1
const BATTER_TOP_M := 3.6
const WALK_M := 12.4
const COURSE_M := 0.9
const COURSE_OUT_M := 0.95
# What stands out of the curtain: the ledge on its foot; a buttress to every third bay, stopping
# short of the corbels that carry the battlements; now and then a stone; and what goes into it,
# the holes of the builders' scaffold.
const LEDGE_M := 0.28
const BUTTRESS_BAYS := 3
const BUTTRESS_HALF_M := 1.25
const BUTTRESS_OUT_M := 1.5
const CORBELS := 4
## A stair up from the town at least this far from the last, over so many bays of level walk.
const STAIR_EVERY_M := 110.0
const STAIR_BAYS := 3
# The battlements, over their walk: thickness, a gap's sill, a merlon's top and ridge, the widths.
const PARAPET_M := 1.2
const SILL_M := 1.8
const CREST_M := 3.8
const RIDGE_M := 0.35
const MERLON_M := 3.2
const GAP_M := 2.0
## The walk stays level while the ground keeps within this of it.
const HOLD_M := 1.1
const TREAD_M := 0.55
# A tower, set a little out of the wall's line.
const TOWER_R_M := 7.4
const TOWER_WALK_M := 19.0
const TOWER_OUT_M := 2.2
# A gatehouse: a block with an arched passage between two round towers.
const GATE_R_M := 5.6
const GATE_APART_M := 9.4
const GATE_WALK_M := 17.6
const GATE_DRUM_WALK_M := 21.5
const GATE_FRONT_M := 4.6
const GATE_BACK_M := -5.4
const ARCH_HALF_M := 3.3
const ARCH_SPRING_M := 5.2
const ARCH_TOP_M := 9.6
# A round tower's facets, and its merlons: one to every second facet.
const FACETS := 24
const POLE_SIDES := 6
const FLARE_M := 1.1
const CONE_M := 13.0
const DARK := Color(0.06, 0.055, 0.05)
const WOOD := Color(0.3, 0.2, 0.12)
const SHADE := Color(0.5, 0.48, 0.45)
const IRON := Color(0.12, 0.1, 0.08)
const LIT := Color(0.06, 0.055, 0.05, 0.0)
# The fires, twice life size like the stones: how far apart the torches stand along a wall, how high
# over the ground the ones on its face hang and over the walk the ones on a post, a flame's height
# on a torch and in a basket.
const WATCH_M := 26.0
const FACE_TORCH_M := 7.8
const POST_M := 2.9
const TORCH_M := 0.9
const BASKET_M := 1.9

var __carved := true
var __stone := Surface.new()
var __slate := Surface.new()
var __ashlar := Surface.new()
var __fires: Array[Map3DTownFires.Fire] = []


## What build() makes: each surface's arrays in metres from the works' origin, empty for one with
## nothing on it, and the fires that burn on the masonry.
class Built:
	var surfaces: Array[Array] = []
	var fires: Array[Map3DTownFires.Fire] = []


## `carved` with everything that only shows from near: corbels and their arches, copings, loops,
## ledges, doors, stairs, dormers.
static func build(works: Map3DTownWall.Works, carved: bool) -> Built:
	var m := Map3DWallMasonry.new()
	m.__carved = carved
	m.__stone.origin = works.origin
	m.__slate.origin = works.origin
	m.__ashlar.origin = works.origin
	for run: Map3DTownWall.Run in works.runs:
		m.__curtain(run)
	for post: Map3DTownWall.Post in works.posts:
		if post.gate:
			m.__gatehouse(post)
		else:
			m.__tower(post)
	var out := Built.new()
	out.surfaces = [m.__stone.arrays(), m.__slate.arrays(), m.__ashlar.arrays()]
	out.fires = m.__fires
	return out


# -- the curtain

func __curtain(run: Map3DTownWall.Run) -> void:
	var level := NAN
	var lit := -WATCH_M * 0.5  # how far along the last torch stands
	var high := false
	var climbed := -STAIR_EVERY_M * 0.8  # and the last stair
	for c in run.corners.size() - 1:
		var from := run.corners[c]
		var long := run.corners[c + 1] - from
		var count := maxi(roundi(long / (MERLON_M + GAP_M)), 1)
		var pitch := long / count
		var grounds := PackedVector3Array()  # each bay's ends' and middle's ground
		for b in count:
			var u := from + b * pitch
			grounds.append(Vector3(run.point(u)[0].y, run.point(u + pitch * 0.5)[0].y, run.point(u + pitch)[0].y))
		var levels := PackedFloat32Array()
		for g: Vector3 in grounds:
			if is_nan(level):
				level = g.y
			elif absf(g.y - level) > HOLD_M:
				level = g.y + signf(g.y - level) * HOLD_M * 0.7
			levels.append(level)
		var b0 := 0
		for b in count:
			if b + 1 < count and is_equal_approx(levels[b + 1], levels[b0]):
				continue
			__stage(run, from + b0 * pitch, pitch, b + 1 - b0, levels[b0])
			if b + 1 < count:
				var u := from + (b + 1) * pitch
				var way := (run.point(u)[0] as Vector3) - (run.point(u - 0.5)[0] as Vector3)
				__stairs(run.point(u), Vector3(way.x, 0.0, way.z).normalized(), levels[b], levels[b + 1])
			b0 = b + 1
		for b in count:  # torches by turns on the walk and on the face to the field, under a merlon
			var u := from + (b + 0.5) * pitch
			if __carved and u - climbed > STAIR_EVERY_M and b + STAIR_BAYS < count and is_equal_approx(levels[b], levels[b + STAIR_BAYS]):
				climbed = u
				var foot: Vector3 = run.point(u)[0]
				var way := (run.point(u + STAIR_BAYS * pitch)[0] as Vector3) - foot
				__stair_up(foot, Vector3(way.x, 0.0, way.z).normalized(), __flat(run.point(u)[2]), STAIR_BAYS * pitch, minf(foot.y, foot.y + way.y), levels[b] + WALK_M)
			if u - lit < WATCH_M:
				continue
			lit = u
			var cut := run.point(u)
			var o := __flat(cut[2])
			if high:
				__torch(__level(cut[0], levels[b] + WALK_M + POST_M) - o * (HALF_M - 0.5), Vector3.ZERO)
			else:
				__torch(__level(cut[0], levels[b] + FACE_TORCH_M) + o * (HALF_M + 0.75), o)
			high = not high


## A length of curtain whose walk is level: `bays` merlons of `pitch` from `u` on, over `level`.
func __stage(run: Map3DTownWall.Run, u: float, pitch: float, bays: int, level: float) -> void:
	var over := HALF_M + COURSE_OUT_M
	var walk := level + WALK_M
	var cuts: Array[Array] = []
	for b in bays + 1:
		cuts.append(run.point(u + b * pitch))
	var o := __flat(run.point(u + pitch * 0.5)[2])
	# out from the middle, height, and whether that height is over the ground, not the world's
	var line: Array[Vector3] = [Vector3(HALF_M + BATTER_M, -FOOT_M, 1), Vector3(HALF_M + BATTER_M, 0, 1), Vector3(HALF_M, level + BATTER_TOP_M, 0),
		Vector3(HALF_M, walk - COURSE_M, 0), Vector3(over, walk - COURSE_M + 0.4, 0), Vector3(over, walk + SILL_M, 0),
		Vector3(over - PARAPET_M, walk + SILL_M, 0), Vector3(over - PARAPET_M, walk, 0), Vector3(-HALF_M, walk, 0), Vector3(-HALF_M, -FOOT_M, 1)]
	var faces: Array[Vector3] = [o, o + Vector3.UP * (BATTER_M / BATTER_TOP_M), o, o - Vector3.UP, o, Vector3.UP, -o, Vector3.UP, -o]
	for b in bays:
		for k in faces.size():
			var c: Array[Vector3] = []
			for at: Vector2i in [Vector2i(b, k), Vector2i(b + 1, k), Vector2i(b + 1, k + 1), Vector2i(b, k + 1)]:
				var cut: Array = cuts[at.x]
				var p: Vector3 = cut[0]
				var e := line[at.y]
				c.append(Vector3(p.x, e.y + (p.y if e.z > 0.0 else 0.0), p.z) + __flat(cut[1]) * e.x)
			var of := __ashlar if k in [4, 5, 6] else __stone
			of.face(c, faces[k].normalized(), cuts[b][0].y, walk, Color.WHITE, cuts[b + 1][0].y)
		__dress(run, u + b * pitch, pitch, o, level, roundi(u / pitch) + b)
		var mid := u + (b + 0.5) * pitch
		var ends := [run.point(mid - (pitch - GAP_M) * 0.5), run.point(mid + (pitch - GAP_M) * 0.5)]
		var plan: Array[Vector3] = []
		for q: Vector2 in [Vector2(0, over), Vector2(1, over), Vector2(1, over - PARAPET_M), Vector2(0, over - PARAPET_M)]:
			plan.append(__level(ends[int(q.x)][0], walk) + __flat(ends[int(q.x)][1]) * q.y)
		__merlon(plan, o, b % 2 == 0, level)
	for e in 2:  # its two ends: seen where the next stage stands lower, else inside it or a tower
		var cut: Array = cuts[bays * e]
		var lean := __flat(cut[1])
		var way := (cuts[bays][0] as Vector3) - (cuts[0][0] as Vector3)
		var side := Vector3(way.x, 0.0, way.z).normalized() * (1.0 if e == 1 else -1.0)
		var foot := __level(cut[0], cut[0].y - FOOT_M)
		var top := __level(cut[0], walk)
		__stone.face([foot - lean * HALF_M, foot + lean * HALF_M, top + lean * HALF_M, top - lean * HALF_M] as Array[Vector3], side, level, walk)
		var low := top - Vector3.UP * (COURSE_M - 0.4)
		var sill := top + Vector3.UP * SILL_M
		__stone.face([low + lean * (over - PARAPET_M), low + lean * over, sill + lean * over, sill + lean * (over - PARAPET_M)] as Array[Vector3],
			side, level, walk)


## What gives one bay of the curtain its relief.
func __dress(run: Map3DTownWall.Run, u: float, pitch: float, o: Vector3, level: float, bay: int) -> void:
	var walk := level + WALK_M
	var side := Vector3(o.z, 0.0, -o.x)
	var mid: Vector3 = run.point(u + pitch * 0.5)[0]
	var ground := mid.y
	var spot := func(x: float, y: float, d: float) -> Vector3: return __level(mid, y) + side * x + o * d
	if bay % BUTTRESS_BAYS == 1:
		__buttress(spot, side, o, ground, level)
	if not __carved:
		return
	# the town's side: a kerb along the walk, a shallow pier under it at every third bay
	__ashlar.box(spot.call(0.0, walk + 0.05, -HALF_M + 0.15), side * pitch * 0.5, Vector3.UP * 0.3, -o * 0.35, ground, walk)
	if bay % BUTTRESS_BAYS == 2:
		__ashlar.box(spot.call(0.0, (ground - FOOT_M + walk - 0.25) * 0.5, -HALF_M), side * 0.9, Vector3.UP * (walk - 0.25 - ground + FOOT_M) * 0.5, -o * 0.55, ground, walk)
	__ashlar.box(spot.call(0.0, level + BATTER_TOP_M, HALF_M), side * pitch * 0.5, Vector3.UP * 0.22, o * LEDGE_M, ground, walk)
	for k in CORBELS:
		var x := ((k + 0.5) / CORBELS - 0.5) * pitch
		__corbel(spot.call(x, walk - COURSE_M + 0.35, HALF_M), side * 0.28, o * (COURSE_OUT_M - 0.12), 1.25, ground, walk)
		var gap := pitch / CORBELS
		__little_arch(spot.call(x + gap * 0.5, walk - COURSE_M + 0.4, HALF_M + COURSE_OUT_M - 0.2), side * (gap * 0.5 - 0.2), o, ground, walk)
	if bay % BUTTRESS_BAYS == 1:
		return
	for k in 3:  # stones standing proud, where chance puts them
		var x := (__luck(mid + Vector3.ONE * (k * 3.7)) - 0.5) * (pitch - 1.4)
		var y := lerpf(BATTER_TOP_M + 0.8, WALK_M - 3.2, __luck(mid + Vector3.ONE * (k * 5.3 + 1.1)))
		__ashlar.box(spot.call(x, level + y, HALF_M), side * (0.45 + 0.25 * __luck(mid + Vector3.ONE * k)), Vector3.UP * 0.3, o * 0.13, ground, walk)
	for y: float in [5.4, 8.6]:
		var hole: Vector3 = spot.call(pitch * 0.42, level + y, HALF_M + 0.02)
		__stone.face([hole - side * 0.2 - Vector3.UP * 0.2, hole + side * 0.2 - Vector3.UP * 0.2, hole + side * 0.2 + Vector3.UP * 0.2,
			hole - side * 0.2 + Vector3.UP * 0.2] as Array[Vector3], o, ground, walk, DARK)


## A buttress in two stages, each shedding the rain off a sloped head.
func __buttress(spot: Callable, side: Vector3, o: Vector3, ground: float, level: float) -> void:
	var walk := level + WALK_M
	var x := BUTTRESS_HALF_M
	var foot := ground - FOOT_M
	for stage: Array in [[foot, level + 5.6, BUTTRESS_OUT_M + 0.9, 1.5], [level + 5.6, walk - 3.4, BUTTRESS_OUT_M, 1.7]]:
		var y0: float = stage[0]
		var y1: float = stage[1]
		var d: float = HALF_M + (stage[2] as float)
		var top: float = y1 + (stage[3] as float)
		__ashlar.face([spot.call(-x, y0, d), spot.call(x, y0, d), spot.call(x, y1, d), spot.call(-x, y1, d)] as Array[Vector3], o, ground, walk)
		__ashlar.face([spot.call(-x, y1, d), spot.call(x, y1, d), spot.call(x, top, HALF_M), spot.call(-x, top, HALF_M)] as Array[Vector3],
			(o * (top - y1) + Vector3.UP * (d - HALF_M)).normalized(), ground, walk)
		for hand: float in [-1.0, 1.0]:
			__ashlar.face([spot.call(hand * x, y0, HALF_M), spot.call(hand * x, y0, d), spot.call(hand * x, y1, d), spot.call(hand * x, y1, HALF_M)] as Array[Vector3],
				side * hand, ground, walk)
			__ashlar.face([spot.call(hand * x, y1, HALF_M), spot.call(hand * x, y1, d), spot.call(hand * x, top, HALF_M)] as Array[Vector3],
				side * hand, ground, walk)


## The arch from one corbel to the next: its crown at `p`, `half` half its span.
func __little_arch(p: Vector3, half: Vector3, o: Vector3, ground: float, walk: float) -> void:
	var drop := 0.62
	for k in 4:
		var x0 := k / 2.0 - 1.0
		var x1 := (k + 1) / 2.0 - 1.0
		var y0 := Vector3.UP * drop * (1.0 - sqrt(maxf(1.0 - x0 * x0, 0.0)) * 0.8)
		var y1 := Vector3.UP * drop * (1.0 - sqrt(maxf(1.0 - x1 * x1, 0.0)) * 0.8)
		__ashlar.face([p + half * x0 - y0, p + half * x1 - y1, p + half * x1, p + half * x0] as Array[Vector3], o, ground, walk)
		__ashlar.face([p + half * x0 - y0, p + half * x1 - y1, p + half * x1 - y1 - o * 0.4, p + half * x0 - y0 - o * 0.4] as Array[Vector3],
			-Vector3.UP, ground, walk, SHADE)


## A round-headed door on a tower's face, its sill at `p`, `out` the way it looks.
func __door(p: Vector3, out: Vector3, ground: float, walk: float) -> void:
	var side := out.cross(Vector3.UP)
	var half := 0.95
	var tall := 2.7
	var rim: Array[Vector2] = [Vector2(-half, 0.0)]
	for k in 7:
		var turn := PI * (1.0 - k / 6.0)
		rim.append(Vector2(cos(turn) * half, tall + sin(turn) * half))
	rim.append(Vector2(half, 0.0))
	var spot := func(q: Vector2, d: float) -> Vector3: return p + side * q.x + Vector3.UP * q.y + out * d
	for k in rim.size() - 1:
		var a := rim[k]
		var b := rim[k + 1]
		var a2 := a + Vector2(signf(a.x) if a.y < tall else a.x / half, 0.0 if a.y < tall else (a.y - tall) / half) * 0.4
		var b2 := b + Vector2(signf(b.x) if b.y < tall else b.x / half, 0.0 if b.y < tall else (b.y - tall) / half) * 0.4
		__ashlar.face([spot.call(a, 0.3), spot.call(b, 0.3), spot.call(b2, 0.3), spot.call(a2, 0.3)] as Array[Vector3], out, ground, walk)
		__ashlar.face([spot.call(a2, -0.4), spot.call(b2, -0.4), spot.call(b2, 0.3), spot.call(a2, 0.3)] as Array[Vector3], __outward(side, a2, b2), ground, walk)
	for k in 5:  # the planks
		var x0 := lerpf(-half, half, k / 5.0) + 0.03
		var x1 := lerpf(-half, half, (k + 1) / 5.0) - 0.03
		var top := tall + sqrt(maxf(half * half - minf(x0 * x0, x1 * x1), 0.0)) * 0.9
		__stone.face([spot.call(Vector2(x0, 0.0), 0.12), spot.call(Vector2(x1, 0.0), 0.12), spot.call(Vector2(x1, top), 0.12), spot.call(Vector2(x0, top), 0.12)] as Array[Vector3],
			out, ground, walk, WOOD)
	for y: float in [0.6, 2.2]:
		__stone.box(spot.call(Vector2(0.0, y), 0.14), side * half * 0.95, Vector3.UP * 0.09, out * 0.05, ground, walk, IRON)
	__ashlar.box(p - Vector3.UP * 0.75, side * 1.5, Vector3.UP * 0.75, out * 0.8, ground, walk)


## A stair up the town's side of a wall whose walk is level, `long` metres of it from `foot` (on
## the wall's middle line) along `side`.
func __stair_up(foot: Vector3, side: Vector3, o: Vector3, long: float, ground: float, walk: float) -> void:
	var steps := maxi(ceili((walk - ground) / 0.6), 2)
	var tread := long / steps
	var inner := -o * HALF_M
	var outer := -o * (HALF_M + 2.3)
	for k in steps:
		var a := __level(foot, 0.0) + side * tread * k
		var b := a + side * tread
		var y := Vector3.UP * (ground + (walk - ground) * (k + 1.0) / steps)
		var under := Vector3.UP * (ground + (walk - ground) * float(k) / steps)
		var low := Vector3.UP * (ground - FOOT_M)
		__ashlar.face([a + inner + y, a + outer + y, b + outer + y, b + inner + y] as Array[Vector3], Vector3.UP, ground, walk)
		__ashlar.face([a + inner + under, a + outer + under, a + outer + y, a + inner + y] as Array[Vector3], -side, ground, walk)
		__stone.face([a + outer + low, b + outer + low, b + outer + y, a + outer + y] as Array[Vector3], -o, ground, walk)
	var head := __level(foot, 0.0) + side * long
	__stone.face([head + inner + Vector3.UP * (ground - FOOT_M), head + outer + Vector3.UP * (ground - FOOT_M), head + outer + Vector3.UP * walk, head + inner + Vector3.UP * walk] as Array[Vector3],
		side, ground, walk)


## A corbel under an overhang: its top's inner edge at `p`, `half` its half width, `out` how far it
## reaches, `tall` its foot's depth on the wall, its front cut back.
func __corbel(p: Vector3, half: Vector3, out: Vector3, tall: float, ground: float, walk: float) -> void:
	var up := Vector3.UP
	var o := out.normalized()
	var nose := p + out - up * tall * 0.4
	var foot := p - up * tall
	__ashlar.face([nose - half, nose + half, p + out + half, p + out - half] as Array[Vector3], o, ground, walk)
	__ashlar.face([foot - half, foot + half, nose + half, nose - half] as Array[Vector3], (o * tall * 0.6 - up * out.length()).normalized(), ground, walk)
	for hand: float in [-1.0, 1.0]:
		var h := half * hand
		__ashlar.face([foot + h, nose + h, p + out + h, p + h] as Array[Vector3], h.normalized(), ground, walk)


## The flight between two walks, on the lower: `along` leads from the one over `a` to the one
## over `b`.
func __stairs(cut: Array, along: Vector3, a: float, b: float) -> void:
	var o := __flat(cut[2])
	var steps := ceili(absf(a - b) / TREAD_M)
	var low := minf(a, b) + WALK_M
	var rise := absf(a - b) / steps
	var down := along * (1.0 if a > b else -1.0)
	var inner := -o * HALF_M
	var outer := o * (HALF_M + COURSE_OUT_M - PARAPET_M)
	var foot := __level(cut[0], low)
	for k in steps - 1:
		var y := Vector3.UP * (absf(a - b) - rise * (k + 1))
		var near := foot + down * TREAD_M * k
		var far := near + down * TREAD_M
		__ashlar.face([near + inner + y, near + outer + y, far + outer + y, far + inner + y] as Array[Vector3], Vector3.UP, low, low)
		__ashlar.face([far + inner, far + outer, far + outer + y, far + inner + y] as Array[Vector3], down, low, low)
		__ashlar.face([near + inner, far + inner, far + inner + y, near + inner + y] as Array[Vector3], -o, low, low)


# -- towers and gatehouses

func __tower(post: Map3DTownWall.Post) -> void:
	var o := __flat(post.out)
	var middle := post.at + o * TOWER_OUT_M
	var walk := post.high + TOWER_WALK_M
	if __carved:
		for way: Vector2 in post.ways:
			var along := __flat(way)
			var out := along.slerp(-o, 0.12).normalized()
			__door(__level(middle, post.at.y + WALK_M + 0.3) + out * TOWER_R_M, out, post.at.y, walk)
	var roofed := __luck(post.at) < 0.6
	__drum(middle, o, TOWER_R_M, post.at.y, walk, roofed)
	if not roofed:
		__basket(__level(middle, walk + 1.6), 1.6)
	for turn: float in [-0.9, 0.0, 0.9]:
		__slit(middle, o.rotated(Vector3.UP, turn), TOWER_R_M, post.high + 8.5, __luck(post.at + Vector3.ONE * turn) < 0.35)
	__slit(middle, o.rotated(Vector3.UP, 0.45), TOWER_R_M, walk - 4.6, true)
	__slit(middle, o.rotated(Vector3.UP, -0.45), TOWER_R_M, walk - 4.6, false)
	__slit(middle, -o, TOWER_R_M, walk - 4.6, true)


func __gatehouse(post: Map3DTownWall.Post) -> void:
	var o := __flat(post.out)
	var side := Vector3(o.z, 0.0, -o.x)
	var floor_y := post.at.y
	var walk := floor_y + GATE_WALK_M
	var drum_walk := post.high + GATE_DRUM_WALK_M
	for hand: float in [-1.0, 1.0]:
		var middle := post.at + side * hand * GATE_APART_M + o * 1.2
		__drum(middle, o, GATE_R_M, floor_y, drum_walk, true)
		__slit(middle, o.rotated(Vector3.UP, hand * 0.5), GATE_R_M, floor_y + 7.0, false)
		__slit(middle, o.rotated(Vector3.UP, -hand * 0.15), GATE_R_M, floor_y + 14.5, true)
		__slit(middle, -o.rotated(Vector3.UP, hand * 0.3), GATE_R_M, floor_y + 14.5, hand > 0.0)
		var torch_y := maxf(floor_y + 5.0, post.high + 4.0)
		for way: Vector3 in [o.rotated(Vector3.UP, -hand * 0.35), -o.rotated(Vector3.UP, hand * 0.35)]:
			__torch(__level(middle, torch_y) + way * (GATE_R_M + 0.7), way)
	var spot := func(x: float, y: float, d: float) -> Vector3: return __level(post.at, floor_y + y) + side * x + o * d
	var wide := GATE_APART_M
	var arch := __arch()
	for d: float in [GATE_FRONT_M, GATE_BACK_M]:
		var n := o * signf(d)
		__stone.face([spot.call(-wide, -FOOT_M, d), spot.call(-ARCH_HALF_M, -FOOT_M, d), spot.call(-ARCH_HALF_M, GATE_WALK_M, d),
			spot.call(-wide, GATE_WALK_M, d)] as Array[Vector3], n, floor_y, walk)
		__stone.face([spot.call(ARCH_HALF_M, -FOOT_M, d), spot.call(wide, -FOOT_M, d), spot.call(wide, GATE_WALK_M, d),
			spot.call(ARCH_HALF_M, GATE_WALK_M, d)] as Array[Vector3], n, floor_y, walk)
		for i in range(1, arch.size() - 2):  # over the arch, and its ring of dressed stone standing proud
			var a := arch[i]
			var b := arch[i + 1]
			__stone.face([spot.call(a.x, a.y, d), spot.call(b.x, b.y, d), spot.call(b.x, GATE_WALK_M, d), spot.call(a.x, GATE_WALK_M, d)] as Array[Vector3],
				n, floor_y, walk)
		for i in arch.size() - 1:
			var a := arch[i]
			var b := arch[i + 1]
			var a2 := __grown(a)
			var b2 := __grown(b)
			var proud := d + signf(d) * 0.25
			__ashlar.face([spot.call(a.x, a.y, proud), spot.call(b.x, b.y, proud), spot.call(b2.x, b2.y, proud), spot.call(a2.x, a2.y, proud)] as Array[Vector3],
				n, floor_y, walk)
			__ashlar.face([spot.call(a2.x, a2.y, d), spot.call(b2.x, b2.y, d), spot.call(b2.x, b2.y, proud), spot.call(a2.x, a2.y, proud)] as Array[Vector3],
				__outward(side, a2, b2), floor_y, walk)
	for i in arch.size() - 1:  # the passage
		var a := arch[i]
		var b := arch[i + 1]
		__stone.face([spot.call(a.x, a.y, GATE_BACK_M - 0.25), spot.call(b.x, b.y, GATE_BACK_M - 0.25), spot.call(b.x, b.y, GATE_FRONT_M + 0.25),
			spot.call(a.x, a.y, GATE_FRONT_M + 0.25)] as Array[Vector3], -__outward(side, a, b), floor_y, walk, SHADE)
	if __carved:
		for hand: float in [-1.0, 1.0]:  # the doors stand open against the passage's sides
			for k in 4:
				__stone.box(spot.call(hand * (ARCH_HALF_M - 0.12), 2.7, -0.6 - k * 0.8), o * 0.37, Vector3.UP * 2.6, -side * hand * 0.12, floor_y, walk, WOOD)
			for y: float in [1.0, 2.8, 4.6]:
				__stone.box(spot.call(hand * (ARCH_HALF_M - 0.24), y, -1.8), o * 1.55, Vector3.UP * 0.12, -side * hand * 0.06, floor_y, walk, IRON)
	# the portcullis, drawn up into the arch
	for k in 7:
		var x := lerpf(-ARCH_HALF_M + 0.35, ARCH_HALF_M - 0.35, k / 6.0)
		__stone.box(spot.call(x, 7.6, 2.2), side * 0.13, Vector3.UP * 2.3, o * 0.1, floor_y, walk, IRON)
	for y: float in [6.3, 7.4, 8.5]:
		__stone.box(spot.call(0.0, y, 2.2), side * (ARCH_HALF_M - 0.1), Vector3.UP * 0.12, o * 0.13, floor_y, walk, IRON)
	__slit_at(spot.call(0.0, 13.2, GATE_FRONT_M), o, 1.0, 2.2, floor_y, walk, true)
	__slit_at(spot.call(0.0, 13.2, GATE_BACK_M), -o, 1.0, 2.2, floor_y, walk, true)
	__gate_head(spot, o, side, floor_y, walk)


## The block's battlements over the arch, on a row of corbels, and the hipped roof behind them.
func __gate_head(spot: Callable, o: Vector3, side: Vector3, floor_y: float, walk: float) -> void:
	var half := GATE_APART_M - GATE_R_M + 1.2
	var front := GATE_FRONT_M + FLARE_M
	var w := GATE_WALK_M
	for d: float in [front, front - PARAPET_M]:
		__stone.face([spot.call(-half, w - 1.0, d), spot.call(half, w - 1.0, d), spot.call(half, w + SILL_M, d), spot.call(-half, w + SILL_M, d)] as Array[Vector3],
			o if d == front else -o, floor_y, walk)
	for y: float in [w - 1.0, w + SILL_M]:
		__stone.face([spot.call(-half, y, front - PARAPET_M), spot.call(half, y, front - PARAPET_M), spot.call(half, y, front), spot.call(-half, y, front)] as Array[Vector3],
			Vector3.UP * (1.0 if y > w else -1.0), floor_y, walk)
	for k in 7:
		__corbel(spot.call(lerpf(-half + 0.5, half - 0.5, k / 6.0), w - 1.0, GATE_FRONT_M), side * 0.3, o * (FLARE_M - 0.1), 1.5, floor_y, walk)
	__ashlar.box(spot.call(0.0, ARCH_TOP_M + 1.7, GATE_FRONT_M), side * half, Vector3.UP * 0.2, o * 0.25, floor_y, walk)
	for x: float in [-half * 0.5, half * 0.5]:
		var plan: Array[Vector3] = [spot.call(x - 1.4, w, front), spot.call(x + 1.4, w, front), spot.call(x + 1.4, w, front - PARAPET_M), spot.call(x - 1.4, w, front - PARAPET_M)]
		__merlon(plan, o, true, floor_y)
	var back := GATE_BACK_M - 0.5
	var fore := front - PARAPET_M - 1.0
	var mid := (back + fore) * 0.5
	__stone.face([spot.call(-half, w, GATE_BACK_M), spot.call(half, w, GATE_BACK_M), spot.call(half, w, front), spot.call(-half, w, front)] as Array[Vector3],
		Vector3.UP, floor_y, walk)
	var eave := w + 0.7
	var top := w + 7.5
	for way: float in [1.0, -1.0]:
		var d := fore if way > 0.0 else back
		__slate.face([spot.call(-half - 1.5, eave, d), spot.call(half + 1.5, eave, d), spot.call(half - 1.5, top, mid), spot.call(-half + 1.5, top, mid)] as Array[Vector3],
			(o * way * (top - eave) + Vector3.UP * (fore - mid)).normalized(), floor_y, walk)
		var x := (half + 1.5) * way
		__slate.face([spot.call(x, eave, back), spot.call(x, eave, fore), spot.call((half - 1.5) * way, top, mid)] as Array[Vector3],
			(side * way * (top - eave) + Vector3.UP * 3.0).normalized(), floor_y, walk)
		__stone.face([spot.call(-half, w, d - way * 0.4), spot.call(half, w, d - way * 0.4), spot.call(half, eave + 0.3, d - way * 0.4), spot.call(-half, eave + 0.3, d - way * 0.4)] as Array[Vector3],
			o * way, floor_y, walk)


## A round tower from its battered foot to its battlements on corbels, with a cone of slate
## inside them when `roofed`, else a flat top.
func __drum(middle: Vector3, o: Vector3, r: float, ground: float, walk: float, roofed: bool) -> void:
	var c := __level(middle, 0.0)
	var over := r + FLARE_M
	var inner := over - PARAPET_M
	__stone.lathe(c, o, [Vector2(r + BATTER_M, ground - FOOT_M), Vector2(r + BATTER_M, ground), Vector2(r, ground + BATTER_TOP_M),
		Vector2(r, walk - 0.8)] as Array[Vector2], ground, walk)
	__ashlar.lathe(c, o, [Vector2(r, walk - 0.8), Vector2(over, walk - 0.7), Vector2(over, walk + SILL_M), Vector2(inner, walk + SILL_M), Vector2(inner, walk)] as Array[Vector2],
		ground, walk)
	for k in FACETS:
		var out := o.rotated(Vector3.UP, TAU * (k + 0.5) / FACETS)
		var side := out.cross(Vector3.UP)
		if __carved:
			__little_arch(c + o.rotated(Vector3.UP, TAU * k / FACETS) * (over - 0.2) + Vector3.UP * (walk - 0.68),
				o.rotated(Vector3.UP, TAU * k / FACETS).cross(Vector3.UP) * (r * PI / FACETS - 0.12), o.rotated(Vector3.UP, TAU * k / FACETS), ground, walk)
			__corbel(c + out * r * 0.99 + Vector3.UP * (walk - 0.75), side * 0.34, out * (FLARE_M - 0.05), 1.6, ground, walk)
		if __carved and __luck(middle + out * 9.0) < 0.7:
			__ashlar.box(c + out * r * 0.985 + Vector3.UP * lerpf(ground + BATTER_TOP_M + 1.0, walk - 3.6, __luck(middle + out * 5.0)), side * 0.55, Vector3.UP * 0.32,
				out * 0.22, ground, walk)
		if k % 2 == 1:
			continue
		var a := o.rotated(Vector3.UP, TAU * k / FACETS)
		var b := o.rotated(Vector3.UP, TAU * (k + 1) / FACETS)
		var base := __level(middle, walk)
		__merlon([base + a * over, base + b * over, base + b * inner, base + a * inner] as Array[Vector3], out, k % 4 == 0 and r > GATE_R_M, ground)
	for y: float in [ground + BATTER_TOP_M, lerpf(ground + BATTER_TOP_M, walk, 0.55)]:
		__ashlar.lathe(c, o, [Vector2(r, y - 0.25), Vector2(r + 0.28, y - 0.2), Vector2(r + 0.28, y + 0.15), Vector2(r, y + 0.4)] as Array[Vector2], ground, walk)
	if not roofed:
		__stone.lathe(c, o, [Vector2(inner, walk), Vector2(0.0, walk + 0.05)] as Array[Vector2], ground, walk)
		return
	var wall_r := inner - 1.3
	var eave := walk + 2.7
	__stone.lathe(c, o, [Vector2(inner, walk), Vector2(wall_r, walk), Vector2(wall_r, eave)] as Array[Vector2], ground, walk)
	var tall := CONE_M * r / TOWER_R_M * 1.05
	__slate.lathe(c, o, [Vector2(wall_r + 0.7, eave - 0.25), Vector2(wall_r - 0.7, eave + tall * 0.18), Vector2(0.12, eave + tall)] as Array[Vector2], ground, walk)
	__slate.box(c + Vector3.UP * (eave + tall + 0.7), Vector3.RIGHT * 0.09, Vector3.UP * 0.9, Vector3.BACK * 0.09, ground, walk, IRON)
	if not __carved:
		return
	__slate.lathe(c, o, [Vector2(0.0, eave + tall - 0.1), Vector2(0.34, eave + tall + 0.2), Vector2(0.0, eave + tall + 0.55)] as Array[Vector2], ground, walk, IRON)
	__dormer(c + Vector3.UP * (eave + tall * 0.2), o, wall_r - 0.5, ground, walk)


## A small gabled window on a cone's lower slope, `reach` from its axis.
func __dormer(p: Vector3, o: Vector3, reach: float, ground: float, walk: float) -> void:
	var side := o.cross(Vector3.UP)
	var front := p + o * reach
	var w := 0.75
	var up := Vector3.UP
	var peak := front + up * 2.75
	__ashlar.face([front - side * w, front + side * w, front + side * w + up * 1.8, front - side * w + up * 1.8] as Array[Vector3], o, ground, walk)
	__ashlar.face([front - side * w + up * 1.8, front + side * w + up * 1.8, peak] as Array[Vector3], o, ground, walk)
	__stone.face([front - side * 0.34 + up * 0.35 + o * 0.04, front + side * 0.34 + up * 0.35 + o * 0.04, front + side * 0.34 + up * 1.6 + o * 0.04, front - side * 0.34 + up * 1.6 + o * 0.04] as Array[Vector3],
		o, ground, walk, LIT)
	for hand: float in [-1.0, 1.0]:
		var eave := front + side * hand * (w + 0.2) + up * 1.6 + o * 0.25
		__slate.face([eave, eave - o * 3.4, peak - o * 3.4, peak + o * 0.25] as Array[Vector3], (side * hand * 1.1 + up * 0.95).normalized(), ground, walk)
		__stone.face([front + side * hand * w, front + side * hand * w - o * 2.4, front + side * hand * w - o * 2.4 + up * 1.8, front + side * hand * w + up * 1.8] as Array[Vector3],
			side * hand, ground, walk)


## A window slit in a round tower's face, `out` of its middle.
func __slit(middle: Vector3, out: Vector3, r: float, y: float, lit: bool) -> void:
	__slit_at(__level(middle, y) + out * (r + 0.01), out, 0.55, 2.0, y, y + 9.0, lit)


## A slit in its dressed frame, its middle at `p`.
func __slit_at(p: Vector3, out: Vector3, wide: float, tall: float, ground: float, walk: float, lit: bool) -> void:
	var side := out.cross(Vector3.UP)
	__ashlar.box(p, side * (wide * 0.5 + 0.3), Vector3.UP * (tall * 0.5 + 0.3), out * 0.12, ground, walk)
	var q := p + out * 0.14
	var x := side * wide * 0.5
	var y := Vector3.UP * tall * 0.5
	__stone.face([q - x - y, q + x - y, q + x + y, q - x + y] as Array[Vector3], out, ground, walk, LIT if lit else DARK)
	if __carved and not lit:  # a cross loop, for the crossbow
		__ashlar.box(p, side * 0.95, Vector3.UP * 0.42, out * 0.12, ground, walk)
		var z := Vector3.UP * 0.13
		__stone.face([q - side * 0.7 - z + out * 0.01, q + side * 0.7 - z + out * 0.01, q + side * 0.7 + z + out * 0.01, q - side * 0.7 + z + out * 0.01] as Array[Vector3], out, ground, walk, DARK)


# -- fires

## A torch whose flame stands on `p`: leaning out of an iron ring on the wall behind it, `out` its
## way out, or on a post where `out` is nothing.
func __torch(p: Vector3, out: Vector3) -> void:
	if out == Vector3.ZERO:
		__stone.pole(p - Vector3.UP * POST_M, p - Vector3.UP * 0.5, 0.09, WOOD)
		__stone.pole(p - Vector3.UP * 0.5, p - Vector3.UP * 0.1, 0.16, IRON)
		__stone.pole(p - Vector3.UP * 0.1, p + Vector3.UP * 0.15, 0.08, WOOD)
	else:
		var foot := p - Vector3.UP * 1.5 - out * 0.4
		__stone.pole(foot, p + Vector3.UP * 0.15, 0.075, WOOD)
		for share: float in [0.2, 0.55]:
			var ring := foot.lerp(p, share)
			__stone.pole(ring - out * 0.6, ring + out * 0.13, 0.05, IRON)
	__fires.append(Map3DTownFires.Fire.new(p, TORCH_M))


## An iron fire basket on its foot, its flame standing on `p`, `up_m` over the walk.
func __basket(p: Vector3, up_m: float) -> void:
	__stone.pole(p - Vector3.UP * up_m, p - Vector3.UP * 0.4, 0.09, IRON)
	__stone.lathe(__level(p, 0.0), Vector3.BACK, [Vector2(0.25, p.y - 0.45), Vector2(0.6, p.y + 0.25), Vector2(0.5, p.y + 0.25), Vector2(0.0, p.y)] as Array[Vector2],
		p.y, p.y, IRON)
	__fires.append(Map3DTownFires.Fire.new(p, BASKET_M))


# -- shared pieces

## A merlon on four points of its walk, the outer edge first, the inner edge back again.
func __merlon(plan: Array[Vector3], o: Vector3, loop: bool, ground: float) -> void:
	var walk := plan[0].y
	var up := Vector3.UP
	var a := plan[0]
	var b := plan[1]
	var c := plan[2]
	var d := plan[3]
	var side := (b - a).normalized()
	var sill := up * SILL_M
	var top := up * CREST_M
	var lip := up * 0.28
	var a2 := a - side * 0.14 + o * 0.16
	var b2 := b + side * 0.14 + o * 0.16
	var c2 := c + side * 0.14 - o * 0.16
	var d2 := d - side * 0.14 - o * 0.16
	var ridge_a := (a2 + d2) * 0.5 + top + up * (0.28 + RIDGE_M)
	var ridge_b := (b2 + c2) * 0.5 + top + up * (0.28 + RIDGE_M)
	for f: Array in [[a, b, o], [d, c, -o], [d, a, -side], [c, b, side]]:
		__ashlar.face([f[0] + sill, f[1] + sill, f[1] + top, f[0] + top] as Array[Vector3], f[2], ground, walk)
	if not __carved:
		__ashlar.face([a + top, b + top, c + top, d + top] as Array[Vector3], up, ground, walk)
		return
	# its coping, a slab that oversails it on every side
	for f: Array in [[a2, b2, o], [d2, c2, -o], [d2, a2, -side], [c2, b2, side]]:
		__ashlar.face([f[0] + top, f[1] + top, f[1] + top + lip, f[0] + top + lip] as Array[Vector3], f[2], ground, walk)
	__ashlar.face([a2 + top, b2 + top, c2 + top, d2 + top] as Array[Vector3], -up, ground, walk)
	__ashlar.face([a2 + top + lip, b2 + top + lip, ridge_b, ridge_a] as Array[Vector3], (o * RIDGE_M + up * PARAPET_M * 0.5).normalized(), ground, walk)
	__ashlar.face([d2 + top + lip, c2 + top + lip, ridge_b, ridge_a] as Array[Vector3], (-o * RIDGE_M + up * PARAPET_M * 0.5).normalized(), ground, walk)
	__ashlar.face([d2 + top + lip, a2 + top + lip, ridge_a] as Array[Vector3], -side, ground, walk)
	__ashlar.face([c2 + top + lip, b2 + top + lip, ridge_b] as Array[Vector3], side, ground, walk)
	if loop:
		var foot := (a + b) * 0.5 + o * 0.03 + up * (SILL_M + 0.15)
		__ashlar.face([foot - side * 0.16, foot + side * 0.16, foot + side * 0.16 + up * 1.5, foot - side * 0.16 + up * 1.5] as Array[Vector3],
			o, ground, walk, DARK)


## The gate's pointed arch from one foot to the other: (across, up).
static func __arch() -> PackedVector2Array:
	var out := PackedVector2Array([Vector2(-ARCH_HALF_M, -FOOT_M)])
	for k in 13:
		var x := lerpf(-1.0, 1.0, k / 12.0)
		x = signf(x) * sin(absf(x) * PI * 0.5) if absf(x) < 1.0 else x
		out.append(Vector2(x * ARCH_HALF_M, ARCH_SPRING_M + (ARCH_TOP_M - ARCH_SPRING_M) * pow(1.0 - pow(absf(x), 1.7), 0.75)))
	out.append(Vector2(ARCH_HALF_M, -FOOT_M))
	return out


## An arch point moved out to the far edge of the dressed ring.
static func __grown(p: Vector2) -> Vector2:
	var way := Vector2(p.x, maxf(p.y - ARCH_SPRING_M, 0.0))
	return p + way.normalized() * 0.75


static func __outward(side: Vector3, a: Vector2, b: Vector2) -> Vector3:
	var n := Vector2(a.y - b.y, b.x - a.x).normalized()
	return side * n.x + Vector3.UP * n.y


static func __flat(v: Vector2) -> Vector3: return Vector3(v.x, 0.0, v.y)


static func __level(p: Vector3, y: float) -> Vector3: return Vector3(p.x, y, p.z)


## A tower's own chance, 0..1, the same every time.
static func __luck(p: Vector3) -> float: return fposmod(sin(p.x * 12.9898 + p.z * 78.233) * 43758.5453, 1.0)


## One surface as it is laid, face by face.
class Surface:
	var origin := Vector3.ZERO
	var __v := PackedVector3Array()
	var __n := PackedVector3Array()
	var __t := PackedFloat32Array()
	var __uv := PackedVector2Array()
	var __up := PackedVector2Array()
	var __c := PackedColorArray()
	var __i := PackedInt32Array()


	## A flat face of three or four corners in order, over ground `ground` (`ground_b` at its second
	## and third corner), under or over `walk`.
	func face(c: Array[Vector3], normal: Vector3, ground: float, walk: float, shade := Color.WHITE, ground_b := NAN) -> void:
		var base := __v.size()
		var along := Vector3(normal.z, 0.0, -normal.x)
		along = along.normalized() if along.length_squared() > 0.001 else Vector3.RIGHT
		var rise := normal.cross(along).normalized()
		var steep := absf(normal.y) < 0.4  # a course lies level on every upright face, whichever way it looks
		for i in c.size():
			var p := c[i]
			var q := p - origin
			__point(p, normal, along, rise, Vector2(q.dot(along), -p.y if steep else -q.dot(rise)),
				ground_b if (i == 1 or i == 2) and not is_nan(ground_b) else ground, walk, shade)
		__tri(base, base + 1, base + 2)
		if c.size() == 4:
			__tri(base, base + 2, base + 3)


	## A box round `middle`, its half axes `x`, `y`, `z`; the side away from z is left open.
	func box(middle: Vector3, x: Vector3, y: Vector3, z: Vector3, ground: float, walk: float, shade := Color.WHITE) -> void:
		for f: Array in [[z, x, y], [x, z, y], [-x, z, y], [y, x, z], [-y, x, z]]:
			var m := middle + (f[0] as Vector3)
			var a: Vector3 = f[1]
			var b: Vector3 = f[2]
			face([m - a - b, m + a - b, m + a + b, m - a + b] as Array[Vector3], (f[0] as Vector3).normalized(), ground, walk, shade)


	## A round pole from `a` to `b`, both its ends closed.
	func pole(a: Vector3, b: Vector3, r: float, shade := Color.WHITE) -> void:
		var along := (b - a).normalized()
		var side := along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT).normalized() * r
		for k in POLE_SIDES:
			var p := side.rotated(along, TAU * k / POLE_SIDES)
			var q := side.rotated(along, TAU * (k + 1) / POLE_SIDES)
			face([a + p, a + q, b + q, b + p] as Array[Vector3], (p + q).normalized(), a.y, a.y, shade)
			face([a, a + p, a + q] as Array[Vector3], -along, a.y, a.y, shade)
			face([b, b + p, b + q] as Array[Vector3], along, a.y, a.y, shade)


	## A profile (radius, height) turned about the upright through `c`, its seam away from `o`.
	func lathe(c: Vector3, o: Vector3, profile: Array[Vector2], ground: float, walk: float, shade := Color.WHITE) -> void:
		var down := 0.0
		for k in profile.size() - 1:
			var a := profile[k]
			var b := profile[k + 1]
			var n := Vector2(b.y - a.y, a.x - b.x).normalized()
			var level := absf(n.y) < 0.4
			var base := __v.size()
			for s in FACETS + 1:
				var turn := TAU * s / FACETS + PI
				var out := o.rotated(Vector3.UP, turn)
				var normal := (out * n.x + Vector3.UP * n.y).normalized()
				var along := Vector3.UP.cross(out)
				for p: Vector2 in [a, b]:
					var far := down if p == a else down - a.distance_to(b)
					__point(c + out * p.x + Vector3.UP * p.y, normal, along, normal.cross(along),
						Vector2(turn * maxf(profile[0].x, 1.0), -p.y if level else far), ground, walk, shade)
			down -= a.distance_to(b)
			for s in FACETS:
				__tri(base + 2 * s, base + 2 * s + 2, base + 2 * s + 3)
				__tri(base + 2 * s, base + 2 * s + 3, base + 2 * s + 1)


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


	## `along` the way the picture's rows run, `rise` its way up.
	func __point(p: Vector3, normal: Vector3, along: Vector3, rise: Vector3, uv: Vector2, ground: float, walk: float, shade: Color) -> void:
		__v.append(p - origin)
		__n.append(normal)
		__t.append_array([along.x, along.y, along.z, 1.0 if normal.cross(along).dot(rise) >= 0.0 else -1.0])
		__uv.append(uv)
		__up.append(Vector2(p.y - ground, p.y - walk))
		__c.append(shade)


	## A triangle that faces the way its normal does (the engine's front is clockwise).
	func __tri(a: int, b: int, c: int) -> void:
		var front := (__v[c] - __v[a]).cross(__v[b] - __v[a])
		if front.length_squared() < 1e-8:
			return
		if front.dot(__n[a]) >= 0.0:
			__i.append_array([a, b, c])
		else:
			__i.append_array([a, c, b])
