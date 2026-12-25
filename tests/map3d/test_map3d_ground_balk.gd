extends GutTest
## Map3DGroundBalk: the fields' balks and hedges
## drawn along bake/field_edges.png, spliced with the tint's stages.

const SAMPLE := "shader_type spatial;\nrender_mode blend_mix;\n\nvoid fragment() {\n" \
	+ Map3DGroundEdge.UV_LINE + Map3DGroundPictures.FROM_LINE + Map3DGroundPictures.TO_LINE \
	+ "\tvec3 macrov = vec3(1.0);\n\t" + Map3DGroundTint.ALBEDO_LINE + "\n}\n"


func test_the_tint_patch_carries_the_balks() -> void:
	var out := Map3DGroundTint.patch(SAMPLE)
	assert_string_contains(out, "uniform highp sampler2D field_edges")
	assert_eq(out.count("texture(field_edges,"), 1, "the rim's distance to the edge serves the balks too")
	assert_string_contains(out, "smoothstep(-baa, baa, rd)")
	assert_string_contains(out, "uniform highp sampler2D field_marks")
	assert_lt(out.find("texture(field_map"), out.find("smoothstep(-baa, baa, rd)"), "after the fields' own colour")


## The distance is looked up where the ground was (the edge warp's uv), so the balk runs
## along the drawn rim.
func test_the_balk_reads_the_warped_position() -> void:
	assert_string_contains(Map3DGroundBalk.RIM, "vec2 rxz = v_vertex.xz + (uv - UV) * _vertex_spacing")


## The rim weighs the corners by coverage before the ground's pictures are mixed, so they are
## mixed once.
func test_the_rim_weighs_the_corners_before_the_pictures_are_mixed() -> void:
	var out := Map3DGroundTint.patch(SAMPLE)
	assert_string_contains(out, "uniform float field_rim")
	# each corner weighed by the side of the edge the pixel lies on — its own
	# ground's distances plus, the others' minus (fields told apart by their
	# ids)
	assert_string_contains(out, "side += weights[j] * (rg[j] == rg[k] ? rk[j] : -rk[j])")
	assert_string_contains(out, "wk[k] = r_mixed ? weights[k] * smoothstep(-raa, raa, side) : weights[k]")
	assert_string_contains(out, "color_map = mix(color_map, rcm, field_rim)", "the field's tint weighted alike")
	assert_string_contains(out, "strip_ang = (ra[k] - 1.0) / 254.0 * 3.14159265", "the strips take the field's own direction")
	assert_lt(out.find("rim_weights = vec4(wk[0]"), out.find("vec4 corner = bilerp ? rim_weights"), "before the pictures take its weights")
	assert_lt(out.find("float strip_ang = -1.0"), out.find("if (strip_ang >= 0.0)"), "declared before the strips read it")
	assert_lt(out.find("fwidth(rd)"), out.find("if (bilerp && field_rim > 0.0)"), "derivatives outside every branch")
