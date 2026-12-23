class_name Map3DLayerQuays
extends Node3D
## The towns' stone quays (node World/Quays), fed by its sibling Houses layer with the settlements it
## shows: one mesh and one surface a town (Map3DQuays), built on a worker, one town at a time, and
## kept; within map3d_wall_detail_m of what the camera looks at with its dressing, farther out
## plain. The look is the exported material, the town wall's own stone. Never reaches for the session.

@export var stone: ShaderMaterial

var ctx: Map3DContext
## The Houses layer whose weather the quays wear.
var houses_layer: Map3DLayerHouses

var __mat: ShaderMaterial
var __nodes: Dictionary[String, MeshInstance3D] = {}  ## the town's code, with a + for the dressed one
var __shown: Array[String] = []
var __close: Dictionary[String, bool] = {}
var __near: Dictionary[String, bool] = {}
var __lod_shown := true
var __job: Job


class Job:
	var name := ""
	var quays: Array = []
	var origin := Vector3.ZERO
	var arrays: Array = []
	var id := -1


	func work() -> void: arrays = Map3DQuays.arrays(quays, origin, name.ends_with("+"))


func _exit_tree() -> void:
	if __job != null:
		WorkerThreadPool.wait_for_task_completion(__job.id)
		__job = null


func bind(p_ctx: Map3DContext, p_houses: Map3DLayerHouses = null) -> void:
	ctx = p_ctx
	houses_layer = p_houses


## Show the quays of `codes`, seen from `eye` (world XZ); those in `near` cast shadows.
func show_burgs(codes: Array, near: Array, eye: Vector2) -> void:
	var quays := ctx.quays()
	var reach := ctx.repo.bal("map3d_wall_detail_m")
	__shown.clear()
	__close.clear()
	__near.clear()
	for code: String in codes:
		if quays.has(code):
			__shown.append(code)
			__close[code] = ctx.burg_xz(code).distance_to(eye) <= reach
			__near[code] = near.has(code)
	__apply()


func set_lod_shown(on: bool) -> void:
	__lod_shown = on
	__apply()


func clear() -> void:
	_exit_tree()
	Map3DPreview.clear_generated(self)
	if houses_layer != null and __mat != null:
		houses_layer.surface_mats.erase(__mat)
	__mat = null
	__nodes.clear()
	__shown.clear()


## Test seam: a town's quays as they are drawn, null while there are none.
func node_of(code: String) -> MeshInstance3D:
	return __nodes.get(code + "+", __nodes.get(code)) if __close.get(code, false) else __nodes.get(code)


func _process(_delta: float) -> void:
	if __job != null:
		if WorkerThreadPool.is_task_completed(__job.id):
			finish()
		return
	for dressed: String in ["", "+"]:
		for code in __shown:
			if __nodes.has(code + dressed) or (dressed == "+" and not __close[code]):
				continue
			__job = Job.new()
			__job.name = code + dressed
			__job.quays = ctx.quays()[code]
			var at := ctx.burg_xz(code)
			__job.origin = Vector3(at.x, 0.0, at.y)
			__job.id = WorkerThreadPool.add_task(__job.work, false, "map3d quay")
			return


## Wait for the worker's town and stand it up.
func finish() -> void:
	if __job == null:
		return
	WorkerThreadPool.wait_for_task_completion(__job.id)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, __job.arrays, [], {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
	var node := MeshInstance3D.new()
	node.name = "quay_" + __job.name
	node.mesh = mesh
	node.material_override = __material()
	node.position = __job.origin
	add_child(node)  # no owner: never saved
	__nodes[__job.name] = node
	__job = null
	__apply()


func __apply() -> void:
	for name in __nodes:
		var code := name.trim_suffix("+")
		__nodes[name].visible = __lod_shown and __shown.has(code) and node_of(code) == __nodes[name]
		__nodes[name].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if __near.get(code, false) \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func __material() -> ShaderMaterial:
	if __mat == null:
		__mat = stone.duplicate()
		if houses_layer != null:
			for k: String in houses_layer.weather:
				__mat.set_shader_parameter(k, houses_layer.weather[k])
			houses_layer.surface_mats.append(__mat)
	return __mat
