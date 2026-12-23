class_name Map3DBattleGroups
extends RefCounted
## A battle's units as the map draws them: each a compact block of figures (Map3DBlock) in the cell
## the kernel holds for it, admitted through the ordinary player-map sight.

## How a unit's figures stand today: `{mode, rows, facing_deg, lay_deg, closed, tactic, key}`. `mode` is
## "groups" for a unit in a battle, "fallback" for any other and for one that left its battle's lines
## (`_left`); a row is one figure, `{slot, count, role, x_m, y_m}`, the last two its unit's point.
## `facing_deg` is the way the figures look, `lay_deg` the way the block's front lies: a unit that
## turns to leave keeps its files and ranks and turns about in them.
## `closed`: the lines have met (a storm forms none), so its front stands at a weapon's length.
## `battle` is the battle's id, -1 outside one. `tactic`: the one it is drawn in (tactic_of).
static func sample(ctx: Map3DContext, game: Map3DGameView, code: String) -> Dictionary:
	var state := game.state()
	if state == null or code.begins_with(Sighting.GHOST_CODE):
		return _result("fallback")
	var battle := BattleSystem.battle_of(state, code)
	if battle.is_empty() or _left(ctx, game, battle, code) or not game.regiments().any(
			func(reg: Dictionary) -> bool: return String(reg["regiment_code"]) == code):
		return _result("fallback")
	var facing := BattleDeployment.facing(ctx.repo, state, battle, code)
	var lay := facing
	if battle.has("deployment_axis_deg"):
		var axis := BattleDeployment.axis_of(battle)
		lay = WarFront.facing_deg(-axis if code in battle["att"] else axis)
	var tactic := tactic_of(game, battle, code)
	return _result("groups", _block(ctx.repo, state, battle, code, tactic), facing, lay,
		battle.has("joined_day") or not BattleDeployment.standoff_on(ctx.repo, battle), int(battle.get("id", -1)), tactic)


## The tactic `code` is drawn in: one the player is weighing for it (`Map3DGameView.weighed`), else its
## own. A foe's shows only once the lines have closed: until then he stands in the plain block.
static func tactic_of(game: Map3DGameView, battle: Dictionary, code: String) -> String:
	if game.fogged(code) and not battle.has("joined_day"):
		return ""
	return String(game.weighed.get(code, BattleTacticUse.of(battle, code)))


## Whether `code` is on its way out of `battle`, which lists it still: it has given up its cell and
## nobody strikes it today. It is drawn as any unit on its road, or in the town it has reached.
static func _left(ctx: Map3DContext, game: Map3DGameView, battle: Dictionary, code: String) -> bool:
	return BattleLines.cell_of(battle, code).is_empty() and BattleEngagement.leaving(game.state(), battle, code) \
		and not fights(ctx, game, battle).any(func(fight: Dictionary) -> bool:
			return BattleSystem.SIDES.any(func(side: String) -> bool: return code in BattlePairs.fighters(fight, side)))


## The fights of `battle` today (BattleEngagement.pairs), worked out once a revision.
static func fights(ctx: Map3DContext, game: Map3DGameView, battle: Dictionary) -> Array[Dictionary]:
	return game.per_revision(StringName("battle_fights|%d" % int(battle.get("id", 0))),  # a hand-built battle may carry none
		func() -> Array[Dictionary]: return BattleEngagement.pairs(ctx.repo, game.state(), battle))


static func _result(mode: String, rows: Array = [], facing := 0, lay := 0, closed := false, battle := -1, tactic := "") -> Dictionary:
	return {"mode": mode, "rows": rows, "facing_deg": facing, "lay_deg": lay, "closed": closed, "battle": battle, "tactic": tactic,
		"key": [mode, rows.duplicate(true), facing, lay, closed, tactic]}


## The figures of `code`: a full block for the men it brought to the battle, thinned from the back
## as it loses them (Map3DBlock.figures), its men shared out among them; both as the crown knows
## them (KnownStrength), so the block tells no more than the unit's bar.
static func _block(repo: DataRepository, state: GameState, battle: Dictionary, code: String, tactic: String) -> Array:
	var known := KnownStrength.of(repo, state, battle, code)
	var men := known.men
	var figures := Map3DBlock.figures(repo, men, known.brought)
	var at := Units.at_m(repo, state, code)
	var rows: Array = []
	for slot in figures:
		@warning_ignore("integer_division")
		var count := men * (slot + 1) / figures - men * slot / figures
		rows.append({"slot": slot, "count": count, "role": "front" if Map3DBlock.place_of(repo, tactic, slot).rank == 0 else "reserve",
			"x_m": at.x, "y_m": at.y})
	return rows


## `starts` (starts_of the piece it replaces): where each group's figure walks in from; one alone
## breaks up into the block (_broken_up).
static func build(repo: DataRepository, reg: Dictionary, sampled: Dictionary,
		starts: Array[Map3DPiece.Stand] = []) -> Map3DPiece:
	var b := Map3DPieceBuild.new()
	b.node = Node3D.new()
	b.model = Map3DFormation.figure_of(repo, reg)
	b.footprint = MapRegiments.army_piece(repo, reg)
	b.node.top_level = true
	var piece := Map3DPiece.new(b)
	piece.battle = Map3DPiece.Battle.new()
	sync(repo, reg, piece, sampled)
	if not starts.is_empty():
		piece.battle.starts = starts   # paired to the groups at their first placing (Map3DBattleWalk.lanes)
	return piece


## Where an ordinary piece's figures stand as drawn, in figure order; [] for one never seated.
static func starts_of(old: Map3DPiece) -> Array[Map3DPiece.Stand]:
	var starts: Array[Map3DPiece.Stand] = []
	if old != null and not old.seat.key.is_empty() and not old.in_battle():
		starts.assign(old.build.figs.map(Map3DPiece.Stand.of))
	return starts


## One frame of a walking figure's MARCH at its ground over its stride (Map3DDuelPace.step_rate,
## on the walks' clock), so its feet keep the ground at any length of walk; held back on a late
## lane it stands its guard, arrived its clips play at their own speed. A man stepping up into a
## fallen man's place walks alone: he takes his piece's own action again when he stands (`key`).
## Its clip and blend are map3d_animation.csv's (`rows`): figure_stepping, figure_halted.
static func pace_walk(rows: Dictionary, piece: Map3DPiece, child: Map3DPiece, k: float, key := "") -> void:
	var anim: AnimationPlayer = child.build.anims[0]
	var march := Map3DAnimator.clip_named(anim, "MARCH")
	var fig := child.figure
	if anim.has_meta("duel") or march == "" or not fig.walking or (piece.clip.action != "MARCH" and not fig.step_up):
		if not fig.paced.is_empty() and not anim.has_meta("duel"):
			anim.speed_scale = 1.0
			if anim.current_animation == march and piece.clip.action != "MARCH":
				Map3DAnimator.act([anim], piece.clip.action, float(Map3DAnimator.row_of(rows, Map3DSituations.FIGURE_HALTED).get("blend_s", 0.0)), key)
		fig.paced = []
		return
	var at := fig.at
	var clock := piece.battle.clock
	var was: Array = fig.paced if not fig.paced.is_empty() else [at.xz, clock]
	fig.paced = [at.xz, clock]
	if clock <= float(was[1]):
		return
	var rate := Map3DDuelPace.step_rate(at.xz - (was[0] as Vector2), at.yaw, clock - float(was[1]),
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


## The walks' own clock: true (and `delta` counted) while a figure of `piece` is on its way, or is to be.
static func tick(piece: Map3DPiece, delta: float) -> bool:
	if piece.battle == null or not piece.battle.easing:
		return false
	piece.battle.clock += delta
	return true


## `piece`'s men have a new place or a new way to face: a block that stands is placed again from the next frame.
static func rouse(piece: Map3DPiece) -> void:
	piece.battle.easing = true


## Where a group's figure is DRAWN now: in its place, or walking to it over
## `map3d_battle_walk_s` from where it last stood. A man stepping up walks at his own cadence.
## View-only; the kernel's point is never moved.
static func walk_figure(repo: DataRepository, piece: Map3DPiece, child: Map3DPiece, xz: Vector2, yaw: float,
		k := 0.0) -> Map3DPiece.Stand:
	var fig := child.figure
	var walk := fig.walk
	var clock := piece.battle.clock
	if walk == null or walk.to.xz != xz or walk.to.yaw != yaw:
		var to := Map3DPiece.Stand.new(xz, yaw)
		var at := fig.at if fig.at != null else to
		walk = Map3DPiece.Walk.new(at, to, clock, repo.bal("map3d_battle_walk_s"))
		if piece.battle.hurried:  # out of the way of horse, or back when they are by
			walk.s = repo.bal("map3d_ride_gives_way_s")
		elif fig.step_up:  # it turns in place at both ends: a short way still gives those turns their time
			walk.s = maxf(repo.bal("map3d_battle_walk_s"),
				Map3DBattleWalk.paced_s(at.xz.distance_to(xz), k, child.build.clip_s, child.build.stride_m, walk.s))
		else:  # its block's walk: `place` gives every walk begun with it the longest one's length
			walk.need = Map3DBattleWalk.walk_in_s([at.xz.distance_to(xz)], [at.delay], k,
				child.build.clip_s, child.build.stride_m, 0.0) \
				/ Map3DBattleWalk.walk_share(at, xz, yaw, child.build.stand_deg)  # its turns in place take their share
		fig.walk = walk
	var from := walk.from  # a lane sets off its `delay`, a share of the walk, late
	var t := 1.0 if walk.s <= 0.0 or from.xz == xz and from.yaw == yaw \
		else ((clock - walk.t0) / walk.s - from.delay) / (1.0 - from.delay)
	fig.at = Map3DBattleWalk.eased(from.xz, from.yaw, xz, yaw, t, child.build.stand_deg) if t < 1.0 else walk.to
	fig.walking = t < 1.0
	return fig.at


## Where the men of a piece of one figure start from, per target: the figure breaks up into the whole
## block, the front rank's middle where it stood and the others behind, and the block walks to its
## place as one: no man starts inside another, nor in the block of a foe the piece stood clear of.
static func _broken_up(piece: Map3DPiece.Stand, targets: PackedVector2Array, abreast: int) -> Array[Map3DPiece.Stand]:
	var front := targets.slice(0, abreast)
	var middle := Vector2.ZERO
	for target in front:
		middle += target / front.size()
	var out: Array[Map3DPiece.Stand] = []
	for target in targets:
		out.append(Map3DPiece.Stand.new(piece.xz + target - middle, piece.yaw))
	return out


## The blocks that form up at one refresh for the same battle step off at one moment, when the last of
## them has turned into its way, and keep the pace of their slowest arm: two lines that will stand
## apart never pass through each other, though one of them walks back from the foe.
static func set_off_together(state: GameState, pieces: Dictionary) -> void:
	if state == null:
		return
	for battle: Dictionary in state.battles:
		var blocks: Array[Map3DPiece] = []
		for code: String in battle["att"] + battle["def"]:
			var piece: Map3DPiece = pieces.get(code)
			if piece != null and piece.in_battle() and piece.battle.forming:
				piece.battle.forming = false
				blocks.append(piece)
		var slowest := INF
		for piece in blocks:
			slowest = minf(slowest, _pace(piece))
		var turned := 0.0  # seconds until the last of them has turned into its way
		for piece in blocks:
			for group in piece.battle.groups:
				var walk := group.figure.figure.walk
				var share := Map3DBattleWalk.walk_share(walk.from, walk.to.xz, walk.to.yaw, group.figure.build.stand_deg)
				walk.s = maxf(walk.s, walk.from.xz.distance_to(walk.to.xz) / slowest / share if slowest > 0.0 else 0.0)
			turned = maxf(turned, _turning_s(piece))
		for piece in blocks:
			var wait := turned - _turning_s(piece)
			for group in piece.battle.groups:
				var walk := group.figure.figure.walk
				walk.s += wait
				walk.from.delay = wait / walk.s if walk.s > 0.0 else 0.0


## The ground `piece`'s men cover a second at their MARCH's own pace, world metres.
static func _pace(piece: Map3DPiece) -> float:
	var figure := piece.battle.groups[0].figure.build if not piece.battle.groups.is_empty() else null
	return figure.stride_m * figure.node.scale.x / figure.clip_s if figure != null and figure.clip_s > 0.0 else 0.0


## The seconds `piece`'s men, who all go the same way, turn in place before they step off.
static func _turning_s(piece: Map3DPiece) -> float:
	if piece.battle.groups.is_empty():
		return 0.0
	var child := piece.battle.groups[0].figure
	var walk := child.figure.walk
	if walk.from.xz.is_equal_approx(walk.to.xz):
		return 0.0
	return walk.s * Map3DBattleWalk.turn_share(walk.from.yaw, Map3DUnits.facing_yaw(walk.to.xz - walk.from.xz, child.build.stand_deg))


## Nobody of a block on the march waits for the man who fell ahead of him: the men stepping up set
## off from where they are and stand in their places when the block stands.
static func _take_along(battle: Map3DPiece.Battle) -> void:
	for group in battle.groups:
		var fig := group.figure.figure
		if fig.step_up:
			fig.step_up = false
			fig.walk = Map3DPiece.Walk.new(fig.at, fig.walk.to, battle.clock, battle.ends - battle.clock)


## Slots retain their model and animation player across removal/refresh. With `duels`
## (Map3DDuelDriver; none after a state swap) a LOSS is shown: the front man of a lost figure's
## file falls and the men behind him step up (Map3DFall.step_up).
static func sync(repo: DataRepository, reg: Dictionary, piece: Map3DPiece, sampled: Dictionary, duels: Map3DDuelDriver = null) -> void:
	var battle := piece.battle
	var previous: Dictionary = {}  # slot -> its figure
	for group: Map3DPiece.Group in battle.groups:
		previous[group.slot] = group.figure
	if duels != null and Map3DFall.is_loss(piece, sampled):
		var files := PackedInt32Array(range(Map3DBlock.full(repo)).map(
			func(slot: int) -> int: return Map3DBlock.place_of(repo, battle.tactic, slot).file))
		duels.lose(Map3DFall.step_up(previous, sampled["rows"].size(), files),
			repo.army_art.get(piece.build.model, {}), Map3DDuelDriver.tune_of(repo), battle.id)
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
		group.place = Map3DBlock.place_of(repo, String(sampled.get("tactic", "")), group.slot)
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
	battle.id = int(sampled.get("battle", -1))
	piece.build.anims = anims
	piece.build.figures = groups.size()
	battle.facing_deg = int(sampled.get("facing_deg", 0))
	battle.lay_deg = int(sampled.get("lay_deg", battle.facing_deg))
	battle.closed = bool(sampled.get("closed", true))
	battle.tactic = String(sampled.get("tactic", ""))
	battle.sample_key = sampled["key"].duplicate(true) if sampled.has("key") else []


## Hands `piece` its unit's place, world XZ, which its block is laid out round, each time the layer
## places it. A block that moves takes the men stepping up in it along: they walk to their places
## with the others, not at their own time.
static func stand_on(piece: Map3DPiece, centre: Vector2) -> void:
	if not piece.battle.centre.is_equal_approx(centre):
		for group in piece.battle.groups:
			group.figure.figure.step_up = false
	piece.battle.centre = centre


## How far, world metres, `piece`'s block must stand back so that it is clear of the block `ahead`
## of it in its file: a deep one (horse, and the commander behind them) reaches over its own cell.
static func set_back(ctx: Map3DContext, cam: Map3DCameraView, piece: Map3DPiece, ahead: Map3DPiece) -> float:
	if ahead == null or not ahead.in_battle() or ahead.battle.groups.is_empty() or piece.battle.groups.is_empty():
		return 0.0
	var figure := piece.battle.groups[0].figure.build
	var nose := shape_of(ctx, cam, piece).front - figure.bounds_model.position.z * scale_of(ctx, cam, figure.reference_height_m, figure.size)
	return maxf(0.0, shape_of(ctx, cam, ahead).back + nose - lane_m(ctx))


## From one cell's centre to the next one's, world metres.
static func lane_m(ctx: Map3DContext) -> float:
	return ctx.to_world(ArmyRoute.metres_to_pack(ctx.repo, Vector2i(BattleCells.pitch_m(ctx.repo), 0))).distance_to(
		ctx.to_world(ArmyRoute.metres_to_pack(ctx.repo, Vector2i.ZERO)))


## The shape of `piece`'s block at the scale its figures are drawn at, with room for its commander,
## in the tactic it stands in, or in `tactic`.
static func shape_of(ctx: Map3DContext, cam: Map3DCameraView, piece: Map3DPiece, tactic := "") -> Map3DBlock.Shape:
	var figure := piece.battle.groups[0].figure.build
	var rider := Map3DCommanderRider.of_piece(piece)
	return Map3DBlock.shape_of(ctx.repo, figure, ctx.repo.army_art.get(piece.build.model, {}),
		scale_of(ctx, cam, figure.reference_height_m, figure.size), lane_m(ctx), rider.room_m() if rider != null else 0.0,
		piece.battle.closed, tactic if tactic != "" else piece.battle.tactic)


## The scale a battle figure of `height_m` and `size` is drawn at.
static func scale_of(ctx: Map3DContext, cam: Map3DCameraView, height_m: float, size: float) -> float:
	var repo := ctx.repo
	return Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), cam.view_size.y,
		Map3DGeometry.distance_for_bar(repo, ctx.meta, repo.bal("map3d_zoom_start_scale"), cam.view_size.y), height_m, size)


## Ends `child`'s walk where it is (a rallied man leaving his piece).
static func halt(child: Map3DPiece) -> void:
	child.figure.walking = false


## One group's figure, built alone and measured by its meshes' box (`model_bounds`): its
## `height_m` and `extent` are the box's, its model's own height kept as `reference_height_m`.
static func figure_of(repo: DataRepository, reg: Dictionary) -> Map3DPiece:
	var child := Map3DFormation.of_regiment(repo, reg, 1, 1.0)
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
static func place(ctx: Map3DContext, cam: Map3DCameraView, piece: Map3DPiece, anchor: Vector2, selected: bool) -> void:
	var battle := piece.battle
	var root := piece.build.node
	root.global_transform = Transform3D(Basis.IDENTITY, Vector3(anchor.x, ctx.height_at(anchor), anchor.y))
	var repo := ctx.repo
	Map3DUnitWalk.size_seat(piece, scale_of(ctx, cam, battle.reference_height_m, battle.reference_size))
	battle.shape = shape_of(ctx, cam, piece) if not battle.groups.is_empty() else null
	var extent := Vector2.ZERO
	var height := 0.0
	var easing := false
	var marching := false
	if not battle.starts.is_empty():
		var targets := PackedVector2Array(battle.groups.map(
			func(group: Map3DPiece.Group) -> Vector2: return stand_xz(ctx, piece, group)))
		var heading := WarFront.facing_vector(battle.lay_deg)
		var paired := _broken_up(battle.starts[0], targets, battle.groups.filter(
			func(group: Map3DPiece.Group) -> bool: return group.role == "front").size()) if battle.starts.size() == 1 \
			else Map3DBattleWalk.lanes(battle.starts, targets, Vector2(-heading.y, heading.x))
		for i in paired.size():
			battle.groups[i].figure.figure.at = paired[i]
		battle.forming = battle.starts.size() == 1
		battle.starts = []
	for group: Map3DPiece.Group in battle.groups:
		var child := group.figure
		var fig := child.figure
		if fig.rider != null:
			continue  # he is out on his unit's ride (ride_on), and his place waits
		var node := child.build.node
		var k := scale_of(ctx, cam, child.build.reference_height_m, child.build.size)
		var drawn := walk_figure(repo, piece, child, stand_xz(ctx, piece, group), target_yaw(piece, group), k)
		var xz := drawn.xz
		var yaw := drawn.yaw
		easing = easing or fig.walking
		marching = marching or (fig.walking and not fig.step_up)
		Map3DUnitTurn.step_figure(repo, piece, child)  # its turn in place is stepped
		pace_walk(repo.map3d_animation, piece, child, k, "%s:%d" % [root.name, group.slot])
		if not fig.walking:
			fig.step_up = false
		var stand := [xz, yaw, k]
		if fig.stand_key != stand or group.bounds_world.is_empty():
			fig.stand_key = stand
			if piece.battle.hurried and fig.walking and not group.bounds_world.is_empty():
				__seat_moving(ctx, child, k, group.slot, false)  # its box is taken again where it stands
				continue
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
	var begun: Array = battle.groups.map(func(group: Map3DPiece.Group) -> Map3DPiece.Walk: return group.figure.figure.walk) \
		.filter(func(walk: Map3DPiece.Walk) -> bool: return walk != null and not is_nan(walk.need))
	var walk_s: float = begun.reduce(func(s: float, walk: Map3DPiece.Walk) -> float: return maxf(s, walk.need), repo.bal("map3d_battle_walk_s"))
	for walk: Map3DPiece.Walk in begun:
		walk.s = walk_s  # begun this frame, still on its first step: every walk of the block ends together
		walk.need = NAN
	if marching:
		battle.ends = battle.groups.reduce(func(ends: float, group: Map3DPiece.Group) -> float:
			var fig := group.figure.figure
			return maxf(ends, fig.walk.t0 + fig.walk.s) if fig.walking and not fig.step_up else ends, battle.clock)
	marching = marching or (easing and battle.marching and battle.clock < battle.ends)
	if marching:
		_take_along(battle)
	if battle.ride == null:  # its ground is where it stands, not where its men ride
		battle.height_m = height
		battle.extent = extent
		battle.half_w_m = maxf(extent.x, extent.y)
	Map3DUnitRig.planted(piece, root.position, piece.seat.lift)
	battle.easing = easing
	battle.marching = marching
	Map3DUnits.show_piece(piece, not battle.groups.is_empty())


## `rider`'s man leaves his place for his unit's ride.
static func ride_off(rider: Map3DPiece.Rider) -> void:
	var fig := rider.man.figure
	var at := fig.at
	fig.rider = rider
	fig.walk = null
	fig.at = Map3DPiece.Stand.new(rider.out.get_point_position(0), at.yaw if at != null else rider.from_yaw)


## One frame of `piece`'s horse on their ride (Map3DBattleRide.stand), at the clock's `speed`; who stands is
## stood once.
static func ride_on(ctx: Map3DContext, cam: Map3DCameraView, piece: Map3DPiece, speed: int, selected: bool) -> void:
	var repo := ctx.repo
	var ride := piece.battle.ride
	var turn_s := repo.bal("map3d_ride_turn_s")
	var build := ride.riders[0].man.build
	var k := scale_of(ctx, cam, build.reference_height_m, build.size)
	var march := Map3DAnimator.clip_named(build.anims[0], "MARCH")
	for i in ride.riders.size():
		var rider := ride.riders[i]
		var child := rider.man
		var fig := child.figure
		var gallops := Map3DBattleRide.stand(rider, ride.t, turn_s, fig.at)
		fig.walking = gallops or not fig.at.turn.is_empty()
		__gait(repo.map3d_animation, piece, child, march, gallops, ride.pace * speed, i)
		if not fig.walking and rider.still:
			continue
		__seat_moving(ctx, child, k, i, not fig.walking or rider.still)
		rider.still = not fig.walking
		if not gallops:  # his glow rides with him as it lies, and is laid on the ground again where he stands
			Map3DUnitGlow.place(repo, ctx.height_at, child, selected, k)


## Seats a figure that moves on every frame, where its `at` has it: by the ground under its middle, and the lie of
## the land under its whole footprint sampled once in `map3d_seat_moving_frames`, the men of a block (`slot`) by turns,
## or now when it `stops`.
static func __seat_moving(ctx: Map3DContext, child: Map3DPiece, k: float, slot: int, stops: bool) -> void:
	var repo := ctx.repo
	var fig := child.figure
	var node := child.build.node
	var xz := fig.at.xz
	var ground := ctx.height_at(xz)
	if stops or (Engine.get_process_frames() + slot) % maxi(int(repo.bal("map3d_seat_moving_frames")), 1) == 0:
		var sit := Map3DUnits.seat_at(repo, ctx.height_at, xz, child.build.extent, fig.at.yaw, k)
		fig.up = sit["normal"]
		fig.rise = float(sit["y"]) - ground
	var lift := fig.rise + child.build.height_m * k * repo.bal("map3d_unit_seat_clear") - repo.bal("map3d_unit_sink_m")
	node.global_transform = Transform3D(seat_basis(fig.up, fig.at.yaw).scaled(Vector3.ONE * k), Vector3(xz.x, ground + lift, xz.y))
	Map3DUnitRig.planted(child, node.position, lift)


## A rider's clip: `march` at `rate` while he gallops, his piece's own while he stands; a duellist is his driver's.
static func __gait(rows: Dictionary, piece: Map3DPiece, child: Map3DPiece, march: String, gallops: bool, rate: float, slot: int) -> void:
	var anim: AnimationPlayer = child.build.anims[0]
	if march == "" or anim.has_meta("duel"):
		return
	if gallops:
		if anim.current_animation != march:
			Map3DAnimator.play(anim, march, float(Map3DAnimator.row_of(rows, Map3DSituations.FIGURE_STEPPING).get("blend_s", 0.0)))
		anim.speed_scale = rate
	elif anim.current_animation == march:
		anim.speed_scale = 1.0
		Map3DAnimator.act([anim], piece.clip.action, float(Map3DAnimator.row_of(rows, Map3DSituations.FIGURE_HALTED).get("blend_s", 0.0)),
			"%s:%d" % [piece.build.node.name, slot])


## The box `piece` covers on screen, design px (no area: none of it before the camera), and
## its `figure_rects`, each drawn soldier's own: a click on one picks its unit where blocks overlap on screen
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
		for i in 0 if child.figure.rider != null or piece.battle.hurried else 8:  # a box of its own is for who stands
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


## The yaw a group's figure turns to: horse who come at him, else its block's facing and its place's
## own turn from it.
static func target_yaw(piece: Map3DPiece, group: Map3DPiece.Group) -> float:
	if not is_nan(group.figure.figure.look):
		return group.figure.figure.look
	return Map3DUnits.facing_yaw(WarFront.facing_vector(piece.battle.facing_deg + group.place.turn_deg), group.figure.build.stand_deg)


## Where a group's figure STANDS, world XZ: its place in its unit's block (Map3DBlock.spot).
## View-only; a piece not placed yet stands on its unit's point.
static func stand_xz(ctx: Map3DContext, piece: Map3DPiece, group: Map3DPiece.Group) -> Vector2:
	var battle := piece.battle
	if battle.shape == null:
		return ctx.to_world(ArmyRoute.metres_to_pack(ctx.repo, Vector2i(group.x_m, group.y_m)))
	var spot := spot_xz(battle, battle.shape, group.place)
	if battle.parted > 0.0:  # his files stand aside, to the hand they are on
		var face := WarFront.facing_vector(battle.lay_deg)
		spot += Vector2(-face.y, face.x) * battle.parted * signf(group.place.across)
	return spot


## Where `place` of a block of `shape` lies round `battle`'s unit, world XZ.
static func spot_xz(battle: Map3DPiece.Battle, shape: Map3DBlock.Shape, place: Map3DBlock.Place) -> Vector2:
	var face := WarFront.facing_vector(battle.lay_deg)
	var spot := Map3DBlock.spot(shape, place)
	return battle.centre + Vector2(-face.y, face.x) * spot.x + face * spot.y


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
