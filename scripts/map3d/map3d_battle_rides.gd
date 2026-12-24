class_name Map3DBattleRides
extends RefCounted
## The horse of the drawn battles out on their tactic's ride: who rides today (BattleTacticUse.riding_out,
## asked while the day runs, for the kernel fights the day's round as it ends), each rider's way
## (Map3DBattleRide), and what the block they come at does: its men turn to them, its files part before
## a charge, its commander keeps out of their way. A ride is laid out once a day and is a function of
## the day's share, so it stops with the clock and is over before the losses of its round are known.
## View-only: nothing of it is saved. Map3DLayerUnits steps it before it places the pieces.


const OPENS := 1  ## in Battle.yields: its files are open
const TURNS := 2  ## and this for each unit of horse its men turn to


static func step(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, pieces: Dictionary) -> void:
	var state := game.state()
	if state == null:
		return
	var riding: Array[Map3DPiece] = []
	var yielding: Array[Map3DPiece] = []
	for piece: Map3DPiece in pieces.values():
		if not piece.in_battle():
			continue
		if piece.battle.ride != null:
			riding.append(piece)
		if piece.battle.yields != 0 or piece.battle.hurried or piece.battle.aside != 0:
			yielding.append(piece)
	if riding.is_empty() and yielding.is_empty() and state.battles.is_empty():
		return
	var day_s := ctx.repo.bal("time_day_seconds")
	var share := game.march_share()
	var today := state.absolute_day()
	for piece in riding:
		var ride := piece.battle.ride
		# the state turns to the next day a little before the day is over on the map: he rides it out
		ride.t = (share + today - ride.day) * day_s
		if ride.t >= ride.ends or ride.t < 0.0:
			__end(piece)
	if not game.settling():
		for battle: Dictionary in state.battles:
			__set_out(ctx, cam, game, pieces, battle, today, share * day_s)
	if not riding.is_empty() or not yielding.is_empty():
		__make_way(ctx, pieces, riding, yielding)


## Lays out one ride of `battle`'s day that is not under way yet, and ends those that will not be: one a
## frame, so that the morning on which many ride out has no stop in it.
static func __set_out(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, pieces: Dictionary, battle: Dictionary,
		today: int, t: float) -> void:
	var riding: Dictionary = game.per_revision(StringName("battle_rides|%d" % int(battle.get("id", 0))),
		func() -> Dictionary: return drawn_out(battle, BattleTacticUse.riding_out(ctx.repo, game.state(), battle,
			Map3DBattleGroups.fights(ctx, game, battle))))
	# not before the day has begun: on a clock stopped at its dawn a block still walks into its place
	var begun := t >= ctx.repo.bal("map3d_ride_begins_share") * ctx.repo.bal("time_day_seconds")
	for code: String in battle["att"] + battle["def"]:
		var piece: Map3DPiece = pieces.get(code)
		if piece == null or not piece.in_battle():
			continue
		var at: Array = riding.get(code, [])
		var ride := piece.battle.ride
		if ride != null and ride.day == today and (at.is_empty() or ride.foe != at[0]):
			__end(piece)  # called off
			ride = null
		if begun and not at.is_empty() and ride == null and __lay_out(ctx, cam, pieces, battle, code, at[0], at[1], today, t):
			return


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
	Map3DBattleGroups.rouse(piece)


## Whether `code`'s ride of the day was laid out.
static func __lay_out(ctx: Map3DContext, cam: Map3DCameraView, pieces: Dictionary, battle: Dictionary, code: String, foe: String,
		struck: String, today: int, t: float) -> bool:
	var piece: Map3DPiece = pieces[code]
	var tactic := BattleTacticUse.of(battle, code)
	if not __stands(pieces.get(struck)):
		struck = foe
	if not __stands(piece) or not __stands(pieces.get(foe)):
		return false  # not placed yet, or he cannot be seen: nobody is shown riding at nothing
	var repo := ctx.repo
	var day_s := repo.bal("time_day_seconds")
	var begins := repo.bal("map3d_ride_begins_share") * day_s
	var ends := repo.bal("map3d_ride_ends_share") * day_s
	if t >= ends:
		return false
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
		rider.out_m = rider.out.get_baked_length()
		rider.back_m = rider.back.get_baked_length()
		rider.to_yaw = Map3DBattleGroups.target_yaw(piece, group)
		rider.from_yaw = group.figure.figure.at.yaw if afresh and group.figure.figure.at != null else rider.to_yaw
		rider.strike_yaw = Map3DUnits.facing_yaw(__turned(piece, way.face))
		rider.strikes = way.strikes
		riders[group.slot] = rider
	var figure := piece.battle.groups[0].figure.build
	var gallop := figure.stride_m * Map3DBattleGroups.scale_of(ctx, cam, figure.reference_height_m, figure.size) / maxf(figure.clip_s, 0.001)
	Map3DBattleRide.time(ride, riders, ways, maxf(begins, t) if afresh else begins, ends, gallop, repo.bal("map3d_ride_spacing") * field.length,
		repo.bal("map3d_ride_turn_s"), repo.bal("map3d_ride_strike_min_s"), repo.bal("map3d_ride_strike_max_s"))
	ride.riders.assign(riders.values())
	ride.aside = __aside(pieces[struck], ride)
	piece.battle.ride = ride
	for rider in ride.riders:
		Map3DBattleGroups.ride_off(rider)
	return true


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
	field.parts = __local(piece, Map3DBattleGroups.spot_xz(foe.battle, foe.battle.shape, Map3DBlock.Place.new())).x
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


## What the blocks that horse come at do this frame: worked out when it changes, not on every frame.
static func __make_way(ctx: Map3DContext, pieces: Dictionary, riding: Array[Map3DPiece], yielding: Array[Map3DPiece]) -> void:
	var wants: Dictionary[Map3DPiece, int] = {}
	var asides: Dictionary[Map3DPiece, int] = {}
	var near: Array[Map3DPiece] = []
	var warned := ctx.repo.bal("map3d_ride_warned_s")
	for piece in riding:
		var ride := piece.battle.ride
		var struck: Map3DPiece = pieces.get(ride.struck) if ride != null else null
		if not __stands(struck):
			continue
		if ride.tactic != Map3DBattleRide.FLANK and ride.t < ride.inside.y:
			asides[struck] = ride.aside
		if ride.t > ride.inside.x - warned and ride.t < ride.inside.y:
			near.append(piece)
			wants[struck] = wants.get(struck, 0) | OPENS if __opens(ride) else wants.get(struck, 0) + TURNS
	for piece: Map3DPiece in yielding + asides.keys():
		if not wants.has(piece):
			wants[piece] = 0
	for piece in wants:
		piece.battle.aside = asides.get(piece, 0)
		if piece.battle.yields != wants[piece]:
			__yield(ctx, piece, wants[piece], near.filter(func(by: Map3DPiece) -> bool: return pieces.get(by.battle.ride.struck) == piece))
		elif piece.battle.yields == 0 and not piece.battle.easing:
			piece.battle.hurried = false


static func __opens(ride: Map3DPiece.Ride) -> bool:
	return ride.tactic in ["", "charge"]


## `piece`'s men give way as `yields` says to the horse of `by`, or fall in again.
static func __yield(ctx: Map3DContext, piece: Map3DPiece, yields: int, by: Array[Map3DPiece]) -> void:
	piece.battle.yields = yields
	piece.battle.hurried = true
	var opens := by.filter(func(horse: Map3DPiece) -> bool: return __opens(horse.battle.ride))
	piece.battle.parted = 0.0 if opens.is_empty() else Map3DBattleRide.corridor(__width(opens[0]))
	for group in piece.battle.groups:
		var look := NAN
		if not opens.is_empty() and absf(group.place.across) < 1.0:  # beside the lane: he turns to it
			look = Map3DUnits.facing_yaw(__across(piece) * -signf(group.place.across))
		elif by.size() > opens.size() and group.place.rank > 0:
			look = __look(ctx, piece, group, by)
		group.figure.figure.look = look
	Map3DBattleGroups.rouse(piece)


static func __width(piece: Map3DPiece) -> float:
	var child := piece.battle.groups[0].figure
	return child.build.bounds_model.size.x * child.build.node.global_basis.get_scale().x


## The hand of `piece` its commander goes to: the one its raiders do not come round.
static func __aside(piece: Map3DPiece, ride: Map3DPiece.Ride) -> int:
	var way := ride.riders[0].out
	var half := way.sample_baked(way.get_baked_length() * 0.5)
	return -1 if (half - piece.battle.centre).dot(__across(piece)) > 0.0 else 1


## The yaw `group`'s man takes when one of the riders of `by` strikes from near him: to him; NAN when none is at him.
static func __look(ctx: Map3DContext, piece: Map3DPiece, group: Map3DPiece.Group, by: Array[Map3DPiece]) -> float:
	var here := Map3DBattleGroups.stand_xz(ctx, piece, group)
	var best := NAN
	var least := Map3DBattleGroups.lane_m(ctx) * 0.45
	for horse in by:
		for rider in horse.battle.ride.riders:
			var there := rider.back.get_point_position(0)
			if rider.strikes and there.distance_to(here) < least:
				least = there.distance_to(here)
				best = Map3DUnits.facing_yaw(there - here)
	return best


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
