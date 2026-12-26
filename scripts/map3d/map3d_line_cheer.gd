class_name Map3DLineCheer
extends RefCounted
## The lines that raise their weapons in a show before a battle (Map3DDuelShow, Map3DRiteShow): each
## figure whose arm has a CHEER (army_art.csv `duel`) plays it once, from its own hashed share of
## map3d_duel_cheer_spread_s after the moment, so a line never moves as one.

## A man still to raise his weapon.
class Man:
	var at := 0.0
	var anim: AnimationPlayer
	var clip := ""
	var blend_s := 0.0


var __men: Array[Man] = []  ## in time order


func clear() -> void:
	__men.clear()


## The figures of `piece` (block `code`) cheer from `t`, in the show's seconds.
func add(repo: DataRepository, piece: Map3DPiece, code: String, t: float) -> void:
	var clips: Array = repo.figure_art(piece.build.model).duel.get("CHEER", [])
	if clips.is_empty():
		return
	var anims := piece.build.anims
	for i in anims.size():
		var man := Man.new()
		man.at = t + Map3DMarchLag.unit("%s|CHEER|%d" % [code, i]) * repo.bal("map3d_duel_cheer_spread_s")
		man.anim = anims[i]
		man.clip = clips[Map3DClipChain.pick(code + "|CHEER", i, 0, clips.size())]
		man.blend_s = piece.clip.blend_s
		__men.append(man)
	__men.sort_custom(func(a: Man, b: Man) -> bool: return a.at < b.at)


## Everyone due by `t` raises his weapon.
func play(t: float) -> void:
	while not __men.is_empty() and __men[0].at <= t:
		__raise(__men.pop_front())


## A figure plays its CHEER once, over its piece's blend, then the clip it was playing (its block's action).
func __raise(man: Man) -> void:
	var anim := man.anim
	if not is_instance_valid(anim) or anim.has_meta("duel"):
		return  # a front-rank duellist's pair plays it (Map3DDuelDriver)
	var clip := Map3DAnimator.clip_named(anim, man.clip)
	if clip == "":
		return
	var back := anim.current_animation
	Map3DAnimator.play(anim, clip, man.blend_s)
	if back != "" and back != clip:
		Map3DAnimator.queue(anim, back)
