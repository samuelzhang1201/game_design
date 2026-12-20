class_name Map3DDuelBout
extends RefCounted
## A duelling pair's turns (Map3DDuelDriver's bout): each turn's strike and reply
## (Map3DDuel.turn / cast / timing), the step to the blow's reach walked before
## its clips start (Map3DDuelMelee.lay), the contact and its hit-stop, the guard
## after, then the next turn. Static: it works on the pair Map3DDuelDriver keeps;
## the contacts go into the driver's `impacts`.

## Turn `n`'s clips and when each starts (Map3DDuel.turn / timing).
static func begin(p: Dictionary, key: String, tune: Dictionary) -> void:
	var figs: Array = p["figs"]
	var kinds := Map3DClipChain.of_column(figs[0 if Map3DDuel.strikes(figs[0]["art"]) else 1]["art"], "duel")
	var turn := Map3DDuel.turn(key, int(p["n"]), (kinds["STRIKE"] as Array).size(), Map3DDuel.reply_count(figs),
		float(tune["steal"]), float(tune["double"]), float(tune["hit"]))
	var c := Map3DDuel.cast(figs, turn)
	var s: Dictionary = c["s"]
	var d: Dictionary = c["d"]
	var kind := String(c["kind"])
	var strikes: Array = Map3DDuel.strikes_at(s, d, float(tune["close_h"]), float(tune.get("press_h", 0.0)), float(tune.get("skin_m", 0.0)))
	var replies: Array = Map3DClipChain.of_column(d["art"], "duel").get(kind, [])
	var strike := String(strikes[int(turn["strike"]) % strikes.size()])
	var reply := "" if replies.is_empty() else String(replies[int(turn["reply_variant"]) % replies.size()])
	var timing := Map3DDuel.timing(Map3DDuelPace.length(s["anim"], strike), float(Map3DDuel.contact_of(s["art"])[strike]),
		0.0 if reply == "" else Map3DDuelPace.length(d["anim"], reply), 0.0 if reply == "" else float(Map3DDuel.contact_of(d["art"])[reply]))
	var rest := lerpf(float(tune["rest_min"]), float(tune["rest_max"]), float(turn["rest_u"]))
	p["turn"] = {"spacing": Map3DDuel.spacing(s, d, strike, float(tune["close_h"]), float(tune.get("press_h", 0.0)), float(tune.get("skin_m", 0.0))), "s": s["anim"], "d": d["anim"], "strike": strike, "reply": reply, "strike_at": timing["strike_at"],
		"reply_at": timing["reply_at"], "contact_at": timing["contact_at"], "kind": kind,
		"sf": s, "df": d, "end": timing["end"], "total": maxf(float(timing["end"]) + rest, 0.05),
		"struck": false, "replied": reply == "", "contacted": false, "guarded": false}  # no reply clip: it holds its guard


## One frame of a pair's turn: none while a figure steps, each turn's step to its blow's
## reach (Map3DDuelMelee.lay) walked before its clips start; the codes of the pieces whose
## figures now step (to be placed again).
static func advance(p: Dictionary, key: String, delta: float, running: bool, tune: Dictionary, impacts: Array,
		bursts: Map3DImpactBursts, swings: Array) -> Array:
	var anims: Array = (p["figs"] as Array).map(func(f: Dictionary) -> AnimationPlayer: return f["anim"])
	var hold := float(p.get("hold", 0.0))
	var stepping := false
	for f: Dictionary in p["figs"]:
		if is_instance_valid(f["anim"]) and Map3DDuelPace.pace(f, delta, running, tune):
			stepping = true
		elif is_instance_valid(f["anim"]):
			(f["anim"] as AnimationPlayer).speed_scale = 1.0 if running else 0.0
	if not running or stepping:
		return []  # paused, or still stepping: the turn and the hold stand
	var stepped := Map3DDuelMelee.lay(p, tune)
	if not stepped.is_empty():
		return stepped  # to its blow's reach first
	var use := minf(hold, delta)  # a hit-stop's remainder first: the turn clock stands through it
	hold -= use
	p["t"] = float(p["t"]) + delta - use
	while true:
		var tt: Dictionary = p["turn"]
		var t := float(p["t"])
		Map3DDuelMelee.swing(tt, t, tune, swings)
		if not tt["contacted"] and t >= float(tt["contact_at"]):
			tt["contacted"] = true  # the blow meets: the hit-stop holds from here, the overshoot spent on it
			var over := t - float(tt["contact_at"])
			Map3DDuelMelee.contact(tt, tune, impacts, bursts)
			hold = float(tune.get("hitstop", 0.0))
			use = minf(hold, over)
			hold -= use
			t -= use
			p["t"] = t
		if not tt["struck"] and t >= float(tt["strike_at"]):
			tt["struck"] = true
			Map3DDuelPace.start(tt["s"], tt["strike"], t - float(tt["strike_at"]))
		if not tt["replied"] and t >= float(tt["reply_at"]):
			tt["replied"] = true
			Map3DDuelPace.start(tt["d"], tt["reply"], t - float(tt["reply_at"]))
		if not tt["guarded"] and t >= float(tt["end"]):
			tt["guarded"] = true
			for anim: AnimationPlayer in anims:
				Map3DDuelPace.guard(anim, tune)
		if t < float(tt["total"]):
			break
		p["t"] = t - float(tt["total"])
		p["n"] = int(p["n"]) + 1
		begin(p, key, tune)
		stepped = Map3DDuelMelee.lay(p, tune)
		if not stepped.is_empty():
			break  # the next turn's step to its blow's reach first
	p["hold"] = hold
	Map3DDuelMelee.speed(anims, 0.0 if hold > 0.0 else 1.0)
	return stepped
