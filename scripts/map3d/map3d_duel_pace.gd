class_name Map3DDuelPace
extends RefCounted
## A duellist's steps and claims (Map3DDuelDriver's step): a figure taken out
## of its chain for the duel stands its guard (`claim`), steps to its foe and to
## each blow's reach and back out once released, its MARCH paced to the ground
## it covers (`step_rate`, backwards when it backs away), and on arrival goes
## back to its piece's own action (`hand_back`). Static: it works on the figures
## Map3DDuelDriver.gather hands it and keeps nothing.

static func claim(f: Dictionary, tune: Dictionary) -> void:
	(f["anim"] as AnimationPlayer).set_meta("duel", true)
	Map3DClipChain.stop(f["anim"])
	guard(f["anim"], tune)


## A duellist stands his guard (map3d_animation.csv's duel_guard row).
static func guard(anim: AnimationPlayer, tune: Dictionary) -> void:
	var row := Map3DAnimator.row_of(tune.get("rows", {}), Map3DSituations.DUEL_GUARD)
	if not row.is_empty():
		start(anim, String(row["action"]), 0.0, float(row["blend_s"]), true)


## Back to its saved spot and facing, walking backwards (the driver's stepping list, `pace`);
## false for a figure freed with its piece (e.g. a refresh under the pause menu), or a body falling.
static func release(f: Dictionary) -> bool:
	var child: Map3DPiece = f["child"]
	var steps := child.figure.steps
	steps.reach_offset = Vector2.ZERO  # no figure stays at a blow's reach (nor held: `pace` / `hand_back` set its speed)
	steps.offset = Vector2.ZERO
	steps.has_offset = false
	steps.yaw = NAN
	if steps.scrum_far:
		steps.step_facing = false  # from the scrum it walks back turned into its way
		steps.step_up = true
	else:
		steps.step_facing = true  # else it steps back facing its foe
	steps.scrum_far = false
	if not is_instance_valid(f["anim"]) or (f["anim"] as AnimationPlayer).has_meta("fallen"):
		return false
	Map3DBattleGroups.walk_off(child)  # its walk back
	return true


## A step walked to its end: a later walk to a new saved point turns into its way again
## (Map3DBattleGroups.walk_figure asks it on arrival).
static func arrived(steps: Map3DPiece.Steps) -> void:
	steps.step_facing = false
	steps.step_up = false


## A tail man taking a fallen man's row (Map3DFall.fall_swap): his walk up turns into his way.
static func walk_up(steps: Map3DPiece.Steps) -> void:
	steps.step_up = true


## Arrived: back to the piece's own action (its chain, if it chains).
static func hand_back(f: Dictionary, tune: Dictionary) -> void:
	var anim: AnimationPlayer = f["anim"]
	anim.remove_meta("duel")
	anim.speed_scale = 1.0
	var piece: Map3DPiece = f["piece"]
	var action := piece.clip.action
	if action == "":
		guard(anim, tune)
		return
	var clips: Array = piece.build.chains.get(action, [])
	Map3DAnimator.act([anim], action, float(Map3DAnimator.row_of(tune.get("rows", {}), Map3DSituations.FIGURE_RELEASED).get("blend_s", 0.0)), String(f["key"]),
		{} if clips.is_empty() else {"clips": clips, "lo": tune["chain_lo"], "hi": tune["chain_hi"],
			"guard": Map3DAnimator.row_of(tune.get("rows", {}), Map3DSituations.CHAIN_GUARD)})


## A stepping figure's MARCH rate: its drawn step `moved` (world XZ) this frame
## along the way it faces (`yaw`), in its model's metres (scale `k`), over what
## a `clip_s` loop walks (`stride_m`): 1 at its own pace, below 0 backing away.
static func step_rate(moved: Vector2, yaw: float, dt: float, k: float, clip_s: float, stride_m: float) -> float:
	if dt <= 0.0 or k <= 0.0 or stride_m <= 0.0:
		return 0.0
	return moved.dot(Vector2(-sin(yaw), -cos(yaw))) / dt / k * clip_s / stride_m


## One frame of a figure's step: while its group child walks it, and on the frame it arrives,
## it plays MARCH at `step_rate` over the ground it covered since the last frame (its guard
## while it stands held), paused it stands still (its walk held); standing, back to its guard.
## False once it neither walks nor moved.
static func pace(f: Dictionary, delta: float, running: bool, tune: Dictionary) -> bool:
	var child: Map3DPiece = f["child"]
	var fig := child.figure
	var anim: AnimationPlayer = f["anim"]
	var rows: Dictionary = tune.get("rows", {})
	var halted := Map3DAnimator.row_of(rows, Map3DSituations.FIGURE_HALTED)
	var march := Map3DAnimator.clip_named(anim, String(Map3DAnimator.row_of(rows, Map3DSituations.FIGURE_STEPPING).get("action", "")))
	var at: Dictionary = fig.at
	var xz: Vector2 = at.get("xz", Vector2.ZERO)
	var was: Vector2 = fig.steps.paced_at if fig.steps.has_paced_at else xz
	fig.steps.paced_at = xz  # kept standing too: a step's first frame is measured from where it stood
	fig.steps.has_paced_at = true
	if not fig.walking and xz == was:
		if march != "" and anim.current_animation == march and not halted.is_empty():
			start(anim, String(halted["action"]), 0.0, float(halted["blend_s"]), true)
		return false
	if not running:
		anim.speed_scale = 0.0
		if not fig.walk.is_empty():
			fig.walk["t0"] = float(fig.walk["t0"]) + delta  # its step waits with the clock
		return true
	var k := float(f["h"]) / child.build.height_m if child.build.height_m > 0.0 else 0.0
	var rate := step_rate(xz - was, float(at.get("yaw", 0.0)), delta, k, child.build.clip_s, child.build.stride_m)
	if march == "" or Map3DSituations.figure(true, rate) == Map3DSituations.FIGURE_HALTED:
		anim.speed_scale = 1.0
		if not halted.is_empty():
			start(anim, String(halted["action"]), 0.0, float(halted["blend_s"]), true)  # held back (or no MARCH): it stands its guard
		return true
	if anim.current_animation != march:
		Map3DAnimator.play(anim, march, float(Map3DAnimator.row_of(rows, Map3DSituations.FIGURE_STEPPING)["blend_s"]))
	anim.speed_scale = rate
	return true


## The pair steps to its blows' reach (Map3DDuel.pair_spacing) along its `pair_axis`,
## each at most `step_max_h`, each facing the other turned by its arm's bearing.
static func aim(figs: Array, tune: Dictionary) -> bool:
	var d: Vector2 = (figs[1]["xz"] as Vector2) - (figs[0]["xz"] as Vector2)
	var h := maxf(float(figs[0]["h"]), float(figs[1]["h"]))
	var want := Map3DDuel.pair_axis(d, figs[0], figs[1]) * Map3DDuel.pair_spacing(figs[0], figs[1], float(tune["close_h"]),
		float(tune.get("press_h", 0.0)), float(tune.get("skin_m", 0.0)))
	var move := ((d - want) / 2.0).limit_length(float(tune["step_max_h"]) * h)
	var rel := d - move * 2.0  # where b stands from a once both have stepped
	var changed := false
	for i in 2:
		var child: Map3DPiece = figs[i]["child"]
		var steps := child.figure.steps
		var side_sign := 1.0 if i == 0 else -1.0
		var offset := move * side_sign
		var yaw := Map3DUnits.facing_yaw(Map3DDuel.strike_heading(rel * side_sign, figs[i]["art"]), child.build.stand_deg)
		if not steps.has_offset or not steps.offset.is_equal_approx(offset) or not is_equal_approx(steps.yaw, yaw):
			steps.offset = offset
			steps.has_offset = true
			steps.yaw = yaw
			# a figure standing on its point steps in facing its foe, never turned to its way; one
			# still walking (up from the tail, or in from its block) turns into its way, so it never crabs
			if not steps.step_up and not child.figure.walking:
				steps.step_facing = true
			changed = true
	return changed


## A duel's clip (its strikes, replies and guard keep the duel's own blend, the
## schedule's: Map3DDuel), or a step's halt at its row's blend.
static func start(anim: AnimationPlayer, clip: String, at: float, blend_s: float = 0.15, guard: bool = false) -> void:
	var name := Map3DAnimator.clip_named(anim, clip) if is_instance_valid(anim) else ""
	if name == "" or guard and anim.current_animation == name:
		return  # a guard already held is not restarted
	Map3DAnimator.play_at(anim, name, blend_s, at)


static func length(anim: AnimationPlayer, clip: String) -> float:
	return anim.get_animation(Map3DAnimator.clip_named(anim, clip)).length
