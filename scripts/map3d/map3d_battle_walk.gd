class_name Map3DBattleWalk
extends RefCounted
## A battle block's figures walking into their places (Map3DBattleGroups): which start each
## figure walks from, the shape of its walk (turn in place, walk, turn in place) and how long
## it takes at the arm's own pace. Pure: positions, yaws and seconds in, the same out.

const FILE_OUT := 0.4  ## the last lane sets off this share of the walk after the first


## Which start each target walks from, per target: both sorted along the
## battle front (`across`) and paired in order, so the lanes never cross and
## the figures do not knot up; fewer starts are shared
## out. The lanes FILE out: the rider furthest along the unit's way sets off
## first, each behind him `delay` (a share of the walk) later, so neighbours
## turned to walk never overlap nose to tail, and none step off as clones.
static func lanes(starts: Array[Map3DPiece.Stand], targets: PackedVector2Array, across: Vector2) -> Array[Map3DPiece.Stand]:
	var along := func(points: PackedVector2Array) -> Array:
		var order_of := range(points.size())
		order_of.sort_custom(func(a: int, b: int) -> bool: return points[a].dot(across) < points[b].dot(across))
		return order_of
	var from: Array = along.call(PackedVector2Array(starts.map(func(start: Map3DPiece.Stand) -> Vector2: return start.xz)))
	var to: Array = along.call(targets)
	var out: Array[Map3DPiece.Stand] = []
	out.resize(targets.size())
	var way := Vector2.ZERO   # the unit's mean way, start to target
	for k in to.size():
		@warning_ignore("integer_division")
		way += targets[to[k]] - starts[from[k * starts.size() / maxi(to.size(), 1)]].xz
	var order := range(to.size())   # lanes, the one furthest along the way first
	@warning_ignore("integer_division")
	var lead := func(k: int) -> float: return starts[from[k * starts.size() / maxi(to.size(), 1)]].xz.dot(way) \
		+ targets[to[k]].dot(way) * 0.001
	order.sort_custom(func(a: int, b: int) -> bool: return lead.call(a) > lead.call(b))
	for rank in order.size():
		var k: int = order[rank]
		@warning_ignore("integer_division")
		var start := starts[from[k * starts.size() / maxi(to.size(), 1)]]
		var lane := Map3DPiece.Stand.new(start.xz, start.yaw)
		lane.delay = FILE_OUT * rank / maxf(order.size() - 1, 1.0)
		out[to[k]] = lane
	return out


## A figure on its walk from where it stood to a new saved point, at
## share `t` 0..1: it turns IN PLACE into its way, walks there facing it, and
## turns in place to its saved facing. Each turn takes
## `turn_share` of the walk, by its angle; one already on its point only turns.
## A turn in place is named (the stand's `turn`), so the figure STEPS it
## (Map3DUnitTurn.step_figure: the model turns in place).
static func eased(from_xz: Vector2, from_yaw: float, to_xz: Vector2, to_yaw: float, t: float, stand_deg := 0.0) -> Map3DPiece.Stand:
	if t >= 1.0:
		return Map3DPiece.Stand.new(to_xz, to_yaw)
	t = maxf(t, 0.0)
	if from_xz.is_equal_approx(to_xz):
		return Map3DPiece.Stand.new(to_xz, lerp_angle(from_yaw, to_yaw, t), [from_yaw, to_yaw, t])
	var way := Map3DUnits.facing_yaw(to_xz - from_xz, stand_deg)
	var a := turn_share(from_yaw, way)
	var b := turn_share(way, to_yaw)
	if t < a:
		return Map3DPiece.Stand.new(from_xz, lerp_angle(from_yaw, way, t / a), [from_yaw, way, t / a])
	if t > 1.0 - b:
		return Map3DPiece.Stand.new(to_xz, lerp_angle(way, to_yaw, (t - 1.0 + b) / b), [way, to_yaw, (t - 1.0 + b) / b])
	return Map3DPiece.Stand.new(from_xz.lerp(to_xz, (t - a) / (1.0 - a - b)), way)

const TURN_SHARE := 0.2  ## the share of a walk an about-turn (180°) in place takes; a smaller turn less
## The share of a walk a figure spends turning in place from `from_yaw` to `to_yaw`.
static func turn_share(from_yaw: float, to_yaw: float) -> float:
	return TURN_SHARE * absf(angle_difference(from_yaw, to_yaw)) / PI


## The share of a walk from `at` to `xz` facing `yaw` spent walking (eased).
static func walk_share(at: Map3DPiece.Stand, xz: Vector2, yaw: float, stand_deg: float) -> float:
	if at.xz.is_equal_approx(xz):
		return 1.0
	var way := Map3DUnits.facing_yaw(xz - at.xz, stand_deg)
	return 1.0 - turn_share(at.yaw, way) - turn_share(way, yaw)


## The world metres a second of an arm whose MARCH loop of `clip_s` walks `stride_m` model metres at scale `k`,
## never under `least_mps`: the loop is then played faster (Map3DBattleGroups.pace_walk). 0 with no stride.
static func pace(k: float, clip_s: float, stride_m: float, least_mps := 0.0) -> float:
	var own := stride_m * k / clip_s if clip_s > 0.0 else 0.0
	return maxf(own, least_mps) if own > 0.0 else 0.0


## The seconds a walk of `dist_m` world metres takes at the arm's own MARCH pace
## (`stride_m` model metres a `clip_s` loop, at scale `k`), or at `least_mps` when that is slower
## (`pace`); `fallback` with no stride.
static func paced_s(dist_m: float, k: float, clip_s: float, stride_m: float, fallback: float, least_mps := 0.0) -> float:
	var speed := pace(k, clip_s, stride_m, least_mps)
	return dist_m / speed if speed > 0.0 and dist_m > 0.0 else fallback  # standing still it only turns


## The seconds a block's walk-in lasts: its farthest walker's `dist_m` at the stride's
## own pace (paced_s), a late lane's over the share left to it (`waits`), at least `floor_s`.
static func walk_in_s(dists: Array, waits: Array, k: float, clip_s: float, stride_m: float, floor_s: float,
		least_mps := 0.0) -> float:
	var s := floor_s
	for i in dists.size():
		s = maxf(s, paced_s(float(dists[i]), k, clip_s, stride_m, 0.0, least_mps) / (1.0 - float(waits[i])))
	return s
