class_name Map3DUnitTurn
extends RefCounted
## How an ordinary piece turns (owner 2026-12-01: 必须有转弯的动作 — never the block spun as a board).
## WALKING it faces its day's route across a stretch of road either side of where it is drawn
## (`walk_heading`), so at a corner it wheels round over the road it walks while its men keep
## marching. STANDING, a turn of `map3d_unit_pivot_min_deg` or more is stepped (`pivot`): each figure
## is posed by its arm's certified turn -> pose provider (Map3DCandidateGait.policy, the
## Map3DPivotProvider solve) while the piece's yaw runs from its old way to its new one as the
## provider's BodyMotion contract has it (yaw0 - turn x phase). An arm with no provider, a smaller
## turn or a settling halt turns at the Units node's rate as before. View only; nothing is stored.

const Provider = preload("res://scripts/map3d/map3d_pivot_provider.gd")
const POSES_PER_S := 30.0  ## a step's pose is solved at most this often a second (shared by figures)

static var _solved: Dictionary = {}  ## [arm, clip, turn_udeg, phase] -> the provider's solve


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
		var rule := Map3DCandidateGait.policy(repo, String(piece.get("model", "")))
		var clip := "PIVOT_RIGHT" if degs < 0 else "PIVOT_LEFT"  # a positive pack turn (clockwise) is RIGHT
		var len_s := _clip_s(piece, clip)
		if absi(degs) < int(repo.bal("map3d_unit_pivot_min_deg")) or rule.has("error") or len_s <= 0.0:
			return rotate_toward(yaw, want, rate * delta)
		# the provider turns the body yaw0 - turn x phase; Godot's yaw turns the other way. Its turns
		# run (-180, 180]: a left turn that rounds to 180 is posed as 179 (the yaw still runs all of it)
		piece["turn"] = {"from": yaw, "by": deg_to_rad(degs), "udeg": -mini(degs, 179) * 1000000, "clip": clip,
			"t": 0.0, "s": minf(len_s, repo.bal("map3d_unit_pivot_max_s")), "solve": rule.solve}
	var turn: Dictionary = piece["turn"]
	turn["t"] = float(turn["t"]) + delta
	var phase := clampf(float(turn["t"]) / float(turn["s"]), 0.0, 1.0)
	_pose(piece, turn, phase)
	if phase >= 1.0:
		stop(piece)
	return float(turn["from"]) + float(turn["by"]) * phase


## Ends a stepped turn where it stands: its figures replay the piece's clip (Map3DLayerUnits._sync_action).
static func stop(piece: Dictionary) -> void:
	if piece.erase("turn"):
		piece["action"] = ""


## Every figure of `piece` at `phase` of its stepped turn: the arm's provider solved once per
## (arm, clip, turn, phase step) on the first figure and set on each (Map3DCandidateGait.pose's way).
static func _pose(piece: Dictionary, turn: Dictionary, phase: float) -> void:
	var steps := maxf(1.0, ceilf(float(turn["s"]) * POSES_PER_S))
	var p := roundf(phase * steps) / steps
	var key := [String(piece.get("model", "")), String(turn["clip"]), int(turn["udeg"]), p]
	for anim: AnimationPlayer in piece["anims"]:
		if anim.has_meta("duel"):
			continue
		var skeleton := Map3DCandidateGait._skeleton(anim)
		var name := Map3DUnits.clip_named(anim, String(turn["clip"]))
		if skeleton == null or name.is_empty():
			continue
		if not _solved.has(key):
			if _solved.size() > 256: _solved.clear()
			_solved[key] = (turn["solve"] as Callable).call(anim, skeleton, name, int(turn["udeg"]), p)
			if not _solved[key].ok:  # said once a solve, not once a figure a frame
				push_error("pivot provider %s %s: %s" % [name, turn["udeg"], _solved[key].reason])
		Provider.seek(anim, skeleton, name, p * anim.get_animation(name).length)
		if _solved[key].ok:
			Provider.set_pose(skeleton, _solved[key].pose)


static func _clip_s(piece: Dictionary, clip: String) -> float:
	var anims: Array = piece.get("anims", [])
	if anims.is_empty():
		return 0.0
	var name := Map3DUnits.clip_named(anims[0], clip)
	return (anims[0] as AnimationPlayer).get_animation(name).length if not name.is_empty() else 0.0
