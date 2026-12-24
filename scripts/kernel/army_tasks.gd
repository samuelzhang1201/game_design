class_name ArmyTasks
extends RefCounted
## The area-task PREVIEW: what a circle order would do, shown before anything is paid
## or sent. Pure and free: it never writes state and reads only what the crown knows
## - its own units, the towns it holds or has a filed report on (Intel), the order
## ETA and the laws received. A hidden foe or an unknown town never reaches it. Whole
## metres and days.

## The laws a kind's actions are limited by: kind -> [law, forbidding value, words key].


## An area task's name (`task`: anything with its `kind`), its kind's label.
static func kind_label(repo: DataRepository, task: Dictionary) -> Variant:
	return DataRepository.label_of_code(repo.task_kinds, String(task.get("kind", "")))


## A town the crown knows: a realm town, or one a filed report covers (the same
## gate as the town card: Intel.level above `basic`, else a `town_people` report).
static func known_town(repo: DataRepository, state: GameState, burg: String) -> bool:
	if not repo.burgs.has(burg):
		return false
	var town := MapTarget.burg(burg).on_map(repo)
	return Intel.level(repo, state, town) != "basic" \
		or not Intel.estimate(repo, state, town, "town_people").is_empty()


## The crown's own land unit with men under arms and not captured.
static func _own_land_unit(repo: DataRepository, state: GameState, realm: String, code: String) -> bool:
	var reg := Units.row(repo, code, state)
	if reg.is_empty() or ArmySystem.is_foe(state, code) or not state.regiments.has(code):
		return false
	return String(reg.get("kingdom_code", "")) == realm and String(reg.get("is_naval", "0")) != "1" \
		and not (state.regiments[code] as Regiment).tie_read().captured \
		and ArmySystem.fit_count(repo, state, code) > 0


static func known_towns_in(repo: DataRepository, state: GameState, center_m: Vector2i, radius_m: int) -> Array:
	var out: Array = []
	var codes: Array = repo.burgs.keys()
	codes.sort()
	var r2 := radius_m * radius_m
	for c: String in codes:
		var d := ArmyGround.town_point_m(repo, c) - center_m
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
		if TownMilitia.town_of(state, str(c)) != "":
			return Preview.refused(Msg.make("order.refused.militia_stays"))
	if not repo.task_kinds.has(kind):
		return Preview.refused(Msg.make("order.refused.task_bad_kind"))
	var spec: Dictionary = repo.task_kinds[kind]
	var radius := int(task.get("radius_m", 0))
	if radius <= 0 or radius > int(repo.bal("task_max_radius_m")):
		return Preview.refused(Msg.make("order.refused.task_bad_radius"))
	var center := Vector2i(int(task.get("center_x_m", 0)), int(task.get("center_y_m", 0)))
	var k := ArmyRoute.metres_per_pack_px(repo)
	# the map is half-open: the far edge itself is already off it
	if center.x < 0 or center.y < 0 or center.x >= int(float(repo.map_info.get("width", "0"))) * k \
			or center.y >= int(float(repo.map_info.get("height", "0"))) * k:
		return Preview.refused(Msg.make("order.refused.task_off_map"))
	var policy := String(task.get("encounter_policy", ""))
	if policy == "":
		policy = String(spec["default_encounter"])
	elif not policy in (spec["allowed_encounters"] as Array):
		return Preview.refused(Msg.make("order.refused.task_bad_policy"))
	var target := String(task.get("known_target_id", ""))
	var towns := known_towns_in(repo, state, center, radius)
	if kind == "destroy" and target == "":
		return Preview.refused(Msg.make("order.refused.task_destroy_no_kind"))
	if kind == "siege":
		if towns.is_empty():
			return Preview.refused(Msg.make("order.refused.task_siege_no_town"))
		if target == "" and towns.size() > 1:
			return Preview.refused(Msg.make("order.refused.task_siege_choose"))
		if target == "":
			target = String(towns[0])
		elif not target in towns:
			return Preview.refused(Msg.make("order.refused.task_siege_bad_target"))
	var dest := ArmyRoute.metres_to_pack(repo, center)
	var shown := Preview.new()
	for c: Variant in codes:
		var code := String(c)
		shown.courier = shown.courier or not KingSystem.can_command(repo, state, code)
		shown.units.append(UnitLine.new(code, UnitRoster.commander_of(state, code),
			CourierSystem.arrival_days(repo, state, code, dest)))
		for lim: Array in repo.task_kinds[kind].get("law_limits", []):
			var limit := Msg.make("order.limit." + String(lim[2]))
			if String(LawSystem.received(repo, state, lim[0], code)["value"]) == lim[1] and not limit in shown.law_limits:
				shown.law_limits.append(limit)
	shown.towns = towns
	shown.target = target
	shown.cells = TaskCoverage.cells_in_circle(repo, center, radius).size()
	shown.gold = int(OrderCosts.gold_of(repo, "ARMY_TASK")) + courier_fees(repo, state, codes)
	shown.encounter_policy = policy
	return shown


## The courier fees `codes` would pay now: one per unit beyond the king's command
## range that no waiting courier already serves (a courier carries to ONE unit).
static func courier_fees(repo: DataRepository, state: GameState, codes: Array) -> int:
	var n := 0
	for c: Variant in codes:
		var code := String(c)
		if not KingSystem.can_command(repo, state, code) \
				and CourierSystem.joinable(state, CourierSystem.ORDINARY, code, {}).is_empty():
			n += 1
	return n * CourierSystem.fee_gold(repo, CourierSystem.ORDINARY)


## ---- the saved order: GameState.army_tasks ----

## A line of the task's history, kept only when it says something new of `unit`:
## a unit that waits says the same every day.
static func _note(state: GameState, task: Dictionary, revision: int, status: String, unit: String, reason: Variant) -> void:
	var history: Array = task["history"]
	for i: int in range(history.size() - 1, -1, -1):
		var last: Dictionary = history[i]
		if last["unit"] == unit:
			if int(last["revision"]) == revision and last["status"] == status and last["reason"] == reason:
				return
			break
	history.append({"day": state.absolute_day(), "revision": revision,
		"status": status, "unit": unit, "reason": reason})


## The next revision `snap`, pending on every unit it still has to reach
## (never a released one).
static func _revise(state: GameState, task: Dictionary, snap: Dictionary, why: Variant) -> void:
	var sequence := 0
	for record: Dictionary in state.army_tasks.values():
		for previous: Dictionary in record["revisions"].values():
			sequence = maxi(sequence, int(previous.get("sequence", 0)))
	snap["sequence"] = sequence + 1
	var revision := int(task["revision"]) + 1
	task["revision"] = revision
	(task["revisions"] as Dictionary)[str(revision)] = snap
	for code: String in task["unit_codes"]:
		var u: Dictionary = task["units"][code]
		if bool(u.get("released", false)) or (String(u["status"]) == "cancelled" and bool(snap["cancel"])):
			continue
		u["status"] = "pending"
		_note(state, task, revision, "pending", code, why)


static func task_of(state: GameState, id: String) -> Dictionary:
	return state.army_tasks.get(id, {})


## The units a task still has, recalled or not: every unit but those it
## released, sorted. A revision names exactly these.
static func held_units(task: Dictionary) -> Array:
	return (task.get("unit_codes", []) as Array).filter(func(code: String) -> bool:
		return not bool(task["units"][code].get("released", false)))


## The units a task still holds (not yet recalled), sorted.
static func live_units(task: Dictionary) -> Array:
	var out: Array = []
	for code: String in task.get("unit_codes", []):
		if String(task["units"][code]["status"]) != "cancelled":
			out.append(code)
	return out


## The saved record of request `rid` ({} for none): {task_id, params, outcome}.
static func request_of(state: GameState, rid: String) -> Dictionary:
	var ids: Array = state.army_tasks.keys()
	ids.sort()
	for id: String in ids:
		var r: Dictionary = (state.army_tasks[id]["requests"] as Dictionary).get(rid, {})
		if not r.is_empty():
			return r
	return {}


## A new task (no `id`) or the next revision of task `task.id` (its held_units).
## Runs the free preview first; a refusal changes nothing.
static func issue(repo: DataRepository, state: GameState, task: Dictionary, request_id := "") -> Issued:
	var shown := preview(repo, state, repo.resolve_realm("player_realm"), task)
	if not shown.is_ok():
		return Issued.refused(shown.error)
	var id := String(task.get("id", ""))
	var codes: Array = (task["unit_codes"] as Array).duplicate()
	codes.sort()
	var snap := {"kind": String(task["kind"]), "center_x_m": int(task["center_x_m"]),
		"center_y_m": int(task["center_y_m"]), "radius_m": int(task["radius_m"]),
		"known_target_id": shown.target, "encounter_policy": shown.encounter_policy,
		"supply_floor": 0, "cancel": false, "issued_day": state.absolute_day()}
	var rec: Dictionary
	if id != "":
		rec = task_of(state, id)
		if rec.is_empty():
			return Issued.refused(Msg.make("order.refused.task_no_task"))
		if held_units(rec) != codes:
			return Issued.refused(Msg.make("order.refused.task_task_units"))
		if live_units(rec).is_empty():
			return Issued.refused(Msg.make("order.refused.task_task_over"))
		for key: String in snap:
			if key != "cancel":
				rec[key] = snap[key]
		_revise(state, rec, snap, Msg.make("army.task.changed_awaits", {"kind": kind_label(repo, snap)}))
	else:
		state.army_task_next_id += 1
		id = "AT%d" % state.army_task_next_id
		rec = {"id": id, "kind": snap["kind"], "unit_codes": codes, "center_x_m": snap["center_x_m"],
			"center_y_m": snap["center_y_m"], "radius_m": snap["radius_m"],
			"known_target_id": snap["known_target_id"], "encounter_policy": snap["encounter_policy"],
			"supply_floor": 0, "return_target": {}, "revision": 0, "issued_day": state.absolute_day(),
			"units": {}, "history": [], "revisions": {}, "requests": {}}
		for code: String in codes:
			var home := ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, state,
				Units.row(repo, code, state)))
			rec["return_target"][code] = {"x_m": home.x, "y_m": home.y}
			rec["units"][code] = {"status": "pending", "received_revision": 0, "received_day": 0}
		state.army_tasks[id] = rec
		_revise(state, rec, snap, Msg.make("army.task.new_awaits", {"kind": kind_label(repo, snap)}))
	if request_id != "":
		rec["requests"][request_id] = {"task_id": id, "params": {}, "outcome": {}}
	return Issued.new(id, int(rec["revision"]), codes)


## A recall as the next revision.
static func cancel(repo: DataRepository, state: GameState, id: String, request_id := "") -> Issued:
	var task := task_of(state, id)
	if task.is_empty():
		return Issued.refused(Msg.make("order.refused.task_no_task"))
	var live := live_units(task)
	if live.is_empty():
		return Issued.refused(Msg.make("order.refused.task_task_over"))
	_revise(state, task, {"kind": task["kind"], "center_x_m": task["center_x_m"],
		"center_y_m": task["center_y_m"], "radius_m": task["radius_m"], "known_target_id": task["known_target_id"],
		"encounter_policy": task["encounter_policy"], "supply_floor": 0, "cancel": true,
		"issued_day": state.absolute_day()}, Msg.make("army.task.recall_awaits"))
	if request_id != "":
		task["requests"][request_id] = {"task_id": id, "params": {}, "outcome": {}}
	return Issued.new(id, int(task["revision"]), live)


## A delivery of `revision` to `unit`.
## Only a revision newer than the unit's own is taken, never by a released
## unit (release); a recall sets it cancelled.
static func receive(repo: DataRepository, state: GameState, id: String, revision: int, unit: String) -> Receipt:
	var task := task_of(state, id)
	if task.is_empty() or not (task["units"] as Dictionary).has(unit) \
			or not (task["revisions"] as Dictionary).has(str(revision)):
		return Receipt.new(Receipt.INVALID, Msg.make("order.refused.task_no_task"))
	var u: Dictionary = task["units"][unit]
	if revision <= int(u["received_revision"]) or bool(u.get("released", false)):
		var why := Msg.make("army.task.revision_set_aside", {"revision": revision, "after": int(u["received_revision"])})
		_note(state, task, revision, "superseded", unit, why)
		return Receipt.new(Receipt.SUPERSEDED, why)
	var snap: Dictionary = task["revisions"][str(revision)]
	u["received_revision"] = revision
	u["received_day"] = state.absolute_day()
	if _current_task(state, unit) == task and (bool(snap["cancel"]) or String(snap["kind"]) != "search"):
		_stop_travel(state, unit)
	var recall := bool(snap["cancel"])
	if not recall:
		Regiment.edit_of(state, unit).unset("follow_foe")
	var status := Receipt.CANCELLED if recall else Receipt.RECEIVED
	u["status"] = status if revision == int(task["revision"]) else "pending"
	var said := Msg.make("army.task.recall_reached", {"revision": revision}) if recall \
		else Msg.make("army.task.task_reached", {"kind": kind_label(repo, snap), "revision": revision})
	_note(state, task, revision, status, unit, said)
	return Receipt.new(status, said)


## The task revision `unit` is acting on ({} when none received, recalled or released).
static func acting(state: GameState, id: String, unit: String) -> Dictionary:
	var task := task_of(state, id)
	if task.is_empty() or not (task["units"] as Dictionary).has(unit) \
			or bool(task["units"][unit].get("released", false)):
		return {}
	var snap: Dictionary = (task["revisions"] as Dictionary).get(str(int(task["units"][unit]["received_revision"])), {})
	return {} if snap.is_empty() or bool(snap["cancel"]) else snap


## Whether a revision of any task, a recall included, reached `unit` on `day` or later.
static func reached_since(state: GameState, unit: String, day: int) -> bool:
	return state.army_tasks.values().any(func(task: Dictionary) -> bool:
		var u: Dictionary = (task["units"] as Dictionary).get(unit, {})
		return int(u.get("received_revision", 0)) > 0 and int(u["received_day"]) >= day)


## The unit leaves every task it still holds (its house sent it home): it is
## cancelled there with `reason` and `released`, acts on none of them, takes
## no revision still riding to it, and stops travelling. The task goes on for
## its other units.
static func release(state: GameState, unit: String, reason: Variant) -> void:
	var ids: Array = state.army_tasks.keys()
	ids.sort()
	for id: String in ids:
		var task: Dictionary = state.army_tasks[id]
		var u: Dictionary = (task["units"] as Dictionary).get(unit, {})
		if u.is_empty() or String(u["status"]) == "cancelled":
			continue
		u["status"] = "cancelled"
		u["released"] = true
		_note(state, task, int(task["revision"]), "cancelled", unit, reason)
	_stop_travel(state, unit)

## A courier that will never arrive: the unit stays as it was, with the reason.
static func lapse(state: GameState, id: String, revision: int, unit: String, reason: Variant) -> void:
	var task := task_of(state, id)
	if not task.is_empty() and (task["units"] as Dictionary).has(unit) \
			and revision > int(task["units"][unit]["received_revision"]):
		_note(state, task, revision, "lapsed", unit, reason)


## Latest received task owns the unit, including a received recall; a task
## that released it owns it no more. An old task must not wake again when a
## newer task ends or changes kind.
static func _current_task(state: GameState, code: String) -> Dictionary:
	var current: Dictionary = {}
	var newest := -1
	var latest_day := -1
	var latest_id := -1
	for task: Dictionary in state.army_tasks.values():
		var number := String(task["id"]).trim_prefix("AT").to_int()
		var u: Dictionary = task.get("units", {}).get(code, {})
		var revision := int(u.get("received_revision", 0))
		if revision <= 0 or bool(u.get("released", false)):
			continue
		var snap: Dictionary = task["revisions"][str(revision)]
		var sequence := int(snap.get("sequence", 0))
		var day := int(snap.get("issued_day", 0))
		if sequence > newest or (sequence == newest and (day > latest_day or (day == latest_day and number > latest_id))):
			current = task
			newest = sequence
			latest_day = day
			latest_id = number
	return current


static func _stop_travel(state: GameState, code: String) -> bool:
	var record: Regiment = state.regiments.get(code)
	if record == null or record.march == null or not record.march.holds("travel_task_id"):
		return false
	var entry := Regiment.edit_of(state, code)
	entry.march.unset("travel_task_id")
	# Battle withdrawal owns its route even after separation from combat.
	if entry.tie_read().battle_retreat or (entry.tie != null and entry.tie.holds("disengaging")):
		return false
	entry.march.unset("departure")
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
		if BattleSystem.battle_of(state, code).is_empty():
			continue
		var task := _current_task(state, code)
		if task.is_empty():
			continue
		var snap := acting(state, String(task["id"]), code)
		if snap.is_empty() or String(snap["kind"]) != "search":
			continue
		var u: Dictionary = task["units"][code]
		var revision := int(u["received_revision"])
		if String(u.get("phase", "")) == "paused_battle" and int(u.get("travel_revision", 0)) == revision:
			continue
		if _stop_travel(state, code):
			stopped.append(code)
		u["travel_day"] = state.absolute_day()
		u["travel_revision"] = revision
		u["phase"] = "paused_battle"
		u["reason"] = Msg.make("army.task.search_paused_battle")
		_note(state, task, revision, "paused_battle", code, u["reason"])
	return stopped


## Search travel only. Arrival waits for the search executor; it never marks
## coverage or claims a search result. Called before route freeze.
static func step_day(repo: DataRepository, state: GameState) -> void:
	pause_battles(state)
	var codes: Array = state.regiments.keys()
	codes.sort()
	for code: String in codes:
		var task := _current_task(state, code)
		if task.is_empty() or not _own_land_unit(repo, state, repo.resolve_realm("player_realm"), code):
			continue
		var u: Dictionary = task["units"][code]
		if int(u.get("travel_day", -1)) == state.absolute_day():
			continue
		var snap := acting(state, String(task["id"]), code)
		if snap.is_empty() or String(snap["kind"]) != "search":
			_stop_travel(state, code)
			continue
		u["travel_day"] = state.absolute_day()
		var revision := int(u["received_revision"])
		if int(u.get("travel_revision", 0)) != revision:
			u["travel_revision"] = revision
			u["phase"] = "travelling"
		var phase := String(u["phase"])
		var reason: Variant = ""
		if phase == "travelling":
			var entry := Regiment.edit_of(state, code)
			entry.march_part().travel_task_id = String(task["id"])
			var here := entry.at()
			var center := Vector2i(int(snap["center_x_m"]), int(snap["center_y_m"]))
			var radius := int(snap["radius_m"])
			if _distance_squared(here, center) <= radius * radius:
				_stop_travel(state, code)
				phase = "awaiting_search"
				reason = Msg.make("army.task.search_not_begun")
			else:
				var target := _travel_target(repo, here, center, radius)
				if target == Vector2i(-1, -1):
					_stop_travel(state, code)
					phase = "failed"
					reason = Msg.make("army.task.search_unreachable")
				else:
					BattleTaskSystem.aim(repo, state, code, entry, target)
					reason = Msg.make("army.task.search_travelling")
		else:
			reason = u.get("reason", Msg.make("army.task.search_waiting"))
		u["phase"] = phase
		u["reason"] = reason
		_note(state, task, revision, phase, code, reason)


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
