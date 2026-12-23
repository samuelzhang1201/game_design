// A town's walls, gates and towers (Map3DWallMasonry), their stone and their slate: one picture
// laid in metres along each face and down it, so no joint shows and every course lies level. Over it, by the metre and never twice the same: broad
// patches of older and newer stone, the damp foot, moss on what faces the sky, and rain's streaks
// under the battlements' course. The weather is the houses' own (house_surface.gdshader's
// weather_* uniforms, set by Map3DLayerWeather).
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D stone : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// The picture's heights, white standing out. Near the camera the stones are carved to them: the
// ray is followed `relief_m` metres into the face, so that joints lie deep and stones hide each
// other; gone by relief_far_m.
uniform sampler2D stone_height : filter_linear_mipmap, repeat_enable;
uniform float relief_m = 0.3;
uniform float relief_near_m = 260.0;
uniform float relief_far_m = 520.0;
uniform float tile_m = 7.0;
uniform vec4 tint : source_color = vec4(1.0);
uniform float normal_depth = 1.2;
// how dark a joint lies, and the heights between which it ends
uniform float joint_dark = 0.5;
uniform float joint_low = 0.2;
uniform float joint_high = 0.5;
uniform float roughness = 0.93;
// the patches: how far they go to either side, and their size
uniform float patch_gain = 0.22;
uniform float patch_m = 17.0;
uniform vec4 damp : source_color = vec4(0.5, 0.5, 0.4, 1.0);
uniform float damp_m = 4.0;
uniform vec4 moss : source_color = vec4(0.27, 0.31, 0.15, 1.0);
uniform float moss_mix = 0.45;
uniform float streak = 0.35;
uniform float streak_len_m = 7.0;

// Windows by night: a face with COLOR.a under 1 is one, lit by the shader global `night_lamps`.
global uniform float night_lamps;
uniform vec4 lamp_color : source_color = vec4(1.0, 0.54, 0.12, 1.0);
uniform float lamp_energy = 3.0;

uniform highp sampler2D weather_now : filter_linear, repeat_disable;
uniform highp sampler2D weather_next : filter_linear, repeat_disable;
uniform float weather_on = 0.0;
uniform float weather_blend = 0.0;
uniform vec2 weather_origin = vec2(0.0);
uniform float weather_m_per_px = 50.0;
uniform float weather_step_px = 8.0;
uniform vec4 weather_snow_color : source_color = vec4(0.91, 0.93, 0.94, 1.0);
uniform float weather_roof_snow = 0.85;
uniform float weather_wet_dark = 0.22;
// the least a face looks up (its normal's y) for snow to begin to lie on it
uniform float snow_steep = 0.3;

// A quay's walk (Map3DQuays), just under its wall's top, is laid with cobbles this wide; 0: none.
uniform float cobble_m = 0.0;
uniform vec4 cobble_a : source_color = vec4(0.6, 0.55, 0.47, 1.0);
uniform vec4 cobble_b : source_color = vec4(0.45, 0.41, 0.36, 1.0);
uniform vec4 cobble_joint : source_color = vec4(0.27, 0.22, 0.16, 1.0);
#include "res://scripts/map3d/cobble.gdshaderinc"

const float RELIEF_STEPS = 12.0;

varying vec3 w_pos;
varying vec3 w_up;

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
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_up = NORMAL;
}

void fragment() {
	float high = UV2.x;
	vec2 uv = UV / tile_m;
	float deep = relief_m * (1.0 - smoothstep(relief_near_m, relief_far_m, -VERTEX.z));
	float height = 1.0;
	if (deep > 0.0) {
		vec3 to_eye = normalize(-VERTEX);
		// BINORMAL points up the picture, against UV.y
		vec3 ray = vec3(dot(to_eye, TANGENT), -dot(to_eye, BINORMAL), max(dot(to_eye, NORMAL), 0.25));
		vec2 stride = -ray.xy / ray.z * deep / tile_m / RELIEF_STEPS;
		vec2 dx = dFdx(uv);
		vec2 dy = dFdy(uv);
		float at = 1.0;
		float before = 1.0;
		height = textureGrad(stone_height, uv, dx, dy).r;
		for (float k = 0.0; k < RELIEF_STEPS && height < at; k += 1.0) {
			before = height - at;
			at -= 1.0 / RELIEF_STEPS;
			uv += stride;
			height = textureGrad(stone_height, uv, dx, dy).r;
		}
		if (at < 1.0) {  // between the last two steps
			float past = height - at;
			uv -= stride * clamp(past / max(past - before, 0.001), 0.0, 1.0);
		}
	} else {
		height = texture(stone_height, uv).r;
	}
	vec3 c = texture(stone, uv).rgb * tint.rgb;
	c *= mix(joint_dark, 1.0, smoothstep(joint_low, joint_high, height));
	NORMAL_MAP = texture(stone_normal, uv).rgb;
	NORMAL_MAP_DEPTH = normal_depth;
	float moss_here = moss_mix;
	if (cobble_m > 0.0 && w_up.y > 0.9 && UV2.y < -0.04) {
		c = cobbles(w_pos.xz, cobble_m, max(length(dFdx(w_pos.xz)), length(dFdy(w_pos.xz))), cobble_a.rgb, cobble_b.rgb, cobble_joint.rgb);
		NORMAL_MAP_DEPTH = 0.0;
		moss_here = 0.0;  // feet keep it off
	}
	float older = 0.65 * noise(UV / patch_m) + 0.35 * noise(UV / (patch_m * 0.31) + 7.0);
	c *= 1.0 + patch_gain * (older * 2.0 - 1.0);
	float edge = damp_m * (0.4 + 1.2 * noise(vec2(UV.x / 7.0, 3.1)));
	c = mix(c * damp.rgb, c, smoothstep(0.0, edge, high));
	float run = noise(vec2(UV.x / 1.3, 11.3)) * noise(vec2(UV.x / 5.1, 5.9));
	float below = clamp(1.0 + (UV2.y + 0.6) / (streak_len_m * (0.5 + run)), 0.0, 1.0) * step(UV2.y, -0.6);
	c *= 1.0 - streak * smoothstep(0.18, 0.45, run) * below;
	float sky = smoothstep(0.5, 0.9, w_up.y);
	c = mix(c, moss.rgb * (0.6 + 0.8 * dot(c, vec3(0.33))), moss_here * sky * smoothstep(0.35, 0.65, noise(UV / 3.0)));
	c *= COLOR.rgb;
	if (weather_on > 0.0) {
		vec2 at = ((w_pos.xz - weather_origin) / weather_m_per_px) / (weather_step_px * vec2(textureSize(weather_now, 0)));
		vec4 wx = mix(texture(weather_now, at), texture(weather_next, at), weather_blend);
		c *= 1.0 - wx.r * weather_wet_dark;
		c = mix(c, weather_snow_color.rgb, clamp(wx.b * smoothstep(snow_steep, snow_steep + 0.35, w_up.y + 0.3 * (noise(UV / 1.7) - 0.5)) * weather_roof_snow, 0.0, 1.0));
	}
	EMISSION = lamp_color.rgb * lamp_energy * night_lamps * (1.0 - COLOR.a);
	ALBEDO = c;
	ROUGHNESS = roughness;
	SPECULAR = 0.3;
}
