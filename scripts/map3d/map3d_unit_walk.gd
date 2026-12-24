class_name Map3DUnitWalk
extends RefCounted
## Where each regiment's piece is drawn and how it is turned (Map3DLayerUnits'
## walking): the day's march it walks along (Map3DUnits.along_day), the way it
## last advanced, the yaw it turns toward and the yaw it is at, and its seat on
## the ground. It owns those; the units layer asks it each frame and on every
## placing. View-only: nothing reaches the kernel.

## code -> where its piece is DRAWN, world XZ.
var _shown_xz: Dictionary = {}
## code -> {heading, trail}: the way it last ADVANCED (Map3DUnits.track).
var _track: Dictionary = {}
var _want_yaw: Dictionary = {}  ## code -> the yaw it turns toward
var _yaw: Dictionary = {}  ## code -> the yaw it is at
var _days: Dictionary = {}  ## code -> {key, from, to, s0}: its day's march (Map3DUnits.along_day)
var _stands := Map3DUnitStands.new()
var _unsettled: Array[String] = []  ## the pieces placed before the open ground was known


## Where each piece is drawn, {code: world XZ}.
func shown_positions() -> Dictionary: return _shown_xz
func has_position(code: String) -> bool: return _shown_xz.has(code)
func position_of(code: String, fallback := Vector2.ZERO) -> Vector2: return _shown_xz.get(code, fallback)
## Draw `code`'s piece at `xz` (a new piece, a ghost, a piece out of its battle).
func put(code: String, xz: Vector2) -> void: _shown_xz[code] = xz
func yaw_of(code: String) -> float: return float(_yaw.get(code, 0.0))
func wanted_yaw_of(code: String) -> float: return float(_want_yaw.get(code, 0.0))
func yaws() -> Dictionary: return _yaw
## Whether `code` walks its day's march now (a day known for it, on a running clock).
func walking(ctx: Map3DContext, game: Map3DGameView, code: String) -> bool:
	return _days.has(code) and Map3DUnits.walking(_days[code], game.march_share()) and game.clock_speed() > 0
func has_day(code: String) -> bool: return _days.has(code)
## Whether `code` is on the march today, the clock running or not.
func marching(game: Map3DGameView, code: String) -> bool:
	return _days.has(code) and Map3DUnits.walking(_days[code], game.march_share())


## Forget where every piece stood (a review tool lays them afresh).
func reset() -> void:
	for kept: Dictionary in [_shown_xz, _track, _want_yaw, _yaw, _days]:
		kept.clear()


## Forget all kept about `code` (its piece was freed).
func forget(code: String) -> void:
	for kept: Dictionary in [_shown_xz, _track, _want_yaw, _yaw, _days]:
		kept.erase(code)
	_stands.forget(code)


## Where the KERNEL has a regiment today, world XZ.
static func target_xz(ctx: Map3DContext, game: Map3DGameView, reg: Dictionary) -> Vector2:
	return ctx.to_world(ArmyRoute.position_of(ctx.repo, game.state(), reg))


## Asks for the open ground units stand on (Map3DUnitStands); once it is there the pieces that march
## nowhere are put on their stands, one a call, the pieces shown or not: a search takes its time.
## The code of the one moved, "" for none.
func find_ground(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, pieces: Dictionary, road_step: float) -> String:
	if _stands.seek(ctx, road_step):
		_unsettled.assign(pieces.keys())
	while not _unsettled.is_empty():
		var code: String = _unsettled.pop_back()
		var piece: Map3DPiece = pieces.get(code)
		if piece != null and not piece.in_battle() and bool((_days.get(code, {}) as Dictionary).get("stands", false)):
			_days.erase(code)
			settle(ctx, cam, game, code, piece)
			return code
	return ""


## Draw `code`'s new piece where it stands: its place, or, marching nowhere, its stand by it.
func settle(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, code: String, piece: Map3DPiece) -> void:
	put(code, target_xz(ctx, game, Units.row(ctx.repo, code, game.state())))
	if not piece.in_battle():
		var day := day_of(ctx, cam, game, code, piece)
		if (day["via"] as PackedVector2Array).is_empty() and bool(day["stands"]):
			var out: Vector2 = day["to"] - position_of(code)
			if out.length() > Map3DUnits.TRACK_MIN_M:
				_track[code] = {"heading": out.normalized(), "trail": day["to"]}
				_yaw.erase(code)  # it stands so, it does not turn there
			put(code, day["to"])
			day["from"] = day["to"]


## A piece's day's march (Map3DUnits.day_march), remade when its row, the day or the couriers turn,
## but not while a day settles. One that marches nowhere goes to its stand (`stands`).
func day_of(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, code: String, piece: Map3DPiece) -> Dictionary:
	if game.settling() and _days.has(code):
		return _days[code]
	var st := game.state()
	var held: Regiment = st.regiments.get(code) if st != null else null
	# the record and its change key: an edit in place moves one, a clone replaces the other
	var key := [held, held.revision if held != null else 0, st.absolute_day(), st.next_courier_id, st.couriers.size()] if st != null else []
	if not _days.has(code) or _days[code]["key"] != key:
		var here := target_xz(ctx, game, Units.row(ctx.repo, code, game.state()))
		var marches := held != null and held.order == ArmySystem.ORDER_MARCH
		var ground: MarchGround = game.per_revision(&"march_ground", func() -> MarchGround:
			return MarchGround.of(ctx.repo, st)) if marches else null  # only a march reads it
		_days[code] = Map3DUnits.day_march(ctx.repo, st, code, ctx.meta, here, _shown_xz.get(code, here),
			game.march_share(), ground)
		_days[code]["key"] = key.duplicate(true)
		var day: Dictionary = _days[code]
		day["stands"] = (day["to"] as Vector2).distance_to(here) < 0.5
		if day["stands"]:
			day["to"] = _stand(ctx, cam, game, code, piece, here)
			day["via"] = PackedVector2Array()
		else:
			_stands.forget(code)
	return _days[code]


## One frame of a marching piece: along its day, its pace and its lag (the
## turn follows in turn_piece, after the action is synced). `place` re-seats
## the piece; true when it moved along its march (the HUD redraws).
func step_piece(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, code: String, piece: Map3DPiece, delta: float, place: Callable) -> bool:
	var repo := ctx.repo
	var moved := false
	var now: Vector2 = _shown_xz[code]
	var day := day_of(ctx, cam, game, code, piece)
	var want := Map3DUnits.along_day(day, game.march_share())
	var walks := Map3DUnits.walking(day, game.march_share()) and game.clock_speed() > 0
	if now != want:
		_shown_xz[code] = want
		_track[code] = Map3DUnitTurn.track(repo, piece, _track.get(code, {}), now, want, day, game.march_share(), walks)
		place.call(code, piece)
		moved = true
	Map3DUnitRig.keep_pace(repo, piece, day, game.march_share(), game.clock_speed(), code, delta)
	Map3DUnitRig.lag(repo, piece, code, (want - now) / maxf(delta, 0.0001), delta if game.clock_speed() > 0 else 0.0, ctx.height_at)
	return moved


## The turn after the action is synced: a facing set at the day's end turns the
## piece without a camera move; a visible piece turns toward its wanted yaw.
func turn_piece(ctx: Map3DContext, game: Map3DGameView, code: String, piece: Map3DPiece, delta: float, turn_deg_per_s: float,
		place: Callable) -> void:
	var repo := ctx.repo
	var node := piece.build.node
	var walks := walking(ctx, game, code)
	var facing := ArmyRoute.facing_of(game.state(), code)
	if facing != Vector2.ZERO:
		_want_yaw[code] = Map3DUnits.facing_yaw(facing, piece.build.stand_deg)
	if node.visible and (float(_yaw.get(code, 0.0)) != float(_want_yaw.get(code, 0.0)) or Map3DUnitTurn.turning(piece)):
		_yaw[code] = Map3DUnitTurn.turn(repo, piece, float(_yaw.get(code, 0.0)), float(_want_yaw.get(code, 0.0)), delta, deg_to_rad(turn_deg_per_s), walks or piece.rally != null)
		place.call(code, piece)  # re-seated: a long piece turned across a slope meets other ground
	Map3DRally.step(repo, piece, code, delta, ctx.height_at)  # its men walking out of a battle


## Keeps `k`, the camera's scale `piece` is drawn at, on its seat (`camp_scale`): a marching
## piece's from `seat`, a battle block's from Map3DBattleGroups.place. Its camp and its rider read it.
static func size_seat(piece: Map3DPiece, k: float) -> void:
	piece.seat.camp_scale = k


## The scale a piece outside a battle is drawn at.
static func scale_of(ctx: Map3DContext, cam: Map3DCameraView, piece: Map3DPiece) -> float:
	var repo := ctx.repo
	var ref_m := Map3DGeometry.distance_for_bar(repo, ctx.meta, repo.bal("map3d_zoom_start_scale"), cam.view_size.y)
	return Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), cam.view_size.y, ref_m,
		piece.build.height_m, piece.build.size * repo.bal("map3d_piece_size"))


## Where `code`, marching nowhere from its place `here`, is drawn (Map3DUnitStands). Off its place it
## faces the way it walked there, out of the town, unless it holds a front.
func _stand(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, code: String, piece: Map3DPiece, here: Vector2) -> Vector2:
	var rider := Map3DCommanderRider.of_piece(piece)
	var k := scale_of(ctx, cam, piece)
	var held := ArmyRoute.facing_of(game.state(), code)
	var ahead := func(at: Vector2) -> Vector2:
		var heading := held
		if heading == Vector2.ZERO:
			heading = at - here if at != here else Map3DUnitRig.heading_for(ctx.repo, game.state(), code, _track.get(code, {}))
		var yaw := Map3DUnits.facing_yaw(heading, piece.build.stand_deg)
		return Vector2(-sin(yaw), -cos(yaw))
	return _stands.of(ctx, code, here, piece.build.half_w_m * k,
		piece.build.extent.y * k + rider.lead_ahead_m() if rider != null else 0.0, ahead)


## Stand a marching piece where it is SHOWN, at the camera's scale, facing its
## way, SEATED on its footprint (Map3DUnits.seat), so no part of a figure sinks into the slope.
## Its scale is kept on the piece (`camp_scale`).
func seat(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, code: String, piece: Map3DPiece) -> void:
	var repo := ctx.repo
	var xz: Vector2 = _shown_xz[code]
	var k := scale_of(ctx, cam, piece)
	size_seat(piece, k)
	var heading := Map3DUnitRig.heading_for(repo, game.state(), code, _track.get(code, {}))
	_want_yaw[code] = Map3DUnits.facing_yaw(heading, piece.build.stand_deg)
	_yaw[code] = _yaw.get(code, _want_yaw[code])
	var yaw := float(_yaw[code])
	if piece.seat.key != [xz, yaw, k]:  # a pan moves none of it: seated once per stand
		piece.seat.key = [xz, yaw, k]
		Map3DUnitRig.seat(repo, ctx.height_at, piece, xz, yaw, k)
		Map3DRally.lay(repo, piece, ctx.height_at)


## Whether `code`'s piece stands with nothing left to do until the state moves: no march today, no
## figure still trailing, turning, rallying or held for a footfall, and it faces its way (a hidden
## one turns when it is shown).
func at_rest(code: String, piece: Map3DPiece) -> bool:
	var day: Dictionary = _days.get(code, {})
	return not day.is_empty() and not Map3DUnits.walking(day, INF) and _shown_xz[code] == day["to"] \
		and not piece.lag.lagging and piece.turn == null and piece.rally == null and not piece.clip.settling \
		and (not piece.build.node.visible or float(_yaw.get(code, 0.0)) == float(_want_yaw.get(code, 0.0)))


## A battle piece faces its front: its yaw follows the battle's facing.
func face_front(code: String, piece: Map3DPiece) -> void:
	_yaw[code] = Map3DUnits.facing_yaw(WarFront.facing_vector(piece.battle.facing_deg))
