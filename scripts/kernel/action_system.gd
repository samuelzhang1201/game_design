class_name ActionSystem
extends RefCounted

var data: DataRepository

## gold cost formula name -> balance key
const COST_KEYS := {
	"levy_cost": "levy_cost", "build_cost": "build_cost", "spy_cost": "spy_cost",
	"formula_reward_cost": "reward_gold_cost",
}

## The reason a typed order's tone writes on each addressed person's opinion
## (apply_court_reaction), so a reader can tell the model's tone from the
## kernel's own changes.
const TONE_REASON := "opinion.reason.tone"
const TONE_DELTAS := {
	"respectful": 2, "neutral": 0, "curt": -2, "flattering": 2,
	"threatening": -3, "dismissive": -3,
}

## The realm's merchants speak through their guildmaster (TRADE_ROUTE_SET):
## no roles.csv column names the guild — his row has no seat and the
## `celebrity` category — so the id is named here, and a campaign without
## him simply has no one to anger.
const GUILDMASTER := "char_guildmaster_tessa"

## Rows of the action tables that no system carries out: not built yet, or
## retired (validate_formation says why). `executes` is what everything asks
## before it offers, promises or charges an order; a code leaves its list with
## the change that builds it.
const UNBUILT := ["CHARACTER_INVESTIGATE", "COUNCIL_DEBATE_RULE", "COURT_MARRIAGE",
	"GUARD_ADJUST", "SEAT_UNLOCK"]
const RETIRED := ["BATTLE_FORMATION"]
## The kinds of area task (`task_kinds`) that nothing carries out yet: the same rule, one level down.
const UNBUILT_TASKS := ["destroy", "raid", "siege"]

static func executes(repo: DataRepository, code: String) -> bool:
	return repo.actions.has(code) and not code in UNBUILT and not code in RETIRED


## The kinds of area task that ArmyTasks carries out, in the table's order.
static func task_kinds(repo: DataRepository) -> Array:
	return repo.task_kinds.keys().filter(func(kind: String) -> bool: return not kind in UNBUILT_TASKS)


func _init(d: DataRepository) -> void:
	data = d

func gold_cost(row: Dictionary) -> float:
	var formula: String = row.get("gold_cost_formula", "none")
	if formula == "none" or formula == "":
		return 0.0
	if COST_KEYS.has(formula):
		return data.bal(COST_KEYS[formula])
	return 0.0  # a formula with no key here adds nothing

## Presentation may defer an unobserved task target's condition; execution uses the default.
func validate(req: ActionRequest, state: GameState, task_target_observed := true) -> Dictionary:
	if not data.actions.has(req.action_code):
		return Msg.make("order.refused.unknown_action", {"action": req.action_code})
	if req.action_code in UNBUILT:
		return Msg.make("order.refused.not_built", {"action": DataRepository.label_of_code(data.actions, req.action_code)})
	if req.action_code in ["PRISONER_PROPOSE", "PRISONER_RESPOND", "PRISONER_SETTLE"]:
		return _prisoner_action(req, state, false).error
	if req.action_code in ["BATTLE_TASK", "BATTLE_TASK_CANCEL"]:
		var previous := ActionValidators.task_replay(data, req, state)
		if not previous.is_empty():
			return Msg.legacy(previous["error"]) if previous.get("error") is String else previous.get("error", Msg.ok())
	if req.action_code in ARMY_TASK_CODES:
		var previous := ActionValidators.army_task_replay(data, req, state)
		if not previous.is_empty():
			return Msg.legacy(previous["error"]) if previous.get("error") is String else previous.get("error", Msg.ok())
		var kind := str(req.params.get("kind", ""))
		if req.action_code == "ARMY_TASK" and kind in UNBUILT_TASKS:
			return Msg.make("order.refused.not_built", {"action": DataRepository.label_of_code(data.task_kinds, kind)})
	if req.action_code == "BATTLE_ORDER":
		var previous := ActionValidators.battle_replay(data, req, state)
		if not previous.is_empty():
			return Msg.legacy(previous["error"]) if previous.get("error") is String else previous.get("error", Msg.ok())
	if req.action_code == "ARMY_RECRUIT":
		if req.target != "":
			return Msg.make("order.refused.recruit_has_no_target")
		var previous := RecruitmentSystem.replay(state, req.params)
		if not previous.is_empty():
			return Msg.legacy(previous["error"]) if previous.get("error") is String else previous.get("error", Msg.ok())
	var row: Dictionary = data.actions[req.action_code]
	var regiment := str(req.params.get("regiment", ""))
	if bool(state.regiments.get(regiment, {}).get("captured", false)):
		return Msg.make("order.refused.regiment_surrendered")
	var not_his := HouseLevies.order_refusal(data, state, req)
	if not Msg.is_ok(not_his):
		return not_his
	if state.cooldowns.get(req.action_code, 0) > state.tick:
		return Msg.make("order.refused.cooldown", {"action": DataRepository.authored(row, "label"), "tick": int(state.cooldowns[req.action_code])})
	# The cost row's gold counts too (the clerks' fees, the factor's fee...),
	# so an order never leaves the chest below zero.
	var needs := gold_cost(row) + OrderCosts.gold_of(data, req.action_code)
	if req.action_code == "BATTLE_ORDER" and req.params.get("kind", "") == "surrender":
		needs = 0
	if needs > 0 and BattleOrders.available_gold(state) < needs:
		return Msg.make("order.refused.no_gold", {"action": DataRepository.authored(row, "label"), "gold": int(needs)})
	# A pool the cost row draws on cannot be spent below empty (the levy's
	# baggage train): EventEffects adds the row straight into metrics, so
	# the refusal has to happen here.
	for pool: String in ["strategic", "civil"]:
		var metric := pool_metric(pool)
		var pool_needs := OrderCosts.metric_cost_of(data, req.action_code, metric)
		var stock := float(state.metrics.get(metric, 0.0))
		if pool_needs > stock:
			return Msg.make("order.refused.no_goods", {"action": DataRepository.authored(row, "label"), "need": int(pool_needs),
				"pool": pool, "have": int(stock)})
	if row.get("target_type", "none") == "character" and not state.characters.has(req.target):
		return Msg.make("order.refused.no_target_character", {"action": DataRepository.authored(row, "label")})
	match req.action_code:
		"KING_MOVE":
			return ActionValidators.validate_king_move(data, req)
		"KING_FOLLOW":
			return ActionValidators.validate_king_follow(data, req, state)
		"KING_SAFE_DEPARTURE":
			return ActionValidators.validate_king_safe_departure(data, req, state)
		"ARMY_RECRUIT":
			if req.target != "":
				return Msg.make("order.refused.recruit_has_no_target")
			var offer := RecruitmentSystem.quote(data, state, req.params)
			if BattleOrders.available_gold(state) < int(offer.get("gold", 0)):
				return Msg.make("order.refused.recruit_reserved_rewards")
			return offer.get("error", Msg.ok())
		"BUILD_ECONOMIC":
			if not req.params.get("project", "") in ["granary", "road"]:
				return Msg.make("order.refused.bad_project")
		"CHARACTER_REWARD":
			if not req.params.get("mode", "gold") in ["gold"]:
				return Msg.make("order.refused.bad_reward_mode")
		"MANOR_BUY", "MANOR_SELL", "MANOR_BUILD", "MANOR_SEIZE", "MANOR_FOCUS", "MANOR_DEMOLISH", "MANOR_RUSH", "WORKSHOP_RATE":
			return ActionValidators.validate_manor(data, req, state, needs)
		"ARMY_MARCH", "ARMY_GARRISON", "ARMY_SEAT":
			return ActionValidators.validate_army(data, req, state)
		"BATTLE_ORDER":
			return ActionValidators.validate_battle_order(data, req, state)
		"BATTLE_TASK", "BATTLE_TASK_CANCEL":
			return ActionValidators.validate_task(data, req, state, task_target_observed)
		"ARMY_TASK", "ARMY_TASK_CANCEL":
			return ActionValidators.validate_army_task(data, req, state)
		"BATTLE_FORMATION":
			return ActionValidators.validate_formation(data, req, state)
		"ARMY_STANCE":
			return ActionValidators.validate_stance(data, req, state)
		"SUPPLY_POINT_SET", "SUPPLY_POINT_CLEAR", "SUPPLY_CARRY_SET":
			return ActionValidators.validate_supply(data, req, state)
		"LAW_SET":
			return ActionValidators.validate_law(data, req, state)
		"GOVERNOR_SET":
			var flow := String(req.params.get("flow", ""))
			if not data.ledger_governance.has(flow):
				return Msg.make("order.refused.no_flow", {"flow": flow})
			var who := String(req.params.get("character", ""))
			if not who in state.council.values() or not state.characters.has(who):
				return Msg.make("order.refused.governor_not_councillor", {"flow": flow})
			if who == Governance.governor_of(data, state, flow):
				return Msg.make("order.refused.already_governs", {"flow": flow})
		"LEDGER_AUDIT":
			var flow := String(req.params.get("flow", ""))
			if not data.ledger_governance.has(flow):
				return Msg.make("order.refused.no_flow", {"flow": flow})
			# The building works keep no books: nothing to audit until their
			# master has a skim to hide.
			if not Governance.keeps_books(data, flow):
				return Msg.make("order.refused.audit_no_books", {"flow": flow})
			if Governance.governor_of(data, state, flow) == "":
				return Msg.make("order.refused.audit_no_governor", {"flow": flow})
		"TRADE_ROUTE_SET":
			var k := str(req.params.get("kingdom", ""))
			# A missing or unknown kingdom is refused on its own: the "no
			# trade route to %s" wording below is for a REAL kingdom the
			# realm merely has no route to, and reads oddly ("to " with
			# nothing after it) for an empty or made-up code.
			if k == "" or not data.kingdoms.has(k):
				return Msg.make("order.refused.no_kingdom") if k == "" else Msg.make("order.refused.unknown_kingdom", {"kingdom": k})
			var route := {}
			for r: Dictionary in MarketSystem.routes(data, state):
				if String(r["kingdom"]) == k:
					route = r
			if route.is_empty():
				return Msg.make("order.refused.no_trade_route", {"kingdom": k})
			# open must be exactly 0/1 or "0"/"1": a stray value must
			# never fall through int()'s own leniency (int("abc") is 0,
			# which would silently CLOSE the route).
			var open_raw: Variant = req.params.get("open")
			var open := -1
			if (open_raw is int or open_raw is float) and int(open_raw) in [0, 1]:
				open = int(open_raw)
			elif open_raw is String and String(open_raw) in ["0", "1"]:
				open = int(String(open_raw))
			if open == -1:
				return Msg.make("order.refused.bad_open")
			if bool(route["open"]) == (open == 1):
				return Msg.make("order.refused.trade_already_open", {"kingdom": k}) if open == 1 \
					else Msg.make("order.refused.trade_already_closed", {"kingdom": k})
		"DUES_PRESS", "DUES_FORGIVE":
			var family := HouseContract.find(data, state, str(req.params.get("house", "")))
			if family == "":
				return Msg.make("order.refused.no_such_house", {"house": str(req.params.get("house", ""))})
			var h: Dictionary = state.houses.get(family, {})
			if int(h.get("unpaid", 0)) <= 0:
				return Msg.make("order.refused.nothing_owed", {"house": family})
			if req.action_code == "DUES_PRESS" and int(h.get("purse", 0)) <= 0:
				return Msg.make("order.refused.house_purse_empty", {"house": family})
		"HOUSE_SUMMON":
			var family := HouseContract.find(data, state, str(req.params.get("house", "")))
			if family == "":
				return Msg.make("order.refused.no_such_house", {"house": str(req.params.get("house", ""))})
			var wanted: Variant = req.params.get("regiments", [])
			if not wanted is Array:
				return Msg.make("order.refused.not_house_regiment", {"regiment": str(wanted), "house": family})
			var own := HouseLevies.regiments_of(data, state, family)
			for code: Variant in wanted:
				if not str(code) in own or HouseLevies.is_kings(data, state, str(code)):
					return Msg.make("order.refused.not_house_regiment", {"regiment": str(code), "house": family})
			var soon := HouseSummons.refusal(data, state, family, wanted)
			if not Msg.is_ok(soon):
				return soon
			var fee := needs + float(CourierSystem.fee_gold(data, CourierSystem.ORDINARY))
			if BattleOrders.available_gold(state) < fee:
				return Msg.make("order.refused.no_gold", {"action": DataRepository.authored(row, "label"), "gold": int(fee)})
		"HOUSE_COUNTER":
			var family := HouseContract.find(data, state, str(req.params.get("house", "")))
			if family == "":
				return Msg.make("order.refused.no_such_house", {"house": str(req.params.get("house", ""))})
			var shut := HouseSummons.counter_refusal(data, state, family)
			if not Msg.is_ok(shut):
				return shut
			match str(req.params.get("offer", "")):
				"gold":
					var gold: Variant = req.params.get("gold", 0)
					if not (gold is int or gold is float) or int(gold) <= 0:
						return Msg.make("order.refused.counter_bad_offer", {"house": family})
					if BattleOrders.available_gold(state) < needs + int(gold):
						return Msg.make("order.refused.no_gold", {"action": DataRepository.authored(row, "label"), "gold": int(needs) + int(gold)})
				"manor":
					var cell := int(req.params.get("manor", -1)) if (req.params.get("manor") is int or req.params.get("manor") is float) else -1
					if not MapManors.is_manor(data, cell) or not MapManors.is_crowns(data, state, cell):
						return Msg.make("order.refused.counter_bad_offer", {"house": family})
					if CrownLoans.pledged(state, {"kind": "manor", "cell": cell}):
						return Msg.make("order.refused.security_pledged")
				"forgive":
					if int((state.houses.get(family, {}) as Dictionary).get("unpaid", 0)) <= 0:
						return Msg.make("order.refused.nothing_owed", {"house": family})
				_:
					return Msg.make("order.refused.counter_bad_offer", {"house": family})
		FactionOrders.NEGOTIATE:
			return FactionOrders.negotiate_refusal(data, state, req.params)
		FactionOrders.SPLIT:
			var not_his_to_buy := FactionOrders.split_refusal(data, state, req.params)
			if not Msg.is_ok(not_his_to_buy):
				return not_his_to_buy
			var price := needs + FactionOrders.price_of(data, state,
				FactionOrders.find(data, state, str(req.params["faction"])), str(req.params["character"]))
			if BattleOrders.available_gold(state) < price:
				return Msg.make("order.refused.no_gold", {"action": DataRepository.authored(row, "label"), "gold": int(price)})
		CouncilSeats.RECRUIT:
			var not_to_be_had := CouncilSeats.refusal(data, state, req.params)
			if not Msg.is_ok(not_to_be_had):
				return not_to_be_had
			var asked := needs + CouncilSeats.price_of(data, req.params)
			if BattleOrders.available_gold(state) < asked:
				return Msg.make("order.refused.no_gold", {"action": DataRepository.authored(row, "label"), "gold": int(asked)})
		"REALM_GIFT":
			return ForeignCourts.gift_refusal(data, state, str(req.params.get("kingdom", "")), req.params.get("gold"))
		"TRIBUTE_SET":
			return ForeignCourts.tribute_refusal(data, state, str(req.params.get("kingdom", "")),
				req.params.get("gold"), req.params.get("months"))
		"LOAN_BORROW":
			var named := str(req.params.get("lender", ""))
			var lender := CrownLoans.find_lender(data, state, named)
			return CrownLoans.refusal(data, state, lender if lender != "" else named,
				req.params.get("gold"), req.params.get("security"))
		"LOAN_REPAY":
			return CrownLoans.repay_refusal(data, state, req.params.get("loan"))
		"AID_ASK":
			return HouseContract.aid_refusal(data, state, str(req.params.get("occasion", "")))
		"HOUSE_SEND_HOME":
			var family := HouseContract.find(data, state, str(req.params.get("house", "")))
			if family == "":
				return Msg.make("order.refused.no_such_house", {"house": str(req.params.get("house", ""))})
			var named: Variant = req.params.get("regiments", [])
			if not named is Array:
				return Msg.make("order.refused.not_serving", {"regiment": str(named), "house": family})
			var serving := HouseLevies.serving(data, state, family)
			if serving.is_empty():
				return Msg.make("order.refused.none_serving", {"house": family})
			for code: Variant in (named as Array if not (named as Array).is_empty() else serving):
				if not str(code) in serving:
					return Msg.make("order.refused.not_serving", {"regiment": str(code), "house": family})
				if HouseLevies.engaged(data, state, str(code)):
					return Msg.make("order.refused.regiment_engaged", {"regiment": str(code)})
		"GOODS_BUY", "GOODS_SELL":
			var pool := String(req.params.get("pool", ""))
			if not pool in ["strategic", "civil"]:
				return Msg.make("order.refused.bad_pool")
			var gold := int(req.params.get("gold", 0))
			if gold <= 0:
				return Msg.make("order.refused.bad_gold_amount")
			# At a market: only one the realm holds now.
			if req.params.has("market") and not MarketSystem.is_realm_market(data, state, req.params["market"]):
				return Msg.make("order.refused.no_realm_market", {"market_id": MarketSystem.market_key(req.params["market"])})
			if req.action_code == "GOODS_BUY":
				var price := ActionValidators.goods_trade_gold(data, req, state)
				if BattleOrders.available_gold(state) < price + needs:
					# A market's price is its own basket, not the factor's flat
					# rate: the refusal must not name a cut the market never
					# takes.
					if req.params.has("market"):
						return Msg.make("order.refused.goods_no_gold_market", {"gold": gold, "pool": pool,
							"market": MarketSystem.market_key(req.params["market"]), "price": price})
					return Msg.make("order.refused.goods_no_gold", {"gold": gold, "pool": pool, "price": price})
			else:
				var have := int(state.metrics.get(pool_metric(pool), 0.0))
				if have < gold:
					return Msg.make("order.refused.goods_stock_low", {"pool": pool, "have": have})
		"SPY_SEND":
			var to := Vector2(float(req.params.get("x", -1.0)), float(req.params.get("y", -1.0)))
			var w := float(data.map_info.get("width", "0"))
			var h := float(data.map_info.get("height", "0"))
			if to.x < 0.0 or to.y < 0.0 or (w > 0.0 and to.x > w) or (h > 0.0 and to.y > h):
				return Msg.make("order.refused.off_map")
			if data.bal("spy_refuse_controlled") > 0.0 and SpySystem.is_controlled(data, state, to):
				return Msg.make("order.refused.spy_own_lands")
			if BattleOrders.available_gold(state) < needs + float(CourierSystem.fee_gold(data, CourierSystem.SPY)):
				return Msg.make("order.refused.spy_no_fee")
			# A spy out past the fuse is lost with his fee:
			# refuse the ride he could never finish.
			var days := CourierSystem.spy_eta_days(data, state, to)
			if days > int(data.bal("courier_max_days")):
				return Msg.make("order.refused.spy_too_far", {"max_days": int(data.bal("courier_max_days")), "days": days})
	return Msg.ok()

## ARMY_MARCH / ARMY_GARRISON. Both name a regiment of
## the player's own realm; a march also names where, and that place has to be
## ground the regiment can stand on — land for a column, the sea for a fleet.
## A banner with nobody under arms is refused outright rather than left
## crawling toward a place it can never reach, because day_step_m is 0 for it
## and march_day would carry the order forever.
## An army order's PLACE alone — whose regiment, whether it can march, where
## to — never the purse: a war-room draft costs nothing until it is sealed,
## so a pencil is refused only for a
## place no seal could ever send it to.
func validate_place(req: ActionRequest, state: GameState) -> Dictionary:
	var not_his := HouseLevies.order_refusal(data, state, req)
	if not Msg.is_ok(not_his):
		return not_his
	return ActionValidators.validate_army(data, req, state, false)

const ARMY_TASK_CODES := ["ARMY_TASK", "ARMY_TASK_CANCEL"]



## An ARMY_MARCH's waypoints in pack px, in order: params.waypoints as
## [[x, y], …] (or Vector2s); [] for none.
static func waypoints_of(req: ActionRequest) -> Array:
	var out: Array = []
	for w: Variant in req.params.get("waypoints", []):
		if w is Vector2:
			out.append(w)
		elif w is Array and (w as Array).size() >= 2:
			out.append(Vector2(float(w[0]), float(w[1])))
	return out

## The metric that holds a pool: strategic -> strategic, civil -> grain
## (the civil pool's key).
static func pool_metric(pool: String) -> String:
	return "strategic" if pool == "strategic" else "grain"

## Fee and negotiated transfers commit together; paid retries return before all action side effects.
func _prisoner_action(req: ActionRequest, state: GameState, commit: bool) -> OrderOutcome:
	var command := req.action_code.trim_prefix("PRISONER_").to_lower()
	var id: Variant = req.params.get("id" if command == "propose" else "proposal_id")
	if not data.actions.has(req.action_code) or req.target != "" or not id is String or String(id).is_empty():
		return OrderOutcome.refused(req.action_code, Msg.make("order.refused.prisoner_needs_id"))
	var player := data.resolve_realm("player_realm")
	if command == "propose":
		if not req.params.get("parties") is Dictionary or req.params.parties.get("proposer") != player:
			return OrderOutcome.refused(req.action_code, Msg.make("order.refused.prisoner_not_proposer"))
	else:
		if not state.prisoner_proposals.has(id) or not player in state.prisoner_proposals[id].frozen.required_parties:
			return OrderOutcome.refused(req.action_code, Msg.make("order.refused.prisoner_not_party"))
		if command == "respond" and not req.params.get("accepted") is bool:
			return OrderOutcome.refused(req.action_code, Msg.make("order.refused.prisoner_needs_acceptance"))
	var previous: Dictionary = state.prisoner_proposals.get(id, {}).get("action_outcomes", {}).get(command, {})
	if not previous.is_empty():
		if previous.request != req.to_dict():
			return OrderOutcome.refused(req.action_code, Msg.make("order.refused.prisoner_request_reused"))
		return OrderOutcome.of_row(previous.outcome)
	var fee := int(OrderCosts.gold_of(data, req.action_code))
	if BattleOrders.available_gold(state) < fee:
		return OrderOutcome.refused(req.action_code, Msg.make("order.refused.prisoner_no_fee"))
	var tx := StateTx.begin(state)
	var candidate := tx.work
	var reason := String(data.order_costs[req.action_code].cost).split(":", true, 2)[2]
	var paid := WorldLedger.apply(data, candidate, "metrics.treasury", -fee, reason, req.action_code)
	if not paid.moved() or paid.delta != -fee:
		return OrderOutcome.refused(req.action_code, Msg.make("order.refused.prisoner_fee_failed"))
	var result: Dictionary
	match command:
		"propose": result = PrisonerCommunications.propose(data, candidate, req.params)
		"respond": result = PrisonerDisposition.respond(data, candidate, id, player, req.params.accepted)
		"settle": result = PrisonerCommunications.fulfill(data, candidate, id)
	if result.has("error"):
		return OrderOutcome.refused(req.action_code, result.error if Msg.is_message(result.error) else Msg.legacy(String(result.error)))
	if command == "respond" and candidate.prisoner_proposals[id].has("communications"):
		var communication: Dictionary = candidate.prisoner_proposals[id].communications
		if communication.visible_status in ["proposed", "accepted"] and result.status in ["proposed", "accepted", "rejected"]:
			communication.visible_status = result.status
		result.status = PrisonerCommunications.projection(candidate, id).status
	var row: Dictionary = data.actions[req.action_code]
	var outcome := OrderOutcome.new(req.action_code, DataRepository.authored(row, "label"), req.target, req.params.duplicate(true))
	outcome.effects.append(paid.in_order())
	outcome.effects.append_array(OrderOutcome.effects_of(result.get("effects", [])))
	outcome.prisoner_result = result
	outcome = outcome.in_whole_numbers()
	if not candidate.prisoner_proposals[id].has("action_outcomes"):
		candidate.prisoner_proposals[id]["action_outcomes"] = {}
	candidate.prisoner_proposals[id].action_outcomes[command] = {"request": req.to_dict().duplicate(true), "outcome": outcome.to_dict()}
	if not commit:
		return outcome
	tx.commit(["prisoner_batches", "prisoner_events", "prisoner_proposals", "unit_prize_gold",
		"military_cohorts", "military_rosters", "military_events", "metrics", "world", "world_log", "relationships",
		"couriers", "next_courier_id"])
	for person: String in state.characters:
		(state.characters[person] as Character).opinion = (candidate.characters[person] as Character).opinion
		(state.characters[person] as Character).opinion_log = (candidate.characters[person] as Character).opinion_log
	if not state.event_state.has("last_action_tick"):
		state.event_state["last_action_tick"] = {}
	state.event_state.last_action_tick[req.action_code] = state.tick
	state.recent_outcomes.append(outcome)
	return outcome

func execute(req: ActionRequest, state: GameState) -> OrderOutcome:
	if req.action_code in ["PRISONER_PROPOSE", "PRISONER_RESPOND", "PRISONER_SETTLE"]:
		return _prisoner_action(req, state, true)
	if req.action_code in ["BATTLE_TASK", "BATTLE_TASK_CANCEL"]:
		var replay := ActionValidators.task_replay(data, req, state)
		if replay.has("error"):
			return OrderOutcome.refused(req.action_code, replay["error"])
		if not replay.is_empty():
			return OrderOutcome.of_row(replay["outcome"])
	if req.action_code in ARMY_TASK_CODES:
		var replay := ActionValidators.army_task_replay(data, req, state)
		if replay.has("error"):
			return OrderOutcome.refused(req.action_code, replay["error"])
		if not replay.is_empty():
			return OrderOutcome.of_row(replay["outcome"])
	if req.action_code == "BATTLE_ORDER":
		var replay := ActionValidators.battle_replay(data, req, state)
		if replay.has("error"):
			return OrderOutcome.refused(req.action_code, replay["error"])
		if not replay.is_empty():
			return OrderOutcome.of_row(replay["outcome"])
	# A paid retry must not replay opinion drift, promises, history or fallback fees.
	if req.action_code == "ARMY_RECRUIT" and req.target == "":
		var previous := RecruitmentSystem.replay(state, req.params)
		if previous.has("error"):
			return OrderOutcome.refused(req.action_code, Msg.legacy(previous["error"]) if previous["error"] is String else previous["error"])
		if not previous.is_empty():
			var id := String(req.params["request_id"])
			return OrderOutcome.of_row(state.recruitment_projects[id].get("action_outcome",
				{"action_code": req.action_code, "effects": previous.get("effects", [])}))
	var err := validate(req, state)
	if (req.action_code in ["ARMY_RECRUIT", "BATTLE_ORDER", "BATTLE_TASK", "BATTLE_TASK_CANCEL"] \
			or req.action_code in ARMY_TASK_CODES) and not Msg.is_ok(err):
		return OrderOutcome.refused(req.action_code, err)
	assert(Msg.is_ok(err), "execute called with invalid request: " + str(err))
	var row: Dictionary = data.actions[req.action_code]
	# Opinions before, so a direct loss (a punishment) counts as this order's
	# cost without changing the effects shape (OrderCosts).
	var before := OrderCosts.snapshot_opinions(state)
	var effects: Array[Effect] = []
	var named: Variant = DataRepository.authored(row, "label")   # the order's name, a message
	var cost := gold_cost(row)
	if cost > 0.0:
		_apply(state, effects, "treasury", -cost, Msg.make("outcome.paid_for", {"action_label": named}))
	# what the opinion drift reads: the request's params, a law's with its
	# direction (LAW_SET's signature variants, data/realm/action_signatures.csv)
	var sig_params := req.params
	var decreed := {}   # LAW_SET's own such params, where the order sends a decree
	match req.action_code:
		"KING_MOVE":
			var route: Array = req.params.get("route_m", []).duplicate()
			var destination := Vector2i(int(req.params["x_m"]), int(req.params["y_m"]))
			if route.is_empty() or route.back() != destination:
				route.append(destination)
			KingSystem.set_route(data, state, route, Msg.make("outcome.king.movement_order"))
			effects.append(Effect.Note.new("army", Msg.make("outcome.king.journey")))
		"KING_FOLLOW":
			var follow_result := KingSystem.follow(data, state, String(req.params["regiment"]))
			if follow_result.get("status") != "ok":
				return OrderOutcome.refused(req.action_code, follow_result.get("error", Msg.make("outcome.king.cannot_follow")))
			effects.append(Effect.Note.new("army", Msg.make("outcome.king.rides_to_join", {"regiment": String(req.params["regiment"])})))
		"KING_SAFE_DEPARTURE":
			var departure_result := KingSystem.safe_departure(data, state, int(req.params["battle_id"]))
			if departure_result.get("status") != "ok":
				return OrderOutcome.refused(req.action_code, departure_result.get("error", Msg.make("outcome.king.cannot_leave")))
			effects.append(Effect.Note.new("army", Msg.make("outcome.king.withdraws")))
		"ARMY_RECRUIT":
			var paid := RecruitmentSystem.recruit(data, state, req.params)
			if paid.has("error"):
				return OrderOutcome.refused(req.action_code, paid["error"])
			effects.append_array(OrderOutcome.effects_of(paid["effects"]))
		"LEVY_RAISE":
			_apply(state, effects, "army_quality", data.bal("levy_army_gain"), Msg.make("outcome.levy.drilled"))
			_apply(state, effects, "unrest", data.bal("levy_unrest"), Msg.make("outcome.levy.resented"))
		"BUILD_ECONOMIC":
			if req.params["project"] == "granary":
				_apply(state, effects, "grain", data.bal("granary_civil_gain"), Msg.make("outcome.build.granary"))
			else:
				_apply(state, effects, "road_income_bonus", data.bal("road_income_gain"), Msg.make("outcome.build.road"))
		"SPY_MISSION":
			_apply(state, effects, "legitimacy", data.bal("spy_legitimacy_gain"), Msg.make("outcome.spy.rumours_answered"))
		"COUNCIL_CONSULT":
			pass  # outcome record only; the Voicer renders the consult
		"CHARACTER_REWARD":
			var c: Character = state.characters[req.target]
			var gain := int(data.bal("reward_opinion"))
			if "vain" in c.traits:
				gain += int(data.bal("reward_opinion_vain_bonus"))
			c.change_opinion(gain, Msg.make("opinion.reason.rewarded"), state.tick)
		"CHARACTER_PUNISH":
			state.characters[req.target].change_opinion(
				int(data.bal("punish_opinion")), Msg.make("opinion.reason.reprimanded"), state.tick)
		"CHARACTER_CONFIDE":
			state.characters[req.target].change_opinion(
				int(data.bal("confide_opinion")), Msg.make("opinion.reason.confided"), state.tick)
		"MANOR_BUY":
			var cell := ActionValidators.manor_of(data, req)
			var label := MapManors.label_of(data, cell)
			var seller := MapManors.owner_of(data, state, cell)
			var price := MapManors.price_of(data, state, cell)
			var how := MapManors.purchase_kind(data, state, cell)
			if String(how["kind"]) == "foreign":
				# Across the border: the crown's treasury pays,
				# the manor joins the richest province of the realm it touches, and
				# that province's house holds it.
				var into := String(how["province"])
				var into_label := String((data.provinces.get(into, {}) as Dictionary).get("label", into))
				_apply(state, effects, "treasury", -price, Msg.make("outcome.manor.bought_abroad", {"manor": cell, "family": seller}))
				MapManors.annex(data, state, cell, into, Msg.make("manor.reason.bought_abroad", {"gold": int(price)}))
				var holder := MapManors.default_owner(data, state, cell)
				MapManors.set_owner(data, state, cell, holder,
					Msg.make("manor.reason.bought_joined", {"family": seller, "gold": int(price), "province": into}))
				effects.append(Change.OfMetric.new("manor", 1.0, Msg.make("outcome.manor.joins_crown", {"manor": cell, "province": into, "family": seller}) if holder == MapManors.crown(state)
						else Msg.make("outcome.manor.joins_house", {"manor": cell, "province": into, "house": holder, "family": seller})))
			else:
				_apply(state, effects, "lord_gold", -price, Msg.make("outcome.manor.bought", {"manor": cell, "family": seller}))
				HouseContract.pay_in(data, state, seller, int(price))
				MapManors.set_owner(data, state, cell, MapManors.crown(state),
					Msg.make("manor.reason.bought", {"family": seller, "gold": int(price)}))
				effects.append(Change.OfMetric.new("manor", 1.0, Msg.make("outcome.manor.crowns", {"manor": cell, "family": seller})))
			# A house paid well thinks better of the crown, and its councillor
			# is the richer for it.
			for c: Character in _house_members(state, seller):
				c.change_opinion(int(data.bal("manor_trade_goodwill")),
					Msg.make("opinion.reason.manor_bought", {"manor": cell}), state.tick)
				if state.council.values().has(c.id):
					c.change_attribute("wealth", int(data.bal("manor_trade_wealth")),
						Msg.make("attribute.reason.manor_sold", {"manor": cell}), state.tick)
		"MANOR_SELL":
			var cell := ActionValidators.manor_of(data, req)
			var label := MapManors.label_of(data, cell)
			var buyer := MapManors.default_owner(data, state, cell)
			var price := MapManors.sell_price_of(data, state, cell)
			_apply(state, effects, "lord_gold", price, Msg.make("outcome.manor.sold", {"manor": cell, "family": buyer}))
			HouseContract.pay_out(data, state, buyer, int(price))
			MapManors.set_owner(data, state, cell, buyer, Msg.make("manor.reason.sold", {"family": buyer, "gold": int(price)}))
			effects.append(Change.OfMetric.new("manor", -1.0, Msg.make("outcome.manor.passed", {"manor": cell, "family": buyer})))
		"MANOR_BUILD":
			var cell := ActionValidators.manor_of(data, req)
			var building := String(req.params["building"])
			var row_b: Dictionary = data.manor_buildings[building]
			var label := MapManors.label_of(data, cell)
			_apply(state, effects, "lord_civil", -float(int(float(row_b.get("civil_cost", 0)))),
				Msg.make("outcome.manor.build_paid", {"building": building, "manor": cell}))
			ManorBuildings.start_work(data, state, cell, building, Msg.make("manor.reason.begun"))
			effects.append(Effect.Note.new("manor", Msg.make("outcome.manor.build_begun", {"building": building, "manor": cell,
					"days": int(float(row_b.get("build_days", 0)))})))
		"MANOR_RUSH":
			var cell := ActionValidators.manor_of(data, req)
			var building := String(req.params["building"])
			var days := int(req.params["days"])
			var label := MapManors.label_of(data, cell)
			var cut := ManorBuildings.rush_work(data, state, cell, building, days, Msg.make("manor.reason.hurried"))
			_apply(state, effects, "lord_gold", -float(cut * int(data.bal("build_rush_gold_per_day"))),
				Msg.make("outcome.manor.rush_paid", {"building": building, "manor": cell, "days": cut}))
			effects.append(Effect.Note.new("manor", Msg.make("outcome.manor.rushed", {"building": building, "manor": cell, "days": cut})))
		"MANOR_DEMOLISH":
			var cell := ActionValidators.manor_of(data, req)
			var building := String(req.params["building"])
			var row_d: Dictionary = data.manor_buildings[building]
			var label := MapManors.label_of(data, cell)
			var stood := ManorBuildings.has_building(state, cell, building)
			var refund := ManorBuildings.demolish(data, state, cell, building,
				Msg.make("manor.reason.pulled_down") if stood else Msg.make("manor.reason.work_stopped"))
			# A build is bought with civil goods: what comes back is goods.
			_apply(state, effects, "lord_civil", maxf(refund, 0.0),
				Msg.make("outcome.manor.refund", {"building": building, "manor": cell}))
			effects.append(Effect.Note.new("manor", Msg.make("outcome.manor.pulled_down", {"building": building, "manor": cell}) if stood
					else Msg.make("outcome.manor.left_unbuilt", {"building": building, "manor": cell})))
		"MANOR_FOCUS":
			var cell := ActionValidators.manor_of(data, req)
			var focus := String(req.params["focus"])
			var row_f: Dictionary = data.manor_focus[focus]
			_apply(state, effects, "lord_gold", -float(row_f["switch_cost_gold"]),
				Msg.make("outcome.manor.focus_paid", {"manor": cell, "focus": focus}))
			ManorFocus.set_focus(data, state, cell, focus, Msg.make("manor.reason.focus_turned", {"focus_from": ManorFocus.focus_of(data, state, cell), "focus": focus}))
			effects.append(Effect.Note.new("manor", Msg.make("outcome.manor.focus_turns", {"manor": cell, "focus": focus, "ticks": int(float(row_f["transition_ticks"]))})))
		"WORKSHOP_RATE":
			var cell := ActionValidators.manor_of(data, req)
			var rate := int(req.params["rate"])
			WorkshopSystem.set_rate(state, cell, rate)
			effects.append(Effect.Note.new("manor", Msg.make("outcome.workshop.rate", {"manor": cell,
				"rate_word": WorkshopSystem.rate_word(data, rate)})))
		"MANOR_SEIZE":
			# The skeleton (MANOR_SYSTEM.md §5): the outcome is automatic success
			# until the military system can roll defence against the host.
			var cell := ActionValidators.manor_of(data, req)
			var label := MapManors.label_of(data, cell)
			var victim := MapManors.owner_of(data, state, cell)
			MapManors.set_owner(data, state, cell, MapManors.crown(state),
				Msg.make("manor.reason.seized", {"family": victim}))
			_apply(state, effects, "legitimacy", -data.bal("manor_seize_legitimacy"),
				Msg.make("outcome.manor.seized_paid", {"manor": cell}))
			_apply(state, effects, "unrest", data.bal("manor_seize_unrest"),
				Msg.make("outcome.manor.seizure", {"manor": cell}))
			for c: Character in _house_members(state, victim):
				c.change_opinion(-int(data.bal("manor_seize_outrage")),
					Msg.make("opinion.reason.manor_seized", {"manor": cell}), state.tick)
			effects.append(Change.OfMetric.new("manor", 1.0, Msg.make("outcome.manor.seized", {"manor": cell, "family": victim})))
		"ARMY_MARCH":
			var code := String(req.params["regiment"])
			var reg := Units.row(data, code, state)
			if state.war_drafts.erase(code):
				effects.append(Effect.Note.new("war_draft", Msg.make("outcome.army.draft_set_aside", {"regiment": code})))
			var foe := String(req.params.get("foe", ""))
			var dest := Vector2(float(req.params["x"]), float(req.params["y"])) if foe == "" \
				else ArmyRoute.metres_to_pack(data, Units.at_m(data, state, foe))
			var wps := waypoints_of(req)
			if CourierSystem.carries_orders(reg):
				var m := ArmyRoute.pack_to_metres(data, dest)
				var order := {"action_code": "ARMY_MARCH", "dest_x_m": m.x, "dest_y_m": m.y}
				if foe != "":
					order["foe"] = foe
				if not wps.is_empty():
					var wm: Array = []
					for wp: Vector2 in wps:
						wm.append(ArmyRoute.pack_to_metres(data, wp))
					order["waypoints_m"] = MarchRoute.to_pairs(wm)
				_send_courier(state, effects, code, order, Msg.make("outcome.carry.march"))
			else:
				ArmyRoute.set_march(data, state, code, dest, wps)
				var days := ArmyRoute.days_out(data, state, code)
				effects.append(Effect.Note.new("army", Msg.make("outcome.army.takes_the_road", {"regiment": code, "n": days})))
		"ARMY_GARRISON":
			var code := String(req.params["regiment"])
			var reg := Units.row(data, code, state)
			if state.war_drafts.erase(code):
				effects.append(Effect.Note.new("war_draft", Msg.make("outcome.army.draft_set_aside", {"regiment": code})))
			if CourierSystem.carries_orders(reg):
				_send_courier(state, effects, code, {"action_code": "ARMY_GARRISON"}, Msg.make("outcome.carry.stand"))
			else:
				var was := ArmyRoute.order_of(data, state, code)
				ArmyRoute.set_garrison(data, state, code)
				effects.append(Effect.Note.new("army", Msg.make("outcome.army.halts", {"regiment": code}) if was == ArmySystem.ORDER_MARCH
						else Msg.make("outcome.army.stands", {"regiment": code})))
		"BATTLE_ORDER":
			var warrant := ActionValidators.battle_warrant(data, req, state)
			var issued := BattleOrders.issue(data, state, warrant)
			assert(issued["status"] == "pending")
			var c := _send_courier(state, effects, String(req.params["regiment"]),
				{"action_code": "BATTLE_ORDER", "battle_order_id": String(warrant["id"])},
				Msg.make("outcome.carry.warrant", {"kind": BattleOrders.word(data, String(req.params["kind"]))}))
			if bool(c.get("local_delivered", false)):
				effects.append_array(OrderOutcome.effects_of(state.battle_orders[String(warrant["id"])].get("result", {}).get("effects", [])))
		"BATTLE_TASK", "BATTLE_TASK_CANCEL":
			var warrant := ActionValidators.task_warrant(data, req)
			var issued := BattleTaskSystem.issue_task(data, state, warrant)
			assert(issued["status"] == "pending")
			_send_courier(state, effects, String(req.params["regiment"]),
				{"action_code": "BATTLE_TASK", "unit_task_id": String(warrant["id"])},
				Msg.make("outcome.carry.task_cancel") if req.action_code == "BATTLE_TASK_CANCEL" else \
				Msg.make("outcome.carry.task", {"task": BattleOrders.word(data, String(req.params["task"]))}))
		"ARMY_TASK", "ARMY_TASK_CANCEL":
			var rid := String(req.params["request_id"])
			var issued: Dictionary
			if req.action_code == "ARMY_TASK":
				var raw: Dictionary = req.params.duplicate(true)
				raw["id"] = String(raw.get("task_id", ""))
				issued = ArmyTasks.issue(data, state, raw, rid)
			else:
				issued = ArmyTasks.cancel(data, state, String(req.params["task_id"]), rid)
			assert(issued["ok"])
			ArmyTasks.request_of(state, rid)["params"] = req.params.duplicate(true)
			var task := ArmyTasks.task_of(state, String(issued["id"]))
			var what := Msg.make("outcome.carry.area_recall") if req.action_code == "ARMY_TASK_CANCEL" \
				else Msg.make("outcome.carry.area_task", {"kind": ArmyTasks.kind_label(data, task)})
			for code: String in issued["units"]:
				_send_courier(state, effects, code, {"action_code": "ARMY_TASK",
					"army_task_id": String(issued["id"]), "revision": int(issued["revision"])}, what)
		"ARMY_STANCE":
			var code := String(req.params["regiment"])
			var stance := String(req.params["stance"])
			var order := {"action_code": "ARMY_STANCE", "stance": stance}
			var what := Msg.make("outcome.carry.stance", {"stance_label": BattleSystem.stance_label(data, stance)})
			if req.params.has("facing"):   # a front's post
				order["facing"] = int(req.params["facing"])
				var facing := WarFront.compass_words(int(req.params["facing"]))
				what = Msg.make("outcome.carry.hold_on_arrival", {"facing": facing}) if bool(req.params.get("on_arrival", false)) \
					else Msg.make("outcome.carry.hold", {"facing": facing})
			if bool(req.params.get("on_arrival", false)):
				order["on_arrival"] = true
			_send_courier(state, effects, code, order, what)
		"ARMY_SEAT":
			var code := String(req.params["regiment"])
			_send_courier(state, effects, code, {"action_code": "ARMY_SEAT"}, Msg.make("outcome.carry.seat"))
		"SUPPLY_POINT_SET":
			var code := String(req.params["regiment"])
			var town := String(req.params["town"])
			var order := {"action_code": "SUPPLY_POINT_SET", "town": town, "rate": int(req.params["rate"])}
			var c := _send_supply(state, effects, code, order, town, bool(req.params.get("with_column", false)),
				Msg.make("outcome.carry.supply_warrant", {"town": town}),
				Msg.make("outcome.carry.to_town_warrant", {"town": town}))
			if not bool(c.get("local_delivered", false)):
				SupplyLines.order_set(state, code, town, int(req.params["rate"]), int(c["id"]))
			elif String(c.get("order_result", {}).get("type", "")) == "delivered":
				var set_out: Dictionary = c["order_result"].get("set_out", {})
				if not set_out.is_empty():
					effects.append(Effect.Note.new("army", Msg.make("outcome.supply.wagons_leave", {"regiment": code, "town": town, "days": int(set_out["days"])})))
		"SUPPLY_POINT_CLEAR":
			var code := String(req.params["regiment"])
			var town := String(SupplyLines.line(state, code)["town"])
			var c := _send_supply(state, effects, code, {"action_code": "SUPPLY_POINT_CLEAR", "town": town},
				town, false, Msg.make("outcome.carry.stop_wagons", {"town": town}),
				Msg.make("outcome.carry.to_town_stop", {"town": town}))
			SupplyLines.line(state, code)["order_id"] = int(c["id"])
		"SUPPLY_CARRY_SET":
			var code := String(req.params["regiment"])
			_send_courier(state, effects, code, {"action_code": "SUPPLY_CARRY_SET",
				"days": int(req.params["days"])}, Msg.make("outcome.carry.carry_days", {"n": int(req.params["days"])}))
		"LAW_SET":
			sig_params = _decree(state, effects, req)
			decreed = sig_params
		FactionOrders.NEGOTIATE:
			# The demand's decree is a decree like any other, its fees with it.
			var asked := FactionOrders.decree_of(data, state, req.params)
			effects.append_array(OrderCosts.charge(data, state, LawSystem.ACTION, ""))
			effects.append_array(FactionOrders.concede(data, state, req.params))
			decreed = _decree(state, effects, ActionRequest.make(LawSystem.ACTION, asked))
			var in_full := String(req.params["terms"]) == FactionOrders.ALL
			_apply(state, effects, "legitimacy", data.bal("faction_concede_all_legitimacy" if in_full else "faction_concede_part_legitimacy"),
				Msg.make("outcome.faction.gave_way" if in_full else "outcome.faction.gave_half"))
		FactionOrders.SPLIT:
			var who := String(req.params["character"])
			var price := FactionOrders.price_of(data, state, FactionOrders.find(data, state, String(req.params["faction"])), who)
			_apply(state, effects, "treasury", -price, Msg.make("outcome.faction.price", {"character": who}))
			effects.append_array(FactionOrders.buy(data, state, req.params, price))
		CouncilSeats.RECRUIT:
			_apply(state, effects, "treasury", -CouncilSeats.price_of(data, req.params),
				Msg.make("outcome.council.price", {"character": String(req.params["candidate"])}))
			effects.append_array(CouncilSeats.fill(data, state, req.params))
		"SPY_SEND":
			var to := Vector2(float(req.params["x"]), float(req.params["y"]))
			var place: Variant = Intel.place_label(data, state, to)
			var c := CourierSystem.dispatch_spy(data, state, to)
			_apply(state, effects, "treasury", -float(CourierSystem.fee_gold(data, CourierSystem.SPY)),
				Msg.make("outcome.spy.fee", {"place": place}))
			var days := CourierSystem.days_left(data, state, c)
			effects.append(Effect.Note.new("intel", Msg.make("outcome.spy.rides", {"place": place, "n": days})))
		"GOVERNOR_SET":
			var flow := String(req.params["flow"])
			var was := Governance.governor_of(data, state, flow)
			var who := String(req.params["character"])
			var seat_holder := String(state.council.get(String(data.ledger_governance[flow]["seat"]), ""))
			if who == seat_holder:
				state.governors.erase(flow)
			else:
				state.governors[flow] = who
			if was != "" and state.characters.has(was):
				(state.characters[was] as Character).change_opinion(int(data.bal("gov_passed_over_opinion")),
					Msg.make("opinion.reason.passed_over", {"flow_lower": flow}), state.tick)
			(state.characters[who] as Character).change_opinion(int(data.bal("gov_new_governor_opinion")),
				Msg.make("opinion.reason.given_to_govern", {"flow_lower": flow}), state.tick)
			effects.append(Effect.Note.new("council", Msg.make("outcome.council.now_governs", {"character": who, "flow_lower": flow})))
		"LEDGER_AUDIT":
			var flow := String(req.params["flow"])
			var gid := Governance.governor_of(data, state, flow)
			var c: Character = state.characters[gid]
			# The opinions move FIRST and the letter is written LAST — after the
			# order's own drift and costs too, at the end of execute: his opinion sets how well he runs the flow, so on
			# the audit day the letter's figures are the live projection.
			c.change_opinion(int(data.bal("gov_audited_opinion")),
				Msg.make("opinion.reason.audited", {"flow_lower": flow}), state.tick)
			# The books are the FLOW's: the audit finds every man's uncaught
			# skim on this flow, the governor now or one the flow was taken
			# from.
			var found := Governance.skimmers_of(state, flow)
			for who: String in found:
				_catch(state, effects, who, flow)
			if found.is_empty():
				effects.append(Effect.Note.new("council", Msg.make("outcome.council.books_in_order", {"flow_lower": flow})))
		"TRADE_ROUTE_SET":
			var k := str(req.params["kingdom"])
			var label := MarketSystem.label_of(data, k)
			if int(req.params["open"]) == 1:
				state.closed_routes.erase(k)
				effects.append(Effect.Note.new("trade", Msg.make("outcome.trade.opened", {"kingdom": k})))
			else:
				state.closed_routes.append(k)
				state.closed_routes.sort()
				effects.append(Effect.Note.new("trade", Msg.make("outcome.trade.closed", {"kingdom": k})))
				# The merchants' goodwill and the kingdom's standing
				# (ECONOMY_SYSTEM.md §7).
				var closed := Msg.make("realm.reason.route_closed", {"kingdom": k})
				effects.append(Change.OfMetric.new("standing", float(ForeignCourts.move(data, state, k, int(data.bal("standing_trade_closed")), closed)), closed))
				if state.characters.has(GUILDMASTER):
					(state.characters[GUILDMASTER] as Character).change_opinion(
						int(data.bal("trade_close_opinion")), Msg.make("opinion.reason.trade_closed", {"kingdom": k}), state.tick)
		"DUES_PRESS":
			var family := HouseContract.find(data, state, str(req.params["house"]))
			var taken := HouseContract.press(data, state, family)
			_apply(state, effects, "treasury", float(taken), Msg.make("outcome.dues.pressed", {"house": family, "gold": taken}))
			effects.append(Change.OfMetric.new("regard", data.bal("house_memory_press"), Msg.make("house.reason.pressed", {"gold": taken})))
		"DUES_FORGIVE":
			var family := HouseContract.find(data, state, str(req.params["house"]))
			var struck := HouseContract.forgive(data, state, family)
			effects.append(Change.OfMetric.new("regard", data.bal("house_memory_forgive"), Msg.make("outcome.dues.forgiven", {"house": family, "gold": struck})))
		"HOUSE_SUMMON":
			var family := HouseContract.find(data, state, str(req.params["house"]))
			var c := HouseSummons.send(data, state, family, req.params.get("regiments", []))
			_apply(state, effects, "treasury", -float(CourierSystem.fee_gold(data, CourierSystem.ORDINARY)),
				Msg.make("outcome.summons.fee", {"house": family}))
			effects.append(Effect.Note.new("army", Msg.make("outcome.summons.rides",
				{"house": family, "n": CourierSystem.days_left(data, state, c)})))
		"HOUSE_COUNTER":
			var family := HouseContract.find(data, state, str(req.params["house"]))
			var offer := str(req.params["offer"])
			if offer == "gold":
				_apply(state, effects, "treasury", -float(int(req.params["gold"])),
					Msg.make("outcome.counter.gold", {"house": family, "gold": int(req.params["gold"])}))
			var again := HouseSummons.counter(data, state, family, req.params)
			var more := (again["sent"] as Array).size()
			effects.append(Change.OfMetric.new("regard", float(int(again["memory"])), Msg.make("outcome.counter.answered", {"house": family, "n": more}) if more > 0 \
					else Msg.make("outcome.counter.answered_none", {"house": family})))
		"REALM_GIFT":
			var k := str(req.params["kingdom"])
			var gold := int(req.params["gold"])
			_apply(state, effects, "treasury", -float(gold), Msg.make("outcome.realm.gift", {"kingdom": k, "gold": gold}))
			effects.append(Change.OfMetric.new("standing", float(ForeignCourts.gift(data, state, k, gold)), Msg.make("realm.reason.gift", {"kingdom": k, "gold": gold})))
		"TRIBUTE_SET":
			var k := str(req.params["kingdom"])
			var gold := int(req.params["gold"])
			var months := int(req.params.get("months", 0)) if gold > 0 else 0
			ForeignCourts.set_tribute(data, state, k, gold, months)
			effects.append(Effect.Note.new("standing", Msg.make("outcome.realm.tribute",
				{"kingdom": k, "gold": gold, "n": months}) if gold > 0
				else Msg.make("outcome.realm.tribute_ended", {"kingdom": k})))
			var buys := ForeignCourts.tribute_buys(data, state, k)
			if gold > 0 and not Msg.is_ok(buys):
				effects.append(Effect.Note.new("standing", buys))
		"LOAN_BORROW":
			var lender := CrownLoans.find_lender(data, state, str(req.params["lender"]))
			var gold := int(req.params["gold"])
			var loan := CrownLoans.borrow(data, state, lender, gold, req.params["security"])
			_apply(state, effects, "treasury", float(gold), Msg.make("outcome.loan.borrowed",
				{"lender": CrownLoans.lender_word(data, state, lender), "gold": gold, "repay": int(loan["repay"]),
				"date": Calendar.date(int(loan["due_tick"]))}))
		"LOAN_REPAY":
			var loan := CrownLoans.repay(data, state, int(req.params["loan"]))
			var lender := String(loan["lender"])
			var gold := CrownLoans.owed(loan)
			_apply(state, effects, "treasury", -float(gold), Msg.make("outcome.loan.repaid",
				{"lender": CrownLoans.lender_word(data, state, lender), "gold": gold}))
		"AID_ASK":
			var occasion := str(req.params["occasion"])
			var gold := HouseContract.ask_aid(data, state, occasion)
			effects.append(Change.OfMetric.new("treasury", float(gold), Msg.make("outcome.aid.asked", {"occasion": HouseContract.aid_occasion_word(occasion), "gold": gold})))
		"HOUSE_SEND_HOME":
			var family := HouseContract.find(data, state, str(req.params["house"]))
			var asked: Array = req.params.get("regiments", [])
			var sent := HouseLevies.send_home(data, state, family,
				asked if not asked.is_empty() else HouseLevies.serving(data, state, family), true)
			effects.append(Effect.Note.new("army", Msg.make("outcome.house.sent_home", {"house": family, "n": sent.size()})))
		"GOODS_BUY":
			var pool := String(req.params["pool"])
			var gold := int(req.params["gold"])
			var price := ActionValidators.goods_trade_gold(data, req, state)
			_apply(state, effects, "treasury", float(-price), Msg.make("outcome.goods.bought", {"gold": gold, "pool": pool, "market": ActionValidators.at_market(data, req)}))
			_apply(state, effects, pool_metric(pool), float(gold), Msg.make("outcome.goods.in", {"pool": pool}))
		"GOODS_SELL":
			var pool := String(req.params["pool"])
			var gold := int(req.params["gold"])
			var paid := ActionValidators.goods_trade_gold(data, req, state)
			_apply(state, effects, pool_metric(pool), float(-gold), Msg.make("outcome.goods.out", {"pool": pool}))
			_apply(state, effects, "treasury", float(paid), Msg.make("outcome.goods.sold", {"gold": gold, "pool": pool, "market": ActionValidators.at_market(data, req)}))
	var cd := int(row.get("cooldown_ticks", 0))
	if cd > 0:
		state.cooldowns[req.action_code] = state.tick + cd
	var drift := OpinionDrift.apply(data, state,
		OpinionDrift.signature_for(data, req.action_code, sig_params), named)
	if req.action_code == FactionOrders.NEGOTIATE:   # the law is judged beside the bargain
		drift.append_array(OpinionDrift.apply(data, state, OpinionDrift.signature_for(data, LawSystem.ACTION, decreed),
			DataRepository.label_of_code(data.actions, LawSystem.ACTION)))
	if not decreed.is_empty() and not decreed.has("resend"):
		drift.append_array(DevelopmentSystem.decree_opinions(data, state,
			String(decreed["law"]), String(decreed["value"])))
	for pr in state.promises:
		if String(pr["status"]) != "open":
			continue
		if String(pr["promise_code"]) != req.action_code:
			continue
		if req.target != "" and req.target != String(pr["character_id"]):
			continue
		pr["status"] = "kept"
		var who: String = String(pr["character_id"])
		if state.characters.has(who):
			state.characters[who].change_opinion(int(data.bal("promise_kept_opinion")),
				Msg.make("opinion.reason.promise_kept", {"label": named}), state.tick)
			# This pseudo-effect
			# isn't a real metric mutation (nothing named "promise" lives in
			# state.metrics); it exists solely so the effects-driven
			# narration (ConversationScene's _promises_kept, CourtScreen's
			# _promise_kept_suffix) voices the kept promise.
			effects.append(Change.OfMetric.new("promise", data.bal("promise_kept_opinion"), Msg.make("outcome.promise_kept", {"action_label": named})))
	# Every order carries a cost: always-rows ride along
	# every time, the fallback row only when nothing above cost anything.
	if OrderCosts.always(data, req.action_code):
		effects.append_array(OrderCosts.charge(data, state, req.action_code, req.target))
	elif not (req.action_code == "BATTLE_ORDER" and req.params.get("kind", "") == "surrender"):
		OrderCosts.ensure(data, state, effects, drift, before, req.action_code, req.target)
	if req.action_code == "LEDGER_AUDIT":
		_file_audit(state, String(req.params["flow"]))
	state.event_state["last_action_tick"][req.action_code] = state.tick
	var outcome := OrderOutcome.new(req.action_code, named, req.target, req.params.duplicate())
	outcome.effects = effects
	outcome.drift = drift
	if req.action_code in ["BATTLE_ORDER", "BATTLE_TASK", "BATTLE_TASK_CANCEL"] or req.action_code in ARMY_TASK_CODES:
		outcome = outcome.in_whole_numbers()
	state.recent_outcomes.append(outcome)
	if req.action_code == "BATTLE_ORDER":
		state.battle_orders[String(req.params["request_id"])]["action_outcome"] = outcome.to_dict()
	if req.action_code in ["BATTLE_TASK", "BATTLE_TASK_CANCEL"]:
		var record := BattleTaskSystem.task_by_id(state, String(req.params["request_id"]))
		record["action_params"] = req.params.duplicate(true)
		record["action_outcome"] = outcome.to_dict()
	if req.action_code in ARMY_TASK_CODES:
		ArmyTasks.request_of(state, String(req.params["request_id"]))["outcome"] = outcome.to_dict()
	if req.action_code == "ARMY_RECRUIT":
		state.recruitment_projects[String(req.params["request_id"])]["action_outcome"] = outcome.to_dict()
	return outcome

## An audit's letter, filed LAST, once every opinion the order moves has
## moved: its figures are then the flow as it now runs. An audit is a
## snapshot of ITS month — the LEDGER counts it only while state.tick is the
## `tick` it was filed in (Ledger._audit_figure).
func _file_audit(state: GameState, flow: String) -> void:
	# the crown's own audit of its own flow: ground truth
	var letter := MissiveLog.make("audit", "truth", state.absolute_day(),
		MapTarget.ledger(flow), Msg.make("letter.title.audit", {"flow": flow}),
		AuditWriter.facts(data, state, flow))
	letter["tick"] = state.tick
	MissiveLog.add(data, state, letter)

## One man caught skimming `flow` by its audit: his `caught` entry, his
## record line and the opinion it costs him (with its reason); his count
## on that flow starts again.
func _catch(state: GameState, effects: Array[Effect], who: String, flow: String) -> void:
	var amount := Governance.skimmed_on(state, who, flow)
	if not state.caught.has(who):
		state.caught[who] = []
	state.caught[who].append({"flow": flow, "day": state.absolute_day(), "amount": amount})
	if not state.records.has(who):
		state.records[who] = []
	state.records[who].append(Msg.make("record.caught_skimming",
		{"flow": flow, "season": state.season(), "year": state.year(), "gold": amount}))
	var his: Dictionary = state.skims[who]
	his.erase(flow)
	if his.is_empty():
		state.skims.erase(who)
	if state.characters.has(who):
		var c: Character = state.characters[who]
		c.change_opinion(int(data.bal("gov_caught_opinion")), Msg.make("opinion.reason.caught_skimming", {"flow_lower": flow}), state.tick)
	effects.append(Effect.Note.new("council", Msg.make("outcome.council.caught_skimming", {"character": who, "flow_lower": flow, "gold": amount})))

## Every character of a house, for a trade's goodwill or a seizure's outrage.
func _house_members(state: GameState, family: String) -> Array:
	var out: Array = []
	if family == "":
		return out
	for id in state.characters:
		var c: Character = state.characters[id]
		if c.family_name == family:
			out.append(c)
	return out

static func _apply(state: GameState, effects: Array[Effect], metric: String, delta: float, reason: Variant) -> void:
	state.metrics[metric] = state.metrics[metric] + delta
	effects.append(Change.OfMetric.new(metric, delta, reason))

## An order that rides: one
## courier from the capital, his fee a ledger line, and the army line saying
## when he should get there. The regiment is untouched until he does.
## An order for a regiment whose courier has not yet set out rides WITH him
## (CourierSystem.joinable): no second fee, and the army
## line says he carries it too.
func _send_courier(state: GameState, effects: Array[Effect], code: String, order: Dictionary, what: Variant) -> Dictionary:
	if KingSystem.can_command(data, state, code):
		var delivered := CourierSystem.deliver_local(data, state, code, order)
		effects.append(Effect.Note.new("army", Msg.make("outcome.courier.king_direct", {"regiment": code, "what": what})))
		return delivered
	var before := state.next_courier_id
	var c := CourierSystem.dispatch(data, state, CourierSystem.ORDINARY, code, order)
	var days := CourierSystem.days_left(data, state, c)
	if state.next_courier_id == before:
		effects.append(Effect.Note.new("army", Msg.make("outcome.courier.carries_too", {"regiment": code, "what": what, "n": days})))
		return c
	_apply(state, effects, "treasury", -float(CourierSystem.fee_gold(data, CourierSystem.ORDINARY)),
		Msg.make("outcome.courier.fee", {"regiment": code}))
	effects.append(Effect.Note.new("army", Msg.make("outcome.courier.rides", {"regiment": code, "what": what, "n": days})))
	return c

## A supply order's courier: with the column's own when one waits to set out
## for it (CourierSystem.joinable) or `with_column` asks for one (the march's
## confirm and the war room's drafts: the warrant rides with the march to the
## regiment, and the wagons leave the town when he arrives); else to the
## supply TOWN as the order's own courier.
func _send_supply(state: GameState, effects: Array[Effect], code: String, order: Dictionary, town: String,
		with_column: bool, to_column: Variant, to_town: Variant) -> Dictionary:
	if with_column or not CourierSystem.joinable(state, CourierSystem.ORDINARY, code, order).is_empty():
		return _send_courier(state, effects, code, order, to_column)
	var o := order.duplicate()
	o["to_town"] = town
	var c := CourierSystem.dispatch_to(data, state, CourierSystem.ORDINARY, code, o,
		Vector2(float(data.burgs[town]["x"]), float(data.burgs[town]["y"])))
	_courier_fee(state, effects, c, to_town)
	return c

## LAW_SET: `send_decree` and a "law" line saying how many ride and how long the
## last takes. Returns the params the opinion drift reads: a range law's `delta`
## (new − old) beside the law and value, so its signature variant knows the
## direction. A re-send's params match no variant but the blank, drift-free row.
func _decree(state: GameState, effects: Array[Effect], req: ActionRequest) -> Dictionary:
	var law := str(req.params["law"])
	var sent := send_decree(data, state, law, LawSystem.canonical(data, law, req.params["value"]))
	effects.append_array(sent["paid"])
	effects.append(Effect.Note.new("law", sent["reason"]))
	if bool(sent["again"]):
		return {"law": law, "resend": 1}
	var out := {"law": law, "value": String(sent["value"])}
	if String(LawSystem.def(data, law)["kind"]) == "range":
		out["delta"] = int(String(sent["value"])) - int(String(sent["was"]))
	return out

## Decree `law` to `value` (one of its values) and pay for it: the law's own gold
## and cost ops, the decree and its couriers (LawSystem.decree), and one ordinary
## fee a courier as one ledger line. The one way a decree is sent, for LAW_SET and
## for an event's `decree` op; the order's own row (order_costs.csv) is its
## caller's to charge. Where the value already stands the law does not change, so
## neither its gold nor its cost ops are paid. {paid: the ledger lines, value,
## was, again: a re-send to the places it missed, couriers, days: the last ride's,
## reason: the line that says so}.
static func send_decree(repo: DataRepository, state: GameState, law: String, value: String) -> Dictionary:
	var d := LawSystem.def(repo, law)
	var was := LawSystem.decreed(repo, state, law)
	var again := LawSystem.is_resend(repo, state, law, value)
	var paid: Array[Effect] = []
	if int(d["gold_cost"]) > 0 and was != value:
		_apply(state, paid, "treasury", -float(int(d["gold_cost"])), Msg.make("outcome.decree.cost", {"law": law}))
	if String(d["cost_ops"]) != "" and was != value:
		paid.append_array(EventEffects.apply(String(d["cost_ops"]), state, repo,
			Msg.make("outcome.decree.cost", {"law": law}), DataRepository.ops_line(d, "cost_ops")))
	var sent := LawSystem.decree(repo, state, law, value)
	var n := sent.size()
	_apply(state, paid, "treasury", -float(n * CourierSystem.fee_gold(repo, CourierSystem.ORDINARY)),
		Msg.make("outcome.decree.couriers", {"n": n, "law": law}))
	var last := 0
	for c: Dictionary in sent:
		last = maxi(last, CourierSystem.days_left(repo, state, c))
	return {"paid": paid, "value": value, "was": was, "again": again, "couriers": n, "days": last,
		"reason": Msg.make("law.reason.sent_again" if again else "law.reason.decreed", {"law_label": law,
			"value_word_lower": value, "n": n, "days": Msg.make("words.days", {"n": last})})}

## A supply courier's fee and the army line saying when he gets there.
func _courier_fee(state: GameState, effects: Array[Effect], c: Dictionary, what: Variant) -> void:
	_apply(state, effects, "treasury", -float(CourierSystem.fee_gold(data, CourierSystem.ORDINARY)),
		Msg.make("outcome.courier.fee_to", {"what": what}))
	var days := CourierSystem.days_left(data, state, c)
	effects.append(Effect.Note.new("army", Msg.make("outcome.courier.rides_to", {"what": what, "n": days})))

## How the ruler spoke moves the opinion of everyone he spoke to; his promises are kept in the state.
func apply_court_reaction(answer: CourtAnswer, state: GameState) -> void:
	var cap := int(data.bal("tone_delta_cap"))
	var delta: int = clampi(TONE_DELTAS.get(answer.tone, 0), -cap, cap)
	for id in answer.addressed:
		if state.characters.has(id) and delta != 0:
			state.characters[id].change_opinion(delta, Msg.make(TONE_REASON, {"tone": answer.tone}), state.tick)
	for promise in answer.promises:
		if not executes(data, promise.code):
			continue   # nothing could ever keep it
		var due := promise.tick_due
		if due <= 0:
			due = state.tick + int(data.bal("promise_default_ticks"))
		state.promises.append({"character_id": promise.character_id,
			"promise_code": promise.code, "made_tick": state.tick,
			"tick_due": due, "status": "open"})
