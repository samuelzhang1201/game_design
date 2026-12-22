shader_type spatial;
// The shade on the ground at a map figure's feet (Map3DUnitGround; its fall-off and darkness are
// the texture in scenes/map3d/unit_contact_shade.tscn). A flat patch on the figure's own seat,
// drawn `over_m` metres nearer the eye than it lies, so a fold in the ground never cuts it; the
// figures are pulled further (figure_front.gdshaderinc), so it never darkens them.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
#include "res://scenes/map3d/materials/figure_front.gdshaderinc"

uniform sampler2D patch : source_color, filter_linear_mipmap, repeat_disable;
uniform float over_m = 6.0;

void vertex() {
	POSITION = figure_front_position((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, over_m - figure_pull);
}

void fragment() {
	vec4 px = texture(patch, UV);
	ALBEDO = px.rgb;
	ALPHA = px.a;
}
