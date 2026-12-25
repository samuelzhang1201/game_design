class_name Map3DAnimator
extends RefCounted
## The one place the 3D map starts a clip on a figure. Every
## `AnimationPlayer.play`, `seek` and `stop` in `scripts/map3d/` is made here,
## so what a figure is doing changes in one class; `test_map3d_animator.gd`
## scans the folder and fails on a call anywhere else.
##
## Which clip a figure plays, and its blend, is a row of map3d_animation.csv
## for the situation a resolver says it is in (Map3DSituations; `pick`). This
## class turns that into a clip: the action name to clip lookup, the blend and
## where in the clip it starts. A figure's pace (`speed_scale`) is the clock's
## and the gait's, and stays with its caller.


## The clips a figure stands in: nothing on him moves faster than a body's height in a second,
## where a stroke's blade or a gallop's hoof does five to ten.
const STANDS: Array[StringName] = [&"STANDBY", &"GARRISON", &"DEFEND"]


## The figure's clip for `action`, or "". A clip answers to an action whose
## name its own ends with; an action a rig may lack falls back in order
## (ATTACK → DRAW, DEFEND → GARRISON → STANDBY, …).
static func clip_named(anim: AnimationPlayer, action: String) -> String:
	var tries: Dictionary = {"ATTACK": ["ATTACK", "DRAW"], "STANDBY": ["STANDBY", "GARRISON"], "DEFEND": ["DEFEND", "GARRISON", "STANDBY"], "GARRISON": ["GARRISON", "STANDBY"]}
	for want: String in tries.get(action, [action]):
		for n: String in anim.get_animation_list():
			if n.to_upper().ends_with(want):
				return n
	return ""


## Blends into `clip` over `blend_s`, from wherever the player takes it up.
static func play(anim: AnimationPlayer, clip: String, blend_s: float) -> void:
	anim.play(clip, blend_s)


## Plays `clip` after the one now playing ends.
static func queue(anim: AnimationPlayer, clip: String) -> void:
	anim.queue(clip)


## Blends into `clip` and starts it at `at_s` seconds.
static func play_at(anim: AnimationPlayer, clip: String, blend_s: float, at_s: float) -> void:
	anim.play(clip, blend_s)
	anim.seek(at_s, true)


## Blends into `clip` and starts it at `share` (0..1) of its length: a hashed
## phase, so figures side by side never move in step.
static func play_from(anim: AnimationPlayer, clip: String, blend_s: float, share: float) -> void:
	anim.play(clip, blend_s)
	anim.seek(share * anim.current_animation_length, true)


## Lets `anim` run, or stops it where it is. By its processing, not by `active`: a player made
## active looks up every track of its clips again, and a zoom starts all the figures' in one frame.
static func run(anim: AnimationPlayer, on: bool) -> void:
	anim.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED


## Whether `anim` runs (`run`).
static func runs(anim: AnimationPlayer) -> bool:
	return anim.process_mode != Node.PROCESS_MODE_DISABLED


## Whether `anim` plays a clip its figure only stands in.
static func stands(anim: AnimationPlayer) -> bool:
	return STANDS.has(anim.current_animation)


## Whether `anim` waits to be advanced (`advance`, Map3DPoses) or the engine poses its figure in every
## frame. Set once when a figure joins or leaves a piece: like `active`, a change has it look up its
## tracks again.
static func by_hand(anim: AnimationPlayer, on: bool) -> void:
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL if on \
		else AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE


## Takes `anim` on by `delta` seconds, at its own pace, and poses its figure.
static func advance(anim: AnimationPlayer, delta: float) -> void:
	anim.advance(delta)


## Has `anim` look up the tracks of its clips now, which its first frame would do.
static func warm(anim: AnimationPlayer) -> void:
	anim.advance(0.0)


## Leaves the skeleton at `clip`'s pose at `time_s`, the player stopped with its
## state kept (a turn's pivot pose, Map3DPivotProvider).
static func pose(anim: AnimationPlayer, clip: String, time_s: float) -> void:
	anim.play(clip, 0.0)
	anim.seek(time_s, true)
	anim.stop(true)


## Puts a piece's figures (`anims`) into an action by name, blended over
## `blend_s`; a figure without it keeps its own. A figure in a duel is skipped
## (its pair's turns play it, Map3DDuelDriver) and takes `action` when released.
## No figure is a clone: a MARCH starts at the figure's hashed phase of the clip
## (Map3DMarchLag.phase, `code` + index), any other action at its own seek. An
## action its arm plays as a `chain` (null: it does not) plays the chain's clips one
## after another instead.
static func act(anims: Array, action: String, blend_s: float, code: String = "",
		chain: Map3DClipChain = null) -> void:
	for i in anims.size():
		var anim: AnimationPlayer = anims[i]
		anim.set_meta("want_action", action)
		if anim.has_meta("duel"):
			continue
		if chain != null:
			chain.start(anim, action, code, i, blend_s)
			continue
		Map3DClipChain.stop(anim)
		var clip := clip_named(anim, action)
		if clip == "" or anim.current_animation == clip:
			continue
		# hashed per figure AND action: a lone body (index 0 under its own code)
		# never starts a loop at the same frame as its neighbours
		var share := Map3DMarchLag.phase(code, i) if action == "MARCH" \
			else Map3DMarchLag.unit("%s|%s|%d" % [code, action, i])
		play_from(anim, clip, blend_s, share)  # blended, never a snap


## The row of `rows` (DataRepository.map3d_animation) for the situation of
## highest priority in `situations` that has one, `arm`'s own before an `all`
## row; a blank one, with no action, if none has.
static func pick(rows: Dictionary[String, Array], situations: Array, arm: String = "") -> FigureClip:
	var best: FigureClip = null
	for situation: String in situations:
		var row := __find(rows, situation, arm)
		if row != null and (best == null or row.priority > best.priority):
			best = row
	return best if best != null else FigureClip.new()


## `situation`'s row for `arm` (its own, else `all`), a blank one, with no action, if it has none.
static func row_of(rows: Dictionary[String, Array], situation: String, arm: String = "") -> FigureClip:
	var row := __find(rows, situation, arm)
	return row if row != null else FigureClip.new()


static func __find(rows: Dictionary[String, Array], situation: String, arm: String) -> FigureClip:
	var fallback: FigureClip = null
	for row: FigureClip in rows.get(situation, []):
		if arm != "" and row.arm == arm:
			return row
		if row.arm == "all":
			fallback = row
	return fallback
