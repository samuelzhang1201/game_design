class_name Map3DBattleRide
extends RefCounted
## The ways a unit's horse take on their tactic's ride and where each rider is on them: out in twos
## round the foe's open side to the back of his rear unit (raid the rear), a column to each open flank
## (strike the flank), or straight into his block between its files (charge); the blow; and home by the
## same lane, the last in the first out. Pure geometry in the battle's flat frame: x across (+ the
## unit's right), y ahead of its place. Map3DBattleRides says when, and stands the figures by it.

const RAID := "raid_rear"
const FLANK := "strike_flank"


## What a ride is laid out from, world metres in the battle's frame.
class Field:
	var home: Dictionary[int, Vector2] = {}  ## slot -> his place in the block
	var from: Dictionary[int, Vector2] = {}  ## slot -> where he stands now
	var rank: Dictionary[int, int] = {}  ## slot -> his rank, 0 the front
	var men: Array[Vector2] = []  ## the struck block's places
	var front: Array[Vector2] = []  ## the places of the block ridden at
	var parts := 0.0  ## the line across at which that block's files part, whoever of them still stands
	var room := Vector2.ZERO  ## one man's room in the struck block: across, and back
	var sides: Array[int] = []  ## its open sides, -1 or 1, the better first
	var lane := 0.0  ## from one cell's centre to the next
	var reach := Vector2.ZERO  ## from a rider to the man he strikes: to his right, and ahead
	var length := 0.0  ## a horse's
	var width := 0.0


## One rider's way: corners out from where he stands to where he strikes, and home; `row` his place in
## the column, 0 its head; `face` the way he strikes, `strikes` whether a foe stands before him.
class Way:
	var out := PackedVector2Array()
	var back := PackedVector2Array()
	var row := 0
	var column := 0
	var gate := 0  ## the corner of `out` where the column has formed: there the riders keep their distance
	var face := Vector2.ZERO
	var strikes := false
	var inside := 0.0  ## how much of the end of `out` lies in his block, metres


static func ways(tactic: String, field: Field) -> Dictionary[int, Way]:
	match tactic:
		RAID:
			return __raid(field)
		FLANK:
			return __flank(field)
	return __charge(field)


## Round the open side in twos, the front rank inside, along the back of the rear unit, and each in
## to his man as he comes to him.
static func __raid(f: Field) -> Dictionary[int, Way]:
	var out: Dictionary[int, Way] = {}
	var side := f.sides[0]
	var middle := __middle(f.front)
	var edge := middle + side * f.lane / 2.0
	var apart := __apart(f)
	var rear := -INF
	for man in f.men:
		rear = maxf(rear, man.y)
	var slots := __by(f, func(slot: int) -> float: return -side * f.home[slot].x)
	var rows: Dictionary[int, int] = {}
	for slot in slots:
		var column := mini(f.rank[slot], 1)
		var row: int = rows.get(column, 0)
		rows[column] = row + 1
	var seen: Dictionary[int, int] = {}
	for slot in slots:
		var way := Way.new()
		way.column = mini(f.rank[slot], 1)
		way.row = seen.get(way.column, 0)
		seen[way.column] = way.row + 1
		way.face = Vector2.UP
		way.strikes = way.column == 0
		# the head of the column rides to the far end of his rear, the next to the place before it
		var place := middle - side * f.room.x * ((rows[way.column] - 1) / 2.0 - way.row)
		var stand := Vector2(place - f.reach.x * way.face.y, rear + f.reach.y + way.column * (f.length + 4.0))
		var x := edge + side * apart * (way.column - 0.5)
		var lane_y := stand.y + f.length * 0.6
		way.out = __to_lane(f, f.from[slot], x)
		way.gate = way.out.size() - 1
		way.out.append_array([Vector2(x, lane_y), Vector2(stand.x, lane_y), stand])
		way.back = PackedVector2Array([stand, Vector2(x, stand.y)])
		way.back.append_array(__from_lane(f, f.home[slot], x))
		out[slot] = way
	return out


## A column to each open flank, both to the one that is open when a friend stands on the other.
static func __flank(f: Field) -> Dictionary[int, Way]:
	var out: Dictionary[int, Way] = {}
	var middle := __middle(f.front)
	var apart := __apart(f)
	var slots := __by(f, func(slot: int) -> float: return f.rank[slot] * 1000.0 + absf(f.home[slot].x))
	var near := INF
	for man in f.men:
		near = minf(near, man.y)
	var seen: Dictionary[String, int] = {}
	for slot in slots:
		var wing := 1 if f.home[slot].x > 0.0 else -1
		var side := wing if wing in f.sides else f.sides[0]
		var way := Way.new()
		var inner: bool = seen.get("%d|%d" % [wing, f.rank[slot]], 0) == 0
		seen["%d|%d" % [wing, f.rank[slot]]] = 1
		way.column = (0 if inner else 1) + (0 if side == wing else 2)
		way.row = f.rank[slot]
		way.face = Vector2(-side, 0.0)
		way.strikes = way.column == 0
		var edge := -INF
		for man in f.men:
			edge = maxf(edge, man.x * side)
		var deep := near + (2 - way.row) * maxf(f.room.y, f.width * 1.25)
		var stand := Vector2(side * (edge + f.reach.y + way.column * (f.length + 4.0)), deep - side * f.reach.x)
		var x := middle + side * (f.lane / 2.0 + apart * (mini(way.column % 2, 1) - 0.5))
		var turn_x := stand.x + side * f.length * 0.6
		way.out = __to_lane(f, f.from[slot], x)
		way.gate = way.out.size() - 1
		way.out.append_array([Vector2(x, lerpf(f.from[slot].y, stand.y, 0.4)),
			Vector2(turn_x, lerpf(f.from[slot].y, stand.y, 0.8)), Vector2(turn_x, stand.y), stand])
		way.back = PackedVector2Array([stand, Vector2(stand.x, lerpf(f.home[slot].y, stand.y, 0.5)), Vector2(x, lerpf(f.home[slot].y, stand.y, 0.25))])
		way.back.append_array(__from_lane(f, f.home[slot], x))
		out[slot] = way
	return out


## Straight at him: the two in the middle of each rank ride through between his files, the first of them
## out at his back; the rest up to his front rank, on the hand where no file of it is left as wide as on the other.
static func __charge(f: Field) -> Dictionary[int, Way]:
	var out: Dictionary[int, Way] = {}
	var near := INF
	var far := -INF
	for man in f.front:
		near = minf(near, man.y)
		far = maxf(far, man.y)
	# how far from the line they part at the files of his front rank stand once parted, on either hand, the outer first
	var files: Dictionary[int, Array] = {-1: [], 1: []}
	for man in f.front:
		if man.y < near + 1.0:
			files[1 if man.x > f.parts else -1].append(absf(man.x - f.parts) + corridor(f.width))
	for side: int in files:
		files[side].sort()
		files[side].reverse()
	var slots := __by(f, func(slot: int) -> float: return f.rank[slot] * 1000.0 + absf(f.home[slot].x))
	var seen: Dictionary[int, int] = {}
	for slot in slots:
		var way := Way.new()
		var n: int = seen.get(f.rank[slot], 0)
		seen[f.rank[slot]] = n + 1
		way.row = f.rank[slot]
		way.face = Vector2.DOWN
		var side := 1 if f.home[slot].x > 0.0 else -1
		var stand: Vector2
		if n < 2:
			stand = Vector2(f.parts + side * __apart(f) / 2.0, far + f.length * (0.9 - 1.1 * way.row))
			way.strikes = way.row > 0
			way.inside = maxf(stand.y - near + f.length * 1.5, 0.0)
		else:
			way.column = 1
			@warning_ignore("integer_division")
			var pair := (n - 2) / 2
			var wing: Array = files[-side] if files[side].is_empty() else files[side]
			stand = Vector2(f.parts + side * float(wing[mini(pair, wing.size() - 1)]) - f.reach.x, near - f.reach.y - (way.row - 1) * (f.length + 4.0))
			way.strikes = way.row == 1 and not files[side].is_empty()
		var gate := Vector2(stand.x, lerpf(f.from[slot].y, stand.y, 0.4))
		way.out = PackedVector2Array([f.from[slot], gate, stand])
		way.gate = 1
		way.back = PackedVector2Array([stand, Vector2(stand.x, lerpf(f.home[slot].y, stand.y, 0.4)), f.home[slot]])
		out[slot] = way
	return out


## How far each half of a block stands aside for horse of `width` to ride in, world metres.
static func corridor(width: float) -> float:
	return width * 0.95


## The corners from `at`, a place in the block, to the lane at `x` between his own side's blocks: across
## before his own cell; to one farther off, past a friend's cell, round behind.
static func __to_lane(f: Field, at: Vector2, x: float) -> PackedVector2Array:
	if absf(x) < f.lane:
		return PackedVector2Array([at, Vector2(x, at.y)])
	var behind := INF
	for home: Vector2 in f.home.values():
		behind = minf(behind, home.y)
	behind -= f.length * 2.0
	return PackedVector2Array([at, Vector2(at.x, behind), Vector2(x, behind)])


static func __from_lane(f: Field, home: Vector2, x: float) -> PackedVector2Array:
	var out := __to_lane(f, home, x)
	out.reverse()
	return out


## The room across of two riders abreast in a column.
static func __apart(f: Field) -> float:
	return f.width * 1.22


static func __middle(places: Array[Vector2]) -> float:
	var lo := INF
	var hi := -INF
	for at in places:
		lo = minf(lo, at.x)
		hi = maxf(hi, at.x)
	return (lo + hi) / 2.0


static func __by(f: Field, key: Callable) -> Array[int]:
	var out: Array[int] = []
	out.assign(f.home.keys())
	out.sort_custom(func(a: int, b: int) -> bool:
		var ka: float = key.call(a)
		var kb: float = key.call(b)
		return a < b if is_equal_approx(ka, kb) else ka < kb)
	return out


## `corners` as a way a horse can gallop: every corner an arc of `radius` metres, or as wide as its
## legs allow.
static func rounded(corners: PackedVector2Array, radius: float) -> Curve2D:
	var curve := Curve2D.new()
	curve.bake_interval = 4.0
	curve.add_point(corners[0])
	for i in range(1, corners.size() - 1):
		var a := corners[i - 1]
		var b := corners[i]
		var c := corners[i + 1]
		var cut := minf(radius, minf(a.distance_to(b), b.distance_to(c)) * 0.49)
		if cut < 0.5 or absf((b - a).angle_to(c - b)) < 0.01:
			continue
		var p := b + (a - b).normalized() * cut
		var q := b + (c - b).normalized() * cut
		curve.add_point(p, Vector2.ZERO, (b - p) * 0.552)
		curve.add_point(q, (b - q) * 0.552, Vector2.ZERO)
	curve.add_point(corners[-1])
	return curve


## The times of a ride of `ways_` (their curves in `ride`, by slot) begun at `begins`: everybody at one
## speed, `gallop` or as much more as brings the last home by `ends`; the riders of a column a
## `spacing` apart, those who came last leaving first; `turn_s` to turn about in place, at least
## `strike_s` and at most `most_s` at the blow.
static func time(ride: Map3DPiece.Ride, riders: Dictionary[int, Map3DPiece.Rider], ways_: Dictionary[int, Way], begins: float, ends: float, gallop: float,
		spacing: float, turn_s: float, strike_s: float, most_s: float) -> void:
	var held: Dictionary[int, float] = {}  # metres a rider lets the column's head go before he sets off
	var longest := 0.0
	var gates: Dictionary[int, float] = {}
	for slot in ways_:
		var way := ways_[slot]
		var gate := 0.0
		for i in way.gate:
			gate += way.out[i].distance_to(way.out[i + 1])
		held[slot] = way.row * spacing - gate
		gates[way.column] = minf(gates.get(way.column, INF), held[slot])
	for slot in ways_:
		held[slot] -= gates[ways_[slot].column]
		longest = maxf(longest, held[slot] + riders[slot].out_m)
	var last := 0.0
	for slot in ways_:
		last = maxf(last, longest - held[slot] - riders[slot].out_m + riders[slot].back_m)
	var room := ends - begins - 3.0 * turn_s - strike_s
	var speed := maxf(gallop, (longest + last) / maxf(room, 0.1))
	var struck := begins + turn_s + longest / speed
	var stays := clampf(ends - turn_s * 2.0 - last / speed - struck, strike_s, most_s)
	ride.strikes = Vector2(struck, struck + stays)
	ride.inside = ride.strikes
	ride.first_blow = struck
	ride.pace = speed / maxf(gallop, 0.001)
	ride.ends = 0.0
	for slot in ways_:
		var rider := riders[slot]
		var length := rider.out_m
		rider.sets_off = begins + turn_s + held[slot] / speed
		rider.arrives = rider.sets_off + length / speed
		if rider.strikes:
			ride.first_blow = minf(ride.first_blow, rider.arrives)
		rider.turns_back = ride.strikes.y + turn_s + (struck - rider.arrives)
		rider.home = rider.turns_back + rider.back_m / speed
		ride.ends = maxf(ride.ends, rider.home + turn_s)
		ride.inside.x = minf(ride.inside.x, rider.arrives - ways_[slot].inside / speed)
		ride.inside.y = maxf(ride.inside.y, rider.turns_back + ways_[slot].inside / speed)


## Stands `at` where `rider` is at the ride's second `t`, and says whether he gallops there.
static func stand(rider: Map3DPiece.Rider, t: float, turn_s: float, at: Map3DPiece.Stand) -> bool:
	if t < rider.sets_off:
		__turned(at, rider.out.get_point_position(0), rider.from_yaw, rider.out, 0.0, (t - rider.sets_off + turn_s) / turn_s)
	elif t < rider.arrives:
		__on(at, rider.out, (t - rider.sets_off) / (rider.arrives - rider.sets_off) * rider.out_m)
		return true
	elif t < rider.turns_back - turn_s:
		__turned(at, rider.back.get_point_position(0), rider.strike_yaw, rider.out, rider.out_m, 1.0 - (t - rider.arrives) / turn_s)
	elif t < rider.turns_back:
		__turned(at, rider.back.get_point_position(0), rider.strike_yaw, rider.back, 0.0, (t - rider.turns_back + turn_s) / turn_s)
	elif t < rider.home:
		__on(at, rider.back, (t - rider.turns_back) / (rider.home - rider.turns_back) * rider.back_m)
		return true
	else:
		__turned(at, rider.back.get_point_position(rider.back.point_count - 1), rider.to_yaw, rider.back, rider.back_m, 1.0 - (t - rider.home) / turn_s)
	return false


static func __on(at: Map3DPiece.Stand, way: Curve2D, along_m: float) -> void:
	var there := way.sample_baked_with_rotation(along_m)
	at.be(there.origin, Map3DUnits.facing_yaw(there.x))


## He stands at `xz` and turns in place between `yaw` and the way his road runs at `along_m` of it: `share`
## of the turn is into that road.
static func __turned(at: Map3DPiece.Stand, xz: Vector2, yaw: float, way: Curve2D, along_m: float, share: float) -> void:
	if share <= 0.0:
		at.be(xz, yaw)
		return
	var into := Map3DUnits.facing_yaw(way.sample_baked_with_rotation(along_m).x)
	at.be(xz, lerp_angle(yaw, into, minf(share, 1.0)), [yaw, into, share] if share < 1.0 and not is_equal_approx(yaw, into) else [])
