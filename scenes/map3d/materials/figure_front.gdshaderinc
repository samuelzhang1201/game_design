// A map figure is drawn OVER the houses and woods it stands among. Every pass that draws a
// figure writes its depth pulled `figure_pull` metres (a figure is one world height at every
// zoom, as a house is) toward the camera along the view ray: a roof or a
// crown standing closer than that loses, a hill further in front still hides the figure, and
// figures keep their order among themselves (all are pulled alike). In the sun's shadow pass
// (orthographic) nothing is pulled, or the figure would shade itself.
global uniform float figure_pull;
// How strong the light rim of a far figure is (figure_rim_light).
global uniform float figure_rim;

// Where a fragment `d` metres from the eye is drawn. Near the camera the pull is squeezed: the
// distance left past the near plane never falls under a quarter of the real one. Both terms grow
// with `d`, so a figure's own surfaces always sort; the whole pull would carry every fragment
// within `near` + `pull` past the near plane to ONE depth, and his back would show through his chest.
float pulled_distance(float d, float near, float pull) {
	return max(d - pull, mix(near, d, 0.25));
}

// The clip-space place of a vertex at `view`, its depth pulled. Set for the whole triangle and not
// a fragment at a time: under MSAA a fragment on a triangle's rim is shaded at the pixel's middle,
// which lies outside the triangle, and an edge-on one there would be given a depth far in front of
// what it borders, the lit back of a sleeve showing as white dots along its dark side.
// `extra` metres more bring a torch's flame before the man who holds it.
vec4 figure_front_position(vec3 view, mat4 proj, float extra) {
	vec4 clip = proj * vec4(view, 1.0);
	if (proj[3][3] == 1.0 || clip.w <= 0.0) {
		return clip;
	}
	float d = length(view);
	float near = proj[3][2] / (1.0 + proj[2][2]) * d / -view.z;  // the near plane (reversed Z), along this ray
	float at = pulled_distance(d, near, figure_pull);
	at -= min(extra, (at - near) * 0.5);  // never past the near plane, which would cut it away
	vec4 pulled = proj * vec4(view * at / d, 1.0);
	return vec4(clip.xy, pulled.z / pulled.w * clip.w, clip.w);
}

// A pale sky light along a figure's outline, strongest on what faces up, so a man parts from
// ground as dark as himself. None inside RIM_NEAR metres of the eye, where his own light and
// shade do it; whole past RIM_FAR. Cool, where the selection's glow is amber.
const float RIM_NEAR = 250.0;
const float RIM_FAR = 1200.0;
const vec3 RIM_SKY = vec3(0.82, 0.9, 1.0);

vec3 figure_rim_light(vec3 view, vec3 normal, mat4 view_matrix) {
	float edge = 1.0 - abs(dot(normal, normalize(view)));
	float up = 0.5 + 0.5 * dot(normal, view_matrix[1].xyz);
	return RIM_SKY * (figure_rim * edge * edge * up * smoothstep(RIM_NEAR, RIM_FAR, length(view)));
}
