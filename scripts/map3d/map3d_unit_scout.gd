class_name Map3DUnitScout
extends RefCounted
## A marching crown unit's SCOUTING FAN: the sector it sweeps (`Sighting.scout_shape`), a
## WORLD-space sibling of the pieces under the Units node (not a child of the tilted piece), at
## the piece's drawn XZ and turned to its drawn yaw. View-only: it has no owner (never saved) and
## nothing reaches the kernel. Every fan is the same (rings+1) x (spokes+1) lattice, UV u = share
## of the arc -1..1, v = share of the radius 0..1; `unit_scout_fan.tres`'s shader lays it on the
## ground, so a fan that walks costs its transform.

const MATERIAL := preload("res://scenes/map3d/materials/unit_scout_fan.tres")
const PREFIX := "Scout_"
## The regions of Terrain3D's map a side.
const REGION_MAP_SIZE := 32
## How far over and under y 0 a fan may lie, metres: its box for the camera.
const TALL_M := 5000.0

## code -> its node: the fans standing.
var _fans: Dictionary = {}
var _mesh: ArrayMesh
## MATERIAL with this map's ground (ground_of).
var _material: ShaderMaterial = MATERIAL


## The fan's radius in world metres: the kernel's metres over the pack's px, in built metres.
static func world_radius(repo: DataRepository, meta: Dictionary, r_m: int) -> float:
	return float(r_m) * float(meta.get("m_per_px", 50.0)) / float(ArmyRoute.metres_per_pack_px(repo))


## A stable 0..1 sweep phase from the regiment's code (no RNG, no clock).
static func phase_of(code: String) -> float:
	return Map3DMarchLag.phase(code, 0)


## The lattice every fan is: ring i at radius share i/rings, spoke j at arc share j/spokes*2-1.
static func lattice(rings: int, spokes: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for i in rings + 1:
		for j in spokes + 1:
			var uv := Vector2(float(j) / spokes * 2.0 - 1.0, float(i) / rings)
			verts.append(Vector3(uv.x, 0.0, uv.y))
			uvs.append(uv)
	for i in rings:
		for j in spokes:
			var a := i * (spokes + 1) + j
			idx.append_array([a, a + spokes + 1, a + 1, a + 1, a + spokes + 1, a + spokes + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Take the ground of a loaded map, for the fans built from here on: its Terrain3D's height maps
## (null in a map without one: the sea plane) and how far over it a fan lies.
func ground_of(terrain: Node, sea_y: float, lift_m: float) -> void:
	_material = MATERIAL.duplicate()
	_material.set_shader_parameter("sea_y", sea_y)
	_material.set_shader_parameter("lift_m", lift_m)
	var data: Object = terrain.get("data") if terrain != null else null
	if data == null:
		return
	_material.set_shader_parameter("height_maps", data.call("get_height_maps_rid"))
	_material.set_shader_parameter("region_map", data.call("get_region_map"))
	_material.set_shader_parameter("region_map_size", REGION_MAP_SIZE)
	_material.set_shader_parameter("region_size", float(terrain.get("region_size")))
	_material.set_shader_parameter("vertex_spacing", float(terrain.get("vertex_spacing")))


## The fans wanted now, {code: {at, yaw, r_m, arc_deg}}: one for each crown unit with a shown
## piece that is marching with men (`Sighting.scout_shape` says which; a foe, a ghost, a fleet
## has none), at `shown_xz` (where it is drawn, world XZ), turned to its `yaw`.
static func wanted(repo: DataRepository, st: GameState, pieces: Dictionary, shown_xz: Dictionary, yaw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if st == null:
		return out
	for code: String in pieces:
		if code.begins_with(Sighting.GHOST_CODE) or not shown_xz.has(code) \
				or not (pieces[code] as Map3DPiece).build.node.visible:
			continue
		var shape := Sighting.scout_shape(repo, st, code)
		if shape.is_empty():
			continue
		out[code] = {"at": shown_xz[code], "yaw": float(yaw.get(code, 0.0)),
			"r_m": shape["r_m"], "arc_deg": shape["arc_deg"]}
	return out


## The codes whose fan stands (tests).
func codes() -> Array:
	var out := _fans.keys()
	out.sort()
	return out


func fan_node(code: String) -> MeshInstance3D:
	return _fans.get(code)


## One frame: a fan stands for each code in `wanted` ({code: {at, yaw, r_m, arc_deg}}) under
## `host`, where its piece is drawn; every other fan is freed.
func sync(host: Node3D, repo: DataRepository, meta: Dictionary, wanted: Dictionary, rings: int, spokes: int) -> void:
	for code: String in _fans.keys():
		if not wanted.has(code):
			drop(code)
	for code: String in wanted:
		var w: Dictionary = wanted[code]
		var at: Vector2 = w["at"]
		var node: MeshInstance3D = _fans.get(code)
		if node == null:
			if _mesh == null: _mesh = lattice(rings, spokes)
			node = MeshInstance3D.new()
			node.name = PREFIX + code.replace(":", "_")
			node.mesh = _mesh
			node.material_override = _material
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var radius := world_radius(repo, meta, int(w["r_m"]))
			node.custom_aabb = AABB(Vector3(-radius, -TALL_M, -radius), Vector3(radius, TALL_M, radius) * 2.0)
			node.set_instance_shader_parameter("radius", radius)
			node.set_instance_shader_parameter("half_arc", deg_to_rad(float(w["arc_deg"]) / 2.0))
			node.set_instance_shader_parameter("phase", phase_of(code))
			host.add_child(node)  # no owner: never saved
			_fans[code] = node
		node.transform = Transform3D(Basis(Vector3.UP, float(w["yaw"])), Vector3(at.x, 0.0, at.y))


func drop(code: String) -> void:
	if _fans.has(code):
		(_fans[code] as Node).queue_free()
		_fans.erase(code)


func clear() -> void:
	for code: String in _fans.keys():
		drop(code)
