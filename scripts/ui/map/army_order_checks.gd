class_name ArmyOrderChecks
extends RefCounted
## What ArmyOrderMenu asks before it offers or gives an order: why a row is
## refused (the clock must be paused to plan a march; a draft is checked for its
## place only), a regiment's name and supply rate, a route row's words, whether
## a march may end where it is aimed (and which waypoints to keep), and the
## requests a confirmed march sends. Static; each takes the menu's session.


## `fee` is the gold the row's order takes, for a hint that names it.
static func route_row(session: Session, key: String, fee := 0) -> Dictionary:
	return {"label": Words.say(session.kernel.data, session.kernel.state, "order.route.%s.label" % key), "hint": Words.say(session.kernel.data, session.kernel.state, "order.route.%s.hint" % key,
		{"fee": fee}), "why": ""}


## A fleet's orders take no courier yet (CourierSystem.carries_orders), so
## its COMMIT and Cancel march read the rows that promise none.
static func row_key(session: Session, key: String, code: String) -> String:
	var reg := Units.row(session.kernel.data, code, session.kernel.state)
	if reg != null and not CourierSystem.carries_orders(reg) \
			and key in ArmyOrderMenu.FLEET_ROWS:
		return key + "_fleet"
	return key


## Why a route cannot be planned now (a message), Msg.ok() on a paused clock.
static func paused_reason(session: Session) -> Dictionary:
	return Msg.ok() if session.clock.speed <= 0 else Msg.make("order.route.paused_only.hint")


## Why the kernel would refuse this order (its message), Msg.ok() when it would take it. MARCH is
## asked about a destination it has not been given yet, so it is asked
## without one — the questions that do not need a destination (is it mine,
## has it anyone under arms, can the chest pay) are the ones worth asking
## before the player aims.
static func refusal(session: Session, drafting: bool, action_code: String, code: String, params: Dictionary = {}) -> Dictionary:
	if action_code == "ARMY_MARCH" and not Msg.is_ok(paused_reason(session)):
		return paused_reason(session)
	var req := ActionRequest.make(action_code, params.merged({"regiment": code}, true))
	if action_code == "ARMY_MARCH":
		var here := Units.position_of(session.kernel.data, session.kernel.state,
			Units.row(session.kernel.data, code, session.kernel.state))
		req.params["x"] = here.x
		req.params["y"] = here.y   # where it stands: "already there" is no reason against a march
	# a draft costs nothing until sealed: in the war room only the place can refuse it
	var err := session.kernel.engine.actions.validate_place(req, session.kernel.state) if drafting \
		else session.kernel.engine.actions.validate(req, session.kernel.state)
	# The one refusal a MARCH cannot answer yet is about the ground it has not
	# been aimed at; everything else is a real reason to grey the row out.
	if action_code == "ARMY_MARCH" and Msg.key_of(err) in ["order.refused.march_into_sea", "order.refused.fleet_inland", "order.refused.off_map",
			"order.refused.already_there"]:
		return Msg.ok()
	return err


## The confirm's row that has `codes` besiege `town`: greyed with the reason where the kernel would
## refuse it. {} where no town of a realm we are at war with is meant ("").
static func siege_row(session: Session, codes: Array, town: String) -> Dictionary:
	var data := session.kernel.data
	var state := session.kernel.state
	var realm := data.resolve_realm("player_realm")
	if town == "" or codes.is_empty() or not ArmySieges.can_besiege(data, state, realm, town):
		return {}
	var why: Variant = ArmyTasks.preview(data, state, realm, ArmySieges.order_for(data, state, codes, town).params).error
	return {"label": Words.say(data, state, "order.route.besiege.label", {"town": town}),
		"hint": Words.say(data, state, "order.route.besiege.hint"), "why": Words.text(data, state, why)}


static func name_of(session: Session, code: String) -> String:
	return Units.label_of(session.kernel.data, code, session.kernel.state, code)


## The rate a new supply point runs at: the line's own, else supply_rate_default.
static func rate_of(session: Session, code: String) -> int:
	var line := SupplyLines.line(session.kernel.state, code)
	return line.rate if line != null else int(session.kernel.data.bal("supply_rate_default"))


static func place_why(session: Session, code: String, to: Vector2, wps: Array) -> Dictionary:
	var params := {"regiment": code, "x": to.x, "y": to.y}
	if not wps.is_empty():
		params["waypoints"] = wps.map(func(w: Vector2) -> Array: return [w.x, w.y])
	return session.kernel.engine.actions.validate_place(ActionRequest.make("ARMY_MARCH", params), session.kernel.state)


## A drawn route checked as the map checks one: {wps, why} — the waypoints a
## regiment cannot be sent to dropped (said once), `why` Msg.ok() when the end is good.
static func fit_route(session: Session, code: String, dest: Vector2, route: Array) -> Dictionary:
	var why := place_why(session, code, dest, route)
	if Msg.is_ok(why):
		return {"wps": route, "why": why}
	var end_why := place_why(session, code, dest, [])
	if not Msg.is_ok(end_why):
		return {"wps": route, "why": end_why}
	var kept: Array = route.filter(func(w: Vector2) -> bool: return Msg.is_ok(place_why(session, code, w, [])))
	why = place_why(session, code, dest, kept)
	if Msg.is_ok(why) and kept.size() < route.size():
		var n := route.size() - kept.size()
		session.publish_news(Msg.make("ui.map.army.waypoints_left_out", {"regiment": code, "n": n}))
	return {"wps": kept, "why": why}


## A unit's Confirm: SUPPLY_POINT_SET when `town` is not its line's
## already, SUPPLY_CARRY_SET when
## `carry` changes its load, then ARMY_MARCH to `to` through `pairs`
## (waypoints as [x, y]) — ONE courier to the regiment carrying them all
## (the warrant rides `with_column`; the wagons leave the
## town when he reaches the column).
static func march_reqs(session: Session, c: String, to: Vector2, pairs: Array, carry: int, town := "") -> Array:
	var params := {"regiment": c, "x": to.x, "y": to.y}
	if not pairs.is_empty():
		params["waypoints"] = pairs.duplicate(true)
	var out: Array = []
	if town != "" and town != SupplyLines.town_of(session.kernel.state, c):
		# the warrant rides with the march's courier to the column
		out.append(ActionRequest.make("SUPPLY_POINT_SET", {"regiment": c, "town": town, "rate": rate_of(session, c),
			"with_column": true}))
	if carry >= 0 and carry != ArmyStores.carry_of(session.kernel.data, Units.record_or_start(session.kernel.data, session.kernel.state, c)):
		out.append(ActionRequest.make("SUPPLY_CARRY_SET", {"regiment": c, "days": carry}))
	out.append(ActionRequest.make("ARMY_MARCH", params))
	return out


## What a confirmed march would send: `sends`, each unit's requests (march_reqs) where the kernel
## takes them all, and `refused`, [code, why] (a message) for the others. Each goes to its own of
## `places` (code -> pack px), a unit with none to `to`.
static func march_sends(session: Session, codes: Array, to: Vector2, places: Dictionary, pairs: Array, carry: int, town := "") -> Dictionary:
	var sends: Array = []
	var refused: Array = []
	for c: String in codes:
		var reqs := march_reqs(session, c, places.get(c, to), pairs, carry, town)
		var why := Msg.ok()
		for req: ActionRequest in reqs:
			why = session.kernel.engine.actions.validate(req, session.kernel.state)
			if not Msg.is_ok(why):
				break
		if Msg.is_ok(why):
			sends.append(reqs)
		else:
			refused.append([c, why])
	return {"sends": sends, "refused": refused}


## The gold `sends` take together: each order's own cost, and one courier a unit, who carries
## all of the unit's orders (none where the king commands it himself).
static func gold_of_sends(session: Session, sends: Array) -> int:
	var gold := 0
	for reqs: Array in sends:
		gold += ActionValidators.fee_for(session.kernel.data, session.kernel.state, String((reqs[0] as ActionRequest).params["regiment"]))
		for req: ActionRequest in reqs:
			gold += int(OrderCost.gold_of(session.kernel.data, req.action_code))
	return gold
