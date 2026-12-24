class_name Map3DSwardLay
extends RefCounted
## What each tuft of one level of the blades is (Map3DLayerSward), worked out once, when its tile
## is laid: sward_lay.glsl reads Terrain3D's maps and the ground's masks for every tuft of the
## tile and writes four texels, which sward.gdshader's vertices read back. A vertex shader runs
## for every vertex of every tuft and twice a frame (depth, then colour), so the thirty-odd lookups
## that say what a tuft is were paid some forty times a frame there, most of them to learn that
## nothing grows; here they are paid once in the tile's life.
##
## A level holds one slot for each tile it can show at once, in four textures ROWS x ROWS texels a
## slot. The work runs on the main rendering device; where there is none (a headless run), or
## a map it reads is missing, nothing is laid and nothing grows.

const SHADER := preload("res://scripts/map3d/sward_lay.glsl")
const COLS := 16  ## slots a row in the textures
const FORMATS := [RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
	RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, RenderingDevice.DATA_FORMAT_R16G16_SFLOAT]
## The maps it reads, by binding from 4.
const MAPS := ["height", "control", "color", "albedo", "field_edges", "field_marks", "wood", "bare"]
const BLEND := ["albedo", "wood", "bare"]  ## read between texels (the rest by texel)
const COLOURS := ["color", "albedo"]  ## read through their sRGB view where they have one
const PARAM_FLOATS := ["gap", "min_h", "row_m", "sea_y", "region_size", "region_map_size", "vertex_spacing",
	"strip_m", "strip_shade", "wood_m_per_texel", "bare_m", "rows", "cols", "linear_color", "linear_albedo"]
const PARAM_INTS := ["region_map_size", "rows", "cols", "linear_color", "linear_albedo"]

## A tile to lay.
class Tile:
	var corner := Vector2.ZERO  ## world XZ
	var base_y := 0.0
	var slot := 0  ## in the textures
	var bare_at := Vector2.ZERO  ## the bare square's corner


## The four textures, for the level's material (d0..d3).
var textures: Array[Texture2DRD] = []
var _rd: RenderingDevice
var _rows := 0
var _free: Array[int] = []
var _maps: Dictionary = {}  # MAPS name -> the rendering server's texture RID
var _own: Array[RID] = []  # what this made on the device
var _shader := RID()
var _pipeline := RID()
var _params := RID()
var _nearest := RID()
var _linear := RID()


## `slots` tiles at once, `rows` tufts a side; `params` the level's numbers by PARAM_FLOATS
## (and "kinds": the table by texture id, "pack_origin", "region_map"), `maps` its textures by MAPS.
func _init(rows: int, slots: int, params: Dictionary, maps: Dictionary) -> void:
	_rd = RenderingServer.get_rendering_device()
	_rows = rows
	_maps = maps.duplicate()
	for i in slots:
		_free.append(slots - 1 - i)
	for f: int in FORMATS:
		textures.append(Texture2DRD.new())
	# a map not built (no bake beside it, a test's fixture) has nothing to read: nothing grows
	var missing := MAPS.filter(func(m: String) -> bool: return m != "bare" and not (_maps.get(m, RID()) as RID).is_valid())
	if _rd != null and missing.is_empty():
		__make(Vector2i(COLS, ceili(float(slots) / COLS)) * rows, params)


func ok() -> bool:
	return _pipeline.is_valid()


## A slot for a new tile, -1 when all are taken.
func take() -> int:
	return -1 if _free.is_empty() else _free.pop_back()


func give_back(slot: int) -> void:
	if slot >= 0:
		_free.append(slot)


## The bare square is another now: tiles laid from here on read `map`.
func set_bare(map: RID) -> void:
	_maps["bare"] = map


## Lay `tiles`, before the frame that draws them.
func lay(tiles: Array[Tile]) -> void:
	if not ok() or tiles.is_empty() or not (_maps["bare"] as RID).is_valid():
		return
	var uniforms: Array[RDUniform] = []
	for i in FORMATS.size():
		uniforms.append(__uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, i, [textures[i].texture_rd_rid]))
	for i in MAPS.size():
		var name: String = MAPS[i]
		uniforms.append(__uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 4 + i,
			[_linear if name in BLEND else _nearest, __view(name)]))
	uniforms.append(__uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 4 + MAPS.size(), [_params]))
	var set := UniformSetCacheRD.get_cache(_shader, 0, uniforms)
	var groups := ceili(_rows / 8.0)
	var push := PackedByteArray()
	push.resize(32)
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	_rd.compute_list_bind_uniform_set(list, set, 0)
	for tile in tiles:
		push.encode_float(0, tile.corner.x)
		push.encode_float(4, tile.corner.y)
		push.encode_float(8, tile.base_y)
		push.encode_s32(12, tile.slot)
		push.encode_float(16, tile.bare_at.x)
		push.encode_float(20, tile.bare_at.y)
		_rd.compute_list_set_push_constant(list, push, push.size())
		_rd.compute_list_dispatch(list, groups, groups, 1)
	_rd.compute_list_end()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		for tex: Texture2DRD in textures:
			tex.texture_rd_rid = RID()
		for rid: RID in _own:
			_rd.free_rid(rid)  # the pipeline goes with its shader


func __make(side: Vector2i, params: Dictionary) -> void:
	_shader = _rd.shader_create_from_spirv(SHADER.get_spirv())
	_pipeline = _rd.compute_pipeline_create(_shader)
	for i in FORMATS.size():
		var fmt := RDTextureFormat.new()
		fmt.format = FORMATS[i]
		fmt.width = side.x
		fmt.height = side.y
		fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
		var rid := _rd.texture_create(fmt, RDTextureView.new())
		_own.append(rid)
		textures[i].texture_rd_rid = rid
	var state := RDSamplerState.new()
	_nearest = _rd.sampler_create(state)
	state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.mip_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.max_lod = 32.0
	_linear = _rd.sampler_create(state)
	var values := params.duplicate()
	values["rows"] = _rows
	values["cols"] = COLS
	for name: String in COLOURS:
		values["linear_" + name] = 1 if RenderingServer.texture_get_rd_texture(_maps[name], true).is_valid() else 0
	var bytes := PackedByteArray()
	bytes.resize(32 * 16 + 8 + PARAM_FLOATS.size() * 4 + 1024 * 4)
	var kinds: PackedVector4Array = params["kinds"]
	for i in mini(kinds.size(), 32):
		for k in 4:
			bytes.encode_float((i * 4 + k) * 4, kinds[i][k])
	var at := 32 * 16
	var origin: Vector2 = params["pack_origin"]
	bytes.encode_float(at, origin.x)
	bytes.encode_float(at + 4, origin.y)
	at += 8
	for key: String in PARAM_FLOATS:
		if key in PARAM_INTS:
			bytes.encode_s32(at, int(values[key]))
		else:
			bytes.encode_float(at, float(values[key]))
		at += 4
	var region: PackedInt32Array = params["region_map"]
	for i in mini(region.size(), 1024):
		bytes.encode_s32(at + i * 4, region[i])
	_params = _rd.storage_buffer_create(bytes.size(), bytes)
	_own.append_array([_params, _nearest, _linear, _shader])


## The device's view of the map `name`: a colour through its sRGB view, so it reads linear.
func __view(name: String) -> RID:
	var srgb := name in COLOURS and RenderingServer.texture_get_rd_texture(_maps[name], true).is_valid()
	return RenderingServer.texture_get_rd_texture(_maps[name], srgb)


static func __uniform(type: int, binding: int, ids: Array) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = type
	u.binding = binding
	for id: RID in ids:
		u.add_id(id)
	return u
