class_name Map3DDuelFalls
extends RefCounted
## The fallen of the duels (Map3DDuelDriver's falling: the front rank falls, the rear steps up): which
## figures fall for a unit's losses (Map3DFall.plan), each body playing its
## death, holding, fading and freed, and the man walking up into its slot held
## back until it lies. It owns the bodies and the losses shown.

var _bodies: Array = []  ## the fallen: [{child, t, clip_s, key}] (Map3DFall; key: the duel slot it fell from)
var _losses: Dictionary = {}  ## code -> how many losses it has shown


## Which figures fall for `code`'s `removed` slots (Map3DFall.plan over its duellists in
## `kept`; `paired` its slots now in a duel), counting the losses it has shown.
func plan(code: String, removed: Array, kept: Array, paired: Array) -> Array:
	var n := int(_losses.get(code, 0))
	_losses[code] = n + 1
	return Map3DFall.plan(code, removed, paired, kept, n)


## A body (a group child taken out by Map3DFall.fall_swap) plays one of
## its arm's clips for the `fallen` row (map3d_animation.csv: DEATH, in army_art's duel column), then holds, fades and is freed (no DEATH clip: now); the man walking up waits (Map3DFall.age).
## `key` is the duel slot it fell from ("" none); true when it lies as a body.
func fall(child: Dictionary, art: Dictionary, tune: Dictionary, key: String) -> bool:
	var anim: AnimationPlayer = (child["anims"] as Array)[0] if not (child["anims"] as Array).is_empty() else null
	var row := Map3DAnimator.row_of(tune.get("rows", {}), Map3DSituations.FALLEN)
	var deaths: Array = Map3DClipChain.of_column(art, "duel").get(String(row.get("action", "")), [])
	var clip := ""
	if is_instance_valid(anim) and not deaths.is_empty():
		var pick := mini(int(Map3DMarchLag.unit("%d|death" % anim.get_instance_id()) * deaths.size()), deaths.size() - 1)
		clip = Map3DAnimator.clip_named(anim, String(deaths[pick]))
	if clip == "":
		(child["node"] as Node3D).queue_free()
		return false
	anim.set_meta("duel", true)  # nothing else plays a body
	anim.set_meta("fallen", true)  # nor does a release give it back its piece's action
	Map3DClipChain.stop(anim)
	anim.speed_scale = 1.0
	Map3DAnimator.play_at(anim, clip, float(row["blend_s"]), 0.0)
	_bodies.append({"child": child, "t": 0.0, "clip_s": anim.get_animation(clip).length, "key": key})
	return true


func fade(delta: float, running: bool, tune: Dictionary) -> void:
	for body: Dictionary in _bodies.duplicate():
		var child: Dictionary = body["child"]
		if not is_instance_valid(child["node"]):
			_bodies.erase(body)  # freed with its piece
			continue
		(child["anims"][0] as AnimationPlayer).speed_scale = 1.0 if running else 0.0
		if not running:
			continue
		Map3DFall.age(body, delta, tune)  # its clock; one shot down holds back the man walking up
		var a := Map3DFall.alpha(float(body["t"]) - float(body["clip_s"]), float(tune["fall_hold"]), float(tune["fall_fade"]))
		Map3DCourierRide.apply(child, a)
		if a <= 0.0:
			(child["node"] as Node3D).queue_free()
			_bodies.erase(body)


## The tail man walking up into a slot whose body is still falling holds back
## (his walk kept at its start, so the pair's turn waits): he sets off once it
## lies, and no sooner than arrives as it is gone (its hold + fade after the
## clip, less his paced walk's seconds).
func wait_for_bodies(figs: Array, tune: Dictionary) -> void:
	for f: Dictionary in figs:
		var child: Dictionary = f["child"]
		if not child.get("step_up", false) or not child.has("walk"):
			continue
		var walk_s := float(child["walk"].get("s", 0.0))
		for body: Dictionary in _bodies:
			var clip_s := float(body["clip_s"])
			if String(body["key"]) == String(f["key"]) and float(body["t"]) \
					< maxf(clip_s, clip_s + float(tune["fall_hold"]) + float(tune["fall_fade"]) - walk_s):
				child["walk"]["t0"] = float((f["piece"] as Dictionary).get("clock", 0.0))
