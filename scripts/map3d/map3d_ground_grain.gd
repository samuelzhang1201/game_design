class_name Map3DGroundGrain
extends RefCounted
## The ground up close, in the patched Terrain3D shader (spliced in by Map3DGroundTint.patch).
## The ground's pictures are flat aerial photographs, and stretched to this zoom their leaves
## and pebbles read as a carpet: so near the camera each picture is CALMED, blurred until only
## its colour is left, and what the ground is made of is drawn over it. Here that is the bare
## ground's relief, as normals and shade: plough ridges along a field's strips, clods, stones.
## Grass and corn stand on it (Map3DLayerSward). What each ground wears is
## data/screens/map3d/map3d_ground_kinds.csv, by terrain texture. Both fade out with distance
## and the far ground is the pictures' own. Runs after the fields and the woods and before the
## weather, so rain darkens the stones and snow covers them.

## The terrain's texture slots (Terrain3D's own limit, its arrays' length).
const SLOTS := 32

## The line of Terrain3D's shader that sizes a texture's derivatives (once for a ground's base,
## once for its overlay), and the same with its picture calmed.
const SCALE_LINE := "vec4 id_dd = i_dd * id_scale;"
const CALMED_LINE := "vec4 id_dd = i_dd * id_scale * grain_calm(id);"

## Ahead of Terrain3D's first function, which reads it; after its varyings.
const CALM_FUNCTION := """
// Map3DGroundGrain: how many times its picture's footprint a ground is sampled at.
float grain_calm(int id) {
	if (grain <= 0.0) { return 1.0; }
	return pow(grain_relief[id].w, 1.0 - smoothstep(grain_calm_near_m, grain_calm_far_m, v_vertex_xz_dist));
}
"""

const UNIFORMS := """
// Map3DGroundGrain: the calmed pictures and the bare ground's relief, by terrain texture id.
uniform float grain = 0.0;
uniform vec4 grain_relief[32];  // plough ridges, clods, stones; how far its picture is calmed
uniform float grain_loose[32];  // 1: its stones lie over each other everywhere, 0: in patches
uniform sampler2D grain_stones : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain_clods : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float grain_stones_m = 56.0;
uniform float grain_clods_m = 40.0;
uniform float grain_ridge_m = 3.4;
uniform float grain_depth = 1.3;
uniform float grain_near_m = 500.0;
uniform float grain_far_m = 1300.0;
uniform float grain_calm_near_m = 1400.0;
uniform float grain_calm_far_m = 4000.0;
"""

const STAGE := """	if (grain > 0.0 && bilerp) {
		float gr_fade = 1.0 - smoothstep(grain_near_m, grain_far_m, length(v_vertex - _camera_pos));
		if (gr_fade > 0.0) {
			vec4 gr = vec4(0.0);  // ridges, clods, stones, loose
			for (int k = 0; k < 4; k++) {
				float gr_b = DECODE_BLEND(control[k]);
				gr += rim_weights[k] * mix(vec4(grain_relief[texture_ids[k].x].xyz, grain_loose[texture_ids[k].x]),
					vec4(grain_relief[texture_ids[k].y].xyz, grain_loose[texture_ids[k].y]), gr_b);
			}
			gr.x *= strip_sown;
			if (gr.x + gr.y + gr.z > 0.02) {
				// laid on the world's three planes, so nothing smears down a steep face
				vec3 gr_p = pow(abs(w_normal), vec3(8.0));
				gr_p = max(gr_p / (gr_p.x + gr_p.y + gr_p.z) - 0.08, vec3(0.0));
				gr_p /= gr_p.x + gr_p.y + gr_p.z;
				vec3 gr_tilt = vec3(0.0);
				float gr_shade = 0.0;
				float gr_patch = smoothstep(0.2, 0.7, wx_noise(v_vertex.xz / 23.0 + v_vertex.y / 31.0));
				for (int a = 0; a < 3; a++) {
					if (gr_p[a] <= 0.0) { continue; }
					ivec2 ax = a == 0 ? ivec2(2, 1) : (a == 1 ? ivec2(0, 2) : ivec2(0, 1));
					vec2 q = vec2(v_vertex[ax.x], v_vertex[ax.y]);
					vec2 qx = vec2(base_ddx[ax.x], base_ddx[ax.y]);
					vec2 qy = vec2(base_ddy[ax.x], base_ddy[ax.y]);
					vec2 tilt = vec2(0.0);
					float s = 1.0;
					if (gr.z > 0.02) {
						vec4 l = textureGrad(grain_stones, q / grain_stones_m, qx / grain_stones_m, qy / grain_stones_m);
						float on = gr.z * mix(smoothstep(0.25, 0.75, l.a + gr_patch - 0.5 * (1.0 - gr.w)), 1.0, gr.w);
						tilt += (l.xy * 2.0 - 1.0) * on;
						s *= mix(1.0, l.b * 1.6, on);
					}
					if (gr.y > 0.02) {
						vec4 l = textureGrad(grain_clods, q / grain_clods_m, qx / grain_clods_m, qy / grain_clods_m);
						tilt += (l.xy * 2.0 - 1.0) * gr.y * 0.8;
						s *= mix(1.0, l.b * 1.6, gr.y * 0.8);
					}
					vec3 t3 = vec3(0.0);
					t3[ax.x] = tilt.x;
					t3[ax.y] = tilt.y;
					gr_tilt += gr_p[a] * t3;
					gr_shade += gr_p[a] * s;
				}
				if (gr.x > 0.02) {
					// the plough's ridges, bending a little as a team does
					vec2 ac = vec2(-sin(strip_ang), cos(strip_ang));
					float s = (dot(v_vertex.xz, ac) + (wx_noise(v_vertex.xz / 14.0) - 0.5) * 1.2
						+ (wx_noise(v_vertex.xz / 2.6) - 0.5) * 0.5) / grain_ridge_m;
					float v = gr.x * (1.0 - smoothstep(0.35, 0.75,
						(abs(dot(base_ddx.xz, ac)) + abs(dot(base_ddy.xz, ac))) / grain_ridge_m));
					gr_tilt += vec3(ac.x, 0.0, ac.y) * sin(s * 6.2831853) * 0.75 * v;
					gr_shade *= mix(1.0, mix(0.6, 1.12, 0.5 + 0.5 * cos(s * 6.2831853)), v);
				}
				gr_tilt *= gr_fade;
				gr_shade *= 1.0 + 0.25 * (wx_noise(v_vertex.xz / 9.0) - 0.5);
				vec3 gr_tg = normalize(cross(w_normal, vec3(0.0, 0.0, 1.0)));
				vec3 gr_bn = cross(w_normal, gr_tg);
				mat.normal_rough.xyz = normalize(mat.normal_rough.xyz
					+ vec3(dot(gr_tilt, gr_tg), 0.0, dot(gr_tilt, gr_bn)) * grain_depth);
				base_albedo *= mix(1.0, gr_shade, gr_fade);
			}
		}
	}
"""


## `code` (carrying UNIFORMS already) with its pictures calmed; unchanged without the lines.
static func patch(code: String) -> String:
	var at := code.find("\nvoid vertex()")
	if code.contains(CALMED_LINE) or at < 0 or not code.contains(SCALE_LINE):
		return code
	return code.insert(at, CALM_FUNCTION).replace(SCALE_LINE, CALMED_LINE)


## Hand the ground `mat` (the patched Terrain3D material) the table and the look's relief.
static func apply(mat: Object, repo: DataRepository, look: Map3DGroundLook) -> void:
	var relief := PackedVector4Array()
	relief.resize(SLOTS)
	relief.fill(Vector4(0.0, 0.0, 0.0, 1.0))  # a ground with no row keeps its picture
	var loose := PackedFloat32Array()
	loose.resize(SLOTS)
	for id: int in repo.map3d_ground_kinds:
		var r: Dictionary = repo.map3d_ground_kinds[id]
		relief[id] = Vector4(float(r["ridges"]), float(r["clods"]), float(r["stones"]), maxf(float(r["calm"]), 1.0))
		loose[id] = float(r["loose"])
	mat.call("set_shader_param", "grain_relief", relief)
	mat.call("set_shader_param", "grain_loose", loose)
	for key: String in ["grain_stones", "grain_clods", "grain_stones_m", "grain_clods_m", "grain_ridge_m", "grain_depth",
			"grain_near_m", "grain_far_m", "grain_calm_near_m", "grain_calm_far_m"]:
		mat.call("set_shader_param", key, look.get(key))


## The tier's grain (graphics_quality ground_grain): 0 leaves the ground its pictures.
static func set_quality(mat: Object, look: Map3DGroundLook, row: Dictionary) -> void:
	if mat != null:
		mat.call("set_shader_param", "grain", 1.0 if look.grain_stones != null and look.grain_clods != null
			and Map3DQuality.num(row, "ground_grain", 1.0) > 0.0 else 0.0)
