shader_type spatial;
render_mode cull_disabled, specular_disabled;
// What stands on the ground up close (Map3DLayerSward): grass in tufts, corn in rows. Every
// tile is the same mesh, the same tuft in every cell. What each tuft is (where it stands, how
// tall, in what colour) was worked out once when its tile was laid (sward_lay.glsl, into the
// level's four textures at the tile's slot); here a vertex reads it back and adds only what moves:
// the wind, the weather and the eye's reach.
// VERTEX.xz is how far the blade leans by that height, VERTEX.y its height 0..1, NORMAL.xz the
// way across it, UV (half its width, its height), UV2 twice its tuft's cell in the tile plus its foot in the tuft.

// the tufts of every tile laid (Map3DSwardLay), a slot a tile
uniform highp sampler2D d0 : filter_nearest, repeat_disable;  // foot from the tile's corner, height over it, blade
uniform sampler2D d1 : filter_nearest, repeat_disable;  // colour, corn
uniform sampler2D d2 : filter_nearest, repeat_disable;  // the ground's normal xz, lush, dry
uniform sampler2D d3 : filter_nearest, repeat_disable;  // the row's direction
uniform int cols = 16;  // slots a row in them
instance uniform int slot = 0;

// the level (map3d_sward.csv)
uniform float gap = 1.4;
uniform float from_m = 0.0;
uniform float to_m = 300.0;
uniform float to_band = 0.2;  // the share of to_m it shrinks over

group_uniforms look;
uniform float tall = 4.5;          // a blade of height 1 (metres)
uniform float row_m = 2.6;         // between two rows of corn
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
uniform vec2 pack_origin;
uniform float m_per_px = 50.0;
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

void vertex() {
	vec2 corner = MODEL_MATRIX[3].xz;
	vec2 in_tile = round(UV2 * 0.5);
	vec2 tuft_foot = UV2 - in_tile * 2.0;
	int rows = int(round(float(textureSize(d0, 0).x) / float(cols)));
	ivec2 at = ivec2(slot % cols, slot / cols) * rows + ivec2(in_tile);
	vec4 stand = texelFetch(d0, at, 0);
	vec2 p = corner + stand.xy;
	float y = MODEL_MATRIX[3].y + stand.z;
	float far = distance(vec3(p.x, y, p.y), CAMERA_POSITION_WORLD);
	float blade = stand.w * tall * (1.0 - smoothstep(to_m * (1.0 - to_band), to_m, far))
		* (from_m > 0.0 ? smoothstep(from_m * 0.8, from_m, far) : 1.0);
	vec4 wx = vec4(0.0);  // wet, mud, snow, overcast
	if (blade > 0.05 && weather_on > 0.0) {
		vec2 wq = p / weather_warp_scale_m;
		vec2 warp = vec2(wx_noise(wq), wx_noise(wq + vec2(17.3, 5.1))) * 2.0 - 1.0;
		vec2 wuv = (p + warp * weather_warp_m - pack_origin) / m_per_px / (weather_step_px * vec2(textureSize(weather_now, 0)));
		wx = mix(textureLod(weather_now, wuv, 0.0), textureLod(weather_next, wuv, 0.0), weather_blend);
		blade *= 1.0 - smoothstep(0.1, 0.75, wx.b);  // under as the snow lies
	}
	if (blade > 0.05) {
		vec4 tone = texelFetch(d1, at, 0);
		vec4 ground = texelFetch(d2, at, 0);
		vec2 along_row = texelFetch(d3, at, 0).xy;
		vec2 across_row = vec2(-along_row.y, along_row.x);
		vec3 n = vec3(ground.x, sqrt(max(1.0 - dot(ground.xy, ground.xy), 0.0)), ground.y);
		vec3 col = tone.rgb;
		float corn = tone.a;
		float lush = ground.z;
		vec2 hc = mod(round(corner / gap) + in_tile, 977.0);
		float r1 = wx_hash(hc + 0.13);
		float r2 = wx_hash(hc + 31.7);
		float r3 = wx_hash(hc + 77.1);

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
		VERTEX = vec3(stand.x + foot.x + lean.x,
			stand.z + dot(foot, -n.xz / n.y) + VERTEX.y * blade * (1.0 - 0.35 * bend * bend * u) - 0.12 * step(u, 0.01),
			stand.y + foot.y + lean.y);

		col *= mix(1.0 - patchy, 1.0 + patchy, lush);
		col *= mix(vec3(1.0), vec3(1.12, 1.03, 0.8), smoothstep(0.55, 0.85, lush) * 0.5 * (1.0 - corn));
		col *= mix(vec3(1.0), vec3(1.25, 1.1, 0.85), ground.w * (0.5 + 0.5 * r2));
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
