class_name Map3DDuelMelee
extends RefCounted
## The blows of the duels (Map3DDuelDriver): each is told as it is about to land and as it meets,
## with a burst at the meeting point; the struck figure answers with its own clip where it stands,
## never moved. View-only.


static func speed(anims: Array, scale: float) -> void:
	for anim: AnimationPlayer in anims:
		if is_instance_valid(anim):
			anim.speed_scale = scale


## The turn's strike is told once, `swing_lead` turn-clock seconds before its
## contact: a SWING onto `swings` (the whoosh before the blow).
static func swing(turn: Map3DDuelBout.Turn, t: float, tune: Dictionary, swings: Array[Map3DDuelBout.Blow]) -> void:
	if not turn.swung and t >= turn.contact_at - float(tune.get("swing_lead", 0.0)):
		turn.swung = true
		swings.append(Map3DDuelBout.Blow.new("SWING", turn.striker))


## The turn's blow meets: told as an impact; near the camera a burst shows at
## the meeting point.
static func contact(turn: Map3DDuelBout.Turn, tune: Dictionary, impacts: Array[Map3DDuelBout.Blow], bursts: Map3DImpactBursts) -> void:
	var s := turn.striker
	var d := turn.target
	var h := maxf(s.h, d.h)
	var at := (drawn(s) + drawn(d)) / 2.0 + Vector3.UP * h * float(tune.get("at_h", 0.5))  # where blade meets shield
	impacts.append(Map3DDuelBout.Blow.new(turn.kind, s, d, at))
	if tune.has("eye") and at.distance_to(tune["eye"]) > float(tune.get("near_m", INF)):
		return  # far out: the hit-stop alone
	if bursts != null:
		bursts.burst(turn.kind, at, h)


## The running turn of pair `p` reads this frame's figures, not the ones it began with.
static func follow(p: Map3DDuelBout.Pair) -> void:
	var turn := p.current
	for f in p.figs:
		if is_same(turn.striker.anim, f.anim):
			turn.striker = f
		if is_same(turn.target.anim, f.anim):
			turn.target = f


## Where a figure is drawn now (its group node), else its stand point at ground 0.
static func drawn(f: Map3DDuellist) -> Vector3:
	var child: Map3DPiece = f.child
	if is_instance_valid(child.build.node):
		return child.build.node.global_position
	return Vector3(f.xz.x, 0.0, f.xz.y)
