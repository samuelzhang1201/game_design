class_name Map3DLayerWalls
extends Node3D
## The walled settlements' curtain walls (node World/Walls), fed by its sibling Houses layer
## with the settlements it shows: one mesh a settlement with its gates and towers. The line
## is read off the ground here (Map3DTownWall) and the mesh built on a worker (Map3DWallMasonry),
## one settlement at a time, then kept. The look is the three exported materials
## (scenes/map3d/materials/town_wall*.tres, all on town_wall.gdshader). Never reaches for the session.

## A settlement's wall stands; its fires are fires_of(code).
signal wall_built(code: String)

@export var stone: ShaderMaterial
@export var slate: ShaderMaterial
@export var ashlar: ShaderMaterial

var ctx: Map3DContext
## The Houses layer whose weather the walls wear (its surface_mats / weather).
var houses_layer: Map3DLayerHouses

var __nodes: Dictionary[String, MeshInstance3D] = {}  ## a settlement's wall; null when it has none
var __fires: Dictionary[String, Array] = {}  ## each wall's Map3DTownFires.Fire
var __shown: Dictionary[String, bool] = {}  ## the settlements shown, and whether each casts a shadow
var __of: Dictionary = {}  ## the houses the walls were made from
var __lod_shown := true
var __mats: Array[ShaderMaterial] = []  ## the drawn copies, by Map3DWallMasonry's surfaces
var __job: Job
var __job_id := -1


class Job:
	var code := ""
	var works: Map3DTownWall.Works
	var built: Map3DWallMasonry.Built


	func work() -> void: built = Map3DWallMasonry.build(works)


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


## Forget every wall and the drawn copies of the materials.
func clear() -> void:
	__land()
	Map3DPreview.clear_generated(self)
	if houses_layer != null:
		for mat in __mats:
			houses_layer.surface_mats.erase(mat)
	__nodes.clear()
	__fires.clear()
	__shown.clear()
	__mats.clear()
	__of = {}


## Test seam: a settlement's wall, null when it has none or it is not made yet.
func node_of(code: String) -> MeshInstance3D: return __nodes.get(code)


## The fires that burn on a settlement's wall; none before it is built.
func fires_of(code: String) -> Array: return __fires.get(code, [])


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
		job.works = Map3DTownWall.works(__of.get(code, []), float(ctx.repo.map3d_houses[Map3DTownWall.CURTAIN]["footprint_m"]), ctx.height_at)
		if job.works.runs.is_empty():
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
	for k in __job.built.surfaces.size():
		if not __job.built.surfaces[k].is_empty():
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, __job.built.surfaces[k])
			mesh.surface_set_material(mesh.get_surface_count() - 1, __drawn()[k])
	node.mesh = mesh
	node.position = __job.works.origin
	var code := __job.code
	__nodes[code] = node
	__fires[code] = __job.built.fires
	__job = null
	add_child(node)
	__apply()
	wall_built.emit(code)


func __drawn() -> Array[ShaderMaterial]:
	if __mats.is_empty():
		for look: ShaderMaterial in [stone, slate, ashlar]:
			var mat := look.duplicate() as ShaderMaterial
			__mats.append(mat)
			if houses_layer != null:
				for k: String in houses_layer.weather:
					mat.set_shader_parameter(k, houses_layer.weather[k])
				houses_layer.surface_mats.append(mat)
	return __mats


func __apply() -> void:
	for code: String in __nodes:
		var node := __nodes[code]
		if node == null:
			continue
		node.visible = __lod_shown and __shown.has(code)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if __shown.get(code, false) \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
