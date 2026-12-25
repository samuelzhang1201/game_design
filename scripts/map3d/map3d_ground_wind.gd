class_name Map3DGroundWind
extends RefCounted
## The wind's stage in the patched Terrain3D shader, spliced in by
## Map3DGroundTint.patch: grass and corn swaying slowly, drawn as waves of
## light and shade rolling down the wind over the crops (bake/fields.png's
## sown share) and, fainter, open level grass away from the woods — near, the
## crop's own waves; far out, broad gusts the Wind node's far_scale times as big
## and as fast, so the wind still reads ~24 km out.
## `wind_time` is Map3DLayerWind.live_time(): it runs whenever the map is shown, the
## game paused or not, the same clock as the blades standing near the eye
## (Map3DLayerSward) and the woods, so the far waves and the near blades never part on
## a pause. Runs after the woods' stage and before the weather's, whose uniforms it reads.
##
## The SHEEN: the turf as a whole answering the wind, over
## the ground's own colour, and giving way near the camera to the blades that stand on it (Map3DLayerSward): a crest is grass
## laid over by the gust, showing its paler, greyer side — strongest where the
## wind blows AWAY from the eye, so the stalks lie over toward the far side
## and turn their backs to it — and a trough stands a little deeper and
## greener. Near, fine STREAKS combed down the wind give the turf its grain,
## drifting slower than the waves and faded out before they alias.

## The random points' picture: its side in cells, and its seed (a look: no rule reads it).
const NOISE_CELLS := 256
const NOISE_SEED := 1187

const UNIFORMS := """
// The WIND: waves of light and shade rolling down the wind over the crops
// (bake/fields.png's sown share) and, fainter, the open grass; stalks bent by
// a gust show their lighter side. wind_time runs while the map is shown, paused
// or not (Map3DLayerWind.live_time()); a wet or
// overcast province blows harder; it fades out with the camera's distance.
uniform float wind_on = 0.0;
uniform float wind_time = 0.0;
uniform vec2 wind_dir = vec2(1.0, 0.0);
uniform float wind_speed_mps = 6.0;
uniform float wind_wave_m = 60.0;
uniform float wind_field_amp = 0.12;
uniform float wind_grass_amp = 0.05;
uniform float wind_tilt = 0.0;
uniform float wind_near_m = 1500.0;
uniform float wind_far_m = 9000.0;
uniform float wind_storm_gain = 1.2;
uniform float wind_far_scale = 8.0;
uniform float wind_mid_m = 5000.0;
uniform float wind_far_amp = 1.0;
uniform float wind_sheen_amp = 0.0;
uniform float wind_sheen_sat = 0.4;
uniform float wind_sheen_lift = 0.25;
uniform float wind_sheen_facing = 0.5;
uniform float wind_trough_sat = 0.6;
uniform float wind_streak_amp = 0.0;
uniform float wind_streak_m = 24.0;
uniform float wind_streak_across = 0.15;
uniform float wind_sheen_warm = 0.0;
uniform float wind_band_rise = 0.12;
uniform float wind_band_fall = 2.5;
uniform float wind_band_warp = 0.8;
uniform float wind_gust_len = 5.0;
uniform float wind_gust_width = 2.5;
uniform float wind_gust_cover = 0.35;
uniform float wind_dash_len = 2.5;
uniform float wind_dash_cover = 0.4;
uniform sampler2D wind_noise : filter_linear, repeat_enable;

// wx_noise from a picture of random points (Map3DGroundWind.noise): one read for four hashes. Its
// pattern comes round again after NOISE_CELLS cells; the waves have moved on by then.
float wd_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	return textureLod(wind_noise, (i + f * f * (3.0 - 2.0 * f) + 0.5) / vec2(textureSize(wind_noise, 0)), 0.0).r;
}

// One set of waves over the grass (round soft blobs read as mist, not as
// grass rising and falling): thin crests ACROSS the
// wind, each rising fast and falling slowly behind like a rolling ripple,
// bent and broken by noise, and only where a gust is passing, so they come
// in runs rather than everywhere at once. along/across in metres, wm the
// wavelength, fw the pixel footprint in wavelengths (fwidth, taken by the
// caller); returns the wave (-0.15..1.1) and the gust (0..1).
vec2 wd_waves(float along, float across, float wm, float fw) {
	float y = across / wm;
	float gust = smoothstep(wind_gust_cover, wind_gust_cover + 0.3,
		wd_noise(vec2(along / (wm * wind_gust_len), y / wind_gust_width) + vec2(5.3, 2.1)));
	float aa = 1.0 - smoothstep(0.12, 0.3, fw);
	if (gust * aa <= 0.0) {
		return vec2(0.0, gust);
	}
	float x = along / wm;
	x += (wd_noise(vec2(y * 0.35, x * 0.12) + vec2(3.1, 7.7)) - 0.5) * wind_band_warp;
	float b = fract(x);
	float crest = smoothstep(0.0, wind_band_rise, b) * pow(1.0 - b, wind_band_fall)
		/ pow(1.0 - wind_band_rise, wind_band_fall);
	// each crest is broken into long tapering pieces along its length,
	// neighbours unlike, so the lines never run on like furrows or terraces
	crest *= smoothstep(wind_dash_cover, wind_dash_cover + 0.35,
		wd_noise(vec2(x * 0.55 + 3.7, y / wind_dash_len)));
	// LIGHT crests over grass left as it is: a darkened trough far out reads
	// as cloud shadow
	return vec2((crest - 0.12) * 1.25 * gust * aa, gust);
}
"""

const STAGE := """	if (wind_on > 0.0) {
		float wd_d = length(v_vertex - CAMERA_POSITION_WORLD);
		float wd_k = 1.0 - smoothstep(wind_mid_m, wind_far_m, wd_d);
		if (grain > 0.0) { wd_k *= smoothstep(600.0, 1400.0, wd_d); }  // nearer, the blades themselves move
		float wd_grass = smoothstep(0.8, 0.93, w_normal.y) * (1.0 - clamp(wood_here.r * 2.0, 0.0, 1.0));
		float wd_pa = dot(v_vertex.xz, wind_dir);
		float wd_fwn = fwidth(wd_pa / wind_wave_m);  // derivatives ahead of the branch
		float wd_mpp = length(fwidth(v_vertex.xz));
		if (wd_k * max(sown_k, wd_grass) > 0.0) {
			// two scales: the crop's own waves near, and far out broad gusts
			// sweeping the country (wind_far_scale times as big and as fast:
			// a true-speed wave does not move a pixel at ~24 km)
			float wd_far = smoothstep(wind_near_m * 0.5, wind_mid_m, wd_d);
			float wd_across = dot(v_vertex.xz, vec2(-wind_dir.y, wind_dir.x));
			float wd_wmf = wind_wave_m * wind_far_scale;
			float wd_an = wd_pa - wind_time * wind_speed_mps;
			float wd_af = wd_pa - wind_time * wind_speed_mps * wind_far_scale;
			vec2 wd_n = wd_far < 1.0 ? wd_waves(wd_an, wd_across, wind_wave_m, wd_fwn) : vec2(0.0);
			vec2 wd_f = wd_far > 0.0 ? wd_waves(wd_af, wd_across, wd_wmf, wd_fwn / wind_far_scale) : vec2(0.0);
			float wd_val = mix(wd_n.x, wd_f.x, wd_far);
			float wd_gust = mix(wd_n.y, wd_f.y, wd_far);
			float wd_storm = 1.0 + wind_storm_gain * clamp(max(wx_here.r, wx_here.a * 0.7), 0.0, 1.0) * (1.0 - wx_here.b);
			float wd_amp = max(wind_field_amp * sown_k, wind_grass_amp * wd_grass) * wd_k * wd_storm * mix(1.0, wind_far_amp, wd_far);
			float wd_t = wd_amp * wd_val;
			if (wind_tilt > 0.0) {
				// the TILT: the stalks a crest lays over LEAN down the wind, as
				// far as the crest lays them (the wave itself, so the light
				// travels with it and fades with wd_waves' own AA; ALU only),
				// bent into the tangent-space normal NORMAL_MAP packs just
				// below: the laid-over grass turns toward or away from the sun.
				// Same masks, storm and distance fade as wd_t, not its colour
				// amplitudes. (The wave's slope instead is a thin line at
				// each crest front, a few pixels: never seen.)
				float wd_lay = max(sown_k, wd_grass) * wd_k * wd_storm * mix(1.0, wind_far_amp, wd_far);
				float wd_bend = clamp(wd_lay * max(wd_val, 0.0) * wind_tilt, 0.0, 0.6);
				vec3 wd_tg = normalize(cross(w_normal, vec3(0.0, 0.0, 1.0)));
				vec3 wd_bn = cross(w_normal, wd_tg);
				vec3 wd_w3 = vec3(wind_dir.x, 0.0, wind_dir.y);
				// normal_rough.xyz is (tangent, up, binormal); .a (roughness) stays
				mat.normal_rough.xyz = normalize(mat.normal_rough.xyz
					+ vec3(dot(wd_w3, wd_tg), 0.0, dot(wd_w3, wd_bn)) * wd_bend);
			}
			if (wind_sheen_amp <= 0.0) {
				base_albedo *= 1.0 + wd_t;
			} else {
				// the sheen: a crest turns the grass's pale side up, most when
				// the wind blows away from the eye; a trough stands deeper
				vec2 wd_eye = v_vertex.xz - CAMERA_POSITION_WORLD.xz;
				wd_eye /= max(length(wd_eye), 1.0);
				float wd_face = mix(1.0 - wind_sheen_facing, 1.0, dot(wind_dir, wd_eye) * 0.5 + 0.5);
				float wd_lum = dot(base_albedo, vec3(0.2126, 0.7152, 0.0722));
				vec3 wd_sheen = mix(vec3(wd_lum), base_albedo, wind_sheen_sat) * (1.0 + wind_sheen_lift)
					* vec3(1.0 + wind_sheen_warm, 1.0 + wind_sheen_warm * 0.6, 1.0 - wind_sheen_warm);
				float wd_dip = max(-wd_t, 0.0);
				base_albedo = mix(vec3(wd_lum), base_albedo, 1.0 + wd_dip * wind_trough_sat) * (1.0 - wd_dip);
				base_albedo = mix(base_albedo, wd_sheen, clamp(max(wd_t, 0.0) * wd_face * wind_sheen_amp, 0.0, 1.0));
			}
			if (wind_streak_amp > 0.0) {
				// the grain: streaks combed down the wind, near only, gone
				// before a streak is narrower than two pixels
				float wd_sw = wind_streak_m * wind_streak_across;
				float wd_vis = 1.0 - smoothstep(wd_sw * 0.25, wd_sw * 0.6, wd_mpp);
				if (wd_vis > 0.0) {
					float wd_sa = dot(v_vertex.xz, wind_dir) - wind_time * wind_speed_mps * 0.35;
					vec2 wd_sq = vec2(wd_sa / wind_streak_m, wd_across / wd_sw);
					wd_sq.y += (wd_noise(wd_sq * vec2(0.4, 0.08)) - 0.5) * 3.0;
					float wd_st = wd_noise(wd_sq) * 0.6 + wd_noise(wd_sq * vec2(1.7, 2.3) + vec2(4.3, 8.1)) * 0.4;
					float wd_on = max(sown_k, wd_grass) * wd_k * wd_vis;
					base_albedo *= 1.0 + (wd_st - 0.5) * 2.0 * wind_streak_amp * wd_on * mix(0.6, 1.0, wd_gust);
				}
			}
		}
	}
"""


## The picture `wd_noise` reads: NOISE_CELLS squared random bytes, the same every time.
static func noise() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = NOISE_SEED
	var points := PackedInt32Array()
	points.resize(NOISE_CELLS * NOISE_CELLS / 4)
	for i in points.size():
		points[i] = rng.randi()
	return ImageTexture.create_from_image(Image.create_from_data(NOISE_CELLS, NOISE_CELLS, false, Image.FORMAT_R8, points.to_byte_array()))


## Hand the ground `mat` (the patched Terrain3D material) the wind's noise.
static func apply(mat: Object) -> void:
	mat.call("set_shader_param", "wind_noise", noise())
