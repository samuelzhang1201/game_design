class_name Map3DDuelFalls
extends RefCounted
## The fallen of a battle (Map3DDuelDriver's falling): each body playing its death, holding, fading
## and freed, the men stepping up over it held back until it lies (Map3DFall.age). It owns the bodies.

var _bodies: Array[Map3DFall.Body] = []  ## the fallen


## A body (a group child taken out by Map3DFall.step_up) plays one of its arm's clips for the
## `fallen` row (map3d_animation.csv: DEATH, in army_art's duel column), then holds, fades and is
## freed (no DEATH clip: now); the men stepping up wait (Map3DFall.age). True when it lies as a body.
func fall(child: Map3DPiece, art: Dictionary, tune: Dictionary) -> bool:
	var anim: AnimationPlayer = child.build.anims[0] if not child.build.anims.is_empty() else null
	var row := Map3DAnimator.row_of(tune.get("rows", {}), Map3DSituations.FALLEN)
	var deaths: Array = Map3DClipChain.of_column(art, "duel").get(String(row.get("action", "")), [])
	var clip := ""
	if is_instance_valid(anim) and not deaths.is_empty():
		var pick := mini(int(Map3DMarchLag.unit("%d|death" % anim.get_instance_id()) * deaths.size()), deaths.size() - 1)
		clip = Map3DAnimator.clip_named(anim, String(deaths[pick]))
	if clip == "":
		child.build.node.queue_free()
		return false
	anim.set_meta("duel", true)  # nothing else plays a body
	anim.set_meta("fallen", true)  # nor does a release give it back its piece's action
	Map3DClipChain.stop(anim)
	anim.speed_scale = 1.0
	Map3DAnimator.play_at(anim, clip, float(row["blend_s"]), 0.0)
	_bodies.append(Map3DFall.Body.new(child, anim.get_animation(clip).length))
	return true


func fade(delta: float, running: bool, tune: Dictionary) -> void:
	for body: Map3DFall.Body in _bodies.duplicate():
		var child := body.child
		if not is_instance_valid(child.build.node):
			_bodies.erase(body)  # freed with its piece
			continue
		(child.build.anims[0] as AnimationPlayer).speed_scale = 1.0 if running else 0.0
		if not running:
			continue
		Map3DFall.age(body, delta, tune)  # its clock; it holds back the men stepping up
		var a := Map3DFall.alpha(body.t - body.clip_s, float(tune["fall_hold"]), float(tune["fall_fade"]))
		Map3DCourierRide.fade(child.build.node, a)
		if a <= 0.0:
			child.build.node.queue_free()
			_bodies.erase(body)
