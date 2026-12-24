class_name Map3DLayerWalls
extends Node3D
## The walled settlements' walls, gates and towers (node World/Walls), fed by its sibling Houses
## layer with the settlements it shows. The line is read off the ground here (Map3DTownWall) and
## the mesh built on workers (Map3DWallMasonry), the nearest settlement first: plain, and with all
## its carving for one within map3d_wall_detail_m of what the camera looks at. The plain ones are
## kept, the carved ones dropped again when the camera leaves. The look is the three exported
## materials (scenes/map3d/materials/town_wall*.tres, all on town_wall.gdshader). Never reaches
## for the session.

## A settlement's wall stands; its fires are fires_of(code).
signal wall_built(code: String)

@export var stone: ShaderMaterial
@export var slate: ShaderMaterial
@export var ashlar: ShaderMaterial

## Walls built at once.
const WORKERS := 3

var ctx: Map3DContext
## The Houses layer whose weather the walls wear (its surface_mats / weather).
var houses_layer: Map3DLayerHouses

var __walls: Dictionary[String, Wall] = {}
var __shown: Array[String] = []  ## the settlements shown, the nearest first
var __near: Dictionary[String, bool] = {}  ## those that cast a shadow
var __close: Dictionary[String, bool] = {}  ## those that wear their carving
var __of: Dictionary = {}  ## the houses the walls were made from
var __lod_shown := true
var __mats: Array[ShaderMaterial] = []  ## the drawn copies, by Map3DWallMasonry's surfaces
var __jobs: Array[Job] = []
var __landing: Landing  ## the mesh on its way to the graphics card, one surface a frame
var __settled := false  ## every wall asked for stands


## One settlement's masonry: null nodes until they are built.
class Wall:
	var bare := false  ## the settlement has no wall
	var plain: MeshInstance3D
	var carved: MeshInstance3D
	var fires: Array[Map3DTownFires.Fire] = []


class Job:
	var code := ""
	var carved := false
	var works: Map3DTownWall.Works
	var built: Map3DWallMasonry.Built
	var id := -1


	func work() -> void: built = Map3DWallMasonry.build(works, carved)


class Landing:
	var job: Job
	var mesh := ArrayMesh.new()
	var laid := 0  ## how many of the job's surfaces are on it

	func _init(p_job: Job) -> void: job = p_job


func _exit_tree() -> void:
	for job in __jobs:
		WorkerThreadPool.wait_for_task_completion(job.id)
	__jobs.clear()


func bind(p_ctx: Map3DContext, p_houses: Map3DLayerHouses) -> void:
	ctx = p_ctx
	houses_layer = p_houses


## Show the walls of `codes` from `houses` (burg code -> its rows), the nearest to `eye` (world
## XZ) first; those in `near` cast shadows.
func show_burgs(codes: Array, near: Array, houses: Dictionary, eye: Vector2) -> void:
	if not is_same(__of, houses):
		clear()
		__of = houses
	__settled = false
	__shown.assign(codes)
	__near.clear()
	__close.clear()
	for code: String in near:
		__near[code] = true
	var reach := ctx.repo.bal("map3d_wall_detail_m")
	for code in __shown:
		var rows: Array = houses.get(code, [])
		if not rows.is_empty() and (rows[0] as Map3DHouse).at.distance_to(eye) <= reach:
			__close[code] = true
	for code in __walls:
		var wall := __walls[code]
		if wall.carved != null and not __close.has(code):
			wall.carved.queue_free()
			wall.carved = null
	__apply()


## Whether the houses are drawn at this zoom at all.
func set_lod_shown(on: bool) -> void:
	__lod_shown = on
	__apply()


## Forget every wall and the drawn copies of the materials.
func clear() -> void:
	_exit_tree()
	__landing = null
	__settled = false
	Map3DPreview.clear_generated(self)
	if houses_layer != null:
		for mat in __mats:
			houses_layer.surface_mats.erase(mat)
	__walls.clear()
	__shown.clear()
	__near.clear()
	__close.clear()
	__mats.clear()
	__of = {}


## Test seam: a settlement's wall as it is drawn, null when it has none or it is not built yet.
func node_of(code: String) -> MeshInstance3D:
	var wall: Wall = __walls.get(code)
	if wall == null:
		return null
	return wall.carved if wall.carved != null else wall.plain


## The fires that burn on a settlement's wall; none before it is built.
func fires_of(code: String) -> Array[Map3DTownFires.Fire]:
	var wall: Wall = __walls.get(code)
	return wall.fires if wall != null else ([] as Array[Map3DTownFires.Fire])


## Every wall asked for, built at once (tests, a still picture).
func finish() -> void:
	while __landing != null or __next() or not __jobs.is_empty():
		if __landing == null:
			WorkerThreadPool.wait_for_task_completion(__jobs[0].id)
			__landing = Landing.new(__jobs.pop_front())
		__land()


func _process(_delta: float) -> void:
	if __landing != null:
		__land()
		return
	for job: Job in __jobs.duplicate():
		if WorkerThreadPool.is_task_completed(job.id):
			WorkerThreadPool.wait_for_task_completion(job.id)
			__jobs.erase(job)
			__landing = Landing.new(job)
			return
	if not __settled and __jobs.size() < WORKERS and not (houses_layer != null and houses_layer.is_busy()):
		__settled = not __next()


## Start on the nearest settlement that lacks a wall, then on the nearest that lacks its carving;
## false when there is none.
func __next() -> bool:
	for carved: bool in [false, true]:
		for code in __shown:
			if carved and not __close.has(code):
				continue
			var wall: Wall = __walls.get(code)
			if wall != null and (wall.bare or (wall.carved if carved else wall.plain) != null):
				continue
			if __landing != null and __landing.job.code == code and __landing.job.carved == carved:
				continue
			if __jobs.any(func(j: Job) -> bool: return j.code == code and j.carved == carved):
				continue
			var job := Job.new()
			job.code = code
			job.carved = carved
			job.works = Map3DTownWall.works(__of.get(code, []), float(ctx.repo.map3d_houses[Map3DTownWall.CURTAIN]["footprint_m"]), ctx.height_at)
			if job.works.runs.is_empty():
				__walls[code] = Wall.new()
				__walls[code].bare = true
				continue
			job.id = WorkerThreadPool.add_task(job.work, false, "map3d town wall")
			__jobs.append(job)
			return true
	return false


## Lay the next surface of what a worker built; the wall stands with its last.
func __land() -> void:
	var job := __landing.job
	if job.carved and not __close.has(job.code):
		__landing = null  # the camera has left
		return
	var surfaces := job.built.surfaces
	while __landing.laid < surfaces.size() and surfaces[__landing.laid].is_empty():
		__landing.laid += 1
	if __landing.laid < surfaces.size():
		var mesh := __landing.mesh
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surfaces[__landing.laid], [], {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
		mesh.surface_set_material(mesh.get_surface_count() - 1, __drawn()[__landing.laid])
		__landing.laid += 1
		if __landing.laid < surfaces.size():
			return
	var node := MeshInstance3D.new()
	node.mesh = __landing.mesh
	__landing = null
	__settled = false
	node.position = job.works.origin
	add_child(node)
	if not __walls.has(job.code):
		__walls[job.code] = Wall.new()
	var wall := __walls[job.code]
	if job.carved:
		wall.carved = node
	else:
		wall.plain = node
		wall.fires = job.built.fires
	__apply()
	if not job.carved:
		wall_built.emit(job.code)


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
	for code in __walls:
		var wall := __walls[code]
		var shown := __lod_shown and __shown.has(code)
		for node: MeshInstance3D in [wall.plain, wall.carved]:
			if node == null:
				continue
			node.visible = shown and (node == wall.carved or wall.carved == null)
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if __near.has(code) \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
