class_name ArmyTasks
extends RefCounted
## The area tasks: the PREVIEW, the saved order (ArmyTask) as it is given, changed, recalled and
## received, and its units' day (a siege's is ArmySieges').
## The preview is what a circle order would do, shown before anything is paid
## or sent. Pure and free: it never writes state and reads only what the crown knows
## - its own units, the towns it holds or has a filed report on (Intel), the order
## ETA and the laws received. A hidden foe or an unknown town never reaches it. Whole
## metres and days.

## A town the crown knows: a realm town, one of a province that rose against it (it was the king's until
## then), or one a filed report covers (the same gate as the town card: Intel.level above `basic`, else
## a `town_people` report).
static func known_town(repo: DataRepository, state: GameState, burg: String) -> bool:
	if not repo.burgs.has(burg):
		return false
	if state.revolt != null and MapOwnership.owner_of(repo, state, repo.province_of_burg(burg)) == state.revolt.realm:
		return true
	var town := MapTargets.on_map(repo, MapTarget.burg(burg))
	return Intel.level(repo, state, town) != "basic" \
		or not Intel.estimate(repo, state, town, "town_people").is_empty()


## The crown's own land unit with men under arms and not captured.
static func _own_land_unit(repo: DataRepository, state: GameState, realm: String, code: String) -> bool:
	var reg := Units.row(repo, code, state)
	if reg == null or Units.is_foe(state, code) or not state.regiments.has(code):
		return false
	return reg.kingdom_code == realm and not reg.is_naval \
		and not (state.regiments[code] as Regiment).tie.captured \
		and ArmySystem.fit_count(repo, state, code) > 0


static func known_towns_in(repo: DataRepository, state: GameState, center_m: Vector2i, radius_m: int) -> Array:
	var out: Array = []
	var codes: Array = repo.burgs.keys()
	codes.sort()
	var r2 := radius_m * radius_m
	for c: String in codes:
		var d := MapManors.town_point_m(repo, c) - center_m
		if d.x * d.x + d.y * d.y <= r2 and known_town(repo, state, c):
			out.append(c)
	return out


## What a task would be if it were given now, and what it costs.
class Preview:
	extends Answer

	var units: Array[UnitLine] = []
	## The known towns in its circle.
	var towns: Array = []
	var target := ""
	## How many cells of the map it covers.
	var cells := 0
	var gold := 0
	## Somebody rides with it: a unit stands beyond the king's command.
	var courier := false
	var encounter_policy := ""
	## What the laws the units have received keep them from, messages.
	var law_limits: Array = []


	static func refused(why: Variant) -> Preview:
		var shown := Preview.new()
		shown.error = why
		return shown


## One unit of a previewed task: who leads it and when the order is there.
class UnitLine:
	var code := ""
	var commander_id := ""
	var eta_days := 0


	func _init(p_code: String, p_commander_id: String, p_eta_days: int) -> void:
		code = p_code
		commander_id = p_commander_id
		eta_days = p_eta_days


## A task given, changed or recalled: its `revision` now pending on `units`, sorted.
class Issued:
	extends Answer

	var id := ""
	var revision := 0
	var units: Array[String] = []


	func _init(p_id := "", p_revision := 0, p_units: Array = []) -> void:
		id = p_id
		revision = p_revision
		units.assign(p_units)


	static func refused(why: Variant) -> Issued:
		var issued := Issued.new()
		issued.error = why
		return issued


## A revision that came to a unit: received, cancelled (a recall), superseded or invalid, and
## what is said of it.
class Receipt:
	const RECEIVED := "received"
	const CANCELLED := "cancelled"
	const SUPERSEDED := "superseded"
	const INVALID := "invalid"

	var status := RECEIVED
	var said: Variant


	func _init(p_status: String, p_said: Variant) -> void:
		status = p_status
		said = p_said


## task = {kind, unit_codes, center_x_m, center_y_m, radius_m, known_target_id,
## encounter_policy}.
static func preview(repo: DataRepository, state: GameState, realm: String, task: Dictionary) -> Preview:
	var kind := String(task.get("kind", ""))
	var codes: Array = task.get("unit_codes", [])
	if codes.is_empty():
		return Preview.refused(Msg.make("order.refused.task_no_units"))
	for c: Variant in codes:
		if not _own_land_unit(repo, state, realm, str(c)):
			return Preview.refused(Msg.make("order.refused.task_bad_unit"))
		if Regiment.militia_town_of(state, str(c)) != "":
			return Preview.refused(Msg.make("order.refused.militia_stays"))
	if not repo.task_kinds.has(kind):
		return Preview.refused(Msg.make("order.refused.task_bad_kind"))
	var spec := repo.task_kinds[kind]
	var radius := int(task.get("radius_m", 0))
	if radius <= 0 or radius > int(repo.bal("task_max_radius_m")):
		return Preview.refused(Msg.make("order.refused.task_bad_radius"))
	var center := Vector2i(int(task.get("center_x_m", 0)), int(task.get("center_y_m", 0)))
	var k := MapCoords.metres_per_pack_px(repo)
	# the map is half-open: the far edge itself is already off it
	if center.x < 0 or center.y < 0 or center.x >= int(float(repo.map_info.get("width", "0"))) * k \
			or center.y >= int(float(repo.map_info.get("height", "0"))) * k:
		return Preview.refused(Msg.make("order.refused.task_off_map"))
	var policy := String(task.get("encounter_policy", ""))
	if policy == "":
		policy = spec.default_encounter
	elif not policy in spec.allowed_encounters:
		return Preview.refused(Msg.make("order.refused.task_bad_policy"))
	var target := String(task.get("known_target_id", ""))
	var towns := known_towns_in(repo, state, center, radius)
	if kind == "destroy" and target == "":
		return Preview.refused(Msg.make("order.refused.task_destroy_no_kind"))
	if kind == "siege":
		if towns.is_empty():
			return Preview.refused(Msg.make("order.refused.task_siege_no_town"))
		if target != "" and not target in towns:
			return Preview.refused(Msg.make("order.refused.task_siege_bad_target"))
		var enemys := towns.filter(func(town: String) -> bool: return ArmySieges.can_besiege(repo, state, realm, town))
		if enemys.is_empty() or (target != "" and not target in enemys):
			return Preview.refused(Msg.make("order.refused.task_siege_no_enemy",
				{"town": target if target != "" else String(towns[0])}))
		if target == "" and enemys.size() > 1:
			return Preview.refused(Msg.make("order.refused.task_siege_choose"))
		if target == "":
			target = String(enemys[0])
	var dest := MapCoords.metres_to_pack(repo, center)
	var shown := Preview.new()
	for c: Variant in codes:
		var code := String(c)
		shown.courier = shown.courier or not KingSystem.can_command(repo, state, code)
		shown.units.append(UnitLine.new(code, UnitRoster.commander_of(state, code),
			MarchForecast.arrival_days(repo, state, code, dest)))
		for narrowed in spec.law_limits:
			var limit := Msg.make("order.limit." + narrowed.limit)
			if CampLaws.received(repo, state, narrowed.law, code).value == narrowed.value and not limit in shown.law_limits:
				shown.law_limits.append(limit)
	shown.towns = towns
	shown.target = target
	shown.cells = TaskCoverage.cells_in_circle(repo, center, radius).size()
	shown.gold = int(OrderCost.gold_of(repo, "ARMY_TASK")) + courier_fees(repo, state, codes)
	shown.encounter_policy = policy
	return shown


## The courier fees `codes` would pay now: one per unit beyond the king's command
## range that no waiting courier already serves (a courier carries to ONE unit).
static func courier_fees(repo: DataRepository, state: GameState, codes: Array) -> int:
	var n := 0
	for c: Variant in codes:
		var code := String(c)
		if not KingSystem.can_command(repo, state, code) \
				and CourierSystem.joinable(state, CourierKind.ORDINARY, code) == null:
			n += 1
	return n * CourierSystem.fee_gold(repo, CourierKind.ORDINARY)


## ---- the saved order (ArmyTask) ----

## The task `id`, null for none. To read; a writer takes it from ArmyTask.edit_of.
static func task_of(state: GameState, id: String) -> ArmyTask:
	return state.army_tasks.get(id)


## The task that request `rid` gave, changed or recalled; null for none.
static func task_by_request(state: GameState, rid: String) -> ArmyTask:
	for id: String in __ids(state):
		var task := task_of(state, id)
		if task.requests.has(rid):
			return task
	return null


static func __ids(state: GameState) -> Array:
	var ids := state.army_tasks.keys()
	ids.sort()
	return ids


## A revision given now, after every one there is.
static func __revision(state: GameState) -> ArmyTask.Revision:
	var next := ArmyTask.Revision.new()
	next.issued_day = state.absolute_day()
	next.sequence = 1
	for task: ArmyTask in state.army_tasks.values():
		for before in task.revisions:
			next.sequence = maxi(next.sequence, before.sequence + 1)
	return next


## A new task (no `id`) or the next revision of task `task.id` (its held_units).
## Runs the free preview first; a refusal changes nothing.
static func issue(repo: DataRepository, state: GameState, task: Dictionary, request_id := "") -> Issued:
	var shown := preview(repo, state, repo.resolve_realm("player_realm"), task)
	if not shown.is_ok():
		return Issued.refused(shown.error)
	var id := String(task.get("id", ""))
	var codes: Array = (task["unit_codes"] as Array).duplicate()
	codes.sort()
	if id != "":
		var old := task_of(state, id)
		if old == null:
			return Issued.refused(Msg.make("order.refused.task_no_task"))
		if Array(old.held_units()) != codes:
			return Issued.refused(Msg.make("order.refused.task_task_units"))
		if old.live_units().is_empty():
			return Issued.refused(Msg.make("order.refused.task_task_over"))
	var next := __revision(state)
	next.kind = String(task["kind"])
	next.center_x_m = int(task["center_x_m"])
	next.center_y_m = int(task["center_y_m"])
	next.radius_m = int(task["radius_m"])
	next.known_target_id = shown.target
	next.encounter_policy = shown.encounter_policy
	var why := "army.task.changed_awaits"
	if id == "":
		state.army_task_next_id += 1
		id = "AT%d" % state.army_task_next_id
		state.army_tasks[id] = ArmyTask.new(id, codes)
		why = "army.task.new_awaits"
	return __give(state, id, next, Msg.make(why, {"kind": TaskKind.name_of(repo, next.kind)}),
		codes, request_id)


static func __give(state: GameState, id: String, next: ArmyTask.Revision, why: Variant, codes: Array, request_id: String) -> Issued:
	var task := ArmyTask.edit_of(state, id)
	task.revise(next, why, state.absolute_day())
	if request_id != "":
		task.requests[request_id] = ArmyTask.Request.new()
	return Issued.new(id, task.newest(), codes)


## A recall as the next revision.
static func cancel(state: GameState, id: String, request_id := "") -> Issued:
	var task := task_of(state, id)
	if task == null:
		return Issued.refused(Msg.make("order.refused.task_no_task"))
	var live := task.live_units()
	if live.is_empty():
		return Issued.refused(Msg.make("order.refused.task_task_over"))
	var next := task.revisions[-1].clone() as ArmyTask.Revision
	var given := __revision(state)
	next.issued_day = given.issued_day
	next.sequence = given.sequence
	next.cancel = true
	return __give(state, id, next, Msg.make("army.task.recall_awaits"), live, request_id)


## A delivery of `revision` to `unit`.
## Only a revision newer than the unit's own is taken, never by a released
## unit (release); a recall sets it cancelled.
static func receive(repo: DataRepository, state: GameState, id: String, revision: int, unit: String) -> Receipt:
	var task := task_of(state, id)
	if task == null or not task.units.has(unit) or task.numbered(revision) == null:
		return Receipt.new(Receipt.INVALID, Msg.make("order.refused.task_no_task"))
	task = ArmyTask.edit_of(state, id)
	var member := task.units[unit]
	var today := state.absolute_day()
	if revision <= member.received_revision or member.released:
		var why := Msg.make("army.task.revision_set_aside", {"revision": revision, "after": member.received_revision})
		task.note(today, revision, Receipt.SUPERSEDED, unit, why)
		return Receipt.new(Receipt.SUPERSEDED, why)
	var given := task.numbered(revision)
	member.received_revision = revision
	member.received_day = today
	if current(state, unit) == task and (given.cancel or given.kind != "search"):
		stop_travel(state, unit)
	if not given.cancel:
		Regiment.edit_of(state, unit).unset("follow_foe")
	var status := Receipt.CANCELLED if given.cancel else Receipt.RECEIVED
	member.status = status if revision == task.newest() else ArmyTask.Member.PENDING
	var said := Msg.make("army.task.recall_reached", {"revision": revision}) if given.cancel \
		else Msg.make("army.task.task_reached", {"kind": TaskKind.name_of(repo, given.kind), "revision": revision})
	task.note(today, revision, status, unit, said)
	return Receipt.new(status, said)


## The revision `unit` is acting on; null when it received none, or was recalled or released.
static func acting(state: GameState, id: String, unit: String) -> ArmyTask.Revision:
	var task := task_of(state, id)
	if task == null or not task.units.has(unit) or task.units[unit].released:
		return null
	var given := task.numbered(task.units[unit].received_revision)
	return given if given != null and not given.cancel else null


## Whether a revision of any task, a recall included, reached `unit` on `day` or later.
static func reached_since(state: GameState, unit: String, day: int) -> bool:
	return state.army_tasks.values().any(func(task: ArmyTask) -> bool:
		var member: ArmyTask.Member = task.units.get(unit)
		return member != null and member.received_revision > 0 and member.received_day >= day)


## The unit leaves every task it still holds (its house sent it home): it is
## cancelled there with `reason` and `released`, acts on none of them, takes
## no revision still riding to it, and stops travelling. The task goes on for
## its other units.
static func release(state: GameState, unit: String, reason: Variant) -> void:
	for id: String in __ids(state):
		var held: ArmyTask.Member = task_of(state, id).units.get(unit)
		if held == null or held.status == ArmyTask.Member.CANCELLED:
			continue
		var task := ArmyTask.edit_of(state, id)
		task.units[unit].status = ArmyTask.Member.CANCELLED
		task.units[unit].released = true
		task.note(state.absolute_day(), task.newest(), ArmyTask.Member.CANCELLED, unit, reason)
	stop_travel(state, unit)

## A courier that will never arrive: the unit stays as it was, with the reason.
static func lapse(state: GameState, id: String, revision: int, unit: String, reason: Variant) -> void:
	var task := task_of(state, id)
	if task != null and task.units.has(unit) and revision > task.units[unit].received_revision:
		ArmyTask.edit_of(state, id).note(state.absolute_day(), revision, "lapsed", unit, reason)


## Latest received task owns the unit, including a received recall; a task
## that released it owns it no more. An old task must not wake again when a
## newer task ends or changes kind.
static func current(state: GameState, code: String) -> ArmyTask:
	var owner: ArmyTask = null
	var newest: Array[int] = []
	for task: ArmyTask in state.army_tasks.values():
		var member: ArmyTask.Member = task.units.get(code)
		if member == null or member.received_revision <= 0 or member.released:
			continue
		var given := task.numbered(member.received_revision)
		# older saves have revisions with no sequence: their days and their tasks' numbers tell them apart
		var age: Array[int] = [given.sequence, given.issued_day, task.id.trim_prefix("AT").to_int()]
		if owner == null or age > newest:
			owner = task
			newest = age
	return owner


## The town `code`'s newest order tells it to besiege; "" when that is another order, or its siege is
## over (Member.DONE) or cannot be made (Member.FAILED).
static func besieging(state: GameState, code: String) -> String:
	var task := current(state, code)
	var given := acting(state, task.id, code) if task != null else null
	if given == null or given.kind != "siege":
		return ""
	var member := task.units[code]
	if member.travel_revision == member.received_revision and member.phase in [ArmyTask.Member.DONE, ArmyTask.Member.FAILED]:
		return ""
	return given.known_target_id


## Every unit whose newest order is to besiege, and its town: those still on the road among them, whom
## no siege's record holds before the first has camped.
static func besiegers(state: GameState) -> Dictionary[String, String]:
	var out: Dictionary[String, String] = {}
	if state.army_tasks.is_empty():
		return out
	for code: String in state.regiments:
		var town := besieging(state, code)
		if town != "":
			out[code] = town
	return out


## The way it goes for its task ends where it stands. Whether it went one.
static func stop_travel(state: GameState, code: String) -> bool:
	var record: Regiment = state.regiments.get(code)
	if record == null or record.march.travel_task_id == "":
		return false
	var entry := Regiment.edit_of(state, code)
	entry.march.unset("travel_task_id")
	# Battle withdrawal owns its route even after separation from combat.
	if entry.tie.battle_retreat or entry.tie.disengaging != 0:
		return false
	entry.march.departure = null
	ArmyRoute.clear_route(entry)
	BattleContacts.halt(state, code)
	return true


## Freeze at contact, before a same-day battle can end or replace its route.
static func pause_battles(state: GameState) -> Array:
	var stopped: Array = []
	if state.army_tasks.is_empty() or state.battles.is_empty():
		return stopped
	var codes: Array = state.regiments.keys()
	codes.sort()
	for code: String in codes:
		if Battle.of(state, code) == null:
			continue
		var task := current(state, code)
		var given := acting(state, task.id, code) if task != null else null
		if given == null or given.kind != "search":
			continue
		var member := task.units[code]
		if member.phase == ArmyTask.Member.PAUSED_BATTLE and member.travel_revision == member.received_revision:
			continue
		if stop_travel(state, code):
			stopped.append(code)
		task = ArmyTask.edit_of(state, task.id)
		member = task.units[code]
		member.travel_day = state.absolute_day()
		member.travel_revision = member.received_revision
		member.phase = ArmyTask.Member.PAUSED_BATTLE
		member.reason = Msg.make("army.task.search_paused_battle")
		task.note(state.absolute_day(), member.received_revision, member.phase, code, member.reason)
	return stopped


## The day of every unit under a task: a search's travel, a siege (ArmySieges). A search's arrival
## waits for the search executor; it never marks coverage or claims a search result. Called before
## route freeze.
static func step_day(repo: DataRepository, state: GameState) -> void:
	pause_battles(state)
	ArmySieges.muster(repo, state)
	var codes: Array = state.regiments.keys()
	codes.sort()
	for code: String in codes:
		var task := current(state, code)
		if task == null or not _own_land_unit(repo, state, repo.resolve_realm("player_realm"), code):
			continue
		if task.units[code].travel_day == state.absolute_day():
			continue
		var given := acting(state, task.id, code)
		if given == null or not given.kind in ["search", "siege"]:
			stop_travel(state, code)
			continue
		task = ArmyTask.edit_of(state, task.id)
		var member := task.units[code]
		member.travel_day = state.absolute_day()
		if member.travel_revision != member.received_revision:
			member.travel_revision = member.received_revision
			member.phase = ArmyTask.Member.TRAVELLING
			member.reason = ""
		if given.kind == "siege":
			ArmySieges.day(repo, state, task, code, given.known_target_id)
		elif member.phase == ArmyTask.Member.TRAVELLING:
			var entry := Regiment.edit_of(state, code)
			entry.march.travel_task_id = task.id
			var here := entry.at()
			if _distance_squared(here, given.center()) <= given.radius_m * given.radius_m:
				stop_travel(state, code)
				member.phase = ArmyTask.Member.AWAITING_SEARCH
				member.reason = Msg.make("army.task.search_not_begun")
			else:
				var target := _travel_target(repo, here, given.center(), given.radius_m)
				if target == Vector2i(-1, -1):
					stop_travel(state, code)
					member.phase = ArmyTask.Member.FAILED
					member.reason = Msg.make("army.task.search_unreachable")
				else:
					BattleTaskSystem.aim(repo, state, code, entry, target)
					member.reason = Msg.make("army.task.search_travelling")
		elif Msg.is_blank(member.reason):
			member.reason = Msg.make("army.task.search_waiting")
		task.note(state.absolute_day(), member.received_revision, member.phase, code, member.reason)


static func _distance_squared(a: Vector2i, b: Vector2i) -> int:
	var d := a - b
	return d.x * d.x + d.y * d.y


## Do not use MarchPath.road's straight-line fallback for disconnected ground.
## If the centre is closed, choose the closest reachable point to it in an
## intersecting open cell, with row-major ties. Even a sub-cell circle works.
static func _travel_target(repo: DataRepository, here: Vector2i, center: Vector2i, radius: int) -> Vector2i:
	var grid := MarchPath.of_pack(repo)
	if grid == null or grid.joins(here, center):
		return center
	var lo := grid.cell_of(center - Vector2i(radius, radius))
	var hi := grid.cell_of(center + Vector2i(radius, radius))
	var best := Vector2i(-1, -1)
	var best_distance := radius * radius + 1
	for y: int in range(lo.y, hi.y + 1):
		for x: int in range(lo.x, hi.x + 1):
			var point := Vector2i(clampi(center.x, x * grid.cell_m, (x + 1) * grid.cell_m - 1),
				clampi(center.y, y * grid.cell_m, (y + 1) * grid.cell_m - 1))
			var distance := _distance_squared(point, center)
			if distance < best_distance and grid.joins(here, point):
				best = point
				best_distance = distance
	return best
