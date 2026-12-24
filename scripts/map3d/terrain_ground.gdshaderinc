// The ground of the loaded map for a shader that lies on it, handed over by
// Map3DShaderGround: Terrain3D's height maps, a layer a region. Read as the
// terrain is drawn at that distance from the camera: flat triangles between
// the vertices of the level of detail in use there, never under the sea plane,
// the sea's height where there is no land.
// Map3DContext.height_at reads the nearest level's vertices bilinear, so on a
// cell whose corners do not lie in one plane the two part by up to a quarter of
// the twist.
uniform highp sampler2DArray height_maps : filter_nearest, repeat_disable;
uniform int region_map[1024];  // a region's layer plus one, 0 for none
uniform int region_map_size = 32;
uniform float region_size = 1024.0;  // terrain vertices a side
uniform float vertex_spacing = 1.0;
uniform float sea_y = 0.0;

// A terrain vertex's height.
float height_of(vec2 at) {
	ivec2 region = ivec2(floor(at / region_size)) + region_map_size / 2;
	if (any(lessThan(region, ivec2(0))) || any(greaterThanEqual(region, ivec2(region_map_size)))) {
		return sea_y;
	}
	int layer = region_map[region.y * region_map_size + region.x] - 1;
	return layer < 0 ? sea_y : max(texelFetch(height_maps, ivec3(ivec2(mod(at, region_size)), layer), 0).r, sea_y);
}

// Terrain3D's mesh_size, which the quality in use sets (Map3DEnvironment).
global uniform float terrain_mesh_size;

// The ground at a world XZ on cells of `n` vertices a side: x its height, yz how
// fast it rises along x and z. A cell is two triangles. On the nearest level
// (n 1) every cell is cut from its corner at `at` to the one across (+x, +z);
// on the coarser ones the cut turns with the cell, that way where the cell's
// two numbers add to an even number (terrain_3d_mesher.cpp).
vec3 ground_on(vec2 xz, float n) {
	float cell = vertex_spacing * n;
	vec2 at = floor(xz / cell);
	vec2 f = xz / cell - at;
	float a = height_of(at * n);
	float b = height_of((at + vec2(1.0, 0.0)) * n);
	float c = height_of((at + vec2(0.0, 1.0)) * n);
	float d = height_of((at + vec2(1.0, 1.0)) * n);
	if (n < 1.5 || mod(at.x + at.y, 2.0) < 0.5) {
		vec2 rise = f.x >= f.y ? vec2(b - a, d - b) : vec2(d - c, c - a);
		return vec3(a + dot(rise, f), rise / cell);
	}
	if (f.x + f.y <= 1.0) {
		return vec3(a + (b - a) * f.x + (c - a) * f.y, vec2(b - a, c - a) / cell);
	}
	return vec3(d + (c - d) * (1.0 - f.x) + (b - d) * (1.0 - f.y), vec2(d - c, d - b) / cell);
}

// The ground at a world XZ as it is drawn for a camera over `eye` (world XZ):
// x its height, yz how fast it rises along x and z. The level in use doubles
// its cells with the distance, and over the last part of its reach its vertices
// slide onto the next level's (Terrain3D's vertex shader: mesh size, distance,
// 0.55 to 0.95 of the way): there this is the two levels' heights mixed, which
// is near the drawn ground and not it.
vec3 ground(vec2 xz, vec2 eye) {
	float far = distance(xz, eye) / vertex_spacing;
	float whole = terrain_mesh_size + 4.0 + 0.95 * (terrain_mesh_size - 2.0);  // here a level has become the next
	float n = far < whole ? 1.0 : exp2(floor(log2(far / whole)) + 1.0);
	float morph = smoothstep(0.55, 0.95, (far / n - terrain_mesh_size - 4.0) / (terrain_mesh_size - 2.0));
	vec3 here = ground_on(xz, n);
	return morph > 0.0 ? mix(here, ground_on(xz, n * 2.0), morph) : here;
}
