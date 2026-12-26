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


## Whether a regiment's orders ride by courier: every land regiment; a fleet
## takes its orders directly.
static func carries_orders(reg: Unit) -> bool:
	return not reg.is_naval


## A kind's row; one the table lacks is a blank one: the ordinary pace, no fee.
static func kind_of(repo: DataRepository, kind: String) -> CourierKind:
	var known: CourierKind = repo.courier_kinds.get(kind)
	return known if known != null else CourierKind.new()


static func fee_gold(repo: DataRepository, kind: String) -> int:
	return kind_of(repo, kind).fee_gold


## Clear-road metres a courier of this kind rides in a day.
static func day_budget(repo: DataRepository, kind: String) -> int:
	return int(repo.bal("courier_base_km_per_day")) * kind_of(repo, kind).speed_permille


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
		var wx := Weather.at(repo, state, MapCoords.metres_to_pack(repo, here), abs_day)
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
		Units.position_of(repo, state, Units.row(repo, code, state)))


## A courier for regiment `code` whose road ends at `to_px` — the regiment
## itself (dispatch), or its supply TOWN (`order.to_town`): such a courier is
## never re-aimed at the column. Null for a foe's code (GameState.foes): callers must validate first.
static func dispatch_to(repo: DataRepository, state: GameState, kind: String, code: String,
		order: CourierOrder, to_px: Vector2) -> Courier:
	if Units.is_foe(state, code):
		return null   # a foe is nobody's to command: Units.record_or_start reads it, the crown's couriers never ride to it
	var waiting := joinable(state, kind, code, order)
	if waiting != null:
		waiting = Courier.edit_of(state, waiting.id)
		waiting.orders.append(order)
		return waiting
	return __set_out(repo, state, kind, code, order, KingSystem.origin(repo, state), to_px)


## A spy bound for a point: a courier whose target is
## the point itself; his road is set once and never re-aimed.
static func dispatch_spy(repo: DataRepository, state: GameState, to_px: Vector2) -> Courier:
	return __set_out(repo, state, CourierKind.SPY, "", CourierOrder.new("SPY_SEND"), KingSystem.origin(repo, state), to_px)


## A battle report rides from the battle to the king's current position. Its
## route is refreshed at each day-end from the courier's actual current point.
static func dispatch_king_report(repo: DataRepository, state: GameState, battle_id: int,
		report: KingReport, battle_event: Dictionary = {}) -> Courier:
	var battle := Battle.by_id(state, battle_id)
	var told := battle_event.has("place_x_m")
	if not told and battle == null:
		return null
	var from := Vector2i(int(battle_event.get("place_x_m", 0)), int(battle_event.get("place_y_m", 0))) if told else battle.at()
	var place: Variant = MapManors.field_label(repo, state, String(battle_event.get("town", "")) if told else battle.town, from)
	return __set_out(repo, state, CourierKind.KING_REPORT, "",
		CourierOrder.Report.new(battle_id, report.clone() as KingReport, place),
		MapCoords.metres_to_pack(repo, from), MapCoords.metres_to_pack(repo, KingSystem.position(state)))


## A new courier with `order`, who leaves `from` today for `to`, pack px.
static func __set_out(repo: DataRepository, state: GameState, kind: String, target: String, order: CourierOrder,
		from: Vector2, to: Vector2) -> Courier:
	state.next_courier_id += 1
	var c := Courier.new(state.next_courier_id, kind, target, MapCoords.pack_to_metres(repo, from),
		MapCoords.pack_to_metres(repo, to), state.absolute_day())
	c.path = RoadGraph.ride_between(repo, from, to)
	c.orders = [order]
	state.couriers.append(c)
	return c


## The courier an order for `code` rides with instead of a courier of its own
## (null for none): the NEWEST courier for that regiment, of
## the same kind, not yet set out (issued today, no day ridden), who carries
## nothing that rides alone; never for an order that rides alone itself
## (CourierOrder.rides_alone; `order` null: an order like any other). The newest only, so the orders a
## column receives keep the order they were given in.
static func joinable(state: GameState, kind: String, code: String, order: CourierOrder = null) -> Courier:
	if kind == CourierKind.SPY or (order != null and order.rides_alone()):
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


## Days a courier still has to ride — the day now running the first, his last
## ending as he delivers — the weather of his next day held.
static func days_left(repo: DataRepository, state: GameState, c: Courier) -> int:
	return days_for(repo, c.kind, need_along(repo, state, c.at(), c.path, state.absolute_day()))


## Days a spy sent now would ride to reach `to_px`, the route and today's
## weather held (SPY_SEND's refusal past the fuse).
static func spy_eta_days(repo: DataRepository, state: GameState, to_px: Vector2) -> int:
	var from := KingSystem.origin(repo, state)
	var path := RoadGraph.ride_between(repo, from, to_px)
	return days_for(repo, CourierKind.SPY, need_along(repo, state, MapCoords.pack_to_metres(repo, from),
		path, state.absolute_day()))


## The aim ruler's estimate: days for a courier sent now to reach the
## regiment — counted in day-ends, the day now running (or about to run) the
## first — the route and his first day's weather held. 0 for no regiment.
static func eta_days(repo: DataRepository, state: GameState, kind: String, code: String) -> int:
	var reg := Units.row(repo, code, state)
	if reg == null:
		return 0
	var from := KingSystem.origin(repo, state)
	var path := RoadGraph.ride_between(repo, from, Units.position_of(repo, state, reg))
	return days_for(repo, kind, need_along(repo, state, MapCoords.pack_to_metres(repo, from),
		path, state.absolute_day()))


## Days for a courier sent now to reach `to_px` (a supply town: the supply
## orders ride to the town, not the column) — eta_days to a place.
static func eta_days_to(repo: DataRepository, state: GameState, kind: String, to_px: Vector2) -> int:
	var from := KingSystem.origin(repo, state)
	var path := RoadGraph.ride_between(repo, from, to_px)
	return days_for(repo, kind, need_along(repo, state, MapCoords.pack_to_metres(repo, from),
		path, state.absolute_day()))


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
	if reg == null or ArmyRoute.day_march_m(repo, state, code) <= 0:
		return 0
	if ride < 0:
		ride = eta_days(repo, state, CourierKind.ORDINARY, code) if carries_orders(reg) \
			and not KingSystem.can_command(repo, state, code) else 0
	var from := from_px if from_px.x >= 0.0 else Units.position_of(repo, state, reg)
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


static func in_order(state: GameState) -> Array[Courier]:
	var list := state.couriers.duplicate()
	list.sort_custom(func(a: Courier, b: Courier) -> bool: return a.id < b.id)
	return list


## Whether the unit he rides for is gone.
static func lost_his_unit(repo: DataRepository, state: GameState, c: Courier) -> bool:
	return c.chases() and (Units.row(repo, c.target, state) == null or Units.is_foe(state, c.target)
		or Units.record_or_start(repo, state, c.target) == null)


## Turns his road after whomever he rides to: the king, or a column that has moved.
static func aim_anew(repo: DataRepository, state: GameState, c: Courier) -> void:
	if c.is_king_report():
		var king := KingSystem.position(state)
		if king != c.aim():
			c.aim_at(king)
			c.path = RoadGraph.ride_between(repo, MapCoords.metres_to_pack(repo, c.at()), MapCoords.metres_to_pack(repo, king))
	elif not c.fixed_point():
		reaim(repo, state, c)


## The news bar's "he leaves" lines for the couriers whose FIRST day is the
## one now running (days 0), in id order, past `after` (the last id already
## said) — said when the clock runs that day, so the leaving and a one-day
## delivery are never the same moment. Nothing is written.
static func setting_out(repo: DataRepository, state: GameState, after: int) -> Array:
	var out: Array = []
	for c in in_order(state):
		if c.id <= after or c.days > 0:
			continue
		var e := spy_placed(repo, state, c, event_of("set_out", c))
		e["capital"] = 1 if _at_capital(repo, c) else 0
		out.append(e)
	return out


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
		var wx := Weather.at(repo, state, MapCoords.metres_to_pack(repo, here), today)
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
	var at := MapCoords.pack_to_metres(repo, Units.position_of(repo, state, Units.row(repo, c.target, state)))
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
	events.append(spy_placed(repo, state, c, event_of("slow", c, weather)))


## A spy rides for no regiment: his event names the place he was sent to,
## so the news bar can say where.
static func spy_placed(repo: DataRepository, state: GameState, c: Courier, e: Dictionary) -> Dictionary:
	if c.is_spy():
		e["place"] = MapManors.place_label(repo, state, MapCoords.metres_to_pack(repo, c.aim()))
	return e


## Whether he stands on the capital's own spot — where dispatch puts him when
## the realm holds its capital (origin), and nowhere else it would.
static func _at_capital(repo: DataRepository, c: Courier) -> bool:
	var capital := repo.capital_of(repo.resolve_realm("player_realm"))
	return capital != null and MapCoords.pack_to_metres(repo, capital.at) == c.at()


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
