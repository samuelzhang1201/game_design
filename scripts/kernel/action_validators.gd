class_name ActionValidators
extends RefCounted
## The per-kind checks behind ActionSystem.validate: the king's moves, a
## regiment's march and place, army and battle tasks and their warrants and
## replays, formations and stances, supply, laws and manors, and a courier's
## fee. Static and pure; each takes the repository first. ActionSystem.validate
## and validate_place dispatch to them, and execute reads the warrants and
## replays.

static func validate_king_move(data: DataRepository, req: ActionRequest) -> Dictionary:
	if not req.params.has("x_m") or not req.params.has("y_m"):
		return Msg.make("order.refused.king_needs_coords")
	for key: String in ["x_m", "y_m"]:
		var value: Variant = req.params[key]
		if not value is int:
			return Msg.make("order.refused.king_coord_not_whole", {"field": key})
	var route: Array = req.params.get("route_m", [])
	if route.size() > int(data.bal("army_march_waypoints_max")) + 1:
		return Msg.make("order.refused.king_route_too_long")
	var points: Array = route.duplicate()
	if points.is_empty() or points.back() != Vector2i(int(req.params["x_m"]), int(req.params["y_m"])):
		points.append(Vector2i(int(req.params["x_m"]), int(req.params["y_m"])))
	for p: Variant in points:
		if not p is Vector2i:
			return Msg.make("order.refused.king_route_not_whole")
		var px := MapCoords.metres_to_pack(data, p)
		if px.x < 0.0 or px.y < 0.0 or px.x >= float(data.map_info.get("width", 0)) \
				or px.y >= float(data.map_info.get("height", 0)):
			return Msg.make("order.refused.king_route_off_map")
	return Msg.ok()


static func validate_king_follow(data: DataRepository, req: ActionRequest, state: GameState) -> Dictionary:
	var code := String(req.params.get("regiment", ""))
	var reg := Units.row(data, code, state)
	if reg == null or Units.is_foe(state, code) \
			or reg.kingdom_code != data.resolve_realm("player_realm"):
		return Msg.make("order.refused.king_follow_not_friendly")
	var live_entry: Regiment = state.regiments.get(code)
	var camp_town := live_entry.camp_town if live_entry != null else reg.camp_town
	if not state.army_roster.has(code) or camp_town != "":
		return Msg.make("order.refused.king_follow_not_in_field")
	if ArmyRoute.base_pace_km(data, reg) <= 0:
		return Msg.make("order.refused.king_follow_no_troops")
	return Msg.ok()


static func validate_king_safe_departure(data: DataRepository, req: ActionRequest, state: GameState) -> Dictionary:
	var battle_id := int(req.params.get("battle_id", -1))
	return Msg.make("order.refused.king_not_at_battle") if not KingSystem.present(data, state, battle_id) else Msg.ok()


static func validate_army(data: DataRepository, req: ActionRequest, state: GameState, check_purse := true) -> Dictionary:
	var code := String(req.params.get("regiment", ""))
	var reg := Units.row(data, code, state)
	if reg == null:
		return Msg.make("order.refused.no_regiment", {"code": code})
	if Units.is_foe(state, code) or reg.kingdom_code != data.resolve_realm("player_realm"):
		return Msg.make("order.refused.not_yours", {"regiment": code})
	# a town's militia never marches; a halt is no march
	if req.action_code != "ARMY_GARRISON" and Regiment.militia_town_of(state, code) != "":
		return Msg.make("order.refused.militia_stays")
	# The order rides by courier: his fee is paid from the
	# crown's chest ON TOP of the order's own always-charged cost (checked
	# apart against the same treasury, the two could still drive it negative;
	# this is MANOR_BUY's own pattern, gold_of summed with the extra spend), so an order the chest cannot
	# cover in full is refused, not sent into the red.
	if check_purse and CourierSystem.carries_orders(reg) and Purses.available_gold(state) \
			< OrderCost.gold_of(data, req.action_code) + float(fee_for(data, state, code)):
		return Msg.make("order.refused.courier_fee", {"regiment": code})
	if req.action_code == "ARMY_SEAT":
		if not CourierSystem.carries_orders(reg):
			return Msg.make("order.refused.seat_no_town", {"regiment": code})
		var town := ArmySeats.camped_by(data, state, code)
		if town == "":
			return Msg.make("order.refused.seat_not_camped", {"regiment": code})
		if ArmySeats.seat_of(data, state, town) == code:
			return Msg.make("order.refused.seat_already_held", {"regiment": code, "town": town})
		return Msg.ok()
	if req.action_code == "ARMY_GARRISON":
		return Msg.ok()
	if state.military_rosters.has(code):
		var commander := UnitRoster.commander_of(state, code)
		if commander == "" or not MilitaryCommanders.eligible_for_unit(data, state, code, commander):
			return Msg.make("order.refused.needs_commander", {"regiment": code})
	if ArmyRoute.base_pace_km(data, reg) <= 0:
		return Msg.make("order.refused.no_troops", {"regiment": code})
	var dest := Vector2(float(req.params.get("x", -1.0)), float(req.params.get("y", -1.0)))
	var foe := String(req.params.get("foe", ""))
	if foe != "":
		var unseen := ArmyAttack.refusal(data, state, reg, foe)
		if not Msg.is_ok(unseen):
			return unseen
		dest = MapCoords.metres_to_pack(data, Units.at_m(data, state, foe))
	else:
		dest = ArmyRoute.march_end(data, reg, dest)
	var why := place_refusal(data, reg, dest, "order.refused.off_map", "order.refused.march_into_sea")
	if not Msg.is_ok(why):
		return why
	# its waypoints, each checked as the end is
	var wps := ActionSystem.waypoints_of(req)
	if wps.size() > int(data.bal("army_march_waypoints_max")):
		return Msg.make("order.refused.too_many_waypoints", {"max": int(data.bal("army_march_waypoints_max"))})
	for wp: Vector2 in wps:
		why = place_refusal(data, reg, wp, "order.refused.waypoint_off_map", "order.refused.march_through_sea")
		if not Msg.is_ok(why):
			return why
	if wps.is_empty() and Units.position_of(data, state, reg).distance_to(dest) < 1.0:
		return Msg.make("order.refused.already_there", {"regiment": code})
	return Msg.ok()


## Why `reg` cannot be sent to `at` (pack px): off the map, or ground it
## cannot stand on — land for a column, the sea for a fleet. Msg.ok() when
## it can; `off_map` and `into_sea` are the refusal keys to use,
## `into_sea` naming the regiment.
static func place_refusal(data: DataRepository, reg: Unit, at: Vector2, off_map: String, into_sea: String) -> Dictionary:
	var w := float(data.map_info.get("width", "0"))
	var h := float(data.map_info.get("height", "0"))
	if at.x < 0.0 or at.y < 0.0 or (w > 0.0 and at.x > w) or (h > 0.0 and at.y > h):
		return Msg.make(off_map)
	var naval := reg.is_naval
	# Columns retain the settlement shoreline tolerance; fleets need the
	# exact boundary so a port's nearby sea remains a legal destination.
	var on_land := MapEconomy.contains_land(data, at) if naval else MapEconomy.cell_at(data, at) >= 0
	if naval and on_land:
		return Msg.make("order.refused.fleet_inland", {"regiment": reg.regiment_code})
	if not naval and not on_land:
		return Msg.make(into_sea, {"regiment": reg.regiment_code})
	return Msg.ok()


static func army_task_replay(req: ActionRequest, state: GameState) -> OrderOutcome:
	if not req.params.get("request_id", "") is String:
		return OrderOutcome.refused(req.action_code, Msg.make("order.refused.task_bad_params"))
	var rid := String(req.params.get("request_id", ""))
	var task := ArmyTasks.task_by_request(state, rid)
	if task == null:
		return null
	var outcome := task.requests[rid].outcome
	if req.target != "" or task.requests[rid].params != req.params or outcome.is_empty() \
			or outcome["action_code"] != req.action_code:
		return OrderOutcome.refused(req.action_code, Msg.make("order.refused.request_id_reused_area_task"))
	return OrderOutcome.of_row(outcome)


## The area order: the free preview decides (its words), then the chancery must
## afford filing plus a courier for every unit that needs a new one.
static func validate_army_task(data: DataRepository, req: ActionRequest, state: GameState) -> Dictionary:
	var bad := Msg.make("order.refused.task_bad_params")
	if req.target != "" or not req.params.get("request_id", null) is String or String(req.params["request_id"]) == "":
		return bad
	var task_id := String(req.params.get("task_id", ""))
	var codes: Array
	if req.action_code == "ARMY_TASK_CANCEL":
		for key: Variant in req.params:
			if not key in ["request_id", "task_id"]:
				return bad
		var task := ArmyTasks.task_of(state, task_id)
		if task == null:
			return Msg.make("order.refused.task_no_task")
		codes = task.live_units()
		if codes.is_empty():
			return Msg.make("order.refused.task_task_over")
	else:
		for key: Variant in req.params:
			if not key in ["request_id", "task_id", "kind", "unit_codes", "center_x_m", "center_y_m",
					"radius_m", "known_target_id", "encounter_policy"]:
				return bad
		if not req.params.get("unit_codes", null) is Array or not req.params.get("kind", null) is String:
			return bad
		for field: String in ["center_x_m", "center_y_m", "radius_m"]:
			if not req.params.get(field, null) is int:
				return bad
		var raw: Dictionary = req.params.duplicate(true)
		raw["id"] = task_id
		var shown := ArmyTasks.preview(data, state, data.resolve_realm("player_realm"), raw)
		if not shown.is_ok():
			return shown.error
		codes = (raw["unit_codes"] as Array).duplicate()
		if task_id != "":
			var task := ArmyTasks.task_of(state, task_id)
			var sorted := codes.duplicate()
			sorted.sort()
			if task == null:
				return Msg.make("order.refused.task_no_task")
			if sorted != Array(task.held_units()):
				return Msg.make("order.refused.task_task_units")
			if task.live_units().is_empty():
				return Msg.make("order.refused.task_task_over")
	if Purses.available_gold(state) < OrderCost.gold_of(data, req.action_code) + ArmyTasks.courier_fees(data, state, codes):
		return Msg.make("order.refused.task_cannot_pay")
	return Msg.ok()


## An order for the king's siege of `town`: SiegeOrders says whether it can be, then the chancery must
## afford its filing and the courier to the commander there.
static func validate_siege(data: DataRepository, req: ActionRequest, state: GameState) -> Dictionary:
	var town := str(req.params.get("town", ""))
	var alloc: Variant = req.params.get("alloc", {})
	if req.target != "" or not alloc is Dictionary:
		return Msg.make("order.refused.task_bad_params")
	var why := SiegeOrders.plan_refusal(data, state, town, alloc as Dictionary) if req.action_code == "SIEGE_PLAN" \
		else SiegeOrders.assault_refusal(data, state, town)
	if not Msg.is_ok(why):
		return why
	var lead := SiegeOrders.commander(data, state, town)
	if Purses.available_gold(state) < OrderCost.gold_of(data, req.action_code) + float(fee_for(data, state, lead)):
		return Msg.make("order.refused.courier_fee", {"regiment": lead})
	return Msg.ok()


static func task_warrant(data: DataRepository, req: ActionRequest) -> Dictionary:
	return {"id": req.params.get("request_id", ""), "unit": req.params.get("regiment", ""),
		"battle_id": req.params.get("battle_id", -1),
		"task": "cancel" if req.action_code == "BATTLE_TASK_CANCEL" else req.params.get("task", ""),
		"formation": req.params.get("formation", "") if req.action_code == "BATTLE_TASK" else "",
		"target_unit": req.params.get("target_unit", ""), "source": "player", "issuer": "",
		"max_route_m": req.params.get("max_route_m", 0) if req.action_code == "BATTLE_TASK" else 0,
		"region": req.params.get("region", "") if req.action_code == "BATTLE_TASK" else ""}


static func task_replay(req: ActionRequest, state: GameState) -> OrderOutcome:
	if not req.params.get("request_id", "") is String:
		return OrderOutcome.refused(req.action_code, Msg.make("order.refused.task_request_id_not_text"))
	var task := BattleTaskSystem.task_by_id(state, String(req.params.get("request_id", "")))
	if task == null:
		return null
	if req.target != "" or task.action_params != req.params or task.action_outcome.get("action_code", "") != req.action_code:
		return OrderOutcome.refused(req.action_code, Msg.make("order.refused.request_id_reused_unit_task"))
	return OrderOutcome.of_row(task.action_outcome)


static func validate_task(data: DataRepository, req: ActionRequest, state: GameState, target_observed := true) -> Dictionary:
	if req.target != "":
		return Msg.make("order.refused.task_has_no_target")
	var fields := ["request_id", "regiment", "battle_id"]
	if req.action_code == "BATTLE_TASK":
		fields.append_array(["task", "target_unit", "formation", "max_route_m", "region"])
		if req.params.get("task", "") == "cancel":
			return Msg.make("order.refused.task_use_cancel")
	for field: Variant in req.params:
		if not field in fields:
			return Msg.make("order.refused.task_unknown_param")
	var why := BattleTaskSystem.refusal_of(data, state, task_warrant(data, req), target_observed)
	if not Msg.is_ok(why):
		return why
	var code := String(req.params["regiment"])
	# only of a unit the king sees himself: a refusal tells him nothing his couriers have not
	if req.action_code == "BATTLE_TASK" and KingSystem.can_command(data, state, code) \
			and BattleEngagement.leaving(state, Battle.of(state, code), code):
		return Msg.make("order.refused.unit_task_leaving")
	var reg := Units.row(data, code, state)
	if ArmySystem.realm_of(data, code, state) != data.resolve_realm("player_realm") \
			or not CourierSystem.carries_orders(reg):
		return Msg.make("order.refused.field_unit_not_yours")
	if Purses.available_gold(state) < OrderCost.gold_of(data, req.action_code) + fee_for(data, state, code):
		return Msg.make("order.refused.task_no_fee")
	return Msg.ok()


static func battle_warrant(req: ActionRequest, state: GameState) -> BattleOrder.Request:
	var battle := Battle.by_id(state, int(req.params.get("battle_id", -1)))
	return BattleOrder.Request.new(String(req.params.get("request_id", "")), int(req.params.get("battle_id", -1)),
		Battle.side_of(battle, String(req.params.get("regiment", ""))), String(req.params.get("kind", "")),
		state.absolute_day(), req.params)


static func battle_replay(req: ActionRequest, state: GameState) -> OrderOutcome:
	var order: BattleOrder = state.battle_orders.get(String(req.params.get("request_id", "")))
	if order == null:
		return null
	if req.target != "" or order.request.params != req.params:
		return OrderOutcome.refused(req.action_code, Msg.make("order.refused.request_id_reused_warrant"))
	return OrderOutcome.of_row(order.action_outcome)


static func validate_battle_order(data: DataRepository, req: ActionRequest, state: GameState) -> Dictionary:
	if req.target != "":
		return Msg.make("order.refused.warrant_has_no_target")
	var code := String(req.params.get("regiment", ""))
	var reg := Units.row(data, code, state)
	if reg == null or not state.regiments.has(code) or Units.is_foe(state, code) or ArmySystem.realm_of(data, code, state) != data.resolve_realm("player_realm"):
		return Msg.make("order.refused.army_not_yours")
	if not CourierSystem.carries_orders(reg):
		return Msg.make("order.refused.fleet_no_warrant")
	var quote := BattleOrders.preview(data, state, battle_warrant(req, state))
	if not quote.is_ok():
		return quote.error
	var fee := fee_for(data, state, code)
	var reserve := quote.reserved_gold
	var filing := OrderCost.gold_of(data, req.action_code) if fee == 0 and reserve == 0 and req.params.get("kind", "") != "surrender" else 0.0
	if reserve + fee + filing > 0 and Purses.available_gold(state) < reserve + fee + filing:
		return Msg.make("order.refused.warrant_no_gold")
	return Msg.ok()


static func validate_formation(data: DataRepository, req: ActionRequest, state: GameState) -> Dictionary:
	var code := String(req.params.get("regiment", ""))
	var reg := Units.row(data, code, state)
	if reg == null or not state.regiments.has(code) or Units.is_foe(state, code) \
			or reg.kingdom_code != data.resolve_realm("player_realm"):
		return Msg.make("order.refused.army_not_yours")
	var id := int(req.params.get("battle_id", -1))
	var battle := Battle.by_id(state, id)
	return BattleFormation.refusal(data, state, id, Battle.side_of(battle, code), String(req.params.get("formation", "")))


## ARMY_STANCE: a land regiment
## of the realm (never a foe), a courier the chest can pay, and a stance of
## data/battle/battle_stances.csv.
static func validate_stance(data: DataRepository, req: ActionRequest, state: GameState) -> Dictionary:
	var code := String(req.params.get("regiment", ""))
	var reg := Units.row(data, code, state)
	if reg == null:
		return Msg.make("order.refused.no_regiment", {"code": code})
	if Units.is_foe(state, code) or reg.kingdom_code != data.resolve_realm("player_realm"):
		return Msg.make("order.refused.not_yours", {"regiment": code})
	if not CourierSystem.carries_orders(reg):
		return Msg.make("order.refused.fleet_no_stance", {"regiment": code})
	var stance := String(req.params.get("stance", ""))
	if not data.battle_stances.has(stance):
		return Msg.make("order.refused.no_stance", {"stance": stance})
	if req.params.has("facing") and (int(req.params["facing"]) < 0 or int(req.params["facing"]) > 359):
		return Msg.make("order.refused.bad_facing", {"facing": str(req.params["facing"])})
	if Purses.available_gold(state) < OrderCost.gold_of(data, req.action_code) \
			+ float(fee_for(data, state, code)):
		return Msg.make("order.refused.courier_fee", {"regiment": code})
	return Msg.ok()


## The supply orders: a land regiment
## of the realm, a courier the chest can pay, and a point / rate / load the
## tables allow.
static func validate_supply(data: DataRepository, req: ActionRequest, state: GameState) -> Dictionary:
	var code := String(req.params.get("regiment", ""))
	var reg := Units.row(data, code, state)
	if reg == null:
		return Msg.make("order.refused.no_regiment", {"code": code})
	if Units.is_foe(state, code) or reg.kingdom_code != data.resolve_realm("player_realm"):
		return Msg.make("order.refused.not_yours", {"regiment": code})
	if reg.is_naval:
		return Msg.make("order.refused.fleet_no_supply", {"regiment": code})
	var local_ok := (req.action_code == "SUPPLY_CARRY_SET" or (req.action_code == "SUPPLY_POINT_SET"
		and bool(req.params.get("with_column", false)))) and KingSystem.can_command(data, state, code)
	if Purses.available_gold(state) < OrderCost.gold_of(data, req.action_code) \
			+ float(fee_for(data, state, code, local_ok)):
		return Msg.make("order.refused.courier_fee", {"regiment": code})
	match req.action_code:
		"SUPPLY_POINT_SET":
			var rate := int(req.params.get("rate", 0))
			if not rate in SupplyLines.RATES:
				return Msg.make("order.refused.bad_supply_rate")
			var town := String(req.params.get("town", ""))
			# never a town AHEAD of the column where it stands as the order is
			# run (a stale draft or a column that has moved since the pick):
			# such a line would break the day it flowed
			var marks: Dictionary = SupplyLines.mark_ahead(data, state, code, SupplyLines.eligibility(data, state, code))
			if not marks.has(town):
				return Msg.make("order.refused.not_realm_town", {"town": town})
			var why: Dictionary = marks[town]
			if not Msg.is_ok(why):
				return why
		"SUPPLY_POINT_CLEAR":
			if SupplyLines.line(state, code) == null:
				return Msg.make("order.refused.no_supply_point", {"regiment": code})
		"SUPPLY_CARRY_SET":
			var days := int(req.params.get("days", 0))
			if not data.army_carry_loads.any(func(load: CarryLoad) -> bool: return load.days == days):
				return Msg.make("order.refused.bad_carry_days")
	return Msg.ok()


## LAW_SET: a law, one of its values,
## not the decreed one (unless places still miss it), off
## cooldown, somewhere to send it, and a chest that pays every courier —
## LawDecrees.refusal, the screen's preview's own words.
static func validate_law(data: DataRepository, req: ActionRequest, state: GameState) -> Dictionary:
	# str(), not String(): a model may send a number or null for either
	var law := str(req.params.get("law", ""))
	var value := LawSystem.canonical(data, law, req.params.get("value", ""))
	var why := LawDecrees.refusal_of(data, state, law, value)
	if not Msg.is_ok(why.error):
		return why.error
	if Purses.available_gold(state) < why.price:
		return Msg.make("order.refused.decree_reserved_rewards")
	return Msg.ok()


## The manor an order names: params.manor (a code, a label in any case, or
## a cell id) or params.cell. -1 for none.
static func manor_of(data: DataRepository, req: ActionRequest) -> int:
	var named := str(req.params.get("manor", req.params.get("cell", "")))
	return MapManors.find(data, named)


## The treasury's side of a
## GOODS_BUY (what it pays) or GOODS_SELL (what it gets), whole gold: at a
## realm market (`market`) that market's price (MarketSystem.buy_price
## / sell_price), else the factor's spread. What is sold brings less, the more
## the factor still holds of what he was sold before (GoodsFactor).
static func goods_trade_gold(data: DataRepository, req: ActionRequest, state: GameState) -> int:
	var pool := String(req.params.get("pool", ""))
	var gold := int(req.params.get("gold", 0))
	var buying := req.action_code == "GOODS_BUY"
	if req.params.has("market"):
		var id := MarketSystem.market_key(req.params["market"])
		return MarketSystem.buy_price(data, id, pool, gold) if buying \
			else MarketSystem.sell_price(data, state, id, pool, gold)
	if buying:
		return int(roundf(float(gold) * (1.0 + data.bal("goods_trade_spread"))))
	return GoodsFactor.pays(data, state, pool, gold, goods_full_permille(data, req, state))


## The full price of what a GOODS_SELL sells, per mille of its worth: what the factor gives, or the market
## it names, while nothing the crown sold lies with him.
static func goods_full_permille(data: DataRepository, req: ActionRequest, state: GameState) -> int:
	if req.params.has("market"):
		return MarketSystem.sell_permille(data, state, MarketSystem.market_key(req.params["market"]), String(req.params["pool"]))
	return GoodsFactor.full_permille(data)


## " at <the market's town>" for a trade at a market (a message), else "".
static func at_market(data: DataRepository, req: ActionRequest) -> Variant:
	if not req.params.has("market"):
		return ""
	var id := MarketSystem.market_key(req.params["market"])
	var burg := String(data.market_towns.get(id, ""))
	return Msg.make("outcome.goods.at_market", {"town": burg})


## ECONOMY_SYSTEM.md §5.1: the province a house would lose control of by
## selling `cell` to the crown, or "". A house of the realm keeps it unless its
## regard is house_sell_keep_regard or more, or its unpaid dues pass
## house_sell_keep_dues_months months of its dues.
static func __house_keeps_province(data: DataRepository, state: GameState, cell: int) -> String:
	var house := MapManors.owner_of(data, state, cell)
	var province := MapManors.province_of(data, cell, state)
	if not house in HouseContract.houses(data, state) or MapManors.controller_of(data, state, province) != house:
		return ""
	var counts := MapManors.holdings_of_province(data, state, province)
	var crown := MapManors.crown(state)
	counts[house] = int(counts[house]) - 1
	counts[crown] = int(counts.get(crown, 0)) + 1
	if MapManors.controller_among(data, state, province, counts) == house:
		return ""
	if HouseContract.regard(data, state, house) >= int(data.bal("house_sell_keep_regard")):
		return ""
	var tax := RealmEconomy.tax_of_house(data, state, house)
	var dues := HouseContract.month(data, tax, 0, 0).dues
	if HouseBook.of(state, house).unpaid > dues * int(data.bal("house_sell_keep_dues_months")):
		return ""
	return province

## MANOR_SYSTEM.md §5: a manor must exist and lie in the crown's realm; the
## crown buys or seizes what it does not hold and sells or builds on what it
## does; a purchase or a building must be affordable on top of the order's
## own cost; seizing is gated by manor_seize_enabled until the military
## system can resolve it.
static func validate_manor(data: DataRepository, req: ActionRequest, state: GameState, needs: float) -> Dictionary:
	var cell := manor_of(data, req)
	if cell < 0:
		return Msg.make("order.refused.no_manor", {"name": str(req.params.get("manor", req.params.get("cell", "")))})
	var realm := data.resolve_realm("player_realm")
	var crowns := MapManors.is_crowns(data, state, cell)
	# Buying has its own map: your own province and the
	# realm's provinces bordering it from your own purse; a manor touching
	# the realm from across the border from the crown's treasury.
	if req.action_code == "MANOR_BUY":
		if crowns:
			return Msg.make("order.refused.manor_already_crowns", {"manor": cell})
		var how := ManorPrice.purchase_of(data, state, cell)
		if not how.is_ok():
			return how.error
		var price := ManorPrice.price_of(data, state, cell)
		var asks := {"manor": cell, "house": MapManors.owner_of(data, state, cell), "price": int(price)}
		var kept := __house_keeps_province(data, state, cell)
		if kept != "":
			return Msg.make("order.refused.house_keeps_province", {"manor": cell, "house": asks["house"], "province": kept})
		if how.kind == "foreign":
			if Purses.available_gold(state) < price + needs:
				return Msg.make("order.refused.manor_treasury_short", asks)
		elif float(state.metrics.get("lord_gold", 0.0)) < price:
			return Msg.make("order.refused.manor_purse_short", asks)
		return Msg.ok()
	if MapOwnership.owner_of(data, state, MapManors.province_of(data, cell, state)) != realm:
		return Msg.make("order.refused.manor_outside_realm", {"manor": cell})
	match req.action_code:
		"MANOR_SEIZE":
			if data.bal("manor_seize_enabled") <= 0.0:
				return Msg.make("order.refused.seize_disabled")
			if crowns:
				return Msg.make("order.refused.manor_already_crowns", {"manor": cell})
		"MANOR_SELL":
			if not crowns:
				return Msg.make("order.refused.manor_not_crowns", {"manor": cell})
			if CrownLoans.pledged(state, CrownLoan.Security.of_manor(cell)):
				return Msg.make("order.refused.security_pledged")
			var buyer := MapManors.default_owner(data, state, cell)
			if buyer == "" or buyer == MapManors.crown(state):
				return Msg.make("order.refused.manor_no_buyer", {"manor": cell})
			var asked := int(ManorPrice.sell_price_of(data, state, cell))
			if HouseContract.has_purse(data, state, buyer) and HouseContract.purse_of(state, buyer) < asked:
				return Msg.make("order.refused.house_cannot_pay", {"house": buyer, "price": asked})
		"MANOR_BUILD":
			if not crowns:
				return Msg.make("order.refused.manor_not_crowns", {"manor": cell})
			# Building needs the province, not just the manor:
			# the crown improves the land it controls.
			if not MapManors.crown_controls(data, state, MapManors.province_of(data, cell, state)):
				return Msg.make("order.refused.manor_province_uncontrolled", {"manor": cell})
			var building := String(req.params.get("building", ""))
			if not data.manor_buildings.has(building):
				return Msg.make("order.refused.no_building", {"building_id": building})
			# The ground and the buildings it needs come first.
			var blocked := ManorBuildings.building_blocked(data, state, cell, building)
			if not Msg.is_ok(blocked):
				return blocked
			if ManorBuildings.has_building(state, cell, building):
				return Msg.make("order.refused.building_exists", {"manor": cell, "building": building})
			if ManorBuildings.is_building(state, cell, building):
				return Msg.make("order.refused.building_underway", {"manor": cell, "building": building})
			if ManorBuildings.free_slots(data, state, cell) <= 0:
				return Msg.make("order.refused.manor_no_room", {"manor": cell, "used": ManorBuildings.slots_used(state, cell),
					"slots": ManorBuildings.slots_of(data, cell)})
			var civil := data.manor_buildings[building].civil_cost
			if int(state.metrics.get("lord_civil", 0.0)) < civil:
				return Msg.make("order.refused.building_no_civil", {"manor": cell, "building": String(req.params.get("building", "")),
					"need": civil})
		"MANOR_RUSH":
			if not crowns:
				return Msg.make("order.refused.manor_not_the_crowns", {"manor": cell})
			var building_r := String(req.params.get("building", ""))
			if building_r == "":
				return Msg.make("order.refused.rush_no_building", {"manor": cell})
			# 0 is a work whose days are up but which the day step has not
			# turned into a building yet: there is nothing left to hurry.
			if ManorBuildings.work_days_left(data, state, cell, building_r) <= 0:
				return Msg.make("order.refused.rush_no_work", {"manor": cell, "building": building_r})
			var days := int(req.params.get("days", 0))
			if days <= 0:
				return Msg.make("order.refused.bad_rush_days")
			var price := days * int(data.bal("build_rush_gold_per_day"))
			if float(state.metrics.get("lord_gold", 0.0)) < price:
				return Msg.make("order.refused.rush_purse_short", {"manor": cell, "days": days, "price": price})
		"MANOR_DEMOLISH":
			if not crowns:
				return Msg.make("order.refused.manor_not_crowns", {"manor": cell})
			var building := String(req.params.get("building", ""))
			if not data.manor_buildings.has(building):
				return Msg.make("order.refused.no_building", {"building_id": building})
			if not ManorBuildings.has_building(state, cell, building) and not ManorBuildings.is_building(state, cell, building):
				return Msg.make("order.refused.no_building_there", {"manor": cell, "building": building})
		"MANOR_FOCUS":
			if not crowns:
				return Msg.make("order.refused.manor_not_crowns", {"manor": cell})
			if not MapManors.crown_controls(data, state, MapManors.province_of(data, cell, state)):
				return Msg.make("order.refused.manor_province_uncontrolled", {"manor": cell})
			var focus := String(req.params.get("focus", ""))
			if not data.manor_focus.has(focus):
				return Msg.make("order.refused.no_focus", {"focus_id": focus})
			if not ManorFocus.focus_allowed(data, cell, focus):
				return Msg.make("order.refused.focus_not_allowed", {"manor": cell, "focus": focus})
			if ManorFocus.focus_of(data, state, cell) == focus:
				return Msg.make("order.refused.focus_already", {"manor": cell, "focus": focus})
			var fee := float(data.manor_focus[focus].switch_cost_gold)
			if float(state.metrics.get("lord_gold", 0.0)) < fee:
				return Msg.make("order.refused.focus_purse_short", {"manor": cell, "focus": focus, "gold": int(fee)})
		"WORKSHOP_RATE":
			if not crowns:
				return Msg.make("order.refused.manor_not_crowns", {"manor": cell})
			if not ManorBuildings.WORKSHOP in ManorBuildings.buildings_of(state, cell):
				return Msg.make("order.refused.no_workshop", {"manor": cell})
			var rate := int(req.params.get("rate", -1))
			if not rate in WorkshopSystem.rates(data):
				var rates: Array = []
				for r: int in WorkshopSystem.rates(data):
					rates.append(str(r))
				return Msg.make("order.refused.bad_workshop_rate", {"rates": ",".join(rates)})
			if rate == WorkshopSystem.rate_of(state, cell):
				return Msg.make("order.refused.workshop_rate_already", {"manor": cell, "rate": rate})
	return Msg.ok()


## The fee an order for `code` would pay its courier now: none when it would
## ride with one already waiting to set out (CourierSystem.joinable).
static func fee_for(data: DataRepository, state: GameState, code: String, local_ok := true) -> int:
	if local_ok and KingSystem.can_command(data, state, code):
		return 0
	if CourierSystem.joinable(state, CourierKind.ORDINARY, code) != null:
		return 0
	return CourierSystem.fee_gold(data, CourierKind.ORDINARY)
