class_name Map3DEnvoyShow
extends Node3D
## The envoys before a field battle (docs/design/BATTLE_PARLEY.md §5.1, §6), acted out on the ground
## between the two lines: a rider of each side, in his realm's colour under its banner (the mounted
## commander's figure, Map3DCommanderFigure), rides out from the front of his line; the two halt in
## the middle, each a little to his own right so that neither hides the other from behind his line,
## and turn to each other while the talk lasts; each rides back when it is over.
##
## It plays the battle snapshot's copied `envoy_shows` rows (BattlePresentation.map_snapshot) over
## the Units layer's live pieces and reads no battle state: a row is there while the king has the
## choice, and its going sends the riders home. Real seconds, as the clock stands still meanwhile.

const NAME := "EnvoyShow"
const TURN_FROM := 0.8  ## the share of his way out after which a rider turns towards the other


class Rider:
	var node: Node3D
	var anim: AnimationPlayer  ## null for a model with no clips
	var from: Vector2  ## the front he rides from, world XZ
	var to: Vector2  ## where he halts
	var meets := Vector2.ZERO  ## the way from there to the other
	var rate := 1.0  ## his gallop's speed that keeps the hooves to the ground he covers
	var scale := 1.0
	var situation := ""  ## the map3d_animation.csv row he plays


class Meeting:
	var riders: Array[Rider] = []
	var out := 0.0  ## how far they have ridden out: 0 at their lines, 1 in the middle
	var on := true  ## the talk lasts


var __ctx: Map3DContext
var __cam: Map3DCameraView
var __flags: ArtTable  ## the realms' flags
var __meetings: Dictionary = {}  ## a row's key -> Meeting
var __waiting: Array = []  ## the snapshot's rows whose battle blocks are not drawn yet
var __pieces: Dictionary = {}  ## the layer's live pieces, code -> Map3DPiece


func _init() -> void:
	name = NAME


func bind(ctx: Map3DContext, cam: Map3DCameraView, flags: ArtTable) -> void:
	__ctx = ctx
	__cam = cam
	__flags = flags


## The battle snapshot's `envoy_shows` rows: a new one sends two riders out once both its battle
## blocks are drawn, and one no longer there sends its riders back.
func apply(shows: Array, pieces: Dictionary) -> void:
	__pieces = pieces
	__waiting = shows.filter(func(row: Dictionary) -> bool: return not __meetings.has(String(row["key"])))
	for key: String in __meetings:
		(__meetings[key] as Meeting).on = shows.any(func(row: Dictionary) -> bool: return String(row["key"]) == key)
	__start()


## The riders on the field, the crown's first of each two (tests).
func riders() -> Array:
	var out: Array = []
	for meeting: Meeting in __meetings.values():
		for rider: Rider in meeting.riders:
			out.append(rider.node)
	return out


func _process(delta: float) -> void:
	__start()
	if __meetings.is_empty():
		return
	var step := delta / maxf(__ctx.repo.bal("map3d_envoy_ride_s"), 0.0001)
	for key: String in __meetings.keys():
		var meeting: Meeting = __meetings[key]
		var before := meeting.out
		meeting.out = move_toward(meeting.out, 1.0 if meeting.on else 0.0, step)
		if not meeting.on and meeting.out <= 0.0:
			for rider: Rider in meeting.riders:
				rider.node.queue_free()
			__meetings.erase(key)
			continue
		for rider: Rider in meeting.riders:
			__pose(rider, meeting, not is_equal_approx(before, meeting.out))


## Sends out the riders of every waiting row whose two blocks stand drawn.
func __start() -> void:
	if __ctx == null:
		return
	for row: Dictionary in __waiting.duplicate():
		var crown: Map3DPiece = __pieces.get(String(row["crown_code"]))
		var enemy: Map3DPiece = __pieces.get(String(row["enemy_code"]))
		if not (Map3DDuelShow.lined(crown) and Map3DDuelShow.lined(enemy)):
			continue
		__waiting.erase(row)
		var scene := Map3DAssetCache.scene(Map3DCommanderFigure.SCENE)
		if scene == null:
			Map3DWorldLoader.warn_once("commander", "map3d units: no model at " + Map3DCommanderFigure.SCENE)
			continue
		__meetings[String(row["key"])] = __meet([__rider(scene, String(row["crown_realm"])), __rider(scene, String(row["enemy_realm"]))],
			Map3DDuelShow.front(__ctx, crown), Map3DDuelShow.front(__ctx, enemy), WarFront.facing_vector(crown.battle.facing_deg))


## The meeting of two riders who set out from `ours` and `theirs`; `facing`: our line's, for two
## lines that stand on one point.
func __meet(riders: Array[Rider], ours: Vector2, theirs: Vector2, facing: Vector2) -> Meeting:
	var repo := __ctx.repo
	var way := (theirs - ours).normalized() if theirs != ours else facing
	var middle := (ours + theirs) / 2.0
	var meeting := Meeting.new()
	meeting.riders = riders
	for i in 2:
		var rider := riders[i]
		var out := way if i == 0 else -way
		var size := Map3DUnits.stand_extent(rider.node) * rider.scale   # half his width and length
		var length := 2.0 * size.y
		rider.from = ours if i == 0 else theirs
		rider.to = middle - out * length * (0.5 + repo.bal("map3d_envoy_gap_lengths") / 2.0) \
			+ Vector2(-out.y, out.x) * length * repo.bal("map3d_envoy_side_lengths")
		var clip := __clip(rider, Map3DSituations.COMMANDER_GALLOP)
		if clip != "":
			rider.rate = minf(rider.from.distance_to(rider.to) / maxf(repo.bal("map3d_envoy_ride_s"), 0.0001) \
				* rider.anim.get_animation(clip).length / (repo.bal("map3d_commander_gallop_stride_m") * rider.scale), repo.bal("map3d_unit_anim_max"))
	riders[0].meets = riders[1].to - riders[0].to
	riders[1].meets = -riders[0].meets
	for rider: Rider in riders:
		__pose(rider, meeting, true)
	return meeting


## A rider of `realm`, as large as a commander among his men in a battle (Map3DCommanderRider).
func __rider(scene: PackedScene, realm: String) -> Rider:
	var repo := __ctx.repo
	var out := Rider.new()
	out.node = scene.instantiate() as Node3D
	add_child(out.node)  # no owner: never saved into the authored scene
	Map3DCommanderFigure.set_flag(out.node, Map3DNationalFlag.texture_for(repo, __flags, realm))
	Map3DCommanderFigure.set_tint(out.node, repo, realm)
	Map3DFigureFront.apply(out.node)  # drawn over houses and woods
	out.anim = Map3DUnits.find_anim(out.node)
	out.scale = Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), __cam.view_size.y,
		Map3DGeometry.distance_for_bar(repo, __ctx.meta, repo.bal("map3d_zoom_start_scale"), __cam.view_size.y),
		maxf(Map3DUnits.model_size(out.node).y, 0.01), repo.bal("map3d_commander_size"))
	return out


## `rider` stood, turned and played as far out as his meeting is: he rides facing his way and turns
## to the other as he comes up to him; when it is over he rides back facing his own line.
func __pose(rider: Rider, meeting: Meeting, moving: bool) -> void:
	var xz := rider.from.lerp(rider.to, meeting.out)
	var yaw := Map3DUnits.facing_yaw(rider.to - rider.from)
	if meeting.on:
		yaw = lerp_angle(yaw, Map3DUnits.facing_yaw(rider.meets), smoothstep(TURN_FROM, 1.0, meeting.out))
	else:
		yaw += PI
	rider.node.transform = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * rider.scale),
		Vector3(xz.x, __ctx.height_at(xz), xz.y))
	var situation := Map3DSituations.COMMANDER_GALLOP if moving else Map3DSituations.COMMANDER_STANDING
	if rider.situation == situation or rider.anim == null:
		return
	rider.situation = situation
	var clip := __clip(rider, situation)
	if clip != "":
		Map3DAnimator.play(rider.anim, clip, float(Map3DAnimator.row_of(__ctx.repo.map3d_animation, situation)["blend_s"]))
		rider.anim.speed_scale = rider.rate if moving else 1.0


## The clip `rider` plays for `situation` (map3d_animation.csv); "" for a model without it.
func __clip(rider: Rider, situation: String) -> String:
	if rider.anim == null:
		return ""
	return Map3DAnimator.clip_named(rider.anim, String(Map3DAnimator.row_of(__ctx.repo.map3d_animation, situation)["action"]))
