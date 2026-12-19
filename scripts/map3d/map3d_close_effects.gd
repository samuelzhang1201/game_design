class_name Map3DCloseEffects
extends RefCounted
## The finishing effects are spent up close:
## within map3d_close_effects_m a tier wears its msaa / screen_aa / ssao,
## farther out its far_* values (graphics_quality.csv, blank: the same) — at
## the opening view MSAA 4x with SSAO cost the high tier ~9 ms and matched
## shots showed no difference. Called on every camera move
## (Map3DEnvironment.follow_camera); only a value that changes is set, so a
## move costs nothing and only a crossing reallocates MSAA's targets.


## The tier's MSAA samples at `distance_m` (0: none): its msaa within map3d_close_effects_m,
## its far_msaa beyond. The woods smooth their cut-out edges only where it is on.
static func msaa(repo: DataRepository, row: Dictionary, distance_m: float) -> int:
	var near_v := Map3DQuality.num(row, "msaa", 0.0)
	if distance_m > repo.bal("map3d_close_effects_m"):
		return int(Map3DQuality.num(row, "far_msaa", near_v))
	return int(near_v)


static func apply(repo: DataRepository, vp: SubViewport, sky: Map3DSky, row: Dictionary,
		distance_m: float) -> void:
	var env: Environment = sky.environment if sky != null else null
	var far := distance_m > repo.bal("map3d_close_effects_m")
	var pick := func(key: String) -> float:
		var near_v := Map3DQuality.num(row, key, 0.0)
		return Map3DQuality.num(row, "far_" + key, near_v) if far else near_v
	if vp != null:
		var samples: Viewport.MSAA = {2: Viewport.MSAA_2X, 4: Viewport.MSAA_4X, 8: Viewport.MSAA_8X}.get(
			msaa(repo, row, distance_m), Viewport.MSAA_DISABLED)
		if vp.msaa_3d != samples:
			vp.msaa_3d = samples
		var aa: Viewport.ScreenSpaceAA = {1: Viewport.SCREEN_SPACE_AA_FXAA, 2: Viewport.SCREEN_SPACE_AA_SMAA}.get(
			int(pick.call("screen_aa")), Viewport.SCREEN_SPACE_AA_DISABLED)
		if vp.screen_space_aa != aa:
			vp.screen_space_aa = aa
	if env != null:
		var ao := sky.wants("ssao") and Map3DQuality.num(row, "ssao", 1.0) > 0.0 \
			and (not far or Map3DQuality.num(row, "far_ssao", 1.0) > 0.0)
		if env.ssao_enabled != ao:
			env.ssao_enabled = ao
