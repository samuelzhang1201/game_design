shader_type spatial;
render_mode cull_disabled, specular_disabled;
// What stands on the ground up close (Map3DLayerSward): grass in tufts, corn in rows. Every
// tile is the same mesh, the same tuft in every cell; here a tuft finds its own place on a grid
// fixed in the world, and from Terrain3D's maps how high the ground is there, what grows on it
// (map3d_ground_kinds.csv) and in what colour. So it never moves when the view does, it costs no
// work to lay, and it is as green or as gold as the ground under it.
// VERTEX.xz is how far the blade leans by that height, VERTEX.y its height 0..1, NORMAL.xz the
// way across it, UV (half its width, its height), UV2 twice its tuft's cell in the tile plus its foot in the tuft.

// Terrain3D's own maps (Map3DLayerSward hands over their RIDs)
uniform highp sampler2DArray _height_maps : repeat_disable, filter_nearest;
uniform highp sampler2DArray _control_maps : repeat_disable, filter_nearest;
uniform highp sampler2DArray _color_maps : source_color, repeat_disable, filter_nearest;
uniform highp sampler2DArray _texture_array_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform float _region_size = 2048.0;
uniform int _region_map_size = 32;
uniform int _region_map[1024];
uniform float _vertex_spacing = 20.0;

uniform vec4 kinds[32];  // by terrain texture: blade height, share covered, corn, dryness
uniform vec2 pack_origin;
uniform float m_per_px = 50.0;
uniform float sea_y = 5.0;
uniform highp sampler2D field_edges : filter_nearest, repeat_disable;  // Map3DGroundBalk's: each field's strips
uniform sampler2D wood_map : filter_linear, repeat_disable;
uniform float wood_m_per_texel = 40.0;
uniform sampler2D bare_map : filter_linear, repeat_disable;  // roads, rivers, yards (Map3DSwardBare)
uniform vec2 bare_at;
uniform float bare_m = 1.0;

// the level (map3d_sward.csv)
uniform float gap = 1.4;
uniform float from_m = 0.0;
uniform float to_m = 300.0;
uniform float min_h = 0.0;  // ground whose blades are shorter is left bare
uniform float to_band = 0.2;  // the share of to_m it shrinks over

group_uniforms look;
uniform float tall = 4.5;          // a blade of height 1 (metres)
uniform float row_m = 2.6;         // between two rows of corn
uniform float strip_m = 15.0;      // the strips and their shades, as the ground's (ground_look.tres)
uniform float strip_shade = 0.5;
uniform float root_dark = 0.6;
uniform float tip_light = 1.0;
uniform float corn_tip_light = 1.12;
uniform float grass_sat = 0.82;
uniform float corn_sat = 0.95;
uniform float patchy = 0.24;       // lusher and thinner swards, lighter and darker
uniform float glow = 0.18;         // light through a blade
group_uniforms wind;
uniform float sway = 0.55;         // how far a gust lays a blade over
uniform float sheen = 0.4;         // and how much lighter it turns
uniform vec2 swell_m = vec2(52.0, 90.0);   // the broad gusts along and across the wind
uniform vec2 ripple_m = vec2(19.0, 27.0);  // the ripples in them
uniform float swell_mps = 11.0;
uniform float ripple_mps = 8.0;
group_uniforms;
uniform float wind_time = 0.0;
uniform vec2 wind_dir = vec2(1.0, 0.0);

// the weather, as the ground wears it (Map3DLayerWeather.dress)
uniform highp sampler2D weather_now : filter_linear, repeat_disable;
uniform highp sampler2D weather_next : filter_linear, repeat_disable;
uniform float weather_on = 0.0;
uniform float weather_blend = 0.0;
uniform float weather_step_px = 8.0;
uniform float weather_warp_m = 600.0;
uniform float weather_warp_scale_m = 3000.0;
uniform float weather_dim = 0.2;
uniform float weather_flat = 0.25;
uniform float weather_wet_dark = 0.22;
uniform vec4 weather_snow_color = vec4(0.91, 0.93, 0.94, 1.0);

varying vec3 v_tone;
varying vec3 v_up;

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

vec3 wx_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

// The wind at a place now, 0..1: broad swells with ripples in them, travelling down the wind.
float gust(vec2 p) {
	float down = dot(p, wind_dir);
	float side = dot(p, vec2(-wind_dir.y, wind_dir.x));
	float swell = wx_noise(vec2((down - wind_time * swell_mps) / swell_m.x, side / swell_m.y)) * 0.62
		+ wx_noise(vec2((down - wind_time * ripple_mps) / ripple_m.x, side / ripple_m.y + 4.0)) * 0.38;
	return smoothstep(0.22, 0.8, swell);
}

// A terrain vertex's texel and layer, -1 off the land.
ivec3 texel_of(vec2 v) {
	ivec2 r = ivec2(floor(v / _region_size)) + _region_map_size / 2;
	int layer = any(lessThan(r, ivec2(0))) || any(greaterThanEqual(r, ivec2(_region_map_size))) ? -1
		: _region_map[r.y * _region_map_size + r.x] - 1;
	return ivec3(ivec2(mod(v, _region_size)), layer);
}

float height_of(ivec3 t) { return t.z < 0 ? -100.0 : texelFetch(_height_maps, t, 0).r; }

void vertex() {
	vec2 corner = MODEL_MATRIX[3].xz;
	vec2 in_tile = round(UV2 * 0.5);
	vec2 tuft_foot = UV2 - in_tile * 2.0;
	vec2 cell = round(corner / gap) + in_tile;
	vec2 hc = mod(cell, 977.0);
	float r1 = wx_hash(hc + 0.13);
	float r2 = wx_hash(hc + 31.7);
	float r3 = wx_hash(hc + 77.1);
	float r4 = wx_hash(hc + 141.9);
	vec2 p = (cell + vec2(r1, r2)) * gap;
	vec2 b = floor(p / _vertex_spacing);
	vec2 f = p / _vertex_spacing - b;

	// Most tufts of a tile stand out of the level's reach or on bare ground: each question is
	// asked as soon as it can be, the dear ones of those still standing.
	float blade = step(distance(p, CAMERA_POSITION_WORLD.xz), to_m);
	// what the four terrain vertices round it wear
	ivec3 t[4];
	uint ctl[4];
	float share[4] = {(1.0 - f.x) * (1.0 - f.y), f.x * (1.0 - f.y), (1.0 - f.x) * f.y, f.x * f.y};
	vec4 kind = vec4(0.0);
	if (blade > 0.0) {
		for (int i = 0; i < 4; i++) {
			t[i] = texel_of(b + vec2(float(i & 1), float(i >> 1)));
			ctl[i] = t[i].z < 0 ? 0u : floatBitsToUint(texelFetch(_control_maps, t[i], 0).r);
			kind += t[i].z < 0 ? vec4(0.0) : share[i] * mix(kinds[ctl[i] >> 27u & 0x1Fu], kinds[ctl[i] >> 22u & 0x1Fu],
				float(ctl[i] >> 14u & 0xFFu) / 255.0);
		}
		// thinner where less of the ground is covered, and there in patches
		blade = r4 > kind.y * 1.65 ? 0.0 : tall * kind.x * smoothstep(max(min_h, 0.15), max(min_h * 1.1, 0.4), kind.x)
			* step(r4, kind.y * mix(0.35 + 1.3 * smoothstep(0.35, 0.65, wx_noise(p / 11.0 + 5.0)), 1.0, kind.y));
	}
	float is_corn = smoothstep(0.35, 0.65, kind.z);
	bool sown = false;
	float corn = 0.0;
	vec2 along_row = vec2(1.0, 0.0);
	vec2 across_row = vec2(0.0, 1.0);
	float h00, h10, h01, h11, y = 0.0;
	if (blade > 0.05) {
		vec4 fe = texelFetch(field_edges, ivec2(round((p - pack_origin) / _vertex_spacing)), 0);
		sown = fe.r * 255.0 >= 128.0 && fe.g > 0.0;
		corn = sown ? is_corn : 0.0;
		float fa = (round(fe.g * 255.0) - 1.0) / 254.0 * 3.14159265;
		along_row = vec2(cos(fa), sin(fa));
		across_row = vec2(-along_row.y, along_row.x);
		if (corn > 0.5) {  // drawn to its row
			float a = dot(p, across_row);
			p += across_row * ((floor(a / row_m) + 0.5) * row_m - a + (r3 - 0.5) * row_m * 0.35);
			f = p / _vertex_spacing - b;
		}
		h00 = height_of(t[0]);
		h10 = height_of(t[1]);
		h01 = height_of(t[2]);
		h11 = height_of(t[3]);
		y = mix(mix(h00, h10, f.x), mix(h01, h11, f.x), f.y);
		float far = distance(vec3(p.x, y, p.y), CAMERA_POSITION_WORLD);
		blade *= (1.0 - smoothstep(to_m * (1.0 - to_band), to_m, far))
			* (from_m > 0.0 ? smoothstep(from_m * 0.8, from_m, far) : 1.0) * step(sea_y + 1.5, y);
	}
	if (blade > 0.05) {
		vec2 wood_uv = (p - pack_origin) / wood_m_per_texel / vec2(textureSize(wood_map, 0));
		blade *= 1.0 - smoothstep(0.3, 0.7, textureLod(wood_map, wood_uv, 0.0).r);
		blade *= 1.0 - smoothstep(0.1, 0.6, textureLod(bare_map, (p - bare_at) / bare_m, 0.0).r);
	}
	vec4 wx = vec4(0.0);  // wet, mud, snow, overcast
	if (blade > 0.05 && weather_on > 0.0) {
		vec2 wq = p / weather_warp_scale_m;
		vec2 warp = vec2(wx_noise(wq), wx_noise(wq + vec2(17.3, 5.1))) * 2.0 - 1.0;
		vec2 wuv = (p + warp * weather_warp_m - pack_origin) / m_per_px / (weather_step_px * vec2(textureSize(weather_now, 0)));
		wx = mix(textureLod(weather_now, wuv, 0.0), textureLod(weather_next, wuv, 0.0), weather_blend);
		blade *= 1.0 - smoothstep(0.1, 0.75, wx.b);  // under as the snow lies
	}
	if (blade > 0.05) {
		vec3 n = normalize(vec3(mix(h00 - h10, h01 - h11, f.y), _vertex_spacing, mix(h00 - h01, h10 - h11, f.x)));
		float sward = wx_noise(p / 46.0) * 0.6 + wx_noise(p / 17.0 + 9.0) * 0.4;
		blade *= smoothstep(0.3, 0.45, n.y) * (sown ? 1.0 : mix(1.0, 0.3, is_corn))  // a balk between fields stands low
			* mix((0.55 + 0.95 * sward) * (0.8 + 0.4 * r3), 0.93 + 0.14 * r3, corn);
		vec3 col = vec3(0.0);
		for (int i = 0; i < 4; i++) {
			if (t[i].z < 0) { continue; }
			// a picture's smallest mip is its mean colour
			vec3 mean = mix(textureLod(_texture_array_albedo, vec3(0.5, 0.5, float(ctl[i] >> 27u & 0x1Fu)), 16.0).rgb,
				textureLod(_texture_array_albedo, vec3(0.5, 0.5, float(ctl[i] >> 22u & 0x1Fu)), 16.0).rgb,
				float(ctl[i] >> 14u & 0xFFu) / 255.0);
			col += share[i] * mean * texelFetch(_color_maps, t[i], 0).rgb;
		}
		if (sown) {  // each strip its own shade (Map3DGroundStrips)
			float sp = dot(p, across_row) / strip_m;
			float sa = dot(p, along_row) / (strip_m * 9.0);
			col *= 1.0 + strip_shade * (wx_hash(vec2(floor(sp), floor(sa + wx_hash(vec2(floor(sp), 3.7))))) - 0.5) * 2.0;
		}

		float u = UV.y;
		float down = dot(p, wind_dir);
		float swell = gust(p);
		float bend = (0.12 + sway * swell + sin(wind_time * (1.5 + r3) + r1 * 6.28 + down * 0.08) * 0.06) * mix(1.0, 0.55, corn);

		float ang = r3 * 6.2831853;
		mat2 turn = mat2(vec2(cos(ang), sin(ang)), vec2(-sin(ang), cos(ang)));
		vec2 foot = corn > 0.5 ? along_row * tuft_foot.x * gap + across_row * tuft_foot.y * row_m * 0.3 : turn * tuft_foot * gap;
		// a blade tapers to its tip; a stalk of corn stays thin and carries an ear
		float prof = mix(1.0 - u * u, u < 0.5 ? 0.45 : (u < 0.9 ? 1.25 : 0.0), corn);
		vec2 lean = turn * (VERTEX.xz * mix(1.0, 0.5, corn) + NORMAL.xz * UV.x * prof) + wind_dir * bend * blade * u * u;
		VERTEX = vec3(p.x - corner.x + foot.x + lean.x,
			y - MODEL_MATRIX[3].y + dot(foot, -n.xz / n.y) + VERTEX.y * blade * (1.0 - 0.35 * bend * bend * u) - 0.12 * step(u, 0.01),
			p.y - corner.y + foot.y + lean.y);

		float lush = wx_noise(p / 70.0 + 3.0) * 0.6 + wx_noise(p / 23.0) * 0.4;
		col *= mix(1.0 - patchy, 1.0 + patchy, lush);
		col *= mix(vec3(1.0), vec3(1.12, 1.03, 0.8), smoothstep(0.55, 0.85, lush) * 0.5 * (1.0 - corn));
		col *= mix(vec3(1.0), vec3(1.25, 1.1, 0.85), kind.w * (0.5 + 0.5 * r2));
		col = mix(vec3(luma(col)), col, mix(grass_sat, corn_sat, corn)) * mix(vec3(0.97, 1.0, 1.08), vec3(0.93), corn);
		col *= mix(root_dark, mix(tip_light, corn_tip_light, corn), u) * (1.0 + sheen * (swell - 0.4) * u) * (0.94 + 0.12 * r2);
		col *= 1.0 - wx.r * weather_wet_dark;
		col = mix(col, wx_linear(weather_snow_color.rgb), smoothstep(0.05, 0.6, wx.b) * u);
		col = mix(col, vec3(luma(col)), wx.a * weather_flat) * (1.0 - wx.a * weather_dim);
		v_tone = col;
		v_up = normalize(n + vec3(wind_dir.x, 0.0, wind_dir.y) * (swell - 0.4) * 0.35 * u);
	} else {
		VERTEX = vec3(0.0);  // nothing grows here: no triangle
		v_tone = vec3(0.0);
		v_up = vec3(0.0, 1.0, 0.0);
	}
}

void fragment() {
	NORMAL = normalize((VIEW_MATRIX * vec4(v_up, 0.0)).xyz);  // lit as the ground it stands on
	ALBEDO = v_tone;
	ROUGHNESS = 1.0;
	BACKLIGHT = v_tone * glow;
}
