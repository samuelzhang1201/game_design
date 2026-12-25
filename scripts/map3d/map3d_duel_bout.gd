class_name Map3DDuelBout
extends RefCounted
## A duelling pair's turns (Map3DDuelDriver's bout): each turn's strike and reply
## (Map3DDuel.turn / timing), the contact and its hit-stop, the guard
## after, then the next turn. Both stand in their places through it. Static: it
## works on the pair Map3DDuelDriver keeps; the contacts go into the driver's `impacts`.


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
	var timing := Map3DDuel.Timing.new()  ## when its clips start and meet
	var total := 0.0  ## the guard after it included
	var swung := false  ## its whoosh is told
	var struck := false  ## the strike has begun
	var replied := false  ## the reply has begun
	var contacted := false  ## the blow has met
	var guarded := false  ## both are back on guard

	## Says who strikes whom of `figs` in it, as `choice` has it: one that only takes blows (the
	## archers) is struck every turn; one with no BLOCK takes a HIT.
	func cast(figs: Array[Map3DDuellist], choice: Map3DDuel.Choice) -> void:
		var by := choice.striker if Map3DDuel.strikes(figs[choice.striker].art) else 1 - choice.striker
		striker = figs[by]
		target = figs[1 - by]
		kind = choice.reply if Map3DClipChain.of_column(target.art, "duel").has(choice.reply) else "HIT"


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
static func begin(p: Pair, key: String, tune: Map3DDuelTune) -> void:
	var figs := p.figs
	var kinds := Map3DClipChain.of_column(figs[0 if Map3DDuel.strikes(figs[0].art) else 1].art, "duel")
	var choice := Map3DDuel.turn(key, p.n, (kinds["STRIKE"] as Array).size(), Map3DDuel.reply_count(figs),
		tune.steal, tune.double, tune.hit)
	var turn := Turn.new()
	turn.cast(figs, choice)
	if Map3DDuel.strikes_from(turn.striker, turn.target).is_empty():  # his blows do not reach from where he stands: the other's turn
		choice.striker = 1 if is_same(turn.striker, figs[0]) else 0
		turn.cast(figs, choice)
	var s := turn.striker
	var d := turn.target
	var strikes := Map3DDuel.strikes_from(s, d)
	var replies: Array = Map3DClipChain.of_column(d.art, "duel").get(turn.kind, [])
	turn.strike = String(strikes[choice.strike % strikes.size()])
	turn.reply = "" if replies.is_empty() else String(replies[choice.variant % replies.size()])
	turn.replied = turn.reply == ""  # no reply clip: it holds its guard
	turn.timing = Map3DDuel.timing(Map3DDuelPace.length(s.anim, turn.strike), float(Map3DDuel.contact_of(s.art)[turn.strike]),
		0.0 if turn.replied else Map3DDuelPace.length(d.anim, turn.reply),
		0.0 if turn.replied else float(Map3DDuel.contact_of(d.art)[turn.reply]))
	turn.total = maxf(turn.timing.end + tune.rest_s(choice.rest_u), 0.05)
	p.current = turn


## One frame of a pair's turn; paused, the turn and the hold stand.
static func advance(p: Pair, key: String, delta: float, running: bool, tune: Map3DDuelTune, impacts: Array[Blow],
		bursts: Map3DImpactBursts, swings: Array[Blow]) -> void:
	var anims: Array = p.figs.map(func(f: Map3DDuellist) -> AnimationPlayer: return f.anim)
	var hold := p.hold
	Map3DDuelMelee.speed(anims, 1.0 if running else 0.0)
	if not running:
		return
	var use := minf(hold, delta)  # a hit-stop's remainder first: the turn clock stands through it
	hold -= use
	p.t += delta - use
	while true:
		var turn := p.current
		var t := p.t
		Map3DDuelMelee.swing(turn, t, tune, swings)
		if not turn.contacted and t >= turn.timing.contact_at:
			turn.contacted = true  # the blow meets: the hit-stop holds from here, the overshoot spent on it
			var over := t - turn.timing.contact_at
			Map3DDuelMelee.contact(turn, tune, impacts, bursts)
			hold = tune.hitstop_s
			use = minf(hold, over)
			hold -= use
			t -= use
			p.t = t
		if not turn.struck and t >= turn.timing.strike_at:
			turn.struck = true
			Map3DDuelPace.start(turn.striker.anim, turn.strike, t - turn.timing.strike_at)
		if not turn.replied and t >= turn.timing.reply_at:
			turn.replied = true
			Map3DDuelPace.start(turn.target.anim, turn.reply, t - turn.timing.reply_at)
		if not turn.guarded and t >= turn.timing.end:
			turn.guarded = true
			for anim: AnimationPlayer in anims:
				Map3DDuelPace.guard(anim, tune.clips)
		if t < turn.total:
			break
		p.t = t - turn.total
		p.n += 1
		begin(p, key, tune)
	p.hold = hold
	Map3DDuelMelee.speed(anims, 0.0 if hold > 0.0 else 1.0)
