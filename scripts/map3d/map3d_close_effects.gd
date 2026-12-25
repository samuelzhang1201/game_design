class_name Map3DCloseEffects
extends RefCounted
## The finishing effects are spent up close:
## within map3d_close_effects_m a tier wears its msaa / screen_aa / ssao,
## farther out its far_* values (graphics_quality.csv, blank: the same) — at
## the opening view MSAA 4x with SSAO costs the high tier ~9 ms and matched
## shots show no difference. Called on every camera move
## (Map3DEnvironment.follow_camera); only a value that changes is set, so a
## move costs nothing and only a crossing reallocates MSAA's targets.


## The tier's MSAA samples at `distance_m` (0: none): its msaa within map3d_close_effects_m,
## its far_msaa beyond. The woods smooth their cut-out edges only where it is on.
static func msaa(repo: DataRepository, row: GraphicsTier, distance_m: float) -> int:
	return row.msaa_at(distance_m > repo.bal("map3d_close_effects_m"))


static func apply(repo: DataRepository, vp: SubViewport, sky: Map3DSky, row: GraphicsTier,
		distance_m: float) -> void:
	var env: Environment = sky.environment if sky != null else null
	var far := distance_m > repo.bal("map3d_close_effects_m")
	if vp != null:
		var samples: Viewport.MSAA = {2: Viewport.MSAA_2X, 4: Viewport.MSAA_4X, 8: Viewport.MSAA_8X}.get(
			row.msaa_at(far), Viewport.MSAA_DISABLED)
		if vp.msaa_3d != samples:
			vp.msaa_3d = samples
		var aa: Viewport.ScreenSpaceAA = {1: Viewport.SCREEN_SPACE_AA_FXAA, 2: Viewport.SCREEN_SPACE_AA_SMAA}.get(
			row.screen_aa_at(far), Viewport.SCREEN_SPACE_AA_DISABLED)
		if vp.screen_space_aa != aa:
			vp.screen_space_aa = aa
	if env != null:
		var ao := sky.wants("ssao") and row.ssao_at(far)
		if env.ssao_enabled != ao:
			env.ssao_enabled = ao
