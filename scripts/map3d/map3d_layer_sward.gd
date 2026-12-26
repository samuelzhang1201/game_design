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
## The tiles made in one frame, at most, but for those a jump has in view.
const TILES_A_FRAME := 40
const JUMP_M := 400.0     ## the eye moved this far in a frame: another place
const TO_BAND := 0.2      ## the share of a level's reach its blades shrink over (sward.gdshader's to_band)
const PROBES := 6         ## a tile's ground is read at this many points a side, at most
## The ground of a tile not read yet: how far it may lie over or under its middle, and over or under
## its middle and corners, as shares of its side.
const STEEP := 1.0
const ROUGH := 0.2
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
var _levels: Array[Level] = []  ## nearest first
var _eye := Vector3.INF
var _turns := -1
## The weather's `maps()` as the grass last took them.
var _maps := -1


## One level of the blades by distance.
class Level:
	var node: Node3D
	var mat: ShaderMaterial
	var mesh: ArrayMesh  ## every tile's
	var lay: Map3DSwardLay
	var min_h := 0.0  ## no blade lower than this
	var side := 0.0  ## a tile's, metres
	var from := 0.0  ## metres from the eye
	var to := 0.0
	var probes := PROBES  ## a side; no closer together than the ground's own points
	var round_eye: Array[Vector2i] = []  ## `wanted` of an eye on the tile (0, 0)
	var tiles: Dictionary[Vector2i, MeshInstance3D] = {}  ## null where nothing grows
	var spare: Array[MeshInstance3D] = []  ## taken up, hidden, to be laid again: each keeps its slot
	var eye := Vector2i.ZERO  ## the tile the eye was over when they were laid
	var whole := false  ## every tile in reach of it is laid
	var fresh: Array[Map3DSwardLay.Tile] = []  ## to lay this frame


func build(p_ctx: Map3DContext, p_cam: Map3DCameraView, themes: Map3DLayerThemes, weather: Map3DLayerWeather,
		p_qual: Map3DQualityView = null, fires: Map3DLayerFires = null) -> void:
	ctx = p_ctx
	cam = p_cam
	qual = p_qual if p_qual != null else Map3DQualityView.new(p_ctx.repo)
	_themes = themes
	_weather = weather
	_wind = get_node_or_null("../Wind") as Map3DLayerWind
	_grain = -1.0
	_kinds.resize(Map3DGroundGrain.SLOTS)
	for id: int in ctx.repo.map3d_ground_kinds:
		var ground := ctx.repo.map3d_ground_kinds[id]
		_kinds[id] = Vector4(ground.blade_h, ground.cover, ground.corn, ground.dry)
	if themes.tint_material() != null:
		_bare = Map3DSwardBare.new(ctx)
		if fires != null:
			if not fires.opened.is_connected(__on_fires_opened):
				fires.opened.connect(__on_fires_opened)
			__on_fires_opened(fires.open_fires())


## A fire on open ground burns on trodden ground: no blade stands round it, so that its wood and
## its flame are seen over the grass.
func __on_fires_opened(fires: Array[Map3DTownFires.Fire]) -> void:
	_bare.add(trodden(fires, ctx.repo.bal("map3d_sward_fire_m"), ctx.repo.bal("map3d_sward_great_fire_m")))


## The bare ground round `fires` as Map3DSwardBare files it: (x, z, half width), `small_m` round a
## fire and `great_m` round a great one.
static func trodden(fires: Array[Map3DTownFires.Fire], small_m: float, great_m: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for fire in fires:
		out.append(Vector3(fire.at.x, fire.at.z, great_m if fire.great else small_m))
	return out


## The tiles standing, with something growing on them.
func tile_count() -> int:
	var n := 0
	for level in _levels:
		for tile: MeshInstance3D in level.tiles.values():
			n += int(tile != null)
	return n


func _process(_delta: float) -> void:
	if _bare == null or cam.camera == null:
		return
	var grain := qual.q().ground_grain
	if grain != _grain:
		_grain = grain
		_themes.apply_quality(qual.q())  # the ground under them
		__make_levels()
	var eye := cam.camera.global_position
	var reach := 0.0 if _levels.is_empty() else _levels[-1].to
	var height := eye.y - ctx.height_at(cam.target)
	var on := mode.theme == "" and height < reach
	for level in _levels:
		level.node.visible = on
	if not on:
		_eye = Vector3.INF
		return
	var bare_moved := _bare.follow(Vector2(eye.x, eye.z), reach)
	# the first look and a jump lay at once the tiles in view, and those alone; the rest, and a
	# moving view, a few tiles a frame
	var jumped := not _eye.is_finite() or _eye.distance_to(eye) > JUMP_M
	var frame := cam.camera.get_frustum() if jumped else ([] as Array[Plane])
	frame.reverse()  # the near and the far plane last: most tiles are ruled out by the others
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
	for level in by_need(_levels, height):
		if jumped:
			__lay_in_view(level, eye, frame if in_sight(level.to, height) else ([] as Array[Plane]))
		else:
			left = __lay(level, Vector2(eye.x, eye.z), left)
		var mat := level.mat
		if _wind != null:
			mat.set_shader_parameter("wind_time", _wind.live_time() if _wind.wind_on else 0.0)
			mat.set_shader_parameter("wind_dir", _wind.direction())
		for key: String in weather:
			mat.set_shader_parameter(key, weather[key])
		if bare_moved:  # every tile standing is laid again on the new square
			level.lay.set_bare(_bare.texture.get_rid())
			level.fresh.clear()
			for node: MeshInstance3D in level.tiles.values():
				if node != null:
					level.fresh.append(__to_lay(node))
		level.lay.lay(level.fresh)
		level.fresh.clear()


## Whether blades drawn out to `to` metres stand at their full height on level ground under an
## eye `height` metres up.
static func in_sight(to: float, height: float) -> bool:
	return height < to * (1.0 - TO_BAND)


## The levels in the order they are laid: nearest first, but those the eye is still too high for
## last, so a zoom in lays first what it shows first.
static func by_need(levels: Array[Level], height: float) -> Array[Level]:
	var out := levels.filter(func(l: Level) -> bool: return height < l.to)
	out.append_array(levels.filter(func(l: Level) -> bool: return height >= l.to))
	return out


## The tier's levels, empty of tiles; the nearest one drawn comes right up to the eye.
func __make_levels() -> void:
	for level in _levels:
		level.node.queue_free()
	_levels.clear()
	_eye = Vector3.INF
	_turns = -1
	_maps = -1
	for row in ctx.repo.map3d_sward:
		if _grain <= 0.0 or _grain < row.min_grain:
			continue
		var mat := MATERIAL.duplicate() as ShaderMaterial
		var gap := row.gap_m
		var to := row.to_m
		mat.set_shader_parameter("gap", gap)
		mat.set_shader_parameter("from_m", 0.0 if _levels.is_empty() else row.from_m)
		mat.set_shader_parameter("to_m", to)
		var min_h := 0.0 if _levels.is_empty() else row.min_blade_h
		var round_eye := wanted(Vector2.ZERO, gap * ROWS, to)
		var lay := __lay_for(gap, min_h, round_eye.size(), float(mat.get_shader_parameter("row_m")))
		for i in lay.textures.size():
			mat.set_shader_parameter("d%d" % i, lay.textures[i])
		mat.set_shader_parameter("cols", Map3DSwardLay.COLS)
		mat.set_shader_parameter("pack_origin", __pack_origin())
		mat.set_shader_parameter("m_per_px", float(ctx.meta.get("m_per_px", 50.0)))
		var level := Level.new()
		level.node = Node3D.new()
		add_child(level.node)
		level.mat = mat
		level.mesh = carpet(row.blades, row.segments, row.half_m)
		level.lay = lay
		level.min_h = min_h
		level.side = gap * ROWS
		level.from = 0.0 if _levels.is_empty() else row.from_m * 0.8
		level.to = to
		level.round_eye = round_eye
		level.probes = probes_for(level.side, float(ctx.terrain.get("vertex_spacing")))
		_levels.append(level)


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


## After a jump to `eye`: take up the `level`'s tiles out of its reach, and lay those that may show
## a blade through `frame` (the camera's planes; none: lay none). `__lay` lays the rest from the next
## frame on.
func __lay_in_view(level: Level, eye: Vector3, frame: Array[Plane]) -> void:
	var want := __take_up(level, Vector2(eye.x, eye.z))
	level.whole = false
	if frame.is_empty():
		return
	for key: Vector2i in want:
		if level.tiles.has(key):
			continue
		# first by its middle and the steepest slope, then by its corners as well
		var side := level.side
		var from := Vector2(key) * side
		var middle := ctx.height_at(from + Vector2.ONE * side * 0.5)
		if not in_view(box_of(from, side, middle, middle, side * STEEP), level.from, level.to, eye, frame):
			continue
		var low := middle
		var high := middle
		for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.ONE]:
			var h := ctx.height_at(from + corner * side)
			low = minf(low, h)
			high = maxf(high, h)
		if in_view(box_of(from, side, low, high, side * ROUGH), level.from, level.to, eye, frame):
			level.tiles[key] = __tile(level, key)


## The room of a tile's blades: its corner `from` and `side`, its ground between `low` and `high` and
## `slack` more either way, the blades standing on it and leaning out of it.
static func box_of(from: Vector2, side: float, low: float, high: float, slack: float) -> AABB:
	return AABB(Vector3(from.x - BLADE_M, low - slack, from.y - BLADE_M),
		Vector3(side + BLADE_M * 2.0, high - low + slack * 2.0 + BLADE_M, side + BLADE_M * 2.0))


## Whether something in `box` may show through `frame` (a camera's planes, facing out) to an `eye`
## to which it is drawn `from` and `to` metres off.
static func in_view(box: AABB, from: float, to: float, eye: Vector3, frame: Array[Plane]) -> bool:
	if eye.distance_to(eye.clamp(box.position, box.end)) > to \
			or (eye - box.position).abs().max((eye - box.end).abs()).length() < from:
		return false
	var half := box.size * 0.5
	var middle := box.position + half
	for plane in frame:
		if plane.distance_to(middle) > plane.normal.abs().dot(half):
			return false
	return true


## Lay the `level`'s tiles within its reach of `eye` (world XZ), nearest first and `left` new ones
## at most, and take up those out of it; what is left of `left`.
func __lay(level: Level, eye: Vector2, left: int) -> int:
	if level.eye == Vector2i((eye / level.side).floor()) and level.whole:
		return left
	var want := __take_up(level, eye)
	level.whole = true
	for key: Vector2i in want:
		if level.tiles.has(key):
			continue
		if left <= 0:
			level.whole = false
			break
		left -= 1
		level.tiles[key] = __tile(level, key)
	return left


## Take up the `level`'s tiles out of its reach of `eye` (world XZ); those within it, laid or not,
## nearest first.
func __take_up(level: Level, eye: Vector2) -> Array[Vector2i]:
	level.eye = Vector2i((eye / level.side).floor())
	var want: Array[Vector2i] = []
	for step in level.round_eye:
		want.append(level.eye + step)
	var keep := {}
	for key: Vector2i in want:
		keep[key] = true
	for key: Vector2i in level.tiles.keys():
		if not keep.has(key):
			var gone := level.tiles[key]
			if gone != null:
				gone.hide()
				level.spare.append(gone)
			level.tiles.erase(key)
	return want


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


## The points a side at which a tile `side` metres wide is read, on ground whose own points are
## `spacing` metres apart: one for each of them, up to PROBES.
static func probes_for(side: float, spacing: float) -> int:
	return clampi(ceili(side / spacing) + 1, 2, PROBES)


## One tile, its box on the ground under it; null where nothing grows.
func __tile(level: Level, key: Vector2i) -> MeshInstance3D:
	var side := level.side
	var from := Vector2(key) * side
	var data: Object = ctx.terrain.get("data")
	var low := INF
	var high := -INF
	var grows := false
	var probes := level.probes
	var step := side / (probes - 1)
	for a in probes:
		for b in probes:
			var p := Vector3(from.x + a * step, 0.0, from.y + b * step)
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
				grows = kind.x > maxf(level.min_h, 0.15) and kind.y > 0.02
	var node := __node(level) if grows and high >= float(ctx.meta.get("sea_y", 0.0)) else null
	if node == null:
		return null
	node.position = Vector3(from.x, low, from.y)
	# the ground may rise and fall a little more between two probes
	node.custom_aabb = box_of(Vector2.ZERO, side, 0.0, high - low, step * 0.25)
	# no work for a tile wholly nearer or farther than its level is drawn at
	var half := node.custom_aabb.size.length() * 0.5
	node.visibility_range_begin = maxf(level.from - half, 0.0)
	node.visibility_range_end = level.to + half
	node.show()
	level.fresh.append(__to_lay(node))
	return node


## A tile's node, one taken up before if there is one; null when every slot has its tile.
func __node(level: Level) -> MeshInstance3D:
	if not level.spare.is_empty():
		return level.spare.pop_back()
	var slot := level.lay.take()
	if slot < 0:
		return null
	var node := MeshInstance3D.new()
	node.set_meta("slot", slot)
	node.set_instance_shader_parameter("slot", slot)
	node.mesh = level.mesh
	node.material_override = level.mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	level.node.add_child(node)
	return node


func __to_lay(node: MeshInstance3D) -> Map3DSwardLay.Tile:
	var out := Map3DSwardLay.Tile.new()
	out.corner = Vector2(node.position.x, node.position.z)
	out.base_y = node.position.y
	out.slot = int(node.get_meta("slot"))
	out.bare_at = _bare.at
	return out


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
