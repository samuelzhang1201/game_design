class_name Map3DAnimator
extends RefCounted
## The one place the 3D map starts a clip on a figure (#739, layer 2). Every
## `AnimationPlayer.play`, `seek` and `stop` in `scripts/map3d/` is made here,
## so what a figure is doing changes in one class; `test_map3d_animator.gd`
## scans the folder and fails on a call anywhere else.
##
## The callers still decide WHEN a figure changes clip (a march starts, a duel
## strikes, a courier gallops); this class decides HOW: the action name to clip
## lookup, the blend and where in the clip it starts. A figure's pace
## (`speed_scale`) is the clock's and the gait's, and stays with its caller.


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


## Blends into `clip` and starts it at `at_s` seconds.
static func play_at(anim: AnimationPlayer, clip: String, blend_s: float, at_s: float) -> void:
	anim.play(clip, blend_s)
	anim.seek(at_s, true)


## Blends into `clip` and starts it at `share` (0..1) of its length: a hashed
## phase, so figures side by side never move in step.
static func play_from(anim: AnimationPlayer, clip: String, blend_s: float, share: float) -> void:
	anim.play(clip, blend_s)
	anim.seek(share * anim.current_animation_length, true)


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
## action the piece's `chain` names ({"clips", "lo", "hi"}, Map3DClipChain)
## plays its clips one after another instead.
static func act(anims: Array, action: String, blend_s: float, code: String = "",
		chain: Dictionary = {}) -> void:
	for i in anims.size():
		var anim: AnimationPlayer = anims[i]
		anim.set_meta("want_action", action)
		if anim.has_meta("duel"):
			continue
		if not chain.is_empty():
			Map3DClipChain.start(anim, action, chain["clips"], code, i, chain["lo"], chain["hi"], blend_s)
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
