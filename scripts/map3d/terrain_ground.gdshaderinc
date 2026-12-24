// The ground of the loaded map for a shader that lies on it, handed over by
// Map3DShaderGround: Terrain3D's height maps, a layer a region. Read as the
// terrain is drawn near the view: flat triangles between its vertices, never
// under the sea plane, the sea's height where there is no land.
// Map3DContext.height_at reads the same vertices bilinear, so on a cell whose
// corners do not lie in one plane the two part by up to a quarter of the twist.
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

// The ground at a world XZ: x its height, yz how fast it rises along x and z.
// A cell of the terrain is two triangles, and the diagonal turns with the cell
// (Terrain3D's tiles, terrain_3d_mesher.cpp): from the corner at `at` where the
// corner's two numbers add to an even number, across from it where they are odd.
vec3 ground(vec2 xz) {
	vec2 at = floor(xz / vertex_spacing);
	vec2 f = xz / vertex_spacing - at;
	float a = height_of(at);
	float b = height_of(at + vec2(1.0, 0.0));
	float c = height_of(at + vec2(0.0, 1.0));
	float d = height_of(at + vec2(1.0, 1.0));
	vec2 rise;
	float from = a;
	if (mod(at.x + at.y, 2.0) < 0.5) {
		rise = f.x >= f.y ? vec2(b - a, d - b) : vec2(d - c, c - a);
	} else if (f.x + f.y <= 1.0) {
		rise = vec2(b - a, c - a);
	} else {
		rise = vec2(d - c, d - b);
		from = b + c - d;
	}
	return vec3(from + dot(rise, f), rise / vertex_spacing);
}
