class_name Map3DLayerWalls
extends Node3D
## The walled settlements' walls, gates and towers (node World/Walls), fed by its sibling Houses
## layer with the settlements it shows. The line is read off the ground here (Map3DTownWall), the
## mesh built in the background (Map3DWallMasonry, a FrameJob) and laid a surface at a time, the
## nearest settlement first: plain, and with all its carving for one within map3d_wall_detail_m of
## what the camera looks at. Reading and laying are works of the frame's share (FrameShare). The
## plain ones are kept, the carved ones dropped again when the camera leaves. The look is the three
## exported materials (scenes/map3d/materials/town_wall*.tres, all on town_wall.gdshader). Never
## reaches for the session.
##
## A town the crown walls (GameState.town_walls) has the line the bake planned for it (Map3DContext.
## wall_line), as far as its work has come (Map3DTownWall.STAGES): each stage is built like any wall and
## takes the place of the one before once it is laid.

## A settlement's wall stands; its fires are fires_of(code).
signal wall_built(code: String)

@export var stone: ShaderMaterial
@export var slate: ShaderMaterial
@export var ashlar: ShaderMaterial

## Walls built at once.
const WORKERS := 3

var ctx: Map3DContext
## The game whose towns the crown walls (Map3DGameView), given at bind.
var game: Map3DGameView
## The Houses layer whose weather the walls wear (its surface_mats / weather).
var houses_layer: Map3DLayerHouses

var __walls: Dictionary[String, Wall] = {}
var __shown: Array[String] = []  ## the settlements shown, the nearest first
var __near: Dictionary[String, bool] = {}  ## those that cast a shadow
var __close: Dictionary[String, bool] = {}  ## those that wear their carving
var __of: Dictionary = {}  ## the houses the walls were made from
var __lod_shown := true
var __mats: Array[ShaderMaterial] = []  ## the drawn copies, by Map3DWallMasonry's surfaces
var __jobs: Array[Job] = []  ## those being built
var __landings: Array[Landing] = []  ## those built, on their way to the graphics card
var __crowned: Dictionary[String, int] = {}  ## the towns the crown walls -> the stage each has reached
var __settled := false  ## every wall asked for stands or is on its way
## What the player waits for, after the houses: the next wall read off the ground and sent to be
## built; and the next surface of a built one laid.
var __starting := FrameWork.new(FrameWork.For.NOW, __start_step)
var __laying := FrameWork.new(FrameWork.For.NOW, __lay_step, true)


## One settlement's masonry: null nodes until they are built.
class Wall:
	var bare := false  ## the settlement has no wall
	var stage := Map3DTownWall.STAGES  ## how far the plain one is up; the carved one never stands behind it
	var plain: MeshInstance3D
	var carved: MeshInstance3D
	var fires: Array[Map3DTownFires.Fire] = []


class Job:
	var code := ""
	var carved := false
	var stage := Map3DTownWall.STAGES
	var origin := Vector3.ZERO
	var building: FrameJob  ## null once it is taken or dropped: it holds the job as well


class Landing:
	var job: Job
	var built: Map3DWallMasonry.Built
	var mesh := ArrayMesh.new()
	var laid := 0  ## how many of its surfaces are on the mesh

	func _init(p_job: Job, p_built: Map3DWallMasonry.Built) -> void:
		job = p_job
		built = p_built


class __Masonry extends FrameLabour:
	var __works: Map3DTownWall.Works
	var __carved: bool

	func _init(works: Map3DTownWall.Works, carved: bool) -> void:
		__works = works
		__carved = carved

	func work() -> Map3DWallMasonry.Built: return Map3DWallMasonry.build(__works, __carved)


func _exit_tree() -> void:
	__starting.drop()
	__laying.drop()
	for job in __jobs:
		job.building.drop()
		job.building = null
	__jobs.clear()
	__landings.clear()


func bind(p_ctx: Map3DContext, p_game: Map3DGameView, p_houses: Map3DLayerHouses) -> void:
	ctx = p_ctx
	game = p_game
	houses_layer = p_houses
	for work: FrameWork in [__starting, __laying]:
		work.distance = ctx.repo.bal("map3d_house_view_m")


## Show the walls of `codes` from `houses` (burg code -> its rows), the nearest to `eye` (world
## XZ) first; those in `near` cast shadows.
func show_burgs(codes: Array, near: Array, houses: Dictionary, eye: Vector2) -> void:
	if not is_same(__of, houses):
		clear()
		__of = houses
	__settled = false
	__starting.from_next = true  # the frame that finds a new place has much else to do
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
	__crowned = {}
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


## The line the crown's masons follow round `code`, as rows of the bake; [] where the crown walls none.
func crown_line(code: String) -> Array: return ctx.wall_line(code) if __crowned.has(code) else []


## Every wall asked for, built at once (tests, a still picture).
func finish() -> void:
	__follow()
	while __next() or not __jobs.is_empty() or not __landings.is_empty():
		if not __jobs.is_empty():
			__jobs[0].building.finish()
		while not __landings.is_empty():
			__lay_step()


func _process(_delta: float) -> void:
	if ctx == null:
		return
	__follow()
	if not __settled and __jobs.size() < WORKERS and not (houses_layer != null and houses_layer.is_busy()):
		FrameShare.soon(ctx.share, __starting)
	else:
		__starting.drop()


## Takes up what the crown's towns have come to since: a stage more, or another campaign's walls.
func __follow() -> void:
	if game == null:
		return
	var now: Dictionary[String, int] = game.per_revision(&"town_walls", __stages)
	if is_same(now, __crowned):
		return
	for code: String in __crowned.keys() + now.keys():
		if __crowned.get(code, 0) == now.get(code, 0):
			continue
		__settled = false
		if __walls.has(code) and __walls[code].bare:
			__walls.erase(code)
		elif not now.has(code):
			__raze(code)
	__crowned = now


func __stages() -> Dictionary[String, int]:
	var out: Dictionary[String, int] = {}
	var state := game.state()
	if state != null:
		for code in state.town_walls:
			var wall := state.town_walls[code]
			out[code] = Map3DTownWall.stage_of(wall.done, wall.days)
	return out


## The stage `code`'s wall is to stand at.
func __due(code: String) -> int: return __crowned.get(code, Map3DTownWall.STAGES)


func __raze(code: String) -> void:
	var wall: Wall = __walls.get(code)
	if wall == null:
		return
	for node: MeshInstance3D in [wall.plain, wall.carved]:
		if node != null:
			node.queue_free()
	__walls.erase(code)


## One wall, and no other in this frame: reading its line off the ground takes a millisecond or more.
func __start_step() -> bool:
	__starting.from_next = false
	__settled = not __next()
	return true


## A wall is built: its surfaces wait to be laid.
func __on_built(built: Map3DWallMasonry.Built, job: Job) -> void:
	__jobs.erase(job)
	job.building = null
	__landings.append(Landing.new(job, built))
	FrameShare.soon(ctx.share, __laying)


## Start on the nearest settlement that lacks a wall, then on the nearest that lacks its carving;
## false when there is none.
func __next() -> bool:
	var in_hand := __jobs + __landings.map(func(l: Landing) -> Job: return l.job)
	for carved: bool in [false, true]:
		for code in __shown:
			if carved and not __close.has(code):
				continue
			var wall: Wall = __walls.get(code)
			var stage := __due(code)
			if carved and wall != null and wall.stage != stage:
				continue  # the plain one of that stage comes first
			if wall != null and wall.stage == stage and (wall.bare or (wall.carved if carved else wall.plain) != null):
				continue
			if in_hand.any(func(j: Job) -> bool: return j.code == code and j.carved == carved and j.stage == stage):
				continue
			var job := Job.new()
			job.code = code
			job.carved = carved
			job.stage = stage
			var works := Map3DTownWall.works(crown_line(code) if __crowned.has(code) else __of.get(code, []), ctx.repo.map3d_houses[Map3DTownWall.CURTAIN].footprint_m, ctx.height_at)
			works = Map3DTownWall.in_building(works, stage)
			if works.runs.is_empty():
				__walls[code] = Wall.new()
				__walls[code].bare = true
				__walls[code].stage = stage
				continue
			job.origin = works.origin
			job.building = FrameJob.new(FrameWork.For.NOW, __Masonry.new(works, carved), __on_built.bind(job), "map3d town wall")
			job.building.distance = __laying.distance
			__jobs.append(job)
			FrameShare.soon(ctx.share, job.building)
			return true
	return false


## Lays the next surface of the first wall built; the wall stands with its last. True when no other waits.
func __lay_step() -> bool:
	if __landings.is_empty():
		return true
	var landing: Landing = __landings[0]
	var job := landing.job
	if job.carved and not __close.has(job.code) or job.stage != __due(job.code):
		__landings.pop_front()  # the camera has left, or the masons have gone on
		return __landings.is_empty()
	var surfaces := landing.built.surfaces
	while landing.laid < surfaces.size() and surfaces[landing.laid].is_empty():
		landing.laid += 1
	if landing.laid < surfaces.size():
		var mesh := landing.mesh
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surfaces[landing.laid], [], {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
		mesh.surface_set_material(mesh.get_surface_count() - 1, __drawn()[landing.laid])
		landing.laid += 1
		if landing.laid < surfaces.size():
			return false
	__landings.pop_front()
	__settled = false
	__stand(landing)
	return __landings.is_empty()


func __stand(landing: Landing) -> void:
	var job := landing.job
	var node := MeshInstance3D.new()
	node.mesh = landing.mesh
	node.position = job.origin
	add_child(node)
	if not __walls.has(job.code):
		__walls[job.code] = Wall.new()
	var wall := __walls[job.code]
	wall.stage = job.stage
	if job.carved:
		wall.carved = node
	else:
		for old: MeshInstance3D in [wall.plain, wall.carved]:
			if old != null:
				old.queue_free()
		wall.carved = null
		wall.plain = node
		wall.fires = landing.built.fires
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
