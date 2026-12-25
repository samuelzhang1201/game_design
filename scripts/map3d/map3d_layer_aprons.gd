@tool
class_name Map3DLayerAprons
extends Node3D
## The aprons at the houses' feet: packed dirt round a village's houses,
## brick paving round a fort's, town's, city's or capital's. Node
## World/Aprons, fed by its sibling Houses layer (Map3DLayerHouses.aprons):
## every settlement Houses shows, with the same houses and mesh boxes, so an
## apron never stands without its house.
##
## Each settlement is ONE MultiMesh of its kind, the same small grid once a
## house (Map3DHouseApron.grid; its cells and margin are map3d_aprons.csv's),
## which the shader lays on the ground; it is built the first time it is shown
## and kept, like the houses' chunks; a settlement not shown is hidden, and
## past map3d_lod_houses_m none is drawn. The LOOK is the two exported
## materials (scenes/map3d/materials/apron_dirt.tres, apron_brick.tres on
## house_apron.gdshader): the layer draws a copy of each with only its lift
## (CSV px scaled to the SubViewport), the camera's px_per_dist, the map's
## ground (Map3DShaderGround), the render priority (Map3DPriority.APRONS,
## under the roads) and the houses' weather set; a kind with no material is not
## drawn (one warning). Never reaches for the session.

## The village apron's look (a kind's material is the export `<kind>_material`).
@export var dirt_material: Material
## The town apron's look.
@export var brick_material: Material

var ctx: Map3DContext
## The camera this part reads (Map3DCameraView), given at bind.
var cam: Map3DCameraView
## The Houses layer whose weather the aprons wear (its surface_mats / weather).
var houses_layer: Map3DLayerHouses
var _mats: Dictionary = {}    # kind -> the drawn copy, null when the kind has no material
var _nodes: Dictionary = {}   # burg code -> MultiMeshInstance3D, null when it has no apron
var _grids: Dictionary = {}   # cells a side -> the grid
var _shown: Dictionary = {}   # burg code -> true, the last show_burgs()
var _of: Variant = null       # the houses dictionary the meshes were built from
var _lod_shown := true


func bind(p_ctx: Map3DContext, p_cam: Map3DCameraView, p_houses: Map3DLayerHouses = null) -> void:
	ctx = p_ctx
	cam = p_cam
	houses_layer = p_houses
	if not cam.camera_moved.is_connected(_on_camera_moved):
		cam.camera_moved.connect(_on_camera_moved)


func _on_camera_moved() -> void:
	for kind: String in _mats:
		_scale(kind)
	var shown := Map3DGeometry.lod_shown(_lod_shown, cam.distance, ctx.repo.bal("map3d_lod_houses_m"),
		ctx.repo.bal("map3d_lod_margin_m"))
	if shown == _lod_shown:
		return
	_lod_shown = shown
	for code: String in _shown:
		if _nodes[code] != null:
			(_nodes[code] as MultiMeshInstance3D).visible = _lod_shown


## Show the aprons of `codes` (the settlements Houses shows), from `houses`
## (burg code -> its rows) and `boxes` (house type -> its mesh's AABB).
func show_burgs(codes: Array, houses: Dictionary, boxes: Dictionary) -> void:
	if ctx == null:
		return
	if not is_same(_of, houses):
		clear()
		_of = houses
	var before := _shown
	_shown = {}
	for code: String in codes:
		if before.erase(code):
			_shown[code] = true
		else:
			show_burg(code, houses, boxes)
	for code: String in before:
		if _nodes.get(code) != null:
			(_nodes[code] as MultiMeshInstance3D).hide()


## Settlement `code`'s apron, hidden until it is shown.
func make_ready(code: String, houses: Dictionary, boxes: Dictionary) -> void:
	if not is_same(_of, houses):
		clear()
		_of = houses
	if not _nodes.has(code):
		_nodes[code] = _build(code, houses.get(code, []), boxes)
		if _nodes[code] != null:
			(_nodes[code] as MultiMeshInstance3D).hide()


## Show settlement `code`'s apron beside those shown.
func show_burg(code: String, houses: Dictionary, boxes: Dictionary) -> void:
	if ctx == null:
		return
	make_ready(code, houses, boxes)
	_shown[code] = true
	if _nodes[code] != null:
		(_nodes[code] as MultiMeshInstance3D).visible = _lod_shown


## Forget every mesh and material copy (a preview switched off, another houses set).
func clear() -> void:
	Map3DPreview.clear_generated(self)
	if houses_layer != null:
		for mat: Variant in _mats.values():
			houses_layer.surface_mats.erase(mat)
	_nodes.clear()
	_shown.clear()
	_mats.clear()
	_of = null


func _build(code: String, rows: Array, boxes: Dictionary) -> MultiMeshInstance3D:
	var group := ctx.repo.burgs[code].group if ctx.repo.burgs.has(code) else "village"
	var kind := Map3DHouseApron.kind_of(group, ctx.repo)
	var node := batch_of(rows, boxes, kind)
	if node == null:
		return null
	node.name = "apron_" + code
	add_child(node)  # no owner: never saved
	return node


## One MultiMesh of `kind`'s aprons under the houses of `rows`, in no tree yet; null when none of
## them wears one, or the kind has no material.
func batch_of(rows: Array, boxes: Dictionary, kind: String) -> MultiMeshInstance3D:
	var mat := material_of(kind)
	if mat == null:
		return null
	var row: Dictionary = ctx.repo.map3d_aprons[kind]
	var buffer := PackedFloat32Array()
	var ground := Rect2()
	for h: Map3DHouse in rows:
		var type := h.type
		if not Map3DHouseApron.wears(type, ctx.repo) or not boxes.has(type):
			continue
		var c := Map3DHouseApron.corners(h, boxes[type], float(row["margin_m"]))
		ground = MapGeometry.bounds(c) if buffer.is_empty() else ground.merge(MapGeometry.bounds(c))
		var t := Map3DHouseApron.place(c)
		var o := buffer.size()
		buffer.resize(o + 12)
		Map3DGeometry.write_transform(buffer, o, t)
	if buffer.is_empty():
		return null
	var cells := int(row["grid_n"])
	if not _grids.has(cells):
		_grids[cells] = Map3DHouseApron.grid(cells)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _grids[cells]
	@warning_ignore("integer_division")  # twelve floats a transform
	mm.instance_count = buffer.size() / 12
	mm.buffer = buffer
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(ground.position.x, -Map3DShaderGround.TALL_M, ground.position.y),
		Vector3(ground.size.x, 2.0 * Map3DShaderGround.TALL_M, ground.size.y))
	node.set_meta("kind", kind)
	return node


## The material `kind` is drawn in: a copy of the export `<kind>_material`
## with the code's few values set; null (warned once) when it has none.
func material_of(kind: String) -> Material:
	if _mats.has(kind):
		return _mats[kind]
	var key := kind + "_material"
	var look: Material = get(key) if key in self else null
	if look == null or not ctx.repo.map3d_aprons.has(kind):
		Map3DWorldLoader.warn_once("aprons:" + kind,
			"map3d aprons: no %s on the Aprons node — the %s aprons are not drawn" % [key, kind])
		_mats[kind] = null
		return null
	var mat := look.duplicate() as Material
	mat.render_priority = Map3DPriority.APRONS
	_mats[kind] = mat
	_scale(kind)
	if mat is ShaderMaterial:
		Map3DShaderGround.give(mat, ctx.terrain, float(ctx.meta.get("sea_y", 0.0)))
	if mat is ShaderMaterial and houses_layer != null:
		for k: String in houses_layer.weather:
			(mat as ShaderMaterial).set_shader_parameter(k, houses_layer.weather[k])
		houses_layer.surface_mats.append(mat)  # Map3DLayerWeather lays each turn on it
	return mat


## `kind`'s lift in SubViewport px and the camera's px_per_dist.
func _scale(kind: String) -> void:
	var mat := _mats.get(kind) as ShaderMaterial
	if mat == null:
		return
	mat.set_shader_parameter("lift_px", float(ctx.repo.map3d_aprons[kind]["lift_px"]) * cam.viewport_px_scale())
	mat.set_shader_parameter("px_per_dist", cam.px_per_dist())


## Test seam: the aprons drawn per kind (the shown, unhidden settlements).
func counts() -> Dictionary:
	var out: Dictionary = {}
	for code: String in _nodes:
		var node := _nodes[code] as MultiMeshInstance3D
		if node != null and node.visible:
			var kind := String(node.get_meta("kind"))
			out[kind] = int(out.get(kind, 0)) + node.multimesh.instance_count
	return out


## Test seam: the shown settlement `code`'s apron node, null when none.
func node_of(code: String) -> MultiMeshInstance3D:
	return _nodes.get(code) as MultiMeshInstance3D
