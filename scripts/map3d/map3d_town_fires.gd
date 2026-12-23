class_name Map3DTownFires
extends RefCounted
## The fires a settlement keeps on its open ground: where they burn, and the pile of logs under
## each. The torches and baskets on the walls are Map3DWallMasonry's. Pure and static.

## How many fires a settlement keeps in the open, by its group, and how tall they burn (metres).
const COUNT := {"capital": 3, "city": 3, "town": 2, "fort": 1, "village": 1}
const TALL := {"capital": 5.0, "city": 5.0, "town": 4.4, "fort": 4.4, "village": 3.4}
## A fire keeps this far from every wall of a house, and this far from the next fire.
const CLEAR_M := 5.0
const APART_M := 45.0
const TRIES := 20
## It burns among the houses, no farther than this from the nearest, inside the wall, and on
## ground about as high as the first building's: not on the river running by.
const NEAR_M := 32.0
const LEVEL_M := 3.5


class Fire:
	var at := Vector3.ZERO  ## where the flame stands
	var tall := 2.0
	var open := false  ## on a pile of logs on the ground


	func _init(p_at: Vector3, p_tall: float, p_open := false) -> void:
		at = p_at
		tall = p_tall
		open = p_open


## The open fires of a settlement of `group` with these baked `rows`: before its first building,
## the church or the palace, on the widest free ground near it. `clear`: whether a square of
## ground (world XZ) lies off the roads and the water.
static func in_the_open(rows: Array, group: String, types: Dictionary, height_at: Callable, clear: Callable) -> Array[Fire]:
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
	for k: int in COUNT.get(group, 1):
		var best := Vector2.ZERO
		var free := CLEAR_M
		for ring in 3:
			for t in TRIES:
				var p := middle + Vector2.from_angle(TAU * (t + ring / 3.0) / TRIES) * (round[0].z + 8.0 + 14.0 * ring + 25.0 * k)
				var room := INF
				for b in round:
					room = minf(room, Vector2(b.x, b.y).distance_to(p) - b.z)
				if minf(room, 14.0) > free and room < NEAR_M and (wall.is_empty() or Geometry2D.is_point_in_polygon(p, wall)) \
						and absf(float(height_at.call(p)) - level) < LEVEL_M and bool(clear.call(__square(p))):
					free = minf(room, 14.0)
					best = p
		if free <= CLEAR_M:
			continue
		out.append(Fire.new(Vector3(best.x, float(height_at.call(best)) + 0.5, best.y), TALL.get(group, 3.4), true))
		round.append(Vector3(best.x, best.y, APART_M - CLEAR_M))
	return out


static func __square(p: Vector2) -> PackedVector2Array:
	var r := CLEAR_M * 0.6
	return PackedVector2Array([p + Vector2(-r, -r), p + Vector2(r, -r), p + Vector2(r, r), p + Vector2(-r, r)])


## The logs of a fire one metre tall, crossed over each other.
static func logs() -> Mesh:
	var s := Map3DWallMasonry.Surface.new()
	for k in 5:
		var along := Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 5.0)
		var tip := (along * 0.55 + Vector3.UP * 0.42).normalized()
		s.box(along * -0.16 + Vector3.UP * 0.02, tip.cross(Vector3.UP).normalized() * 0.035, tip * 0.3, tip.cross(tip.cross(Vector3.UP)).normalized() * 0.035,
			0.0, 0.0, Map3DWallMasonry.WOOD)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s.arrays())
	return mesh
