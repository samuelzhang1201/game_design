class_name BattleTaskSystem
extends RefCounted

## The tasks of single units in battle (UnitTasks): ActionSystem and the couriers own dispatch, costs
## and actual arrival. A receipt never moves a unit or starts a second simulation clock.

## A task asked for: the one given, now or by the same request before, or why there is none.
class Issued:
	extends Answer

	var task: UnitTask = null


	func _init(given: UnitTask = null) -> void:
		task = given


	static func refused(why: Variant) -> Issued:
		var issued := Issued.new()
		issued.error = why
		return issued


## The task `unit` acts on, null for none. To read; a writer takes it from UnitTasks.edit_of.
static func current(state: GameState, unit: String) -> UnitTask:
	var tasks: UnitTasks = state.unit_tasks.get(unit)
	return tasks.current() if tasks != null else null


## Resolve received tasks through existing combat and withdrawal effects.
static func combat_action(repo: DataRepository, state: GameState, battle: Battle, unit: String) -> UnitAction:
	var side := BattleRules.side_of(battle, unit)
	var fallback := BattleOrders.kind(battle, side)
	var result := UnitAction.make(fallback, Msg.make("battle.reason.side_action", {"action": BattleOrders.word(repo, fallback)}))
	var held := Units.record(state, unit)
	var hold_battle := held.tie.living_hold_battle if held != null else -1
	if hold_battle >= 0 and BattleSystem.canonical(state, hold_battle) == battle.id:
		result = UnitAction.make("hold", Msg.make("battle.reason.detachment_holds"))
		result.living_hold = true
	if side == "":
		return result
	if fallback == "retreat" or battle.flight.routed_side == side \
			or (held != null and held.tie.battle_retreat):
		result.kind = "retreat"
		result.reason = Msg.make("battle.reason.withdrawal_first")
		return result
	var standing: Variant = BattleDeployment.standing_off(repo, state, battle, unit)
	if not Msg.is_blank(standing):
		var waiting := UnitAction.make("hold", standing)
		waiting.standoff = true
		return waiting
	var tactic := BattleTacticUse.of(battle, unit)
	if tactic != "" and not result.living_hold:
		result = BattleTacticUse.action(repo, state, battle, unit)
	var given := current(state, unit)
	if given == null or (tactic != "" and not given.request.task in BattleTacticUse.TASKS_LEFT):
		return result
	var request := given.request
	if given.is_flank() and request.target_unit != "" \
			and given.status in [UnitTask.RECEIVED, UnitTask.SEARCH_FAILED, UnitTask.COMPLETED]:
		var paused := given.status != UnitTask.RECEIVED or not _interceptors(repo, state, battle, unit, request).is_empty() \
			or BattleSystem.canonical(state, request.battle_id) != battle.id
		if paused:
			return UnitAction.make("hold", Msg.make("battle.reason.flank_holds") if given.status == UnitTask.RECEIVED else given.reason,
				request.id)
	if not given.status in [UnitTask.RECEIVED, UnitTask.BOUNDED]:
		return result
	if BattleSystem.canonical(state, request.battle_id) != battle.id:
		return result
	if given.status == UnitTask.BOUNDED:
		return UnitAction.make("hold", Msg.make("army.task.pursuit_bound_reached", {"why": given.reason}), request.id)
	var action := __action_of(repo, request)
	if not action in ["attack", "charge", "hold", "retreat", "pursue"]:
		return result
	result = UnitAction.make("hold", Msg.make("battle.reason.task_received", {"task": BattleOrders.word(repo, request.task)}), request.id)
	var target := request.target_unit
	var legal := BattleRules.legal_actions(repo, state, battle.id, side, unit, target)
	if not action in legal or not Units.can_fight(repo, state, unit) \
			or Units.record(state, unit).tie.captured:
		result.reason = Msg.make("battle.reason.task_barred")
		return result
	if request.source == "player" and (ArmySystem.is_foe(state, unit) \
			or ArmySystem.realm_of(repo, unit, state) != repo.resolve_realm("player_realm")):
		result.reason = Msg.make("battle.reason.task_not_ours")
		return result
	if target != "" and (BattleRules.side_of(battle, target) != ("def" if side == "att" else "att") \
			or not Units.can_fight(repo, state, target) \
			or Units.record(state, target).tie.captured):
		result.reason = Msg.make("battle.reason.task_no_enemy")
		return result
	if action == "pursue":
		var opponents: Array = battle.side("def" if side == "att" else "att").units if target == "" else [target]
		var withdrawing := false
		for enemy: String in opponents:
			if Units.can_fight(repo, state, enemy) \
					and not Units.record(state, enemy).tie.captured \
					and (BattleOrders.kind(battle, "def" if side == "att" else "att") == "retreat" \
					or Units.record(state, enemy).tie.battle_retreat):
				withdrawing = true
		if not withdrawing:
			result.reason = Msg.make("battle.reason.task_none_withdrawing")
			return result
		result.pursuit = UnitAction.Pursuit.new()
		result.pursuit.pursuit_target = target
		result.pursuit.pursuit_region = request.region
	result.kind = action if action in ["hold", "retreat"] else "attack"
	if result.kind == "attack" and not "attack" in legal:
		result.stand(Msg.make("battle.reason.task_attack_barred"))
	return result


## The foes that keep a unit from its flank: on the way to it, in another battle, those within
## contact of it; in the battle itself the one that stands face to face with it. The target is none.
static func _interceptors(repo: DataRepository, state: GameState, battle: Battle, unit: String, request: UnitTask.Request) -> Array:
	var side := BattleRules.side_of(battle, unit)
	if side == "":
		return []
	var target := request.target_unit
	var near: Array = [BattleLines.opposite(battle, unit)]
	if BattleSystem.canonical(state, request.battle_id) != battle.id:
		near = battle.side("def" if side == "att" else "att").units.filter(func(enemy: String) -> bool:
			return Units.within(Units.at_m(repo, state, unit), Units.at_m(repo, state, enemy), int(repo.bal("battle_contact_km") * 1000)))
	var out := near.filter(func(enemy: String) -> bool:
		return enemy != "" and enemy != target and BattleEngagement.stands(repo, state, battle, enemy))
	out.sort()
	return out


## The units of a battle that go for a foe's flank today, code -> that foe.
static func flanking(repo: DataRepository, state: GameState, battle: Battle) -> Dictionary:
	var out := {}
	for code: String in battle.att.units + battle.def.units:
		var action := BattleRounds.unit_action(repo, state, battle, code)
		var task := task_by_id(state, action.task_id)
		if action.kind == "attack" and task != null and task.is_flank() and task.request.target_unit != "":
			out[code] = task.request.target_unit
	return out


## A fight of the day was fought: a unit whose task was the flank it struck there has made its
## contact, and never circles for it again.
static func note_flank(state: GameState, pair: LinePair) -> void:
	for side: String in BattleSystem.SIDES:
		for unit in pair.flank(side):
			var task := current(state, unit)
			if task == null or task.status != UnitTask.RECEIVED or not task.is_flank() \
					or task.request.target_unit != pair.faced(side):
				continue
			task = UnitTasks.edit_of(state, unit).current()
			if task.flank == null:
				task.flank = UnitTask.Flank.new()
			task.flank.phase = "contact"


## Save obstruction transitions once, outside read-only action/strength queries.
## A pending round keeps both its action and this receipt frozen through retries.
static func note_interception(repo: DataRepository, state: GameState, battle: Battle, unit: String) -> void:
	var task := current(state, unit)
	if task == null or task.status != UnitTask.RECEIVED or not task.is_flank() or task.request.target_unit == "":
		return
	var enemies := _interceptors(repo, state, battle, unit, task.request) if battle != null else []
	var was: Array = task.obstruction.units if task.obstruction != null and task.obstruction.active else []
	if enemies == was:
		return
	var reason := Msg.make("army.task.flank_obstructed", {"items": enemies.map(
		func(code: String) -> Dictionary: return Msg.make("words.regiment", {"regiment": code}))}) if not enemies.is_empty() else Msg.make("army.task.interception_cleared")
	task = UnitTasks.edit_of(state, unit).current()
	task.obstruction = UnitTask.Obstruction.new()
	task.obstruction.active = not enemies.is_empty()
	task.obstruction.units = enemies
	task.obstruction.battle_id = battle.id if battle != null else -1
	task.obstruction.day = state.absolute_day()
	task.obstruction.reason = reason
	task.turn(UnitTask.RECEIVED, reason, state.absolute_day())


## The unit whose task `id` is; "" for none.
static func __unit_of(state: GameState, id: String) -> String:
	for unit: String in state.unit_tasks:
		if (state.unit_tasks[unit] as UnitTasks).orders.has(id):
			return unit
	return ""


## The task `id` of any unit, null for none. To read, as `current`.
static func task_by_id(state: GameState, id: String) -> UnitTask:
	var unit := __unit_of(state, id)
	return (state.unit_tasks[unit] as UnitTasks).orders[id] if unit != "" else null


## The task `id`, which there is, for the one who writes it.
static func edit_task(state: GameState, id: String) -> UnitTask:
	return UnitTasks.edit_of(state, __unit_of(state, id)).orders[id]


## Whether `unit` stands in one of the provinces `region` names ("a|b"); "" names them all.
static func in_region(repo: DataRepository, state: GameState, unit: String, region: String) -> bool:
	return region == "" or ArmyTerrain.province_of(repo, state, Units.row(repo, unit, state)) in region.split("|")


static func _format_error(order: Dictionary) -> Dictionary:
	for field: Variant in order:
		if not field is String:
			return Msg.make("order.refused.unit_task_field_name_not_text")
		if not field in UnitTask.Request.ALWAYS:
			return Msg.make("order.refused.unit_task_unknown_field", {"field": String(field)})
		if field == "battle_id":
			if not order[field] is int or int(order[field]) < 0:
				return Msg.make("order.refused.unit_task_bad_battle_id")
		elif field == "max_route_m":
			if not order[field] is int or int(order[field]) < 0:
				return Msg.make("order.refused.unit_task_bad_route_bound")
		elif not order[field] is String:
			return Msg.make("order.refused.unit_task_field_not_text", {"field": String(field)})
	return Msg.ok()


static func _refusal(repo: DataRepository, state: GameState, request: UnitTask.Request, target_observed := true) -> Dictionary:
	var unit := request.unit
	var battle := BattleSystem.battle_by_id(state, request.battle_id)
	var side := BattleRules.side_of(battle, unit)
	if request.id == "":
		return Msg.make("order.refused.unit_task_no_request_id")
	if battle == null or side == "":
		return Msg.make("order.refused.unit_task_unit_left")
	var entry := Units.record(state, unit)
	if not Units.can_fight(repo, state, unit) or entry.tie.captured:
		return Msg.make("order.refused.unit_task_unit_cannot_fight")
	if request.task == "cancel":
		if request.source != "player" or not state.regiments.has(unit) or ArmySystem.is_foe(state, unit) \
				or ArmySystem.realm_of(repo, unit, state) != repo.resolve_realm("player_realm"):
			return Msg.make("order.refused.unit_task_cancel_not_crown")
		if request.formation != "" or request.target_unit != "" or request.issuer != "" \
				or request.max_route_m != 0 or request.region != "":
			return Msg.make("order.refused.unit_task_cancel_extra")
		return Msg.ok()
	if not repo.battle_behaviors.has(request.task):
		return Msg.make("order.refused.unit_task_unknown_task")
	if BattleTacticUse.of(battle, unit) != "" and not request.task in BattleTacticUse.TASKS_LEFT:
		return Msg.make("order.refused.unit_task_tactic_set")
	if request.formation != "":
		var why := BattleFormation.refusal(repo, state, request.battle_id, side, request.formation, unit)
		if not Msg.is_ok(why):
			return why
	var action := __action_of(repo, request)
	if (request.max_route_m != 0 or request.region != "") and action != "pursue":
		return Msg.make("order.refused.unit_task_bounds_not_pursuit")
	for code in request.regions():
		if not repo.provinces.has(code):
			return Msg.make("order.refused.unit_task_unknown_region_province", {"code": code})
	var source := request.source
	if source == "player":
		if not state.regiments.has(unit) or ArmySystem.is_foe(state, unit) \
				or ArmySystem.realm_of(repo, unit, state) != repo.resolve_realm("player_realm"):
			return Msg.make("order.refused.unit_task_not_crowns_unit")
	elif source == "general":
		var issuer := request.issuer
		if issuer == "" or issuer != battle.side(side).commander:
			return Msg.make("order.refused.unit_task_not_general")
		var eligible := false
		for member: String in battle.side(side).units:
			if Units.can_fight(repo, state, member) \
					and not Units.record(state, member).tie.captured \
					and MilitaryCommanders.eligible_for_unit(repo, state, member, issuer) \
					and UnitRoster.commander_of(state, member) == issuer:
				eligible = true
		if not eligible:
			return Msg.make("order.refused.unit_task_general_gone")
		var active := current(state, unit)
		if active != null and active.request.source == "player":
			return Msg.make("order.refused.unit_task_general_over_crown")
		# shortcut: accept only royal pursuit until contact-plan authority has a validated delivery path.
		if action == "pursue":
			return Msg.make("order.refused.unit_task_pursuit_needs_royal")
	else:
		return Msg.make("order.refused.unit_task_local_commander")
	var target := request.target_unit
	if target != "":
		var target_side := BattleRules.side_of(battle, target)
		if target_side == "" or target_side == side:
			return Msg.make("order.refused.unit_task_target_gone")
		if target_observed and (not Units.can_fight(repo, state, target) \
				or Units.record(state, target).tie.captured):
			return Msg.make("order.refused.unit_task_target_gone")
	if not action in BattleRules.legal_actions(repo, state, battle.id, side, unit, target):
		return Msg.make("order.refused.unit_task_forbidden")
	if battle.flight.routed_side == side and action != "retreat":
		return Msg.make("order.refused.unit_task_routed")
	return Msg.ok()


static func refusal_of(repo: DataRepository, state: GameState, raw: Dictionary, target_observed := true) -> Dictionary:
	var why := _format_error(raw)
	if not Msg.is_ok(why):
		return why
	return _refusal(repo, state, UnitTask.Request.of_row(raw), target_observed)


static func invalidate_task(state: GameState, id: String, reason: Variant) -> void:
	var task := task_by_id(state, id)
	if task != null and task.status == UnitTask.PENDING:
		edit_task(state, id).turn(UnitTask.INVALID, reason, state.absolute_day())


## The unit's battle tasks end (its house sent it home): its current task is
## cancelled with `reason` and one still riding to it is invalid.
static func clear(state: GameState, unit: String, reason: Variant) -> void:
	if not state.unit_tasks.has(unit):
		return
	var tasks := UnitTasks.edit_of(state, unit)
	var ids := tasks.orders.keys()
	ids.sort()
	for id: String in ids:
		var task := tasks.orders[id]
		if task.status == UnitTask.PENDING:
			task.turn(UnitTask.INVALID, reason, state.absolute_day())
		elif id == tasks.current_id:
			task.turn(UnitTask.CANCELLED, reason, state.absolute_day())
	tasks.current_id = ""


## `raw`: a UnitTask.Request's fields, as an order's params name them (ActionValidators.task_warrant).
static func issue_task(repo: DataRepository, state: GameState, raw: Dictionary) -> Issued:
	var why := _format_error(raw)
	if not Msg.is_ok(why):
		return Issued.refused(why)
	var request := UnitTask.Request.of_row(raw)
	var old := task_by_id(state, request.id)
	if old != null:
		return Issued.new(old) if old.request.to_dict() == request.to_dict() \
			else Issued.refused(Msg.make("order.refused.request_id_reused_unit_task"))
	why = _refusal(repo, state, request)
	if not Msg.is_ok(why):
		return Issued.refused(why)
	if not state.unit_tasks.has(request.unit):
		state.unit_tasks[request.unit] = UnitTasks.new()
	return Issued.new(UnitTasks.edit_of(state, request.unit).give(request, Msg.make("army.task.awaits_delivery"), state.absolute_day()))


## The task `id` reaches its unit: it takes the place of the one before, or is set aside or found
## void. The task as it then stands, null for none.
static func deliver_task(repo: DataRepository, state: GameState, id: String) -> UnitTask:
	var task := task_by_id(state, id)
	if task == null or task.status != UnitTask.PENDING:
		return task
	var request := task.request
	var today := state.absolute_day()
	var tasks := UnitTasks.edit_of(state, request.unit)
	task = tasks.orders[id]
	if task.sequence <= (tasks.player_received_sequence if request.source == "player" else tasks.received_sequence):
		task.turn(UnitTask.SUPERSEDED, Msg.make("army.task.newer_arrived"), today)
		return task
	var why := _refusal(repo, state, request)
	if not Msg.is_ok(why):
		task.turn(UnitTask.INVALID, why, today)
		return task
	var previous := tasks.current()
	var goes_on := previous != null and __same_aim(state, previous.request, request)
	var pursuit: UnitTask.Pursuit = null
	var bound: Variant = ""
	if goes_on and previous.pursuit != null and previous.status in [UnitTask.RECEIVED, UnitTask.BOUNDED] \
			and previous.request.max_route_m == request.max_route_m and previous.request.region == request.region:
		pursuit = previous.pursuit.clone()
		if previous.status == UnitTask.BOUNDED:
			bound = previous.reason
	if goes_on and previous.status == UnitTask.RECEIVED and request.task == "flank" and previous.has_struck():
		task.flank = previous.flank.clone()
	var cancelling := request.task == "cancel"
	if previous != null:
		previous.turn(UnitTask.CANCELLED if cancelling else UnitTask.REPLACED,
			Msg.make("army.task.cancelled_by_crown") if cancelling else Msg.make("army.task.replaced"), today)
	tasks.current_id = "" if cancelling else id
	tasks.received_sequence = maxi(tasks.received_sequence, task.sequence)
	if request.source == "player":
		tasks.player_received_sequence = task.sequence
	task.turn(UnitTask.RECEIVED, Msg.make("army.task.cancel_received") if cancelling else \
		Msg.make("army.task.primary_received"), today)
	if not cancelling and __is_pursuit(repo, request):
		var here := Units.record(state, request.unit)
		task.pursuit = pursuit if pursuit != null else UnitTask.Pursuit.new(here.at() if here != null else Vector2i.ZERO)
		if not Msg.is_blank(bound):
			task.turn(UnitTask.BOUNDED, bound, today)
	return task


## Whether `now` asks again what `before` asked: the same task against the same foe in the same battle.
static func __same_aim(state: GameState, before: UnitTask.Request, now: UnitTask.Request) -> bool:
	return before.task == now.task and before.target_unit == now.target_unit \
		and BattleSystem.canonical(state, before.battle_id) == BattleSystem.canonical(state, now.battle_id)


## What `request`'s task does in a round, "" for one the table lacks.
static func __action_of(repo: DataRepository, request: UnitTask.Request) -> String:
	return repo.battle_behaviors[request.task].legal_action if repo.battle_behaviors.has(request.task) else ""


static func __is_pursuit(repo: DataRepository, request: UnitTask.Request) -> bool:
	return __action_of(repo, request) == "pursue"


## Pure movement preview, shared by ordinary travel and clearance halts. Limit
## the actual detoured polyline before publishing a stop, never move a receipt.
static func pursuit_walk(repo: DataRepository, state: GameState, unit: String,
		entry: Regiment, here: Vector2i, path: Array, step: int) -> MarchWalk:
	var task := current(state, unit)
	var active := task != null and task.status == UnitTask.RECEIVED and task.pursuit != null \
		and not entry.tie.battle_retreat and entry.tie.disengaging != 1 \
		and (task.request.max_route_m > 0 or task.request.region != "")
	var walked := MarchRoute.walk(here, path, step)
	walked.limited = active
	if not active:
		return walked
	var farthest := task.request.max_route_m
	var remaining := farthest - task.pursuit.route_m
	var limit := mini(step, ceili(MarchRoute.length_from(here, path)))
	var reason: Variant = ""
	if farthest > 0 and remaining <= limit:
		limit = maxi(remaining, 0)
		reason = Msg.make("army.task.pursuit_farthest", {"metres": farthest})
	var region := task.request.region
	if region != "":
		var exit_m := MarchPath.region_exit(repo, state, here, path, region)
		if exit_m >= 0.0 and exit_m <= float(limit):
			limit = mini(limit, ceili(exit_m))
			reason = Msg.make("army.task.pursuit_region_edge")
	# Rounding a diagonal stop can add a metre or cross a slanting boundary.
	# Retreat toward the previous whole-metre route position until both fit.
	var allowance := limit
	while true:
		walked = MarchRoute.walk(here, path, limit)
		var actual := walked.metres_from(here)
		var exit_m := MarchPath.region_exit(repo, state, here, walked.passed + [walked.at], region) if region != "" else -1.0
		if limit == 0 or (actual <= allowance and exit_m < 0.0):
			break
		limit -= 1
	walked.stopped_by = reason
	walked.limited = true
	return walked


## Credit metres a unit really walked to its received pursuit and check the
## bounds (route metres, region). True when the task became `bounded` now: a
## marching unit then halts where it stands (BattleContacts.halt).
static func credit_pursuit(repo: DataRepository, state: GameState, unit: String, metres: int, boundary_reason: Variant = "") -> bool:
	var task := current(state, unit)
	if task == null or task.status != UnitTask.RECEIVED or task.pursuit == null:
		return false
	if metres > 0:
		task = UnitTasks.edit_of(state, unit).current()
		task.pursuit.route_m += metres
	var why: Variant = boundary_reason
	var limit := task.request.max_route_m
	if Msg.is_blank(why) and limit > 0 and task.pursuit.route_m >= limit:
		why = Msg.make("army.task.pursuit_farthest", {"metres": task.pursuit.route_m})
	if Msg.is_blank(why) and not in_region(repo, state, unit, task.request.region):
		why = Msg.make("army.task.pursuit_region_edge_at", {"at": ArmyTerrain.province_of(repo, state, Units.row(repo, unit, state))})
	if Msg.is_blank(why):
		return false
	UnitTasks.edit_of(state, unit).current().turn(UnitTask.BOUNDED, why, state.absolute_day())
	var marching := Units.record(state, unit)
	if marching != null and marching.order == ArmySystem.ORDER_MARCH:
		BattleContacts.halt(state, unit)
	var entry := Regiment.edit_of(state, unit)
	if entry != null:
		ArmyRoute.clear_route(entry)
		ArmyRoute.drop_hold(entry)
		entry.march.departure = null
	return true


## Whether the pursuit `unit` is on has gone as far as it may.
static func is_bounded(state: GameState, unit: String) -> bool:
	var task := current(state, unit)
	return task != null and task.status == UnitTask.BOUNDED


## Whether it is a flank or a pursuit with a designated enemy that is still received: the kinds that
## follow the known target.
static func _tracks(repo: DataRepository, task: UnitTask) -> bool:
	return task != null and task.status == UnitTask.RECEIVED and task.request.target_unit != "" \
		and (task.is_flank() or __is_pursuit(repo, task.request))


## A received pursuit following a target it knows: the gait's `pursuit` reason.
static func pursuing(repo: DataRepository, state: GameState, unit: String) -> bool:
	var task := current(state, unit)
	return _tracks(repo, task) and __is_pursuit(repo, task.request) \
		and task.track != null and task.track.phase == UnitTask.Track.FOLLOW


## Once a day, before the march freezes: each crown unit with a received flank
## or pursuit task, in no battle, marches at its target as the unit's OWN sight
## knows it (the target within player_sight_km of the recipient, men under
## arms), else at the last point it saw; on that point it searches for
## battle_search_days, a sighting within battle_search_range_m of the point
## resuming the follow; a search past its days ends the task (search_failed)
## and the unit halts. Never reads GameState.sightings or a hidden position.
static func track_day(repo: DataRepository, state: GameState) -> void:
	var today := state.absolute_day()
	var sight := Sighting.sight_m(repo)
	var codes: Array = state.unit_tasks.keys()
	codes.sort()
	for unit: String in codes:
		if not _tracks(repo, current(state, unit)) or not state.regiments.has(unit) or ArmySystem.is_foe(state, unit) \
				or ArmySystem.realm_of(repo, unit, state) != repo.resolve_realm("player_realm") \
				or BattleSystem.battle_of(state, unit) != null:
			continue
		note_interception(repo, state, null, unit)
		var entry := Units.record(state, unit)
		if entry.tie.captured or not Units.can_fight(repo, state, unit):
			continue
		var track := current(state, unit).track
		if track != null and track.done_day == today:
			continue
		var task := UnitTasks.edit_of(state, unit).current()
		track = task.track
		var here := entry.at()
		var target_code := task.request.target_unit
		var target := Units.record(state, target_code)
		var there := target.at() if target != null else Vector2i.ZERO
		var seen := target != null and Sighting.men_of(repo, state, target_code) > 0 \
			and (there - here).length_squared() <= sight * sight
		if seen and track != null and track.phase == UnitTask.Track.SEARCH:
			var range_m := int(repo.bal("battle_search_range_m"))
			seen = (there - track.at()).length_squared() <= range_m * range_m
		if seen:
			if task.is_flank() and (not Units.can_fight(repo, state, target_code) or target.tie.captured):
				task.turn(UnitTask.COMPLETED, Msg.make("army.task.enemy_cannot_fight"), today)
				BattleContacts.halt(state, unit)
				continue
			task.track = UnitTask.Track.new(there, today)
			if task.is_flank():
				snapshot_flank(repo, state, unit, task)
				_aim_flank(repo, state, unit, task)
			else:
				aim(repo, state, unit, entry, there)
		elif track != null and track.phase == UnitTask.Track.FOLLOW:
			track.done_day = today
			var arrived := _aim_flank(repo, state, unit, task) if task.is_flank() else here == track.at()
			if arrived and Units.record(state, unit).order != ArmySystem.ORDER_MARCH:   # read again: the flank's aim writes
				track.phase = UnitTask.Track.SEARCH
				track.search_until_day = today + int(repo.bal("battle_search_days"))
			elif not task.is_flank():
				aim(repo, state, unit, entry, track.at())
		elif track != null and today > track.search_until_day:
			task.turn(UnitTask.SEARCH_FAILED, Msg.make("army.task.search_found_nothing"), today)
			BattleContacts.halt(state, unit)


## March the unit at `to`. A unit already marching is re-aimed in place (its
## packing, if any, is not restarted); a standing one is ordered as any local
## march is.
static func aim(repo: DataRepository, state: GameState, unit: String, entry: Regiment, to: Vector2i) -> void:
	if entry.order == ArmySystem.ORDER_MARCH:
		ArmyRoute.aim_entry(repo, Regiment.edit_of(state, unit), to, ArmyRoute.is_naval(repo, state, unit))
	elif entry.at() != to:
		ArmyRoute.set_march_m(repo, state, unit, to)


## Only the recipient's own sight publishes target geometry into its saved task: `task`, taken to write.
static func snapshot_flank(repo: DataRepository, state: GameState, unit: String, task: UnitTask) -> void:
	var target := task.request.target_unit
	var entry := Units.record(state, target)
	if entry == null or Sighting.men_of(repo, state, target) <= 0:
		return
	var here := Units.at_m(repo, state, unit)
	var there := Units.at_m(repo, state, target)
	var sight := Sighting.sight_m(repo)
	if here.distance_squared_to(there) > sight * sight:
		return
	var battle := BattleSystem.battle_of(state, target)
	if task.flank == null:
		task.flank = UnitTask.Flank.new()
	var previous := task.flank.known
	var facing := (entry.facing_deg if entry.facing_deg >= 0 or previous == null else previous.facing_deg) if battle == null \
		else BattleDeployment.facing(repo, state, battle, target)
	if entry.facing_deg < 0 and battle == null and previous != null:
		var observed := there - previous.at()
		if observed != Vector2i.ZERO:
			facing = WarFront.facing_deg(Vector2(observed))
	@warning_ignore("integer_division")
	var half := BattleCells.cell_m(repo) / 2
	task.flank.sight(UnitTask.Foe.new(there, maxi(facing, 0), half))


## Two outboard approaches. Every leg uses the terrain router, then rejects its
## unreachable straight-line fallback and shortcuts through the known enemy.
static func flank_route(repo: DataRepository, here: Vector2i, known: UnitTask.Foe) -> Array:
	var centre := known.at()
	var face := WarFront.facing_vector(known.facing_deg)
	var across := Vector2(-face.y, face.x)
	var radius := known.radius_m + known.own_radius_m + int(repo.bal("battle_group_contact_m"))
	var forward := Vector2(here - centre).dot(face)
	var bypass := maxf(absf(forward), float(radius)) * (-1.0 if forward < 0.0 else 1.0)
	var grid := MarchPath.of_pack(repo)
	var points := MarchRoute.from_pairs(known.points_m)
	if points.is_empty():
		return []
	var reach := float(known.piece_radius_m + known.own_radius_m + int(repo.bal("battle_group_contact_m")))
	var best: Array = []
	var length := INF
	for sign_: int in [1, -1]:
		var edge: Vector2i = points[0]
		for point: Vector2i in points:
			if Vector2(point - centre).dot(across) * float(sign_) > Vector2(edge - centre).dot(across) * float(sign_):
				edge = point
		var to := edge + Vector2i((across * reach * float(sign_)).round())
		var outside := centre + Vector2i((across * float(radius * sign_)).round())
		var stage := outside + Vector2i((face * bypass).round())
		var align := outside + Vector2i((face * Vector2(edge - centre).dot(face)).round())
		var outward := centre + Vector2i((face * bypass + across * Vector2(here - centre).dot(across)).round())
		var path: Array = []
		var previous := here
		var valid := true
		var corners: Array = [outward, stage, align, to]
		# Already outboard: stay on that side instead of walking back to staging.
		if Vector2(here - centre).dot(across) * float(sign_) >= float(radius):
			corners = [to]
		for corner: Vector2i in corners:
			if corner == previous:
				continue
			if grid != null and (corner.x < 0 or corner.y < 0 or corner.x >= grid.cols * grid.cell_m \
					or corner.y >= grid.rows * grid.cell_m or not grid.joins(previous, corner)):
				valid = false
				break
			var leg: Array = [corner] if grid == null else grid.road(previous, corner)
			for point: Vector2i in leg:
				if grid != null and not grid.clear(previous, point, [grid.cell_of(here)]):
					valid = false
				for enemy: Vector2i in points:
					if Geometry2D.get_closest_point_to_segment(Vector2(enemy), Vector2(previous), Vector2(point)).distance_to(Vector2(enemy)) < reach - 1.0:
						valid = false
						break
				if not valid:
					break
				path.append(point)
				previous = point
			if not valid:
				break
		if valid and MarchRoute.length_from(here, path) < length:
			best = path
			length = MarchRoute.length_from(here, path)
	return best


## The way that is left round the foe of the flank `task`, taken to write; empty when there is none.
static func _flank_path(repo: DataRepository, state: GameState, unit: String, task: UnitTask) -> Array:
	var flank := task.flank
	if flank == null or flank.known == null:
		return []
	var here := Units.at_m(repo, state, unit)
	var path: Array = MarchRoute.from_pairs(flank.path_m) if flank.routed else flank_route(repo, here, flank.known)
	while not path.is_empty() and path[0] == here:
		path.pop_front()
	flank.take_road(path)
	return path


## Field travel keeps camp packing and the ordinary saved march/substep budget.
## Return true on the last reachable side point for the existing finite search.
static func _aim_flank(repo: DataRepository, state: GameState, unit: String, task: UnitTask) -> bool:
	if task.has_struck():
		BattleContacts.halt(state, unit)
		return true
	var path := _flank_path(repo, state, unit, task)
	if path.is_empty():
		BattleContacts.halt(state, unit)
		return true
	aim(repo, state, unit, Units.record(state, unit), path[0])
	return false
