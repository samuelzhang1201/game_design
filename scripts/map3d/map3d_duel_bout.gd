class_name Map3DDuelBout
extends RefCounted
## A duelling pair's turns (Map3DDuelDriver's bout): each turn's strike and reply
## (Map3DDuel.turn / cast / timing), the step to the blow's reach walked before
## its clips start (Map3DDuelMelee.lay), the contact and its hit-stop, the guard
## after, then the next turn. Static: it works on the pair Map3DDuelDriver keeps;
## the contacts go into the driver's `impacts`.


## Two figures fighting each other, kept by the driver while they do.
class Pair:
	var figs: Array[Map3DDuellist] = []  ## this frame's two, the attacking side's first
	var t := 0.0  ## seconds into its turn; below 0 before its first
	var n := 0  ## which turn
	var hold := 0.0  ## seconds of a hit-stop left
	var current: Turn  ## the one under way

	func _init(p_figs: Array[Map3DDuellist], p_t := 0.0) -> void:
		figs = p_figs
		t = p_t


## One turn of a pair: its clips, when each starts on the pair's clock, and what has happened of it.
class Turn:
	var striker: Map3DDuellist
	var target: Map3DDuellist  ## the one he strikes at
	var strike := ""  ## the striker's clip
	var reply := ""  ## the target's; "" when it has none and holds its guard
	var kind := ""  ## the reply's: BLOCK or HIT
	var spacing := 0.0  ## how far apart the blow meets (Map3DDuel.spacing)
	var strike_at := 0.0
	var reply_at := 0.0
	var contact_at := 0.0  ## when the blow meets
	var end := 0.0  ## when the later clip ends
	var total := 0.0  ## the guard after it included
	var laid := false  ## its step to the blow's reach is set (Map3DDuelMelee.lay)
	var swung := false  ## its whoosh is told
	var struck := false  ## the strike has begun
	var replied := false  ## the reply has begun
	var contacted := false  ## the blow has met
	var guarded := false  ## both are back on guard


## A blow told to the sounds: a strike about to land, or one that has met.
class Blow:
	var kind := ""  ## SWING before it meets, then the reply's: BLOCK or HIT
	var at := Vector3.ZERO  ## where it met; a SWING has none
	var striker: Map3DDuellist
	var struck: Map3DDuellist  ## a SWING has none

	func _init(p_kind: String, p_striker: Map3DDuellist, p_struck: Map3DDuellist = null, p_at := Vector3.ZERO) -> void:
		kind = p_kind
		striker = p_striker
		struck = p_struck
		at = p_at


## The pair's turn `n`: its clips and when each starts (Map3DDuel.turn / timing).
static func begin(p: Pair, key: String, tune: Dictionary) -> void:
	var figs := p.figs
	var kinds := Map3DClipChain.of_column(figs[0 if Map3DDuel.strikes(figs[0].art) else 1].art, "duel")
	var picked := Map3DDuel.turn(key, p.n, (kinds["STRIKE"] as Array).size(), Map3DDuel.reply_count(figs),
		float(tune["steal"]), float(tune["double"]), float(tune["hit"]))
	var c := Map3DDuel.cast(figs, picked)
	var s: Map3DDuellist = c["s"]
	var d: Map3DDuellist = c["d"]
	var close_h := float(tune["close_h"])
	var press_h := float(tune.get("press_h", 0.0))
	var skin_m := float(tune.get("skin_m", 0.0))
	var strikes: Array = Map3DDuel.strikes_at(s, d, close_h, press_h, skin_m)
	var turn := Turn.new()
	turn.striker = s
	turn.target = d
	turn.kind = String(c["kind"])
	var replies: Array = Map3DClipChain.of_column(d.art, "duel").get(turn.kind, [])
	turn.strike = String(strikes[int(picked["strike"]) % strikes.size()])
	turn.reply = "" if replies.is_empty() else String(replies[int(picked["reply_variant"]) % replies.size()])
	turn.replied = turn.reply == ""  # no reply clip: it holds its guard
	turn.spacing = Map3DDuel.spacing(s, d, turn.strike, close_h, press_h, skin_m)
	var timing := Map3DDuel.timing(Map3DDuelPace.length(s.anim, turn.strike), float(Map3DDuel.contact_of(s.art)[turn.strike]),
		0.0 if turn.replied else Map3DDuelPace.length(d.anim, turn.reply),
		0.0 if turn.replied else float(Map3DDuel.contact_of(d.art)[turn.reply]))
	turn.strike_at = timing["strike_at"]
	turn.reply_at = timing["reply_at"]
	turn.contact_at = timing["contact_at"]
	turn.end = timing["end"]
	turn.total = maxf(turn.end + lerpf(float(tune["rest_min"]), float(tune["rest_max"]), float(picked["rest_u"])), 0.05)
	p.current = turn


## One frame of a pair's turn: none while a figure steps, each turn's step to its blow's
## reach (Map3DDuelMelee.lay) walked before its clips start; the codes of the pieces whose
## figures now step (to be placed again).
static func advance(p: Pair, key: String, delta: float, running: bool, tune: Dictionary, impacts: Array[Blow],
		bursts: Map3DImpactBursts, swings: Array[Blow]) -> Array:
	var anims: Array = p.figs.map(func(f: Map3DDuellist) -> AnimationPlayer: return f.anim)
	var hold := p.hold
	var stepping := false
	for f in p.figs:
		if is_instance_valid(f.anim) and Map3DDuelPace.pace(f, delta, running, tune):
			stepping = true
		elif is_instance_valid(f.anim):
			f.anim.speed_scale = 1.0 if running else 0.0
	if not running or stepping:
		return []  # paused, or still stepping: the turn and the hold stand
	var stepped := Map3DDuelMelee.lay(p, tune)
	if not stepped.is_empty():
		return stepped  # to its blow's reach first
	var use := minf(hold, delta)  # a hit-stop's remainder first: the turn clock stands through it
	hold -= use
	p.t += delta - use
	while true:
		var turn := p.current
		var t := p.t
		Map3DDuelMelee.swing(turn, t, tune, swings)
		if not turn.contacted and t >= turn.contact_at:
			turn.contacted = true  # the blow meets: the hit-stop holds from here, the overshoot spent on it
			var over := t - turn.contact_at
			Map3DDuelMelee.contact(turn, tune, impacts, bursts)
			hold = float(tune.get("hitstop", 0.0))
			use = minf(hold, over)
			hold -= use
			t -= use
			p.t = t
		if not turn.struck and t >= turn.strike_at:
			turn.struck = true
			Map3DDuelPace.start(turn.striker.anim, turn.strike, t - turn.strike_at)
		if not turn.replied and t >= turn.reply_at:
			turn.replied = true
			Map3DDuelPace.start(turn.target.anim, turn.reply, t - turn.reply_at)
		if not turn.guarded and t >= turn.end:
			turn.guarded = true
			for anim: AnimationPlayer in anims:
				Map3DDuelPace.guard(anim, tune)
		if t < turn.total:
			break
		p.t = t - turn.total
		p.n += 1
		begin(p, key, tune)
		stepped = Map3DDuelMelee.lay(p, tune)
		if not stepped.is_empty():
			break  # the next turn's step to its blow's reach first
	p.hold = hold
	Map3DDuelMelee.speed(anims, 0.0 if hold > 0.0 else 1.0)
	return stepped
