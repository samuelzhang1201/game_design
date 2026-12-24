class_name CourierSystem
extends RefCounted
## Couriers: an order to a regiment rides from the king's physical position and takes effect
## only when the courier reaches the column. One courier per TARGET BATCH: an order for a
## regiment whose courier has not yet set out rides with him (`orders`, run in sequence on
## delivery, one fee, one receipt); gone on delivery. The route is the road network's
## fastest (RoadGraph); the pace each day is the stretch's kind, the height tier it starts
## on and the province's weather (Weather). Whole metres and whole per-mille throughout;
## couriers ride in id order.
##
## A courier rides EVENLY to the end of the day he arrives: each day he rides
## only his share of what is left — the clear-road metres still ahead over the
## whole days they take (day_pace) — so a trip of N days is covered at one
## pace over all N and ends exactly as the Nth day ends; the order takes
## effect then. The day's march is set up BEFORE the couriers ride (TickEngine),
## so the column acts on it from the next day. Every day count shown is a count of day-ends, the day
## the clock is started on being the first.

const ORDINARY := "ordinary"
const SECRET := "secret"
const SPY := "spy"
const KING_REPORT := "king_report"


## What came of an order that reached its unit: what a receipt says of it, and the wagons it set rolling.
class Delivery:
	extends RefCounted
	const DELIVERED := "delivered"
	## A newer order had come first.
	const STALE := "stale"
	## It could no longer be obeyed.
	const LAPSED := "lapsed"
	var type := ""
	var said: Variant = ""  ## a message; "" or Msg.ok() for nothing
	var set_out: Dictionary = {}  ## the day's supply news (SupplyLines.set_out_news); {} for none

	func _init(p_type := DELIVERED, p_said: Variant = "") -> void:
		type = p_type
		said = p_said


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


## Whether a regiment's orders ride by courier: every land regiment; a fleet
## takes its orders directly.
static func carries_orders(reg: Dictionary) -> bool:
	return String(reg.get("is_naval", "0")) != "1"


static func fee_gold(repo: DataRepository, kind: String) -> int:
	return int((repo.courier_kinds.get(kind, {}) as Dictionary).get("fee_gold", 0))


## Clear-road metres a courier of this kind rides in a day.
static func day_budget(repo: DataRepository, kind: String) -> int:
	return int(repo.bal("courier_base_km_per_day")) \
		* int((repo.courier_kinds.get(kind, {}) as Dictionary).get("speed_permille", 1000))


## Where couriers ride from, in pack px: the realm's capital while the realm
## holds its province; else the most populous town of the first province the
## realm holds, in order: the crown's home province, its controlled provinces,
## then any province by code.
static func origin(repo: DataRepository, state: GameState) -> Vector2:
	if state.king_state.is_placed():
		return ArmyRoute.metres_to_pack(repo, KingSystem.position(state))
	var realm := repo.resolve_realm("player_realm")
	var cap := String((repo.kingdoms.get(realm, {}) as Dictionary).get("capital_burg", ""))
	if repo.burgs.has(cap) and _holds(repo, state, String(repo.burgs[cap]["province_code"]), realm):
		return _burg_px(repo.burgs[cap])
	var order: Array = []
	var home := MapManors.home_province(repo, state)
	if home != "":
		order.append(home)
	for p: String in MapManors.controlled_provinces(repo, state):
		if not p in order:
			order.append(p)
	var rest := repo.provinces.keys()
	rest.sort()
	for p: String in rest:
		if not p in order:
			order.append(p)
	var codes := repo.burgs.keys()
	codes.sort()
	for p: String in order:
		if not _holds(repo, state, p, realm):
			continue
		var best := ""
		var best_pop := -1
		for b: String in codes:
			var row: Dictionary = repo.burgs[b]
			if String(row["province_code"]) != p:
				continue
			var pop := int(float(row["population"]))
			if pop > best_pop:
				best = b
				best_pop = pop
		if best != "":
			return _burg_px(repo.burgs[best])
	return _burg_px(repo.burgs[cap]) if repo.burgs.has(cap) else Vector2.ZERO


static func _holds(repo: DataRepository, state: GameState, province: String, realm: String) -> bool:
	return MapOwnership.owner_of(repo, state, province) == realm


static func _burg_px(b: Dictionary) -> Vector2:
	return Vector2(float(b["x"]), float(b["y"]))


## The waypoints from one point to another, [x_m, y_m, kind] each (the kind
## of the stretch INTO it): across country to the nearest road node, the
## courier network's fastest route (roads, trails and rivers, gone round
## ground too steep) to the reached node nearest the target, across country
## (water open, at sea pace) to the target; the off-network legs go round
## scarps by MarchPath's water-open grid. Farther than
## courier_offroad_max_km from any node: one such leg.
static func path_between(repo: DataRepository, from_px: Vector2, to_px: Vector2) -> Array:
	var a := ArmyRoute.pack_to_metres(repo, from_px)
	var b := ArmyRoute.pack_to_metres(repo, to_px)
	var g := RoadGraph.courier_of_pack(repo)
	var grid := MarchPath.of_pack(repo, true)
	var reach := float(repo.bal("courier_offroad_max_km")) * 1000.0
	var start := g.nearest(a)
	if start < 0 or Vector2(a).distance_to(Vector2(g.nodes[start])) > reach:
		return RoadGraph.across(repo, grid, a, b)
	var tree := g.shortest(start)
	var goal := g.nearest(b, tree["dist"])
	# a start ON the network (the capital is a road node) takes no leg to itself
	var way: Array = [] if g.nodes[start] == a else RoadGraph.across(repo, grid, a, g.nodes[start])
	way.append_array(g.route(tree, goal))
	way.append_array(RoadGraph.across(repo, grid, g.nodes[goal], b))
	return way


## A stretch's pace as a product of per-milles out of 10^9: its kind x the
## height tier where it starts (none at sea) x the weather there.
static func stretch_factor(repo: DataRepository, kind: String, at_m: Vector2i, weather: String) -> int:
	var tier := 1000 if kind == "sea" else RoadGraph.tier_permille(repo, Vector2(at_m))
	return RoadGraph.factor_permille(repo, kind) * tier * Weather.speed_permille(repo, weather)


## Clear-road metres from a point along a path, each stretch at its start's
## weather on `abs_day`.
static func need_along(repo: DataRepository, state: GameState, from_m: Vector2i, path: Array,
		abs_day: int) -> int:
	var need := 0
	var here := from_m
	for p: Array in path:
		var to := Vector2i(int(p[0]), int(p[1]))
		var wx := Weather.at(repo, state, ArmyRoute.metres_to_pack(repo, here), abs_day)
		need += RoadGraph.stretch_need(int(round(Vector2(here).distance_to(Vector2(to)))),
			stretch_factor(repo, String(p[2]), here, wx))
		here = to
	return need


## Whole days to ride `need` clear-road metres, rounded up, at least one.
static func days_for(repo: DataRepository, kind: String, need: int) -> int:
	var b := maxi(1, day_budget(repo, kind))
	@warning_ignore("integer_division")  # whole days, rounded up
	return maxi(1, (need + b - 1) / b)


## Send a courier of `kind` with `order` for regiment `code` — or hand it to
## the courier already waiting to ride there (`joinable`). Charges nothing:
## the fee is ActionSystem's ledger line, paid only for a new courier.
static func dispatch(repo: DataRepository, state: GameState, kind: String, code: String,
		order: CourierOrder) -> Courier:
	return dispatch_to(repo, state, kind, code, order,
		ArmyRoute.position_of(repo, state, Units.row(repo, code, state)))


## A courier for regiment `code` whose road ends at `to_px` — the regiment
## itself (dispatch), or its supply TOWN (`order.to_town`): such a courier is
## never re-aimed at the column. Null for a foe's code (GameState.foes): callers must validate first.
static func dispatch_to(repo: DataRepository, state: GameState, kind: String, code: String,
		order: CourierOrder, to_px: Vector2) -> Courier:
	if ArmySystem.is_foe(state, code):
		return null   # a foe is nobody's to command: Units.record_or_start reads it, the crown's couriers never ride to it
	var waiting := joinable(state, kind, code, order)
	if waiting != null:
		waiting = Courier.edit_of(state, waiting.id)
		waiting.orders.append(order)
		return waiting
	return __set_out(repo, state, kind, code, order, origin(repo, state), to_px)


## A spy bound for a point: a courier whose target is
## the point itself; his road is set once and never re-aimed.
static func dispatch_spy(repo: DataRepository, state: GameState, to_px: Vector2) -> Courier:
	return __set_out(repo, state, SPY, "", CourierOrder.new("SPY_SEND"), origin(repo, state), to_px)


## A battle report rides from the battle to the king's current position. Its
## route is refreshed at each day-end from the courier's actual current point.
static func dispatch_king_report(repo: DataRepository, state: GameState, battle_id: int,
		battle_event: Dictionary = {}) -> Courier:
	var battle := BattleSystem.battle_by_id(state, battle_id)
	var told := battle_event.has("place_x_m")
	if not told and battle == null:
		return null
	var from := Vector2i(int(battle_event.get("place_x_m", 0)), int(battle_event.get("place_y_m", 0))) if told else battle.at()
	var place: Variant = BattleSystem.place_label(repo, state, String(battle_event.get("town", "")) if told else battle.town, from)
	return __set_out(repo, state, KING_REPORT, "",
		CourierOrder.Report.new(battle_id, battle_event.get("report", {}).duplicate(true), place),
		ArmyRoute.metres_to_pack(repo, from), ArmyRoute.metres_to_pack(repo, KingSystem.position(state)))


## A new courier with `order`, who leaves `from` today for `to`, pack px.
static func __set_out(repo: DataRepository, state: GameState, kind: String, target: String, order: CourierOrder,
		from: Vector2, to: Vector2) -> Courier:
	state.next_courier_id += 1
	var c := Courier.new(state.next_courier_id, kind, target, ArmyRoute.pack_to_metres(repo, from),
		ArmyRoute.pack_to_metres(repo, to), state.absolute_day())
	c.path = path_between(repo, from, to)
	c.orders = [order]
	state.couriers.append(c)
	return c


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
		MissiveLog.add(repo, state, MissiveWriter.receipt(repo, state, code, [sent.obeyed.said]))
	return sent


## The courier an order for `code` rides with instead of a courier of its own
## (null for none): the NEWEST courier for that regiment, of
## the same kind, not yet set out (issued today, no day ridden), who carries
## nothing that rides alone; never for an order that rides alone itself
## (CourierOrder.rides_alone; `order` null: an order like any other). The newest only, so the orders a
## column receives keep the order they were given in.
static func joinable(state: GameState, kind: String, code: String, order: CourierOrder = null) -> Courier:
	if kind == SPY or (order != null and order.rides_alone()):
		return null
	var newest: Courier = null
	for c in state.couriers:
		if c.target == code and (newest == null or c.id > newest.id):
			newest = c
	if newest == null or newest.kind != kind or not newest.waits(state.absolute_day()) \
			or newest.id < __newest_order(state, code) \
			or newest.orders.any(func(o: CourierOrder) -> bool: return o.rides_alone()):
		return null
	return newest


## The number of the newest order `code` has had, of any sort; 0 for none.
static func __newest_order(state: GameState, code: String) -> int:
	var newest := 0
	var entry: Regiment = state.regiments.get(code)
	if entry != null:
		newest = maxi(entry.order_id, maxi(entry.stance_order_id, entry.carry_order_id))
	var supply := SupplyLines.line(state, code)
	if supply != null:
		newest = maxi(newest, maxi(supply.order_id, supply.pending.order_id if supply.pending != null else 0))
	return newest


## The absolute day a courier rides next: the day now running, ridden as it
## ends (TickEngine). The ETAs read it so they agree with the ride.
static func _ride_day_of(state: GameState) -> int:
	return state.absolute_day()


## Days a courier still has to ride — the day now running the first, his last
## ending as he delivers — the weather of his next day held.
static func days_left(repo: DataRepository, state: GameState, c: Courier) -> int:
	return days_for(repo, c.kind, need_along(repo, state, c.at(), c.path, _ride_day_of(state)))


## Days a spy sent now would ride to reach `to_px`, the route and today's
## weather held (SPY_SEND's refusal past the fuse).
static func spy_eta_days(repo: DataRepository, state: GameState, to_px: Vector2) -> int:
	var from := origin(repo, state)
	var path := path_between(repo, from, to_px)
	return days_for(repo, SPY, need_along(repo, state, ArmyRoute.pack_to_metres(repo, from),
		path, _ride_day_of(state)))


## The aim ruler's estimate: days for a courier sent now to reach the
## regiment — counted in day-ends, the day now running (or about to run) the
## first — the route and his first day's weather held. 0 for no regiment.
static func eta_days(repo: DataRepository, state: GameState, kind: String, code: String) -> int:
	var reg := Units.row(repo, code, state)
	if reg.is_empty():
		return 0
	var from := origin(repo, state)
	var path := path_between(repo, from, ArmyRoute.position_of(repo, state, reg))
	return days_for(repo, kind, need_along(repo, state, ArmyRoute.pack_to_metres(repo, from),
		path, _ride_day_of(state)))


## Days for a courier sent now to reach `to_px` (a supply town: the supply
## orders ride to the town, not the column) — eta_days to a place.
static func eta_days_to(repo: DataRepository, state: GameState, kind: String, to_px: Vector2) -> int:
	var from := origin(repo, state)
	var path := path_between(repo, from, to_px)
	return days_for(repo, kind, need_along(repo, state, ArmyRoute.pack_to_metres(repo, from),
		path, _ride_day_of(state)))


## Days until `code` stands at `dest_px` if a march there were ordered now —
## ONE figure, the courier's ride and the march after it: his days (none for a
## regiment that takes its orders directly), then the march from where it
## stands, walked over the ground and the weather it will meet
## (ArmyRoute.march_days_between), each counted in day-ends. 0 for a regiment
## that cannot march. Through `waypoints` (pack px) along the curve it would
## walk, under the load
## `carry` (days; -1 its own).
static func arrival_days(repo: DataRepository, state: GameState, code: String, dest_px: Vector2,
		from_px := Vector2(-1, -1), ride := -1, waypoints: Array = [], carry := -1) -> int:
	var reg := Units.row(repo, code, state)
	if reg.is_empty() or ArmyRoute.day_march_m(repo, state, code) <= 0:
		return 0
	if ride < 0:
		ride = eta_days(repo, state, ORDINARY, code) if carries_orders(reg) \
			and not KingSystem.can_command(repo, state, code) else 0
	var from := from_px if from_px.x >= 0.0 else ArmyRoute.position_of(repo, state, reg)
	# the march walked over its own ground and weather, from the day it starts
	return ride + ArmyRoute.march_days_between(repo, state, code, from, dest_px,
		state.absolute_day() + ride, waypoints, carry)


## Days until `code` arrives where it was last ordered: a march order still
## riding with its courier counts his days left and then the march; a column on
## the march its days out; 0 when it is bound nowhere.
static func days_to_arrival(repo: DataRepository, state: GameState, code: String) -> int:
	var c := pending_for(state, code)
	if c == null:
		return ArmyRoute.days_out(repo, state, code)
	var march := c.march_order() as CourierOrder.March
	if march == null:
		return 0   # a halt is riding: the column stops where it is
	return arrival_days(repo, state, code, march.dest_px(repo), Vector2(-1, -1), days_left(repo, state, c),
		march.waypoints_px(repo))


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
	for c in __by_id(state):
		if ride_one(repo, state, c, today, events):
			keep.append(c)
	state.couriers = keep
	# a decree whose last courier is home files its reach letter
	LawSystem.close_rides(repo, state, events)
	return events


static func __by_id(state: GameState) -> Array[Courier]:
	var list := state.couriers.duplicate()
	list.sort_custom(func(a: Courier, b: Courier) -> bool: return a.id < b.id)
	return list


## One day of courier `c`, who is the caller's to write; false when he is done (delivered, lost, or
## out of time).
static func ride_one(repo: DataRepository, state: GameState, c: Courier, today: int, events: Array) -> bool:
	if c.is_letter():
		return PrisonerCommunications.ride(repo, state, c, today, events)
	if not state.regiments.has(c.target) and c.orders.any(func(o: CourierOrder) -> bool: return o is CourierOrder.Warrant):
		__lapse_warrants(repo, state, c, Msg.make("army.warrant.target_not_ours"))
		events.append(event_of("lost", c))
		return false
	if __lost_his_unit(repo, state, c):
		__lapse_warrants(repo, state, c, Msg.make("army.warrant.target_lost"))
		events.append(event_of("lost", c))
		return false
	c.days += 1
	if c.days > int(repo.bal("courier_max_days")):
		__lapse_warrants(repo, state, c, Msg.make("army.warrant.deadline_passed"))
		events.append(_spy_placed(repo, state, c, event_of("fuse", c)))
		return false
	__aim_anew(repo, state, c)
	@warning_ignore("return_value_discarded")  # the budget left matters only to the preview
	advance(repo, state, c, today, events)
	if not c.path.is_empty():
		return true
	events.append(SpySystem.observe(repo, state, c) if c.is_spy() else deliver(repo, state, c))
	return false


## Whether the unit he rides for is gone.
static func __lost_his_unit(repo: DataRepository, state: GameState, c: Courier) -> bool:
	return c.chases() and (Units.row(repo, c.target, state).is_empty() or ArmySystem.is_foe(state, c.target)
		or Units.record_or_start(repo, state, c.target) == null)


## Turns his road after whomever he rides to: the king, or a column that has moved.
static func __aim_anew(repo: DataRepository, state: GameState, c: Courier) -> void:
	if c.is_king_report():
		var king := KingSystem.position(state)
		if king != c.aim():
			c.aim_at(king)
			c.path = path_between(repo, ArmyRoute.metres_to_pack(repo, c.at()), ArmyRoute.metres_to_pack(repo, king))
	elif not c.fixed_point():
		reaim(repo, state, c)


## The news bar's "he leaves" lines for the couriers whose FIRST day is the
## one now running (days 0), in id order, past `after` (the last id already
## said) — said when the clock runs that day, so the leaving and a one-day
## delivery are never the same moment. Nothing is written.
static func setting_out(repo: DataRepository, state: GameState, after: int) -> Array:
	var out: Array = []
	for c in __by_id(state):
		if c.id <= after or c.days > 0:
			continue
		var e := _spy_placed(repo, state, c, event_of("set_out", c))
		e["capital"] = 1 if _at_capital(repo, c) else 0
		out.append(e)
	return out


## Where a courier's NEXT day on the road takes him: the kernel's own ride run
## on a copy, so the map draws him riding it as the day passes instead of a
## day behind. He rides evenly to the day's end, so his ride takes the whole of it, and when it
## ends his errand the map fades him out then. Nothing of `state` or `c` is written.
static func ride_ahead(repo: DataRepository, state: GameState, c: Courier) -> Ahead:
	var ahead := Ahead.new()
	if __lost_his_unit(repo, state, c):
		return ahead
	var copy := c.clone()
	if not c.is_letter():
		__aim_anew(repo, state, copy)
	elif not Msg.is_blank(PrisonerCommunications.prepare(repo, state, copy)):
		return ahead
	var before := copy.path.duplicate()
	var day := _ride_day_of(state)
	var pace := day_pace(repo, state, copy, day)
	var left := advance(repo, state, copy, day, [])
	ahead.points = passed_points(before, copy.path.size(), copy.at())
	ahead.share = 1.0 - float(left) / float(pace) if pace > 0 else 1.0
	ahead.ends = copy.path.is_empty()
	return ahead


## The day now running's march of a regiment, whole metres: the corners of its route it
## passes today (a detour's too), then where the day leaves it (ArmyMarch.march_ahead on a
## copy of its row; `ground` as there). A courier delivering today changes nothing: his
## order takes effect as the day ENDS, after the march. Nothing is written.
static func day_path_of(repo: DataRepository, state: GameState, code: String, ground: MarchGround) -> Array:
	var record: Regiment = state.regiments.get(code)
	var entry: Regiment = record.clone() as Regiment if record != null else null
	var walked := ArmyMarch.march_ahead(repo, state, code, entry, ground)
	return walked.passed + [walked.at]


## The points (whole metres) a courier passed on a day: the waypoints his road
## dropped from its front, then where he stands.
static func passed_points(old_path: Array, new_size: int, now: Vector2i) -> Array:
	var out: Array = []
	for i in range(maxi(old_path.size() - new_size, 0)):
		out.append(Vector2i(int(old_path[i][0]), int(old_path[i][1])))
	out.append(now)
	return out


## The clear-road metres a courier rides on `today`: what
## is still ahead of him, under `today`'s weather, over the whole days it takes
## (days_for), rounded up — never more than his day_budget — so he keeps one
## pace to the end of his last day and reaches the column as it ends, never
## part-way through it. A day of worse weather adds a day and slows him; each
## day re-reckons, so the count only ever falls by one a day while the
## weather and the column hold.
static func day_pace(repo: DataRepository, state: GameState, c: Courier, today: int) -> int:
	var need := need_along(repo, state, c.at(), c.path, today)
	var days := days_for(repo, c.kind, need)
	@warning_ignore("integer_division")  # whole metres, rounded up
	return mini(day_budget(repo, c.kind), (need + days - 1) / days)


## One day's ride along `c`'s road, which it writes: his spot, his road, day_m.
## He rides day_pace, not his whole day_budget. Returns the pace left unridden
## (0 but for rounding: on his last day the pace is exactly what was left).
static func advance(repo: DataRepository, state: GameState, c: Courier, today: int, events: Array) -> int:
	var budget := day_pace(repo, state, c, today)
	var here := c.at()
	var start := here
	var path := c.path
	# a stretch needing nothing (no length) is passed even on a spent pace
	while not path.is_empty():
		var to := Vector2i(int(path[0][0]), int(path[0][1]))
		var wx := Weather.at(repo, state, ArmyRoute.metres_to_pack(repo, here), today)
		var f := stretch_factor(repo, String(path[0][2]), here, wx)
		var length := int(round(Vector2(here).distance_to(Vector2(to))))
		var need := RoadGraph.stretch_need(length, f)
		if budget <= 0 and need > 0:
			break  # the day's pace is ridden
		_note_slow(repo, state, c, wx, today, events)
		if need <= budget:
			budget -= need
			here = to
			path.pop_front()
			continue
		@warning_ignore("integer_division")  # whole metres into the stretch
		var adv := budget * f / 1_000_000_000
		if length > 0:
			var way := (Vector2(to) - Vector2(here)) / float(length)
			here = Vector2i(roundi(float(here.x) + way.x * float(adv)), roundi(float(here.y) + way.y * float(adv)))
		budget = 0
		break
	c.day_m = int(round(Vector2(start).distance_to(Vector2(here))))
	c.stand(here)
	return budget


## The column has moved more than courier_reaim_m since his road was set:
## his off-road tail now runs to where it stands, round ground a horse cannot
## climb (a column is far slower than a courier, so the network route itself
## is not re-planned).
static func reaim(repo: DataRepository, state: GameState, c: Courier) -> void:
	var at := ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, state, Units.row(repo, c.target, state)))
	if Vector2(at).distance_to(Vector2(c.aim())) <= repo.bal("courier_reaim_m"):
		return
	c.aim_at(at)
	# the off-road tail (stretches across country or water) is planned again
	# from where it begins to the column's new place; the network before it stays
	var path := c.path
	var keep := path.size()
	while keep > 0 and RoadGraph.ACROSS.has(String(path[keep - 1][2])):
		keep -= 1
	var from := c.at() if keep == 0 else Vector2i(int(path[keep - 1][0]), int(path[keep - 1][1]))
	path.resize(keep)
	path.append_array(RoadGraph.across(repo, MarchPath.of_pack(repo, true), from, at))


static func _note_slow(repo: DataRepository, state: GameState, c: Courier, weather: String,
		today: int, events: Array) -> void:
	if Weather.speed_permille(repo, weather) >= int(repo.bal("courier_slow_news_permille")):
		return
	var spell := Weather.spell_of(repo, today)
	if c.slow_spell == spell:
		return
	c.slow_spell = spell
	events.append(_spy_placed(repo, state, c, event_of("slow", c, weather)))


## A spy rides for no regiment: his event names the place he was sent to,
## so the news bar can say where.
static func _spy_placed(repo: DataRepository, state: GameState, c: Courier, e: Dictionary) -> Dictionary:
	if c.is_spy():
		e["place"] = Intel.place_label(repo, state, ArmyRoute.metres_to_pack(repo, c.aim()))
	return e


## His orders take effect in the sequence they were given — each unless the
## column already obeys a NEWER one of its sort (a higher courier id), in
## which case that one is set aside. A courier who reached the column files
## ONE receipt naming them all; a supply order riding to its town files none
## (the supply dispatch tells of it). His event is "delivered" when any order
## was; a supply point that set its wagons rolling adds `supply` (SupplyLines'
## set_out events, the day's dispatch).
static func deliver(repo: DataRepository, state: GameState, c: Courier) -> Dictionary:
	if c.is_king_report():
		__hand_over_report(repo, state, (c.first() as CourierOrder.Report).report)
		return event_of("delivered", c)
	# a decree writes its place's law and touches no order of the column
	if c.first() is CourierOrder.Decree:
		return LawSystem.deliver(repo, state, c)
	# a summons is answered by its house the day it arrives
	if c.house_bound():
		HouseSummons.arrive(repo, state, (c.first() as CourierOrder.Summons).house)
		return event_of("delivered", c)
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
	var ev := event_of(Delivery.DELIVERED if delivered else type, c)
	if not rolling.is_empty():
		ev["supply"] = rolling
	if c.to_town() == "" and said.any(func(t: Variant) -> bool: return not Msg.is_ok(t)):
		MissiveLog.add(repo, state, MissiveWriter.receipt(repo, state, c.target, said))
	return ev


static func __hand_over_report(repo: DataRepository, state: GameState, told: Dictionary) -> void:
	var report := told.duplicate(true)
	BattleEvents.receive_report(state, report)
	var facts := Missive.Fact.of_rows(report.get("facts", []))
	if facts.is_empty():
		facts.append(Missive.Said.new("battle_report", Msg.make("letter.label.report"), Msg.make("letter.battle_report_reached")))
	var letter := Missive.new("king_report", "credible", state.absolute_day(),
		MapTarget.king().placed(ArmyRoute.metres_to_pack(repo, KingSystem.position(state))),
		report.get("title", Msg.make("letter.title.king_report")), facts)
	letter.battle = Missive.Fought.of_report(report)
	MissiveLog.add(repo, state, letter)


## What a courier whose orders newer ones overtook says (a receipt's line), a message.
static func stale_said() -> Dictionary:
	return Msg.make("courier.said.stale")


## Lapses the warrants a courier carries, for `reason`.
static func __lapse_warrants(repo: DataRepository, state: GameState, c: Courier, reason: Variant) -> void:
	for order in c.orders:
		if order is CourierOrder.UnitWarrant:
			BattleTaskSystem.invalidate_task(state, order.unit_task_id, reason)
		elif order is CourierOrder.AreaWarrant:
			ArmyTasks.lapse(state, order.army_task_id, order.task_revision, c.target, reason)
		elif order is CourierOrder.BattleWarrant:
			BattleOrders.invalidate(repo, state, order.battle_order_id, reason)


static func __stale() -> Delivery:
	return Delivery.new(Delivery.STALE, stale_said())


## Delivers one of a courier's orders to the unit he rides to; `local`: the king gives it himself.
static func deliver_one(repo: DataRepository, state: GameState, c: Courier, order: CourierOrder, local := false) -> Delivery:
	if order is CourierOrder.Warrant:
		return __deliver_warrant(repo, state, c.target, order)
	if order is CourierOrder.Supply or order is CourierOrder.Carry:
		var supplied := SupplyLines.deliver(repo, state, c, order)
		supplied.said = stale_said() if supplied.type == Delivery.STALE else MissiveWriter.order_said(repo, state, order)
		return supplied
	if order.action_code == "BATTLE_FORMATION":
		# A formation courier from an old save arrives to retired formations.
		return Delivery.new(Delivery.LAPSED, Msg.make(BattleFormation.RETIRED))
	var code := c.target
	var entry: Regiment = state.regiments.get(code)
	if order is CourierOrder.Stance:
		return _deliver_stance(repo, state, c, order, entry)
	if entry != null and entry.order_id > c.id:
		return __stale()
	match order.action_code:
		"ARMY_MARCH":
			if state.military_rosters.has(code):
				var commander := UnitRoster.commander_of(state, code)
				if commander == "" or not MilitaryCommanders.eligible_for_unit(repo, state, code, commander):
					return Delivery.new(Delivery.LAPSED, Msg.make("courier.said.no_commander"))
			var march := order as CourierOrder.March
			ArmyRoute.set_march_m(repo, state, code, march.dest(), march.waypoints(), not local)
			if march.foe != "" and state.regiments.has(code):
				Regiment.edit_of(state, code).follow_foe = march.foe
		"ARMY_GARRISON":
			ArmyRoute.set_garrison(repo, state, code)
		"ARMY_SEAT":
			if entry != null:
				Regiment.edit_of(state, code).unset("follow_foe")
			if not ArmyGround.take_seat(repo, state, code):
				if state.regiments.has(code):
					Regiment.edit_of(state, code).order_id = c.id
				return Delivery.new(Delivery.LAPSED)
	if state.regiments.has(code):
		Regiment.edit_of(state, code).order_id = c.id
	return Delivery.new(Delivery.DELIVERED, MissiveWriter.order_said(repo, state, order))


static func __deliver_warrant(repo: DataRepository, state: GameState, code: String, order: CourierOrder.Warrant) -> Delivery:
	if order is CourierOrder.AreaWarrant:
		var got := ArmyTasks.receive(repo, state, order.army_task_id, order.task_revision, code)
		match got.status:
			ArmyTasks.Receipt.SUPERSEDED:
				return __stale()
			ArmyTasks.Receipt.RECEIVED, ArmyTasks.Receipt.CANCELLED:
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
static func _deliver_stance(repo: DataRepository, state: GameState, c: Courier, order: CourierOrder.Stance, entry: Regiment) -> Delivery:
	if entry == null or entry.stance_order_id > c.id:
		return __stale()
	var stance := order.stance if order.stance != "" else ArmySystem.STANCE_DEFAULT
	var done := Delivery.new(Delivery.DELIVERED, MissiveWriter.order_said(repo, state, order))
	if order.on_arrival:
		if entry.order_given() != (order.march_order_id if order.march_order_id >= 0 else c.id):
			return __stale()
		if entry.order == ArmySystem.ORDER_MARCH:
			Regiment.edit_of(state, c.target).hold_after = Regiment.HoldAfter.new(stance, maxi(order.facing, 0), c.id)
			return done
	ArmyRoute.apply_hold(Regiment.edit_of(state, c.target), stance, order.facing, c.id)
	return done


## Whether he stands on the capital's own spot — where dispatch puts him when
## the realm holds its capital (origin), and nowhere else it would.
static func _at_capital(repo: DataRepository, c: Courier) -> bool:
	var cap := String((repo.kingdoms.get(repo.resolve_realm("player_realm"), {}) as Dictionary).get("capital_burg", ""))
	if not repo.burgs.has(cap):
		return false
	return ArmyRoute.pack_to_metres(repo, _burg_px(repo.burgs[cap])) == c.at()


static func event_of(type: String, c: Courier, weather: String = "") -> Dictionary:
	var e := {"type": type, "courier": c.id, "regiment": c.target, "weather": weather, "town": c.to_town()}
	var decree := c.first() as CourierOrder.Decree
	if decree != null:
		e["law"] = decree.law
		e["value"] = decree.value
		e["decree_id"] = decree.decree_id
	if c.house_bound():
		e["house"] = (c.first() as CourierOrder.Summons).house
	if not Msg.is_blank(c.report_place()):
		e["battle_place"] = c.report_place()
	return e


## The newest courier riding for a regiment with a MARCH or a HALT among his
## orders, null when none. The supply orders (SUPPLY_*), the battle stance
## (ARMY_STANCE), the seat order (ARMY_SEAT) and a decree (LAW_SET) are not
## the march: they never move a column's arrival day, so this reader
## (days_to_arrival, riding_march) passes a courier carrying only those by.
static func pending_for(state: GameState, code: String) -> Courier:
	if state == null:
		return null
	var entry: Regiment = state.regiments.get(code)
	var applied_id := entry.order_given() if entry != null else 0
	var best: Courier = null
	for c in state.couriers:
		if c.target == code and c.id >= applied_id and c.march_order() != null and (best == null or c.id > best.id):
			best = c
	return best


## The march still riding to `code`, null when none does or a halt overtakes it.
static func riding_march(state: GameState, code: String) -> CourierOrder.March:
	var c := pending_for(state, code)
	return c.march_order() as CourierOrder.March if c != null else null


## Whom a courier's `target` names, for a line's {regiment}: the king ("" for a
## battle report, "king" for a prisoner letter's answer) and a foreign court
## ("realm:<kingdom>") as messages, else the regiment's code.
static func recipient(target: String) -> Variant:
	if target in ["", PrisonerCommunications.TO_KING]:
		return Msg.make("courier.to_king")
	if target.begins_with(PrisonerCommunications.TO_REALM):
		return Msg.make("courier.to_court", {"kingdom": target.trim_prefix(PrisonerCommunications.TO_REALM)})
	return target


static func _town_label(repo: DataRepository, town: String) -> String:
	return String((repo.burgs.get(town, {}) as Dictionary).get("label", town))


## The news bar's line for a ride_day event, a message ("" for none).
static func headline(repo: DataRepository, e: Dictionary) -> Variant:
	if e.has("law"):
		return _law_headline(repo, e)
	if e.has("house"):
		match String(e.get("type", "")):
			"set_out":
				return Msg.make("news.courier.summons_rides", {"house": String(e["house"])})
			"delivered":
				return Msg.make("news.courier.summons_delivered", {"house": String(e["house"])})
			"fuse":
				return Msg.make("news.courier.summons_fuse", {"house": String(e["house"])})
		return ""
	if e.has("battle_place"):
		return __report_headline(repo, e)
	var regiment: Variant = recipient(String(e.get("regiment", "")))
	match String(e.get("type", "")):
		"set_out":
			if not Msg.is_blank(e.get("place", "")):
				if int(e.get("capital", 0)) == 1:
					return Msg.make("news.courier.spy_leaves_capital", {"place": e["place"]})
				return Msg.make("news.courier.spy_rides", {"place": e["place"]})
			if String(e.get("town", "")) != "":
				if int(e.get("capital", 0)) == 1:
					return Msg.make("news.courier.supply_leaves_capital", {"town": String(e["town"]), "regiment": regiment})
				return Msg.make("news.courier.supply_rides", {"town": String(e["town"]), "regiment": regiment})
			if int(e.get("capital", 0)) == 1:
				return Msg.make("news.courier.leaves_capital", {"regiment": regiment})
			return Msg.make("news.courier.rides", {"regiment": regiment})
		"spy_report":
			return Msg.make("news.courier.spy_reports", {"place": e.get("place", "")})
		"delivered":
			if String(e.get("town", "")) != "":
				return Msg.make("news.courier.supply_delivered", {"regiment": regiment, "town": String(e["town"])})
			if Msg.is_message(regiment):
				return Msg.make("news.courier.letter_delivered", {"recipient": regiment})
			return Msg.make("news.courier.delivered", {"regiment": regiment})
		"stale":
			return Msg.make("news.courier.stale", {"regiment": regiment})
		"lapsed":
			return Msg.make("news.courier.seat_lapsed", {"regiment": regiment})
		"lost":
			return Msg.make("news.courier.lost", {"regiment": regiment})
		"fuse":
			if not Msg.is_blank(e.get("place", "")):
				return Msg.make("news.courier.spy_fuse", {"place": e["place"]})
			if Msg.is_message(regiment):
				return Msg.make("news.courier.letter_fuse", {"recipient": regiment})
			return Msg.make("news.courier.fuse", {"regiment": regiment})
		"slow":
			var wx: Variant = Weather.label_of(repo, String(e.get("weather", "")))
			if not Msg.is_blank(e.get("place", "")):
				return Msg.make("news.courier.spy_slow", {"place": e["place"], "weather_lower": wx})
			return Msg.make("news.courier.slow", {"regiment": regiment, "weather_lower": wx})
	return ""


## The line for a battle report's courier: it names the battle's place.
static func __report_headline(repo: DataRepository, e: Dictionary) -> Variant:
	var words := {"place": e["battle_place"]}
	match String(e["type"]):
		"set_out":
			return Msg.make("news.courier.report_rides", words)
		"delivered":
			return Msg.make("news.courier.report_delivered", words)
		"fuse":
			return Msg.make("news.courier.report_fuse", words)
		"slow":
			words["weather_lower"] = Weather.label_of(repo, String(e["weather"]))
			return Msg.make("news.courier.report_slow", words)
	return ""


## The news bar's lines for a batch of courier events (setting_out's, or a
## day's ride_day), in order. A decree's couriers are said as the DECREE, not
## one by one: their setting out is ONE line per decree ("The decree on <law>
## is sent: N couriers."), their deliveries and weather nothing, and the
## event that closes the decree (`reach`, LawSystem.close_rides) ONE line —
## "is in force everywhere" when it reached every place, else how many it
## reached. A decree's couriers set aside, lost or out of time in the batch
## are ONE counted line ("N couriers of the decree on <law> were set aside"),
## a lone one its `headline`, and one that a house lays aside is said by its place — so an event that overrides a riding decree is
## no flood. Every other courier is said by `headline`. The lines are
## messages.
static func news(repo: DataRepository, events: Array) -> Array:
	var counts := {}
	var missed := {}  # law#decree_id -> [set aside, lost or out of time]
	for e: Dictionary in events:
		if not e.has("law"):
			continue
		var k := "%s#%d" % [String(e["law"]), int(e.get("decree_id", 0))]
		var type := String(e.get("type", ""))
		if type == "set_out":
			counts[k] = int(counts.get(k, 0)) + 1
		elif type in ["stale", "lost", "fuse"]:
			var m: Array = missed.get(k, [0, 0])
			m[0 if type == "stale" else 1] += 1
			missed[k] = m
	var out: Array = []
	var said := {}
	for e: Dictionary in events:
		if not e.has("law"):
			var line: Variant = headline(repo, e)
			if not Msg.is_blank(line):
				out.append(line)
			continue
		var law := String(e["law"])
		var k := "%s#%d" % [String(e["law"]), int(e.get("decree_id", 0))]
		match String(e.get("type", "")):
			"set_out":
				if not said.has(k):
					said[k] = true
					var n := int(counts[k])
					out.append(Msg.make("news.decree.sent", {"law_label": law, "n": n}))
			"laid_aside":
				out.append(headline(repo, e))
			"stale", "lost", "fuse":
				var m: Array = missed[k]
				if int(m[0]) + int(m[1]) == 1:
					out.append(headline(repo, e))
				elif not said.has("missed " + k):
					said["missed " + k] = true
					var p := {"count": int(m[0]) + int(m[1]), "law_label": law}
					out.append(Msg.make("news.decree.set_aside", p) if int(m[1]) == 0
						else (Msg.make("news.decree.lost", p) if int(m[0]) == 0
						else Msg.make("news.decree.set_aside_or_lost", p)))
		if e.has("reach"):
			var r: Dictionary = e["reach"]
			var p := {"law_label": law, "reached": int(r["reached"]), "total": int(r["total"]), "n": int(r["days"])}
			if int(r["reached"]) >= int(r["total"]):
				out.append(Msg.make("news.decree.in_force_everywhere", p))
			else:
				out.append(Msg.make("news.decree.reached", p))
	return out.filter(func(l: Variant) -> bool: return not Msg.is_blank(l))


## A decree's courier in the news (headline): the law by its label, the
## place by its name.
static func _law_headline(repo: DataRepository, e: Dictionary) -> Variant:
	var law := String(e["law"])
	var target := String(e.get("regiment", ""))
	var place := LawSystem.place_label(repo, null, target)
	var to_place := target.begins_with(LawSystem.PROVINCE_PREFIX) or target.begins_with(LawSystem.TOWN_PREFIX)
	match String(e.get("type", "")):
		"set_out":
			if int(e.get("capital", 0)) == 1:
				return Msg.make("news.decree.courier_leaves_capital", {"place": place, "law_label": law})
			return Msg.make("news.decree.courier_rides", {"place": place, "law_label": law})
		"delivered":
			return Msg.make("news.decree.in_force_at", {"law_label": law, "place": place})
		"stale":
			return Msg.make("news.decree.stale", {"law_label": law, "place": place})
		"laid_aside":
			return Msg.make("news.decree.laid_aside", {"law_label": law, "place": place})
		"lost":
			if not to_place:
				return Msg.make("news.decree.unit_gone", {"law_label": law, "place": place})
			if target.begins_with(LawSystem.PROVINCE_PREFIX):
				return Msg.make("news.decree.province_lost", {"law_label": law, "place": place})
			return Msg.make("news.decree.no_host", {"law_label": law, "place": place})
		"fuse":
			return Msg.make("news.decree.fuse", {"law_label": law, "place": place})
		"slow":
			var wx: Variant = Weather.label_of(repo, String(e.get("weather", "")))
			return Msg.make("news.decree.slow", {"law_label": law, "place": place, "weather_lower": wx})
	return ""
