class_name Map3DGroundPictures
extends RefCounted
## How the ground's PICTURES (Terrain3D's textures) are read and mixed at a pixel; spliced in by
## Map3DGroundTint.patch.
##
## Terrain3D reads the pictures of each of the four vertices round the pixel, a base and an
## overlay with a second scale for the far ground, up to 24 reads, though the four mostly name
## the same one or two grounds. Here the pixel reads the TWO grounds that weigh most in it, once
## each, and weighs them for every vertex that wears them by Terrain3D's own height blend. A
## third ground at one pixel is left out: it is the lightest of the three. Which way a picture is
## turned (detiling) goes by the pixel, not by its vertices, so it is read once.
##
## STEEP ground nearer than `steep_blend_m` keeps Terrain3D's own accumulate_material, vertex by
## vertex: a steep face is read from the side, from one of eight directions, and only the blend
## between the vertices hides the edge where one direction meets the next. Farther out that edge is
## too fine to see and the pixel takes one direction. The ground outside the terrain's regions is
## always Terrain3D's.
##
## Every pixel of level ground does the same work: a short way for the pixels whose vertices agree
## saves nothing, since the card runs its pixels in groups and nearly every group has one that does
## not agree. Nor are reads kept in an array to be found again: that costs more than reading.
##
## The vertices' shares are `rim_weights`, the fields' rim already in them (Map3DGroundBalk.RIM
## runs first).

## What Terrain3D's fragment does between these two lines is replaced by STAGE.
const FROM_LINE := "\t// Struct to accumulate all texture data.\n"
const TO_LINE := "\t// normalize accumulated values back to 0.0 - 1.0 range.\n"
## FUNCTIONS stand ahead of Terrain3D's fragment, after what they call.
const FRAGMENT := "void fragment()"

## Terrain3D's look-up of a vertex, by its steps from the pixel's first one.
const LOOK_UP := "get_index_coord(index_id + offsets.%s, FRAGMENT_PASS)"
const STEPS := {"xy": "0, 1", "yy": "1, 1", "yx": "1, 0", "yz": "1, 2", "zy": "2, 1", "zx": "2, 0", "xz": "0, 2"}
const FIRST_LINE := "\tindex[3] = get_index_coord(index_id + offsets.xx, FRAGMENT_PASS);\n"
const SECOND_LINE := "\tindex[0] = "

const UNIFORMS := """
// Map3DGroundPictures: steep ground is blended vertex by vertex to this camera distance.
uniform float steep_blend_m = 2000.0;
"""

const FUNCTIONS := """// Map3DGroundPictures: a ground's picture at the pixel.
struct ground_picture {
	vec4 albedo_height;
	vec4 normal_rough;
};

// How the pixel lies on its picture: where, by which place it is turned, the pixel's
// footprint, the paint's own angle, the turn of a steep face, the far scale's share.
struct ground_lie {
	vec2 at;
	vec2 turned_by;
	vec4 dd;
	vec2 angle;
	mat2 align;
	float far;
};

// The vertex `by` away from the pixel's first one. Only at a region's rim is it looked up.
ivec3 ground_vertex(vec2 index_id, ivec3 first, ivec2 by) {
	ivec2 at = first.xy + by;
	if (first.z >= 0 && max(at.x, at.y) < int(_region_size)) {
		return ivec3(at, first.z);
	}
	return get_index_coord(index_id + vec2(by), FRAGMENT_PASS);
}

// Ground `id` at `scale`, detiled as Terrain3D does it.
ground_picture ground_read(int id, float scale, float calm, ground_lie lie) {
	vec2 cell = floor(fma(lie.turned_by, vec2(scale), vec2(0.5)));
	vec2 detile = fma(random(cell), 2.0, -1.0) * _texture_detile_array[id] * TAU;
	vec2 turn = vec2(cos(detile.x), sin(detile.x));
	vec2 at = rotate_vec2(fma(lie.at, vec2(scale), -cell), turn) + cell + detile.y - 0.5;
	turn = vec2(fma(turn.x, lie.angle.x, -turn.y * lie.angle.y), fma(turn.y, lie.angle.x, turn.x * lie.angle.y));
	vec4 dd = lie.dd * scale * calm;
	dd.xy = rotate_vec2(dd.xy, turn);
	dd.zw = rotate_vec2(dd.zw, turn);
	ground_picture p;
	p.albedo_height = textureGrad(_texture_array_albedo, vec3(at, float(id)), dd.xy, dd.zw);
	p.normal_rough = textureGrad(_texture_array_normal, vec3(at, float(id)), dd.xy, dd.zw);
	p.albedo_height.rgb *= _texture_color_array[id].rgb;
	p.normal_rough.a = clamp(p.normal_rough.a + _texture_roughness_mod_array[id], 0.0, 1.0);
	p.normal_rough.xyz = fma(p.normal_rough.xzy, vec3(2.0), vec3(-1.0));
	p.normal_rough.xz = rotate_vec2(p.normal_rough.xz, turn) * lie.align;
	return p;
}

// Ground `id` as the pixel sees it: calmed up close (Map3DGroundGrain), and the dual scale's
// ground at its far scale far out, at both between.
ground_picture ground_seen(int id, ground_lie lie) {
	float scale = _texture_uv_scale_array[id];
	bool dual = id == dual_scale_texture;
	if (dual && lie.far >= 1.0) {
		return ground_read(id, scale * dual_scale_reduction, 1.0, lie);
	}
	ground_picture p = ground_read(id, scale, grain_calm(id), lie);
	if (dual && lie.far > 0.0) {
		ground_picture beyond = ground_read(id, scale * dual_scale_reduction, 1.0, lie);
		p.albedo_height = mix(p.albedo_height, beyond.albedo_height, lie.far);
		p.normal_rough = mix(p.normal_rough, beyond.normal_rough, lie.far);
	}
	return p;
}

void ground_add(int id, ground_picture p, float share, inout material mat) {
	mat.albedo_height += p.albedo_height * share;
	mat.normal_rough += p.normal_rough * share;
	mat.normal_map_depth += _texture_normal_depth_array[id] * share;
	mat.ao_strength += _texture_ao_strength_array[id] * share;
	mat.total_weight += share;
}

"""

const STAGE := """	// Map3DGroundPictures: the two grounds that weigh most here, each read once.
	material mat = material(vec4(0.0), vec4(0.0), 0., 0., 0.);
	vec4 corner = bilerp ? rim_weights : vec4(0.0, 0.0, 0.0, 1.0);  // the four vertices' shares
	vec4 corner_up = bilerp ? vec4(index_normal[0].y, index_normal[1].y, index_normal[2].y, index_normal[3].y)
		: vec4(index_normal[3].y);
	float eye_m = length(v_vertex - _camera_pos);
	bool steep = eye_m < steep_blend_m && enable_projection && any(lessThanEqual(corner_up, vec4(projection_threshold)));
	bool outside = min(min(index[0].z, index[1].z), min(index[2].z, index[3].z)) < 0;
	if (steep || outside) {
		for (int k = bilerp ? 0 : 3; k < 4; k++) {
			accumulate_material(base_ddx, base_ddy, corner[k], index[k], control[k], t_weights[k],
				texture_ids[k], index_normal[k], h[k], mat);
		}
	} else {
		vec4 over = vec4(control >> uvec4(14u) & uvec4(0xFFu)) * DIV_255;  // their overlay's, over the base
		vec4 as_base = corner * (1.0 - over);
		vec4 as_over = corner * over;
		int first = t_id[0].x;
		int second = -1;
		float first_share = 0.0;
		float second_share = 0.0;
		for (int layer = 0; layer < 2; layer++) {
			for (int k = 0; k < 4; k++) {
				int id = t_id[layer][k];
				float share = dot(vec4(equal(t_id[0], ivec4(id))), as_base) + dot(vec4(equal(t_id[1], ivec4(id))), as_over);
				if (id == first) {
					first_share = share;
				} else if (share > first_share) {
					second = first;
					second_share = first_share;
					first = id;
					first_share = share;
				} else if (share > second_share) {
					second = id;
					second_share = share;
				}
			}
		}

		ground_lie lie;
		lie.at = v_vertex.xz;
		lie.turned_by = v_vertex.xz + (uv - UV) * _vertex_spacing;  // the warp hides the seam between two turns
		lie.dd = vec4(base_ddx.xz, base_ddy.xz);
		lie.align = mat2(1.0);
		if (enable_projection && w_normal.y <= projection_threshold) {
			lie.align = mat2(vec2(w_normal.z, -w_normal.x), vec2(w_normal.x, w_normal.z));
			// the nearest of eight directions down the face, as Terrain3D rounds them
			vec2 down = round(normalize(-w_normal.xz) * 1.3065629648763765);
			down *= abs(down.x) + abs(down.y) > 1.5 ? 0.7071067811865475 : 1.0;
			vec2 across_face = vec2(-down.y, down.x);
			lie.at = vec2(dot(v_vertex.xz, across_face), -v_vertex.y);
			lie.turned_by = lie.at;
			lie.dd = vec4(dot(base_ddx.xz, across_face), -base_ddx.y, dot(base_ddy.xz, across_face), -base_ddy.y);
		}
		float scale = DECODE_SCALE(control[3]);
		float angle = DECODE_ANGLE(control[3]);
		lie.angle = vec2(cos(angle), sin(angle));
		lie.at = rotate_vec2(lie.at * scale, lie.angle);
		lie.turned_by = rotate_vec2(lie.turned_by * scale, lie.angle);
		lie.dd *= scale;
		lie.far = smoothstep(dual_scale_near, dual_scale_far, eye_m);

		ground_picture a = ground_seen(first, lie);
		if (second < 0) {
			ground_add(first, a, 1.0, mat);
		} else {
			// Terrain3D's height blend: at each vertex the base by its height, the overlay by its
			// height where the base under it faces up
			ground_picture b = ground_seen(second, lie);
			float sharp = fma(56.0, blend_sharpness, 8.0);
			float across = normalize(base_ddx).y;
			float along = -normalize(base_ddy).y;
			vec4 a_up = clamp(across * a.normal_rough.x + along * a.normal_rough.z + corner_up * a.normal_rough.y, 0.0, 1.0);
			vec4 b_up = clamp(across * b.normal_rough.x + along * b.normal_rough.z + corner_up * b.normal_rough.y, 0.0, 1.0);
			vec4 alone = vec4(equal(t_id[0], t_id[1]));  // one ground twice: a base, whatever its overlay's share
			vec4 bases = corner * max(vec4(lessThan(over, vec4(1.0))), alone);
			vec4 overs = corner * vec4(greaterThan(over, vec4(0.0))) * (1.0 - alone);
			ground_add(first, a,
				dot(exp2(sharp * log2(corner + first_share + a.albedo_height.a)), bases * vec4(equal(t_id[0], ivec4(first))))
				+ dot(exp2(sharp * log2(corner + first_share + a.albedo_height.a * b_up)), overs * vec4(equal(t_id[1], ivec4(first)))), mat);
			ground_add(second, b,
				dot(exp2(sharp * log2(corner + second_share + b.albedo_height.a)), bases * vec4(equal(t_id[0], ivec4(second))))
				+ dot(exp2(sharp * log2(corner + second_share + b.albedo_height.a * a_up)), overs * vec4(equal(t_id[1], ivec4(second)))), mat);
		}
	}

"""


## Whether Terrain3D's `code` still has the lines this rewrites.
static func fits(code: String) -> bool:
	return code.contains(FROM_LINE) and code.find(TO_LINE) > code.find(FROM_LINE)


## `code` with the pictures read this way, `rim` (Map3DGroundBalk.RIM) ahead of them.
static func patch(code: String, rim: String) -> String:
	var from := code.find(FROM_LINE)
	var out := code.substr(0, from) + rim + STAGE + code.substr(code.find(TO_LINE))
	out = out.insert(out.find(FRAGMENT), FUNCTIONS)
	if out.contains(FIRST_LINE):
		out = out.replace(FIRST_LINE, "").replace(SECOND_LINE, FIRST_LINE + SECOND_LINE)
		for step: String in STEPS:
			out = out.replace(LOOK_UP % step, "ground_vertex(index_id, index[3], ivec2(%s))" % STEPS[step])
	return out


## Hand the ground `mat` (the patched Terrain3D material) the look's distance.
static func apply(mat: Object, look: Map3DGroundLook) -> void:
	mat.call("set_shader_param", "steep_blend_m", look.steep_blend_m)
