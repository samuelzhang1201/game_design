shader_type spatial;
render_mode skip_vertex_transform, cull_disabled, depth_prepass_alpha, alpha_to_coverage;
// The woods' photo cards with their cut-out smoothed through MSAA (alpha to coverage):
// high and ultra nearer than map3d_close_effects_m (Map3DLayerTrees). All of it is
// tree_card.gdshaderinc.
#define SMOOTH_EDGE
#include "res://scripts/map3d/tree_card.gdshaderinc"
