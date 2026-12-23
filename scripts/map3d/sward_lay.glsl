#[compute]
#version 450
// Lays one tile of tufts (Map3DSwardLay), once, when the tile is laid: where each tuft stands,
// how tall it grows and in what colour, read from Terrain3D's maps and the ground's own masks.
// Every vertex of a tuft reads these four texels and only adds what moves (the wind, the
// weather, the camera's reach): what a tuft is, is worked out once, not once per vertex a frame.

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

// the tiles' slots: d0 (foot from the tile's corner, height over it, blade 0..1), d1 (colour,
// corn), d2 (the ground's normal xz, lush, dry), d3 (the row's direction)
layout(set = 0, binding = 0, rgba32f) restrict writeonly uniform image2D d0;
layout(set = 0, binding = 1, rgba16f) restrict writeonly uniform image2D d1;
layout(set = 0, binding = 2, rgba16f) restrict writeonly uniform image2D d2;
layout(set = 0, binding = 3, rg16f) restrict writeonly uniform image2D d3;
layout(set = 0, binding = 4) uniform sampler2DArray height_maps;
layout(set = 0, binding = 5) uniform sampler2DArray control_maps;
layout(set = 0, binding = 6) uniform sampler2DArray color_maps;
layout(set = 0, binding = 7) uniform sampler2DArray albedo;
layout(set = 0, binding = 8) uniform sampler2D field_edges;
layout(set = 0, binding = 9) uniform sampler2D field_marks;
layout(set = 0, binding = 10) uniform sampler2D wood_map;
layout(set = 0, binding = 11) uniform sampler2D bare_map;
layout(set = 0, binding = 12, std430) restrict readonly buffer Params {
	vec4 kinds[32];  // by terrain texture: blade height, share covered, corn, dryness
	vec2 pack_origin;
	float gap;
	float min_h;
	float row_m;
	float sea_y;
	float region_size;
	int region_map_size;
	float vertex_spacing;
	float strip_m;
	float strip_shade;
	float wood_m_per_texel;
	float bare_m;
	int rows;
	int cols;
	int linear_color;  // 1: the colour maps, 1: the pictures, are read through their sRGB view
	int linear_albedo;
	int region_map[1024];
} P;

layout(push_constant, std430) uniform Tile {
	vec2 corner;
	float base_y;
	int slot;
	vec2 bare_at;  // the bare square's corner when the tile was laid
	vec2 pad;
} T;

float wx_hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float wx_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(wx_hash(i), wx_hash(i + vec2(1.0, 0.0)), u.x),
		mix(wx_hash(i + vec2(0.0, 1.0)), wx_hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

vec3 to_linear(vec3 c, int already) {
	return already == 1 ? c : mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

// A terrain vertex's texel and layer, -1 off the land.
ivec3 texel_of(vec2 v) {
	ivec2 r = ivec2(floor(v / P.region_size)) + P.region_map_size / 2;
	int layer = any(lessThan(r, ivec2(0))) || any(greaterThanEqual(r, ivec2(P.region_map_size))) ? -1
		: P.region_map[r.y * P.region_map_size + r.x] - 1;
	return ivec3(ivec2(mod(v, P.region_size)), layer);
}

float height_of(ivec3 t) { return t.z < 0 ? -100.0 : texelFetch(height_maps, t, 0).r; }

void main() {
	ivec2 c = ivec2(gl_GlobalInvocationID.xy);
	if (c.x >= P.rows || c.y >= P.rows) {
		return;
	}
	ivec2 at = ivec2(T.slot % P.cols, T.slot / P.cols) * P.rows + c;
	vec2 cell = round(T.corner / P.gap) + vec2(c);
	vec2 hc = mod(cell, 977.0);
	float r1 = wx_hash(hc + 0.13);
	float r2 = wx_hash(hc + 31.7);
	float r3 = wx_hash(hc + 77.1);
	float r4 = wx_hash(hc + 141.9);
	vec2 p = (cell + vec2(r1, r2)) * P.gap;
	vec2 b = floor(p / P.vertex_spacing);
	vec2 f = p / P.vertex_spacing - b;

	// what the four terrain vertices round it wear
	ivec3 t[4];
	uint ctl[4];
	float share[4] = {(1.0 - f.x) * (1.0 - f.y), f.x * (1.0 - f.y), (1.0 - f.x) * f.y, f.x * f.y};
	vec4 kind = vec4(0.0);
	for (int i = 0; i < 4; i++) {
		t[i] = texel_of(b + vec2(float(i & 1), float(i >> 1)));
		ctl[i] = t[i].z < 0 ? 0u : floatBitsToUint(texelFetch(control_maps, t[i], 0).r);
		kind += t[i].z < 0 ? vec4(0.0) : share[i] * mix(P.kinds[ctl[i] >> 27u & 0x1Fu], P.kinds[ctl[i] >> 22u & 0x1Fu],
			float(ctl[i] >> 14u & 0xFFu) / 255.0);
	}
	// thinner where less of the ground is covered, and there in patches
	float blade = kind.x * smoothstep(max(P.min_h, 0.15), max(P.min_h * 1.1, 0.4), kind.x)
		* step(r4, kind.y * mix(0.35 + 1.3 * smoothstep(0.35, 0.65, wx_noise(p / 11.0 + 5.0)), 1.0, kind.y));
	float is_corn = smoothstep(0.35, 0.65, kind.z);
	ivec2 fv = ivec2(round((p - P.pack_origin) / P.vertex_spacing));
	float strip = round(texelFetch(field_marks, fv, 0).r * 255.0);  // its direction, 0 unsown
	bool sown = texelFetch(field_edges, fv, 0).r * 255.0 >= 128.0 && strip > 0.0;
	float corn = sown ? is_corn : 0.0;
	float fa = (strip - 1.0) / 254.0 * 3.14159265;
	vec2 along_row = vec2(cos(fa), sin(fa));
	vec2 across_row = vec2(-along_row.y, along_row.x);
	if (corn > 0.5) {  // drawn to its row
		float a = dot(p, across_row);
		p += across_row * ((floor(a / P.row_m) + 0.5) * P.row_m - a + (r3 - 0.5) * P.row_m * 0.35);
		f = p / P.vertex_spacing - b;
	}
	float h00 = height_of(t[0]);
	float h10 = height_of(t[1]);
	float h01 = height_of(t[2]);
	float h11 = height_of(t[3]);
	float y = mix(mix(h00, h10, f.x), mix(h01, h11, f.x), f.y);
	vec3 n = normalize(vec3(mix(h00 - h10, h01 - h11, f.y), P.vertex_spacing, mix(h00 - h01, h10 - h11, f.x)));
	vec2 wood_uv = (p - P.pack_origin) / P.wood_m_per_texel / vec2(textureSize(wood_map, 0));
	float sward = wx_noise(p / 46.0) * 0.6 + wx_noise(p / 17.0 + 9.0) * 0.4;
	blade *= step(P.sea_y + 1.5, y)
		* (1.0 - smoothstep(0.3, 0.7, textureLod(wood_map, wood_uv, 0.0).r))
		* (1.0 - smoothstep(0.1, 0.6, textureLod(bare_map, (p - T.bare_at) / P.bare_m, 0.0).r))
		* smoothstep(0.3, 0.45, n.y) * (sown ? 1.0 : mix(1.0, 0.3, is_corn))  // a balk between fields stands low
		* mix((0.55 + 0.95 * sward) * (0.8 + 0.4 * r3), 0.93 + 0.14 * r3, corn);

	vec3 col = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		if (t[i].z < 0) { continue; }
		// a picture's smallest mip is its mean colour
		vec3 mean = mix(textureLod(albedo, vec3(0.5, 0.5, float(ctl[i] >> 27u & 0x1Fu)), 16.0).rgb,
			textureLod(albedo, vec3(0.5, 0.5, float(ctl[i] >> 22u & 0x1Fu)), 16.0).rgb,
			float(ctl[i] >> 14u & 0xFFu) / 255.0);
		col += share[i] * to_linear(mean, P.linear_albedo) * to_linear(texelFetch(color_maps, t[i], 0).rgb, P.linear_color);
	}
	if (sown) {  // each strip its own shade (Map3DGroundStrips)
		float sp = dot(p, across_row) / P.strip_m;
		float sa = dot(p, along_row) / (P.strip_m * 9.0);
		col *= 1.0 + P.strip_shade * (wx_hash(vec2(floor(sp), floor(sa + wx_hash(vec2(floor(sp), 3.7))))) - 0.5) * 2.0;
	}
	float lush = wx_noise(p / 70.0 + 3.0) * 0.6 + wx_noise(p / 23.0) * 0.4;

	imageStore(d0, at, vec4(p - T.corner, y - T.base_y, blade > 0.01 ? blade : 0.0));
	imageStore(d1, at, vec4(col, corn));
	imageStore(d2, at, vec4(n.x, n.z, lush, kind.w));
	imageStore(d3, at, vec4(along_row, 0.0, 0.0));
}
