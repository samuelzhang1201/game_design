class_name Map3DUnitTurn
extends RefCounted
## How an ordinary piece turns (2026-12-01: 必须有转弯的动作 — never the block spun as a board).
## WALKING it faces its day's route across a stretch of road either side of where it is drawn
## (`walk_heading`), so at a corner it wheels round over the road it walks while its men keep
## marching. STANDING, a turn of `map3d_unit_pivot_min_deg` or more is stepped (`pivot`): each figure
## is posed by its arm's turn -> pose provider (Map3DLocomotionPolicy.policy, the
## Map3DPivotProvider solve; the gun crew by its model's own pivot clips, `_provider`) while the
## piece's yaw runs from its old way to its new one as the
## provider's contract has it (yaw0 - turn x phase). An arm with no provider, a smaller
## turn or a settling halt turns at the Units node's rate as before. A BATTLE figure's turn in
## place (Map3DBattleWalk.eased) is stepped the same way, one figure at a time (`step_figure`),
## on a coarse grid of turns and phases so figures share solves, a bounded number made a frame.
## View only; nothing is stored.

const Provider = preload("res://scripts/map3d/map3d_pivot_provider.gd")
const POSES_PER_S := 30.0  ## a step's pose is solved at most this often a second (shared by figures)

const SOLVED_MAX := 2048  ## cached solves; past it the cache starts again

static var solved: Dictionary = {}  ## [arm, clip, turn_udeg, phase] -> the provider's solve
static var spent: Array = [-1, 0]  ## [process frame, battle solves made in it] (step_figure's budget)


## The way a WALKING piece faces at the day's `share`: its day's route (Map3DUnits.along_day) from
## `reach_m` world metres behind where it is drawn to as far ahead (clamped to the day's ends);
## ZERO when that span is too short to say.
static func walk_heading(day: Dictionary, share: float, reach_m: float) -> Vector2:
	var pts := PackedVector2Array([day["from"]]) + (day.get("via", PackedVector2Array()) as PackedVector2Array) \
		+ PackedVector2Array([day["to"]])
	var total := 0.0
	for i in range(1, pts.size()):
		total += pts[i - 1].distance_to(pts[i])
	if total <= 0.0:
		return Vector2.ZERO
	var s0 := float(day["s0"])
	var f := clampf((share - s0) / maxf(1.0 - s0, 0.001), 0.0, 1.0)
	var df := reach_m / total
	var span := MarchRoute.along(pts, f + df) - MarchRoute.along(pts, f - df)
	return span.normalized() if span.length() > Map3DUnits.TRACK_MIN_M else Vector2.ZERO


## Map3DUnits.track, but a WALKING piece takes its heading from its road (`walk_heading` over
## `map3d_unit_turn_reach` of its half-diagonals), so it wheels round a corner as it walks.
static func track(repo: DataRepository, piece: Dictionary, kept: Dictionary, from: Vector2, at: Vector2,
		day: Dictionary, share: float, walks: bool) -> Dictionary:
	var out := Map3DUnits.track(kept, from, at)
	var road := walk_heading(day, share, repo.bal("map3d_unit_turn_reach") * (piece["extent"] as Vector2).length()
		* (piece["node"] as Node3D).transform.basis.get_scale().x) if walks else Vector2.ZERO
	if road != Vector2.ZERO: out["heading"] = road
	return out


## One frame of a piece's turn from `yaw` to `want`: walking (or settling) it wheels at `rate` rad/s
## and any standing step is ended; standing it steps round (`pivot`).
static func turn(repo: DataRepository, piece: Dictionary, yaw: float, want: float, delta: float, rate: float,
		walks: bool) -> float:
	if walks or piece.get("settling", false):
		stop(piece)
		return rotate_toward(yaw, want, rate * delta)
	return pivot(repo, piece, yaw, want, delta, rate)


## Whether `piece` is stepping a standing turn (its commander walks his horse round with it).
static func turning(piece: Dictionary) -> bool:
	return piece.has("turn")


## Turns a STANDING `piece` from `yaw` toward `want` this frame (`delta` s) and returns its new yaw:
## stepped by its arm's provider when the turn is big enough and the arm has one, else at `rate`
## radians a second. A turn under way runs to its end; a new `want` is turned to after it.
static func pivot(repo: DataRepository, piece: Dictionary, yaw: float, want: float, delta: float,
		rate: float) -> float:
	if not piece.get("running", true):  # off screen its players are stopped (Map3DUnits.show_piece): a seek poses nothing
		stop(piece)
		return rotate_toward(yaw, want, rate * delta)
	if not piece.has("turn"):
		var d := angle_difference(yaw, want)
		var degs := roundi(rad_to_deg(d))
		var rule := Map3DLocomotionPolicy.policy(repo, String(piece.get("model", "")))
		var clip := "PIVOT_RIGHT" if degs < 0 else "PIVOT_LEFT"  # a positive pack turn (clockwise) is RIGHT
		var len_s := clip_s(piece, clip)
		if absi(degs) < int(repo.bal("map3d_unit_pivot_min_deg")) or rule.has("error") or len_s <= 0.0:
			return rotate_toward(yaw, want, rate * delta)
		# the provider turns the body yaw0 - turn x phase; Godot's yaw turns the other way. Its turns
		# run (-180, 180]: a left turn that rounds to 180 is posed as 179 (the yaw still runs all of it)
		piece["turn"] = {"from": yaw, "by": deg_to_rad(degs), "udeg": -mini(degs, 179) * 1000000, "clip": clip,
			"t": 0.0, "s": minf(len_s, repo.bal("map3d_unit_pivot_max_s")), "solve": _provider(repo, piece, rule)}
	var turn: Dictionary = piece["turn"]
	turn["t"] = float(turn["t"]) + delta
	var phase := clampf(float(turn["t"]) / float(turn["s"]), 0.0, 1.0)
	_pose(piece, turn, phase)
	if phase >= 1.0:
		stop(piece)
	return float(turn["from"]) + float(turn["by"]) * phase


## The turn -> pose solve of `piece`'s arm: its installed policy's provider (`rule`), or — an arm
## whose army_art.csv `pivot` is `own` (the artillery: its policy row is still the stand-in
## infantry's and does not cover its gun crew) — its model's own PIVOT clips (Map3DOwnPivot).
static func _provider(repo: DataRepository, piece: Dictionary, rule: Dictionary) -> Callable:
	var own := String(repo.army_art.get(String(piece.get("model", "")), {}).get("pivot", "")) == "own"
	return Map3DOwnPivot.solve if own else rule.solve


## Ends a stepped turn where it stands: its figures replay the piece's clip (Map3DLayerUnits._sync_action).
static func stop(piece: Dictionary) -> void:
	if piece.erase("turn"):
		piece["action"] = ""


## Every figure of `piece` at `phase` of its stepped turn: the arm's provider solved once per
## (arm, clip, turn, phase step) on the first figure and set on each.
static func _pose(piece: Dictionary, turn: Dictionary, phase: float) -> void:
	var steps := maxf(1.0, ceilf(float(turn["s"]) * POSES_PER_S))
	var p := roundf(phase * steps) / steps
	var key := [String(piece.get("model", "")), String(turn["clip"]), int(turn["udeg"]), p]
	for anim: AnimationPlayer in piece["anims"]:
		if anim.has_meta("duel"):
			continue
		var skeleton := Map3DLocomotionPolicy.skeleton(anim)
		var name := Map3DAnimator.clip_named(anim, String(turn["clip"]))
		if skeleton == null or name.is_empty():
			continue
		var made := _solve(key, turn["solve"], anim, skeleton, name)
		Provider.seek(anim, skeleton, name, p * anim.get_animation(name).length)
		if made.ok:
			Provider.set_pose(skeleton, made.pose)


## The cached solve of `key` ([arm, clip, turn_udeg, phase]), made on `anim` when it is new.
static func _solve(key: Array, solve: Callable, anim: AnimationPlayer, skeleton: Skeleton3D, name: String) -> Dictionary:
	if not solved.has(key):
		if solved.size() >= SOLVED_MAX: solved.clear()
		solved[key] = solve.call(anim, skeleton, name, int(key[2]), float(key[3]))
		if not solved[key].ok:  # said once a solve, not once a figure a frame
			push_error("pivot provider %s %s: %s" % [name, key[2], solved[key].reason])
	return solved[key]


## A whole-degree yaw turn (+ = left) as the provider's pack turn on the `step`-degree grid,
## microdegrees: nearest grid turn, at least one step; a left about-turn is posed as 179 (`pivot`).
static func grid_udeg(degs: int, step: int) -> int:
	var q := maxi(step, roundi(absf(degs) / step) * step)
	return (q if degs < 0 else -mini(q, 179)) * 1000000


## One BATTLE figure (`child`, a group of `piece`: Map3DBattleGroups.place) this frame. While it
## turns in place (its `at` names a `turn`) by `map3d_unit_pivot_min_deg` or more, on screen, its
## arm with a provider and the PIVOT clip, it is posed at the turn's share by the cached solve
## for its turn on the `map3d_battle_pivot_step_deg` grid at one of `map3d_battle_pivot_steps`
## phases; at most `map3d_battle_pivot_solves` new solves are made a frame, and a figure whose
## solve is owed keeps the pose it has (its yaw turns all the same). It eases out of the clip it
## stood in over `map3d_battle_pivot_blend_s` (the pivot starts from MARCH's hold, not its guard).
## The turn over, it marches off from the MARCH phase the pivot ends on, or takes its guard again
## (`_release`).
## A duellist is its driver's.
static func step_figure(repo: DataRepository, piece: Dictionary, child: Dictionary) -> void:
	var turn: Array = (child.get("at", {}) as Dictionary).get("turn", [])
	if turn.is_empty() and not child.has("pivot"):
		return  # walking or standing: nothing to step, nothing to hand back
	var anim: AnimationPlayer = (child["anims"] as Array)[0]
	var degs := 0 if turn.is_empty() else roundi(rad_to_deg(angle_difference(turn[0], turn[1])))
	var rule := Map3DLocomotionPolicy.policy(repo, String(piece.get("model", "")))
	# its piece told to walk first (the layer's MARCH, played on every figure, would start a posed one)
	if anim.has_meta("duel") or not piece.get("running", true) or rule.has("error") \
			or absi(degs) < int(repo.bal("map3d_unit_pivot_min_deg")) or String(piece.get("action", "")) != "MARCH":
		_release(child, anim, rule, repo.map3d_animation)
		return
	var clip := "PIVOT_RIGHT" if degs < 0 else "PIVOT_LEFT"
	var name := Map3DAnimator.clip_named(anim, clip)
	var skeleton := Map3DLocomotionPolicy.skeleton(anim)
	if name.is_empty() or skeleton == null:
		return
	var steps := repo.bal("map3d_battle_pivot_steps")
	var key := [String(piece["model"]), clip, grid_udeg(degs, int(repo.bal("map3d_battle_pivot_step_deg"))),
		roundf(float(turn[2]) * steps) / steps]
	if child.get("posed") == key and anim.current_animation.is_empty() and not child.has("ease"):
		return  # still on that phase step, its player not started since: nothing to set
	if not solved.has(key):
		var frame := Engine.get_process_frames()
		if spent[0] != frame: spent = [frame, 0]
		if spent[1] >= int(repo.bal("map3d_battle_pivot_solves")):
			return
		spent[1] += 1
	var clock := float(piece.get("clock", 0.0))
	if not child.has("pivot"):  # the pose it stands in, eased out of (the solve seeks this figure's player)
		child["ease"] = [clock, range(skeleton.get_bone_count()).map(skeleton.get_bone_pose)]
		child["pivot"] = name
	if not _solve(key, _provider(repo, piece, rule), anim, skeleton, name).ok:
		return
	child["posed"] = key
	Provider.seek(anim, skeleton, name, float(key[3]) * anim.get_animation(name).length)
	Provider.set_pose(skeleton, solved[key].pose)
	if child.has("ease"):
		var w := (clock - float(child["ease"][0])) / maxf(repo.bal("map3d_battle_pivot_blend_s"), 0.001)
		if w >= 1.0:
			child.erase("ease")
		else:
			var from: Array = child["ease"][1]
			for bone in from.size():
				skeleton.set_bone_pose(bone, (from[bone] as Transform3D).interpolate_with(skeleton.get_bone_pose(bone), w))


## A battle figure's stepped turn is over (or given up): walking, it marches off from the MARCH
## phase the pivot ends on; standing, it eases from the pivot's end into its guard (map3d_animation.csv:
## turn_walking_off, turn_settled).
static func _release(child: Dictionary, anim: AnimationPlayer, rule: Dictionary, rows: Dictionary) -> void:
	if not child.has("pivot"):
		return
	var pivot: String = child["pivot"]
	child.erase("pivot")
	child.erase("posed")
	child.erase("ease")
	if anim.has_meta("duel"):
		return
	var off := Map3DAnimator.row_of(rows, Map3DSituations.turn_end(true))
	var march := Map3DAnimator.clip_named(anim, String(off.get("action", "")))
	if child.get("walking", false) and not march.is_empty():
		Map3DAnimator.play_from(anim, march, float(off["blend_s"]), float(rule.get("phase", 0.0)))
		return
	var settled := Map3DAnimator.row_of(rows, Map3DSituations.turn_end(false))
	Map3DAnimator.play_from(anim, pivot, 0.0, 1.0)
	if not settled.is_empty():
		Map3DAnimator.play(anim, Map3DAnimator.clip_named(anim, String(settled["action"])), float(settled["blend_s"]))


static func clip_s(piece: Dictionary, clip: String) -> float:
	var anims: Array = piece.get("anims", [])
	if anims.is_empty():
		return 0.0
	var name := Map3DAnimator.clip_named(anims[0], clip)
	return (anims[0] as AnimationPlayer).get_animation(name).length if not name.is_empty() else 0.0
