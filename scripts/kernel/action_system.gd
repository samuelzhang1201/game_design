class_name ActionSystem
extends RefCounted

var data: DataRepository

## The reason a typed order's tone writes on each addressed person's opinion
## (apply_court_reaction), so a reader can tell the model's tone from the
## kernel's own changes.
const TONE_REASON := "opinion.reason.tone"
const TONE_DELTAS := {
	"respectful": 2, "neutral": 0, "curt": -2, "flattering": 2,
	"threatening": -3, "dismissive": -3,
}


## Rows of the action tables that no system carries out: not built yet, or
## retired (validate_formation says why). `executes` is what everything asks
## before it offers, promises or charges an order; a code leaves its list with
## the change that builds it.
const UNBUILT := ["COURT_MARRIAGE", "GUARD_ADJUST", "SEAT_UNLOCK"]
const RETIRED := ["BATTLE_FORMATION"]
## The kinds of area task (`task_kinds`) that nothing carries out yet: the same rule, one level down.
const UNBUILT_TASKS := ["destroy", "raid"]

static func executes(repo: DataRepository, code: String) -> bool:
	return repo.actions.has(code) and not code in UNBUILT and not code in RETIRED


## The kinds of area task that ArmyTasks carries out, in the table's order.
static func task_kinds(repo: DataRepository) -> Array:
	return repo.task_kinds.keys().filter(func(kind: String) -> bool: return not kind in UNBUILT_TASKS)


func _init(d: DataRepository) -> void:
	data = d


## Each offer's `error`: why the order it would send is refused now, Msg.ok() when it may be given.
static func check_offers(offers: Array[OrderOffer], repo: DataRepository, state: GameState) -> void:
	var system := ActionSystem.new(repo)
	for offer in offers:
		offer.error = system.validate(offer.request, state)


## Presentation may defer an unobserved task target's condition; execution uses the default.
func validate(req: ActionRequest, state: GameState, task_target_observed := true) -> Dictionary:
	if not data.actions.has(req.action_code):
		return Msg.make("order.refused.unknown_action", {"action": req.action_code})
	if req.action_code in UNBUILT:
		return Msg.make("order.refused.not_built", {"action": data.action_named(req.action_code)})
	if req.action_code in ["PRISONER_PROPOSE", "PRISONER_RESPOND", "PRISONER_SETTLE"]:
		return _prisoner_action(req, state, false).error
	var answered := __answered_before(req, state)
	if answered != null:
		return answered.error
	if req.action_code in ARMY_TASK_CODES:
		var kind := str(req.params.get("kind", ""))
		if req.action_code == "ARMY_TASK" and kind in UNBUILT_TASKS:
			return Msg.make("order.refused.not_built", {"action": TaskKind.name_of(data, kind)})
	if req.action_code == "ARMY_RECRUIT":
		if req.target != "":
			return Msg.make("order.refused.recruit_has_no_target")
		var form := RecruitmentProject.Request.of(req.params)
		var refused := RecruitmentSystem.form_refusal(state, form)
		if not Msg.is_ok(refused) or RecruitmentSystem.paid_for(state, form) != null:
			return refused
	var rule := data.actions[req.action_code]
	var regiment := str(req.params.get("regiment", ""))
	var named_regiment: Regiment = state.regiments.get(regiment)
	if named_regiment != null and named_regiment.tie.captured:
		return Msg.make("order.refused.regiment_surrendered")
	var not_his := HouseLevies.order_refusal(data, state, req)
	if not Msg.is_ok(not_his):
		return not_his
	if req.action_code == CouncilDebates.RULE:   # its cooldown is the council's rest: no debate stands in it
		return CouncilDebates.refusal(state, req.params)
	if state.cooldowns.get(req.action_code, 0) > state.tick:
		return Msg.make("order.refused.cooldown", {"action": rule.named(), "tick": int(state.cooldowns[req.action_code])})
	# The cost row's gold counts too (the clerks' fees, the factor's fee...),
	# so an order never leaves the chest below zero.
	var needs := __treasury_price(req) + OrderCost.gold_of(data, req.action_code)
	if req.action_code == "BATTLE_ORDER" and req.params.get("kind", "") == "surrender":
		needs = 0
	if needs > 0 and Purses.available_gold(state) < needs:
		return Msg.make("order.refused.no_gold", {"action": rule.named(), "gold": int(needs)})
	# A pool the cost row draws on cannot be spent below empty (the levy's
	# baggage train): EventEffects adds the row straight into metrics, so
	# the refusal has to happen here.
	for pool: String in ["strategic", "civil"]:
		var metric := pool_metric(pool)
		var pool_needs := OrderCost.metric_cost_of(data, req.action_code, metric)
		var stock := float(state.metrics.get(metric, 0.0))
		if pool_needs > stock:
			return Msg.make("order.refused.no_goods", {"action": rule.named(), "need": int(pool_needs),
				"pool": pool, "have": int(stock)})
	if rule.on_character and not state.characters.has(req.target):
		return Msg.make("order.refused.no_target_character", {"action": rule.named()})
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
			var offer := RecruitmentSystem.quote(data, state, RecruitmentProject.Request.of(req.params))
			if Purses.available_gold(state) < offer.gold:
				return Msg.make("order.refused.recruit_reserved_rewards")
			return offer.error
		Companies.HIRE:
			return Companies.hire_refusal(data, state, str(req.params.get("company", "")))
		Companies.DISMISS:
			return Companies.dismiss_refusal(data, state)
		"BUILD_ECONOMIC":
			if not req.params.get("project", "") in ["granary", ProvinceRoads.PROJECT]:
				return Msg.make("order.refused.bad_project")
			if __is_road(req):
				return ProvinceRoads.refusal(data, state, str(req.params.get("province", "")))
		"CHARACTER_REWARD":
			if not req.params.get("mode", "gold") in ["gold"]:
				return Msg.make("order.refused.bad_reward_mode")
		Punishments.ORDER:
			return Punishments.refusal(data, state, req.target, req.params)
		Punishments.FREE:
			return Punishments.free_refusal(data, state, req.target)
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
		"SIEGE_PLAN", "SIEGE_ASSAULT":
			return ActionValidators.validate_siege(data, req, state)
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
			var book := HouseBook.of(state, family)
			if book.unpaid <= 0:
				return Msg.make("order.refused.nothing_owed", {"house": family})
			if req.action_code == "DUES_PRESS" and book.purse <= 0:
				return Msg.make("order.refused.house_purse_empty", {"house": family})
		"HOUSE_SUMMON":
			var family := HouseContract.find(data, state, str(req.params.get("house", "")))
			if family == "":
				return Msg.make("order.refused.no_such_house", {"house": str(req.params.get("house", ""))})
			var wanted: Variant = req.params.get("regiments", [])
			if not wanted is Array:
				return Msg.make("order.refused.not_house_regiment", {"regiment": str(wanted), "house": family})
			var own := HouseMen.regiments_of(data, state, family)
			for code: Variant in wanted:
				if not str(code) in own or HouseMen.is_kings(data, state, str(code)):
					return Msg.make("order.refused.not_house_regiment", {"regiment": str(code), "house": family})
			var soon := HouseSummons.refusal(data, state, family, wanted)
			if not Msg.is_ok(soon):
				return soon
			var fee := needs + float(CourierSystem.fee_gold(data, CourierKind.ORDINARY))
			if Purses.available_gold(state) < fee:
				return Msg.make("order.refused.no_gold", {"action": rule.named(), "gold": int(fee)})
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
					if Purses.available_gold(state) < needs + int(gold):
						return Msg.make("order.refused.no_gold", {"action": rule.named(), "gold": int(needs) + int(gold)})
				"manor":
					var cell := int(req.params.get("manor", -1)) if (req.params.get("manor") is int or req.params.get("manor") is float) else -1
					if not MapManors.is_manor(data, cell) or not MapManors.is_crowns(data, state, cell):
						return Msg.make("order.refused.counter_bad_offer", {"house": family})
					if CrownLoans.pledged(state, CrownLoan.Security.of_manor(cell)):
						return Msg.make("order.refused.security_pledged")
				"forgive":
					if HouseBook.of(state, family).unpaid <= 0:
						return Msg.make("order.refused.nothing_owed", {"house": family})
				_:
					return Msg.make("order.refused.counter_bad_offer", {"house": family})
		Inquiries.ORDER:
			return Inquiries.refusal(data, state, req.target)
		FactionOrders.NEGOTIATE:
			return FactionOrders.negotiate_refusal(data, state, req.params)
		FactionOrders.SPLIT:
			var not_his_to_buy := FactionOrders.split_refusal(data, state, req.params)
			if not Msg.is_ok(not_his_to_buy):
				return not_his_to_buy
			var price := needs + FactionOrders.price_of(data, state,
				FactionOrders.find(data, state, str(req.params["faction"])), str(req.params["character"]))
			if Purses.available_gold(state) < price:
				return Msg.make("order.refused.no_gold", {"action": rule.named(), "gold": int(price)})
		CouncilSeats.RECRUIT:
			var not_to_be_had := CouncilSeats.refusal(data, state, req.params)
			if not Msg.is_ok(not_to_be_had):
				return not_to_be_had
			var asked := needs + CouncilSeats.price_of(data, req.params)
			if Purses.available_gold(state) < asked:
				return Msg.make("order.refused.no_gold", {"action": rule.named(), "gold": int(asked)})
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
		IdleRegiments.CROWN_HOME:
			return IdleRegiments.crown_refusal(data, state)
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
				if Purses.available_gold(state) < price + needs:
					# A market's price is its own basket, not the factor's flat
					# rate: the refusal must not name a cut the market never
					# takes.
					if req.params.has("market"):
						return Msg.make("order.refused.goods_no_gold_market", {"gold": gold, "pool": pool,
							"market": MarketSystem.market_key(req.params["market"]), "price": price})
					return Msg.make("order.refused.goods_no_gold", {"gold": gold, "pool": pool, "price": price})
			else:
				if not String(req.params.get("from", CROWN)) in [CROWN, LORD]:
					return Msg.make("order.refused.bad_pool")
				return LordGoods.refused_amount(data, state, sold_metric(req), pool, gold)
		"GOODS_GIVE":
			return LordGoods.refusal(data, state, req)
		"TOWN_WALL":
			var why := TownWalls.refusal(data, state, String(req.params.get("town", "")))
			if not Msg.is_ok(why):
				return why
			var price := int(data.bal("town_wall_gold"))
			if Purses.available_gold(state) < price + needs:
				return Msg.make("order.refused.no_gold", {"action": rule.named(), "gold": price})
		"ROYAL_RELIEF":
			var relief := int(data.bal("relief_gold"))
			if Purses.available_gold(state) < relief + needs:
				return Msg.make("order.refused.no_gold", {"action": rule.named(), "gold": relief})
		"TREASURY_GIFT":
			return LordGoods.gold_refusal(state, int(req.params.get("gold", 0)))
		"SPY_SEND":
			var to := Vector2(float(req.params.get("x", -1.0)), float(req.params.get("y", -1.0)))
			var w := float(data.map_info.get("width", "0"))
			var h := float(data.map_info.get("height", "0"))
			if to.x < 0.0 or to.y < 0.0 or (w > 0.0 and to.x > w) or (h > 0.0 and to.y > h):
				return Msg.make("order.refused.off_map")
			if data.bal("spy_refuse_controlled") > 0.0 and SpySystem.is_controlled(data, state, to):
				return Msg.make("order.refused.spy_own_lands")
			if Purses.available_gold(state) < needs + float(CourierSystem.fee_gold(data, CourierKind.SPY)):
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


## Whose goods a GOODS_SELL sells (its `from`): the crown's, where it does not say, or the king's own as
## lord of his land. The treasury is paid for both.
const CROWN := "crown"
const LORD := "lord"

static func sold_metric(req: ActionRequest) -> String:
	var pool := String(req.params["pool"])
	return "lord_" + pool if String(req.params.get("from", CROWN)) == LORD else pool_metric(pool)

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
		var asked: PrisonerProposal = state.prisoner_proposals.get(id)
		if asked == null or not player in asked.frozen.required_parties:
			return OrderOutcome.refused(req.action_code, Msg.make("order.refused.prisoner_not_party"))
		if command == "respond" and not req.params.get("accepted") is bool:
			return OrderOutcome.refused(req.action_code, Msg.make("order.refused.prisoner_needs_acceptance"))
	var known: PrisonerProposal = state.prisoner_proposals.get(id)
	if known != null and known.answered.has(command):
		var paid_before := known.answered[command]
		if not paid_before.is_for(req):
			return OrderOutcome.refused(req.action_code, Msg.make("order.refused.prisoner_request_reused"))
		return paid_before.outcome.clone()
	var fee := int(OrderCost.gold_of(data, req.action_code))
	if Purses.available_gold(state) < fee:
		return OrderOutcome.refused(req.action_code, Msg.make("order.refused.prisoner_no_fee"))
	var tx := StateTx.begin(state)
	var candidate := tx.work
	var reason := data.order_costs[req.action_code].gold_reason()
	var paid := WorldLedger.apply(data, candidate, "metrics.treasury", -fee, reason, req.action_code, true)
	if not paid.moved() or paid.delta != -fee:
		return OrderOutcome.refused(req.action_code, Msg.make("order.refused.prisoner_fee_failed"))
	var done := PrisonerDisposition.Done.new()
	match command:
		"propose":
			done = PrisonerCommunications.propose(data, candidate, req.params)
		"respond":
			done.error = PrisonerCommunications.respond(candidate, id, player, req.params.accepted).error
		"settle":
			done = PrisonerCommunications.fulfill(data, candidate, id)
	if not done.is_ok():
		return OrderOutcome.refused(req.action_code, done.error if Msg.is_message(done.error) else Msg.legacy(String(done.error)))
	var rule := data.actions[req.action_code]
	var outcome := OrderOutcome.new(req.action_code, rule.named(), req.target, req.params.duplicate(true))
	outcome.effects.append(paid.in_order())
	outcome.effects.append_array(done.effects)
	outcome = outcome.in_whole_numbers()
	PrisonerProposal.edit_of(candidate, id).answered[command] = PrisonerProposal.Paid.of(req, outcome)
	if not commit:
		return outcome
	tx.commit(["prisoner_batches", "prisoner_events", "prisoner_proposals", "unit_prize_gold",
		"military_cohorts", "military_rosters", "military_events", "metrics", "purse_month", "world", "world_log", "relationships",
		"couriers", "next_courier_id"])
	for person: String in state.characters:
		(state.characters[person] as Character).opinion = (candidate.characters[person] as Character).opinion
		(state.characters[person] as Character).opinion_log = (candidate.characters[person] as Character).opinion_log
	EventState.edit_of(state).note_action(req.action_code, state.tick)
	state.recent_outcomes.append(outcome)
	return outcome

## What an order would take now, run on a copy of the state, so what is told is what
## execute takes; null when it would be refused. The live state is untouched.
func cost_of(req: ActionRequest, state: GameState) -> EventSystem.Cost:
	if not Msg.is_ok(validate(req, state)):
		return null
	var after := StateTx.trial(state)
	return EventSystem.Cost.between(state, after, execute(req, after).effects)


## A road is paid from the king's own purse, where its gain goes too, and not from the treasury.
static func __is_road(req: ActionRequest) -> bool:
	return req.action_code == "BUILD_ECONOMIC" and req.params.get("project", "") == ProvinceRoads.PROJECT


## The gold the order itself takes from the treasury, before the fee of its cost row.
func __treasury_price(req: ActionRequest) -> float:
	return 0.0 if __is_road(req) else data.actions[req.action_code].gold_cost(data)


## The answer to a battle's or a task's order that was given before under the same request id: what
## it did then, or a refusal when the id stood for another order. Null for a new one.
func __answered_before(req: ActionRequest, state: GameState) -> OrderOutcome:
	if req.action_code in ["BATTLE_TASK", "BATTLE_TASK_CANCEL"]:
		return ActionValidators.task_replay(req, state)
	if req.action_code in ARMY_TASK_CODES:
		return ActionValidators.army_task_replay(req, state)
	if req.action_code == "BATTLE_ORDER":
		return ActionValidators.battle_replay(req, state)
	return null


func execute(req: ActionRequest, state: GameState) -> OrderOutcome:
	if req.action_code in ["PRISONER_PROPOSE", "PRISONER_RESPOND", "PRISONER_SETTLE"]:
		return _prisoner_action(req, state, true)
	var answered := __answered_before(req, state)
	if answered != null:
		return answered
	# A paid retry must not replay opinion drift, promises, history or fallback fees.
	if req.action_code == "ARMY_RECRUIT" and req.target == "":
		var form := RecruitmentProject.Request.of(req.params)
		var refused := RecruitmentSystem.form_refusal(state, form)
		if not Msg.is_ok(refused):
			return OrderOutcome.refused(req.action_code, refused)
		var levy := RecruitmentSystem.paid_for(state, form)
		if levy != null:
			return OrderOutcome.of_row(levy.action_outcome)
	var err := validate(req, state)
	if (req.action_code in ["ARMY_RECRUIT", "BATTLE_ORDER", "BATTLE_TASK", "BATTLE_TASK_CANCEL"] \
			or req.action_code in ARMY_TASK_CODES) and not Msg.is_ok(err):
		return OrderOutcome.refused(req.action_code, err)
	assert(Msg.is_ok(err), "execute called with invalid request: " + str(err))
	var rule := data.actions[req.action_code]
	# Opinions before, so a direct loss (a punishment) counts as this order's
	# cost without changing the effects shape (OrderCosts).
	var before := OrderCosts.snapshot_opinions(state)
	var effects: Array[Effect] = []
	var named: Variant = rule.named()   # the order's name, a message
	var cost := __treasury_price(req)
	if cost > 0.0:
		_apply(state, effects, "treasury", -cost, Msg.make("outcome.paid_for", {"action_label": named}))
	# what the opinion drift reads: the request's params, a law's with its
	# direction, a march's with whether it leaves the realm (the signature variants,
	# data/realm/action_signatures.csv)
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
			var joined := KingSystem.follow(data, state, String(req.params["regiment"]))
			if not joined.is_ok():
				return OrderOutcome.refused(req.action_code, joined.error)
			effects.append(Effect.Note.new("army", Msg.make("outcome.king.rides_to_join", {"regiment": String(req.params["regiment"])})))
		"KING_SAFE_DEPARTURE":
			var left := KingSystem.safe_departure(data, state, int(req.params["battle_id"]))
			if not left.is_ok():
				return OrderOutcome.refused(req.action_code, left.error)
			effects.append(Effect.Note.new("army", Msg.make("outcome.king.withdraws")))
		"ARMY_RECRUIT":
			var form := RecruitmentProject.Request.of(req.params)
			var enlisted := RecruitmentSystem.recruit(data, state, form)
			if not enlisted.is_ok():
				return OrderOutcome.refused(req.action_code, enlisted.error)
			effects.append(RecruitmentSystem.paid_for(state, form).payment.clone())
		Companies.HIRE:
			var company := data.companies[str(req.params["company"])]
			_apply(state, effects, "treasury", -float(company.gold), Msg.make("outcome.company.paid_down", {"company": company.named()}))
			Companies.hire(data, state, company.company)
			effects.append(Effect.Note.new("army", Msg.make("outcome.company.hired", {"company": company.named(), "n": company.days})))
		Companies.DISMISS:
			var company: Variant = data.companies[Companies.serving(state)].named()
			var due := Companies.farewell_gold(data, state)
			var gone := Companies.dismiss(data, state)
			if not gone.is_ok():
				return OrderOutcome.refused(req.action_code, gone.error)
			if due > 0:
				_apply(state, effects, "treasury", -float(due), Msg.make("outcome.company.paid_off", {"company": company}))
			effects.append(Effect.Note.new("army", Msg.make("outcome.company.dismissed", {"company": company})))
		"LEVY_RAISE":
			_apply(state, effects, "army_quality", data.bal("levy_army_gain"), Msg.make("outcome.levy.drilled"))
			_apply(state, effects, "unrest", data.bal("levy_unrest"), Msg.make("outcome.levy.resented"))
		"BUILD_ECONOMIC":
			if req.params["project"] == "granary":
				_apply(state, effects, "grain", data.bal("granary_civil_gain"), Msg.make("outcome.build.granary"))
			else:
				var province := ProvinceRoads.find(data, str(req.params["province"]))
				var gain := ProvinceRoads.gain_of(data, state, province)
				_apply(state, effects, "lord_gold", -float(ProvinceRoads.price_of(data, state, province)),
					Msg.make("outcome.build.road", {"province": province, "gold": Msg.grouped(gain)}))
				ProvinceRoads.build(state, province)
		"SPY_MISSION":
			_apply(state, effects, "legitimacy", data.bal("spy_legitimacy_gain"), Msg.make("outcome.spy.rumours_answered"))
		"COUNCIL_CONSULT":
			pass  # outcome record only; the Voicer renders the consult
		CouncilDebates.RULE:
			effects.append_array(CouncilDebates.rule(data, state, str(req.params["side"])))
		"CHARACTER_REWARD":
			var c: Character = state.characters[req.target]
			var gain := int(data.bal("reward_opinion"))
			if "vain" in c.traits:
				gain += int(data.bal("reward_opinion_vain_bonus"))
			c.change_opinion(gain, Msg.make("opinion.reason.rewarded"), state.tick)
		Punishments.ORDER:
			effects.append_array(Punishments.carry_out(data, state, req.target, req.params))
		Punishments.FREE:
			effects.append_array(Punishments.set_free(data, state, req.target))
		"CHARACTER_CONFIDE":
			state.characters[req.target].change_opinion(
				int(data.bal("confide_opinion")), Msg.make("opinion.reason.confided"), state.tick)
		Inquiries.ORDER:
			effects.append(Inquiries.begin(data, state, req.target))
		"MANOR_BUY":
			var cell := ActionValidators.manor_of(data, req)
			var label := MapManors.label_of(data, cell)
			var seller := MapManors.owner_of(data, state, cell)
			var price := ManorPrice.price_of(data, state, cell)
			var how := ManorPrice.purchase_of(data, state, cell)
			if how.kind == "foreign":
				# Across the border: the crown's treasury pays,
				# the manor joins the richest province of the realm it touches, and
				# that province's house holds it.
				var into := how.province
				var into_label := data.province_label(into)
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
			var price := ManorPrice.sell_price_of(data, state, cell)
			_apply(state, effects, "lord_gold", price, Msg.make("outcome.manor.sold", {"manor": cell, "family": buyer}))
			HouseContract.pay_out(data, state, buyer, int(price))
			MapManors.set_owner(data, state, cell, buyer, Msg.make("manor.reason.sold", {"family": buyer, "gold": int(price)}))
			effects.append(Change.OfMetric.new("manor", -1.0, Msg.make("outcome.manor.passed", {"manor": cell, "family": buyer})))
		"MANOR_BUILD":
			var cell := ActionValidators.manor_of(data, req)
			var building := String(req.params["building"])
			var rises := data.manor_buildings[building]
			var label := MapManors.label_of(data, cell)
			_apply(state, effects, "lord_civil", -float(rises.civil_cost),
				Msg.make("outcome.manor.build_paid", {"building": building, "manor": cell}))
			ManorBuildings.start_work(data, state, cell, building, Msg.make("manor.reason.begun"))
			effects.append(Effect.Note.new("manor", Msg.make("outcome.manor.build_begun", {"building": building, "manor": cell,
					"days": rises.build_days})))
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
			var works := data.manor_focus[focus]
			_apply(state, effects, "lord_gold", -float(works.switch_cost_gold),
				Msg.make("outcome.manor.focus_paid", {"manor": cell, "focus": focus}))
			ManorFocus.set_focus(data, state, cell, focus, Msg.make("manor.reason.focus_turned", {"focus_from": ManorFocus.focus_of(data, state, cell), "focus": focus}))
			effects.append(Effect.Note.new("manor", Msg.make("outcome.manor.focus_turns", {"manor": cell, "focus": focus, "ticks": works.transition_ticks})))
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
			var dest := ArmyRoute.march_end(data, reg, Vector2(float(req.params["x"]), float(req.params["y"]))) if foe == "" \
				else MapCoords.metres_to_pack(data, Units.at_m(data, state, foe))
			var wps := waypoints_of(req).map(func(w: Vector2) -> Vector2: return ArmyRoute.march_end(data, reg, w))
			sig_params = {"abroad": int(MarchAbroad.leads(data, state, [dest] + wps))}
			if CourierSystem.carries_orders(reg):
				var m := MapCoords.pack_to_metres(data, dest)
				var through := wps.map(func(w: Vector2) -> Vector2i: return MapCoords.pack_to_metres(data, w))
				_send_courier(state, effects, code, CourierOrder.March.new(m, foe, through), Msg.make("outcome.carry.march"))
			else:
				ArmyRoute.set_march(data, state, code, dest, wps)
				var days := MarchForecast.days_out(data, state, code)
				effects.append(Effect.Note.new("army", Msg.make("outcome.army.takes_the_road", {"regiment": code, "n": days})))
		"ARMY_GARRISON":
			var code := String(req.params["regiment"])
			var reg := Units.row(data, code, state)
			if state.war_drafts.erase(code):
				effects.append(Effect.Note.new("war_draft", Msg.make("outcome.army.draft_set_aside", {"regiment": code})))
			if CourierSystem.carries_orders(reg):
				_send_courier(state, effects, code, CourierOrder.new("ARMY_GARRISON"), Msg.make("outcome.carry.stand"))
			else:
				var was := ArmyRoute.order_of(data, state, code)
				ArmyRoute.set_garrison(data, state, code)
				effects.append(Effect.Note.new("army", Msg.make("outcome.army.halts", {"regiment": code}) if was == ArmySystem.ORDER_MARCH
						else Msg.make("outcome.army.stands", {"regiment": code})))
		"BATTLE_ORDER":
			var warrant := ActionValidators.battle_warrant(req, state)
			var issued := BattleOrders.issue(data, state, warrant)
			assert(issued.is_ok())
			var sent := _send_courier(state, effects, String(req.params["regiment"]),
				CourierOrder.BattleWarrant.new(warrant.id),
				Msg.make("outcome.carry.warrant", {"kind": BattleOrderRule.word(data, String(req.params["kind"]))}))
			if sent.obeyed != null:
				effects.append_array(state.battle_orders[warrant.id].result.effects)
		"BATTLE_TASK", "BATTLE_TASK_CANCEL":
			var warrant := ActionValidators.task_warrant(data, req)
			var issued := BattleTaskSystem.issue_task(data, state, warrant)
			assert(issued.is_ok())
			_send_courier(state, effects, String(req.params["regiment"]),
				CourierOrder.UnitWarrant.new(String(warrant["id"])),
				Msg.make("outcome.carry.task_cancel") if req.action_code == "BATTLE_TASK_CANCEL" else \
				Msg.make("outcome.carry.task", {"task": BattleOrderRule.word(data, String(req.params["task"]))}))
		"ARMY_TASK", "ARMY_TASK_CANCEL":
			var rid := String(req.params["request_id"])
			var issued: ArmyTasks.Issued
			if req.action_code == "ARMY_TASK":
				var raw: Dictionary = req.params.duplicate(true)
				raw["id"] = String(raw.get("task_id", ""))
				issued = ArmyTasks.issue(data, state, raw, rid)
				var center := Vector2i(int(raw["center_x_m"]), int(raw["center_y_m"]))
				sig_params = {"kind": raw["kind"], "abroad": int(MarchAbroad.leads(data, state, [MapCoords.metres_to_pack(data, center)]))}
			else:
				issued = ArmyTasks.cancel(state, String(req.params["task_id"]), rid)
			assert(issued.is_ok())
			var task := ArmyTask.edit_of(state, issued.id)
			task.requests[rid].params = req.params.duplicate(true)
			var what := Msg.make("outcome.carry.area_recall") if req.action_code == "ARMY_TASK_CANCEL" \
				else Msg.make("outcome.carry.area_task", {"kind": task.label(data)})
			for code in issued.units:
				if req.action_code == "ARMY_TASK" and state.war_drafts.erase(code):
					effects.append(Effect.Note.new("war_draft", Msg.make("outcome.army.draft_set_aside", {"regiment": code})))
				_send_courier(state, effects, code, CourierOrder.AreaWarrant.new(issued.id, issued.revision), what)
		"SIEGE_PLAN":
			var town := String(req.params["town"])
			_send_courier(state, effects, SiegeOrders.commander(data, state, town),
				CourierOrder.SiegePlan.new(town, SiegeTactics.whole(req.params["alloc"])), Msg.make("outcome.carry.siege_plan", {"town": town}))
		"SIEGE_ASSAULT":
			var town := String(req.params["town"])
			_send_courier(state, effects, SiegeOrders.commander(data, state, town), CourierOrder.Assault.new(town),
				Msg.make("outcome.carry.siege_assault", {"town": town}))
		"ARMY_STANCE":
			var code := String(req.params["regiment"])
			var stance := String(req.params["stance"])
			var order := CourierOrder.Stance.new(stance, int(req.params.get("facing", -1)), bool(req.params.get("on_arrival", false)))
			var what := Msg.make("outcome.carry.stance", {"stance_label": BattleSystem.stance_label(data, stance)})
			if req.params.has("facing"):   # a front's post
				var facing := MapCoords.compass_words(order.facing)
				what = Msg.make("outcome.carry.hold_on_arrival", {"facing": facing}) if order.on_arrival \
					else Msg.make("outcome.carry.hold", {"facing": facing})
			_send_courier(state, effects, code, order, what)
		"ARMY_SEAT":
			var code := String(req.params["regiment"])
			_send_courier(state, effects, code, CourierOrder.new("ARMY_SEAT"), Msg.make("outcome.carry.seat"))
		"SUPPLY_POINT_SET":
			var code := String(req.params["regiment"])
			var town := String(req.params["town"])
			var order := CourierOrder.Supply.new("SUPPLY_POINT_SET", town, int(req.params["rate"]))
			var sent := _send_supply(state, effects, code, order, town, bool(req.params.get("with_column", false)),
				Msg.make("outcome.carry.supply_warrant", {"town": town}),
				Msg.make("outcome.carry.to_town_warrant", {"town": town}))
			if sent.obeyed == null:
				SupplyLines.order_set(state, code, town, int(req.params["rate"]), sent.order_id)
			elif not sent.obeyed.set_out.is_empty():
				effects.append(Effect.Note.new("army", Msg.make("outcome.supply.wagons_leave",
					{"regiment": code, "town": town, "days": int(sent.obeyed.set_out["days"])})))
		"SUPPLY_POINT_CLEAR":
			var code := String(req.params["regiment"])
			var town := SupplyLines.town_of(state, code)
			var sent := _send_supply(state, effects, code, CourierOrder.Supply.new("SUPPLY_POINT_CLEAR", town),
				town, false, Msg.make("outcome.carry.stop_wagons", {"town": town}),
				Msg.make("outcome.carry.to_town_stop", {"town": town}))
			SupplyLine.edit_of(state, code).order_id = sent.order_id
		"SUPPLY_CARRY_SET":
			var code := String(req.params["regiment"])
			_send_courier(state, effects, code, CourierOrder.Carry.new(int(req.params["days"])), Msg.make("outcome.carry.carry_days", {"n": int(req.params["days"])}))
		"LAW_SET":
			sig_params = _decree(state, effects, req)
			decreed = sig_params
		FactionOrders.NEGOTIATE:
			# The demand's decree is a decree like any other, its fees with it.
			var asked := FactionOrders.decree_of(data, state, req.params)
			effects.append_array(OrderCosts.charge(data, state, CourierOrder.Decree.ACTION, ""))
			effects.append_array(FactionOrders.concede(data, state, req.params))
			decreed = _decree(state, effects, ActionRequest.make(CourierOrder.Decree.ACTION, asked))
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
			var place: Variant = MapManors.place_label(data, state, to)
			var c := CourierSystem.dispatch_spy(data, state, to)
			_apply(state, effects, "treasury", -float(CourierSystem.fee_gold(data, CourierKind.SPY)),
				Msg.make("outcome.spy.fee", {"place": place}))
			var days := CourierSystem.days_left(data, state, c)
			effects.append(Effect.Note.new("intel", Msg.make("outcome.spy.rides", {"place": place, "n": days})))
		"GOVERNOR_SET":
			var flow := String(req.params["flow"])
			var was := Governance.governor_of(data, state, flow)
			var who := String(req.params["character"])
			var seat_holder := String(state.council.get(data.ledger_governance[flow].seat, ""))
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
				if state.characters.has(CrownLoans.GUILDMASTER):
					(state.characters[CrownLoans.GUILDMASTER] as Character).change_opinion(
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
			_apply(state, effects, "treasury", -float(CourierSystem.fee_gold(data, CourierKind.ORDINARY)),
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
			var more := again.sent.size()
			effects.append(Change.OfMetric.new("regard", float(again.worth), Msg.make("outcome.counter.answered", {"house": family, "n": more}) if more > 0 \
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
				{"lender": CrownLoans.lender_word(data, state, lender), "gold": gold, "repay": loan.repay,
				"date": Calendar.date(loan.due_tick)}))
		"LOAN_REPAY":
			var loan := CrownLoans.repay(data, state, int(req.params["loan"]))
			var gold := loan.owed()
			_apply(state, effects, "treasury", -float(gold), Msg.make("outcome.loan.repaid",
				{"lender": CrownLoans.lender_word(data, state, loan.to), "gold": gold}))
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
		IdleRegiments.CROWN_HOME:
			effects.append(Effect.Note.new("army", Msg.make("outcome.crown.sent_home",
				{"n": IdleRegiments.send_crown_home(data, state).size()})))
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
			_apply(state, effects, sold_metric(req), float(-gold), Msg.make("outcome.goods.out", {"pool": pool}))
			_apply(state, effects, "treasury", float(paid), Msg.make("outcome.goods.sold", {"gold": gold, "pool": pool, "market": ActionValidators.at_market(data, req)}))
			GoodsFactor.take_in(state, pool, gold)
		"GOODS_GIVE":
			effects.append_array(LordGoods.give(data, state, req))
		"TOWN_WALL":
			var town := String(req.params["town"])
			_apply(state, effects, "treasury", -data.bal("town_wall_gold"), Msg.make("outcome.wall.paid", {"town": town}))
			TownWalls.begin(data, state, town)
			effects.append(Effect.Note.new("town", Msg.make("outcome.wall.begun", {"town": town, "days": state.town_walls[town].days})))
		"ROYAL_RELIEF":
			_apply(state, effects, "treasury", -data.bal("relief_gold"), Msg.make("outcome.relief.paid"))
			_apply(state, effects, "peasant_contentment", data.bal("relief_contentment"), Msg.make("outcome.relief.thanked"))
		"TREASURY_GIFT":
			effects.append_array(LordGoods.give_gold(state, int(req.params["gold"])))
	var cd := rule.cooldown_ticks
	if cd > 0:
		state.cooldowns[req.action_code] = state.tick + cd
	var drift := __judge(state, req.action_code, sig_params, decreed)
	if req.action_code == FactionOrders.NEGOTIATE:   # the law is judged beside the bargain
		drift.append_array(__judge(state, CourierOrder.Decree.ACTION, decreed, decreed))
	if not decreed.is_empty() and not decreed.has("resend"):
		drift.append_array(DevelopmentSystem.decree_opinions(data, state,
			String(decreed["law"]), String(decreed["value"])))
	for at in state.promises.size():
		var promise := state.promises[at]
		if not promise.is_open() or promise.order != req.action_code:
			continue
		var who := promise.to
		if req.target != "" and req.target != who:
			continue
		RoyalPromise.settle(state, at, RoyalPromise.KEPT)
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
	EventState.edit_of(state).note_action(req.action_code, state.tick)
	var outcome := OrderOutcome.new(req.action_code, named, req.target, req.params.duplicate())
	outcome.effects = effects
	outcome.drift = drift
	if req.action_code in ["BATTLE_ORDER", "BATTLE_TASK", "BATTLE_TASK_CANCEL"] or req.action_code in ARMY_TASK_CODES:
		outcome = outcome.in_whole_numbers()
	state.recent_outcomes.append(outcome)
	if req.action_code == "BATTLE_ORDER":
		BattleOrder.edit_of(state, String(req.params["request_id"])).action_outcome = outcome.to_dict()
	if req.action_code in ["BATTLE_TASK", "BATTLE_TASK_CANCEL"]:
		var task := BattleTaskSystem.edit_task(state, String(req.params["request_id"]))
		task.action_params = req.params.duplicate(true)
		task.action_outcome = outcome.to_dict()
	if req.action_code in ARMY_TASK_CODES:
		var rid := String(req.params["request_id"])
		ArmyTask.edit_of(state, ArmyTasks.task_by_request(state, rid).id).requests[rid].outcome = outcome.to_dict()
	if req.action_code == "ARMY_RECRUIT":
		RecruitmentProject.edit_of(state, String(req.params["request_id"])).file_receipt(outcome)
	return outcome

## An audit's letter, filed LAST, once every opinion the order moves has
## moved: its figures are then the flow as it now runs. An audit is a
## snapshot of ITS month — the LEDGER counts it only in the month it was
## filed (Ledger._audit_figure).
func _file_audit(state: GameState, flow: String) -> void:
	# the crown's own audit of its own flow: ground truth
	var letter := Missive.new("audit", "truth", state.absolute_day(),
		MapTarget.ledger(flow), Msg.make("letter.title.audit", {"flow": flow}),
		AuditWriter.facts(data, state, flow))
	MissiveLog.add(data, state, letter)

## One man caught skimming `flow` by its audit: his `caught` entry, his
## record line and the opinion it costs him (with its reason); his count
## on that flow starts again.
func _catch(state: GameState, effects: Array[Effect], who: String, flow: String) -> void:
	var amount := Governance.skimmed_on(state, who, flow)
	state.caught.append(CaughtSkim.new(who, flow, state.absolute_day(), amount))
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
	Purses.move(state, metric, delta, reason, true)
	effects.append(Change.OfMetric.new(metric, delta, reason))

## An order that rides: one
## courier from the capital, his fee a ledger line, and the army line saying
## when he should get there. The regiment is untouched until he does.
## An order for a regiment whose courier has not yet set out rides WITH him
## (CourierSystem.joinable): no second fee, and the army
## line says he carries it too.
func _send_courier(state: GameState, effects: Array[Effect], code: String, order: CourierOrder, what: Variant) -> CourierArrivals.Sent:
	if KingSystem.can_command(data, state, code):
		var delivered := CourierArrivals.deliver_local(data, state, code, order)
		effects.append(Effect.Note.new("army", Msg.make("outcome.courier.king_direct", {"regiment": code, "what": what})))
		return delivered
	var before := state.next_courier_id
	var sent := CourierArrivals.Sent.new()
	sent.rider = CourierSystem.dispatch(data, state, CourierKind.ORDINARY, code, order)
	sent.order_id = sent.rider.id
	var days := CourierSystem.days_left(data, state, sent.rider)
	if state.next_courier_id == before:
		effects.append(Effect.Note.new("army", Msg.make("outcome.courier.carries_too", {"regiment": code, "what": what, "n": days})))
		return sent
	_apply(state, effects, "treasury", -float(CourierSystem.fee_gold(data, CourierKind.ORDINARY)),
		Msg.make("outcome.courier.fee", {"regiment": code}))
	effects.append(Effect.Note.new("army", Msg.make("outcome.courier.rides", {"regiment": code, "what": what, "n": days})))
	return sent

## A supply order's courier: with the column's own when one waits to set out
## for it (CourierSystem.joinable) or `with_column` asks for one (the march's
## confirm and the war room's drafts: the warrant rides with the march to the
## regiment, and the wagons leave the town when he arrives); else to the
## supply TOWN as the order's own courier.
func _send_supply(state: GameState, effects: Array[Effect], code: String, order: CourierOrder.Supply, town: String,
		with_column: bool, to_column: Variant, to_town: Variant) -> CourierArrivals.Sent:
	if with_column or CourierSystem.joinable(state, CourierKind.ORDINARY, code, order) != null:
		return _send_courier(state, effects, code, order, to_column)
	order.to_town = town
	var sent := CourierArrivals.Sent.new()
	sent.rider = CourierSystem.dispatch_to(data, state, CourierKind.ORDINARY, code, order,
		data.burgs[town].at)
	sent.order_id = sent.rider.id
	_courier_fee(state, effects, sent.rider, to_town)
	return sent

## LAW_SET: `send_decree` and a "law" line saying how many ride and how long the
## last takes. Returns the params the opinion drift reads: a range law's `delta`
## (new − old) beside the law and value, so its signature variant knows the
## direction. A re-send's params match no variant but the blank, drift-free row.
func _decree(state: GameState, effects: Array[Effect], req: ActionRequest) -> Dictionary:
	var law := str(req.params["law"])
	var value := LawSystem.canonical(data, law, req.params["value"])
	var again := LawDecrees.is_resend(data, state, law, value)
	var sent := EventEffects.send_decree(data, state, effects, law, value)
	effects.append(Effect.Note.new("law", sent.reason))
	if again:
		return {"law": law, "resend": 1}
	var out := {"law": law, "value": value}
	if LawSystem.def(data, law).is_range():
		out["delta"] = int(value) - int(sent.was)
	return out


## A supply courier's fee and the army line saying when he gets there.
func _courier_fee(state: GameState, effects: Array[Effect], c: Courier, what: Variant) -> void:
	_apply(state, effects, "treasury", -float(CourierSystem.fee_gold(data, CourierKind.ORDINARY)),
		Msg.make("outcome.courier.fee_to", {"what": what}))
	var days := CourierSystem.days_left(data, state, c)
	effects.append(Effect.Note.new("army", Msg.make("outcome.courier.rides_to", {"what": what, "n": days})))

## What the council thinks of an order `code` with `params` moves its opinions, and may set two
## ministers against each other (CouncilDebates), over the law itself where one was `decreed`: a
## decree sent again carries no value (`_decree`), and moves nobody.
func __judge(state: GameState, code: String, params: Dictionary, decreed: Dictionary) -> Array[Change.OfOpinion]:
	var row := OpinionDrift.row_for(data, code, params)
	var sig: Dictionary = row.leaning if row != null else {}
	var named: Variant = data.action_named(code)
	var drift := OpinionDrift.apply(data, state, sig, named, row != null and row.monthly)
	var over: Variant = LawEffects.phrase(String(decreed["law"]), String(decreed["value"])) if decreed.has("value") else named
	CouncilDebates.open(data, state, code, over, sig, drift)
	return drift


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
		state.promises.append(RoyalPromise.new(promise.character_id, promise.code, state.tick, due))
