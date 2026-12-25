class_name Map3DLayerQuays
extends Node3D
## The towns' stone quays (node World/Quays), fed by its sibling Houses layer with the settlements it
## shows: one mesh and one surface a town (Map3DQuays), built in the background (FrameJob), one town
## at a time, and kept; within map3d_wall_detail_m of what the camera looks at with its dressing, farther out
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
var __job: FrameJob


class __Masonry extends FrameLabour:
	var __quays: Array
	var __origin: Vector3
	var __deck_m: float
	var __dressed: bool

	func _init(quays: Array, origin: Vector3, deck_m: float, dressed: bool) -> void:
		__quays = quays
		__origin = origin
		__deck_m = deck_m
		__dressed = dressed

	func work() -> Array: return Map3DQuays.arrays(__quays, __origin, __deck_m, __dressed)


func _exit_tree() -> void:
	if __job != null:
		__job.drop()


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
	if __job != null and __job.pending:
		return
	var next := __next()
	if next == "":
		return
	var code := next.trim_suffix("+")
	var at := ctx.burg_xz(code)
	var origin := Vector3(at.x, 0.0, at.y)
	__job = FrameJob.new(FrameWork.For.NOW,
		__Masonry.new(ctx.quays()[code], origin, ctx.repo.bal("map3d_pier_deck_m"), next != code),
		__stand.bind(next, origin), "map3d quay", true)
	__job.distance = ctx.repo.bal("map3d_house_view_m")  # after the houses behind it
	FrameShare.soon(ctx.share, __job)


## The mesh to build next: the towns close by first, then their dressing, then the far towns.
func __next() -> String:
	var far := ""
	var dressing := ""
	for code in __shown:
		if not __nodes.has(code):
			if __close[code]:
				return code
			far = code if far == "" else far
		elif __close[code] and not __nodes.has(code + "+") and dressing == "":
			dressing = code + "+"
	return dressing if dressing != "" else far


## The town being built stands at once: for tests and a still picture.
func finish() -> void:
	if __job != null:
		__job.finish()


## Stand up mesh `named` of what the thread built, at `origin`.
func __stand(arrays: Array, named: String, origin: Vector3) -> void:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
	var node := MeshInstance3D.new()
	node.name = "quay_" + named
	node.mesh = mesh
	node.material_override = __material()
	node.position = origin
	add_child(node)  # no owner: never saved
	__nodes[named] = node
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
