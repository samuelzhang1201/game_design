class_name Map3DDuelMelee
extends RefCounted
## The melee's additions to the duel (spec 2026-11-21-infantry-melee-scrum-design.md),
## run by Map3DDuelDriver: every blow lands (the contact told, the struck figure
## knocked back, a burst at the meeting point; Map3DImpact's curves) and no one
## fights air (a front figure left unpaired waits facing a foe). View-only.


## A figure whose partner is gone steps back to its stand, facing its foe, its knock cleared.
static func unstep(f: Dictionary) -> void:
	var child: Dictionary = f["child"]
	child.erase("duel_offset")
	child.erase("knock_offset")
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


## The blow of turn `tt` meets, `over` seconds ago: told as an impact; near the
## camera the struck figure is knocked back and a burst shows at the meeting point.
static func contact(p: Dictionary, tt: Dictionary, over: float, tune: Dictionary, impacts: Array,
		bursts: Map3DImpactBursts) -> void:
	var s: Dictionary = tt["sf"]
	var d: Dictionary = tt["df"]
	var h := maxf(float(s["h"]), float(d["h"]))
	var at := (drawn(s) + drawn(d)) / 2.0 + Vector3.UP * h * float(tune.get("at_h", 0.5))  # where blade meets shield
	var kind := String(tt["kind"])
	impacts.append({"kind": kind, "at": at, "striker": s, "struck": d})
	var old: Dictionary = p.get("impact", {})
	if not old.is_empty():
		(old["child"] as Dictionary).erase("knock_offset")
	p.erase("impact")
	if tune.has("eye") and at.distance_to(tune["eye"]) > float(tune.get("near_m", INF)):
		return  # far out: the hit-stop alone
	var away := aimed(d) - aimed(s)
	var share := Map3DDuel.knock_of(d.get("art", {})) * (float(tune.get("block_knock", 1.0)) if kind == "BLOCK" else 1.0)
	p["impact"] = {"child": d["child"], "code": d["code"], "since": over,
		"away": away.normalized() * float(tune.get("knock_h", 0.0)) * float(d["h"]) * share}
	if bursts != null:
		bursts.burst(kind, at, h)


## The knock-back's clock (real seconds since contact) and its offset (`off`)
## for the struck figure's child, drawn by `lay`; done, the impact is dropped.
static func knock(p: Dictionary, delta: float, tune: Dictionary) -> void:
	var imp: Dictionary = p.get("impact", {})
	if imp.is_empty():
		return
	imp["since"] = float(imp["since"]) + delta
	var k := Map3DImpact.knock(float(imp["since"]), float(tune["knock_out"]), float(tune["knock_back"]))
	if k <= 0.0 and float(imp["since"]) > 0.0:
		p.erase("impact")  # `lay` takes its offset off, placing its piece once more
	else:
		imp["off"] = (imp["away"] as Vector2) * k


## How far into its close-in turn `tt` is at its clock `t`, 0..1: eased in from
## the turn's start to its contact, held there, eased back out over `back_s`
## (within what is left of the turn) — so the blow meets at its reach.
static func closing(tt: Dictionary, t: float, back_s: float) -> float:
	var at := float(tt["contact_at"])
	if t <= at:
		return smoothstep(0.0, at, t) if at > 0.0 else 1.0
	var back := minf(back_s, float(tt["total"]) - at)
	return 1.0 - smoothstep(0.0, back, t - at) if back > 0.0 else 0.0


## Each figure of pair `p` drawn off its walk by its knock-back and the turn's
## close-in (`meet`, eased by `closing`); `knock_offset` on its child, dropped
## at zero; the codes of the pieces it moved (to be placed again).
static func lay(p: Dictionary, tune: Dictionary) -> Array:
	var tt: Dictionary = p.get("turn", {})
	var shift := meet(tt, tune) * closing(tt, float(p.get("t", 0.0)), float(tune.get("knock_back", 0.0))) \
		if tt.has("spacing") else Vector2.ZERO
	var imp: Dictionary = p.get("impact", {})
	var out: Array = []
	for f: Dictionary in p["figs"]:
		var child: Dictionary = f["child"]
		var off := Vector2.ZERO
		if not imp.is_empty() and is_same(imp["child"], child):
			off += imp.get("off", Vector2.ZERO)
		off += shift * (-1.0 if is_same(f["anim"], tt["s"]) else 1.0)
		if off != Vector2.ZERO or child.has("knock_offset"):
			out.append(String(f["code"]))
		if off == Vector2.ZERO:
			child.erase("knock_offset")
		else:
			child["knock_offset"] = off
	return out


## The running turn of pair `p` reads this frame's figures, not the ones it began with: their
## stands move under it (the line closes up), and a close-in measured from the old ones slid
## both a whole `step_max_h`.
static func follow(p: Dictionary) -> void:
	var tt: Dictionary = p["turn"]
	for f: Dictionary in p["figs"]:
		for role: String in ["sf", "df"]:
			if is_same(tt[role]["anim"], f["anim"]):
				tt[role] = f


## How far turn `tt`'s struck figure moves (its striker as far back) so the
## blow meets it: the blow's measured reach (`Map3DDuel.reach_of`) turned by the
## striker's facing, at the turn's `spacing`, less where the struck one stands
## from it, half each, at most `step_max_h` heights; none for a blow with no reach.
static func meet(tt: Dictionary, tune: Dictionary) -> Vector2:
	var s: Dictionary = tt["sf"]
	var reach: Variant = Map3DDuel.reach_of(s["art"]).get(tt["strike"])
	if reach == null or not (s["child"] as Dictionary).has("duel_yaw"):
		return Vector2.ZERO
	var yaw := float(s["child"]["duel_yaw"])
	var r := reach as Vector2
	var at := (Vector2(cos(yaw), -sin(yaw)) * r.x + Vector2(-sin(yaw), -cos(yaw)) * r.y).normalized() * float(tt["spacing"])
	var most := float(tune.get("step_max_h", 0.0)) * maxf(float(s["h"]), float(tt["df"]["h"]))
	return ((at - (aimed(tt["df"]) - aimed(s))) / 2.0).limit_length(most)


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
