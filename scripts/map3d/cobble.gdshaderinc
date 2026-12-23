// Cobbles, for the ground of a town (town_street.gdshader, the quays' walk in town_wall.gdshader).
float cobble_hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// The stone at q, in stones: x how far to the joint, y which stone.
vec2 cobble(vec2 q) {
	vec2 cell = floor(q);
	float near = 9.0;
	float next = 9.0;
	float id = 0.0;
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			vec2 c = cell + vec2(float(x), float(y));
			float h = cobble_hash(c + 7.7);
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

// Their colour at p (metres), stones `wide` metres across, a pixel `px` metres wide: smaller than a
// pixel they are their mean.
vec3 cobbles(vec2 p, float wide, float px, vec3 light, vec3 dark, vec3 gap) {
	vec3 mean = mix(light, dark, 0.5) * 0.92;
	float w = px / wide;
	if (w >= 0.6) {
		return mean;
	}
	vec2 q = cobble(p / wide);
	float top = smoothstep(0.04, 0.22 + w, q.x);
	vec3 s = mix(gap, mix(dark, light, q.y) * (0.85 + 0.25 * top), top);
	return mix(s, mean, smoothstep(0.2, 0.6, w));
}
