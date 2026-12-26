class_name CourierArrivals
extends RefCounted
## The couriers' day and what they bring: each rides (CourierSystem), and one who arrives hands over what
## he carries, an order to its unit, a decree to its place, a summons to its house, a report to the king.
## A courier of a prisoner's letter rides by PrisonerCommunications, a spy reports by SpySystem.


## An order on its way to a unit, or obeyed at once because the king gave it himself.
class Sent:
	extends RefCounted
	var order_id := 0  ## his courier's id, or the number the king's own order took
	var rider: Courier  ## null for an order the king gave himself
	var obeyed: Delivery  ## null while it rides


## Where a courier's next day on the road takes him.
class Ahead:
	extends RefCounted
	var points: Array = []  ## the points he passes, whole metres, the last where the day leaves him; empty when he will not ride
	var share := 1.0  ## of the day that his ride takes
	var ends := false  ## it delivers, as the day ends


## One DAY on the road for every courier, in id order (TickEngine, after
## the day's marches are set up: an order delivered today is marched
## on from tomorrow). Returns the day's events for the news bar; his setting
## out is said when the day he rides begins (setting_out), not here.
static func ride_day(repo: DataRepository, state: GameState) -> Array:
	var events: Array = []
	var today := state.absolute_day()
	for i in state.couriers.size():
		StateRecord.edit_at(state.couriers, i).touch()
	var keep: Array[Courier] = []
	for c in CourierSystem.in_order(state):
		if ride_one(repo, state, c, today, events):
			keep.append(c)
	state.couriers = keep
	# a decree whose last courier is home files its reach letter
	LawDecrees.close_rides(repo, state, events)
	return events


## One day of courier `c`, who is the caller's to write; false when he is done (delivered, lost, or
## out of time).
static func ride_one(repo: DataRepository, state: GameState, c: Courier, today: int, events: Array) -> bool:
	if c.is_letter():
		return PrisonerCommunications.ride(repo, state, c, today, events)
	if not state.regiments.has(c.target) and c.orders.any(func(o: CourierOrder) -> bool: return o is CourierOrder.Warrant):
		__lapse_warrants(repo, state, c, Msg.make("army.warrant.target_not_ours"))
		events.append(CourierSystem.event_of("lost", c))
		return false
	if CourierSystem.lost_his_unit(repo, state, c):
		__lapse_warrants(repo, state, c, Msg.make("army.warrant.target_lost"))
		events.append(CourierSystem.event_of("lost", c))
		return false
	c.days += 1
	if c.days > int(repo.bal("courier_max_days")):
		__lapse_warrants(repo, state, c, Msg.make("army.warrant.deadline_passed"))
		events.append(CourierSystem.spy_placed(repo, state, c, CourierSystem.event_of("fuse", c)))
		return false
	CourierSystem.aim_anew(repo, state, c)
	@warning_ignore("return_value_discarded")  # the budget left matters only to the preview
	CourierSystem.advance(repo, state, c, today, events)
	if not c.path.is_empty():
		return true
	events.append(SpySystem.observe(repo, state, c) if c.is_spy() else deliver(repo, state, c))
	return false


## Where a courier's NEXT day on the road takes him: the kernel's own ride run
## on a copy, so the map draws him riding it as the day passes instead of a
## day behind. He rides evenly to the day's end, so his ride takes the whole of it, and when it
## ends his errand the map fades him out then. Nothing of `state` or `c` is written.
static func ride_ahead(repo: DataRepository, state: GameState, c: Courier) -> Ahead:
	var ahead := Ahead.new()
	if CourierSystem.lost_his_unit(repo, state, c):
		return ahead
	var copy := c.clone()
	if not c.is_letter():
		CourierSystem.aim_anew(repo, state, copy)
	elif not Msg.is_blank(PrisonerCommunications.prepare(repo, state, copy)):
		return ahead
	var before := copy.path.duplicate()
	var day := state.absolute_day()
	var pace := CourierSystem.day_pace(repo, state, copy, day)
	var left := CourierSystem.advance(repo, state, copy, day, [])
	ahead.points = CourierSystem.passed_points(before, copy.path.size(), copy.at())
	ahead.share = 1.0 - float(left) / float(pace) if pace > 0 else 1.0
	ahead.ends = copy.path.is_empty()
	return ahead


## His orders take effect in the sequence they were given — each unless the
## column already obeys a NEWER one of its sort (a higher courier id), in
## which case that one is set aside. A courier who reached the column files
## ONE receipt naming them all; a supply order riding to its town files none
## (the supply dispatch tells of it). His event is "delivered" when any order
## was; a supply point that set its wagons rolling adds `supply` (SupplyLines'
## set_out events, the day's dispatch).
static func deliver(repo: DataRepository, state: GameState, c: Courier) -> Dictionary:
	if c.is_king_report():
		__hand_over_report(repo, state, c.first() as CourierOrder.Report)
		return CourierSystem.event_of("delivered", c)
	# a decree writes its place's law and touches no order of the column
	if c.first() is CourierOrder.Decree:
		return LawDecrees.deliver(repo, state, c)
	# a summons is answered by its house the day it arrives
	if c.house_bound():
		HouseSummons.arrive(repo, state, (c.first() as CourierOrder.Summons).house)
		return CourierSystem.event_of("delivered", c)
	var said: Array = []
	var type := Delivery.STALE
	var delivered := false
	var rolling: Array = []
	for order in c.orders:
		var done := deliver_one(repo, state, c, order)
		type = done.type
		delivered = delivered or type == Delivery.DELIVERED
		said.append(done.said)
		if not done.set_out.is_empty():
			rolling.append(done.set_out)
	var ev := CourierSystem.event_of(Delivery.DELIVERED if delivered else type, c)
	if not rolling.is_empty():
		ev["supply"] = rolling
	if c.to_town() == "" and said.any(func(t: Variant) -> bool: return not Msg.is_ok(t)):
		MissiveLog.add(repo, state, OrderLetters.receipt(repo, state, c.target, said))
	return ev


static func __hand_over_report(repo: DataRepository, state: GameState, brought: CourierOrder.Report) -> void:
	if brought.letter != null:
		var written := brought.letter.clone()
		written.day = state.absolute_day()
		MissiveLog.add(repo, state, written)
		return
	var report := brought.report
	BattleEvents.receive_report(state, report)
	var facts: Array[Missive.Fact] = []
	for fact in report.facts:
		facts.append(fact.clone() as Missive.Fact)
	if facts.is_empty():
		facts.append(Missive.Said.new("battle_report", Msg.make("letter.label.report"), Msg.make("letter.battle_report_reached")))
	var letter := Missive.new("king_report", "credible", state.absolute_day(),
		MapTarget.king().placed(MapCoords.metres_to_pack(repo, KingSystem.position(state))),
		report.title if report.holds("title") else Msg.make("letter.title.king_report"), facts)
	letter.battle = Missive.Fought.of_report(report)
	MissiveLog.add(repo, state, letter)


## An order the king gives himself, obeyed at once.
static func deliver_local(repo: DataRepository, state: GameState, code: String, order: CourierOrder) -> Sent:
	var entry: Regiment = state.regiments.get(code)
	state.next_courier_id += 1
	var stance := order as CourierOrder.Stance
	if stance != null and stance.on_arrival:
		stance.march_order_id = entry.order_given() if entry != null else 0
	var by_hand := Courier.new(state.next_courier_id, "", code)
	var supply := order as CourierOrder.Supply
	if supply != null and supply.action_code == "SUPPLY_POINT_SET":
		SupplyLines.order_set(state, code, supply.town, supply.rate, by_hand.id)
	var sent := Sent.new()
	sent.order_id = by_hand.id
	sent.obeyed = deliver_one(repo, state, by_hand, order, true)
	if not Msg.is_ok(sent.obeyed.said):
		MissiveLog.add(repo, state, OrderLetters.receipt(repo, state, code, [sent.obeyed.said]))
	return sent


## Delivers one of a courier's orders to the unit he rides to; `local`: the king gives it himself.
static func deliver_one(repo: DataRepository, state: GameState, c: Courier, order: CourierOrder, local := false) -> Delivery:
	if order is CourierOrder.Warrant:
		return __deliver_warrant(repo, state, c, order)
	if order is CourierOrder.SiegePlan or order is CourierOrder.Assault:
		return __deliver_siege(repo, state, c, order)
	if order is CourierOrder.Supply or order is CourierOrder.Carry:
		var supplied := SupplyLines.deliver(repo, state, c, order)
		supplied.said = stale_said() if supplied.type == Delivery.STALE else OrderLetters.order_said(repo, state, order)
		return supplied
	if order.action_code == "BATTLE_FORMATION":
		# A formation courier from an old save arrives to retired formations.
		return Delivery.new(Delivery.LAPSED, Msg.make(BattleFormation.RETIRED))
	var code := c.target
	var entry: Regiment = state.regiments.get(code)
	if order is CourierOrder.Stance:
		return __deliver_stance(repo, state, c, order, entry)
	if entry != null and entry.order_id > c.id:
		return __stale()
	match order.action_code:
		"ARMY_MARCH":
			if state.military_rosters.has(code):
				var commander := UnitRoster.commander_of(state, code)
				if commander == "" or not MilitaryCommanders.eligible_for_unit(repo, state, code, commander):
					return Delivery.new(Delivery.LAPSED, Msg.make("courier.said.no_commander"))
			__leave_tasks(state, code)
			var march := order as CourierOrder.March
			ArmyRoute.set_march_m(repo, state, code, march.dest(), march.waypoints(), not local)
			if march.foe != "" and state.regiments.has(code):
				Regiment.edit_of(state, code).follow_foe = march.foe
		"ARMY_GARRISON":
			__leave_tasks(state, code)
			ArmyRoute.set_garrison(repo, state, code)
		"ARMY_SEAT":
			__leave_tasks(state, code)
			if entry != null:
				Regiment.edit_of(state, code).unset("follow_foe")
			if not ArmyGround.take_seat(repo, state, code):
				if state.regiments.has(code):
					Regiment.edit_of(state, code).order_id = c.id
				return Delivery.new(Delivery.LAPSED)
	if state.regiments.has(code):
		Regiment.edit_of(state, code).order_id = c.id
	return Delivery.new(Delivery.DELIVERED, OrderLetters.order_said(repo, state, order))


## An order for the king's siege, given to the commander there.
static func __deliver_siege(repo: DataRepository, state: GameState, c: Courier, order: CourierOrder) -> Delivery:
	var plan := order as CourierOrder.SiegePlan
	var why: Dictionary
	if plan == null:
		why = SiegeOrders.take_assault(repo, state, (order as CourierOrder.Assault).town, c.target)
	else:
		var rec := Siege.at_town(state, plan.town)
		if rec != null and rec.plan_order > c.id:
			return __stale()
		why = SiegeOrders.take_plan(repo, state, plan.town, c.target, plan.alloc, c.id)
	return Delivery.new(Delivery.DELIVERED, OrderLetters.order_said(repo, state, order)) if Msg.is_ok(why) \
		else Delivery.new(Delivery.LAPSED, why)


## A march, a garrison's or a seat's order ends the area tasks its unit is under.
static func __leave_tasks(state: GameState, code: String) -> void:
	ArmyTasks.release(state, code, Msg.make("army.task.newer_order"))


## An area task and the orders of deliver_one overtake each other: a unit does what the newest
## courier brought, of either sort.
static func __deliver_warrant(repo: DataRepository, state: GameState, c: Courier, order: CourierOrder.Warrant) -> Delivery:
	var code := c.target
	if order is CourierOrder.AreaWarrant:
		var got := ArmyTasks.receive(repo, state, order.army_task_id, order.task_revision, code)
		var entry: Regiment = state.regiments.get(code)
		match got.status:
			ArmyTasks.Receipt.SUPERSEDED:
				return __stale()
			ArmyTasks.Receipt.RECEIVED, ArmyTasks.Receipt.CANCELLED:
				if entry != null and entry.order_id > c.id:
					__leave_tasks(state, code)
					return __stale()
				if entry != null:
					Regiment.edit_of(state, code).order_id = c.id
				return Delivery.new(Delivery.DELIVERED, got.said)
		return Delivery.new(Delivery.LAPSED, got.said)
	if order is CourierOrder.BattleWarrant:
		if not state.battle_orders.has(order.battle_order_id):
			return Delivery.new(Delivery.LAPSED, Msg.make("order.refused.warrant_unknown"))
		var fought := BattleOrders.deliver(repo, state, order.battle_order_id)
		return Delivery.new(Delivery.DELIVERED if fought.status == BattleOrder.DELIVERED else Delivery.LAPSED, fought.reason)
	var id: String = (order as CourierOrder.UnitWarrant).unit_task_id
	var task := BattleTaskSystem.task_by_id(state, id)
	if task == null:
		return Delivery.new(Delivery.LAPSED, Msg.make("order.refused.unit_task_unknown_warrant"))
	if task.request.unit != code:
		return Delivery.new(Delivery.LAPSED, Msg.make("order.refused.unit_task_other_recipient"))
	task = BattleTaskSystem.deliver_task(repo, state, id)
	return Delivery.new(Delivery.DELIVERED if task.status == UnitTask.RECEIVED else Delivery.LAPSED, task.reason)


## A standing battle order (ARMY_STANCE) has its own newest-wins count
## (`stance_order_id`), apart from the march's: it waits in `stance_next` and
## BattleSystem.settle_stances makes it the stance at the end of the day's
## battles, so it fights from the next day. A front's `on_arrival` stance is
## parked as `hold_after` {stance, facing, id} while its march (the same
## courier's, delivered just before) runs, and ArmyMarch.march_day gives it
## on the day the column arrives; a stale march (a newer order_id) makes it
## stale too, and a column not marching takes it at once.
static func __deliver_stance(repo: DataRepository, state: GameState, c: Courier, order: CourierOrder.Stance, entry: Regiment) -> Delivery:
	if entry == null or entry.stance_order_id > c.id:
		return __stale()
	var stance := order.stance if order.stance != "" else ArmySystem.STANCE_DEFAULT
	var done := Delivery.new(Delivery.DELIVERED, OrderLetters.order_said(repo, state, order))
	if order.on_arrival:
		if entry.order_given() != (order.march_order_id if order.march_order_id >= 0 else c.id):
			return __stale()
		if entry.order == ArmySystem.ORDER_MARCH:
			Regiment.edit_of(state, c.target).hold_after = Regiment.HoldAfter.new(stance, maxi(order.facing, 0), c.id)
			return done
	ArmyRoute.apply_hold(Regiment.edit_of(state, c.target), stance, order.facing, c.id)
	return done


## Lapses the warrants a courier carries, for `reason`.
static func __lapse_warrants(repo: DataRepository, state: GameState, c: Courier, reason: Variant) -> void:
	for order in c.orders:
		if order is CourierOrder.UnitWarrant:
			BattleTaskSystem.invalidate_task(state, order.unit_task_id, reason)
		elif order is CourierOrder.AreaWarrant:
			ArmyTasks.lapse(state, order.army_task_id, order.task_revision, c.target, reason)
		elif order is CourierOrder.BattleWarrant:
			BattleOrders.invalidate(repo, state, order.battle_order_id, reason)


## What a courier whose orders newer ones overtook says (a receipt's line), a message.
static func stale_said() -> Dictionary:
	return Msg.make("courier.said.stale")


static func __stale() -> Delivery:
	return Delivery.new(Delivery.STALE, stale_said())
