class_name ArmySieges
extends RefCounted
## The king's own siege: what a regiment does each day under an area task of kind `siege`
## (ArmyTasks). It marches to a camp before the town, sits down there, and the town's record
## (Siege) opens with the first of its fellows to arrive. The siege's day is SiegeSystem's.


## A town the crown can be told to besiege: another realm's that it is at war with.
static func can_besiege(repo: DataRepository, state: GameState, realm: String, town: String) -> bool:
	var holder := MapOwnership.town_holder(repo, state, town)
	return holder != "" and RealmFeuds.new(repo).at_war(realm, holder)


## The order that `codes` besiege `town`: an area task whose circle is the town's own reach.
static func order_for(repo: DataRepository, state: GameState, codes: Array, town: String) -> ActionRequest:
	var at := MapManors.town_point_m(repo, town)
	return ActionRequest.make("ARMY_TASK", {
		"request_id": "siege:%s:%d" % [String(codes[0]), state.army_task_next_id], "kind": "siege", "unit_codes": codes,
		"center_x_m": at.x, "center_y_m": at.y, "radius_m": int(ArmyTerrain.town_reach_km(repo, repo.burgs[town]) * 1000.0),
		"known_target_id": town, "encounter_policy": ""})


## The tasks that have a unit besieging `town` or on the road to it, by id.
static func tasks_at(state: GameState, town: String) -> Array[ArmyTask]:
	var ids := state.army_tasks.keys()
	ids.sort()
	var out: Array[ArmyTask] = []
	for id: String in ids:
		var task := state.army_tasks[id]
		if task.live_units().any(func(code: String) -> bool:
				return ArmyTasks.besieging(state, code) == town and ArmyTasks.current(state, code) == task):
			out.append(task)
	return out


## The crown's records follow its orders: a unit whose newest order is no longer to besiege the town
## (recalled, sent elsewhere, gone) is in the siege no more, and one whose order is joins it, from the
## day the first of them has camped at the town, while the rest still march.
static func muster(repo: DataRepository, state: GameState) -> void:
	if state.army_tasks.is_empty():
		return
	var ordered: Dictionary[String, Array] = {}   # town -> the units told to besiege it, code order
	var codes: Array = state.regiments.keys()
	codes.sort()
	for code: String in codes:
		var town := ArmyTasks.besieging(state, code)
		if town != "":
			ordered.get_or_add(town, []).append(code)
	var player := repo.resolve_realm("player_realm")
	for id: String in state.sieges.keys():
		var rec: Siege = state.sieges[id]
		if rec.attacker != player or not state.army_tasks.has(rec.task_id):
			continue
		var told: Array = ordered.get(rec.town, [])
		if rec.units.any(func(code: String) -> bool: return not code in told):
			Siege.edit_of(state, id).keep_units(told)
	var towns := ordered.keys()
	towns.sort()
	for town: String in towns:
		var told: Array = ordered[town]
		var rec := Siege.at_town(state, town)
		if not can_besiege(repo, state, player, town) or (rec != null and rec.attacker != player) \
				or (rec == null and not told.any(func(code: String) -> bool: return SiegeGround.deployed_at(repo, state, code, town))) \
				or (rec != null and told.all(func(code: String) -> bool: return code in rec.units)):
			continue
		var opened := SiegeOpening.open_units(repo, state, town, player, told, ArmyTasks.current(state, String(told[0])).id)
		assert(opened != "")


## The day of `code` under `task`, whose newest order to it is to besiege `town`; both are taken to
## write. In a battle, or leaving one, it does nothing for the siege.
static func day(repo: DataRepository, state: GameState, task: ArmyTask, code: String, town: String) -> void:
	var member := task.units[code]
	if member.phase in [ArmyTask.Member.DONE, ArmyTask.Member.FAILED]:
		return
	var entry := Regiment.edit_of(state, code)
	if Battle.of(state, code) != null or entry.tie.battle_retreat or entry.tie.disengaging != 0:
		if Msg.is_blank(member.reason):   # the order found it so: it sets out when that is over
			__say(member, ArmyTask.Member.TRAVELLING, Msg.make("army.task.siege_travelling", {"town": town}))
		return
	if not can_besiege(repo, state, repo.resolve_realm("player_realm"), town):
		__end(repo, state, task, code, town)
		return
	var rec := Siege.at_town(state, town)
	if rec != null and rec.attacker != repo.resolve_realm("player_realm"):
		ArmyTasks.stop_travel(state, code)
		__say(member, ArmyTask.Member.FAILED, Msg.make("army.task.siege_anothers", {"town": town}))
		return
	var to := MapManors.town_point_m(repo, town)
	if rec != null and code == __entering(repo, state, rec):
		# nobody is left to defend it: one regiment goes in at the gate
		if entry.at() != to and not (entry.order == ArmySystem.ORDER_GARRISON and CampSlots.in_reach(repo, town, entry.at())):
			__march(repo, state, task, code, entry, to)
			__say(member, ArmyTask.Member.TRAVELLING, Msg.make("army.task.siege_entering", {"town": town}))
		return
	if SiegeGround.deployed_at(repo, state, code, town):
		entry.march.unset("travel_task_id")
		__say(member, ArmyTask.Member.BESIEGING, Msg.make("army.task.besieging", {"town": town}))
		return
	var camp := __camp_for(repo, state, task, code, entry, town)
	if camp == CampSlots.NONE:
		ArmyTasks.stop_travel(state, code)
		__say(member, ArmyTask.Member.FAILED, Msg.make("army.task.siege_unreachable", {"town": town}))
		return
	if __kept_out_by_a_fellow(repo, state, entry, town):
		ArmyGround.put(entry, camp)
		entry.march.unset("travel_task_id")
		__say(member, ArmyTask.Member.BESIEGING, Msg.make("army.task.besieging", {"town": town}))
		return
	__march(repo, state, task, code, entry, camp)
	__say(member, ArmyTask.Member.TRAVELLING, Msg.make("army.task.siege_travelling", {"town": town}))


## Whether the unit was halted on the road by one that already besieges `town`: where a town has a
## single road, the first camp on it would keep all who come after out of the siege. It takes its camp
## round the town then, as a host's column does (ArmyMarch.spread_foe).
static func __kept_out_by_a_fellow(repo: DataRepository, state: GameState, entry: Regiment, town: String) -> bool:
	var before := entry.march.halted_by
	return entry.order == ArmySystem.ORDER_GARRISON and before != "" and ArmyTasks.besieging(state, before) == town \
		and SiegeGround.deployed_at(repo, state, before, town)


## The town is no enemy's now. Where the crown has taken it, those who stand before it camp by it,
## its garrison, and those still on the road come on.
static func __end(repo: DataRepository, state: GameState, task: ArmyTask, code: String, town: String) -> void:
	var player := repo.resolve_realm("player_realm")
	if not ArmySeats.holds(repo, state, player, town):
		ArmyTasks.stop_travel(state, code)
		__say(task.units[code], ArmyTask.Member.DONE, Msg.make("army.task.siege_over", {"town": town}))
		return
	Regiment.edit_of(state, code).march.unset("travel_task_id")
	if SiegeGround.deployed_at(repo, state, code, town):
		ArmyGround.camp_by(repo, state, code, town)
	__say(task.units[code], ArmyTask.Member.DONE, Msg.make("army.task.siege_won", {"town": town}))


static func __say(member: ArmyTask.Member, phase: String, reason: Variant) -> void:
	member.phase = phase
	member.reason = reason


static func __march(repo: DataRepository, state: GameState, task: ArmyTask, code: String, entry: Regiment, to: Vector2i) -> void:
	entry.march.travel_task_id = task.id
	if entry.order != ArmySystem.ORDER_MARCH or __bound_for(entry) != to:
		BattleTaskSystem.aim(repo, state, code, entry, to)


static func __bound_for(entry: Regiment) -> Vector2i:
	return Vector2i(entry.dest_x_m, entry.dest_y_m)


## The unit of `rec` that goes in at the gate of a town nobody fit defends: the nearest to it that
## fights nowhere, ties in code order. "" while it is defended.
static func __entering(repo: DataRepository, state: GameState, rec: Siege) -> String:
	if SiegeSystem.garrison_fit(repo, state, rec.town) > 0:
		return ""
	var point := MapManors.town_point_m(repo, rec.town)
	var nearest := ""
	var best := 0
	for code in rec.units:
		if ArmySystem.fit_count(repo, state, code) <= 0 or Battle.of(state, code) != null \
				or state.regiments[code].tie.disengaging != 0:
			continue
		var away := MapCoords.dist2(Units.at_m(repo, state, code), point)
		if nearest == "" or away < best:
			nearest = code
			best = away
	return nearest


## Where `code` camps before `town`: the place it already marches to while that is free, else the free
## slot nearest to it round the town, within the besiegers' ring (army_spread_reach_m). NONE when no
## way leads to one.
static func __camp_for(repo: DataRepository, state: GameState, task: ArmyTask, code: String, entry: Regiment, town: String) -> Vector2i:
	var here := entry.at()
	var point := MapManors.town_point_m(repo, town)
	var reach := int(repo.bal("army_spread_reach_m"))
	var arm := Units.arm_of(repo, Units.row(repo, code, state))
	var taken := ArmyGround.held_taken(repo, state, code)
	if entry.order == ArmySystem.ORDER_MARCH and entry.march.travel_task_id == task.id \
			and MapCoords.within_m(__bound_for(entry), point, reach) \
			and CampSlots.is_free(repo, taken, __bound_for(entry), true, CampSlots.arm_radius(repo, arm)):
		return __bound_for(entry)
	var grid := MarchPath.of_pack(repo)
	for any_terrain: bool in [false, true]:
		var slot := CampSlots.free_slot(repo, point, arm, taken, town, any_terrain, here, 0, reach)
		if slot != CampSlots.NONE and (grid == null or grid.joins(here, slot)):
			return slot
	return CampSlots.NONE
