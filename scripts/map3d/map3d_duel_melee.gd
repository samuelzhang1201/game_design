class_name Map3DDuelMelee
extends RefCounted
## The blows of the duels (Map3DDuelDriver): each is told as it is about to land and as it meets,
## with a burst at the meeting point; the struck figure answers with its own clip where it stands,
## never moved. View-only.


static func speed(anims: Array, scale: float) -> void:
	for anim: AnimationPlayer in anims:
		if is_instance_valid(anim):
			anim.speed_scale = scale


## The turn's strike is told once, `swing_lead_s` turn-clock seconds before its
## contact: a SWING onto `swings` (the whoosh before the blow).
static func swing(turn: Map3DDuelBout.Turn, t: float, tune: Map3DDuelTune, swings: Array[Map3DDuelBout.Blow]) -> void:
	if not turn.swung and t >= turn.timing.contact_at - tune.swing_lead_s:
		turn.swung = true
		swings.append(Map3DDuelBout.Blow.new("SWING", turn.striker))


## The turn's blow meets: told as an impact, with a burst at the meeting
## point (Map3DImpactBursts shows it only near the camera).
static func contact(turn: Map3DDuelBout.Turn, tune: Map3DDuelTune, impacts: Array[Map3DDuelBout.Blow], bursts: Map3DImpactBursts) -> void:
	var s := turn.striker
	var d := turn.target
	var h := maxf(s.h, d.h)
	var at := meeting(turn, tune) + Vector3.UP * h * tune.impact_at_h
	impacts.append(Map3DDuelBout.Blow.new(turn.kind, s, d, at))
	if bursts != null:
		bursts.burst(turn.kind, at, h)


## Where on the ground the turn's weapon meets the struck man: at its reach, but before his centre by
## `parry_off_m` model metres at least when he holds out his shield and by `impact_off_m` when he is hit, so a
## burst never stands inside him; midway between the two for a strike with no measured reach.
static func meeting(turn: Map3DDuelBout.Turn, tune: Map3DDuelTune) -> Vector3:
	var s := turn.striker
	var d := turn.target
	var from := drawn(s)
	var to := drawn(d)
	var middle := (from + to) / 2.0
	if not s.art.reach.has(turn.strike) or Map3DDuel.scale_of(s) <= 0.0:
		return middle
	var tip := Map3DDuel.tip(s, turn.strike)
	var at := Vector3(from.x + tip.x, middle.y, from.z + tip.y)
	var back := Vector3(from.x - to.x, 0.0, from.z - to.z).normalized()
	var off := tune.parry_off_m if turn.kind == "BLOCK" else tune.impact_off_m
	var short := off * Map3DDuel.scale_of(d) - (at - to).dot(back)
	return at + back * maxf(short, 0.0)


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
