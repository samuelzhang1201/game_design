class_name Map3DBattleGroups
extends RefCounted
## Read-only physical groups, admitted through the ordinary player-map sight.

static func _result(mode: String, rows: Array = [], facing := 0, error := "") -> Dictionary:
	return {"mode": mode, "rows": rows, "facing_deg": facing,
		"key": [mode, rows.duplicate(true), facing, error], "error": error}

static func _integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == float(int(value))

static func sample(ctx: Map3DContext, code: String) -> Dictionary:
	var admitted := false
	for reg: Dictionary in ctx.regiments():
		if String(reg["regiment_code"]) == code:
			admitted = true
			break
	if not admitted or ctx.state() == null or code.begins_with(Sighting.GHOST_CODE):
		return _result("fallback")
	var battle := BattleSystem.battle_of(ctx.state(), code)
	if battle.is_empty() or not battle.has("groups"):
		return _result("fallback")
	if not battle["groups"] is Dictionary:
		return _result("invalid", [], 0, "groups must be a dictionary")
	if not battle["groups"].has(code):
		return _result("fallback")
	var raw: Variant = battle["groups"][code]
	var facings: Variant = battle.get("group_facing", {})
	if not raw is Array or not facings is Dictionary or not _integer(facings.get(code)):
		return _result("invalid", [], 0, "missing rows or whole-degree facing")
	var facing := int(facings[code])
	if facing < 0 or facing >= 360:
		return _result("invalid", [], 0, "facing outside 0..359")
	var rows: Array = []
	var slots: Dictionary = {}
	var total := 0
	var size := BattleGroups.saved_size(ctx.repo, battle)
	if size <= 0:
		return _result("invalid", [], 0, "invalid group size/version")
	var version := int(battle.get("group_size_version", 1))
	for i in raw.size():
		var row: Variant = raw[i]
		if not row is Dictionary:
			return _result("invalid", [], 0, "group must be a dictionary")
		for field: String in ["count", "x_m", "y_m"]:
			if not _integer(row.get(field)):
				return _result("invalid", [], 0, "missing/nonintegral " + field)
		if not row.get("role") is String or row["role"] not in ["front", "reserve"] \
				or int(row["count"]) <= 0 or int(row["count"]) > size:
			return _result("invalid", [], 0, "invalid group count/role")
		if row.has("slot") and (not _integer(row["slot"]) or int(row["slot"]) < 0):
			return _result("invalid", [], 0, "invalid slot")
		var slot := int(row.get("slot", i))
		if slots.has(slot):
			return _result("invalid", [], 0, "duplicate slot")
		slots[slot] = true
		total += int(row["count"])
		rows.append({"slot": slot, "count": int(row["count"]), "role": String(row["role"]),
			"x_m": int(row["x_m"]), "y_m": int(row["y_m"])})
	var fit := ArmySystem.fit_count(ctx.repo, ctx.state(), code)
	if total != fit or (version >= 2 and rows.size() != ceili(float(fit) / size)):
		return _result("invalid", [], 0, "groups do not match fit personnel")
	var result := _result("groups", rows, facing)
	result["key"].append_array([version, size])
	return result

const FILE_OUT := 0.4  ## the last lane sets off this share of the walk after the first

## `starts` (starts_of the piece it replaces): where each group's figure walks in from.
static func build(repo: DataRepository, reg: Dictionary, sampled: Dictionary, starts: Array = []) -> Dictionary:
	var piece := {"node": Node3D.new(), "layout": "physical_groups", "groups": [], "anims": [],
		"figures": 0, "height_m": 0.0, "extent": Vector2.ZERO, "half_w_m": 0.0,
		"model": Map3DFormation.figure_of(repo, reg), "footprint": MapObjects.army_piece(repo, reg),
		"candidate_bodies": sampled.get("mode", "") == "bodies"}
	(piece["node"] as Node3D).top_level = true
	sync(repo, reg, piece, sampled)
	if not starts.is_empty() and not piece["candidate_bodies"]:
		piece["starts"] = starts   # paired to the groups at their first placing (lanes)
	return piece


## Which start each target walks from, per target: both sorted along the
## battle front (`across`) and paired in order, so the lanes never cross and
## the figures do not knot up (critic 2026-11-14); fewer starts are shared
## out. The lanes FILE out: the rider furthest along the unit's way sets off
## first, each behind him `delay` (a share of the walk) later, so neighbours
## turned to walk never overlap nose to tail, and none step off as clones.
static func lanes(starts: Array, targets: Array, across: Vector2) -> Array:
	var along := func(rows: Array) -> Array:
		var row_order := range(rows.size())
		row_order.sort_custom(func(a: int, b: int) -> bool: return (rows[a]["xz"] as Vector2).dot(across) < (rows[b]["xz"] as Vector2).dot(across))
		return row_order
	var from: Array = along.call(starts)
	var to: Array = along.call(targets)
	var out: Array = []
	out.resize(targets.size())
	var way := Vector2.ZERO   # the unit's mean way, start to target
	for k in to.size():
		@warning_ignore("integer_division")
		way += (targets[to[k]]["xz"] as Vector2) - (starts[from[k * starts.size() / maxi(to.size(), 1)]]["xz"] as Vector2)
	var order := range(to.size())   # lanes, the one furthest along the way first
	@warning_ignore("integer_division")
	var lead := func(k: int) -> float: return (starts[from[k * starts.size() / maxi(to.size(), 1)]]["xz"] as Vector2).dot(way) \
		+ (targets[to[k]]["xz"] as Vector2).dot(way) * 0.001
	order.sort_custom(func(a: int, b: int) -> bool: return lead.call(a) > lead.call(b))
	for rank in order.size():
		var k: int = order[rank]
		@warning_ignore("integer_division")
		var start: Dictionary = (starts[from[k * starts.size() / maxi(to.size(), 1)]] as Dictionary).duplicate()
		start["delay"] = FILE_OUT * rank / maxf(order.size() - 1, 1.0)
		out[to[k]] = start
	return out


## Where an ordinary piece's figures stand as drawn, [{xz, yaw}] in figure order; [] for one never seated.
static func starts_of(old: Dictionary) -> Array:
	if not old.has("seat_key") or not old.has("figs"):
		return []
	return (old["figs"] as Array).map(func(fig: Node3D) -> Dictionary:
		return {"xz": Vector2(fig.global_position.x, fig.global_position.z), "yaw": fig.global_rotation.y})


## A figure on its walk from where it stood to a new saved point, {xz, yaw} at
## share `t` 0..1: it turns into its way over the first fifth and out to its
## saved facing over the last; one already on its point, or on a duel's step
## (`keep_facing`: it faces its foe in and out, Map3DDuelDriver), only turns.
static func eased(from_xz: Vector2, from_yaw: float, to_xz: Vector2, to_yaw: float, t: float, stand_deg := 0.0,
		keep_facing := false) -> Dictionary:
	if t >= 1.0:
		return {"xz": to_xz, "yaw": to_yaw}
	t = maxf(t, 0.0)
	if keep_facing:
		return {"xz": from_xz.lerp(to_xz, t), "yaw": lerp_angle(from_yaw, to_yaw, t)}
	if from_xz.is_equal_approx(to_xz):
		return {"xz": to_xz, "yaw": lerp_angle(from_yaw, to_yaw, t)}
	var way := Map3DUnits.facing_yaw(to_xz - from_xz, stand_deg)
	return {"xz": from_xz.lerp(to_xz, t), "yaw": lerp_angle(from_yaw, way, t / 0.2) if t < 0.2
		else (way if t < 0.8 else lerp_angle(way, to_yaw, (t - 0.8) / 0.2))}


## The seconds a walk of `dist_m` world metres takes at the arm's own MARCH pace
## (`stride_m` model metres a `clip_s` loop, at scale `k`); `fallback` with no stride.
static func paced_s(dist_m: float, k: float, clip_s: float, stride_m: float, fallback: float) -> float:
	var speed := stride_m * k / clip_s if clip_s > 0.0 else 0.0
	return dist_m / speed if speed > 0.0 and dist_m > 0.0 else fallback  # standing still it only turns


## The seconds a block's walk-in lasts: its farthest walker's `dist_m` at the stride's
## own pace (paced_s), a late lane's over the share left to it (`waits`), at least `floor_s`.
static func walk_in_s(dists: Array, waits: Array, k: float, clip_s: float, stride_m: float, floor_s: float) -> float:
	var s := floor_s
	for i in dists.size():
		s = maxf(s, paced_s(float(dists[i]), k, clip_s, stride_m, 0.0) / (1.0 - float(waits[i])))
	return s


## One frame of a walking figure's MARCH at its ground over its stride (Map3DDuelDriver.step_rate,
## on the walks' clock), so its feet keep the ground at any length of walk; held back on a late
## lane it stands its guard, arrived its clips play at their own speed. A duellist's driver paces it.
static func pace_walk(piece: Dictionary, child: Dictionary, k: float) -> void:
	var anim: AnimationPlayer = (child["anims"] as Array)[0]
	var march := Map3DUnits.clip_named(anim, "MARCH")
	if anim.has_meta("duel") or march == "" or String(piece.get("action", "")) != "MARCH" or not child["walking"]:
		if child.has("paced") and not anim.has_meta("duel"):
			anim.speed_scale = 1.0
		child.erase("paced")
		return
	var at: Dictionary = child["at"]
	var clock := float(piece.get("clock", 0.0))
	var was: Array = child.get("paced", [at["xz"], clock])
	child["paced"] = [at["xz"], clock]
	if clock <= float(was[1]):
		return
	var rate := Map3DDuelDriver.step_rate((at["xz"] as Vector2) - (was[0] as Vector2), float(at["yaw"]), clock - float(was[1]),
		k, float(child.get("clip_s", 0.0)), float(child.get("stride_m", 0.0)))
	if absf(rate) < 0.05:
		anim.speed_scale = 1.0
		if anim.current_animation == march:
			anim.play(Map3DUnits.clip_named(anim, "GARRISON"), 0.15)
		return
	if anim.current_animation != march:
		anim.play(march, 0.15)
	anim.speed_scale = rate


## The walks' own clock: true (and `delta` counted) while a figure of `piece` is on its way.
static func tick(piece: Dictionary, delta: float) -> bool:
	if not piece.get("easing", false):
		return false
	piece["clock"] = float(piece.get("clock", 0.0)) + delta
	return true


## Where a group's figure is DRAWN now: on its saved point, or walking to it
## over `map3d_battle_walk_s` from where it last stood (owner 2026-11-14:
## 进入对峙的动画非常突兀); a duel's step from where it stands (in, out or up:
## `step_facing` / `step_up`) over `paced_s` instead, so its MARCH plays at its
## own cadence (Map3DDuelDriver.step_rate). View-only; the saved point is never moved.
static func _walk(repo: DataRepository, piece: Dictionary, child: Dictionary, xz: Vector2, yaw: float,
		k := 0.0) -> Dictionary:
	var to := {"xz": xz, "yaw": yaw}
	var at: Dictionary = child.get("at", to)
	var walk: Dictionary = child.get("walk", {})
	if walk.get("to", {}) != to:
		walk = {"from": at, "to": to, "t0": float(piece.get("clock", 0.0)), "s": repo.bal("map3d_battle_walk_s")}
		if child.get("step_facing", false) or child.get("step_up", false):
			walk["s"] = paced_s((at["xz"] as Vector2).distance_to(xz), k, float(child.get("clip_s", 0.0)),
				float(child.get("stride_m", 0.0)), float(walk["s"]))
		else:  # its block's walk-in: `place` gives every walk begun with it the longest one's length
			walk["need"] = walk_in_s([(at["xz"] as Vector2).distance_to(xz)], [float(at.get("delay", 0.0))], k,
				float(child.get("clip_s", 0.0)), float(child.get("stride_m", 0.0)), 0.0)
		child["walk"] = walk
	var walk_s := float(walk.get("s", repo.bal("map3d_battle_walk_s")))
	var wait := float(walk["from"].get("delay", 0.0))   # a lane sets off this share of the walk late
	var t := 1.0 if walk_s <= 0.0 or walk["from"]["xz"] == xz and walk["from"]["yaw"] == yaw \
		else ((float(piece.get("clock", 0.0)) - float(walk["t0"])) / walk_s - wait) / (1.0 - wait)
	child["at"] = eased(walk["from"]["xz"], walk["from"]["yaw"], xz, yaw, t, child["stand_deg"],
		bool(child.get("step_facing", false))) if t < 1.0 else to
	child["walking"] = t < 1.0
	if t >= 1.0:
		child.erase("step_facing")  # a later walk to a new saved point turns into its way again
		child.erase("step_up")
	return child["at"]

## Optional saved slots retain their model and animation player across removal/refresh.
## With `duels` (Map3DDuelDriver; none after a state swap) a LOSS shows each removed
## group as a duellist falling and the removed figure walking up into its row.
static func sync(repo: DataRepository, reg: Dictionary, piece: Dictionary, sampled: Dictionary, duels: Object = null) -> void:
	var previous: Dictionary = {}
	for group: Dictionary in piece["groups"]:
		previous[group["slot"]] = group["piece"]
	if duels != null and is_loss(piece, sampled):
		var slots: Array = sampled["rows"].map(func(row: Dictionary) -> int: return int(row["slot"]))
		var removed: Array = previous.keys().filter(func(slot: int) -> bool: return not slot in slots)
		removed.sort()
		var code := String(reg["regiment_code"])
		var art: Dictionary = repo.army_art.get(String(piece.get("model", "")), {})
		var kept: Array = slots.filter(func(slot: int) -> bool: return previous.has(slot))
		var plan: Array = duels.plan_falls(code, removed, kept) if not removed.is_empty() else []
		# A figure stands for a whole group, so a removed one is rare: every
		# map3d_fall_men men lost owes a fall (extra_falls), the rest shown on a
		# duellist whose row a rear figure walks up to fill (its row built anew).
		var used: Array = removed.duplicate()
		for row: Dictionary in plan: used.append(int(row["faller"]))
		var paired: Array = duels.paired_slots(code)
		for i: int in extra_falls(piece, sampled, removed.size(), int(repo.bal("map3d_fall_men")),
				Map3DClipChain.of_column(art, "duel").has("DEATH")):
			var row := rear_fall(code, kept.filter(func(slot: int) -> bool: return not slot in used), paired, int(piece.get("falls", 0)))
			if row.is_empty():
				break
			piece["falls"] = int(piece.get("falls", 0)) + 1
			plan.append(row)
			used.append_array([row["removed"], row["faller"]])
		for body: Dictionary in fall_swap(previous, plan):
			duels.fall(body, art, Map3DDuelDriver.tune_of(repo))
	var groups: Array = []
	var anims: Array = []
	for row: Dictionary in sampled["rows"]:
		var child: Dictionary = previous.get(row["slot"], {})
		if child.is_empty():
			child = Map3DFormation.of_regiment(repo, reg, {"figures": 1, "slots": [Vector2.ZERO]}, 1.0)
			if child.is_empty():
				continue
			child["reference_height_m"] = child["height_m"]
			var bounds := model_bounds(child["node"])
			child["bounds_model"] = bounds
			child["height_m"] = bounds.size.y
			child["extent"] = Vector2(maxf(absf(bounds.position.x), absf(bounds.end.x)),
				maxf(absf(bounds.position.z), absf(bounds.end.z)))
			child["half_w_m"] = maxf(child["extent"].x, child["extent"].y)
			(child["node"] as Node3D).name = "Group%d" % int(row["slot"])
			(piece["node"] as Node3D).add_child(child["node"])
			(child["node"] as Node3D).top_level = true
			if not String(piece.get("action", "")).is_empty():
				Map3DUnitRig.play(child["anims"], piece["action"], 0.0, String(reg["regiment_code"]) + ":" + str(row["slot"]))
		previous.erase(row["slot"])
		var group := row.duplicate(true)
		group["piece"] = child
		groups.append(group)
		anims.append_array(child["anims"])
	for child: Dictionary in previous.values():
		(child["node"] as Node3D).queue_free()
	if not piece.has("reference_height_m"):
		var ref_piece: Dictionary = groups[0]["piece"] if not groups.is_empty() else Map3DFormation.of_regiment(
			repo, reg, {"figures": 1, "slots": [Vector2.ZERO]}, 1.0)
		piece["reference_height_m"] = ref_piece.get("reference_height_m", ref_piece.get("height_m", 0.0))
		piece["reference_size"] = ref_piece.get("size", 1.0)
		piece["chains"] = ref_piece.get("chains", {}).duplicate(true)
		if groups.is_empty() and ref_piece.has("node"):
			(ref_piece["node"] as Node3D).free()
	piece["groups"] = groups
	piece["anims"] = anims
	piece["figures"] = groups.size()
	piece["facing_deg"] = sampled.get("facing_deg", 0)
	piece["sample_key"] = sampled["key"].duplicate(true) if sampled.has("key") else []
	if not piece.has("action"): piece["action"] = ""

## Map3DFall.plan's rows applied to `previous` (slot -> child): a faller's
## child is taken out as the body and the removed slot's child stands for its
## row instead (its walk then brings it there); one falling as itself is taken out.
static func fall_swap(previous: Dictionary, plan: Array) -> Array:
	var bodies: Array = []
	for row: Dictionary in plan:
		var removed := int(row["removed"])
		var faller := int(row["faller"])
		if not previous.has(removed):
			continue
		if faller != removed and previous.has(faller):
			bodies.append(previous[faller])
			previous[faller] = previous[removed]
			(previous[faller] as Dictionary)["step_up"] = true  # its walk up turns into its way (Map3DDuelDriver._aim)
		else:
			bodies.append(previous[removed])
		previous.erase(removed)
	return bodies


## How many falls a loss owes beyond its `removed` groups: its men are added
## to the piece's `fall_men` and each whole `per` owes one. An arm with no
## DEATH clip (`dies` false) owes none (its fallers would only blink out).
static func extra_falls(piece: Dictionary, sampled: Dictionary, removed: int, per: int, dies: bool) -> int:
	var men := func(rows: Array) -> int: return rows.reduce(func(n: int, row: Dictionary) -> int: return n + int(row["count"]), 0)
	var lost: int = int(piece.get("fall_men", 0)) + men.call(piece.get("groups", [])) - men.call(sampled.get("rows", []))
	per = maxi(per, 1)
	piece["fall_men"] = lost % per
	@warning_ignore("integer_division")
	return maxi(0, lost / per - removed) if dies else 0


## One fall shown on a duellist for men lost with no group removed: the rear
## figure of `standing` (slots in row order; one out of the duel first) walks
## up into a duellist's row, picked by Map3DFall.plan. {} when no duellist but
## that walker stands.
static func rear_fall(code: String, standing: Array, paired: Array, n: int) -> Dictionary:
	var free: Array = standing.filter(func(slot: int) -> bool: return not slot in paired)
	if standing.is_empty():
		return {}
	var walker := int((free if not free.is_empty() else standing).back())
	var row: Dictionary = Map3DFall.plan(code + "|rear", [walker], paired.filter(func(slot: int) -> bool: return slot != walker),
		standing, n)[0]
	return {} if int(row["faller"]) == walker else row


## Whether a new sample only LOST people: the same group size and version, fewer of them.
static func is_loss(piece: Dictionary, sampled: Dictionary) -> bool:
	var was: Array = piece.get("sample_key", [])
	var now: Array = sampled.get("key", [])
	if was.size() < 2 or now.size() < 2 or was.slice(-2) != now.slice(-2):
		return false
	var men := func(rows: Array) -> int: return rows.reduce(func(n: int, row: Dictionary) -> int: return n + int(row["count"]), 0)
	return men.call(sampled.get("rows", [])) < men.call(piece.get("groups", []))


static func place(ctx: Map3DContext, piece: Dictionary, anchor: Vector2, _gap: float, selected: bool) -> Rect2:
	var root: Node3D = piece["node"]
	root.global_transform = Transform3D(Basis.IDENTITY, Vector3(anchor.x, ctx.height_at(anchor), anchor.y))
	var repo := ctx.repo
	var ref_piece := Map3DGeometry.distance_for_bar(repo, ctx.meta, repo.bal("map3d_zoom_start_scale"), ctx.view_size.y)
	piece["camp_scale"] = Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), ctx.view_size.y, ref_piece,
		piece["reference_height_m"], piece["reference_size"])
	if piece.has("gap") and not piece.get("candidate_bodies", false):
		piece["close"] = close_of(ctx, piece, float(piece["gap"]))
	var box := Rect2()
	var has_box := false
	var extent := Vector2.ZERO
	var height := 0.0
	var easing := false
	var figure_rects: Array[Rect2] = []  ## each drawn soldier's box: a click on one picks its unit in a scrum (Map3DPicker.figure_at)
	if piece.has("starts"):
		var targets: Array = piece["groups"].map(func(group: Dictionary) -> Dictionary: return _target(ctx, piece, group))
		var heading := WarFront.facing_vector(int(piece["facing_deg"]))
		var paired := lanes(piece["starts"], targets, Vector2(-heading.y, heading.x))
		for i in paired.size():
			piece["groups"][i]["piece"]["at"] = paired[i]
		piece.erase("starts")
	for group: Dictionary in piece["groups"]:
		var child: Dictionary = group["piece"]
		var node: Node3D = child["node"]
		var k := Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), ctx.view_size.y, ref_piece,
			child["reference_height_m"], child["size"])
		var saved := _target(ctx, piece, group)
		var xz: Vector2 = saved["xz"]
		var yaw: float = saved["yaw"]
		if not piece.get("candidate_bodies", false):
			var drawn := _walk(repo, piece, child, xz, yaw, k)
			xz = drawn["xz"]
			yaw = drawn["yaw"]
			easing = easing or bool(child["walking"])
			pace_walk(piece, child, k)
		xz += child.get("knock_offset", Vector2.ZERO)  # a blow's knock-back (Map3DDuelDriver), drawn at once, never walked
		var y := ctx.height_at(xz)
		for offset: Vector2 in Map3DUnits.footprint(child["extent"], yaw, k, int(repo.bal("map3d_unit_seat_ring"))):
			y = maxf(y, ctx.height_at(xz + offset))
		y += float(child["height_m"]) * k * repo.bal("map3d_unit_seat_clear") - repo.bal("map3d_unit_sink_m")
		node.global_transform = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * k), Vector3(xz.x, y, xz.y))
		child["ground"] = node.position
		child["lift"] = y - ctx.height_at(xz)
		Map3DUnitGlow.place(repo, ctx.height_at, child, selected, k)
		var bounds := Rect2(xz, Vector2.ZERO)
		var model_box: AABB = child["bounds_model"]
		for i in 8:
			var point := node.global_transform * model_box.get_endpoint(i)
			bounds = bounds.expand(Vector2(point.x, point.z))
		group["bounds_world"] = [bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y]
		extent.x = maxf(extent.x, maxf(absf(bounds.position.x - anchor.x), absf(bounds.end.x - anchor.x)))
		extent.y = maxf(extent.y, maxf(absf(bounds.position.y - anchor.y), absf(bounds.end.y - anchor.y)))
		height = maxf(height, float(child["height_m"]) * k)
		if ctx.camera != null and not ctx.camera.is_position_behind(node.global_position):
			var child_box := Map3DUnits.screen_box(ctx.camera, node.global_position,
				float(child["height_m"]) * k, float(child["half_w_m"]) * k, ctx.viewport_px_scale())
			for i in 8:
				var point := node.global_transform * model_box.get_endpoint(i)
				if not ctx.camera.is_position_behind(point):
					child_box = child_box.expand(ctx.camera.unproject_position(point) / ctx.viewport_px_scale())
			group["screen_bounds"] = [child_box.position.x, child_box.position.y, child_box.size.x, child_box.size.y]
			figure_rects.append(child_box)
			box = box.merge(child_box) if has_box else child_box
			has_box = true
	var begun: Array = piece["groups"].map(func(group: Dictionary) -> Dictionary: return group["piece"].get("walk", {})) \
		.filter(func(walk: Dictionary) -> bool: return walk.has("need"))
	var walk_s: float = begun.reduce(func(s: float, walk: Dictionary) -> float: return maxf(s, float(walk["need"])), repo.bal("map3d_battle_walk_s"))
	for walk: Dictionary in begun:
		walk["s"] = walk_s  # begun this frame, still on its first step: every walk of the block ends together
		walk.erase("need")
	piece["figure_rects"] = figure_rects
	piece["height_m"] = height
	piece["extent"] = extent
	piece["half_w_m"] = maxf(extent.x, extent.y)
	piece["ground"] = root.position
	piece["easing"] = easing
	Map3DUnits.show_piece(piece, not (piece["groups"] as Array).is_empty())
	return box

## A group's saved point in world XZ and its saved facing as a yaw; a duelling
## figure's step toward its opponent and its turn to face it (Map3DDuelDriver) on top.
static func _target(ctx: Map3DContext, piece: Dictionary, group: Dictionary) -> Dictionary:
	# A v2 sample carries the committed fractional yaw (pack microdegrees); else the saved facing.
	var heading := Vector2.from_angle(deg_to_rad(float(group.yaw_udeg) / BodyMotion.LOCOMOTION_Q)) if group.has("yaw_udeg") \
		else WarFront.facing_vector(int(group.get("facing_deg", piece["facing_deg"])))
	var child: Dictionary = group["piece"]
	return {"xz": stand_xz(ctx, piece, group) + child.get("duel_offset", Vector2.ZERO),
		"yaw": float(child.get("duel_yaw", Map3DUnits.facing_yaw(heading, child["stand_deg"])))}


## A group's saved point in world XZ.
static func saved_xz(ctx: Map3DContext, piece: Dictionary, group: Dictionary) -> Vector2:
	var pack_px := Vector2(group["x_m"], group["y_m"]) / float(ArmySystem.metres_per_pack_px(ctx.repo)) if piece.get("candidate_bodies", false) \
		else ArmySystem.metres_to_pack(ctx.repo, Vector2i(group["x_m"], group["y_m"]))
	return ctx.to_world(pack_px)


## Where a group's figure STANDS, world XZ (owner 2026-11-18: 行军和对峙时兵人的
## 位置不变): its saved point drawn in toward the unit's place (`centre`, the
## layer's) across and along the saved facing by `close`, so neighbours stand
## the ordinary block's pitch apart. View-only; a piece given neither stands
## on its saved points.
static func stand_xz(ctx: Map3DContext, piece: Dictionary, group: Dictionary) -> Vector2:
	var saved := saved_xz(ctx, piece, group)
	if not piece.has("close") or not piece.has("centre"):
		return saved
	var face := WarFront.facing_vector(int(piece["facing_deg"]))
	var across := Vector2(-face.y, face.x)
	var from: Vector2 = saved - piece["centre"]
	return piece["centre"] + across * from.dot(across) * piece["close"].x + face * from.dot(face) * piece["close"].y


## The share of the engine's body pitch at which `piece`'s figures stand, across
## and back: the ordinary block's pitch (Map3DFormation.piece `pitch` x `gap`,
## the layer's formation_gap, at the piece's scale) over the arm's
## unit_footprints.csv pitch_m in world metres; ONE for an arm with no footprint.
static func close_of(ctx: Map3DContext, piece: Dictionary, gap: float) -> Vector2:
	var pitch_m := int(ctx.repo.unit_footprints.get(String(piece.get("footprint", "")), {}).get("pitch_m", 0))
	if pitch_m <= 0 or (piece["groups"] as Array).is_empty() or not piece.has("camp_scale"):
		return Vector2.ONE
	var world := ctx.to_world(ArmySystem.metres_to_pack(ctx.repo, Vector2i(pitch_m, 0))).distance_to(
		ctx.to_world(ArmySystem.metres_to_pack(ctx.repo, Vector2i.ZERO)))
	var pitch: Vector2 = piece["groups"][0]["piece"].get("pitch", Vector2.ZERO)
	return pitch * gap * float(piece["camp_scale"]) / world if world > 0.0 and pitch != Vector2.ZERO else Vector2.ONE


static func evidence(piece: Dictionary) -> Array:
	var out: Array = []
	for group: Dictionary in piece["groups"]:
		var node: Node3D = group["piece"]["node"]
		var at := node.global_position
		var scale := node.global_basis.get_scale()
		out.append({"slot": group["slot"], "count": group["count"], "role": group["role"],
			"node_id": str(node.get_instance_id()), "phase": (group["piece"]["anims"][0] as AnimationPlayer).current_animation_position if not group["piece"]["anims"].is_empty() and not (group["piece"]["anims"][0] as AnimationPlayer).current_animation.is_empty() else 0.0,
			"x_m": group["x_m"], "y_m": group["y_m"], "xz_world": [at.x, at.z],
			"y_world": at.y, "yaw_rad": node.global_rotation.y,
			"scale": [scale.x, scale.y, scale.z], "bounds_world": group.get("bounds_world", []), "screen_bounds": group.get("screen_bounds", [])})
	return out


## Include every ancestor, especially the existing per-figure stature scale.
static func model_bounds(root: Node3D) -> AABB:
	var bounds := AABB()
	var found := false
	for mesh: MeshInstance3D in Map3DUnits.meshes(root):
		if mesh.mesh == null:
			continue
		var transform := Map3DUnitRig._local_to(root, mesh)
		var box := mesh.mesh.get_aabb()
		for i in 8:
			var point := transform * box.get_endpoint(i)
			bounds = bounds.expand(point) if found else AABB(point, Vector3.ZERO)
			found = true
	if not found:
		var extent := Map3DUnits.stand_extent(root)
		bounds = AABB(Vector3(-extent.x, 0, -extent.y), Vector3(extent.x * 2, Map3DUnits.model_size(root).y, extent.y * 2))
	return bounds
