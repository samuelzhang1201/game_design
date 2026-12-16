class_name Map3DGroundDetail
extends RefCounted
## The ground's GRAIN up close, in the patched Terrain3D shader (spliced in by
## Map3DGroundTint.patch). The ground's pictures are aerial, about 12 cm a
## texel, and stretch into a blur from a few hundred metres; this stage lays a
## fine repeating tile over them that makes the ground lighter and darker and
## never turns its hue, so every field keeps its colour. The tile holds one
## grain per channel — R meadow, G stubble, B dry earth, A stones — with mid
## grey for "as it was", and each terrain texture says how much of each it
## wears (the ground look's `detail_kinds`, by texture id). The tile is laid
## twice, the second time larger, so it never shows its repeat and some grain
## is left at the middle zoom; past `detail_far_m` the stage is skipped. It runs
## after the fields and the woods and before the weather, so rain darkens it
## and snow covers it like the ground it lies on. Written by
## tools/map3d/make_ground_detail.py.

## The terrain's texture slots (Terrain3D's own limit, its arrays' length).
const SLOTS := 32

const UNIFORMS := """
// Map3DGroundDetail: the grain up close, one kind per channel, 0.5 = none.
uniform sampler2D detail_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail = 0.0;
uniform vec4 detail_kinds[32];       // by terrain texture id: meadow, stubble, dry earth, stones
uniform float detail_m = 48.0;       // the tile's side
uniform float detail_wide = 3.4;     // the second laying, so many times larger
uniform float detail_wide_share = 0.5;
uniform float detail_near_m = 300.0; // full strength to here...
uniform float detail_far_m = 1500.0; // ...none from here
"""

const STAGE := """	if (detail > 0.0 && bilerp) {
		float dt_d = length(v_vertex - _camera_pos);
		if (dt_d < detail_far_m) {
			vec4 dt_kind = vec4(0.0);
			for (int k = 0; k < 4; k++) {
				float dt_b = DECODE_BLEND(control[k]);
				dt_kind += rim_weights[k] * mix(detail_kinds[texture_ids[k].x], detail_kinds[texture_ids[k].y], dt_b);
			}
			// the stubble lies along its field's strips, the rest as it fell
			float dt_a = strip_sown > 0.5 ? strip_ang : 0.0;
			vec2 dt_cs = vec2(cos(dt_a), sin(dt_a));
			vec2 dt_uv = rotate_vec2(v_vertex.xz, dt_cs) / detail_m;
			vec2 dt_dx = rotate_vec2(base_ddx.xz, dt_cs) / detail_m;
			vec2 dt_dy = rotate_vec2(base_ddy.xz, dt_cs) / detail_m;
			vec2 dt_t = vec2(0.8, 0.6);  // the second laying turned, so the two never line up
			float dt_far = smoothstep(detail_near_m, detail_far_m, dt_d);
			vec4 dt_g = (textureGrad(detail_map, dt_uv, dt_dx, dt_dy) - 0.5) * (1.0 - detail_wide_share)
				+ (textureGrad(detail_map, rotate_vec2(dt_uv, dt_t) / detail_wide + vec2(0.37, 0.71),
					rotate_vec2(dt_dx, dt_t) / detail_wide, rotate_vec2(dt_dy, dt_t) / detail_wide) - 0.5) * detail_wide_share;
			// a power, so a deep grain darkens and never turns black
			base_albedo *= exp2(dot(dt_g, dt_kind) * 2.0 * detail * (1.0 - dt_far));
		}
	}
"""


## Hand the ground `mat` (the patched Terrain3D material) the look's grain; off
## without the tile.
static func apply(mat: Object, look: Map3DGroundLook) -> void:
	mat.call("set_shader_param", "detail", look.detail if look.detail_map != null else 0.0)
	if look.detail_map == null:
		return
	var kinds := look.detail_kinds.duplicate()
	kinds.resize(SLOTS)  # a texture past the table wears none
	mat.call("set_shader_param", "detail_map", look.detail_map)
	mat.call("set_shader_param", "detail_kinds", kinds)
	for key: String in ["detail_m", "detail_wide", "detail_wide_share", "detail_near_m", "detail_far_m"]:
		mat.call("set_shader_param", key, float(look.get(key)))
