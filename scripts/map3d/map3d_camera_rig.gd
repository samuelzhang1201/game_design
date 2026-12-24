@tool
class_name Map3DCameraRig
extends Node3D
## The 3D map's camera: a target on the ground, a
## distance, a yaw, and a tilt that follows the distance (Map3DGeometry). Its
## height follows the wide ground (Map3DWideGround), not each hill under it. The
## pose lives in Map3DCameraView — every part reads it there — and each move
## ends in cam.camera_moved. A press on the compass eases the view back to
## north over map3d_compass_reset_s.

## Editor preview: an UNOWNED camera of its own over the map's
## centre at the opening zoom, so the other layers' previews are seen from
## where the game opens and nothing is written to the scene's own RigCamera.
@export var preview := false: set = set_preview

var ctx: Map3DContext
## The camera this part reads (Map3DCameraView), given at bind.
var cam: Map3DCameraView
var _camera: Camera3D
var __ground: Map3DWideGround
var _north_t := -1.0
var _north_from := 0.0


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	_ensure_camera()


func set_preview(on: bool) -> void:
	preview = on
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if on:
		preview_build(Map3DPreview.context_for(self))
	else:
		Map3DPreview.clear_generated(self)
		_camera = get_node_or_null("RigCamera") as Camera3D
		if _camera != null:
			# The preview camera is gone: the scene's own must take the view
			# back, or the SubViewport draws nothing. The
			# `current` this writes is cleared again before any save
			# (Map3DPreview.reset).
			_camera.make_current()
	Map3DPreview.sync_viewport(self)


## The rig over the map's centre at the opening zoom (the pose the game opens
## on), so the other layers' previews are seen from where the game opens. The
## scene's own RigCamera is AUTHORED — its transform and lens are saved
## properties — so a preview drives an UNOWNED camera of its own instead.
func preview_build(p_ctx: Map3DContext) -> void:
	Map3DPreview.prepare(self, p_ctx)
	if p_ctx.meta.is_empty():
		return
	ctx = p_ctx
	__ground = Map3DWideGround.new(ctx)
	cam = p_ctx.cam
	var preview_cam := Camera3D.new()
	preview_cam.name = "PreviewCamera"
	preview_cam.fov = p_ctx.repo.bal("map3d_fov_deg")
	preview_cam.near = p_ctx.repo.bal("map3d_near_m")
	preview_cam.far = p_ctx.repo.bal("map3d_far_m")
	Map3DPreview.clear_generated(self)
	add_child(preview_cam)  # no owner: never saved
	preview_cam.make_current()
	_camera = preview_cam
	cam.camera = preview_cam
	place(p_ctx.bounds.get_center(), start_distance(), 0.0)


## The rig's own camera, made once (on _ready, or on bind if the rig is not
## yet in a tree).
func _ensure_camera() -> void:
	if _camera != null:
		return
	_camera = get_node_or_null("RigCamera") as Camera3D
	if _camera == null:
		_camera = Camera3D.new()
		_camera.name = "RigCamera"
		add_child(_camera)


func bind(p_ctx: Map3DContext, p_cam: Map3DCameraView) -> void:
	_ensure_camera()
	ctx = p_ctx
	__ground = Map3DWideGround.new(ctx)
	cam = p_cam
	_camera.fov = ctx.repo.bal("map3d_fov_deg")
	_camera.near = ctx.repo.bal("map3d_near_m")
	_camera.far = ctx.repo.bal("map3d_far_m")
	_camera.make_current()
	cam.camera = _camera


func camera() -> Camera3D:
	return _camera


## Where the view opens: the scale bar spanning map3d_zoom_start_scale of the
## pack's measure (25 km by the scale bar).
func start_distance() -> float:
	return Map3DGeometry.distance_for_bar(ctx.repo, ctx.meta,
		ctx.repo.bal("map3d_zoom_start_scale"), cam.view_size.y)


## The farthest the rig may sit: screens/map3d/balance.csv's ceiling, and never so far that
## the SCALE BAR would read above map3d_zoom_max_scale of the pack's own
## measure (150 km at most, which lands on the
## ladder's 100 km rung). Before the view has a size there is no bar to read,
## so only the ceiling applies.
func max_distance() -> float:
	var r := ctx.repo
	return Map3DGeometry.zoom_ceiling_m(r.bal("map3d_zoom_max_m"), r.bal("map3d_zoom_max_scale"),
		Map3DGeometry.map_units_per_metre(r.map_info, ctx.meta), r.bal("map_scale_bar_max_px"),
		r.bal("map3d_fov_deg"), cam.view_size.y)


## Put the rig at a world XZ (clamped to the world), a distance (clamped to
## the zoom range, max_distance included) and a yaw. `tilt_deg` holds the camera at a tilt
## of its own (a picture's camera path; negative looks down) until the rig is next placed;
## NAN is the tilt the distance gives.
func place(target_xz: Vector2, distance_m: float, yaw_deg: float, tilt_deg := NAN) -> void:
	cam.target = Map3DGeometry.clamp_target(target_xz, ctx.bounds)
	cam.distance = clampf(distance_m, ctx.repo.bal("map3d_zoom_min_m"), max_distance())
	cam.yaw = yaw_deg
	cam.tilt = tilt_deg
	apply()


## The camera at the pose Map3DCameraView holds: as high over the wide ground as its
## distance and tilt make it, or higher where the land behind the target would swallow it.
func apply() -> void:
	var r := ctx.repo
	var pitch := cam.tilt if not is_nan(cam.tilt) else Map3DGeometry.pitch_for(cam.distance, r.bal("map3d_zoom_min_m"),
		r.bal("map3d_zoom_max_m"), r.bal("map3d_pitch_near_deg"), r.bal("map3d_pitch_far_deg"))
	var back := Map3DGeometry.pose(Vector3.ZERO, cam.distance, cam.yaw, pitch).origin
	var under := cam.target + Vector2(back.x, back.z)
	var height := Map3DGeometry.smooth_max(
		__ground.mean(cam.target, cam.distance * r.bal("map3d_camera_ground_share")) + back.y,
		__ground.top(under) + r.bal("map3d_camera_clear_m"), cam.distance * r.bal("map3d_camera_clear_band_share"))
	height = maxf(height, ctx.height_at(under) + _camera.near)
	_camera.transform = Map3DGeometry.pose(Vector3(cam.target.x, height - back.y, cam.target.y), cam.distance, cam.yaw, pitch)
	if hold_moved:
		_moved_held = true
	else:
		cam.camera_moved.emit()


## While true (the view handling a frame's input events), apply() moves the
## camera at once but holds camera_moved; flush() tells the listeners once
## (a trackpad sends several gestures a frame, and each would
## re-place every piece, re-check the houses and redraw the HUD).
var hold_moved := false
var _moved_held := false


## The held camera_moved, once, if the camera moved while it was held.
func flush() -> void:
	if _moved_held:
		_moved_held = false
		cam.camera_moved.emit()


func pan_by(screen_delta: Vector2) -> void:
	cam.target = Map3DGeometry.clamp_target(
		cam.target + Map3DGeometry.pan_delta(screen_delta, cam.metres_per_pixel(), cam.yaw), ctx.bounds)
	apply()


## Zoom to `new_distance` (clamped) keeping the ground under `pos` under it.
func zoom_at(pos: Vector2, new_distance: float) -> void:
	var anchor: Variant = cam.ground_at(pos)
	var d := Map3DGeometry.zoomed_by(new_distance, 1.0, ctx.repo.bal("map3d_zoom_min_m"),
		max_distance())
	if anchor != null:
		var a := anchor as Vector3
		cam.target = Map3DGeometry.clamp_target(
			Map3DGeometry.zoom_about(cam.target, Vector2(a.x, a.z), cam.distance, d), ctx.bounds)
	cam.distance = d
	apply()


## A middle-drag turn of `dx_px` screen px; it cancels a north ease.
func turn_by(dx_px: float) -> void:
	_north_t = -1.0
	cam.yaw -= dx_px * ctx.repo.bal("map3d_rotate_deg_per_px")
	apply()


func start_north() -> void:
	_north_from = cam.yaw
	_north_t = 0.0


## Once a frame: the input's held moves told (flush), then the compass's ease
## back to north.
func step(delta: float) -> void:
	flush()
	if _north_t < 0.0:
		return
	_north_t += delta / maxf(ctx.repo.bal("map3d_compass_reset_s"), 0.01)
	cam.yaw = Map3DGeometry.ease_yaw(_north_from, _north_t)
	if _north_t >= 1.0:
		_north_t = -1.0
		cam.yaw = 0.0
	apply()
