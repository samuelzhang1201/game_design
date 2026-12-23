// A settlement's streets, lanes and market (Map3DLayerStreets), one mesh laid here on the ground.
// Everything is drawn from the place in the world, not along the street, so where two streets
// cross one runs into the other without a seam. Trodden earth is the roads' own texture, darker
// where it stays damp and in the two ruts of a cart street (COLOR.g); a paved market (COLOR.r)
// has cobbles, worn away at its edges and in patches. The weather is the houses' own.
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_disabled, world_vertex_coords;

uniform sampler2D surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 earth_tint = vec3(1.02, 0.97, 0.88);
uniform vec4 earth_far : source_color = vec4(0.41, 0.34, 0.24, 1.0);
uniform float tile_m = 18.0;
uniform vec4 stone_a : source_color = vec4(0.6, 0.55, 0.47, 1.0);
uniform vec4 stone_b : source_color = vec4(0.45, 0.41, 0.36, 1.0);
uniform vec4 joint : source_color = vec4(0.27, 0.22, 0.16, 1.0);
uniform float stone_m = 0.75;
uniform float soft_m = 1.6;
uniform float ragged_m = 1.5;
uniform float rut_m = 1.7;  // a wheel's distance from the middle
uniform float rut_dark = 0.2;
uniform float lift_px = 1.5;
uniform float pull_m = 0.4;
uniform float px_per_dist = 0.001;
uniform float view_m = 4000.0;
#include "res://scripts/map3d/terrain_ground.gdshaderinc"

uniform highp sampler2D weather_now : filter_linear, repeat_disable;
uniform highp sampler2D weather_next : filter_linear, repeat_disable;
uniform float weather_on = 0.0;
uniform float weather_blend = 0.0;
uniform vec2 weather_origin = vec2(0.0);
uniform float weather_m_per_px = 50.0;
uniform float weather_step_px = 8.0;
uniform float weather_roof_snow = 0.85;
uniform float weather_wet_dark = 0.22;
global uniform float night_lamps;
uniform float night_grey = 0.75;

varying vec3 world_pos;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

// The stone at q: x how far to the joint, y which stone.
vec2 cobble(vec2 q) {
	vec2 cell = floor(q);
	float near = 9.0;
	float next = 9.0;
	float id = 0.0;
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			vec2 c = cell + vec2(float(x), float(y));
			float h = hash(c + 7.7);
			float d = distance(q, c + 0.5 + 0.32 * vec2(cos(h * 6.283), sin(h * 6.283)));
			if (d < near) {
				next = near;
				near = d;
				id = h;
			} else {
				next = min(next, d);
			}
		}
	}
	return vec2(next - near, id);
}

void vertex() {
	vec3 g = ground(VERTEX.xz);
	VERTEX.y = g.x;
	NORMAL = normalize(vec3(-g.y, 1.0, -g.z));
	world_pos = VERTEX;
	float dist = length(world_pos - CAMERA_POSITION_WORLD);
	VERTEX.y += lift_px * dist * px_per_dist;
	VERTEX += (CAMERA_POSITION_WORLD - VERTEX) / dist * min(pull_m, dist * 0.5);
}

void fragment() {
	vec2 p = world_pos.xz;
	vec2 from_edge = min(UV, UV2 - UV);
	float e = min(from_edge.x, from_edge.y) + (noise(p * 0.16) - 0.7) * ragged_m + (noise(p * 0.7) - 0.5) * ragged_m * 0.5;
	float core = smoothstep(0.0, soft_m, e);
	float px = max(length(dFdx(p)), length(dFdy(p)));
	float damp = noise(p * 0.045 + 31.0);
	vec3 c = mix(texture(surface, p / tile_m).rgb * earth_tint, earth_far.rgb, smoothstep(1.0, 4.0, px));
	c *= 0.82 + 0.3 * damp;
	float wheel = abs(abs(UV.y - UV2.y * 0.5) - rut_m + (noise(p * 0.09 + 5.0) - 0.5) * 1.2);
	c *= 1.0 - rut_dark * COLOR.g * (1.0 - smoothstep(0.1, 0.65, wheel)) * smoothstep(0.25, 0.6, noise(p * 0.2 + 9.0));
	if (COLOR.r > 0.0) {
		float left = smoothstep(1.0, 4.5, e) * (1.0 - 0.85 * smoothstep(0.62, 0.8, noise(p * 0.11 + 17.0)));
		vec3 mean = mix(stone_a.rgb, stone_b.rgb, 0.5) * 0.92;
		vec3 s = mean;
		float w = px / stone_m;
		if (w < 0.6) {
			vec2 q = cobble(p / stone_m);
			float top = smoothstep(0.04, 0.22 + w, q.x);
			s = mix(joint.rgb, mix(stone_b.rgb, stone_a.rgb, q.y) * (0.85 + 0.25 * top), top);
			s = mix(s, mean, smoothstep(0.2, 0.6, w));
		}
		c = mix(c, s * (0.88 + 0.2 * damp), left * COLOR.r);
	}
	ALPHA = core * (1.0 - smoothstep(0.7, 1.0, length(world_pos - CAMERA_POSITION_WORLD) / view_m));
	if (weather_on > 0.0) {
		vec2 uv = ((p - weather_origin) / weather_m_per_px) / (weather_step_px * vec2(textureSize(weather_now, 0)));
		vec4 wx = mix(texture(weather_now, uv), texture(weather_next, uv), weather_blend);
		c *= 1.0 - wx.r * weather_wet_dark;
		// feet keep a street half open in the snow
		ALPHA *= 1.0 - clamp(wx.b * weather_roof_snow, 0.0, 1.0) * mix(1.0, 0.6, smoothstep(1.0, 3.0, e));
	}
	ALBEDO = mix(c, vec3(dot(c, vec3(0.3, 0.6, 0.1))) * 0.8, night_grey * night_lamps);
	ROUGHNESS = 1.0;
}
