class_name Map3DBattleGroups
extends RefCounted
## Read-only physical groups, admitted through the ordinary player-map sight.

static func _result(mode: String, rows: Array = [], facing := 0, error := "") -> Dictionary:
	return {"mode": mode, "rows": rows, "facing_deg": facing,
		"key": [mode, rows.duplicate(true), facing, error], "error": error}

static func _integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == float(int(value))

static func sample(ctx: Map3DContext, game: Map3DGameView, code: String) -> Dictionary:
	var admitted := false
	for reg: Dictionary in game.regiments():
		if String(reg["regiment_code"]) == code:
			admitted = true
			break
	if not admitted or game.state() == null or code.begins_with(Sighting.GHOST_CODE):
		return _result("fallback")
	var battle := BattleSystem.battle_of(game.state(), code)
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
	var fit := ArmySystem.fit_count(ctx.repo, game.state(), code)
	if total != fit or (version >= 2 and rows.size() != ceili(float(fit) / size)):
		return _result("invalid", [], 0, "groups do not match fit personnel")
	var result := _result("groups", rows, facing)
	result["key"].append_array([version, size])
	return result

## `starts` (starts_of the piece it replaces): where each group's figure walks in from.
static func build(repo: DataRepository, reg: Dictionary, sampled: Dictionary, starts: Array = []) -> Map3DPiece:
	var b := Map3DPieceBuild.new()
	b.node = Node3D.new()
	b.layout = BATTLE
	b.model = Map3DFormation.figure_of(repo, reg)
	b.footprint = MapRegiments.army_piece(repo, reg)
	b.node.top_level = true
	var piece := Map3DPiece.new(b)
	piece.battle = Map3DPiece.Battle.new()
	sync(repo, reg, piece, sampled)
	if not starts.is_empty():
		piece.battle.starts = starts   # paired to the groups at their first placing (Map3DBattleWalk.lanes)
	return piece


## The layout of a battle piece (Map3DPieceBuild.layout).
const BATTLE := "physical_groups"


## Where an ordinary piece's figures stand as drawn, [{xz, yaw}] in figure order; [] for one never seated.
static func starts_of(old: Map3DPiece) -> Array:
	if old == null or old.seat.key.is_empty() or old.in_battle():
		return []
	return old.build.figs.map(func(fig: Node3D) -> Dictionary:
		return {"xz": Vector2(fig.global_position.x, fig.global_position.z), "yaw": fig.global_rotation.y})


## One frame of a walking figure's MARCH at its ground over its stride (Map3DDuelPace.step_rate,
## on the walks' clock), so its feet keep the ground at any length of walk; held back on a late
## lane it stands its guard, arrived its clips play at their own speed. A duellist's driver paces it.
## Its clip and blend are map3d_animation.csv's (`rows`): figure_stepping, figure_halted.
static func pace_walk(rows: Dictionary, piece: Map3DPiece, child: Map3DPiece, k: float) -> void:
	var anim: AnimationPlayer = child.build.anims[0]
	var march := Map3DAnimator.clip_named(anim, "MARCH")
	var fig := child.figure
	if anim.has_meta("duel") or march == "" or piece.clip.action != "MARCH" or not fig.walking:
		if not fig.paced.is_empty() and not anim.has_meta("duel"):
			anim.speed_scale = 1.0
		fig.paced = []
		return
	var at: Dictionary = fig.at
	var clock := piece.battle.clock
	var was: Array = fig.paced if not fig.paced.is_empty() else [at["xz"], clock]
	fig.paced = [at["xz"], clock]
	if clock <= float(was[1]):
		return
	var rate := Map3DDuelPace.step_rate((at["xz"] as Vector2) - (was[0] as Vector2), float(at["yaw"]), clock - float(was[1]),
		k, child.build.clip_s, child.build.stride_m)
	var situation := Map3DSituations.figure(true, rate)
	var row := Map3DAnimator.row_of(rows, situation)
	var clip := Map3DAnimator.clip_named(anim, String(row.get("action", "")))
	if situation == Map3DSituations.FIGURE_HALTED:
		anim.speed_scale = 1.0
		if anim.current_animation == march and clip != "":
			Map3DAnimator.play(anim, clip, float(row["blend_s"]))
		return
	if clip != "" and anim.current_animation != clip:
		Map3DAnimator.play(anim, clip, float(row["blend_s"]))
	anim.speed_scale = rate


## The walks' own clock: true (and `delta` counted) while a figure of `piece` is on its way.
static func tick(piece: Map3DPiece, delta: float) -> bool:
	if piece.battle == null or not piece.battle.easing:
		return false
	piece.battle.clock += delta
	return true


## Where a group's figure is DRAWN now: on its saved point, or walking to it over
## `map3d_battle_walk_s` from where it last stood; a duel's step from where it stands
## (in, to a blow's reach, out or up: `step_facing` / `step_up`) over `paced_s`
## instead, so its MARCH plays at its own cadence (Map3DDuelPace.step_rate).
## View-only; the saved point is never moved.
static func walk_figure(repo: DataRepository, piece: Map3DPiece, child: Map3DPiece, xz: Vector2, yaw: float,
		k := 0.0) -> Dictionary:
	var fig := child.figure
	var steps := fig.steps
	var to := {"xz": xz, "yaw": yaw}
	var at: Dictionary = fig.at if not fig.at.is_empty() else to
	var walk: Dictionary = fig.walk
	var clock := piece.battle.clock
	if walk.get("to", {}) != to:
		walk = {"from": at, "to": to, "t0": clock, "s": repo.bal("map3d_battle_walk_s")}
		if steps.step_facing or steps.step_up:
			walk["s"] = Map3DBattleWalk.paced_s((at["xz"] as Vector2).distance_to(xz), k, child.build.clip_s,
				child.build.stride_m, float(walk["s"]))
			if steps.step_up:  # it turns in place at both ends: a short way still gives those turns their time
				walk["s"] = maxf(float(walk["s"]), repo.bal("map3d_battle_walk_s"))
		else:  # its block's walk-in: `place` gives every walk begun with it the longest one's length
			walk["need"] = Map3DBattleWalk.walk_in_s([(at["xz"] as Vector2).distance_to(xz)], [float(at.get("delay", 0.0))], k,
				child.build.clip_s, child.build.stride_m, 0.0) \
				/ Map3DBattleWalk.walk_share(at, xz, yaw, child.build.stand_deg)  # its turns in place take their share
		fig.walk = walk
	var walk_s := float(walk.get("s", repo.bal("map3d_battle_walk_s")))
	var wait := float(walk["from"].get("delay", 0.0))   # a lane sets off this share of the walk late
	var t := 1.0 if walk_s <= 0.0 or walk["from"]["xz"] == xz and walk["from"]["yaw"] == yaw \
		else ((clock - float(walk["t0"])) / walk_s - wait) / (1.0 - wait)
	fig.at = Map3DBattleWalk.eased(walk["from"]["xz"], walk["from"]["yaw"], xz, yaw, t, child.build.stand_deg,
		steps.step_facing) if t < 1.0 else to
	fig.walking = t < 1.0
	if t >= 1.0:
		steps.step_facing = false  # a later walk to a new saved point turns into its way again
		steps.step_up = false
	return fig.at

## Optional saved slots retain their model and animation player across removal/refresh.
## With `duels` (Map3DDuelDriver; none after a state swap) a LOSS shows each removed
## group as a duellist falling and the removed figure walking up into its row.
static func sync(repo: DataRepository, reg: Dictionary, piece: Map3DPiece, sampled: Dictionary, duels: Map3DDuelDriver = null) -> void:
	var battle := piece.battle
	var previous: Dictionary = {}  # slot -> its figure
	for group: Map3DPiece.Group in battle.groups:
		previous[group.slot] = group.figure
	if duels != null and Map3DFall.is_loss(piece, sampled):
		var slots: Array = sampled["rows"].map(func(row: Dictionary) -> int: return int(row["slot"]))
		var removed: Array = previous.keys().filter(func(slot: int) -> bool: return not slot in slots)
		removed.sort()
		var code := String(reg["regiment_code"])
		var art: Dictionary = repo.army_art.get(piece.build.model, {})
		var kept: Array = slots.filter(func(slot: int) -> bool: return previous.has(slot))
		var plan: Array = duels.plan_falls(code, removed, kept) if not removed.is_empty() else []
		# A figure stands for a whole group, so a removed one is rare: every
		# map3d_fall_men men lost owes a fall (extra_falls), the rest shown on a
		# duellist whose row a rear figure walks up to fill (its row built anew).
		var used: Array = removed.duplicate()
		for row: Dictionary in plan: used.append(int(row["faller"]))
		var paired: Array = duels.paired_slots(code)
		for i: int in Map3DFall.extra_falls(piece, sampled, removed.size(), int(repo.bal("map3d_fall_men")),
				Map3DClipChain.of_column(art, "duel").has("DEATH")):
			var row := Map3DFall.rear_fall(code, kept.filter(func(slot: int) -> bool: return not slot in used), paired, battle.falls)
			if row.is_empty():
				break
			battle.falls += 1
			plan.append(row)
			used.append_array([row["removed"], row["faller"]])
		for body: Map3DPiece in Map3DFall.fall_swap(previous, plan):
			duels.fall(body, art, Map3DDuelDriver.tune_of(repo))
	var groups: Array[Map3DPiece.Group] = []
	var anims: Array = []
	for row: Dictionary in sampled["rows"]:
		var child: Map3DPiece = previous.get(row["slot"])
		if child == null:
			child = figure_of(repo, reg)
			if child == null:
				continue
			child.build.node.name = "Group%d" % int(row["slot"])
			piece.build.node.add_child(child.build.node)
			child.build.node.top_level = true
			if not piece.clip.action.is_empty():
				Map3DAnimator.act(child.build.anims, piece.clip.action, 0.0, String(reg["regiment_code"]) + ":" + str(row["slot"]))
		previous.erase(row["slot"])
		var group := Map3DPiece.Group.new()
		group.slot = int(row["slot"])
		group.count = int(row["count"])
		group.role = String(row["role"])
		group.x_m = int(row["x_m"])
		group.y_m = int(row["y_m"])
		group.figure = child
		groups.append(group)
		anims.append_array(child.build.anims)
	for child: Map3DPiece in previous.values():
		child.build.node.queue_free()
	if battle.reference_height_m <= 0.0:
		var ref_piece: Map3DPiece = groups[0].figure if not groups.is_empty() else figure_of(repo, reg)
		if ref_piece != null:
			battle.reference_height_m = ref_piece.build.reference_height_m
			battle.reference_size = ref_piece.build.size
			piece.build.chains = ref_piece.build.chains.duplicate(true)
			if groups.is_empty():
				ref_piece.build.node.free()
	battle.groups = groups
	piece.build.anims = anims
	piece.build.figures = groups.size()
	battle.facing_deg = int(sampled.get("facing_deg", 0))
	battle.sample_key = sampled["key"].duplicate(true) if sampled.has("key") else []


## Hands `piece` the block's spacing (`gap`, `stand_xz`) and the point its groups are laid
## out around (`centre`), each time the layer places it.
static func stand_on(piece: Map3DPiece, gap: float, centre: Vector2) -> void:
	piece.battle.gap = gap
	piece.battle.centre = centre


## Hands `piece` its line's offset back from where it stands (`line_back`,
## Map3DDuelScrum.line_back), where the battlefield is drawn from.
static func line_at(piece: Map3DPiece, back: Vector2) -> void:
	piece.battle.line_back = back


## Starts `child`'s walk to where it is drawn now: it sets off when its piece is next placed
## (`walk_figure`). The duel asks for it when a figure steps in, out or to a blow's reach.
static func walk_off(child: Map3DPiece) -> void:
	child.figure.walking = true


## Ends `child`'s walk where it is (a rallied man leaving his piece).
static func halt(child: Map3DPiece) -> void:
	child.figure.walking = false


## One group's figure, built alone and measured by its meshes' box (`model_bounds`): its
## `height_m` and `extent` are the box's, its model's own height kept as `reference_height_m`.
static func figure_of(repo: DataRepository, reg: Dictionary) -> Map3DPiece:
	var child := Map3DFormation.of_regiment(repo, reg, {"figures": 1, "slots": [Vector2.ZERO]}, 1.0)
	if child == null:
		return null
	var b := child.build
	b.reference_height_m = b.height_m
	var bounds := model_bounds(b.node)
	b.bounds_model = bounds
	b.height_m = bounds.size.y
	b.extent = Vector2(maxf(absf(bounds.position.x), absf(bounds.end.x)), maxf(absf(bounds.position.z), absf(bounds.end.z)))
	b.half_w_m = maxf(b.extent.x, b.extent.y)
	child.figure = Map3DPiece.Figure.new()
	return child


## Stands every figure of `piece` where it is drawn now. A figure that has not moved keeps its
## seat: only a step, a turn or a resize samples the ground again. Its boxes on
## screen are `boxes`' own, cut when they are asked for.
static func place(ctx: Map3DContext, cam: Map3DCameraView, piece: Map3DPiece, anchor: Vector2, _gap: float, selected: bool) -> void:
	var battle := piece.battle
	var root := piece.build.node
	root.global_transform = Transform3D(Basis.IDENTITY, Vector3(anchor.x, ctx.height_at(anchor), anchor.y))
	var repo := ctx.repo
	var ref_piece := Map3DGeometry.distance_for_bar(repo, ctx.meta, repo.bal("map3d_zoom_start_scale"), cam.view_size.y)
	Map3DUnitWalk.size_seat(piece, Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), cam.view_size.y, ref_piece,
		battle.reference_height_m, battle.reference_size))
	if battle.gap > 0.0:
		battle.close = close_of(ctx, piece, battle.gap)
		battle.has_close = true
	var extent := Vector2.ZERO
	var height := 0.0
	var easing := false
	if not battle.starts.is_empty():
		var targets: Array = battle.groups.map(func(group: Map3DPiece.Group) -> Dictionary: return _target(ctx, piece, group))
		var heading := WarFront.facing_vector(battle.facing_deg)
		var paired := Map3DBattleWalk.lanes(battle.starts, targets, Vector2(-heading.y, heading.x))
		for i in paired.size():
			battle.groups[i].figure.figure.at = paired[i]
		battle.starts = []
	for group: Map3DPiece.Group in battle.groups:
		var child := group.figure
		var fig := child.figure
		var node := child.build.node
		var k := Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), cam.view_size.y, ref_piece,
			child.build.reference_height_m, child.build.size)
		var saved := _target(ctx, piece, group)
		var xz: Vector2 = saved["xz"]
		var yaw: float = saved["yaw"]
		var drawn := walk_figure(repo, piece, child, xz, yaw, k)
		xz = drawn["xz"]
		yaw = drawn["yaw"]
		easing = easing or fig.walking
		Map3DUnitTurn.step_figure(repo, piece, child)  # its turn in place is stepped
		pace_walk(repo.map3d_animation, piece, child, k)
		var stand := [xz, yaw, k]
		if fig.stand_key != stand or group.bounds_world.is_empty():
			fig.stand_key = stand
			# seated as a marching piece is (Map3DUnitRig.seat): tilted with its own ground, never
			# raised to the highest point under its footprint
			var sit := Map3DUnits.seat_at(repo, ctx.height_at, xz, child.build.extent, yaw, k)
			var y := float(sit["y"]) + child.build.height_m * k * repo.bal("map3d_unit_seat_clear") - repo.bal("map3d_unit_sink_m")
			node.global_transform = Transform3D(seat_basis(sit["normal"], yaw).scaled(Vector3.ONE * k), Vector3(xz.x, y, xz.y))
			Map3DUnitRig.planted(child, node.position, y - ctx.height_at(xz))
			var round_it := Rect2(xz, Vector2.ZERO)
			for i in 8:
				var point: Vector3 = node.global_transform * child.build.bounds_model.get_endpoint(i)
				round_it = round_it.expand(Vector2(point.x, point.z))
			group.bounds_world = [round_it.position.x, round_it.position.y, round_it.size.x, round_it.size.y]
		Map3DUnitGlow.place(repo, ctx.height_at, child, selected, k)
		var b: Array = group.bounds_world
		var bounds := Rect2(b[0], b[1], b[2], b[3])
		extent.x = maxf(extent.x, maxf(absf(bounds.position.x - anchor.x), absf(bounds.end.x - anchor.x)))
		extent.y = maxf(extent.y, maxf(absf(bounds.position.y - anchor.y), absf(bounds.end.y - anchor.y)))
		height = maxf(height, child.build.height_m * k)
	var begun: Array = battle.groups.map(func(group: Map3DPiece.Group) -> Dictionary: return group.figure.figure.walk) \
		.filter(func(walk: Dictionary) -> bool: return walk.has("need"))
	var walk_s: float = begun.reduce(func(s: float, walk: Dictionary) -> float: return maxf(s, float(walk["need"])), repo.bal("map3d_battle_walk_s"))
	for walk: Dictionary in begun:
		walk["s"] = walk_s  # begun this frame, still on its first step: every walk of the block ends together
		walk.erase("need")
	battle.height_m = height
	battle.extent = extent
	battle.half_w_m = maxf(extent.x, extent.y)
	Map3DUnitRig.planted(piece, root.position, piece.seat.lift)
	battle.easing = easing
	Map3DUnits.show_piece(piece, not battle.groups.is_empty())


## The box `piece` covers on screen, design px (no area: none of it before the camera), and
## its `figure_rects`, each drawn soldier's own: a click on one picks its unit in a scrum
## (Map3DPicker.figure_at). Read off where `place` stood the figures.
static func boxes(ctx: Map3DContext, cam: Map3DCameraView, piece: Map3DPiece) -> Rect2:
	var box := Rect2()
	var figure_rects: Array[Rect2] = []
	var px := cam.viewport_px_scale()
	for group: Map3DPiece.Group in piece.battle.groups:
		var child := group.figure
		var node := child.build.node
		if cam.camera == null or cam.camera.is_position_behind(node.global_position):
			continue
		var at := node.global_transform
		var k := at.basis.get_scale().x
		var child_box := Map3DUnits.screen_box(cam.camera, at.origin, child.build.height_m * k, child.build.half_w_m * k, px)
		for i in 8:
			var point: Vector3 = at * child.build.bounds_model.get_endpoint(i)
			if not cam.camera.is_position_behind(point):
				child_box = child_box.expand(cam.camera.unproject_position(point) / px)
		group.screen_bounds = [child_box.position.x, child_box.position.y, child_box.size.x, child_box.size.y]
		box = child_box if figure_rects.is_empty() else box.merge(child_box)
		figure_rects.append(child_box)
	piece.battle.figure_rects = figure_rects
	return box


## A figure's turn `yaw` tilted so its up is `normal`, as Euler YXZ: its global_rotation.y
## stays `yaw` exactly (starts_of, evidence read it back as its facing).
static func seat_basis(normal: Vector3, yaw: float) -> Basis:
	var n := Basis(Vector3.UP, yaw).inverse() * normal.normalized()  # the up in its turned frame
	return Basis.from_euler(Vector3(atan2(n.z, n.y), yaw, asin(clampf(-n.x, -1.0, 1.0))))


## A group's saved point in world XZ and its saved facing as a yaw; a duelling
## figure's step toward its opponent, its step on to its turn's blow's reach and its
## turn to face it (Map3DDuelDriver) on top: all walked to, never drawn at once.
static func _target(ctx: Map3DContext, piece: Map3DPiece, group: Map3DPiece.Group) -> Dictionary:
	var heading := WarFront.facing_vector(piece.battle.facing_deg)
	var child := group.figure
	var steps := child.figure.steps
	return {"xz": stand_xz(ctx, piece, group) + steps.offset + steps.reach_offset,
		"yaw": steps.yaw if not is_nan(steps.yaw) else Map3DUnits.facing_yaw(heading, child.build.stand_deg)}


## A group's saved point in world XZ.
static func saved_xz(ctx: Map3DContext, group: Map3DPiece.Group) -> Vector2:
	var pack_px := ArmyRoute.metres_to_pack(ctx.repo, Vector2i(group.x_m, group.y_m))
	return ctx.to_world(pack_px)


## Where a group's figure STANDS, world XZ: its saved point drawn in toward
## the unit's place (`centre`, the layer's) across and along the saved facing
## by `close`, so neighbours stand the ordinary block's pitch apart.
## View-only; a piece given neither stands on its saved points.
static func stand_xz(ctx: Map3DContext, piece: Map3DPiece, group: Map3DPiece.Group) -> Vector2:
	var saved := saved_xz(ctx, group)
	var battle := piece.battle
	if not battle.has_close or battle.gap <= 0.0:
		return saved
	var face := WarFront.facing_vector(battle.facing_deg)
	var across := Vector2(-face.y, face.x)
	var from: Vector2 = saved - battle.centre
	return battle.centre + across * from.dot(across) * battle.close.x + face * from.dot(face) * battle.close.y


## The share of the kernel's body pitch at which `piece`'s figures stand, across
## and back: the ordinary block's pitch (Map3DFormation.piece `pitch` x `gap`,
## the layer's formation_gap, at the piece's scale) over the arm's
## unit_footprints.csv pitch_m in world metres; ONE for an arm with no footprint.
static func close_of(ctx: Map3DContext, piece: Map3DPiece, gap: float) -> Vector2:
	var pitch_m := int(ctx.repo.unit_footprints.get(piece.build.footprint, {}).get("pitch_m", 0))
	if pitch_m <= 0 or piece.battle.groups.is_empty() or piece.seat.camp_scale <= 0.0:
		return Vector2.ONE
	var world := ctx.to_world(ArmyRoute.metres_to_pack(ctx.repo, Vector2i(pitch_m, 0))).distance_to(
		ctx.to_world(ArmyRoute.metres_to_pack(ctx.repo, Vector2i.ZERO)))
	var pitch: Vector2 = piece.battle.groups[0].figure.build.pitch
	return pitch * gap * piece.seat.camp_scale / world if world > 0.0 and pitch != Vector2.ZERO else Vector2.ONE


static func evidence(piece: Map3DPiece) -> Array:
	var out: Array = []
	for group: Map3DPiece.Group in piece.battle.groups:
		var node := group.figure.build.node
		var anims := group.figure.build.anims
		var at := node.global_position
		var scale := node.global_basis.get_scale()
		out.append({"slot": group.slot, "count": group.count, "role": group.role,
			"node_id": str(node.get_instance_id()), "phase": (anims[0] as AnimationPlayer).current_animation_position if not anims.is_empty() and not (anims[0] as AnimationPlayer).current_animation.is_empty() else 0.0,
			"x_m": group.x_m, "y_m": group.y_m, "xz_world": [at.x, at.z],
			"y_world": at.y, "yaw_rad": node.global_rotation.y,
			"scale": [scale.x, scale.y, scale.z], "bounds_world": group.bounds_world, "screen_bounds": group.screen_bounds})
	return out


## Include every ancestor, especially the existing per-figure stature scale.
static func model_bounds(root: Node3D) -> AABB:
	var bounds := AABB()
	var found := false
	for mesh: MeshInstance3D in Map3DUnits.meshes(root):
		if mesh.mesh == null:
			continue
		var transform := Map3DUnitRig.local_to(root, mesh)
		var box := mesh.mesh.get_aabb()
		for i in 8:
			var point := transform * box.get_endpoint(i)
			bounds = bounds.expand(point) if found else AABB(point, Vector3.ZERO)
			found = true
	if not found:
		var extent := Map3DUnits.stand_extent(root)
		bounds = AABB(Vector3(-extent.x, 0, -extent.y), Vector3(extent.x * 2, Map3DUnits.model_size(root).y, extent.y * 2))
	return bounds
