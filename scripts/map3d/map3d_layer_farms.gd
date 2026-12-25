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
## A farm's buildings are seated and packed once, those round what the camera looks at also while it
## is too far out to draw any: a zoom in finds them ready. Then the batches are filled whose farms
## are others than before. All that is a work of the frame's share (FrameShare); until it is done
## the farms shown before stand.

## The aprons whose dirt the farms' yards wear (World/Aprons); none, no dirt.
@export var aprons: Map3DLayerAprons

## Test seam: farms in place of the build's own.
var farms_override: Dictionary = {}

## How many farms one step seats and packs.
const FARMS_A_STEP := 3
## They are made ready with the camera nearer than this many times map3d_farm_lod_m.
const AHEAD := 4.0

var ctx: Map3DContext
var cam: Map3DCameraView
var houses_layer: Map3DLayerHouses

var __of: Dictionary = {}  ## the farms the packs below were made from
var __at: Dictionary[String, Vector2] = {}  ## each farm's house, world XZ
var __packs: Dictionary[String, Dictionary] = {}  ## farm -> its packs by type (Map3DLayerHouses.packs_of), once made
var __unpacked: Array[String] = []  ## the farms in reach still to pack, the nearest last
var __asked_at := Vector2.INF  ## where the camera looked when __unpacked was listed
var __nodes: Dictionary[String, MultiMeshInstance3D] = {}  ## building type and square -> its batch
var __casters := Map3DShadowCasters.new()
var __casting := true  ## the camera is near enough for any of them to cast
var __dirt: MultiMeshInstance3D
var __shown: Array[String] = []
## The farms in reach being packed and drawn: what the player waits for, after the settlements.
var __making := FrameWork.new(FrameWork.For.NOW, __make_step)
## Those in reach being packed with the camera still too far out to draw any.
var __packing := FrameWork.new(FrameWork.For.AHEAD, __pack_step)
var __uncut := false  ## the farms shown are still to be shared out among the batches
var __unfilled: Dictionary[String, Array] = {}  ## the batches still to fill, and the farms of each
var __built_at := Vector2.INF
var __near := true  ## the camera is near enough for any


func bind(p_ctx: Map3DContext, p_cam: Map3DCameraView, p_houses: Map3DLayerHouses) -> void:
	ctx = p_ctx
	cam = p_cam
	houses_layer = p_houses
	__making.distance = ctx.repo.bal("map3d_farm_view_m")
	if not cam.camera_moved.is_connected(__on_camera_moved):
		cam.camera_moved.connect(__on_camera_moved)


func __on_camera_moved() -> void:
	var near := Map3DGeometry.lod_shown(__near, cam.distance, ctx.repo.bal("map3d_farm_lod_m"), ctx.repo.bal("map3d_farm_lod_margin_m"))
	if near != __near:
		__near = near
		for node: MultiMeshInstance3D in get_children():
			node.visible = __near
		if not __near and __making.pending:  # it begins anew when they are near again
			__making.drop()
			__shown.clear()
			__built_at = Vector2.INF
	if __near:
		refresh(cam.target)


func _process(_delta: float) -> void:
	if ctx == null or Engine.is_editor_hint():
		return
	if __near or not FrameShare.shares(ctx.share) or not houses_layer._built or houses_layer.is_busy() \
			or not houses_layer.may_go_near or cam.distance > ctx.repo.bal("map3d_farm_lod_m") * AHEAD:
		__packing.drop()
		return
	__take()
	if not __asked_at.is_finite() or __asked_at.distance_to(cam.target) >= ctx.repo.bal("map3d_house_rebuild_move_m"):
		__ask(cam.target)
	if not __unpacked.is_empty():
		FrameShare.soon(ctx.share, __packing)


## Every farm in reach packed and drawn at once.
func finish() -> void:
	__making.finish()


## Whether farms to be shown are still being packed or drawn.
func is_drawing() -> bool:
	return __making.pending


func __ask(target: Vector2) -> void:
	__asked_at = target
	__unpacked.assign(__in_reach(target).filter(func(code: String) -> bool: return not __packs.has(code)))
	__unpacked.sort_custom(func(a: String, b: String) -> bool:
		return __at[a].distance_squared_to(target) > __at[b].distance_squared_to(target))


## Seats and packs some of the farms asked for; true when that made the last ready.
func __pack_step() -> bool:
	for i in mini(FARMS_A_STEP, __unpacked.size()):
		var code: String = __unpacked.pop_back()
		__packs[code] = houses_layer.packs_of(__of[code])
	return __unpacked.is_empty()


## One step of drawing the farms shown: some packed, or all of them shared out among the batches, or
## one batch filled, or, last, the dirt laid.
func __make_step() -> bool:
	if not __unpacked.is_empty():
		__pack_step()
		return false
	if __uncut:
		__cut()
		return false
	if not __unfilled.is_empty():
		var key: String = __unfilled.keys()[0]
		__fill(key, __unfilled[key])
		__unfilled.erase(key)
		return false
	__gather_casters()
	__lay_dirt()
	return true


## The farms there are; other ones than before forget all that was made of those.
func __take() -> void:
	var farms := farms_override if not farms_override.is_empty() else ctx.farms()
	if is_same(__of, farms):
		return
	clear()
	__of = farms
	for code: String in farms:
		__at[code] = (farms[code][0] as Map3DHouse).at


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
	var shown := __in_reach(target)
	if shown == __shown:
		return true
	__shown = shown
	__uncut = true
	FrameShare.soon(ctx.share, __making)
	return true


## Forget every farm drawn (other farms, the houses' meshes made anew, a preview switched off).
func clear() -> void:
	for node in get_children():
		remove_child(node)
		node.queue_free()
	__making.drop()
	__packing.drop()
	__uncut = false
	__unfilled.clear()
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


## Shares the farms shown out among the batches, a type and square each. Those left without a farm go;
## those with others than before are to be filled.
func __cut() -> void:
	__uncut = false
	var cell := ctx.repo.bal("map3d_farm_cell_m")
	var of_batch: Dictionary[String, Array] = {}
	for code in __shown:
		var square := Vector2i((__at[code] / cell).floor())
		for type: String in __packs[code]:
			of_batch.get_or_add("farm_%s_%d_%d" % [type, square.x, square.y], [type]).append(code)
	__casters.clear()
	for key: String in __nodes.keys():
		if not of_batch.has(key):
			remove_child(__nodes[key])
			__nodes[key].queue_free()
			__nodes.erase(key)
	__unfilled.clear()
	for key in of_batch:
		if not __nodes.has(key) or __nodes[key].get_meta("farms") != of_batch[key]:
			__unfilled[key] = of_batch[key]


## Fills batch `key` with the houses of `type_and_farms`: the type of house, then the farms.
func __fill(key: String, type_and_farms: Array) -> void:
	var type: String = type_and_farms[0]
	var batch := Map3DHousePack.new(type)
	for code: String in type_and_farms.slice(1):
		batch.append(__packs[code][type])
	if not __nodes.has(key):
		__nodes[key] = Map3DHouseMaterials.multimesh_instance(key, houses_layer.mesh_of(type), __casting)
		__nodes[key].visible = __near
		add_child(__nodes[key])
	var node := __nodes[key]
	node.multimesh.instance_count = batch.size()
	node.multimesh.buffer = batch.buffer
	var mesh_box: AABB = houses_layer.boxes()[type]
	node.set_meta("farms", type_and_farms)
	node.set_meta("box", batch.box(mesh_box))
	node.set_meta("tall_m", batch.tall(mesh_box))


func __gather_casters() -> void:
	__casters.clear()
	for key in __nodes:
		__casters.add(__nodes[key], __nodes[key].get_meta("box"), __nodes[key].get_meta("tall_m"))
	__cast()


func __lay_dirt() -> void:
	if __dirt != null:
		remove_child(__dirt)
		__dirt.queue_free()
		__dirt = null
	if aprons == null or __shown.is_empty():
		return
	var rows: Array = []
	for code in __shown:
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
		if not __packs.has(code):
			continue
		var packs: Dictionary[String, Map3DHousePack] = __packs[code]
		for type in packs:
			out.get_or_add(type, []).append_array(packs[type].transforms)
	return out
