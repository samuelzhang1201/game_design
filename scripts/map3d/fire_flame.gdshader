// A flame (Map3DLayerFires), one instance a fire, its basis scaled to its height: a card that
// stands upright and turns to the camera, the flame drawn on it from moving noise, in a soft halo.
// It comes up at dusk with the towns' lamps (the global `night_lamps`), each fire in its own time
// (INSTANCE_CUSTOM.x, 0..1; y is 1 for a lesser flame of a fire, fainter and without a halo of its own), and far away it never shrinks under `min_px`, so a town still
// glimmers. One carried by a figure (`carried`) is drawn over the houses as he is. Rain beats it down (the houses' weather_* uniforms).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled, fog_disabled;

#include "res://scenes/map3d/materials/figure_front.gdshaderinc"

global uniform float night_lamps;
// A flame of its own (no MultiMesh): how far it burns, its own time, whether a figure carries it.
instance uniform float lit = 1.0;
instance uniform float own_phase = 0.0;
instance uniform float carried = 0.0;
uniform vec4 core : source_color = vec4(1.0, 0.86, 0.5, 1.0);
uniform vec4 body : source_color = vec4(1.0, 0.42, 0.07, 1.0);
uniform float energy = 2.6;
uniform float halo = 0.16;
uniform float speed = 1.5;
uniform float min_px = 7.0;

uniform highp sampler2D weather_now : filter_linear, repeat_disable;
uniform highp sampler2D weather_next : filter_linear, repeat_disable;
uniform float weather_on = 0.0;
uniform float weather_blend = 0.0;
uniform vec2 weather_origin = vec2(0.0);
uniform float weather_m_per_px = 50.0;
uniform float weather_step_px = 8.0;
uniform float weather_wet_dark = 0.22;

// the card is this many times the flame's height, to hold its halo
const float CARD = 3.2;

varying float phase;
varying float burn;
varying float ring;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	phase = INSTANCE_CUSTOM.x + own_phase;
	ring = 1.0 - INSTANCE_CUSTOM.y;
	float wet = 0.0;
	if (weather_on > 0.0) {
		vec2 at = ((MODEL_MATRIX[3].xz - weather_origin) / weather_m_per_px) / (weather_step_px * vec2(textureSize(weather_now, 0)));
		wet = mix(texture(weather_now, at).r, texture(weather_next, at).r, weather_blend);
	}
	burn = smoothstep(phase * 0.6, phase * 0.6 + 0.4, night_lamps) * (1.0 - 0.45 * clamp(wet, 0.0, 1.0)) * lit;
	float tall = length(MODEL_MATRIX[1].xyz) * lit * (1.0 - 0.3 * clamp(wet, 0.0, 1.0));
	vec3 foot = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	float px_m = 2.0 * -foot.z / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	tall = max(tall, min_px * px_m);
	// upright, as far as the camera's height lets it be seen
	vec3 up = normalize(mix((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, vec3(0.0, 1.0, 0.0), 0.5));
	vec3 centre = foot + up * tall * 0.45;
	centre -= normalize(centre) * tall * 0.3;
	VERTEX = centre + (vec3(1.0, 0.0, 0.0) * VERTEX.x + up * VERTEX.y) * tall * CARD;
	NORMAL = vec3(0.0, 0.0, 1.0);
	if (burn <= 0.0) {
		VERTEX = vec3(0.0, 0.0, 1.0);
	}
	POSITION = carried > 0.5 ? figure_front_position(VERTEX, PROJECTION_MATRIX, tall) : PROJECTION_MATRIX * vec4(VERTEX, 1.0);
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(CARD, -CARD);  // in flame heights, y up, the flame from -0.45 to 0.55
	float h = clamp(p.y + 0.45, 0.0, 1.2);
	float t = TIME * speed + phase * 40.0;
	float sway = (noise(vec2(p.y * 2.2 - t * 1.6, phase * 9.0)) - 0.5) * 0.42 * h;
	float lick = noise(vec2((p.x + sway) * 6.0 + phase * 17.0, p.y * 3.2 - t * 2.4));
	float wide = 0.27 * sqrt(clamp(h * 5.0, 0.0, 1.0)) * (1.0 - smoothstep(0.1, 1.05, h + (lick - 0.5) * 0.55));
	float in_flame = smoothstep(0.0, 0.09, wide - abs(p.x + sway)) * step(-0.45, p.y);
	float hot = smoothstep(0.03, 0.17, wide - abs(p.x + sway)) * (1.0 - 0.6 * h);
	float glow = pow(max(1.0 - length(p) / (CARD * 0.5), 0.0), 2.6) * halo * ring * (0.9 + 0.2 * sin(t * 5.0));
	ALBEDO = (mix(body.rgb, core.rgb, hot) * in_flame * energy * mix(0.3, 1.0, ring) + body.rgb * glow) * burn;
}
