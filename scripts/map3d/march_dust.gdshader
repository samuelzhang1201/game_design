// The dust a marching column raises (Map3DLayerDust): one soft camera-facing puff per MultiMesh
// instance. Its transform holds the ground it rose from, its size (x scale) and its tail (y
// scale), world metres, and 2 for the cloud behind the column, 1 for a puff at the feet (z scale);
// INSTANCE_CUSTOM the column's run when it rose, a 0..1 seed, how much the ground gave, and how
// white (snow's powder). Its age is the run since it rose over its tail, so nothing is
// written again as it swells, climbs, drifts down the wind and thins to nothing. Its billows are
// one tiling noise, lit from the sun's side; where it meets the ground or a house it fades softly
// over `soft_share` of its size (the depth buffer) instead of cutting a line. What it costs is the screen it covers: so the quad
// ends where the puff does (REACH), and no haze is worked out for it (it is seen from near only).
shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, world_vertex_coords;

// tiling noise, light where a billow stands out
uniform sampler2D billows : hint_default_white, filter_linear_mipmap, repeat_enable;
// how much of the noise one puff wears, and how far it rolls over its life
uniform float billow_scale = 0.19;
uniform float billow_roll = 0.2;
// how ragged the puff's edge is (0 a round disc)
uniform float ragged : hint_range(0.0, 2.0) = 0.85;
// its side toward the sun and its side away: earth's, and snow's
uniform vec4 earth_lit : source_color = vec4(0.69, 0.6, 0.465, 1.0);
uniform vec4 earth_shade : source_color = vec4(0.43, 0.355, 0.255, 1.0);
uniform vec4 snow_lit : source_color = vec4(0.89, 0.91, 0.94, 1.0);
uniform vec4 snow_shade : source_color = vec4(0.7, 0.75, 0.82, 1.0);
// how hard the sun's side parts from the other
uniform float relief = 2.6;
uniform float feet_opacity : hint_range(0.0, 1.0) = 0.62;
uniform float cloud_opacity : hint_range(0.0, 1.0) = 0.8;
// the share of its life it takes to rise in (a puff never pops in)
uniform float rise_in : hint_range(0.0, 1.0) = 0.06;
// its size at birth and at the end of its life, shares of its scale
uniform float start_scale = 0.55;
uniform float end_scale = 1.6;
// how high it climbs over its life, and where it starts, shares of its scale
uniform float climb = 0.45;
uniform float lift = 0.4;
// how far the wind carries it over its life: the cloud's, the feet's (shares of `drift_m`)
uniform float drift_cloud = 0.9;
uniform float drift_feet = 0.15;
uniform float soft_share = 0.15;
// set by the layer: the wind over one piece height, the way to the sun, its light
uniform vec2 drift_m = vec2(0.0);
uniform vec3 sun_to = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_color = vec3(1.0);
uniform sampler2D depth_tex : hint_depth_texture, filter_linear, repeat_disable;
// the column's run now
instance uniform float run = 0.0;

varying flat float v_white;
varying flat vec2 v_seed;  // where on the noise it lies
varying flat vec2 v_sun;  // the way to the sun across the puff's face
varying flat float v_alpha;
varying flat float v_size;

// where a puff has thinned to nothing, a share of its half size
const float REACH = 0.85;

void vertex() {
	float size = length(MODEL_MATRIX[0].xyz);
	float tail = length(MODEL_MATRIX[1].xyz);
	float age = (run - INSTANCE_CUSTOM.x) / max(tail, 0.001);
	float cloud = length(MODEL_MATRIX[2].xyz) - 1.0;
	float grow = 1.0 - (1.0 - age) * (1.0 - age);  // eases out: quick at first
	v_size = size * mix(start_scale, end_scale, grow);
	v_white = INSTANCE_CUSTOM.w;
	v_seed = vec2(INSTANCE_CUSTOM.y * 37.0, INSTANCE_CUSTOM.y * 91.0 - age * billow_roll);
	v_alpha = smoothstep(0.0, rise_in, age) * pow(clamp(1.0 - age, 0.0, 1.0), mix(1.0, 1.35, cloud))
		* mix(feet_opacity, cloud_opacity, cloud) * INSTANCE_CUSTOM.z;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	v_sun = vec2(dot(sun_to, right), -dot(sun_to, up));
	vec3 at = MODEL_MATRIX[3].xyz + vec3(0.0, size * (lift + climb * grow), 0.0);
	at.xz += drift_m * age * mix(drift_feet, drift_cloud, cloud);
	vec2 corner = (UV * 2.0 - 1.0) * REACH;
	// settled, or not yet risen: no pixel of it is drawn
	float there = (age > 0.0 && age < 1.0) ? 0.5 * v_size : 0.0;
	VERTEX = at + (right * corner.x - up * corner.y) * there;
}

void fragment() {
	vec2 p = (UV * 2.0 - 1.0) * REACH;
	float r = length(p);
	vec2 q = p * billow_scale + v_seed;
	float n = texture(billows, q).r;
	float lit = clamp((n - texture(billows, q + v_sun * 0.05).r) * relief + 0.5 - p.y * 0.2, 0.0, 1.0);
	float body = smoothstep(0.0, 0.6, (n - 0.5) * ragged + 0.75 - r * 0.9) * (1.0 - smoothstep(0.6, REACH, r));
	// soft where it meets the scene
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float gap = VERTEX.z - behind.z / behind.w;
	float soft = clamp(gap / max(soft_share * v_size, 0.001), 0.0, 1.0);
	ALBEDO = mix(mix(earth_shade.rgb, earth_lit.rgb, lit), mix(snow_shade.rgb, snow_lit.rgb, lit), v_white) * sun_color;
	ALPHA = clamp(body * soft * v_alpha, 0.0, 1.0);
}
