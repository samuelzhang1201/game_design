class_name Map3DDuelPace
extends RefCounted
## How a figure is taken out of its piece's action and given back to it: one that fights stands its
## guard (`claim`) in its place in the block, and goes back to its piece's own action when its fight
## is over (`hand_back`); and the pace of a walk (`step_rate`). Static: it keeps nothing.

static func claim(f: Map3DDuellist, tune: Dictionary) -> void:
	f.anim.set_meta("duel", true)
	Map3DClipChain.stop(f.anim)
	guard(f.anim, tune)


## A duellist stands his guard (map3d_animation.csv's duel_guard row).
static func guard(anim: AnimationPlayer, tune: Dictionary) -> void:
	var row := Map3DAnimator.row_of(tune.get("rows", {}), Map3DSituations.DUEL_GUARD)
	if not row.is_empty():
		start(anim, String(row["action"]), 0.0, float(row["blend_s"]), true)


## `anim`, the player of `piece`'s figure `key`, goes back to the piece's own action (its chain, if it chains).
static func hand_back(anim: AnimationPlayer, piece: Map3DPiece, key: String, tune: Dictionary) -> void:
	anim.remove_meta("duel")
	anim.speed_scale = 1.0
	var action := piece.clip.action
	if action == "":
		guard(anim, tune)
		return
	act(anim, piece, action, key, tune)


## Plays `action` on one figure of `piece`, its chain if it chains.
static func act(anim: AnimationPlayer, piece: Map3DPiece, action: String, key: String, tune: Dictionary) -> void:
	var clips: Array = piece.build.chains.get(action, [])
	Map3DAnimator.act([anim], action, float(Map3DAnimator.row_of(tune.get("rows", {}), Map3DSituations.FIGURE_RELEASED).get("blend_s", 0.0)), key,
		{} if clips.is_empty() else {"clips": clips, "lo": tune["chain_lo"], "hi": tune["chain_hi"],
			"guard": Map3DAnimator.row_of(tune.get("rows", {}), Map3DSituations.CHAIN_GUARD)})


## A stepping figure's MARCH rate: its drawn step `moved` (world XZ) this frame
## along the way it faces (`yaw`), in its model's metres (scale `k`), over what
## a `clip_s` loop walks (`stride_m`): 1 at its own pace, below 0 backing away.
static func step_rate(moved: Vector2, yaw: float, dt: float, k: float, clip_s: float, stride_m: float) -> float:
	if dt <= 0.0 or k <= 0.0 or stride_m <= 0.0:
		return 0.0
	return moved.dot(Vector2(-sin(yaw), -cos(yaw))) / dt / k * clip_s / stride_m


## A duel's clip (its strikes, replies and guard keep the duel's own blend, the
## schedule's: Map3DDuel), or a step's halt at its row's blend.
static func start(anim: AnimationPlayer, clip: String, at: float, blend_s: float = 0.15, guard: bool = false) -> void:
	var name := Map3DAnimator.clip_named(anim, clip) if is_instance_valid(anim) else ""
	if name == "" or guard and anim.current_animation == name:
		return  # a guard already held is not restarted
	Map3DAnimator.play_at(anim, name, blend_s, at)


static func length(anim: AnimationPlayer, clip: String) -> float:
	return anim.get_animation(Map3DAnimator.clip_named(anim, clip)).length
