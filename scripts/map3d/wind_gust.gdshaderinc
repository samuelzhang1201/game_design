// The ONE gust the near grass (sward.gdshader) and the woods (tree_card.gdshader) both
// answer, so a gust crossing a meadow goes on into the wood: broad swells with ripples in
// them, running down the wind. Its sizes and speeds are constants here, one definition for
// both. `wind_time` is Map3DLayerWind.live_time(): it runs while the map is shown, the game
// paused or not; Map3DLayerWind (the woods) and Map3DLayerSward (the grass) hand it over
// with `wind_dir`, the way the wind blows in world XZ.

uniform float wind_time = 0.0;
uniform vec2 wind_dir = vec2(1.0, 0.0);

const vec2 GUST_SWELL_M = vec2(52.0, 90.0);   // the broad swells, along and across the wind
const vec2 GUST_RIPPLE_M = vec2(19.0, 27.0);  // the ripples in them
const float GUST_SWELL_MPS = 11.0;
const float GUST_RIPPLE_MPS = 8.0;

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

// The wind at a place now, 0..1.
float gust(vec2 p) {
	float down = dot(p, wind_dir);
	float side = dot(p, vec2(-wind_dir.y, wind_dir.x));
	float swell = wx_noise(vec2((down - wind_time * GUST_SWELL_MPS) / GUST_SWELL_M.x, side / GUST_SWELL_M.y)) * 0.62
		+ wx_noise(vec2((down - wind_time * GUST_RIPPLE_MPS) / GUST_RIPPLE_M.x, side / GUST_RIPPLE_M.y + 4.0)) * 0.38;
	return smoothstep(0.22, 0.8, swell);
}
