class_name MarchClearance
extends RefCounted
## The geometry of unit clearance: every land unit is a disc whose
## radius is its arm's (`data/army/army_clearance.csv`); two units' centres stay
## at least D = r_a + r_b apart. Every function takes D per blocker, and works
## on the disc of D + 1 (the metre's margin that whole-metre rounding cannot eat).
## Pure whole-metre geometry: where a march first comes within C of a unit
## (`first_entry`), the halt point in front of it (`halt_point`), and the way
## round a clump of units (`detour`: an octagon round each, their convex hull,
## the shorter side of it, the right side on a tie). No random number, no state.
## The rule that applies it (`clearance`) asks who holds ground (MarchGround) and
## says what a walking column does about them; ArmyMarch acts on the answer.

## The first unit a walk runs into.
class Meeting extends RefCounted:
	## Which one: its place among the centres asked about.
	var index := -1
	## The leg of the path that enters its disc (it starts at the point before, or where the walk does).
	var leg := 0
	## The halt point, whole metres, and the metres along the path to it.
	var at := Vector2i.ZERO
	var dist := 0.0


## The way round a clump of units.
class Detour extends RefCounted:
	## The whole new road; empty when neither side is open and the column waits.
	var path: Array = []
	## Where the road meets the clump, which is where a column waits, and where it leaves it.
	var entry := Vector2i.ZERO
	var exit := Vector2i.ZERO
	## The metres of the road up to `entry`, 0 where the column stands in the clump.
	var dist := 0

	func is_open() -> bool:
		return not path.is_empty()


## What a column does about the units on its road today.
class Verdict extends RefCounted:
	enum Kind { FREE, HALT, ROUND, THROUGH, WAIT }
	var kind := Kind.FREE
	## The unit it halts before, goes round, goes through or waits behind; "" when the road is free.
	var blocker := ""
	## HALT: where, and the leg of the road that point is on.
	var at := Vector2i.ZERO
	var leg := 0
	## ROUND: the new road.
	var path: Array = []
	## ROUND and THROUGH: the units it goes round, or through.
	var members: Array = []
	## WAIT: the metres of the road up to where it must stand.
	var dist := 0

	func _init(p_kind := Kind.FREE, p_blocker := "") -> void:
		kind = p_kind
		blocker = p_blocker


## Where a road crosses a hull: the edge i runs h[i] -> h[i + 1].
class Crossing extends RefCounted:
	var t := 0.0
	var edge := 0
	var at := Vector2i.ZERO

## The octagon's corners, east first and on round to the south (y down): their
## signs on the two axes; a corner is round(R8 * these) from the centre.
const _DIRS := [Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1),
	Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1)]
const _TOL := 1e-9


## The octagon's radius: ceil(D / cos 22.5 degrees) + 1, so every edge stands
## more than D from the centre even where a whole-metre stop rounds it.
static func r8(d: int) -> int:
	return int(ceil(float(d) / cos(deg_to_rad(22.5)))) + 1


## The eight corners of the octagon round `q` for clearance `d`; the diagonal
## corners round UP.
static func octagon(q: Vector2i, d: int) -> Array:
	var r := r8(d)
	var diag := int(ceil(float(r) * sqrt(0.5)))
	var out: Array = []
	for dir: Vector2i in _DIRS:
		var k := diag if dir.x != 0 and dir.y != 0 else r
		out.append(q + Vector2i(dir.x * k, dir.y * k))
	return out


## The convex hull of `points` (monotone chain, whole numbers, collinear points
## dropped), starting at the lowest x (then y).
static func hull(points: Array) -> Array:
	var pts := points.duplicate()
	pts.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x or (a.x == b.x and a.y < b.y))
	var uniq: Array = []
	for p: Vector2i in pts:
		if uniq.is_empty() or uniq[uniq.size() - 1] != p:
			uniq.append(p)
	if uniq.size() < 3:
		return uniq
	var lower: Array = []
	for p: Vector2i in uniq:
		while lower.size() >= 2 and _cross(lower[lower.size() - 2], lower[lower.size() - 1], p) <= 0:
			lower.pop_back()
		lower.append(p)
	var upper: Array = []
	for i in range(uniq.size() - 1, -1, -1):
		var p: Vector2i = uniq[i]
		while upper.size() >= 2 and _cross(upper[upper.size() - 2], upper[upper.size() - 1], p) <= 0:
			upper.pop_back()
		upper.append(p)
	lower.pop_back()
	upper.pop_back()
	return lower + upper


## (b - o) x (p - o) in whole numbers.
static func _cross(o: Vector2i, b: Vector2i, p: Vector2i) -> int:
	return (b.x - o.x) * (p.y - o.y) - (b.y - o.y) * (p.x - o.x)


## The hull round the octagons of `centres` (`ds[i]` the clearance to centre i).
static func hull_of(centres: Array, ds: Array) -> Array:
	var pts: Array = []
	for i in centres.size():
		pts.append_array(octagon(centres[i], int(ds[i])))
	return hull(pts)


## Whether `p` lies in the hull (its edge included).
static func in_hull(h: Array, p: Vector2i) -> bool:
	if h.size() < 3:
		return false
	for i in h.size():
		if _cross(h[i], h[(i + 1) % h.size()], p) < 0:
			return false
	return true


## The indices of `centres` that make a clump with `first`: every centre whose
## octagon touches a member's (the centres within r8 + r8 of each other),
## transitively, but none further than `limit_m` from the first (a whole host
## strung out along a road is not ONE obstacle; the later passes take the rest)
## (ascending order).
static func clump(first: int, centres: Array, ds: Array, limit_m := 1 << 30) -> Array:
	var members := {first: true}
	var cap2 := limit_m * limit_m
	var grew := true
	while grew:
		grew = false
		for i in centres.size():
			if members.has(i) or MapCoords.dist2(centres[i], centres[first]) > cap2:
				continue
			for m: int in members:
				var reach := r8(int(ds[i])) + r8(int(ds[m]))
				var d: Vector2i = centres[i] - centres[m]
				if d.x * d.x + d.y * d.y <= reach * reach:
					members[i] = true
					grew = true
					break
	var out := members.keys()
	out.sort()
	return out


## Where the segment a->b first comes within D + 1 of `q`: the smaller root of
## |a + t(b - a) - q| = D + 1 in [0, 1], rounded to whole metres and, were the
## rounding to leave it inside, stepped back along the path one metre at a time
## until it stands at least D + 1 away. `a` itself when the segment never
## enters the disc, or `a` is already inside it.
static func halt_point(a: Vector2i, b: Vector2i, q: Vector2i, pair: int) -> Vector2i:
	var c := pair + 1
	var t := _entry_t(a, b, q, c)
	if t < 0.0:
		return a
	var d := Vector2(b - a)
	var span_m := d.length()
	var way := d / span_m if span_m > 0.0 else Vector2.ZERO
	var along := t * span_m
	var p := Vector2i(int(round(float(a.x) + way.x * along)), int(round(float(a.y) + way.y * along)))
	var back := 0.0
	while MapCoords.dist2(p, q) < c * c and along - back > 0.0:
		back += 1.0
		var s := maxf(along - back, 0.0)
		p = Vector2i(int(round(float(a.x) + way.x * s)), int(round(float(a.y) + way.y * s)))
	return p


## The segment parameter at which a->b enters the disc (centre q, radius c) in
## [0, 1]; -1.0 when it does not. From a point already INSIDE the disc: 0.0 when
## the leg closes on the centre (it is stopped on the spot), -1.0 when it only
## walks away from it.
static func _entry_t(a: Vector2i, b: Vector2i, q: Vector2i, c: int) -> float:
	if MapCoords.dist2(a, q) < c * c:
		return 0.0 if (b.x - a.x) * (q.x - a.x) + (b.y - a.y) * (q.y - a.y) > 0 else -1.0
	# 64-bit scalars (a Vector2 is 32-bit and loses the tangent)
	var dx := float(b.x - a.x)
	var dy := float(b.y - a.y)
	var fx := float(a.x - q.x)
	var fy := float(a.y - q.y)
	var qa := dx * dx + dy * dy
	if qa <= 0.0:
		return -1.0
	var qb := 2.0 * (fx * dx + fy * dy)
	var qc := fx * fx + fy * fy - float(c) * float(c)
	var disc := qb * qb - 4.0 * qa * qc
	if disc <= 0.0:
		return -1.0   # a pass at exactly c touches, never enters
	var t := (-qb - sqrt(disc)) / (2.0 * qa)
	return t if t >= 0.0 and t <= 1.0 else -1.0


## The first disc a walk along `here` -> `path` enters, null for none;
## `ds[i]` is the clearance to centre i. Within one leg the disc entered at
## the smallest parameter wins, ties to the lower index.
static func first_entry(here: Vector2i, path: Array, centres: Array, ds: Array) -> Meeting:
	var prev := here
	var walked := 0.0
	for i in path.size():
		var p: Vector2i = path[i]
		var best_t := 2.0
		var best := -1
		for k in centres.size():
			var t := _entry_t(prev, p, centres[k], int(ds[k]) + 1)
			if t >= 0.0 and t < best_t:
				best_t = t
				best = k
		if best >= 0:
			var met := Meeting.new()
			met.index = best
			met.leg = i
			met.at = halt_point(prev, p, centres[best], int(ds[best]))
			met.dist = walked + Vector2(prev).distance_to(Vector2(met.at))
			return met
		walked += Vector2(prev).distance_to(Vector2(p))
		prev = p
	return null


## Where the segment a->b crosses the hull's edges, in segment order.
static func _crossings(a: Vector2i, b: Vector2i, h: Array) -> Array[Crossing]:
	var out: Array[Crossing] = []
	var d := Vector2(b - a)
	for i in h.size():
		var u: Vector2i = h[i]
		var e := Vector2(h[(i + 1) % h.size()] - u)
		var den := d.x * e.y - d.y * e.x
		if absf(den) < _TOL:
			continue
		var w := Vector2(u - a)
		var t := (w.x * e.y - w.y * e.x) / den
		var s := (w.x * d.y - w.y * d.x) / den
		if t >= -_TOL and t <= 1.0 + _TOL and s >= -_TOL and s <= 1.0 + _TOL:
			var c := Crossing.new()
			c.t = clampf(t, 0.0, 1.0)
			c.edge = i
			c.at = _point_on(a, b, c.t)
			out.append(c)
	out.sort_custom(func(x: Crossing, y: Crossing) -> bool: return x.t < y.t or (x.t == y.t and x.edge < y.edge))
	return out


static func _point_on(a: Vector2i, b: Vector2i, t: float) -> Vector2i:
	return Vector2i(int(round(float(a.x) + float(b.x - a.x) * t)), int(round(float(a.y) + float(b.y - a.y) * t)))


## The length of a polyline as the sum of its edges each rounded to whole metres.
static func length_of(pts: Array) -> int:
	var n := 0
	for i in range(1, pts.size()):
		n += int(round(Vector2(pts[i - 1]).distance_to(Vector2(pts[i]))))
	return n


## The way round the clump `centres` for a walk along `here` -> `path`: the
## hull's two sides between the path's first crossing E and last crossing X,
## the shorter by whole metres (a tie goes to the RIGHT hand: cross(X - E,
## v - E) > 0, +y heading east in the y-down frame), a side any of whose legs
## `leg_ok(a, b)` refuses given up for the other. The new road is the points
## before E, E, the hull's corners, X and the points after X. It is closed when
## both sides are, or when the walk has no clean crossing (it starts inside the
## hull). `leg_ok` unset: every leg is open.
static func detour(here: Vector2i, path: Array, centres: Array, ds: Array, leg_ok := Callable(), hull_in := []) -> Detour:
	var h: Array = hull_in if not hull_in.is_empty() else hull_of(centres, ds)
	var n := h.size()
	var inside := in_hull(h, here)
	var first: Crossing = null
	var last: Crossing = null
	var first_leg := -1
	var last_leg := -1
	var prev := here
	var walked := 0.0
	var e_dist := 0.0
	for i in path.size():
		var cr := _crossings(prev, path[i], h)
		if not cr.is_empty():
			if first == null:
				first = cr[0]
				first_leg = i
				e_dist = walked + Vector2(prev).distance_to(Vector2(first.at))
			last = cr[-1]
			last_leg = i
		walked += Vector2(prev).distance_to(Vector2(path[i]))
		prev = path[i]
	var out := Detour.new()
	if last == null or n < 3:
		out.entry = here
		return out
	var e_pt: Vector2i
	var i_e: int
	if inside:
		# the column stands inside the hull (a camp slot 1500 m from a unit, a
		# neighbour's octagon reaching it): it steps out by the nearest point of
		# the hull's edge and goes round from there
		var best := INF
		i_e = 0
		e_pt = here
		for i in n:
			var q := Geometry2D.get_closest_point_to_segment(Vector2(here), Vector2(h[i]), Vector2(h[(i + 1) % n]))
			var d := q.distance_to(Vector2(here))
			if d < best:
				best = d
				i_e = i
				e_pt = Vector2i(int(round(q.x)), int(round(q.y)))
		first_leg = 0
		e_dist = 0.0
	else:
		e_pt = first.at
		i_e = first.edge
	var x_pt := last.at
	var i_x := last.edge
	out.entry = e_pt
	out.exit = x_pt
	out.dist = int(e_dist)
	var fwd: Array = [e_pt]
	var back: Array = [e_pt]
	if i_e != i_x:
		var k := (i_e + 1) % n
		while true:
			fwd.append(h[k])
			if k == i_x:
				break
			k = (k + 1) % n
		k = i_e
		while true:
			back.append(h[k])
			if k == (i_x + 1) % n:
				break
			k = (k - 1 + n) % n
	fwd.append(x_pt)
	back.append(x_pt)
	fwd = MarchRoute.distinct(fwd)
	back = MarchRoute.distinct(back)
	var sides := [fwd, back]
	var l0 := length_of(fwd)
	var l1 := length_of(back)
	if l1 < l0 or (l1 == l0 and _rightness(e_pt, x_pt, back) > _rightness(e_pt, x_pt, fwd)):
		sides = [back, fwd]
	for side: Array in sides:
		if _open(side, leg_ok):
			out.path = MarchRoute.distinct(path.slice(0, first_leg) + side + path.slice(last_leg))
			break
	return out


## 1 when the side bulges to the right of E -> X (the farthest corner decides),
## else 0.
static func _rightness(e_pt: Vector2i, x_pt: Vector2i, side: Array) -> int:
	var best := 0
	var best_abs := -1
	for p: Vector2i in side:
		var cr := _cross(e_pt, x_pt, p)
		if absi(cr) > best_abs:
			best_abs = absi(cr)
			best = cr
	return 1 if best > 0 else 0


static func _open(side: Array, leg_ok: Callable) -> bool:
	if not leg_ok.is_valid():
		return true
	for i in range(1, side.size()):
		if not bool(leg_ok.call(side[i - 1], side[i])):
			return false
	return true


## The clearance's verdict on a day's walk of `walk` metres along `here` ->
## `path` (whole metres): the first unit whose disc (the two arms' radii, plus a
## metre) the walk enters within today's reach; a unit already inside the disc
## stops it only if the leg closes on it. FREE when there is none; HALT
## before a unit AT WAR with it (anywhere on the
## road), or before a unit standing within clearance of the destination, or
## one whose clump's hull holds the destination; else ROUND the clump of the
## other units (`detour`, each leg checked against the march grid). There is no way
## round when neither side of it is open, or when the way it took round a unit leads
## back to that unit, in an earlier pass of the day (a column that sets out from among the
## camps) or earlier on this march (`gone_round`: in a ring of camps the way round one group
## leads to the next): then THROUGH those of the clump that stand and are not at war with it,
## or WAIT behind a unit on the march.
## `seed_names` are the units an earlier pass of the day went round: kept in the clump.
## `through` are those an earlier pass found it goes through: they no longer bar the road (none holds the
## destination, or that pass had halted it).
## A unit withdrawing from a battle is held by nobody of that battle: its foes cut it down
## (BattleEngagement), they never pin it.
static func clearance(repo: DataRepository, state: GameState, code: String, entry: Regiment, here: Vector2i,
		path: Array, walk: float, ground: MarchGround, seed_names: Array = [], through: Array = []) -> Verdict:
	var me := ground.unit(code)
	var rs := me.radius
	var dest := Vector2i(entry.dest_x_m, entry.dest_y_m)
	# only the units near today's walk can matter: a box round the part of the
	# road it can cover (wide enough for a clump's octagons once something is hit)
	var box_lo := here
	var box_hi := here
	var acc := 0.0
	var prev := here
	for p: Vector2i in path:
		box_lo = Vector2i(mini(box_lo.x, p.x), mini(box_lo.y, p.y))
		box_hi = Vector2i(maxi(box_hi.x, p.x), maxi(box_hi.y, p.y))
		acc += Vector2(prev).distance_to(Vector2(p))
		prev = p
		if acc > walk:
			break
	var free_of := me.battle_id if entry.tie.battle_retreat else -1
	var near := ground.near(code, box_lo, box_hi, rs + ground.widest + 8, free_of, through)
	var hit := __first_met(here, path, near, rs)
	if hit == null or hit.dist > walk:
		return Verdict.new()
	var margin := 3 * (rs + ground.widest) + 8
	near = ground.near(code, box_lo, box_hi, margin, free_of, through)
	hit = __first_met(here, path, near, rs)
	if hit == null or hit.dist > walk:
		return Verdict.new()
	var bi := hit.index
	var blocker := near[bi].code
	var dm := rs + near[bi].radius + 1
	# A withdrawing column goes round an enemy too: halted there it could neither
	# fight nor ever leave. Every other march stands before the enemy it meets.
	var withdrawing := entry.tie.battle_retreat or entry.tie.disengaging == 1 \
		or HostMind.homeward(state, code) or entry.house_service.cut_off >= 0
	var halt := Verdict.new(Verdict.Kind.HALT, blocker)
	halt.at = hit.at
	halt.leg = hit.leg
	if (ground.enemies(code, blocker) and not withdrawing) or MapCoords.dist2(dest, near[bi].at) < dm * dm:
		return halt
	# go round: the units not at war with it whose octagons touch the first's, and each other's
	var friends: Array[MarchGround.Holder] = []
	var first := 0
	for u: MarchGround.Holder in near:
		if u.code == blocker:
			first = friends.size()
		# a clump is the first unit and the units STANDING round it; a column on the
		# march is its own obstacle (a host strung out on a road is not one wall)
		if u.code == blocker or ((withdrawing or not ground.enemies(code, u.code)) and not u.marching):
			friends.append(u)
	var members := clump(first, __places(friends), __clearances(friends, rs), margin)
	for fi in friends.size():     # and the units an earlier pass went round
		if not fi in members and friends[fi].code in seed_names:
			members.append(fi)
	var clump_units: Array[MarchGround.Holder] = []
	for m: int in members:
		clump_units.append(friends[m])
	var round_centres := __places(clump_units)
	var round_ds := __clearances(clump_units, rs)
	var round_hull := hull_of(round_centres, round_ds)
	if in_hull(round_hull, dest):
		return halt
	var camped := __camped_friends(ground, code, clump_units)
	var go_through := Verdict.new(Verdict.Kind.THROUGH, blocker)
	go_through.members = camped
	if (blocker in seed_names or blocker in entry.march.gone_round) and blocker in camped:
		return go_through
	var grid: MarchPath = null if ArmyRoute.is_naval(repo, state, code) else MarchPath.of_pack(repo)
	var leg_ok := Callable()
	if grid != null:
		leg_ok = func(a: Vector2i, b: Vector2i) -> bool:
			return grid.clear(a, b, [grid.cell_of(a), grid.cell_of(b)])
	var way: Detour = null
	if free_of >= 0:
		# out of a battle it goes round by the side that keeps off its foes' cells, where one does
		var foes := BattleWayRound.foes_about(repo, state, code)
		way = detour(here, path, round_centres, round_ds, func(a: Vector2i, b: Vector2i) -> bool:
			return (not leg_ok.is_valid() or bool(leg_ok.call(a, b))) and BattleWayRound.keeps_off(repo, here, a, [b], foes), round_hull)
	if way == null or not way.is_open():
		way = detour(here, path, round_centres, round_ds, leg_ok, round_hull)
	if blocker in camped and way.is_open() and __over_water(grid, here, way):
		# from where it stands the way lies over water; looked for again from where it meets the
		# unit, for there the day itself, walked a tenth at a time, chooses
		var met := detour(hit.at, path.slice(hit.leg), round_centres, round_ds, leg_ok, round_hull)
		if not met.is_open() or __over_water(grid, hit.at, met):
			return go_through
		met.path = path.slice(0, hit.leg) + [hit.at] + met.path
		way = met
	if not way.is_open():
		if blocker in camped:
			return go_through
		var wait := Verdict.new(Verdict.Kind.WAIT, blocker)
		wait.dist = way.dist
		return wait
	var go_round := Verdict.new(Verdict.Kind.ROUND, blocker)
	go_round.path = way.path
	go_round.members = clump_units.map(func(u: MarchGround.Holder) -> String: return u.code)
	return go_round


## Whether the way round lies over water by the drawn shore: no way round friends in their camps.
static func __over_water(grid: MarchPath, here: Vector2i, way: Detour) -> bool:
	if grid == null or grid.shore == null:
		return false
	var prev := here
	for p: Vector2i in way.path:
		if not grid.shore.dry(prev, p):
			return true
		if p == way.exit:
			break
		prev = p
	return false


## Those of `units` that let a column through: they stand, and are not at war with it.
static func __camped_friends(ground: MarchGround, code: String, units: Array[MarchGround.Holder]) -> Array:
	var out: Array = []
	for u: MarchGround.Holder in units:
		if not u.marching and not ground.enemies(code, u.code):
			out.append(u.code)
	return out


## The first of `units` a mover of radius `rs` runs into (its index is into them).
static func __first_met(here: Vector2i, path: Array, units: Array[MarchGround.Holder], rs: int) -> Meeting:
	return first_entry(here, path, __places(units), __clearances(units, rs))


static func __places(units: Array[MarchGround.Holder]) -> Array:
	return units.map(func(u: MarchGround.Holder) -> Vector2i: return u.at)


## The clearance a mover of radius `rs` keeps to each.
static func __clearances(units: Array[MarchGround.Holder], rs: int) -> Array:
	return units.map(func(u: MarchGround.Holder) -> int: return rs + u.radius)
