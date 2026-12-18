class_name ArmyMarch
extends RefCounted
## The march day: every column walks its share of the road in whole metres,
## gives way or halts before a blocker, arrives, and its state is published
## for the map (spec 2026-10-07-march-waypoints, 2026-10-14-unit-clearance-
## and-scouting-design). Writes only the march entries it is handed.

## One DAY of marching for every regiment under a march order, in code order,
## the player's first and then the foes' (GameState.foes).
## Each arrival settles at once (ArmyGround.settle: first come, first in).
## Returns the player's codes that arrived today, for the news bar. The column
## walks at its own pace along its route (spec 2026-10-07-march-waypoints), else
## the straight line. The route goes round ground a column cannot climb and
## round water (MarchPath, set when the march is ordered); a fleet's does not.
static func march_day(repo: DataRepository, state: GameState, pace_divisor := 1, substep_index := 0,
		restrict_to_codes := false, allowed_codes: Array = [], daily_budgets: Dictionary = {}) -> Array:
	ArmySystem.ensure(repo, state)
	var arrived: Array = []
	# who stands where, the clearance's discs (spec 2026-10-14-unit-clearance-and-
	# scouting-design §a): each unit walks its day against the places the units
	# before it have left theirs at, and writes its own back
	var blockers := MarchClearance.clearance_blockers(repo, state)
	var codes := state.regiments.keys()
	codes.sort()
	for c in codes:
		var code := String(c)
		if restrict_to_codes and not code in allowed_codes:
			continue
		if BattleRetreat.may_withdraw(state, code):
			resume_departure(repo, state, code, state.regiments[code])
		var entry: Dictionary = state.regiments[code]
		for battle: Dictionary in state.battles:
			BattleGroups.follow_anchor(repo, state, battle, code)
		var origin := Vector2i(int(entry["x_m"]), int(entry["y_m"]))
		var had_departure := entry.has("departure")
		var was_packing := String(entry.get("camp_state", {}).get("phase", CampSystem.NONE)) == CampSystem.PACKING
		var pursuit_stopped := false
		if not bool(entry.get("battle_retreat", false)) and int(entry.get("disengaging", 0)) != 1:
			pursuit_stopped = BattleTaskSystem.credit_pursuit(repo, state, code, 0) \
				or BattleTaskSystem.current(state, code).get("status", "") == "bounded"
		if pursuit_stopped and String(entry.get("order", "")) == ArmySystem.ORDER_MARCH:
			BattleContacts.halt(state, code)
			ArmyRoute.clear_route(entry)
			entry.erase("departure")
		var travelled: Array = []
		var passed: Array = []
		var arrived_today := false
		if not pursuit_stopped:
			arrived_today = march_one(repo, state, code, entry, state.absolute_day(), blockers, passed, pace_divisor,
				substep_index, int(daily_budgets.get(code, -1)), -1, travelled)
			if not bool(entry.get("battle_retreat", false)) and int(entry.get("disengaging", 0)) != 1:
				BattleTaskSystem.credit_pursuit(repo, state, code,
					int(travelled[0]) if not travelled.is_empty() else 0,
					travelled[1] if travelled.size() > 1 else "")
		if had_departure and was_packing \
				and String(entry.get("camp_state", {}).get("phase", CampSystem.NONE)) != CampSystem.PACKING \
				and Vector2i(int(entry["x_m"]), int(entry["y_m"])) != origin:
			ArmyGround.leave(repo, state, code)
		if arrived_today:
			var halted_by := String(entry.get("halted_by", ""))
			if BattleSystem.battle_of(state, code).is_empty() and (halted_by == "" or not MarchClearance.enemies(blockers, code, halted_by)):
				# a column halted before a unit it is not at war with camps on the
				# side it came from; before an enemy it stands where it halted
				ArmyGround.settle(repo, state, code,
					Vector2i(int(entry["x_m"]), int(entry["y_m"])) if halted_by != "" else ArmyGround.NONE)
			if halted_by != "" and blockers.has("pos") and (blockers["pos"] as Dictionary).has(halted_by):
				entry["facing_deg"] = ArmyRoute.facing_to(Vector2i(int(entry["x_m"]), int(entry["y_m"])),
					(blockers["pos"] as Dictionary)[halted_by])
			arrived.append(code)
			# a front's hold parked for the arrival takes effect now (spec
			# 2026-10-11-war-room-front-line-design §1): the facing always, the
			# stance only when no newer stance order has come since
			if entry.has("hold_after"):
				var hold: Dictionary = entry["hold_after"]
				entry.erase("hold_after")
				entry["facing_deg"] = posmod(int(hold.get("facing", 0)), 360)
				if int(hold.get("id", 0)) >= int(entry.get("stance_order_id", 0)):
					ArmyRoute.apply_hold(entry, String(hold.get("stance", ArmySystem.STANCE_DEFAULT)), -1, int(hold.get("id", 0)))
			# the column holds its ground: a halt pencilled in the war room has
			# nothing left to stop (a pencilled new march still stands; a halt
			# with a hold of its own still has its stance to give)
			var draft := WarDrafts.of(state, code)
			if String(draft.get("order", "")) == WarDrafts.GARRISON and not draft.has("hold"):
				WarDrafts.strike(state, code)
		for battle: Dictionary in state.battles:
			BattleGroups.follow_anchor(repo, state, battle, code, passed)
		MarchClearance.note_place(blockers, code, state.regiments[code])
	# The foes' second pass (spec 2026-10-07-enemy-ai-and-battle §2), in code
	# order and by the same even step: a column in a battle stands; one that
	# arrives holds its ground, and a foreign column's arrival is not news, so
	# it is not in `arrived`.
	var foes := state.foes.keys()
	foes.sort()
	for c in foes:
		var code := String(c)
		if restrict_to_codes and not code in allowed_codes:
			continue
		if BattleRetreat.may_withdraw(state, code):
			var fe: Dictionary = state.foes[code]
			for battle: Dictionary in state.battles:
				BattleGroups.follow_anchor(repo, state, battle, code)
			resume_departure(repo, state, code, fe)
			var aim := Vector2i(int(fe.get("dest_x_m", 0)), int(fe.get("dest_y_m", 0)))
			var passed: Array = []
			if march_one(repo, state, code, fe, state.absolute_day(), blockers, passed, pace_divisor,
					substep_index, int(daily_budgets.get(code, -1))):
				var hb := String(fe.get("halted_by", ""))
				if BattleSystem.battle_of(state, code).is_empty() and hb != "" and not MarchClearance.enemies(blockers, code, hb):
					spread_foe(repo, state, code, fe, aim, blockers)
			for battle: Dictionary in state.battles:
				BattleGroups.follow_anchor(repo, state, battle, code, passed)
			MarchClearance.note_place(blockers, code, state.foes[code])
	return arrived

static func resume_departure(repo: DataRepository, state: GameState, code: String, entry: Dictionary) -> void:
	if not entry.has("departure"):
		return
	var departure: Dictionary = entry["departure"]
	var dest := Vector2i(int(departure["dest_x_m"]), int(departure["dest_y_m"]))
	# A battle may have replaced the march order with a retreat/halt. Restore its
	# saved route after combat, but keep packing protection until the column moves.
	for k: String in ["halted_by", "halt_day", "halt_aim_m", "road_blocked_by"]:
		entry.erase(k)
	entry["dest_x_m"] = dest.x
	entry["dest_y_m"] = dest.y
	entry["order"] = ArmySystem.ORDER_MARCH
	entry.erase("facing_deg")
	ArmyRoute.clear_route(entry)
	var here := Vector2i(int(entry.get("x_m", 0)), int(entry.get("y_m", 0)))
	var waypoints := MarchRoute.from_pairs(departure.get("waypoints_m", []))
	var route := ArmyRoute.route_m_of(repo, here, waypoints, dest, ArmyRoute.is_naval(repo, state, code))
	if not waypoints.is_empty() or route.size() > 1:
		entry["route_m"] = MarchRoute.to_pairs(route)
	if not waypoints.is_empty():
		entry["waypoints_m"] = MarchRoute.to_pairs(waypoints)


## A host column halted by a FRIENDLY unit near its target (
## R-B) does not queue down the road: it takes the nearest free camp-lattice
## slot round the target (ArmyGround.free_slot from ring 1, `near_m` its halt
## point, held_taken), so the whole host stands at the town. Further than
## army_spread_reach_m from the target it stays where it halted unless its
## actual friendly blocker is inside that circle and touching within the
## two clearance radii plus army_clearance_touch_m. Slots remain inside the circle.
static func spread_foe(repo: DataRepository, state: GameState, code: String, entry: Dictionary,
		aim: Vector2i, blockers: Dictionary) -> void:
	var at := Vector2i(int(entry["x_m"]), int(entry["y_m"]))
	if blockers.is_empty():
		return
	var reach := int(repo.bal("army_spread_reach_m"))
	if MarchClearance.dist2(at, aim) > reach * reach:
		var blocker := String(entry.get("halted_by", ""))
		var old_aim: Array = entry.get("halt_aim_m", [])
		var positions: Dictionary = blockers.get("pos", {})
		var radii: Dictionary = blockers.get("r", {})
		if old_aim.size() != 2 or Vector2i(old_aim[0], old_aim[1]) != aim \
				or not positions.has(blocker) or not radii.has(code) or not radii.has(blocker) \
				or MarchClearance.enemies(blockers, code, blocker):
			return
		var near: Vector2i = positions[blocker]
		var touch := int(radii[code]) + int(radii[blocker]) + int(repo.bal("army_clearance_touch_m"))
		if MarchClearance.dist2(near, aim) > reach * reach or MarchClearance.dist2(at, near) > touch * touch:
			return
	var arm := MapRegiments.regiment_arm(repo, Units.row(repo, code, state))
	var taken := ArmyGround.held_taken(repo, state, code)
	var slot := ArmyGround.free_slot(repo, aim, arm, taken, "", false, at, 1, reach)
	if slot == ArmyGround.NONE:
		slot = ArmyGround.free_slot(repo, aim, arm, taken, "", true, at, 1, reach)
	if slot == ArmyGround.NONE or MarchClearance.dist2(slot, aim) > reach * reach:
		return
	entry["x_m"] = slot.x
	entry["y_m"] = slot.y
	entry["dest_x_m"] = slot.x
	entry["dest_y_m"] = slot.y
	entry["facing_deg"] = ArmyRoute.facing_to(slot, aim)


## The news bar's line for a regiment that arrived today (
## 加一条军队到达目的地的新闻): its name and where it now stands. "" for a
## regiment not the player's realm's — a foreign column's march is not news.
## A message.
static func arrival_headline(repo: DataRepository, state: GameState, code: String) -> Variant:
	var reg := Units.row(repo, code, state)
	if reg.is_empty() or String(reg.get("kingdom_code", "")) != repo.resolve_realm("player_realm"):
		return ""
	var blocked := String((state.regiments.get(code, {}) as Dictionary).get("road_blocked_by", ""))
	if blocked != "":
		return Msg.make("news.army.road_blocked", {"regiment": code,
			"blocker": String(Units.row(repo, blocked, state).get("label", blocked)),
			"place": Intel.place_label(repo, state, ArmyRoute.position_of(repo, state, reg))})
	var halted_by := String((state.regiments.get(code, {}) as Dictionary).get("halted_by", ""))
	if halted_by != "":
		return Msg.make("news.army.halt_short", {"regiment": code,
			"blocker": String(Units.row(repo, halted_by, state).get("label", halted_by)),
			"place": Intel.place_label(repo, state, ArmyRoute.position_of(repo, state, reg))})
	return Msg.make("news.army.arrived", {"regiment": code,
		"place": Intel.place_label(repo, state, ArmyRoute.position_of(repo, state, reg))})


## Where the day now running's march leaves a regiment whose state row is `entry`
## (a copy — CourierSystem.day_ahead_of; a courier's order takes effect only
## as the day ends), in whole metres; the map draws the piece
## walking it as the day runs (it lagged a day behind).
## Nothing is written but `entry`.
static func march_ahead(repo: DataRepository, state: GameState, code: String, entry: Dictionary,
		passed: Array = []) -> Vector2i:
	if entry.has("x_m"):
		march_one(repo, state, code, entry, state.absolute_day(), MarchClearance.ahead_blockers(repo, state), passed)
		return Vector2i(int(entry["x_m"]), int(entry["y_m"]))
	return ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, state, Units.row(repo, code, state)))


## One regiment's day on the road, written to `entry`; true when it arrives.
## It marches EVENLY, as a courier rides (军队是匀速移动的，
## 如果他应该在第N天到达目的地，则应该是第N天结束的时候到达): each day only its
## share of what is left — the metres ahead over the whole days they take at
## the day's pace (march_days), rounded up — so an N-day march is covered at
## one pace over all N and ends exactly as the Nth day ends.
static func day_walk_budget(repo: DataRepository, state: GameState, code: String) -> int:
	var entry: Dictionary = state.foes.get(code, state.regiments.get(code, {}))
	if entry.is_empty() or String(entry.get("order", ArmySystem.ORDER_STANDBY)) != ArmySystem.ORDER_MARCH:
		return 0
	var here := Vector2i(int(entry["x_m"]), int(entry["y_m"]))
	var pace := ArmyRoute.day_march_at(repo, state, code, ArmyRoute.metres_to_pack(repo, here), state.absolute_day(),
		int(entry.get("carry_days", -1)))
	if pace <= 0:
		return 0
	var left := MarchRoute.length_from(here, ArmyRoute.path_of(entry))
	var days := int(ceil(float(left) / float(pace)))
	if days <= 1:
		return mini(pace, int(ceil(left)))
	return int(ceil(float(left) / float(days)))


## March only the entries saved when this day's movement phase began. A courier
## or AI route change later in the day must not replace today's order.
static func march_day_saved(repo: DataRepository, state: GameState, pace_divisor: int,
		substep_index: int, saved_entries: Dictionary, daily_budgets: Dictionary) -> Array:
	ArmySystem.ensure(repo, state)
	if saved_entries.is_empty():
		return []   # no column marches today: the blockers would go unread (~4 ms a substep)
	var arrived: Array = []
	var blockers := MarchClearance.clearance_blockers(repo, state)
	for table: Dictionary in [state.regiments, state.foes]:
		var codes: Array = table.keys().filter(func(c: Variant) -> bool: return saved_entries.has(String(c)))
		codes.sort()
		for value: Variant in codes:
			var code := String(value)
			var current := entry_of(state, code)
			if current.is_empty():
				MarchClearance.note_place(blockers, code, current)
				continue
			var saved: Dictionary = saved_entries[code].duplicate(true)
			if saved.get("march_step", []) == [state.absolute_day(), substep_index]:
				MarchClearance.note_place(blockers, code, current)
				continue
			for battle: Dictionary in state.battles:
				BattleGroups.follow_anchor(repo, state, battle, code)
			var task := BattleTaskSystem.current(state, code)
			if not bool(current.get("battle_retreat", false)) and int(current.get("disengaging", 0)) != 1:
				var bounded_now := BattleTaskSystem.credit_pursuit(repo, state, code, 0)
				if bounded_now or task.get("status", "") == "bounded":
					if String(current.get("order", "")) == ArmySystem.ORDER_MARCH:
						BattleContacts.halt(state, code)
					ArmyRoute.clear_route(current)
					current.erase("departure")
					UnitGait.refresh(repo, state, code, current)
					retire_saved_march(saved, current)
					saved_entries[code] = saved
					MarchClearance.note_place(blockers, code, current)
					continue
			if not BattleRetreat.may_withdraw(state, code) or bool(current.get("captured", false)):
				saved["x_m"] = int(current["x_m"])
				saved["y_m"] = int(current["y_m"])
				saved["order"] = ArmySystem.ORDER_GARRISON
				saved_entries[code] = saved
				MarchClearance.note_place(blockers, code, current)
				continue
			var command_changed := int(current.get("order_id", 0)) != int(saved.get("order_id", 0)) \
				or String(current.get("order", "")) != String(saved.get("order", "")) \
				or int(current.get("dest_x_m", 0)) != int(saved.get("dest_x_m", 0)) \
				or int(current.get("dest_y_m", 0)) != int(saved.get("dest_y_m", 0))
			UnitGait.refresh(repo, state, code, current)
			var budget := int(daily_budgets.get(code, 0))
			if budget <= 0 or not CampSystem.can_march_entry(current, state.absolute_day()):
				MarchClearance.note_place(blockers, code, current)
				continue
			var walked_today := int(saved.get("day_walked_m", 0))
			@warning_ignore("integer_division")
			var step_budget := budget / maxi(pace_divisor, 1)
			if substep_index < budget % maxi(pace_divisor, 1):
				step_budget += 1
			if substep_index == pace_divisor - 1:
				step_budget = maxi(step_budget, budget - walked_today)
			# a running substep (spec 2026-10-17 §5), paid first; packing is never shortened
			if String(saved.get("order", "")) == ArmySystem.ORDER_MARCH \
					and UnitGait.pays_run(repo, state, code, current, pace_divisor):
				step_budget = UnitGait.run_step_m(repo, step_budget)
			var was_packing := String(current.get("camp_state", {}).get("phase", CampSystem.NONE)) == CampSystem.PACKING
			var travelled: Array = []
			var passed: Array = []
			var walked := march_one(repo, state, code, saved, state.absolute_day(), blockers, passed,
				pace_divisor, substep_index, budget, step_budget, travelled)
			saved["day_walked_m"] = walked_today + (int(travelled[0]) if not travelled.is_empty() else 0)
			saved_entries[code] = saved.duplicate(true)
			if int(saved.get("moved_day", -1)) == state.absolute_day():
				current["moved_day"] = state.absolute_day()
			if not command_changed:
				for key: String in ["camp_state", "departure", "moved_day"]:
					if saved.has(key):
						current[key] = saved[key]
					else:
						current.erase(key)
				if was_packing and String(current.get("camp_state", {}).get("phase", CampSystem.NONE)) != CampSystem.PACKING:
					ArmyGround.leave(repo, state, code)
			if walked:
				if state.regiments.has(code):
					var halted_by := String(saved.get("halted_by", ""))
					if command_changed:
						current["x_m"] = int(saved["x_m"])
						current["y_m"] = int(saved["y_m"])
						if String(current.get("order", "")) == ArmySystem.ORDER_GARRISON and BattleSystem.battle_of(state, code).is_empty():
							current["dest_x_m"] = int(current["x_m"])
							current["dest_y_m"] = int(current["y_m"])
							ArmyGround.settle(repo, state, code)
					else:
						_publish_march_state(current, saved)
						if BattleSystem.battle_of(state, code).is_empty() and (halted_by == "" or not MarchClearance.enemies(blockers, code, halted_by)):
							ArmyGround.settle(repo, state, code,
								Vector2i(int(saved["x_m"]), int(saved["y_m"])) if halted_by != "" else ArmyGround.NONE)
						if halted_by != "" and (blockers.get("pos", {}) as Dictionary).has(halted_by):
							current["facing_deg"] = ArmyRoute.facing_to(Vector2i(int(saved["x_m"]), int(saved["y_m"])),
								(blockers["pos"] as Dictionary)[halted_by])
						if current.has("hold_after"):
							var hold: Dictionary = current["hold_after"]
							current.erase("hold_after")
							current["facing_deg"] = posmod(int(hold.get("facing", 0)), 360)
							if int(hold.get("id", 0)) >= int(current.get("stance_order_id", 0)):
								ArmyRoute.apply_hold(current, String(hold.get("stance", ArmySystem.STANCE_DEFAULT)), -1, int(hold.get("id", 0)))
						var draft := WarDrafts.of(state, code)
						if String(draft.get("order", "")) == WarDrafts.GARRISON and not draft.has("hold"):
							WarDrafts.strike(state, code)
				else:
					var aim := Vector2i(int(saved.get("dest_x_m", 0)), int(saved.get("dest_y_m", 0)))
					var halted_by := String(saved.get("halted_by", ""))
					if BattleSystem.battle_of(state, code).is_empty() and halted_by != "" and not MarchClearance.enemies(blockers, code, halted_by):
						spread_foe(repo, state, code, saved, aim, blockers)
					if command_changed:
						current["x_m"] = int(saved["x_m"])
						current["y_m"] = int(saved["y_m"])
					else:
						_publish_march_state(current, saved)
				if state.regiments.has(code):
					arrived.append(code)
				if command_changed:
					retire_saved_march(saved, current)
				else:
					_publish_march_state(saved, current)
				saved_entries[code] = saved
			else:
				if command_changed:
					current["x_m"] = int(saved["x_m"])
					current["y_m"] = int(saved["y_m"])
					if substep_index >= pace_divisor - 1 and String(current.get("order", "")) == ArmySystem.ORDER_GARRISON and BattleSystem.battle_of(state, code).is_empty():
						current["dest_x_m"] = int(current["x_m"])
						current["dest_y_m"] = int(current["y_m"])
						ArmyGround.settle(repo, state, code)
						retire_saved_march(saved, current)
				else:
					_publish_march_state(current, saved)
			if command_changed and String(current.get("order", "")) == ArmySystem.ORDER_MARCH:
				# Today's saved walk moved the start of tomorrow's newly ordered road.
				var here := Vector2i(int(current["x_m"]), int(current["y_m"]))
				var dest := Vector2i(int(current["dest_x_m"]), int(current["dest_y_m"]))
				var waypoints := MarchRoute.from_pairs(current.get("waypoints_m", []))
				var route := ArmyRoute.route_m_of(repo, here, waypoints, dest, ArmyRoute.is_naval(repo, state, code))
				if not waypoints.is_empty() or route.size() > 1:
					current["route_m"] = MarchRoute.to_pairs(route)
				else:
					current.erase("route_m")
			# pursuit bounds (c3): a bound reached halts the march, today's saved walk included
			if not bool(current.get("battle_retreat", false)) and int(current.get("disengaging", 0)) != 1 \
					and BattleTaskSystem.credit_pursuit(repo, state, code,
						int(travelled[0]) if not travelled.is_empty() else 0,
						travelled[1] if travelled.size() > 1 else ""):
				ArmyRoute.clear_route(current)
				retire_saved_march(saved, current)
				saved_entries[code] = saved
			saved["march_step"] = [state.absolute_day(), substep_index]
			saved_entries[code] = saved
			for battle: Dictionary in state.battles:
				BattleGroups.follow_anchor(repo, state, battle, code, passed)
			UnitGait.refresh(repo, state, code, current)
			MarchClearance.note_place(blockers, code, current)
	return arrived


static func entry_of(state: GameState, code: String) -> Dictionary:
	if state.regiments.has(code):
		return state.regiments[code]
	return state.foes.get(code, {})


static func _publish_march_state(current: Dictionary, marched: Dictionary) -> void:
	for key: String in ["x_m", "y_m", "dest_x_m", "dest_y_m", "order", "route_m", "waypoints_m",
			"waited", "waited_day", "wait_on", "halted_by", "halt_day", "halt_aim_m", "road_blocked_by"]:
		if marched.has(key):
			current[key] = marched[key]
		else:
			current.erase(key)


static func retire_saved_march(saved: Dictionary, current: Dictionary) -> void:
	saved["x_m"] = int(current["x_m"])
	saved["y_m"] = int(current["y_m"])
	saved["dest_x_m"] = int(current["x_m"])
	saved["dest_y_m"] = int(current["y_m"])
	saved["order"] = ArmySystem.ORDER_GARRISON
	ArmyRoute.clear_route(saved)


static func march_one(repo: DataRepository, state: GameState, code: String, entry: Dictionary,
		abs_day: int, blockers: Dictionary = {}, passed_out: Array = [], pace_divisor := 1,
		substep_index := 0, daily_budget := -1, step_budget := -1, travelled_out: Array = [],
		held_out: Array = []) -> bool:
	# held_out gets `true` when the BATTLE holds the column (a pending round, old
	# geometry, a rigid step refused down to battle_held_step_min_m): no later
	# day of a forecast can lift that
	var battle := BattleSystem.battle_of(state, code)
	if not (battle.get("pending_round", {}) as Dictionary).is_empty():
		held_out.append(true)
		return false
	if battle.get("groups", {}).get(code, []).is_empty():
		return _walk_one(repo, state, code, entry, abs_day, blockers, passed_out, pace_divisor,
			substep_index, daily_budget, step_budget, travelled_out)
	if int(battle.get("geometry_version", 0)) != 1:
		held_out.append(true)
		return false
	# A step that would carry a row into another piece is halved, and halved
	# again, down to battle_held_step_min_m: the column creeps on along its own
	# road. Under that it is held where it stands.
	var start := Vector2i(int(entry.x_m), int(entry.y_m))
	var floor_m := int(repo.bal("battle_held_step_min_m"))
	var step := step_budget
	var proposed: Dictionary
	var passed: Array
	var travelled: Array
	var arrived := false
	while true:
		proposed = entry.duplicate(true)
		passed = []
		travelled = []
		arrived = _walk_one(repo, state, code, proposed, abs_day, blockers, passed, pace_divisor,
			substep_index, daily_budget, step, travelled)
		var points: Array = passed + [Vector2i(int(proposed.x_m), int(proposed.y_m))]
		var from := start
		var walked := 0
		var fits := true
		for point: Vector2i in points:
			var delta := point - from
			walked += ceili(Vector2(delta).length())
			if fits and not BattleGroups.motion(repo, state, battle, code, from, delta, ceili(Vector2(delta).length())):
				fits = false
			from = point
		if fits:
			break
		@warning_ignore("integer_division")  # whole metres
		step = walked / 2
		if step < floor_m:
			held_out.append(true)
			return false
	entry.clear()
	entry.merge(proposed)
	passed_out.append_array(passed)
	travelled_out.append_array(travelled)
	return arrived


static func _walk_one(repo: DataRepository, state: GameState, code: String, entry: Dictionary,
		abs_day: int, blockers: Dictionary = {}, passed_out: Array = [], pace_divisor := 1,
		substep_index := 0, daily_budget := -1, step_budget := -1, travelled_out: Array = []) -> bool:
	if bool(entry.get("captured", false)):
		return false
	if not BattleRetreat.may_withdraw(state, code) \
			or String(entry.get("order", ArmySystem.ORDER_STANDBY)) != ArmySystem.ORDER_MARCH \
			or Units.row(repo, code, state).is_empty():
		return false
	if not CampSystem.can_march_entry(entry, abs_day):
		return false
	var here := Vector2i(int(entry["x_m"]), int(entry["y_m"]))
	var divisor := maxi(pace_divisor, 1)
	var full := 0
	if step_budget >= 0:
		full = step_budget
	elif daily_budget >= 0:
		@warning_ignore("integer_division") # split the day's route budget over fixed substeps
		full = daily_budget / divisor
		if substep_index < daily_budget % divisor:
			full += 1
	else:
		var daily_pace := ArmyRoute.day_march_at(repo, state, code, ArmyRoute.metres_to_pack(repo, here), abs_day,
			int(entry.get("carry_days", -1)))
		if daily_pace <= 0:
			return false
		@warning_ignore("integer_division") # legacy one-call day movement, or direct substep callers
		full = daily_pace / divisor
		if substep_index < daily_pace % divisor:
			full += 1
	if full <= 0:
		return false
	# along its route when it has one (spec 2026-10-07-march-waypoints), else
	# the straight line to the end — the same sums either way
	var path := ArmyRoute.path_of(entry)
	# the clearance (spec 2026-10-14-unit-clearance-and-scouting-design §a): the
	# day's walk stops short of an enemy or an occupied end (a halt, which is an
	# arrival), goes round any other unit it would meet, or waits behind it
	var detoured := false
	var wait_m := -1
	var waiting_on := ""
	if not blockers.is_empty() and (blockers["pos"] as Dictionary).has(code):
		var passes := 0
		var seed_names: Array = []     # the units it has gone round: later passes keep them in the clump
		while true:
			var left_p := MarchRoute.length_from(here, path)
			var days_p := int(ceil(left_p / float(full)))
			var walk_p: int = mini(full, int(ceil(left_p / float(maxi(days_p, 1))))) \
				if daily_budget < 0 else mini(int(left_p), full)
			var verdict := MarchClearance.clearance(repo, state, code, entry, here, path, walk_p, blockers, seed_names)
			var kind := String(verdict["kind"])
			if kind == "free":
				break
			if kind == "halt":
				var before_contact: Array = path.slice(0, int(verdict["leg"]))
				before_contact.append(verdict["at"])
				var approach := BattleTaskSystem.pursuit_walk(repo, state, code, entry, here, before_contact,
					ceili(MarchRoute.length_from(here, before_contact)))
				travelled_out.append(ceili(MarchRoute.length_from(here, approach["passed"] + [approach["at"]])))
				travelled_out.append(approach["pursuit_reason"])
				if not Msg.is_blank(approach["pursuit_reason"]):
					_stop_pursuit(entry, approach["at"], abs_day)
					passed_out.append_array(approach["passed"])
					return false
				passed_out.append_array(before_contact.slice(0, -1))
				halt_before(entry, verdict["at"], String(verdict["blocker"]), blockers, abs_day)
				if Vector2i(int(entry["x_m"]), int(entry["y_m"])) != here \
						and String(entry.get("camp_state", {}).get("phase", CampSystem.NONE)) == CampSystem.PACKING:
					_release_camp_on_movement(entry)
				return true
			waiting_on = String(verdict["blocker"])
			if kind == "wait":
				wait_m = int(verdict["dist"])
				break
			path = verdict["path"]
			seed_names.append_array(verdict["members"])
			detoured = true
			entry["day_detoured"] = true
			passes += 1
			if passes >= 4:
				wait_m = 0   # the way round meets one unit after another: it waits
				break
	if wait_m >= 0:
		# a column that waits two days running for a road that does not clear
		# stops where it stands (R-C): of two waiting on each other, the later
		# code; the crown is told (arrival_headline), the AI simply re-plans
		if int(entry.get("waited_day", -1)) != abs_day:
			entry["waited"] = int(entry.get("waited", 0)) + 1
			entry["waited_day"] = abs_day
		entry["wait_on"] = waiting_on
		if int(entry.get("waited", 0)) >= 2 and _gives_way(state, code, waiting_on):
			_stop_blocked(entry, here, waiting_on)
			return true
	else:
		entry.erase("waited")
		entry.erase("wait_on")
	var left := MarchRoute.length_from(here, path)
	var days := int(ceil(left / float(full)))
	var step: int = mini(full, int(ceil(left / float(maxi(days, 1))))) \
		if daily_budget < 0 else mini(full, ceili(left))
	if wait_m >= 0:
		step = mini(step, wait_m)
		days = maxi(days, 2)    # waiting behind a unit never arrives
	var walked := BattleTaskSystem.pursuit_walk(repo, state, code, entry, here, path, step)
	var at: Vector2i = walked["at"]
	var after_walk := MarchRoute.length_from(at, walked["path"])
	travelled_out.append(ceili(MarchRoute.length_from(here, walked["passed"] + [at])) \
		if bool(walked["limited"]) else maxi(0, ceili(left - after_walk)))
	travelled_out.append(walked["pursuit_reason"])
	if not Msg.is_blank(walked["pursuit_reason"]):
		_stop_pursuit(entry, at, abs_day)
		passed_out.append_array(walked["passed"])
		return false
	var final_rounding_arrival := daily_budget >= 0 and substep_index == divisor - 1 \
		and bool(entry.get("finish_today", false)) and not bool(entry.get("day_detoured", false)) \
		and String(entry.get("halted_by", "")).is_empty() and after_walk <= float(divisor) \
		and not bool(walked["limited"])
	if wait_m < 0 and (walked["path"].is_empty() or (not bool(walked["limited"]) \
			and (left <= full or after_walk <= 1.0 or final_rounding_arrival))):
		entry["x_m"] = int(entry["dest_x_m"])
		entry["y_m"] = int(entry["dest_y_m"])
		if Vector2i(int(entry["x_m"]), int(entry["y_m"])) != here:
			_release_camp_on_movement(entry)
		entry["moved_day"] = abs_day
		entry["order"] = ArmySystem.ORDER_GARRISON          # arrived: it holds the ground it was sent to
		ArmyRoute.clear_route(entry)
		passed_out.append_array(path)
		return true
	entry["x_m"] = (walked["at"] as Vector2i).x
	entry["y_m"] = (walked["at"] as Vector2i).y
	if Vector2i(int(entry["x_m"]), int(entry["y_m"])) != here:
		_release_camp_on_movement(entry)
	entry["moved_day"] = abs_day
	passed_out.append_array(walked["passed"])
	if entry.has("route_m") or detoured:
		# new arrays, never the old ones cut: a preview walks a shallow copy
		entry["route_m"] = MarchRoute.to_pairs(walked["path"])
		var wps := MarchRoute.from_pairs(entry.get("waypoints_m", []))
		if detoured:
			wps = wps.filter(func(p: Vector2i) -> bool: return p in path)   # one the way round skipped is gone
		for p: Vector2i in walked["passed"]:
			if not wps.is_empty() and wps[0] == p:
				wps = wps.slice(1)
		if entry.has("waypoints_m") or not wps.is_empty():
			entry["waypoints_m"] = MarchRoute.to_pairs(wps)
	return false

## A pursuit limit stops advance at the physical point; camping must not snap
## it to a town slot or remove an encounter that is still in contact.
static func _stop_pursuit(entry: Dictionary, at: Vector2i, abs_day: int) -> void:
	if Vector2i(int(entry["x_m"]), int(entry["y_m"])) != at:
		_release_camp_on_movement(entry)
	entry["x_m"] = at.x
	entry["y_m"] = at.y
	entry["dest_x_m"] = at.x
	entry["dest_y_m"] = at.y
	entry["order"] = ArmySystem.ORDER_GARRISON
	entry["moved_day"] = abs_day
	ArmyRoute.clear_route(entry)
	ArmyRoute.drop_hold(entry)
	entry.erase("departure")


static func _release_camp_on_movement(entry: Dictionary) -> void:
	if String(entry.get("camp_state", {}).get("phase", CampSystem.NONE)) != CampSystem.PACKING:
		return
	CampSystem.departure_started(entry)
	entry.erase("departure")


## Whether a column waiting on `blocker` is the one to stop: always unless the
## blocker waits on it too and has the later code.
static func _gives_way(state: GameState, code: String, blocker: String) -> bool:
	var other: Dictionary = state.foes.get(blocker, state.regiments.get(blocker, {}))
	var mutual := String(other.get("wait_on", "")) == code and int(other.get("waited", 0)) >= 1
	return not mutual or code > blocker


## A column that gave way: halted where it stands, its road dropped, marked
## `road_blocked_by` (the news bar's "road blocked").
static func _stop_blocked(entry: Dictionary, at: Vector2i, blocker: String) -> void:
	entry["dest_x_m"] = at.x
	entry["dest_y_m"] = at.y
	entry["order"] = ArmySystem.ORDER_GARRISON
	ArmyRoute.clear_route(entry)
	ArmyRoute.drop_hold(entry)
	entry.erase("waited")
	entry.erase("wait_on")
	entry["road_blocked_by"] = blocker


## A column halted at `at` before `blocker`: an ARRIVAL there (order garrison,
## the destination here, the road and any hold parked for it dropped), marked
## `halted_by` and `halt_day`, and facing the unit.
static func halt_before(entry: Dictionary, at: Vector2i, blocker: String, blockers: Dictionary, abs_day: int) -> void:
	entry["halt_aim_m"] = [int(entry.get("dest_x_m", at.x)), int(entry.get("dest_y_m", at.y))]   # where it was bound
	entry["x_m"] = at.x
	entry["y_m"] = at.y
	entry["dest_x_m"] = at.x
	entry["dest_y_m"] = at.y
	entry["order"] = ArmySystem.ORDER_GARRISON
	ArmyRoute.clear_route(entry)
	ArmyRoute.drop_hold(entry)
	entry["halted_by"] = blocker
	entry["halt_day"] = abs_day
	entry["facing_deg"] = ArmyRoute.facing_to(at, (blockers["pos"] as Dictionary)[blocker])
