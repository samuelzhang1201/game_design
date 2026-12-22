class_name Map3DLayerWalls
extends Node3D
## The walled settlements' curtain walls (node World/Walls), fed by its sibling Houses layer
## with the settlements it shows: one mesh a settlement (Map3DTownWall), so its gates and towers,
## which Houses draws, never stand without it. The line is read off the ground here and the mesh
## made on a worker, one settlement at a time, then kept. The look is the exported material
## (scenes/map3d/materials/town_wall.tres on town_wall.gdshader). Never reaches for the session.

@export var material: ShaderMaterial

var ctx: Map3DContext
## The Houses layer whose weather the walls wear (its surface_mats / weather).
var houses_layer: Map3DLayerHouses

var __nodes: Dictionary[String, MeshInstance3D] = {}  ## a settlement's wall; null when it has none
var __shown: Dictionary[String, bool] = {}  ## the settlements shown, and whether each casts a shadow
var __of: Dictionary = {}  ## the houses the walls were made from
var __lod_shown := true
var __mat: ShaderMaterial
var __job: Job
var __job_id := -1


class Job:
	var code := ""
	var runs: Array[Map3DTownWall.Run] = []
	var arrays: Array = []


	func work() -> void: arrays = Map3DTownWall.arrays(runs)


func _exit_tree() -> void:
	__land()


func bind(p_ctx: Map3DContext, p_houses: Map3DLayerHouses) -> void:
	ctx = p_ctx
	houses_layer = p_houses


## Show the walls of `codes` from `houses` (burg code -> its rows); those in `near` cast shadows.
func show_burgs(codes: Array, near: Array, houses: Dictionary) -> void:
	if not is_same(__of, houses):
		clear()
		__of = houses
	__shown = {}
	for code: String in codes:
		__shown[code] = near.has(code)
	__apply()


## Whether the houses are drawn at this zoom at all.
func set_lod_shown(on: bool) -> void:
	__lod_shown = on
	__apply()


## Forget every wall and the drawn copy of the material.
func clear() -> void:
	__land()
	Map3DPreview.clear_generated(self)
	if houses_layer != null:
		houses_layer.surface_mats.erase(__mat)
	__nodes.clear()
	__shown.clear()
	__mat = null
	__of = {}


## Test seam: a settlement's wall, null when it has none or it is not made yet.
func node_of(code: String) -> MeshInstance3D: return __nodes.get(code)


## Every wall asked for, made at once (tests, a still picture).
func finish() -> void:
	while __next():
		__land()


func _process(_delta: float) -> void:
	if __job_id >= 0:
		if WorkerThreadPool.is_task_completed(__job_id):
			__land()
	else:
		__next()


## Start on the next settlement shown that has no wall yet; false when there is none.
func __next() -> bool:
	for code: String in __shown:
		if __nodes.has(code):
			continue
		var job := Job.new()
		job.code = code
		job.runs = Map3DTownWall.plan(__of.get(code, []), float(ctx.repo.map3d_houses[Map3DTownWall.CURTAIN]["footprint_m"]), ctx.height_at)
		if job.runs.is_empty():
			__nodes[code] = null
			continue
		__job = job
		__job_id = WorkerThreadPool.add_task(job.work, false, "map3d town wall")
		return true
	return false


## Draw what the worker made, waiting for it if it must.
func __land() -> void:
	if __job_id < 0:
		return
	WorkerThreadPool.wait_for_task_completion(__job_id)
	__job_id = -1
	var node := MeshInstance3D.new()
	node.name = __job.code
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, __job.arrays)
	node.mesh = mesh
	node.material_override = __drawn()
	__nodes[__job.code] = node
	__job = null
	add_child(node)
	__apply()


func __drawn() -> ShaderMaterial:
	if __mat == null:
		__mat = material.duplicate() as ShaderMaterial
		if houses_layer != null:
			for k: String in houses_layer.weather:
				__mat.set_shader_parameter(k, houses_layer.weather[k])
			houses_layer.surface_mats.append(__mat)
	return __mat


func __apply() -> void:
	for code: String in __nodes:
		var node := __nodes[code]
		if node == null:
			continue
		node.visible = __lod_shown and __shown.has(code)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if __shown.get(code, false) \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
