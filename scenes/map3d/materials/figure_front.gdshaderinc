// A map figure is drawn OVER the houses and woods it stands among (2026-12-01:
// 人物和建筑重叠时，人物应该完全覆盖建筑之上…植被也是，显示人物优先). Every pass that draws a
// figure writes its depth pulled `figure_pull` metres (a figure is one world height at every
// zoom, as a house is) toward the camera along the view ray: a roof or a
// crown standing closer than that loses, a hill further in front still hides the figure, and
// figures keep their order among themselves (all are pulled alike). In the sun's shadow pass
// (orthographic) the rasterised depth is kept as it is (it carries the shadow bias), or the
// figure would shade itself.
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

float figure_front_depth(vec3 view, mat4 proj, float raster_z, float extra) {
	if (proj[3][3] == 1.0) {
		return raster_z;
	}
	float d = length(view);
	float near = proj[3][2] / (1.0 + proj[2][2]) * d / -view.z;  // the near plane (reversed Z), along this ray
	vec3 pulled = view * (pulled_distance(d, near, figure_pull) - extra) / d;
	vec4 c = proj * vec4(pulled, 1.0);
	return c.z / c.w;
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
