class_name ArmyMarch
extends RefCounted
## The march day: every column walks its share of the road in whole metres,
## gives way or halts before a blocker, arrives, and its state is published
## for the map. Writes only the march entries it is handed.

## One DAY of marching for every regiment under a march order, in code order,
## the player's first and then the foes' (GameState.foes).
## Each arrival settles at once (ArmyGround.settle: first come, first in).
## Returns the player's codes that arrived today, for the news bar. The column
## walks at its own pace along its route, else
## the straight line. The route goes round ground a column cannot climb and
## round water (MarchPath, set when the march is ordered); a fleet's does not.
static func march_day(repo: DataRepository, state: GameState, pace_divisor := 1, substep_index := 0,
		restrict_to_codes := false, allowed_codes: Array = [], daily_budgets: Dictionary = {}) -> Array:
	ArmySystem.ensure(repo, state)
	var arrived: Array = []
	# each unit walks its day against the places the units before it have left
	# theirs at, and writes its own back
	var ground := MarchGround.of(repo, state)
	var codes := state.regiments.keys()
	codes.sort()
	for c in codes:
		var code := String(c)
		if restrict_to_codes and not code in allowed_codes:
			continue
		if Units.may_withdraw(state, code):
			resume_departure(repo, state, code, state.regiments[code])
		var entry := Regiment.edit_of(state, code)
		var origin := entry.at()
		var had_departure := entry.march.departure != null
		var was_packing := __packing(entry)
		var pursuit_stopped := false
		if not entry.tie.battle_retreat and entry.tie.disengaging != 1:
			pursuit_stopped = BattleTaskSystem.credit_pursuit(repo, state, code, 0) \
				or BattleTaskSystem.is_bounded(state, code)
		if pursuit_stopped and entry.order == ArmySystem.ORDER_MARCH:
			BattleContacts.halt(state, code)
			ArmyRoute.clear_route(entry)
			__drop_departure(entry)
		var arrived_today := false
		if not pursuit_stopped:
			var walked := march_one(repo, state, code, entry, state.absolute_day(), ground, pace_divisor,
				substep_index, int(daily_budgets.get(code, -1)))
			arrived_today = walked.arrived
			if not entry.tie.battle_retreat and entry.tie.disengaging != 1:
				BattleTaskSystem.credit_pursuit(repo, state, code, walked.metres, walked.stopped_by)
		if had_departure and was_packing and not __packing(entry) and entry.at() != origin:
			ArmyGround.leave(repo, state, code)
		if arrived_today:
			var halted_by := entry.march.halted_by
			if Battle.of(state, code) == null and (halted_by == "" or not ground.enemies(code, halted_by)):
				# a column halted before a unit it is not at war with camps on the
				# side it came from; before an enemy it stands where it halted
				ArmyGround.settle(repo, state, code, entry.at() if halted_by != "" else CampSlots.NONE)
			var before := ground.unit(halted_by)
			if before != null:
				entry.facing_deg = ArmyRoute.facing_to(entry.at(), before.at)
			arrived.append(code)
			# a front's hold parked for the arrival takes effect now: the
			# facing always, the stance only when no newer stance order has
			# come since
			if entry.hold_after != null:
				var hold := entry.hold_after
				entry.hold_after = null
				entry.facing_deg = posmod(hold.facing, 360)
				if hold.id >= entry.stance_order_id:
					ArmyRoute.apply_hold(entry, hold.stance, -1, hold.id)
			# the column holds its ground: a halt pencilled in the war room has
			# nothing left to stop (a pencilled new march still stands; a halt
			# with a hold of its own still has its stance to give)
			var draft := WarDraft.of(state, code)
			if draft != null and draft.only_halts():
				WarDraft.strike(state, code)
		ground.moved(code, state.regiments[code])
	# The foes' second pass, in code
	# order and by the same even step: a column in a battle stands; one that
	# arrives holds its ground, and a foreign column's arrival is not news, so
	# it is not in `arrived`.
	var foes := state.foes.keys()
	foes.sort()
	for c in foes:
		var code := String(c)
		if restrict_to_codes and not code in allowed_codes:
			continue
		if Units.may_withdraw(state, code):
			resume_departure(repo, state, code, state.foes[code])
			var fe := Regiment.edit_of(state, code)
			var aim := Vector2i(fe.dest_x_m, fe.dest_y_m)
			if march_one(repo, state, code, fe, state.absolute_day(), ground, pace_divisor,
					substep_index, int(daily_budgets.get(code, -1))).arrived:
				var hb := fe.march.halted_by
				if Battle.of(state, code) == null and hb != "" and not ground.enemies(code, hb):
					spread_foe(repo, state, code, fe, aim, ground)
			ground.moved(code, state.foes[code])
	return arrived

## `record` is the regiment `code` as it stands; one with a departure is taken to write.
static func resume_departure(repo: DataRepository, state: GameState, code: String, record: Regiment) -> void:
	if record.march.departure == null:
		return
	var entry := Regiment.edit_of(state, code)
	var departure := entry.march.departure
	var dest := departure.dest()
	# A battle may have replaced the march order with a retreat/halt. Restore its
	# saved route after combat, but keep packing protection until the column moves.
	for k: String in ["halted_by", "halt_day", "halt_aim_m", "road_blocked_by"]:
		entry.march.unset(k)
	entry.dest_x_m = dest.x
	entry.dest_y_m = dest.y
	entry.order = ArmySystem.ORDER_MARCH
	entry.unset("facing_deg")
	ArmyRoute.clear_route(entry)
	var here := entry.at()
	var waypoints := StateRecord.from_pairs(departure.waypoints_m)
	var route := ArmyRoute.route_m_of(repo, here, waypoints, dest, ArmyRoute.is_naval(repo, state, code))
	if not waypoints.is_empty() or route.size() > 1:
		entry.march.route_m = StateRecord.to_pairs(route)
	if not waypoints.is_empty():
		entry.march.waypoints_m = StateRecord.to_pairs(waypoints)


## A host column halted by a FRIENDLY unit near its target does not queue down the
## road: it takes the nearest free camp-lattice slot round the target
## (CampSlots.free_slot from ring 1, `near_m` its halt point, held_taken), so the
## whole host stands at the town. Further than army_spread_reach_m from the target
## it stays where it halted unless its actual friendly blocker is inside that
## circle and touching within the two clearance radii plus army_clearance_touch_m.
## Slots remain inside the circle.
static func spread_foe(repo: DataRepository, state: GameState, code: String, entry: Regiment,
		aim: Vector2i, ground: MarchGround) -> void:
	var at := entry.at()
	if ground.units.is_empty():
		return
	var reach := int(repo.bal("army_spread_reach_m"))
	if MapCoords.dist2(at, aim) > reach * reach:
		var me := ground.unit(code)
		var blocker := ground.unit(entry.march.halted_by)
		var old_aim: Array = entry.march.halt_aim_m
		if old_aim.size() != 2 or Vector2i(old_aim[0], old_aim[1]) != aim \
				or me == null or blocker == null or ground.enemies(code, blocker.code):
			return
		var touch := me.radius + blocker.radius + int(repo.bal("army_clearance_touch_m"))
		if MapCoords.dist2(blocker.at, aim) > reach * reach or MapCoords.dist2(at, blocker.at) > touch * touch:
			return
	var arm := Units.arm_of(repo, Units.row(repo, code, state))
	var taken := ArmyGround.held_taken(repo, state, code)
	var slot := CampSlots.free_slot(repo, aim, arm, taken, "", false, at, 1, reach)
	if slot == CampSlots.NONE:
		slot = CampSlots.free_slot(repo, aim, arm, taken, "", true, at, 1, reach)
	if slot == CampSlots.NONE or MapCoords.dist2(slot, aim) > reach * reach:
		return
	entry.x_m = slot.x
	entry.y_m = slot.y
	entry.dest_x_m = slot.x
	entry.dest_y_m = slot.y
	entry.facing_deg = ArmyRoute.facing_to(slot, aim)


## Those of `arrivals` the player has not been told of, each marked told on its regiment
## (`arrival_told`). A regiment that comes to rest again under the same order, before the same
## blocker and within `army_arrival_told_m` of where it was reported, has not arrived anew: one that
## falls back or shuffles forward day by day is reported once.
static func untold_arrivals(repo: DataRepository, state: GameState, arrivals: Array) -> Array:
	var reach := int(repo.bal("army_arrival_told_m"))
	return arrivals.filter(func(code: String) -> bool:
		var entry: Regiment = state.regiments[code]
		var march := entry.march
		var before := march.road_blocked_by if march.road_blocked_by != "" else march.halted_by
		var told := march.arrival_told
		if told != null and told.order_id == entry.order_given() and told.before == before \
				and MapCoords.within_m(Vector2i(told.x_m, told.y_m), entry.at(), reach):
			return false
		Regiment.edit_of(state, code).march.arrival_told = Regiment.ArrivalTold.new(entry.order_given(), before, entry.at())
		return true)


## The news bar's line for a regiment that arrived today: its name and where
## it now stands. "" for a regiment not the player's realm's — a foreign
## column's march is not news. A message.
static func arrival_headline(repo: DataRepository, state: GameState, code: String) -> Variant:
	var reg := Units.row(repo, code, state)
	if reg == null or reg.kingdom_code != repo.resolve_realm("player_realm"):
		return ""
	var own: Regiment = state.regiments.get(code)
	var blocked := own.march.road_blocked_by if own != null else ""
	if blocked != "":
		return Msg.make("news.army.road_blocked", {"regiment": code,
			"blocker": Units.label_of(repo, blocked, state, blocked),
			"place": MapManors.place_label(repo, state, Units.position_of(repo, state, reg))})
	if ArmyAttack.foe_of(state, code) != "":
		return ""   # its foe may have moved on, and it is sent on in the morning: the attack says itself how it ends
	var halted_by := own.march.halted_by if own != null else ""
	if halted_by != "":
		return Msg.make("news.army.halt_short", {"regiment": code,
			"blocker": Units.label_of(repo, halted_by, state, halted_by),
			"place": MapManors.place_label(repo, state, Units.position_of(repo, state, reg))})
	return Msg.make("news.army.arrived", {"regiment": code,
		"place": MapManors.place_label(repo, state, Units.position_of(repo, state, reg))})


## The day now running's march of a regiment, whole metres: the corners of its route it
## passes today (a detour's too), then where the day leaves it (march_ahead on a
## copy of its row; `ground` as there). A courier delivering today changes nothing: his
## order takes effect as the day ENDS, after the march. Nothing is written.
static func day_path_of(repo: DataRepository, state: GameState, code: String, ground: MarchGround) -> Array:
	var walked := day_walk_of(repo, state, code, ground)
	return walked.passed + [walked.at]


## The same with the `share` of the day it takes: a foe stops the column where the two draw up against
## each other (BattleApproach), he too having walked his day so far. An unseen foe stops it as well, for
## there the two see each other: the map shows the halt when it happens, and never where he was before.
static func day_walk_of(repo: DataRepository, state: GameState, code: String, ground: MarchGround) -> MarchWalk:
	var record: Regiment = state.regiments.get(code)
	var entry: Regiment = record.clone() as Regiment if record != null else null
	var walked := march_ahead(repo, state, code, entry, ground)
	if record == null or ground == null or walked.at == record.at():
		return walked
	var today := MarchDay.new(code, record.at(), walked, day_walk_budget(repo, state, code))
	var share := BattleApproach.share_before_foes(repo, state, today, __foes_near(repo, state, today, ground))
	if share >= 1.0:
		return walked
	var road: Array = walked.passed + [walked.at]
	var stopped := MarchRoute.walk(record.at(), road, mini(floori(today.metres * share), ceili(MarchRoute.length_from(record.at(), road))))
	stopped.share = share
	return stopped


## The day of each foe who may come in sight of `own` today: farther off than the sight and both
## their marches, he cannot.
static func __foes_near(repo: DataRepository, state: GameState, own: MarchDay, ground: MarchGround) -> Array[MarchDay]:
	var out: Array[MarchDay] = []
	var reach := BattleApproach.sight_m(repo) + own.metres
	for foe: String in state.foes:
		var record: Regiment = state.foes[foe]
		var marches := record.order == ArmySystem.ORDER_MARCH
		var far := reach + (day_walk_budget(repo, state, foe) if marches else 0)
		if not MapCoords.within_m(Vector2i(own.road[0]), record.at(), far) or not Units.can_fight(repo, state, foe):
			continue
		if not ground.foe_days.has(foe):
			var walked := march_ahead(repo, state, foe, record.clone() as Regiment, ground)
			ground.foe_days[foe] = MarchDay.new(foe, record.at(), walked, day_walk_budget(repo, state, foe))
		out.append(ground.foe_days[foe])
	return out


## Where the day now running's march leaves a regiment whose state row is `entry`
## (a copy — day_path_of; a courier's order takes effect only
## as the day ends), and the corners it passes on the way; the map draws the piece
## walking it as the day runs. `ground` is made once for every column asked
## about, null for one that does not march. Nothing is written but `entry`.
static func march_ahead(repo: DataRepository, state: GameState, code: String, entry: Regiment,
		ground: MarchGround) -> MarchWalk:
	if entry != null:
		return march_one(repo, state, code, entry, state.absolute_day(), ground)
	var stands := MarchWalk.new()
	stands.at = MapCoords.pack_to_metres(repo, Units.position_of(repo, state, Units.row(repo, code, state)))
	return stands


## The whole metres a regiment on the march may walk today, 0 for one not marching.
## It marches EVENLY, as a courier rides: each day only its share of what is
## left — the metres ahead over the whole days they take at the day's pace
## (march_days), rounded up — so an N-day march is covered at one pace over
## all N and ends exactly as the Nth day ends.
static func day_walk_budget(repo: DataRepository, state: GameState, code: String) -> int:
	var entry := Regiment.of(state, code)
	if entry == null or entry.order != ArmySystem.ORDER_MARCH:
		return 0
	var here := entry.at()
	var pace := ArmyRoute.day_march_at(repo, state, code, MapCoords.metres_to_pack(repo, here), state.absolute_day(),
		entry.carry_days if entry.carry_days > 0 else -1)
	if pace <= 0:
		return 0
	var left := MarchRoute.length_from(here, ArmyRoute.path_of(entry))
	var days := int(ceil(float(left) / float(pace)))
	if days <= 1:
		return mini(pace, int(ceil(left)))
	return int(ceil(float(left) / float(days)))


## March only the entries saved when this day's movement phase began. A courier
## or AI route change later in the day must not replace today's order: `columns` are the
## regiments as that phase found them (DayColumn), and they are written as they walk.
static func march_day_saved(repo: DataRepository, state: GameState, pace_divisor: int,
		substep_index: int, columns: Dictionary[String, DayColumn]) -> Array:
	ArmySystem.ensure(repo, state)
	if columns.is_empty():
		return []   # no column marches today: the ground would go unread (~4 ms a substep)
	var arrived: Array = []
	var ground := MarchGround.of(repo, state)
	for table: Dictionary in [state.regiments, state.foes]:
		var codes: Array = table.keys().filter(func(c: Variant) -> bool: return columns.has(String(c)))
		codes.sort()
		for value: Variant in codes:
			var code := String(value)
			if entry_of(state, code) == null:
				ground.moved(code, null)
				continue
			var saved := columns[code]
			if saved.march_step == ([state.absolute_day(), substep_index] as Array[int]):
				ground.moved(code, entry_of(state, code))
				continue
			var current := Regiment.edit_of(state, code)
			if not current.tie.battle_retreat and current.tie.disengaging != 1:
				var bounded_now := BattleTaskSystem.credit_pursuit(repo, state, code, 0)
				if bounded_now or BattleTaskSystem.is_bounded(state, code):
					if current.order == ArmySystem.ORDER_MARCH:
						BattleContacts.halt(state, code)
					ArmyRoute.clear_route(current)
					__drop_departure(current)
					UnitGait.refresh(repo, state, code, current)
					retire_column(saved, current)
					ground.moved(code, current)
					continue
			if not Units.may_withdraw(state, code) or current.tie.captured:
				saved.x_m = current.x_m
				saved.y_m = current.y_m
				saved.order = ArmySystem.ORDER_GARRISON
				ground.moved(code, current)
				continue
			var command_changed := current.order_id != saved.order_id \
				or current.order != saved.order \
				or current.dest_x_m != saved.dest_x_m \
				or current.dest_y_m != saved.dest_y_m
			UnitGait.refresh(repo, state, code, current)
			var budget := saved.day_budget_m
			if budget <= 0 or not CampSystem.can_march_entry(current, state.absolute_day()):
				ground.moved(code, current)
				continue
			var walked_today := saved.day_walked_m
			@warning_ignore("integer_division")
			var step_budget := budget / maxi(pace_divisor, 1)
			if substep_index < budget % maxi(pace_divisor, 1):
				step_budget += 1
			if substep_index == pace_divisor - 1:
				step_budget = maxi(step_budget, budget - walked_today)
			# a running substep, paid first; packing is never shortened
			if saved.order == ArmySystem.ORDER_MARCH \
					and UnitGait.pays_run(repo, state, code, current, pace_divisor):
				step_budget = UnitGait.run_step_m(repo, step_budget)
			var was_packing := __packing(current)
			var walked := march_one(repo, state, code, saved, state.absolute_day(), ground,
				pace_divisor, substep_index, budget, step_budget)
			saved.day_walked_m = walked_today + walked.metres
			if saved.march.moved_day == state.absolute_day():
				current.march.moved_day = state.absolute_day()
			if not command_changed:
				__copy_keys(current, saved, ["camp_state", "departure", "moved_day"])
				if was_packing and not __packing(current):
					ArmyGround.leave(repo, state, code)
			elif walked.metres > 0:
				# the newer order found it where the day began and may have settled it there
				ArmyGround.leave(repo, state, code)
			if walked.arrived:
				if state.regiments.has(code):
					var halted_by := saved.march.halted_by
					if command_changed:
						current.x_m = saved.x_m
						current.y_m = saved.y_m
						if current.order == ArmySystem.ORDER_GARRISON and Battle.of(state, code) == null:
							current.dest_x_m = current.x_m
							current.dest_y_m = current.y_m
							ArmyGround.settle(repo, state, code)
					else:
						_publish_march_state(current, saved)
						if Battle.of(state, code) == null and (halted_by == "" or not ground.enemies(code, halted_by)):
							ArmyGround.settle(repo, state, code, saved.at() if halted_by != "" else CampSlots.NONE)
						var before := ground.unit(halted_by)
						if before != null:
							current.facing_deg = ArmyRoute.facing_to(saved.at(), before.at)
						if current.hold_after != null:
							var hold := current.hold_after
							current.hold_after = null
							current.facing_deg = posmod(hold.facing, 360)
							if hold.id >= current.stance_order_id:
								ArmyRoute.apply_hold(current, hold.stance, -1, hold.id)
						var draft := WarDraft.of(state, code)
						if draft != null and draft.only_halts():
							WarDraft.strike(state, code)
				else:
					var halted_by := saved.march.halted_by
					if Battle.of(state, code) == null and halted_by != "" and not ground.enemies(code, halted_by):
						# The halt made the halt point its destination (halt_before): round that, the column stays
						# where it is. It takes a slot round the point it was bound for.
						var halt_aim := saved.march.halt_aim_m
						var aim := Vector2i(int(halt_aim[0]), int(halt_aim[1]))
						spread_foe(repo, state, code, saved, aim, ground)
					if command_changed:
						current.x_m = saved.x_m
						current.y_m = saved.y_m
					else:
						_publish_march_state(current, saved)
				if state.regiments.has(code):
					arrived.append(code)
				if command_changed:
					retire_column(saved, current)
				else:
					_publish_march_state(saved, current)
			else:
				if command_changed:
					current.x_m = saved.x_m
					current.y_m = saved.y_m
					if substep_index >= pace_divisor - 1 and current.order == ArmySystem.ORDER_GARRISON and Battle.of(state, code) == null:
						current.dest_x_m = current.x_m
						current.dest_y_m = current.y_m
						ArmyGround.settle(repo, state, code)
						retire_column(saved, current)
				else:
					_publish_march_state(current, saved)
			if command_changed and current.order == ArmySystem.ORDER_MARCH:
				# Today's saved walk moved the start of tomorrow's newly ordered road.
				var here := current.at()
				var dest := Vector2i(current.dest_x_m, current.dest_y_m)
				var waypoints := StateRecord.from_pairs(current.march.waypoints_m)
				var route := ArmyRoute.route_m_of(repo, here, waypoints, dest, ArmyRoute.is_naval(repo, state, code))
				if not waypoints.is_empty() or route.size() > 1:
					current.march.route_m = StateRecord.to_pairs(route)
				else:
					current.march.unset("route_m")
			# pursuit bounds: a bound reached halts the march, today's saved walk included
			if not current.tie.battle_retreat and current.tie.disengaging != 1 \
					and BattleTaskSystem.credit_pursuit(repo, state, code, walked.metres, walked.stopped_by):
				ArmyRoute.clear_route(current)
				retire_column(saved, current)
			saved.march_step = [state.absolute_day(), substep_index]
			UnitGait.refresh(repo, state, code, current)
			ground.moved(code, current)
	return arrived


## The stored record of `code` to read; null for neither side's.
static func entry_of(state: GameState, code: String) -> Regiment:
	return Regiment.of(state, code)


static func __packing(entry: Regiment) -> bool:
	return entry.camp_state != null and entry.camp_state.phase == CampSystem.PACKING


static func __drop_departure(entry: Regiment) -> void:
	entry.march.departure = null
## Make `to` carry each of `keys` as `from` does: saved where `from` saves it, gone where not.
static func __copy_keys(to: Regiment, from: Regiment, keys: Array[String]) -> void:
	var source := from.to_dict()
	var taken := {}
	for key in keys:
		if key in to:
			to.unset(key)
		else:
			to.march.unset(key)
		if source.has(key):
			taken[key] = source[key]
	to.read(taken)


static func _publish_march_state(current: Regiment, marched: Regiment) -> void:
	__copy_keys(current, marched, ["x_m", "y_m", "dest_x_m", "dest_y_m", "order", "route_m", "waypoints_m",
			"waited", "waited_day", "wait_on", "halted_by", "halt_day", "halt_aim_m", "road_blocked_by", "gone_round"])


## The column is done for the day: it stands where `current` does.
static func retire_column(saved: DayColumn, current: Regiment) -> void:
	saved.x_m = current.x_m
	saved.y_m = current.y_m
	saved.dest_x_m = current.x_m
	saved.dest_y_m = current.y_m
	saved.order = ArmySystem.ORDER_GARRISON
	ArmyRoute.clear_route(saved)


## One regiment's day on the road, written to `entry`. Without `ground` nobody
## stands in its way.
static func march_one(repo: DataRepository, state: GameState, code: String, entry: Regiment,
		abs_day: int, ground: MarchGround = null, pace_divisor := 1,
		substep_index := 0, daily_budget := -1, step_budget := -1) -> MarchWalk:
	var today := MarchWalk.new()
	# its battle's round is still being written
	var fighting := Battle.of(state, code)
	today.held = fighting != null and fighting.pending_round != null
	if not today.held:
		today.arrived = __walk_one(repo, state, code, entry, abs_day, today, ground, pace_divisor,
			substep_index, daily_budget, step_budget)
	today.at = entry.at()
	return today


## The walk of march_one, told in `today`; true when it arrives.
static func __walk_one(repo: DataRepository, state: GameState, code: String, entry: Regiment,
		abs_day: int, today: MarchWalk, ground: MarchGround, pace_divisor: int,
		substep_index: int, daily_budget: int, step_budget: int) -> bool:
	if entry.tie.captured:
		return false
	if not Units.may_withdraw(state, code) \
			or entry.order != ArmySystem.ORDER_MARCH \
			or Units.row(repo, code, state) == null:
		return false
	if not CampSystem.can_march_entry(entry, abs_day):
		return false
	var here := entry.at()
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
		var daily_pace := ArmyRoute.day_march_at(repo, state, code, MapCoords.metres_to_pack(repo, here), abs_day,
			entry.carry_days if entry.carry_days > 0 else -1)
		if daily_pace <= 0:
			return false
		@warning_ignore("integer_division") # legacy one-call day movement, or direct substep callers
		full = daily_pace / divisor
		if substep_index < daily_pace % divisor:
			full += 1
	if full <= 0:
		return false
	# along its route when it has one, else
	# the straight line to the end — the same sums either way
	var path := ArmyRoute.path_of(entry)
	# the clearance: the
	# day's walk stops short of an enemy or an occupied end (a halt, which is an
	# arrival), goes round any other unit it would meet, through it where it
	# stands and there is no way round, or waits behind it
	var detoured := false
	var wait_m := -1
	var waiting_on := ""
	if ground != null and ground.unit(code) != null:
		var passes := 0
		var seed_names: Array = []     # the units it has gone round: later passes keep them in the clump
		var through: Array = []        # the units it goes through: later passes do not meet them again
		while true:
			var left_p := MarchRoute.length_from(here, path)
			var days_p := int(ceil(left_p / float(full)))
			var walk_p: int = mini(full, int(ceil(left_p / float(maxi(days_p, 1))))) \
				if daily_budget < 0 else mini(int(left_p), full)
			var verdict := MarchClearance.clearance(repo, state, code, entry, here, path, walk_p, ground, seed_names, through)
			if verdict.kind == MarchClearance.Verdict.Kind.FREE:
				break
			if verdict.kind == MarchClearance.Verdict.Kind.HALT:
				var before_contact: Array = path.slice(0, verdict.leg)
				before_contact.append(verdict.at)
				var approach := BattleTaskSystem.pursuit_walk(repo, state, code, entry, here, before_contact,
					ceili(MarchRoute.length_from(here, before_contact)))
				today.metres = approach.metres_from(here)
				today.limited = approach.limited
				today.stopped_by = approach.stopped_by
				if approach.stopped():
					_stop_pursuit(entry, approach.at, abs_day)
					today.passed = approach.passed
					return false
				today.passed = before_contact.slice(0, -1)
				halt_before(entry, verdict.at, ground.unit(verdict.blocker), abs_day)
				if entry.at() != here and __packing(entry):
					_release_camp_on_movement(entry)
				return true
			if verdict.kind == MarchClearance.Verdict.Kind.THROUGH:
				through.append_array(verdict.members)
				continue
			waiting_on = verdict.blocker
			if verdict.kind == MarchClearance.Verdict.Kind.WAIT:
				wait_m = verdict.dist
				break
			path = verdict.path
			seed_names.append_array(verdict.members)
			__remember_round(entry, verdict.members, ground)
			detoured = true
			if entry is DayColumn:
				(entry as DayColumn).day_detoured = true
			passes += 1
			if passes >= 4:
				wait_m = 0   # the way round meets one unit after another: it waits
				break
	if wait_m >= 0:
		# a column that waits two days running for a road that does not clear
		# stops where it stands: of two waiting on each other, the later code;
		# the crown is told (arrival_headline), the AI simply re-plans
		if entry.march.waited_day != abs_day:
			entry.march.waited = entry.march.waited + 1
			entry.march.waited_day = abs_day
		entry.march.wait_on = waiting_on
		if entry.march.waited >= 2 and _gives_way(state, code, waiting_on):
			_stop_blocked(entry, here, waiting_on)
			return true
	else:
		entry.march.unset("waited")
		entry.march.unset("wait_on")
	var left := MarchRoute.length_from(here, path)
	var days := int(ceil(left / float(full)))
	var step: int = mini(full, int(ceil(left / float(maxi(days, 1))))) \
		if daily_budget < 0 else mini(full, ceili(left))
	if wait_m >= 0:
		step = mini(step, wait_m)
		days = maxi(days, 2)    # waiting behind a unit never arrives
	var walked := BattleTaskSystem.pursuit_walk(repo, state, code, entry, here, path, step)
	var after_walk := MarchRoute.length_from(walked.at, walked.ahead)
	today.metres = walked.metres_from(here) if walked.limited else maxi(0, ceili(left - after_walk))
	today.limited = walked.limited
	today.stopped_by = walked.stopped_by
	if walked.stopped():
		_stop_pursuit(entry, walked.at, abs_day)
		today.passed = walked.passed
		return false
	var column := entry as DayColumn
	var final_rounding_arrival := column != null and daily_budget >= 0 and substep_index == divisor - 1 \
		and column.finish_today and not column.day_detoured \
		and entry.march.halted_by.is_empty() and after_walk <= float(divisor) \
		and not walked.limited
	if wait_m < 0 and (walked.ahead.is_empty() or (not walked.limited \
			and (left <= full or after_walk <= 1.0 or final_rounding_arrival))):
		entry.x_m = entry.dest_x_m
		entry.y_m = entry.dest_y_m
		if entry.at() != here:
			_release_camp_on_movement(entry)
		entry.march.moved_day = abs_day
		entry.order = ArmySystem.ORDER_GARRISON          # arrived: it holds the ground it was sent to
		ArmyRoute.clear_route(entry)
		today.passed = path
		return true
	entry.x_m = walked.at.x
	entry.y_m = walked.at.y
	if entry.at() != here:
		_release_camp_on_movement(entry)
	entry.march.moved_day = abs_day
	today.passed = walked.passed
	if not entry.march.route_m.is_empty() or detoured:
		# new arrays, never the old ones cut: a preview walks a copy
		entry.march.route_m = StateRecord.to_pairs(walked.ahead)
		var wps := StateRecord.from_pairs(entry.march.waypoints_m)
		if detoured:
			wps = wps.filter(func(p: Vector2i) -> bool: return p in path)   # one the way round skipped is gone
		for p: Vector2i in walked.passed:
			if not wps.is_empty() and wps[0] == p:
				wps = wps.slice(1)
		if not entry.march.waypoints_m.is_empty() or not wps.is_empty():
			entry.march.waypoints_m = StateRecord.to_pairs(wps)
	return false

## Keeps on the march which of `members`, the units its road was just bent round, stand.
static func __remember_round(entry: Regiment, members: Array, ground: MarchGround) -> void:
	var known := entry.march.gone_round
	var fresh := members.filter(func(c: String) -> bool: return not c in known and not ground.unit(c).marching)
	if not fresh.is_empty():
		entry.march.gone_round = known + fresh   # a new array: a preview walks a copy


## A pursuit limit stops advance at the physical point; camping must not snap
## it to a town slot or remove an encounter that is still in contact.
static func _stop_pursuit(entry: Regiment, at: Vector2i, abs_day: int) -> void:
	if entry.at() != at:
		_release_camp_on_movement(entry)
	entry.x_m = at.x
	entry.y_m = at.y
	entry.dest_x_m = at.x
	entry.dest_y_m = at.y
	entry.order = ArmySystem.ORDER_GARRISON
	entry.march.moved_day = abs_day
	ArmyRoute.clear_route(entry)
	ArmyRoute.drop_hold(entry)
	__drop_departure(entry)


static func _release_camp_on_movement(entry: Regiment) -> void:
	if not __packing(entry):
		return
	CampSystem.departure_started(entry)
	__drop_departure(entry)


## Whether a column waiting on `blocker` is the one to stop: always unless the
## blocker waits on it too and has the later code.
static func _gives_way(state: GameState, code: String, blocker: String) -> bool:
	var other := Regiment.of(state, blocker)
	var mutual := other != null and other.march.wait_on == code and other.march.waited >= 1
	return not mutual or code > blocker


## A column that gave way: halted where it stands, its road dropped, marked
## `road_blocked_by` (the news bar's "road blocked").
static func _stop_blocked(entry: Regiment, at: Vector2i, blocker: String) -> void:
	entry.dest_x_m = at.x
	entry.dest_y_m = at.y
	entry.order = ArmySystem.ORDER_GARRISON
	ArmyRoute.clear_route(entry)
	ArmyRoute.drop_hold(entry)
	entry.march.unset("waited")
	entry.march.unset("wait_on")
	entry.march.road_blocked_by = blocker


## A column halted at `at` before `blocker`: an ARRIVAL there (order garrison,
## the destination here, the road and any hold parked for it dropped), marked
## `halted_by` and `halt_day`, and facing the unit.
static func halt_before(entry: Regiment, at: Vector2i, blocker: MarchGround.Holder, abs_day: int) -> void:
	entry.march.halt_aim_m = [entry.dest_x_m, entry.dest_y_m]   # where it was bound
	entry.x_m = at.x
	entry.y_m = at.y
	entry.dest_x_m = at.x
	entry.dest_y_m = at.y
	entry.order = ArmySystem.ORDER_GARRISON
	ArmyRoute.clear_route(entry)
	ArmyRoute.drop_hold(entry)
	entry.march.halted_by = blocker.code
	entry.march.halt_day = abs_day
	entry.facing_deg = ArmyRoute.facing_to(at, blocker.at)
