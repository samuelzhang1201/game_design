class_name ArmyAbreast
extends RefCounted
## Where several units sent to one point each go: side by side in one line across their way, the
## middle of the line on the point, one battle cell each. A pure read: every unit is then sent to
## its own place by an order of its own.


## Each unit's place, pack px: `from` is where each stands (code -> pack px), `waypoints` the way they
## share, `dest` the point. The line keeps the order the units stand in, left to right, so their ways do not
## cross. Two units whose blocks need more room than a cell get it (the sum of their clearance radii). A
## place that is water, closed ground or held by a unit of theirs that stays moves to the nearest free ground.
## Empty for one unit, and for a point in a town's reach, where units take the town's seat and camps
## (ArmyGround.settle); a fleet is left out.
static func places(repo: DataRepository, state: GameState, from: Dictionary, waypoints: Array, dest: Vector2) -> Dictionary[String, Vector2]:
	var out: Dictionary[String, Vector2] = {}
	var codes: Array = from.keys().filter(func(c: String) -> bool:
		return String(Units.row(repo, c, state).get("is_naval", "0")) != "1")
	if codes.size() < 2 or ArmyTerrain.town_at(repo, dest) != "":
		return out
	var middle := Vector2.ZERO
	for code: String in codes:
		middle += (from[code] as Vector2) / float(codes.size())
	var setting_out := __across(middle, waypoints[0] if not waypoints.is_empty() else dest)
	var arriving := __across(waypoints[-1] if not waypoints.is_empty() else middle, dest)
	codes.sort_custom(func(a: String, b: String) -> bool:
		var at_a := (from[a] as Vector2).dot(setting_out)
		var at_b := (from[b] as Vector2).dot(setting_out)
		return at_a < at_b if at_a != at_b else a < b)
	var steps: Array[int] = [0]
	for i in range(1, codes.size()):
		steps.append(steps[i - 1] + maxi(BattleCells.pitch_m(repo), __radius(repo, state, codes[i - 1]) + __radius(repo, state, codes[i])))
	var taken := __held_by_others(repo, state, codes)
	var point := ArmyRoute.pack_to_metres(repo, dest)
	var aside: Array = []
	for i in codes.size():
		out[codes[i]] = ArmyRoute.metres_to_pack(repo, point + Vector2i((arriving * (float(steps[i]) - float(steps[-1]) / 2.0)).round()))
	for code: String in codes:
		var place := ArmyRoute.pack_to_metres(repo, out[code])
		if ArmyGround.is_free(repo, taken, place, false, __radius(repo, state, code)):
			ArmyGround.take(taken, place, __radius(repo, state, code))
		else:
			aside.append(code)
	for code: String in aside:
		var place := __nearest_free(repo, taken, ArmyRoute.pack_to_metres(repo, out[code]), __radius(repo, state, code), arriving)
		ArmyGround.take(taken, place, __radius(repo, state, code))
		out[code] = ArmyRoute.metres_to_pack(repo, place)
	return out


## The free ground nearest to `place`, by steps of a quarter cell, in the line `across` or behind it: a
## place ahead would lie behind the units that arrive first. `place` itself when there is none in reach.
static func __nearest_free(repo: DataRepository, taken: Dictionary, place: Vector2i, radius: int, across: Vector2) -> Vector2i:
	@warning_ignore("integer_division")
	var step := BattleCells.cell_m(repo) / 4
	var behind := Vector2(-across.y, across.x)
	for k: int in range(1, int(repo.bal("army_slot_max_rings")) + 1):
		var best := ArmyGround.NONE
		for hex: Vector2i in ArmyGround.ring(k):
			var at := ArmyGround.slot_m(place, hex, step)
			if Vector2(at - place).dot(behind) >= -1.0 and ArmyGround.is_free(repo, taken, at, false, radius) \
					and (best == ArmyGround.NONE or MarchClearance.dist2(at, place) < MarchClearance.dist2(best, place)):
				best = at
		if best != ArmyGround.NONE:
			return best
	return place


## The unit vector along a line that faces the way from `a` to `b`, left to right.
static func __across(a: Vector2, b: Vector2) -> Vector2:
	var ahead := (b - a).normalized() if not b.is_equal_approx(a) else Vector2.UP
	return Vector2(-ahead.y, ahead.x)


static func __radius(repo: DataRepository, state: GameState, code: String) -> int:
	return ArmyGround.unit_radius(repo, Units.row(repo, code, state))


## The ground held by the units of the same realm that are not sent and stand still. A foe on the
## ground is not looked at: a place that moved aside for him would tell where he is.
static func __held_by_others(repo: DataRepository, state: GameState, codes: Array) -> Dictionary:
	var taken := ArmyGround.new_taken(repo)
	var realm := ArmySystem.realm_of(repo, codes[0], state)
	for row: Dictionary in MapRegiments.regiments_of(repo, realm, state):
		var code := String(row["regiment_code"])
		if not code in codes and ArmyRoute.order_of(repo, state, code) != ArmySystem.ORDER_MARCH:
			ArmyGround.take_unit(repo, state, taken, row)
	return taken
