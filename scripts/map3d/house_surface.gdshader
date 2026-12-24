// One surface of a settlement house. The houses vary in the colour of their
// walls and roofs, round one main tone. Each surface's material is
// set in its house type's scene (scenes/models/buildings/<type>.tscn, a
// ship's scenes/models/ships/<type>.tscn, edited in the editor): its albedo
// texture, its roughness, the grime baked into its
// vertex colour, its role; double-sided. Map3DLayerHouses draws a copy that
// multiplies a WALL or ROOF surface by one of its tints (edited on the node),
// picked per house (Map3DHouses.variant_of) and handed over as the MultiMesh
// instance's custom data: r the wall variant, g the roof's, b the trim's.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float roughness = 0.9;
uniform bool use_vertex_color = true;
// The palaces' stone and slate, the town walls' own pictures, bring their normal maps; every
// other house has none and draws without.
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_normal = false;
uniform float normal_depth = 1.0;
// 0 takes a trim's tint (timber, slate), 1 a wall's, 2 a roof's; 3 takes none and keeps the
// colour its scene gives it, the same on every house
uniform int role = 0;
// linear multipliers, already raised from the table's sRGB hexes; the layer
// sets them on its own copy of each surface's material. A count of 0 (the
// house's own scene, opened in the editor) draws the surface as built.
uniform vec3 wall_tints[24];
uniform vec3 roof_tints[24];
uniform vec3 trim_tints[8];
uniform int wall_count = 0;
uniform int roof_count = 0;
// the TRIM (timber, slate, every role 0 surface) takes one of these, hashed
// per house into instance custom b; a count of 0 leaves it as built
uniform int trim_count = 0;

varying flat vec3 tint;
// The weather (Map3DLayerWeather): the
// field's (wet, mud, snow, overcast) under the house — snow lies on what faces
// up (roofs), rain darkens every surface.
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
varying vec3 w_pos;
varying vec3 w_up;
// A MOORED SHIP rides the swell.
// A ship's scene sets bob_on; every vertex is then turned about the origin —
// the waterline, which the layer floats on the sea — by a slow roll about the
// hull's long axis (X) and a smaller pitch about its beam (Z), and lifted by a
// heave, each wave's phase hashed from the instance's own place so no two ships
// in a harbour rock together. Every other surface keeps bob_on 0 and is untouched.
uniform float bob_on = 0.0;
uniform float bob_roll_deg = 2.5;
uniform float bob_pitch_deg = 1.0;
uniform float bob_heave_m = 0.3;
uniform float bob_period_s = 7.0;

// A surface that goes round on an axle — a crane's treadwheel, a mill's wheel or
// sails — is a surface of its own in the house's mesh, with a material that names
// the axle: a point on it (turn_axle) and its direction (turn_axis), in the mesh's
// own metres. turn_deg_s 0: it stands still. With turn_back_s it goes there and
// back in that time, as a wheel does that winds a rope up and lets it down. Two
// of a kind never go in step (phase_of). Sails are built upright, as a +: the
// mesh's box then holds them at every angle.
uniform float turn_deg_s = 0.0;
uniform float turn_back_s = 0.0;
uniform vec3 turn_axle = vec3(0.0);
uniform vec3 turn_axis = vec3(1.0, 0.0, 0.0);

// A fortification's weathering, per pixel (the
// grime baked into the vertex colour is off on the walls, and a few vertices
// a 24 m module could not carry it): a damp stain rising from the ground to
// about stain_foot_m of the model's own height, its top edge ragged, and rain
// streaks running down stain_streak_len_m from stain_streak_top_m. Its noise
// runs on the world position, so identical modules do not repeat it. 0: off.
uniform float stain_foot = 0.0;
uniform float stain_foot_m = 5.0;
uniform vec4 stain_foot_color : source_color = vec4(0.55, 0.52, 0.40, 1.0);
uniform float stain_streak = 0.0;
uniform float stain_streak_m = 1.4;
uniform float stain_streak_top_m = 12.0;
uniform float stain_streak_len_m = 7.0;
// A church's walls: rain streaks under every ledge, whose height over the model's ground, in hundreds
// of metres, is the vertex colour's alpha (1: no ledge); and light and dark patches of its stone.
uniform float stain_ledge = 0.0;
uniform float patch_gain = 0.0;
varying flat float ledge_m;
// Moss on the slopes of a roof that face north.
uniform float moss = 0.0;
uniform vec4 moss_color : source_color = vec4(0.33, 0.36, 0.22, 1.0);
// Windows by night: the shader global `night_lamps` lights the windows of some of
// the houses.
global uniform float night_lamps;
uniform vec4 lamp_color : source_color = vec4(1.0, 0.54, 0.02, 1.0);
uniform float lamp_energy = 3.0;
uniform float lamp_share = 0.7;
uniform float lamp_far = 0.06;
uniform float window_px = 16.0;
uniform float window_dark = 0.42;
// At 1 each window is lit by itself, one after the other as night falls: its number is its vertices'
// red (material hh_window_*); number 0 stays dark. A lamp_share well above 1
// lights every number all night (a church).
uniform float lamp_each = 0.0;
// How far a lit window shows the colours of its own picture: 1 for a church's coloured glass.
uniform float lamp_glass = 0.0;
varying flat float luck;
varying float l_up;   // the vertex's own height over the model's ground (z = 0 in the bake)

float stain_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float stain_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(stain_hash(i), stain_hash(i + vec2(1.0, 0.0)), u.x),
		mix(stain_hash(i + vec2(0.0, 1.0)), stain_hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

// 0..1, a building's own by the metre it stands on; `n` gives each of its parts a share of its own.
// Whole numbers only: their arithmetic is the same on every graphics card and at every place on
// the map, which the sin of a product in the millions, far from the map's middle, is not.
float own_share(vec2 at, int n) {
	ivec2 cell = ivec2(floor(at));
	uint h = uint(cell.x) * 2654435761u + uint(cell.y) * 2246822519u + uint(n) * 3266489917u;
	h = (h ^ (h >> 16u)) * 2146121005u;
	h = (h ^ (h >> 15u)) * 2221713035u;
	h ^= h >> 16u;
	return float(h >> 8u) / 16777216.0;
}

// The turn by `angle` about the unit vector `k`.
mat3 turn_about(vec3 k, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	vec3 w = k * (1.0 - c);
	return mat3(w * k.x + vec3(c, k.z * s, -k.y * s), w * k.y + vec3(-k.z * s, c, k.x * s), w * k.z + vec3(k.y * s, -k.x * s, c));
}

void vertex() {
	if (turn_deg_s != 0.0) {
		float phase = own_share(MODEL_MATRIX[3].xz, 0);
		float run = turn_back_s > 0.0 ? turn_back_s / 6.2831853 * sin(6.2831853 * (TIME / turn_back_s + phase)) : TIME + phase * 360.0;
		mat3 turn = turn_about(normalize(turn_axis), mod(radians(turn_deg_s) * run, 6.2831853));
		VERTEX = turn * (VERTEX - turn_axle) + turn_axle;
		NORMAL = turn * NORMAL;
		TANGENT = turn * TANGENT;
		BINORMAL = turn * BINORMAL;
	}
	if (bob_on > 0.0) {
		float t = TIME * 6.2831853 / bob_period_s + own_share(MODEL_MATRIX[3].xz, 0) * 6.2831853;
		float roll = radians(bob_roll_deg) * sin(t) * bob_on;
		float pitch = radians(bob_pitch_deg) * sin(t * 0.71 + 1.7) * bob_on;
		mat3 rx = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, cos(roll), sin(roll)), vec3(0.0, -sin(roll), cos(roll)));
		mat3 rz = mat3(vec3(cos(pitch), sin(pitch), 0.0), vec3(-sin(pitch), cos(pitch), 0.0), vec3(0.0, 0.0, 1.0));
		VERTEX = rx * rz * VERTEX + vec3(0.0, bob_heave_m * bob_on * sin(t * 1.23 + 0.4), 0.0);
		NORMAL = rx * rz * NORMAL;
	}
	l_up = VERTEX.y;
	luck = own_share(MODEL_MATRIX[3].xz, 1 + int(floor(COLOR.r * 255.0) * lamp_each));
	luck *= 1.0 - lamp_each * (1.0 - step(1.0, COLOR.r * 255.0));
	ledge_m = COLOR.a * 100.0;
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_up = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	tint = vec3(1.0);
	if (role == 1 && wall_count > 0) {
		tint = wall_tints[clamp(int(INSTANCE_CUSTOM.r + 0.5), 0, wall_count - 1)];
	} else if (role == 2 && roof_count > 0) {
		tint = roof_tints[clamp(int(INSTANCE_CUSTOM.g + 0.5), 0, roof_count - 1)];
	} else if (role == 0 && trim_count > 0) {
		tint = trim_tints[clamp(int(INSTANCE_CUSTOM.b + 0.5), 0, trim_count - 1)];
	}
}

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb * albedo_color.rgb * tint;
	if (use_vertex_color) {
		c *= COLOR.rgb;
	}
	if (stain_foot > 0.0 || stain_streak > 0.0) {
		// one horizontal coordinate that runs along any face: the world's x + z
		float along = w_pos.x * 0.7071 + w_pos.z * 0.7071;
		// the footing below the ground line (bared on a downhill side) is its
		// lowest course stretched 8 m: the texture's blurred mean there, not its
		// stretched stripes (they read as a near-black barcode skirt),
		// mottled like rubble and earth banked against it, darker as it goes down
		float rubble = 0.62 + 0.45 * stain_noise(vec2(along / 1.1, l_up / 0.8))
			+ 0.25 * (stain_noise(vec2(along / 0.35, l_up / 0.3)) - 0.5);
		vec3 bank = textureLod(albedo_tex, UV, 7.0).rgb * albedo_color.rgb * tint * rubble
			* mix(0.55, 0.8, smoothstep(-6.0, 0.0, l_up));
		c = mix(c, bank, smoothstep(0.5, -1.0, l_up) * step(0.0, stain_foot - 0.001));
		float edge = stain_foot_m * (0.45 + 1.1 * stain_noise(vec2(along / 6.0, 3.1))
			+ 0.3 * (stain_noise(vec2(along / 1.8, 7.7)) - 0.5));
		// the damp climbs unevenly: its top edge broken in height as well
		float rise = l_up + (stain_noise(vec2(along / 1.3, l_up / 0.9)) - 0.5) * 1.6;
		float foot = 1.0 - smoothstep(edge * 0.2, edge, rise);
		c = mix(c, c * stain_foot_color.rgb, clamp(foot * stain_foot, 0.0, 1.0));
		float col = stain_noise(vec2(along / stain_streak_m, 11.3)) * stain_noise(vec2(along / (stain_streak_m * 3.7), 5.9));
		float down = clamp((l_up - (stain_streak_top_m - stain_streak_len_m * (0.5 + col))) / stain_streak_len_m, 0.0, 1.0);
		c *= 1.0 - stain_streak * smoothstep(0.18, 0.45, col) * down * step(l_up, stain_streak_top_m + 0.5);
	}
	if (patch_gain > 0.0) {
		float across = w_pos.x * 0.7071 + w_pos.z * 0.7071;
		c *= 1.0 + patch_gain * (stain_noise(vec2(across / 5.3, l_up / 3.7)) + 0.6 * stain_noise(vec2(across / 1.9, l_up / 1.4)) - 0.8);
	}
	if (stain_ledge > 0.0 && ledge_m < 99.0) {
		// each run of water has its own width, length and strength
		float at = w_pos.x * 0.7071 + w_pos.z * 0.7071;
		float run = stain_noise(vec2(at / 0.55, ledge_m)) * stain_noise(vec2(at / 2.1, ledge_m + 7.7));
		float fall = (ledge_m - l_up) / (0.8 + 7.0 * run);
		c *= 1.0 - stain_ledge * smoothstep(0.1, 0.4, run) * (1.0 - smoothstep(0.0, 1.0, fall)) * step(0.0, fall);
	}
	if (moss > 0.0) {
		float north = smoothstep(0.25, 0.6, -w_up.z * sign(w_up.y)) * smoothstep(0.2, 0.4, abs(w_up.y));
		float grows = stain_noise(w_pos.xz / 3.1 + w_pos.y / 4.0) * 0.65 + stain_noise(w_pos.xz / 0.7 + w_pos.y) * 0.35;
		c = mix(c, moss_color.rgb * (0.6 + dot(c, vec3(1.2))), moss * north * smoothstep(0.48, 0.72, grows));
	}
	if (weather_on > 0.0) {
		vec2 uv = ((w_pos.xz - weather_origin) / weather_m_per_px) / (weather_step_px * vec2(textureSize(weather_now, 0)));
		vec4 wx = mix(texture(weather_now, uv), texture(weather_next, uv), weather_blend);
		c *= 1.0 - wx.r * weather_wet_dark;
		float up = smoothstep(0.3, 0.6, abs(w_up.y));  // a roof pitch, either face
		c = mix(c, weather_snow_color.rgb, clamp(wx.b * up * weather_roof_snow, 0.0, 1.0));
	}
	ALBEDO = c;
	if (use_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
	}
	if (night_lamps > 0.0 && role < 2 && bob_on == 0.0 && lamp_share > 0.0) {
		// a window is a dark patch of the wall's own picture, wider than a timber or a joint:
		// dark still when the picture is blurred to window_px, against the wall round it
		float size = log2(float(textureSize(albedo_tex, 0).x));
		float here = dot(textureLod(albedo_tex, UV, log2(window_px)).rgb, vec3(0.3, 0.6, 0.1));
		float wall = dot(textureLod(albedo_tex, UV, size - 2.0).rgb, vec3(0.3, 0.6, 0.1));
		float point = dot(textureLod(albedo_tex, UV, 1.0).rgb, vec3(0.3, 0.6, 0.1));
		float pane = 1.0 - smoothstep(window_dark * 0.6, window_dark, max(here, point) / max(wall, 0.001));
		pane *= smoothstep(0.5, 2.0, l_up);
		// too far to make a window out, the lit ones warm the whole wall
		pane = mix(pane, lamp_far, smoothstep(0.6, 2.0, max(fwidth(w_pos.x), max(fwidth(w_pos.y), fwidth(w_pos.z)))));
		float upright = 1.0 - smoothstep(0.25, 0.4, abs(w_up.y));
		EMISSION = lamp_color.rgb * mix(vec3(1.0), texture(albedo_tex, UV).rgb, lamp_glass) * lamp_energy * night_lamps * pane * upright
			* step(max(0.001, 1.0 - lamp_share * mix(1.0, night_lamps, lamp_each)), luck) * (0.6 + 0.4 * luck);
	}
	ROUGHNESS = roughness;
	METALLIC = 0.0;
}
