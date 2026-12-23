class_name Map3DShaderGround
extends RefCounted
## Hands a loaded map's ground to a material whose shader lies on it (terrain_ground.gdshaderinc:
## the scouting fans, the houses' aprons, the roads).

## The regions of Terrain3D's map a side.
const REGION_MAP_SIZE := 32
## How far over and under y 0 such a node may lie, metres: its box for the camera, which knows
## nothing of the shader's heights.
const TALL_M := 5000.0


## `terrain`'s height maps on `material` (null in a map without one: the sea plane at `sea_y`).
static func give(material: ShaderMaterial, terrain: Node, sea_y: float) -> void:
	material.set_shader_parameter("sea_y", sea_y)
	var data: Object = terrain.get("data") if terrain != null else null
	if data == null:
		return
	material.set_shader_parameter("height_maps", data.call("get_height_maps_rid"))
	material.set_shader_parameter("region_map", data.call("get_region_map"))
	material.set_shader_parameter("region_map_size", REGION_MAP_SIZE)
	material.set_shader_parameter("region_size", float(terrain.get("region_size")))
	material.set_shader_parameter("vertex_spacing", float(terrain.get("vertex_spacing")))
