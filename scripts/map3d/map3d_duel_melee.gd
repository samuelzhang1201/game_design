class_name Map3DDuelMelee
extends RefCounted
## The melee's additions to the duel (spec 2026-11-21-infantry-melee-scrum-design.md),
## run by Map3DDuelDriver: every blow lands (the contact told, a burst at the
## meeting point; the struck figure answers with its own clip, never moved) and no one
## fights air (a front figure left unpaired waits facing a foe). View-only.


## A figure whose partner is gone steps back to its stand, facing its foe, its reach cleared.
static func unstep(f: Dictionary) -> void:
	var child: Dictionary = f["child"]
	child.erase("duel_offset")
	child.erase("reach_offset")
	child["step_facing"] = true
	child["walking"] = true  # its walk back starts when its piece is placed (paced as it waits)


## A waiting figure turns toward the nearest of `foes`; whether its facing changed.
static func face(f: Dictionary, foes: Array) -> bool:
	var me: Vector2 = f["xz"]
	var near: Vector2 = foes[0]["xz"]
	for g: Dictionary in foes:
		if me.distance_squared_to(g["xz"]) < me.distance_squared_to(near):
			near = g["xz"]
	var child: Dictionary = f["child"]
	var yaw := Map3DUnits.facing_yaw(near - me, float(child.get("stand_deg", 0.0)))
	if child.has("duel_yaw") and is_equal_approx(float(child["duel_yaw"]), yaw):
		return false
	child["duel_yaw"] = yaw
	return true


static func speed(anims: Array, scale: float) -> void:
	for anim: AnimationPlayer in anims:
		if is_instance_valid(anim):
			anim.speed_scale = scale


## Turn `tt`'s strike is told once, `swing_lead` turn-clock seconds before its
## contact: {kind SWING, striker} onto `swings` (the whoosh before the blow).
static func swing(tt: Dictionary, t: float, tune: Dictionary, swings: Array) -> void:
	if not tt.get("swung", false) and t >= float(tt["contact_at"]) - float(tune.get("swing_lead", 0.0)):
		tt["swung"] = true
		swings.append({"kind": "SWING", "striker": tt["sf"]})


## The blow of turn `tt` meets: told as an impact; near the camera a burst shows at
## the meeting point.
static func contact(tt: Dictionary, tune: Dictionary, impacts: Array, bursts: Map3DImpactBursts) -> void:
	var s: Dictionary = tt["sf"]
	var d: Dictionary = tt["df"]
	var h := maxf(float(s["h"]), float(d["h"]))
	var at := (drawn(s) + drawn(d)) / 2.0 + Vector3.UP * h * float(tune.get("at_h", 0.5))  # where blade meets shield
	var kind := String(tt["kind"])
	impacts.append({"kind": kind, "at": at, "striker": s, "struck": d})
	if tune.has("eye") and at.distance_to(tune["eye"]) > float(tune.get("near_m", INF)):
		return  # far out: the hit-stop alone
	if bursts != null:
		bursts.burst(kind, at, h)


## Turn `tt` of pair `p` laid on its figures once, before its blow: each walks its half of the
## way to the blow's reach (`meet`; the striker backs as the struck one comes on), held as
## `reach_offset` for the whole turn; the codes of the pieces whose figures now step (to be
## placed again), none once laid.
static func lay(p: Dictionary, tune: Dictionary) -> Array:
	var tt: Dictionary = p["turn"]
	if tt.get("laid", false):
		return []
	tt["laid"] = true
	var shift := meet(tt, tune)
	var out: Array = []
	for f: Dictionary in p["figs"]:
		if reach(f["child"], -shift if is_same(f["anim"], tt["s"]) else shift):
			out.append(String(f["code"]))
	return out


## A figure's step to its turn's reach set to `offset` (ZERO: none), walked from where it stands
## facing its foe (one walking up turned into its way stays so); whether it is to move.
static func reach(child: Dictionary, offset: Vector2) -> bool:
	if (child.get("reach_offset", Vector2.ZERO) as Vector2).is_equal_approx(offset):
		return false
	if offset == Vector2.ZERO:
		child.erase("reach_offset")
	else:
		child["reach_offset"] = offset
	if not child.get("step_up", false):
		child["step_facing"] = true
	child["walking"] = true  # its walk starts when its piece is placed
	return true


## The running turn of pair `p` reads this frame's figures, not the ones it began with: their
## stands move under it (the line closes up), so its step to the blow's reach is measured from
## where they stand as it is laid, and its contact told where they are drawn.
static func follow(p: Dictionary) -> void:
	var tt: Dictionary = p["turn"]
	for f: Dictionary in p["figs"]:
		for role: String in ["sf", "df"]:
			if is_same(tt[role]["anim"], f["anim"]):
				tt[role] = f


## How far turn `tt`'s struck figure steps (its striker as far back) so the
## blow meets it: the blow's measured reach (`Map3DDuel.reach_of`) turned by the
## striker's facing, at the turn's `spacing`, less where the struck one stands
## from it, half each, taken along the line between them, at most `step_max_h`
## heights; none for a blow with no reach. A pair closes and opens only along that
## line, as it stepped in (Map3DDuel.pair_axis): each figure faces down it, turned by
## its arm's bearing, and its MARCH treads fore and aft, so a step across it would be
## a slide; a blow reaching off the line meets the struck body to one side.
static func meet(tt: Dictionary, tune: Dictionary) -> Vector2:
	var s: Dictionary = tt["sf"]
	var reach: Variant = Map3DDuel.reach_of(s["art"]).get(tt["strike"])
	if reach == null or not (s["child"] as Dictionary).has("duel_yaw"):
		return Vector2.ZERO
	var yaw := float(s["child"]["duel_yaw"])
	var r := reach as Vector2
	var at := (Vector2(cos(yaw), -sin(yaw)) * r.x + Vector2(-sin(yaw), -cos(yaw)) * r.y).normalized() * float(tt["spacing"])
	var most := float(tune.get("step_max_h", 0.0)) * maxf(float(s["h"]), float(tt["df"]["h"]))
	var rel := aimed(tt["df"]) - aimed(s)
	var line := rel.normalized()
	return line * clampf((at.dot(line) - rel.length()) / 2.0, -most, most)


## Where a figure stands as aimed (its stand plus its step in), world XZ.
static func aimed(f: Dictionary) -> Vector2:
	return (f["xz"] as Vector2) + (f["child"] as Dictionary).get("duel_offset", Vector2.ZERO)


## Where a figure is drawn now (its group node), else its stand point at ground 0.
static func drawn(f: Dictionary) -> Vector3:
	var node: Variant = (f["child"] as Dictionary).get("node")
	if is_instance_valid(node):
		return (node as Node3D).global_position
	var xz: Vector2 = (f["xz"] as Vector2) + (f["child"] as Dictionary).get("duel_offset", Vector2.ZERO)
	return Vector3(xz.x, 0.0, xz.y)
