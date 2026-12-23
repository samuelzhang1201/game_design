class_name Map3DTownFires
extends RefCounted
## The fires a settlement keeps on its open ground: where they burn, and the wood under each. A
## walled place has one great bonfire. All are twice life size, like everything on the ground. The torches and baskets on the walls are Map3DWallMasonry's. Pure and static.

## How many fires a settlement keeps in the open, by its group, how tall they burn and
## how tall the great one among them does (metres).
const COUNT := {"capital": 3, "city": 3, "town": 2, "fort": 1, "village": 1}
const TALL_M := 2.6
const GREAT := {"capital": 10.0, "city": 9.0, "town": 7.5}
## A fire keeps this far from every wall of a house, and this far from the next fire.
const CLEAR_M := 5.0
const GREAT_CLEAR_M := 10.0
const APART_M := 45.0
const TRIES := 20
## It burns among the houses, no farther than this from the nearest, inside the wall, and on
## ground about as high as the first building's: not on the river running by.
const NEAR_M := 32.0
const LEVEL_M := 3.5
## The flame stands this far up its wood, in its own heights; the great one over its crib.
const FOOT := 0.1
const GREAT_FOOT := 0.21
const BARK := Color(0.26, 0.18, 0.11)
## The lesser flames of an open fire round its tall one: (across, along, height), in its heights.
const TONGUES: Array[Vector3] = [Vector3(0.13, 0.03, 0.62), Vector3(-0.12, 0.07, 0.55), Vector3(0.02, -0.14, 0.7), Vector3(-0.05, 0.15, 0.45), Vector3(0.09, -0.1, 0.4)]


class Fire:
	var at := Vector3.ZERO  ## where the flame stands
	var tall := 2.0
	var open := false  ## on a pile of wood on the ground
	var great := false
	var foot := 0.0  ## how far up its wood the flame stands (metres)


	func _init(p_at: Vector3, p_tall: float, p_open := false) -> void:
		at = p_at
		tall = p_tall
		open = p_open


## The open fires of a settlement of `group` with these baked `rows`: before its first building,
## the church or the palace, on the widest free ground near it; the first of them the great one
## where the group keeps one and there is room, on the `market` (its corners) of a place that has one. `clear`: whether a square of ground (world XZ)
## lies off the roads and the water.
static func in_the_open(rows: Array, group: String, types: Dictionary, height_at: Callable, clear: Callable,
		market := PackedVector2Array()) -> Array[Fire]:
	var out: Array[Fire] = []
	if rows.is_empty():
		return out
	var round: Array[Vector3] = []  # each building as (x, z, its reach)
	var wall := PackedVector2Array()
	for h: Dictionary in rows:
		var row: Dictionary = types.get(h["type"], {})
		var at: Vector2 = h["at"]
		if h["type"] == Map3DTownWall.CURTAIN or h["type"] == Map3DTownWall.GATE:
			wall.append(at)
		round.append(Vector3(at.x, at.y, float(row.get("footprint_m", 0.0)) * float(h["scale"]) * 0.5))
	var middle := Vector2(round[0].x, round[0].y)
	var level := float(height_at.call(middle))
	var place := func(clear_m: float, first_m: float, rings: int) -> Vector2:
		var best := Vector2.INF
		var free := clear_m
		var ample := clear_m + 9.0
		for ring in rings:
			for t in TRIES:
				var p := middle + Vector2.from_angle(TAU * (t + ring / 3.0) / TRIES) * (round[0].z + first_m + 14.0 * ring)
				var room := INF
				for b in round:
					room = minf(room, Vector2(b.x, b.y).distance_to(p) - b.z)
				if minf(room, ample) > free and room < NEAR_M and (wall.is_empty() or Geometry2D.is_point_in_polygon(p, wall)) \
						and absf(float(height_at.call(p)) - level) < LEVEL_M and bool(clear.call(__square(p, clear_m * 0.6))):
					free = minf(room, ample)
					best = p
		return best
	for k: int in COUNT.get(group, 1):
		var tall := float(GREAT.get(group, 0.0)) if k == 0 else 0.0
		var at := Vector2.INF
		if tall > 0.0:
			at = __on_market(market, round)
			if not at.is_finite():
				at = place.call(GREAT_CLEAR_M, GREAT_CLEAR_M, 5)
		var great := at.is_finite()
		if not great:
			tall = TALL_M
			at = place.call(CLEAR_M, 8.0 + 25.0 * k, 3)
		if not at.is_finite():
			continue
		var foot := tall * (GREAT_FOOT if great else FOOT)
		var fire := Fire.new(Vector3(at.x, float(height_at.call(at)) + foot, at.y), tall, true)
		fire.great = great
		fire.foot = foot
		out.append(fire)
		round.append(Vector3(at.x, at.y, APART_M - CLEAR_M))
	return out


## The place on `market` farthest from every building, its middle or halfway to a corner; INF where
## none has the room.
static func __on_market(market: PackedVector2Array, round: Array[Vector3]) -> Vector2:
	if market.is_empty():
		return Vector2.INF
	var middle := Vector2.ZERO
	for corner in market:
		middle += corner / market.size()
	var best := Vector2.INF
	var free := GREAT_CLEAR_M
	for k in market.size() + 1:
		var p := middle if k == 0 else middle.lerp(market[k - 1], 0.5)
		var room := INF
		for b in round:
			room = minf(room, Vector2(b.x, b.y).distance_to(p) - b.z)
		if room > free:
			free = room
			best = p
	return best


static func __square(p: Vector2, r: float) -> PackedVector2Array:
	return PackedVector2Array([p + Vector2(-r, -r), p + Vector2(r, -r), p + Vector2(r, r), p + Vector2(-r, r)])


## The wood of an open fire one metre tall. A small one's is a few split logs leaning together over
## two that lie; a great one's a crib of whole logs, laid crosswise, with long poles stood about it.
static func pile(great: bool) -> Mesh:
	var s := Map3DWallMasonry.Surface.new()
	var up := Vector3.UP
	if great:
		var r := 0.018
		for level in 6:
			var along := Vector3.RIGHT if level % 2 == 0 else Vector3.BACK
			var across := along.cross(up)
			for k in 4:
				var m := across * (k - 1.5) * 0.1 + up * r * (1.0 + 1.9 * level)
				var half := along * (0.2 + 0.03 * sin(level * 2.3 + k * 4.1))
				s.pole(m - half, m + half, r, BARK.darkened(0.25 * absf(sin(level * 1.7 + k * 2.9))))
		for k in 11:
			var turn := TAU * k / 11.0 + 0.2 * sin(k * 5.0)
			var foot := Vector3.RIGHT.rotated(up, turn) * (0.235 + 0.02 * sin(k * 3.0))
			s.pole(foot, foot * -0.12 + up * (0.42 + 0.05 * sin(k * 7.0)), 0.015, BARK.darkened(0.3 * absf(sin(k * 1.9))))
	else:
		for k in 2:
			var m := Vector3.BACK * (0.13 - 0.26 * k) + up * 0.045
			s.pole(m - Vector3.RIGHT * 0.3, m + Vector3.RIGHT * 0.27, 0.045, BARK)
		for k in 7:
			var foot := Vector3.RIGHT.rotated(up, TAU * k / 7.0 + 0.3 * sin(k * 5.0)) * 0.32
			s.pole(foot + up * 0.03, foot * -0.2 + up * (0.36 + 0.05 * sin(k * 3.0)), 0.036, BARK.darkened(0.3 * absf(sin(k * 1.9))))
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s.arrays())
	return mesh
