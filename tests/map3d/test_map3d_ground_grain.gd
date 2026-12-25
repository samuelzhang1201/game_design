extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const BuildTerrain := preload("res://tools/map3d/build_terrain.gd")
## Map3DGroundGrain: the ground's pictures calmed up close and the bare ground's relief over
## them, spliced into Terrain3D's shader, by the table of what each ground wears.

const SAMPLE := "shader_type spatial;\nrender_mode blend_mix;\n\nvarying float v_vertex_xz_dist;\n\nvoid vertex() {\n}\n\n" \
	+ "void accumulate() {\n\t\t" + Map3DGroundGrain.SCALE_LINE + "\n\t\t" + Map3DGroundGrain.SCALE_LINE + "\n}\n\n" \
	+ "void fragment() {\n" + Map3DGroundPictures.FROM_LINE + Map3DGroundPictures.TO_LINE \
	+ "\tvec3 macrov = vec3(1.0);\n\t" + Map3DGroundTint.ALBEDO_LINE + "\n}\n"


func test_the_pictures_are_calmed_wherever_they_are_read() -> void:
	var out := Map3DGroundTint.patch(SAMPLE)
	assert_false(out.contains(Map3DGroundGrain.SCALE_LINE), "no picture is read at its own scale")
	assert_eq(out.count(Map3DGroundGrain.CALMED_LINE), 2, "a ground's base and its overlay")
	assert_string_contains(out, "ground_read(id, scale, grain_calm(id), lie)", "and where level ground is read")
	assert_lt(out.find("float grain_calm(int id)"), out.find("void vertex()"), "declared before it is called")
	assert_gt(out.find("float grain_calm(int id)"), out.find("varying float v_vertex_xz_dist"), "and after what it reads")
	assert_eq(Map3DGroundTint.patch(out), out, "a kept world's shader is not patched twice")


func test_the_relief_lies_under_the_weather() -> void:
	var out := Map3DGroundTint.patch(SAMPLE)
	var at := out.find("textureGrad(grain_stones")
	assert_gt(at, out.find("if (wood_on > 0.0)"), "over the fields and the woods")
	assert_lt(at, out.find("// The weather under the themes"), "rain darkens it and snow covers it")


func test_every_ground_has_a_row() -> void:
	var kinds := SuiteData.repo().map3d_ground_kinds
	assert_eq(kinds.size(), BuildTerrain.TEXTURES.size())
	for id in BuildTerrain.TEXTURES.size():
		assert_eq(String(kinds.get(id, {}).get("texture", "")), String(BuildTerrain.TEXTURES[id][0]), "terrain texture %d" % id)


## The far ground must not turn lighter or darker, nor lean, where the relief fades out.
func test_the_tiles_are_level_in_light_and_slope() -> void:
	var look := Map3DGroundLook.shared()
	for tex: Texture2D in [look.grain_stones, look.grain_clods]:
		var img := tex.get_image()
		if img.is_compressed():
			img.decompress()
		img.clear_mipmaps()
		img.resize(64, 64, Image.INTERPOLATE_TRILINEAR)
		var sum := Vector3.ZERO
		for x in 64:
			for y in 64:
				var c := img.get_pixel(x, y)
				sum += Vector3(c.r, c.g, c.b) / 4096.0
		assert_almost_eq(sum.x, 0.5, 0.03, "slope across")
		assert_almost_eq(sum.y, 0.5, 0.03, "slope along")
		assert_almost_eq(sum.z * 1.6, 1.0, 0.2, "shade")


func test_a_tier_without_grain_keeps_the_pictures() -> void:
	var mat := FakeMat.new()
	var look := Map3DGroundLook.shared()
	for tier: String in Map3DQuality.TIERS:
		Map3DGroundGrain.set_quality(mat, look, Map3DQuality.row(SuiteData.repo(), tier))
		assert_eq(mat.params["grain"], 0.0 if tier == "low" else 1.0, tier)


class FakeMat extends RefCounted:
	var params := {}
	func set_shader_param(key: String, value: Variant) -> void: params[key] = value
