class_name Map3DLayerSward
extends Node3D
## What stands on the ground up close (node World/Sward): grass, and corn in its rows, moving in
## the wind. The ground's pictures are flat and cannot show it (Map3DGroundGrain calms them here).
##
## The blades are drawn in levels by distance from the EYE (data/screens/map3d/map3d_sward.csv):
## dense near, wider and fewer beyond, then nothing. A level is a grid of square tiles fixed in
## the world, and every tile is the SAME MultiMesh, one tuft over and over: sward.gdshader finds
## each tuft's own cell, height and colour, so a tuft is always the same tuft, a pan only places
## the tiles it uncovers, and a zoom passes from level to level by blades growing and shrinking.
##
## Nothing is drawn under a theme (its colours are the ground's) or where the tier's ground_grain
## is 0. Presentation only: nothing is saved or read by the kernel. Never the session.

const MATERIAL := preload("res://scenes/map3d/materials/sward.tres")
const ROWS := 40          ## a tile is this many tufts a side
const BLADE_M := 12.0     ## over the ground's highest point in a tile: the tallest corn, and to spare
## The tiles made in one frame, at most, while the view moves.
const TILES_A_FRAME := 12
const JUMP_M := 400.0     ## the eye moved this far in a frame: another place, laid at once
const PROBES := 6         ## a tile's ground is read at this many points a side

var ctx: Map3DContext
var _themes: Map3DLayerThemes
var _weather: Map3DLayerWeather
var _wind: Map3DLayerWind
var _bare: Map3DSwardBare
var _kinds := PackedVector4Array()
var _grows := PackedByteArray()  # by terrain texture: whether anything stands on it
var _grain := -1.0
## The levels drawn, nearest first: {node, mat, mesh, side, from, to, tiles: Vector2i -> its
## MultiMeshInstance3D, null where nothing grows; at: the eye's tile, whole: every tile laid}
var _levels: Array[Dictionary] = []
var _eye := Vector3.INF
var _turns := -1


func build(p_ctx: Map3DContext, themes: Map3DLayerThemes, weather: Map3DLayerWeather) -> void:
	ctx = p_ctx
	_themes = themes
	_weather = weather
	_wind = get_node_or_null("../Wind") as Map3DLayerWind
	_grain = -1.0
	_kinds.resize(Map3DGroundGrain.SLOTS)
	_grows.resize(Map3DGroundGrain.SLOTS)
	for id: int in ctx.repo.map3d_ground_kinds:
		var r: Dictionary = ctx.repo.map3d_ground_kinds[id]
		_kinds[id] = Vector4(float(r["blade_h"]), float(r["cover"]), float(r["corn"]), float(r["dry"]))
		_grows[id] = int(_kinds[id].x * _kinds[id].y > 0.02)
	if themes.tint_material() != null:
		_bare = Map3DSwardBare.new(ctx)


## The tiles standing, with something growing on them.
func tile_count() -> int:
	var n := 0
	for level: Dictionary in _levels:
		n += (level["tiles"] as Dictionary).values().filter(func(t: Variant) -> bool: return t != null).size()
	return n


func _process(_delta: float) -> void:
	if _bare == null or ctx.camera == null:
		return
	var grain := Map3DQuality.num(ctx.q(), "ground_grain", 1.0)
	if grain != _grain:
		_grain = grain
		_themes.apply_quality(ctx.q())  # the ground under them
		__make_levels()
	var eye := ctx.camera.global_position
	var reach: float = 0.0 if _levels.is_empty() else _levels[-1]["to"]
	var on := _themes.theme() == "" and eye.y - ctx.height_at(ctx.target) < reach
	for level: Dictionary in _levels:
		(level["node"] as Node3D).visible = on
	if not on:
		_eye = Vector3.INF
		return
	var bare_moved := _bare.follow(Vector2(eye.x, eye.z), reach)
	# the first look and a jump are laid whole, a drifting view a few tiles a frame
	var jumped := not _eye.is_finite() or _eye.distance_to(eye) > JUMP_M
	_eye = eye
	var weather := _weather.ground_uniforms() if _weather != null and _weather.turns() != _turns else {}
	if not weather.is_empty():
		_turns = _weather.turns()
	var left := 1 << 30 if jumped else TILES_A_FRAME
	for level: Dictionary in _levels:
		left = __lay(level, Vector2(eye.x, eye.z), left)
		var mat: ShaderMaterial = level["mat"]
		if bare_moved:
			mat.set_shader_parameter("bare_map", _bare.texture)
			mat.set_shader_parameter("bare_at", _bare.at)
		if _wind != null:
			mat.set_shader_parameter("wind_time", _wind.live_time() if _wind.wind_on else 0.0)
			mat.set_shader_parameter("wind_dir", _wind.direction())
		for key: String in weather:
			mat.set_shader_parameter(key, weather[key])


## The tier's levels, empty of tiles; the nearest one drawn comes right up to the eye.
func __make_levels() -> void:
	for level: Dictionary in _levels:
		(level["node"] as Node3D).queue_free()
	_levels.clear()
	_eye = Vector3.INF
	_turns = -1
	for r: Dictionary in ctx.repo.map3d_sward:
		if _grain <= 0.0 or _grain < float(r["min_grain"]):
			continue
		var mat := MATERIAL.duplicate() as ShaderMaterial
		var gap := float(r["gap_m"])
		mat.set_shader_parameter("gap", gap)
		mat.set_shader_parameter("rows", ROWS)
		mat.set_shader_parameter("from_m", 0.0 if _levels.is_empty() else float(r["from_m"]))
		mat.set_shader_parameter("to_m", float(r["to_m"]))
		__dress(mat)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = tuft(int(r["blades"]), int(r["segments"]), float(r["half_m"]))
		mm.instance_count = ROWS * ROWS
		for i in mm.instance_count:
			mm.set_instance_transform(i, Transform3D.IDENTITY)
		var node := Node3D.new()
		add_child(node)
		_levels.append({"node": node, "mat": mat, "mesh": mm, "side": gap * ROWS,
			"from": 0.0 if _levels.is_empty() else float(r["from_m"]) * 0.8, "to": float(r["to_m"]), "tiles": {}})
	if not _levels.is_empty() and _bare.texture != null:
		_bare.at = Vector2.INF  # handed to the new materials on the next frame


## What every level's material reads of the world: Terrain3D's maps, the table, the fields' strips.
func __dress(mat: ShaderMaterial) -> void:
	var data: Object = ctx.terrain.get("data")
	var look := _themes.look
	var ground := _themes.tint_material()
	var origin: Array = ctx.meta.get("pack_origin", [0.0, 0.0])
	var values := {"kinds": _kinds, "bare_m": Map3DSwardBare.SIDE, "sea_y": float(ctx.meta.get("sea_y", 0.0)),
		"pack_origin": Vector2(float(origin[0]), float(origin[1])), "m_per_px": float(ctx.meta.get("m_per_px", 50.0)),
		"_region_size": float(ctx.terrain.get("region_size")), "_region_map": data.call("get_region_map"),
		"_vertex_spacing": float(ctx.terrain.get("vertex_spacing")), "strip_m": look.strip_m, "strip_shade": look.strip_shade}
	for key: String in ["field_edges", "wood_map"]:
		values[key] = ground.call("get_shader_param", key)
	for key: String in values:
		mat.set_shader_parameter(key, values[key])
	# Terrain3D hands its maps over as RIDs, which a ShaderMaterial has no type for
	for pair: Array in [["_height_maps", data.call("get_height_maps_rid")], ["_control_maps", data.call("get_control_maps_rid")],
			["_color_maps", data.call("get_color_maps_rid")],
			["_texture_array_albedo", (ctx.terrain.get("assets") as Object).call("get_albedo_array_rid")]]:
		RenderingServer.material_set_param(mat.get_rid(), pair[0], pair[1])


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
func __tile(level: Dictionary, key: Vector2i) -> MultiMeshInstance3D:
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
				grows = not is_nan(id.x) and ((_grows[int(id.x)] == 1 and id.z < 0.98)
					or (_grows[int(id.y)] == 1 and id.z > 0.02))
	if not grows or high < float(ctx.meta.get("sea_y", 0.0)):
		return null
	var node := MultiMeshInstance3D.new()
	node.multimesh = level["mesh"]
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
	return node


## The tuft every instance is: `blades` of `segments` bends, `half` metres half a blade's width, in
## the shader's terms (its VERTEX, NORMAL, UV, UV2 notes).
static func tuft(blades: int, segments: int, half: float) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5  # one shape for ever
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := 0
	for b in blades:
		var foot := Vector2(rng.randf_range(-0.75, 0.75), rng.randf_range(-0.75, 0.75))
		var turn := rng.randf() * TAU
		var lean := Vector2.from_angle(turn + 1.4) * rng.randf_range(0.2, 1.1)
		var high := rng.randf_range(0.6, 1.0)
		for s in segments + 1:
			var u := float(s) / segments
			for edge: float in ([0.0] if s == segments else [-1.0, 1.0]):
				st.set_uv(Vector2(half * edge, u))
				st.set_uv2(foot)
				st.set_normal(Vector3(cos(turn), 0.0, sin(turn)))
				st.add_vertex(Vector3(lean.x * u * u, u * high, lean.y * u * u))
		for s in segments:
			var i := base + s * 2
			for k: int in ([i, i + 1, i + 2] if s == segments - 1 else [i, i + 1, i + 2, i + 1, i + 3, i + 2]):
				st.add_index(k)
		base += segments * 2 + 1
	return st.commit()
