class_name Map3DClipChain
extends RefCounted
## An action that names SEVERAL clips (army_art.csv `chains`, e.g. the infantry's
## `ATTACK:ATTACK;SLASH;ATTACK_VAR1`) is a chain (a soldier picks his move by
## the moment): each figure plays one of its clips ONCE, stands in its guard (map3d_animation.csv's
## chain_guard row: GARRISON) for a pause, then plays the next. A chain is made by
## Map3DClipTune.chain and started by Map3DAnimator.act. Which clip and how long a pause are hashed
## from the regiment, the figure and the strike's count (Map3DMarchLag.unit), so a rank never strikes
## in step and a replay looks the same. View-only: the kernel never sees it.


## One figure on a chain.
class Play:
	var chain: Map3DClipChain
	var action := ""  ## the action the chain answers
	var code := ""  ## the regiment's and the figure's hash
	var index := 0
	var strikes := 0  ## how many clips it has played

	func _init(p_chain: Map3DClipChain, p_action: String, p_code: String, p_index: int) -> void:
		chain = p_chain
		action = p_action
		code = p_code
		index = p_index


var clips: Array = []  ## the clips it plays by turns
var rest_min_s := 0.0  ## the shortest guard between two of them
var rest_max_s := 0.0  ## the longest
var guard := ""  ## the clip it stands its guard in
var guard_blend_s := 0.0


func _init(p_clips: Array, p_rest_min_s: float, p_rest_max_s: float, p_guard: String, p_guard_blend_s: float) -> void:
	clips = p_clips
	rest_min_s = p_rest_min_s
	rest_max_s = p_rest_max_s
	guard = p_guard
	guard_blend_s = p_guard_blend_s


## `art`'s chains: action -> [clip, ...], from "ACTION:clip;clip|ACTION:clip;clip".
static func of_art(art: Dictionary) -> Dictionary:
	return of_column(art, "chains")


## Any `art` column in the chains' grammar (`chains`, the duel's `duel`).
static func of_column(art: Dictionary, column: String) -> Dictionary:
	var out: Dictionary = {}
	for part: String in String(art.get(column, "")).split("|", false):
		var kv := part.split(":", false)
		if kv.size() != 2:
			continue
		var clips: Array = []
		for c: String in kv[1].split(";", false):
			clips.append(c.strip_edges())
		if not clips.is_empty():
			out[kv[0].strip_edges()] = clips
	return out


## Which of `count` clips figure `index` of `code` plays for its `n`th strike.
static func pick(code: String, index: int, n: int, count: int) -> int:
	return mini(int(Map3DMarchLag.unit("%s|strike|%d|%d" % [code, index, n]) * count), count - 1)


## The guard pause (seconds, lo..hi) before figure `index`'s `n`th strike.
static func rest_s(code: String, index: int, n: int, lo: float, hi: float) -> float:
	return lo + Map3DMarchLag.unit("%s|rest|%d|%d" % [code, index, n]) * (hi - lo)


## The chain `anim` is on, null when it is on none.
static func playing(anim: AnimationPlayer) -> Play:
	return anim.get_meta("chain") if anim.has_meta("chain") else null


## Puts `anim`, figure `index` of `code`, on this chain for `action` (already on it: left alone). The
## figure first stands its guard for its own pause, so the rank starts staggered.
func start(anim: AnimationPlayer, action: String, code: String, index: int, blend_s: float) -> void:
	if __on(anim, action):
		return
	anim.set_meta("chain", Play.new(self, action, code, index))
	if not anim.has_meta("chain_hooked"):
		anim.animation_finished.connect(__finished.bind(anim))
		anim.set_meta("chain_hooked", true)
	__stand(anim, blend_s, rest_s(code, index, 0, 0.0, rest_max_s))


## Leaves a chain: the figure's own clip takes over (Map3DAnimator.act).
static func stop(anim: AnimationPlayer) -> void:
	if anim.has_meta("chain"):
		anim.remove_meta("chain")


## Whether `anim` is still on the chain it was started on for `action`.
static func __on(anim: AnimationPlayer, action: String) -> bool:
	return is_instance_valid(anim) and anim.has_meta("chain") and playing(anim).action == action


static func __stand(anim: AnimationPlayer, blend_s: float, wait_s: float) -> void:
	var play := playing(anim)
	var clip := Map3DAnimator.clip_named(anim, play.chain.guard)
	if clip != "" and anim.current_animation != clip:
		Map3DAnimator.play(anim, clip, blend_s)
	var action := play.action
	if not anim.is_inside_tree():
		return
	anim.get_tree().create_timer(wait_s).timeout.connect(func() -> void:
		if __on(anim, action):
			__strike(anim))


static func __strike(anim: AnimationPlayer) -> void:
	var play := playing(anim)
	var clips_of := play.chain.clips
	var clip := Map3DAnimator.clip_named(anim, String(clips_of[pick(play.code, play.index, play.strikes, clips_of.size())]))
	play.strikes += 1
	if clip != "":
		Map3DAnimator.play_at(anim, clip, 0.2, 0.0)


## A strike played out: its guard, then the next after this figure's pause.
static func __finished(_clip: StringName, anim: AnimationPlayer) -> void:
	var play := playing(anim)
	if play != null:
		__stand(anim, play.chain.guard_blend_s,
			rest_s(play.code, play.index, play.strikes, play.chain.rest_min_s, play.chain.rest_max_s))
