@tool
class_name Map3DLayerFarms
extends Node3D
## The farmsteads of the manors with no settlement (node World/Farms): a house and its barn or
## byre in the open country, as the bake laid them (Map3DContext.farms). They are the Houses
## layer's own meshes, seats, tints and materials, so the weather and the night's windows come
## with them, and they stand outside its budget.
##
## Only those within map3d_farm_view_m of what the camera looks at are drawn, and none with the
## camera farther than map3d_farm_lod_m from it: a MultiMesh per building type for the farms of each
## square of map3d_farm_cell_m, so that what stands off the screen is not drawn, and one of dirt
## aprons under them all. They are cut again once the camera has moved map3d_house_rebuild_move_m.
##
## A farm's buildings are seated and packed once, a few farms in each frame, those round what the
## camera looks at also while it is too far out to draw any: a zoom in finds them ready.

## The aprons whose dirt the farms' yards wear (World/Aprons); none, no dirt.
@export var aprons: Map3DLayerAprons

## Test seam: farms in place of the build's own.
var farms_override: Dictionary = {}

## How long of each frame seats and packs farms, in microseconds.
const PACK_USEC := 1000
## They are made ready with the camera nearer than this many times map3d_farm_lod_m.
const AHEAD := 4.0

var ctx: Map3DContext
var cam: Map3DCameraView
var houses_layer: Map3DLayerHouses

var __of: Dictionary = {}  ## the farms the packs below were made from
var __at: Dictionary[String, Vector2] = {}  ## each farm's house, world XZ
var __packs: Dictionary[String, Dictionary] = {}  ## farm -> {type: Map3DHouses.pack}, once made
var __unpacked: Array[String] = []  ## the farms in reach still to pack, the nearest last
var __asked_at := Vector2.INF  ## where the camera looked when __unpacked was listed
var __nodes: Dictionary[String, MultiMeshInstance3D] = {}  ## building type and square -> its batch
var __casters := Map3DShadowCasters.new()
var __casting := true  ## the camera is near enough for any of them to cast
var __dirt: MultiMeshInstance3D
var __shown: Array[String] = []
var __built_at := Vector2.INF
var __near := true  ## the camera is near enough for any


func bind(p_ctx: Map3DContext, p_cam: Map3DCameraView, p_houses: Map3DLayerHouses) -> void:
	ctx = p_ctx
	cam = p_cam
	houses_layer = p_houses
	if not cam.camera_moved.is_connected(__on_camera_moved):
		cam.camera_moved.connect(__on_camera_moved)


func __on_camera_moved() -> void:
	__near = Map3DGeometry.lod_shown(__near, cam.distance, ctx.repo.bal("map3d_farm_lod_m"), ctx.repo.bal("map3d_farm_lod_margin_m"))
	for node: MultiMeshInstance3D in get_children():
		node.visible = __near
	if __near:
		refresh(cam.target)


func _process(_delta: float) -> void:
	if ctx == null or Engine.is_editor_hint() or not houses_layer._built:
		return
	if not __near:
		if not houses_layer.may_go_near or cam.distance > ctx.repo.bal("map3d_farm_lod_m") * AHEAD:
			return
		__take()
		if not __asked_at.is_finite() or __asked_at.distance_to(cam.target) >= ctx.repo.bal("map3d_house_rebuild_move_m"):
			__ask(cam.target)
	if __pack(PACK_USEC) and __near:
		__draw()


## Test seam: every farm in reach packed and drawn at once.
func finish() -> void:
	if __pack(PACK_USEC * 1000000):
		__draw()


func __ask(target: Vector2) -> void:
	__asked_at = target
	__unpacked.assign(__in_reach(target).filter(func(code: String) -> bool: return not __packs.has(code)))
	__unpacked.sort_custom(func(a: String, b: String) -> bool:
		return __at[a].distance_squared_to(target) > __at[b].distance_squared_to(target))


## Seats and packs the farms asked for, for `usec` microseconds; true when that made the last ready.
func __pack(usec: int) -> bool:
	if __unpacked.is_empty():
		return false
	var until := Time.get_ticks_usec() + usec
	while not __unpacked.is_empty() and Time.get_ticks_usec() < until:
		var code: String = __unpacked.pop_back()
		__packs[code] = __packed(code)
	return __unpacked.is_empty()


## The farms there are; other ones than before forget all that was made of those.
func __take() -> void:
	var farms := farms_override if not farms_override.is_empty() else ctx.farms()
	if is_same(__of, farms):
		return
	clear()
	__of = farms
	for code: String in farms:
		__at[code] = farms[code][0]["at"]


func __in_reach(target: Vector2) -> Array[String]:
	var reach := ctx.repo.bal("map3d_farm_view_m")
	var out: Array[String] = []
	for code in __at:
		if __at[code].distance_squared_to(target) <= reach * reach:
			out.append(code)
	return out


## Draw the farms round `target` (world XZ); true when they were cut again.
func refresh(target: Vector2) -> bool:
	if not houses_layer._built:
		houses_layer.build()  # their meshes are the farms' too
	__take()
	__cast()
	if __built_at.is_finite() and __built_at.distance_to(target) < ctx.repo.bal("map3d_house_rebuild_move_m"):
		return false
	__built_at = target
	__ask(target)
	if Engine.is_editor_hint():
		__pack(PACK_USEC * 1000000)  # the preview has no frames to wait for
	var shown := __in_reach(target)
	if shown == __shown:
		return true
	__shown = shown
	__draw()
	return true


## Forget every farm drawn (other farms, the houses' meshes made anew, a preview switched off).
func clear() -> void:
	for node in get_children():
		remove_child(node)
		node.queue_free()
	__nodes.clear()
	__casters.clear()
	__dirt = null
	__at.clear()
	__packs.clear()
	__unpacked.clear()
	__asked_at = Vector2.INF
	__shown.clear()
	__built_at = Vector2.INF
	__of = {}


func __draw() -> void:
	var cell := ctx.repo.bal("map3d_farm_cell_m")
	var batches: Dictionary[String, Dictionary] = {}  # type and square -> {type, buf, xf}
	for code in __shown:
		if not __packs.has(code):
			continue  # it comes with the next that are ready
		var square := Vector2i((__at[code] / cell).floor())
		var packs := __packs[code]
		for type: String in packs:
			var key := "farm_%s_%d_%d" % [type, square.x, square.y]
			if not batches.has(key):
				batches[key] = {"type": type, "buf": PackedFloat32Array(), "xf": []}
			batches[key]["buf"].append_array(packs[type]["buf"])
			batches[key]["xf"].append_array(packs[type]["xf"])
	for key: String in __nodes.keys():
		if not batches.has(key):
			remove_child(__nodes[key])
			__nodes[key].queue_free()
			__nodes.erase(key)
	__casters.clear()
	for key in batches:
		var type: String = batches[key]["type"]
		var xforms: Array = batches[key]["xf"]
		if not __nodes.has(key):
			__nodes[key] = Map3DHouseMaterials.multimesh_instance(key, houses_layer.mesh_of(type), __casting)
			__nodes[key].visible = __near
			add_child(__nodes[key])
		__nodes[key].multimesh.instance_count = xforms.size()
		__nodes[key].multimesh.buffer = batches[key]["buf"]
		var mesh_box: AABB = houses_layer.boxes()[type]
		__casters.add(__nodes[key], Map3DHouses.box_of(xforms, mesh_box), Map3DHouses.tall_of(xforms, mesh_box))
	__cast()
	__lay_dirt()


## Farm `code`'s buildings of each type that has a mesh, seated and packed.
func __packed(code: String) -> Dictionary:
	var of_type: Dictionary = {}
	for h: Dictionary in __of[code]:
		if houses_layer.mesh_of(h["type"]) != null:
			of_type.get_or_add(h["type"], []).append(h)
	for type: String in of_type:
		of_type[type] = houses_layer.packed(of_type[type], type)
	return of_type


func __lay_dirt() -> void:
	if __dirt != null:
		remove_child(__dirt)
		__dirt.queue_free()
		__dirt = null
	if aprons == null or __shown.is_empty():
		return
	var rows: Array = []
	for code in __shown:
		if __packs.has(code):
			rows.append_array(__of[code])
	if rows.is_empty():
		return
	__dirt = aprons.batch_of(rows, houses_layer.boxes(), "dirt")
	if __dirt != null:
		__dirt.name = "farm_dirt"
		__dirt.visible = __near
		add_child(__dirt)


## The farms throw shadows while the houses do (map3d_house_shadow_view_m), each batch while it is
## high enough on the screen.
func __cast() -> void:
	var on := cam.distance <= ctx.repo.bal("map3d_house_shadow_view_m")
	if on != __casting:
		__casting = on
		for key in __nodes:
			__nodes[key].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		__casters.forget()
	if on:
		__casters.step(cam)


## Test seam: the farms drawn now, by code.
func shown() -> Array[String]:
	return __shown if __near else ([] as Array[String])


## Test seam: where each building of the farms drawn stands, {type: [Transform3D]}.
func transforms() -> Dictionary:
	var out: Dictionary = {}
	for code in __shown:
		var packs: Dictionary = __packs.get(code, {})
		for type: String in packs:
			out.get_or_add(type, []).append_array(packs[type]["xf"])
	return out
