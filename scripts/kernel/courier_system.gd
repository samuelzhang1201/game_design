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
	if not state.king_state.is_empty():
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
		order: Dictionary) -> Dictionary:
	return dispatch_to(repo, state, kind, code, order,
		ArmyRoute.position_of(repo, state, Units.row(repo, code, state)))


## A courier for regiment `code` whose road ends at `to_px` — the regiment
## itself (dispatch), or its supply TOWN (`order.to_town`): such a courier is
## never re-aimed at the column. Returns {} for a foe's code
## (GameState.foes): callers must validate first.
static func dispatch_to(repo: DataRepository, state: GameState, kind: String, code: String,
		order: Dictionary, to_px: Vector2) -> Dictionary:
	if ArmySystem.is_foe(state, code):
		return {}   # a foe is nobody's to command: Units.record_or_start reads it, the crown's couriers never ride to it
	var waiting := joinable(state, kind, code, order)
	if not waiting.is_empty():
		(waiting["orders"] as Array).append(order.duplicate(true))
		return waiting
	var from := origin(repo, state)
	var home := ArmyRoute.pack_to_metres(repo, from)
	var aim := ArmyRoute.pack_to_metres(repo, to_px)
	state.next_courier_id += 1
	var c := {
		"id": state.next_courier_id, "kind": kind, "x_m": home.x, "y_m": home.y,
		"path": path_between(repo, from, to_px), "target": code, "orders": [order.duplicate(true)],
		"issued": state.absolute_day(), "aim_x_m": aim.x, "aim_y_m": aim.y,
		"days": 0, "day_m": 0, "slow_spell": -1,
	}
	state.couriers.append(c)
	return c


## A spy bound for a point: a courier whose target is
## the point itself; his road is set once and never re-aimed.
static func dispatch_spy(repo: DataRepository, state: GameState, to_px: Vector2) -> Dictionary:
	var from := origin(repo, state)
	var home := ArmyRoute.pack_to_metres(repo, from)
	var aim := ArmyRoute.pack_to_metres(repo, to_px)
	state.next_courier_id += 1
	var c := {
		"id": state.next_courier_id, "kind": SPY, "x_m": home.x, "y_m": home.y,
		"path": path_between(repo, from, to_px), "target": "",
		"orders": [{"action_code": "SPY_SEND", "x_m": aim.x, "y_m": aim.y}],
		"issued": state.absolute_day(), "aim_x_m": aim.x, "aim_y_m": aim.y,
		"days": 0, "day_m": 0, "slow_spell": -1,
	}
	state.couriers.append(c)
	return c


## A battle report rides from the battle to the king's current position. Its
## route is refreshed at each day-end from the courier's actual current point.
static func dispatch_king_report(repo: DataRepository, state: GameState, battle_id: int,
		battle_event: Dictionary = {}) -> Dictionary:
	var battle := BattleSystem.battle_by_id(state, battle_id)
	var told := battle_event.has("place_x_m")
	if not told and battle == null:
		return {}
	var from_m := Vector2i(int(battle_event.get("place_x_m", 0)), int(battle_event.get("place_y_m", 0))) if told else battle.at()
	var from := ArmyRoute.metres_to_pack(repo, from_m)
	var to := ArmyRoute.metres_to_pack(repo, KingSystem.position(state))
	state.next_courier_id += 1
	var c := {"id": state.next_courier_id, "kind": KING_REPORT,
		"x_m": from_m.x, "y_m": from_m.y, "path": path_between(repo, from, to),
		"target": "", "orders": [{"action_code": "KING_REPORT", "battle_id": battle_id,
			"place": BattleSystem.place_label(repo, state, String(battle_event.get("town", "")) if told else battle.town, from_m),
			"report": battle_event.get("report", {}).duplicate(true)}],
		"issued": state.absolute_day(), "aim_x_m": KingSystem.position(state).x,
		"aim_y_m": KingSystem.position(state).y, "days": 0, "day_m": 0, "slow_spell": -1,
		"tracking_king": true}
	state.couriers.append(c)
	return c


static func deliver_local(repo: DataRepository, state: GameState, code: String,
		order: Dictionary) -> Dictionary:
	var action := String(order.get("action_code", ""))
	var entry: Regiment = state.regiments.get(code)
	var id := state.next_courier_id + 1
	if action == "ARMY_STANCE" and bool(order.get("on_arrival", false)):
		order = order.duplicate(true)
		order["march_order_id"] = entry.order_given() if entry != null else 0
	state.next_courier_id = id
	var c := {"id": id, "target": code, "orders": [order], "local": true}
	if action == "SUPPLY_POINT_SET":
		SupplyLines.order_set(state, code, String(order["town"]), int(order["rate"]), id)
	var result := deliver_one(repo, state, c, order, true)
	if not Msg.is_ok(result.get("said", "")):
		MissiveLog.add(repo, state, MissiveWriter.receipt(repo, state, c, [result["said"]]))
	c["local_delivered"] = true
	c["order_result"] = result
	return c


## A courier's orders, in the order they run on delivery.
static func orders_of(c: Dictionary) -> Array:
	return c.get("orders", [])


## His first order ({} for none): a spy's, a decree's, a supply order riding
## to its town — the couriers that never carry another.
static func first_order(c: Dictionary) -> Dictionary:
	var all := orders_of(c)
	return all[0] if not all.is_empty() else {}


## The LAST of his orders whose action is one of `codes` ({} for none): the
## one that stands once he has delivered them all.
static func order_with(c: Dictionary, codes: Array) -> Dictionary:
	var all := orders_of(c)
	for i in range(all.size() - 1, -1, -1):
		if String((all[i] as Dictionary).get("action_code", "")) in codes:
			return all[i]
	return {}


## The courier an order for `code` rides with instead of a courier of its own
## ({} for none): the NEWEST courier for that regiment, of
## the same kind, not yet set out (issued today, no day ridden), riding to the
## column — never a spy, a decree, a summons or a supply order riding to its
## town, and never for a decree, a summons or an order bound for a town
## itself. The newest only, so the orders a column receives keep the order
## they were given in.
static func joinable(state: GameState, kind: String, code: String, order: Dictionary) -> Dictionary:
	if kind == SPY or String(order.get("action_code", "")) in [LawSystem.ACTION, HouseSummons.ACTION] \
			or String(order.get("to_town", "")) != "":
		return {}
	var newest: Dictionary = {}
	for c: Dictionary in state.couriers:
		if has_recipient(c, code) and (newest.is_empty() or int(c["id"]) > int(newest["id"])):
			newest = c
	var entry: Regiment = state.regiments.get(code)
	var latest_id := 0
	if entry != null:
		latest_id = maxi(entry.order_id, maxi(entry.stance_order_id, entry.carry_order_id))
	var supply: Dictionary = SupplyLines.line(state, code)
	var pending: Dictionary = supply.get("pending", {})
	latest_id = maxi(latest_id, maxi(int(supply.get("order_id", 0)), int(pending.get("order_id", 0))))
	if newest.is_empty() or PrisonerCommunications.is_letter(newest) or int(newest["id"]) < latest_id or not (newest.get("recipient_queue", []) as Array).is_empty() or String(newest.get("kind", "")) != kind or _is_spy(newest) \
			or int(newest.get("days", 0)) != 0 or int(newest.get("issued", -1)) != state.absolute_day() \
			or not order_with(newest, [LawSystem.ACTION, HouseSummons.ACTION]).is_empty() \
			or String(first_order(newest).get("to_town", "")) != "":
		return {}
	return newest


## The absolute day a courier rides next: the day now running, ridden as it
## ends (TickEngine). The ETAs read it so they agree with the ride.
static func _ride_day_of(state: GameState) -> int:
	return state.absolute_day()


## Days a courier still has to ride — the day now running the first, his last
## ending as he delivers — the weather of his next day held.
static func days_left(repo: DataRepository, state: GameState, c: Dictionary) -> int:
	var days := days_for(repo, String(c["kind"]), need_along(repo, state,
		Vector2i(int(c["x_m"]), int(c["y_m"])), c["path"], _ride_day_of(state)))
	var recipient := String(c.get("pending_recipient", c["target"]))
	if recipient == String(c["target"]):
		return days
	var from := ArmyRoute.metres_to_pack(repo, Vector2i(int(c["aim_x_m"]), int(c["aim_y_m"])))
	for next: Dictionary in c.get("recipient_queue", []):
		var to := ArmyRoute.position_of(repo, state, Units.row(repo, String(next["target"]), state))
		days += days_for(repo, String(c["kind"]), need_along(repo, state,
			ArmyRoute.pack_to_metres(repo, from), path_between(repo, from, to), _ride_day_of(state) + days))
		if String(next["target"]) == recipient:
			break
		from = to
	return days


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


## A march order's waypoints (its `waypoints_m`) in pack px, in order.
static func waypoints_px(repo: DataRepository, order: Dictionary) -> Array:
	var out: Array = []
	for p: Vector2i in MarchRoute.from_pairs(order.get("waypoints_m", [])):
		out.append(ArmyRoute.metres_to_pack(repo, p))
	return out


## Days until `code` arrives where it was last ordered: a march order still
## riding with its courier counts his days left and then the march; a column on
## the march its days out; 0 when it is bound nowhere.
static func days_to_arrival(repo: DataRepository, state: GameState, code: String) -> int:
	var c := pending_for(state, code)
	var order := march_order(c)
	if String(order.get("action_code", "")) == "ARMY_MARCH":
		var dest := ArmyRoute.metres_to_pack(repo, Vector2i(int(order["dest_x_m"]), int(order["dest_y_m"])))
		return arrival_days(repo, state, code, dest, Vector2(-1, -1), days_left(repo, state, c),
			waypoints_px(repo, order))
	if not c.is_empty():
		return 0   # a halt is riding: the column stops where it is
	return ArmyRoute.days_out(repo, state, code)


## One DAY on the road for every courier, in id order (TickEngine, after
## the day's marches are set up: an order delivered today is marched
## on from tomorrow). Returns the day's events for the news bar; his setting
## out is said when the day he rides begins (setting_out), not here.
static func ride_day(repo: DataRepository, state: GameState) -> Array:
	var events: Array = []
	var today := state.absolute_day()
	var list: Array = state.couriers.duplicate()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	var keep: Array = []
	for c: Dictionary in list:
		if ride_one(repo, state, c, today, events):
			keep.append(c)
	state.couriers = keep
	# a decree whose last courier is home files its reach letter
	LawSystem.close_rides(repo, state, events)
	return events


## One courier's day; false when he is done (delivered, lost, or out of time).
static func ride_one(repo: DataRepository, state: GameState, c: Dictionary, today: int, events: Array) -> bool:
	if PrisonerCommunications.is_letter(c):
		return PrisonerCommunications.ride(repo, state, c, today, events)
	var code := String(c["target"])
	var reg := Units.row(repo, code, state)
	if not state.regiments.has(code) and orders_of(c).any(func(order: Dictionary) -> bool: return order.has("battle_order_id") or order.has("unit_task_id") or order.has("army_task_id")):
		_invalidate_battle_orders(repo, state, c, Msg.make("army.warrant.target_not_ours"))
		events.append(event_of("lost", c))
		return _next_recipient(repo, state, c)
	if _chases(c) and (reg.is_empty() or ArmySystem.is_foe(state, code)
			or Units.record_or_start(repo, state, code) == null):
		_invalidate_battle_orders(repo, state, c, Msg.make("army.warrant.target_lost"))
		events.append(event_of("lost", c))
		return _next_recipient(repo, state, c)
	c["days"] = int(c.get("days", 0)) + 1
	if int(c["days"]) > int(repo.bal("courier_max_days")):
		_invalidate_battle_orders(repo, state, c, Msg.make("army.warrant.deadline_passed"))
		events.append(_spy_placed(repo, state, c, event_of("fuse", c)))
		return false
	if _is_king_report(c):
		_reaim_king_report(repo, state, c)
	elif not _fixed_point(c):
		reaim(repo, state, c, reg)
	@warning_ignore("return_value_discarded")  # the budget left matters only to the preview
	advance(repo, state, c, today, events)
	if (c["path"] as Array).is_empty():
		events.append(SpySystem.observe(repo, state, c) if _is_spy(c) else deliver(repo, state, c))
		return _next_recipient(repo, state, c)
	return true


## A saved reorganization keeps one rider and fee. A delivery starts the
## next leg here, but that leg cannot be ridden until the next day-end.
static func _next_recipient(repo: DataRepository, state: GameState, c: Dictionary) -> bool:
	var queue: Array = c.get("recipient_queue", [])
	if queue.is_empty():
		return false
	var next: Dictionary = queue.pop_front()
	c["target"] = String(next["target"])
	c["orders"] = next["orders"].duplicate(true)
	var reg := Units.row(repo, String(c["target"]), state)
	var to := ArmyRoute.position_of(repo, state, reg)
	var aim := ArmyRoute.pack_to_metres(repo, to)
	c["aim_x_m"] = aim.x
	c["aim_y_m"] = aim.y
	c["path"] = path_between(repo, ArmyRoute.metres_to_pack(repo,
		Vector2i(int(c["x_m"]), int(c["y_m"]))), to)
	return true


static func has_recipient(c: Dictionary, code: String) -> bool:
	if code in c.get("delivery_targets", []):
		return true
	if String(c.get("target", "")) == code:
		return true
	for recipient: Dictionary in c.get("recipient_queue", []):
		if String(recipient.get("target", "")) == code:
			return true
	return false


## The news bar's "he leaves" lines for the couriers whose FIRST day is the
## one now running (days 0), in id order, past `after` (the last id already
## said) — said when the clock runs that day, so the leaving and a one-day
## delivery are never the same moment. Nothing is written.
static func setting_out(repo: DataRepository, state: GameState, after: int) -> Array:
	var out: Array = []
	var list: Array = state.couriers.duplicate()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	for c: Dictionary in list:
		if int(c["id"]) <= after or int(c.get("days", 0)) > 0:
			continue
		var e := event_of("set_out", c)
		e["capital"] = 1 if _at_capital(repo, c) else 0
		if _is_spy(c):
			e["place"] = Intel.place_label(repo, state, ArmyRoute.metres_to_pack(repo,
				Vector2i(int(c["aim_x_m"]), int(c["aim_y_m"]))))
		out.append(e)
	return out


## A spy courier (SPY_SEND): he rides for a point, not a regiment.
static func _is_spy(c: Dictionary) -> bool:
	return String(c.get("kind", "")) == SPY


## A courier bound for a fixed point, never re-aimed at a column: a spy, a
## supply order riding to its town, a decree riding to a place, or a summons.
static func _fixed_point(c: Dictionary) -> bool:
	return _is_spy(c) or _is_king_report(c) or place_bound(c) or house_bound(c) \
		or String(first_order(c).get("to_town", "")) != ""


## A summons (HouseSummons) riding to its house's town: his target is "", he
## is never lost for want of a regiment and never re-aimed.
static func house_bound(c: Dictionary) -> bool:
	return String(first_order(c).get("action_code", "")) == HouseSummons.ACTION


## A decree (LAW_SET) riding to a place — a province or a camp's town — not
## to a unit: his target is the place's scope key; he is never lost for
## want of a regiment and never re-aimed.
static func place_bound(c: Dictionary) -> bool:
	if String(first_order(c).get("action_code", "")) != LawSystem.ACTION:
		return false
	var t := String(c.get("target", ""))
	return t.begins_with(LawSystem.PROVINCE_PREFIX) or t.begins_with(LawSystem.TOWN_PREFIX)


## Whether a courier rides for a unit, and so is lost when it is gone: every
## courier but a spy, a decree to a place and a summons.
static func _chases(c: Dictionary) -> bool:
	return not PrisonerCommunications.is_letter(c) and not _is_spy(c) and not _is_king_report(c) \
		and not place_bound(c) and not house_bound(c)


static func _is_king_report(c: Dictionary) -> bool:
	return String(c.get("kind", "")) == KING_REPORT


## Where a courier's NEXT day on the road takes him: the kernel's own ride run
## on a copy, so the map draws him riding it as the day passes instead of a
## day behind. {points: the points he passes in whole metres, ending where the
## day leaves him ([] when he will not ride); share: the share of the day his
## ride takes — the whole day, since he rides evenly to the day's end;
## ends: true when that day's ride delivers, AS THE DAY ENDS (the
## map fades him out then)}.
## Nothing of `state` or `c` is written.
static func ride_ahead(repo: DataRepository, state: GameState, c: Dictionary) -> Dictionary:
	var before: Array = []
	var copy := _ride_copy(repo, state, c, before)
	if copy.is_empty():
		return {"points": [], "share": 1.0, "ends": false}
	return {"points": passed_points(before, (copy["path"] as Array).size(),
		Vector2i(int(copy["x_m"]), int(copy["y_m"]))), "share": float(copy["ride_share"]),
		"ends": (copy["path"] as Array).is_empty() and (copy.get("recipient_queue", []) as Array).is_empty()}


## `c` after his next day, on a copy ({} when he will not ride), its
## `ride_share` the share of the day's ride he used; `before` receives his road
## as the day starts.
static func _ride_copy(repo: DataRepository, state: GameState, c: Dictionary, before: Array) -> Dictionary:
	var code := String(c["target"])
	var reg := Units.row(repo, code, state)
	# a spy or a decree to a place rides for a point, not a regiment: nothing
	# to lose, nothing to re-aim
	if _chases(c) and (reg.is_empty() or ArmySystem.is_foe(state, code)
			or Units.record_or_start(repo, state, code) == null):
		return {}
	var copy: Dictionary = c.duplicate(true)
	if PrisonerCommunications.is_letter(c):
		if not Msg.is_blank(PrisonerCommunications.prepare(repo, state, copy)):
			return {}
	elif _is_king_report(c):
		_reaim_king_report(repo, state, copy)
	elif not _fixed_point(c):
		reaim(repo, state, copy, reg)
	before.append_array((copy["path"] as Array).duplicate(true))
	var day := _ride_day_of(state)
	var pace := day_pace(repo, state, copy, day)
	var left := advance(repo, state, copy, day, [])
	copy["ride_share"] = 1.0 - float(left) / float(pace) if pace > 0 else 1.0
	return copy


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
static func day_pace(repo: DataRepository, state: GameState, c: Dictionary, today: int) -> int:
	var need := need_along(repo, state, Vector2i(int(c["x_m"]), int(c["y_m"])), c["path"], today)
	var days := days_for(repo, String(c["kind"]), need)
	@warning_ignore("integer_division")  # whole metres, rounded up
	return mini(day_budget(repo, String(c["kind"])), (need + days - 1) / days)


## One day's ride along `c`'s road, which it writes: his spot, his road, day_m.
## He rides day_pace, not his whole day_budget. Returns the pace left unridden
## (0 but for rounding: on his last day the pace is exactly what was left).
static func advance(repo: DataRepository, state: GameState, c: Dictionary, today: int, events: Array) -> int:
	var budget := day_pace(repo, state, c, today)
	var here := Vector2i(int(c["x_m"]), int(c["y_m"]))
	var start := here
	var path: Array = c["path"]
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
	c["day_m"] = int(round(Vector2(start).distance_to(Vector2(here))))
	c["x_m"] = here.x
	c["y_m"] = here.y
	return budget


## The column has moved more than courier_reaim_m since his road was set:
## his off-road tail now runs to where it stands, round ground a horse cannot
## climb (a column is far slower than a courier, so the network route itself
## is not re-planned).
static func reaim(repo: DataRepository, state: GameState, c: Dictionary, reg: Dictionary) -> void:
	var at := ArmyRoute.pack_to_metres(repo, ArmyRoute.position_of(repo, state, reg))
	if Vector2(at).distance_to(Vector2(int(c["aim_x_m"]), int(c["aim_y_m"]))) <= repo.bal("courier_reaim_m"):
		return
	c["aim_x_m"] = at.x
	c["aim_y_m"] = at.y
	var path: Array = c["path"]
	# the off-road tail (stretches across country or water) is planned again
	# from where it begins to the column's new place; the network before it stays
	var keep := path.size()
	while keep > 0 and RoadGraph.ACROSS.has(String(path[keep - 1][2])):
		keep -= 1
	var from := Vector2i(int(c["x_m"]), int(c["y_m"])) if keep == 0 \
		else Vector2i(int(path[keep - 1][0]), int(path[keep - 1][1]))
	path.resize(keep)
	path.append_array(RoadGraph.across(repo, MarchPath.of_pack(repo, true), from, at))


static func _reaim_king_report(repo: DataRepository, state: GameState, c: Dictionary) -> void:
	var target := KingSystem.position(state)
	if target.x == int(c["aim_x_m"]) and target.y == int(c["aim_y_m"]):
		return
	c["aim_x_m"] = target.x
	c["aim_y_m"] = target.y
	var from := Vector2i(int(c["x_m"]), int(c["y_m"]))
	c["path"] = path_between(repo, ArmyRoute.metres_to_pack(repo, from),
		ArmyRoute.metres_to_pack(repo, target))


static func _note_slow(repo: DataRepository, state: GameState, c: Dictionary, weather: String,
		today: int, events: Array) -> void:
	if Weather.speed_permille(repo, weather) >= int(repo.bal("courier_slow_news_permille")):
		return
	var spell := Weather.spell_of(repo, today)
	if int(c.get("slow_spell", -1)) == spell:
		return
	c["slow_spell"] = spell
	events.append(_spy_placed(repo, state, c, event_of("slow", c, weather)))


## A spy rides for no regiment: his event names the place he was sent to,
## so the news bar can say where.
static func _spy_placed(repo: DataRepository, state: GameState, c: Dictionary, e: Dictionary) -> Dictionary:
	if _is_spy(c):
		e["place"] = Intel.place_label(repo, state, ArmyRoute.metres_to_pack(repo,
			Vector2i(int(c["aim_x_m"]), int(c["aim_y_m"]))))
	return e


## His orders take effect in the sequence they were given — each unless the
## column already obeys a NEWER one of its sort (a higher courier id), in
## which case that one is set aside. A courier who reached the column files
## ONE receipt naming them all; a supply order riding to its town files none
## (the supply dispatch tells of it). His event is "delivered" when any order
## was; a supply point that set its wagons rolling adds `supply` (SupplyLines'
## set_out events, the day's dispatch).
static func deliver(repo: DataRepository, state: GameState, c: Dictionary) -> Dictionary:
	if _is_king_report(c):
		state.king_state["last_report"] = {"courier_id": int(c["id"]),
			"battle_id": int(first_order(c).get("battle_id", -1)), "received_day": state.absolute_day()}
		var report_data: Dictionary = first_order(c).get("report", {}).duplicate(true)
		BattleEvents.receive_report(state, report_data)
		var title: Variant = report_data.get("title", Msg.make("letter.title.king_report"))
		var facts: Array = report_data.get("facts", []).duplicate(true)
		if facts.is_empty():
			facts.append(MissiveLog.words("battle_report", Msg.make("letter.label.report"), Msg.make("letter.battle_report_reached")))
		var report := MissiveLog.make("king_report", "credible", state.absolute_day(),
			MapTarget.king().placed(ArmyRoute.metres_to_pack(repo, KingSystem.position(state))),
			title, facts)
		MissiveLog.add(repo, state, MissiveLog.battle_payload(report, report_data))
		return event_of("delivered", c)
	# Town warrants are one physical arrival, with independent newest-order checks.
	if c.has("delivery_targets") and String(first_order(c).get("to_town", "")) != "":
		var deliveries: Array = []
		var rolled: Array = []
		for target: String in c["delivery_targets"]:
			var recipient := c.duplicate(true)
			recipient.erase("delivery_targets")
			recipient["target"] = target
			var event := deliver(repo, state, recipient)
			deliveries.append(event["type"])
			rolled.append_array(event.get("supply", []))
		var result := event_of("delivered" if "delivered" in deliveries else "stale", c)
		if not rolled.is_empty():
			result["supply"] = rolled
		return result
	# a decree writes its place's law and touches no order of the column
	if String(first_order(c).get("action_code", "")) == LawSystem.ACTION:
		return LawSystem.deliver(repo, state, c)
	# a summons is answered by its house the day it arrives
	if house_bound(c):
		HouseSummons.arrive(repo, state, String(first_order(c)["house"]))
		return event_of("delivered", c)
	var said: Array = []
	var types: Array = []
	var rolling: Array = []
	var orders := orders_of(c)
	for sequence: int in orders.size():
		var order: Dictionary = orders[sequence]
		var r := deliver_one(repo, state, c, order, false, sequence)
		types.append(String(r["type"]))
		said.append(r.get("said", ""))   # a sentence, or a message (an area task's lapse)
		if r.has("set_out"):
			rolling.append(r["set_out"])
	var type := "delivered" if "delivered" in types else (String(types.back()) if not types.is_empty() else "stale")
	var ev := event_of(type, c)
	if not rolling.is_empty():
		ev["supply"] = rolling
	if String(first_order(c).get("to_town", "")) == "" and said.any(func(t: Variant) -> bool: return not Msg.is_ok(t)):
		MissiveLog.add(repo, state, MissiveWriter.receipt(repo, state, c, said))
	return ev


## What a courier whose orders newer ones overtook says (a receipt's line), a message.
static func stale_said() -> Dictionary:
	return Msg.make("courier.said.stale")


## Lapses the task and battle orders a courier carries, for `reason`.
static func _invalidate_battle_orders(repo: DataRepository, state: GameState, c: Dictionary, reason: Variant) -> void:
	for order: Dictionary in orders_of(c):
		if order.has("unit_task_id"):
			BattleTaskSystem.invalidate_task(state, String(order["unit_task_id"]), reason)
		if order.has("army_task_id"):
			ArmyTasks.lapse(state, String(order["army_task_id"]), int(order["revision"]), String(c["target"]), reason)
		if order.has("battle_order_id"):
			BattleOrders.invalidate(repo, state, String(order["battle_order_id"]), reason)

## Delivers one of a courier's orders: {type, said (the receipt's line, "" for none),
## set_out (a supply line's wagons rolling)}.
static func deliver_one(repo: DataRepository, state: GameState, c: Dictionary, order: Dictionary, local := false, _sequence := 0) -> Dictionary:
	var code := String(c["target"])
	var action := String(order.get("action_code", ""))
	if action == "BATTLE_TASK":
		var id := String(order.get("unit_task_id", ""))
		var record := BattleTaskSystem.task_by_id(state, id)
		if not record.is_empty() and record["request"]["unit"] != code:
			return {"type": "lapsed", "said": Msg.make("order.refused.unit_task_other_recipient")}
		var result := BattleTaskSystem.deliver_task(repo, state, id)
		return {"type": "delivered" if result["status"] == "received" else "lapsed", "said": result["reason"]}
	if action == "ARMY_TASK":
		var got := ArmyTasks.receive(repo, state, String(order.get("army_task_id", "")), int(order.get("revision", 0)), code)
		var late := got.status == ArmyTasks.Receipt.SUPERSEDED
		return {"type": "delivered" if got.status in [ArmyTasks.Receipt.RECEIVED, ArmyTasks.Receipt.CANCELLED] \
			else ("stale" if late else "lapsed"),
			"said": stale_said() if late else got.said}
	if action == "BATTLE_ORDER":
		var result := BattleOrders.deliver(repo, state, String(order.get("battle_order_id", "")))
		return {"type": "delivered" if result["status"] == "delivered" else "lapsed", "said": result["reason"]}
	if action.begins_with("SUPPLY_"):
		var e := SupplyLines.deliver(repo, state, c, order)
		var out := {"type": String(e["type"]), "said": stale_said() if String(e["type"]) == "stale"
			else MissiveWriter.order_said(repo, state, order)}
		if e.has("set_out"):
			out["set_out"] = e["set_out"]
		return out
	var entry: Regiment = state.regiments.get(code)
	if action == "BATTLE_FORMATION":
		# A formation courier from an old save arrives to retired formations.
		return {"type": "lapsed", "said": Msg.make(BattleFormation.RETIRED)}
	if action == "ARMY_STANCE":
		return _deliver_stance(repo, state, c, order, entry)
	if entry != null and entry.order_id > int(c["id"]):
		return {"type": "stale", "said": stale_said()}
	match action:
		"ARMY_MARCH":
			if state.military_rosters.has(code):
				var commander := UnitRoster.commander_of(state, code)
				if commander == "" or not MilitaryCommanders.eligible_for_unit(repo, state, code, commander):
					return {"type": "lapsed", "said": Msg.make("courier.said.no_commander")}
			ArmyRoute.set_march_m(repo, state, code, Vector2i(int(order["dest_x_m"]), int(order["dest_y_m"])),
				MarchRoute.from_pairs(order.get("waypoints_m", [])), not local)
			if order.has("foe") and state.regiments.has(code):
				Regiment.edit_of(state, code).follow_foe = String(order["foe"])
		"ARMY_GARRISON":
			ArmyRoute.set_garrison(repo, state, code)
		"ARMY_SEAT":
			if entry != null:
				Regiment.edit_of(state, code).unset("follow_foe")
			if not ArmyGround.take_seat(repo, state, code):
				if state.regiments.has(code):
					Regiment.edit_of(state, code).order_id = int(c["id"])
				return {"type": "lapsed", "said": ""}
	if state.regiments.has(code):
		Regiment.edit_of(state, code).order_id = int(c["id"])
	return {"type": "delivered", "said": MissiveWriter.order_said(repo, state, order)}


## A standing battle order (ARMY_STANCE) has its own newest-wins count
## (`stance_order_id`), apart from the march's: it waits in `stance_next` and
## BattleSystem.settle_stances makes it the stance at the end of the day's
## battles, so it fights from the next day. A front's `on_arrival` stance is
## parked as `hold_after` {stance, facing, id} while its march (the same
## courier's, delivered just before) runs, and ArmyMarch.march_day gives it
## on the day the column arrives; a stale march (a newer order_id) makes it
## stale too, and a column not marching takes it at once.
static func _deliver_stance(repo: DataRepository, state: GameState, c: Dictionary, order: Dictionary, entry: Regiment) -> Dictionary:
	if entry == null or entry.stance_order_id > int(c["id"]):
		return {"type": "stale", "said": stale_said()}
	var stance := String(order.get("stance", ArmySystem.STANCE_DEFAULT))
	var facing := int(order.get("facing", -1))
	if bool(order.get("on_arrival", false)):
		var march_id := int(order.get("march_order_id", c["id"]))
		if entry.order_given() != march_id:
			return {"type": "stale", "said": stale_said()}
		if entry.order == ArmySystem.ORDER_MARCH:
			Regiment.edit_of(state, String(c["target"])).hold_after = Regiment.HoldAfter.new(stance, maxi(facing, 0), int(c["id"]))
			return {"type": "delivered", "said": MissiveWriter.order_said(repo, state, order)}
	ArmyRoute.apply_hold(Regiment.edit_of(state, String(c["target"])), stance, facing, int(c["id"]))
	return {"type": "delivered", "said": MissiveWriter.order_said(repo, state, order)}


## Whether he stands on the capital's own spot — where dispatch puts him when
## the realm holds its capital (origin), and nowhere else it would.
static func _at_capital(repo: DataRepository, c: Dictionary) -> bool:
	var cap := String((repo.kingdoms.get(repo.resolve_realm("player_realm"), {}) as Dictionary).get("capital_burg", ""))
	if not repo.burgs.has(cap):
		return false
	return ArmyRoute.pack_to_metres(repo, _burg_px(repo.burgs[cap])) == Vector2i(int(c["x_m"]), int(c["y_m"]))


static func event_of(type: String, c: Dictionary, weather: String = "") -> Dictionary:
	var order := first_order(c)
	var e := {"type": type, "courier": int(c["id"]), "regiment": String(c["target"]), "weather": weather,
		"town": String(order.get("to_town", ""))}
	if String(order.get("action_code", "")) == LawSystem.ACTION:
		e["law"] = String(order.get("law", ""))
		e["value"] = String(order.get("value", ""))
		e["decree_id"] = int(order.get("decree_id", 0))
	if String(order.get("action_code", "")) == HouseSummons.ACTION:
		e["house"] = String(order.get("house", ""))
	if not Msg.is_blank(report_place(c)):
		e["battle_place"] = report_place(c)
	return e


## Where the battle was whose report `c` carries, in words; "" for any other courier, and for one
## that set out before his order named it.
static func report_place(c: Dictionary) -> Variant:
	return first_order(c).get("place", "") if _is_king_report(c) else ""


## The newest courier riding for a regiment with a MARCH or a HALT among his
## orders, {} when none. The supply orders (SUPPLY_*), the battle stance
## (ARMY_STANCE), the seat order (ARMY_SEAT) and a decree (LAW_SET) are not
## the march: they never move a column's arrival day, so this reader
## (days_to_arrival, the regiment card, the war folio) passes a courier
## carrying only those by. His march order is `march_order`.
static func pending_for(state: GameState, code: String) -> Dictionary:
	var best: Dictionary = {}
	if state == null:
		return best
	var entry: Regiment = state.regiments.get(code)
	var applied_id := entry.order_given() if entry != null else 0
	for c: Dictionary in state.couriers:
		if int(c.get("id", 0)) < applied_id or march_order(c).is_empty():
			continue
		if has_recipient(c, code) and (best.is_empty() or int(c["id"]) > int(best["id"])):
			best = c
	if not best.is_empty() and String(best["target"]) != code:
		best = best.duplicate(true)
		best["pending_recipient"] = code
	return best


## The march or halt a courier carries — the last of them, which stands
## once he has delivered — {} for none (or no courier).
static func march_order(c: Dictionary) -> Dictionary:
	return order_with(c, ["ARMY_MARCH", "ARMY_GARRISON"])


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
