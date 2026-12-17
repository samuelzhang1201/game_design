shader_type spatial;
render_mode skip_vertex_transform, cull_disabled, depth_prepass_alpha;
// The woods as PHOTOGRAPHS (树木一旦把标尺拉到20km以下就非常丑非常假
// — the critic: smooth CG crowns on the aerial ground break "one world, one
// medium"). Every crown of a clump (Map3DTreeMesh.cards) is one card turned
// to face the camera about its own centre, wearing a cut-out aerial
// photograph of a real tree from the crown atlas; it is lit as a soft sphere
// so the sun still turns it, sways with the wind like the 3D crowns did, and
// casts the crown's own shape as its shadow (in the shadow pass the "camera"
// is the light, so the card faces the light).
//
// A card's four corners share their crown's centre as VERTEX; CUSTOM0 holds
// (corner x, corner y, half size m, atlas cell). Colour is the instance's
// tint (sRGB, turned linear here, like tree_sway.gdshader).

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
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
uniform float wind_time = 0.0;
uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform float sway_m = 0.6;
uniform float sway_hz = 0.25;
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
	corner = CUSTOM0.xy;
	float half_m = CUSTOM0.z * length(MODEL_MATRIX[0].xyz);
	int cell = int(CUSTOM0.w + 0.5);
	cell_uv0 = vec2(float(cell % atlas_cols), float(cell / atlas_cols)) / vec2(float(atlas_cols), float(atlas_rows));
	tint = COLOR.rgb;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float left = standing(wp.xz);
	half_m *= left;
	wp.y = mix(MODEL_MATRIX[3].y, wp.y, left);
	// the top of the card sways down the wind and back, on its own phase
	float ph = dot(floor(wp.xz / 7.0), vec2(1.71, 2.37)) + dot(wp.xz, wind_dir) * 0.015;
	float t = wind_time * sway_hz * 6.2831853 + ph;
	vec3 sway = vec3(wind_dir.x, 0.0, wind_dir.y) * (0.55 + 0.45 * sin(t)) * sway_m * left * max(corner.y, 0.0);
	vec4 centre = VIEW_MATRIX * vec4(wp + sway, 1.0);
	vec3 to_cam = normalize(-centre.xyz);
	VERTEX = centre.xyz + to_cam * lift * half_m * 2.0 + vec3(corner * half_m, 0.0);
	NORMAL = normalize(vec3(corner * sphere, 1.0));
	TANGENT = vec3(1.0, 0.0, 0.0);
	BINORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec2 uv = cell_uv0 + (vec2(corner.x, -corner.y) * 0.5 + 0.5) / vec2(float(atlas_cols), float(atlas_rows));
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
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
