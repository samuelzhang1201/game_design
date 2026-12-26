@tool
class_name Map3DKing
extends Node3D
## An independent royal traveller. UI supplies copied state and today's path;
## this layer only draws it and never advances the simulation.
##
## Riding with a regiment that is drawn up in a battle he is a man among its men: as small as they
## are, behind their rear rank. The kernel keeps a fighting unit's point at the battle's place, so
## at his own point he would stand, a piece's size, between the two lines. A rite before the battle
## takes him out before those men and back (Map3DRiteShow).

@export var preview := false: set = set_preview
@export var model: PackedScene
@export var size_ratio := 1.0
@export var stride_m := 2.4

var ctx: Map3DContext
## The camera this part reads (Map3DCameraView), given at bind.
var cam: Map3DCameraView
## The game this part draws (Map3DGameView), given at bind.
var game: Map3DGameView
var __units: Map3DLayerUnits  ## the layer whose block he stands behind in a battle (null: none), given at bind
var selected := false
var _snapshot := Map3DSnapshot.new()
var _piece: Map3DPiece
var _track: Map3DTrack  ## null before he is first drawn
var _seated: Array = []  ## [where, yaw, scale] he was last seated with: seated anew only when one changes
var _rect := Rect2()
var __rest: Array = []  ## what he last stood by at rest: while it is the same nothing is worked out
var _observing := false
var _previous := Vector2.INF
var _start_share := 0.0
var _origin_m := Vector2.ZERO
var _day := -1
var _route_key: Array = []
var _command_s := 0.0

func set_preview(on: bool) -> void:
	preview = on
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	Map3DPreview.clear_generated(self)
	_piece = null
	_seated = []
	transform = Transform3D.IDENTITY
	if on:
		var context := Map3DPreview.context_for(self)
		Map3DPreview.prepare(self, context)
		var viewport := Map3DWorld.editor_viewport_3d()
		if viewport != null:
			context.cam.camera = viewport.get_camera_3d()
		bind(context, context.cam, context.game)
		apply_snapshot(Map3DSnapshot.new(KingSystem.initial_state(context.repo)))
		step(0.0)
	Map3DPreview.sync_viewport(self)

func bind(context: Map3DContext, p_cam: Map3DCameraView, p_game: Map3DGameView, units: Map3DLayerUnits = null) -> void:
	ctx = context
	cam = p_cam
	game = p_game
	__units = units
	__rest = []

func apply_snapshot(snapshot: Map3DSnapshot) -> void:
	var king := snapshot.king
	var key: Array = [king.x_m, king.y_m, king.route, king.follow_code, snapshot.king_path]
	var day := snapshot.absolute_day
	var share := maxf(game.share_of(day), 0.0) if game != null else 0.0
	if ctx != null and day == _day and key != _route_key and key.slice(0, 2) == _route_key.slice(0, 2):
		_origin_m = position_m(share)
		_start_share = share
		var anim: AnimationPlayer = _anim()
		var command := Map3DAnimator.clip_named(anim, Map3DAnimator.row_of(ctx.repo.map3d_animation,
			Map3DSituations.KING_COMMANDING).action) if anim != null else ""
		_command_s = anim.get_animation(command).length if command != "" else 0.0
	elif day != _day or key.slice(0, 2) != _route_key.slice(0, 2):
		_start_share = 0.0
		_origin_m = Vector2(king.at())
	_day = day
	_route_key = key.duplicate(true)
	_snapshot = snapshot

static func along(origin: Vector2, path: Array, share: float) -> Vector2:
	var points := PackedVector2Array([Vector2(origin)])
	for point: Vector2i in path:
		points.append(Vector2(point))
	return Vector2(origin) if path.is_empty() else MarchRoute.along(points, clampf(share, 0.0, 1.0))

func position_m(share: float) -> Vector2:
	var progress := clampf((share - _start_share) / maxf(1.0 - _start_share, 0.001), 0.0, 1.0)
	return along(_origin_m, _snapshot.king_path, progress)

func observe() -> void:
	_observing = true

## His row of map3d_animation.csv (Map3DSituations.king): riding ends his looking about.
func row_for(moving: bool) -> FigureClip:
	if moving:
		_observing = false
	return Map3DAnimator.pick(ctx.repo.map3d_animation, Map3DSituations.king(moving, _command_s > 0.0, _observing))

func screen_rect() -> Rect2:
	return _rect

func step(delta: float) -> void:
	if ctx == null or cam.camera == null or model == null or not _snapshot.king.is_placed():
		_rect = Rect2()
		__rest = []
		visible = false
		return
	visible = true
	if _piece == null:
		var figure := model.instantiate() as Node3D
		add_child(figure)
		var span := Map3DUnits.model_size(figure)
		var b := Map3DPieceBuild.new()
		b.node = self
		b.figs = [figure]
		b.height_m = maxf(span.y, 0.01)
		b.extent = Map3DUnits.stand_extent(figure)
		var anim := Map3DUnits.find_anim(figure)
		if anim != null:
			b.anims = [anim]
		_piece = Map3DPiece.new(b)
		__rest = []
	var metres := position_m(game.share_of(_snapshot.absolute_day))
	var path: Array = _snapshot.king_path
	var moving := game.clock_speed() > 0 and not path.is_empty() and position_m(0.0).distance_to(position_m(1.0)) > 0.5
	var block := __block()
	var now := [_snapshot, metres, selected, _observing, size_ratio, cam.camera.global_transform, cam.camera.fov, cam.view_size, cam.viewport_px_scale()]
	if now == __rest and not moving and block == null:
		return
	__rest = []
	var at := ctx.to_world(metres / MapCoords.metres_per_pack_px(ctx.repo))
	if _previous == Vector2.INF:
		_previous = at
	if _track == null:
		_track = Map3DTrack.new(_previous)
	_track.advance(at)
	var heading := _track.heading
	if heading == Vector2.ZERO and not path.is_empty():
		heading = Vector2(path[0]) - position_m(0.0)
	var yaw := Map3DUnits.yaw_for(heading, Vector2.ZERO, at)
	var ref_m := Map3DGeometry.distance_for_bar(ctx.repo, ctx.meta, ctx.repo.bal("map3d_zoom_start_scale"), cam.view_size.y)
	var scale_m := Map3DUnits.scale_for(ctx.repo, ctx.repo.bal("map3d_fov_deg"), cam.view_size.y,
		ref_m, _piece.build.height_m, size_ratio * (ctx.repo.bal("map3d_piece_size") if block == null else 1.0))
	var part: Map3DRiteShow.Rider = null  # what a rite before the battle has him do
	if block != null:
		at = __behind(block, scale_m)
		yaw = Map3DUnits.facing_yaw(MapCoords.facing_vector(block.battle.facing_deg))
		moving = block.battle.marching
		part = __units.rite_show.stage(Map3DRiteShow.Home.new(at, yaw, _piece.build.extent * scale_m, __gallop_m() * scale_m))
	if part != null:
		at = part.at
		yaw = part.yaw
		moving = part.moving
	if _seated != [at, yaw, scale_m]:
		_seated = [at, yaw, scale_m]
		Map3DUnitRig.seat(ctx.repo, ctx.height_at, _piece, at, yaw, scale_m)
	Map3DUnitGlow.place(ctx.repo, ctx.height_at, _piece, selected, scale_m)
	var anim := _anim()
	if anim != null:
		var row := row_for(moving)
		if part != null and part.situation != "":
			row = Map3DAnimator.row_of(ctx.repo.map3d_animation, part.situation)
		var action := row.action
		var clip := Map3DAnimator.clip_named(anim, action)
		if clip != "":
			if _piece.clip.action != action:
				Map3DAnimator.play(anim, clip, row.blend_s)
				Map3DUnitAction.set_action(_piece, action)
			var length := anim.get_animation(clip).length
			anim.speed_scale = Map3DUnitRig.gait_rate(at.distance_to(_previous) / maxf(delta, 0.001),
				scale_m, length, stride_m, ctx.repo.bal("map3d_unit_anim_min"),
				ctx.repo.bal("map3d_unit_anim_max")) if moving else 1.0

	if at == _previous and not moving and block == null and _command_s <= 0.0:
		__rest = now  # he stood here the frame before too, and does what he goes on doing
	_previous = at
	_command_s = maxf(_command_s - delta, 0.0)
	_rect = Map3DUnits.screen_box(cam.camera, position, _piece.build.height_m * scale_m,
		_piece.build.extent.x * scale_m, cam.viewport_px_scale())


## The battle block he stands with: the one before which he does a rite, else that of the regiment he
## rides with; null when he rides with none or it is in no battle.
func __block() -> Map3DPiece:
	var code := __units.rite_show.king_code() if __units != null else ""
	if code == "":
		code = _snapshot.king.follow_code
	var piece := __units.built_piece(code) if __units != null and code != "" else null
	return piece if piece != null and piece.in_battle() and not piece.battle.groups.is_empty() else null


## His place behind `block`, world XZ, at his scale `k`: clear of its rear rank as its men are drawn,
## and beside its mounted commander when it has one (Map3DCommanderRider stands behind the middle).
func __behind(block: Map3DPiece, k: float) -> Vector2:
	var face := MapCoords.facing_vector(block.battle.lay_deg)
	var points := PackedVector2Array()
	var tails := PackedFloat32Array()
	for group: Map3DPiece.Group in block.battle.groups:
		var figure := group.figure.build
		points.append(Vector2(figure.node.global_position.x, figure.node.global_position.z))
		tails.append(figure.bounds_model.end.z * figure.node.global_basis.get_scale().x)
	var half := _piece.build.extent * k
	var aside := 2.0 * half.y if Map3DCommanderRider.of_piece(block) != null else 0.0
	return Map3DCommanderRider.rear_of(points, tails, face) + Vector2(-face.y, face.x) * aside \
		- face * Map3DCommanderRider.lead_m(_piece.build.extent.y, ctx.repo.bal("map3d_commander_rear_gap"), k)


## The model metres a second his gallop covers.
func __gallop_m() -> float:
	var anim := _anim()
	var clip := Map3DAnimator.clip_named(anim, Map3DAnimator.row_of(ctx.repo.map3d_animation, Map3DSituations.KING_RIDING).action) if anim != null else ""
	return stride_m / anim.get_animation(clip).length if clip != "" else stride_m


## The king's AnimationPlayer, null before his figure is made (or with none).
func _anim() -> AnimationPlayer:
	return _piece.build.anims[0] if _piece != null and not _piece.build.anims.is_empty() else null
