// A map figure is drawn OVER the houses and woods it stands among (2026-12-01:
// 人物和建筑重叠时，人物应该完全覆盖建筑之上…植被也是，显示人物优先). Every pass that draws a
// figure writes its depth pulled `figure_pull` metres (a figure is one world height at every
// zoom, as a house is) toward the camera along the view ray: a roof or a
// crown standing closer than that loses, a hill further in front still hides the figure, and
// figures keep their order among themselves (all are pulled alike). In the sun's shadow pass
// (orthographic) the rasterised depth is kept as it is (it carries the shadow bias), or the
// figure would shade itself.
global uniform float figure_pull;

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
