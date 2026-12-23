class_name Map3DBattleRides
extends RefCounted
## The horse of the drawn battles out on their tactic's ride: who rides today (BattleTacticUse.riding_out,
## asked while the day runs, for the kernel fights the day's round as it ends), each rider's way
## (Map3DBattleRide), and what the block they come at does: its men turn to them, its files part before
## a charge, its commander keeps out of their way. A ride is laid out once a day and is a function of
## the day's share, so it stops with the clock and is over before the losses of its round are known.
## View-only: nothing of it is saved. Map3DLayerUnits steps it before it places the pieces.


static func step(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, pieces: Dictionary) -> void:
	var state := game.state()
	if state == null:
		return
	var day_s := ctx.repo.bal("time_day_seconds")
	var share := game.march_share()
	var today := state.absolute_day()
	for code: String in pieces:
		var piece: Map3DPiece = pieces[code]
		if not piece.in_battle() or piece.battle.ride == null:
			continue
		var ride := piece.battle.ride
		# the state turns to the next day a little before the day is over on the map: he rides it out
		ride.t = (share + today - ride.day) * day_s
		if ride.t >= ride.ends or ride.t < 0.0:
			__end(piece)
	if not game.settling():
		for battle: Dictionary in state.battles:
			__set_out(ctx, cam, game, pieces, battle, today, share * day_s)
	__make_way(ctx, pieces)


## Lays out the rides of `battle`'s day that are not under way yet, and ends those that will not be.
static func __set_out(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, pieces: Dictionary, battle: Dictionary,
		today: int, t: float) -> void:
	var riding: Dictionary = game.per_revision(StringName("battle_rides|%d" % int(battle.get("id", 0))),
		func() -> Dictionary: return drawn_out(battle, BattleTacticUse.riding_out(ctx.repo, game.state(), battle)))
	for code: String in battle["att"] + battle["def"]:
		var piece: Map3DPiece = pieces.get(code)
		if piece == null or not piece.in_battle():
			continue
		var at: Array = riding.get(code, [])
		var ride := piece.battle.ride
		if ride != null and ride.day == today and (at.is_empty() or ride.foe != at[0]):
			__end(piece)  # called off
			ride = null
		# not before the day has begun: on a clock stopped at its dawn a block still walks into its place
		if not at.is_empty() and ride == null and t >= ctx.repo.bal("map3d_ride_begins_share") * ctx.repo.bal("time_day_seconds"):
			__lay_out(ctx, cam, pieces, battle, code, at[0], at[1], today, t)


## Whom of `riding` (BattleTacticUse.riding_out) the map shows riding: code -> [the foe they ride at, the
## unit they strike], in a raid the one in the line behind him where there is one. A unit that is struck
## stays to be struck: where two ride at each other, those who came to fight ride.
static func drawn_out(battle: Dictionary, riding: Dictionary) -> Dictionary:
	var out := {}
	var struck := {}
	for code: String in battle["att"] + battle["def"]:
		if not riding.has(code) or struck.has(code):
			continue
		var foe: String = riding[code]
		var to := foe
		if BattleTacticUse.of(battle, code) == Map3DBattleRide.RAID:
			var behind := BattleLines.holder(battle, BattleRules.side_of(battle, foe), BattleCells.SECOND, int(BattleLines.cell_of(battle, foe)["file"]))
			if behind != "" and not out.has(behind):
				to = behind
		if not out.has(to):
			out[code] = [foe, to]
			struck[to] = true
	return out


static func __end(piece: Map3DPiece) -> void:
	for rider in piece.battle.ride.riders:
		rider.man.figure.rider = null
	piece.battle.ride = null


static func __lay_out(ctx: Map3DContext, cam: Map3DCameraView, pieces: Dictionary, battle: Dictionary, code: String, foe: String,
		struck: String, today: int, t: float) -> void:
	var piece: Map3DPiece = pieces[code]
	var tactic := BattleTacticUse.of(battle, code)
	if not __stands(pieces.get(struck)):
		struck = foe
	if not __stands(piece) or not __stands(pieces.get(foe)):
		return  # not placed yet, or he cannot be seen: nobody is shown riding at nothing
	var repo := ctx.repo
	var day_s := repo.bal("time_day_seconds")
	var begins := repo.bal("map3d_ride_begins_share") * day_s
	var ends := repo.bal("map3d_ride_ends_share") * day_s
	if t >= ends:
		return
	var afresh := t <= begins + repo.bal("map3d_ride_turn_s")  # else the day was joined part-way: he rides from his place
	var field := __field(ctx, cam, piece, pieces[foe], pieces[struck], battle, foe, afresh)
	var ride := Map3DPiece.Ride.new()
	ride.day = today
	ride.foe = foe
	ride.struck = struck
	ride.tactic = tactic
	ride.t = t
	var ways := Map3DBattleRide.ways(tactic, field)
	var riders: Dictionary[int, Map3DPiece.Rider] = {}
	for group in piece.battle.groups:
		var way := ways[group.slot]
		var rider := Map3DPiece.Rider.new()
		var radius := repo.bal("map3d_ride_corner") * field.length
		rider.man = group.figure
		rider.out = Map3DBattleRide.rounded(__world(piece, way.out), radius)
		rider.back = Map3DBattleRide.rounded(__world(piece, way.back), radius)
		rider.to_yaw = Map3DBattleGroups.target_yaw(piece, group)
		rider.from_yaw = group.figure.figure.at.yaw if afresh and group.figure.figure.at != null else rider.to_yaw
		rider.strike_yaw = Map3DUnits.facing_yaw(__turned(piece, way.face))
		rider.strikes = way.strikes
		riders[group.slot] = rider
	var figure := piece.battle.groups[0].figure.build
	var gallop := figure.stride_m * Map3DBattleGroups.scale_of(ctx, cam, figure.reference_height_m, figure.size) / maxf(figure.clip_s, 0.001)
	Map3DBattleRide.time(ride, riders, ways, begins, ends, gallop, repo.bal("map3d_ride_spacing") * field.length,
		repo.bal("map3d_ride_turn_s"), repo.bal("map3d_ride_strike_min_s"), repo.bal("map3d_ride_strike_max_s"))
	ride.riders.assign(riders.values())
	piece.battle.ride = ride
	for rider in ride.riders:
		rider.man.figure.rider = rider


## Whether `piece` is a block that stands in its battle as drawn.
static func __stands(piece: Map3DPiece) -> bool:
	return piece != null and piece.in_battle() and piece.battle.shape != null and not piece.battle.groups.is_empty()


static func __field(ctx: Map3DContext, cam: Map3DCameraView, piece: Map3DPiece, foe: Map3DPiece, struck: Map3DPiece,
		battle: Dictionary, foe_code: String, afresh: bool) -> Map3DBattleRide.Field:
	var field := Map3DBattleRide.Field.new()
	for group in piece.battle.groups:
		var home := __local(piece, Map3DBattleGroups.stand_xz(ctx, piece, group))
		var at := group.figure.figure.at
		field.home[group.slot] = home
		field.from[group.slot] = __local(piece, at.xz) if afresh and at != null else home
		field.rank[group.slot] = group.place.rank
	for group in foe.battle.groups:
		field.front.append(__local(piece, Map3DBattleGroups.stand_xz(ctx, foe, group)))
	for group in struck.battle.groups:
		field.men.append(__local(piece, Map3DBattleGroups.stand_xz(ctx, struck, group)))
	field.room = struck.battle.shape.pitch
	field.lane = Map3DBattleGroups.lane_m(ctx)
	# the open sides of the foe, as the rider sees them, the one nearer to his own cell first
	var cell := BattleLines.cell_of(battle, foe_code)
	var side := BattleRules.side_of(battle, foe_code)
	var here := __local(piece, foe.battle.centre)
	for step: int in [-1, 1]:
		if BattleLines.holder(battle, side, BattleCells.FRONT, int(cell["file"]) + step) == "":
			var beside := BattleCells.centre(ctx.repo, Vector2i.ZERO, BattleDeployment.axis_of(battle), side, 0, int(cell["file"]) + step, 0) \
				- BattleCells.centre(ctx.repo, Vector2i.ZERO, BattleDeployment.axis_of(battle), side, 0, int(cell["file"]), 0)
			field.sides.append(1 if __across(piece).dot(Vector2(beside)) > 0.0 else -1)
	if field.sides.is_empty():
		field.sides = [1]
	field.sides.sort_custom(func(a: int, b: int) -> bool:
		var da := absf(here.x + a * field.lane / 2.0)
		var db := absf(here.x + b * field.lane / 2.0)
		return a > b if is_equal_approx(da, db) else da < db)
	var figure := piece.battle.groups[0].figure.build
	var other := struck.battle.groups[0].figure.build
	var k := Map3DBattleGroups.scale_of(ctx, cam, figure.reference_height_m, figure.size)
	var skin := ctx.repo.bal("map3d_melee_skin_m")
	var art: Dictionary = ctx.repo.army_art.get(piece.build.model, {})
	var hold := Map3DBlock.hold_of(figure, art, skin) * k + Map3DBlock.hold_of(other, ctx.repo.army_art.get(struck.build.model, {}), skin) \
		* Map3DBattleGroups.scale_of(ctx, cam, other.reference_height_m, other.size)
	field.reach = Vector2.from_angle(PI / 2.0 - Map3DDuel.bearing(art)) * hold
	field.length = figure.bounds_model.size.z * k
	field.width = figure.bounds_model.size.x * k
	return field


## What the blocks that horse come at do this frame.
static func __make_way(ctx: Map3DContext, pieces: Dictionary) -> void:
	var met: Dictionary[Map3DPiece, Map3DPiece.Ride] = {}
	var by: Dictionary[Map3DPiece, Map3DPiece] = {}
	for code: String in pieces:
		var piece: Map3DPiece = pieces[code]
		if piece.in_battle() and piece.battle.ride != null and __stands(pieces.get(piece.battle.ride.struck)):
			met[pieces[piece.battle.ride.struck]] = piece.battle.ride
			by[pieces[piece.battle.ride.struck]] = piece
	var warned := ctx.repo.bal("map3d_ride_warned_s")
	for code: String in pieces:
		var piece: Map3DPiece = pieces[code]
		if not piece.in_battle():
			continue
		var ride: Map3DPiece.Ride = met.get(piece)
		var near := ride != null and ride.t > ride.inside.x - warned and ride.t < ride.inside.y
		var opens := ride != null and ride.tactic in ["", "charge"]
		var was := piece.battle.parted
		piece.battle.parted = Map3DBattleRide.corridor(__width(by[piece])) if opens and near else 0.0
		piece.battle.aside = __aside(piece, ride) if ride != null and ride.tactic != Map3DBattleRide.FLANK and ride.t < ride.inside.y else 0
		for group in piece.battle.groups:
			var look := NAN
			if near and opens and absf(group.place.across) < 1.0:  # beside the lane: he turns to it
				look = Map3DUnits.facing_yaw(__across(piece) * -signf(group.place.across))
			elif near and not opens and group.place.rank > 0:
				look = __look(ctx, piece, group, ride)
			if not is_same(look, group.figure.figure.look):
				group.figure.figure.look = look
				Map3DBattleGroups.rouse(piece)
		if piece.battle.parted != was:
			Map3DBattleGroups.rouse(piece)


static func __width(piece: Map3DPiece) -> float:
	var child := piece.battle.groups[0].figure
	return child.build.bounds_model.size.x * child.build.node.global_basis.get_scale().x


## The hand of `piece` its commander goes to: the one its raiders do not come round.
static func __aside(piece: Map3DPiece, ride: Map3DPiece.Ride) -> int:
	var way := ride.riders[0].out
	var half := way.sample_baked(way.get_baked_length() * 0.5)
	return -1 if (half - piece.battle.centre).dot(__across(piece)) > 0.0 else 1


## The yaw `group`'s man takes when a rider strikes from near him: to him; NAN when none is at him.
static func __look(ctx: Map3DContext, piece: Map3DPiece, group: Map3DPiece.Group, ride: Map3DPiece.Ride) -> float:
	var here := Map3DBattleGroups.stand_xz(ctx, piece, group)
	var best := NAN
	var least := INF
	for rider in ride.riders:
		var there := rider.out.get_point_position(rider.out.point_count - 1)
		if rider.strikes and there.distance_to(here) < least:
			least = there.distance_to(here)
			best = Map3DUnits.facing_yaw(there - here)
	return best if least < Map3DBattleGroups.lane_m(ctx) * 0.45 else NAN


static func __across(piece: Map3DPiece) -> Vector2:
	var face := WarFront.facing_vector(piece.battle.lay_deg)
	return Vector2(-face.y, face.x)


static func __local(piece: Map3DPiece, xz: Vector2) -> Vector2:
	var off := xz - piece.battle.centre
	return Vector2(off.dot(__across(piece)), off.dot(WarFront.facing_vector(piece.battle.lay_deg)))


static func __turned(piece: Map3DPiece, way: Vector2) -> Vector2:
	return __across(piece) * way.x + WarFront.facing_vector(piece.battle.lay_deg) * way.y


static func __world(piece: Map3DPiece, corners: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for corner in corners:
		out.append(piece.battle.centre + __turned(piece, corner))
	return out
