class_name EnemyRelief
extends RefCounted
## A host comes to the help of a town of its realm that the crown besieges: the town is a target of its
## own kind (HostMind.KIND_RELIEF), weighed like any other, its defence the besiegers the host sees. The
## host marches on the nearest of them and meets them in the field.


## The besieged towns `host_code` could relieve: within `reach` metres of `from`, as EnemyTargets'
## candidates are, without their distances. `seen`: the crown's units the host sees.
static func candidates(repo: DataRepository, state: GameState, host_code: String, from: Vector2i, reach: int, seen: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var doctrine := HostMind.doctrine_of(repo, state, host_code)
	if not HostMind.KIND_RELIEF in doctrine.target_kinds:
		return out
	for town in besieged(repo, state, host_code):
		if not MapCoords.within_m(from, MapManors.town_point_m(repo, town), reach):
			continue
		var cell := MapManors.target_cell(repo, HostMind.KIND_RELIEF, town)
		var defence := 0
		for code: String in Siege.at_town(state, town).units:
			if code in seen:
				defence += ArmyPower.power(repo, state, code, "defend")
		var worth := int(round(ManorPrice.base_value_of(repo, state, cell))) if cell >= 0 else 0
		out.append({"kind": HostMind.KIND_RELIEF, "id": town, "cell": cell, "value": worth + doctrine.relief_bonus,
			"distance_days": -1, "defence": defence})
	return out


## The towns of `host_code`'s realm that the crown besieges, in code order.
static func besieged(repo: DataRepository, state: GameState, host_code: String) -> Array[String]:
	var out: Array[String] = []
	var columns := HostMind.regiments_of(state, host_code)
	var realm := Units.realm_of(repo, columns[0], state) if not columns.is_empty() else ""
	for id: String in state.sieges:
		if state.sieges[id].defender == realm and SiegeSystem.target_held(repo, state, HostMind.KIND_RELIEF, state.sieges[id].town):
			out.append(state.sieges[id].town)
	out.sort()
	return out


## Where `host_code` marches to relieve `town`: the besieging unit nearest to its slowest column, ties in
## code order; the town itself when nobody lies before it.
static func point_m(repo: DataRepository, state: GameState, host_code: String, town: String) -> Vector2i:
	var best := MapManors.town_point_m(repo, town)
	var rec := Siege.at_town(state, town)
	var anchor := EnemyTargets.anchor_of(repo, state, host_code)
	if rec == null or anchor == "":
		return best
	var from := Units.at_m(repo, state, anchor)
	var least := -1
	for code: String in SiegeGround.stationed(repo, state, Siege.of_town(state, town)):
		var at := Units.at_m(repo, state, code)
		var off := (at - from).length_squared()
		if least < 0 or off < least:
			least = off
			best = at
	return best
