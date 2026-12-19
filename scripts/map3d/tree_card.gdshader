shader_type spatial;
render_mode skip_vertex_transform, cull_disabled, depth_prepass_alpha;
// The woods' photo cards with the hard cut (low and medium, and every tier past
// map3d_close_effects_m, where no MSAA is worn): all of it is tree_card.gdshaderinc.
#include "res://scripts/map3d/tree_card.gdshaderinc"
