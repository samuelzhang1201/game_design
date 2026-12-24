class_name Map3DLayerSward
extends Node3D
## What stands on the ground up close (node World/Sward): grass, and corn in its rows, moving in
## the wind. The ground's pictures are flat and cannot show it (Map3DGroundGrain calms them here).
##
## The blades are drawn in levels by distance from the EYE (data/screens/map3d/map3d_sward.csv):
## dense near, wider and fewer beyond, then nothing. A level is a grid of square tiles fixed in
## the world, and every tile is the SAME mesh, one tuft over and over. When a tile is laid,
## Map3DSwardLay works out once where each of its tufts stands, how tall and in what colour, from
## Terrain3D's maps; sward.gdshader reads that back and adds the wind and the weather. So a tuft
## is always the same tuft, a pan only lays the tiles it uncovers, and a zoom passes from level to
## level by blades growing and shrinking.
##
## Nothing is drawn under a theme (its colours are the ground's) or where the tier's ground_grain
## is 0. Presentation only: nothing is saved or read by the kernel. Never the session.

const MATERIAL := preload("res://scenes/map3d/materials/sward.tres")
const ROWS := 40          ## a tile is this many tufts a side
const BLADE_M := 12.0     ## over the ground's highest point in a tile: the tallest corn, and to spare
## The tiles made in one frame, at most, but for what a jump has in sight.
const TILES_A_FRAME := 40
const JUMP_M := 400.0     ## the eye moved this far in a frame: another place
const TO_BAND := 0.2      ## the share of a level's reach its blades shrink over (sward.gdshader's to_band)
const PROBES := 6         ## a tile's ground is read at this many points a side
const REGION_MAP_SIZE := 32  ## Terrain3D's regions a side (its shader's _region_map_size)

var ctx: Map3DContext
## The camera this part reads (Map3DCameraView), given at bind.
var cam: Map3DCameraView
## The graphics tier this part follows (Map3DQualityView); unset at bind: high's.
var qual: Map3DQualityView
var _themes: Map3DLayerThemes
## How the map shows itself (Map3DView's): no grass under a theme.
var mode := Map3DDisplayMode.new()
var _weather: Map3DLayerWeather
var _wind: Map3DLayerWind
var _bare: Map3DSwardBare
var _kinds := PackedVector4Array()
var _grain := -1.0
## The levels drawn, nearest first: {node, mat, mesh, lay: Map3DSwardLay, min_h, side, from, to,
## tiles: Vector2i -> its MeshInstance3D, null where nothing grows; at: the eye's tile, whole: every
## tile laid; new: the tiles to lay this frame}
var _levels: Array[Dictionary] = []
var _eye := Vector3.INF
var _turns := -1
## The weather's `maps()` as the grass last took them.
var _maps := -1


func build(p_ctx: Map3DContext, p_cam: Map3DCameraView, themes: Map3DLayerThemes, weather: Map3DLayerWeather,
		p_qual: Map3DQualityView = null) -> void:
	ctx = p_ctx
	cam = p_cam
	qual = p_qual if p_qual != null else Map3DQualityView.new(p_ctx.repo)
	_themes = themes
	_weather = weather
	_wind = get_node_or_null("../Wind") as Map3DLayerWind
	_grain = -1.0
	_kinds.resize(Map3DGroundGrain.SLOTS)
	for id: int in ctx.repo.map3d_ground_kinds:
		var r: Dictionary = ctx.repo.map3d_ground_kinds[id]
		_kinds[id] = Vector4(float(r["blade_h"]), float(r["cover"]), float(r["corn"]), float(r["dry"]))
	if themes.tint_material() != null:
		_bare = Map3DSwardBare.new(ctx)


## The tiles standing, with something growing on them.
func tile_count() -> int:
	var n := 0
	for level: Dictionary in _levels:
		n += (level["tiles"] as Dictionary).values().filter(func(t: Variant) -> bool: return t != null).size()
	return n


func _process(_delta: float) -> void:
	if _bare == null or cam.camera == null:
		return
	var grain := Map3DQuality.num(qual.q(), "ground_grain", 1.0)
	if grain != _grain:
		_grain = grain
		_themes.apply_quality(qual.q())  # the ground under them
		__make_levels()
	var eye := cam.camera.global_position
	var reach: float = 0.0 if _levels.is_empty() else _levels[-1]["to"]
	var height := eye.y - ctx.height_at(cam.target)
	var on := mode.theme == "" and height < reach
	for level: Dictionary in _levels:
		(level["node"] as Node3D).visible = on
	if not on:
		_eye = Vector3.INF
		return
	var bare_moved := _bare.follow(Vector2(eye.x, eye.z), reach)
	# the first look and a jump lay at once each level that stands in sight; the rest, and a
	# moving view, a few tiles a frame
	var jumped := not _eye.is_finite() or _eye.distance_to(eye) > JUMP_M
	_eye = eye
	var weather := {}
	if _weather != null and _weather.turns() != _turns:
		weather = _weather.ground_uniforms()
		if not weather.is_empty():
			_turns = _weather.turns()
			if _maps == _weather.maps():  # the maps only when they were uploaded again, as on the houses
				weather = {"weather_blend": _weather.blend()}
			_maps = _weather.maps()
	var left := TILES_A_FRAME
	for level: Dictionary in by_need(_levels, height):
		if jumped and in_sight(level["to"], height):
			__lay(level, Vector2(eye.x, eye.z), 1 << 30)
		else:
			left = __lay(level, Vector2(eye.x, eye.z), left)
		var mat: ShaderMaterial = level["mat"]
		if _wind != null:
			mat.set_shader_parameter("wind_time", _wind.live_time() if _wind.wind_on else 0.0)
			mat.set_shader_parameter("wind_dir", _wind.direction())
		for key: String in weather:
			mat.set_shader_parameter(key, weather[key])
		var lay: Map3DSwardLay = level["lay"]
		if bare_moved:  # every tile standing is laid again on the new square
			lay.set_bare(_bare.texture.get_rid())
			level["new"] = []
			for node: Variant in (level["tiles"] as Dictionary).values():
				if node != null:
					(level["new"] as Array).append(__job(node))
		lay.lay(level["new"])
		(level["new"] as Array).clear()


## Whether blades drawn out to `to` metres stand at their full height on level ground under an
## eye `height` metres up.
static func in_sight(to: float, height: float) -> bool:
	return height < to * (1.0 - TO_BAND)


## The levels in the order they are laid: nearest first, but those the eye is still too high for
## last, so a zoom in lays first what it shows first.
static func by_need(levels: Array[Dictionary], height: float) -> Array[Dictionary]:
	var out := levels.filter(func(l: Dictionary) -> bool: return height < float(l["to"]))
	out.append_array(levels.filter(func(l: Dictionary) -> bool: return height >= float(l["to"])))
	return out


## The tier's levels, empty of tiles; the nearest one drawn comes right up to the eye.
func __make_levels() -> void:
	for level: Dictionary in _levels:
		(level["node"] as Node3D).queue_free()
	_levels.clear()
	_eye = Vector3.INF
	_turns = -1
	_maps = -1
	for r: Dictionary in ctx.repo.map3d_sward:
		if _grain <= 0.0 or _grain < float(r["min_grain"]):
			continue
		var mat := MATERIAL.duplicate() as ShaderMaterial
		var gap := float(r["gap_m"])
		var to := float(r["to_m"])
		mat.set_shader_parameter("gap", gap)
		mat.set_shader_parameter("from_m", 0.0 if _levels.is_empty() else float(r["from_m"]))
		mat.set_shader_parameter("to_m", to)
		var min_h := 0.0 if _levels.is_empty() else float(r["min_blade_h"])
		var lay := __lay_for(gap, min_h, wanted(Vector2.ZERO, gap * ROWS, to).size(), float(mat.get_shader_parameter("row_m")))
		for i in lay.textures.size():
			mat.set_shader_parameter("d%d" % i, lay.textures[i])
		mat.set_shader_parameter("cols", Map3DSwardLay.COLS)
		mat.set_shader_parameter("pack_origin", __pack_origin())
		mat.set_shader_parameter("m_per_px", float(ctx.meta.get("m_per_px", 50.0)))
		var mesh := carpet(int(r["blades"]), int(r["segments"]), float(r["half_m"]))
		var node := Node3D.new()
		add_child(node)
		_levels.append({"node": node, "mat": mat, "mesh": mesh, "lay": lay, "min_h": min_h, "side": gap * ROWS,
			"from": 0.0 if _levels.is_empty() else float(r["from_m"]) * 0.8, "to": to, "tiles": {}, "new": []})


## A level's lay: what it reads of the world (Terrain3D's maps, the table, the fields' strips,
## the woods, the bare square) and its own numbers; `slots` tiles at once.
func __lay_for(gap: float, min_h: float, slots: int, row_m: float) -> Map3DSwardLay:
	var data: Object = ctx.terrain.get("data")
	var look := _themes.look
	var ground := _themes.tint_material()
	var params := {"kinds": _kinds, "pack_origin": __pack_origin(), "region_map": data.call("get_region_map"),
		"gap": gap, "min_h": min_h, "row_m": row_m, "sea_y": float(ctx.meta.get("sea_y", 0.0)),
		"region_size": float(ctx.terrain.get("region_size")), "region_map_size": REGION_MAP_SIZE,
		"vertex_spacing": float(ctx.terrain.get("vertex_spacing")), "strip_m": look.strip_m, "strip_shade": look.strip_shade,
		"wood_m_per_texel": __ground_value(ground, "wood_m_per_texel"), "bare_m": Map3DSwardBare.SIDE}
	var maps := {"height": data.call("get_height_maps_rid"), "control": data.call("get_control_maps_rid"),
		"color": data.call("get_color_maps_rid"), "albedo": (ctx.terrain.get("assets") as Object).call("get_albedo_array_rid"),
		"field_edges": __rid_of(__ground_value(ground, "field_edges")),
		"field_marks": __rid_of(__ground_value(ground, "field_marks")), "wood": __rid_of(__ground_value(ground, "wood_map")),
		"bare": _bare.texture.get_rid() if _bare.texture != null else RID()}  # else handed over when it is drawn
	return Map3DSwardLay.new(ROWS, slots, params, maps)


## A uniform of the ground's material (Terrain3D's, patched): its value, else its shader's default.
static func __ground_value(ground: Object, key: String) -> Variant:
	var got: Variant = ground.call("get_shader_param", key)
	return got if got != null else RenderingServer.shader_get_parameter_default(ground.call("get_shader_rid"), key)


static func __rid_of(tex: Variant) -> RID:
	return (tex as Texture2D).get_rid() if tex is Texture2D else RID()


func __pack_origin() -> Vector2:
	var origin: Array = ctx.meta.get("pack_origin", [0.0, 0.0])
	return Vector2(float(origin[0]), float(origin[1]))


## Lay the `level`'s tiles within its reach of `eye` (world XZ), nearest first and `left` new ones
## at most, and take up those out of it; what is left of `left`.
func __lay(level: Dictionary, eye: Vector2, left: int) -> int:
	var side: float = level["side"]
	var at := Vector2i((eye / side).floor())
	if level.get("at") == at and level.get("whole", false):
		return left
	level["at"] = at
	var tiles: Dictionary = level["tiles"]
	var want := wanted(eye, side, level["to"])
	var keep := {}
	for key: Vector2i in want:
		keep[key] = true
	for key: Vector2i in tiles.keys():
		if not keep.has(key):
			if tiles[key] != null:
				(level["lay"] as Map3DSwardLay).give_back(int((tiles[key] as Node).get_meta("slot")))
				(tiles[key] as Node).queue_free()
			tiles.erase(key)
	level["whole"] = true
	for key: Vector2i in want:
		if tiles.has(key):
			continue
		if left <= 0:
			level["whole"] = false
			break
		left -= 1
		tiles[key] = __tile(level, key)
	return left


## The tiles of a grid `side` metres wide that may hold a blade within `to` metres of
## `eye` while it stands anywhere on its own tile, nearest first.
static func wanted(eye: Vector2, side: float, to: float) -> Array[Vector2i]:
	var home := Vector2i((eye / side).floor())
	var n := ceili(to / side)
	var out: Array[Vector2i] = []
	for x in range(-n, n + 1):
		for z in range(-n, n + 1):
			# between two tiles' nearest edges
			if Vector2(maxi(absi(x) - 1, 0), maxi(absi(z) - 1, 0)).length() * side <= to:
				out.append(home + Vector2i(x, z))
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (a - home).length_squared() < (b - home).length_squared())
	return out


## One tile, its box on the ground under it; null where nothing grows.
func __tile(level: Dictionary, key: Vector2i) -> MeshInstance3D:
	var side: float = level["side"]
	var from := Vector2(key) * side
	var data: Object = ctx.terrain.get("data")
	var low := INF
	var high := -INF
	var grows := false
	for a in PROBES:
		for b in PROBES:
			var p := Vector3(from.x + a * side / (PROBES - 1), 0.0, from.y + b * side / (PROBES - 1))
			var h: float = data.call("get_height", p)
			if is_nan(h):
				continue
			low = minf(low, h)
			high = maxf(high, h)
			if not grows:
				var id: Vector3 = data.call("get_texture_id", p)  # (base, overlay, the overlay's share)
				if is_nan(id.x):
					continue
				var kind := _kinds[int(id.x)].lerp(_kinds[int(id.y)], id.z)
				grows = kind.x > maxf(float(level["min_h"]), 0.15) and kind.y > 0.02
	var slot := (level["lay"] as Map3DSwardLay).take() if grows and high >= float(ctx.meta.get("sea_y", 0.0)) else -1
	if slot < 0:
		return null
	var node := MeshInstance3D.new()
	node.set_meta("slot", slot)
	node.set_instance_shader_parameter("slot", slot)
	node.mesh = level["mesh"]
	node.material_override = level["mat"]
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = Vector3(from.x, low, from.y)
	# the ground may rise and fall a little more between two probes
	var slack := side / (PROBES - 1) * 0.25
	node.custom_aabb = AABB(Vector3(-BLADE_M, -slack, -BLADE_M),
		Vector3(side + BLADE_M * 2.0, high - low + slack * 2.0 + BLADE_M, side + BLADE_M * 2.0))
	# no work for a tile wholly nearer or farther than its level is drawn at
	var half := node.custom_aabb.size.length() * 0.5
	node.visibility_range_begin = maxf(float(level["from"]) - half, 0.0)
	node.visibility_range_end = float(level["to"]) + half
	(level["node"] as Node3D).add_child(node)
	(level["new"] as Array).append(__job(node))
	return node


## What laying the tile `node` takes (Map3DSwardLay.lay).
func __job(node: MeshInstance3D) -> Array:
	return [Vector2(node.position.x, node.position.z), node.position.y, int(node.get_meta("slot")), _bare.at]


## The mesh every tile is: ROWS x ROWS of one tuft, `blades` of `segments` bends, `half` metres
## half a blade's width, in the shader's terms (its VERTEX, NORMAL, UV, UV2 notes). One mesh, not
## an instance a tuft: a card draws a few big meshes far faster than very many tiny ones.
static func carpet(blades: int, segments: int, half: float) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5  # one shape for ever
	var at := PackedVector3Array()
	var across := PackedVector3Array()
	var uv := PackedVector2Array()
	var foot := PackedVector2Array()
	var corners := PackedInt32Array()
	for b in blades:
		var base := at.size()
		var root := Vector2(rng.randf_range(-0.75, 0.75), rng.randf_range(-0.75, 0.75))
		var turn := rng.randf() * TAU
		var lean := Vector2.from_angle(turn + 1.4) * rng.randf_range(0.2, 1.1)
		var high := rng.randf_range(0.6, 1.0)
		for s in segments + 1:
			var u := float(s) / segments
			for edge: float in ([0.0] if s == segments else [-1.0, 1.0]):
				at.append(Vector3(lean.x * u * u, u * high, lean.y * u * u))
				across.append(Vector3(cos(turn), 0.0, sin(turn)))
				uv.append(Vector2(half * edge, u))
				foot.append(root)
		for s in segments:
			var i := base + s * 2
			corners.append_array([i, i + 1, i + 2] if s == segments - 1 else [i, i + 1, i + 2, i + 1, i + 3, i + 2])
	var tuft := at.size()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var all := [PackedVector3Array(), PackedVector3Array(), PackedVector2Array(), PackedVector2Array(), PackedInt32Array()]
	for cell in ROWS * ROWS:
		all[0].append_array(at)
		all[1].append_array(across)
		all[2].append_array(uv)
		@warning_ignore("integer_division")  # its row
		var place := Vector2(cell % ROWS, cell / ROWS) * 2.0
		for f: Vector2 in foot:
			all[3].append(place + f)
		for c: int in corners:
			all[4].append(cell * tuft + c)
	for pair: Array in [[Mesh.ARRAY_VERTEX, 0], [Mesh.ARRAY_NORMAL, 1], [Mesh.ARRAY_TEX_UV, 2], [Mesh.ARRAY_TEX_UV2, 3], [Mesh.ARRAY_INDEX, 4]]:
		arrays[pair[0]] = all[pair[1]]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
