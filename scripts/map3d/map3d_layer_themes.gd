class_name Map3DLayerThemes
extends RefCounted
## MANORS and HEIGHTS on the 3D ground:
## the patched Terrain3D shader (Map3DGroundTint) with its field
## map, MANORS' LUT of each cell's ManorPalette colour and the cell edges
## (Lines/ManorEdges), HEIGHTS' heat mix. One theme at a time. The theme is
## held from creation, so heat_on() works before the world loads (the tests'
## fixture has no Terrain3D).

## Metres per texel of the bake's field map: tools/map3d/bake_world.py
## FIELD_MAP_STEP (2) vertices of VERTEX_M (20 m).
const FIELD_MAP_M_PER_TEXEL := 40.0

var ctx: Map3DContext
## The game this part draws (Map3DGameView), given at bind.
var game: Map3DGameView
## The graphics tier this part follows (Map3DQualityView); unset at bind: high's.
var qual: Map3DQualityView
var lines: Map3DLayerLines
## How the ground wears the themes, the fields and the woods
## (scenes/map3d/ground_look.tres, edited in the inspector).
var look := Map3DGroundLook.shared()
## How the map shows itself (Map3DView's): the theme, "", "manors" or "heights".
var mode := Map3DDisplayMode.new()
## The LUT of each cell's ManorPalette colour the patched terrain shader reads
## (Map3DGroundTint), rebuilt when the theme or an owner turns; the terrain
## material carrying the patch (null without a Terrain3D or when the addon's
## code would not patch).
var _theme_sig := 0
var _cell_lut: ImageTexture
var _lut_image: Image
var _tint_mat: Resource


func bind(p_ctx: Map3DContext, p_game: Map3DGameView, p_lines: Map3DLayerLines, p_qual: Map3DQualityView = null) -> void:
	ctx = p_ctx
	game = p_game
	qual = p_qual if p_qual != null else Map3DQualityView.new(p_ctx.repo)
	lines = p_lines


## Patch the world's Terrain3D shader for the manor tint (Map3DGroundTint).
## Without a Terrain3D (the tests' fixture) or when the addon's code no longer
## carries the line the patch rewrites, the ground simply stays plain.
func prepare(scene_path: String) -> void:
	var terrains := ctx.world.find_children("*", "Terrain3D", true, false)
	if terrains.is_empty():
		return
	var mat: Resource = terrains[0].get("material")
	if mat == null:
		return
	mat.set("shader_override_enabled", true)
	var shader: Shader = mat.get("shader_override")
	var patched := "" if shader == null else Map3DGroundEdge.patch(Map3DGroundTint.patch(shader.code))
	if patched == "":
		mat.set("shader_override_enabled", false)
		push_warning("Map3DView: Terrain3D's shader has no line to tint — the themes leave the ground plain")
		return
	# A kept world (Map3DWorldCache) arrives already patched: its material is
	# this view's own, so the shader is left as it is — no second rewrite.
	if not Map3DGroundTint.is_patched(shader.code):
		shader.code = patched
	_tint_mat = mat
	var repo := ctx.repo
	var origin: Array = ctx.meta.get("pack_origin", [0.0, 0.0])
	mat.call("set_shader_param", "pack_origin", Vector2(float(origin[0]), float(origin[1])))
	mat.call("set_shader_param", "m_per_px", float(ctx.meta.get("m_per_px", 50.0)))
	if repo.cell_texture_path != "" and ResourceLoader.exists(repo.cell_texture_path):
		mat.call("set_shader_param", "cell_index", load(repo.cell_texture_path))
	mat.call("set_shader_param", "tint_mix", 0.0)
	# HEIGHTS: the ground's world height ramped through
	# the look's heat_ramp, over 0..elevation_m_per_unit x
	# (100 - elevation_sea_level) metres.
	mat.call("set_shader_param", "heat_mix", 0.0)
	mat.call("set_shader_param", "heat_sea_y", float(ctx.meta.get("sea_y", 0.0)))
	mat.call("set_shader_param", "heat_top_m",
		repo.bal("elevation_m_per_unit") * (100.0 - repo.bal("elevation_sea_level")))
	for i in 6:
		mat.call("set_shader_param", "heat_c%d" % i,
			look.heat_ramp[i] if i < look.heat_ramp.size() else TerrainPaint.FALLBACK)
	_apply_woods(scene_path)
	Map3DGroundRelief.apply(_tint_mat, scene_path, look)
	Map3DGroundEdge.apply(_tint_mat, look)
	Map3DGroundBalk.apply(_tint_mat, scene_path, look)
	Map3DGroundGrain.apply(_tint_mat, repo, look)
	Map3DGroundPictures.apply(_tint_mat, look)
	Map3DGroundWind.apply(_tint_mat)
	apply_quality(qual.q())
	# the bake's field map: furrows up close, the crops'
	# colour eased back far out; without it both stay off
	var fields := load_field_map(scene_path)
	if fields == null:
		Map3DWorldLoader.warn_once("fields:" + scene_path,
			"Map3DView: no bake/fields.png in the build of %s — no furrows (rebuild: tools/map3d/build_pack.sh)" % scene_path)
	else:
		mat.call("set_shader_param", "field_map", fields)
		mat.call("set_shader_param", "field_m_per_texel", FIELD_MAP_M_PER_TEXEL)
		for key: String in ["furrow_m", "furrow_depth", "furrow_sharp", "strip_m", "strip_shade", "strip_far_m",
				"strip_far_shade", "field_fade", "field_far_value",
				"field_fade_near_m", "field_fade_far_m"]:
			mat.call("set_shader_param", key, float(look.get(key)))


## What the themes show that depends on the map alone, made as the map loads:
## the manors' edges and their provinces' shades, and the high and low points of HEIGHTS.
func lay_ahead() -> void:
	_lay_manor_edges()
	MapManors.province_shades(ctx.repo, int(ctx.repo.bal("map_manor_shade_levels")))
	Elevation.landmarks(ctx.repo)


## A graphics tier's ground up close (Map3DGroundGrain).
func apply_quality(row: GraphicsTier) -> void:
	Map3DGroundGrain.set_quality(_tint_mat, look, row)


## The bake's field map beside a built scene (bake/fields.png — the bake dir
## is .gdignored, so it is read as a file, not imported), or null. Read by its
## res:// path, never a globalized one: in an exported game the res:// tree is
## the pack, and a path on disk beside the executable holds nothing.
static func load_field_map(scene_path: String) -> Texture2D:
	var path := Map3DWorldLoader.data_dir(scene_path).path_join("bake/fields.png")
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	return null if img == null else ImageTexture.create_from_image(img)


## The woods' canopy on the ground (bake/woods.png, tools/map3d/bake_trees.py):
## off without the file or while map3d_tree_on is 0.
func _apply_woods(scene_path: String) -> void:
	var repo := ctx.repo
	var path := Map3DWorldLoader.data_dir(scene_path).path_join("bake/woods.png")  # res://, as load_field_map
	if repo.bal("map3d_tree_on") <= 0.0 or not FileAccess.file_exists(path):
		_tint_mat.call("set_shader_param", "wood_on", 0.0)
		return
	var img := Image.load_from_file(path)
	if img == null:
		return
	_tint_mat.call("set_shader_param", "wood_map", ImageTexture.create_from_image(img))
	_tint_mat.call("set_shader_param", "wood_on", 1.0)
	for key: String in ["floor", "far", "far_near_m", "far_far_m", "mottle_m", "mottle", "broadleaf",
			"conifer"]:
		_tint_mat.call("set_shader_param", "wood_" + key, look.get("wood_" + key))


## The theme on the ground: MANORS' LUT (rebuilt when an owner turns), its
## tint and cell edges; HEIGHTS' heat mix. Nothing until bound.
func refresh() -> void:
	if ctx == null:
		return
	var manors := mode.theme == "manors"
	if manors:
		var st := game.state()
		var sig := hash([mode.theme, 0 if st == null else st.province_owner.hash(),
			0 if st == null else st.manor_owner.hash(),
			0 if st == null else st.manor_province.hash()])
		if sig != _theme_sig or _cell_lut == null:
			_theme_sig = sig
			_build_lut()
	if _tint_mat != null:
		_tint_mat.call("set_shader_param", "tint_mix",
			look.manor_tint if manors else 0.0)
		_tint_mat.call("set_shader_param", "heat_mix",
			look.heat_tint if mode.heat_on() else 0.0)
	var edges := lines.get_node_or_null("ManorEdges") as MeshInstance3D
	if edges != null:
		edges.visible = manors


## Each land cell's ManorPalette colour at texel (id % w, id / w).
func _build_lut() -> void:
	var repo := ctx.repo
	var max_id := 0
	for id: int in repo.cells:
		max_id = maxi(max_id, id)
	var lut := Map3DGroundTint.lut_size(max_id)
	var img := Image.create(lut.x, lut.y, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var st := game.state()
	var colors := ManorPalette.colors_of(repo, st)
	for id: int in colors:
		@warning_ignore("integer_division")  # the LUT row this cell id falls in
		img.set_pixel(id % lut.x, id / lut.x, colors[id])
	_lut_image = img
	if _cell_lut != null and _cell_lut.get_size() == Vector2(lut):
		_cell_lut.update(img)
	else:
		_cell_lut = ImageTexture.create_from_image(img)
	if _tint_mat != null:
		_tint_mat.call("set_shader_param", "cell_lut", _cell_lut)
		_tint_mat.call("set_shader_param", "lut_size", lut)


## The cell edges (ManorPalette.edges) as constant-width
## ribbons on the relief, in lines/manor_edge.tres's ink, alpha and width.
## Geometry: laid once, hidden until MANORS.
func _lay_manor_edges() -> void:
	var repo := ctx.repo
	var step := qual.line_step()
	var pairs := ManorPalette.edges(repo)
	var pairs_lines: Array = []
	for i in range(0, pairs.size() - 1, 2):
		var seg := PackedVector2Array([Map3DGeometry.pack_to_world(ctx.meta, pairs[i]),
			Map3DGeometry.pack_to_world(ctx.meta, pairs[i + 1])])
		pairs_lines.append(Map3DGeometry.resample(seg, step))
	lines.set_lines("ManorEdges", pairs_lines, Map3DLayerLines.MANOR_EDGE, Map3DPriority.MANOR_EDGES)


## The terrain material carrying the patch (null without a Terrain3D, or when
## the addon's code would not patch) — the weather's uniforms go on it too.
func tint_material() -> Resource:
	return _tint_mat


## The LUT the terrain shader reads (null before the first theme).
func cell_lut() -> ImageTexture:
	return _cell_lut


## The colour the LUT holds for cell `id` (clear before a theme).
func lut_color(id: int) -> Color:
	if _lut_image == null:
		return Color(0, 0, 0, 0)
	var w := _lut_image.get_width()
	@warning_ignore("integer_division")  # the LUT row this cell id falls in
	return _lut_image.get_pixel(id % w, id / w)
