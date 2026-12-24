class_name Map3DLayerStreets
extends Node3D
## The settlements' own streets, lanes and markets (node World/Streets), fed by its sibling Houses
## layer with the settlements it shows. Each has ONE mesh (Map3DStreets.arrays) that the shader lays
## on the ground, made when the camera first comes near, one settlement a frame, and kept.
## Farther than `map3d_street_view_m` none is drawn; the look fades out before it. The look is the
## exported material. Never reaches for the session.

@export var earth: ShaderMaterial

var ctx: Map3DContext
var cam: Map3DCameraView
## The Houses layer whose weather the streets wear.
var houses_layer: Map3DLayerHouses

var __mat: ShaderMaterial
var __nodes: Dictionary[String, MeshInstance3D] = {}
var __shown: Dictionary[String, bool] = {}
var __to_make: Array[String] = []


func bind(p_ctx: Map3DContext, p_cam: Map3DCameraView, p_houses: Map3DLayerHouses = null) -> void:
	ctx = p_ctx
	cam = p_cam
	houses_layer = p_houses
	if not cam.camera_moved.is_connected(__on_camera_moved):
		cam.camera_moved.connect(__on_camera_moved)


## Show the streets of those of `codes` that are near what the camera looks at.
func show_burgs(codes: Array) -> void:
	var streets := ctx.streets()
	var reach := ctx.repo.bal("map3d_street_view_m")
	__shown.clear()
	__to_make.clear()
	for code: String in codes:
		if streets.has(code) and ctx.burg_xz(code).distance_to(cam.target) < reach:
			__shown[code] = true
			if not __nodes.has(code):
				__to_make.append(code)
	__apply()


func clear() -> void:
	Map3DPreview.clear_generated(self)
	if houses_layer != null and __mat != null:
		houses_layer.surface_mats.erase(__mat)
	__mat = null
	__nodes.clear()
	__shown.clear()
	__to_make.clear()


## Test seam: the mesh of settlement `code`, null while it has none.
func node_of(code: String) -> MeshInstance3D:
	return __nodes.get(code)


func _process(_delta: float) -> void:
	if __to_make.is_empty() or not __near() or (houses_layer != null and houses_layer.is_busy()):
		return
	var code: String = __to_make.pop_front()
	__nodes[code] = __make(code)
	__apply()


func __near() -> bool:
	return cam.distance < ctx.repo.bal("map3d_street_view_m")


func __on_camera_moved() -> void:
	if __mat != null:
		__mat.set_shader_parameter("px_per_dist", cam.px_per_dist())
	__apply()


func __apply() -> void:
	var near := __near()
	for code in __nodes:
		__nodes[code].visible = near and __shown.has(code)


func __make(code: String) -> MeshInstance3D:
	var paved := Map3DHouseApron.kind_of(String(ctx.repo.burgs[code].get("group", "village")), ctx.repo) == "brick"
	var mesh := ArrayMesh.new()
	var terrain_m := float(ctx.terrain.get("vertex_spacing")) if ctx.terrain != null else 0.0
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, Map3DStreets.arrays(ctx.streets()[code], paved, terrain_m))
	var node := MeshInstance3D.new()
	node.name = "streets_" + code
	node.mesh = mesh
	node.material_override = __material()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var flat := mesh.get_aabb()
	node.custom_aabb = AABB(Vector3(flat.position.x, -Map3DShaderGround.TALL_M, flat.position.z),
		Vector3(flat.size.x, 2.0 * Map3DShaderGround.TALL_M, flat.size.z))
	add_child(node)  # no owner: never saved
	return node


func __material() -> ShaderMaterial:
	if __mat != null:
		return __mat
	__mat = earth.duplicate()
	__mat.render_priority = Map3DPriority.STREETS
	__mat.set_shader_parameter("view_m", ctx.repo.bal("map3d_street_view_m"))
	__mat.set_shader_parameter("px_per_dist", cam.px_per_dist())
	Map3DShaderGround.give(__mat, ctx.terrain, float(ctx.meta.get("sea_y", 0.0)))
	var pair := Map3DLayerRoads.texture_pair(Map3DLayerRoads.ROAD_TEXTURE)
	if not pair.is_empty():
		__mat.set_shader_parameter("surface", pair[0])
	if houses_layer != null:
		for k: String in houses_layer.weather:
			__mat.set_shader_parameter(k, houses_layer.weather[k])
		houses_layer.surface_mats.append(__mat)
	return __mat
