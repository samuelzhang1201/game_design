@tool
class_name Map3DKing
extends Node3D
## An independent royal traveller. UI supplies copied state and today's path;
## this layer only draws it and never advances the simulation.
##
## Riding with a regiment that is drawn up in a battle he is a man among its men: as small as they
## are, behind their rear rank. The kernel keeps a fighting unit's point at the battle's place, so
## at his own point he would stand, a piece's size, between the two lines.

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
var _snapshot: Dictionary = {}
var _piece: Map3DPiece
var _track: Dictionary = {}
var _seated: Array = []  ## [where, yaw, scale] he was last seated with: seated anew only when one changes
var _rect := Rect2()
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
		apply_snapshot({"king": KingSystem.initial_state(context.repo), "king_path": []})
		step(0.0)
	Map3DPreview.sync_viewport(self)

func bind(context: Map3DContext, p_cam: Map3DCameraView, p_game: Map3DGameView, units: Map3DLayerUnits = null) -> void:
	ctx = context
	cam = p_cam
	game = p_game
	__units = units

func apply_snapshot(snapshot: Dictionary) -> void:
	var king: Dictionary = snapshot.get("king", {})
	var key: Array = [king.get("x_m", 0), king.get("y_m", 0), king.get("route", []), king.get("follow_code", ""), snapshot.get("king_path", [])]
	var day := int(snapshot.get("absolute_day", 0))
	if ctx != null and day == _day and key != _route_key and key.slice(0, 2) == _route_key.slice(0, 2):
		_origin_m = position_m(game.day_share())
		_start_share = game.day_share()
		var anim: AnimationPlayer = _anim()
		var command := Map3DAnimator.clip_named(anim, String(Map3DAnimator.row_of(ctx.repo.map3d_animation,
			Map3DSituations.KING_COMMANDING).get("action", ""))) if anim != null else ""
		_command_s = anim.get_animation(command).length if command != "" else 0.0
	elif day != _day or key.slice(0, 2) != _route_key.slice(0, 2):
		_start_share = 0.0
		_origin_m = Vector2(float(king.get("x_m", 0)), float(king.get("y_m", 0)))
	_day = day
	_route_key = key.duplicate(true)
	_snapshot = snapshot.duplicate(true)

static func along(origin: Vector2, path: Array, share: float) -> Vector2:
	var points := PackedVector2Array([Vector2(origin)])
	for point: Vector2i in path:
		points.append(Vector2(point))
	return Vector2(origin) if path.is_empty() else MarchRoute.along(points, clampf(share, 0.0, 1.0))

func position_m(share: float) -> Vector2:
	var progress := clampf((share - _start_share) / maxf(1.0 - _start_share, 0.001), 0.0, 1.0)
	return along(_origin_m, _snapshot.get("king_path", []), progress)

func observe() -> void:
	_observing = true

## His row of map3d_animation.csv (Map3DSituations.king): riding ends his looking about.
func row_for(moving: bool) -> Dictionary:
	if moving:
		_observing = false
	return Map3DAnimator.pick(ctx.repo.map3d_animation, Map3DSituations.king(moving, _command_s > 0.0, _observing))

func screen_rect() -> Rect2:
	return _rect

func step(delta: float) -> void:
	_rect = Rect2()
	if ctx == null or cam.camera == null or model == null or (_snapshot.get("king", {}) as Dictionary).is_empty():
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
	var metres := position_m(game.day_share())
	var at := ctx.to_world(metres / ArmyRoute.metres_per_pack_px(ctx.repo))
	var path: Array = _snapshot.get("king_path", [])
	var moving := not path.is_empty() and position_m(0.0).distance_to(position_m(1.0)) > 0.5 and game.clock_speed() > 0
	if _previous == Vector2.INF:
		_previous = at
	_track = Map3DUnits.track(_track, _previous, at)
	var heading: Vector2 = _track.get("heading", Vector2.ZERO)
	if heading == Vector2.ZERO and not path.is_empty():
		heading = Vector2(path[0]) - position_m(0.0)
	var yaw := Map3DUnits.yaw_for(heading, Vector2.ZERO, at)
	var block := __block()
	var ref_m := Map3DGeometry.distance_for_bar(ctx.repo, ctx.meta, ctx.repo.bal("map3d_zoom_start_scale"), cam.view_size.y)
	var scale_m := Map3DUnits.scale_for(ctx.repo, ctx.repo.bal("map3d_fov_deg"), cam.view_size.y,
		ref_m, _piece.build.height_m, size_ratio * (ctx.repo.bal("map3d_piece_size") if block == null else 1.0))
	if block != null:
		at = __behind(block, scale_m)
		yaw = Map3DUnits.facing_yaw(WarFront.facing_vector(block.battle.facing_deg))
		moving = block.battle.marching
	if _seated != [at, yaw, scale_m]:
		_seated = [at, yaw, scale_m]
		Map3DUnitRig.seat(ctx.repo, ctx.height_at, _piece, at, yaw, scale_m)
	Map3DUnitGlow.place(ctx.repo, ctx.height_at, _piece, selected, scale_m)
	var anim := _anim()
	if anim != null:
		var row := row_for(moving)
		var action := String(row.get("action", ""))
		var clip := Map3DAnimator.clip_named(anim, action)
		if clip != "":
			if _piece.clip.action != action:
				Map3DAnimator.play(anim, clip, float(row["blend_s"]))
				Map3DUnitAction.set_action(_piece, action)
			var length := anim.get_animation(clip).length
			anim.speed_scale = Map3DUnitRig.gait_rate(at.distance_to(_previous) / maxf(delta, 0.001),
				scale_m, length, stride_m, ctx.repo.bal("map3d_unit_anim_min"),
				ctx.repo.bal("map3d_unit_anim_max")) if moving else 1.0

	_previous = at
	_command_s = maxf(_command_s - delta, 0.0)
	_rect = Map3DUnits.screen_box(cam.camera, position, _piece.build.height_m * scale_m,
		_piece.build.extent.x * scale_m, cam.viewport_px_scale())


## The battle block of the regiment he rides with, null when he rides with none or it is in no battle.
func __block() -> Map3DPiece:
	var code := String((_snapshot["king"] as Dictionary).get("follow_code", ""))
	var piece := __units.built_piece(code) if __units != null and code != "" else null
	return piece if piece != null and piece.in_battle() and not piece.battle.groups.is_empty() else null


## His place behind `block`, world XZ, at his scale `k`: clear of its rear rank as its men are drawn,
## and beside its mounted commander when it has one (Map3DCommanderRider stands behind the middle).
func __behind(block: Map3DPiece, k: float) -> Vector2:
	var face := WarFront.facing_vector(block.battle.lay_deg)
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


## The king's AnimationPlayer, null before his figure is made (or with none).
func _anim() -> AnimationPlayer:
	return _piece.build.anims[0] if _piece != null and not _piece.build.anims.is_empty() else null


static func entry(snapshot: Dictionary, repo: DataRepository, state: GameState) -> Dictionary:
	var king: Dictionary = snapshot.get("king", {})
	var lines: Array = [Words.word("card.king.travel", String(king.get("travel_state", "stationary")))]
	var follow := String(king.get("follow_code", ""))
	if follow != "":
		lines.append(Words.say(repo, state, "card.king.with", {"who": MapObjects.label_of(repo, {"kind": "army", "code": follow}, state)}))
	var route: Array = king.get("route", [])
	if not route.is_empty():
		lines.append(Words.say(repo, state, "ui.king.on_road", {"n": route.size()}))
	return {"title": Words.say(repo, state, "ui.king.title"), "lines": lines, "ask": "", "obj": {"kind": "king"}}
