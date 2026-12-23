class_name Map3DArrow
extends RefCounted
## One drawn arrow of the arrow rain (Map3DVolleys, which looses and drops it): its flight, then its
## stand in the ground, or in the man it struck, whose nearest spine bone carries it so it moves and
## falls with him.


## A figure an arrow may strike, as it stands this frame.
class Target:
	var node: Node3D
	var at := Vector2.ZERO  ## where it is drawn now, world XZ (a man still walking in too)
	var h := 0.0  ## its drawn height, metres
	var piece: Map3DPiece  ## whose action it takes again after its HIT
	var anim: AnimationPlayer  ## null when it has no clip to answer with: no arrow strikes it
	var clips: Array = []  ## its arm's answers (army_art.csv `duel`, the `arrow_struck` row's kind)

	## Where an arrow enters it.
	func chest(tune: Map3DVolleyTune) -> Vector3:
		return node.global_position + Vector3.UP * h * tune.hit.chest_h


## What carries an arrow that stands in a man.
class Pin:
	var on: Node3D  ## his skeleton, else his figure
	var bone := -1  ## of the skeleton; -1: the figure itself
	var local := Transform3D.IDENTITY  ## the arrow on it

	func _init(figure: Node3D, world: Transform3D) -> void:
		on = figure
		var skels := figure.find_children("*", "Skeleton3D", true, false)
		if not skels.is_empty():
			__take_bone(skels[0], world.origin)
		local = __carrier().affine_inverse() * world

	func holds() -> bool:
		return is_instance_valid(on)

	func pose() -> Transform3D:
		return __carrier() * local

	## The nearest spine bone to `at`, any bone when none is named so (a nearest bone outright could
	## be the bow or the drawn arrow).
	func __take_bone(skel: Skeleton3D, at: Vector3) -> void:
		var best := INF
		for spine_only: bool in [true, false]:
			for b: int in skel.get_bone_count():
				if spine_only and not "spine" in skel.get_bone_name(b).to_lower():
					continue
				var d := (skel.global_transform * skel.get_bone_global_pose(b)).origin.distance_squared_to(at)
				if d < best:
					best = d
					on = skel
					bone = b
			if bone >= 0:
				return

	func __carrier() -> Transform3D:
		return on.global_transform * (on as Skeleton3D).get_bone_global_pose(bone) if bone >= 0 else on.global_transform


var from := Vector3.ZERO
var to := Vector3.ZERO
var h := 0.0  ## its length, one height of the figure it belongs to
var t := 0.0  ## seconds since it was loosed
var flight_s := 0.0
var apex := 0.0  ## how high it climbs over the straight line, metres
var stuck_s := -1.0  ## seconds since it landed; below 0 in flight
var target: Target  ## the man it strikes as it lands; null: none
var hit_clip := ""  ## what he answers with; "": he is falling already
var in_body := false  ## it flies into `target`, not into the ground
var pin: Pin  ## what carries it, once landed in him
var dropped := false  ## it leaves at the end of the frame


func _init(p_from: Vector3, p_to: Vector3, p_h: float, tune: Map3DVolleyTune) -> void:
	from = p_from
	to = p_to
	h = p_h
	var dist := Vector2(from.x, from.z).distance_to(Vector2(to.x, to.z))
	flight_s = tune.flight.seconds(dist)
	apex = dist * tune.flight.apex


## `delta` seconds on; true on the frame it lands.
func fly(delta: float) -> bool:
	t += delta
	if t < flight_s:
		return false
	var lands := stuck_s < 0.0
	stuck_s = t - flight_s
	return lands


## Landed in its man, it is carried by him from now on; false, and dropped, when he is gone.
func stand_in_target(tune: Map3DVolleyTune) -> bool:
	dropped = not is_instance_valid(target.node)
	if not dropped:
		pin = Pin.new(target.node, pose(tune))
	return not dropped


func stands_in(figure: Node3D) -> bool:
	return pin != null and not dropped and is_same(target.node, figure)


## Whether it is drawn no more: faded, dropped, or gone with its man.
func gone(tune: Map3DVolleyTune) -> bool:
	return dropped or (pin != null and not pin.holds()) or stuck_s >= __stay(tune).stick_s + tune.fade_s


## Its tip and its shaft's way now; landed, its tip sunk into what it struck.
func pose(tune: Map3DVolleyTune) -> Transform3D:
	if pin != null:
		return pin.pose() if pin.holds() else Transform3D(Basis().scaled(Vector3.ZERO), to)
	var s := clampf(t / flight_s, 0.0, 1.0)
	var way := Map3DVolley.heading(from, to, s, apex)
	var tip := Map3DVolley.at(from, to, s, apex)
	if stuck_s >= 0.0:
		tip += way * h * __stay(tune).sink_h
	var up := Vector3.UP if absf(way.y) < 0.99 else Vector3.FORWARD
	return Transform3D(Basis.looking_at(way, up).scaled_local(Vector3.ONE * h), tip)


## Whole while it sticks, then fading.
func alpha(tune: Map3DVolleyTune) -> float:
	var stick := __stay(tune).stick_s
	return 1.0 if stuck_s < stick else clampf(1.0 - (stuck_s - stick) / maxf(tune.fade_s, 0.001), 0.0, 1.0)


func __stay(tune: Map3DVolleyTune) -> Map3DVolleyTune.Stay:
	return tune.body if in_body else tune.ground
