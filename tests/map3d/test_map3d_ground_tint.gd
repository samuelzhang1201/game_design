extends GutTest
## Map3DGroundTint: the ECONOMY / MANORS colours go into
## Terrain3D's OWN shader, patched at runtime, so the tint is lit by the
## relief and the sun like the ground it colours. The patch rewrites one line
## of the code Terrain3D generates; these tests hold that line to exist.

const SAMPLE := "shader_type spatial;\nrender_mode blend_mix,depth_draw_opaque;\n\nuniform float x = 1.0;\n\nvoid fragment() {\n" \
	+ Map3DGroundPictures.FROM_LINE + Map3DGroundPictures.TO_LINE + "\tvec3 macrov = vec3(1.0);\n\t" \
	+ Map3DGroundTint.ALBEDO_LINE + "\n}\n"


func test_the_patch_adds_the_tint_uniforms_after_the_render_mode() -> void:
	var out := Map3DGroundTint.patch(SAMPLE)
	for u: String in ["uniform highp sampler2D cell_index", "uniform highp sampler2D cell_lut",
			"uniform float tint_mix", "uniform vec2 pack_origin", "uniform float m_per_px",
			"uniform ivec2 lut_size"]:
		assert_string_contains(out, u)
	assert_gt(out.find("uniform highp sampler2D cell_index"), out.find("render_mode"),
		"after the render mode, where uniforms may stand")
	assert_lt(out.find("uniform highp sampler2D cell_index"), out.find("void fragment"))


func test_the_patch_mixes_the_albedo_toward_the_cells_colour() -> void:
	var out := Map3DGroundTint.patch(SAMPLE)
	assert_false(out.contains(Map3DGroundTint.ALBEDO_LINE), "the plain albedo line is gone")
	assert_string_contains(out, "texelFetch(cell_index")
	assert_string_contains(out, "texelFetch(cell_lut")
	assert_string_contains(out, "mix(base_albedo, tint_linear, tint_mix * tint.a)")


## A manor's edge is not the index's 50 m staircase — four texels weighed,
## the meeting line anti-aliased over a screen px.
func test_the_manor_edge_is_smoothed_not_stepped() -> void:
	var out := Map3DGroundTint.patch(SAMPLE)
	assert_string_contains(out, "mt_w[i] = ")
	assert_string_contains(out, "fwidth(d)")
	assert_false(out.contains("ivec2 tint_px = ivec2(floor("), "no single nearest texel any more")

## The field map: furrows along each estate's strips up close, the crops'
## colour eased back far out.
func test_the_patch_reads_the_field_map() -> void:
	var out := Map3DGroundTint.patch(SAMPLE)
	for u: String in ["uniform highp sampler2D field_map", "uniform float furrow_m",
			"uniform float furrow_depth", "uniform float field_fade",
			"uniform float field_fade_near_m", "uniform float field_fade_far_m",
			"uniform float field_m_per_texel"]:
		assert_string_contains(out, u)
	assert_string_contains(out, "texture(field_map", "sampled, filtered, at the ground point")
	assert_string_contains(out, "fwidth(", "the furrows fade before they alias")


## The built world's terrain material is shared by every view that loads it
## (the council screen's, then the court's): the second must find the code
## already patched and keep it, not take the patch for a failure and switch
## the tint off.
func test_patched_code_is_patched_already() -> void:
	var once := Map3DGroundTint.patch(SAMPLE)
	assert_true(Map3DGroundTint.is_patched(once))
	assert_false(Map3DGroundTint.is_patched(SAMPLE))
	assert_eq(Map3DGroundTint.patch(once), once, "patching twice changes nothing")


func test_code_without_the_albedo_line_is_not_patched() -> void:
	assert_eq(Map3DGroundTint.patch("shader_type spatial;\nvoid fragment() {}\n"), "")


## The HEIGHTS heat ramp:
## the ground's world height mixed toward the ground look's heat_ramp.
func test_the_patch_carries_the_heat_ramp() -> void:
	var out := Map3DGroundTint.patch(SAMPLE)
	assert_string_contains(out, "uniform float heat_mix")
	assert_string_contains(out, "uniform vec4 heat_c5")
	assert_string_contains(out, "heat_mix > 0.0")


## The heat stops arrive as the palette's raw sRGB (a Color uniform passes
## straight through; a source_color hint leaves them
## unconverted and the lowland reads a washed mint): the ramp is blended in sRGB
## and turned linear in the shader, as the LUT is.
func test_the_heat_ramp_is_turned_linear_in_the_shader() -> void:
	var out := Map3DGroundTint.patch(SAMPLE)
	assert_false(out.contains("heat_c0 : source_color"), "no source_color on the stops")
	assert_string_contains(out, "pow((heat + 0.055) / 1.055, vec3(2.4))")


func test_the_lut_is_128_wide() -> void:
	assert_eq(Map3DGroundTint.lut_size(4832), Vector2i(128, 38))
	assert_eq(Map3DGroundTint.lut_size(127), Vector2i(128, 1))
	assert_eq(Map3DGroundTint.lut_size(128), Vector2i(128, 2))


func test_terrain3ds_own_shader_carries_the_albedo_line() -> void:
	var t := Terrain3D.new()
	add_child_autofree(t)
	t.material.shader_override_enabled = true
	await wait_process_frames(1)
	var shader: Shader = t.material.shader_override
	assert_not_null(shader, "Terrain3D fills the override with its generated code")
	if shader == null:
		return
	assert_string_contains(shader.code, Map3DGroundTint.ALBEDO_LINE,
		"the addon's line the patch rewrites — re-check the patch after an addon update")
	var out := Map3DGroundTint.patch(shader.code)
	assert_ne(out, "")
	assert_eq(out.count("ground_seen(first, lie)") + out.count("ground_seen(second, lie)"), 2, "two grounds a pixel")
	assert_eq(out.count("accumulate_material(base_ddx"), 1, "Terrain3D's reading of the four vertices only on steep ground")
	assert_string_contains(out, "eye_m < steep_blend_m && enable_projection", "and only as near as the look says")
	assert_eq(out.count(Map3DGroundGrain.CALMED_LINE), 2, "and that calmed too, its base and its overlay")
	assert_eq(out.count("= ground_vertex(index_id, index[3]") + out.count("texelFetch(_height_maps, ground_vertex("), 7,
		"the pixel's vertices are found from its first one")
	for read: String in ["texture(field_map,", "texture(wood_map,", "texture(weather_now,", "texture(weather_next,"]:
		assert_eq(out.count(read), 1, "one reading for every stage: " + read)
	assert_string_contains(out, Map3DGroundTint.WARPED_VERTEX, "the weather's wander is worked out at the vertices")
	assert_lt(out.find("index[3] = get_index_coord("), out.find("index[0] = ground_vertex("), "which is looked up first")
	assert_ne(Map3DGroundTint.patch(Map3DGroundTint.patch(shader.code)), "", "a second view reads the patched code and keeps the tint")
