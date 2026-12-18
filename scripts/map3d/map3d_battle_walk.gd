class_name Map3DBattleWalk
extends RefCounted
## A battle block's figures walking into their places (Map3DBattleGroups): which start each
## figure walks from, the shape of its walk (turn in place, walk, turn in place) and how long
## it takes at the arm's own pace. Pure: positions, yaws and seconds in, the same out.

const FILE_OUT := 0.4  ## the last lane sets off this share of the walk after the first


## Which start each target walks from, per target: both sorted along the
## battle front (`across`) and paired in order, so the lanes never cross and
## the figures do not knot up (critic 2026-11-14); fewer starts are shared
## out. The lanes FILE out: the rider furthest along the unit's way sets off
## first, each behind him `delay` (a share of the walk) later, so neighbours
## turned to walk never overlap nose to tail, and none step off as clones.
static func lanes(starts: Array, targets: Array, across: Vector2) -> Array:
	var along := func(rows: Array) -> Array:
		var row_order := range(rows.size())
		row_order.sort_custom(func(a: int, b: int) -> bool: return (rows[a]["xz"] as Vector2).dot(across) < (rows[b]["xz"] as Vector2).dot(across))
		return row_order
	var from: Array = along.call(starts)
	var to: Array = along.call(targets)
	var out: Array = []
	out.resize(targets.size())
	var way := Vector2.ZERO   # the unit's mean way, start to target
	for k in to.size():
		@warning_ignore("integer_division")
		way += (targets[to[k]]["xz"] as Vector2) - (starts[from[k * starts.size() / maxi(to.size(), 1)]]["xz"] as Vector2)
	var order := range(to.size())   # lanes, the one furthest along the way first
	@warning_ignore("integer_division")
	var lead := func(k: int) -> float: return (starts[from[k * starts.size() / maxi(to.size(), 1)]]["xz"] as Vector2).dot(way) \
		+ (targets[to[k]]["xz"] as Vector2).dot(way) * 0.001
	order.sort_custom(func(a: int, b: int) -> bool: return lead.call(a) > lead.call(b))
	for rank in order.size():
		var k: int = order[rank]
		@warning_ignore("integer_division")
		var start: Dictionary = (starts[from[k * starts.size() / maxi(to.size(), 1)]] as Dictionary).duplicate()
		start["delay"] = FILE_OUT * rank / maxf(order.size() - 1, 1.0)
		out[to[k]] = start
	return out


## A figure on its walk from where it stood to a new saved point, {xz, yaw} at
## share `t` 0..1: it turns IN PLACE into its way, walks there facing it, and
## turns in place to its saved facing (2026-12-01: 滑步平移 — a figure
## that turned while it walked moved sideways in its guard). Each turn takes
## `turn_share` of the walk, by its angle; one already on its point, or on a
## duel's step (`keep_facing`: it faces its foe in and out, Map3DDuelDriver), only turns.
## A turn in place is named, `turn` [from yaw, to yaw, its share done], so the figure STEPS it
## (Map3DUnitTurn.step_figure; 2026-12-05: 直接模型旋转一个角度); a duel's step names none.
static func eased(from_xz: Vector2, from_yaw: float, to_xz: Vector2, to_yaw: float, t: float, stand_deg := 0.0,
		keep_facing := false) -> Dictionary:
	if t >= 1.0:
		return {"xz": to_xz, "yaw": to_yaw}
	t = maxf(t, 0.0)
	if keep_facing:
		return {"xz": from_xz.lerp(to_xz, t), "yaw": lerp_angle(from_yaw, to_yaw, t)}
	if from_xz.is_equal_approx(to_xz):
		return {"xz": to_xz, "yaw": lerp_angle(from_yaw, to_yaw, t), "turn": [from_yaw, to_yaw, t]}
	var way := Map3DUnits.facing_yaw(to_xz - from_xz, stand_deg)
	var a := turn_share(from_yaw, way)
	var b := turn_share(way, to_yaw)
	if t < a:
		return {"xz": from_xz, "yaw": lerp_angle(from_yaw, way, t / a), "turn": [from_yaw, way, t / a]}
	if t > 1.0 - b:
		return {"xz": to_xz, "yaw": lerp_angle(way, to_yaw, (t - 1.0 + b) / b), "turn": [way, to_yaw, (t - 1.0 + b) / b]}
	return {"xz": from_xz.lerp(to_xz, (t - a) / (1.0 - a - b)), "yaw": way}

const TURN_SHARE := 0.2  ## the share of a walk an about-turn (180°) in place takes; a smaller turn less
## The share of a walk a figure spends turning in place from `from_yaw` to `to_yaw`.
static func turn_share(from_yaw: float, to_yaw: float) -> float:
	return TURN_SHARE * absf(angle_difference(from_yaw, to_yaw)) / PI


## The share of a walk from `at` ({xz, yaw}) to `xz` facing `yaw` spent walking (eased).
static func walk_share(at: Dictionary, xz: Vector2, yaw: float, stand_deg: float) -> float:
	if (at["xz"] as Vector2).is_equal_approx(xz):
		return 1.0
	var way := Map3DUnits.facing_yaw(xz - (at["xz"] as Vector2), stand_deg)
	return 1.0 - turn_share(float(at["yaw"]), way) - turn_share(way, yaw)


## The seconds a walk of `dist_m` world metres takes at the arm's own MARCH pace
## (`stride_m` model metres a `clip_s` loop, at scale `k`); `fallback` with no stride.
static func paced_s(dist_m: float, k: float, clip_s: float, stride_m: float, fallback: float) -> float:
	var speed := stride_m * k / clip_s if clip_s > 0.0 else 0.0
	return dist_m / speed if speed > 0.0 and dist_m > 0.0 else fallback  # standing still it only turns


## The seconds a block's walk-in lasts: its farthest walker's `dist_m` at the stride's
## own pace (paced_s), a late lane's over the share left to it (`waits`), at least `floor_s`.
static func walk_in_s(dists: Array, waits: Array, k: float, clip_s: float, stride_m: float, floor_s: float) -> float:
	var s := floor_s
	for i in dists.size():
		s = maxf(s, paced_s(float(dists[i]), k, clip_s, stride_m, 0.0) / (1.0 - float(waits[i])))
	return s
