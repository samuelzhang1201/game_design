// A map figure is drawn OVER the houses and woods it stands among (owner 2026-12-01:
// 人物和建筑重叠时，人物应该完全覆盖建筑之上…植被也是，显示人物优先). Every pass that draws a
// figure writes its depth pulled `figure_pull` metres (a figure is one world height at every
// zoom, as a house is) toward the camera along the view ray: a roof or a
// crown standing closer than that loses, a hill further in front still hides the figure, and
// figures keep their order among themselves (all are pulled alike). In the sun's shadow pass
// (orthographic) the rasterised depth is kept as it is (it carries the shadow bias), or the
// figure would shade itself.
global uniform float figure_pull;

float figure_front_depth(vec3 view, mat4 proj, float raster_z, float extra) {
	if (proj[3][3] == 1.0) {
		return raster_z;
	}
	float pull = figure_pull + extra;
	float d = length(view);
	vec3 pulled = view * max(d - pull, 0.05) / d;
	vec4 c = proj * vec4(pulled, 1.0);
	return c.z / c.w;
}
