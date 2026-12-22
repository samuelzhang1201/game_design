class_name Map3DDuelMelee
extends RefCounted
## The melee's additions to the duel, run by Map3DDuelDriver: every blow lands (the
## contact told, a burst at the meeting point; the struck figure answers with its own
## clip, never moved) and no one fights air (a front figure left unpaired waits facing
## a foe). View-only.


## A figure whose partner is gone steps back to its stand, facing its foe, its reach cleared.
static func unstep(f: Map3DDuellist) -> void:
	var child: Map3DPiece = f.child
	var steps := child.figure.steps
	steps.has_offset = false
	steps.offset = Vector2.ZERO
	steps.reach_offset = Vector2.ZERO
	steps.step_facing = true
	Map3DBattleGroups.walk_off(child)  # its walk back (paced as it waits)


## A waiting figure turns toward the nearest of `foes`; whether its facing changed.
static func face(f: Map3DDuellist, foes: Array[Map3DDuellist]) -> bool:
	var me: Vector2 = f.xz
	var near: Vector2 = foes[0].xz
	for g in foes:
		if me.distance_squared_to(g.xz) < me.distance_squared_to(near):
			near = g.xz
	var child: Map3DPiece = f.child
	var yaw := Map3DUnits.facing_yaw(near - me, child.build.stand_deg)
	if not is_nan(child.figure.steps.yaw) and is_equal_approx(child.figure.steps.yaw, yaw):
		return false
	child.figure.steps.yaw = yaw
	return true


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


## The running turn of pair `p` laid on its figures once, before its blow: each walks its half of the
## way to the blow's reach (`meet`; the striker backs as the struck one comes on), held as
## `reach_offset` for the whole turn; the codes of the pieces whose figures now step (to be
## placed again), none once laid.
static func lay(p: Map3DDuelBout.Pair, tune: Dictionary) -> Array:
	var turn := p.current
	if turn.laid:
		return []
	turn.laid = true
	var shift := meet(turn, tune)
	var out: Array = []
	for f in p.figs:
		if reach(f.child, -shift if is_same(f.anim, turn.striker.anim) else shift):
			out.append(f.code)
	return out


## A figure's step to its turn's reach set to `offset` (ZERO: none), walked from where it stands
## facing its foe (one walking up turned into its way stays so); whether it is to move.
static func reach(child: Map3DPiece, offset: Vector2) -> bool:
	var steps := child.figure.steps
	if steps.reach_offset.is_equal_approx(offset):
		return false
	steps.reach_offset = offset
	if not steps.step_up:
		steps.step_facing = true
	Map3DBattleGroups.walk_off(child)
	return true


## The running turn of pair `p` reads this frame's figures, not the ones it began with: their
## stands move under it (the line closes up), so its step to the blow's reach is measured from
## where they stand as it is laid, and its contact told where they are drawn.
static func follow(p: Map3DDuelBout.Pair) -> void:
	var turn := p.current
	for f in p.figs:
		if is_same(turn.striker.anim, f.anim):
			turn.striker = f
		if is_same(turn.target.anim, f.anim):
			turn.target = f


## How far the turn's struck figure steps (its striker as far back) so the
## blow meets it: the blow's measured reach (`Map3DDuel.reach_of`) turned by the
## striker's facing, at the turn's `spacing`, less where the struck one stands
## from it, half each, taken along the line between them, at most `step_max_h`
## heights; none for a blow with no reach. A pair closes and opens only along that
## line, as it stepped in (Map3DDuel.pair_axis): each figure faces down it, turned by
## its arm's bearing, and its MARCH treads fore and aft, so a step across it would be
## a slide; a blow reaching off the line meets the struck body to one side.
static func meet(turn: Map3DDuelBout.Turn, tune: Dictionary) -> Vector2:
	var s := turn.striker
	var reach: Variant = Map3DDuel.reach_of(s.art).get(turn.strike)
	var yaw := s.child.figure.steps.yaw
	if reach == null or is_nan(yaw):
		return Vector2.ZERO
	var r := reach as Vector2
	var at := (Vector2(cos(yaw), -sin(yaw)) * r.x + Vector2(-sin(yaw), -cos(yaw)) * r.y).normalized() * turn.spacing
	var most := float(tune.get("step_max_h", 0.0)) * maxf(s.h, turn.target.h)
	var rel := aimed(turn.target) - aimed(s)
	var line := rel.normalized()
	return line * clampf((at.dot(line) - rel.length()) / 2.0, -most, most)


## Where a figure stands as aimed (its stand plus its step in), world XZ.
static func aimed(f: Map3DDuellist) -> Vector2:
	return f.xz + f.child.figure.steps.offset


## Where a figure is drawn now (its group node), else its stand point at ground 0.
static func drawn(f: Map3DDuellist) -> Vector3:
	var child: Map3DPiece = f.child
	if is_instance_valid(child.build.node):
		return child.build.node.global_position
	var xz: Vector2 = f.xz + child.figure.steps.offset
	return Vector3(xz.x, 0.0, xz.y)
