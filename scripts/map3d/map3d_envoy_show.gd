class_name Map3DEnvoyShow
extends Node3D
## The envoys before a field battle (docs/design/BATTLE_PARLEY.md §5.1, §6), acted out on the ground
## between the two lines: a rider of each side rides out from the front of his line, the two halt
## facing each other in the middle while the talk lasts, and each rides back when it is over.
##
## It plays the battle snapshot's copied `envoy_shows` rows (BattlePresentation.map_snapshot) over
## the Units layer's live pieces and reads no battle state: a row is there while the king has the
## choice, and its going sends the riders home. Real seconds, as the clock stands still meanwhile.

const NAME := "EnvoyShow"


class Rider:
	var node: Node3D
	var anim: AnimationPlayer  ## null for a model with no clips
	var from: Vector2  ## the front he rides from, world XZ
	var to: Vector2  ## where he halts
	var scale := 1.0
	var situation := ""  ## the map3d_animation.csv row he plays


class Meeting:
	var riders: Array[Rider] = []
	var out := 0.0  ## how far they have ridden out: 0 at their lines, 1 in the middle
	var on := true  ## the talk lasts


var __ctx: Map3DContext
var __cam: Map3DCameraView
var __scene: PackedScene  ## the rider's model
var __meetings: Dictionary = {}  ## a row's key -> Meeting
var __waiting: Array = []  ## the snapshot's rows whose battle blocks are not drawn yet
var __pieces: Dictionary = {}  ## the layer's live pieces, code -> Map3DPiece


func _init() -> void:
	name = NAME


func bind(ctx: Map3DContext, cam: Map3DCameraView, scene: PackedScene) -> void:
	__ctx = ctx
	__cam = cam
	__scene = scene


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
	if __ctx == null or __scene == null:
		return
	for row: Dictionary in __waiting.duplicate():
		var crown: Map3DPiece = __pieces.get(String(row["crown_code"]))
		var enemy: Map3DPiece = __pieces.get(String(row["enemy_code"]))
		if not (Map3DDuelShow.lined(crown) and Map3DDuelShow.lined(enemy)):
			continue
		__waiting.erase(row)
		var fronts: Array[Vector2] = [Map3DDuelShow.front(__ctx, crown), Map3DDuelShow.front(__ctx, enemy)]
		var way := (fronts[1] - fronts[0]).normalized()
		if way == Vector2.ZERO:
			way = WarFront.facing_vector(crown.battle.facing_deg)
		var middle := (fronts[0] + fronts[1]) / 2.0
		var meeting := Meeting.new()
		for i in 2:
			var rider := __rider(fronts[i])
			var half := Map3DUnits.stand_extent(rider.node).y * rider.scale * (1.0 + __ctx.repo.bal("map3d_envoy_gap_lengths"))
			rider.to = middle + way * half * (-1.0 if i == 0 else 1.0)
			meeting.riders.append(rider)
		__meetings[String(row["key"])] = meeting
		for rider: Rider in meeting.riders:
			__pose(rider, meeting, true)


## A rider at `from`, drawn as large as the champions (Map3DDuelShow.ARM's size).
func __rider(from: Vector2) -> Rider:
	var repo := __ctx.repo
	var out := Rider.new()
	out.node = __scene.instantiate() as Node3D
	out.from = from
	add_child(out.node)  # no owner: never saved into the authored scene
	Map3DFigureFront.apply(out.node)  # drawn over houses and woods
	out.anim = Map3DUnits.find_anim(out.node)
	out.scale = Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), __cam.view_size.y,
		Map3DGeometry.distance_for_bar(repo, __ctx.meta, repo.bal("map3d_zoom_start_scale"), __cam.view_size.y),
		maxf(Map3DUnits.model_size(out.node).y, 0.01), float((repo.army_art.get(Map3DDuelShow.ARM, {}) as Dictionary).get("size", "1")))
	return out


## `rider` stood, turned and played as far out as his meeting is: outward he faces the other, and
## so he does halted; on his way back, his own line.
func __pose(rider: Rider, meeting: Meeting, moving: bool) -> void:
	var xz := rider.from.lerp(rider.to, meeting.out)
	var way := (rider.to - rider.from) * (1.0 if meeting.on else -1.0)
	rider.node.transform = Transform3D(Basis(Vector3.UP, Map3DUnits.facing_yaw(way)).scaled(Vector3.ONE * rider.scale),
		Vector3(xz.x, __ctx.height_at(xz), xz.y))
	var situation := Map3DSituations.COURIER_GALLOPING if moving else Map3DSituations.COURIER_WAITING
	if rider.situation == situation or rider.anim == null:
		return
	rider.situation = situation
	var row := Map3DAnimator.row_of(__ctx.repo.map3d_animation, situation)
	var clip := Map3DAnimator.clip_named(rider.anim, String(row["action"]))
	if clip != "":
		Map3DAnimator.play(rider.anim, clip, float(row["blend_s"]))
