// The woods as PHOTOGRAPHS: smooth CG crowns on the aerial ground read as fake below a
// 20 km scale and break "one world, one medium". Every crown of a clump (Map3DTreeCards) is one card turned
// to face the camera about its own centre, wearing a cut-out aerial
// photograph of a real tree from the crown atlas; it is lit as a soft sphere
// so the sun still turns it, moves in the wind, and casts the crown's own
// shape as its shadow (in the shadow pass the "camera" is the light, so the
// card faces the light, and the shade moves with the tree).
//
// Two shaders wear this body: tree_card.gdshader cuts the photograph hard, and
// tree_card_smooth.gdshader (SMOOTH_EDGE) smooths the cut through MSAA, alpha to
// coverage; Map3DLayerTrees picks the smooth one where the view wears MSAA.
//
// VERTEX is (corner x, corner y, the crown's number in its clump). Colour is the instance's:
// its tint (sRGB, turned linear here, like tree_sway.gdshader), and in COLOR.a the line of
// `layouts` the clump stands by (Map3DTreeCards.book), two texels a crown: its centre and
// half size in metres, then its atlas cell and its species' sway (0 a stone, 1 a tree).
//
// THE WIND, three motions of one wind (Map3DLayerWind hands over the look):
// - the GUST (wind_gust.gdshaderinc, the grass's own) runs through the wood
//   down the wind; a tree leans as it reaches it and rises behind it;
// - the LEAN: the whole tree, its foot still, more toward the top, each tree on
//   its own beat; lean_m is a 30 m tree's top, a smaller tree leans less by
//   its height; both fade out with the camera's distance over gust_fade_m;
// - the BRANCHES: the picture moves inside the card, more toward its rim,
//   harder in a gust, faded out over branch_fade_m.
// The weather (the fall field's rainfall and gust, Map3DLayerWeather) moves
// the strengths toward storm_lean_m / storm_branch_m; never the rate, which a
// clock multiplied by would jump when the weather turns.

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform highp sampler2D layouts : filter_nearest, repeat_disable;
uniform int atlas_cols = 4;
uniform int atlas_rows = 4;
uniform float alpha_cut = 0.5;
uniform float sphere = 0.6;          // how far the normal bulges from flat-to-camera to a sphere
uniform float lift = 0.15;           // the card's centre lifted toward the camera, a share of its size
uniform float saturation = 0.9;
uniform float value_gain = 1.0;
uniform float tint_k = 0.5;          // how far the instance tint colours the photograph
uniform float alpha_far_gain = 0.6;  // per mip level the cut-out's alpha is raised, so a far crown stays full
uniform float far_value = 0.8;       // the brightness a crown keeps once a texel is a whole crown (far away)
#include "res://scripts/map3d/wind_gust.gdshaderinc"
uniform float edge_aa = 0.0;         // the smooth shader: added to alpha_cut where coverage starts (above 0 the crowns thin)
group_uniforms wind;
uniform float lean_m = 3.2;          // a 30 m tree's top, any weather but rain and storm
uniform float branch_m = 0.7;        // how far a limb moves inside the picture, m
uniform float storm_lean_m = 6.0;    // the same in a blizzard
uniform float storm_branch_m = 1.3;
uniform float rain_storm = 0.5;      // how far toward the storm's strengths full rain blows
uniform float beat_hz = 0.4;         // a tree's own sway a second, each tree 0.85..1.15 of it
uniform vec2 gust_fade_m = vec2(4000.0, 9000.0);  // the lean fades out between these camera distances
uniform vec2 branch_fade_m = vec2(600.0, 1200.0);
group_uniforms;
// the player's eye (Map3DLayerWind): the fades are by it in the shadow pass too, whose
// "camera" is the light, so a tree's shade moves as the tree does
uniform vec3 eye = vec3(0.0);
// the falling weather's field (Map3DLayerWeather.fall_uniforms): rainfall, snowfall, gust
uniform highp sampler2D fall_now : filter_linear, repeat_disable;
uniform highp sampler2D fall_next : filter_linear, repeat_disable;
uniform float fall_on = 0.0;
uniform float fall_blend = 0.0;
uniform vec2 pack_origin = vec2(0.0);
uniform float m_per_px = 50.0;
uniform float step_px = 8.0;
// The ground the drawn regiments keep clear (Map3DUnitGround.boxes, handed over by
// Map3DLayerTrees): a crown on it is gone, shadow and all, so a man stands on the
// ground and not in front of leaves. Each crown by its own luck up to `clear_ragged`
// further out, so the clearing has a wood's edge and never a ruled one.
const int CLEAR_MAX = 64;
uniform int clear_count = 0;
uniform vec4 clear_box[CLEAR_MAX];   // centre x, z; half extents
uniform vec4 clear_turn[CLEAR_MAX];  // cos, sin of its angle; the clear margin round it, m
uniform float clear_ragged = 0.6;    // the ragged edge, a share of that margin
uniform float clear_soft_m = 8.0;    // over this many metres a crown shrinks into the ground

varying vec2 corner;
varying vec2 cell_uv0;
varying vec3 tint;
varying float v_limb;  // how far the limbs reach now, in half-cards, the gust in it (0: still)
varying float v_own;   // the crown's own phase, so its limbs keep their own beat

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

// How much of a crown standing at `p` (world XZ) is left: 1 whole, 0 gone.
float standing(vec2 p) {
	float luck = fract(sin(dot(floor(p), vec2(12.9898, 78.233))) * 43758.5453);
	float left = 1.0;
	for (int i = 0; i < clear_count; i++) {
		vec2 d = p - clear_box[i].xy;
		vec2 t = clear_turn[i].xy;
		vec2 q = abs(vec2(d.x * t.x + d.y * t.y, d.y * t.x - d.x * t.y)) - clear_box[i].zw;
		float edge = clear_turn[i].z * (1.0 + clear_ragged * luck);
		left = min(left, smoothstep(0.0, clear_soft_m, length(max(q, vec2(0.0))) - edge));
	}
	return left;
}

void vertex() {
	corner = VERTEX.xy;
	ivec2 at = ivec2(int(VERTEX.z + 0.5) * 2, int(COLOR.a + 0.5));
	vec4 crown = texelFetch(layouts, at, 0);
	vec2 wears = texelFetch(layouts, at + ivec2(1, 0), 0).rg;
	float half_m = crown.w * length(MODEL_MATRIX[0].xyz);
	int cell = int(wears.x + 0.5);
	float sways = wears.y;
	cell_uv0 = vec2(float(cell % atlas_cols), float(cell / atlas_cols)) / vec2(float(atlas_cols), float(atlas_rows));
	tint = COLOR.rgb;
	vec3 wp = (MODEL_MATRIX * vec4(crown.xyz, 1.0)).xyz;
	// the tree's height: its crown's centre stands at half of it over the clump's foot
	float tree_h = max(2.0 * (wp.y - MODEL_MATRIX[3].y), 1.0);
	float left = standing(wp.xz);
	half_m *= left;
	float corner_h = max(wp.y - MODEL_MATRIX[3].y + corner.y * half_m, 0.0);
	wp.y = mix(MODEL_MATRIX[3].y, wp.y, left);
	vec3 sway = vec3(0.0);
	v_limb = 0.0;
	v_own = wp.x * 0.37 + wp.z * 0.23;
	float far = distance(wp, eye);
	float lean_k = (1.0 - smoothstep(gust_fade_m.x, gust_fade_m.y, far)) * sways * left;
	if (lean_k > 0.0) {
		float storm = 0.0;
		if (fall_on > 0.0) {
			vec2 fuv = (wp.xz - pack_origin) / m_per_px / (step_px * vec2(textureSize(fall_now, 0)));
			vec3 f = mix(textureLod(fall_now, fuv, 0.0).rgb, textureLod(fall_next, fuv, 0.0).rgb, fall_blend);
			storm = clamp(max(f.r * rain_storm, f.b), 0.0, 1.0);
		}
		float g = gust(wp.xz);
		vec2 across = vec2(-wind_dir.y, wind_dir.x);
		float own = fract(sin(dot(floor(wp.xz), vec2(12.9898, 78.233))) * 43758.5453);
		float tt = wind_time * 6.2831853 * beat_hz * (0.85 + 0.3 * own) + own * 6.28;
		float up = corner_h / tree_h;
		float bend = up * up * min(tree_h / 30.0, 1.3) * mix(lean_m, storm_lean_m, storm) * lean_k;
		float along = 0.15 + 0.75 * g + (0.12 + 0.3 * g) * sin(tt);
		float side = (0.08 + 0.17 * g) * sin(tt * 0.73 + own * 9.0);
		sway = vec3(wind_dir.x * along + across.x * side, -0.12 * along, wind_dir.y * along + across.y * side) * bend;
		// the limbs stay still in the sun's shadow pass (an orthographic "camera"): a limb's
		// shade is under a pixel of the crown's, and the pass draws every card again
		bool shadow_pass = PROJECTION_MATRIX[3][3] > 0.5;
		v_limb = shadow_pass ? 0.0 : mix(branch_m, storm_branch_m, storm) * sways * left * (0.3 + 0.7 * g)
			* (1.0 - smoothstep(branch_fade_m.x, branch_fade_m.y, far)) / max(half_m, 0.01);
	}
	vec4 centre = VIEW_MATRIX * vec4(wp + sway, 1.0);
	vec3 to_cam = normalize(-centre.xyz);
	VERTEX = centre.xyz + to_cam * lift * half_m * 2.0 + vec3(corner * half_m, 0.0);
	NORMAL = normalize(vec3(corner * sphere, 1.0));
	TANGENT = vec3(1.0, 0.0, 0.0);
	BINORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec2 cn = corner;
	if (v_limb > 0.0) {
		// each limb on its own beat: the picture shifts inside the card, more toward the rim,
		// the foot of the card held
		float own = v_own;
		vec2 q = corner * 2.6;
		float rim = smoothstep(0.1, 0.9, length(corner * vec2(1.0, 0.8))) * smoothstep(-0.95, -0.3, corner.y);
		float a = v_limb * rim;
		float w = wind_time * 6.2831853;
		cn += a * vec2(sin(w * 0.9 + q.x * 1.7 + q.y * 2.3 + own) + 0.5 * sin(w * 1.9 + q.y * 4.1 - q.x * 2.9 + own),
			0.7 * sin(w * 1.15 + q.x * 2.9 - q.y * 1.3 + own) + 0.4 * sin(w * 2.3 + q.x * 5.3 + own));
		cn = clamp(cn, vec2(-0.995), vec2(0.995));
	}
	vec2 uv = cell_uv0 + (vec2(cn.x, -cn.y) * 0.5 + 0.5) / vec2(float(atlas_cols), float(atlas_rows));
	vec4 px = texture(atlas, uv);
	// a far crown's mips average its rim with clear texels: its alpha thins
	// and the woods read as grey stipple — raise it by the mip level
	vec2 texel = uv * vec2(textureSize(atlas, 0));
	float mip = max(0.0, 0.5 * log2(max(dot(dFdx(texel), dFdx(texel)), dot(dFdy(texel), dFdy(texel)))));
	px.a = clamp(px.a * (1.0 + alpha_far_gain * mip), 0.0, 1.0);
	vec3 c = px.rgb * mix(1.0, far_value, clamp(mip / 6.0, 0.0, 1.0));
	float grey = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(grey), c, saturation) * value_gain;
	c *= mix(vec3(1.0), to_linear(tint) / max(dot(to_linear(tint), vec3(0.333)), 0.001), tint_k);
	ALBEDO = clamp(c, 0.0, 1.0);
	ALPHA = px.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
#ifdef SMOOTH_EDGE
	ALPHA_ANTIALIASING_EDGE = edge_aa;
	ALPHA_TEXTURE_COORDINATE = texel;
#endif
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
