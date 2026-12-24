class_name Map3DPoses
extends RefCounted
## How often the pieces' figures are posed. Posing a skeleton and skinning its mesh is the dearest
## thing a standing figure does, and on a small one nobody sees every frame of it: each piece's
## height on the screen says how many times a second its players are advanced, by all the time since
## their last pose, so a clip runs at its own pace and the figure's place on the ground still moves
## in every frame. It advances every player of a piece and of its commander, those near by in every
## frame; a figure taken out of its piece (the fallen, the men leaving a field) is handed back to
## the engine (Map3DAnimator.by_hand).

## A player it advances: the time it is behind, and how much of it calls for a pose.
class Beat:
	var anim: AnimationPlayer
	var owed := 0.0
	var due := INF  ## less than a whole interval before its first pose: figures side by side take turns

var __beats: Dictionary[int, Beat] = {}  ## by the player's instance id


## After the pieces are placed and their clips picked: poses those whose turn it is. A piece off
## the view is not posed; its clips go on from there when it is seen again.
func step(repo: DataRepository, cam: Map3DCameraView, pieces: Dictionary, delta: float) -> void:
	for code: String in pieces:
		var piece: Map3DPiece = pieces[code]
		if not piece.lag.running:
			continue
		var px := height_px(cam, piece)
		var stands := rate(repo, px, true)
		var moves := rate(repo, px, false)
		for i in piece.build.anims.size():
			__beat(piece.build.anims[i], stands, moves, delta, i)
		var rider := Map3DCommanderRider.of_piece(piece)
		if rider != null:
			__beat(rider.player(), stands, moves, delta, piece.build.anims.size())
	for id: int in __beats.keys():
		if not is_instance_valid(__beats[id].anim):
			__beats.erase(id)


## How high `piece`'s figures stand on the screen, in the view's own pixels.
static func height_px(cam: Map3DCameraView, piece: Map3DPiece) -> float:
	var high := piece.battle.height_m if piece.in_battle() else piece.build.height_m * piece.seat.camp_scale
	return high / maxf(cam.camera.global_position.distance_to(piece.seat.ground) * cam.px_per_dist(), 0.0001)


## Poses a second for a figure `px` high; INF for every frame. One that does more than stand is
## taken a class higher: its feet are seen against the ground, and its strokes are fast.
static func rate(repo: DataRepository, px: float, stands: bool) -> float:
	var small := px < repo.bal("map3d_pose_mid_px")
	if px >= repo.bal("map3d_pose_full_px") or not small and not stands:
		return INF
	return repo.bal("map3d_pose_small_hz" if small and stands else "map3d_pose_mid_hz")


## `anim` posed if its turn has come: `stands` times a second while its figure stands, `moves` times
## while it does more. A clip played faster is posed as much more often, so a gallop at 4x has as
## many poses a stride as at 1x. `index` puts figures side by side on different frames.
func __beat(anim: AnimationPlayer, stands: float, moves: float, delta: float, index: int) -> void:
	if not Map3DAnimator.runs(anim):
		return
	var every := 1.0 / ((stands if Map3DAnimator.stands(anim) else moves) * maxf(anim.speed_scale, 1.0))
	var id := anim.get_instance_id()
	var beat: Beat = __beats.get(id)
	if beat == null:
		beat = Beat.new()
		beat.anim = anim
		beat.due = fmod(id % 1009 * 0.618 + index * 0.382, 1.0) * every
		__beats[id] = beat
		Map3DAnimator.by_hand(anim, true)
	beat.owed += delta
	if beat.owed + delta * 0.5 >= minf(beat.due, every):
		Map3DAnimator.advance(anim, beat.owed)
		beat.owed = 0.0
		beat.due = INF
