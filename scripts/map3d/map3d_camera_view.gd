class_name Map3DCameraView
extends RefCounted
## The camera the 3D map is seen through, for the parts that read it
## (docs/architecture/MAP3D.md): the Camera3D and the SubViewport it renders
## into, the view's size, the rig's pose (Map3DCameraRig writes it and says
## camera_moved), the pixel scales, and what the camera makes of the ground and
## the settlements on screen. It reads the ground (heights, the marked burgs)
## and the graphics tier; a part that reads it gets this at bind.

## The rig moved the camera; the HUD redraws on it.
@warning_ignore("unused_signal")  # emitted by Map3DCameraRig, which owns the pose
signal camera_moved

## The ground it looks at and the tier its pixel scale follows.
var ground: Map3DContext:
	get: return __ground.get_ref()
var qual: Map3DQualityView
var repo: DataRepository
var camera: Camera3D
var viewport: SubViewport
## The view's size, design px (Map3DView keeps it current).
var view_size := Vector2.ONE
## The rig's pose: Map3DCameraRig writes these, then emits camera_moved.
var target := Vector2.ZERO
var distance := 1.0
## How natural the water reads at this distance (the sea's share; the rivers follow).
var sea_natural := 0.0
var yaw := 0.0
## -> float, window px per design px (the canvas_items stretch). Unset: 1.
var window_scale_fn: Callable = Callable()
var __ground: WeakRef  ## the context owns this view: held, neither would be freed
var _proj_key: Array = []
var _proj: Array = []
var __marks: Array = []  ## a SettlementMark each marked burg, by code
var __kinds: Array = []  ## their SettlementKinds


## A settlement as the camera sees it (shown_settlements).
class SettlementMark extends RefCounted:
	var code := ""
	var kind: SettlementKind
	var world := Vector3.ZERO
	var dist_m := 0.0  ## from the camera
	var screen := Vector2.ZERO  ## design px
	var reach := 0.0  ## how far from `screen` a click still picks it (pick_reach_px)


## What the settlements of one group share.
class SettlementKind extends RefCounted:
	var spec: Dictionary  ## its row of map3d_settlements.csv
	var shown_m := 0.0  ## shown nearer than this
	var reach_at_1m := 0.0


## The settlements' ground moved (Map3DContext.settle_ground): the next projection is cut afresh.
func forget_projection() -> void:
	_proj_key = []
	__marks = []


func _init(p_ground: Map3DContext, p_qual: Map3DQualityView) -> void:
	__ground = weakref(p_ground)
	qual = p_qual
	repo = p_ground.repo


func window_scale() -> float:
	return float(window_scale_fn.call()) if window_scale_fn.is_valid() else 1.0


## SubViewport px per design px: every projection, ray and px uniform uses it.
func viewport_px_scale() -> float:
	return Map3DQuality.px_scale(qual.q(), window_scale())


## A world point in design px, or null behind the camera.
func project(world_pos: Vector3) -> Variant:
	if camera == null or camera.is_position_behind(world_pos):
		return null
	return camera.unproject_position(world_pos) / viewport_px_scale()


## The ground under a point of the view (design px), or null for the sky.
func ground_at(pos: Vector2) -> Variant:
	if camera == null:
		return null
	var px := pos * viewport_px_scale()
	return Map3DGeometry.ground_hit(camera.project_ray_origin(px),
		camera.project_ray_normal(px), ground.height_at)


## Ground metres under one design px at the target (the scale bar's measure).
func metres_per_pixel() -> float:
	return Map3DGeometry.metres_per_pixel(distance, repo.bal("map3d_fov_deg"),
		maxf(view_size.y, 1.0))


## Metres per SubViewport px per metre of camera distance (every screen-constant shader).
func px_per_dist() -> float:
	var h := float(maxi(viewport.size.y, 1)) if viewport != null else 1.0
	return 2.0 * tan(deg_to_rad(repo.bal("map3d_fov_deg")) * 0.5) / h


## How far from the eye a thing `tall_m` high still throws a shadow: as far as it is
## map3d_shadow_min_px SubViewport px high.
func shadow_reach_m(tall_m: float) -> float:
	return tall_m / (repo.bal("map3d_shadow_min_px") * px_per_dist())


## Every settlement the camera still shows, by code, cut once per pose: what
## settlement_ring.gdshader draws, which is before the camera and short of its
## tier's max_view_m x the ring's fade_start (where the ring begins to fade).
## What no camera changes (which they are, their kind and ground) is kept from
## cut to cut; a mark's own figures are the last cut's, so read it, keep none.
func shown_settlements() -> Array:
	if camera == null:
		return []
	var key := [camera.global_transform, view_size, viewport_px_scale()]
	if key == _proj_key:
		return _proj
	if __marks.is_empty():
		__stand_marks()
	var fade_start := Map3DLayerSettlements.fade_start()
	# A footprint is its kind's, and on screen it shrinks with the distance: one
	# reach a kind, at a metre, gives every town's.
	for kind: SettlementKind in __kinds:
		kind.shown_m = float(kind.spec["max_view_m"]) * fade_start
		kind.reach_at_1m = pick_reach_px(kind.spec, 1.0)
	var out: Array = []
	var s := viewport_px_scale()
	var eye := camera.global_position
	var pick_px := repo.bal("map3d_pick_px")
	for mark: SettlementMark in __marks:
		var dist_m := eye.distance_to(mark.world)
		if dist_m >= mark.kind.shown_m or camera.is_position_behind(mark.world):
			continue
		mark.dist_m = dist_m
		mark.screen = camera.unproject_position(mark.world) / s
		mark.reach = maxf(mark.kind.reach_at_1m / dist_m, pick_px)
		out.append(mark)
	# shared, cached per pose: callers read it, never mutate it
	out.make_read_only()
	_proj = out
	_proj_key = key
	return out


func __stand_marks() -> void:
	__kinds = []
	var kinds := {}  # group -> its SettlementKind
	for code: String in ground.marked_burgs():
		var group := String(repo.burgs[code].get("group", ""))
		if not kinds.has(group):
			var kind := SettlementKind.new()
			kind.spec = repo.map3d_settlements[group]
			kinds[group] = kind
			__kinds.append(kind)
		var mark := SettlementMark.new()
		mark.code = code
		mark.kind = kinds[group]
		mark.world = ground.burg_ground(code)
		__marks.append(mark)


## The screen squares (design px) of every DRAWN settlement dot — what the
## counters and landmarks keep clear of.
## Sizes on Map3DLayerSettlements.drawn_px, NEVER pick_reach_px's ground
## footprint (conflating the two crowds landmarks out of ground where the dot
## is hidden).
## A hidden dot — nearer than the dot's own threshold, or not shown — no rect.
func settlement_rects() -> Array:
	var out: Array = []
	var min_view_m := Map3DGeometry.settlement_dot_min_view_m(repo, ground.meta, view_size.y)
	for mark: SettlementMark in shown_settlements():
		if min_view_m > 0.0 and mark.dist_m <= min_view_m:
			continue
		var r := Map3DLayerSettlements.drawn_px(mark.kind.spec) * 0.5 + 2.0
		out.append(Rect2(mark.screen - Vector2(r, r), Vector2(r, r) * 2.0))
	return out


## A settlement's click reach in DESIGN px: the projected ground its kind takes
## (`spec`, its row of map3d_settlements.csv), never below map3d_pick_px, whether or not its dot is drawn. NOT
## settlement_rects()' measure (the dot's on-screen size).
func pick_reach_px(spec: Dictionary, dist_m: float) -> float:
	var world_r := float(spec["ground_m"])
	var m_per_px := Map3DGeometry.metres_per_pixel(dist_m, repo.bal("map3d_fov_deg"),
		maxf(view_size.y, 1.0))
	return maxf(world_r / maxf(m_per_px, 0.0001), repo.bal("map3d_pick_px"))
