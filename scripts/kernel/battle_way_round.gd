class_name BattleWayRound
extends RefCounted
## The way round the field for a unit that leaves a battle: the waypoints that keep its road off the
## cells of the foes who hold their ground. It first falls back two cells from where it stands, away
## from the foe, then goes round them all, and only then takes the road to where it is bound. Pure
## geometry on whole metres; the march walks the waypoints (ArmyRoute.route_m_of).

const BACK_CELLS := 2
## How far off the way straight back from the foe it looks for open ground, in this order.
const TURNS_DEG: Array[int] = [0, 45, -45, 90, -90, 135, -135]


## The waypoints of `code`'s road to `to`; [] when no cell of a foe who holds his ground lies across
## the plain road, and when no way round is open, by the ground or because foes stand on every side:
## it then breaks through on the plain road. `battle`: the one it leaves, {} when it is out of it.
static func waypoints(repo: DataRepository, state: GameState, battle: Dictionary, code: String, to: Vector2i) -> Array:
	var foes := foes_about(repo, state, code)
	var here := Units.at_m(repo, state, code)
	var grid := MarchPath.of_pack(repo)
	if grid == null or foes.is_empty() or __clear(repo, here, [], to, foes):
		return []
	var back := __behind(repo, grid, here, __back(battle, code, here, foes), foes)
	for first: Array in ([[]] if back.is_empty() else [back, []]):
		# past the reach of contact while the ground allows, else no farther off than it must
		for berth: int in [int(repo.bal("battle_contact_km") * 1000.0), 0]:
			var way: Array = first.duplicate()
			var from: Vector2i = here if way.is_empty() else way[-1]
			var shut := {}
			for foe: Vector2i in foes:
				shut[foe] = maxi(berth, int(foes[foe]))
			for corner: Vector2i in grid.road_round(from, to, shut):
				if __clear(repo, here, way, to, foes):
					return way
				way.append(corner)
	return []


## The day's look at the road of a unit still on its way out of a battle: a foe who has since come
## to stand across it is gone round too. A road with waypoints left to pass is walked as it is: they
## are the way round it is on, or the ones its own march order gave it.
static func look_ahead(repo: DataRepository, state: GameState, code: String) -> void:
	var entry := Units.record(state, code)
	if int(entry.get("disengaging", 0)) != 1 or String(entry.get("order", "")) != ArmySystem.ORDER_MARCH \
			or not (entry.get("waypoints_m", []) as Array).is_empty() or ArmyRoute.is_naval(repo, state, code):
		return
	var way := waypoints(repo, state, BattleSystem.battle_of(state, code), code,
		Vector2i(int(entry["dest_x_m"]), int(entry["dest_y_m"])))
	if way.is_empty():
		return
	entry["waypoints_m"] = MarchRoute.to_pairs(way)
	if entry.has("departure"):
		entry["departure"]["waypoints_m"] = MarchRoute.to_pairs(way)
	ArmyRoute.resume_road(repo, state, code)


## Where the foes who hold their ground stand, each with the whole metres a road keeps from him: off
## the cell of one of the unit's own battle, and as far from any other in sight (a second battle may
## be fought beside this one) as the march's clearance goes round him.
static func foes_about(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	var out := {}
	var crown := not ArmySystem.is_foe(state, code)
	var sight := int(repo.bal("player_sight_km" if crown else "ai_sight_km") * 1000.0)
	var here := Units.at_m(repo, state, code)
	var battle := BattleSystem.battle_of(state, code)
	var gap := int(repo.bal("battle_line_gap_m"))
	var own := ArmyGround.unit_radius(repo, Units.row(repo, code, state))
	var others: Array = (state.foes if crown else state.regiments).keys()
	others.sort()
	for foe: String in others:
		var at := Units.at_m(repo, state, foe)
		if not Units.within(here, at, sight) or not __holds(repo, state, foe):
			continue
		var keep := BattleCells.cell_m(repo) - gap
		if BattleRules.side_of(battle, foe) == "":
			keep = maxi(keep, own + ArmyGround.unit_radius(repo, Units.row(repo, foe, state)) + gap)
		out[at] = maxi(keep, int(out.get(at, 0)))
	return out


static func __holds(repo: DataRepository, state: GameState, foe: String) -> bool:
	var battle := BattleSystem.battle_of(state, foe)
	if not battle.is_empty():
		return BattleEngagement.stands(repo, state, battle, foe)
	var entry := Units.record(state, foe)
	return Units.can_fight(repo, state, foe) and not bool(entry.get("captured", false)) \
		and String(entry.get("order", "")) != ArmySystem.ORDER_MARCH


## The way back from the foe: behind its own line in a field battle, from the middle of the foes elsewhere.
static func __back(battle: Dictionary, code: String, here: Vector2i, foes: Dictionary) -> Vector2:
	var side := BattleRules.side_of(battle, code)
	if side != "" and battle.has("deployment_axis_deg"):
		var axis := BattleDeployment.axis_of(battle)
		return axis if side == "att" else -axis
	var sum := Vector2.ZERO
	for foe: Vector2i in foes:
		sum += Vector2(here - foe)
	return sum.normalized() if sum != Vector2.ZERO else Vector2.RIGHT


## [the place two cells back it falls back to], as near to straight `back` as the ground and the foes
## leave open; [] when none is.
static func __behind(repo: DataRepository, grid: MarchPath, here: Vector2i, back: Vector2, foes: Dictionary) -> Array:
	for turn: int in TURNS_DEG:
		var place := here + Vector2i((back.rotated(deg_to_rad(turn)) * float(BACK_CELLS * BattleCells.pitch_m(repo))).round())
		if grid.joins(here, place) and __clear(repo, here, [], place, foes):
			return [place]
	return []


## Whether the road from `here` through `way` to `to` keeps its distance from every foe.
static func __clear(repo: DataRepository, here: Vector2i, way: Array, to: Vector2i, foes: Dictionary) -> bool:
	return keeps_off(repo, here, here, ArmyRoute.route_m_of(repo, here, way, to), foes)


## Whether `road`, walked from `from` on by a unit that stands at `here`, keeps its distance from every
## one of `foes` (foes_about); from one the unit already stands nearer to it may only draw off.
static func keeps_off(repo: DataRepository, here: Vector2i, from: Vector2i, road: Array, foes: Dictionary) -> bool:
	var gap := float(repo.bal("battle_line_gap_m"))
	for foe: Vector2i in foes:
		var least := minf(float(foes[foe]), Vector2(here).distance_to(foe) - gap)
		var last := Vector2(from)
		for point: Vector2i in road:
			if Vector2(foe).distance_to(Geometry2D.get_closest_point_to_segment(foe, last, point)) < least:
				return false
			last = Vector2(point)
	return true
