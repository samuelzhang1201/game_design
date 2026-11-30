class_name Map3DCommanderWay
extends RefCounted
## The mounted commander's rides, as pure geometry (Map3DCommanderRider stands him each frame by
## these): the way round his unit's block from one place to another, one frame of riding it, and
## the pace of a long way while his men still walk to their battle points. No node, no state.


## The corners he rides through from `from` to `to` (the last is `to`), round his block and never
## through it. In the frame of `face`: `left` / `right` are the outsides of its flank files,
## `front` its first rank's front, `rear` its rear rank's back. A leg is clear when both its ends
## are outside one flank, both ahead of the first rank, or both behind the rear rank; the way is
## the SHORTEST of clear legs through the block's four corners (each as far out as the further-out
## end, and `margin` clear of the flank files / `margin_y` of the ranks at least; the left wins a
## tie), so from ahead of the first rank to the left rear it goes round the left flank. Every turn
## on the way, and the turn to `face` at its end, counts `about` metres a half turn: where two ways
## are near in length he takes the one with less turning, and comes onto his place already facing
## the enemy rather than riding past it and back. EMPTY when there is none (he stands inside the
## block): he is stood at `to` at once.
static func route(from: Vector2, to: Vector2, face: Vector2, left: float, right: float, front: float, rear: float,
		margin := 0.0, margin_y := 0.0, about := 0.0) -> PackedVector2Array:
	var across := Vector2(-face.y, face.x)
	var a := Vector2(from.dot(across), from.dot(face))
	var b := Vector2(to.dot(across), to.dot(face))
	var xl := minf(minf(a.x, b.x), left - margin)
	var xr := maxf(maxf(a.x, b.x), right + margin)
	var ahead := maxf(maxf(a.y, b.y), front + margin_y)
	var behind := minf(minf(a.y, b.y), rear - margin_y)
	var best: Array = [INF, []]
	_ways([a, Vector2(xl, ahead), Vector2(xl, behind), Vector2(xr, ahead), Vector2(xr, behind), b], [0], 0.0, Vector2.ZERO,
		[left, right, front, rear], about, best)
	var legs := PackedVector2Array()
	if float(best[0]) < INF:
		for k: int in best[1]:
			legs.append(to if k == 5 else across * (best[2] as Array)[k].x + face * (best[2] as Array)[k].y)
	return legs


## route's search: every way from the last point of `path` (indices into `at`: the start, the four
## corners, the end) on to the end by clear legs, its `cost` so far the legs ridden plus `about` a
## half turn; the cheapest is kept in `best` ([cost, the indices after the start, at]).
static func _ways(at: Array, path: Array, cost: float, heading: Vector2, box: Array, about: float, best: Array) -> void:
	var p: Vector2 = at[path[-1]]
	for k: int in [5, 1, 2, 3, 4]:  # straight on first, then the left corners: they win a tie
		var q: Vector2 = at[k]
		if k in path or not ((p.x <= box[0] and q.x <= box[0]) or (p.x >= box[1] and q.x >= box[1])
				or (p.y >= box[2] and q.y >= box[2]) or (p.y <= box[3] and q.y <= box[3])):
			continue
		var leg := q - p
		var way := leg if leg.length() > 0.0001 else heading
		var c := cost + leg.length() + (about * absf(heading.angle_to(way)) / PI if heading != Vector2.ZERO else 0.0)
		if k == 5:
			c += about * absf(way.angle_to(Vector2(0.0, 1.0))) / PI if way != Vector2.ZERO else 0.0
			if c < float(best[0]) - 0.0001:
				best[0] = c
				best[1] = path.slice(1) + [5]
				if best.size() < 3:
					best.append(at)
		elif c < float(best[0]):
			_ways(at, path + [k], c, way, box, about, best)


## One frame of his ride: from `at` turned `yaw` toward the next corner of `route`, `step` metres
## of the route's frame and `turn` radians at most. He rides the way he FACES, turning as he goes,
## so a corner is an arc (of `step` / `turn` metres' radius) and is passed once he is that near it;
## on the last stretch (two of those radii) he rides straight onto his place, only as far as he
## faces it; there he turns to `goal_yaw`. -> [at, yaw, the route left].
static func ride(at: Vector2, yaw: float, route_left: PackedVector2Array, goal_yaw: float, step: float, turn: float) -> Array:
	var left := route_left.duplicate()
	while not left.is_empty() and at.distance_to(left[0]) <= 0.0001:
		at = left[0]
		left.remove_at(0)
	if left.is_empty():
		return [at, rotate_toward(yaw, goal_yaw, turn), left]
	var way := left[0] - at
	var want := Map3DUnits.facing_yaw(way)
	var radius := step / turn if turn > 0.0 else 0.0
	yaw = rotate_toward(yaw, want, turn)
	if left.size() == 1 and way.length() <= maxf(step, 2.0 * radius):
		var go := step * maxf(cos(angle_difference(yaw, want)), 0.0)
		if go >= way.length():
			at = left[0]
			left.remove_at(0)
		else:
			at += way.normalized() * go
	else:
		at += Vector2(-sin(yaw), -cos(yaw)) * step  # the way a yaw faces (Map3DUnits.yaw_for)
		if left.size() > 1 and at.distance_to(left[0]) <= maxf(step, radius):
			left.remove_at(0)
	return [at, yaw, left]


## The ground he covers a second on a ride of `way` metres while his men walk to their battle
## points and stand in `left_s` seconds: `walk`, his walk's ride, where that brings him there in
## time or the way is shorter than `far`; else he HURRIES — his gallop, paced to arrive as they
## stand, between `lo` and `hi`. Once he hurries (`hurrying`) he gallops until the way left is under
## half of `far`, his men standing or not (then at `hi`), and walks the rest no faster than brings
## him onto his place as they take theirs (a place still coming in would turn him about on it). He
## never begins after they stand. -> a gallop where it is above `walk`.
static func hurry_speed(way: float, left_s: float, walk: float, lo: float, hi: float, far: float, hurrying := false) -> float:
	if hurrying:
		if way < 0.5 * far:
			return minf(walk, way / left_s) if left_s > 0.0 else walk
		return clampf(way / left_s if left_s > 0.0 else hi, lo, hi)
	if way < far or left_s <= 0.0 or way <= walk * left_s:
		return walk
	return clampf(way / left_s, lo, hi)
