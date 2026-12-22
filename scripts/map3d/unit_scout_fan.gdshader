// A marching crown unit's scouting fan on the 3D map's ground (spec
// 2026-10-14-unit-clearance-and-scouting-design (d); Map3DUnitScout): a faint
// pale fill over the whole sector, feathered at the apex and the rim, and a
// brighter wedge sweeping back and forth across it like a lookout's glance.
// UV.x is the share of the arc, -1..1 (the heading is 0); UV.y the share of
// the radius, 0..1: every fan is one lattice of them, laid here on the ground
// under it (Terrain3D's own heights). The look is the .tres; `half_arc`
// (radians), `radius` (metres) and `phase` are per fan instance uniforms (the
// phase hashed from the regiment's code).
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, blend_mix;

uniform vec4 colour : source_color = vec4(1.0, 0.95, 0.8, 1.0);
// the fill's alpha over the whole arc
uniform float fill_alpha : hint_range(0.0, 1.0) = 0.06;
// the sweeping wedge's alpha at its brightest
uniform float wedge_alpha : hint_range(0.0, 1.0) = 0.18;
// the wedge's half width, in degrees
uniform float wedge_width_deg : hint_range(0.5, 30.0) = 5.0;
// the share of the radius over which the fill rises from the apex / falls off at the rim
uniform float apex_feather : hint_range(0.0, 1.0) = 0.12;
uniform float rim_feather : hint_range(0.0, 1.0) = 0.3;
// the share of the arc, at either side, over which the fill falls off
uniform float edge_feather : hint_range(0.0, 1.0) = 0.1;
// A soft outer arc keeps the coverage readable over patterned terrain.
uniform float rim_alpha : hint_range(0.0, 1.0) = 0.0;
uniform float rim_width : hint_range(0.001, 0.2) = 0.04;
// seconds for the wedge to sweep there and back
uniform float period_s : hint_range(0.5, 20.0) = 3.5;

// the ground, handed over by Map3DUnitScout.ground_of: Terrain3D's height maps, a layer a region
uniform highp sampler2DArray height_maps : filter_nearest, repeat_disable;
uniform int region_map[1024];  // a region's layer plus one, 0 for none
uniform int region_map_size = 32;
uniform float region_size = 1024.0;  // terrain vertices a side
uniform float vertex_spacing = 1.0;
uniform float sea_y = 0.0;
uniform float lift_m = 4.0;  // over the ground

instance uniform float half_arc = 1.0471976;
instance uniform float phase : hint_range(0.0, 1.0) = 0.0;
instance uniform float radius = 750.0;

// A terrain vertex's height, never under the sea plane; the sea's where there is no land.
float height_of(vec2 at) {
	ivec2 region = ivec2(floor(at / region_size)) + region_map_size / 2;
	if (any(lessThan(region, ivec2(0))) || any(greaterThanEqual(region, ivec2(region_map_size)))) {
		return sea_y;
	}
	int layer = region_map[region.y * region_map_size + region.x] - 1;
	return layer < 0 ? sea_y : max(texelFetch(height_maps, ivec3(ivec2(mod(at, region_size)), layer), 0).r, sea_y);
}

float ground(vec2 xz) {
	vec2 at = floor(xz / vertex_spacing);
	vec2 f = xz / vertex_spacing - at;
	return mix(mix(height_of(at), height_of(at + vec2(1.0, 0.0)), f.x),
		mix(height_of(at + vec2(0.0, 1.0)), height_of(at + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	float angle = UV.x * half_arc;
	VERTEX = vec3(sin(angle), 0.0, -cos(angle)) * UV.y * radius;
	VERTEX.y = ground((MODEL_MATRIX * vec4(VERTEX, 1.0)).xz) + lift_m;  // the fan's node stands at height 0
}

void fragment() {
	float u = UV.x;
	float v = UV.y;
	float radial = smoothstep(0.0, max(apex_feather, 1e-4), v) * (1.0 - smoothstep(1.0 - rim_feather, 1.0, v));
	float side = 1.0 - smoothstep(1.0 - edge_feather, 1.0, abs(u));
	float shape = radial * side;
	float theta = half_arc * sin(6.2831853 * (TIME / period_s + phase));
	float off = abs(u * half_arc - theta);
	float wedge = 1.0 - smoothstep(0.0, radians(wedge_width_deg), off);
	float rim = smoothstep(1.0 - rim_width, 1.0 - rim_width * 0.5, v)
		* (1.0 - smoothstep(1.0 - rim_width * 0.5, 1.0, v));
	ALBEDO = colour.rgb;
	ALPHA = clamp(((fill_alpha + wedge_alpha * wedge) * shape + rim_alpha * rim * side) * colour.a, 0.0, 1.0);
}
